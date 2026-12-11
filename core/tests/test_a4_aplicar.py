"""A4 (tarefa 1ca2397d): a versão pronta entra sozinha, com as novidades e a volta automática.

O ajudante (`aplicar.run`) roda de verdade, contra núcleos de mentira (um servidor HTTP pequeno que
grava o runtime.json como o núcleo grava e responde /health, /sessions, /sistema/reabrir/guardar e
/desligar), cópias de versão que são repositórios git e um "MÊTIS.app" que é uma pasta com uma marca.
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
import time
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from harness_core import aplicar, preparar, updates
from harness_core.app import create_app

from .conftest import TOKEN

AUTH = {"X-Harness-Token": TOKEN}

FAKE_CORE = r'''
import json, os, sys, threading, time
from http.server import BaseHTTPRequestHandler, HTTPServer

version = os.environ["METIS_FAKE_VERSION"]
home = os.environ["HARNESS_HOME"]
token = os.environ["HARNESS_TOKEN"]


def note(text):
    with open(os.path.join(home, "chamadas.log"), "a") as f:
        f.write(f"{version} {text}\n")


class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def reply(self, code, body):
        data = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == "/health":
            return self.reply(200, {"ok": True, "version": version})
        if self.path == "/sessions":
            return self.reply(200 if self.headers.get("X-Harness-Token") == token else 401, [])
        self.reply(404, {})

    def do_POST(self):
        note(f"POST {self.path}")
        if self.headers.get("X-Harness-Token") != token:
            return self.reply(401, {})
        if self.path.startswith("/desligar"):
            self.reply(202, {})
            threading.Timer(0.2, lambda: os._exit(0)).start()
            return
        self.reply(200, {})


srv = HTTPServer(("127.0.0.1", 0), H)
url = f"http://127.0.0.1:{srv.server_port}"
info = json.dumps({"url": url, "token": token, "pid": os.getpid(), "version": version, "started": time.time()})
with open(os.path.join(home, "runtime.json"), "w") as f:
    f.write(info)
note("subiu")
srv.serve_forever()
'''

CHANGELOG = """# Mudanças da MÊTIS

Cada versão, da mais nova para a mais velha.

## v1.2.0 · a de depois

Não entra.

## v1.1.0 · a versão nova entra sozinha

### Aplicar sozinha (A4)

- **Gatilhos:** ninguém trabalhando, abertura ou `Atualizar agora`.

## v1.0.1 · uma correção no meio

- corrigido um detalhe

## v1.0.0 · a de antes

- não aparece
"""


def git(cwd: Path, *args: str) -> str:
    done = subprocess.run(["git", "-C", str(cwd), *args], capture_output=True, text=True, check=True)
    return done.stdout.strip()


def make_copy(home: Path, tag: str, fake: Path, *, broken: bool = False, ready: bool = False) -> Path:
    """A cópia de uma versão: um repositório com o CHANGELOG, o núcleo de mentira no .venv e, `ready`,
    o app pronto e testado em `.pronta`."""
    copy = home / "versoes" / tag
    copy.mkdir(parents=True)
    git(copy, "init", "-q")
    (copy / "CHANGELOG.md").write_text(CHANGELOG, encoding="utf-8")
    git(copy, "add", ".")
    git(copy, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", tag)
    exe = copy / "core" / ".venv" / "bin" / "harness-core"
    exe.parent.mkdir(parents=True)
    if broken:
        exe.write_text("#!/bin/sh\necho 'núcleo quebrado de propósito' >&2\nexit 1\n", encoding="utf-8")
    else:
        exe.write_text(f'#!/bin/sh\nMETIS_FAKE_VERSION={tag[1:]} exec "{sys.executable}" "{fake}"\n', encoding="utf-8")
    exe.chmod(0o755)
    if ready:
        app = copy / ".pronta" / aplicar.APP_NAME / "Contents"
        app.mkdir(parents=True)
        (app / "marca").write_text(tag, encoding="utf-8")
        head = git(copy, "rev-parse", "HEAD")
        (copy / ".pronta" / "commit").write_text(head + "\n", encoding="utf-8")
        (copy / ".pronta" / "testada").write_text(head + "\n", encoding="utf-8")
    return copy


@pytest.fixture
def world(tmp_path, monkeypatch):
    """Dados, um app "instalado" da v1.0.0 e o núcleo de mentira da v1.0.0 no ar."""
    home = tmp_path / "dados"
    home.mkdir()
    fake = tmp_path / "fake_core.py"
    fake.write_text(FAKE_CORE, encoding="utf-8")
    apps = tmp_path / "Applications"
    bundle = apps / aplicar.APP_NAME / "Contents"
    bundle.mkdir(parents=True)
    (bundle / "marca").write_text("v1.0.0", encoding="utf-8")
    monkeypatch.setenv("METIS_APPS", str(apps))
    monkeypatch.setenv("METIS_APLICAR_SEM_ABRIR", "1")
    monkeypatch.setenv("HARNESS_HOME", str(home))
    make_copy(home, "v1.0.0", fake)
    (home / "versao-instalada").write_text("v1.0.0\n", encoding="utf-8")
    started: list[subprocess.Popen] = []

    def start_core(tag: str) -> tuple[subprocess.Popen, dict]:
        (home / "runtime.json").unlink(missing_ok=True)
        env = {**os.environ, "HARNESS_HOME": str(home), "HARNESS_TOKEN": f"tok-{tag}"}
        proc = subprocess.Popen([str(home / "versoes" / tag / "core" / ".venv" / "bin" / "harness-core")], env=env, start_new_session=True)
        started.append(proc)
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            try:
                runtime = json.loads((home / "runtime.json").read_text(encoding="utf-8"))
                if runtime.get("token") == f"tok-{tag}":
                    return proc, runtime
            except (OSError, ValueError):
                pass
            time.sleep(0.05)
        raise AssertionError("o núcleo de mentira não subiu")

    window = subprocess.Popen(["sleep", "60"])
    yield {"home": home, "fake": fake, "app": apps / aplicar.APP_NAME, "start_core": start_core, "window": window}
    window.kill()
    window.wait()
    for proc in started:
        if proc.poll() is None:
            proc.kill()
            proc.wait()
    # o ajudante solto termina antes; depois saem os núcleos que ele subiu (sessão própria), pela linha de comando
    deadline = time.monotonic() + 30
    while aplicar.running(home) and time.monotonic() < deadline:
        time.sleep(0.2)
    subprocess.run(["pkill", "-9", "-f", str(fake)], capture_output=True)


def marca(app: Path) -> str:
    return (app / "Contents" / "marca").read_text(encoding="utf-8")


def plan(world, para: str, **extra) -> dict:
    """O que o `start` grava, sem soltar o ajudante: o teste roda o `run` aqui mesmo, com esperas curtas."""
    proc, runtime = world["start_core"]("v1.0.0")
    home = world["home"]
    state = {
        "estado": "aplicando", "passo": "preparando", "gatilho": "ocioso", "de": "v1.0.0", "para": para,
        "voltar": False, "inicio": time.time(), "fim": 0.0, "erro": "", "visto": False, "app": str(world["app"]),
        "janela": world["window"].pid, "nucleo": runtime["url"], "nucleo_pid": proc.pid, "log": "", "ajudante": 0,
        "novidades": aplicar.novidades_da_copia(home, "v1.0.0", para), **extra,
    }  # fmt: skip
    aplicar.write_state(home, state)
    os.environ["METIS_APLICAR_TOKEN"] = runtime["token"]
    return {"old": proc, "runtime": runtime}


def test_changelog_between_the_version_in_use_and_the_new_one():
    items = aplicar.novidades(CHANGELOG, "v1.0.0", "v1.1.0")
    assert [i["versao"] for i in items] == ["v1.1.0", "v1.0.1"]
    assert items[0]["titulo"] == "a versão nova entra sozinha"
    assert "### Aplicar sozinha (A4)" in items[0]["texto"] and "não entra" not in items[0]["texto"].lower()
    assert aplicar.novidades(CHANGELOG, "v1.1.0", "v1.0.0") == []  # voltando: nada de novo
    assert aplicar.novidades(CHANGELOG, None, "v1.0.0")[0]["versao"] == "v1.0.0"


def test_what_holds_each_trigger():
    now = 10_000.0
    idle = [{"status": "waiting", "ultima_entrada": now - 600, "status_desde": now - 900}]
    assert aplicar.motivos(gatilho="ocioso", sessoes=idle, janela=now - 400, agora=now) == []
    # tecla na janela há pouco, agente trabalhando, coluna Auto, sessão que acabou de mudar de estado
    assert aplicar.motivos(gatilho="ocioso", sessoes=idle, janela=now - 60, agora=now) == ["atividade há menos de 5 min"]
    busy = [{"status": "working", "ultima_entrada": 0, "status_desde": now - 900}]
    assert "1 agente trabalhando" in aplicar.motivos(gatilho="ocioso", sessoes=busy, agora=now)
    assert "1 tarefa da coluna Auto rodando" in aplicar.motivos(gatilho="ocioso", sessoes=[], auto=1, agora=now)
    fresh = [{"status": "waiting", "ultima_entrada": 0, "status_desde": now - 30}]
    assert aplicar.motivos(gatilho="ocioso", sessoes=fresh, agora=now) == ["atividade há menos de 5 min"]
    assert aplicar.motivos(gatilho="ocioso", sessoes=idle, minutos=10, janela=now - 400, agora=now) == ["atividade há menos de 10 min"]
    assert "a aplicação sozinha está desligada" in aplicar.motivos(gatilho="ocioso", sessoes=[], minutos=0, agora=now)[0]
    # na abertura e no Atualizar agora, o agente no meio do turno não segura (o guardião o mantém)...
    assert aplicar.motivos(gatilho="abertura", sessoes=busy, janela=now, auto=2, agora=now) == []
    # ...a não ser sem o guardião; e o que morre num reinício segura sempre
    assert aplicar.motivos(gatilho="agora", sessoes=busy, guardiao=False, agora=now) == ["1 agente trabalhando, sem o guardião dos terminais"]
    held = aplicar.motivos(gatilho="agora", sessoes=[], lotes=1, automacoes=2, preparando=True, lancando=True, agora=now)
    assert held == ["1 lote da coluna Auto rodando", "2 automações rodando", "uma preparação de versão no meio", "um lançamento no meio"]
    # sessão que saiu não conta
    assert aplicar.motivos(gatilho="ocioso", sessoes=[{"status": "exited", "status_desde": now}], agora=now) == []


def test_target_only_the_ready_version_of_the_installed_metis(world):
    home = world["home"]
    dev = {"instalada": False, "nova": "v1.1.0", "tag": None}
    assert aplicar.alvo(home, dev)[1].startswith("a MÊTIS de desenvolvimento")
    info = {"instalada": True, "nova": "v1.1.0", "tag": "v1.0.0"}
    assert aplicar.alvo(home, info) == (None, "a v1.1.0 ainda não está pronta")  # nenhum gatilho espera o build
    preparar._write_state(home, {"versao": "v1.1.0", "estado": "erro", "erro": "x"})
    assert aplicar.alvo(home, info) == (None, "a v1.1.0 ficou com erro na preparação")
    make_copy(home, "v1.1.0", world["fake"], ready=True)
    assert aplicar.alvo(home, info) == ("v1.1.0", "")
    assert aplicar.alvo(home, {**info, "nova": None}) == (None, "não há versão nova")
    assert aplicar.alvo(home, info, "v1.0.0")[1] == "a v1.0.0 já é a versão em uso"


def test_applies_swaps_the_app_restarts_the_core_and_keeps_the_old_app(world):
    home = world["home"]
    make_copy(home, "v1.1.0", world["fake"], ready=True)
    ctx = plan(world, "v1.1.0")
    state = aplicar.run(home, espera_nucleo=15, espera_janela=1)
    assert state["estado"] == "aplicada" and state["passo"] == "pronta"
    assert [i["versao"] for i in state["novidades"]] == ["v1.1.0", "v1.0.1"]
    assert marca(world["app"]) == "v1.1.0"
    assert (home / "versao-instalada").read_text().strip() == "v1.1.0"
    # o núcleo em uso guardou as sessões e desligou mantendo os terminais; o novo está no ar
    calls = (home / "chamadas.log").read_text()
    assert "1.0.0 POST /sistema/reabrir/guardar" in calls and "1.0.0 POST /desligar?terminais=manter" in calls
    assert ctx["old"].wait(timeout=5) == 0
    runtime = json.loads((home / "runtime.json").read_text())
    assert runtime["version"] == "1.1.0" and aplicar.pid_alive(runtime["pid"])
    # a janela não fechou sozinha a tempo: o ajudante a encerrou
    assert world["window"].wait(timeout=5) is not None
    # o app anterior ficou guardado pronto e testado: voltar é instantâneo
    assert preparar.ready_app(home, "v1.0.0") is not None
    assert marca(home / "versoes" / "v1.0.0" / ".pronta" / aplicar.APP_NAME) == "v1.0.0"
    assert aplicar.read_state(home)["estado"] == "aplicada"
    info = {"instalada": True, "tag": "v1.1.0"}
    assert aplicar.anterior(home, info) == {"versao": "v1.0.0", "pronta": True}


def test_broken_version_goes_back_by_itself_and_is_marked_with_error(world):
    home = world["home"]
    make_copy(home, "v1.1.0", world["fake"], broken=True, ready=True)
    ctx = plan(world, "v1.1.0")
    state = aplicar.run(home, espera_nucleo=5, espera_janela=1)
    assert state["estado"] == "voltou"
    assert "não respondeu" in state["erro"] or "saiu" in state["erro"]
    # o app e a versão instalada voltaram, e o núcleo da anterior subiu de novo
    assert marca(world["app"]) == "v1.0.0"
    assert (home / "versao-instalada").read_text().strip() == "v1.0.0"
    assert ctx["old"].wait(timeout=5) == 0
    runtime = json.loads((home / "runtime.json").read_text())
    assert runtime["version"] == "1.0.0" and aplicar.pid_alive(runtime["pid"])
    # a quebrada fica com erro: não é aplicada de novo sozinha nem oferecida
    prep = preparar.read_state(home)
    assert prep["versao"] == "v1.1.0" and prep["estado"] == "erro" and "não subiu ao aplicar" in prep["erro"]
    assert preparar.ready_app(home, "v1.1.0") is None
    assert aplicar.alvo(home, {"instalada": True, "nova": "v1.1.0", "tag": "v1.0.0"})[0] is None
    # a janela que pediu é a do app anterior: ela segue aberta e se religa (não é encerrada)
    assert world["window"].poll() is None


def test_going_back_on_purpose_uses_the_kept_app(world):
    home = world["home"]
    make_copy(home, "v1.1.0", world["fake"], ready=True)
    plan(world, "v1.1.0")
    assert aplicar.run(home, espera_nucleo=15, espera_janela=1)["estado"] == "aplicada"
    runtime = json.loads((home / "runtime.json").read_text())
    window = subprocess.Popen(["sleep", "60"])
    try:
        aplicar.write_state(home, {
            "estado": "aplicando", "passo": "preparando", "gatilho": "voltar", "de": "v1.1.0", "para": "v1.0.0",
            "voltar": True, "inicio": time.time(), "app": str(world["app"]), "janela": window.pid,
            "nucleo": runtime["url"], "nucleo_pid": runtime["pid"], "novidades": [],
        })  # fmt: skip
        os.environ["METIS_APLICAR_TOKEN"] = runtime["token"]
        state = aplicar.run(home, espera_nucleo=15, espera_janela=1)
    finally:
        window.kill()
        window.wait()
    assert state["estado"] == "aplicada" and state["voltar"]
    assert marca(world["app"]) == "v1.0.0"
    assert (home / "versao-instalada").read_text().strip() == "v1.0.0"
    assert json.loads((home / "runtime.json").read_text())["version"] == "1.0.0"
    assert preparar.read_state(home).get("estado") != "erro"  # voltar não marca ninguém com erro
    # a versão deixada fica de lado: a abertura da janela da anterior (e o ocioso) não a aplica de
    # novo em segundos; o Atualizar agora aplica, e uma versão mais nova que ela entra normalmente
    assert aplicar.held(home) == "v1.1.0"
    info = {"instalada": True, "nova": "v1.1.0", "tag": "v1.0.0"}
    assert preparar.ready_app(home, "v1.1.0") is not None
    for gatilho in ("abertura", "ocioso"):
        assert aplicar.alvo(home, info, gatilho=gatilho) == (None, "a v1.1.0 ficou de lado pelo Voltar: entra pelo Atualizar agora")
    assert aplicar.alvo(home, info, gatilho="agora") == ("v1.1.0", "")
    make_copy(home, "v1.2.0", world["fake"], ready=True)
    assert aplicar.alvo(home, {**info, "nova": "v1.2.0"}, gatilho="abertura") == ("v1.2.0", "")
    # e a próxima troca para a frente solta a trava
    plan(world, "v1.1.0")
    os.environ["METIS_APLICAR_TOKEN"] = json.loads((home / "runtime.json").read_text())["token"]
    assert aplicar.run(home, espera_nucleo=15, espera_janela=1)["estado"] == "aplicada"
    assert aplicar.held(home) is None


def test_start_lets_the_helper_loose_and_it_finishes_alone(world):
    """O `start` de verdade: o ajudante sobe solto (`python -I -m harness_core.aplicar`) e termina sozinho."""
    home = world["home"]
    make_copy(home, "v1.1.0", world["fake"], ready=True)
    proc, runtime = world["start_core"]("v1.0.0")
    state = aplicar.start(home, de="v1.0.0", para="v1.1.0", gatilho="agora", core_url=runtime["url"],
                          core_token=runtime["token"], core_pid=proc.pid, app_pid=0, bundle=str(world["app"]))  # fmt: skip
    assert state["estado"] == "aplicando" and aplicar.running(home)
    with pytest.raises(aplicar.ApplyError):
        aplicar.start(home, de="v1.0.0", para="v1.1.0", gatilho="agora", core_url="", core_token="", core_pid=0, bundle=str(world["app"]))
    deadline = time.monotonic() + 30
    while aplicar.read_state(home).get("estado") == "aplicando" and time.monotonic() < deadline:
        time.sleep(0.2)
    final = aplicar.read_state(home)
    assert final["estado"] == "aplicada", Path(final["log"]).read_text()
    assert marca(world["app"]) == "v1.1.0" and not aplicar.running(home)
    assert "aplicada" in Path(final["log"]).read_text()


def test_a_helper_that_died_in_the_middle_is_closed_and_seen_is_remembered(tmp_path):
    home = tmp_path
    aplicar.write_state(home, {"estado": "aplicando", "passo": "reiniciando", "ajudante": 999_999, "inicio": time.time() - 100, "para": "v1.1.0"})
    state = aplicar.recover(home)
    assert state["estado"] == "parou" and "Reiniciando o núcleo" in state["erro"]
    assert aplicar.recover(home) is None
    assert aplicar.mark_seen(home)["visto"] is True
    # recém-pedido, antes de o ajudante gravar o pid, conta como rodando
    aplicar.write_state(home, {"estado": "aplicando", "ajudante": 0, "inicio": time.time()})
    assert aplicar.running(home) and aplicar.recover(home) is None


def test_bundle_of_the_running_app():
    assert aplicar.bundle_of("/Applications/MÊTIS.app/Contents/MacOS/harness") == "/Applications/MÊTIS.app"
    assert aplicar.bundle_of("/Users/x/target/debug/harness") == ""


# --- no núcleo --------------------------------------------------------------------------------


@pytest.fixture
def core(settings, accounts, monkeypatch, tmp_path):
    """Um núcleo que se acha a MÊTIS instalada na v1.0.0, com a v1.1.0 nova."""
    def check(home, fetch=True, core_dir=None):
        return {"versao": "1.0.0", "instalada": True, "tag": "v1.0.0", "pasta": "", "repositorio": str(tmp_path), "ultima": "v1.1.0", "nova": "v1.1.0"}

    monkeypatch.setattr(updates, "check", check)
    app = create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False, run_scheduler=False)
    started: list[dict] = []
    monkeypatch.setattr(aplicar, "start", lambda home, **kw: started.append(kw) or {"estado": "aplicando", "para": kw["para"], **kw})
    with TestClient(app) as client:
        yield client, app, started


def test_routes_apply_only_the_ready_version_and_say_what_holds(core, settings, monkeypatch):
    client, app, started = core
    answer = client.post("/sistema/aplicar", json={"gatilho": "abertura"}, headers=AUTH).json()
    assert answer == {"aplicando": False, "versao": "v1.1.0", "motivos": ["a v1.1.0 ainda não está pronta"]}
    monkeypatch.setattr(preparar, "ready_app", lambda home, tag: Path("/x"))
    # a janela se apresenta; um lote rodando segura o Atualizar agora, e forçar passa por cima
    assert client.post("/sistema/janela", json={"pid": 4242, "exe": "/Applications/MÊTIS.app/Contents/MacOS/harness"}, headers=AUTH).status_code == 204
    monkeypatch.setattr(app.state.engine, "ativas", lambda: 1)
    held = client.post("/sistema/aplicar", json={"gatilho": "agora"}, headers=AUTH).json()
    assert held["aplicando"] is False and held["motivos"] == ["1 automação rodando"]
    done = client.post("/sistema/aplicar", json={"gatilho": "agora", "forcar": True}, headers=AUTH).json()
    assert done["aplicando"] is True and done["versao"] == "v1.1.0"
    assert started[-1]["app_pid"] == 4242 and started[-1]["bundle"] == "/Applications/MÊTIS.app" and started[-1]["de"] == "v1.0.0"
    assert started[-1]["core_token"] == TOKEN and started[-1]["gatilho"] == "agora"
    # ocioso não vem de fora; voltar pede a versão
    assert client.post("/sistema/aplicar", json={"gatilho": "ocioso"}, headers=AUTH).status_code == 400
    assert client.post("/sistema/aplicar", json={"gatilho": "voltar"}, headers=AUTH).status_code == 400
    # o estado e o que segura agora (a janela acabou de mexer)
    assert client.post("/sistema/atividade", headers=AUTH).status_code == 204
    state = client.get("/sistema/aplicar", headers=AUTH).json()
    assert state["ocioso_min"] == 5 and "atividade há menos de 5 min" in state["segura"]
    info = client.get("/sistema/versao", headers=AUTH).json()
    assert info["ocioso_min"] == 5 and info["anterior"] is None


def test_idle_minutes_is_a_setting(core):
    client, _, _ = core
    assert client.put("/ajustes", json={"atualizar_ocioso_min": 15}, headers=AUTH).json()["atualizar_ocioso_min"] == 15
    assert client.put("/ajustes", json={"atualizar_ocioso_min": 7}, headers=AUTH).status_code == 400
    assert client.get("/sistema/aplicar", headers=AUTH).json()["ocioso_min"] == 15


def test_seen_closes_the_news_screen(core, settings):
    client, _, _ = core
    aplicar.write_state(settings.home, {"estado": "aplicada", "para": "v1.1.0", "visto": False})
    assert client.post("/sistema/aplicar/visto", headers=AUTH).json()["visto"] is True
    assert client.get("/sistema/aplicar", headers=AUTH).json()["visto"] is True


def test_idle_trigger_waits_for_minutes_without_activity(core, monkeypatch):
    client, app, started = core
    monkeypatch.setattr(preparar, "ready_app", lambda home, tag: Path("/x"))
    client.post("/sistema/janela", json={"pid": 77, "exe": "/Applications/MÊTIS.app/Contents/MacOS/harness"}, headers=AUTH)
    # abrir a janela conta como atividade: logo depois, ainda não
    answer = app.state.try_apply("ocioso")
    assert answer["aplicando"] is False and answer["motivos"] == ["atividade há menos de 5 min"] and not started
    # 5 minutos sem tecla nem clique e ninguém trabalhando: entra sozinha
    app.state.window["atividade"] = time.time() - 6 * 60
    answer = app.state.try_apply("ocioso")
    assert answer["aplicando"] is True and started[-1]["gatilho"] == "ocioso" and started[-1]["app_pid"] == 77
