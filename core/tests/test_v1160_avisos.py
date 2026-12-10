"""v1.16.0 (tarefa 5d92f20c): avisos do Mac no padrão novo, com a sessão de origem e o clique certo.

Título com o agente e o que houve, subtítulo com a sessão de origem (projeto › worktree),
corpo com a última fala ou o que ele pede; o mesmo texto com a janela aberta (vai pronto no
evento) e fechada (o núcleo avisa), e a reserva sem ícone leva a mesma origem e diz por quê.
"""

from __future__ import annotations

from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from harness_core import app as app_mod
from harness_core import avisos, system
from harness_core.app import create_app

from .conftest import TOKEN
from .test_sessions_v092 import core  # noqa: F401 - a fixture do núcleo com CLIs falsas

AUTH = {"X-Harness-Token": TOKEN}


# --- o padrão ---------------------------------------------------------------------------------


def test_origin_names_project_and_worktree(tmp_path):
    worktrees = tmp_path / "worktrees"
    repo = tmp_path / "repo"
    projects = [{"id": "personal-harness", "name": "Personal Harness", "path": str(repo)}]
    assert avisos.origem(str(worktrees / "personal-harness" / "avisos-no-mac"), projects, worktrees) == "Personal Harness › avisos-no-mac"
    assert avisos.origem(str(worktrees / "personal-harness" / "avisos-no-mac" / "core"), projects, worktrees) == "Personal Harness › avisos-no-mac"
    # Worktree de um projeto que saiu da lista: fica o nome da pasta do projeto.
    assert avisos.origem(str(worktrees / "outro" / "x"), projects, worktrees) == "outro › x"
    assert avisos.origem(str(repo), projects, worktrees) == "Personal Harness"
    assert avisos.origem(str(repo / "app"), projects, worktrees) == "Personal Harness › app"
    assert avisos.origem(str(tmp_path / "solta"), projects, worktrees) == "solta"
    assert avisos.origem("", projects, worktrees) == ""


def test_what_the_agent_waits_for_is_said_in_portuguese():
    assert avisos.what_waits("Claude needs your permission to use Bash") == "Pede permissão para usar Bash. Responda no terminal da sessão."
    assert avisos.what_waits("Claude needs your permission to use mcp__metis__tarefa_mover") == (
        "Pede permissão para usar tarefa_mover (metis). Responda no terminal da sessão."
    )
    assert avisos.what_waits("Claude Code needs your attention") == "Precisa da sua atenção. Responda no terminal da sessão."
    # Codex: o pedido de aprovação chega sem mensagem.
    assert avisos.what_waits(None) == "Pede aprovação para seguir. Responda no terminal da sessão."
    assert avisos.what_waits("Posso apagar a pasta build?") == "Posso apagar a pasta build?"


def test_session_notice_has_title_origin_and_the_last_words():
    done = avisos.aviso_sessao("terminou", "Hermes", "Personal Harness › avisos", preview="Pronto:   os testes passaram.\nConfira o diff.")
    assert done == {"titulo": "Hermes terminou", "subtitulo": "Personal Harness › avisos", "texto": "Pronto: os testes passaram. Confira o diff."}
    quiet = avisos.aviso_sessao("terminou", "", "x")
    assert quiet["titulo"] == "O agente terminou" and quiet["texto"] == "Terminou a vez e espera a próxima mensagem."
    waits = avisos.aviso_sessao("espera", "Hermes", "x", "Claude needs your permission to use Edit")
    assert waits["titulo"] == "Hermes precisa de você" and "usar Edit" in waits["texto"]
    assert avisos.aviso_sessao("outro", "Hermes", "x") is None
    long = avisos.aviso_sessao("terminou", "Hermes", "x", preview="a" * 500)
    assert len(long["texto"]) == avisos.BODY_MAX and long["texto"].endswith("…")


def test_approval_and_lote_notices():
    asked = avisos.aviso_aprovacao("Hermes", "Mandar mensagem no #geral.", "mensagem_no_canal", "Personal Harness")
    assert asked == {"titulo": "Hermes pede aprovação", "subtitulo": "Personal Harness", "texto": "Mandar mensagem no #geral. Aprove ou recuse na MÊTIS."}
    assert avisos.aviso_aprovacao("", "", "", "")["subtitulo"] == "Conectores"
    lote = avisos.aviso_lote("Lote de personal-harness espera você", "O orquestrador parou.")
    assert lote["subtitulo"] == "Kanban › coluna Auto"


# --- janela aberta: o aviso vai pronto nos eventos ------------------------------------------------


def test_hook_event_carries_the_notice_with_origin_and_preview(core, settings, monkeypatch):  # noqa: F811
    client, app = core
    monkeypatch.setattr(app_mod, "mac_notify", lambda *a, **k: None)
    events: list[dict] = []
    app.state.manager.events.listen(lambda event: events.append(event) if event.get("type") == "session.hook" else None)
    repo = settings.home / "repo-avisos"
    repo.mkdir()
    folder = settings.worktrees / "avisos-proj" / "no-mac"
    folder.mkdir(parents=True)
    (settings.home / "projects.json").write_text('[{"id": "avisos-proj", "name": "Avisos", "path": "%s"}]' % repo, encoding="utf-8")
    session = client.post("/sessions", json={"kind": "claude", "cwd": str(folder), "title": "Hermes"}, headers=AUTH).json()
    hook = lambda name, body=None: client.post("/hooks/event", params={"session": session["id"], "name": name}, json=body or {}, headers=AUTH)  # noqa: E731
    hook("Stop", {"last_assistant_message": "Terminei a tarefa e rodei os testes."})
    hook("Notification", {"message": "Claude needs your permission to use Bash"})
    hook("Notification", {"message": "Claude is waiting for your input"})  # o Stop já avisou: sem aviso
    hook("UserPromptSubmit")
    notices = [e.get("aviso") for e in events]
    assert notices[0] == {"titulo": "Hermes terminou", "subtitulo": "Avisos › no-mac", "texto": "Terminei a tarefa e rodei os testes."}
    assert notices[1] == {"titulo": "Hermes precisa de você", "subtitulo": "Avisos › no-mac", "texto": "Pede permissão para usar Bash. Responda no terminal da sessão."}
    assert notices[2:] == [None, None]


def test_approval_event_carries_the_notice(core, settings):  # noqa: F811
    client, app = core
    events: list[dict] = []
    app.state.manager.events.listen(lambda event: events.append(event) if event.get("type") == "approval" else None)
    folder = settings.worktrees / "proj" / "wt"
    folder.mkdir(parents=True)
    session = client.post("/sessions", json={"kind": "claude", "cwd": str(folder), "title": "Hermes"}, headers=AUTH).json()
    approval = {"id": "a1", "session": session["id"], "who": "Hermes", "tool": "slack__mensagem", "summary": "Mandar oi no #geral", "args": {}, "created": 0}
    app.state.hub.publish({"type": "approval", "approval": approval})
    assert events[-1]["aviso"] == {"titulo": "Hermes pede aprovação", "subtitulo": "proj › wt", "texto": "Mandar oi no #geral. Aprove ou recuse na MÊTIS."}


# --- janela fechada: o núcleo avisa no mesmo padrão ----------------------------------------------


def test_core_notifies_with_subtitle_target_and_group_when_the_window_is_closed(core, settings, monkeypatch):  # noqa: F811
    client, _app = core
    sent: list[tuple] = []
    monkeypatch.setattr(app_mod, "mac_notify", lambda *a, **k: sent.append(a))
    folder = settings.worktrees / "proj" / "wt"
    folder.mkdir(parents=True)
    session = client.post("/sessions", json={"kind": "codex", "cwd": str(folder), "title": "Atena"}, headers=AUTH).json()
    client.post("/hooks/event", params={"session": session["id"], "name": "Notification"}, json={"type": "approval-requested"}, headers=AUTH)
    title, text, _sound, target, group, subtitle = sent[-1]
    assert (title, subtitle, target, group) == ("Atena precisa de você", "proj › wt", f"sessao:{session['id']}", session["id"])
    assert text == "Pede aprovação para seguir. Responda no terminal da sessão."
    # Tipo desligado nos Ajustes: não avisa.
    client.put("/ajustes", json={"avisos": {"espera": False}}, headers=AUTH)
    client.post("/hooks/event", params={"session": session["id"], "name": "Notification"}, json={}, headers=AUTH)
    assert len(sent) == 1


def test_window_fallback_keeps_origin_target_and_group(core, monkeypatch):  # noqa: F811
    client, _app = core
    sent: list[tuple] = []
    monkeypatch.setattr(app_mod, "mac_notify", lambda *a, **k: sent.append(a))
    body = {"titulo": "Hermes terminou", "texto": "Pronto.", "subtitulo": "proj › wt", "alvo": "sessao:s1", "grupo": "s1"}
    assert client.post("/avisos/mac", json=body, headers=AUTH).status_code == 204
    assert sent[-1][3:] == ("sessao:s1", "s1", "proj › wt")
    # A janela de antes manda só título e texto: segue valendo.
    assert client.post("/avisos/mac", json={"titulo": "x", "texto": "y"}, headers=AUTH).status_code == 204
    assert sent[-1][3:] == ("", "", "")


def test_lote_notice_opens_the_kanban(settings, accounts, monkeypatch):
    sent: list[tuple] = []
    monkeypatch.setattr(app_mod, "mac_notify", lambda *a, **k: sent.append(a))
    app = create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False, run_scheduler=False)
    with TestClient(app):
        app.state.lotes.notify("Lote de proj espera você", "O orquestrador parou. Clique para ver o lote no Kanban.")
    title, _text, _sound, target, group, subtitle = sent[-1]
    assert (title, target, group, subtitle) == ("Lote de proj espera você", "kanban:", "lotes", "Kanban › coluna Auto")


# --- a reserva sem o ícone: a mesma origem e o porquê ---------------------------------------------


class Now:
    def __init__(self, target, name, daemon):
        self.target = target

    def start(self):
        self.target()


@pytest.fixture
def inline_threads(monkeypatch):
    monkeypatch.setattr(system.threading, "Thread", Now)
    monkeypatch.setitem(system._fallback, "motivo", "")
    yield
    system.set_notifier("")


def make_app_exe(tmp_path: Path) -> Path:
    exe = tmp_path / "MÊTIS.app" / "Contents" / "MacOS" / "harness"
    exe.parent.mkdir(parents=True)
    exe.write_text("#!/bin/sh\n")
    return exe


def test_fallback_keeps_the_subtitle_and_says_why(tmp_path, monkeypatch, inline_threads):
    sent: list[tuple] = []
    payloads: list[dict] = []
    code = {"value": 5}
    monkeypatch.setattr(system, "_app_notify", lambda exe, payload: payloads.append(payload) or code["value"])
    monkeypatch.setattr(system, "_osascript_notify", lambda title, text, sound, subtitle="": sent.append((title, subtitle)))
    system.set_notifier(str(make_app_exe(tmp_path)))
    system.mac_notify("Hermes terminou", "Pronto.", True, "sessao:s1", "s1", "proj › wt")
    assert payloads[-1]["subtitulo"] == "proj › wt" and payloads[-1]["alvo"] == "sessao:s1"
    assert sent == [("Hermes terminou", "proj › wt")]
    assert "desligados no macOS" in system.notify_fallback()
    # Saiu pelo app: a reserva não foi usada e o motivo some.
    code["value"] = 0
    system.mac_notify("Hermes terminou", "Pronto.", True, "sessao:s1", "s1", "proj › wt")
    assert len(sent) == 1 and system.notify_fallback() == ""
    # Sem o app registrado (a MÊTIS nunca abriu): reserva, com o motivo.
    system.set_notifier("")
    system.mac_notify("x", "y")
    assert "ainda não registrou" in system.notify_fallback()


def test_osascript_gets_the_subtitle_as_an_argument(monkeypatch):
    calls: list[list[str]] = []
    monkeypatch.setattr(system.subprocess, "Popen", lambda argv, **kwargs: calls.append(argv))
    system._osascript_notify("Hermes terminou", "Pronto.", False, 'proj › "wt"')
    script = " ".join(calls[-1][: calls[-1].index("Hermes terminou")])
    assert "subtitle (item 3 of argv)" in script and "sound name" not in script
    assert calls[-1][-3:] == ["Hermes terminou", "Pronto.", 'proj › "wt"']  # texto nunca dentro do script
    system._osascript_notify("Só título", "", True)
    assert "subtitle" not in " ".join(calls[-1]) and calls[-1][-2:] == ["Só título", ""]


def test_state_route_tells_why_the_last_notice_had_no_icon(core, monkeypatch):  # noqa: F811
    client, _app = core
    monkeypatch.setitem(system._fallback, "motivo", "o macOS recusou o aviso")
    state = client.get("/avisos/estado", headers=AUTH).json()
    assert state == {"app": system.notifier(), "reserva": "o macOS recusou o aviso"}
    assert client.get("/avisos/estado").status_code == 401
