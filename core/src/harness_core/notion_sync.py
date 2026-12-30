"""O kanban da MÊTIS e o banco de tarefas do Notion (LifeOS) na mesma etapa, nos dois sentidos.

Usa a conta do Notion ligada em Conectores (MCP oficial), sem modelo no meio: são chamadas fixas.
Cada projeto é ligado a uma página do banco de projetos do Notion; as tarefas dela e as Próximas
ações da nota viram pares, guardados em ~/.harness/notion-sync.json com o último valor em que os
dois lados concordaram. A cada volta, campo a campo:

- só um lado mudou: o outro recebe;
- os dois mudaram: vale a mudança mais recente;
- tarefa que só existe de um lado (e está aberta): é criada no outro, com descrição e subtarefas;
- tarefa que sumiu de um lado: vira Cancelada no outro. Nada é apagado.

A leitura é por uma visão salva do banco, sem filtro e só para isto: o plano gratuito do Notion
limita as consultas por SQL e por linhas, e as de visão não entram nessa cota.

Descrição, subtarefas e etiquetas vão só na criação. "Bloqueada" não existe na MÊTIS: vira Em
andamento com o rótulo `bloqueada`. O que vem do Notion não dispara a automação "tarefa.moveu",
para um cartão movido no celular nunca pôr um agente para rodar.
"""

from __future__ import annotations

import json
import re
import threading
import time
from collections.abc import Callable
from datetime import date, datetime
from pathlib import Path
from typing import Any

from .kanban import Kanban, KanbanError, split_fields, strip_labels
from .vault import VaultError

QUEM = "Notion"
BLOQUEADA = "bloqueada"
ETAPAS = {
    "pendente": "Pendente",
    "em-andamento": "Em andamento",
    "em-teste": "Em teste",
    "bloqueada": "Bloqueada",
    "concluida": "Concluída",
    "cancelada": "Cancelada",
}
FIM = ("concluida", "cancelada")
PRIORIDADES = {"urgente": "Urgente", "alta": "Alta", "media": "Média", "baixa": "Baixa"}
#: Rótulo da MÊTIS → etiqueta que já existe no banco (o resto não vai, para não criar etiqueta nova).
ETIQUETAS = {
    "nova-funcionalidade": "Nova funcionalidade",
    "melhoria": "Melhoria",
    "correcao": "Correção",
    "correção": "Correção",
    "bug": "Correção",
    "pesquisa": "Pesquisa",
    "planejamento": "Planejamento",
    "infra": "Infra",
    "estudo": "Estudo",
    "rotina": "Rotina",
}
CAMPOS = ("titulo", "etapa", "prioridade", "inicio", "entrega")
#: Evento da atividade que diz quando cada campo mudou na MÊTIS.
EVENTOS = {"titulo": ("titulo",), "etapa": ("moveu", "rotulos"), "prioridade": ("prioridade",), "inicio": ("data",), "entrega": ("data",)}
#: Voltas seguidas sem achar a tarefa antes de cancelar o par (uma leitura ruim não cancela nada).
VOLTAS_SUMIDA = 3
LIMITE = 100
#: Páginas de 100 tarefas por volta; passou disso, a lista conta como incompleta.
PAGINAS = 20

_ESCAPE = re.compile(r"\\([\\`*_{}\[\]()#+\-.!$~|<>])")
_ESPECIAL = re.compile(r"([\\`*_\[\]$~<>|])")
_CODIGO = re.compile(r"(```.*?```|`[^`\n]*`)", re.S)
_FILTRO = re.compile(r'"\w*filter\w*"\s*:', re.I)
_SUBTAREFA = re.compile(r"^\s*- \[([ xX])\]\s+(.*)$")


class NotionSyncError(RuntimeError):
    pass


def _inverso(tabela: dict[str, str], valor: str | None) -> str:
    return next((chave for chave, nome in tabela.items() if nome == valor), "")


def _uma_linha(texto: str) -> str:
    return " ".join(str(texto or "").split())


def _titulo(texto: str) -> str:
    """O título como a MÊTIS o guarda: sem rótulos nem campos do plugin Tasks."""
    return strip_labels(split_fields(_uma_linha(texto))[0])


def _id(url: str) -> str:
    """O id da página, igual em qualquer formato de endereço."""
    achado = re.findall(r"[0-9a-f]{32}", str(url).split("?")[0].replace("-", "").lower())
    if not achado:
        raise NotionSyncError("endereço de página do Notion inválido")
    return achado[-1]


def _instante(texto: str | None) -> float:
    try:
        return datetime.fromisoformat(str(texto).replace("Z", "+00:00")).timestamp()
    except ValueError:
        return 0.0


def _markdown(texto: str) -> str:
    """O texto da página sem as tags que o Notion usa para negrito, itálico e código."""
    achado = re.search(r"<content>\n?(.*?)\n?</content>", texto, re.S)
    corpo = achado.group(1) if achado else ""
    for tag, marca in (("b", "**"), ("i", "*"), ("code", "`")):
        corpo = re.sub(rf"</?{tag}>", marca, corpo)
    corpo = re.sub(r'<date start="([^"]+)"[^>]*/>', r"\1", corpo)
    corpo = re.sub(r"</?[a-z][^>\n]*>", "", corpo)
    return _ESCAPE.sub(r"\1", corpo)


def ler_corpo(texto: str) -> tuple[str, list[tuple[str, bool]]]:
    """(descrição, subtarefas) de uma página do Notion."""
    linhas: list[str] = []
    subtarefas: list[tuple[str, bool]] = []
    for linha in _markdown(texto).splitlines():
        achado = _SUBTAREFA.match(linha)
        if achado:
            if achado.group(2).strip():
                subtarefas.append((achado.group(2).strip(), achado.group(1).lower() == "x"))
        elif not re.match(r"^\s*- \[.\]", linha):  # o kanban recusa "- [ ]" na descrição
            linhas.append(linha)
    descricao = "\n".join(linhas)
    if subtarefas:
        descricao = re.sub(r"(?m)^#+ Passos\s*$", "", descricao)
    return re.sub(r"\n{3,}", "\n\n", descricao).strip(), subtarefas


def _para_notion(texto: str) -> str:
    """Fora de código, `<nome>` viraria tag e sumiria, e `$` abriria uma fórmula."""
    partes = _CODIGO.split(texto)
    return "".join(p if i % 2 else re.sub(r"(?<!\\)([<${}])", r"\\\1", p) for i, p in enumerate(partes))


def montar_corpo(tarefa: dict) -> str:
    partes = [tarefa["descricao"]] if tarefa.get("descricao") else []
    passos = [f"- [{'x' if s['feita'] else ' '}] {s['texto']}" for s in tarefa.get("subtarefas") or []]
    if passos:
        partes.append("## Passos\n\n" + "\n".join(passos))
    return _para_notion("\n\n".join(partes))


def daqui(tarefa: dict) -> dict:
    """Os campos comparáveis de uma tarefa da MÊTIS."""
    etapa = "cancelada" if tarefa.get("cancelled") else tarefa["state"]
    if etapa == "em-andamento" and BLOQUEADA in tarefa["rotulos"]:
        etapa = BLOQUEADA
    prioridade = "baixa" if tarefa["prioridade"] == "minima" else tarefa["prioridade"]
    return {"titulo": _uma_linha(tarefa["texto"]), "etapa": etapa, "prioridade": prioridade, "inicio": tarefa["inicio"], "entrega": tarefa["entrega"]}


def de_la(linha: dict) -> dict:
    """Os campos comparáveis de uma linha do banco do Notion."""
    etapa = _inverso(ETAPAS, linha.get("Status") or "Pendente")
    if not etapa:
        raise NotionSyncError(f"etapa desconhecida no Notion: {linha.get('Status')}")
    return {
        "titulo": _titulo(_ESCAPE.sub(r"\1", str(linha.get("Tarefa") or ""))),
        "etapa": etapa,
        "prioridade": _inverso(PRIORIDADES, linha.get("Prioridade")),
        "inicio": str(linha.get("date:Início:start") or "")[:10],
        "entrega": str(linha.get("date:Prazo:start") or "")[:10],
    }


def propriedades(campos: dict) -> dict:
    """Os campos no formato que o Notion recebe."""
    out: dict[str, Any] = {}
    if "titulo" in campos:
        out["Tarefa"] = _ESPECIAL.sub(r"\\\1", campos["titulo"])
    if "etapa" in campos:
        out["Status"] = ETAPAS[campos["etapa"]]
        out["date:Concluída em:start"] = date.today().isoformat() if campos["etapa"] == "concluida" else None
    if "prioridade" in campos:
        out["Prioridade"] = PRIORIDADES.get(campos["prioridade"])
    for campo, nome in (("inicio", "Início"), ("entrega", "Prazo")):
        if campo in campos:
            out[f"date:{nome}:start"] = campos[campo] or None
    return out


class NotionSync:
    def __init__(self, home: Path, connectors, kanban: Kanban, mudou: Callable[[str], None] | None = None) -> None:
        self.path = home / "notion-sync.json"
        self.connectors = connectors
        self.kanban = kanban
        self.mudou = mudou or (lambda projeto: None)
        #: Uma volta por vez. O arquivo tem trava própria, curta: a tela não espera a rede.
        self._volta = threading.Lock()
        self._arquivo = threading.RLock()

    # --- arquivo -----------------------------------------------------------------------

    def _load(self) -> dict:
        try:
            data = json.loads(self.path.read_text(encoding="utf-8"))
        except FileNotFoundError:
            return {"projetos": {}}
        except (OSError, ValueError) as exc:
            # Tratar como vazio recriaria tudo em dobro: melhor parar e avisar.
            raise NotionSyncError(f"não deu para ler {self.path.name}: {exc}") from exc
        if not isinstance(data, dict) or not isinstance(data.get("projetos"), dict):
            raise NotionSyncError(f"{self.path.name} está fora do formato")
        return data

    def _save(self, data: dict) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        tmp = self.path.with_suffix(".tmp")
        tmp.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
        tmp.replace(self.path)

    def _editar(self, projeto: str, acao: Callable[[dict], None]) -> None:
        with self._arquivo:
            data = self._load()
            if projeto in data["projetos"]:
                acao(data["projetos"][projeto])
                self._save(data)

    def projetos(self) -> list[str]:
        with self._arquivo:
            return list(self._load()["projetos"])

    def ligacao(self, projeto: str) -> dict | None:
        with self._arquivo:
            return self._load()["projetos"].get(projeto)

    def ligar(self, projeto: str, conta: str, pagina: str, banco: str, contexto: str, visao: str) -> dict:
        self.kanban.tasks(projeto)  # o projeto existe no Brain
        if self.connectors.get(conta).kind != "notion":
            raise NotionSyncError(f"{conta} não é uma conta do Notion")
        nova = {"conta": conta, "pagina": _id(pagina), "banco": _id(banco), "visao": _id(visao), "contexto": contexto, "pares": {}, "erro": "", "ultima": 0}
        with self._arquivo:
            data = self._load()
            antiga = data["projetos"].get(projeto)
            if antiga and all(antiga[k] == nova[k] for k in ("pagina", "banco")):
                nova["pares"] = antiga["pares"]
            data["projetos"][projeto] = nova
            self._save(data)
        return nova

    def desligar(self, projeto: str) -> None:
        with self._arquivo:
            data = self._load()
            if data["projetos"].pop(projeto, None) is not None:
                self._save(data)

    # --- o que o kanban avisa ------------------------------------------------------------

    def renomeou(self, projeto: str, antes: str, depois: str) -> None:
        def trocar(item: dict) -> None:
            for par in item["pares"].values():
                if par["tarefa"] == antes:
                    par["tarefa"] = depois
                    return

        self._editar(projeto, trocar)

    def excluiu(self, projeto: str, tarefa: str) -> None:
        def soltar(item: dict) -> None:
            for par in item["pares"].values():
                if par["tarefa"] == tarefa:
                    par.update(tarefa="", sumida=VOLTAS_SUMIDA)

        self._editar(projeto, soltar)

    # --- Notion ---------------------------------------------------------------------------

    def _call(self, conta: str, ferramenta: str, args: dict) -> dict:
        resposta = self.connectors.mcp(conta).call(ferramenta, args)
        texto = "\n".join(c.get("text", "") for c in resposta.get("content") or [] if c.get("type") == "text")
        if resposta.get("isError"):
            raise NotionSyncError(f"o Notion recusou {ferramenta}: {texto[:200]}")
        dados = resposta.get("structuredContent")
        if dados is None:
            try:
                dados = json.loads(texto)
            except ValueError as exc:
                raise NotionSyncError(f"resposta inesperada do Notion em {ferramenta}") from exc
        if not isinstance(dados, dict):
            raise NotionSyncError(f"resposta inesperada do Notion em {ferramenta}")
        return dados

    def _linhas(self, item: dict) -> tuple[dict[str, dict], bool]:
        """(linhas do projeto por id, a lista veio inteira?)."""
        if not item.get("visao"):
            raise NotionSyncError("falta a visão do banco; ligue o projeto de novo com --visao")
        linhas: dict[str, dict] = {}
        pedido = {"mode": "view", "view_url": f"view://{_uuid(item['visao'])}", "page_size": LIMITE, "archive_status": "all", "filter_properties": "all"}
        for _ in range(PAGINAS):
            dados = self._call(item["conta"], "notion-query-data-sources", {"data": pedido})
            if not isinstance(dados.get("results"), list):
                raise NotionSyncError("o Notion não devolveu a lista de tarefas")
            for linha in dados["results"]:
                if item["pagina"] in str(linha.get("Projeto") or "").replace("-", ""):
                    linhas[_id(linha["url"])] = linha
            if not dados.get("has_more"):
                return linhas, True
            if not dados.get("next_cursor"):
                break
            pedido = {**pedido, "start_cursor": dados["next_cursor"]}
        return linhas, False

    def _conferir_visao(self, item: dict) -> None:
        """Antes de cancelar o que sumiu: um filtro posto na visão também faz a tarefa sumir."""
        texto = self._call(item["conta"], "notion-fetch", {"id": f"view://{_uuid(item['visao'])}"}).get("text", "")
        if _FILTRO.search(texto):
            raise NotionSyncError("a visão da MÊTIS no Notion está com filtro; tire o filtro (nada foi cancelado)")

    def _criar_la(self, item: dict, tarefa: dict, campos: dict) -> str:
        etiquetas = sorted({ETIQUETAS[r] for r in tarefa["rotulos"] if r in ETIQUETAS})
        props = {k: v for k, v in propriedades(campos).items() if v is not None}
        props |= {"Contexto": item["contexto"], "Projeto": [item["pagina"]]} | ({"Etiquetas": etiquetas} if etiquetas else {})
        dados = self._call(
            item["conta"],
            "notion-create-pages",
            {
                "parent": {"type": "data_source_id", "data_source_id": _uuid(item["banco"])},
                "allow_async": False,
                "pages": [{"properties": props, "content": montar_corpo(tarefa)}],
            },
        )
        try:
            return _id(dados["pages"][0]["id"])
        except (KeyError, IndexError, TypeError) as exc:
            # Se a página chegou a nascer, a próxima volta a acha pelo título.
            raise NotionSyncError("o Notion não confirmou a tarefa nova") from exc

    def _gravar_la(self, item: dict, pagina: str, campos: dict) -> None:
        args = {"page_id": pagina, "command": "update_properties", "properties": propriedades(campos), "allow_async": False}
        self._call(item["conta"], "notion-update-page", args)

    # --- MÊTIS ----------------------------------------------------------------------------

    def _criar_aqui(self, projeto: str, item: dict, pagina: str, campos: dict) -> str:
        corpo = self._call(item["conta"], "notion-fetch", {"id": pagina}).get("text", "")
        descricao, subtarefas = ler_corpo(corpo)
        bloqueada = campos["etapa"] == BLOQUEADA
        tarefa = self.kanban.add(
            projeto,
            campos["titulo"],
            "em-andamento" if bloqueada else campos["etapa"],
            labels=[BLOQUEADA] if bloqueada else None,
            quem=QUEM,
            descricao=descricao,
            prioridade=campos["prioridade"],
            inicio=campos["inicio"],
            entrega=campos["entrega"],
        )
        for indice, (texto, feita) in enumerate(subtarefas):
            self.kanban.add_subtask(projeto, tarefa["id"], texto, quem=QUEM)
            if feita:
                self.kanban.mark_subtask(projeto, tarefa["id"], indice, True, quem=QUEM)
        return tarefa["id"]

    def _gravar_aqui(self, projeto: str, tarefa: dict, campos: dict) -> str:
        """Leva os campos para a nota e devolve o id de agora (o título muda o id)."""
        alvo = tarefa["id"]
        etapa = campos.get("etapa")
        if etapa == "cancelada":
            self.kanban.cancel(projeto, alvo, quem=QUEM)
        elif etapa:
            if tarefa.get("cancelled"):  # sai do [-] antes: cancelada e concluída são a mesma coluna
                self.kanban.move(projeto, alvo, "pendente", quem=QUEM, avisar=False)
            self.kanban.move(projeto, alvo, "em-andamento" if etapa == BLOQUEADA else etapa, quem=QUEM, avisar=False)
            rotulos = [r for r in tarefa["rotulos"] if r != BLOQUEADA] + ([BLOQUEADA] if etapa == BLOQUEADA else [])
            if rotulos != tarefa["rotulos"]:
                self.kanban.set_labels(projeto, alvo, rotulos, quem=QUEM)
        resto = {k: v for k, v in campos.items() if k != "etapa"}
        if resto:
            alvo = self.kanban.update(projeto, alvo, **resto, quem=QUEM)["id"]
        return alvo

    def _mudou_em(self, projeto: str, tarefa: str, campo: str) -> float:
        """Quando o campo mudou na MÊTIS. Editado direto no Obsidian não tem evento: vale a data da nota."""
        if self.kanban.log is not None:
            eventos = [e["ts"] for e in self.kanban.log.events(projeto, tarefa) if e["tipo"] in EVENTOS[campo]]
            if eventos:
                return max(eventos)
        return self.kanban.vault.project(projeto).path.stat().st_mtime

    # --- a volta ---------------------------------------------------------------------------

    def sincronizar(self, projeto: str) -> dict:
        """Uma volta. Devolve quantas tarefas mudaram de cada lado e os erros por tarefa."""
        with self._volta:
            try:
                resultado = self._sincronizar(projeto)
                erro = "; ".join(resultado["erros"])[:500]
            except Exception as exc:
                texto = str(exc)[:500] or type(exc).__name__
                self._editar(projeto, lambda item: item.update(erro=texto))
                raise
            self._editar(projeto, lambda item: item.update(erro=erro, ultima=time.time()))
            return resultado

    def _sincronizar(self, projeto: str) -> dict:
        item = self.ligacao(projeto)
        if item is None:
            raise NotionSyncError(f"{projeto} não está ligado ao Notion")
        conta = {"aqui": 0, "la": 0, "erros": []}
        linhas, inteira = self._linhas(item)
        # Depois da rede: a nota e os pares de agora, e não os de antes da espera.
        item = self.ligacao(projeto) or item
        pares: dict[str, dict] = item["pares"]
        tarefas = {t["id"]: t for t in self.kanban.tasks(projeto)}
        vivos = [p for p in pares.values() if p["tarefa"]]
        if len(vivos) > 1 and not linhas:
            raise NotionSyncError("o Notion devolveu o projeto vazio; nada foi cancelado")
        if len(vivos) > 1 and not tarefas:
            raise NotionSyncError("a nota do projeto está sem tarefas; nada foi cancelado")

        self._reencontrar(projeto, pares, tarefas, linhas)

        if inteira and any(p["tarefa"] in tarefas and k not in linhas and p.get("sumida", 0) + 1 >= VOLTAS_SUMIDA for k, p in pares.items()):
            self._conferir_visao(item)

        # Antes de mexer: um título vindo do Notion troca o id no meio da volta.
        ligadas = {p["tarefa"] for p in pares.values()}
        for pagina, par in list(pares.items()):
            tarefa, linha = tarefas.get(par["tarefa"]), linhas.get(pagina)
            try:
                if tarefa and linha:
                    self._comparar(projeto, item, pagina, par, tarefa, linha, conta)
                elif tarefa or linha:
                    if linha is None and not inteira:
                        continue  # a lista veio cortada: a que falta pode só não ter vindo
                    self._sumiu(projeto, item, pagina, par, tarefa, linha, conta)
                elif inteira:
                    self._guardar(projeto, pagina, None)
            except (KanbanError, VaultError, NotionSyncError, OSError) as exc:
                conta["erros"].append(f"{par['base'].get('titulo') or pagina}: {exc}")

        for tarefa in tarefas.values():
            campos = daqui(tarefa)
            if tarefa["id"] in ligadas or campos["etapa"] in FIM:
                continue
            try:
                pagina = self._criar_la(item, tarefa, campos)
                self._guardar(projeto, pagina, {"tarefa": tarefa["id"], "base": campos, "sumida": 0})
                conta["la"] += 1
            except NotionSyncError as exc:
                conta["erros"].append(f"{campos['titulo']}: {exc}")
        for pagina, linha in linhas.items():
            if pagina in pares:
                continue
            try:
                campos = de_la(linha)
                if campos["etapa"] in FIM or not campos["titulo"]:  # página recém-aberta, ainda sem título
                    continue
                novo = self._criar_aqui(projeto, item, pagina, campos)
                self._guardar(projeto, pagina, {"tarefa": novo, "base": campos, "sumida": 0})
                conta["aqui"] += 1
            except (KanbanError, VaultError, NotionSyncError) as exc:
                conta["erros"].append(f"{linha.get('Tarefa') or pagina}: {exc}")
        if conta["aqui"]:
            self.mudou(projeto)
        return conta

    def _guardar(self, projeto: str, pagina: str, par: dict | None) -> None:
        def gravar(item: dict) -> None:
            if par is None:
                item["pares"].pop(pagina, None)
            else:
                item["pares"][pagina] = par

        self._editar(projeto, gravar)

    def _reencontrar(self, projeto: str, pares: dict, tarefas: dict, linhas: dict) -> None:
        """Junta pelo título o que ainda não é par, e reata a tarefa renomeada fora da MÊTIS."""
        ligadas = {p["tarefa"] for p in pares.values()}
        soltas = {k: t for k, t in tarefas.items() if k not in ligadas}
        for pagina, linha in linhas.items():
            if pagina in pares:
                continue
            titulo = de_la(linha)["titulo"].lower()
            achada = next((k for k, t in soltas.items() if titulo and _uma_linha(t["texto"]).lower() == titulo), None)
            if achada:
                soltas.pop(achada)
                pares[pagina] = {"tarefa": achada, "base": {}, "sumida": 0}
                self._guardar(projeto, pagina, pares[pagina])
        # Título editado no Obsidian troca o id. Só com uma candidata de cada lado dá para ter certeza.
        orfas = [(k, p) for k, p in pares.items() if p["tarefa"] and p["tarefa"] not in tarefas]
        abertas = [k for k, t in soltas.items() if daqui(t)["etapa"] not in FIM]
        if len(orfas) == 1 and len(abertas) == 1:
            pagina, par = orfas[0]
            par.update(tarefa=abertas[0], sumida=0)
            self._guardar(projeto, pagina, par)

    def _comparar(self, projeto: str, item: dict, pagina: str, par: dict, tarefa: dict, linha: dict, conta: dict) -> None:
        aqui, la, base = daqui(tarefa), de_la(linha), par["base"]
        para_la: dict[str, str] = {}
        para_ca: dict[str, str] = {}
        for campo in CAMPOS:
            if aqui[campo] == la[campo]:
                continue
            mudou_aqui, mudou_la = aqui[campo] != base.get(campo), la[campo] != base.get(campo)
            if mudou_aqui and mudou_la:
                mudou_la = _instante(linha.get("Última edição")) > self._mudou_em(projeto, tarefa["id"], campo)
            if mudou_la and not (campo == "titulo" and not la[campo]):
                para_ca[campo] = la[campo]
            else:
                para_la[campo] = aqui[campo]
        alvo = tarefa["id"]
        if para_la:
            self._gravar_la(item, pagina, para_la)
            conta["la"] += 1
        if para_ca:
            alvo = self._gravar_aqui(projeto, tarefa, para_ca)
            conta["aqui"] += 1
        novo = {"tarefa": alvo, "base": {**aqui, **para_ca}, "sumida": 0}
        if novo != par:
            par.update(novo)
            self._guardar(projeto, pagina, novo)

    def _sumiu(self, projeto: str, item: dict, pagina: str, par: dict, tarefa: dict | None, linha: dict | None, conta: dict) -> None:
        par["sumida"] = par.get("sumida", 0) + 1
        if par["sumida"] < VOLTAS_SUMIDA:
            self._guardar(projeto, pagina, par)
            return
        if linha is not None and de_la(linha)["etapa"] not in FIM:
            self._gravar_la(item, pagina, {"etapa": "cancelada"})
            conta["la"] += 1
        if tarefa is not None and daqui(tarefa)["etapa"] not in FIM:
            self._gravar_aqui(projeto, tarefa, {"etapa": "cancelada"})
            conta["aqui"] += 1
        self._guardar(projeto, pagina, None)


def _uuid(texto: str) -> str:
    puro = _id(texto)
    return "-".join((puro[:8], puro[8:12], puro[12:16], puro[16:20], puro[20:]))
