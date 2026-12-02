"""v1.8.0: o agente de estudo (o Platão) propõe o cronograma e o Pedro revisa, edita, aplica ou
descarta. Cenários: plano novo, plano existente (escrito à mão), edição depois da sugestão e o plano
sem o Platão, que continua como antes."""

from __future__ import annotations

import pytest

from harness_core.mcp_hub import Context
from harness_core.study_plans import PlanError
from harness_core.study_proposals import ProposalError, build_prompt
from harness_core.vault import split_frontmatter

from .test_v140_planos import AUTH, LEGACY, TODAY, core, note_text, plans, vault  # noqa: F401 (fixtures)

LEGACY_WEEKS = [("2026-10-05", "2026-10-10"), ("2026-10-12", "2026-10-17"), ("2026-10-19", "2026-10-24")]


def week(inicio: str, fim: str, foco: str, entrega: str = "") -> dict:
    return {"inicio": inicio, "fim": fim, "foco": foco, "entrega": entrega}


@pytest.fixture
def platao(core):
    """O Platão conectado ao Estudo, respondendo na hora com o que o teste mandar."""
    client, app = core
    client.post("/agents", json={"name": "Platão", "cli": "claude", "prompt": "Você é o Platão, tutor socrático."}, headers=AUTH)
    agent_id = client.get("/agents", headers=AUTH).json()[0]["id"]
    assert client.put("/estudo/agente", json={"id": agent_id}, headers=AUTH).status_code == 200
    calls: list[tuple[str, str]] = []
    answer: dict = {}

    def ask(agent, prompt):
        calls.append((agent.name, prompt))
        if isinstance(answer.get("erro"), Exception):
            raise answer["erro"]
        return answer["json"]

    app.state.study_proposal_ask = ask
    app.state.study_proposal_wait = True  # a thread roda na hora, para o teste ler o resultado
    return client, app, calls, answer


# --- plano novo --------------------------------------------------------------------------------


def test_new_plan_keeps_level_and_hours_and_old_plans_still_open(plans, vault):
    created = plans.create("Inglês", "oral", "2026-11-16", "2026-11-28", "Falar em entrevista", nivel="intermediário, travo na fala", horas_semana="4,5")
    assert created["nivel"] == "intermediário, travo na fala" and created["horas_semana"] == "4.5"
    meta = split_frontmatter(note_text(vault, "Inglês"))[0]
    assert meta["nivel"] == "intermediário, travo na fala" and meta["horas_semana"] == "4.5"
    edited = plans.update("Inglês", nivel="avançado", horas_semana="")
    assert edited["nivel"] == "avançado" and edited["horas_semana"] == ""
    assert "(nível, horas por semana)" in note_text(vault, "Inglês")
    with pytest.raises(PlanError, match="horas por semana"):
        plans.update("Inglês", horas_semana="muitas")
    with pytest.raises(PlanError, match="de 0,5 a 80"):
        plans.create("Outro plano", inicio="2026-11-16", fim="2026-11-28", horas_semana="200")
    # O plano de antes, sem as chaves, abre igual.
    legacy = plans.get(LEGACY)
    assert legacy["nivel"] == "" and legacy["horas_semana"] == "" and len(legacy["cronograma"]) == 3


def test_new_plan_proposal_is_generated_reviewed_and_applied(platao, vault):
    client, app, calls, answer = platao
    body = {"nome": "Inglês", "tema": "oral", "inicio": "2026-11-16", "fim": "2026-11-28", "objetivo": "Falar", "nivel": "básico", "horas_semana": "3"}
    assert client.post("/estudo/planos", json=body, headers=AUTH).status_code == 201
    before = note_text(vault, "Inglês")
    assert client.get("/estudo/planos/Inglês/proposta", headers=AUTH).json()["estado"] == "nenhuma"
    answer["json"] = {
        "resumo": "Etapa 1: base. Etapa 2: simulação.",
        "semanas": [week("2026-11-16", "2026-11-22", "Apresentação pessoal", "Vídeo de 1 min"), week("2026-11-23", "2026-11-28", "Entrevista", "Simulação gravada")],
    }
    started = client.post("/estudo/planos/Inglês/proposta", json={"pedido": "foco em entrevista de emprego"}, headers=AUTH)
    assert started.status_code == 202
    status = client.get("/estudo/planos/Inglês/proposta", headers=AUTH).json()
    assert status["estado"] == "pronta"
    review = status["proposta"]
    assert review["autor"] == "Platão" and review["resumo"].startswith("Etapa 1") and review["pedido"] == "foco em entrevista de emprego"
    # Semanas vazias no plano: a proposta só preenche, então tudo vem marcado e nada é do Pedro.
    assert [r["marcada"] for r in review["semanas"]] == [True, True] and not any(r["do_pedro"] for r in review["semanas"])
    # O que o Platão recebeu: o papel dele, os dados do plano e o pedido.
    name, prompt = calls[0]
    assert name == "Platão" and "Você é o Platão, tutor socrático." in prompt
    for fact in ("Tema: oral", "2026-11-16 a 2026-11-28", "Objetivo: Falar", "Nível atual do Pedro no tema: básico", "Horas por semana: 3", "foco em entrevista de emprego"):
        assert fact in prompt
    # Proposta pronta não muda o plano, e a lista de planos mostra que há uma.
    assert note_text(vault, "Inglês") == before
    listed = {p["nome"]: p for p in client.get("/estudo/planos", headers=AUTH).json()["planos"]}
    assert listed["Inglês"]["proposta"] == "pronta" and listed[LEGACY]["proposta"] == ""
    # O Pedro edita a entrega da semana 2 antes de aplicar.
    chosen = [week("2026-11-16", "2026-11-22", "Apresentação pessoal", "Vídeo de 1 min"), week("2026-11-23", "2026-11-28", "Entrevista", "Simulação com o Ian")]
    applied = client.post("/estudo/planos/Inglês/proposta/aplicar", json={"semanas": chosen}, headers=AUTH)
    assert applied.status_code == 200, applied.text
    assert [w["entrega"] for w in applied.json()["cronograma"]] == ["Vídeo de 1 min", "Simulação com o Ian"]
    text = note_text(vault, "Inglês")
    assert "| 2 | 2026-11-23 a 2026-11-28 | Entrevista | Simulação com o Ian |" in text
    assert "- Cronograma atualizado com a proposta de Platão, revisada pelo Pedro na aba de Estudos da MÊTIS (2 semana(s) da proposta, 1 editada(s) pelo Pedro)." in text
    assert client.get("/estudo/planos/Inglês/proposta", headers=AUTH).json()["estado"] == "nenhuma"
    # A semana que o Pedro editou conta como dele; a que veio igual, como do Platão.
    assert app.state.study_proposals.manual_weeks("Inglês") == {"2026-11-23"}
    # Depois de aplicar, o plano continua editável à mão como antes.
    again = client.put("/estudo/planos/Inglês/cronograma", json={"semanas": [week("2026-11-16", "2026-11-22", "Pitch", "")]}, headers=AUTH)
    assert again.status_code == 200 and [w["foco"] for w in again.json()["cronograma"]] == ["Pitch"]


def test_discard_leaves_the_plan_alone_and_apply_is_only_from_the_window(platao, vault):
    client, app, _calls, answer = platao
    client.post("/estudo/planos", json={"nome": "Inglês", "inicio": "2026-11-16", "fim": "2026-11-28"}, headers=AUTH)
    before = note_text(vault, "Inglês")
    answer["json"] = {"resumo": "", "semanas": [week("2026-11-16", "2026-11-22", "Pronúncia")]}
    client.post("/estudo/planos/Inglês/proposta", json={}, headers=AUTH)
    refused = client.post("/estudo/planos/Inglês/proposta/aplicar", json={"semanas": answer["json"]["semanas"]}, headers={**AUTH, "X-Harness-Session": "s1"})
    assert refused.status_code == 403
    gone = client.delete("/estudo/planos/Inglês/proposta", headers=AUTH).json()
    assert gone == {"plano": "Inglês", "descartada": True}
    assert note_text(vault, "Inglês") == before
    assert client.post("/estudo/planos/Inglês/proposta/aplicar", json={"semanas": []}, headers=AUTH).status_code == 400


def test_generation_errors_and_missing_agent(platao, core):
    client, app, _calls, answer = platao
    answer["erro"] = RuntimeError("o Claude demorou demais para responder (600 s)")
    client.post(f"/estudo/planos/{LEGACY}/proposta", json={}, headers=AUTH)
    status = client.get(f"/estudo/planos/{LEGACY}/proposta", headers=AUTH).json()
    assert status["estado"] == "erro" and "demorou demais" in status["erro"]
    answer["erro"] = None
    answer["json"] = {"resumo": "sem semanas"}
    client.post(f"/estudo/planos/{LEGACY}/proposta", json={}, headers=AUTH)
    assert "não devolveu as semanas" in client.get(f"/estudo/planos/{LEGACY}/proposta", headers=AUTH).json()["erro"]
    answer["json"] = {"semanas": [week("2026-10-05", "2026-10-01", "ao contrário")]}
    client.post(f"/estudo/planos/{LEGACY}/proposta", json={}, headers=AUTH)
    assert "termina antes de começar" in client.get(f"/estudo/planos/{LEGACY}/proposta", headers=AUTH).json()["erro"]
    assert client.post("/estudo/planos/Nada/proposta", json={}, headers=AUTH).status_code == 404
    # Gerando, um segundo pedido espera.
    app.state.study_proposals.jobs["ai teste"] = {"estado": "gerando", "desde": 1.0, "erro": ""}
    assert client.get(f"/estudo/planos/{LEGACY}/proposta", headers=AUTH).json()["estado"] == "gerando"
    assert client.post(f"/estudo/planos/{LEGACY}/proposta", json={}, headers=AUTH).status_code == 400
    app.state.study_proposals.jobs.clear()
    client.put("/estudo/agente", json={"id": ""}, headers=AUTH)
    missing = client.post(f"/estudo/planos/{LEGACY}/proposta", json={}, headers=AUTH)
    assert missing.status_code == 400 and "nenhum agente de estudo" in missing.json()["detail"]


# --- plano existente, escrito à mão ------------------------------------------------------------


def test_reorganizing_a_hand_written_plan_keeps_pedros_weeks_unless_he_marks_them(platao, vault):
    client, app, calls, answer = platao
    proposals = app.state.study_proposals
    # O plano de antes foi escrito à mão: as três semanas contam como do Pedro.
    assert proposals.manual_weeks(LEGACY) == {d[0] for d in LEGACY_WEEKS}
    answer["json"] = {
        "resumo": "Testes antes da API.",
        "semanas": [
            week(*LEGACY_WEEKS[0], "Ativação + esqueleto", "Repositório"),  # igual ao de hoje
            week(*LEGACY_WEEKS[1], "Testes e CI", "pytest"),  # troca a semana 2 do Pedro
            week(*LEGACY_WEEKS[2], "FastAPI e REST", "CRUD de leads"),  # troca a semana 3 do Pedro
            week("2026-10-26", "2026-10-31", "Deploy", "API no ar"),  # semana nova
        ],
    }
    client.post(f"/estudo/planos/{LEGACY}/proposta", json={"pedido": "reorganize: testes antes"}, headers=AUTH)
    _name, prompt = calls[-1]
    assert "Cronograma de hoje (reorganize ou complete)" in prompt and prompt.count("✍ (escrita pelo Pedro)") == 3
    assert "preserve o foco e a entrega delas" in prompt
    review = client.get(f"/estudo/planos/{LEGACY}/proposta", headers=AUTH).json()["proposta"]
    rows = review["semanas"]
    assert [r["igual"] for r in rows] == [True, False, False, False]
    assert [r["do_pedro"] for r in rows] == [False, True, True, False]
    # Troca semana do Pedro: vem desmarcada, com o texto de hoje ao lado.
    assert [r["marcada"] for r in rows] == [True, False, False, True]
    assert rows[1]["atual"][0]["foco"] == "FastAPI e REST" and review["sobram"] == []
    # O Pedro aplica só o que veio marcado: a semana 2 e a 3 dele ficam, a nova entra.
    plan = proposals.apply(LEGACY, [rows[0], rows[3]])
    assert [w["foco"] for w in plan["cronograma"]] == ["Ativação + esqueleto", "FastAPI e REST", "Testes e CI", "Deploy"]
    # A semana 1, que a proposta repetiu igual, continua do Pedro; a nova é do Platão.
    assert proposals.manual_weeks(LEGACY) == {d[0] for d in LEGACY_WEEKS}
    text = note_text(vault, LEGACY)
    # A tabela antiga continua com a coluna Origem, o negrito e o [[link]] onde nada mudou.
    assert "| **1** | 10-05 a 10-10 | Ativação + esqueleto | Repositório | Fusão |" in text
    assert "| 2 | 10-12 a 10-17 | [[FastAPI]] e REST | CRUD de leads | Semana 3 |" in text
    assert "| 4 | 10-26 a 10-31 | Deploy | API no ar |" in text


def test_shifted_weeks_replace_what_they_cover_and_leftovers_can_be_dropped(platao, vault):
    client, app, _calls, _answer = platao
    proposals = app.state.study_proposals
    tool = {t.name: t for t in app.state.hub.tools_for(Context(session="s1", who="Platão", cwd=None, allowed=None, plano=LEGACY))}
    assert "✍ escrita pelo Pedro" in tool["estudo_plano"].run({}, Context(session="s1", who="Platão", cwd=None, allowed=None, plano=LEGACY))
    # Semanas com outras datas: a primeira cobre duas do plano de hoje, a segunda uma.
    shifted = [week("2026-10-07", "2026-10-13", "Base", "Notas"), week("2026-10-14", "2026-10-18", "API", "CRUD")]
    said = tool["estudo_proposta"].run({"semanas": shifted, "resumo": "datas novas"}, Context(session="s1", who="Platão", cwd=None, allowed=None, plano=LEGACY))
    assert "vêm desmarcadas" in said
    review = proposals.review(LEGACY)
    assert [len(r["atual"]) for r in review["semanas"]] == [2, 1] and review["sobram"] == [{**dict(zip(("inicio", "fim"), LEGACY_WEEKS[2])), "foco": "Testes e CI", "entrega": "pytest", "do_pedro": True}]
    # Marcar a primeira troca as duas semanas que ela cobre; a semana 3 sai porque o Pedro pediu.
    plan = proposals.apply(LEGACY, [shifted[0]], tirar=[LEGACY_WEEKS[2][0]])
    assert [(w["inicio"], w["foco"]) for w in plan["cronograma"]] == [("2026-10-07", "Base")]
    with pytest.raises(ProposalError, match="não tem proposta"):
        proposals.review(LEGACY)


# --- edição depois da sugestão -----------------------------------------------------------------


def test_weeks_edited_after_the_proposal_come_unmarked(platao, vault):
    client, app, _calls, answer = platao
    proposals = app.state.study_proposals
    client.post("/estudo/planos", json={"nome": "Inglês", "inicio": "2026-11-16", "fim": "2026-11-28"}, headers=AUTH)
    answer["json"] = {"semanas": [week("2026-11-16", "2026-11-22", "Pronúncia", "Áudio"), week("2026-11-23", "2026-11-28", "Vocabulário", "Lista")]}
    client.post("/estudo/planos/Inglês/proposta", json={}, headers=AUTH)
    # Com a proposta pendente, o Pedro escreve a semana 2 à mão.
    mine = [week("2026-11-16", "2026-11-22", "", ""), week("2026-11-23", "2026-11-28", "Phrasal verbs", "Quiz")]
    client.put("/estudo/planos/Inglês/cronograma", json={"semanas": mine}, headers=AUTH)
    rows = proposals.review("Inglês")["semanas"]
    assert [r["mudou_depois"] for r in rows] == [False, True] and [r["marcada"] for r in rows] == [True, False]
    proposals.apply("Inglês", [rows[0]])
    plan = client.get("/estudo/planos/Inglês", headers=AUTH).json()
    assert [w["foco"] for w in plan["cronograma"]] == ["Pronúncia", "Phrasal verbs"]
    assert proposals.manual_weeks("Inglês") == {"2026-11-23"}
    # Uma reorganização depois: a semana do Platão pode ser trocada (vem marcada), a do Pedro não.
    answer["json"] = {"semanas": [week("2026-11-16", "2026-11-22", "Sotaque", "Áudio"), week("2026-11-23", "2026-11-28", "Gírias", "Lista")]}
    client.post("/estudo/planos/Inglês/proposta", json={"pedido": "mais conversa"}, headers=AUTH)
    rows = proposals.review("Inglês")["semanas"]
    assert [r["do_pedro"] for r in rows] == [False, True] and [r["marcada"] for r in rows] == [True, False]
    # E o Pedro ainda pode marcar a dele, se quiser: tudo é editável.
    proposals.apply("Inglês", [rows[0], {**rows[1], "foco": "Gírias e expressões"}])
    plan = client.get("/estudo/planos/Inglês", headers=AUTH).json()
    assert [w["foco"] for w in plan["cronograma"]] == ["Sotaque", "Gírias e expressões"]


# --- plano reiniciado (as duas funções da 1.8.0 juntas) -------------------------------------


def _moved(day: str, days: int) -> str:
    from datetime import date, timedelta

    return (date.fromisoformat(day) + timedelta(days=days)).isoformat()


def test_reset_with_restarted_dates_moves_the_agent_weeks_and_the_pending_proposal(platao, vault):
    """O reiniciar anda o cronograma até a semana 1 ser a de hoje: o que veio do Platão continua
    dele e a proposta esperando revisão continua batendo com as semanas do plano."""
    client, app, _calls, answer = platao
    proposals = app.state.study_proposals
    # O Platão troca a semana 1 do plano de antes e o Pedro aplica como veio.
    first = week(*LEGACY_WEEKS[0], "Foco do Platão", "Entrega do Platão")
    answer["json"] = {"semanas": [first]}
    client.post(f"/estudo/planos/{LEGACY}/proposta", json={}, headers=AUTH)
    assert client.post(f"/estudo/planos/{LEGACY}/proposta/aplicar", json={"semanas": [first]}, headers=AUTH).status_code == 200
    mine_before = proposals.manual_weeks(LEGACY)
    assert LEGACY_WEEKS[0][0] not in mine_before and LEGACY_WEEKS[2][0] in mine_before
    # Uma proposta nova fica esperando: troca a semana 3, que é do Pedro.
    answer["json"] = {"semanas": [week(*LEGACY_WEEKS[2], "Revisão geral", "Prova")]}
    client.post(f"/estudo/planos/{LEGACY}/proposta", json={}, headers=AUTH)
    before = proposals.review(LEGACY)["semanas"]
    assert [(r["do_pedro"], r["mudou_depois"], r["marcada"]) for r in before] == [(True, False, False)]
    r = client.post(f"/estudo/planos/{LEGACY}/reiniciar", json={"recomecar": True}, headers=AUTH)
    assert r.status_code == 200, r.text
    days = r.json()["dias"]
    assert days == 7
    plan = client.get(f"/estudo/planos/{LEGACY}", headers=AUTH).json()
    assert plan["cronograma"][0]["inicio"] == _moved(LEGACY_WEEKS[0][0], days)
    # As semanas do Platão andaram junto: continuam dele, e as do Pedro continuam do Pedro.
    assert proposals.manual_weeks(LEGACY) == {_moved(d, days) for d in mine_before}
    # A proposta pendente andou junto: mesma revisão, nas datas novas.
    after = proposals.review(LEGACY)["semanas"]
    assert [(w["inicio"], w["fim"]) for w in after] == [(_moved(LEGACY_WEEKS[2][0], days), _moved(LEGACY_WEEKS[2][1], days))]
    assert [(r["do_pedro"], r["mudou_depois"], r["marcada"]) for r in after] == [(True, False, False)]
    # Reiniciar sem recomeçar as datas não mexe na proposta.
    r = client.post(f"/estudo/planos/{LEGACY}/reiniciar", json={"recomecar": False}, headers=AUTH)
    assert r.json()["dias"] == 0
    assert [(w["inicio"], w["fim"]) for w in proposals.review(LEGACY)["semanas"]] == [(w["inicio"], w["fim"]) for w in after]


def test_proposal_generated_while_the_plan_is_reset_comes_in_the_new_dates(platao, vault):
    client, app, _calls, answer = platao
    proposals = app.state.study_proposals

    def ask(_agent, _prompt):
        # O Pedro reinicia o plano (as datas andam 7 dias) enquanto o Platão pensa.
        proposals.shift(LEGACY, 7)
        return {"semanas": [week(*LEGACY_WEEKS[1], "Foco novo", "Entrega nova")]}

    app.state.study_proposal_ask = ask
    assert client.post(f"/estudo/planos/{LEGACY}/proposta", json={}, headers=AUTH).status_code == 202
    rows = proposals.review(LEGACY)["semanas"]
    assert [(w["inicio"], w["fim"]) for w in rows] == [(_moved(LEGACY_WEEKS[1][0], 7), _moved(LEGACY_WEEKS[1][1], 7))]
    assert proposals.jobs == {}


def test_prompt_for_an_empty_plan_lists_the_weeks():
    plan = {"nome": "X", "tema": "", "inicio": "2026-11-16", "fim": "2026-11-28", "objetivo": "", "nivel": "", "horas_semana": ""}
    weeks = [week("2026-11-16", "2026-11-22", ""), week("2026-11-23", "2026-11-28", "")]
    prompt = build_prompt(plan, weeks, set(), "", "Platão", "", TODAY)
    assert "O cronograma ainda está vazio. Semanas do período: 2026-11-16 a 2026-11-22, 2026-11-23 a 2026-11-28." in prompt
    assert "Nível atual do Pedro no tema: não informado" in prompt and "(nenhum: monte o melhor plano" in prompt
    assert not prompt.startswith("Seu papel") and '"semanas"' in prompt
