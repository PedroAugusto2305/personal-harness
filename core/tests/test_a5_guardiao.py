"""A5 (v1.18.0): o guardião dos terminais segura os PTYs e o núcleo reinicia sem derrubar ninguém.

Cada `asyncio.run` faz o papel de um núcleo: quando ele acaba, o loop morre como morreria o processo.
O guardião é um processo de verdade (`python -m harness_core.guardiao`), subido pelo próprio cliente.
"""

from __future__ import annotations

import asyncio
import dataclasses
import json
import os
import socket
import subprocess
import sys
import time
from pathlib import Path

import httpx
import pytest
from fastapi.testclient import TestClient

from harness_core import guardiao, guardiao_cliente
from harness_core.app import create_app
from harness_core.guardiao_cliente import GuardiaoCliente, PtyRemota
from harness_core.kanban_auto import INTERRUPTED, AutoQueue
from harness_core.pty_session import SCROLLBACK_BYTES
from harness_core.sessions import Session, SessionManager, child_env

from .conftest import TOKEN

AUTH = {"X-Harness-Token": TOKEN}
FAKE_CLI = str(Path(__file__).with_name("cli_falsa.py"))


# --- apoio -------------------------------------------------------------------------------------


@pytest.fixture
def home(settings):
    """A pasta do núcleo; no fim, o guardião dela sai (com o que tiver aberto)."""
    settings.home.mkdir(parents=True, exist_ok=True)
    yield settings.home
    _stop_guardian(settings.home)


def _stop_guardian(home: Path) -> None:
    path = guardiao.socket_path(home)
    try:
        key = guardiao.key_path(home).read_text(encoding="utf-8").strip()
    except OSError:
        return
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as sock:
        sock.settimeout(5)
        try:
            sock.connect(str(path))
            sock.sendall(guardiao.encode({"t": "ola", "protocolo": guardiao.PROTOCOLO, "chave": key}))
            sock.sendall(guardiao.encode({"t": "sair", "forcar": True}))
            while sock.recv(1 << 20):
                pass
        except OSError:
            pass


def _manager(settings) -> SessionManager:
    manager = SessionManager(settings)
    manager.guardiao = GuardiaoCliente(settings.home)
    manager.guardiao.on_adotar = manager.adopt
    return manager


async def _attach(settings) -> SessionManager:
    """Um núcleo que sobe: liga ao guardião e religa os terminais vivos."""
    manager = _manager(settings)
    manager.guardiao.conectar()
    assert await manager.guardiao.esperar_pronto()
    return manager


def _agent(manager: SessionManager, out: Path, wait: float, menu: bool = False, kind: str = "claude") -> Session:
    """Como o `_agent` do test_v180_terminal, mas com o terminal no guardião."""
    argv = [sys.executable, FAKE_CLI, str(out), str(wait)] + (["menu"] if menu else [])
    session_id = f"s{time.monotonic_ns() % 10**9}"
    pty = manager._new_pty(session_id, argv, "/tmp", dict(os.environ), 120, 32)
    assert isinstance(pty, PtyRemota)
    session = Session(id=session_id, kind=kind, title="Agente", cwd="/tmp", created_at=time.time(), pty=pty)
    manager.sessions[session.id] = session
    pty.meta = manager.meta(session)
    pty.start()
    return session


def _scripted(manager: SessionManager, script: str) -> Session:
    session_id = f"t{time.monotonic_ns() % 10**9}"
    pty = manager._new_pty(session_id, ["/bin/sh", "-c", script], "/tmp", dict(os.environ), 100, 30)
    session = Session(id=session_id, kind="shell", title="Trabalho", cwd="/tmp", created_at=time.time(), pty=pty, status="working")
    manager.sessions[session_id] = session
    pty.meta = manager.meta(session)
    pty.start()
    return session


async def _until(predicate, timeout: float = 15.0, step: float = 0.05) -> bool:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if predicate():
            return True
        await asyncio.sleep(step)
    return predicate()


async def _file_until(path: Path, want: bytes, timeout: float = 20.0) -> bytes:
    await _until(lambda: path.exists() and len(path.read_bytes()) >= len(want), timeout)
    return path.read_bytes() if path.exists() else b""


def _pasted(text: str) -> bytes:
    return b"\x1b[200~" + text.replace("\n", "\r").encode() + b"\x1b[201~" + b"\r"


def _message(lines: int) -> str:
    return "".join(f"linha {i:05d} com acentuação e emoji 🚀 " + "x" * 40 + "\n" for i in range(lines))


def _alive(pid: int | None) -> bool:
    if not pid:
        return False
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    # Zumbi ainda responde ao kill 0: confere no ps.
    state = subprocess.run(["ps", "-o", "stat=", "-p", str(pid)], capture_output=True, text=True).stdout.strip()
    return bool(state) and not state.startswith("Z")


# --- protocolo ---------------------------------------------------------------------------------


def test_frames_survive_arriving_byte_by_byte():
    frames = [({"t": "saida", "id": "a"}, b"\x00\x1b[?2004h\xff" * 100), ({"t": "pronto"}, b""), ({"t": "estado", "id": "a", "cru": True}, b"")]
    raw = b"".join(guardiao.encode(h, b) for h, b in frames)
    decoder = guardiao.Decoder()
    got = []
    for i in range(len(raw)):
        got.extend(decoder.feed(raw[i : i + 1]))
    assert got == frames


def test_socket_path_stays_under_the_macos_limit(tmp_path):
    deep = tmp_path / ("pasta-com-nome-comprido-" * 8)
    path = guardiao.socket_path(deep)
    assert len(str(path).encode()) <= guardiao.SOCKET_PATH_MAX
    assert guardiao.socket_path(deep) == path  # sempre o mesmo para a mesma pasta
    assert guardiao.socket_path(Path("/Users/x/.harness")) == Path("/Users/x/.harness/guardiao.sock")


def test_guardian_refuses_a_wrong_key_and_unknown_messages(home):
    async def scenario() -> tuple[dict, dict]:
        client = GuardiaoCliente(home)
        client.conectar()  # sobe o guardião e cria a chave
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as sock:
            sock.settimeout(5)
            sock.connect(str(client.sock_path))
            sock.sendall(guardiao.encode({"t": "ola", "protocolo": 1, "chave": "errada"}))
            refused = guardiao.Decoder().feed(sock.recv(1 << 16))[0][0]
        answer = await client.pedir({"t": "nao-existe"}, 0.5)  # sem resposta com pedido: só o erro
        assert answer is None
        pong = await client.pedir({"t": "ping"}, 5)
        client.soltar()
        return refused, pong

    refused, pong = asyncio.run(scenario())
    assert refused == {"t": "erro", "erro": "chave errada"}
    assert pong and pong["t"] == "pong"


# --- reiniciar com agentes trabalhando ------------------------------------------------------------


def test_agents_keep_working_across_a_core_restart_and_the_screen_relinks(settings, home):
    script = "printf '\\033[?2004h\\r\\n'; i=0; while [ $i -lt 80 ]; do echo tick-$i; i=$((i+1)); sleep 0.1; done; sleep 30"

    async def first_core() -> tuple[str, int]:
        manager = _manager(settings)
        session = _scripted(manager, script)
        assert await _until(lambda: b"tick-5\r\n" in session.pty._buffer)
        session.atencao = "pergunta"  # algo que só o núcleo sabe: tem de voltar igual
        assert manager.detach() == 1
        return session.id, session.pty.pid

    session_id, pid = asyncio.run(first_core())
    time.sleep(1.5)  # o núcleo fora do ar; o terminal segue no guardião

    async def second_core() -> tuple[dict, bytes, bytes, bool]:
        manager = await _attach(settings)
        session = manager.get(session_id)
        assert session is not None
        backlog, queue = session.pty.subscribe()  # a janela que religa
        later = bytearray()
        deadline = time.monotonic() + 10
        while b"tick-79" not in later and time.monotonic() < deadline:
            try:
                later.extend(await asyncio.wait_for(queue.get(), 1) or b"")
            except asyncio.TimeoutError:
                pass
        modes = session.pty.modes.get(2004)
        info = session.to_dict()
        await manager.close(session_id)
        return info, backlog, bytes(later), modes

    info, backlog, later, paste_mode = asyncio.run(second_core())
    assert info["id"] == session_id and info["pid"] == pid
    assert info["title"] == "Trabalho" and info["status"] == "working" and info["atencao"] == "pergunta"
    # O que saiu com o núcleo fora do ar está no histórico que a janela recebe ao religar...
    assert b"tick-5\r\n" in backlog and b"tick-12\r\n" in backlog
    # ...e o que sai depois chega ao vivo, sem buraco nem repetição.
    text = (backlog + later).decode()
    ticks = [int(line[5:]) for line in text.split("\r\n") if line.startswith("tick-")]
    assert ticks == list(range(80))
    assert paste_mode is True  # os modos vêm junto com o histórico


def test_a_terminal_that_exits_while_the_core_is_down_comes_back_as_exited(settings, home):
    async def first_core() -> str:
        manager = _manager(settings)
        session = _scripted(manager, "sleep 0.5; echo fim; exit 7")
        manager.detach()
        return session.id

    session_id = asyncio.run(first_core())
    time.sleep(1.5)

    async def second_core() -> tuple[str, int | None, bytes]:
        manager = await _attach(settings)
        session = manager.get(session_id)
        await asyncio.sleep(0.3)
        backlog, _ = session.pty.subscribe()
        result = (session.status, session.exit_code, backlog)
        manager.forget(session_id)
        return result

    status, code, backlog = asyncio.run(second_core())
    assert status == "exited" and code == 7 and b"fim" in backlog


def test_long_backlog_and_its_modes_come_back_after_restart(settings, home, tmp_path):
    script = tmp_path / "muito.sh"
    script.write_text("printf '\\033[?2004h\\033[?1h'\nhead -c 3000000 /dev/zero | tr '\\0' 'a' | fold -w 100\necho FIM-DO-TEXTO\nsleep 30\n")

    async def first_core() -> str:
        manager = _manager(settings)
        session = _scripted(manager, f"/bin/sh {script}")
        manager.detach()  # o texto todo sai com o núcleo fora do ar
        return session.id

    session_id = asyncio.run(first_core())
    time.sleep(3)

    async def second_core() -> tuple[bytes, bool, bool]:
        manager = await _attach(settings)
        session = manager.get(session_id)
        assert await _until(lambda: b"FIM-DO-TEXTO" in session.pty._buffer, 20)
        backlog, _ = session.pty.subscribe()
        result = (backlog, session.pty.modes.get(2004), session.pty.modes.get(1))
        await manager.close(session_id)
        return result

    backlog, paste, cursor = asyncio.run(second_core())
    assert len(backlog) <= SCROLLBACK_BYTES + 64
    assert backlog.startswith(b"\x1b[?1h\x1b[?2004h")  # a marca da colagem já tinha saído do histórico
    assert b"FIM-DO-TEXTO" in backlog
    assert paste and cursor


# --- a mensagem da barra ------------------------------------------------------------------------


def test_bar_messages_through_the_guardian_arrive_whole_and_in_order(settings, home, tmp_path):
    out = tmp_path / "recebido.bin"
    first, second = _message(4000), "segunda mensagem"  # uns 350 KB com a CLI lendo devagar

    async def scenario() -> bytes:
        manager = _manager(settings)
        session = _agent(manager, out, wait=1.0)
        assert manager.send_text(session.id, first)  # chega antes de a CLI ficar pronta
        assert manager.send_text(session.id, second)
        got = await _file_until(out, _pasted(first) + _pasted(second), 40)
        await manager.close(session.id)
        return got

    assert asyncio.run(scenario()) == _pasted(first) + _pasted(second)


def test_message_waiting_for_a_menu_is_not_lost_when_the_core_restarts(settings, home, tmp_path):
    out = tmp_path / "recebido.bin"

    async def first_core() -> tuple[str, bytes]:
        manager = _manager(settings)
        session = _agent(manager, out, wait=0.2, menu=True)
        manager.note_menu(session.id, 1, True)  # a janela vê o menu: a mensagem espera
        manager.send_text(session.id, "mensagem que espera")
        await asyncio.sleep(1.5)
        during = out.read_bytes() if out.exists() else b""
        session.pronta = True
        manager.detach()  # o núcleo reinicia com a mensagem na fila
        return session.id, during

    session_id, during = asyncio.run(first_core())
    assert during == b""

    async def second_core() -> bytes:
        manager = await _attach(settings)
        got = await _file_until(out, _pasted("mensagem que espera"))
        await asyncio.sleep(1.0)  # e não chega de novo
        got = out.read_bytes()
        await manager.close(session_id)
        return got

    assert asyncio.run(second_core()) == _pasted("mensagem que espera")


def test_enter_still_goes_out_when_the_core_stops_in_the_middle_of_a_delivery(settings, home, tmp_path):
    out = tmp_path / "recebido.bin"
    text = _message(4000)

    async def first_core() -> str:
        manager = _manager(settings)
        session = _agent(manager, out, wait=0.2)
        session.pronta = True
        assert await _until(lambda: session.pty.input_raw and session.pty.modes.get(2004))
        manager.send_text(session.id, text)
        await asyncio.sleep(0.3)  # a colagem já está no guardião, o Enter ainda não saiu
        manager.detach()
        return session.id

    session_id = asyncio.run(first_core())

    async def second_core() -> bytes:
        manager = await _attach(settings)
        got = await _file_until(out, _pasted(text), 40)
        await asyncio.sleep(1.0)
        got = out.read_bytes()
        await manager.close(session_id)
        return got

    assert asyncio.run(second_core()) == _pasted(text)  # inteira, com o Enter, uma vez só


# --- troca do guardião --------------------------------------------------------------------------


def test_new_guardian_version_waits_for_the_last_terminal_to_close(settings, home, monkeypatch):
    async def first_core() -> tuple[str, int]:
        manager = _manager(settings)
        session = _scripted(manager, "sleep 60")
        await asyncio.sleep(0.3)
        pid = manager.guardiao.info["pid"]
        manager.detach()
        return session.id, pid

    session_id, old_pid = asyncio.run(first_core())
    monkeypatch.setattr(guardiao_cliente.guardiao, "codigo", lambda: "versao-nova")

    async def second_core() -> tuple[int, bool, int, bool]:
        manager = await _attach(settings)
        kept_pid, pending = manager.guardiao.info["pid"], manager.guardiao.troca_pendente
        assert manager.get(session_id).pty.alive  # o terminal aberto segura a versão antiga
        await manager.close(session_id)  # o último terminal fechou: a troca acontece
        assert await _until(lambda: not _alive(old_pid), 10)
        fresh = manager.create("shell", "/tmp")
        new_pid = manager.guardiao.info["pid"]
        await manager.close(fresh.id)
        return kept_pid, pending, new_pid, isinstance(fresh.pty, PtyRemota)

    kept_pid, pending, new_pid, remote = asyncio.run(second_core())
    assert kept_pid == old_pid and pending
    assert new_pid != old_pid and remote


def test_new_guardian_version_without_open_terminals_swaps_right_away(settings, home, monkeypatch):
    async def first_core() -> int:
        client = GuardiaoCliente(home)
        client.conectar()
        pid = client.info["pid"]
        client.soltar()
        return pid

    old_pid = asyncio.run(first_core())
    monkeypatch.setattr(guardiao_cliente.guardiao, "codigo", lambda: "versao-nova")

    async def second_core() -> int:
        client = GuardiaoCliente(home)
        client.conectar()
        pid = client.info["pid"]
        client.soltar()
        return pid

    assert asyncio.run(second_core()) != old_pid
    deadline = time.monotonic() + 10
    while _alive(old_pid) and time.monotonic() < deadline:
        time.sleep(0.05)
    assert not _alive(old_pid)


# --- o núcleo inteiro: reiniciar pela janela e desligar de vez -----------------------------------


def _app(settings, accounts):
    return create_app(dataclasses.replace(settings, guardiao=True), accounts=accounts, poll_codex=False, poll_ports=False, run_scheduler=False)


def test_restart_from_the_window_keeps_terminals_and_shutdown_closes_them(settings, accounts, home, monkeypatch):
    monkeypatch.setenv("SHELL", "/bin/sh")
    exits: list[int] = []

    def app():
        made = _app(settings, accounts)
        made.state.exit_process = lambda: exits.append(1)  # o teste é o processo: não sai
        return made

    with TestClient(app()) as client:
        created = client.post("/sessions", json={"kind": "shell", "cwd": "/tmp"}, headers=AUTH).json()
        first = client.get("/sistema/guardiao", headers=AUTH).json()
        # A janela de hoje reinicia assim: guarda as sessões e desliga o núcleo.
        assert client.post("/sistema/reabrir/guardar", headers=AUTH).json()["guardadas"] == 1
        stop = client.post("/desligar", headers=AUTH).json()
        assert stop["terminais"] == "manter" and stop["seguem"] == 1
    assert first["ativo"] and first["ligado"] and first["vivos"] == 1

    with TestClient(app()) as client:
        sessions = client.get("/sessions", headers=AUTH).json()
        # O terminal voltou com o mesmo id e o mesmo processo; o A2 não abriu outro por cima.
        assert [s["id"] for s in sessions] == [created["id"]]
        assert sessions[0]["pid"] == created["pid"] and sessions[0]["status"] != "exited"
        with client.websocket_connect(f"/sessions/{created['id']}/pty?token={TOKEN}") as ws:
            ws.send_text(json.dumps({"type": "input", "data": "echo religado-$((40+4))\n"}))
            seen = b""
            deadline = time.time() + 8
            while b"religado-44" not in seen and time.time() < deadline:
                seen += ws.receive_bytes()
            assert b"religado-44" in seen
        guardian_pid = client.get("/sistema/guardiao", headers=AUTH).json()["pid"]
        stop = client.post("/desligar", headers=AUTH).json()  # sem guardar antes: é desligar de vez
        assert stop["terminais"] == "fechar"
    assert not _alive(created["pid"])
    time.sleep(0.5)
    assert not _alive(guardian_pid)  # sem terminal nenhum, o guardião sai junto


def test_relay_finds_the_core_that_came_back_after_a_restart(settings, accounts, home, monkeypatch, statusline_payload):
    import threading

    import uvicorn

    monkeypatch.setenv("SHELL", "/bin/sh")
    app = _app(settings, accounts)
    server = uvicorn.Server(uvicorn.Config(app, host=settings.host, port=settings.port, log_level="warning"))
    thread = threading.Thread(target=server.run, daemon=True)
    thread.start()
    try:
        assert any(server.started or time.sleep(0.05) for _ in range(100))
        with httpx.Client(base_url=settings.url, headers=AUTH) as http:
            session_id = http.post("/sessions", json={"kind": "shell", "cwd": "/tmp"}).json()["id"]
            # O terminal nasceu num núcleo de antes: o token e o endereço do ambiente dele não valem mais.
            env = {**child_env(dataclasses.replace(settings, token="token-velho", port=1), session_id), "PATH": "/usr/bin:/bin"}
            hook = subprocess.run(["/bin/sh", str(settings.relay_path), "hook", "Stop"], input="{}", env=env, capture_output=True, text=True, timeout=30)
            assert hook.returncode == 0
            session = next(s for s in http.get("/sessions").json() if s["id"] == session_id)
            assert session["atencao"] == "terminou"
            http.delete(f"/sessions/{session_id}")
    finally:
        server.should_exit = True
        thread.join(timeout=10)
    assert (settings.home / "nucleo.env").stat().st_mode & 0o777 == 0o600


# --- coluna Auto ---------------------------------------------------------------------------------


def test_auto_task_whose_terminal_survived_goes_back_to_running(tmp_path):
    path = tmp_path / "kanban-auto.json"
    items = [
        {"id": "a", "projeto": "P", "tarefa": "t1", "texto": "x", "criado": 1.0, "status": "rodando", "sessao": "viva"},
        {"id": "b", "projeto": "P", "tarefa": "t2", "texto": "x", "criado": 1.0, "status": "rodando", "sessao": "morta"},
    ]
    path.write_text(json.dumps({"limite": 2, "itens": items}), encoding="utf-8")
    queue = AutoQueue(path, start=None, move=lambda *a: None, publish=lambda e: None)  # type: ignore[arg-type]
    assert [i.status for i in queue.items] == ["erro", "erro"]
    assert queue.resume_running({"viva"}) == 1
    by_id = {i.id: i for i in queue.items}
    assert by_id["a"].status == "rodando" and by_id["a"].erro == ""
    assert by_id["b"].status == "erro" and by_id["b"].erro == INTERRUPTED
    assert json.loads(path.read_text(encoding="utf-8"))["itens"][0]["status"] == "rodando"


def test_without_the_guardian_terminals_open_in_the_core_as_before(settings):
    async def scenario() -> bool:
        manager = SessionManager(settings)  # settings.guardiao é False nos testes
        session = manager.create("shell", "/tmp")
        local = not isinstance(session.pty, PtyRemota)
        await manager.close(session.id)
        return local

    assert asyncio.run(scenario())

