"""Lote da coluna Auto (v1.9.0): várias tarefas em paralelo, um orquestrador integra no main.

Regras do lote:

- **Escolha:** de 2 a 8 tarefas abertas de um projeto só (um repositório, um main), nenhuma já
  na fila do Auto. Um lote ativo por projeto (dois orquestradores levando ao mesmo main se
  atropelariam).
- **Execução:** cada tarefa entra na fila do Auto marcada com o lote e roda na própria worktree,
  como a tarefa única. As do lote rodam `paralelo` por vez (1 a 4), fora do limite da fila comum.
- **Orquestrador:** ao começar, o núcleo cria a worktree do lote (branch `lote-…`, a partir do
  HEAD da pasta do projeto, o mesmo ponto de onde saem as worktrees das tarefas) e abre nela um
  agente que recebe as tarefas para integrar, uma por vez, e acompanha o lote por `metis lote ver`.
- **Estratégia:** `ao-terminar` (padrão) manda cada tarefa ao orquestrador assim que ela
  termina, na ordem em que terminaram (o conflito aparece cedo); `no-fim` espera todas
  terminarem e integra na ordem da escolha.
- **Integrar:** o orquestrador faz `git merge --no-ff` do branch da tarefa no branch do lote,
  resolve os conflitos de texto, lê lado a lado as regras das tarefas do mesmo domínio (estado
  com chave que a outra tarefa muda), roda os testes e diz o resultado (`metis lote marcar`). O
  núcleo confere no git: só vale "integrada" com o branch da tarefa dentro do branch do lote e a
  worktree do lote limpa, sem merge pela metade.
- **Conflito sem solução segura:** `git merge --abort`, marca conflito com o porquê, e o lote
  segue com as outras.
- **Falha:** tarefa que não abriu ou cujo terminal fechou antes de terminar fica fora; a que
  terminou sem nenhuma mudança fica como "sem mudança" e não segura o lote.
- **Main:** só anda no fim. Com tudo resolvido, o orquestrador traz o main atual para o branch
  do lote, roda a suíte inteira e chama `metis lote concluir`; o núcleo avança o main por
  fast-forward (nunca um merge no main, nunca push). O main nunca fica no meio de um merge.
- **Decisão do Pedro:** com falha ou conflito, o lote não leva nada ao main sozinho: para em
  "esperando você" e avisa. O Pedro retoma (o conflito volta ao orquestrador, reaberto se
  fechou), leva ao main só o que foi integrado, ou encerra (as worktrees ficam).

O estado mora em `<HARNESS_HOME>/kanban-lotes.json`. O núcleo que reinicia no meio de um lote o
deixa em "esperando você" (o orquestrador e as tarefas que rodavam fecharam junto).

**Fim do lote (v1.14.0):** o lote sai da coluna Auto assim que termina: `concluido` (o main
andou, ou nenhuma tarefa trouxe mudança) ou `encerrado` (pelo Pedro). Lote sem nenhuma tarefa
também conta como terminado (um arquivo antigo ou mexido à mão) e vira `encerrado` ao carregar.
`ativo` na vista diz o que a coluna mostra. As tarefas não saem de onde estão (Em teste,
Concluída…) e o lote terminado fica no histórico (os `KEEP_DONE` últimos), em
`metis lote historico` e `metis lote ver <id>`.

**Lançar no fim (v1.17.0):** com o main levado adiante, `on_land` é chamado; no repositório da
MÊTIS, o núcleo roda o `metis lancar` em segundo plano (versão, CHANGELOG, tag e push; `lancar.py`).
"""

from __future__ import annotations

import asyncio
import json
import os
import secrets
import tempfile
import threading
import time
from dataclasses import asdict, dataclass, field, fields
from pathlib import Path
from typing import Awaitable, Callable

from . import gitops

ESTRATEGIAS = ("ao-terminar", "no-fim")
MIN_TAREFAS = 2
MAX_TAREFAS = 8
MAX_PARALELO = 4
#: Quantos lotes terminados ficam na lista.
KEEP_DONE = 10
#: Fim de turno do orquestrador tão logo depois do pedido é o turno de antes (não cobra nada).
NUDGE_AFTER = 30.0

#: Estados da tarefa no lote.
ABERTOS = ("na-fila", "rodando")
#: Já decidida: não entra mais na integração.
RESOLVIDOS = ("integrada", "conflito", "falhou", "sem-mudanca", "cancelada")
#: Estados do lote.
ATIVOS = ("rodando", "verificando", "esperando")


class LoteError(ValueError):
    def __init__(self, message: str, code: int | None = None) -> None:
        super().__init__(message)
        self.code = code


@dataclass
class LoteTarefa:
    tarefa: str
    texto: str
    #: id do item na fila do Auto
    item: str = ""
    #: na-fila, rodando, pronta, integrando, integrada, conflito, falhou, sem-mudanca, cancelada
    estado: str = "na-fila"
    branch: str = ""
    pasta: str = ""
    sessao: str = ""
    #: o que o orquestrador (ou o núcleo) disse: o conflito, o erro, a conferência
    nota: str = ""
    terminou: float = 0.0
    integrada: float = 0.0


@dataclass
class Lote:
    id: str
    projeto: str
    criado: float
    estrategia: str = "ao-terminar"
    paralelo: int = 3
    #: rodando, verificando, esperando, concluido, encerrado
    status: str = "rodando"
    #: o branch que o lote leva adiante (o do HEAD da pasta do projeto ao começar) e onde estava
    base: str = ""
    base_oid: str = ""
    repo: str = ""
    branch: str = ""
    pasta: str = ""
    #: o terminal do orquestrador
    sessao: str = ""
    #: a tarefa que o orquestrador está integrando agora
    atual: str = ""
    enviado: float = 0.0
    cobrado: bool = False
    aviso: str = ""
    fim: float = 0.0
    #: o jeito do orquestrador (cli, agente, modelo, esforco, permissao)
    orquestrador: dict = field(default_factory=dict)
    tarefas: list[LoteTarefa] = field(default_factory=list)

    def to_dict(self) -> dict:
        data = asdict(self)
        counts: dict[str, int] = {}
        for t in self.tarefas:
            counts[t.estado] = counts.get(t.estado, 0) + 1
        data["contagem"] = counts
        data["ativo"] = self.ativo
        return data

    @property
    def ativo(self) -> bool:
        """Ainda na coluna Auto: rodando, verificando ou esperando o Pedro, com tarefas."""
        return self.status in ATIVOS and bool(self.tarefas)

    def tarefa(self, tarefa: str) -> LoteTarefa | None:
        return next((t for t in self.tarefas if t.tarefa == tarefa), None)


Prepare = Callable[["Lote"], Awaitable[dict]]
OpenAgent = Callable[["Lote", str], Awaitable[str]]


class LoteManager:
    """Os lotes. `queue` é a fila do Auto; `prepare` cria a worktree do lote e devolve repo,
    base, base_oid, branch e pasta; `open_agent` abre o orquestrador e devolve a sessão; `send`
    manda texto ao terminal dele; `alive` diz se ele ainda está aberto; `notify` avisa o Pedro."""

    def __init__(
        self,
        path: Path,
        *,
        queue,
        prepare: Prepare,
        open_agent: OpenAgent,
        send: Callable[[str, str], bool],
        alive: Callable[[str], bool],
        notify: Callable[[str, str], None],
        publish: Callable[[dict], None],
        on_land: Callable[["Lote"], bool] | None = None,
    ) -> None:
        self.path = path
        self.queue = queue
        self.prepare = prepare
        self.open_agent = open_agent
        self.send = send
        self.alive = alive
        self.notify = notify
        self.publish = publish
        #: v1.17.0: o main andou no fim do lote; no repositório da MÊTIS, o núcleo lança a versão nova
        #: (devolve True quando começou a lançar).
        self.on_land = on_land
        self.loop: asyncio.AbstractEventLoop | None = None
        self._lock = threading.RLock()
        self._advancing: asyncio.Lock | None = None
        self._tasks: set[asyncio.Task] = set()
        self.lotes = self._load()

    # --- arquivo --------------------------------------------------------------------

    def _load(self) -> list[Lote]:
        try:
            data = json.loads(self.path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            return []
        names = {f.name for f in fields(Lote)}
        task_names = {f.name for f in fields(LoteTarefa)}
        lotes: list[Lote] = []
        for raw in data.get("lotes", []) if isinstance(data, dict) else []:
            try:
                tarefas = [LoteTarefa(**{k: v for k, v in t.items() if k in task_names}) for t in raw.get("tarefas", [])]
                lote = Lote(**{k: v for k, v in raw.items() if k in names and k != "tarefas"}, tarefas=tarefas)
            except (TypeError, AttributeError):
                continue
            if not lote.tarefas and lote.status in ATIVOS:
                # Lote sem tarefas não tem o que rodar nem integrar: termina e sai da coluna.
                lote.status, lote.fim = "encerrado", lote.fim or time.time()
                lote.aviso = "lote sem tarefas: saiu da coluna Auto sem mexer no main"
            if lote.status in ("rodando", "verificando"):
                # O núcleo caiu no meio: o orquestrador e as tarefas que rodavam fecharam junto.
                lote.status = "esperando"
                lote.aviso = "o núcleo reiniciou no meio do lote: o orquestrador fechou. Retome, leve ao main o que já foi integrado ou encerre."
            for t in lote.tarefas:
                if t.estado == "integrando":
                    t.estado = "pronta"
            lote.atual = ""
            lotes.append(lote)
        return lotes

    def _save(self) -> None:
        done = [lote for lote in self.lotes if lote.status not in ATIVOS]
        keep = {lote.id for lote in sorted(done, key=lambda lote: lote.fim or lote.criado, reverse=True)[:KEEP_DONE]}
        self.lotes = [lote for lote in self.lotes if lote.status in ATIVOS or lote.id in keep]
        self.path.parent.mkdir(parents=True, exist_ok=True)
        text = json.dumps({"lotes": [asdict(lote) for lote in self.lotes]}, ensure_ascii=False, indent=2)
        fd, tmp = tempfile.mkstemp(prefix=".kanban-lotes-", suffix=".tmp", dir=self.path.parent)
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as handle:
                handle.write(text)
            os.replace(tmp, self.path)
        except BaseException:
            try:
                os.unlink(tmp)
            except OSError:
                pass
            raise

    def _changed(self) -> None:
        with self._lock:
            try:
                self._save()
            except OSError:
                pass
            view = self.view()
        self.publish({"type": "kanban.lotes", **view})

    # --- leitura --------------------------------------------------------------------

    def view(self) -> dict:
        with self._lock:
            return {"lotes": [lote.to_dict() for lote in self.lotes]}

    def get(self, lote_id: str) -> Lote:
        with self._lock:
            lote = next((lote for lote in self.lotes if lote.id == lote_id), None)
        if lote is None:
            raise LoteError(f"lote desconhecido: {lote_id}", 404)
        return lote

    def of_session(self, session_id: str) -> Lote | None:
        with self._lock:
            return next((lote for lote in self.lotes if lote.sessao == session_id and lote.status in ATIVOS), None)

    # --- começar --------------------------------------------------------------------

    async def create(
        self,
        projeto: str,
        tarefas: list[tuple[str, str]],
        *,
        estrategia: str = "ao-terminar",
        paralelo: int = 3,
        run: dict | None = None,
        orquestrador: dict | None = None,
    ) -> Lote:
        """`tarefas`: (id, texto) na ordem da escolha. `run`: o jeito das tarefas (cli, agente,
        modelo, esforco, permissao); `orquestrador`: o do orquestrador (cli, agente, modelo, esforco)."""
        run = dict(run or {})
        if estrategia not in ESTRATEGIAS:
            raise LoteError("estratégia: ao-terminar ou no-fim")
        if not MIN_TAREFAS <= len(tarefas) <= MAX_TAREFAS:
            raise LoteError(f"um lote tem de {MIN_TAREFAS} a {MAX_TAREFAS} tarefas")
        if len({t for t, _ in tarefas}) != len(tarefas):
            raise LoteError("a mesma tarefa duas vezes no lote")
        if not 1 <= paralelo <= MAX_PARALELO:
            raise LoteError(f"de 1 a {MAX_PARALELO} tarefas do lote ao mesmo tempo")
        with self._lock:
            if any(lote.projeto == projeto and lote.status in ATIVOS for lote in self.lotes):
                raise LoteError(f"{projeto} já tem um lote em andamento: termine ou encerre aquele antes", 409)
        busy = [t for t, _ in tarefas if any(i.projeto == projeto and i.tarefa == t and i.status in ("fila", "rodando") for i in self.queue.items)]
        if busy:
            raise LoteError(f"já está na fila do Auto: {', '.join(busy)}", 409)
        lote = Lote(
            id=secrets.token_hex(4),
            projeto=projeto,
            criado=time.time(),
            estrategia=estrategia,
            paralelo=paralelo,
            orquestrador={k: v for k, v in (orquestrador or {}).items() if k in ("cli", "agente", "modelo", "esforco", "permissao") and v},
            tarefas=[LoteTarefa(tarefa=t, texto=" ".join(texto.split())[:2000]) for t, texto in tarefas],
        )
        place = await self.prepare(lote)  # a worktree do lote; erro aqui não deixa nada para trás
        lote.repo, lote.base, lote.base_oid = place["repo"], place["base"], place["base_oid"]
        lote.branch, lote.pasta = place["branch"], place["pasta"]
        try:
            lote.sessao = await self.open_agent(lote, orchestrator_prompt(lote))
        except Exception as exc:
            # O orquestrador não abriu: a worktree do lote, que acabou de nascer, sai junto.
            try:
                await gitops.remove_worktree(lote.repo, lote.pasta, force=True)
                await gitops.git(lote.repo, "branch", "-D", lote.branch, check=False)
            except gitops.GitError:
                pass
            raise LoteError(f"o orquestrador não abriu: {exc}") from exc
        with self._lock:
            self.lotes.append(lote)
        for t in lote.tarefas:
            try:
                item = self.queue.enqueue(projeto, t.tarefa, t.texto, lote=lote.id, paralelo=paralelo, **{k: v for k, v in run.items() if k != "onde"})
            except ValueError as exc:  # a tarefa entrou na fila neste meio tempo
                with self._lock:
                    t.estado, t.nota, t.terminou = "falhou", f"não entrou na fila: {exc}", time.time()
                continue
            with self._lock:
                t.item = item.id
        self._changed()
        self.kick()
        return lote

    # --- acompanhar a fila ------------------------------------------------------------

    def sync(self, items: list[dict]) -> None:
        """Cada mudança da fila do Auto (pode vir de qualquer thread): o estado das tarefas do lote."""
        by_id = {i["id"]: i for i in items}
        changed = False
        with self._lock:
            for lote in self.lotes:
                if lote.status not in ATIVOS:
                    continue
                for t in lote.tarefas:
                    item = by_id.get(t.item) if t.item else None
                    if item is None:
                        continue
                    if item.get("tarefa") and item["tarefa"] != t.tarefa:
                        t.tarefa, changed = item["tarefa"], True  # o título mudou no cartão
                    if item.get("sessao") and t.sessao != item["sessao"]:
                        t.sessao, t.pasta, changed = item["sessao"], item.get("pasta") or t.pasta, True
                    if t.estado not in ABERTOS:
                        continue
                    status = item.get("status")
                    nxt = {"fila": "na-fila", "rodando": "rodando", "feito": "pronta", "erro": "falhou", "cancelado": "cancelada"}.get(status, t.estado)
                    if nxt == t.estado:
                        continue
                    t.estado, changed = nxt, True
                    if nxt in ("pronta", "falhou", "cancelada"):
                        t.terminou = time.time()
                    if nxt == "falhou":
                        t.nota = item.get("erro") or "a tarefa não terminou"
        if changed:
            self._changed()
            self.kick()

    def on_bus_event(self, event: dict) -> None:
        """O terminal do orquestrador: fim de turno sem dizer o resultado e terminal fechado."""
        if event.get("type") != "session.status":
            return
        lote = self.of_session(str(event.get("id") or ""))
        if lote is None:
            return
        if event.get("status") == "exited":
            with self._lock:
                if lote.status in ("rodando", "verificando"):
                    self._wait(lote, "o terminal do orquestrador fechou: retome para abrir outro")
            self._changed()
            return
        if event.get("status") == "waiting" and event.get("atencao") == "terminou":
            self._spawn(self._turn_ended(lote.id))

    # --- o laço ---------------------------------------------------------------------

    def bind(self, loop: asyncio.AbstractEventLoop) -> None:
        self.loop = loop
        self.kick()

    def kick(self) -> None:
        self._spawn_threadsafe(self.advance)

    def _spawn_threadsafe(self, factory: Callable[[], Awaitable[None]]) -> None:
        loop = self.loop
        if loop is None or loop.is_closed():
            return
        try:
            running = asyncio.get_running_loop()
        except RuntimeError:
            running = None
        if running is loop:
            self._spawn(factory())
        else:
            loop.call_soon_threadsafe(lambda: self._spawn(factory()))

    def _spawn(self, coro) -> None:
        if self.loop is None:
            coro.close()
            return
        task = self.loop.create_task(coro)
        self._tasks.add(task)
        task.add_done_callback(self._tasks.discard)

    async def advance(self) -> None:
        """Manda ao orquestrador a próxima tarefa pronta de cada lote, ou o fim do lote."""
        if self._advancing is None:
            self._advancing = asyncio.Lock()
        async with self._advancing:
            with self._lock:
                lotes = [lote for lote in self.lotes if lote.status == "rodando" and not lote.atual]
            for lote in lotes:
                await self._advance_one(lote)

    async def _advance_one(self, lote: Lote) -> None:
        while True:
            with self._lock:
                if lote.status != "rodando" or lote.atual:
                    return
                candidate = self._next(lote)
                settled = all(t.estado in RESOLVIDOS for t in lote.tarefas)
            if candidate is None:
                if settled:
                    with self._lock:
                        problems = [t for t in lote.tarefas if t.estado in ("conflito", "falhou")]
                        integrated = [t for t in lote.tarefas if t.estado == "integrada"]
                        if problems:
                            names = "; ".join(f"{_short(t.texto)} ({'conflito' if t.estado == 'conflito' else 'falhou'})" for t in problems)
                            self._wait(lote, f"fora da integração: {names}. Retome, leve ao main só o que foi integrado ou encerre.")
                        elif not integrated:
                            lote.status, lote.fim = "concluido", time.time()
                            lote.aviso = "nenhuma tarefa trouxe mudança: o main ficou como estava"
                        else:
                            self._final(lote)
                    self._changed()
                return
            inspected = await self._inspect(lote, candidate)
            with self._lock:
                if inspected == "sem-mudanca":
                    candidate.estado, candidate.nota = "sem-mudanca", "terminou sem commit nem mudança na worktree"
                    self._changed()
                    continue
                if inspected.startswith("erro:"):
                    candidate.estado, candidate.nota = "falhou", inspected[5:].strip()
                    self._changed()
                    continue
                candidate.estado = "integrando"
                lote.atual, lote.enviado, lote.cobrado = candidate.tarefa, time.time(), False
                text = integrate_message(lote, candidate, inspected)
            if not self.send(lote.sessao, text):
                with self._lock:
                    candidate.estado, lote.atual = "pronta", ""
                    self._wait(lote, "o terminal do orquestrador não está aberto: retome para abrir outro")
            self._changed()
            return

    def _next(self, lote: Lote) -> LoteTarefa | None:
        ready = [t for t in lote.tarefas if t.estado == "pronta"]
        if not ready:
            return None
        if lote.estrategia == "no-fim":
            if any(t.estado in ABERTOS for t in lote.tarefas):
                return None
            return ready[0]  # a ordem da escolha
        return min(ready, key=lambda t: t.terminou)

    async def _inspect(self, lote: Lote, t: LoteTarefa) -> str:
        """Branch, commits novos e mudança sem commit da worktree da tarefa (texto para o pedido),
        "sem-mudanca", ou "erro: …"."""
        if not t.pasta or not Path(t.pasta).is_dir():
            return "erro: a worktree da tarefa sumiu"
        try:
            branch = (await gitops.git(t.pasta, "rev-parse", "--abbrev-ref", "HEAD")).strip()
            if not branch or branch == "HEAD":
                return "erro: a worktree da tarefa está sem branch (HEAD solto)"
            ahead = int((await gitops.git(lote.repo, "rev-list", "--count", f"{lote.branch}..{branch}")).strip() or 0)
            dirty = [line for line in (await gitops.git(t.pasta, "status", "--porcelain")).splitlines() if line.strip()]
        except (gitops.GitError, ValueError) as exc:
            return f"erro: o git da worktree da tarefa falhou ({exc})"
        with self._lock:
            t.branch = branch
        if ahead == 0 and not dirty:
            return "sem-mudanca"
        parts = [f"{ahead} commit(s) novo(s) no branch"]
        if dirty:
            parts.append(f"{len(dirty)} arquivo(s) com mudança sem commit na worktree da tarefa")
        return "; ".join(parts)

    def _final(self, lote: Lote) -> None:
        """Com o lock pego: tudo resolvido e ao menos uma integrada; o orquestrador fecha o lote."""
        lote.status, lote.aviso = "verificando", ""
        lote.enviado, lote.cobrado = time.time(), False
        if not self.send(lote.sessao, final_message(lote)):
            self._wait(lote, "o terminal do orquestrador não está aberto: retome para abrir outro")

    def _wait(self, lote: Lote, why: str) -> None:
        """Com o lock pego: o lote para e espera o Pedro."""
        if lote.status == "esperando" and lote.aviso == why:
            return
        lote.status, lote.aviso = "esperando", why
        try:
            self.notify(f"Lote de {lote.projeto} espera você", f"{why[:1].upper()}{why[1:]}. Clique para ver o lote no Kanban.")
        except Exception:  # noqa: BLE001 - o aviso nunca segura o lote
            pass

    async def _turn_ended(self, lote_id: str) -> None:
        """O orquestrador terminou um turno. Se a integração em curso já está no branch do lote, o
        núcleo marca por ele; senão cobra uma vez e, no segundo turno calado, o lote espera o Pedro."""
        try:
            lote = self.get(lote_id)
        except LoteError:
            return
        with self._lock:
            current = lote.tarefa(lote.atual) if lote.atual else None
            recent = time.time() - lote.enviado < NUDGE_AFTER
            verifying = lote.status == "verificando"
        if verifying:
            if recent:
                return
            with self._lock:
                if lote.cobrado:
                    self._wait(lote, "o orquestrador parou sem levar o lote ao main (metis lote concluir)")
                else:
                    lote.cobrado = True
                    self.send(lote.sessao, f"[MÊTIS · lote {lote.id}] Falta fechar o lote: quando a suíte estiver verde, rode `metis lote concluir {lote.id}`.")
            self._changed()
            return
        if current is None or current.estado != "integrando":
            return
        if await self._integrated(lote, current) is None:
            with self._lock:
                if current.estado == "integrando":
                    current.estado, current.integrada = "integrada", time.time()
                    current.nota = current.nota or "conferida pelo núcleo no fim do turno do orquestrador"
                    lote.atual = ""
            self._changed()
            self.kick()
            return
        if recent:
            return
        with self._lock:
            if lote.cobrado:
                self._wait(lote, f"o orquestrador parou no meio da integração de {current.tarefa}")
            else:
                lote.cobrado = True
                self.send(
                    lote.sessao,
                    f"[MÊTIS · lote {lote.id}] A tarefa {current.tarefa} ainda não foi marcada. Termine a integração e rode "
                    f"`metis lote marcar {lote.id} {current.tarefa} integrada`, ou desfaça (`git merge --abort`) e rode "
                    f'`metis lote marcar {lote.id} {current.tarefa} conflito --nota "o porquê"`.',
                )
        self._changed()

    async def _integrated(self, lote: Lote, t: LoteTarefa) -> str | None:
        """None quando o branch da tarefa está dentro do branch do lote e a worktree do lote está
        limpa; senão, o motivo."""
        clean = await self._clean(lote)
        if clean:
            return clean
        if not t.branch:
            return "o branch da tarefa é desconhecido"
        try:
            await gitops.git(lote.repo, "merge-base", "--is-ancestor", t.branch, lote.branch)
        except gitops.GitError:
            return f"o branch {t.branch} ainda não está no branch do lote ({lote.branch}): faça o git merge --no-ff dele"
        return None

    async def _clean(self, lote: Lote) -> str | None:
        try:
            op = await gitops.operation(lote.pasta)
            if op:
                return f"a worktree do lote está no meio de um {op}: termine (commit) ou desfaça (--abort)"
            dirty = [line for line in (await gitops.git(lote.pasta, "status", "--porcelain", "--untracked-files=no")).splitlines() if line.strip()]
        except gitops.GitError as exc:
            return f"o git da worktree do lote falhou: {exc}"
        if dirty:
            return "a worktree do lote tem mudança sem commit: faça o commit antes"
        return None

    # --- o que o orquestrador diz ---------------------------------------------------

    async def report(self, lote_id: str, tarefa: str, estado: str, nota: str = "") -> Lote:
        if estado not in ("integrada", "conflito"):
            raise LoteError("estado: integrada ou conflito")
        lote = self.get(lote_id)
        with self._lock:
            t = lote.tarefa(tarefa)
            if t is None:
                raise LoteError(f"a tarefa {tarefa} não é deste lote", 404)
            if t.estado not in ("integrando", "pronta", "conflito"):
                raise LoteError(f"a tarefa {tarefa} está {t.estado}: só se marca a que veio para integrar", 409)
        if estado == "integrada":
            why = await self._integrated(lote, t)
            if why:
                raise LoteError(why, 409)
        else:
            why = await self._clean(lote)
            if why:
                raise LoteError(f"{why}. No conflito, o branch do lote volta a como estava antes do merge.", 409)
            if not nota.strip():
                raise LoteError("diga na --nota por que não deu para integrar (vai para o Pedro decidir)")
        with self._lock:
            t.estado = estado
            t.nota = " ".join(nota.split())[:600]
            if estado == "integrada":
                t.integrada = time.time()
            if lote.atual == t.tarefa:
                lote.atual = ""
            if lote.status == "esperando" and self.alive(lote.sessao) and not any(x.estado == "integrando" for x in lote.tarefas):
                # O orquestrador que tinha parado respondeu: o lote segue (e no fim reavalia).
                lote.status, lote.aviso = "rodando", ""
        self._changed()
        self.kick()
        return lote

    async def conclude(self, lote_id: str) -> Lote:
        """O orquestrador fecha o lote: o main avança por fast-forward até o branch do lote."""
        lote = self.get(lote_id)
        with self._lock:
            if lote.status != "verificando":
                pending = [t.tarefa for t in lote.tarefas if t.estado not in RESOLVIDOS]
                if lote.status in ("concluido", "encerrado"):
                    raise LoteError(f"o lote já está {lote.status}", 409)
                if pending:
                    raise LoteError(f"ainda há tarefas por resolver: {', '.join(pending)}", 409)
                raise LoteError("o lote espera o Pedro decidir (retomar, levar ao main ou encerrar)", 409)
        why = await self._clean(lote)
        if why:
            raise LoteError(why, 409)
        missing = []
        for t in lote.tarefas:
            if t.estado == "integrada" and t.branch:
                try:
                    await gitops.git(lote.repo, "merge-base", "--is-ancestor", t.branch, lote.branch)
                except gitops.GitError:
                    missing.append(t.tarefa)
        if missing:
            raise LoteError(f"o branch do lote não tem mais o trabalho de: {', '.join(missing)}", 409)
        await self._land(lote)
        with self._lock:
            lote.status, lote.fim, lote.aviso, lote.atual = "concluido", time.time(), "", ""
            done = sum(t.estado == "integrada" for t in lote.tarefas)
        self._changed()
        launching = False
        if self.on_land is not None:
            try:
                launching = bool(self.on_land(lote))
            except Exception:  # noqa: BLE001 - o lançamento nunca desfaz o fim do lote
                launching = False
        after = "A MÊTIS está lançando a versão nova (versão, CHANGELOG, tag e push)." if launching else "Sem push. Confira e publique quando quiser."
        try:
            self.notify(f"Lote de {lote.projeto} chegou ao {lote.base}", f"{done} tarefa(s) integrada(s) no {lote.base}. {after}")
        except Exception:  # noqa: BLE001
            pass
        return lote

    async def _land(self, lote: Lote) -> None:
        repo = lote.repo
        try:
            tip = (await gitops.git(repo, "rev-parse", "--verify", f"{lote.branch}^{{commit}}")).strip()
            old = (await gitops.git(repo, "rev-parse", "--verify", f"refs/heads/{lote.base}")).strip()
        except gitops.GitError as exc:
            raise LoteError(f"não achei os branches do lote: {exc}", 409) from exc
        try:
            await gitops.git(repo, "merge-base", "--is-ancestor", old, tip)
        except gitops.GitError:
            raise LoteError(
                f"o {lote.base} andou desde o começo do lote: traga-o para o branch do lote (git merge {lote.base}), rode a suíte de novo "
                f"e chame `metis lote concluir {lote.id}` outra vez",
                409,
            ) from None
        holder = next((w for w in await gitops.list_worktrees(repo) if w["branch"] == lote.base), None)
        if holder is None:
            await gitops.git(repo, "update-ref", f"refs/heads/{lote.base}", tip, old)
            return
        dirty = [line for line in (await gitops.git(holder["path"], "status", "--porcelain", "--untracked-files=no")).splitlines() if line.strip()]
        if dirty:
            raise LoteError(
                f"a pasta do {lote.base} ({holder['path']}) tem mudança sem commit: o lote não mexe nela. Peça ao Pedro para guardar "
                f"essa mudança e chame `metis lote concluir {lote.id}` de novo",
                409,
            )
        try:
            await gitops.git(holder["path"], "merge", "--ff-only", tip)
        except gitops.GitError as exc:
            raise LoteError(f"o fast-forward do {lote.base} falhou: {exc}", 409) from exc

    # --- o que o Pedro decide -------------------------------------------------------

    async def resume(self, lote_id: str) -> Lote:
        """Retomar: os conflitos voltam ao orquestrador (reaberto se fechou) e o lote segue."""
        lote = self.get(lote_id)
        with self._lock:
            if lote.status not in ("esperando", "rodando", "verificando"):
                raise LoteError(f"o lote já está {lote.status}", 409)
        if not lote.sessao or not self.alive(lote.sessao):
            if not lote.pasta or not Path(lote.pasta).is_dir():
                raise LoteError("a worktree do lote sumiu: encerre o lote", 409)
            sessao = await self.open_agent(lote, orchestrator_prompt(lote, resumed=True))
            with self._lock:
                lote.sessao = sessao
        with self._lock:
            for t in lote.tarefas:
                if t.estado in ("conflito", "integrando"):
                    t.estado = "pronta"
            lote.status, lote.aviso, lote.atual = "rodando", "", ""
        self._changed()
        self.kick()
        return lote

    async def accept(self, lote_id: str) -> Lote:
        """Levar ao main só o que foi integrado: o que falhou ou deu conflito fica de fora."""
        lote = self.get(lote_id)
        with self._lock:
            if lote.status != "esperando":
                raise LoteError("só no lote que espera você", 409)
            if any(t.estado in ABERTOS or t.estado == "pronta" for t in lote.tarefas):
                raise LoteError("ainda há tarefas rodando ou por integrar: espere ou retome", 409)
            if not any(t.estado == "integrada" for t in lote.tarefas):
                raise LoteError("nenhuma tarefa foi integrada: não há o que levar ao main", 409)
        if not lote.sessao or not self.alive(lote.sessao):
            sessao = await self.open_agent(lote, orchestrator_prompt(lote, resumed=True))
            with self._lock:
                lote.sessao = sessao
        with self._lock:
            for t in lote.tarefas:
                if t.estado == "conflito":
                    t.nota = (t.nota + " · fica de fora por decisão do Pedro").strip(" ·")
            self._final(lote)
        self._changed()
        return lote

    def close(self, lote_id: str) -> Lote:
        """Encerrar: o que ainda está na fila sai dela; o que roda segue até o fim, mas o lote não
        integra mais nada. O main fica como estava; as worktrees e o branch do lote ficam."""
        lote = self.get(lote_id)
        with self._lock:
            if lote.status not in ATIVOS:
                raise LoteError(f"o lote já está {lote.status}", 409)
            queued = [t.item for t in lote.tarefas if t.estado == "na-fila" and t.item]
        for item_id in queued:
            try:
                self.queue.cancel(item_id)
            except ValueError:
                pass
        with self._lock:
            for t in lote.tarefas:
                if t.estado not in RESOLVIDOS:
                    t.estado = "cancelada" if t.estado == "na-fila" else t.estado
            lote.status, lote.fim, lote.atual = "encerrado", time.time(), ""
            lote.aviso = "encerrado pelo Pedro: o main ficou como estava"
        self._changed()
        return lote


# --- os pedidos ao orquestrador ---------------------------------------------------------


def _short(text: str, size: int = 60) -> str:
    """O título da tarefa para o aviso ao Pedro (o id fica para o orquestrador)."""
    text = " ".join(text.split())
    return text if len(text) <= size else text[: size - 1].rstrip() + "…"


def _task_lines(lote: Lote) -> list[str]:
    return [f"- {t.tarefa} · {t.texto[:160]}" for t in lote.tarefas]


def orchestrator_prompt(lote: Lote, resumed: bool = False) -> str:
    strategy = (
        "cada tarefa chega para você integrar assim que termina, na ordem em que terminam"
        if lote.estrategia == "ao-terminar"
        else "as tarefas chegam para você integrar depois que todas terminarem, na ordem da escolha"
    )
    return "\n".join(
        [
            f"Você é o orquestrador do lote {lote.id} da coluna Auto da MÊTIS · projeto {lote.projeto}.",
            "",
            f"Esta pasta é a worktree do lote, no branch {lote.branch}, que saiu do {lote.base} ({lote.base_oid[:8]}). As tarefas do lote "
            "rodam ao mesmo tempo, cada uma na própria worktree, com outros agentes:",
            *_task_lines(lote),
            "",
            f"Como funciona: {strategy}. A MÊTIS escreve aqui, uma por vez, qual tarefa integrar, com o branch e a pasta dela. Entre um pedido "
            f"e outro, não faça nada além de acompanhar (`metis lote ver {lote.id}` mostra o estado de cada tarefa). Para integrar:",
            "1. Se a worktree da tarefa tiver mudança sem commit, faça o commit lá (git -C <pasta> add -A e commit) antes de juntar.",
            "2. Aqui, `git merge --no-ff <branch da tarefa>` (sempre merge: a MÊTIS confere que o branch está dentro do branch do lote).",
            "3. Resolva os conflitos mantendo o que cada tarefa quis. Arquivo de versão e CHANGELOG ficam com uma versão só, com uma seção por tarefa.",
            "4. Além dos conflitos de texto, leia lado a lado as regras desta tarefa e das já integradas no mesmo domínio: estado guardado com "
            "chave (data, posição, nome, número) que a outra tarefa muda, a mesma função mudada pelas duas, rota ou campo com dois significados. "
            "Corrija o cruzamento num commit de integração, com um teste na junção das duas.",
            "5. Rode os testes e o build que o projeto tiver. Verde: "
            f"`metis lote marcar {lote.id} <tarefa> integrada`.",
            "6. Se não der para resolver com segurança (decisão de produto, as duas tarefas querem coisas opostas): `git merge --abort` e "
            f'`metis lote marcar {lote.id} <tarefa> conflito --nota "o porquê, em uma frase"`. O Pedro decide depois; siga com as outras.',
            "",
            f"No fim, quando a MÊTIS pedir, traga o {lote.base} atual (git merge {lote.base}), rode a suíte inteira e rode `metis lote concluir {lote.id}`: "
            f"é a MÊTIS que leva o {lote.base} adiante, por fast-forward. Nunca mexa no {lote.base} nem na pasta dele, nunca faça push nem abra PR, "
            "e não mexa nas tarefas do kanban (a MÊTIS move os cartões).",
            "",
            (
                f"Este é um orquestrador reaberto: o anterior fechou. Veja o estado com `metis lote ver {lote.id}` e o branch com git log antes "
                "do próximo pedido; se houver um merge pela metade, desfaça com git merge --abort."
                if resumed
                else "Por agora, só leia o projeto (README, mapa, testes) para conhecer o terreno e responda em uma linha que está pronto."
            ),
        ]
    )


def integrate_message(lote: Lote, t: LoteTarefa, inspected: str) -> str:
    done = [x for x in lote.tarefas if x.estado == "integrada"]
    return "\n".join(
        [
            f"[MÊTIS · lote {lote.id}] Integre a tarefa {t.tarefa}: {t.texto[:300]}",
            f"Branch: {t.branch} · pasta: {t.pasta} · {inspected}.",
            f"Já integradas: {', '.join(f'{x.tarefa} ({x.texto[:60]})' for x in done) if done else 'nenhuma ainda'}.",
            f"Siga os passos 1 a 6 e termine com `metis lote marcar {lote.id} {t.tarefa} integrada` (ou conflito --nota).",
        ]
    )


def final_message(lote: Lote) -> str:
    done = [t for t in lote.tarefas if t.estado == "integrada"]
    out = [t for t in lote.tarefas if t.estado in ("conflito", "falhou")]
    lines = [
        f"[MÊTIS · lote {lote.id}] Tudo resolvido: {len(done)} tarefa(s) integrada(s) no {lote.branch}.",
        *([f"Ficam de fora: {', '.join(f'{t.tarefa} ({t.estado})' for t in out)}."] if out else []),
        f"Agora: traga o {lote.base} atual (git merge {lote.base}), confira que a versão e o CHANGELOG estão coerentes, rode a suíte inteira e o build "
        f"e, verde, rode `metis lote concluir {lote.id}`. Se a MÊTIS recusar, leia o motivo, corrija e rode de novo.",
    ]
    return "\n".join(lines)
