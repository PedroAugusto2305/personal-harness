"""v1.10.0: aba Projetos (o roadmap de cada projeto, o projeto novo já com roadmap e kanban, e os
agentes do projeto)."""

from __future__ import annotations

from datetime import date
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from harness_core import sessions as sessions_mod
from harness_core.app import create_app
from harness_core.kanban import Kanban, parse_tasks
from harness_core.roadmap import (
    RoadmapError,
    Roadmaps,
    agent_prompt,
    clean_section,
    new_roadmap,
    objective_of,
    parse_roadmap,
    roadmap_title,
    set_section,
)
from harness_core.vault import Vault, split_frontmatter

from .conftest import TOKEN

AUTH = {"X-Harness-Token": TOKEN}
TODAY = date(2026, 12, 3)
NAME = "Projeto Velho"

OLD_NOTE = """---
tipo: projeto
status: ativo
estagio: construindo
diretorio: "~/nao-existe-aqui"
---

# 🎯 Projeto Velho

> [!abstract] Objetivo
> Ter um app que funciona.
> *Fonte: conversa.*

## ✅ Próximas ações

- [ ] Primeira tarefa #rotulo
  - [ ] passo um
- [x] Feita ✅ 2026-11-01

## 📎 Recursos

- [site](https://example.com)

## 📝 Log

### 2026-11-01
- Criado.
"""

TEMPLATE = """---
tipo: projeto
status: ativo
area:
inicio: {{date:YYYY-MM-DD}}
prazo:
diretorio:
atualizado: {{date:YYYY-MM-DD}}
tags: []
---

# 🎯 {{title}}

> [!abstract] Objetivo
> <!-- Um projeto tem UM resultado definido. Qual é? -->

## ✅ Próximas ações

- [ ]

## 📎 Recursos

-

## 📝 Log

### {{date:YYYY-MM-DD}}
-
"""


@pytest.fixture
def vault(settings) -> Vault:
    folder = settings.brain / "01-PROJETOS" / NAME
    folder.mkdir(parents=True)
    (folder / f"{NAME}.md").write_text(OLD_NOTE, encoding="utf-8")
    (settings.brain / "_templates").mkdir(parents=True)
    (settings.brain / "_templates" / "T-projeto.md").write_text(TEMPLATE, encoding="utf-8")
    return Vault(settings.brain)


@pytest.fixture
def store(vault) -> Roadmaps:
    return Roadmaps(vault, today=lambda: TODAY)


# --- seções ----------------------------------------------------------------------------------


def test_new_roadmap_has_the_four_sections_empty():
    text = new_roadmap(NAME, "2026-12-03")
    meta, _ = split_frontmatter(text)
    assert meta["tipo"] == "roadmap" and meta["projeto"] == f"[[{NAME}]]"
    sections = parse_roadmap(text)
    assert list(sections) == ["anotacoes", "documentacao", "proximos", "ideias"]
    assert all(value == "" for value in sections.values())  # o comentário do modelo conta como vazio


def test_set_section_changes_only_that_section_and_keeps_extra_ones():
    text = new_roadmap(NAME, "2026-12-03") + "\n## Marcos\n\n- março: beta\n"
    text = set_section(text, "proximos", "- passo 1\n- passo 2")
    text = set_section(text, "ideias", "uma ideia")
    sections = parse_roadmap(text)
    assert sections["proximos"] == "- passo 1\n- passo 2"
    assert sections["ideias"] == "uma ideia"
    assert sections["anotacoes"] == ""
    assert "## Marcos\n\n- março: beta" in text
    # trocar de novo não acumula linhas vazias
    again = set_section(text, "proximos", "- só um")
    assert parse_roadmap(again)["proximos"] == "- só um"
    assert again.count("## 🧭 Próximos passos") == 1


def test_section_headings_are_demoted_outside_code():
    assert clean_section("## Arquitetura\ntexto\n# Topo\n```\n## dentro do código\n```") == (
        "### Arquitetura\ntexto\n### Topo\n```\n## dentro do código\n```"
    )
    text = set_section(new_roadmap(NAME, "x"), "documentacao", "## Visão\nA tela fala com o núcleo.")
    assert parse_roadmap(text)["documentacao"] == "### Visão\nA tela fala com o núcleo."


def test_missing_section_is_born_in_order():
    text = "---\ntipo: roadmap\n---\n\n# R\n\n## 📝 Anotações\n\na\n\n## 💡 Ideias\n\ni\n"
    text = set_section(text, "documentacao", "doc")
    heads = [line for line in text.splitlines() if line.startswith("## ")]
    assert heads == ["## 📝 Anotações", "## 📚 Documentação", "## 💡 Ideias"]
    assert parse_roadmap(text) == {"anotacoes": "a", "documentacao": "doc", "proximos": "", "ideias": "i"}


def test_unknown_section_key_fails():
    with pytest.raises(RoadmapError):
        set_section(new_roadmap(NAME, "x"), "outra", "texto")


# --- loja ------------------------------------------------------------------------------------


def test_existing_project_has_no_roadmap_until_saving(store, vault):
    before = vault.project(NAME).path.read_text(encoding="utf-8")
    data = store.get(NAME)
    assert data["existe"] is False and data["titulo"] == roadmap_title(NAME)
    assert [s["chave"] for s in data["secoes"]] == ["anotacoes", "documentacao", "proximos", "ideias"]
    assert vault.project(NAME).path.read_text(encoding="utf-8") == before  # ler não grava nada


def test_saving_creates_the_note_links_it_and_keeps_the_kanban(store, vault):
    kanban = Kanban(vault)
    tasks_before = kanban.tasks(NAME)
    data = store.save_section(NAME, "anotacoes", "O cliente quer em março.")
    assert data["existe"] and data["atualizado"] == "2026-12-03"
    assert data["secoes"][0]["texto"] == "O cliente quer em março."
    path = vault.root / data["caminho"]
    assert path == vault.root / "01-PROJETOS" / NAME / f"Roadmap de {NAME}.md"
    note = vault.project(NAME).path.read_text(encoding="utf-8")
    assert f"- 🗺️ [[Roadmap de {NAME}]]" in note
    assert "- [site](https://example.com)" in note
    # a nota do projeto ganhou só o link; o kanban continua igual
    assert kanban.tasks(NAME) == tasks_before
    assert len(note.splitlines()) == len(OLD_NOTE.splitlines()) + 1
    # gravar de novo não liga duas vezes
    store.save_section(NAME, "ideias", "x")
    assert vault.project(NAME).path.read_text(encoding="utf-8").count(f"[[Roadmap de {NAME}]]") == 1
    # o roadmap não vira projeto nem tarefa
    assert [p.name for p in vault.projects()] == [NAME]


def test_ensure_is_idempotent_and_keeps_what_was_written(store):
    store.save_section(NAME, "proximos", "- a")
    data = store.ensure(NAME)
    assert data["secoes"][2]["texto"] == "- a"


def test_objective_of_reads_the_callout_without_the_source(vault):
    assert objective_of(vault.project(NAME).body) == "Ter um app que funciona."
    assert objective_of("# x\n\n> [!abstract] Objetivo\n> <!-- comentário -->\n") == ""
    long = objective_of("> [!abstract] Objetivo\n> " + "palavra " * 80)
    assert long.endswith("palavra…") and len(long) <= 401


def test_create_project_from_the_vault_template(store, vault):
    out = store.create_project("App Novo", objetivo="Vender mais", estagio="planejando", diretorio=str(Path.home() / "metis" / "projetos" / "app-novo"))
    assert out == {"projeto": "App Novo", "nota": "01-PROJETOS/App Novo/App Novo.md", "roadmap": "01-PROJETOS/App Novo/Roadmap de App Novo.md"}
    text = (vault.root / out["nota"]).read_text(encoding="utf-8")
    meta, body = split_frontmatter(text)
    assert meta["estagio"] == "planejando" and meta["inicio"] == "2026-12-03"
    assert meta["diretorio"] == "~/metis/projetos/app-novo"
    assert "{{" not in text
    assert objective_of(body) == "Vender mais"
    assert "- 🗺️ [[Roadmap de App Novo]]" in text
    assert "Projeto criado pela aba Projetos" in text
    # o kanban nasce vazio (sem o "- [ ]" do modelo) e aceita tarefa
    assert parse_tasks(text) == []
    kanban = Kanban(vault)
    assert next(p for p in kanban.projects() if p["name"] == "App Novo")["stage"] == "planejando"
    kanban.add("App Novo", "Primeira tarefa")
    assert [t["text"] for t in kanban.tasks("App Novo")] == ["Primeira tarefa"]
    assert (vault.root / out["roadmap"]).is_file()


def test_create_project_without_template_uses_the_builtin(store, vault):
    (vault.root / "_templates" / "T-projeto.md").unlink()
    store.create_project("Sem Modelo")
    text = (vault.root / "01-PROJETOS" / "Sem Modelo" / "Sem Modelo.md").read_text(encoding="utf-8")
    assert split_frontmatter(text)[0]["tipo"] == "projeto"
    assert "## ✅ Próximas ações" in text and parse_tasks(text) == []


@pytest.mark.parametrize("name", ["", "   ", "Projeto Velho", "projeto velho", "Roadmap de Projeto Velho"])
def test_create_project_refuses_empty_or_taken_names(store, vault, name):
    if name.startswith("Roadmap"):
        store.ensure(NAME)  # a nota do roadmap já usa o título
    with pytest.raises(RoadmapError):
        store.create_project(name)


def test_create_project_cleans_the_title_and_rejects_bad_stage(store):
    assert store.create_project("Meu: App/Novo?")["projeto"] == "Meu App Novo"
    with pytest.raises(RoadmapError):
        store.create_project("Outro", estagio="voando")


def test_agent_prompts_say_what_each_role_may_do(tmp_path):
    gerente = agent_prompt("gerente", NAME, tmp_path / "r.md", tmp_path / "n.md")
    assert "gerente de projetos" in gerente and str(tmp_path / "r.md") in gerente
    assert "Só lance no kanban (tarefa_nova) as tarefas que eu aprovar" in gerente
    arquiteto = agent_prompt("arquiteto", NAME, tmp_path / "r.md", tmp_path / "n.md", "/codigo")
    assert "Documentação" in arquiteto and "Pasta do código: /codigo" in arquiteto
    assert "Não crie tarefa" in arquiteto
    with pytest.raises(RoadmapError):
        agent_prompt("faxineiro", NAME, tmp_path / "r.md", tmp_path / "n.md")


# --- rotas -----------------------------------------------------------------------------------


def fake_argv(kind, settings):
    return {"claude": ["/bin/cat", "--claude"], "codex": ["/bin/cat", "--codex"]}.get(kind, ["/bin/cat"])


@pytest.fixture
def core(settings, vault, accounts, monkeypatch, tmp_path):
    monkeypatch.setattr(sessions_mod, "resolve_argv", fake_argv)
    app = create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False, run_scheduler=False)
    app.state.cli_homes = {"claude": tmp_path / "homes" / "claude", "codex": tmp_path / "homes" / "codex"}
    with TestClient(app) as client:
        yield client, app


def test_route_list_roadmap_and_sections(core, vault):
    client, _ = core
    listed = client.get("/projetos", headers=AUTH).json()
    assert [p["name"] for p in listed] == [NAME]
    assert listed[0]["objetivo"] == "Ter um app que funciona."
    assert listed[0]["roadmap"] == {"existe": False, "preenchidas": 0}
    assert listed[0]["tasks"]["pendente"] == 1  # o mesmo resumo do kanban

    got = client.get(f"/projetos/{NAME}/roadmap", headers=AUTH)
    assert got.status_code == 200 and got.json()["existe"] is False
    saved = client.put(f"/projetos/{NAME}/roadmap/documentacao", json={"texto": "Núcleo em Python."}, headers=AUTH)
    assert saved.status_code == 200 and saved.json()["secoes"][1]["texto"] == "Núcleo em Python."
    assert client.get("/projetos", headers=AUTH).json()[0]["roadmap"] == {"existe": True, "preenchidas": 1}

    assert client.put(f"/projetos/{NAME}/roadmap/errada", json={"texto": "x"}, headers=AUTH).status_code == 400
    assert client.get("/projetos/Nenhum/roadmap", headers=AUTH).status_code == 404
    # o kanban de antes segue igual
    assert [t["texto"] for t in client.get(f"/brain/projects/{NAME}/tasks", headers=AUTH).json()] == ["Primeira tarefa", "Feita"]


def test_route_create_project_without_code(core, vault):
    client, _ = core
    made = client.post("/projetos", json={"nome": "Ideia Solta", "objetivo": "Testar", "estagio": "ideia"}, headers=AUTH)
    assert made.status_code == 201, made.text
    body = made.json()
    assert body["projeto"] == "Ideia Solta" and body["diretorio"] == "" and body["repositorio"] is None
    names = [p["name"] for p in client.get("/brain/projects", headers=AUTH).json()]
    assert "Ideia Solta" in names
    assert client.get("/projetos/Ideia Solta/roadmap", headers=AUTH).json()["existe"] is True
    # já aceita tarefa no kanban
    added = client.post("/brain/projects/Ideia Solta/tasks", json={"text": "Primeiro passo"}, headers=AUTH)
    assert added.status_code == 201, added.text
    again = client.post("/projetos", json={"nome": "Ideia Solta"}, headers=AUTH)
    assert again.status_code == 400 and "já existe" in again.json()["detail"]


def test_route_create_project_with_a_new_repository(core, settings, vault):
    client, _ = core
    made = client.post("/projetos", json={"nome": "Loja Nova", "codigo": "criar"}, headers=AUTH)
    assert made.status_code == 201, made.text
    body = made.json()
    repo = settings.projects / "loja-nova"
    assert (repo / ".git").exists() and body["diretorio"] == str(repo)
    assert body["repositorio"]["name"] == "Loja Nova"
    assert any(p["path"] == str(repo) for p in client.get("/projects", headers=AUTH).json())
    meta = vault.project("Loja Nova").meta
    assert Path(meta["diretorio"]).expanduser() == repo


def test_route_create_project_with_an_existing_folder(core, repo, vault, tmp_path):
    client, _ = core
    missing = client.post("/projetos", json={"nome": "Sem Pasta", "codigo": "pasta", "pasta": str(tmp_path / "nada")}, headers=AUTH)
    assert missing.status_code == 400
    assert not (vault.root / "01-PROJETOS" / "Sem Pasta").exists()  # nada pela metade
    made = client.post("/projetos", json={"nome": "Do Repo", "codigo": "pasta", "pasta": str(repo)}, headers=AUTH)
    assert made.status_code == 201, made.text
    assert made.json()["repositorio"]["path"] == str(repo.resolve())
    plain = tmp_path / "pasta-sem-git"
    plain.mkdir()
    loose = client.post("/projetos", json={"nome": "Sem Git", "codigo": "pasta", "pasta": str(plain)}, headers=AUTH)
    assert loose.status_code == 201  # v1.21.1: pasta sem git também vira projeto da barra lateral
    assert loose.json()["repositorio"]["path"] == str(plain.resolve())
    assert Path(vault.project("Sem Git").meta["diretorio"]).expanduser() == plain.resolve()


def test_route_agents_of_the_tab(core, settings):
    client, app = core
    roles = client.get("/projetos/agentes", headers=AUTH).json()
    assert [r["papel"] for r in roles] == ["gerente", "arquiteto"]
    assert all(r["agente"] == "" for r in roles)  # os padrões não existem nesta galeria
    from harness_core.agents import AgentStore

    AgentStore(settings.home).save({"name": "Dédalo", "cli": "claude"})
    roles = {r["papel"]: r["agente"] for r in client.get("/projetos/agentes", headers=AUTH).json()}
    assert roles == {"gerente": "", "arquiteto": "dedalo"}
    changed = client.put("/ajustes", json={"projetos_agentes": {"gerente": "dedalo"}}, headers=AUTH)
    assert changed.status_code == 200
    assert changed.json()["projetos_agentes"] == {"gerente": "dedalo", "arquiteto": "dedalo"}
    assert client.put("/ajustes", json={"projetos_agentes": {"faxineiro": "x"}}, headers=AUTH).status_code == 400
    assert client.put("/ajustes", json={"projetos_agentes": {"gerente": "Não Vale"}}, headers=AUTH).status_code == 400


def test_route_agent_request_creates_the_roadmap(core, vault, settings):
    client, _ = core
    got = client.get(f"/projetos/{NAME}/pedido", params={"papel": "gerente"}, headers=AUTH)
    assert got.status_code == 200, got.text
    body = got.json()
    roadmap = vault.root / "01-PROJETOS" / NAME / f"Roadmap de {NAME}.md"
    assert roadmap.is_file() and str(roadmap) in body["texto"]
    # o diretorio: da nota não existe nesta máquina: o agente abre no Brain
    assert body["pasta"] == str(vault.root)
    assert client.get(f"/projetos/{NAME}/pedido", params={"papel": "outro"}, headers=AUTH).status_code == 400
