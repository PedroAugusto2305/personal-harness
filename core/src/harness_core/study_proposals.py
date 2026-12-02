"""Proposta do agente de estudo para o cronograma de um plano (v1.8.0).

Regras (decisão de 2026-12-02, no Brain):

- O agente de estudo (o Platão) nunca grava o cronograma direto: ele monta uma **proposta**, que
  fica guardada na MÊTIS (`~/.harness/estudo/propostas/<Plano>.json`) até o Pedro revisar na aba
  Planos. A proposta nasce de dois jeitos: o botão "Gerar com o Platão" (pedido pontual à CLI do
  agente, sem terminal) ou a conversa de planejar, em que o agente chama a ferramenta estudo_proposta.
- O que o agente recebe: nome, tema, período, objetivo, nível atual e horas por semana do plano, o
  cronograma de hoje (com as semanas que o Pedro escreveu à mão marcadas) e o pedido livre do Pedro.
- Na revisão tudo é editável: cada semana proposta pode ser marcada (entra), desmarcada (o plano
  fica como está naquelas datas) e editada antes de aplicar. Semanas de hoje que a proposta não
  cobre ficam, a não ser que o Pedro marque para tirar. Só "Aplicar" grava na nota; "Descartar" apaga
  a proposta sem tocar no plano. Depois de aplicar, o plano continua editável como antes.
- Edições à mão: a MÊTIS guarda o que veio do agente e foi aplicado sem mudança. Toda semana com
  foco ou entrega que não bate com isso conta como do Pedro (inclusive as dos planos de antes).
  Ao reorganizar, o agente é instruído a preservar essas semanas; na revisão, a semana proposta que
  troca uma semana do Pedro (ou uma que mudou depois de a proposta ser feita) vem desmarcada e com
  aviso, com o texto de hoje ao lado. Nada do Pedro some sem ele marcar.
- Aplicar guarda a versão anterior da nota em `~/.harness/estudo/versoes/` (como toda troca de
  cronograma) e escreve no 📝 Log que o cronograma veio da proposta do agente, revisada pelo Pedro.
"""

from __future__ import annotations

import json
import threading
import time
from datetime import date, timedelta
from pathlib import Path
from typing import Callable

from .study_map import fold
from .study_plans import PlanError, StudyPlans, clean_text, clean_weeks
from .vault import write_atomic

SUMMARY_MAX = 2000
REQUEST_MAX = 2000
WHO = "aba de Estudos da MÊTIS"

# O pedido pontual ao agente: (prompt) -> objeto JSON da resposta.
Ask = Callable[[str], dict]


class ProposalError(PlanError):
    pass


def _key(week: dict) -> tuple[str, str]:
    return (clean_text(week.get("foco")), clean_text(week.get("entrega")))


def _overlaps(a: dict, b: dict) -> bool:
    return a["inicio"] <= b["fim"] and b["inicio"] <= a["fim"]


def _plain_week(week: dict) -> dict:
    return {k: week.get(k, "") for k in ("inicio", "fim", "foco", "entrega")}


def _moved(day: str, days: int) -> str:
    try:
        return (date.fromisoformat(day) + timedelta(days=days)).isoformat()
    except (TypeError, ValueError):
        return day


def _moved_week(week: dict, days: int) -> dict:
    return {**week, **{k: _moved(week[k], days) for k in ("inicio", "fim") if k in week}}


def build_prompt(plan: dict, weeks: list[dict], manual: set[str], pedido: str, agent_name: str, persona: str, today: date) -> str:
    """O pedido ao agente: o papel dele, os dados do plano, o cronograma de hoje e o formato da resposta."""
    facts = [
        f"- Nome: {plan['nome']}",
        f"- Tema: {plan.get('tema') or 'a definir'}",
        f"- Período: {plan.get('inicio') or '?'} a {plan.get('fim') or '?'} (hoje é {today.isoformat()})",
        f"- Objetivo: {(plan.get('objetivo') or '').strip() or 'a definir'}",
        f"- Nível atual do Pedro no tema: {plan.get('nivel') or 'não informado'}",
        f"- Horas por semana: {plan.get('horas_semana') or 'não informado'}",
    ]
    filled = [w for w in weeks if w["foco"] or w["entrega"]]
    if filled:
        rows = []
        for w in weeks:
            mark = " ✍ (escrita pelo Pedro)" if w["inicio"] in manual and (w["foco"] or w["entrega"]) else ""
            rows.append(f"- {w['inicio']} a {w['fim']} · foco: {w['foco'] or '(vazio)'} · entrega: {w['entrega'] or '(vazia)'}{mark}")
        now = "Cronograma de hoje (reorganize ou complete):\n" + "\n".join(rows)
        keep = (
            "As semanas marcadas com ✍ foram escritas pelo Pedro: preserve o foco e a entrega delas, nas mesmas datas, "
            "a não ser que o pedido dele diga para mudar ou que seja indispensável para o plano fazer sentido; "
            "se mudar alguma, diga qual e por quê no resumo."
        )
    else:
        dates = ", ".join(f"{w['inicio']} a {w['fim']}" for w in weeks)
        now = f"O cronograma ainda está vazio. Semanas do período: {dates or 'nenhuma (use o período)'}."
        keep = ""
    request = pedido.strip() or "(nenhum: monte o melhor plano com o que está acima)"
    role = f"Seu papel:\n{persona.strip()}\n\n" if persona.strip() else ""
    return (
        f"{role}Você é {agent_name}, o agente de estudo do Pedro na MÊTIS. Monte uma proposta de cronograma para o plano de estudos abaixo. "
        "O Pedro revisa a proposta semana a semana antes de qualquer coisa entrar no plano.\n\n"
        "Plano:\n" + "\n".join(facts) + f"\n\n{now}\n\nPedido do Pedro para esta proposta: {request}\n\n"
        "Como montar:\n"
        "- Uma linha por semana, dentro do período, em ordem, sem datas cruzadas; use as datas das semanas de hoje quando existirem.\n"
        "- Divida o caminho em etapas (fundamentos, prática, projeto, revisão), na ordem em que um assunto depende do outro.\n"
        "- Em cada semana, um foco pequeno e concreto que caiba nas horas por semana, e uma entrega demonstrável.\n"
        "- Deixe uma semana de revisão ou folga a cada 4 a 6 semanas em planos longos.\n"
        + (f"- {keep}\n" if keep else "")
        + "\nResponda SÓ com um objeto JSON, sem texto antes ou depois, com estas chaves:\n"
        '- "resumo": em até 6 linhas, em português do Brasil, as etapas do plano e o porquê da ordem;\n'
        '- "semanas": lista de {"inicio": "AAAA-MM-DD", "fim": "AAAA-MM-DD", "foco": "...", "entrega": "..."}.'
    )


class Proposals:
    def __init__(self, folder: Path, plans: StudyPlans, publish: Callable[[dict], None] | None = None) -> None:
        self.folder = folder
        self.plans = plans
        self.publish = publish or (lambda _event: None)
        self._lock = threading.RLock()
        self.jobs: dict[str, dict] = {}  # fold(plano) -> {"estado": "gerando" | "erro", "erro", "desde"}

    # arquivo

    def _path(self, name: str) -> Path:
        return self.folder / f"{name}.json"

    def _load(self, name: str) -> dict:
        try:
            data = json.loads(self._path(name).read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return {}
        return data if isinstance(data, dict) else {}

    def _store(self, name: str, data: dict) -> None:
        self.folder.mkdir(parents=True, exist_ok=True)
        write_atomic(self._path(name), json.dumps(data, ensure_ascii=False, indent=2) + "\n")

    def _plan(self, name: str) -> dict:
        note = self.plans.find(name)
        if note is None:
            raise ProposalError(f"plano de estudos não encontrado: {name}")
        return self.plans.get(note.name)

    # quem escreveu cada semana

    def manual_weeks(self, name: str, weeks: list[dict] | None = None) -> set[str]:
        """O início das semanas com foco ou entrega que não vieram de uma proposta aplicada sem mudança."""
        if weeks is None:
            plan = self._plan(name)
            name, weeks = plan["nome"], plan["cronograma"]
        agent = self._load(name).get("do_agente") or {}
        out = set()
        for w in weeks:
            if not (w["foco"] or w["entrega"]):
                continue
            known = agent.get(w["inicio"])
            if not isinstance(known, dict) or known.get("fim") != w["fim"] or _key(known) != _key(w):
                out.add(w["inicio"])
        return out

    # a proposta

    def save(self, name: str, semanas: object, resumo: str = "", autor: str = "agente de estudo", pedido: str = "") -> dict:
        """Guarda a proposta (troca a anterior). Não toca no plano."""
        clean = clean_weeks(semanas)
        if not clean:
            raise ProposalError("a proposta precisa de ao menos uma semana")
        with self._lock:
            plan = self._plan(name)
            data = self._load(plan["nome"])
            data["proposta"] = {
                "autor": " ".join(str(autor or "agente de estudo").split())[:60] or "agente de estudo",
                "criada": time.time(),
                "pedido": str(pedido or "").strip()[:REQUEST_MAX],
                "resumo": str(resumo or "").strip()[:SUMMARY_MAX],
                "semanas": [_plain_week(w) for w in clean],
                # O cronograma de quando a proposta foi feita: mostra o que o Pedro mudou depois.
                "base": [_plain_week(w) for w in plan["cronograma"]],
            }
            self._store(plan["nome"], data)
            self.jobs.pop(fold(plan["nome"]), None)
        self.publish({"type": "estudo.mudou"})
        return self.review(plan["nome"])

    def status(self, name: str) -> dict:
        """O estado da proposta do plano: nenhuma, gerando, erro ou pronta (com a revisão)."""
        plan = self._plan(name)
        job = self.jobs.get(fold(plan["nome"]))
        if job is not None and job["estado"] == "gerando":
            return {"estado": "gerando", "desde": job["desde"], "erro": "", "proposta": None}
        if self._load(plan["nome"]).get("proposta"):
            return {"estado": "pronta", "desde": 0, "erro": "", "proposta": self.review(plan["nome"])}
        if job is not None:
            return {"estado": "erro", "desde": job["desde"], "erro": job.get("erro", ""), "proposta": None}
        return {"estado": "nenhuma", "desde": 0, "erro": "", "proposta": None}

    def has(self, name: str) -> str:
        """Para a lista de planos: "gerando", "pronta" ou ""."""
        job = self.jobs.get(fold(name))
        if job is not None and job["estado"] == "gerando":
            return "gerando"
        return "pronta" if self._load(name).get("proposta") else ""

    def review(self, name: str) -> dict:
        """A proposta lado a lado com o plano de hoje: o que cada semana troca e o que vem marcado."""
        plan = self._plan(name)
        data = self._load(plan["nome"])
        proposal = data.get("proposta")
        if not proposal:
            raise ProposalError(f"o plano «{plan['nome']}» não tem proposta para revisar")
        current = [_plain_week(w) for w in plan["cronograma"]]
        base = proposal.get("base") or []
        manual = self.manual_weeks(plan["nome"], current)
        rows = []
        covered: set[str] = set()
        for week in proposal["semanas"]:
            hits = [c for c in current if _overlaps(c, week)]
            covered.update(c["inicio"] for c in hits)
            same = len(hits) == 1 and hits[0]["inicio"] == week["inicio"] and hits[0]["fim"] == week["fim"] and _key(hits[0]) == _key(week)
            mine = [c["inicio"] for c in hits if c["inicio"] in manual]
            later = [c["inicio"] for c in hits if c not in base]
            # Nada muda, ou só preenche semana vazia: vem marcada. Troca semana do Pedro (ou mudada depois): desmarcada.
            rows.append({
                **week,
                "atual": hits,
                "igual": same,
                "do_pedro": bool(mine) and not same,
                "mudou_depois": bool(later) and not same,
                "marcada": same or not (mine or later),
            })  # fmt: skip
        rest = [{**c, "do_pedro": c["inicio"] in manual} for c in current if c["inicio"] not in covered]
        return {
            "plano": plan["nome"],
            "autor": proposal.get("autor", ""),
            "criada": proposal.get("criada", 0),
            "pedido": proposal.get("pedido", ""),
            "resumo": proposal.get("resumo", ""),
            "semanas": rows,
            "sobram": rest,
        }

    def shift(self, name: str, days: int) -> None:
        """O cronograma do plano andou `days` dias (o reiniciar com as datas recomeçando, v1.8.0):
        as semanas que vieram do agente, a proposta esperando revisão e a que ainda está sendo
        gerada andam junto, para continuarem batendo com as semanas do plano pela data de início."""
        if not days:
            return
        with self._lock:
            plan = self._plan(name)
            job = self.jobs.get(fold(plan["nome"]))
            if job is not None and job["estado"] == "gerando":
                job["dias"] = job.get("dias", 0) + days
            data = self._load(plan["nome"])
            if not data:
                return
            agent = data.get("do_agente") or {}
            data["do_agente"] = {_moved(k, days): _moved_week(v, days) for k, v in agent.items() if isinstance(v, dict)}
            proposal = data.get("proposta")
            if proposal:
                proposal["semanas"] = [_moved_week(w, days) for w in proposal.get("semanas") or []]
                proposal["base"] = [_moved_week(w, days) for w in proposal.get("base") or []]
            self._store(plan["nome"], data)
        self.publish({"type": "estudo.mudou"})

    def discard(self, name: str) -> dict:
        with self._lock:
            plan = self._plan(name)
            data = self._load(plan["nome"])
            had = bool(data.pop("proposta", None))
            self.jobs.pop(fold(plan["nome"]), None)
            if had:
                self._store(plan["nome"], data)
        self.publish({"type": "estudo.mudou"})
        return {"plano": plan["nome"], "descartada": had}

    def apply(self, name: str, semanas: object, tirar: object = None) -> dict:
        """Grava no plano as semanas que o Pedro marcou (com as edições dele). Cada uma troca o que o
        plano tiver nas mesmas datas; o resto do plano fica, menos as semanas em `tirar` (pelo início)."""
        chosen = clean_weeks(semanas if semanas is not None else [])
        drop = {str(d) for d in (tirar or []) if str(d).strip()} if isinstance(tirar, list | tuple) else set()
        with self._lock:
            plan = self._plan(name)
            data = self._load(plan["nome"])
            proposal = data.get("proposta")
            if not proposal:
                raise ProposalError(f"o plano «{plan['nome']}» não tem proposta para aplicar")
            current = [_plain_week(w) for w in plan["cronograma"]]
            keep = [c for c in current if c["inicio"] not in drop and not any(_overlaps(c, w) for w in chosen)]
            final = [*(_plain_week(w) for w in chosen), *keep]
            if not final:
                raise ProposalError("nada a gravar: marque ao menos uma semana da proposta ou mantenha alguma do plano")
            author = proposal.get("autor") or "agente de estudo"
            proposed = {w["inicio"]: w for w in proposal["semanas"]}
            edited = sum(1 for w in chosen if not (w["inicio"] in proposed and proposed[w["inicio"]]["fim"] == w["fim"] and _key(proposed[w["inicio"]]) == _key(w)))
            extra = f", {edited} editada(s) pelo Pedro" if edited else ""
            log = f"- Cronograma atualizado com a proposta de {author}, revisada pelo Pedro na {WHO} ({len(chosen)} semana(s) da proposta{extra})."
            result = self.plans.write_schedule(plan["nome"], final, log=log)
            # O que veio do agente sem mudança passa a ser dele; o que o Pedro editou fica como dele.
            # Semana que a proposta repetiu igual ao plano continua de quem era.
            agent = {k: v for k, v in (data.get("do_agente") or {}).items() if isinstance(v, dict)}
            was = {c["inicio"]: c for c in current}
            for w in chosen:
                old = was.get(w["inicio"])
                if old is not None and old["fim"] == w["fim"] and _key(old) == _key(w):
                    continue
                origin = proposed.get(w["inicio"])
                if origin is not None and origin["fim"] == w["fim"] and _key(origin) == _key(w):
                    agent[w["inicio"]] = {"fim": w["fim"], "foco": clean_text(w["foco"]), "entrega": clean_text(w["entrega"])}
                else:
                    agent.pop(w["inicio"], None)
            live = {w["inicio"] for w in result["cronograma"]}
            data["do_agente"] = {k: v for k, v in agent.items() if k in live}
            data.pop("proposta", None)
            self._store(plan["nome"], data)
        self.publish({"type": "estudo.mudou"})
        return result

    # gerar pelo agente, sem terminal

    def generate(self, name: str, pedido: str, agent_name: str, persona: str, ask: Ask, today: date, wait: bool = False) -> dict:
        """Pede a proposta ao agente numa thread (leva de 30 s a alguns minutos). O resultado vira a
        proposta do plano (estudo.mudou avisa a tela); a falha fica no estado, para a tela mostrar."""
        plan = self._plan(name)
        key = fold(plan["nome"])
        with self._lock:
            job = self.jobs.get(key)
            if job is not None and job["estado"] == "gerando":
                raise ProposalError(f"{agent_name} já está montando a proposta de «{plan['nome']}»")
            self.jobs[key] = {"estado": "gerando", "desde": time.time(), "erro": ""}
        pedido = str(pedido or "").strip()[:REQUEST_MAX]
        weeks = [_plain_week(w) for w in plan["cronograma"]]
        prompt = build_prompt(plan, weeks, self.manual_weeks(plan["nome"], weeks), pedido, agent_name, persona, today)

        def work() -> None:
            try:
                answer = ask(prompt)
                semanas = answer.get("semanas") if isinstance(answer, dict) else None
                if not isinstance(semanas, list) or not semanas:
                    raise ProposalError(f"{agent_name} não devolveu as semanas da proposta")
                with self._lock:
                    # O plano reiniciado enquanto o agente pensava: as datas da resposta andam junto.
                    moved = (self.jobs.get(key) or {}).get("dias", 0)
                    if moved:
                        semanas = [_moved_week(w, moved) for w in clean_weeks(semanas)]
                    self.save(plan["nome"], semanas, str(answer.get("resumo") or ""), autor=agent_name, pedido=pedido)
            except Exception as exc:  # qualquer falha vira o estado de erro, para a tela mostrar
                with self._lock:
                    self.jobs[key] = {"estado": "erro", "desde": time.time(), "erro": str(exc)[:500] or exc.__class__.__name__}
                self.publish({"type": "estudo.mudou"})

        self.publish({"type": "estudo.mudou"})
        if wait:
            work()
        else:
            threading.Thread(target=work, name=f"proposta-{key}", daemon=True).start()
        return self.status(plan["nome"])
