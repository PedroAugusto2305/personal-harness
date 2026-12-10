"""A2: as conversas dos agentes voltam depois de reiniciar o núcleo (paliativo até o guardião, A5).

O núcleo é dono dos terminais (`pty_session.py`): reiniciar fecha todos. Antes de reiniciar, a
janela pede ao núcleo para guardar o que estava aberto (`POST /sistema/reabrir/guardar`) e ele
grava `<HARNESS_HOME>/reabrir.json`. O núcleo novo lê esse arquivo ao subir, apaga e reabre:

- **Claude e Codex:** a mesma conversa (`claude --resume <id>`, `codex resume <id>`) na mesma
  pasta, conta, agente, modelo, força e modo de permissão. Sem conversa no disco (o agente
  nunca recebeu mensagem), abre do zero no mesmo lugar.
- **Shell:** vazio, na mesma pasta (um agente "outra" roda de novo a CLI dele).
- **Mesmo id de sessão:** a janela guarda a divisão da tela e a ordem das abas pelo id, então a
  sessão que volta com o mesmo id cai na mesma aba e no mesmo painel, sem a janela remapear nada.
- **No meio de um turno:** o turno se perde (o processo morreu com o núcleo). A conversa volta
  parada no que a CLI gravou, nada é reenviado sozinho (refazer metade de uma ação pode repetir
  um efeito, como um commit ou uma mensagem) e o Pedro recebe um aviso para mandar seguir.

O arquivo vale por `MAX_AGE`: se o reinício falhou e o núcleo velho seguiu, o arquivo não reabre
conversas antigas no próximo dia. Desligar a MÊTIS de propósito (`/desligar`, `metis desligar`)
não guarda nada: na próxima abertura ela começa sem terminais, como antes.

Núcleo de antes desta versão não sabe guardar: aí a janela (que já é a nova) manda a lista do
`GET /sessions` do núcleo velho para o novo (`POST /sistema/reabrir`), e o novo acha a conversa
pela statusline (Claude) ou pela pasta e hora (Codex).
"""

from __future__ import annotations

import json
import os
import time
from pathlib import Path
from typing import Any

from .sessions import SESSION_ID_RE

FILE_NAME = "reabrir.json"
VERSION = 1
#: Quanto tempo o arquivo vale (o reinício pode tentar subir o núcleo 4 vezes, com o uv sync).
MAX_AGE = 10 * 60
KINDS = ("claude", "codex", "shell")
#: O que fica guardado de cada sessão.
FIELDS = ("id", "kind", "cwd", "title", "account", "tag", "agent", "modelo", "esforco", "permissao", "resume")


def path(home: Path) -> Path:
    return Path(home) / FILE_NAME


def entry(session: Any, resume: str | None) -> dict:
    """O que é preciso para reabrir uma sessão viva no mesmo lugar."""
    return {
        "id": session.id,
        "kind": session.kind,
        "cwd": session.cwd,
        "title": session.title,
        "account": session.account,
        "tag": session.tag,
        "agent": session.agent,
        "modelo": session.modelo,
        "esforco": session.esforco,
        "permissao": session.permissao,
        "resume": resume,
        "trabalhando": session.status == "working",
        "cols": session.pty.cols,
        "rows": session.pty.rows,
        "created_at": session.created_at,
    }


def _text(value: Any, limit: int = 4096) -> str | None:
    return value if isinstance(value, str) and value and len(value) <= limit else None


def _size(value: Any, default: int) -> int:
    return value if isinstance(value, int) and 10 <= value <= 1000 else default


def normalize(raw: Any) -> dict | None:
    """Uma entrada do arquivo ou da janela (a lista do núcleo velho), já conferida. Da janela vêm
    também a statusline e o `created_at`, que servem para achar a conversa (sem `resume`)."""
    if not isinstance(raw, dict) or raw.get("kind") not in KINDS or not _text(raw.get("cwd")):
        return None
    if raw.get("status") == "exited":
        return None  # o agente já tinha saído: não estava aberto
    out: dict[str, Any] = {key: _text(raw.get(key)) for key in FIELDS}
    if out["id"] and not SESSION_ID_RE.match(out["id"]):
        out["id"] = None  # id que não serve: volta com um novo (só perde o lugar na divisão)
    out["trabalhando"] = bool(raw.get("trabalhando")) or raw.get("status") == "working"
    out["cols"] = _size(raw.get("cols"), 120)
    out["rows"] = _size(raw.get("rows"), 32)
    created = raw.get("created_at")
    out["created_at"] = float(created) if isinstance(created, (int, float)) else 0.0
    line = raw.get("statusline")
    if "resume" not in raw and isinstance(line, dict):
        out["statusline"] = {"session_id": _text(line.get("session_id"), 200), "transcript": _text(line.get("transcript"))}
    out["sem_resume"] = "resume" not in raw  # veio da janela: a conversa ainda tem de ser achada
    return out


def save(home: Path, entries: list[dict], now: float | None = None) -> Path:
    """Grava o que reabrir (de uma vez, para o núcleo novo nunca ler pela metade)."""
    target = path(home)
    target.parent.mkdir(parents=True, exist_ok=True)
    data = {"versao": VERSION, "guardado_em": time.time() if now is None else now, "sessoes": entries}
    temp = target.with_suffix(".tmp")
    temp.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
    os.replace(temp, target)
    return target


def take(home: Path, now: float | None = None) -> list[dict]:
    """O que o núcleo anterior guardou, na ordem das abas; o arquivo é apagado ao ler (vale uma
    vez). Velho demais, estragado ou de outra versão: nada."""
    target = path(home)
    try:
        data = json.loads(target.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return []
    finally:
        try:
            target.unlink()
        except OSError:
            pass
    now = time.time() if now is None else now
    if not isinstance(data, dict) or data.get("versao") != VERSION:
        return []
    saved = data.get("guardado_em")
    if not isinstance(saved, (int, float)) or not 0 <= now - saved <= MAX_AGE:
        return []
    return ordered(data.get("sessoes"))


def ordered(raw: Any) -> list[dict]:
    """As entradas válidas, na ordem em que nasceram (a ordem das abas), sem id repetido."""
    if not isinstance(raw, list):
        return []
    seen: set[str] = set()
    out = []
    for item in raw:
        clean = normalize(item)
        if clean is None or (clean["id"] and clean["id"] in seen):
            continue
        if clean["id"]:
            seen.add(clean["id"])
        out.append(clean)
    return sorted(out, key=lambda e: e["created_at"])


def report(opened: list[dict], failed: list[dict]) -> dict:
    """O resumo da reabertura (vai para o log, a resposta da rota e o aviso)."""
    return {
        "reabertas": len(opened),
        "conversas": sum(1 for o in opened if o["como"] == "conversa"),
        "novas": sum(1 for o in opened if o["como"] == "nova"),
        "shells": sum(1 for o in opened if o["como"] == "shell"),
        "interrompidas": [o for o in opened if o.get("interrompida")],
        "sessoes": opened,
        "falhas": failed,
    }
