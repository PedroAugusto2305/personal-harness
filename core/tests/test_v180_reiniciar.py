"""v1.8.0: reiniciar um plano de estudos (volta ao início, sem progresso, com o histórico guardado)."""

from __future__ import annotations

from datetime import datetime, timedelta

from harness_core.mcp_hub import Context
from harness_core.study import StudyLog
from harness_core.study_map import parse_plan
from harness_core.study_plans import shift_weeks, zero_concept
from harness_core.vault import split_frontmatter

from .test_v140_planos import AUTH, LEGACY, TODAY, core, fake_argv, note_text, plans, vault  # noqa: F401 (fixtures)

STUDIED = """---
tipo: conceito
projeto: "[[AI Teste]]"
dominio: 3
proxima_revisao: 2026-10-20
intervalo_dias: 6
acertos: 4
erros: 1
sequencia: 2
confianca_media: 3.8
calibracao: 0.21
semana: 2
criado: 2026-10-06
atualizado: 2026-10-13
tags: [conceito, estudo]
---

# 🧠 FastAPI

Framework web em Python, com as minhas palavras.

## Relacionados

- [[RAG]]

## Histórico

- 2026-10-07 · acertou · confiança 3
- 2026-10-13 · errou · confiança 4 · confundiu Depends

## Perguntas

> [!pergunta] Pergunta de previsão · Platão
> O que o Depends faz?
> - [x] Injeta dependência
> - [ ] Não sei
> Resposta: A · confiança 80%

> [!pergunta] Pergunta de previsão · Platão
> E o BackgroundTasks?
> - [ ] Roda depois da resposta
> - [ ] Não sei
"""


def concept_path(vault, name: str, plan: str = LEGACY):
    return vault.root / "01-PROJETOS" / plan / "conceitos" / f"{name}.md"


def seed(vault) -> None:
    concept_path(vault, "FastAPI").write_text(STUDIED, encoding="utf-8")


# --- as peças --------------------------------------------------------------------------------


def test_zero_concept_keeps_the_summary_and_takes_the_progress():
    text, answers, questions = zero_concept(STUDIED, TODAY)
    meta, body = split_frontmatter(text)
    assert {k: meta[k] for k in ("dominio", "acertos", "erros", "sequencia", "intervalo_dias", "proxima_revisao", "confianca_media", "calibracao")} == {
        "dominio": "0", "acertos": "0", "erros": "0", "sequencia": "0", "intervalo_dias": "0", "proxima_revisao": "", "confianca_media": "0", "calibracao": "0",
    }  # fmt: skip
    assert meta["semana"] == "2" and meta["criado"] == "2026-10-06" and meta["atualizado"] == TODAY.isoformat()
    assert "Framework web em Python, com as minhas palavras." in body and "- [[RAG]]" in body
    assert "## Histórico\n\n-\n" in body and "confundiu" not in body
    assert "## Perguntas" not in body and "[!pergunta]" not in body
    assert answers == ["- 2026-10-07 · acertou · confiança 3", "- 2026-10-13 · errou · confiança 4 · confundiu Depends"]
    assert len(questions) == 2 and questions[0].startswith("> [!pergunta]") and "Resposta: A" in questions[0]
    # Zerar de novo não muda nada.
    again, none, nothing = zero_concept(text, TODAY)
    assert again == text and none == [] and nothing == []


def test_shift_weeks_moves_whole_weeks_until_week_one_is_today():
    weeks = [{"numero": 1, "inicio": "2026-10-05", "fim": "2026-10-10"}, {"numero": 2, "inicio": "2026-10-12", "fim": "2026-10-17"}]
    days, moved = shift_weeks(weeks, TODAY)  # quarta, 2026-10-14
    assert days == 7 and [(w["inicio"], w["fim"]) for w in moved] == [("2026-10-12", "2026-10-17"), ("2026-10-19", "2026-10-24")]
    # Ainda na semana 1 (ou antes de começar): não anda.
    assert shift_weeks(weeks, TODAY.replace(day=9))[0] == 0
    assert shift_weeks(weeks, TODAY.replace(day=1))[0] == 0
    assert shift_weeks([], TODAY) == (0, [])


# --- o reinício ------------------------------------------------------------------------------


def test_reset_zeroes_the_concepts_keeps_the_plan_and_writes_the_history(plans, vault):
    seed(vault)
    before = plans.get(LEGACY)
    assert before["semana_atual"]["numero"] == 2 and before["estudados"] == 2  # RAG tem domínio 1, FastAPI tem respostas
    result = plans.reset(LEGACY, minutos=75)
    assert result["conceitos"] == 2 and result["estudados"] == 2 and result["respostas"] == 2 and result["perguntas"] == 2
    assert result["historico"] == f"01-PROJETOS/{LEGACY}/historico/{LEGACY} reiniciado em {TODAY.isoformat()}.md"
    # O plano: sem progresso, semana 1 hoje, com nome, tema, objetivo, foco e entrega iguais.
    plan = result["plano"]
    assert plan["estudados"] == 0 and plan["vencidos"] == 0 and plan["conceitos"] == 2 and plan["reiniciado"] == TODAY.isoformat()
    assert plan["semana_atual"]["numero"] == 1 and plan["semana_atual"]["foco"] == "Ativação + esqueleto"
    assert [(w["numero"], w["inicio"], w["foco"], w["entrega"]) for w in plan["cronograma"]] == [
        (1, "2026-10-12", "Ativação + esqueleto", "Repositório"),
        (2, "2026-10-19", "FastAPI e REST", "CRUD de leads"),
        (3, "2026-10-26", "Testes e CI", "pytest"),
    ]  # fmt: skip
    assert result["datas"] == {"de": ["2026-09-21", "2027-01-04"], "para": ["2026-09-28", "2027-01-11"]}
    assert plan["estado"] == "ativo" and plan["em_foco"] and "projeto público" in plan["objetivo"]
    text = note_text(vault, LEGACY)
    meta, body = split_frontmatter(text)
    assert meta["reiniciado"] == TODAY.isoformat() and meta["inicio"] == "2026-09-28" and meta["prazo"] == "2027-01-11"
    # Só as datas andam: o negrito, os links e a coluna Origem de cada linha ficam.
    assert "| **1** | 10-12 a 10-17 | Ativação + esqueleto | Repositório | Fusão |" in body
    assert "| 2 | 10-19 a 10-24 | [[FastAPI]] e REST | CRUD de leads | Semana 3 |" in body
    assert f"- Plano de estudos reiniciado do zero pela aba de Estudos da MÊTIS (2 conceitos sem progresso, semana 1 do cronograma recomeçando em 2026-10-12); o progresso de antes está em [[{LEGACY} reiniciado em {TODAY.isoformat()}]]." in body
    # Os conceitos continuam, sem progresso.
    concept = split_frontmatter(concept_path(vault, "FastAPI").read_text(encoding="utf-8"))[0]
    assert concept["dominio"] == "0" and concept["acertos"] == "0" and concept["proxima_revisao"] == ""
    assert split_frontmatter(concept_path(vault, "RAG").read_text(encoding="utf-8"))[0]["dominio"] == "0"
    # O histórico guarda o que havia.
    history = (vault.root / result["historico"]).read_text(encoding="utf-8")
    assert "| [[FastAPI]] | 3 | 4 | 1 | 3.8 | 0.21 | 2026-10-20 |" in history
    assert "- 2026-10-13 · errou · confiança 4 · confundiu Depends" in history and "O que o Depends faz?" in history
    assert "Pomodoro no plano até o reinício: 75 min" in history
    assert "| 2 | 10-12 a 10-17 | [[FastAPI]] e REST |" in history  # o cronograma de antes, cru
    # A nota de antes também foi para as versões.
    assert len(list((plans.versions / LEGACY).glob("*.md"))) == 1
    # Reiniciar de novo no mesmo dia: outro histórico, com o título único no vault.
    again = plans.reset(LEGACY, recomecar=False)
    assert again["historico_titulo"] == f"{LEGACY} reiniciado em {TODAY.isoformat()} (2)" and again["datas"] is None
    assert again["estudados"] == 0 and again["respostas"] == 0


def test_reset_without_restarting_the_dates_keeps_them(plans, vault):
    seed(vault)
    result = plans.reset(LEGACY, recomecar=False)
    assert result["datas"] is None and result["plano"]["semana_atual"]["numero"] == 2
    meta = split_frontmatter(note_text(vault, LEGACY))[0]
    assert meta["inicio"] == "2026-09-21" and meta["prazo"] == "2027-01-04"


def test_reset_does_not_touch_the_other_plans(plans, vault):
    plans.create("Inglês", "oral", "2026-10-12", "2026-11-07")
    plans.study_map.bound("Inglês").record("Phrasal verbs", True, 4)
    seed(vault)
    other_before = concept_path(vault, "Phrasal verbs", "Inglês").read_text(encoding="utf-8")
    note_before = note_text(vault, "Inglês")
    plans.reset(LEGACY)
    assert concept_path(vault, "Phrasal verbs", "Inglês").read_text(encoding="utf-8") == other_before
    assert note_text(vault, "Inglês") == note_before
    assert plans.get("Inglês")["estudados"] == 1


def test_reset_of_an_inactive_plan_and_a_plan_without_concepts(plans, vault):
    plans.create("Vazio", "", "2026-11-16", "2026-11-28")
    plans.set_state("Vazio", False)
    result = plans.reset("vazio")
    assert result["nome"] == "Vazio" and result["conceitos"] == 0 and result["datas"] is None  # ainda não começou
    assert result["plano"]["estado"] == "inativo" and (vault.root / result["historico"]).is_file()


# --- pela rota, com o Pomodoro, as conversas e o agente -------------------------------------


def test_route_resets_closes_the_plan_sessions_and_the_pomodoro(core, vault):
    client, app = core
    seed(vault)
    client.post("/estudo/planos", json={"nome": "Inglês", "inicio": "2026-10-12", "fim": "2026-11-07"}, headers=AUTH)
    client.post("/agents", json={"name": "Platao", "cli": "claude"}, headers=AUTH)
    client.put("/estudo/agente", json={"id": "platao"}, headers=AUTH)
    mine = client.post("/estudo/sessao", json={"tipo": "aprender", "conceito": "FastAPI"}, headers=AUTH).json()
    other = client.post("/estudo/sessao", json={"tipo": "conversa", "plano": "Inglês"}, headers=AUTH).json()
    client.post("/estudo/blocos", json={"minutos": 25, "assunto": "FastAPI"}, headers=AUTH)
    client.post("/estudo/blocos", json={"minutos": 15, "plano": "Inglês"}, headers=AUTH)
    listing = {p["nome"]: p for p in client.get("/estudo/planos", headers=AUTH).json()["planos"]}
    assert listing[LEGACY]["conversas"] == 1 and listing[LEGACY]["minutos_semana"] == 25 and listing[LEGACY]["estudados"] == 2
    # Só pela janela.
    refused = client.post(f"/estudo/planos/{LEGACY}/reiniciar", json={}, headers={**AUTH, "X-Harness-Session": mine["id"]})
    assert refused.status_code == 403 and split_frontmatter(note_text(vault, LEGACY))[0].get("reiniciado") is None
    assert client.post("/estudo/planos/Nada/reiniciar", json={}, headers=AUTH).status_code == 404
    r = client.post(f"/estudo/planos/{LEGACY}/reiniciar", json={"recomecar": True}, headers=AUTH)
    assert r.status_code == 200, r.text
    result = r.json()
    assert result["conversas_encerradas"] == 1 and result["minutos"] == 25 and result["plano"]["estudados"] == 0
    assert app.state.manager.get(mine["id"]) is None and app.state.manager.get(other["id"]) is not None
    assert "Pomodoro no plano até o reinício: 25 min" in (vault.root / result["historico"]).read_text(encoding="utf-8")
    listing = {p["nome"]: p for p in client.get("/estudo/planos", headers=AUTH).json()["planos"]}
    assert listing[LEGACY]["minutos_semana"] == 0 and listing[LEGACY]["conversas"] == 0
    assert listing["Inglês"]["minutos_semana"] == 15 and listing["Inglês"]["conversas"] == 1
    # O dia continua com os minutos de antes; o bloco novo volta a contar no plano.
    assert client.get("/estudo", headers=AUTH).json()["today"] >= 40
    log = StudyLog(app.state.settings.home, vault)
    log.add(10, "de novo", ended=datetime.now().astimezone() + timedelta(seconds=2), plano=LEGACY)
    assert {p["nome"]: p for p in client.get("/estudo/planos", headers=AUTH).json()["planos"]}[LEGACY]["minutos_semana"] == 10
    # O mapa e o resumo do Estudo: sem progresso, semana 1.
    mapa = client.get("/estudo/mapa", headers=AUTH).json()
    assert mapa["resumo"]["por_dominio"]["0"] == 2 and mapa["resumo"]["vencidos"] == 0
    assert client.get("/estudo", headers=AUTH).json()["semana_atual"] == {"numero": 1, "foco": "Ativação + esqueleto"}
    # A sessão nova do plano começa do início: o papel de sistema diz que foi reiniciado.
    fresh = client.post("/estudo/sessao", json={"tipo": "medir"}, headers=AUTH).json()
    argv = app.state.manager.get(fresh["id"]).pty.argv
    system = argv[argv.index("--append-system-prompt") + 1]
    assert f"O Pedro reiniciou este plano do zero em {TODAY.isoformat()}" in system and "sem retomar de onde parou" in system
    assert "semana 1 do cronograma (foco: Ativação + esqueleto)" in argv[1]
    # O outro plano não fala de reinício.
    english = client.post("/estudo/sessao", json={"tipo": "conversa", "plano": "Inglês"}, headers=AUTH).json()
    argv = app.state.manager.get(english["id"]).pty.argv
    assert "reiniciou" not in argv[argv.index("--append-system-prompt") + 1]


def test_agent_tools_see_the_reset(core, vault):
    client, app = core
    seed(vault)
    client.post(f"/estudo/planos/{LEGACY}/reiniciar", json={}, headers=AUTH)
    ctx = Context(session="s1", who="Platão", cwd=None, allowed=None, plano=LEGACY)
    tool = {t.name: t for t in app.state.hub.tools_for(ctx)}
    plano = tool["estudo_plano"].run({}, ctx)
    assert f"reiniciado do zero em {TODAY.isoformat()}" in plano and "semana 1" in plano
    conceitos = tool["estudo_conceitos"].run({}, ctx)
    assert "FastAPI · domínio 0 (não vi) · sem registro ainda" in conceitos and "4 acertos" not in conceitos
