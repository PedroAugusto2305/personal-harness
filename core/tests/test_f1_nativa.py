"""F5: o app em Swift é a MÊTIS desde a 2.0.0 (até a 1.21 ele era a `MÊTIS nativa.app`, ao lado da de Tauri).

O que ficou no núcleo dessa passagem: o tema escolhido (ajuste `tema`), a janela que se apresenta sem dizer
que app é, a troca de versão que não mexe em outro app ligado ao núcleo e a saída da `MÊTIS nativa.app`.
"""

from __future__ import annotations

import plistlib
import subprocess
from pathlib import Path

import pytest

from harness_core import aplicar, preparar

from .conftest import TOKEN
from .test_a4_aplicar import core, world  # noqa: F401 - fixtures da A4

AUTH = {"X-Harness-Token": TOKEN}


def test_theme_is_a_setting_of_the_core(core):  # noqa: F811
    client, _, _ = core
    assert client.get("/ajustes", headers=AUTH).json()["tema"] == ""
    for name in ("grafite", "claro", "dracula", "tema:solarizado-2"):
        assert client.put("/ajustes", json={"tema": name}, headers=AUTH).json()["tema"] == name
    for bad in ("azul", "tema:", "tema:../x", "tema:Maiusculo"):
        assert client.put("/ajustes", json={"tema": bad}, headers=AUTH).status_code == 400
    assert client.get("/ajustes", headers=AUTH).json()["tema"] == "tema:solarizado-2"


def test_a_setting_that_left_does_not_break_the_saved_ones(core):  # noqa: F811
    """Quem escolheu o navegador dos agentes na 1.21 tem `navegador_app` guardado: ele só deixa de valer."""
    client, app, _ = core
    path = app.state.manager.prefs.path
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text('{"navegador_app": "nativa", "tema": "claro"}', encoding="utf-8")
    prefs = client.get("/ajustes", headers=AUTH).json()
    assert prefs["tema"] == "claro" and "navegador_app" not in prefs


def test_the_window_is_one_and_the_update_uses_it(core, monkeypatch):  # noqa: F811
    client, app, started = core
    monkeypatch.setattr(preparar, "ready_app", lambda home, tag: Path("/x"))
    window = {"pid": 5151, "exe": "/Applications/MÊTIS.app/Contents/MacOS/Metis"}
    assert client.post("/sistema/janela", json=window, headers=AUTH).status_code == 204
    assert app.state.window["pid"] == 5151 and app.state.window["app"] == "/Applications/MÊTIS.app"
    done = client.post("/sistema/aplicar", json={"gatilho": "agora", **window}, headers=AUTH).json()
    assert done["aplicando"] is True
    assert started[-1]["app_pid"] == 5151 and started[-1]["bundle"] == "/Applications/MÊTIS.app"


def test_only_the_installed_app_is_swapped(world, tmp_path):  # noqa: F811
    installed = world["app"]
    for other in ("MÊTIS bancada.app", "MÊTIS Dev.app", "MÊTIS nativa.app"):
        (tmp_path / other).mkdir()
        assert aplicar.find_bundle(str(tmp_path / other)) == installed
    assert aplicar.find_bundle(str(installed)) == aplicar.find_bundle() == installed


# --- a MÊTIS nativa de antes sai do Mac -----------------------------------------------------------


def old_native(folder: Path, identifier: str = aplicar.OLD_NATIVE_ID) -> Path:
    app = folder / aplicar.OLD_NATIVE
    (app / "Contents").mkdir(parents=True)
    (app / "Contents" / "Info.plist").write_bytes(plistlib.dumps({"CFBundleIdentifier": identifier}))
    return app


@pytest.fixture
def closed(monkeypatch):
    """O `pgrep` responde o que o teste disser: 1 = nenhuma nativa aberta."""
    answer = {"code": 1}
    monkeypatch.setattr(aplicar.subprocess, "run", lambda argv, **_: subprocess.CompletedProcess(argv, answer["code"]))
    return answer


def test_the_old_native_app_leaves_once_closed(tmp_path, monkeypatch, closed):
    monkeypatch.setenv("METIS_APPS", str(tmp_path))
    current = tmp_path / aplicar.APP_NAME
    current.mkdir()
    app = old_native(tmp_path)
    closed["code"] = 0  # aberta: fica para a próxima
    assert aplicar.retire_native() == [] and app.exists()
    closed["code"] = 1
    assert aplicar.retire_native() == [str(app)] and not app.exists() and current.exists()
    assert aplicar.retire_native() == []


def test_an_app_that_only_has_the_name_stays(tmp_path, monkeypatch, closed):
    monkeypatch.setenv("METIS_APPS", str(tmp_path))
    app = old_native(tmp_path, "com.outra.coisa")
    assert aplicar.retire_native() == [] and app.exists()
    (app / "Contents" / "Info.plist").write_text("isto não é um plist", encoding="utf-8")
    assert aplicar.retire_native() == [] and app.exists()
