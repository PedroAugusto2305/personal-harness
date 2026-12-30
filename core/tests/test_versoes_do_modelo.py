"""Escolha da versão específica do modelo (Opus 5.5, Opus 5.6…).

- a lista do Claude vem do `initialize` da própria CLI, guardada por conta;
- a escolha nova de uma versão que a CLI não oferece, ou de uma força que ela não aceita, é recusada;
- a conversa que já usa uma versão fora da lista segue com ela, com aviso.
"""

from __future__ import annotations

import json
import os
import time

import pytest
from fastapi.testclient import TestClient

from harness_core import modelos
from harness_core import sessions as sessions_mod
from harness_core.app import create_app

from .conftest import TOKEN

AUTH = {"X-Harness-Token": TOKEN}
ALL = ["low", "medium", "high", "xhigh", "max"]
#: Lida antes de a fixture do conftest trocá-la.
READ = modelos.read_claude_models


def model(value: str, resolved: str, name: str, efforts=ALL) -> dict:
    extra = {"supportsEffort": True, "supportedEffortLevels": efforts} if efforts else {}
    return {"value": value, "resolvedModel": resolved, "displayName": name, "description": "", **extra}


#: O formato da resposta do Claude Code 2.1.358.
LISTED = [
    model("default", "claude-opus-5-6", "Default (recommended)"),
    model("opus", "claude-opus-5-6", "Opus 5.6"),
    model("haiku", "claude-haiku-5-5", "Haiku 5.5"),
    model("claude-opus-4-6", "claude-opus-4-6", "Opus 4.6", ["low", "medium", "high", "max"]),
    model("claude-opus-5-5", "claude-opus-5-5", "Opus 5.5"),
    model("claude-haiku-4-5-20251001", "claude-haiku-4-5-20251001", "Haiku 4.5", None),
    {"value": "rm -rf /", "resolvedModel": "x"},
]


@pytest.fixture
def listed(monkeypatch):
    """O Claude responde esta lista; `calls` conta as leituras."""
    state = {"models": LISTED, "calls": 0}

    def read(env, cwd):
        state["calls"] += 1
        if state["models"] is None:
            raise modelos.AjusteError("fora do ar")
        return state["models"]

    monkeypatch.setattr(modelos, "read_claude_models", read)
    return state


@pytest.fixture
def core(settings, accounts, monkeypatch, tmp_path, listed):
    monkeypatch.setattr(sessions_mod, "resolve_argv", lambda kind, settings: ["/bin/sh", "-c", "exec sleep 300"])
    app = create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False, run_scheduler=False)
    homes = {"claude": tmp_path / "homes" / "claude", "codex": tmp_path / "homes" / "codex"}
    for folder in homes.values():
        folder.mkdir(parents=True)
    app.state.cli_homes = homes
    with TestClient(app) as client:
        yield client, app
        for session_id in list(app.state.manager.sessions):
            client.delete(f"/sessions/{session_id}", headers=AUTH)


def open_claude(client, app, **body) -> dict:
    session = client.post("/sessions", json={"kind": "claude", **body}, headers=AUTH).json()
    app.state.manager.get(session["id"]).status = "waiting"
    return session


# --- a lista ----------------------------------------------------------------------------------------


def test_cada_versao_e_uma_opcao_com_o_apelido_na_frente(tmp_path):
    data = modelos.catalog("claude", tmp_path, LISTED)
    assert [(m["id"], m["nome"], m["resolve"]) for m in data["modelos"]] == [
        ("opus", "Opus", "claude-opus-5-6"), ("claude-opus-5-6", "Opus 5.6", None), ("claude-opus-5-5", "Opus 5.5", None),
        ("claude-opus-4-6", "Opus 4.6", None), ("haiku", "Haiku", "claude-haiku-5-5"), ("claude-haiku-5-5", "Haiku 5.5", None),
        ("claude-haiku-4-5-20251001", "Haiku 4.5", None)]  # fmt: skip
    assert modelos.find(data, "claude-opus-4-6")["esforcos"] == ["low", "medium", "high", "max"]
    assert modelos.find(data, "claude-haiku-4-5")["sem_forca"] is True
    assert data["da_cli"] is True and data["padrao"] == {"modelo": "claude-opus-5-6", "esforco": None}
    # O padrão que a pessoa deixou nas settings do Claude vence o da CLI.
    (tmp_path / "settings.json").write_text('{"model": "claude-opus-5-5", "effortLevel": "xhigh"}', encoding="utf-8")
    assert modelos.catalog("claude", tmp_path, LISTED)["padrao"] == {"modelo": "claude-opus-5-5", "esforco": "xhigh"}


def test_o_que_esta_fora_da_lista_e_o_que_nao_da_para_afirmar(tmp_path):
    data = modelos.catalog("claude", tmp_path, LISTED)
    assert modelos.missing(data, "claude", "claude-opus-4-1") and modelos.missing(data, "claude", "fable")
    for known in ("Opus", "claude-haiku-4-5", "opusplan", None):
        assert not modelos.missing(data, "claude", known)
    assert not modelos.missing(modelos.catalog("claude"), "claude", "claude-opus-4-1")  # sem a lista da CLI
    assert "Opus 4.1" in modelos.notice(data, "claude", "claude-opus-4-1")
    assert "extra alta" in modelos.problem(data, "claude", "claude-opus-4-6", "xhigh")
    assert "não tem ajuste" in modelos.problem(data, "claude", "claude-haiku-4-5-20251001", "low")
    assert modelos.problem(data, "claude", "claude-opus-5-5", "xhigh") is None


def test_lista_guardada_por_conta_e_renovada(tmp_path, listed):
    env = {"PATH": str(tmp_path)}
    first = modelos.ClaudeCatalog(tmp_path)
    assert first.get("padrao", env) == LISTED and first.get("padrao", env) == LISTED and listed["calls"] == 1
    # O núcleo seguinte aproveita o que está no disco; outra conta lê a dela.
    again = modelos.ClaudeCatalog(tmp_path)
    assert again.get("padrao", env) == LISTED and listed["calls"] == 1
    again.get("trabalho", env)
    assert listed["calls"] == 2
    # CLI nova: devolve a guardada na hora e lê a nova por trás.
    (tmp_path / "claude").write_text("#!/bin/sh\n")
    (tmp_path / "claude").chmod(0o755)
    listed["models"] = LISTED[:2]
    assert again.get("padrao", env) == LISTED
    limit = time.time() + 5
    while again.get("padrao", env) != LISTED[:2] and time.time() < limit:
        time.sleep(0.01)
    assert again.get("padrao", env) == LISTED[:2]
    # Fora do ar, vale a última; e quem nunca leu não insiste a cada chamada.
    listed["models"] = None
    assert again.get("padrao", env, force=True) == LISTED[:2]
    calls = listed["calls"]
    assert again.get("nova", env) == [] and again.get("nova", env) == [] and listed["calls"] == calls + 1


def test_pergunta_a_lista_ao_claude_sem_mandar_mensagem(tmp_path):
    fake = tmp_path / "bin" / "claude"
    fake.parent.mkdir()
    answer = json.dumps({"type": "control_response", "response": {"subtype": "success", "request_id": "metis", "response": {"models": LISTED[:2]}}})
    fake.write_text(f"#!/bin/sh\ncat > '{tmp_path}/pedido'\necho \"$@\" > '{tmp_path}/args'\necho aviso\necho '{answer}'\n", encoding="utf-8")
    fake.chmod(0o755)
    env = {"PATH": f"{fake.parent}{os.pathsep}/bin"}
    assert READ(env, tmp_path / "juiz") == LISTED[:2]
    asked = [json.loads(line) for line in (tmp_path / "pedido").read_text().splitlines()]
    assert [a["request"] for a in asked] == [{"subtype": "initialize"}]  # nenhuma mensagem ao modelo
    fake.write_text("#!/bin/sh\necho 'sem login' >&2\nexit 1\n", encoding="utf-8")
    with pytest.raises(modelos.AjusteError):
        READ(env, tmp_path / "juiz")


# --- a conversa ---------------------------------------------------------------------------------------


def test_a_conversa_passa_a_usar_exatamente_a_versao(core):
    client, app = core
    old = open_claude(client, app)
    new = client.post(f"/sessions/{old['id']}/ajustes", json={"modelo": "claude-opus-5-5", "esforco": "xhigh"}, headers=AUTH).json()["sessao"]
    argv = app.state.manager.get(new["id"]).pty.argv
    assert argv[argv.index("--model") + 1] == "claude-opus-5-5" and argv[argv.index("--effort") + 1] == "xhigh"
    data = client.get(f"/sessions/{new['id']}/modelos", headers=AUTH).json()
    assert data["atual"] == {"modelo": "claude-opus-5-5", "esforco": "xhigh"} and data["aviso"] is None


def test_versao_indisponivel_recusa_a_troca_e_a_conversa_fica_como_esta(core, listed):
    client, app = core
    old = open_claude(client, app)
    answer = client.post(f"/sessions/{old['id']}/ajustes", json={"modelo": "claude-opus-4-1"}, headers=AUTH)
    assert answer.status_code == 409 and "Opus 4.1 não está disponível" in answer.json()["detail"]
    assert listed["calls"] == 2  # leu de novo antes de recusar
    weak = client.post(f"/sessions/{old['id']}/ajustes", json={"modelo": "claude-opus-4-6", "esforco": "xhigh"}, headers=AUTH)
    assert weak.status_code == 409 and "não aceita a força" in weak.json()["detail"]
    assert app.state.manager.get(old["id"]) is not None
    # A versão acabou de sair: a lista guardada ainda não a tem, a leitura de novo acha.
    listed["models"] = [*LISTED, model("claude-opus-6", "claude-opus-6", "Opus 6")]
    assert client.post(f"/sessions/{old['id']}/ajustes", json={"modelo": "claude-opus-6"}, headers=AUTH).status_code == 200


def test_conversa_antiga_com_versao_fora_da_lista_segue_com_aviso(core):
    client, app = core
    old = open_claude(client, app, model="claude-opus-4-5")
    assert "Opus 4.5" in client.get(f"/sessions/{old['id']}/modelos", headers=AUTH).json()["aviso"]
    new = client.post(f"/sessions/{old['id']}/ajustes", json={"modelo": "claude-opus-4-5", "esforco": "low"}, headers=AUTH)
    assert new.status_code == 200 and new.json()["sessao"]["modelo"] == "claude-opus-4-5"
    generic = open_claude(client, app, model="opus")
    assert client.get(f"/sessions/{generic['id']}/modelos", headers=AUTH).json()["aviso"] is None


def test_lista_fora_de_uma_conversa(core, listed):
    client, _ = core
    data = client.get("/modelos/claude", headers=AUTH).json()
    assert data["cli"] == "claude" and "claude-opus-5-5" in [m["id"] for m in data["modelos"]]
    client.get("/modelos/claude", headers=AUTH)
    assert listed["calls"] == 1
    client.get("/modelos/claude?atualizar=true&conta=que-saiu", headers=AUTH)
    assert listed["calls"] == 2
    assert client.get("/modelos/codex", headers=AUTH).json()["da_cli"] is False  # sem o cache do Codex
    assert client.get("/modelos/shell", headers=AUTH).status_code == 404


# --- coluna Auto e lote -------------------------------------------------------------------------------

from .test_brain import client, vault  # noqa: E402,F401 (fixtures)


def test_auto_e_lote_recusam_a_versao_que_saiu_de_linha(listed, client):
    ids = [client.post("/brain/projects/Alfa/tasks", json={"text": t}, headers=AUTH).json()["id"] for t in ("Uma tarefa", "Outra tarefa")]
    one = {"projeto": "Alfa", "tarefa": ids[0]}
    gone = client.post("/kanban/auto", json={**one, "modelo": "claude-opus-4-1"}, headers=AUTH)
    assert gone.status_code == 400 and "Opus 4.1 não está disponível" in gone.json()["detail"]
    weak = client.post("/kanban/auto", json={**one, "modelo": "claude-opus-4-6", "esforco": "xhigh"}, headers=AUTH)
    assert weak.status_code == 400 and "não aceita a força" in weak.json()["detail"]
    batch = client.post("/kanban/lotes", json={"projeto": "Alfa", "tarefas": ids, "orquestrador": {"modelo": "claude-opus-4-1"}}, headers=AUTH)
    assert batch.status_code == 400 and batch.json()["detail"].startswith("orquestrador: ")
    assert client.get("/kanban/auto", headers=AUTH).json()["itens"] == []
    # O agente que já usa uma versão que a CLI deixou de listar continua rodando com ela.
    agent = client.post("/agents", json={"name": "Antigo", "cli": "claude", "model": "claude-opus-4-5"}, headers=AUTH).json()
    kept = client.post("/kanban/auto", json={**one, "agente": agent["id"], "esforco": "max"}, headers=AUTH)
    assert kept.status_code == 201, kept.text
