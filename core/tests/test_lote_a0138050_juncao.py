"""Lote a0138050: a junção da A1 (lançar sem mão, c43ec0ce) com a A2 (conversas de volta depois
de reiniciar o núcleo, 90117716).

O lançamento do fim do lote roda numa thread do núcleo (a suíte leva minutos) e a A2 fez do
reinício do núcleo uma coisa de rotina. Reiniciar no meio do lançamento matava a thread e deixava o
estado em "lancando" para sempre, sem aviso, com a worktree temporária largada. Agora o núcleo novo,
na mesma subida em que reabre as conversas, fecha o lançamento interrompido e avisa.
"""

from __future__ import annotations

import json

from fastapi.testclient import TestClient

from harness_core import lancar

from .conftest import TOKEN
from .test_a2_reabrir import env, transcript  # noqa: F401 - fixture e ajudante da A2
from .test_v1170_lancar import Metis, git, git_identity  # noqa: F401 - git isolado (autouse) da A1

AUTH = {"X-Harness-Token": TOKEN}


def launch_cut_short(metis: Metis, home, passo: str, versao: str = "v1.1.0", tag: bool = False):
    """O que um lançamento deixa no disco quando o núcleo morre no meio: o estado em "lancando",
    o registro em andamento e a worktree temporária (e a tag, se já tinha passado dela)."""
    metis.commit("core/novo.py", "feat: algo novo")
    logs = home / lancar.LOG_DIR
    logs.mkdir(parents=True, exist_ok=True)
    leftover = logs / f"lancar-{versao}-abc123"
    git(metis.repo, "worktree", "add", "--quiet", "--detach", str(leftover), "HEAD")
    if tag:
        git(metis.repo, "tag", "-a", versao, "-m", f"MÊTIS {versao}")
    (logs / "atual.log").write_text(f"· {passo}\n", encoding="utf-8")
    lancar._write_state(home, {"estado": "lancando", "passo": passo, "versao": versao, "origem": "lote", "repo": str(metis.repo),
                               "commit": "", "anterior": "v1.0.0", "titulo": "algo novo", "erro": "", "push_erro": "", "log": ""})  # fmt: skip
    return leftover


def restart_with_a_conversation(start, settings, tmp_path) -> tuple[str, list]:
    """A2: o primeiro núcleo guarda uma conversa e fecha; devolve o id dela."""
    folder = settings.worktrees / "metis" / "lote"
    folder.mkdir(parents=True)
    with TestClient(start()) as client:
        hermes = client.post("/sessions", json={"kind": "claude", "cwd": str(folder), "title": "Hermes"}, headers=AUTH).json()
        client.app.state.manager.record_statusline(hermes["id"], {"session_id": "conv-hermes-0001", "transcript_path": str(transcript(tmp_path, "h"))})
        assert client.post("/sistema/reabrir/guardar", headers=AUTH).json()["guardadas"] == 1
    return hermes["id"]


def test_restart_in_the_middle_of_a_launch_closes_it_and_the_conversations_come_back(env, settings, tmp_path):  # noqa: F811
    start, sent, _homes = env
    metis = Metis(tmp_path)
    hermes = restart_with_a_conversation(start, settings, tmp_path)
    leftover = launch_cut_short(metis, settings.home, "conferindo que o main está verde (testes da v1.1.0)")

    with TestClient(start()) as client:
        # A2: a conversa volta no mesmo lugar.
        assert [s["id"] for s in client.get("/sessions", headers=AUTH).json()] == [hermes]
        # A1: o lançamento não fica preso em "lancando".
        state = client.get("/sistema/lancamento", headers=AUTH).json()
    assert state["estado"] == "erro" and state["rodando"] is False
    assert "reiniciou no meio do lançamento da v1.1.0 (conferindo que o main está verde" in state["erro"]
    assert "metis lancar" in state["erro"]
    # A worktree temporária saiu do disco e do git; o main e as tags não mudaram.
    assert not leftover.exists() and str(leftover) not in git(metis.repo, "worktree", "list")
    assert git(metis.repo, "tag", "--list", "v1.1.0") == ""
    # O registro ficou com o nome da versão, e o Pedro soube pelo Mac (a janela ainda não estava ligada).
    assert state["log"].endswith("v1.1.0.log") and "reiniciou" in open(state["log"], encoding="utf-8").read()
    assert any(n["titulo"] == "Lançamento da MÊTIS parou" for n in sent)


def test_restart_after_the_tag_leaves_the_version_ready_to_publish(env, settings, tmp_path):  # noqa: F811
    start, sent, _homes = env
    metis = Metis(tmp_path)
    launch_cut_short(metis, settings.home, "publicando a v1.1.0 (push do main e da tag)", tag=True)

    with TestClient(start()) as client:
        state = client.get("/sistema/lancamento", headers=AUTH).json()
        assert state["estado"] == "publicar" and state["commit"]
        assert any(n["titulo"] == "MÊTIS v1.1.0 pronta para publicar" for n in sent)
        # O botão Publicar vX do sino leva o main e a tag ao GitHub.
        done = client.post("/sistema/lancamento/publicar", headers=AUTH).json()
    assert done["estado"] == "publicada"
    assert git(metis.origin, "tag", "--list", "v1.1.0") == "v1.1.0"


def test_a_launch_really_running_is_left_alone(env, settings, tmp_path):  # noqa: F811
    """Um `metis lancar` num terminal de fora segura a trava: o núcleo que sobe não mexe nele."""
    start, sent, _homes = env
    metis = Metis(tmp_path)
    leftover = launch_cut_short(metis, settings.home, "conferindo que o main está verde (testes da v1.1.0)")
    with lancar._Lock(settings.home):
        with TestClient(start()) as client:
            state = client.get("/sistema/lancamento", headers=AUTH).json()
    assert state["estado"] == "lancando" and state["rodando"] is True
    assert leftover.exists() and not sent
    assert json.loads((settings.home / lancar.STATE_FILE).read_text(encoding="utf-8"))["estado"] == "lancando"
