"""v1.9.0: lote da coluna Auto. As tarefas rodam em worktrees próprias; o orquestrador integra
num branch de lote; o main só anda por fast-forward no fim. Com repositórios git de verdade."""

import asyncio
import subprocess
from pathlib import Path

import pytest

from harness_core.kanban_auto import AutoQueue, auto_prompt
from harness_core.kanban_lote import LoteError, LoteManager, orchestrator_prompt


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


def sh(cwd, *args, check=True) -> str:
    done = subprocess.run(["git", *args], cwd=str(cwd), capture_output=True, text=True)
    if check and done.returncode:
        raise AssertionError(f"git {' '.join(args)}: {done.stderr}")
    return done.stdout.strip()


def commit(cwd, name: str, text: str, message: str) -> None:
    (Path(cwd) / name).write_text(text, encoding="utf-8")
    sh(cwd, "add", "-A")
    sh(cwd, "commit", "-q", "-m", message)


class Bed:
    """Um repositório com main, a fila do Auto (com worktrees de verdade) e o gerente de lotes."""

    def __init__(self, tmp_path: Path, *, open_fails: bool = False):
        self.repo = tmp_path / "repo"
        self.repo.mkdir()
        sh(self.repo, "init", "-q", "-b", "main")
        commit(self.repo, "app.txt", "linha 1\nlinha 2\nlinha 3\n", "início")
        self.wt = tmp_path / "wt"
        self.sent: list[tuple[str, str]] = []
        self.notices: list[tuple[str, str]] = []
        self.prompts: list[str] = []
        self.closed: set[str] = set()
        self.moves: list[tuple[str, str, str]] = []
        self.open_fails = open_fails
        self.n_agents = 0

        async def start(item):
            path = self.wt / f"tarefa-{item.tarefa}"
            sh(self.repo, "worktree", "add", "-q", "-b", f"auto-{item.tarefa}", str(path), "HEAD")
            return f"s-{item.tarefa}", str(path)

        self.queue = AutoQueue(tmp_path / "kanban-auto.json", start=start, move=lambda p, t, s: self.moves.append((p, t, s)), publish=self._auto_event)

        async def prepare(lote):
            path = self.wt / f"lote-{lote.id}"
            sh(self.repo, "worktree", "add", "-q", "-b", f"lote-{lote.id}", str(path), "HEAD")
            return {"repo": str(self.repo), "base": "main", "base_oid": sh(self.repo, "rev-parse", "HEAD"), "branch": f"lote-{lote.id}", "pasta": str(path)}

        async def open_agent(lote, prompt):
            if self.open_fails:
                raise RuntimeError("claude não instalado")
            self.n_agents += 1
            self.prompts.append(prompt)
            return f"orq{self.n_agents}"

        self.lotes = LoteManager(
            tmp_path / "kanban-lotes.json",
            queue=self.queue,
            prepare=prepare,
            open_agent=open_agent,
            send=lambda sid, text: sid not in self.closed and (self.sent.append((sid, text)) or True),
            alive=lambda sid: sid not in self.closed,
            notify=lambda title, text: self.notices.append((title, text)),
            publish=lambda event: None,
        )

    def _auto_event(self, event: dict) -> None:
        lotes = getattr(self, "lotes", None)
        if lotes is not None:
            lotes.sync(event["itens"])

    def bind(self) -> None:
        loop = asyncio.get_running_loop()
        self.queue.bind(loop)
        self.lotes.bind(loop)

    async def settle(self) -> None:
        for _ in range(200):
            pending = [t for t in (*self.queue._tasks, *self.lotes._tasks) if not t.done()]
            if not pending:
                await asyncio.sleep(0)
                if not [t for t in (*self.queue._tasks, *self.lotes._tasks) if not t.done()]:
                    return
                continue
            await asyncio.gather(*pending, return_exceptions=True)
        raise AssertionError("a fila não parou")

    def finish(self, tarefa: str) -> None:
        """O agente da tarefa terminou o turno (hook Stop)."""
        self.queue.on_bus_event({"type": "session.status", "id": f"s-{tarefa}", "status": "waiting", "atencao": "terminou"})

    def task_path(self, tarefa: str) -> Path:
        return self.wt / f"tarefa-{tarefa}"

    def state(self, lote_id: str) -> dict[str, str]:
        return {t.tarefa: t.estado for t in self.lotes.get(lote_id).tarefas}

    def asked(self, lote_id: str) -> list[str]:
        """As tarefas que a MÊTIS mandou o orquestrador integrar, na ordem."""
        out = []
        for _, text in self.sent:
            if text.startswith(f"[MÊTIS · lote {lote_id}] Integre a tarefa "):
                out.append(text.split("Integre a tarefa ", 1)[1].split(":", 1)[0])
        return out


def run(coro):
    return asyncio.run(coro)


TASKS = [("t1", "Tela de login"), ("t2", "Relatório mensal")]


def test_batch_without_conflict_lands_on_main_by_fast_forward(tmp_path):
    async def main():
        bed = Bed(tmp_path)
        bed.bind()
        lote = await bed.lotes.create("Alfa", TASKS, paralelo=2, run={"cli": "claude"})
        await bed.settle()
        # As duas rodam juntas, cada uma na própria worktree; o orquestrador abriu no branch do lote.
        assert bed.state(lote.id) == {"t1": "rodando", "t2": "rodando"}
        assert all(i.lote == lote.id and i.onde == "worktree" for i in bed.queue.items)
        assert "lote-" in lote.branch and "metis lote marcar" in bed.prompts[0] and "push" in bed.prompts[0]
        main_before = sh(bed.repo, "rev-parse", "main")

        commit(bed.task_path("t2"), "relatorio.txt", "mensal\n", "feat: relatório")
        bed.finish("t2")
        await bed.settle()
        # ao-terminar: a que terminou primeiro já vai para o orquestrador.
        assert bed.asked(lote.id) == ["t2"] and bed.state(lote.id)["t2"] == "integrando"
        assert ("Alfa", "t2", "em-teste") in bed.moves  # o cartão anda como sempre

        # Marcar integrada sem o merge: a MÊTIS confere no git e recusa.
        with pytest.raises(LoteError, match="ainda não está no branch do lote"):
            await bed.lotes.report(lote.id, "t2", "integrada")
        sh(lote.pasta, "merge", "--no-ff", "-q", "-m", "merge t2", "auto-t2")
        await bed.lotes.report(lote.id, "t2", "integrada")

        commit(bed.task_path("t1"), "login.txt", "login\n", "feat: login")
        bed.finish("t1")
        await bed.settle()
        assert bed.asked(lote.id) == ["t2", "t1"]
        # Concluir antes de tudo resolvido: recusa.
        with pytest.raises(LoteError, match="por resolver"):
            await bed.lotes.conclude(lote.id)
        assert sh(bed.repo, "rev-parse", "main") == main_before  # o main não anda no meio
        sh(lote.pasta, "merge", "--no-ff", "-q", "-m", "merge t1", "auto-t1")
        await bed.lotes.report(lote.id, "t1", "integrada")
        await bed.settle()
        assert bed.lotes.get(lote.id).status == "verificando"
        assert "metis lote concluir" in bed.sent[-1][1]

        await bed.lotes.conclude(lote.id)
        assert bed.lotes.get(lote.id).status == "concluido"
        assert sh(bed.repo, "rev-parse", "main") == sh(bed.repo, "rev-parse", lote.branch)
        assert (bed.repo / "login.txt").exists() and (bed.repo / "relatorio.txt").exists()  # a pasta do main andou junto
        assert any("integrada" in text for _, text in bed.notices)

    run(main())


def test_conflict_stays_out_and_main_waits_for_the_decision(tmp_path):
    async def main():
        bed = Bed(tmp_path)
        bed.bind()
        lote = await bed.lotes.create("Alfa", TASKS, paralelo=2)
        await bed.settle()
        main_before = sh(bed.repo, "rev-parse", "main")
        commit(bed.task_path("t1"), "app.txt", "linha 1\nLOGIN\nlinha 3\n", "feat: login")
        commit(bed.task_path("t2"), "app.txt", "linha 1\nRELATORIO\nlinha 3\n", "feat: relatório")
        bed.finish("t1")
        await bed.settle()
        sh(lote.pasta, "merge", "--no-ff", "-q", "-m", "merge t1", "auto-t1")
        await bed.lotes.report(lote.id, "t1", "integrada")
        bed.finish("t2")
        await bed.settle()
        assert bed.asked(lote.id) == ["t1", "t2"]

        # O merge da t2 conflita; com o merge pela metade a MÊTIS não aceita nem o conflito.
        sh(lote.pasta, "merge", "--no-ff", "auto-t2", check=False)
        with pytest.raises(LoteError, match="no meio de um merge"):
            await bed.lotes.report(lote.id, "t2", "conflito", "as duas reescrevem a linha 2")
        sh(lote.pasta, "merge", "--abort")
        with pytest.raises(LoteError, match="--nota"):
            await bed.lotes.report(lote.id, "t2", "conflito")
        await bed.lotes.report(lote.id, "t2", "conflito", "as duas reescrevem a linha 2 com sentidos opostos")
        await bed.settle()
        view = bed.lotes.get(lote.id)
        assert view.status == "esperando" and "Relatório mensal (conflito)" in view.aviso
        assert bed.notices and "espera você" in bed.notices[-1][0]
        assert sh(bed.repo, "rev-parse", "main") == main_before  # nada foi ao main sozinho

        # Retomar devolve o conflito ao orquestrador.
        await bed.lotes.resume(lote.id)
        await bed.settle()
        assert bed.asked(lote.id) == ["t1", "t2", "t2"]
        sh(lote.pasta, "merge", "--abort", check=False)
        await bed.lotes.report(lote.id, "t2", "conflito", "segue sem solução")
        await bed.settle()

        # O Pedro leva ao main só o que foi integrado.
        await bed.lotes.accept(lote.id)
        assert bed.lotes.get(lote.id).status == "verificando"
        await bed.lotes.conclude(lote.id)
        assert (bed.repo / "app.txt").read_text() == "linha 1\nLOGIN\nlinha 3\n"
        assert bed.state(lote.id) == {"t1": "integrada", "t2": "conflito"}

    run(main())


def test_failed_task_is_left_out_and_empty_task_does_not_hold_the_batch(tmp_path):
    async def main():
        bed = Bed(tmp_path)
        bed.bind()
        lote = await bed.lotes.create("Alfa", [("t1", "um"), ("t2", "dois"), ("t3", "três")], paralelo=3)
        await bed.settle()
        # t1 fecha o terminal antes de terminar; t3 termina sem mudar nada.
        bed.queue.on_bus_event({"type": "session.status", "id": "s-t1", "status": "exited", "exit_code": 1})
        bed.finish("t3")
        await bed.settle()
        assert bed.state(lote.id)["t1"] == "falhou" and bed.state(lote.id)["t3"] == "sem-mudanca"
        assert bed.asked(lote.id) == []
        # Com tarefa rodando ainda, levar ao main é cedo demais.
        with pytest.raises(LoteError):
            await bed.lotes.accept(lote.id)
        commit(bed.task_path("t2"), "dois.txt", "2\n", "feat: dois")
        bed.finish("t2")
        await bed.settle()
        sh(lote.pasta, "merge", "--no-ff", "-q", "-m", "merge t2", "auto-t2")
        await bed.lotes.report(lote.id, "t2", "integrada")
        await bed.settle()
        lote_now = bed.lotes.get(lote.id)
        assert lote_now.status == "esperando" and "um (falhou)" in lote_now.aviso
        await bed.lotes.accept(lote.id)
        await bed.lotes.conclude(lote.id)
        assert (bed.repo / "dois.txt").exists()

    run(main())


def test_end_strategy_waits_for_all_and_follows_the_chosen_order(tmp_path):
    async def main():
        bed = Bed(tmp_path)
        bed.bind()
        lote = await bed.lotes.create("Alfa", TASKS, estrategia="no-fim", paralelo=2)
        await bed.settle()
        commit(bed.task_path("t2"), "b.txt", "b\n", "feat: b")
        bed.finish("t2")
        await bed.settle()
        assert bed.asked(lote.id) == []  # espera a outra
        commit(bed.task_path("t1"), "a.txt", "a\n", "feat: a")
        bed.finish("t1")
        await bed.settle()
        assert bed.asked(lote.id) == ["t1"]  # a ordem da escolha, não a de quem terminou

    run(main())


def test_turn_end_checks_git_and_main_that_moved_must_come_in_first(tmp_path, monkeypatch):
    async def main():
        bed = Bed(tmp_path)
        bed.bind()
        lote = await bed.lotes.create("Alfa", TASKS, paralelo=2)
        await bed.settle()
        commit(bed.task_path("t1"), "a.txt", "a\n", "feat: a")
        commit(bed.task_path("t2"), "b.txt", "b\n", "feat: b")
        bed.finish("t1")
        await bed.settle()
        # O orquestrador fez o merge e terminou o turno sem marcar: o núcleo confere e marca.
        sh(lote.pasta, "merge", "--no-ff", "-q", "-m", "merge t1", "auto-t1")
        bed.lotes.on_bus_event({"type": "session.status", "id": lote.sessao, "status": "waiting", "atencao": "terminou"})
        await bed.settle()
        assert bed.state(lote.id)["t1"] == "integrada"
        bed.finish("t2")
        await bed.settle()
        # Turno calado sem merge, longe do pedido: cobra uma vez e, na segunda, espera o Pedro.
        bed.lotes.get(lote.id).enviado -= 120
        bed.lotes.on_bus_event({"type": "session.status", "id": lote.sessao, "status": "waiting", "atencao": "terminou"})
        await bed.settle()
        assert "ainda não foi marcada" in bed.sent[-1][1] and bed.lotes.get(lote.id).status == "rodando"
        bed.lotes.on_bus_event({"type": "session.status", "id": lote.sessao, "status": "waiting", "atencao": "terminou"})
        await bed.settle()
        assert bed.lotes.get(lote.id).status == "esperando"
        # Ele responde depois: o lote volta a andar.
        sh(lote.pasta, "merge", "--no-ff", "-q", "-m", "merge t2", "auto-t2")
        await bed.lotes.report(lote.id, "t2", "integrada")
        await bed.settle()
        assert bed.lotes.get(lote.id).status == "verificando"

        # O main andou no meio: concluir recusa até o orquestrador trazê-lo.
        commit(bed.repo, "hotfix.txt", "x\n", "fix: urgente")
        with pytest.raises(LoteError, match="andou"):
            await bed.lotes.conclude(lote.id)
        # Mudança sem commit na pasta do main: o lote não mexe nela.
        sh(lote.pasta, "merge", "-q", "--no-edit", "main")
        (bed.repo / "app.txt").write_text("rascunho do Pedro\n", encoding="utf-8")
        with pytest.raises(LoteError, match="sem commit"):
            await bed.lotes.conclude(lote.id)
        sh(bed.repo, "checkout", "-q", "--", "app.txt")
        await bed.lotes.conclude(lote.id)
        assert all((bed.repo / f).exists() for f in ("a.txt", "b.txt", "hotfix.txt"))

    run(main())


def test_single_task_runs_beside_the_batch_with_its_own_limit(tmp_path):
    async def main():
        bed = Bed(tmp_path)
        bed.bind()
        await bed.lotes.create("Alfa", [("t1", "um"), ("t2", "dois"), ("t3", "três")], paralelo=2)
        single = bed.queue.enqueue("Alfa", "u1", "tarefa sozinha")
        await bed.settle()
        status = {i.tarefa: i.status for i in bed.queue.items}
        # O lote roda 2 por vez; a única roda no limite de sempre (1), sem esperar o lote.
        assert status == {"t1": "rodando", "t2": "rodando", "t3": "fila", "u1": "rodando"}
        assert single.lote == "" and "faz parte de um lote" not in auto_prompt(single)
        lote_item = next(i for i in bed.queue.items if i.tarefa == "t1")
        assert "commit" in auto_prompt(lote_item)

    run(main())


def test_rules_and_restart(tmp_path):
    async def main():
        bed = Bed(tmp_path)
        bed.bind()
        with pytest.raises(LoteError, match="de 2 a 8"):
            await bed.lotes.create("Alfa", [("t1", "só uma")])
        with pytest.raises(LoteError, match="estratégia"):
            await bed.lotes.create("Alfa", TASKS, estrategia="tanto-faz")
        bed.queue.enqueue("Alfa", "t1", "já na fila")
        with pytest.raises(LoteError, match="já está na fila"):
            await bed.lotes.create("Alfa", TASKS)
        lote = await bed.lotes.create("Alfa", [("t3", "três"), ("t4", "quatro")])
        with pytest.raises(LoteError, match="já tem um lote"):
            await bed.lotes.create("Alfa", [("t5", "cinco"), ("t6", "seis")])
        await bed.settle()
        return lote

    lote = run(main())
    # O núcleo reiniciou com o lote rodando: espera o Pedro, sem integrar nada sozinho.
    manager = LoteManager(tmp_path / "kanban-lotes.json", queue=None, prepare=None, open_agent=None, send=None, alive=None, notify=None, publish=None)
    again = manager.get(lote.id)
    assert again.status == "esperando" and "reiniciou" in again.aviso


def test_orchestrator_that_does_not_open_leaves_no_worktree(tmp_path):
    async def main():
        bed = Bed(tmp_path, open_fails=True)
        bed.bind()
        with pytest.raises(LoteError, match="não abriu"):
            await bed.lotes.create("Alfa", TASKS)
        assert bed.queue.items == [] and bed.lotes.lotes == []
        assert "lote-" not in sh(bed.repo, "branch")
        assert len(sh(bed.repo, "worktree", "list").splitlines()) == 1

    run(main())


def test_orchestrator_prompt_carries_the_side_by_side_rule():
    from harness_core.kanban_lote import Lote, LoteTarefa

    lote = Lote(id="ab12", projeto="Alfa", criado=0, base="main", base_oid="0" * 40, branch="lote-ab12", tarefas=[LoteTarefa("t1", "um")])
    text = orchestrator_prompt(lote)
    assert "lado a lado" in text and "git merge --no-ff" in text and "nunca faça push" in text.lower()


# --- rotas ----------------------------------------------------------------------------------

from .test_brain import AUTH, client, vault  # noqa: E402,F401 (fixtures)


def test_routes_validate_the_batch(client):
    first = client.post("/brain/projects/Alfa/tasks", json={"text": "Primeira do lote"}, headers=AUTH).json()
    assert client.get("/kanban/lotes", headers=AUTH).json() == {"lotes": []}
    assert client.post("/kanban/lotes", json={"projeto": "Alfa", "tarefas": [first["id"]]}, headers=AUTH).status_code == 422
    missing = client.post("/kanban/lotes", json={"projeto": "Alfa", "tarefas": [first["id"], "nao-existe"]}, headers=AUTH)
    assert missing.status_code == 404
    assert client.post("/kanban/lotes/zzz/retomar", headers=AUTH).status_code == 404
    assert client.post("/kanban/lotes/zzz/tarefas/t1", json={"estado": "talvez"}, headers=AUTH).status_code == 422


def test_cli_marks_and_concludes_through_the_core(monkeypatch, capsys):
    from harness_core import cli

    calls = []
    lote = {"id": "ab12", "projeto": "Alfa", "status": "concluido", "estrategia": "ao-terminar", "branch": "lote-ab12", "base": "main", "aviso": "",
            "tarefas": [{"tarefa": "t1", "estado": "integrada", "texto": "um", "branch": "auto-t1", "nota": ""}]}  # fmt: skip

    def fake(home, method, path, body=None):
        calls.append((method, path, body))
        if path == "/kanban/lotes":
            return {"lotes": [lote]}
        return lote

    monkeypatch.setattr(cli, "_core", fake)
    assert cli.main(["lote", "marcar", "ab12", "t1", "conflito", "--nota", "opostas"]) == 0
    assert calls[-1] == ("POST", "/kanban/lotes/ab12/tarefas/t1", {"estado": "conflito", "nota": "opostas"})
    assert cli.main(["lote", "concluir", "ab12"]) == 0
    assert calls[-1][:2] == ("POST", "/kanban/lotes/ab12/concluir") and "sem push" in capsys.readouterr().out
    assert cli.main(["lote", "marcar", "ab12", "t1"]) == 1  # uso errado
    assert cli.main(["lote", "ver"]) == 0 and "nenhum lote" in capsys.readouterr().out  # o concluído não aparece sem id


def test_route_creates_the_batch_worktree_and_opens_the_orchestrator(client, repo, monkeypatch):
    """A rota de verdade: a worktree do lote nasce no repositório do projeto e o orquestrador abre
    nela (com a tag que não hiberna); as tarefas entram na fila marcadas com o lote."""
    import types

    from harness_core import app as app_module
    from harness_core.sessions import SessionManager

    opened = []

    def fake_create(self, kind, cwd=None, **kwargs):
        opened.append({"kind": kind, "cwd": cwd, **kwargs})
        return types.SimpleNamespace(id=f"sess{len(opened)}")

    monkeypatch.setattr(SessionManager, "create", fake_create)
    monkeypatch.setattr(app_module.shutil, "which", lambda name: f"/usr/bin/{name}")
    ids = [client.post("/brain/projects/Alfa/tasks", json={"text": text}, headers=AUTH).json()["id"] for text in ("Lote um", "Lote dois")]
    made = client.post("/kanban/lotes", json={"projeto": "Alfa", "tarefas": ids, "paralelo": 2}, headers=AUTH)
    assert made.status_code == 201, made.text
    lote = made.json()
    assert lote["base"] == "main" and lote["branch"] == f"lote-{lote['id']}" and Path(lote["pasta"]).is_dir()
    assert f"lote-{lote['id']}" in sh(repo, "branch")
    orchestrator = opened[0]
    assert orchestrator["cwd"] == lote["pasta"] and orchestrator["tag"] == "lote" and "orquestrador do lote" in orchestrator["prompt"]
    queue = client.get("/kanban/auto", headers=AUTH).json()["itens"]
    assert {i["tarefa"] for i in queue} == set(ids) and all(i["lote"] == lote["id"] for i in queue)
    again = client.post("/kanban/lotes", json={"projeto": "Alfa", "tarefas": ids}, headers=AUTH)
    assert again.status_code == 409
    # O orquestrador (um terminal) não decide pelo Pedro nem começa lote.
    terminal = {**AUTH, "X-Harness-Session": "sess1"}
    assert client.post(f"/kanban/lotes/{lote['id']}/levar", headers=terminal).status_code == 403
    assert client.post(f"/kanban/lotes/{lote['id']}/encerrar", headers=terminal).status_code == 403
    assert client.post("/kanban/lotes", json={"projeto": "Beta", "tarefas": ["a", "b"]}, headers=terminal).status_code == 403
    closed = client.post(f"/kanban/lotes/{lote['id']}/encerrar", headers=AUTH).json()
    assert closed["status"] == "encerrado" and sh(repo, "rev-parse", "main") == lote["base_oid"]
