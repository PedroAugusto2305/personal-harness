"""A5 (v1.18.0): o guardião dos terminais da MÊTIS.

Um processo pequeno, separado do núcleo, que só segura os terminais (PTYs): abre, guarda o
histórico, repassa entrada e saída, para, continua e encerra. O núcleo fala com ele por um socket
Unix local e pode reiniciar quantas vezes precisar: os agentes seguem trabalhando no guardião e o
núcleo novo se liga de novo aos terminais vivos, com o histórico de cada um.

Fica no núcleo (`sessions.py` e `guardiao_cliente.py`) tudo o que não é segurar o terminal: o
registro das sessões, os hooks, a espera da entrega da mensagem da barra (CLI pronta, menu
fechado), o espelho do histórico que vai para a janela. O guardião guarda, para o núcleo seguinte,
o que o núcleo pede (`meta` de cada sessão e as mensagens da barra que ainda esperam a vez).

**Socket e chave.** `<HARNESS_HOME>/guardiao.sock` (0600), ou um caminho curto em /tmp quando o
da pasta passa do limite do macOS (104 bytes). A primeira mensagem do núcleo leva a chave de
`<HARNESS_HOME>/guardiao.chave` (0600): sem ela, ninguém escreve nos terminais.

**Protocolo** (versão `PROTOCOLO`). Cada quadro é `>II` (tamanho do cabeçalho, tamanho do corpo),
o cabeçalho em JSON e o corpo em bytes (saída e entrada do terminal vão crus, sem base64). O campo
`t` diz o que é. O `ola` é fixo para sempre: qualquer núcleo consegue perguntar a versão e os
terminais de qualquer guardião. Daqui para a frente o protocolo só cresce: mensagem nova é
opcional, e o guardião responde `erro` com `"erro": "desconhecido"` ao que não conhece.

Núcleo → guardião:

| `t` | Campos | Corpo | O que faz |
|---|---|---|---|
| `ola` | `protocolo`, `chave`, `cliente` | | Liga (o núcleo novo toma o lugar do anterior) |
| `abrir` | `id`, `argv`, `cwd`, `env`, `cols`, `rows`, `meta` | | Abre um terminal |
| `escrever` | `id` | bytes | Teclas e colagens da janela |
| `entregar` | `id`, `item`, `enter`, `pausa` | colagem | Mensagem da barra: colagem, espera chegar ao terminal, pausa e Enter, de uma vez |
| `esvaziar` | `id`, `pedido`, `prazo` | | Responde quando o que falta escrever chegou ao terminal |
| `tamanho` | `id`, `cols`, `rows` | | Muda o tamanho |
| `pausar` / `continuar` | `id` | | SIGSTOP / SIGCONT no grupo (hibernação) |
| `encerrar` | `id`, `prazo` | | SIGHUP no grupo; SIGKILL depois do prazo |
| `esquecer` | `id` | | Solta um terminal que já saiu |
| `meta` | `id`, `meta` | | Guarda o que o núcleo sabe da sessão |
| `fila_mais` / `fila_menos` | `id`, `item` | | Mensagem da barra que espera a vez / que não vai mais |
| `soltar` | | | O núcleo vai reiniciar: os terminais seguem |
| `sair` | `forcar` | | Sai (só sem terminal vivo, a não ser com `forcar`) |
| `ping` | `pedido` | | `pong` |

Guardião → núcleo: `ola` (`protocolo`, `codigo`, `pid`, `desde`, `terminais`: o estado de cada
um, com `meta` e `fila`), depois um `historico` por terminal (corpo: o histórico com os modos do
começo) e `pronto`; em seguida `saida` (corpo), `aberto` (`id`, `pid`), `saiu` (`id`, `codigo`),
`entregue` (`id`, `item`, `enter`), `esvaziado` (`pedido`, `ok`), `estado` (`id` e o que mudou:
`cru`, `pausado`), `erro` (`erro`, e `id` ou `t` quando houver), `saindo`, `substituido`, `pong`.

**Troca.** `codigo()` é a impressão do código do guardião (este arquivo, `pty_session.py` e
`ptyexec.py`). O núcleo que acha um guardião com outro código só o troca quando não há terminal
vivo; com terminais abertos, segue com ele e troca quando o último fechar. No próximo login não
há guardião (o macOS encerra tudo ao sair) e o primeiro núcleo sobe o da versão instalada.

Uso: python -m harness_core.guardiao --home <HARNESS_HOME> [--pasta <pasta do código>]

**Cópia em uso (lote 611bbfa2, A3 × A5).** O `--pasta` só aparece na linha de comando: é como o
`instalar.sh` (`pgrep -a -f "<dados>/versoes/<tag>/core"`) sabe de que cópia o guardião roda e não
a apaga. Sem ele, com o Python do Homebrew (framework, que se reexecuta), o `ps` mostra só
`…/Python.app/… -m harness_core.guardiao`, e a cópia de um guardião de versão anterior, ainda com
terminais, podia sair na próxima instalação; daí ele não abria mais terminal (o `ptyexec` roda do
Python dessa cópia).
"""

from __future__ import annotations

import argparse
import asyncio
import hashlib
import json
import os
import secrets
import signal
import socket
import struct
import sys
import time
from contextlib import suppress
from pathlib import Path
from typing import Any

from .pty_session import PtySession

PROTOCOLO = 1
#: Protocolos que este núcleo sabe falar com um guardião (o `ola` é o mesmo em todos).
PROTOCOLOS_ACEITOS = frozenset({1})
SOCKET_NAME = "guardiao.sock"
KEY_NAME = "guardiao.chave"
LOG_NAME = "guardiao.log"
#: Limite do caminho de um socket Unix no macOS (sun_path tem 104 bytes, com o zero do fim).
SOCKET_PATH_MAX = 100
MAX_HEADER = 1 << 20
MAX_BODY = 64 << 20
#: Núcleo que não lê o que o guardião manda (travado): passou disso na fila de escrita, a ligação
#: cai e o núcleo pega o histórico inteiro de novo ao religar.
MAX_PENDING_TO_CLIENT = 64 << 20
#: Sem núcleo ligado e sem terminal nenhum por este tempo, o guardião sai (nada a guardar).
IDLE_EXIT = 10 * 60
#: De quanto em quanto tempo o guardião confere se o programa do terminal leu o modo cru.
RAW_SWEEP = 0.1
_HEAD = struct.Struct(">II")


# --- quadros ------------------------------------------------------------------------------


def encode(header: dict[str, Any], body: bytes = b"") -> bytes:
    raw = json.dumps(header, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    return _HEAD.pack(len(raw), len(body)) + raw + body


class FrameError(ValueError):
    pass


class Decoder:
    """Junta os bytes que chegam aos pedaços e devolve os quadros inteiros."""

    def __init__(self) -> None:
        self._buf = bytearray()

    def feed(self, data: bytes) -> list[tuple[dict, bytes]]:
        self._buf.extend(data)
        out: list[tuple[dict, bytes]] = []
        while len(self._buf) >= _HEAD.size:
            head_len, body_len = _HEAD.unpack_from(self._buf)
            if head_len > MAX_HEADER or body_len > MAX_BODY:
                raise FrameError("quadro grande demais")
            total = _HEAD.size + head_len + body_len
            if len(self._buf) < total:
                break
            raw = bytes(self._buf[_HEAD.size : _HEAD.size + head_len])
            body = bytes(self._buf[_HEAD.size + head_len : total])
            del self._buf[:total]
            try:
                header = json.loads(raw)
            except ValueError as exc:
                raise FrameError("cabeçalho que não é JSON") from exc
            if not isinstance(header, dict):
                raise FrameError("cabeçalho que não é objeto")
            out.append((header, body))
        return out


async def read_frame(reader: asyncio.StreamReader) -> tuple[dict, bytes] | None:
    try:
        head = await reader.readexactly(_HEAD.size)
        head_len, body_len = _HEAD.unpack(head)
        if head_len > MAX_HEADER or body_len > MAX_BODY:
            raise FrameError("quadro grande demais")
        raw = await reader.readexactly(head_len)
        body = await reader.readexactly(body_len) if body_len else b""
    except (asyncio.IncompleteReadError, ConnectionError):
        return None
    header = json.loads(raw)
    if not isinstance(header, dict):
        raise FrameError("cabeçalho que não é objeto")
    return header, body


# --- caminhos, chave e versão -------------------------------------------------------------


def socket_path(home: Path) -> Path:
    """O socket mora na pasta da MÊTIS; se o caminho passar do limite do macOS, num nome curto em
    /tmp tirado da pasta (cada pasta, e cada perfil, tem o próprio guardião)."""
    path = Path(home).expanduser() / SOCKET_NAME
    if len(str(path).encode()) <= SOCKET_PATH_MAX:
        return path
    digest = hashlib.sha256(str(Path(home).expanduser().resolve()).encode()).hexdigest()[:16]
    return Path("/tmp") / f"metis-guardiao-{digest}.sock"


def key_path(home: Path) -> Path:
    return Path(home).expanduser() / KEY_NAME


def read_or_create_key(home: Path) -> str:
    path = key_path(home)
    try:
        key = path.read_text(encoding="utf-8").strip()
        if key:
            return key
    except OSError:
        pass
    path.parent.mkdir(parents=True, exist_ok=True)
    key = secrets.token_urlsafe(32)
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as handle:
        handle.write(key)
    return key


_CODE_FILES = ("guardiao.py", "pty_session.py", "ptyexec.py")


def codigo() -> str:
    """Impressão do código que roda no guardião: muda quando qualquer parte dele muda."""
    digest = hashlib.sha256()
    here = Path(__file__).parent
    for name in _CODE_FILES:
        try:
            digest.update((here / name).read_bytes())
        except OSError:
            digest.update(name.encode())
    return digest.hexdigest()[:16]


# --- o guardião ---------------------------------------------------------------------------


class Terminal:
    def __init__(self, terminal_id: str, pty: PtySession, meta: dict) -> None:
        self.id = terminal_id
        self.pty = pty
        self.meta = meta
        self.fila: list[dict] = []
        self.cru = False

    def state(self) -> dict:
        pty = self.pty
        return {
            "id": self.id,
            "pid": pty.pid,
            "vivo": pty.alive,
            "codigo_saida": pty.exit_code,
            "cols": pty.cols,
            "rows": pty.rows,
            "pausado": pty.paused,
            "cru": pty.input_raw,
            "ultima_saida": pty.last_output,
            "ultima_entrada": pty.last_input,
            "argv": pty.argv,
            "cwd": pty.cwd,
            "meta": self.meta,
            "fila": self.fila,
        }


class Client:
    """O núcleo ligado agora."""

    def __init__(self, writer: asyncio.StreamWriter) -> None:
        self.writer = writer
        self.forwards: dict[str, tuple[asyncio.Task, asyncio.Queue]] = {}
        self.closed = False


class Guardian:
    def __init__(self, home: Path, key: str, sock: Path | None = None) -> None:
        self.home = Path(home)
        self.key = key
        self.sock = sock or socket_path(home)
        self.code = codigo()
        self.started = time.time()
        self.terminals: dict[str, Terminal] = {}
        self.client: Client | None = None
        self.idle_since = time.monotonic()
        self._server: asyncio.AbstractServer | None = None
        self._stop: asyncio.Event | None = None
        self._tasks: set[asyncio.Task] = set()
        #: O socket já saiu do caminho (pedido de `sair`): um guardião novo pode estar nele.
        self._released = False

    # --- vida -----------------------------------------------------------------------------

    async def run(self) -> None:
        self._stop = asyncio.Event()
        if self.sock.exists():
            if _answers(self.sock):
                log(f"outro guardião já atende em {self.sock}; saindo")
                return
            with suppress(OSError):
                self.sock.unlink()
        self.sock.parent.mkdir(parents=True, exist_ok=True)
        old_umask = os.umask(0o177)
        try:
            self._server = await asyncio.start_unix_server(self._handle, path=str(self.sock), limit=MAX_BODY)
        finally:
            os.umask(old_umask)
        os.chmod(self.sock, 0o600)
        loop = asyncio.get_running_loop()
        for sig in (signal.SIGTERM, signal.SIGINT):
            loop.add_signal_handler(sig, self._stop.set)
        loop.add_signal_handler(signal.SIGHUP, lambda: None)
        log(f"guardião {self.code} (protocolo {PROTOCOLO}) em {self.sock}, pid {os.getpid()}")
        sweeper = asyncio.create_task(self._sweep())
        try:
            await self._stop.wait()
        finally:
            sweeper.cancel()
            await self._shutdown()

    async def _shutdown(self) -> None:
        if self._server is not None:
            self._server.close()
        if not self._released:
            with suppress(OSError):
                self.sock.unlink()
        alive = [t for t in self.terminals.values() if t.pty.alive]
        await asyncio.gather(*(t.pty.terminate() for t in alive), return_exceptions=True)
        if self.client is not None:
            self._drop_client(self.client)
        log(f"guardião saiu ({len(alive)} terminal(is) encerrado(s))")

    async def _sweep(self) -> None:
        """Avisa quando o programa de um terminal liga ou desliga o modo cru (o núcleo espera por ele
        para entregar a mensagem da barra) e sai quando fica sem núcleo e sem terminal."""
        while True:
            await asyncio.sleep(RAW_SWEEP)
            if self.client is not None:
                for term in list(self.terminals.values()):
                    self._check_raw(term)
            if self.client is None and not self.terminals and time.monotonic() - self.idle_since > IDLE_EXIT:
                log("sem núcleo e sem terminais há muito tempo; saindo")
                assert self._stop is not None
                self._stop.set()
                return

    def _check_raw(self, term: Terminal) -> None:
        raw = term.pty.input_raw
        if raw != term.cru:
            term.cru = raw
            self._send({"t": "estado", "id": term.id, "cru": raw})

    # --- ligação com o núcleo ---------------------------------------------------------------

    async def _handle(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        try:
            first = await asyncio.wait_for(read_frame(reader), 10)
        except (asyncio.TimeoutError, FrameError, ValueError):
            first = None
        if first is None:
            writer.close()
            return
        header, _ = first
        if header.get("t") != "ola" or not isinstance(header.get("chave"), str) or not secrets.compare_digest(header["chave"], self.key):
            writer.write(encode({"t": "erro", "erro": "chave errada"}))
            with suppress(ConnectionError):
                await writer.drain()
            writer.close()
            return
        if self.client is not None:
            previous = self.client
            self._write(previous, {"t": "substituido"})
            self._drop_client(previous)
        client = Client(writer)
        self.client = client
        self._write(client, {
            "t": "ola",
            "protocolo": PROTOCOLO,
            "codigo": self.code,
            "pid": os.getpid(),
            "desde": self.started,
            "terminais": [t.state() for t in self.terminals.values()],
        })  # fmt: skip
        for term in self.terminals.values():
            term.cru = term.pty.input_raw
            self._attach(client, term)
        self._write(client, {"t": "pronto"})
        try:
            while not client.closed:
                try:
                    frame = await read_frame(reader)
                except (FrameError, ValueError):
                    break
                if frame is None:
                    break
                self._dispatch(client, *frame)
        finally:
            if self.client is client:
                self._drop_client(client)

    def _attach(self, client: Client, term: Terminal) -> None:
        backlog, queue = term.pty.subscribe()
        self._write(client, {"t": "historico", "id": term.id}, backlog)
        task = asyncio.create_task(self._forward(client, term, queue))
        client.forwards[term.id] = (task, queue)

    async def _forward(self, client: Client, term: Terminal, queue: asyncio.Queue) -> None:
        while not client.closed:
            chunk = await queue.get()
            if chunk is None:
                self._write(client, {"t": "saiu", "id": term.id, "codigo": term.pty.exit_code})
                return
            self._write(client, {"t": "saida", "id": term.id}, chunk)
            if not term.cru:
                self._check_raw(term)

    def _drop_client(self, client: Client) -> None:
        if client.closed:
            return
        client.closed = True
        for term_id, (task, queue) in client.forwards.items():
            task.cancel()
            term = self.terminals.get(term_id)
            if term is not None:
                term.pty.unsubscribe(queue)
        client.forwards.clear()
        with suppress(Exception):
            client.writer.close()
        if self.client is client:
            self.client = None
            self.idle_since = time.monotonic()

    def _write(self, client: Client, header: dict, body: bytes = b"") -> None:
        if client.closed:
            return
        transport = client.writer.transport
        if transport.is_closing():
            self._drop_client(client)
            return
        client.writer.write(encode(header, body))
        if transport.get_write_buffer_size() > MAX_PENDING_TO_CLIENT:
            log("o núcleo parou de ler; a ligação cai e ele pega o histórico de novo ao religar")
            self._drop_client(client)

    def _send(self, header: dict, body: bytes = b"") -> None:
        if self.client is not None:
            self._write(self.client, header, body)

    def _spawn(self, coro) -> None:
        task = asyncio.create_task(coro)
        self._tasks.add(task)
        task.add_done_callback(self._tasks.discard)

    # --- mensagens --------------------------------------------------------------------------

    def _dispatch(self, client: Client, header: dict, body: bytes) -> None:
        kind = header.get("t")
        handler = getattr(self, f"_on_{kind}", None) if isinstance(kind, str) and kind.isidentifier() else None
        if handler is None:
            self._write(client, {"t": "erro", "erro": "desconhecido", "t_pedido": kind})
            return
        try:
            handler(client, header, body)
        except (KeyError, TypeError, ValueError) as exc:
            self._write(client, {"t": "erro", "erro": f"mensagem inválida: {exc}", "id": header.get("id"), "t_pedido": kind})

    def _term(self, header: dict) -> Terminal | None:
        return self.terminals.get(str(header.get("id") or ""))

    def _on_abrir(self, client: Client, header: dict, _body: bytes) -> None:
        term_id = str(header["id"])
        current = self.terminals.get(term_id)
        if current is not None and current.pty.alive:
            self._write(client, {"t": "erro", "erro": "já existe um terminal vivo com esse id", "id": term_id, "t_pedido": "abrir"})
            return
        argv = [str(a) for a in header["argv"]]
        env = {str(k): str(v) for k, v in dict(header.get("env") or {}).items()}
        pty = PtySession(argv, str(header["cwd"]), env, int(header.get("cols") or 120), int(header.get("rows") or 32))
        try:
            pty.start()
        except OSError as exc:
            self._write(client, {"t": "erro", "erro": str(exc), "id": term_id, "t_pedido": "abrir"})
            return
        if current is not None:
            self._detach(term_id)
        term = Terminal(term_id, pty, dict(header.get("meta") or {}))
        self.terminals[term_id] = term
        self._write(client, {"t": "aberto", "id": term_id, "pid": pty.pid})
        self._attach(client, term)

    def _detach(self, term_id: str) -> None:
        if self.client is not None:
            forward = self.client.forwards.pop(term_id, None)
            if forward is not None:
                forward[0].cancel()
                term = self.terminals.get(term_id)
                if term is not None:
                    term.pty.unsubscribe(forward[1])
        self.terminals.pop(term_id, None)
        if not self.terminals:
            self.idle_since = time.monotonic()

    def _on_escrever(self, _client: Client, header: dict, body: bytes) -> None:
        term = self._term(header)
        if term is not None:
            term.pty.write(body)

    def _on_entregar(self, client: Client, header: dict, body: bytes) -> None:
        term = self._term(header)
        item = str(header.get("item") or "")
        if term is None:
            self._write(client, {"t": "entregue", "id": header.get("id"), "item": item, "enter": False})
            return
        # A partir daqui a mensagem é do guardião: sai da fila agora, para o núcleo seguinte não
        # entregar de novo, e o Enter sai mesmo que o núcleo reinicie no meio.
        term.fila = [i for i in term.fila if i.get("id") != item]

        async def deliver() -> None:
            entered = await term.pty.deliver(body, bool(header.get("enter")), float(header.get("pausa") or 0))
            self._send({"t": "entregue", "id": term.id, "item": item, "enter": entered})

        self._spawn(deliver())

    def _on_esvaziar(self, _client: Client, header: dict, _body: bytes) -> None:
        term = self._term(header)
        request = header.get("pedido")

        async def drain() -> None:
            ok = await term.pty.drain(float(header.get("prazo") or 30)) if term is not None else True
            self._send({"t": "esvaziado", "pedido": request, "ok": ok})

        self._spawn(drain())

    def _on_tamanho(self, _client: Client, header: dict, _body: bytes) -> None:
        term = self._term(header)
        if term is not None:
            term.pty.resize(int(header["cols"]), int(header["rows"]))

    def _on_pausar(self, _client: Client, header: dict, _body: bytes) -> None:
        term = self._term(header)
        if term is not None and not term.pty.pause() and not term.pty.paused:
            self._send({"t": "estado", "id": term.id, "pausado": False})  # não parou: o núcleo desmarca

    def _on_continuar(self, _client: Client, header: dict, _body: bytes) -> None:
        term = self._term(header)
        if term is not None:
            term.pty.resume()

    def _on_encerrar(self, _client: Client, header: dict, _body: bytes) -> None:
        term = self._term(header)
        if term is not None:
            self._spawn(term.pty.terminate(float(header.get("prazo") or 1.0)))

    def _on_esquecer(self, _client: Client, header: dict, _body: bytes) -> None:
        term = self._term(header)
        if term is not None and not term.pty.alive:
            self._detach(term.id)

    def _on_meta(self, _client: Client, header: dict, _body: bytes) -> None:
        term = self._term(header)
        if term is not None and isinstance(header.get("meta"), dict):
            term.meta = header["meta"]

    def _on_fila_mais(self, _client: Client, header: dict, _body: bytes) -> None:
        term = self._term(header)
        item = header.get("item")
        if term is not None and isinstance(item, dict) and item.get("id"):
            term.fila.append(item)

    def _on_fila_menos(self, _client: Client, header: dict, _body: bytes) -> None:
        term = self._term(header)
        if term is not None:
            term.fila = [i for i in term.fila if i.get("id") != header.get("item")]

    def _on_soltar(self, client: Client, _header: dict, _body: bytes) -> None:
        log(f"núcleo soltou ({sum(1 for t in self.terminals.values() if t.pty.alive)} terminal(is) vivo(s) seguem)")
        self._drop_client(client)

    def _on_sair(self, client: Client, header: dict, _body: bytes) -> None:
        alive = sum(1 for t in self.terminals.values() if t.pty.alive)
        if alive and not header.get("forcar"):
            self._write(client, {"t": "erro", "erro": "há terminais abertos", "vivos": alive, "t_pedido": "sair"})
            return
        if self._server is not None:
            self._server.close()  # ninguém mais liga neste
        with suppress(OSError):
            self.sock.unlink()
        self._released = True
        self._write(client, {"t": "saindo"})
        assert self._stop is not None
        self._stop.set()

    def _on_ping(self, client: Client, header: dict, _body: bytes) -> None:
        self._write(client, {"t": "pong", "pedido": header.get("pedido")})


def _answers(path: Path) -> bool:
    """Alguém atende neste socket (outro guardião vivo)?"""
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as probe:
        probe.settimeout(1.0)
        try:
            probe.connect(str(path))
        except OSError:
            return False
    return True


def log(message: str) -> None:
    print(f"{time.strftime('%Y-%m-%d %H:%M:%S')} guardião: {message}", flush=True)


def main(argv: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(prog="python -m harness_core.guardiao", description="Guardião dos terminais da MÊTIS")
    parser.add_argument("--home", required=True, help="pasta da MÊTIS (HARNESS_HOME)")
    parser.add_argument("--pasta", help="pasta do código (só para o instalar.sh achar a cópia em uso)")
    args = parser.parse_args(argv)
    home = Path(args.home).expanduser()
    try:
        key = key_path(home).read_text(encoding="utf-8").strip()
    except OSError:
        sys.exit("guardião: sem a chave em " + str(key_path(home)))
    if not key:
        sys.exit("guardião: chave vazia")
    asyncio.run(Guardian(home, key).run())


if __name__ == "__main__":
    main()
