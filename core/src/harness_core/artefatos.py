"""v1.15.0: cópia local dos artefatos que os agentes publicam, para o visualizador da MÊTIS.

O visualizador mostra o artefato dentro da própria tela, sem o claude.ai: o conteúdo vem do que o
agente mandou publicar, lido das conversas do Claude Code (os transcripts em
`<conta>/projects/**/*.jsonl`). Cada chamada do servidor de artefatos que deu certo vira cópia:

- `publish_version`: o HTML inteiro vem no próprio pedido (`content`);
- `publish_files`: os arquivos vêm do disco (`path` → `as`); o que já sumiu fica em `faltando`;
- `edit_version`: as trocas valem sobre a cópia; se uma não casa, a cópia fica `desatualizada`;
- `read_artifact` lido inteiro (sem offset e limit): o documento que o servidor devolveu.

A leitura é incremental (guarda até onde leu cada arquivo) e roda numa thread, porque a primeira
passada atravessa todos os transcripts. Tudo fica em `<HARNESS_HOME>/artefatos/`: o índice e uma
pasta por artefato. Cada artefato tem uma chave aleatória, que é o endereço público dos arquivos
dele (`/artefatos/ver/<chave>/…`): a página do artefato não recebe o token do núcleo.
"""

from __future__ import annotations

import json
import re
import secrets
import shutil
import threading
import time
from pathlib import Path
from typing import Callable, Iterable

TOOLS = ("publish_version", "publish_files", "edit_version", "read_artifact")
MARK = "claude-artifacts__"
#: Pedido sem resultado ainda: some depois de um dia (a conversa morreu no meio).
PENDING_TTL = 24 * 3600
LINK = re.compile(r"claude\.ai/(?:code/)?(?:public/)?artifacts?/([A-Za-z0-9_-]{6,})")
DOC_TAG = re.compile(r"<(untrusted-document-[0-9a-f]+)>")
TITLE = re.compile(r"<title[^>]*>(.*?)</title>", re.I | re.S)


def _link_id(url: str | None) -> str | None:
    match = LINK.search(url or "")
    return match.group(1) if match else None


def _text(content) -> str:
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return "\n".join(part.get("text", "") for part in content if isinstance(part, dict) and part.get("type") == "text")
    return ""


def _summary(text: str) -> dict:
    """O JSON do começo do resultado (os resultados do servidor de artefatos começam por ele)."""
    text = text.lstrip()
    if not text.startswith("{"):
        return {}
    try:
        value, _ = json.JSONDecoder().raw_decode(text)
    except ValueError:
        return {}
    return value if isinstance(value, dict) else {}


def _unwrap(value: str | None) -> str | None:
    """Tira a tag untrusted-document-… que o servidor põe em volta do título."""
    if not isinstance(value, str):
        return None
    return re.sub(r"</?untrusted-document-[0-9a-f]+>", "", value).strip() or None


def _document(text: str) -> str | None:
    """O documento que o read_artifact devolve: o último bloco entre as tags untrusted-document."""
    tags = DOC_TAG.findall(text)
    if not tags:
        return None
    name = tags[-1]
    close = text.rfind(f"</{name}>")
    open_at = text.rfind(f"<{name}>", 0, close)
    if close < 0 or open_at < 0:
        return None
    body = text[open_at + len(name) + 2 : close]
    return body[1:] if body.startswith("\n") else body


def _safe(rel: str) -> str | None:
    """Caminho relativo seguro dentro da pasta do artefato (nada de .., absoluto ou vazio)."""
    rel = (rel or "").replace("\\", "/").lstrip("/")
    parts = [p for p in rel.split("/") if p not in ("", ".")]
    if not parts or any(p == ".." for p in parts):
        return None
    return "/".join(parts)


class ArtifactStore:
    def __init__(self, home: Path, folders: Callable[[], Iterable[Path]]):
        self.root = home / "artefatos"
        self.folders = folders
        self.lock = threading.Lock()
        self.reading = False
        self.last_scan = 0.0
        self.state = self._load()

    # --- estado ---------------------------------------------------------------------------------
    def _load(self) -> dict:
        try:
            state = json.loads((self.root / "indice.json").read_text(encoding="utf-8"))
            if isinstance(state, dict):
                state.setdefault("lidos", {})
                state.setdefault("pendentes", {})
                state.setdefault("itens", {})
                return state
        except (OSError, ValueError):
            pass
        return {"lidos": {}, "pendentes": {}, "itens": {}}

    def _save(self) -> None:
        self.root.mkdir(parents=True, exist_ok=True)
        tmp = self.root / "indice.json.tmp"
        tmp.write_text(json.dumps(self.state, ensure_ascii=False), encoding="utf-8")
        tmp.replace(self.root / "indice.json")

    # --- leitura dos transcripts ------------------------------------------------------------------
    def scan(self) -> int:
        """Lê o que entrou nos transcripts desde a última vez. Devolve quantas cópias mudaram."""
        with self.lock:
            if self.reading:
                return 0
            self.reading = True
        changed = 0
        try:
            files: list[Path] = []
            for folder in self.folders():
                base = Path(folder) / "projects"
                if base.is_dir():
                    files.extend(base.rglob("*.jsonl"))
            for path in files:
                changed += self._scan_file(path)
            now = time.time()
            with self.lock:
                pending = self.state["pendentes"]
                for key in [k for k, v in pending.items() if now - v.get("em", now) > PENDING_TTL]:
                    del pending[key]
                self._save()
        finally:
            with self.lock:
                self.reading = False
                self.last_scan = time.time()
        return changed

    def _scan_file(self, path: Path) -> int:
        key = str(path)
        try:
            size = path.stat().st_size
        except OSError:
            return 0
        start = self.state["lidos"].get(key, 0)
        if size < start:
            start = 0  # arquivo trocado
        if size == start:
            return 0
        changed = 0
        try:
            with path.open("rb") as handle:
                handle.seek(start)
                data = handle.read(size - start)
        except OSError:
            return 0
        end = data.rfind(b"\n")
        if end < 0:
            return 0
        with self.lock:
            pending = self.state["pendentes"]
            for raw in data[: end + 1].splitlines():
                if not raw:
                    continue
                line = raw.decode("utf-8", errors="replace")
                interesting = MARK in line or (pending and '"tool_result"' in line and any(k in line for k in pending))
                if not interesting:
                    continue
                try:
                    row = json.loads(line)
                except ValueError:
                    continue
                changed += self._row(row, self._owner(path))
            self.state["lidos"][key] = start + end + 1
        return changed

    @staticmethod
    def _owner(path: Path) -> str:
        """O transcript da conversa principal: o de um subagente
        (`<sessão>/subagents/agent-….jsonl`) conta como o da sessão que o chamou."""
        if path.parent.name == "subagents":
            return str(path.parent.parent.with_suffix(".jsonl"))
        return str(path)

    def _row(self, row: dict, transcript: str = "") -> int:
        message = row.get("message") or {}
        content = message.get("content")
        if not isinstance(content, list):
            return 0
        changed = 0
        for block in content:
            if not isinstance(block, dict):
                continue
            if block.get("type") == "tool_use":
                name = str(block.get("name") or "")
                if MARK not in name:
                    continue
                tool = name.split("__")[-1]
                if tool in TOOLS and isinstance(block.get("input"), dict):
                    self.state["pendentes"][block.get("id")] = {
                        "ferramenta": tool,
                        "entrada": block["input"],
                        "cwd": row.get("cwd") or "",
                        "transcript": transcript,
                        "quando": row.get("timestamp") or "",
                        "em": time.time(),
                    }
            elif block.get("type") == "tool_result":
                call = self.state["pendentes"].pop(block.get("tool_use_id"), None)
                if call is None or block.get("is_error"):
                    continue
                try:
                    changed += 1 if self._apply(call, _text(block.get("content"))) else 0
                except OSError:
                    continue
        return changed

    # --- aplicar uma chamada que deu certo ------------------------------------------------------------
    def _item(self, summary: dict, call: dict) -> dict | None:
        """Acha (ou cria) o artefato pelo id do link ou pelo slug."""
        entrada = call["entrada"]
        url = summary.get("url") or ""
        link_id = _link_id(url) or _link_id(str(entrada.get("slug") or ""))
        slug = summary.get("slug") or entrada.get("slug") or ""
        if not isinstance(slug, str):
            slug = ""
        if "claude.ai" in slug:
            slug = ""
        items = self.state["itens"]
        found = None
        for item in items.values():
            if (link_id and item.get("id") == link_id) or (slug and slug in (item.get("slug"), item.get("id"))):
                found = item
                break
        if found is None:
            ident = link_id or slug
            if not ident:
                return None
            found = {
                "id": ident,
                "slug": slug if slug != ident else "",
                "url": url or (f"https://claude.ai/artifact/{ident}" if link_id else ""),
                "titulo": "",
                "chave": secrets.token_urlsafe(18),
                "arquivos": [],
                "faltando": [],
                "desatualizado": False,
                "cwd": call.get("cwd") or "",
                "origem": "",
                "versao": "",
                "atualizado": "",
                "entrada": "index.html",
                "transcript": "",
            }
            items[ident] = found
        if link_id and found["id"] != link_id:
            # Conhecido só pelo slug até aqui: passa a valer o id do link.
            items.pop(found["id"], None)
            old = self.root / found["id"]
            found["slug"] = found["slug"] or found["id"]
            found["id"] = link_id
            items[link_id] = found
            if old.is_dir() and not (self.root / link_id).exists():
                old.rename(self.root / link_id)
        if slug and not found.get("slug") and slug != found["id"]:
            found["slug"] = slug
        if url and not found.get("url"):
            found["url"] = url
        return found

    def _write(self, item: dict, rel: str, data: bytes) -> None:
        target = self.root / item["id"] / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
        if rel not in item["arquivos"]:
            item["arquivos"].append(rel)
        if rel in item["faltando"]:
            item["faltando"].remove(rel)

    def _apply(self, call: dict, result: str) -> bool:
        summary = _summary(result)
        tool = call["ferramenta"]
        entrada = call["entrada"]
        if tool == "read_artifact" and (entrada.get("offset") or entrada.get("limit") or summary.get("next_offset")):
            return False  # só um pedaço do documento
        item = self._item(summary, call)
        if item is None:
            return False
        title = _unwrap(summary.get("title")) or (entrada.get("title") if isinstance(entrada.get("title"), str) else None)
        if tool == "publish_version":
            html = entrada.get("content")
            if not isinstance(html, str):
                return False
            self._write(item, "index.html", html.encode("utf-8"))
            item["desatualizado"] = False
            item["origem"] = "publicado"
        elif tool == "publish_files":
            names = []
            for spec in entrada.get("files") or []:
                if not isinstance(spec, dict):
                    continue
                rel = _safe(str(spec.get("as") or ""))
                if not rel:
                    continue
                names.append(rel)
                source = Path(str(spec.get("path") or "")).expanduser()
                try:
                    self._write(item, rel, source.read_bytes())
                except OSError:
                    if rel not in item["faltando"]:
                        item["faltando"].append(rel)
            for rel in [_safe(str(r)) for r in entrada.get("remove") or []]:
                if rel:
                    self._forget(item, rel)
            if entrada.get("mode") == "replace":
                for rel in [r for r in item["arquivos"] + item["faltando"] if r not in names]:
                    self._forget(item, rel)
            item["origem"] = "publicado"
        elif tool == "edit_version":
            rel = _safe(str(entrada.get("path") or "index.html")) or "index.html"
            target = self.root / item["id"] / rel
            try:
                text = target.read_text(encoding="utf-8")
            except OSError:
                item["desatualizado"] = True
                return True
            for edit in entrada.get("edits") or []:
                old = edit.get("old_text") if isinstance(edit, dict) else None
                new = edit.get("new_text", "") if isinstance(edit, dict) else ""
                if not isinstance(old, str) or text.count(old) != 1:
                    item["desatualizado"] = True
                    return True
                text = text.replace(old, new if isinstance(new, str) else "", 1)
            if title and rel == "index.html":
                text = TITLE.sub(lambda m: m.group(0).replace(m.group(1), title), text, count=1)
            self._write(item, rel, text.encode("utf-8"))
        elif tool == "read_artifact":
            doc = _document(result)
            if doc is None:
                return False
            self._write(item, "index.html", doc.encode("utf-8"))
            item["desatualizado"] = False
            item["origem"] = item["origem"] or "lido"
        if not title:
            try:
                match = TITLE.search((self.root / item["id"] / "index.html").read_text(encoding="utf-8", errors="replace"))
                title = re.sub(r"\s+", " ", match.group(1)).strip() if match else None
            except OSError:
                title = None
        if title:
            item["titulo"] = title
        item["versao"] = summary.get("version") or item.get("versao") or ""
        item["atualizado"] = summary.get("updated_at") or call.get("quando") or item.get("atualizado") or ""
        if call.get("cwd") and not item.get("cwd"):
            item["cwd"] = call["cwd"]
        # A conversa que mexeu por último: a MÊTIS abre o artefato ao lado do terminal dela.
        if call.get("transcript") and call["ferramenta"] != "read_artifact":
            item["transcript"] = call["transcript"]
        item.setdefault("transcript", "")
        return True

    def _forget(self, item: dict, rel: str) -> None:
        for field in ("arquivos", "faltando"):
            if rel in item[field]:
                item[field].remove(rel)
        try:
            (self.root / item["id"] / rel).unlink()
        except OSError:
            pass

    # --- consulta ---------------------------------------------------------------------------------
    def list(self) -> list[dict]:
        with self.lock:
            items = [dict(item) for item in self.state["itens"].values()]
        items = [i for i in items if i["arquivos"] or i["faltando"]]
        for item in items:
            item["pronto"] = "index.html" in item["arquivos"]
            item.setdefault("transcript", "")
        items.sort(key=lambda i: i.get("atualizado") or "", reverse=True)
        return items

    def file(self, key: str, rel: str) -> Path | None:
        """O arquivo de um artefato pela chave pública (None se não existe ou sai da pasta)."""
        rel = _safe(rel) if rel else "index.html"
        if rel is None:
            return None
        with self.lock:
            item = next((i for i in self.state["itens"].values() if secrets.compare_digest(i.get("chave", ""), key)), None)
        if item is None:
            return None
        base = (self.root / item["id"]).resolve()
        target = (base / rel).resolve()
        if base not in target.parents or not target.is_file():
            return None
        return target

    def forget(self, ident: str) -> bool:
        """Tira a cópia (o artefato no claude.ai continua lá)."""
        with self.lock:
            item = self.state["itens"].pop(ident, None)
            if item is None:
                return False
            # Não volta na próxima leitura: os transcripts já lidos não são relidos.
            self._save()
        shutil.rmtree(self.root / ident, ignore_errors=True)
        return True
