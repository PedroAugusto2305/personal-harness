"""O kanban e o Notion na mesma etapa, com um Notion de mentira que fala como o MCP oficial."""

from __future__ import annotations

import json
import os
import re
import time
from datetime import UTC, date, datetime
from types import SimpleNamespace

import pytest

from harness_core.notion_sync import BLOQUEADA, NotionSync, NotionSyncError, ler_corpo, montar_corpo

from .test_v098a import FakeCore, run_cli
from .test_v098c_kanban import AUTH, core  # noqa: F401
from .test_v110_cartao import make, note

BANCO = "445e44d8-b1a4-813c-8d3a-000b4397cf51"
PAGINA = "445e44d8b1a4818ca124c6f564310260"
VISAO = "446e44d8-b1a4-810f-91df-000c813cf6a1"


class FakeNotion:
    def __init__(self) -> None:
        self.paginas: dict[str, dict] = {}
        self.corpos: dict[str, str] = {}
        self.chamadas: list[str] = []
        self.quebra: Exception | None = None
        self.mais = False
        self.por_vez = 100
        self.filtro = ""

    # --- o que o Pedro faz no Notion
    def nova(self, titulo: str, status: str = "Pendente", corpo: str = "", **props) -> str:
        chave = f"{len(self.paginas) + 1:032x}"
        self.paginas[chave] = {"Tarefa": titulo, "Status": status, **props}
        self.corpos[chave] = corpo
        self.tocar(chave)
        return chave

    def tocar(self, chave: str, quando: float | None = None, **props) -> None:
        self.paginas[chave].update(props)
        self.paginas[chave]["Última edição"] = datetime.fromtimestamp(quando or time.time(), UTC).isoformat().replace("+00:00", "Z")

    def por_titulo(self, titulo: str) -> dict:
        return next(p for p in self.paginas.values() if p["Tarefa"] == titulo)

    # --- a conta em Conectores
    def get(self, conta: str):
        return SimpleNamespace(kind="notion" if conta == "notion-pessoal" else "slack")

    def mcp(self, conta: str):
        return self

    def call(self, nome: str, args: dict) -> dict:
        self.chamadas.append(nome)
        if self.quebra:
            raise self.quebra
        return {"content": [{"type": "text", "text": json.dumps(getattr(self, nome.replace("-", "_"))(args))}]}

    def notion_query_data_sources(self, args: dict) -> dict:
        dados = args["data"]
        assert (dados["mode"], dados["view_url"]) == ("view", f"view://{VISAO}")  # as outras gastam a cota do plano
        outra = {"Tarefa": "De outro projeto", "Status": "Pendente", "Projeto": f'["https://app.notion.com/p/{"9" * 32}"]', "url": f"https://app.notion.com/p/{'8' * 32}"}
        dona = f'["https://app.notion.com/p/{PAGINA}"]'
        linhas = [{**{k: v for k, v in p.items() if v is not None}, "Projeto": dona, "url": f"https://app.notion.com/p/{k}"} for k, p in self.paginas.items()]
        linhas.insert(0, outra)
        inicio = int(dados.get("start_cursor", 0))
        fim = inicio + self.por_vez
        resposta = {"results": linhas[inicio:fim], "has_more": self.mais or fim < len(linhas)}
        return resposta | ({"next_cursor": str(fim)} if fim < len(linhas) else {})

    def notion_create_pages(self, args: dict) -> dict:
        assert args["parent"]["data_source_id"] == BANCO
        pagina = args["pages"][0]
        assert pagina["properties"]["Projeto"] == [PAGINA]
        chave = self.nova("", corpo=pagina["content"])
        self.tocar(chave, **pagina["properties"])
        return {"pages": [{"id": chave}]}

    def notion_update_page(self, args: dict) -> dict:
        self.tocar(args["page_id"], **args["properties"])
        return {"page_id": args["page_id"]}

    def notion_fetch(self, args: dict) -> dict:
        if args["id"] == f"view://{VISAO}":
            return {"text": f'<view url="x">\n{{"name":"MÊTIS (não filtrar)",{self.filtro}"type":"table"}}\n</view>'}
        return {"text": f"<page>\n<content>\n{self.corpos[args['id']]}\n</content>\n</page>"}


@pytest.fixture
def par(settings):
    kanban, _ = make(settings)
    notion = FakeNotion()
    sync = NotionSync(settings.home, notion, kanban)
    kanban.on_rename, kanban.on_delete = sync.renomeou, sync.excluiu
    sync.ligar("Alfa", "notion-pessoal", f"https://app.notion.com/p/{PAGINA}?pvs=204", f"collection://{BANCO}", "Seller Pro", f"view://{VISAO}")
    return SimpleNamespace(kanban=kanban, notion=notion, sync=sync, volta=lambda: sync.sincronizar("Alfa"), settings=settings)


def tarefa(par, titulo: str) -> dict:
    return next(t for t in par.kanban.tasks("Alfa") if t["texto"] == titulo)


def parado(par) -> None:
    """Uma volta sem mudança não escreve em lugar nenhum."""
    antes, texto = len(par.notion.chamadas), note(par.settings)
    assert par.volta() == {"aqui": 0, "la": 0, "erros": []}
    assert par.notion.chamadas[antes:] == ["notion-query-data-sources"] and note(par.settings) == texto


def test_open_tasks_are_born_whole_in_notion_and_done_ones_stay(par):
    assert par.volta()["la"] == 2
    criada = par.notion.por_titulo("Preparar logins de Trial")
    assert (criada["Status"], criada["Prioridade"], criada["Contexto"]) == ("Em andamento", "Urgente", "Seller Pro")
    assert (criada["date:Início:start"], criada["date:Prazo:start"]) == ("2026-11-04", "2026-11-06")
    assert "Etiquetas" not in criada  # #melhorias não existe no banco
    corpo = next(c for c in par.notion.corpos.values() if "homologação" in c)
    assert "## Passos\n\n- [x] criar a planilha\n- [ ] mandar no Slack" in corpo
    assert not any(p["Tarefa"] == "Feita" for p in par.notion.paginas.values())
    parado(par)


def test_notion_task_is_born_whole_in_the_note(par):
    par.notion.nova(
        r"Criar o banco \$ do hub", "Em teste",
        "<b>Por quê:</b> usar <code>hub_app</code>.\n\n## Passos\n\n- [x] criar\n- [ ] conferir\n\n## Pronto quando\n\nFuncionar.",
        Prioridade="Alta", **{"date:Prazo:start": "2027-01-10"},
    )  # fmt: skip
    par.notion.nova("Já acabou", "Concluída")
    par.notion.nova("")
    assert par.volta()["aqui"] == 1
    nova = tarefa(par, "Criar o banco $ do hub")
    assert (nova["state"], nova["prioridade"], nova["entrega"]) == ("em-teste", "alta", "2027-01-10")
    assert nova["descricao"] == "**Por quê:** usar `hub_app`.\n\n## Pronto quando\n\nFuncionar."
    assert [(s["texto"], s["feita"]) for s in nova["subtarefas"]] == [("criar", True), ("conferir", False)]
    assert "## Depois\n\nFim." in note(par.settings)
    parado(par)


@pytest.mark.parametrize("estado,status", [("em-andamento", "Em andamento"), ("em-teste", "Em teste"), ("concluida", "Concluída")])
def test_stage_follows_both_ways(par, estado, status):
    par.volta()
    disparos = []
    par.kanban.on_move = disparos.append
    par.kanban.move("Alfa", tarefa(par, "Revisar o PR")["id"], estado)
    assert len(disparos) == 1
    par.volta()
    pagina = par.notion.por_titulo("Revisar o PR")
    assert pagina["Status"] == status
    assert pagina.get("date:Concluída em:start") == (date.today().isoformat() if estado == "concluida" else None)
    chave = next(k for k, p in par.notion.paginas.items() if p is pagina)
    par.notion.tocar(chave, Status="Pendente")
    par.volta()
    assert tarefa(par, "Revisar o PR")["state"] == "pendente"
    assert len(disparos) == 1  # o que vem do Notion não dispara automação
    parado(par)


def test_blocked_is_a_label_in_progress_and_leaves_with_it(par):
    par.volta()
    chave = next(k for k, p in par.notion.paginas.items() if p["Tarefa"] == "Revisar o PR")
    par.notion.tocar(chave, Status="Bloqueada")
    par.volta()
    presa = tarefa(par, "Revisar o PR")
    assert presa["state"] == "em-andamento" and presa["rotulos"] == [BLOQUEADA]
    parado(par)
    par.notion.tocar(chave, Status="Em teste")
    par.volta()
    assert tarefa(par, "Revisar o PR")["state"] == "em-teste" and tarefa(par, "Revisar o PR")["rotulos"] == []


def test_when_both_changed_the_latest_wins(par):
    par.volta()
    chave = next(k for k, p in par.notion.paginas.items() if p["Tarefa"] == "Revisar o PR")
    par.kanban.move("Alfa", tarefa(par, "Revisar o PR")["id"], "em-teste")
    par.notion.tocar(chave, time.time() - 600, Status="Concluída")
    par.volta()
    assert par.notion.paginas[chave]["Status"] == "Em teste"
    par.kanban.move("Alfa", tarefa(par, "Revisar o PR")["id"], "em-andamento")
    par.notion.tocar(chave, time.time() + 600, Status="Concluída")
    par.volta()
    assert tarefa(par, "Revisar o PR")["state"] == "concluida"


def test_changes_in_different_fields_are_both_kept(par):
    par.volta()
    chave = next(k for k, p in par.notion.paginas.items() if p["Tarefa"] == "Revisar o PR")
    par.kanban.update("Alfa", tarefa(par, "Revisar o PR")["id"], entrega="2027-02-01")
    par.notion.tocar(chave, Prioridade="Baixa")
    par.volta()
    assert par.notion.paginas[chave]["date:Prazo:start"] == "2027-02-01"
    assert tarefa(par, "Revisar o PR")["prioridade"] == "baixa"
    par.notion.tocar(chave, **{"Prioridade": None, "date:Prazo:start": None})
    par.volta()
    limpa = tarefa(par, "Revisar o PR")
    assert (limpa["prioridade"], limpa["entrega"]) == ("", "")


def test_renames_never_duplicate(par):
    par.volta()
    total = len(par.notion.paginas)
    par.kanban.update("Alfa", tarefa(par, "Revisar o PR")["id"], titulo="Revisar o PR do *hub_app*")
    par.volta()
    chave = next(k for k, p in par.notion.paginas.items() if p["Tarefa"] == r"Revisar o PR do \*hub\_app\*")
    parado(par)
    par.notion.tocar(chave, Tarefa="Nome do Notion")
    par.volta()
    assert tarefa(par, "Nome do Notion") and len(par.notion.paginas) == total
    # Renomeada direto no Obsidian: o id muda sem aviso.
    path = par.settings.brain / "01-PROJETOS" / "Alfa" / "Alfa.md"
    path.write_text(note(par.settings).replace("Nome do Notion", "Nome do Obsidian"), encoding="utf-8")
    os.utime(path, (time.time() + 5, time.time() + 5))
    par.volta()
    assert par.notion.paginas[chave]["Tarefa"] == "Nome do Obsidian" and len(par.notion.paginas) == total


def test_same_title_on_both_sides_becomes_one_pair(par):
    par.notion.nova("revisar o pr")
    par.volta()
    assert len(par.notion.paginas) == 2 and len(par.kanban.tasks("Alfa")) == 3


def test_deleted_here_is_cancelled_there(par):
    par.volta()
    par.kanban.delete("Alfa", tarefa(par, "Revisar o PR")["id"])
    par.volta()
    assert par.notion.por_titulo("Revisar o PR")["Status"] == "Cancelada"
    assert not any(t["texto"] == "Revisar o PR" for t in par.kanban.tasks("Alfa"))
    parado(par)


def test_deleted_there_is_cancelled_here_only_after_three_rounds(par):
    par.volta()
    chave = next(k for k, p in par.notion.paginas.items() if p["Tarefa"] == "Revisar o PR")
    guardada = par.notion.paginas.pop(chave)
    par.volta()
    par.volta()
    assert not tarefa(par, "Revisar o PR")["cancelled"]
    par.notion.paginas[chave] = guardada  # voltou: a conta recomeça
    par.volta()
    par.notion.paginas.pop(chave)
    for _ in range(3):
        par.volta()
    assert tarefa(par, "Revisar o PR")["cancelled"] and "- [-] Revisar o PR\n" in note(par.settings)
    parado(par)


def test_cancelled_and_reopened_in_notion(par):
    par.volta()
    chave = next(k for k, p in par.notion.paginas.items() if p["Tarefa"] == "Revisar o PR")
    for status, estado, cancelada in (("Cancelada", "concluida", True), ("Concluída", "concluida", False), ("Cancelada", "concluida", True), ("Pendente", "pendente", False)):
        par.notion.tocar(chave, Status=status)
        par.volta()
        assert (tarefa(par, "Revisar o PR")["state"], tarefa(par, "Revisar o PR")["cancelled"]) == (estado, cancelada)
        parado(par)


def test_an_empty_or_partial_answer_cancels_nothing(par):
    par.volta()
    antes = note(par.settings)
    paginas, par.notion.paginas = par.notion.paginas, {}
    for _ in range(4):
        with pytest.raises(NotionSyncError, match="vazio"):
            par.volta()
    par.notion.paginas = dict(list(paginas.items())[:1])
    par.notion.mais = True
    for _ in range(4):
        par.volta()
    assert note(par.settings) == antes
    par.notion.paginas, par.notion.mais = paginas, False
    path = par.settings.brain / "01-PROJETOS" / "Alfa" / "Alfa.md"
    path.write_text("# Alfa\n", encoding="utf-8")
    with pytest.raises(NotionSyncError, match="sem tarefas"):
        par.volta()
    assert all(p["Status"] != "Cancelada" for p in paginas.values())


def test_every_page_of_the_view_is_read(par):
    par.notion.por_vez = 1
    for n in range(4):
        par.notion.nova(f"Do Notion {n}")
    assert par.volta()["aqui"] == 4
    assert not any(t["texto"] == "De outro projeto" for t in par.kanban.tasks("Alfa"))
    assert par.volta() == {"aqui": 0, "la": 0, "erros": []}


def test_a_filter_on_the_view_cancels_nothing(par):
    par.volta()
    chave = next(k for k, p in par.notion.paginas.items() if p["Tarefa"] == "Revisar o PR")
    par.notion.paginas.pop(chave)
    par.notion.filtro = '"advancedFilter":{"operator":"and"},'
    par.volta()
    par.volta()
    for _ in range(2):
        with pytest.raises(NotionSyncError, match="filtro"):
            par.volta()
    assert not tarefa(par, "Revisar o PR")["cancelled"]
    par.notion.filtro = ""
    par.volta()
    assert tarefa(par, "Revisar o PR")["cancelled"]


def test_a_link_from_2_3_0_asks_for_the_view_and_keeps_the_pairs(par):
    par.volta()
    dados = json.loads(par.sync.path.read_text(encoding="utf-8"))
    dados["projetos"]["Alfa"].pop("visao")
    par.sync.path.write_text(json.dumps(dados), encoding="utf-8")
    with pytest.raises(NotionSyncError, match="--visao"):
        par.volta()
    par.sync.ligar("Alfa", "notion-pessoal", PAGINA, BANCO, "Seller Pro", VISAO)
    parado(par)


def test_angle_brackets_reach_notion_and_come_back():
    corpo = montar_corpo({"descricao": "Custa $5, em docs/<andar>-nota.md e `<nome>`", "subtarefas": [{"texto": "criar <nome>", "feita": False}]})
    assert corpo == "Custa \\$5, em docs/\\<andar>-nota.md e `<nome>`\n\n## Passos\n\n- [ ] criar \\<nome>"


def test_errors_are_kept_and_a_broken_file_stops_everything(par):
    par.notion.quebra = RuntimeError("login vencido")
    with pytest.raises(RuntimeError):
        par.volta()
    assert par.sync.ligacao("Alfa")["erro"] == "login vencido"
    par.notion.quebra = None
    par.volta()
    assert par.sync.ligacao("Alfa")["erro"] == "" and par.sync.ligacao("Alfa")["ultima"] > 0
    par.sync.path.write_text("{", encoding="utf-8")
    total = len(par.notion.paginas)
    with pytest.raises(NotionSyncError, match="não deu para ler"):
        par.volta()
    assert len(par.notion.paginas) == total


def test_only_a_notion_account_links(par):
    with pytest.raises(NotionSyncError, match="não é uma conta do Notion"):
        par.sync.ligar("Alfa", "slack-x", PAGINA, BANCO, "Seller Pro", VISAO)


def test_page_body_drops_what_is_not_text():
    corpo = '<content>\nTexto <date start="2026-12-29" />\n<database url="x" inline="true"></database>\n- [ ] \n</content>'
    assert ler_corpo(corpo) == ("Texto 2026-12-29", [])


def test_routes_and_cli(core, settings, monkeypatch, capsys):  # noqa: F811
    client, app, *_ = core
    make(settings)
    corpo = {"conta": "notion-pessoal", "pagina": PAGINA, "banco": BANCO, "contexto": "Seller Pro", "visao": VISAO}
    assert client.put("/kanban/Alfa/notion", json=corpo, headers=AUTH).status_code == 404  # sem a conta
    app.state.notion_sync.connectors = FakeNotion()
    assert client.put("/kanban/Alfa/notion", json=corpo, headers=AUTH).json() == {"projeto": "Alfa", "tarefas": 0}
    app.state.notion_sync.sincronizar("Alfa")
    ligado = client.get("/kanban/notion", headers=AUTH).json()[0]
    assert (ligado["projeto"], ligado["tarefas"], ligado["erro"]) == ("Alfa", 2, "")
    # Os ganchos do núcleo levam a troca de título e a exclusão para os pares.
    alvo = next(t for t in client.get("/brain/projects/Alfa/tasks", headers=AUTH).json() if t["texto"] == "Revisar o PR")
    novo = client.patch(f"/brain/projects/Alfa/tasks/{alvo['id']}", json={"titulo": "Outro nome"}, headers=AUTH).json()["id"]
    pares = app.state.notion_sync.ligacao("Alfa")["pares"].values()
    assert novo in {p["tarefa"] for p in pares} and alvo["id"] not in {p["tarefa"] for p in pares}
    assert client.delete("/kanban/Alfa/notion", headers=AUTH).status_code == 204
    assert client.get("/kanban/notion", headers=AUTH).json() == []

    fake = FakeCore({("PUT", "/kanban/Seller%20Agents/notion"): {}, ("GET", "/kanban/notion"): [{**ligado, "erro": "login vencido"}]})
    argv = ["notion", "ligar", "Seller Agents", "--pagina", PAGINA, "--banco", BANCO, "--visao", VISAO, "--contexto", "Seller Pro"]
    assert run_cli(monkeypatch, settings, fake, argv) == 0 and fake.calls[-1][2] == corpo
    assert run_cli(monkeypatch, settings, fake, ["notion", "ver"]) == 0
    assert re.search(r"Alfa: 2 tarefa.*\n  erro: login vencido", capsys.readouterr().out)
