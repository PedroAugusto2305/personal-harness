"""O tempo de trabalho de cada conversa: só o ativo, tirado das horas do transcript."""

from __future__ import annotations

import json
import time
from datetime import UTC, datetime
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from harness_core import conversa
from harness_core import sessions as sessions_mod
from harness_core.app import create_app
from harness_core.tempo_conversa import PAUSA, TETO

from .conftest import TOKEN

AUTH = {"X-Harness-Token": TOKEN}
T0 = 1_790_000_000.0
MIN = 60
H = 3600


def iso(t: float) -> str:
    return datetime.fromtimestamp(t, UTC).isoformat().replace("+00:00", "Z")


def voce(t: float, texto: str = "faz isso", **mais) -> dict:
    return {"type": "user", "timestamp": iso(T0 + t), "message": {"content": texto}, **mais}


def usa(t: float, nome: str = "Bash") -> dict:
    return {"type": "assistant", "timestamp": iso(T0 + t), "message": {"stop_reason": "tool_use", "content": [{"type": "tool_use", "id": f"t{t}", "name": nome, "input": {}}]}}


def resultado(t: float) -> dict:
    return {"type": "user", "timestamp": iso(T0 + t), "message": {"content": [{"type": "tool_result", "tool_use_id": "x", "content": "ok"}]}}


def responde(t: float) -> dict:
    return {"type": "assistant", "timestamp": iso(T0 + t), "message": {"stop_reason": "end_turn", "content": [{"type": "text", "text": "pronto"}]}}


def codex(t: float, tipo: str, kind: str = "event_msg", **mais) -> dict:
    return {"type": kind, "timestamp": iso(T0 + t), "payload": {"type": tipo, **mais}}


def grava(path: Path, linhas: list[dict], modo: str = "w") -> None:
    with open(path, modo, encoding="utf-8") as f:
        f.writelines(json.dumps(linha) + "\n" for linha in linhas)


@pytest.fixture
def conta(tmp_path):
    """Os segundos de uma conversa parada, com as linhas dadas."""
    path = tmp_path / "c.jsonl"

    def _conta(*linhas: dict, cli: str = "claude") -> float:
        grava(path, list(linhas))
        conversa._states.clear()
        return conversa.read(str(path), cli).relogio.segundos

    return _conta


def test_conta_o_turno_do_agente_e_a_pausa_curta(conta):
    assert conta(voce(0), usa(10), resultado(100), responde(120)) == 120
    # Dois minutos lendo e escrevendo contam; quem saiu e voltou depois, não.
    assert conta(voce(0), responde(60), voce(180), responde(200)) == 200
    assert conta(voce(0), responde(60), voce(60 + PAUSA + 1), responde(60 + PAUSA + 21)) == 80


def test_reabrir_no_dia_seguinte_continua_de_onde_parou(tmp_path):
    path = tmp_path / "c.jsonl"
    grava(path, [voce(0), responde(5 * MIN)])
    assert conversa.read(str(path), "claude").relogio.segundos == 5 * MIN
    grava(path, [voce(20 * H), responde(20 * H + 3 * MIN)], "a")
    assert conversa.read(str(path), "claude").relogio.segundos == 8 * MIN
    conversa._states.clear()  # o núcleo reiniciou: lido do zero, o mesmo tempo
    assert conversa.read(str(path), "claude").relogio.segundos == 8 * MIN


def test_ferramenta_demorada_conta_e_tem_teto(conta):
    assert conta(voce(0), usa(0), resultado(20 * MIN), responde(20 * MIN)) == 20 * MIN
    assert conta(voce(0), usa(0), resultado(9 * H), responde(9 * H)) == TETO  # o Mac dormiu no meio


def test_pergunta_na_tela_e_pausa_sua(conta):
    assert conta(voce(0), usa(10, "AskUserQuestion"), resultado(2 * H), responde(2 * H + 5)) == 15
    assert conta(voce(0), usa(10, "AskUserQuestion"), resultado(70), responde(75)) == 75


def test_turno_cortado_nao_conta_a_noite(conta):
    assert conta(voce(0), usa(60), voce(10 * H), responde(10 * H + 30)) == 90
    aviso = {**responde(10 * H), "message": {"model": "<synthetic>", "stop_reason": "stop_sequence", "content": []}}
    assert conta(voce(0), usa(60), aviso, voce(12 * H), responde(12 * H + 30)) == 90
    assert conta(voce(0), usa(60), voce(90, "[Request interrupted by user]"), voce(5 * H), responde(5 * H + 10)) == 100


def test_o_que_nao_e_trabalho_fica_de_fora(conta):
    fora = [
        {**responde(2 * H), "isSidechain": True},
        voce(2 * H, "skill", isMeta=True),
        {"type": "system", "subtype": "away_summary", "timestamp": iso(T0 + 2 * H)},
        {"type": "assistant", "message": {"content": []}},
    ]
    assert conta(voce(0), responde(60), *fora) == 60
    # Comando de barra não abre turno: depois dele a conversa segue parada.
    grava_cmd = voce(120, "<command-name>/model</command-name>")
    assert conta(voce(0), responde(60), grava_cmd, voce(3 * H), responde(3 * H + 10)) == 130
    # Linha repetida (histórico copiado) não conta de novo.
    assert conta(voce(0), responde(10 * MIN), voce(0), responde(10 * MIN)) == 10 * MIN


def test_codex_conta_por_turno(conta):
    linhas = [
        codex(0, "task_started"), codex(1, "message", "response_item", role="user", content=[]),
        codex(4 * MIN, "function_call", "response_item", name="exec_command", call_id="c"), codex(10 * MIN, "task_complete"),
        codex(10 * MIN + 1, "token_count"),
        codex(5 * H, "task_started"), codex(5 * H + 30, "turn_aborted"),
    ]  # fmt: skip
    assert conta(*linhas, cli="codex") == 10 * MIN + 30


def test_ao_vivo_anda_para_e_nao_volta(tmp_path):
    path = tmp_path / "c.jsonl"
    grava(path, [voce(0), usa(60)])
    relogio = conversa.read(str(path), "claude").relogio
    trabalhando = {"trabalhando": True, "desde": T0}
    assert relogio.ate(T0 + 100, **trabalhando) == {"segundos": 100, "correndo": True}
    assert relogio.ate(T0 + 9 * H, **trabalhando) == {"segundos": 60 + TETO, "correndo": False}
    # Pediu permissão 6 s depois: para ali, sem voltar atrás.
    assert relogio.ate(T0 + H, trabalhando=False, desde=T0 + 66) == {"segundos": 66, "correndo": False}
    # Reaberta no outro dia com o turno cortado: parada, e a mensagem nova não soma a noite.
    assert relogio.ate(T0 + 20 * H, trabalhando=False, desde=T0 + 20 * H) == {"segundos": 60, "correndo": False}
    assert relogio.ate(T0 + 20 * H + 2, trabalhando=True, desde=T0 + 20 * H) == {"segundos": 62, "correndo": True}
    # Aprovada a permissão, a sessão segue "esperando", mas o transcript anda.
    grava(path, [resultado(80)], "a")
    relogio = conversa.read(str(path), "claude").relogio
    assert relogio.ate(T0 + 90, trabalhando=False, desde=T0 + 66) == {"segundos": 90, "correndo": True}
    assert relogio.ate(T0 + 90, trabalhando=False, desde=T0 + 66, viva=False)["correndo"] is False
    grava(path, [responde(95)], "a")
    assert conversa.read(str(path), "claude").relogio.ate(T0 + H, **trabalhando) == {"segundos": 95, "correndo": False}


@pytest.fixture
def client(monkeypatch, settings) -> TestClient:
    monkeypatch.setattr(sessions_mod, "resolve_argv", lambda kind, s: ["/bin/cat"])
    with TestClient(create_app(settings)) as c:
        yield c


def test_cada_conversa_tem_a_sua_conta_na_rota(client, tmp_path):
    ids = [client.post("/sessions", json={"kind": "claude", "cwd": str(tmp_path)}, headers=AUTH).json()["id"] for _ in range(3)]
    for sid, minutos in zip(ids, (10, 25), strict=False):
        path = tmp_path / f"{sid}.jsonl"
        grava(path, [voce(0), usa(0), resultado(minutos * MIN), responde(minutos * MIN)])
        client.app.state.manager.get(sid).statusline = {"transcript": str(path)}
    tempos = [client.get(f"/sessions/{sid}/conversa/tempo", headers=AUTH).json() for sid in ids]
    assert [t["segundos"] for t in tempos] == [600, 1500, None]
    assert not any(t["correndo"] for t in tempos)
    # A primeira volta a trabalhar agora; a outra não se mexe.
    agora = time.time()
    grava(tmp_path / f"{ids[0]}.jsonl", [{**voce(0), "timestamp": iso(agora - 30)}], "a")
    client.post(f"/hooks/event?session={ids[0]}&name=UserPromptSubmit", json={}, headers=AUTH)
    vivo = client.get(f"/sessions/{ids[0]}/conversa/tempo", headers=AUTH).json()
    assert vivo["correndo"] and 629 <= vivo["segundos"] <= 635
    assert client.get(f"/sessions/{ids[1]}/conversa/tempo", headers=AUTH).json() == tempos[1]
    shell = client.post("/sessions", json={"kind": "shell", "cwd": str(tmp_path)}, headers=AUTH).json()["id"]
    assert client.get(f"/sessions/{shell}/conversa/tempo", headers=AUTH).status_code == 400
    assert client.get("/sessions/nada/conversa/tempo", headers=AUTH).status_code == 404
