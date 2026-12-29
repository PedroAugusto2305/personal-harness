"""A2 (tarefa 90117716): as conversas dos agentes voltam depois de reiniciar o núcleo.

Dois núcleos em seguida na mesma pasta de dados, como o reinício da janela: o primeiro guarda o
que está aberto (`POST /sistema/reabrir/guardar`) e fecha; o segundo reabre ao subir, com o mesmo
id (a mesma aba e o mesmo painel da divisão), na mesma pasta e com `--resume` da conversa.
"""

from __future__ import annotations

import json
import time
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from harness_core import app as app_mod
from harness_core import reabrir
from harness_core import sessions as sessions_mod
from harness_core.app import create_app

from .conftest import TOKEN

AUTH = {"X-Harness-Token": TOKEN}


def fake_argv(kind, settings):
    # Um "agente" que só espera: o argv montado pela MÊTIS fica guardado no PtySession. É pelo `sh -c` porque
    # `cat --claude` não existe: ele saía na hora, e o teste só passava quando guardava as sessões antes disso.
    return ["/bin/sh", "-c", "exec /bin/cat", f"--{kind}"]


@pytest.fixture
def env(settings, accounts, monkeypatch, tmp_path):
    monkeypatch.setattr(sessions_mod, "resolve_argv", fake_argv)
    sent: list[dict] = []
    monkeypatch.setattr(
        app_mod,
        "mac_notify",
        lambda title, text, sound=True, target="", group="", subtitle="": sent.append({"titulo": title, "texto": text, "alvo": target}),
    )
    homes = {"claude": tmp_path / "claude-home", "codex": tmp_path / "codex-home"}

    def start():
        app = create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False, run_scheduler=False)
        app.state.cli_homes = homes
        return app

    return start, sent, homes


def transcript(tmp_path: Path, name: str) -> Path:
    path = tmp_path / f"{name}.jsonl"
    path.write_text(json.dumps({"type": "user", "message": {"content": "oi"}}) + "\n", encoding="utf-8")
    return path


def codex_rollout(homes: dict, conversa: str, cwd: str) -> None:
    folder = homes["codex"] / "sessions" / "2026" / "12" / "09"
    folder.mkdir(parents=True, exist_ok=True)
    (folder / f"rollout-{conversa}.jsonl").write_text(
        "\n".join(json.dumps(x) for x in [
            {"type": "session_meta", "payload": {"id": conversa, "cwd": cwd, "timestamp": "t"}},
            {"type": "response_item", "payload": {"type": "message", "role": "user", "content": [{"type": "input_text", "text": "revisa o PR"}]}},
        ]) + "\n",
        encoding="utf-8",
    )  # fmt: skip


def argv_of(app, session_id: str) -> list[str]:
    return app.state.manager.get(session_id).pty.argv


def test_three_conversations_and_a_shell_come_back_in_place(env, settings, tmp_path):
    start, sent, homes = env
    one = settings.worktrees / "proj" / "tarefa-a"
    two = settings.worktrees / "proj" / "tarefa-b"
    for folder in (one, two):
        folder.mkdir(parents=True)

    first = start()
    with TestClient(first) as client:
        post = lambda body: client.post("/sessions", json=body, headers=AUTH).json()  # noqa: E731
        hermes = post({"kind": "claude", "cwd": str(one), "title": "Hermes", "model": "claude-opus-5-5", "effort": "high", "permissao": "auto"})
        atena = post({"kind": "claude", "cwd": str(two), "title": "Atena"})
        codex = post({"kind": "codex", "cwd": str(one), "title": "Revisor"})
        shell = post({"kind": "shell", "cwd": str(two), "title": "Terminal", "cols": 90, "rows": 20})
        manager = first.state.manager
        manager.record_statusline(hermes["id"], {"session_id": "conv-hermes-0001", "transcript_path": str(transcript(tmp_path, "hermes"))})
        manager.record_statusline(atena["id"], {"session_id": "conv-atena-0002", "transcript_path": str(transcript(tmp_path, "atena"))})
        codex_rollout(homes, "019a-codex-0003", str(one))
        # Atena está no meio de um turno quando o núcleo reinicia.
        client.post("/hooks/event", params={"session": atena["id"], "name": "UserPromptSubmit"}, json={}, headers=AUTH)
        saved = client.post("/sistema/reabrir/guardar", headers=AUTH).json()
        assert saved == {"guardadas": 4, "conversas": 3, "trabalhando": ["Atena"]}
        before = [s["id"] for s in client.get("/sessions", headers=AUTH).json()]
    assert reabrir.path(settings.home).exists()

    second = start()
    with TestClient(second) as client:
        after = client.get("/sessions", headers=AUTH).json()
        # Mesmos ids, na mesma ordem (abas) e nas mesmas pastas: a janela acha cada painel da divisão.
        assert [s["id"] for s in after] == before
        by_id = {s["id"]: s for s in after}
        assert [(by_id[x["id"]]["title"], by_id[x["id"]]["cwd"]) for x in (hermes, atena, codex, shell)] == [
            ("Hermes", str(one)), ("Atena", str(two)), ("Revisor", str(one)), ("Terminal", str(two)),
        ]  # fmt: skip
        argv = argv_of(second, hermes["id"])
        assert argv[argv.index("--resume") + 1] == "conv-hermes-0001"
        assert argv[argv.index("--model") + 1] == "claude-opus-5-5" and argv[argv.index("--effort") + 1] == "high"
        assert argv[argv.index("--permission-mode") + 1] == "auto"
        argv = argv_of(second, atena["id"])
        assert argv[argv.index("--resume") + 1] == "conv-atena-0002"
        argv = argv_of(second, codex["id"])
        assert argv[1:3] == ["resume", "019a-codex-0003"] and "check_for_update_on_startup=false" in argv
        # O shell volta vazio, na mesma pasta e no mesmo tamanho.
        pty = second.state.manager.get(shell["id"]).pty
        assert pty.argv == fake_argv("shell", settings) and (pty.cols, pty.rows) == (90, 20)
        assert [by_id[x["id"]]["reaberta"] for x in (hermes, atena, codex, shell)] == ["conversa", "interrompida", "conversa", "shell"]
        # Nada foi reenviado: a conversa interrompida volta parada, e o Pedro recebe o aviso.
        assert by_id[atena["id"]]["status"] == "starting"
        assert [(n["titulo"], n["alvo"]) for n in sent] == [("Atena perdeu o turno do meio", f"sessao:{atena['id']}")]
        # Uma sessão nova depois disso nasce com id novo (não rouba o de ninguém).
        fresh = client.post("/sessions", json={"kind": "shell", "cwd": str(one)}, headers=AUTH).json()
        assert fresh["id"] not in before and fresh["reaberta"] is None
    # O arquivo vale uma vez: o próximo núcleo sobe sem terminais.
    assert not reabrir.path(settings.home).exists()
    with TestClient(start()) as client:
        assert client.get("/sessions", headers=AUTH).json() == []


def test_conversation_without_history_comes_back_empty_and_lost_folder_is_reported(env, settings, tmp_path):
    start, sent, _homes = env
    folder = settings.worktrees / "proj" / "x"
    gone = settings.worktrees / "proj" / "apagada"
    for path in (folder, gone):
        path.mkdir(parents=True)
    with TestClient(start()) as client:
        empty = client.post("/sessions", json={"kind": "claude", "cwd": str(folder), "title": "Nova"}, headers=AUTH).json()
        # A statusline chega antes da primeira mensagem, sem transcript no disco: não há o que retomar.
        app_session = client.app.state.manager
        app_session.record_statusline(empty["id"], {"session_id": "conv-nao-existe", "transcript_path": str(tmp_path / "nada.jsonl")})
        lost = client.post("/sessions", json={"kind": "shell", "cwd": str(gone), "title": "Velho"}, headers=AUTH).json()
        assert client.post("/sistema/reabrir/guardar", headers=AUTH).json()["conversas"] == 0
    gone.rmdir()
    second = start()
    with TestClient(second) as client:
        after = client.get("/sessions", headers=AUTH).json()
        assert [s["id"] for s in after] == [empty["id"]] and after[0]["reaberta"] == "nova"
        assert "--resume" not in argv_of(second, empty["id"])
        assert lost["id"] not in {s["id"] for s in after}
    assert [n["titulo"] for n in sent] == ["1 sessão não voltou"]


def test_old_or_broken_file_reopens_nothing(env, settings):
    start, _sent, _homes = env
    folder = settings.worktrees / "p" / "w"
    folder.mkdir(parents=True)
    entry = {"id": "abcd1234", "kind": "shell", "cwd": str(folder), "title": "T", "resume": None}
    reabrir.save(settings.home, [entry], now=time.time() - reabrir.MAX_AGE - 5)
    with TestClient(start()) as client:
        assert client.get("/sessions", headers=AUTH).json() == []
    assert not reabrir.path(settings.home).exists()
    reabrir.path(settings.home).write_text("{estragado", encoding="utf-8")
    with TestClient(start()) as client:
        assert client.get("/sessions", headers=AUTH).json() == []


def test_window_brings_the_list_of_an_older_core(env, settings, tmp_path):
    """Núcleo de antes desta versão não guarda: a janela manda o `GET /sessions` dele ao novo."""
    start, _sent, homes = env
    folder = settings.worktrees / "p" / "velho"
    folder.mkdir(parents=True)
    created = time.time() - 60
    codex_rollout(homes, "019a-codex-velho", str(folder))
    old_list = [
        {"id": "a1b2c3d4", "kind": "claude", "cwd": str(folder), "title": "Hermes", "account": None, "tag": None, "agent": None,
         "status": "waiting", "created_at": created, "modelo": None, "esforco": None,
         "statusline": {"session_id": "conv-velha-0001", "transcript": str(transcript(tmp_path, "velha"))}},
        {"id": "e5f6a7b8", "kind": "codex", "cwd": str(folder), "title": "Codex", "status": "working", "created_at": created + 1},
        {"id": "c9d0e1f2", "kind": "shell", "cwd": str(folder), "title": "zsh", "status": "exited", "created_at": created + 2},
    ]  # fmt: skip
    app = start()
    with TestClient(app) as client:
        result = client.post("/sistema/reabrir", json={"sessoes": old_list}, headers=AUTH).json()
        assert (result["reabertas"], result["conversas"], len(result["interrompidas"])) == (2, 2, 1)
        assert [s["id"] for s in client.get("/sessions", headers=AUTH).json()] == ["a1b2c3d4", "e5f6a7b8"]  # o que já saiu fica fora
        argv = argv_of(app, "a1b2c3d4")
        assert argv[argv.index("--resume") + 1] == "conv-velha-0001"
        assert argv_of(app, "e5f6a7b8")[1:3] == ["resume", "019a-codex-velho"]
        # Pedido de novo com os mesmos ids: as sessões abertas não são trocadas, nascem outras.
        again = client.post("/sistema/reabrir", json={"sessoes": old_list[:1]}, headers=AUTH).json()
        assert again["sessoes"][0]["id"] != "a1b2c3d4"


def test_entries_are_checked():
    assert reabrir.normalize({"kind": "python", "cwd": "/x"}) is None
    assert reabrir.normalize({"kind": "shell"}) is None
    clean = reabrir.normalize({"id": "x" * 500, "kind": "shell", "cwd": "/x", "cols": 99999, "resume": None})
    assert clean is not None and clean["id"] is None and clean["cols"] == 120 and clean["sem_resume"] is False
