"""v1.9.0: a MÊTIS tem pastas próprias e `metis projetos migrar` traz o que morava na pasta antiga."""

from __future__ import annotations

import json
import os
import subprocess
from pathlib import Path

import pytest

from harness_core import cli, pastas
from harness_core.config import DEFAULT_PROJECTS, DEFAULT_WORKTREES
from harness_core.model_usage import ModelUsage


@pytest.fixture(autouse=True)
def git_identity(monkeypatch):
    for key, value in {"GIT_AUTHOR_NAME": "Teste", "GIT_AUTHOR_EMAIL": "t@t", "GIT_COMMITTER_NAME": "Teste", "GIT_COMMITTER_EMAIL": "t@t"}.items():
        monkeypatch.setenv(key, value)


def git(*args: str, cwd: Path) -> str:
    return subprocess.run(["git", *args], cwd=cwd, check=True, capture_output=True, text=True).stdout


def make_repo(path: Path) -> Path:
    path.mkdir(parents=True)
    git("init", "-q", "-b", "main", cwd=path)
    (path / "a.txt").write_text("a")
    git("add", ".", cwd=path)
    git("commit", "-q", "-m", "a", cwd=path)
    return path


def worktree_paths(repo: Path) -> list[str]:
    return [line.split(" ", 1)[1] for line in git("worktree", "list", "--porcelain", cwd=repo).splitlines() if line.startswith("worktree ")]


@pytest.fixture
def world(tmp_path):
    """Um Mac de mentira: a pasta antiga com dois projetos, worktrees, o Brain e os dados da MÊTIS."""
    old = tmp_path / "antiga"
    site = make_repo(old / "projects" / "site")
    solto = make_repo(old / "solto")
    fora = make_repo(tmp_path / "Documents" / "projetos" / "loja")
    wt_site = old / "workspaces" / "site" / "tarefa"
    wt_site.parent.mkdir(parents=True)
    git("worktree", "add", "-q", "-b", "tarefa", str(wt_site), cwd=site)
    inside = site / ".claude" / "worktrees" / "dentro"
    git("worktree", "add", "-q", "-b", "dentro", str(inside), cwd=site)
    wt_loja = old / "workspaces" / "loja" / "ajuste"
    wt_loja.parent.mkdir(parents=True)
    git("worktree", "add", "-q", "-b", "ajuste", str(wt_loja), cwd=fora)

    home = tmp_path / "harness"
    home.mkdir()
    projects = [
        {"id": "site", "name": "Site", "path": str(site)},
        {"id": "solto", "name": "solto", "path": str(solto)},
        {"id": "loja", "name": "Loja", "path": str(fora)},
    ]
    (home / "projects.json").write_text(json.dumps(projects))
    (home / "kanban-auto.json").write_text(json.dumps({"limite": 3, "itens": [{"id": "1", "pasta": str(wt_site)}, {"id": "2", "pasta": str(fora)}]}))
    lote = {"id": "l1", "projeto": "site", "repo": str(site), "pasta": str(wt_site), "tarefas": [{"tarefa": "t1", "pasta": str(wt_site)}, {"tarefa": "t2", "pasta": str(fora)}]}
    (home / "kanban-lotes.json").write_text(json.dumps({"lotes": [lote]}))
    (home / "agentes").mkdir()
    (home / "agentes" / "ana.md").write_text(f"---\nnome: Ana\npasta: {site}\n---\nRode {site}/tools/x.py e não {site}-velho/y.py\n")
    vault = tmp_path / "Brain"
    (vault / "01-PROJETOS" / "Site").mkdir(parents=True)
    (vault / "01-PROJETOS" / "Site" / "Site.md").write_text(f'---\ntipo: projeto\ndiretorio: "{site}"\n---\n\n# Site\n\nMorava em {site}.\n')
    (vault / "01-PROJETOS" / "Loja").mkdir(parents=True)
    (vault / "01-PROJETOS" / "Loja" / "Loja.md").write_text(f"---\ntipo: projeto\ndiretorio: {fora}\n---\n")
    claude = tmp_path / ".claude"
    (claude / "projects" / pastas.claude_folder_name(str(wt_site))).mkdir(parents=True)
    (claude / "projects" / pastas.claude_folder_name(str(wt_site)) / "s1.jsonl").write_text("{}\n")
    return {
        "tmp": tmp_path, "old": old, "home": home, "vault": vault, "claude": claude,
        "site": site, "solto": solto, "fora": fora, "wt_site": wt_site, "inside": inside, "wt_loja": wt_loja,
        "projects": projects, "new_projects": tmp_path / "metis" / "projetos", "new_worktrees": tmp_path / "metis" / "worktrees",
    }  # fmt: skip


def plan_for(world) -> pastas.Plan:
    return pastas.build_plan(world["projects"], world["new_projects"], world["new_worktrees"], world["old"], world["old"] / "workspaces")


def test_as_pastas_padrao_sao_da_metis():
    assert DEFAULT_PROJECTS == Path.home() / "metis" / "projetos"
    assert DEFAULT_WORKTREES == Path.home() / "metis" / "worktrees"


def test_plano_so_mostra_e_nao_mexe(world):
    plan = plan_for(world)
    moves = {str(m.source): str(m.target) for p in plan.projects for m in p.moves}
    assert moves == {
        str(world["site"]): str(world["new_projects"] / "site"),
        str(world["wt_site"]): str(world["new_worktrees"] / "site" / "tarefa"),
        str(world["solto"]): str(world["new_projects"] / "solto"),
        # O repositório fora da pasta antiga fica; a worktree dele na pasta antiga vem.
        str(world["wt_loja"]): str(world["new_worktrees"] / "loja" / "ajuste"),
    }
    # A worktree de dentro do repositório vai junto com ele, sem movimento próprio.
    assert plan.mapping()[str(world["inside"])] == str(world["new_projects"] / "site" / ".claude" / "worktrees" / "dentro")
    assert world["site"].is_dir() and not world["new_projects"].exists()
    assert plan.problems == []


def test_aplicar_move_e_conserta_git_e_caminhos(world):
    (world["solto"] / "core" / ".venv").mkdir(parents=True)
    (world["solto"] / "core" / ".venv" / "pyvenv.cfg").write_text("home = /x\n")
    done = pastas.apply(plan_for(world), world["home"], world["vault"], [world["claude"]], check_busy=False)
    assert sorted(done["movidos"]) == ["Loja", "Site", "solto"] and done["falhas"] == []
    assert done["recriar"] == [str(world["new_projects"] / "solto" / "core")]
    site = world["new_projects"] / "site"
    assert (site / "a.txt").is_file() and not world["site"].exists()
    # O git enxerga as worktrees nos lugares novos, nos dois sentidos.
    assert worktree_paths(site) == [str(site), str(site / ".claude" / "worktrees" / "dentro"), str(world["new_worktrees"] / "site" / "tarefa")]
    assert git("status", "--short", cwd=world["new_worktrees"] / "site" / "tarefa") == ""
    assert git("rev-parse", "--abbrev-ref", "HEAD", cwd=site / ".claude" / "worktrees" / "dentro").strip() == "dentro"
    assert worktree_paths(world["fora"])[1] == str(world["new_worktrees"] / "loja" / "ajuste")
    # Lista de projetos, coluna Auto, agentes e Brain apontam para o lugar novo.
    paths = {p["id"]: p["path"] for p in json.loads((world["home"] / "projects.json").read_text())}
    assert paths == {"site": str(site), "solto": str(world["new_projects"] / "solto"), "loja": str(world["fora"])}
    auto = json.loads((world["home"] / "kanban-auto.json").read_text())
    assert [i["pasta"] for i in auto["itens"]] == [str(world["new_worktrees"] / "site" / "tarefa"), str(world["fora"])]
    # O lote (v1.9.0) guarda o repositório, a worktree dele e a de cada tarefa: tudo segue junto.
    lote = json.loads((world["home"] / "kanban-lotes.json").read_text())["lotes"][0]
    assert lote["repo"] == str(site) and lote["pasta"] == str(world["new_worktrees"] / "site" / "tarefa")
    assert [t["pasta"] for t in lote["tarefas"]] == [str(world["new_worktrees"] / "site" / "tarefa"), str(world["fora"])]
    agent = (world["home"] / "agentes" / "ana.md").read_text()
    assert f"pasta: {site}\n" in agent and f"Rode {site}/tools/x.py" in agent
    assert f"{world['site']}-velho/y.py" in agent  # outra pasta com o mesmo começo não muda
    note = (world["vault"] / "01-PROJETOS" / "Site" / "Site.md").read_text()
    assert f'diretorio: "{site}"' in note and f"Morava em {world['site']}." in note  # só o frontmatter
    assert (world["vault"] / "01-PROJETOS" / "Loja" / "Loja.md").read_text().count(str(world["fora"])) == 1
    # O histórico do Claude segue a worktree; o registro guarda antigo → novo.
    moved_history = world["claude"] / "projects" / pastas.claude_folder_name(str(world["new_worktrees"] / "site" / "tarefa"))
    assert (moved_history / "s1.jsonl").is_file()
    record = pastas.load_record(world["home"])
    assert record[str(world["wt_site"])] == str(world["new_worktrees"] / "site" / "tarefa")
    # Rodar de novo não tem mais nada a fazer.
    again = pastas.build_plan(json.loads((world["home"] / "projects.json").read_text()), world["new_projects"], world["new_worktrees"], world["old"], world["old"] / "workspaces")
    assert again.empty


def test_destino_ocupado_deixa_o_projeto_onde_esta(world):
    (world["new_projects"] / "site").mkdir(parents=True)
    plan = plan_for(world)
    assert "site" not in {p.id for p in plan.projects}
    assert any("já existe" in problem for problem in plan.problems)
    pastas.apply(plan, world["home"], world["vault"], [world["claude"]], check_busy=False)
    assert world["site"].is_dir() and world["wt_site"].is_dir()
    assert worktree_paths(world["site"])[2] == str(world["wt_site"])


def test_falha_no_meio_desfaz_o_projeto(world, monkeypatch):
    def broken(repo, worktrees):
        raise pastas.MigrationError("repair quebrado")

    plan = plan_for(world)
    real = pastas._repair
    calls = {"n": 0}

    def first_fails(repo, worktrees):
        calls["n"] += 1
        if calls["n"] == 1:
            broken(repo, worktrees)
        return real(repo, worktrees)

    monkeypatch.setattr(pastas, "_repair", first_fails)
    done = pastas.apply(plan, world["home"], world["vault"], [world["claude"]], check_busy=False)
    assert any(f.startswith("Site:") for f in done["falhas"])
    assert world["site"].is_dir() and world["wt_site"].is_dir() and not (world["new_projects"] / "site").exists()
    assert worktree_paths(world["site"]) == [str(world["site"]), str(world["inside"]), str(world["wt_site"])]
    assert git("status", "--short", cwd=world["wt_site"]) == ""
    paths = {p["id"]: p["path"] for p in json.loads((world["home"] / "projects.json").read_text())}
    assert paths["site"] == str(world["site"])  # o caminho do que não mudou fica


def test_pasta_em_uso_trava_tudo(world, monkeypatch):
    monkeypatch.setattr(pastas, "busy_folders", lambda roots: ["zsh (pid 1) em /x"])
    with pytest.raises(pastas.MigrationError, match="feche antes"):
        pastas.apply(plan_for(world), world["home"], world["vault"], [world["claude"]])
    assert world["site"].is_dir()


def test_translate_e_texto():
    mapping = {"/a/orca/x": "/a/metis/x", "/a/orca/x/sub": "/b/sub"}
    assert pastas.translate("/a/orca/x/core", mapping) == "/a/metis/x/core"
    assert pastas.translate("/a/orca/x/sub/y", mapping) == "/b/sub/y"
    assert pastas.translate("/a/orca/xy", mapping) == "/a/orca/xy"
    assert pastas.replace_in_text("cd /a/orca/x; ls /a/orca/xy", mapping) == "cd /a/metis/x; ls /a/orca/xy"


def test_uso_dos_modelos_acha_o_projeto_pelo_caminho_novo(tmp_path):
    usage = ModelUsage(lambda: {}, lambda: [], tmp_path / "wt", moved=lambda: {"/velho/wt/repo/x": str(tmp_path / "wt" / "repo" / "x")})
    assert usage.project_of("/velho/wt/repo/x/core", [], {"/velho/wt/repo/x": str(tmp_path / "wt" / "repo" / "x")}) == "repo"
    assert usage.project_of("/velho/wt/repo/x", []) == "repo"


def test_cli_nao_aplica_com_a_metis_ligada(tmp_path, monkeypatch, capsys):
    home = tmp_path / "h"
    home.mkdir()
    (home / "projects.json").write_text("[]")
    (home / "runtime.json").write_text(json.dumps({"pid": os.getpid(), "url": "http://127.0.0.1:1", "token": "x"}))
    monkeypatch.setenv("HARNESS_HOME", str(home))
    monkeypatch.setenv("BRAIN_VAULT", str(tmp_path / "Brain"))
    assert cli.main(["projetos", "migrar", "--aplicar"]) == 1
    assert "metis desligar" in capsys.readouterr().err
    assert cli.main(["projetos", "migrar"]) == 0
    assert "nada a migrar" in capsys.readouterr().out
