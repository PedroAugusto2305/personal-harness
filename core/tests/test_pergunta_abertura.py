"""O Claude parado numa pergunta antes de abrir ("Trust this folder?") espera você, e não fica "iniciando".

Nenhum hook dele roda antes da resposta. Reproduzido com o Claude 2.1.358 em 2026-12-28: a sessão ficava
em "iniciando" para sempre, o resumo do terminal vinha vazio e a mensagem da barra escolhia "No, exit".
`telas/confiar-na-pasta.bin` é a saída gravada dele nessa pergunta (só a pasta foi trocada).
"""

from __future__ import annotations

import asyncio
import os
import sys
import time
from pathlib import Path

import pytest

from harness_core.guardiao_cliente import GuardiaoCliente
from harness_core.pty_session import PtySession
from harness_core.sessions import Session, SessionManager, question_on_screen

from .test_a5_guardiao import _attach, _manager, home  # noqa: F401  (fixture)

FAKE_CLI = str(Path(__file__).with_name("cli_falsa.py"))
TRUST = str(Path(__file__).with_name("telas") / "confiar-na-pasta.bin")


def _argv(out: Path, *extra: str) -> list[str]:
    return [sys.executable, FAKE_CLI, str(out), "0.1", *extra]


def _claude(manager: SessionManager, out: Path, *extra: str) -> tuple[Session, list[dict]]:
    """Um Claude que acabou de nascer, como o `create` o deixa, e os eventos de estado dele."""
    session_id = f"p{time.monotonic_ns() % 10**9}"
    if manager.guardiao is None:
        pty = PtySession(_argv(out, *extra), cwd="/tmp", env=dict(os.environ))
    else:
        pty = manager._new_pty(session_id, _argv(out, *extra), "/tmp", dict(os.environ), 120, 32)
    session = Session(id=session_id, kind="claude", title="Claude", cwd="/tmp", created_at=time.time(), pty=pty)
    manager.sessions[session.id] = session
    if manager.guardiao is not None:
        pty.meta = manager.meta(session)
    events: list[dict] = []
    publish = manager.events.publish
    manager.events.publish = lambda event: (events.append(event) if event.get("type") == "session.status" else None, publish(event))[1]
    pty.start()
    manager._watch_opening(session.id)
    return session, events


async def _until(predicate, timeout: float = 10.0) -> bool:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline and not predicate():
        await asyncio.sleep(0.05)
    return bool(predicate())


def _received(out: Path) -> bytes:
    return out.read_bytes() if out.exists() else b""


def test_question_before_opening_waits_for_you_and_shows_in_the_summary(settings, tmp_path):
    async def scenario():
        manager = SessionManager(settings)
        session, events = _claude(manager, tmp_path / "r.bin", f"tela:{TRUST}")
        assert session.status == "starting"
        assert await _until(lambda: session.status == "waiting")
        lines = manager.tail_lines(session.id, 8)
        # Você confia na pasta: o Claude abre e o SessionStart é o primeiro hook dele.
        manager.record_hook(session.id, "SessionStart")
        after = (session.status, session.atencao, session.menu_aberto)
        await session.pty.terminate()
        return lines, events, after

    lines, events, after = asyncio.run(scenario())
    assert [line.strip() for line in lines] == [
        "Trust this folder?",
        "/Users/x/projeto",
        "Files here can run code without asking. Learn more: https://code.claude.com/docs/en/permissions",
        "❯ No, exit",
        "Yes, I trust this folder",
        "enter to confirm · esc to cancel",
    ]
    assert [(e["status"], e["atencao"]) for e in events[:2]] == [("waiting", "pergunta"), ("waiting", None)]
    assert after == ("waiting", None, False)


@pytest.mark.parametrize("signal", ["hook", "statusline"])
def test_message_does_not_answer_the_question(settings, tmp_path, signal):
    # Sem nenhuma janela dizendo que há um menu: o Enter da mensagem escolhia "No, exit" e fechava o Claude.
    out = tmp_path / "r.bin"

    async def scenario() -> tuple[bytes, bytes]:
        manager = SessionManager(settings)
        session, _ = _claude(manager, out, f"tela:{TRUST}")
        assert await _until(lambda: session.pergunta_abertura)
        manager.send_text(session.id, "bom dia")
        await asyncio.sleep(1.5)
        during = _received(out)
        if signal == "hook":
            manager.record_hook(session.id, "SessionStart")
        else:
            manager.record_statusline(session.id, {})
        assert session.atencao is None
        await _until(lambda: _received(out).endswith(b"\r"))
        await session.pty.terminate()
        return during, _received(out)

    assert asyncio.run(scenario()) == (b"", b"\x1b[200~bom dia\x1b[201~\r")


def test_what_the_window_sees_wins_over_what_the_core_read(settings, tmp_path):
    async def scenario() -> list[bool]:
        manager = SessionManager(settings)
        session, _ = _claude(manager, tmp_path / "r.bin", f"tela:{TRUST}")
        assert await _until(lambda: session.pergunta_abertura)
        seen = [session.menu_aberto]
        for state in (True, False, None):  # vê o menu, vê fechar, se desliga
            manager.note_menu(session.id, 1, state)
            seen.append(session.menu_aberto)
        await session.pty.terminate()
        return seen

    assert asyncio.run(scenario()) == [True, True, False, True]


def test_leaving_by_the_question_does_not_leave_a_question_behind(settings, tmp_path):
    async def scenario() -> tuple:
        manager = SessionManager(settings)
        session, _ = _claude(manager, tmp_path / "r.bin", f"tela:{TRUST}")
        assert await _until(lambda: session.pergunta_abertura)
        await session.pty.terminate()
        manager._on_exit(session.id, 1)
        return session.status, session.atencao, session.pergunta_abertura

    assert asyncio.run(scenario()) == ("exited", None, False)


def test_claude_that_is_just_slow_keeps_starting(settings, tmp_path):
    async def scenario() -> tuple:
        manager = SessionManager(settings)
        session, events = _claude(manager, tmp_path / "r.bin")
        await asyncio.sleep(2.0)
        state = (session.status, session.atencao, list(events))
        await session.pty.terminate()
        return state

    assert asyncio.run(scenario()) == ("starting", None, [])


def test_session_stuck_before_the_update_is_seen_when_the_core_comes_back(settings, home, tmp_path):  # noqa: F811
    async def first_core() -> str:
        manager = _manager(settings)
        assert isinstance(manager.guardiao, GuardiaoCliente)
        session, _ = _claude(manager, tmp_path / "r.bin", f"tela:{TRUST}")
        session_id = session.id
        await asyncio.sleep(0.4)  # antes de o núcleo perceber
        assert session.status == "starting"
        manager.detach()
        return session_id

    session_id = asyncio.run(first_core())

    async def second_core() -> tuple:
        manager = await _attach(settings)
        session = manager.sessions[session_id]
        assert await _until(lambda: session.status == "waiting")
        state = (session.atencao, manager.meta(session)["pergunta_abertura"])
        await manager.close(session_id)
        return state

    assert asyncio.run(second_core()) == ("pergunta", True)


@pytest.mark.parametrize(
    ("lines", "question"),
    [
        ([" ❯ 1. Resume from summary (recommended)", "   2. Resume full session", " Enter to confirm · Esc to cancel"], True),
        (["❯ explique o 'enter to confirm' do menu", "● Ele fecha a pergunta.", "❯", "? for shortcuts"], False),
        (["❯ No, exit", "enter to confirm · esc to cancel", "Welcome back!"], False),  # já respondida
        (["enter to confirm"], False),
        ([], False),
    ],
)
def test_question_is_only_what_ends_the_screen(lines, question):
    assert question_on_screen(lines) is question
