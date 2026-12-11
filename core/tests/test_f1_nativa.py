"""F1 (tarefa 76269278): a MÊTIS nativa (o app em Swift) como segundo cliente do mesmo núcleo.

O que mora no núcleo e serve aos dois apps: o tema escolhido (ajuste `tema`), a janela nativa que se
apresenta à parte (sem tomar o lugar da janela de hoje) e a troca de versão que cuida dos dois apps.
Os testes do ajudante rodam o `aplicar.run` de verdade, com o mundo de mentira da A4.
"""

from __future__ import annotations

import subprocess
import time
from pathlib import Path

import pytest

from harness_core import aplicar, preparar

from .conftest import TOKEN
from .test_a4_aplicar import core, make_copy, marca, plan, world  # noqa: F401 - fixtures da A4

AUTH = {"X-Harness-Token": TOKEN}


# --- o tema mora no núcleo ---------------------------------------------------------------------


def test_theme_is_a_setting_both_apps_read(core):  # noqa: F811
    client, _, _ = core
    assert client.get("/ajustes", headers=AUTH).json()["tema"] == ""
    for name in ("grafite", "claro", "dracula", "tema:solarizado-2"):
        assert client.put("/ajustes", json={"tema": name}, headers=AUTH).json()["tema"] == name
    for bad in ("azul", "tema:", "tema:../x", "tema:Maiusculo"):
        assert client.put("/ajustes", json={"tema": bad}, headers=AUTH).status_code == 400
    assert client.get("/ajustes", headers=AUTH).json()["tema"] == "tema:solarizado-2"


# --- a janela nativa se apresenta à parte --------------------------------------------------------


def test_native_window_never_takes_the_place_of_the_current_one(core, monkeypatch):  # noqa: F811
    client, app, started = core
    monkeypatch.setattr(preparar, "ready_app", lambda home, tag: Path("/x"))
    tauri = {"pid": 4242, "exe": "/Applications/MÊTIS.app/Contents/MacOS/harness"}
    native = {"pid": 5151, "exe": "/Users/p/Applications/MÊTIS nativa.app/Contents/MacOS/MetisNativo", "cliente": "nativa"}
    assert client.post("/sistema/janela", json=tauri, headers=AUTH).status_code == 204
    assert client.post("/sistema/janela", json=native, headers=AUTH).status_code == 204
    assert app.state.window["pid"] == 4242 and app.state.window["app"] == "/Applications/MÊTIS.app"
    assert app.state.window["nativa"] == {"pid": 5151, "app": "/Users/p/Applications/MÊTIS nativa.app"}
    # o Atualizar agora pedido pela nativa troca o app de hoje no lugar certo e leva a nativa junto
    done = client.post("/sistema/aplicar", json={"gatilho": "agora", **native}, headers=AUTH).json()
    assert done["aplicando"] is True
    assert started[-1]["app_pid"] == 4242 and started[-1]["bundle"] == "/Applications/MÊTIS.app"
    assert started[-1]["nativa_pid"] == 5151 and started[-1]["nativa_app"] == "/Users/p/Applications/MÊTIS nativa.app"


def test_only_the_native_window_open_still_counts_for_the_idle_trigger(core, monkeypatch):  # noqa: F811
    client, app, started = core
    monkeypatch.setattr(preparar, "ready_app", lambda home, tag: Path("/x"))
    client.post("/sistema/janela", json={"pid": 9, "exe": "/x/MÊTIS nativa.app/Contents/MacOS/MetisNativo", "cliente": "nativa"}, headers=AUTH)
    assert app.state.window["pid"] == 0  # a janela de hoje não está aberta
    app.state.window["atividade"] = time.time() - 6 * 60
    answer = app.state.try_apply("ocioso")
    assert answer["aplicando"] is True and started[-1]["app_pid"] == 0 and started[-1]["nativa_pid"] == 9


# --- a troca de versão cuida dos dois apps -------------------------------------------------------


def native_app(folder: Path, tag: str) -> Path:
    app = folder / aplicar.NATIVE_NAME
    (app / "Contents").mkdir(parents=True)
    (app / "Contents" / "marca").write_text(tag, encoding="utf-8")
    return app


@pytest.fixture
def nativa(world, tmp_path, monkeypatch):  # noqa: F811
    """A MÊTIS nativa instalada (v1.0.0) e aberta (um processo que espera), e quem o ajudante abriria."""
    apps = tmp_path / "AppsNativa"
    installed = native_app(apps, "v1.0.0")
    monkeypatch.setenv("METIS_NATIVA_APPS", str(apps))
    opened: list[str] = []
    monkeypatch.setattr(aplicar, "_open_app", lambda bundle: opened.append(Path(bundle).name))
    window = subprocess.Popen(["sleep", "60"])
    yield {"app": installed, "window": window, "opened": opened}
    window.kill()
    window.wait()


def ready_copy(world, tag: str, *, with_native: bool, broken: bool = False) -> Path:  # noqa: F811
    copy = make_copy(world["home"], tag, world["fake"], ready=True, broken=broken)
    if with_native:
        native_app(copy / ".pronta", tag)
    return copy


def test_apply_swaps_the_native_app_too_and_reopens_it(world, nativa):  # noqa: F811
    home = world["home"]
    ready_copy(world, "v1.1.0", with_native=True)
    plan(world, "v1.1.0", nativa=aplicar.native_plan(home, "v1.1.0", nativa["window"].pid))
    state = aplicar.run(home, espera_nucleo=15, espera_janela=1)
    assert state["estado"] == "aplicada"
    assert marca(world["app"]) == "v1.1.0" and marca(nativa["app"]) == "v1.1.0"
    # a nativa de antes ficou guardada com o app da versão dela (voltar leva as duas)
    assert marca(home / "versoes" / "v1.0.0" / ".pronta" / aplicar.NATIVE_NAME) == "v1.0.0"
    assert preparar.ready_native(home, "v1.0.0") is not None
    # a janela nativa fechou (aqui, encerrada) e as duas abrem de novo
    assert nativa["window"].wait(timeout=5) is not None
    assert nativa["opened"] == [aplicar.APP_NAME, aplicar.NATIVE_NAME]


def test_broken_version_brings_the_native_app_back_too(world, nativa):  # noqa: F811
    home = world["home"]
    ready_copy(world, "v1.1.0", with_native=True, broken=True)
    plan(world, "v1.1.0", nativa=aplicar.native_plan(home, "v1.1.0", nativa["window"].pid))
    state = aplicar.run(home, espera_nucleo=5, espera_janela=1)
    assert state["estado"] == "voltou"
    assert marca(world["app"]) == "v1.0.0" and marca(nativa["app"]) == "v1.0.0"
    assert nativa["window"].poll() is None  # não chegou ao abrindo: a nativa segue aberta e se religa


def test_version_without_the_native_app_leaves_it_alone(world, nativa):  # noqa: F811
    home = world["home"]
    ready_copy(world, "v1.1.0", with_native=False)
    plan_native = aplicar.native_plan(home, "v1.1.0", nativa["window"].pid)
    assert plan_native["trocar"] is False and plan_native["janela"] == nativa["window"].pid
    plan(world, "v1.1.0", nativa=plan_native)
    assert aplicar.run(home, espera_nucleo=15, espera_janela=1)["estado"] == "aplicada"
    assert marca(nativa["app"]) == "v1.0.0"
    # a nativa não é fechada: ela se religa ao núcleo novo sozinha; só a janela de hoje abre de novo
    assert nativa["window"].poll() is None
    assert nativa["opened"] == [aplicar.APP_NAME]


def test_only_the_native_window_open_does_not_open_the_current_app(world, nativa):  # noqa: F811
    home = world["home"]
    ready_copy(world, "v1.1.0", with_native=True)
    world["window"].kill()
    world["window"].wait()
    plan(world, "v1.1.0", janela=0, nativa=aplicar.native_plan(home, "v1.1.0", nativa["window"].pid))
    assert aplicar.run(home, espera_nucleo=15, espera_janela=1)["estado"] == "aplicada"
    assert marca(world["app"]) == "v1.1.0" and marca(nativa["app"]) == "v1.1.0"
    assert nativa["opened"] == [aplicar.NATIVE_NAME]


def test_native_plan_ignores_a_closed_window_and_a_missing_app(world, tmp_path, monkeypatch):  # noqa: F811
    home = world["home"]
    ready_copy(world, "v1.1.0", with_native=True)
    monkeypatch.setenv("METIS_NATIVA_APPS", str(tmp_path / "nada"))
    monkeypatch.setenv("HOME", str(tmp_path / "casa"))
    assert aplicar.native_plan(home, "v1.1.0", 999_999) == {"app": "", "janela": 0, "trocar": False}


# --- a preparação e a instalação montam a nativa (instalar.sh) -----------------------------------

FAKE_MONTAR = """#!/bin/bash
# montar.sh de mentira: o build do Swift só cria o .app com uma marca (ou falha, com MONTAR_FALHA).
set -e
AQUI=$(cd "$(dirname "$0")/.." && pwd)
[ -z "$MONTAR_FALHA" ] || { echo "error: compilação quebrada de propósito" >&2; exit 1; }
echo "$1 $METIS_SWIFT_BUILD" >> "$MONTAR_CHAMADAS"
mkdir -p "$AQUI/build/MÊTIS nativa.app/Contents"
echo nova > "$AQUI/build/MÊTIS nativa.app/Contents/marca"
echo "montado: nativa"
"""


@pytest.fixture
def repo_with_native(tmp_path):
    from .test_v1170_lancar import Metis, git  # noqa: PLC0415

    metis = Metis(tmp_path)
    script = metis.repo / "mac" / "scripts" / "montar.sh"
    script.parent.mkdir(parents=True)
    script.write_text(FAKE_MONTAR, encoding="utf-8")
    script.chmod(0o755)
    git(metis.repo, "add", "-A")
    git(metis.repo, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "feat: a nativa")
    git(metis.repo, "tag", "-a", "v1.1.0", "-m", "MÊTIS v1.1.0")
    return metis


def native_env(metis, tmp_path, *, installed: bool, fails: bool = False) -> dict:
    from .test_v1180_preparar import env_for, logged_tools  # noqa: PLC0415

    tools = logged_tools(tmp_path / "bin", tmp_path / "chamadas.txt")
    swift = tools / "swift"
    swift.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
    swift.chmod(0o755)
    apps = tmp_path / "AppsNativa"
    if installed:
        native_app(apps, "velha")
    env = env_for(metis, tools)
    env.update(METIS_NATIVA_APPS=str(apps), MONTAR_CHAMADAS=str(tmp_path / "montar.txt"), MONTAR_FALHA="1" if fails else "")
    return env


@pytest.mark.skipif(subprocess.run(["which", "ditto"], capture_output=True).returncode != 0, reason="usa o ditto do macOS")
def test_prepare_builds_the_native_app_when_it_is_installed(repo_with_native, tmp_path):
    from .test_v1180_preparar import install  # noqa: PLC0415

    metis = repo_with_native
    env = native_env(metis, tmp_path, installed=True)
    done = install(metis, env, "--preparar", "v1.1.0")
    assert done.returncode == 0, done.stderr
    ready = metis.home / "versoes" / "v1.1.0" / ".pronta"
    assert marca(ready / aplicar.NATIVE_NAME) == "nova\n"
    # a compilação do Swift fica numa pasta só para todas as versões, como o alvo do Rust
    assert (tmp_path / "montar.txt").read_text().split() == ["release", str(tmp_path / "build" / "swift")]
    # a instalação troca a nativa instalada (montada de novo: a preparação não foi testada)
    done = install(metis, env, "v1.1.0")
    assert done.returncode == 0, done.stderr
    assert marca(tmp_path / "AppsNativa" / aplicar.NATIVE_NAME) == "nova\n"


@pytest.mark.skipif(subprocess.run(["which", "ditto"], capture_output=True).returncode != 0, reason="usa o ditto do macOS")
def test_native_app_is_optional(repo_with_native, tmp_path):
    from .test_v1180_preparar import install  # noqa: PLC0415

    metis = repo_with_native
    # sem a nativa instalada, nada de Swift
    env = native_env(metis, tmp_path, installed=False)
    assert install(metis, env, "--preparar", "v1.1.0").returncode == 0
    assert not (tmp_path / "montar.txt").exists()
    # com o build do Swift quebrado, a versão fica pronta do mesmo jeito, sem a nativa
    env = native_env(metis, tmp_path / "b", installed=True, fails=True)
    done = install(metis, env, "--preparar", "v1.1.0")
    assert done.returncode == 0, done.stderr
    assert "a MÊTIS nativa não montou" in done.stdout
    ready = metis.home / "versoes" / "v1.1.0" / ".pronta"
    assert (ready / aplicar.APP_NAME).is_dir() and not (ready / aplicar.NATIVE_NAME).exists()
