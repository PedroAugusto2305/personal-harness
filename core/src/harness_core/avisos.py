"""Padrão dos avisos da MÊTIS no Mac (v1.16.0, tarefa 5d92f20c; referência: os avisos do Orca).

Todo aviso que vai à Central de Notificações tem três partes, e o ícone é sempre o da MÊTIS
(sai pelo app; o osascript é só a reserva, quando o macOS ainda não liberou o app):

- título: quem e o que aconteceu, curto para caber no banner ("Hermes terminou",
  "Hermes precisa de você", "Hermes pede aprovação", "Lote de x espera você");
- subtítulo: de onde veio, a sessão de origem ("personal-harness › minha-worktree", só o
  projeto no repositório principal ou o nome da pasta fora de um projeto);
- corpo: o que dá para saber sem abrir o app (a última fala do agente, o que ele pede) e,
  quando é preciso agir, onde agir.

O clique leva ao alvo ("sessao:<id>", "aprovacao:<id>", "automacao:<id>", "kanban:",
"versao:") e os avisos da mesma sessão ficam empilhados na Central (o grupo é o id dela).
O mesmo texto serve ao núcleo (janela fechada) e à janela (aberta, mas sem foco): o núcleo
manda pronto no evento `session.hook` e no `approval`, com a chave `aviso`.
"""

from __future__ import annotations

import re
from pathlib import Path

#: Limites do banner do macOS (o resto vira "…"); os mesmos do Orca para título e corpo.
TITLE_MAX = 80
SUBTITLE_MAX = 80
BODY_MAX = 180

SEP = " › "

#: "Claude needs your permission to use Bash" (o Claude Code manda em inglês).
_PERMISSION = re.compile(r"needs your permission to use (.+?)\.?$", re.IGNORECASE)


def clip(text: str | None, limit: int) -> str:
    """Uma linha só, com "…" quando passa do limite."""
    flat = " ".join((text or "").split())
    if len(flat) <= limit:
        return flat
    return flat[: limit - 1].rstrip() + "…"


def origem(cwd: str, projects: list[dict], worktrees: Path | str) -> str:
    """A sessão de origem para o subtítulo: projeto e worktree, só o projeto ou a pasta."""
    if not cwd:
        return ""
    path = Path(cwd)
    names = {p.get("id"): p.get("name") or p.get("id") for p in projects}
    try:
        parts = path.relative_to(Path(worktrees)).parts
    except ValueError:
        parts = ()
    if len(parts) >= 2:
        # As worktrees moram em <worktrees>/<projeto>/<nome>.
        return clip(f"{names.get(parts[0], parts[0])}{SEP}{parts[1]}", SUBTITLE_MAX)
    best = ("", "")
    for project in projects:
        root = str(project.get("path") or "").rstrip("/")
        if root and (cwd == root or cwd.startswith(root + "/")) and len(root) > len(best[0]):
            best = (root, project.get("name") or project.get("id") or Path(root).name)
    if best[0]:
        rest = cwd[len(best[0]) :].strip("/")
        return clip(best[1] + (f"{SEP}{rest}" if rest else ""), SUBTITLE_MAX)
    return clip(path.name or cwd, SUBTITLE_MAX)


def _tool(name: str) -> str:
    """`mcp__metis__tarefa_mover` → `tarefa_mover (metis)`; o resto fica como veio."""
    parts = name.strip().split("__")
    if len(parts) >= 3 and parts[0] == "mcp":
        return f"{'__'.join(parts[2:])} ({parts[1]})"
    return name.strip()


def what_waits(message: str | None) -> str:
    """O corpo do "precisa de você": o que o agente pede e onde responder."""
    text = (message or "").strip()
    found = _PERMISSION.search(text)
    if found:
        return f"Pede permissão para usar {_tool(found.group(1))}. Responda no terminal da sessão."
    low = text.lower()
    if not text or "approval" in low:
        return "Pede aprovação para seguir. Responda no terminal da sessão."
    if "needs your attention" in low:
        return "Precisa da sua atenção. Responda no terminal da sessão."
    return text


def aviso(titulo: str, subtitulo: str, texto: str) -> dict:
    return {"titulo": clip(titulo, TITLE_MAX), "subtitulo": clip(subtitulo, SUBTITLE_MAX), "texto": clip(texto, BODY_MAX)}


def aviso_sessao(kind: str, quem: str, origin: str, message: str | None = None, preview: str = "") -> dict | None:
    """O aviso de um agente: "terminou" (Stop) ou "espera" (Notification)."""
    quem = (quem or "").strip() or "O agente"
    if kind == "terminou":
        return aviso(f"{quem} terminou", origin, preview or "Terminou a vez e espera a próxima mensagem.")
    if kind == "espera":
        return aviso(f"{quem} precisa de você", origin, what_waits(message))
    return None


def aviso_aprovacao(quem: str, resumo: str, ferramenta: str, origin: str) -> dict:
    """Pedido de aprovação da central de MCP (um conector que escreve para outras pessoas)."""
    what = clip(resumo or ferramenta or "uma ação", BODY_MAX - 32).rstrip(".")
    return aviso(f"{(quem or '').strip() or 'Um agente'} pede aprovação", origin or "Conectores", f"{what}. Aprove ou recuse na MÊTIS.")


def aviso_lote(titulo: str, texto: str) -> dict:
    """Aviso da coluna Auto do Kanban (o lote espera o Pedro ou chegou ao main); o projeto vem no título."""
    return aviso(titulo, f"Kanban{SEP}coluna Auto", texto)


def aviso_notion(projeto: str, erro: str) -> dict:
    """A sincronização do kanban com o Notion parou."""
    return aviso("O kanban parou de sincronizar com o Notion", f"Kanban{SEP}{projeto}", f"{erro} Se for o login, conecte o Notion de novo em Conectores.")


def aviso_lancamento(state: dict) -> dict | None:
    """v1.17.0: o fim de um lançamento da MÊTIS (`lancar.py`). None quando não há o que avisar."""
    versao = state.get("versao") or "a versão nova"
    where = "Lançamento da MÊTIS"
    estado = state.get("estado")
    if estado == "publicar":
        return aviso(f"MÊTIS {versao} pronta para publicar", where, "A tag está no repositório e o push não foi. Aperte Publicar no sino da MÊTIS.")
    if estado == "publicada":
        return aviso(f"MÊTIS {versao} lançada", where, "O main e a tag estão no GitHub. A MÊTIS instalada já oferece a versão nova.")
    if estado == "erro":
        return aviso("Lançamento da MÊTIS parou", where, state.get("erro") or "Veja o registro em Ajustes → Sobre.")
    return None


def aviso_preparo(state: dict, em_uso: str = "") -> dict | None:
    """v1.18.0 (A3): o fim da preparação da versão nova em segundo plano (`preparar.py`)."""
    versao = state.get("versao") or "a versão nova"
    where = "Atualização da MÊTIS"
    estado = state.get("estado")
    if estado == "pronta":
        uso = f"Você usa a v{em_uso}. " if em_uso else ""
        return aviso(f"MÊTIS {versao} pronta", where, f"{uso}Montada e testada: entra sozinha quando ninguém estiver trabalhando ou ao abrir a MÊTIS.")
    if estado == "erro":
        return aviso(f"MÊTIS {versao} com erro", where, f"{state.get('erro') or 'A preparação parou.'} A versão em uso segue igual; o registro está em Ajustes → Sobre.")
    return None


def aviso_aplicar(state: dict) -> dict | None:
    """A4: o fim de uma troca de versão que a janela não viu (fechada): a volta para a anterior ou a parada no meio."""
    where = "Atualização da MÊTIS"
    para, de = state.get("para") or "a versão nova", state.get("de") or "a anterior"
    if state.get("estado") == "voltou":
        if state.get("voltar"):
            return aviso(f"A MÊTIS não voltou para a {para}", where, f"{state.get('erro') or 'O núcleo não respondeu.'} Segue a {de}.")
        return aviso(f"MÊTIS {para} não subiu: voltou para a {de}", where, f"{state.get('erro') or 'O núcleo novo não respondeu.'} A {para} fica com erro e não é aplicada de novo sozinha.")
    if state.get("estado") == "parou":
        return aviso(f"A troca para a {para} parou no meio", where, state.get("erro") or "Confira a versão em Ajustes → Sobre.")
    return None


def aviso_reaberta(quem: str, origin: str) -> dict:
    """A2: a conversa voltou depois de reiniciar o núcleo, mas o turno que estava no meio se perdeu."""
    quem = (quem or "").strip() or "O agente"
    return aviso(f"{quem} perdeu o turno do meio", origin or "Núcleo reiniciado",
                 "O núcleo reiniciou com ele trabalhando. A conversa voltou até o que ele gravou: confira e peça para continuar.")


def aviso_reabertas(quem: list[str]) -> dict:
    """A2: mais de uma conversa voltou sem o turno que estava no meio."""
    nomes = ", ".join(n for n in quem if n) or "os agentes"
    return aviso(f"{len(quem)} agentes perderam o turno do meio", "Núcleo reiniciado",
                 f"{nomes}: as conversas voltaram até o que eles gravaram. Confira e peça para continuar.")


def aviso_nao_reabertas(quem: list[str]) -> dict:
    """A2: sessões que não voltaram depois de reiniciar (pasta apagada, CLI fora do PATH)."""
    nomes = ", ".join(n for n in quem if n) or "algumas sessões"
    um = len(quem) == 1
    return aviso(f"{len(quem)} {'sessão não voltou' if um else 'sessões não voltaram'}", "Núcleo reiniciado",
                 f"{nomes}: veja o motivo no nucleo.log. A conversa continua no Histórico.")
