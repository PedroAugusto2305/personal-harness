"""Um terminal real (PTY) por sessão, lido pelo loop do asyncio.

O núcleo é dono do processo: fechar a janela do app não mata o agente. A saída fica
num histórico em memória para quem se conectar depois.

O processo nasce com `subprocess` (fork e exec em C, seguro com várias threads) e
passa pelo `ptyexec`, que faz do PTY o terminal de controle antes de executar o comando.

v1.8.0: os modos do terminal que mudam o que se manda a ele (colagem entre marcas, cursor de
aplicação, mouse, tela alternativa) são acompanhados na saída. O histórico guarda só os últimos
2 MB, e o Codex liga a colagem uma vez, ao abrir: sem isso, a janela que se ligava depois de uma
sessão longa não sabia mais que devia colar entre marcas.

A5 (v1.18.0): o histórico, os modos e quem assiste ficam em `Historico`, que o guardião dos
terminais (`guardiao.py`) usa com o terminal de verdade e o núcleo usa no espelho do terminal que
mora no guardião (`guardiao_cliente.PtyRemota`). Os dois lados falam a mesma interface: abrir,
escrever, entregar a mensagem da barra (`deliver`), mudar o tamanho, parar, continuar e encerrar.
"""

from __future__ import annotations

import asyncio
import fcntl
import os
import re
import signal
import struct
import subprocess
import sys
import termios
import time
from collections.abc import Callable

SCROLLBACK_BYTES = 2 * 1024 * 1024

# Modos DEC (ESC[?Nh / ESC[?Nl) que valem para quem se liga depois: cursor de aplicação (1),
# cursor visível (25), mouse (1000/1002/1003/1006), foco (1004), tela alternativa (47/1047/1049)
# e colagem entre marcas (2004).
TRACKED_MODES = frozenset({1, 25, 47, 1000, 1002, 1003, 1004, 1006, 1047, 1049, 2004})
MODE_DEFAULTS = {25: True}
BRACKETED_PASTE = 2004
_MODE_RE = re.compile(rb"\x1b\[\?([0-9;]+)([hl])")
_MODE_PREFIX_RE = re.compile(rb"\x1b(\[(\?[0-9;]*)?)?")


class ModeTracker:
    """Acompanha os modos DEC numa sequência de bytes que chega aos pedaços."""

    def __init__(self) -> None:
        self.modes: dict[int, bool] = {}
        self._carry = b""

    def feed(self, data: bytes) -> None:
        buf = self._carry + data
        for match in _MODE_RE.finditer(buf):
            on = match.group(2) == b"h"
            for number in match.group(1).split(b";"):
                if number.isdigit() and int(number) in TRACKED_MODES:
                    self.modes[int(number)] = on
        # Uma sequência cortada no fim do pedaço (ESC, ESC[, ESC[?20…) termina no próximo.
        esc = buf.rfind(b"\x1b", max(0, len(buf) - 32))
        self._carry = buf[esc:] if esc >= 0 and _MODE_PREFIX_RE.fullmatch(buf, esc) else b""

    def get(self, mode: int) -> bool:
        return self.modes.get(mode, MODE_DEFAULTS.get(mode, False))

    def preamble(self) -> bytes:
        """Os comandos que deixam um terminal novo nos modos de agora (só o que difere do padrão)."""
        parts = [
            f"\x1b[?{mode}{'h' if on else 'l'}"
            for mode, on in sorted(self.modes.items())
            if on != MODE_DEFAULTS.get(mode, False)
        ]
        return "".join(parts).encode()


def _set_winsize(fd: int, cols: int, rows: int) -> None:
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))


class Historico:
    """O que se vê de um terminal: os últimos 2 MB da saída, os modos de agora e os do começo do
    histórico, e as janelas que assistem. Comum ao terminal de verdade e ao espelho do núcleo."""

    def __init__(self) -> None:
        self.alive = False
        self.exit_code: int | None = None
        self._loop: asyncio.AbstractEventLoop | None = None
        self._buffer = bytearray()
        # Modos de agora e os do começo do histórico guardado (o que a janela nova recebe antes dele).
        self.modes = ModeTracker()
        self._base_modes = ModeTracker()
        self._subscribers: set[asyncio.Queue[bytes | None]] = set()
        # v0.9.8: hibernação. A hora da última saída e da última entrada, se o grupo do
        # processo está parado (SIGSTOP) e quem avisar quando uma escrita o acorda.
        self.last_output = time.time()
        self.last_input = time.time()
        self.paused = False
        self.on_wake: Callable[[], None] | None = None

    def _ingest(self, data: bytes) -> None:
        """Saída nova: entra no histórico e vai para quem assiste."""
        self.last_output = time.time()
        self.modes.feed(data)
        self._buffer.extend(data)
        if len(self._buffer) > SCROLLBACK_BYTES:
            self._trim()
        for queue in list(self._subscribers):
            queue.put_nowait(data)

    def _trim(self) -> None:
        """Corta o começo do histórico numa quebra de linha (não no meio de um comando de tela) e
        guarda os modos que valiam no novo começo. Corta um oitavo a mais, para não mover os 2 MB
        a cada leitura."""
        cut = len(self._buffer) - SCROLLBACK_BYTES * 7 // 8
        newline = self._buffer.find(b"\n", cut, cut + 65536)
        if newline >= 0:
            cut = newline + 1
        self._base_modes.feed(bytes(self._buffer[:cut]))
        del self._buffer[:cut]

    def backlog(self) -> bytes:
        """O histórico para uma janela que se liga agora, com os modos que valiam no começo dele."""
        return self._base_modes.preamble() + bytes(self._buffer)

    @property
    def last_activity(self) -> float:
        return max(self.last_output, self.last_input)

    def subscribe(self) -> tuple[bytes, asyncio.Queue[bytes | None]]:
        queue: asyncio.Queue[bytes | None] = asyncio.Queue()
        self._subscribers.add(queue)
        if not self.alive:
            queue.put_nowait(None)
        return self.backlog(), queue

    def unsubscribe(self, queue: asyncio.Queue[bytes | None]) -> None:
        self._subscribers.discard(queue)

    def _closed(self) -> None:
        for queue in list(self._subscribers):
            queue.put_nowait(None)

    # --- o que o núcleo usa e só o terminal do guardião precisa de verdade (A5) ----------------

    def queue_message(self, item: dict) -> None:
        """Uma mensagem da barra que ainda espera a vez (só o guardião a guarda entre reinícios)."""

    def drop_message(self, item_id: str) -> None:
        """A mensagem não será entregue (o terminal saiu)."""

    def save_meta(self, meta: dict) -> None:
        """O que o núcleo sabe da sessão, para o núcleo seguinte (só o guardião guarda)."""

    def discard(self) -> None:
        """O núcleo esqueceu a sessão: o guardião pode soltar o terminal que saiu."""


class PtySession(Historico):
    def __init__(
        self,
        argv: list[str],
        cwd: str,
        env: dict[str, str],
        cols: int = 120,
        rows: int = 32,
        on_exit: Callable[[int | None], None] | None = None,
    ) -> None:
        super().__init__()
        self.argv = argv
        self.cwd = cwd
        self.env = env
        self.cols = cols
        self.rows = rows
        self.on_exit = on_exit
        self._proc: subprocess.Popen | None = None
        self._fd: int | None = None
        self._pending = bytearray()

    @property
    def pid(self) -> int | None:
        return self._proc.pid if self._proc else None

    def start(self) -> None:
        self._loop = asyncio.get_running_loop()
        master, slave = os.openpty()
        try:
            _set_winsize(slave, self.cols, self.rows)
            self._proc = subprocess.Popen(
                [sys.executable, "-m", "harness_core.ptyexec", *self.argv],
                stdin=slave,
                stdout=slave,
                stderr=slave,
                cwd=self.cwd,
                env=self.env,
                start_new_session=True,
                close_fds=True,
            )
        except BaseException:
            os.close(master)
            raise
        finally:
            os.close(slave)
        self._fd = master
        os.set_blocking(master, False)
        self.alive = True
        self._loop.add_reader(master, self._on_readable)

    def _on_readable(self) -> None:
        assert self._fd is not None
        try:
            data = os.read(self._fd, 65536)
        except BlockingIOError:
            return
        except OSError:
            data = b""  # EIO: o último processo do terminal saiu
        if not data:
            self._finish()
            return
        self._ingest(data)

    @property
    def input_raw(self) -> bool:
        """O programa já leu o terminal em modo cru. Antes disso (a CLI ainda abrindo), o macOS
        ecoa o que chega, corta a linha em 1024 bytes e o programa pode descartar tudo ao trocar
        de modo: o texto escrito ali se perde."""
        if not self.alive or self._fd is None:
            return False
        try:
            return not termios.tcgetattr(self._fd)[3] & termios.ICANON
        except (termios.error, OSError):
            return False

    async def drain(self, timeout: float = 30.0) -> bool:
        """Espera o que ficou para escrever (o programa lia devagar) chegar ao terminal."""
        deadline = time.monotonic() + timeout
        while self._pending and self.alive and time.monotonic() < deadline:
            await asyncio.sleep(0.01)
        return not self._pending

    def _finish(self) -> None:
        if not self.alive or self._fd is None or self._loop is None:
            return
        self.alive = False
        self._loop.remove_reader(self._fd)
        if self._pending:
            self._loop.remove_writer(self._fd)
            self._pending.clear()
        self._loop.create_task(self._reap())

    async def _reap(self) -> None:
        assert self._proc is not None
        for _ in range(100):
            if self._proc.poll() is not None:
                break
            await asyncio.sleep(0.05)
        self.exit_code = self._proc.returncode
        if self._fd is not None:
            os.close(self._fd)
            self._fd = None
        self._closed()
        if self.on_exit:
            self.on_exit(self.exit_code)

    def pause(self) -> bool:
        """Para o grupo do processo (SIGSTOP): o agente hiberna sem perder nada."""
        if not self.alive or self._proc is None or self.paused:
            return False
        try:
            os.killpg(self._proc.pid, signal.SIGSTOP)
        except (ProcessLookupError, PermissionError):
            return False
        self.paused = True
        return True

    def resume(self) -> bool:
        """Continua o grupo do processo (SIGCONT). Devolve True se estava parado."""
        if not self.paused or self._proc is None:
            return False
        self.paused = False
        try:
            os.killpg(self._proc.pid, signal.SIGCONT)
        except (ProcessLookupError, PermissionError):
            pass
        return True

    def write(self, data: bytes) -> None:
        if not self.alive or self._fd is None or self._loop is None:
            return
        self.last_input = time.time()
        if self.paused and self.resume() and self.on_wake is not None:
            self.on_wake()  # qualquer escrita acorda o agente que hibernava
        if self._pending:
            self._pending.extend(data)
            return
        try:
            written = os.write(self._fd, data)
        except BlockingIOError:
            written = 0
        except OSError:
            return
        if written < len(data):
            self._pending.extend(data[written:])
            self._loop.add_writer(self._fd, self._flush)

    def _flush(self) -> None:
        assert self._fd is not None and self._loop is not None
        try:
            written = os.write(self._fd, bytes(self._pending))
        except BlockingIOError:
            return
        except OSError:
            self._pending.clear()
            self._loop.remove_writer(self._fd)
            return
        del self._pending[:written]
        if not self._pending:
            self._loop.remove_writer(self._fd)

    def resize(self, cols: int, rows: int) -> None:
        self.cols, self.rows = cols, rows
        if self.alive and self._fd is not None:
            _set_winsize(self._fd, cols, rows)

    async def deliver(self, payload: bytes, enter: bool, gap: float, item_id: str | None = None) -> bool:
        """A mensagem da barra já decidida pelo núcleo: a colagem e, se pedido, o Enter depois de a
        colagem inteira ter chegado ao terminal e de uma pausa `gap`. Devolve se o Enter saiu."""
        self.write(payload)
        if not enter:
            return False
        await self.drain()
        await asyncio.sleep(gap)
        if not self.alive:
            return False
        self.write(b"\r")
        return True

    async def terminate(self, grace: float = 1.0) -> None:
        """SIGHUP no grupo do processo (como fechar um terminal); SIGKILL se não sair."""
        if self._proc is None or self._proc.poll() is not None:
            return
        try:
            os.killpg(self._proc.pid, signal.SIGHUP)
        except (ProcessLookupError, PermissionError):
            # PermissionError: no macOS, o grupo de um processo que acabou de sair (ainda zumbi)
            # recusa o sinal. Nos dois casos não há mais o que encerrar.
            return
        if self.paused:
            self.resume()  # parado, o processo não trataria o SIGHUP
        for _ in range(int(grace / 0.05)):
            if self._proc.poll() is not None:
                return
            await asyncio.sleep(0.05)
        try:
            os.killpg(self._proc.pid, signal.SIGKILL)
        except (ProcessLookupError, PermissionError):
            pass
