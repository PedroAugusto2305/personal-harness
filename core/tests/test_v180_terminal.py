"""v1.8.0: o terminal estável e sem perda do texto enviado.

Os casos vêm da reprodução com o Claude 2.1.334 e o Codex 0.154: texto que chega antes de a CLI
ligar o modo cru (cortado em 1024 bytes ou descartado), mensagem que cai num menu de abertura,
duas mensagens seguidas, colagem grande com a CLI lendo devagar, a marca da colagem que saía do
histórico de 2 MB e a conexão do terminal que caía com uma mensagem estranha.
"""

import asyncio
import json
import os
import sys
import time
from pathlib import Path

from harness_core.pty_session import SCROLLBACK_BYTES, ModeTracker, PtySession
from harness_core.sessions import Session, SessionManager

from .conftest import TOKEN
from .test_api import AUTH, client  # noqa: F401  (fixture)

FAKE_CLI = str(Path(__file__).with_name("cli_falsa.py"))


def _agent(manager: SessionManager, out: Path, wait: float, menu: bool = False, kind: str = "claude", extra: tuple[str, ...] = ()) -> Session:
    argv = [sys.executable, FAKE_CLI, str(out), str(wait)] + (["menu"] if menu else []) + list(extra)
    pty = PtySession(argv, cwd="/tmp", env=dict(os.environ))
    session = Session(id=f"s{time.monotonic_ns()}", kind=kind, title="Agente", cwd="/tmp", created_at=time.time(), pty=pty)
    manager.sessions[session.id] = session
    pty.start()
    return session


async def _until(path: Path, want: bytes, timeout: float = 15.0) -> bytes:
    deadline = time.monotonic() + timeout
    got = b""
    while time.monotonic() < deadline:
        got = path.read_bytes() if path.exists() else b""
        if len(got) >= len(want):
            break
        await asyncio.sleep(0.05)
    return got


def _pasted(text: str) -> bytes:
    return b"\x1b[200~" + text.replace("\n", "\r").encode() + b"\x1b[201~" + b"\r"


def _message(lines: int) -> str:
    return "".join(f"linha {i:05d} com acentuação e emoji 🚀 " + "x" * 40 + "\n" for i in range(lines))


def test_mode_tracker_follows_split_sequences_and_rebuilds_them():
    tracker = ModeTracker()
    tracker.feed(b"texto \x1b[?20")
    tracker.feed(b"04h mais \x1b")
    tracker.feed(b"[?1;25l fim")
    assert tracker.get(2004) is True and tracker.get(1) is False and tracker.get(25) is False
    assert tracker.preamble() == b"\x1b[?25l\x1b[?2004h"
    tracker.feed(b"\x1b[?2004l\x1b[?25h")
    assert tracker.preamble() == b""


def test_window_that_connects_late_still_knows_about_bracketed_paste(tmp_path):
    # O Codex liga a colagem uma vez, ao abrir. Com mais de 2 MB de saída depois, a marca saía do
    # histórico e a janela que se ligava colava sem as marcas.
    script = tmp_path / "muito.sh"
    script.write_text("printf '\\033[?2004h\\033[?1h'\nhead -c 3000000 /dev/zero | tr '\\0' 'a' | fold -w 100\nsleep 5\n")

    async def scenario() -> bytes:
        session = PtySession(["/bin/sh", str(script)], cwd="/tmp", env=dict(os.environ))
        session.start()
        deadline = time.monotonic() + 20
        while session.modes.get(2004) and len(session._buffer) < SCROLLBACK_BYTES * 7 // 8 and time.monotonic() < deadline:
            await asyncio.sleep(0.05)
        await asyncio.sleep(1.0)
        backlog, _ = session.subscribe()
        await session.terminate()
        return backlog

    backlog = asyncio.run(scenario())
    assert len(backlog) <= SCROLLBACK_BYTES + 64
    assert b"\x1b[?2004h" not in backlog[64:]  # a marca original já saiu do histórico...
    assert backlog.startswith(b"\x1b[?1h\x1b[?2004h")  # ...e volta na frente dele


def test_message_sent_while_the_cli_is_still_opening_arrives_whole(settings, tmp_path):
    # Antes, a 0,4 s o Claude ainda não tinha ligado a colagem: a mensagem ficava parada na caixa,
    # sem o Enter; e no modo cozido o macOS cortava a linha em 1024 bytes.
    out = tmp_path / "recebido.bin"
    text = _message(60)

    async def scenario() -> bytes:
        manager = SessionManager(settings)
        session = _agent(manager, out, wait=1.2)
        assert manager.send_text(session.id, text)
        got = await _until(out, _pasted(text))
        await session.pty.terminate()
        return got

    assert asyncio.run(scenario()) == _pasted(text)


def test_long_paste_reaches_a_slow_cli_before_the_enter(settings, tmp_path):
    out = tmp_path / "recebido.bin"
    text = _message(4000)  # uns 350 KB: o PTY enche e a escrita espera a CLI ler

    async def scenario() -> bytes:
        manager = SessionManager(settings)
        session = _agent(manager, out, wait=0.2)
        assert manager.send_text(session.id, text)
        got = await _until(out, _pasted(text), timeout=30)
        await session.pty.terminate()
        return got

    got = asyncio.run(scenario())
    assert len(got) == len(_pasted(text)) and got == _pasted(text)


def test_two_messages_in_a_row_arrive_one_after_the_other(settings, tmp_path):
    # Com o Enter num setTimeout da janela, duas mensagens seguidas podiam virar colagem, colagem,
    # Enter, Enter: uma mensagem só com as duas, e um Enter vazio.
    out = tmp_path / "recebido.bin"
    first, second = "primeira mensagem\ncom duas linhas", "segunda mensagem"

    async def scenario() -> bytes:
        manager = SessionManager(settings)
        session = _agent(manager, out, wait=0.3)
        manager.send_text(session.id, first)
        manager.send_text(session.id, second)
        got = await _until(out, _pasted(first) + _pasted(second))
        await session.pty.terminate()
        return got

    assert asyncio.run(scenario()) == _pasted(first) + _pasted(second)


def test_message_waits_for_the_menu_on_screen_to_close(settings, tmp_path):
    # O Enter da mensagem escolhia a opção marcada ("No, exit" do Claude, "Update now" do Codex) e
    # as letras viravam teclas do menu (o "t" da revisão de hooks do Codex confia em todos).
    out = tmp_path / "recebido.bin"

    async def scenario() -> tuple[bytes, bytes]:
        manager = SessionManager(settings)
        session = _agent(manager, out, wait=0.2, menu=True)
        manager.note_menu(session.id, 1, True)  # a janela vê o menu
        manager.send_text(session.id, "mensagem que espera")
        await asyncio.sleep(1.5)
        during = out.read_bytes() if out.exists() else b""
        manager.note_menu(session.id, 1, False)  # escolhido no terminal: o menu fechou
        got = await _until(out, _pasted("mensagem que espera"))
        await session.pty.terminate()
        return during, got

    during, got = asyncio.run(scenario())
    assert during == b""
    assert got == _pasted("mensagem que espera")


def test_message_after_a_menu_waits_for_the_cli_to_finish_opening(settings, tmp_path):
    # Teste na janela com o Codex 0.154: fechada a revisão de hooks, ele liga os MCPs com o spinner
    # na tela e o Enter que chegava nesse meio sumia; a mensagem ficava parada na caixa.
    out, opened = tmp_path / "recebido.bin", tmp_path / "abriu"

    async def scenario() -> bytes:
        manager = SessionManager(settings)
        session = _agent(manager, out, wait=0.2, menu=True, kind="codex", extra=(f"ocupada:{opened}",))
        manager.note_menu(session.id, 1, True)
        manager.send_text(session.id, "depois do menu")
        deadline = time.monotonic() + 15
        while "abrindo".encode() not in session.pty._buffer and time.monotonic() < deadline:
            await asyncio.sleep(0.05)
        manager.note_menu(session.id, 1, False)  # o menu fechou e a CLI ainda está abrindo
        await asyncio.sleep(1.5)  # a mensagem que saísse agora se perderia
        opened.touch()
        got = await _until(out, _pasted("depois do menu"))
        await session.pty.terminate()
        return got

    assert asyncio.run(scenario()) == _pasted("depois do menu")


def test_menu_of_a_window_that_disconnects_does_not_hold_messages(settings, tmp_path):
    out = tmp_path / "recebido.bin"

    async def scenario() -> bytes:
        manager = SessionManager(settings)
        session = _agent(manager, out, wait=0.2)
        manager.note_menu(session.id, 7, True)
        manager.note_menu(session.id, 7, None)  # a janela se desligou
        manager.send_text(session.id, "oi")
        got = await _until(out, _pasted("oi"))
        await session.pty.terminate()
        return got

    assert asyncio.run(scenario()) == _pasted("oi")


def test_forced_message_goes_into_a_menu_that_takes_text(settings, tmp_path):
    # "Type something" de uma pergunta do agente: a barra escreve nele de propósito.
    out = tmp_path / "recebido.bin"

    async def scenario() -> bytes:
        manager = SessionManager(settings)
        session = _agent(manager, out, wait=0.2, menu=True)
        manager.note_menu(session.id, 1, True)
        manager.send_text(session.id, "minha resposta", force=True)
        got = await _until(out, _pasted("minha resposta"))
        await session.pty.terminate()
        return got

    assert asyncio.run(scenario()) == _pasted("minha resposta")


def test_paste_only_has_no_enter_and_shell_gets_plain_text(settings, tmp_path):
    out = tmp_path / "recebido.bin"

    async def scenario() -> bytes:
        manager = SessionManager(settings)
        session = _agent(manager, out, wait=0.2)
        manager.send_text(session.id, "só cola", enter=False)
        manager.send_text(session.id, "e envia")
        got = await _until(out, _pasted("só cola")[:-1] + _pasted("e envia"))
        await session.pty.terminate()
        return got

    assert asyncio.run(scenario()) == _pasted("só cola")[:-1] + _pasted("e envia")


def test_terminal_socket_survives_bad_messages_and_delivers_submit(client):  # noqa: F811
    created = client.post("/sessions", json={"kind": "shell", "cwd": "/tmp"}, headers=AUTH)
    session_id = created.json()["id"]
    with client.websocket_connect(f"/sessions/{session_id}/pty?token={TOKEN}") as ws:
        ws.send_text("isto não é JSON")
        ws.send_text(json.dumps({"type": "resize"}))  # sem o tamanho
        ws.send_text('{"type": "input", "data": "\\ud83d\\n"}')  # emoji partido ao meio (vira "?")
        ws.send_text(json.dumps({"type": "menu", "open": True}))
        ws.send_text(json.dumps({"type": "submit", "text": "echo harness-$((40+3))"}))
        seen = b""
        deadline = time.time() + 8
        while b"harness-43" not in seen and time.time() < deadline:
            seen += ws.receive_bytes()
        assert b"harness-43" in seen  # o shell não espera menu nem modo cru
    assert client.delete(f"/sessions/{session_id}", headers=AUTH).status_code == 204
