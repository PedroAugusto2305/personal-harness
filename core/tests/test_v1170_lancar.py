"""v1.17.0 (tarefa c43ec0ce): lançar a versão nova da MÊTIS sem passos à mão e procurar a versão
nova só no repositório principal. Com repositórios git de verdade e um "GitHub" local (um
repositório sem pasta de trabalho), nunca o GitHub de verdade."""

from __future__ import annotations

import asyncio
import json
import os
import shutil
import subprocess
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from harness_core import lancar, updates
from harness_core.app import create_app

from .conftest import TOKEN
from .test_v190_lote import TASKS, Bed, commit, sh

AUTH = {"X-Harness-Token": TOKEN}
OK = [("core", ["true"])]


@pytest.fixture(autouse=True)
def git_identity(tmp_path, monkeypatch):
    """Git isolado da máquina: sem a assinatura nem o nome do Pedro."""
    config = tmp_path / "gitconfig"
    config.write_text("", encoding="utf-8")
    monkeypatch.setenv("GIT_CONFIG_GLOBAL", str(config))
    monkeypatch.setenv("GIT_CONFIG_NOSYSTEM", "1")
    for key in ("GIT_AUTHOR_NAME", "GIT_COMMITTER_NAME"):
        monkeypatch.setenv(key, "Teste")
    for key in ("GIT_AUTHOR_EMAIL", "GIT_COMMITTER_EMAIL"):
        monkeypatch.setenv(key, "teste@exemplo.invalid")
    monkeypatch.delenv("HARNESS_SESSION_ID", raising=False)


VERSION_FILES = {
    "core/pyproject.toml": '[project]\nname = "harness-core"\nversion = "1.0.0"\n\n[tool.x]\nversion = "9.9.9"\n',
    "core/uv.lock": 'version = 1\n\n[[package]]\nname = "anyio"\nversion = "4.0.0"\n\n[[package]]\nname = "harness-core"\nversion = "1.0.0"\nsource = { editable = "." }\n',
    "app/package.json": '{\n  "name": "harness-app",\n  "private": true,\n  "version": "1.0.0",\n  "dependencies": {\n    "react": "^19.0.0"\n  }\n}\n',
    "app/package-lock.json": '{\n  "name": "harness-app",\n  "version": "1.0.0",\n  "lockfileVersion": 3,\n  "requires": true,\n  "packages": {\n    "": {\n      "name": "harness-app",\n      "version": "1.0.0"\n    },\n    "node_modules/react": {\n      "version": "19.0.0"\n    }\n  }\n}\n',
    "app/src-tauri/tauri.conf.json": '{\n  "productName": "MÊTIS",\n  "version": "1.0.0"\n}\n',
    "app/src-tauri/Cargo.toml": '[package]\nname = "harness"\nversion = "1.0.0"\n\n[dependencies]\nserde = { version = "1" }\n',
    "app/src-tauri/Cargo.lock": 'version = 4\n\n[[package]]\nname = "harness"\nversion = "1.0.0"\n\n[[package]]\nname = "serde"\nversion = "1.0.0"\n',
    "CHANGELOG.md": "# Mudanças da MÊTIS\n\nCada versão, da mais nova para a mais velha.\n\n## v1.0.0 · o começo\n\n- Primeira versão.\n",
    "scripts/instalar.sh": (Path(__file__).resolve().parents[2] / "scripts/instalar.sh").read_text(encoding="utf-8"),
}


def git(cwd, *args, check=True) -> str:
    return sh(cwd, *args, check=check)


class Metis:
    """Um repositório da MÊTIS com a v1.0.0 marcada, publicado num "GitHub" local."""

    def __init__(self, tmp_path: Path):
        self.tmp = tmp_path
        self.origin = tmp_path / "github.git"
        git(tmp_path, "init", "-q", "--bare", "-b", "main", str(self.origin))
        self.repo = tmp_path / "metis"
        self.repo.mkdir()
        git(self.repo, "init", "-q", "-b", "main")
        for name, text in VERSION_FILES.items():
            path = self.repo / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding="utf-8")
        git(self.repo, "add", "-A")
        git(self.repo, "commit", "-q", "-m", "feat: o começo")
        git(self.repo, "tag", "-a", "v1.0.0", "-m", "MÊTIS v1.0.0")
        git(self.repo, "remote", "add", "origin", str(self.origin))
        git(self.repo, "push", "-q", "origin", "main", "v1.0.0")
        self.home = tmp_path / "home"

    def commit(self, name: str, message: str, text: str | None = None) -> None:
        commit(self.repo, name, text if text is not None else f"{message}\n", message)

    def remote_tags(self) -> list[str]:
        return git(self.origin, "tag", "--list").split()

    def version(self, name: str) -> str:
        return (self.repo / name).read_text(encoding="utf-8")


@pytest.fixture
def metis(tmp_path) -> Metis:
    return Metis(tmp_path)


# --- regras da versão ---------------------------------------------------------------------


def test_semver_from_commits():
    def c(subject, body=""):
        return lancar.parse_commit("x", subject, body)

    assert lancar.level([c("docs: plano"), c("test: mais um")]) is None
    assert lancar.level([c("fix: botão"), c("docs: x")]) == "correcao"
    assert lancar.level([c("fix: botão"), c("feat(kanban): coluna nova")]) == "menor"
    assert lancar.level([c("feat!: troca o núcleo")]) == "maior"
    assert lancar.level([c("refactor: x", "BREAKING CHANGE: a API mudou")]) == "maior"
    assert lancar.level([c("ajuste sem prefixo")]) == "correcao"  # fora do padrão ainda é mudança
    assert lancar.level([c("chore: v1.4.0, a versão do lote")]) is None  # o commit de versão não conta
    assert lancar.bump("v1.16.0", "menor") == "v1.17.0"
    assert lancar.bump("v1.16.0", "correcao") == "v1.16.1"
    assert lancar.bump("v1.16.3", "maior") == "v2.0.0"


def test_changelog_entry_reads_like_the_others():
    commits = [lancar.parse_commit("a", "feat: avisos do Mac claros (v1.16.0)"), lancar.parse_commit("b", "fix: sino sem número"),
               lancar.parse_commit("c", "docs: plano"), lancar.parse_commit("d", "chore: v1.16.0, avisos")]  # fmt: skip
    entry, title = lancar.changelog_entry("v1.17.0", "v1.16.0", commits)
    assert title == "avisos do Mac claros"
    assert entry.startswith("## v1.17.0 · avisos do Mac claros\n")
    assert "- **Novidades:** avisos do Mac claros." in entry and "- **Correções:** sino sem número." in entry
    assert "plano" not in entry and "chore" not in entry
    text = "# Mudanças\n\nIntro.\n\n## v1.16.0 · antes\n"
    added = lancar.add_changelog(text, "v1.17.0", entry)
    assert added.index("## v1.17.0") < added.index("## v1.16.0") and added.startswith("# Mudanças\n\nIntro.\n\n## v1.17.0")
    assert lancar.add_changelog(added, "v1.17.0", entry) is None  # não repete


# --- lançar -------------------------------------------------------------------------------


def test_launch_by_hand_bumps_tags_and_pushes(metis):
    metis.commit("tela.txt", "feat: tela nova")
    metis.commit("botao.txt", "fix: botão que sumia")
    metis.commit("plano.md", "docs: plano")
    steps = []
    state = lancar.launch(metis.repo, metis.home, checks=OK, on_step=steps.append)

    assert state["estado"] == "publicada" and state["versao"] == "v1.1.0" and state["anterior"] == "v1.0.0"
    assert [s["estado"] for s in steps][-1] == "publicada" and steps[0]["estado"] == "lancando"
    # O main daqui, o do "GitHub" e a tag anotada estão no commit da versão.
    tip = git(metis.repo, "rev-parse", "main")
    assert git(metis.origin, "rev-parse", "main") == tip == state["commit"]
    assert git(metis.repo, "cat-file", "-t", "v1.1.0") == "tag" and "v1.1.0" in metis.remote_tags()
    assert git(metis.repo, "log", "-1", "--format=%s", "main") == "chore: v1.1.0, tela nova"
    # A versão em todos os arquivos, e a pasta do main andou junto, limpa.
    assert 'version = "1.1.0"' in metis.version("core/pyproject.toml") and 'version = "9.9.9"' in metis.version("core/pyproject.toml")
    assert 'name = "harness-core"\nversion = "1.1.0"' in metis.version("core/uv.lock") and '"anyio"\nversion = "4.0.0"' in metis.version("core/uv.lock")
    lock = json.loads(metis.version("app/package-lock.json"))
    assert lock["version"] == lock["packages"][""]["version"] == "1.1.0" and lock["packages"]["node_modules/react"]["version"] == "19.0.0"
    assert json.loads(metis.version("app/package.json"))["version"] == "1.1.0"
    assert json.loads(metis.version("app/src-tauri/tauri.conf.json"))["version"] == "1.1.0"
    assert 'version = "1.1.0"' in metis.version("app/src-tauri/Cargo.toml") and 'version = "1"' in metis.version("app/src-tauri/Cargo.toml")
    assert 'name = "harness"\nversion = "1.1.0"' in metis.version("app/src-tauri/Cargo.lock")
    changelog = metis.version("CHANGELOG.md")
    assert changelog.index("## v1.1.0 · tela nova") < changelog.index("## v1.0.0")
    assert git(metis.repo, "status", "--porcelain") == ""
    # Nenhuma worktree temporária ficou para trás; o estado e o registro ficam na pasta de dados.
    assert len(git(metis.repo, "worktree", "list").splitlines()) == 1
    assert lancar.read_state(metis.home)["estado"] == "publicada" and Path(state["log"]).name == "v1.1.0.log"
    assert "preparando a v1.1.0" in Path(state["log"]).read_text(encoding="utf-8")
    # Logo depois, nada a lançar.
    assert lancar.launch(metis.repo, metis.home, checks=OK)["estado"] == "nada"


def test_launch_from_a_worktree_uses_the_main_repo(metis):
    wt = metis.tmp / "wt"
    git(metis.repo, "worktree", "add", "-q", "-b", "tarefa", str(wt))
    metis.commit("tela.txt", "feat: tela nova")
    state = lancar.launch(wt, metis.home, checks=OK)
    assert state["estado"] == "publicada" and Path(state["repo"]) == metis.repo.resolve()
    assert git(wt, "rev-parse", "HEAD") != git(metis.repo, "rev-parse", "main")  # a worktree da tarefa não mexeu
    assert lancar.is_metis_repo(wt, metis.repo) and not lancar.is_metis_repo(metis.tmp, metis.repo)


def test_red_main_stops_before_anything_changes(metis):
    metis.commit("tela.txt", "feat: tela nova")
    before = git(metis.repo, "rev-parse", "main")
    state = lancar.launch(metis.repo, metis.home, checks=[("core", ["sh", "-c", "echo '1 failed'; exit 1"])])
    assert state["estado"] == "erro" and "não está verde" in state["erro"] and "1 failed" in state["erro"]
    assert git(metis.repo, "rev-parse", "main") == before and "v1.1.0" not in git(metis.repo, "tag", "--list")
    assert len(git(metis.repo, "worktree", "list").splitlines()) == 1
    assert "1 failed" in Path(state["log"]).read_text(encoding="utf-8")


def test_blocked_push_leaves_the_version_ready_and_publish_sends_it(metis):
    hook = metis.origin / "hooks" / "pre-receive"
    hook.write_text("#!/bin/sh\necho 'push bloqueado pela proteção' >&2\nexit 1\n", encoding="utf-8")
    hook.chmod(0o755)
    metis.commit("tela.txt", "fix: tela que piscava")
    state = lancar.launch(metis.repo, metis.home, checks=OK)
    assert state["estado"] == "publicar" and state["versao"] == "v1.0.1" and "bloqueado" in state["push_erro"]
    # A versão está pronta aqui: tag e main (a MÊTIS instalada já enxerga), nada no GitHub.
    assert "v1.0.1" in git(metis.repo, "tag", "--list") and "v1.0.1" not in metis.remote_tags()
    assert updates.tags(metis.repo)[0] == "v1.0.1"
    # Ainda bloqueado: continua esperando o push.
    assert lancar.publish(metis.home)["estado"] == "publicar"
    hook.unlink()
    published = []
    assert lancar.publish(metis.home, on_step=published.append)["estado"] == "publicada"
    assert "v1.0.1" in metis.remote_tags() and git(metis.origin, "rev-parse", "main") == git(metis.repo, "rev-parse", "main")
    assert published[0]["estado"] == "publicada"
    with pytest.raises(lancar.LaunchError, match="nenhuma|não há"):
        lancar.publish(metis.home)


def test_version_already_bumped_by_a_task_is_kept(metis):
    pyproject = metis.version("core/pyproject.toml").replace('version = "1.0.0"', 'version = "1.2.0"', 1)
    (metis.repo / "core/pyproject.toml").write_text(pyproject, encoding="utf-8")
    changelog = metis.version("CHANGELOG.md").replace("## v1.0.0", "## v1.2.0 · escrita pela tarefa\n\n- Detalhe.\n\n## v1.0.0")
    (metis.repo / "CHANGELOG.md").write_text(changelog, encoding="utf-8")
    git(metis.repo, "add", "-A")
    git(metis.repo, "commit", "-q", "-m", "feat: coisa grande")
    assert lancar.plan(metis.repo).versao == "v1.2.0"
    state = lancar.launch(metis.repo, metis.home, checks=OK)
    assert state["versao"] == "v1.2.0"
    text = metis.version("CHANGELOG.md")
    assert text.count("## v1.2.0") == 1 and "escrita pela tarefa" in text
    assert json.loads(metis.version("app/package.json"))["version"] == "1.2.0"  # os outros arquivos acompanham


def test_docs_only_launches_nothing_and_asked_version_must_grow(metis):
    metis.commit("plano.md", "docs: plano")
    assert lancar.plan(metis.repo) is None
    state = lancar.launch(metis.repo, metis.home, checks=OK)
    assert state["estado"] == "nada" and git(metis.repo, "tag", "--list") == "v1.0.0"
    with pytest.raises(lancar.LaunchError, match="não é maior"):
        lancar.plan(metis.repo, versao="v0.9.0")
    assert lancar.plan(metis.repo, versao="v1.5.0").versao == "v1.5.0"


def test_github_ahead_comes_by_fast_forward_and_divergence_stops(metis):
    other = metis.tmp / "outro-mac"
    git(metis.tmp, "clone", "-q", str(metis.origin), str(other))
    commit(other, "de-la.txt", "x\n", "feat: feito em outro lugar")
    git(other, "push", "-q", "origin", "main")
    state = lancar.launch(metis.repo, metis.home, checks=OK)
    assert state["estado"] == "publicada" and state["versao"] == "v1.1.0"
    assert (metis.repo / "de-la.txt").exists()

    commit(other, "outro.txt", "y\n", "fix: lá")
    git(other, "pull", "-q", "--rebase", "origin", "main")
    git(other, "push", "-q", "origin", "main")
    metis.commit("aqui.txt", "fix: aqui")
    before = git(metis.repo, "rev-parse", "main")
    state = lancar.launch(metis.repo, metis.home, checks=OK)
    assert state["estado"] == "erro" and "divergiram" in state["erro"] and git(metis.repo, "rev-parse", "main") == before


def test_one_launch_at_a_time(metis):
    with lancar._Lock(metis.home):
        assert lancar.running(metis.home)
        with pytest.raises(lancar.LaunchError, match="já há um lançamento"):
            lancar.launch(metis.repo, metis.home, checks=OK)
    assert not lancar.running(metis.home)


# --- metis lancar -------------------------------------------------------------------------


def test_cli_in_an_agent_terminal_leaves_the_push_to_pedro(metis, monkeypatch, capsys):
    from harness_core import cli

    monkeypatch.setenv("HARNESS_HOME", str(metis.home))
    monkeypatch.setenv("HARNESS_SESSION_ID", "s1")
    metis.commit("tela.txt", "feat: tela nova")
    assert cli.main(["lancar", "--repo", str(metis.repo), "--simular"]) == 0
    out = capsys.readouterr().out
    assert "v1.0.0 → v1.1.0" in out and "## v1.1.0 · tela nova" in out and "v1.1.0" not in git(metis.repo, "tag", "--list")
    assert cli.main(["lancar", "--repo", str(metis.repo), "--sem-testes"]) == 0
    out = capsys.readouterr().out
    assert "sem push" in out and "pronta, falta publicar" in out
    assert "v1.1.0" in git(metis.repo, "tag", "--list") and "v1.1.0" not in metis.remote_tags()
    assert cli.main(["lancar", "--publicar"]) == 0 and "v1.1.0" in metis.remote_tags()
    assert cli.main(["lancar", "--ver"]) == 0 and "publicada" in capsys.readouterr().out


# --- o núcleo: rotas, sino e fim do lote ----------------------------------------------------


@pytest.fixture
def core(settings, accounts, metis, monkeypatch):
    # O repositório da MÊTIS deste núcleo é o de teste, nunca o de verdade.
    real = updates.install_info
    monkeypatch.setattr(updates, "install_info", lambda home, core_dir=None: {**real(home), "repositorio": str(metis.repo)})
    app = create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False, run_scheduler=False)
    with TestClient(app) as client:
        yield client, app


def wait_launch(home: Path) -> dict:
    for _ in range(200):
        state = lancar.read_state(home)
        if state.get("estado") not in (None, "lancando") and not lancar.running(home):
            return state
        asyncio.run(asyncio.sleep(0.05))
    raise AssertionError("o lançamento não terminou")


def test_routes_launch_in_background_and_the_bell_publishes(core, metis, settings, monkeypatch):
    client, app = core
    monkeypatch.setattr(lancar, "DEFAULT_CHECKS", OK)
    assert client.get("/sistema/lancamento", headers=AUTH).json() == {"rodando": False}
    hook = metis.origin / "hooks" / "pre-receive"
    hook.write_text("#!/bin/sh\nexit 1\n", encoding="utf-8")
    hook.chmod(0o755)
    metis.commit("tela.txt", "feat: tela nova")
    seen = []
    app.state.manager.events.listen(lambda event: event.get("type") == "lancamento" and seen.append(event["lancamento"]))
    assert client.post("/sistema/lancar", json={}, headers=AUTH).status_code == 202
    state = wait_launch(settings.home)
    assert state["estado"] == "publicar" and state["versao"] == "v1.1.0"
    assert seen and seen[-1]["estado"] == "publicar"
    # O botão do sino: ainda bloqueado, segue pronta; liberado, publica.
    assert client.post("/sistema/lancamento/publicar", headers=AUTH).json()["estado"] == "publicar"
    hook.unlink()
    assert client.post("/sistema/lancamento/publicar", headers=AUTH).json()["estado"] == "publicada"
    assert seen[-1]["estado"] == "publicada" and "v1.1.0" in metis.remote_tags()
    assert client.post("/sistema/lancamento/publicar", headers=AUTH).status_code == 409
    # O metis lancar de um terminal avisa o núcleo, que repassa à janela.
    seen.clear()
    assert client.post("/sistema/lancamento/avisar", headers=AUTH).status_code == 204
    assert seen and seen[0]["versao"] == "v1.1.0"


def test_lote_end_launches_only_the_metis_repo(tmp_path):
    async def main():
        bed = Bed(tmp_path)
        landed = []
        bed.lotes.on_land = lambda lote: landed.append(lote.repo) or lote.projeto == "Alfa"
        bed.bind()
        lote = await bed.lotes.create("Alfa", TASKS, paralelo=2)
        await bed.settle()
        for t, name in (("t1", "login.txt"), ("t2", "relatorio.txt")):
            commit(bed.task_path(t), name, f"{t}\n", f"feat: {t}")
            bed.finish(t)
            await bed.settle()
            sh(lote.pasta, "merge", "--no-ff", "-q", "-m", f"merge {t}", f"auto-{t}")
            await bed.lotes.report(lote.id, t, "integrada")
            await bed.settle()
        await bed.lotes.conclude(lote.id)
        assert landed == [str(bed.repo)]
        assert "lançando a versão nova" in bed.notices[-1][1]

    asyncio.run(main())


# --- repositório fixo -----------------------------------------------------------------------


def stub_tools(folder: Path) -> Path:
    """uv, npm e cargo de mentira: o build do app só cria o MÊTIS.app vazio."""
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "uv").write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
    (folder / "cargo").write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
    (folder / "npm").write_text(
        '#!/bin/sh\ncase "$*" in *tauri*) mkdir -p "$CARGO_TARGET_DIR/release/bundle/macos/MÊTIS.app/Contents" ;; esac\nexit 0\n', encoding="utf-8"
    )
    for name in ("uv", "cargo", "npm"):
        (folder / name).chmod(0o755)
    return folder


@pytest.mark.skipif(shutil.which("ditto") is None, reason="o instalar.sh usa o ditto do macOS")
def test_installer_from_a_deleted_worktree_still_finds_new_versions(metis):
    wt = metis.tmp / "worktrees" / "tarefa"
    git(metis.repo, "worktree", "add", "-q", "-b", "tarefa", str(wt))
    tools = stub_tools(metis.tmp / "bin")
    env = {**os.environ, "PATH": f"{tools}:{os.environ['PATH']}", "HARNESS_HOME": str(metis.home), "METIS_APPS": str(metis.tmp / "Applications"),
           "METIS_BUILD": str(metis.tmp / "build")}  # fmt: skip
    env.pop("METIS_REPO", None)
    # Roda o instalar.sh da worktree, como quando o Pedro instalou de uma tarefa.
    done = subprocess.run(["sh", str(wt / "scripts/instalar.sh"), "v1.0.0"], env=env, capture_output=True, text=True, timeout=120)
    assert done.returncode == 0, done.stderr
    copy = metis.home / "versoes" / "v1.0.0"
    assert (metis.home / "repositorio").read_text(encoding="utf-8").strip() == str(metis.repo.resolve())
    assert git(copy, "remote", "get-url", "origin") == str(metis.repo.resolve())
    assert (metis.tmp / "Applications" / "MÊTIS.app").is_dir()

    git(metis.repo, "worktree", "remove", "--force", str(wt))
    metis.commit("tela.txt", "feat: tela nova")
    lancar.launch(metis.repo, metis.tmp / "outro-home", checks=OK, do_push=False)
    info = updates.check(metis.home, fetch=False, core_dir=copy / "core")
    assert info["instalada"] and info["repositorio"] == str(metis.repo.resolve()) and info["nova"] == "v1.1.0"
    # O comando de atualizar de hoje roda o instalar.sh da versão nova a partir do repositório principal.
    assert f"git -C {metis.repo.resolve()} show v1.1.0:scripts/instalar.sh" in updates.update_command(info["repositorio"], "v1.1.0")


def test_old_copy_pointing_at_a_deleted_worktree_heals_through_the_projects(metis):
    """Cópia feita pelo instalador antigo: a origem é uma worktree que sumiu e não há `repositorio`."""
    wt = metis.tmp / "worktrees" / "antiga"
    git(metis.repo, "worktree", "add", "-q", "-b", "antiga", str(wt))
    copy = metis.home / "versoes" / "v1.0.0"
    copy.parent.mkdir(parents=True)
    git(metis.tmp, "clone", "-q", "--local", str(wt), str(copy))
    (copy / "core").mkdir(exist_ok=True)
    git(metis.repo, "worktree", "remove", "--force", str(wt))
    assert updates.install_info(metis.home, core_dir=copy / "core")["repositorio"] is None  # sem pista nenhuma

    (metis.home / "projects.json").write_text(json.dumps([{"id": "x", "name": "Outro", "path": str(metis.tmp)},
                                                          {"id": "y", "name": "Personal Harness", "path": str(metis.repo)}]))  # fmt: skip
    info = updates.install_info(metis.home, core_dir=copy / "core")
    assert info["repositorio"] == str(metis.repo.resolve())
    assert (metis.home / "repositorio").read_text(encoding="utf-8").strip() == str(metis.repo.resolve())
    assert git(copy, "remote", "get-url", "origin") == str(metis.repo.resolve())  # a cópia foi consertada


@pytest.mark.skipif(shutil.which("ditto") is None, reason="o instalar.sh usa o ditto do macOS")
def test_installer_keeps_the_copy_of_the_core_it_runs_under(metis):
    """v1.17.1: o `metis atualizar` roda num terminal da MÊTIS, filho do núcleo em uso. No Mac o
    pgrep deixa de fora os próprios ancestrais, então a cópia desse núcleo era apagada com ele no ar
    (aconteceu ao instalar a v1.17.0 com o núcleo 1.15.0 rodando)."""
    tools = stub_tools(metis.tmp / "bin")
    versoes = metis.home / "versoes"
    for old in ("v0.8.0", "v0.9.0", "v0.9.1"):
        (versoes / old / "core").mkdir(parents=True)
    # O "núcleo" da v0.9.0 é o pai do instalador, como o núcleo é o pai de um terminal da MÊTIS.
    nucleo = versoes / "v0.9.0" / "core" / "nucleo.sh"
    nucleo.write_text('#!/bin/sh\nsh "$@"\n', encoding="utf-8")
    env = {**os.environ, "PATH": f"{tools}:{os.environ['PATH']}", "HARNESS_HOME": str(metis.home), "METIS_APPS": str(metis.tmp / "Applications"),
           "METIS_BUILD": str(metis.tmp / "build"), "METIS_REPO": str(metis.repo)}  # fmt: skip
    done = subprocess.run(["sh", str(nucleo), str(metis.repo / "scripts/instalar.sh"), "v1.0.0"], env=env, capture_output=True, text=True, timeout=120)
    assert done.returncode == 0, done.stderr
    assert "mantendo v0.9.0: o núcleo dela ainda está rodando" in done.stdout
    assert sorted(p.name for p in versoes.iterdir()) == ["v0.9.0", "v0.9.1", "v1.0.0"]  # a v0.8.0, parada, saiu
