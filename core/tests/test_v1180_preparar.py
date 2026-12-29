"""v1.18.0 (A3, tarefa 3d50fc95): a versão nova da MÊTIS é montada e testada em segundo plano.

Repositórios git de verdade, o `instalar.sh` de verdade com uv e swift de mentira (o build só
cria um MÊTIS.app vazio) e, no teste rápido, o núcleo de verdade deste repositório, isolado."""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from harness_core import __version__, lancar, preparar, updates
from harness_core.app import create_app

from .conftest import TOKEN
from .test_v1170_lancar import Metis, git, git_identity, stub_tools  # noqa: F401 - git_identity é autouse

AUTH = {"X-Harness-Token": TOKEN}
needs_ditto = pytest.mark.skipif(shutil.which("ditto") is None, reason="o instalar.sh usa o ditto do macOS")
REAL_CORE = Path(sys.executable).parent / "harness-core"


@pytest.fixture
def metis(tmp_path) -> Metis:
    return Metis(tmp_path)


def logged_tools(folder: Path, calls: Path, swift_fails: bool = False) -> Path:
    """Como as do A1, mas cada chamada fica anotada (para ver se o build rodou ou foi pulado)."""
    stub_tools(folder)
    for name in ("uv", "swift"):
        body = (folder / name).read_text(encoding="utf-8")
        extra = "echo \"error: cannot find 'barra' in scope\" >&2; exit 1\n" if name == "swift" and swift_fails else ""
        (folder / name).write_text(body.replace("#!/bin/sh\n", f'#!/bin/sh\necho "{name} $*" >> "{calls}"\n{extra}', 1), encoding="utf-8")
    return folder


def env_for(metis: Metis, tools: Path) -> dict:
    env = {**os.environ, "PATH": f"{tools}:{os.environ['PATH']}", "HARNESS_HOME": str(metis.home), "METIS_APPS": str(metis.tmp / "Applications"),
           "METIS_BUILD": str(metis.tmp / "build"), "METIS_REPO": str(metis.repo)}  # fmt: skip
    return env


def install(metis: Metis, env: dict, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(["sh", str(metis.repo / "scripts/instalar.sh"), *args], env=env, capture_output=True, text=True, timeout=120)


def fake_core(copy: Path, script: str) -> None:
    exe = copy / "core" / ".venv" / "bin" / "harness-core"
    exe.parent.mkdir(parents=True, exist_ok=True)
    exe.write_text(script, encoding="utf-8")
    exe.chmod(0o755)


# --- o instalar.sh --preparar ---------------------------------------------------------------


@needs_ditto
def test_prepare_mode_builds_aside_and_the_install_skips_the_build(metis):
    calls = metis.tmp / "chamadas.txt"
    env = env_for(metis, logged_tools(metis.tmp / "bin", calls))
    done = install(metis, env, "--preparar", "v1.0.0")
    assert done.returncode == 0, done.stderr
    copy = metis.home / "versoes" / "v1.0.0"
    head = git(copy, "rev-parse", "HEAD")
    assert (copy / ".pronta" / "MÊTIS.app").is_dir()
    assert (copy / ".pronta" / "commit").read_text().strip() == head
    # Nada foi instalado: nem o app, nem a versão em uso mudou, e a trava saiu.
    assert not (metis.tmp / "Applications").exists() and not (metis.home / "versao-instalada").exists()
    assert not (metis.home / "versoes" / ".montando").exists()
    assert git(copy, "status", "--porcelain") == ""  # o app pronto não aparece como mudança na cópia
    # A compilação do Swift fica numa pasta só para todas as versões: só a primeira é longa.
    assert f"swift build -c release --scratch-path {metis.tmp / 'build' / 'swift'}" in calls.read_text()

    # Sem o teste rápido, a instalação normal não confia no app preparado: monta de novo.
    calls.write_text("")
    assert install(metis, env, "v1.0.0").returncode == 0
    assert "swift build" in calls.read_text()

    # Preparada e testada no mesmo commit: a instalação só copia o app, sem build.
    assert install(metis, env, "--preparar", "v1.0.0").returncode == 0
    (copy / ".pronta" / "testada").write_text(f"{head}\n")
    calls.write_text("")
    done = install(metis, env, "v1.0.0")
    assert done.returncode == 0, done.stderr
    assert "sem build" in done.stdout
    assert "swift" not in calls.read_text()
    assert (metis.tmp / "Applications" / "MÊTIS.app").is_dir()
    assert (metis.home / "versao-instalada").read_text().strip() == "v1.0.0"


@needs_ditto
def test_version_from_before_swift_is_installed_by_its_own_script(metis):
    """Voltar para a 1.21.x: a janela dela é em Tauri, e só o instalar.sh dela sabe montar."""
    old = '#!/bin/sh\necho "instalador antigo: $* · $METIS_REPO"\nexit 7\n'
    for name, text in (("app/src-tauri/tauri.conf.json", "{}\n"), ("scripts/instalar.sh", old)):
        path = metis.repo / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
    git(metis.repo, "add", "-A")
    git(metis.repo, "commit", "-q", "-m", "feat: a janela em Tauri")
    git(metis.repo, "tag", "-a", "v0.9.0", "-m", "v0.9.0")
    git(metis.repo, "checkout", "-q", "v1.0.0", "--", "scripts/instalar.sh")
    env = env_for(metis, logged_tools(metis.tmp / "bin", metis.tmp / "chamadas.txt"))
    for args in (("v0.9.0",), ("--preparar", "v0.9.0")):
        done = install(metis, env, *args)
        assert done.returncode == 7 and f"instalador antigo: {' '.join(args)} · {metis.repo.resolve()}" in done.stdout
    assert not (metis.home / "versoes").exists()


@needs_ditto
def test_one_build_at_a_time_and_a_stale_lock_is_taken(metis):
    env = env_for(metis, logged_tools(metis.tmp / "bin", metis.tmp / "chamadas.txt"))
    lock = metis.home / "versoes" / ".montando"
    lock.mkdir(parents=True)
    (lock / "pid").write_text(f"{os.getpid()}\n")  # uma montagem viva (este processo)
    done = install(metis, env, "--preparar", "v1.0.0")
    assert done.returncode == preparar.TEMPFAIL and "fica para depois" in done.stderr
    assert lock.is_dir()  # a trava dos outros não é dela

    dead = subprocess.Popen(["true"])
    dead.wait()
    (lock / "pid").write_text(f"{dead.pid}\n")  # sobra de uma montagem que morreu
    done = install(metis, env, "--preparar", "v1.0.0")
    assert done.returncode == 0, done.stderr
    assert not lock.exists()


@needs_ditto
def test_prepare_mode_drops_older_prepared_versions_left_behind(metis):
    env = env_for(metis, logged_tools(metis.tmp / "bin", metis.tmp / "chamadas.txt"))
    versoes = metis.home / "versoes"
    for old in ("v0.9.0", "v0.9.5", "v0.9.7"):
        (versoes / old / "core").mkdir(parents=True)
    (metis.home / "versao-instalada").write_text("v0.9.5\n")
    assert install(metis, env, "--preparar", "v1.0.0").returncode == 0
    # A instalada e a mais velha ficam (voltar); a preparada que ficou para trás (v0.9.7) sai.
    assert sorted(p.name for p in versoes.iterdir() if not p.name.startswith(".")) == ["v0.9.0", "v0.9.5", "v1.0.0"]


# --- o teste rápido -------------------------------------------------------------------------


@pytest.mark.skipif(not REAL_CORE.exists(), reason="precisa do núcleo instalado no .venv")
def test_smoke_test_boots_the_real_core_isolated_from_the_real_data(tmp_path, monkeypatch):
    copy = tmp_path / "versoes" / f"v{__version__}"
    seen = tmp_path / "ambiente.txt"
    fake_core(copy, f'#!/bin/sh\nenv > "{seen}"\nexec "{REAL_CORE}" "$@"\n')
    monkeypatch.setenv("HARNESS_SESSION_ID", "sessao-de-verdade")
    monkeypatch.setenv("HARNESS_HOME", str(tmp_path / "dados-de-verdade"))
    lines: list[str] = []
    preparar.smoke_test(copy, f"v{__version__}", lines.append, timeout=60)
    assert any("respondeu (/health e /sessions)" in line for line in lines)
    env = dict(line.split("=", 1) for line in seen.read_text().splitlines() if "=" in line)
    # Nada aponta para os dados, o Brain ou a conta de verdade; o agendador fica desligado.
    assert env["HOME"] != str(Path.home()) and "metis-teste-rapido-" in env["HOME"]
    assert env["HARNESS_HOME"].startswith(env["HOME"]) and "metis-teste-rapido-" in env["BRAIN_VAULT"]
    assert "metis-teste-rapido-" in env["HARNESS_CLAUDE_JSON"] and "metis-teste-rapido-" in env["HARNESS_WORKTREES_DIR"]
    assert env["METIS_TESTE_RAPIDO"] == "1" and "HARNESS_SESSION_ID" not in env
    assert not Path(env["HOME"]).exists()  # a pasta temporária foi apagada


def test_smoke_test_catches_a_broken_core(tmp_path):
    copy = tmp_path / "v2.0.0"
    fake_core(copy, '#!/bin/sh\necho "SyntaxError: núcleo quebrado de propósito" >&2\nexit 1\n')
    lines: list[str] = []
    with pytest.raises(preparar.PrepError, match="saiu \\(código 1\\) antes de responder"):
        preparar.smoke_test(copy, "v2.0.0", lines.append, timeout=20)
    assert any("núcleo quebrado de propósito" in line for line in lines)  # a saída dele vai para o registro

    fake_core(copy, "#!/bin/sh\nsleep 30\n")  # sobe e não responde
    with pytest.raises(preparar.PrepError, match="não respondeu em 2 s"):
        preparar.smoke_test(copy, "v2.0.0", lines.append, timeout=2)

    shutil.rmtree(copy / "core")
    with pytest.raises(preparar.PrepError, match="não tem o núcleo montado"):
        preparar.smoke_test(copy, "v2.0.0", lines.append)


@pytest.mark.skipif(not REAL_CORE.exists(), reason="precisa do núcleo instalado no .venv")
def test_smoke_test_checks_the_version_the_core_says(tmp_path):
    copy = tmp_path / "v99.0.0"
    fake_core(copy, f'#!/bin/sh\nexec "{REAL_CORE}"\n')
    with pytest.raises(preparar.PrepError, match="respondeu errado no /health"):
        preparar.smoke_test(copy, "v99.0.0", lambda _line: None, timeout=60)


# --- preparar de ponta a ponta --------------------------------------------------------------


@needs_ditto
def test_prepare_marks_ready_and_the_install_uses_it(metis, monkeypatch):
    calls = metis.tmp / "chamadas.txt"
    env = env_for(metis, logged_tools(metis.tmp / "bin", calls))
    monkeypatch.setenv("PATH", env["PATH"])
    tested: list[str] = []
    steps: list[dict] = []
    state = preparar.prepare(metis.home, metis.repo, "v1.0.0", smoke=lambda copy, tag, log: tested.append(tag), on_step=steps.append)
    assert state is not None and state["estado"] == "pronta", state
    assert tested == ["v1.0.0"]
    assert preparar.ready_app(metis.home, "v1.0.0") == metis.home / "versoes" / "v1.0.0" / ".pronta" / "MÊTIS.app"
    # Os passos do instalar.sh viram o passo da preparação.
    assert any(s["passo"].startswith("app (swift build") for s in steps) and steps[-1]["estado"] == "pronta"
    assert preparar.read_state(metis.home)["estado"] == "pronta"
    assert "app (swift build" in Path(state["log"]).read_text()
    assert preparar.due(metis.home, {"instalada": True, "nova": "v1.0.0", "repositorio": str(metis.repo)}) is None

    calls.write_text("")
    done = install(metis, env, "v1.0.0")
    assert done.returncode == 0 and "swift" not in calls.read_text()


@needs_ditto
def test_broken_core_stays_with_error_and_is_not_offered(metis, monkeypatch):
    env = env_for(metis, logged_tools(metis.tmp / "bin", metis.tmp / "chamadas.txt"))
    monkeypatch.setenv("PATH", env["PATH"])

    def broken(copy: Path, tag: str, log) -> None:
        fake_core(copy, '#!/bin/sh\necho "ImportError: núcleo quebrado de propósito" >&2\nexit 1\n')
        preparar.smoke_test(copy, tag, log, timeout=20)

    state = preparar.prepare(metis.home, metis.repo, "v1.0.0", smoke=broken)
    assert state["estado"] == "erro" and "antes de responder" in state["erro"]
    assert "núcleo quebrado de propósito" in Path(state["log"]).read_text()
    assert preparar.ready_app(metis.home, "v1.0.0") is None  # sem "testada"
    info = {"instalada": True, "nova": "v1.0.0", "repositorio": str(metis.repo)}
    assert preparar.due(metis.home, info) is None  # não tenta de novo sozinha
    # E a instalação normal não usa o app de uma versão que não passou no teste.
    calls = metis.tmp / "chamadas.txt"
    calls.write_text("")
    assert install(metis, env, "v1.0.0").returncode == 0
    assert "swift build" in calls.read_text()


@needs_ditto
def test_build_error_stays_with_error_and_the_log(metis, monkeypatch):
    env = env_for(metis, logged_tools(metis.tmp / "bin", metis.tmp / "chamadas.txt", swift_fails=True))
    monkeypatch.setenv("PATH", env["PATH"])
    state = preparar.prepare(metis.home, metis.repo, "v1.0.0", smoke=lambda *_: pytest.fail("não testa o que não montou"))
    assert state["estado"] == "erro"
    assert "app (swift build" in state["erro"] and "cannot find 'barra' in scope" in state["erro"]
    assert "cannot find 'barra' in scope" in Path(state["log"]).read_text()
    assert not (metis.home / "versoes" / ".montando").exists()


def test_prepare_waits_when_another_build_holds_the_lock(tmp_path):
    home = tmp_path / "home"
    preparar._write_state(home, {"versao": "v1.0.0", "estado": "erro", "erro": "antes"})
    state = preparar.prepare(home, tmp_path, "v1.1.0", command=["sh", "-c", f"exit {preparar.TEMPFAIL}"])
    assert state is None
    assert preparar.read_state(home) == {"versao": "v1.0.0", "estado": "erro", "erro": "antes"}  # nada mudou


def test_a_build_that_hangs_is_stopped(tmp_path):
    state = preparar.prepare(tmp_path / "home", tmp_path, "v1.1.0", command=["sh", "-c", "sleep 30"], timeout=1)
    assert state["estado"] == "erro" and "passou de" in state["erro"]


def test_due_only_on_the_installed_metis_and_only_once(tmp_path):
    home = tmp_path / "home"
    info = {"instalada": True, "nova": "v1.1.0", "repositorio": str(tmp_path)}
    assert preparar.due(home, info) == "v1.1.0"
    assert preparar.due(home, {**info, "instalada": False}) is None  # a de desenvolvimento não prepara
    assert preparar.due(home, {**info, "nova": None}) is None
    preparar._write_state(home, {"versao": "v1.1.0", "estado": "pronta"})
    assert preparar.due(home, info) == "v1.1.0"  # "pronta", mas o app sumiu: prepara de novo
    preparar._write_state(home, {"versao": "v1.0.9", "estado": "erro"})
    assert preparar.due(home, info) == "v1.1.0"  # o erro era de outra versão


def test_recover_releases_a_preparation_killed_by_a_restart(tmp_path):
    home = tmp_path / "home"
    preparar._write_state(home, {"versao": "v1.1.0", "estado": "preparando", "passo": "app (tauri build)"})
    assert preparar.recover(home)["passo"] == "app (tauri build)"
    assert preparar.read_state(home) == {}
    assert preparar.due(home, {"instalada": True, "nova": "v1.1.0", "repositorio": str(tmp_path)}) == "v1.1.0"
    assert preparar.recover(home) is None


def test_build_command_runs_the_new_versions_installer_at_low_priority(tmp_path):
    argv = preparar.build_command(tmp_path / "repo com espaço", "v1.2.0")
    if shutil.which("taskpolicy"):
        assert argv[:5] == ["nice", "-n", "19", "taskpolicy", "-b"]
    script = argv[-1]
    assert "show v1.2.0:scripts/instalar.sh" in script and '--preparar v1.2.0' in script
    assert "'" + str(tmp_path / "repo com espaço") + "'" in script
    with pytest.raises(preparar.PrepError):
        preparar.build_command(tmp_path, "v1.2.0; rm -rf ~")


# --- no núcleo ------------------------------------------------------------------------------


@pytest.fixture
def installed(settings, accounts, metis, monkeypatch):
    """Um núcleo que se acha a MÊTIS instalada na v1.0.0, com a v1.1.0 nova no repositório de teste."""
    state = {"nova": None}

    def check(home, fetch=True, core_dir=None):
        return {"versao": "1.0.0", "instalada": True, "tag": "v1.0.0", "pasta": "", "repositorio": str(metis.repo),
                "ultima": state["nova"] or "v1.0.0", "nova": state["nova"]}  # fmt: skip

    monkeypatch.setattr(updates, "check", check)
    monkeypatch.setattr(updates, "install_info", lambda home, core_dir=None: {"repositorio": str(metis.repo)})
    app = create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False, run_scheduler=False)
    events: list[dict] = []
    real = app.state.manager.events.publish
    monkeypatch.setattr(app.state.manager.events, "publish", lambda event: (events.append(event), real(event))[1])
    with TestClient(app) as client:
        yield client, state, events


def wait_for(predicate, timeout: float = 30.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        value = predicate()
        if value:
            return value
        time.sleep(0.1)
    raise AssertionError("não aconteceu a tempo")


def test_new_tag_after_a_launch_becomes_ready_with_no_hands(installed, settings, monkeypatch):
    client, state, events = installed
    built: list[str] = []

    def fake_prepare(home, repo, tag, *, on_step=None, **_):
        built.append(tag)
        final = {"versao": tag, "estado": "pronta", "passo": f"{tag} pronta", "log": "", "app": "x"}
        preparar._write_state(home, final)
        on_step(final)
        return final

    monkeypatch.setattr(preparar, "prepare", fake_prepare)
    monkeypatch.setattr(preparar, "ready_app", lambda home, tag: Path("x"))
    # Antes da preparação ficar pronta, a versão nova não é oferecida.
    info = client.get("/sistema/versao", headers=AUTH).json()
    assert info["preparo"] is None and not any(e["type"] == "atualizacao" for e in events)

    # O `metis lancar` terminou com a tag nova no repositório e avisou o núcleo.
    state["nova"] = "v1.1.0"
    lancar._write_state(settings.home, {"estado": "publicada", "versao": "v1.1.0"})
    assert client.post("/sistema/lancamento/avisar", headers=AUTH).status_code == 204
    wait_for(lambda: any(e["type"] == "atualizacao" for e in events))
    assert built == ["v1.1.0"]
    assert [e for e in events if e["type"] == "atualizacao"] == [{"type": "atualizacao", "nova": "v1.1.0", "versao": "1.0.0"}]
    info = client.get("/sistema/versao", headers=AUTH).json()
    assert info["preparo"]["estado"] == "pronta" and info["preparando"] is False


def test_error_is_announced_and_retried_only_by_hand(installed, settings, monkeypatch):
    client, state, events = installed
    state["nova"] = "v1.1.0"
    tries: list[str] = []

    def failing(home, repo, tag, *, on_step=None, **_):
        tries.append(tag)
        final = {"versao": tag, "estado": "erro", "passo": "parou", "erro": "o núcleo da v1.1.0 saiu (código 1) antes de responder", "log": "/x.log"}
        preparar._write_state(home, final)
        on_step(final)
        return final

    monkeypatch.setattr(preparar, "prepare", failing)
    assert client.post("/sistema/preparar", headers=AUTH).status_code == 202
    wait_for(lambda: any(e["type"] == "preparo" and e["preparo"]["estado"] == "erro" for e in events))
    assert not any(e["type"] == "atualizacao" for e in events)  # com erro, não é oferecida
    info = client.get("/sistema/versao", headers=AUTH).json()
    assert info["preparo"]["estado"] == "erro" and info["preparo"]["log"] == "/x.log"
    # Um lançamento novo procura de novo, mas a versão com erro não é tentada sozinha.
    lancar._write_state(settings.home, {"estado": "publicada", "versao": "v1.1.0"})
    client.post("/sistema/lancamento/avisar", headers=AUTH)
    time.sleep(1)
    assert tries == ["v1.1.0"]
    # O botão Tentar de novo (ou `metis preparar`) tenta.
    assert client.post("/sistema/preparar", headers=AUTH).status_code == 202
    wait_for(lambda: len(tries) == 2)


def test_dev_metis_does_not_prepare(core_dev):
    response = core_dev.post("/sistema/preparar", headers=AUTH)
    assert response.status_code == 409 and "desenvolvimento" in response.json()["detail"]
    assert core_dev.get("/sistema/versao", headers=AUTH).json()["preparo"] is None


@pytest.fixture
def core_dev(settings, accounts):
    app = create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False, run_scheduler=False)
    with TestClient(app) as client:
        yield client


def test_cli_prepare_shows_the_state(tmp_path, monkeypatch, capsys):
    from harness_core import cli

    monkeypatch.setenv("HARNESS_HOME", str(tmp_path / "home"))
    preparar._write_state(tmp_path / "home", {"versao": "v1.1.0", "estado": "erro", "erro": "o build falhou", "log": "/r.log"})
    assert cli.main(["preparar", "--ver"]) == 0
    out = capsys.readouterr().out
    assert "v1.1.0 · com erro" in out and "motivo: o build falhou" in out and "registro: /r.log" in out
    assert json.loads(json.dumps(preparar.read_state(tmp_path / "home")))["estado"] == "erro"


def test_the_reason_skips_the_npm_log_pointer():
    npm = ["npm error code EJSONPARSE", "npm error JSON.parse Invalid package-lock.json", "npm error", "npm error Usage: npm ci",
           "npm error A complete log of this run can be found in: /x/debug-0.log"]  # fmt: skip
    assert preparar.reason(npm) == "npm error code EJSONPARSE · npm error JSON.parse Invalid package-lock.json"
    cargo = ["Compiling harness v1.0.0", "error[E0425]: cannot find value `x` in this scope", "error: could not compile `harness`"]
    assert preparar.reason(cargo).startswith("error[E0425]: cannot find value")
    assert preparar.reason(["· app (tauri build)", "compilando", "tudo certo"]) == "tudo certo"
    assert preparar.reason([]) == ""
