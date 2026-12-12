"""F2 (MÊTIS nativa): o terminal de uma sessão fica aberto num app só.

A MÊTIS atual ("janela") e a nativa ligam-se ao mesmo WebSocket do PTY. Dois apps na mesma sessão
brigariam pelo tamanho do PTY, então o núcleo guarda o `dono`: quem chega sem `tomar` e encontra a
sessão no outro app ouve "ocupada" (4409); com `tomar`, o outro ouve "levada" (4409) e espera o
evento `session.dono` dizer que ela ficou livre.
"""

import json
import time

import pytest
from starlette.websockets import WebSocketDisconnect

from harness_core import sessions as sessions_module
from harness_core.sessions import Session, SessionManager

from .conftest import TOKEN
from .test_api import AUTH, client  # noqa: F401  (fixture)


def _pty(session_id: str, cliente: str | None = None, tomar: bool = False) -> str:
    query = f"token={TOKEN}"
    if cliente:
        query += f"&cliente={cliente}"
    if tomar:
        query += "&tomar=1"
    return f"/sessions/{session_id}/pty?{query}"


def _until_closed(ws) -> tuple[list[dict], int | None]:
    """Lê até o núcleo fechar: os textos de controle e o código do fechamento."""
    textos: list[dict] = []
    deadline = time.time() + 5
    while time.time() < deadline:
        message = ws.receive()
        if message["type"] == "websocket.close":
            return textos, message.get("code")
        if message.get("text"):
            textos.append(json.loads(message["text"]))
    return textos, None


def _shell(client) -> str:  # noqa: F811
    return client.post("/sessions", json={"kind": "shell", "cwd": "/tmp"}, headers=AUTH).json()["id"]


def test_second_app_is_refused_while_the_first_has_the_session(client):  # noqa: F811
    session_id = _shell(client)
    with client.websocket_connect(_pty(session_id)) as janela:
        janela.send_text(json.dumps({"type": "resize", "cols": 80, "rows": 20}))
        assert client.get("/sessions", headers=AUTH).json()[0]["dono"] == "janela"
        with client.websocket_connect(_pty(session_id, "nativa")) as nativa:
            textos, codigo = _until_closed(nativa)
        assert textos == [{"type": "ocupada", "dono": "janela"}]
        assert codigo == 4409
        # Outro terminal do mesmo app (a janela reabrindo) entra normalmente.
        with client.websocket_connect(_pty(session_id, "janela")) as outra:
            outra.send_text(json.dumps({"type": "input", "data": "echo mesma-$((1+1))\n"}))
            seen = b""
            deadline = time.time() + 5
            while b"mesma-2" not in seen and time.time() < deadline:
                seen += outra.receive_bytes()
            assert b"mesma-2" in seen
    client.delete(f"/sessions/{session_id}", headers=AUTH)


def test_taking_the_session_closes_the_other_app(client):  # noqa: F811
    session_id = _shell(client)
    with client.websocket_connect(_pty(session_id, "janela")) as janela:
        janela.send_text(json.dumps({"type": "resize", "cols": 80, "rows": 20}))
        with client.websocket_connect(_pty(session_id, "nativa", tomar=True)) as nativa:
            textos, codigo = _until_closed(janela)
            assert {"type": "levada", "para": "nativa"} in textos
            assert codigo == 4409
            assert client.get("/sessions", headers=AUTH).json()[0]["dono"] == "nativa"
            nativa.send_text(json.dumps({"type": "input", "data": "echo nativa-$((2+2))\n"}))
            seen = b""
            deadline = time.time() + 5
            while b"nativa-4" not in seen and time.time() < deadline:
                seen += nativa.receive_bytes()
            assert b"nativa-4" in seen
    client.delete(f"/sessions/{session_id}", headers=AUTH)


def test_owner_keeps_the_session_for_a_moment_then_frees_it(client, monkeypatch):  # noqa: F811
    monkeypatch.setattr(sessions_module, "DONO_FOLGA", 0.3)
    session_id = _shell(client)
    with client.websocket_connect(_pty(session_id, "nativa")) as nativa:
        nativa.send_text(json.dumps({"type": "resize", "cols": 80, "rows": 20}))
    # Logo depois de a nativa se desligar (uma queda curta), a sessão ainda é dela.
    with client.websocket_connect(_pty(session_id, "janela")) as janela:
        _, codigo = _until_closed(janela)
        assert codigo == 4409
    time.sleep(0.5)
    with client.websocket_connect(_pty(session_id, "janela")) as janela:
        janela.send_text(json.dumps({"type": "input", "data": "echo livre-$((3+3))\n"}))
        seen = b""
        deadline = time.time() + 5
        while b"livre-6" not in seen and time.time() < deadline:
            seen += janela.receive_bytes()
        assert b"livre-6" in seen
    client.delete(f"/sessions/{session_id}", headers=AUTH)


def test_events_say_who_has_the_session(client, monkeypatch):  # noqa: F811
    monkeypatch.setattr(sessions_module, "DONO_FOLGA", 0.2)
    session_id = _shell(client)
    with client.websocket_connect(f"/events?token={TOKEN}") as events:
        assert events.receive_json()["type"] == "hello"
        with client.websocket_connect(_pty(session_id, "nativa")) as nativa:
            nativa.send_text(json.dumps({"type": "resize", "cols": 80, "rows": 20}))
            vistos = []
            deadline = time.time() + 5
            while time.time() < deadline:
                event = events.receive_json()
                if event["type"] == "session.dono":
                    vistos.append(event)
                    break
            assert vistos == [{"type": "session.dono", "id": session_id, "dono": "nativa"}]
        # Sem terminal da nativa, depois da folga, a sessão fica livre e a janela pode religar.
        deadline = time.time() + 5
        livre = None
        while time.time() < deadline:
            event = events.receive_json()
            if event["type"] == "session.dono":
                livre = event
                break
        assert livre == {"type": "session.dono", "id": session_id, "dono": None}
    client.delete(f"/sessions/{session_id}", headers=AUTH)


def test_manager_rule_without_sockets():
    """A regra sozinha: dono, tomar, sair e a folga, sem WebSocket."""

    class Falso:
        pid = 1

    manager = SessionManager.__new__(SessionManager)
    manager.sessions = {}
    manager.guardiao = None

    class Eventos:
        def __init__(self) -> None:
            self.lista: list[dict] = []

        def publish(self, event: dict) -> None:
            self.lista.append(event)

    manager.events = Eventos()
    session = Session(id="abcd1234", kind="shell", title="T", cwd="/tmp", created_at=time.time(), pty=Falso())  # type: ignore[arg-type]
    manager.sessions[session.id] = session
    fechados: list[str] = []
    assert manager.entrar(session.id, 1, "janela", False, fechados.append) is None
    assert manager.entrar(session.id, 2, "nativa", False, fechados.append) == "janela"
    assert manager.entrar(session.id, 2, "nativa", True, fechados.append) is None
    assert fechados == ["nativa"]  # a janela foi avisada de que a sessão foi para a nativa
    assert session.dono == "nativa" and session.vistas == {2: "nativa"}
    manager.sair(session.id, 2)
    assert session.dono == "nativa"  # segura pela folga
    session.dono_ate = 0.0
    manager._conferir_dono(session.id)
    assert session.dono is None
    assert [e["dono"] for e in manager.events.lista] == ["janela", "nativa", None]


@pytest.mark.parametrize("cliente", ["outro", ""])
def test_unknown_client_counts_as_the_window(client, cliente):  # noqa: F811
    session_id = _shell(client)
    with client.websocket_connect(_pty(session_id, cliente or None)) as ws:
        ws.send_text(json.dumps({"type": "resize", "cols": 80, "rows": 20}))
        assert client.get("/sessions", headers=AUTH).json()[0]["dono"] == "janela"
    client.delete(f"/sessions/{session_id}", headers=AUTH)


def test_refused_socket_is_a_clean_close(client):  # noqa: F811
    session_id = _shell(client)
    with client.websocket_connect(_pty(session_id, "nativa")) as nativa:
        nativa.send_text(json.dumps({"type": "resize", "cols": 80, "rows": 20}))
        with client.websocket_connect(_pty(session_id, "janela")) as janela:
            assert json.loads(janela.receive_text()) == {"type": "ocupada", "dono": "nativa"}
            with pytest.raises(WebSocketDisconnect) as fim:
                janela.receive_bytes()
            assert fim.value.code == 4409
    client.delete(f"/sessions/{session_id}", headers=AUTH)


def test_terminal_theme_lives_in_the_core(client):  # noqa: F811
    """F2: o tema do terminal (o do Ghostty) mora no núcleo, para as duas MÊTIS mostrarem o mesmo."""
    assert client.get("/ajustes", headers=AUTH).json()["tema_terminal"] is None
    tema = {"nome": "Ghostty Default Style Dark", "cores": {"background": "#282C34", "brightBlack": "#5c6370", "nada": "x"}}
    saved = client.put("/ajustes", json={"tema_terminal": tema}, headers=AUTH)
    assert saved.status_code == 200, saved.text
    assert saved.json()["tema_terminal"] == {"nome": "Ghostty Default Style Dark", "cores": {"background": "#282c34", "brightBlack": "#5c6370"}}
    assert client.put("/ajustes", json={"tema_terminal": {"nome": "x", "cores": {"background": "azul"}}}, headers=AUTH).status_code == 400
    assert client.put("/ajustes", json={"tema_terminal": None}, headers=AUTH).json()["tema_terminal"] is None
