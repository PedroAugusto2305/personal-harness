"""F2 (tarefa a32f0a40): o navegador embutido na MÊTIS nativa e a regra de quem atende os
comandos navegador_* dos agentes com os dois apps abertos.

A ponte (browser_bridge) não muda: o pedido segue indo a todas as janelas. Cada app pergunta ao
núcleo (`GET /navegador/dono`) e só o dono age; o outro recusa na hora, e a recusa só vale quando
todas as janelas recusam.
"""

from __future__ import annotations

import os
import subprocess
import threading

from harness_core.browser_bridge import BrowserBridge

from .conftest import TOKEN
from .test_a4_aplicar import core  # noqa: F401 - fixture da A4

AUTH = {"X-Harness-Token": TOKEN}
NATIVE = "/Users/p/Applications/MÊTIS nativa.app/Contents/MacOS/MetisNativo"


def owner(client) -> dict:
    return client.get("/navegador/dono", headers=AUTH).json()


def test_the_current_app_owns_the_browser_by_default(core):  # noqa: F811
    client, _, _ = core
    assert client.get("/ajustes", headers=AUTH).json()["navegador_app"] == "atual"
    assert owner(client) == {"dono": "atual", "ajuste": "atual", "nativa_aberta": False}
    # a nativa aberta não toma o navegador sem o ajuste
    client.post("/sistema/janela", json={"pid": os.getpid(), "exe": NATIVE, "cliente": "nativa"}, headers=AUTH)
    assert owner(client) == {"dono": "atual", "ajuste": "atual", "nativa_aberta": True}


def test_the_native_app_owns_it_only_while_open(core):  # noqa: F811
    client, _, _ = core
    assert client.put("/ajustes", json={"navegador_app": "nativa"}, headers=AUTH).json()["navegador_app"] == "nativa"
    # ainda não se apresentou: a atual segue atendendo
    assert owner(client)["dono"] == "atual"
    client.post("/sistema/janela", json={"pid": os.getpid(), "exe": NATIVE, "cliente": "nativa"}, headers=AUTH)
    assert owner(client) == {"dono": "nativa", "ajuste": "nativa", "nativa_aberta": True}
    # a nativa fechou (o pid morreu): o navegador volta sozinho para a atual
    gone = subprocess.Popen(["true"])
    gone.wait()
    client.post("/sistema/janela", json={"pid": gone.pid, "exe": NATIVE, "cliente": "nativa"}, headers=AUTH)
    assert owner(client) == {"dono": "atual", "ajuste": "nativa", "nativa_aberta": False}


def test_the_setting_only_takes_the_two_apps(core):  # noqa: F811
    client, _, _ = core
    for bad in ("tauri", "", "NATIVA", None):
        assert client.put("/ajustes", json={"navegador_app": bad}, headers=AUTH).status_code == 400
    assert client.put("/ajustes", json={"navegador_app": "atual"}, headers=AUTH).status_code == 200


class Events:
    def __init__(self, listeners: int) -> None:
        self.listeners = listeners
        self.published: list[dict] = []

    def publish(self, event: dict) -> None:
        self.published.append(event)


def test_with_both_apps_open_the_refusal_of_the_other_never_wins():
    """O protocolo de sempre: o app que não é o dono recusa na hora; vale a resposta do dono."""
    events = Events(listeners=2)
    bridge = BrowserBridge(events)
    out: dict = {}

    def ask() -> None:
        out["v"] = bridge.request("s1", "Claude", "/tmp", "ler", {}, timeout=5)

    worker = threading.Thread(target=ask)
    worker.start()
    while not events.published:
        pass
    request_id = events.published[0]["id"]
    assert bridge.resolve(request_id, False, None, "o navegador dos agentes está na MÊTIS nativa")
    assert bridge.resolve(request_id, True, {"texto": "oi"})
    worker.join(5)
    assert out["v"] == {"texto": "oi"}
