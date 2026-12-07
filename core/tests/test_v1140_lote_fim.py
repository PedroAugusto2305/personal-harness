"""v1.14.0: o lote sai da coluna Auto assim que termina.

Terminado é `concluido` (o main andou, ou nenhuma tarefa trouxe mudança), `encerrado` (pelo
Pedro) ou sem tarefas. A vista diz em `ativo` o que a coluna mostra; as tarefas não saem de onde
estão e o lote terminado fica no histórico (`metis lote historico`).
"""

import json

from harness_core.kanban_lote import LoteManager

from .test_v190_lote import TASKS, Bed, commit, git_identity, run, sh  # noqa: F401 (fixture)


def published(bed: Bed) -> list[dict]:
    events: list[dict] = []
    bed.lotes.publish = events.append
    return events


def ativo(view: dict) -> dict[str, bool]:
    return {lote["id"]: lote["ativo"] for lote in view["lotes"]}


def test_running_batch_stays_and_concluded_batch_leaves_the_column(tmp_path):
    async def main():
        bed = Bed(tmp_path)
        bed.bind()
        events = published(bed)
        lote = await bed.lotes.create("Alfa", TASKS, paralelo=2, run={"cli": "claude"})
        await bed.settle()
        # Em execução: continua na coluna.
        assert ativo(bed.lotes.view()) == {lote.id: True}

        for tarefa, name in (("t1", "login.txt"), ("t2", "relatorio.txt")):
            commit(bed.task_path(tarefa), name, f"{tarefa}\n", f"feat: {tarefa}")
            bed.finish(tarefa)
            await bed.settle()
            sh(lote.pasta, "merge", "--no-ff", "-q", "-m", f"merge {tarefa}", f"auto-{tarefa}")
            await bed.lotes.report(lote.id, tarefa, "integrada")
            await bed.settle()
        # Verificando antes do main ainda é andamento.
        assert bed.lotes.get(lote.id).status == "verificando" and ativo(bed.lotes.view()) == {lote.id: True}

        await bed.lotes.conclude(lote.id)
        # Concluído: sai da coluna pelo evento (a janela atualiza sem recarregar)…
        last = [e for e in events if e["type"] == "kanban.lotes"][-1]
        assert ativo(last) == {lote.id: False}
        # …mas fica no histórico, com as tarefas, e os cartões andaram como sempre.
        kept = bed.lotes.get(lote.id)
        assert kept.status == "concluido" and kept.fim > 0 and len(kept.tarefas) == 2
        assert {("Alfa", "t1", "em-teste"), ("Alfa", "t2", "em-teste")} <= set(bed.moves)
        assert {i.tarefa for i in bed.queue.items} == {"t1", "t2"}  # a fila não apagou nada

    run(main())


def test_batch_with_no_change_and_closed_batch_leave_the_column(tmp_path):
    async def main():
        bed = Bed(tmp_path)
        bed.bind()
        lote = await bed.lotes.create("Alfa", TASKS, paralelo=2)
        await bed.settle()
        bed.finish("t1")
        bed.finish("t2")
        await bed.settle()
        # Nenhuma tarefa trouxe mudança: o lote conclui sozinho e sai.
        assert bed.lotes.get(lote.id).status == "concluido"
        assert ativo(bed.lotes.view()) == {lote.id: False}

        # Outro lote, do mesmo projeto (o anterior terminou), encerrado pelo Pedro: sai também.
        other = await bed.lotes.create("Alfa", [("t3", "três"), ("t4", "quatro")])
        await bed.settle()
        assert ativo(bed.lotes.view())[other.id] is True
        bed.lotes.close(other.id)
        assert ativo(bed.lotes.view()) == {lote.id: False, other.id: False}

    run(main())


def test_more_than_one_batch_only_unfinished_ones_stay(tmp_path):
    async def main():
        bed = Bed(tmp_path)
        bed.bind()
        alfa = await bed.lotes.create("Alfa", TASKS, paralelo=2)
        beta = await bed.lotes.create("Beta", [("b1", "um"), ("b2", "dois")], paralelo=2)
        await bed.settle()
        assert ativo(bed.lotes.view()) == {alfa.id: True, beta.id: True}
        bed.lotes.close(alfa.id)
        # O lote que espera o Pedro também é andamento: continua na coluna.
        with bed.lotes._lock:
            bed.lotes._wait(bed.lotes.get(beta.id), "teste: espera você")
        assert ativo(bed.lotes.view()) == {alfa.id: False, beta.id: True}

    run(main())


def test_old_file_finished_and_empty_batches_do_not_stay(tmp_path):
    """Os lotes parados na coluna antes da mudança: o concluído e o sem tarefas saem."""
    path = tmp_path / "kanban-lotes.json"
    base = {"projeto": "Alfa", "criado": 1.0, "estrategia": "ao-terminar", "paralelo": 2, "base": "main", "base_oid": "0" * 40,
            "repo": "", "branch": "", "pasta": "", "sessao": "", "atual": "", "enviado": 0.0, "cobrado": False, "aviso": "", "fim": 0.0,
            "orquestrador": {}}  # fmt: skip
    tarefa = {"tarefa": "t1", "texto": "um", "item": "i1", "estado": "integrada", "branch": "auto-t1", "pasta": "", "sessao": "", "nota": "",
              "terminou": 2.0, "integrada": 3.0}  # fmt: skip
    path.write_text(
        json.dumps(
            {
                "lotes": [
                    {**base, "id": "velho", "status": "concluido", "fim": 4.0, "tarefas": [tarefa, {**tarefa, "tarefa": "t2", "item": "i2"}]},
                    {**base, "id": "vazio", "projeto": "Beta", "status": "rodando", "tarefas": []},
                ]
            }
        ),
        encoding="utf-8",
    )
    events: list[dict] = []
    manager = LoteManager(path, queue=None, prepare=None, open_agent=None, send=None, alive=None, notify=None, publish=events.append)
    assert ativo(manager.view()) == {"velho": False, "vazio": False}
    vazio = manager.get("vazio")
    assert vazio.status == "encerrado" and vazio.fim > 0 and "sem tarefas" in vazio.aviso
    # O lote vazio não segura o projeto: o Beta pode começar outro.
    assert not any(lote.projeto == "Beta" and lote.ativo for lote in manager.lotes)
    manager._changed()
    saved = {lote["id"]: lote["status"] for lote in json.loads(path.read_text(encoding="utf-8"))["lotes"]}
    assert saved == {"velho": "concluido", "vazio": "encerrado"}
    assert len(manager.get("velho").tarefas) == 2  # as tarefas do lote não se perdem


def test_cli_history_lists_finished_batches(monkeypatch, capsys):
    from harness_core import cli

    def lote(lote_id, status, ativo_, fim=0.0):
        return {"id": lote_id, "projeto": "Alfa", "status": status, "estrategia": "ao-terminar", "branch": f"lote-{lote_id}", "base": "main",
                "aviso": "", "criado": 1.0, "fim": fim, "ativo": ativo_,
                "tarefas": [{"tarefa": "t1", "estado": "integrada", "texto": "um", "branch": "", "nota": ""}]}  # fmt: skip

    lotes = [lote("roda", "rodando", True), lote("antigo", "concluido", False, 5.0), lote("novo", "encerrado", False, 9.0)]
    monkeypatch.setattr(cli, "_core", lambda home, method, path, body=None: {"lotes": lotes})
    assert cli.main(["lote", "ver"]) == 0
    out = capsys.readouterr().out
    assert "lote roda" in out and "antigo" not in out
    assert cli.main(["lote", "historico"]) == 0
    out = capsys.readouterr().out
    assert "roda" not in out and out.index("lote novo") < out.index("lote antigo")  # do mais recente ao mais antigo
    monkeypatch.setattr(cli, "_core", lambda home, method, path, body=None: {"lotes": lotes[:1]})
    assert cli.main(["lote", "historico"]) == 0 and "nenhum lote terminado" in capsys.readouterr().out
