"""v0.9.9: adicionar projeto: repositórios do Mac, clonar de uma URL, criar."""

from __future__ import annotations

import subprocess
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from harness_core.app import create_app
from harness_core.projects import ProjectError, clone_repo, create_repo, find_repos, repo_name_from_url

from .conftest import TOKEN

AUTH = {"X-Harness-Token": TOKEN}


@pytest.fixture(autouse=True)
def git_identity(monkeypatch):
    for key, value in {"GIT_AUTHOR_NAME": "Teste", "GIT_AUTHOR_EMAIL": "t@t", "GIT_COMMITTER_NAME": "Teste", "GIT_COMMITTER_EMAIL": "t@t"}.items():
        monkeypatch.setenv(key, value)


def make_repo(path: Path) -> Path:
    path.mkdir(parents=True)
    subprocess.run(["git", "init", "-q", "-b", "main", str(path)], check=True)
    (path / "a.txt").write_text("a")
    subprocess.run(["git", "-C", str(path), "add", "."], check=True)
    subprocess.run(["git", "-C", str(path), "commit", "-q", "-m", "a"], check=True)
    return path


def test_find_repos_skips_added_worktrees_and_deep_folders(tmp_path):
    home = tmp_path / "home"
    a = make_repo(home / "Documents" / "projetos" / "loja")
    b = make_repo(home / "metis" / "projetos" / "site")
    make_repo(home / "Documents" / "projetos" / "x" / "y" / "fundo")  # 3 níveis: fora
    wt = home / "metis" / "worktrees"
    worktree = wt / "site" / "tarefa"
    worktree.parent.mkdir(parents=True)
    subprocess.run(["git", "-C", str(b), "worktree", "add", "-q", "-b", "tarefa", str(worktree)], check=True)
    (home / "Documents" / "node_modules" / "pkg" / ".git").mkdir(parents=True)
    found = find_repos([{"path": str(b)}], wt, home=home)
    paths = [f["path"] for f in found]
    assert str(a.resolve()) in paths
    assert str(b.resolve()) not in paths  # já é projeto
    assert all("worktrees" not in p and "node_modules" not in p and "fundo" not in p for p in paths)


def test_repo_name_from_url():
    assert repo_name_from_url("https://github.com/dono/loja.git") == "loja"
    assert repo_name_from_url("git@github.com:dono/site.git") == "site"
    assert repo_name_from_url("https://gitlab.com/g/sub/app/") == "app"


def test_clone_and_create(tmp_path):
    origin = make_repo(tmp_path / "origem" / "loja")
    cloned = clone_repo(str(origin), tmp_path / "dest")
    assert cloned == tmp_path / "dest" / "loja" and (cloned / "a.txt").read_text() == "a"
    with pytest.raises(ProjectError, match="já existe"):
        clone_repo(str(origin), tmp_path / "dest")
    with pytest.raises(ProjectError, match="inválido"):
        clone_repo("--upload-pack=x", tmp_path / "dest")
    with pytest.raises(ProjectError, match="não clonou"):
        clone_repo(str(tmp_path / "nao-existe.git"), tmp_path / "dest2")

    made = create_repo("Meu Projeto Novo", tmp_path / "novos")
    assert made == tmp_path / "novos" / "meu-projeto-novo"
    assert (made / "README.md").read_text() == "# Meu Projeto Novo\n"
    log = subprocess.run(["git", "-C", str(made), "log", "--oneline"], capture_output=True, text=True).stdout
    assert "Início do projeto" in log
    with pytest.raises(ProjectError, match="já existe"):
        create_repo("Meu Projeto Novo", tmp_path / "novos")


def test_create_repo_cleans_up_when_git_fails(tmp_path, monkeypatch):
    from harness_core import projects as projects_mod

    real = projects_mod._git

    def slow_commit(args, cwd=None, timeout=30):
        if "commit" in args:
            raise subprocess.TimeoutExpired(["git", *args], timeout)
        return real(args, cwd=cwd, timeout=timeout)

    monkeypatch.setattr(projects_mod, "_git", slow_commit)
    with pytest.raises(ProjectError, match="demorou demais"):
        create_repo("Travado", tmp_path / "novos")
    assert not (tmp_path / "novos" / "travado").exists()  # sem pasta pela metade


def test_routes(settings, accounts, tmp_path, monkeypatch):
    monkeypatch.setenv("HOME", str(tmp_path / "home"))
    origin = make_repo(tmp_path / "origem" / "blog")
    app = create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False, run_scheduler=False)
    with TestClient(app) as client:
        made = client.post("/projects/criar", json={"nome": "Caderno", "pasta": str(tmp_path / "p")}, headers=AUTH)
        assert made.status_code == 201 and made.json()["name"] == "Caderno"
        cloned = client.post("/projects/clone", json={"url": str(origin), "pasta": str(tmp_path / "p")}, headers=AUTH)
        assert cloned.status_code == 201 and cloned.json()["name"] == "blog"
        names = {p["name"] for p in client.get("/projects", headers=AUTH).json()}
        assert {"Caderno", "blog"} <= names
        # v1.9.0: sem pasta, vai para a pasta de projetos da MÊTIS, não para onde os outros moram.
        again = client.post("/projects/criar", json={"nome": "Outro"}, headers=AUTH)
        assert again.status_code == 201 and Path(again.json()["path"]).parent == settings.projects.resolve()
        bad = client.post("/projects/clone", json={"url": str(origin), "pasta": str(tmp_path / "p")}, headers=AUTH)
        assert bad.status_code == 400 and "já existe" in bad.json()["detail"]
        sug = client.get("/projects/sugestoes", headers=AUTH).json()
        assert sug["pasta_padrao"] == str(settings.projects) and isinstance(sug["repositorios"], list)
        assert sug["pasta_worktrees"] == str(settings.worktrees)
        assert client.get("/projects/sugestoes").status_code == 401


def test_folder_without_git_opens_as_project(settings, accounts, tmp_path):
    """v1.21.1: pasta sem git abre como projeto, com uma pasta principal só e sem worktrees."""
    folder = tmp_path / "solta" / "site-antigo"
    folder.mkdir(parents=True)
    (folder / "index.html").write_text("oi")
    app = create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False, run_scheduler=False)
    with TestClient(app) as client:
        added = client.post("/projects", json={"path": str(folder)}, headers=AUTH)
        assert added.status_code == 201
        project = added.json()
        assert project["name"] == "site-antigo" and project["path"] == str(folder.resolve())
        again = client.post("/projects", json={"path": str(folder)}, headers=AUTH).json()
        assert again["id"] == project["id"]  # não duplica
        trees = client.get(f"/projects/{project['id']}/worktrees", headers=AUTH).json()
        assert trees == [{"path": project["path"], "head": None, "branch": None, "detached": False, "locked": False, "prunable": False,
                          "bare": False, "main": True, "git": False, "changes": 0, "ahead": 0, "behind": 0, "missing": False}]  # fmt: skip
        nova = client.post(f"/projects/{project['id']}/worktrees", json={"name": "x"}, headers=AUTH)
        assert nova.status_code == 400 and "não tem git" in nova.json()["detail"]
        missing = client.post("/projects", json={"path": str(tmp_path / "nao-existe")}, headers=AUTH)
        assert missing.status_code == 400 and "não encontrada" in missing.json()["detail"]
