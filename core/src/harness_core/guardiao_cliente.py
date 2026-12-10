"""A5 (v1.18.0): o lado do núcleo da ligação com o guardião dos terminais (`guardiao.py`).

`GuardiaoCliente` liga ao guardião da pasta da MÊTIS (e o sobe, solto do núcleo, se não houver
nenhum), religa os terminais vivos depois de reiniciar e aplica a regra de troca: guardião com
outro código só é trocado sem terminal vivo.

`PtyRemota` é o terminal que mora no guardião, com a mesma interface do `PtySession`: o núcleo e a
janela não precisam saber onde o terminal está. O histórico é um espelho do do guardião (pego
inteiro ao ligar, depois cada pedaço de saída), então a janela que se liga recebe o histórico sem
ir até o guardião, e o `tail_lines` e a entrega da mensagem da barra leem os modos daqui.

A ligação é um socket não bloqueante lido pelo loop do asyncio, como o PTY no `PtySession`: o
`create` do núcleo é síncrono, e abrir o terminal é só mandar um quadro.
"""

from __future__ import annotations

import asyncio
import itertools
import os
import socket
import subprocess
import sys
import time
from collections.abc import Callable
from pathlib import Path

from . import guardiao
from .pty_session import Historico, ModeTracker

#: A pasta do código do guardião (a do pacote, dentro da cópia instalada), sem resolver links: o
#: `instalar.sh` procura o caminho como ele montou a cópia.
CODE_DIR = os.path.dirname(os.path.abspath(guardiao.__file__))
#: Quanto esperar o guardião recém-subido atender no socket.
SPAWN_WAIT = 10.0
#: Quanto esperar a resposta do `ola`.
HELLO_WAIT = 10.0


class GuardiaoIndisponivel(RuntimeError):
    """Não deu para ligar ao guardião: o núcleo abre o terminal dentro dele mesmo, como antes."""


def log(message: str) -> None:
    print(f"metis: guardião: {message}", flush=True)


class GuardiaoCliente:
    def __init__(self, home: Path, sock: Path | None = None) -> None:
        self.home = Path(home)
        self.sock_path = sock or guardiao.socket_path(self.home)
        self.terminais: dict[str, PtyRemota] = {}
        #: O `ola` do guardião ligado (versão, pid, terminais quando ligou).
        self.info: dict | None = None
        #: O guardião ligado tem outro código: é trocado quando não houver terminal vivo.
        self.troca_pendente = False
        #: Chamado com o estado dos terminais que o núcleo ainda não conhece (os que seguiram
        #: vivos no guardião enquanto o núcleo reiniciava).
        self.on_adotar: Callable[[list[dict]], None] | None = None
        self._sock: socket.socket | None = None
        self._loop: asyncio.AbstractEventLoop | None = None
        self._decoder = guardiao.Decoder()
        self._out = bytearray()
        self._writing = False
        self._pedidos: dict[int, asyncio.Future] = {}
        self._seq = itertools.count(1)
        self._pronto: asyncio.Future | None = None
        self._proc: subprocess.Popen | None = None
        self._saindo = False
        self._soltando = False
        #: Lendo quadros agora: quem abrir um terminal no meio disso não lê o socket de novo.
        self._reading = False

    @property
    def conectado(self) -> bool:
        return self._sock is not None

    # --- ligar ------------------------------------------------------------------------------

    def conectar(self, spawn: bool = True) -> dict:
        """Liga ao guardião (subindo um, se preciso). Chamado no loop do núcleo; bloqueia só o tempo
        do `ola` (e de subir o guardião, quando não há nenhum)."""
        if self._sock is not None and self.info is not None:
            return self.info
        self._loop = asyncio.get_running_loop()
        key = guardiao.read_or_create_key(self.home)
        sock = self._connect(spawn)
        try:
            hello, rest = self._hello(sock, key)
        except BaseException:
            sock.close()
            raise
        if hello.get("protocolo") not in guardiao.PROTOCOLOS_ACEITOS:
            sock.close()
            raise GuardiaoIndisponivel(f"guardião com protocolo {hello.get('protocolo')}, que este núcleo não fala")
        alive = [t for t in hello.get("terminais") or [] if t.get("vivo")]
        if hello.get("codigo") != guardiao.codigo() and not alive and spawn:
            # Versão nova do guardião e nenhum terminal vivo: é a hora de trocar.
            log(f"trocando o guardião {hello.get('codigo')} pelo {guardiao.codigo()} (nenhum terminal vivo)")
            self._ask_exit(sock)
            sock = self._connect(spawn)
            try:
                hello, rest = self._hello(sock, key)
            except BaseException:
                sock.close()
                raise
        self.info = hello
        self.troca_pendente = hello.get("codigo") != guardiao.codigo()
        if self.troca_pendente:
            log(f"guardião {hello.get('codigo')} segue com {len(alive)} terminal(is) vivo(s); a versão {guardiao.codigo()} entra quando o último fechar")
        sock.setblocking(False)
        self._sock = sock
        self._decoder = guardiao.Decoder()
        self._out.clear()
        self._writing = False
        self._saindo = self._soltando = False
        self._pronto = self._loop.create_future()
        self._loop.add_reader(sock, self._readable)
        self._apply_hello(hello)
        if rest:
            self._frames(rest)
        return hello

    async def esperar_pronto(self, timeout: float = 30.0) -> bool:
        """Espera o histórico de todos os terminais chegar (o guardião manda `pronto` depois)."""
        if self._pronto is None:
            return False
        try:
            await asyncio.wait_for(asyncio.shield(self._pronto), timeout)
        except (asyncio.TimeoutError, asyncio.CancelledError):
            return False
        return True

    def _connect(self, spawn: bool) -> socket.socket:
        sock = _try_connect(self.sock_path)
        if sock is not None:
            return sock
        if not spawn:
            raise GuardiaoIndisponivel("nenhum guardião atende")
        self._spawn()
        deadline = time.monotonic() + SPAWN_WAIT
        while time.monotonic() < deadline:
            sock = _try_connect(self.sock_path)
            if sock is not None:
                return sock
            if self._proc is not None and self._proc.poll() is not None:
                raise GuardiaoIndisponivel(f"o guardião saiu ao subir (código {self._proc.returncode}); veja {self.home / guardiao.LOG_NAME}")
            time.sleep(0.05)
        raise GuardiaoIndisponivel("o guardião não atendeu a tempo")

    def _spawn(self) -> None:
        """Sobe o guardião solto do núcleo: sessão própria, sem terminal, saída em guardiao.log.
        Ele usa o mesmo Python do núcleo (a cópia instalada que o subiu)."""
        if self._proc is not None:
            self._proc.poll()  # recolhe o que saiu antes (não fica zumbi)
        self.home.mkdir(parents=True, exist_ok=True)
        env = {k: v for k, v in os.environ.items() if not k.startswith(("HARNESS_TOKEN", "HARNESS_PARENT_PID"))}
        with open(self.home / guardiao.LOG_NAME, "ab") as out:
            self._proc = subprocess.Popen(
                # `--pasta` deixa a cópia à vista do `pgrep` do instalar.sh (ver `guardiao.py`).
                [sys.executable, "-m", "harness_core.guardiao", "--home", str(self.home), "--pasta", CODE_DIR],
                stdin=subprocess.DEVNULL,
                stdout=out,
                stderr=subprocess.STDOUT,
                cwd="/",
                env=env,
                start_new_session=True,
                close_fds=True,
            )

    def _hello(self, sock: socket.socket, key: str) -> tuple[dict, bytes]:
        """Manda o `ola` e lê a resposta (bloqueante). O que vier depois dela fica para o loop."""
        sock.settimeout(HELLO_WAIT)
        sock.sendall(guardiao.encode({"t": "ola", "protocolo": guardiao.PROTOCOLO, "chave": key, "cliente": "nucleo", "pid": os.getpid()}))
        decoder = guardiao.Decoder()
        while True:
            try:
                data = sock.recv(1 << 20)
            except OSError as exc:
                raise GuardiaoIndisponivel(f"o guardião não respondeu: {exc}") from exc
            if not data:
                raise GuardiaoIndisponivel("o guardião fechou a ligação no ola")
            # Só o primeiro quadro interessa aqui; o decodificador guarda o resto.
            frames = decoder.feed(data)
            if frames:
                header, _ = frames[0]
                if header.get("t") == "erro":
                    raise GuardiaoIndisponivel(f"o guardião recusou: {header.get('erro')}")
                if header.get("t") != "ola":
                    raise GuardiaoIndisponivel(f"resposta inesperada do guardião: {header.get('t')}")
                rest = b"".join(guardiao.encode(h, b) for h, b in frames[1:]) + bytes(decoder._buf)
                return header, rest

    def _ask_exit(self, sock: socket.socket, force: bool = True) -> None:
        """Pede ao guardião (sem terminal vivo) para sair e espera o socket ficar livre, para o
        próximo terminal subir o guardião novo e não cair no que está saindo."""
        try:
            sock.setblocking(True)
            sock.sendall(guardiao.encode({"t": "sair", "forcar": force}))
            sock.settimeout(5)
            while sock.recv(1 << 16):
                pass
        except OSError:
            pass
        finally:
            sock.close()
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline and _try_connect(self.sock_path, close=True):
            time.sleep(0.05)

    def _apply_hello(self, hello: dict) -> None:
        """Depois de (re)ligar: os terminais conhecidos se atualizam; os que o guardião não tem mais
        saíram; os que o núcleo não conhece são adotados."""
        states = {str(t.get("id")): t for t in hello.get("terminais") or [] if t.get("id")}
        for term_id, term in list(self.terminais.items()):
            state = states.pop(term_id, None)
            if state is None:
                term._saiu(None, "o guardião não tem mais este terminal")
            else:
                term._apply_state(state)
        if states and self.on_adotar is not None:
            try:
                self.on_adotar(list(states.values()))
            except Exception as exc:  # noqa: BLE001 - adotar nunca derruba a ligação
                log(f"não consegui religar os terminais: {exc}")

    # --- quadros ----------------------------------------------------------------------------

    def _readable(self) -> None:
        sock = self._sock
        if sock is None:
            return
        chunks = []
        while True:
            try:
                data = sock.recv(1 << 20)
            except BlockingIOError:
                break
            except OSError:
                data = b""
            if not data:
                if chunks:
                    self._frames(b"".join(chunks))
                self._lost()
                return
            chunks.append(data)
        if chunks:
            self._frames(b"".join(chunks))

    def _frames(self, data: bytes) -> None:
        try:
            frames = self._decoder.feed(data)
        except guardiao.FrameError as exc:
            log(f"quadro estragado do guardião: {exc}")
            self._lost()
            return
        self._reading = True
        try:
            for header, body in frames:
                try:
                    self._dispatch(header, body)
                except Exception as exc:  # noqa: BLE001 - um quadro estranho não derruba a ligação
                    log(f"quadro {header.get('t')} ignorado: {exc}")
        finally:
            self._reading = False

    def _dispatch(self, header: dict, body: bytes) -> None:
        kind = header.get("t")
        term = self.terminais.get(str(header.get("id") or ""))
        if kind == "saida":
            if term is not None:
                term._ingest(body)
        elif kind == "historico":
            if term is not None:
                term._reset(body)
        elif kind == "pronto":
            if self._pronto is not None and not self._pronto.done():
                self._pronto.set_result(True)
        elif kind == "aberto":
            if term is not None:
                term._pid = header.get("pid")
        elif kind == "saiu":
            if term is not None:
                term._saiu(header.get("codigo"))
            self._maybe_swap()
        elif kind == "entregue":
            if term is not None:
                term._delivered(str(header.get("item") or ""), bool(header.get("enter")))
        elif kind in ("esvaziado", "pong"):
            future = self._pedidos.pop(header.get("pedido"), None)
            if future is not None and not future.done():
                future.set_result(header)
        elif kind == "estado":
            if term is not None:
                term._apply_state(header)
        elif kind == "erro":
            if header.get("t_pedido") == "abrir" and term is not None:
                if term._starting:
                    term._open_error = str(header.get("erro") or "erro")
                    term.alive = False
                    term._exited = True
                else:
                    term._saiu(None, f"o guardião não abriu o terminal: {header.get('erro')}")
            elif header.get("t_pedido") != "sair":
                log(f"erro do guardião: {header.get('erro')} ({header.get('t_pedido')})")
        elif kind == "substituido":
            log("outro núcleo ligou ao guardião; este se solta")
            self._close(mark_dead=False)
        elif kind == "saindo":
            self._saindo = True

    def enviar(self, header: dict, body: bytes = b"") -> bool:
        """Manda um quadro. Pode vir de outra thread: aí vai pelo loop."""
        loop = self._loop
        if loop is None or self._sock is None:
            return False
        try:
            running = asyncio.get_running_loop()
        except RuntimeError:
            running = None
        if running is not loop:
            if loop.is_closed():
                return False
            loop.call_soon_threadsafe(self.enviar, header, body)
            return True
        self._out.extend(guardiao.encode(header, body))
        self._flush()
        return True

    def _flush(self) -> None:
        sock = self._sock
        if sock is None or self._loop is None:
            self._out.clear()
            return
        while self._out:
            try:
                sent = sock.send(self._out)
            except BlockingIOError:
                break
            except OSError:
                self._lost()
                return
            del self._out[:sent]
        if self._out and not self._writing:
            self._loop.add_writer(sock, self._flush)
            self._writing = True
        elif not self._out and self._writing:
            self._loop.remove_writer(sock)
            self._writing = False

    def esperar_aberto(self, term: PtyRemota, timeout: float = 5.0) -> None:
        """Espera (bloqueando, no loop) o guardião dizer que abriu o terminal, como o `Popen` do
        terminal no núcleo esperava: o pid sai na resposta da criação e a recusa vira erro."""
        import select

        if self._reading:
            return  # aberto de dentro de um quadro (um evento): o pid chega no próximo `aberto`
        deadline = time.monotonic() + timeout
        while self._sock is not None and term._pid is None and term._open_error is None:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                return
            if self._out:
                self._flush()
            sock = self._sock
            if sock is None:
                return
            ready, _, _ = select.select([sock], [], [], min(remaining, 0.05))
            if ready:
                self._readable()

    async def pedir(self, header: dict, timeout: float) -> dict | None:
        """Pedido com resposta (`esvaziar`, `ping`): None se a resposta não vier a tempo."""
        if self._loop is None or self._sock is None:
            return None
        request = next(self._seq)
        future = self._loop.create_future()
        self._pedidos[request] = future
        if not self.enviar({**header, "pedido": request}):
            self._pedidos.pop(request, None)
            return None
        try:
            return await asyncio.wait_for(future, timeout)
        except asyncio.TimeoutError:
            return None
        finally:
            self._pedidos.pop(request, None)

    # --- perder, soltar, trocar ---------------------------------------------------------------

    def _detach_loop(self, sock: socket.socket) -> None:
        if sock.fileno() < 0:
            self._writing = False
            return  # já fechado (e já fora do loop)
        if self._loop is not None and not self._loop.is_closed():
            self._loop.remove_reader(sock)
            if self._writing:
                self._loop.remove_writer(sock)
        self._writing = False

    def _close(self, mark_dead: bool, reason: str = "") -> None:
        sock = self._sock
        if sock is None:
            return
        self._sock = None
        self.info = None
        self._detach_loop(sock)
        self._out.clear()
        sock.close()
        for future in self._pedidos.values():
            if not future.done():
                future.set_result(None)
        self._pedidos.clear()
        if self._pronto is not None and not self._pronto.done():
            self._pronto.set_result(False)
        if mark_dead:
            for term in list(self.terminais.values()):
                term._saiu(None, reason)

    def _lost(self) -> None:
        """A ligação caiu. Se foi de propósito (soltar, trocar), nada. Senão, tenta religar ao mesmo
        guardião (que pode ter derrubado um núcleo que não lia); se ele não atende, morreu, e os
        terminais dele foram junto."""
        if self._sock is None:
            return
        on_purpose = self._soltando or self._saindo
        self._close(mark_dead=False)
        if on_purpose:
            return
        try:
            self.conectar(spawn=False)
            log("religado ao guardião depois de a ligação cair")
        except (GuardiaoIndisponivel, OSError) as exc:
            log(f"o guardião caiu ({exc}); os terminais dele fecharam")
            for term in list(self.terminais.values()):
                term._saiu(None, "o guardião dos terminais caiu")

    def soltar(self) -> None:
        """O núcleo vai reiniciar: solta o guardião, e os terminais seguem vivos nele."""
        sock = self._sock
        if sock is None:
            return
        self._soltando = True
        pending = bytes(self._out)
        self._detach_loop(sock)
        try:
            sock.setblocking(True)
            sock.settimeout(2)
            sock.sendall(pending + guardiao.encode({"t": "soltar"}))
        except OSError:
            pass
        self._close(mark_dead=False)

    def sair(self) -> None:
        """Pede ao guardião para sair (só sai sem terminal vivo). Usado ao desligar a MÊTIS de vez."""
        sock = self._sock
        if sock is None:
            return
        self._saindo = True
        pending = bytes(self._out)
        self._detach_loop(sock)
        try:
            sock.setblocking(True)
            sock.settimeout(2)
            if pending:
                sock.sendall(pending)
        except OSError:
            pass
        self._ask_exit(sock, force=False)
        self._close(mark_dead=False)

    def _maybe_swap(self) -> None:
        """Regra de troca: guardião de outra versão sai quando o último terminal vivo fecha; o
        próximo terminal sobe o da versão do núcleo."""
        if self.troca_pendente and self._sock is not None and not any(t.alive for t in self.terminais.values()):
            log(f"nenhum terminal vivo: trocando o guardião {self.info.get('codigo') if self.info else '?'} pelo {guardiao.codigo()}")
            self.sair()
            self.troca_pendente = False

    def esquecer(self, term: PtyRemota) -> None:
        if self.terminais.get(term.id) is term:
            self.terminais.pop(term.id, None)
        if not term.alive:
            self.enviar({"t": "esquecer", "id": term.id})
        self._maybe_swap()

    def status(self) -> dict:
        info = self.info or {}
        return {
            "ligado": self.conectado,
            "pid": info.get("pid"),
            "protocolo": info.get("protocolo"),
            "codigo": info.get("codigo"),
            "codigo_do_nucleo": guardiao.codigo(),
            "troca_pendente": self.troca_pendente,
            "desde": info.get("desde"),
            "socket": str(self.sock_path),
            "terminais": len(self.terminais),
            "vivos": sum(1 for t in self.terminais.values() if t.alive),
        }


def _try_connect(path: Path, close: bool = False) -> socket.socket | None:
    sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    sock.settimeout(1.0)
    try:
        sock.connect(str(path))
    except OSError:
        sock.close()
        return None
    if close:
        sock.close()
    return sock


class PtyRemota(Historico):
    """Um terminal que mora no guardião, com a interface do `PtySession`."""

    def __init__(
        self,
        cliente: GuardiaoCliente,
        session_id: str,
        argv: list[str],
        cwd: str,
        env: dict[str, str],
        cols: int = 120,
        rows: int = 32,
        on_exit: Callable[[int | None], None] | None = None,
    ) -> None:
        super().__init__()
        self.cliente = cliente
        self.id = session_id
        self.argv = argv
        self.cwd = cwd
        self.env = env
        self.cols = cols
        self.rows = rows
        self.on_exit = on_exit
        self._pid: int | None = None
        self._cru = False
        self._exited = False
        self._deliveries: dict[str, asyncio.Future] = {}
        self._exit_waiters: list[asyncio.Future] = []
        self._starting = False
        self._open_error: str | None = None
        self.meta: dict = {}

    @classmethod
    def adotar(cls, cliente: GuardiaoCliente, state: dict, on_exit: Callable[[int | None], None] | None = None) -> PtyRemota:
        """O terminal que seguiu no guardião enquanto o núcleo reiniciava."""
        term = cls(cliente, str(state["id"]), list(state.get("argv") or []), str(state.get("cwd") or ""), {},
                   int(state.get("cols") or 120), int(state.get("rows") or 32), on_exit)  # fmt: skip
        term._loop = asyncio.get_running_loop()
        term._pid = state.get("pid")
        term.alive = bool(state.get("vivo"))
        term.exit_code = state.get("codigo_saida")
        term._exited = not term.alive
        term.meta = dict(state.get("meta") or {})
        term._apply_state(state)
        cliente.terminais[term.id] = term
        return term

    @property
    def pid(self) -> int | None:
        return self._pid

    def start(self) -> None:
        self._loop = asyncio.get_running_loop()
        if not os.path.isdir(self.cwd):
            raise FileNotFoundError(f"a pasta não existe: {self.cwd}")
        self.cliente.terminais[self.id] = self
        self.alive = True
        sent = self.cliente.enviar({"t": "abrir", "id": self.id, "argv": self.argv, "cwd": self.cwd, "env": self.env,
                                    "cols": self.cols, "rows": self.rows, "meta": self.meta})  # fmt: skip
        if not sent:
            self.cliente.terminais.pop(self.id, None)
            self.alive = False
            raise GuardiaoIndisponivel("o guardião não está ligado")
        self._starting = True
        try:
            self.cliente.esperar_aberto(self)
        finally:
            self._starting = False
        if self._open_error is not None:
            self.cliente.terminais.pop(self.id, None)
            raise OSError(f"o guardião não abriu o terminal: {self._open_error}")

    # --- vindo do guardião --------------------------------------------------------------------

    def _reset(self, backlog: bytes) -> None:
        """O histórico inteiro, como o guardião tem (os modos do começo já vêm na frente)."""
        self._buffer = bytearray(backlog)
        self.modes = ModeTracker()
        self.modes.feed(backlog)
        self._base_modes = ModeTracker()

    def _apply_state(self, state: dict) -> None:
        if "cru" in state:
            self._cru = bool(state["cru"])
        if "pausado" in state:
            self.paused = bool(state["pausado"])
        if "pid" in state and state["pid"]:
            self._pid = state["pid"]
        if isinstance(state.get("ultima_saida"), (int, float)):
            self.last_output = float(state["ultima_saida"])
        if isinstance(state.get("ultima_entrada"), (int, float)):
            self.last_input = float(state["ultima_entrada"])
        if "cols" in state and "rows" in state:
            self.cols, self.rows = int(state["cols"]), int(state["rows"])
        if state.get("vivo") is False and not self._exited:
            self._saiu(state.get("codigo_saida"))

    def _saiu(self, code: int | None, reason: str = "") -> None:
        if self._exited:
            return
        self._exited = True
        if reason and self.alive:
            self._ingest(f"\r\n\x1b[2m[{reason}]\x1b[0m\r\n".encode())
        self.alive = False
        self.paused = False
        self.exit_code = code
        for future in list(self._deliveries.values()):
            if not future.done():
                future.set_result(False)
        self._deliveries.clear()
        for future in self._exit_waiters:
            if not future.done():
                future.set_result(None)
        self._exit_waiters.clear()
        self._closed()
        if self.on_exit:
            self.on_exit(code)

    def _delivered(self, item: str, entered: bool) -> None:
        future = self._deliveries.pop(item, None)
        if future is not None and not future.done():
            future.set_result(entered)

    # --- a interface do PtySession --------------------------------------------------------------

    @property
    def input_raw(self) -> bool:
        return self.alive and self._cru

    async def drain(self, timeout: float = 30.0) -> bool:
        if not self.alive:
            return True
        answer = await self.cliente.pedir({"t": "esvaziar", "id": self.id, "prazo": timeout}, timeout + 2)
        return bool(answer and answer.get("ok"))

    def write(self, data: bytes) -> None:
        if not self.alive:
            return
        self.last_input = time.time()
        if self.paused and self.resume() and self.on_wake is not None:
            self.on_wake()  # qualquer escrita acorda o agente que hibernava
        self.cliente.enviar({"t": "escrever", "id": self.id}, data)

    async def deliver(self, payload: bytes, enter: bool, gap: float, item_id: str | None = None) -> bool:
        """Passa a mensagem ao guardião, que escreve a colagem, espera ela chegar ao terminal e
        manda o Enter. Daí em diante ela é dele: o núcleo pode reiniciar que o Enter sai."""
        if not self.alive:
            return False
        item = item_id or f"x{next(self.cliente._seq)}"
        self.last_input = time.time()
        if self.paused and self.resume() and self.on_wake is not None:
            self.on_wake()
        future = asyncio.get_running_loop().create_future()
        self._deliveries[item] = future
        self.cliente.enviar({"t": "entregar", "id": self.id, "item": item, "enter": enter, "pausa": gap}, payload)
        try:
            return bool(await asyncio.wait_for(future, 120))
        except asyncio.TimeoutError:
            return False
        finally:
            self._deliveries.pop(item, None)

    def pause(self) -> bool:
        if not self.alive or self.paused:
            return False
        self.paused = True
        self.cliente.enviar({"t": "pausar", "id": self.id})
        return True

    def resume(self) -> bool:
        if not self.paused:
            return False
        self.paused = False
        self.cliente.enviar({"t": "continuar", "id": self.id})
        return True

    def resize(self, cols: int, rows: int) -> None:
        self.cols, self.rows = cols, rows
        if self.alive:
            self.cliente.enviar({"t": "tamanho", "id": self.id, "cols": cols, "rows": rows})

    async def terminate(self, grace: float = 1.0) -> None:
        if not self.alive:
            return
        if not self.cliente.enviar({"t": "encerrar", "id": self.id, "prazo": grace}):
            self._saiu(None)
            return
        future = asyncio.get_running_loop().create_future()
        self._exit_waiters.append(future)
        try:
            await asyncio.wait_for(future, grace + 3)
        except asyncio.TimeoutError:
            pass

    # --- o que só o guardião guarda ------------------------------------------------------------

    def queue_message(self, item: dict) -> None:
        self.cliente.enviar({"t": "fila_mais", "id": self.id, "item": item})

    def drop_message(self, item_id: str) -> None:
        self.cliente.enviar({"t": "fila_menos", "id": self.id, "item": item_id})

    def save_meta(self, meta: dict) -> None:
        self.meta = meta
        self.cliente.enviar({"t": "meta", "id": self.id, "meta": meta})

    def discard(self) -> None:
        self.cliente.esquecer(self)


