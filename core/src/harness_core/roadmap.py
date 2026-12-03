"""v1.10.0: o roadmap de cada projeto e a criação de projeto pela aba Projetos.

Regras (decididas na tarefa 806ad96e, 2026-12-03):

- O roadmap mora numa nota própria na pasta do projeto no Brain,
  `01-PROJETOS/<Projeto>/Roadmap de <Projeto>.md` (`tipo: roadmap`, `projeto: "[[<Projeto>]]"`).
  A nota do projeto já passa de mil linhas nos projetos grandes; o roadmap separado fica fácil de
  ler no Obsidian e de entregar inteiro a um agente. O nome leva o projeto porque o Obsidian liga
  pelo título, e um "Roadmap.md" em cada pasta faria todos os links ambíguos.
- Quatro seções, uma por `## `: Anotações, Documentação, Próximos passos e Ideias, cada uma em
  Markdown livre. Gravar troca só a seção pedida (relendo a nota, como o kanban), então o que o
  Pedro escreveu no Obsidian em outra seção, ou numa seção a mais, fica como está.
- O kanban do projeto continua sendo a seção "Próximas ações" da nota do projeto: o roadmap não
  muda o kanban, só aponta para ele. A nota do projeto ganha o link do roadmap em "Recursos".
- Projeto que já existe não muda nada até alguém escrever no roadmap: a nota nasce no primeiro
  gravar (ou no "Criar roadmap").
- Projeto novo pela aba Projetos: a pasta e a nota pelo modelo do vault (`_templates/T-projeto.md`),
  com o objetivo, o estágio, a pasta do código (opcional) e o roadmap já ligados; o kanban é a
  seção "Próximas ações", que nasce vazia.
- Agentes da aba (primeira versão): o gerente de projetos (transforma próximos passos e ideias em
  tarefas do kanban, e só lança as que o Pedro aprovar) e o arquiteto de sistemas (escreve a
  seção Documentação com o desenho do sistema e as decisões em aberto). Qual agente da galeria faz
  cada papel fica nos Ajustes (`projetos_agentes`); o pedido vai para a barra de entrada para o
  Pedro revisar antes de mandar.
"""

from __future__ import annotations

import re
import threading
from datetime import date
from pathlib import Path
from typing import Callable

from .vault import PROJECTS_DIR, Vault, VaultError, add_to_section, iter_notes, set_frontmatter, split_frontmatter, write_atomic

#: (chave, título da seção na nota, o que vai nela). A ordem é a da nota e a da tela.
SECTIONS: tuple[tuple[str, str, str], ...] = (
    ("anotacoes", "📝 Anotações", "o que vale lembrar sobre o projeto: contexto, conversas, combinados"),
    ("documentacao", "📚 Documentação", "como o sistema é ou vai ser: arquitetura, dados, integrações, links de documentos"),
    ("proximos", "🧭 Próximos passos", "o que vem depois, em ordem; o que entra no kanban vira tarefa"),
    ("ideias", "💡 Ideias", "o que pode entrar um dia, sem compromisso"),
)
SECTION_KEYS = tuple(key for key, _, _ in SECTIONS)
#: Palavra que acha cada seção pelo título, sem depender do emoji (o Pedro pode trocar no Obsidian).
_SECTION_WORD = {"anotacoes": "anotac", "documentacao": "documenta", "proximos": "proximos passos", "ideias": "ideia"}
SECTION_MAX = 40_000

STAGES = ("ideia", "planejando", "construindo", "em-producao", "pausado")

#: Papéis dos agentes da aba (primeira versão), com o agente padrão da galeria de cada um.
ROLES: dict[str, dict[str, str]] = {
    "gerente": {
        "nome": "Gerente de projetos",
        "padrao": "gerente-de-projetos",
        "faz": "Lê o roadmap e propõe quais próximos passos e ideias viram tarefa no kanban; só lança as que você aprovar.",
    },
    "arquiteto": {
        "nome": "Arquiteto de sistemas",
        "padrao": "dedalo",
        "faz": "Lê o roadmap, a nota e o código e escreve a Documentação: o desenho do sistema e as decisões em aberto.",
    },
}

BAD_TITLE = re.compile(r'[\[\]#^|/\\:*?"<>]')
TITLE_MAX = 80
OBJECTIVE_MAX = 600
#: Quanto do objetivo a lista e o cabeçalho da aba mostram.
OBJECTIVE_SHOWN = 400
_HEADING2 = re.compile(r"^##\s")
_HEADING_TOP = re.compile(r"^(#{1,2})(\s)")


class RoadmapError(VaultError):
    pass


def fold(text: str) -> str:
    import unicodedata

    return "".join(c for c in unicodedata.normalize("NFKD", str(text).lower()) if not unicodedata.combining(c)).strip()


def roadmap_title(project: str) -> str:
    return f"Roadmap de {project}"


def clean_project_name(name: str) -> str:
    title = " ".join(BAD_TITLE.sub(" ", str(name or "")).split()).strip(" .")
    if not title:
        raise RoadmapError("o projeto precisa de um nome")
    if len(title) > TITLE_MAX:
        raise RoadmapError(f"nome de projeto longo demais (até {TITLE_MAX} caracteres)")
    return title


def _section_key(line: str) -> str | None:
    if not _HEADING2.match(line):
        return None
    words = fold(line[3:])
    return next((key for key, word in _SECTION_WORD.items() if word in words), None)


def _bounds(lines: list[str]) -> dict[str, tuple[int, int]]:
    """(linha do título, fim exclusivo) de cada seção conhecida; a primeira de cada tipo vale."""
    heads = [i for i, line in enumerate(lines) if _HEADING2.match(line)]
    out: dict[str, tuple[int, int]] = {}
    for n, i in enumerate(heads):
        key = _section_key(lines[i])
        if key and key not in out:
            out[key] = (i, heads[n + 1] if n + 1 < len(heads) else len(lines))
    return out


def _trim(lines: list[str]) -> str:
    while lines and not lines[0].strip():
        lines = lines[1:]
    while lines and not lines[-1].strip():
        lines = lines[:-1]
    return "\n".join(line.rstrip() for line in lines)


def _placeholder(text: str) -> bool:
    """Seção só com o comentário do modelo (`<!-- … -->`) conta como vazia."""
    return not re.sub(r"<!--.*?-->", "", text, flags=re.S).strip()


def parse_roadmap(text: str) -> dict[str, str]:
    """O texto de cada seção (sem o título); seção que falta ou só com o comentário do modelo vem vazia."""
    lines = text.replace("\r\n", "\n").split("\n")
    bounds = _bounds(lines)
    out = {}
    for key in SECTION_KEYS:
        if key in bounds:
            start, end = bounds[key]
            body = _trim(lines[start + 1 : end])
            out[key] = "" if _placeholder(body) else body
        else:
            out[key] = ""
    return out


def clean_section(content: str) -> str:
    """O texto como vai para a nota: sem `\\r`, sem espaços nas pontas, e título de nível 1 ou 2
    vira de nível 3 (um `## ` no meio abriria outra seção e cortaria esta ao meio)."""
    raw = str(content or "").replace("\r\n", "\n").replace("\r", "\n")
    if len(raw) > SECTION_MAX:
        raise RoadmapError(f"texto longo demais para uma seção (até {SECTION_MAX} caracteres)")
    lines = []
    fenced = False
    for line in raw.split("\n"):
        if line.lstrip().startswith(("```", "~~~")):
            fenced = not fenced
        lines.append(line if fenced else _HEADING_TOP.sub("###\\2", line))
    return _trim(lines)


def set_section(text: str, key: str, content: str) -> str:
    """Troca o corpo de uma seção do roadmap (a seção nasce no lugar da ordem, se faltar)."""
    if key not in SECTION_KEYS:
        raise RoadmapError(f"seção desconhecida: {key} (use {', '.join(SECTION_KEYS)})")
    nl = "\r\n" if "\r\n" in text else "\n"
    lines = text.replace("\r\n", "\n").split("\n")
    body = clean_section(content)
    block = ["", *(body.split("\n") if body else []), ""]
    bounds = _bounds(lines)
    if key in bounds:
        start, end = bounds[key]
        lines[start + 1 : end] = block
    else:
        heading = next(title for k, title, _ in SECTIONS if k == key)
        # Antes da primeira seção que vem depois desta na ordem; sem nenhuma, no fim.
        after = SECTION_KEYS[SECTION_KEYS.index(key) + 1 :]
        at = min((bounds[k][0] for k in after if k in bounds), default=None)
        if at is None:
            while lines and not lines[-1].strip():
                lines.pop()
            lines += ["", f"## {heading}", *block]
        else:
            lines[at:at] = [f"## {heading}", *block]
    out = nl.join(lines)
    return out if out.endswith(nl) else out + nl


def new_roadmap(project: str, today: str) -> str:
    parts = [
        "---",
        "tipo: roadmap",
        f'projeto: "[[{project}]]"',
        f"criado: {today}",
        f"atualizado: {today}",
        "tags: [roadmap]",
        "---",
        "",
        f"# 🗺️ {roadmap_title(project)}",
        "",
        f"> [!abstract] O caminho de [[{project}]]",
        "> Anotações, documentação, próximos passos e ideias do projeto. As tarefas moram no kanban, na seção",
        f"> *Próximas ações* de [[{project}]]; o que daqui virar tarefa vai para lá.",
        "",
    ]
    for _, title, hint in SECTIONS:
        parts += [f"## {title}", "", f"<!-- {hint} -->", ""]
    return "\n".join(parts)


# --- nota de projeto nova ------------------------------------------------------------------

FALLBACK_TEMPLATE = """---
tipo: projeto
status: ativo
area:
inicio: {{date:YYYY-MM-DD}}
prazo:
cliente:
diretorio:
workspace:
atualizado: {{date:YYYY-MM-DD}}
tags: []
---

# 🎯 {{title}}

> [!abstract] Objetivo
> <!-- Um projeto tem UM resultado definido. Qual é? -->

> [!success] Definição de pronto
> <!-- Como eu sei que acabou? -->

## 📊 Status

| Campo | Valor |
|---|---|
| Fase |  |
| Próximo marco |  |
| Bloqueios |  |

## ✅ Próximas ações

- [ ]

## 🧩 Contexto e decisões

<!-- Por que as coisas são como são. -->

## 🗂️ Notas do projeto

<!-- notas:inicio (gerado por brain.py, não editar à mão) -->
*Nenhuma nota ainda: cada decisão, incidente, entrega ou aprendizado registrado vira nota nesta pasta.*
<!-- notas:fim -->

## 📎 Recursos

-

## 📝 Log

### {{date:YYYY-MM-DD}}
-
"""


def _quote(value: str) -> str:
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def _short_home(path: str) -> str:
    home = str(Path.home())
    return "~" + path[len(home) :] if path == home or path.startswith(home + "/") else path


def new_project_note(template: str, title: str, today: str, *, objetivo: str = "", estagio: str = "", diretorio: str = "") -> str:
    text = re.sub(r"\{\{date(:[^}]*)?\}\}", today, template).replace("{{title}}", title)
    if estagio:
        text = set_frontmatter(text, "estagio", estagio)
    if diretorio:
        text = set_frontmatter(text, "diretorio", _quote(_short_home(diretorio)))
    lines = text.split("\n")
    if objetivo:
        # A linha do comentário logo abaixo do "[!abstract] Objetivo" vira o objetivo (uma linha por linha do texto).
        at = next((i for i, line in enumerate(lines) if "[!abstract]" in line and "objetivo" in fold(line)), None)
        filled = [f"> {line}" if line.strip() else ">" for line in objetivo.split("\n")]
        if at is not None and at + 1 < len(lines) and lines[at + 1].lstrip("> ").startswith("<!--"):
            lines[at + 1 : at + 2] = filled
        elif at is not None:
            lines[at + 1 : at + 1] = filled
    # O "- [ ] " vazio do modelo viraria um cartão sem título no kanban.
    lines = [line for line in lines if line.strip() not in ("- [ ]", "- [ ] ")]
    text = "\n".join(lines)
    text = add_to_section(text, "📎 Recursos", f"- 🗺️ [[{roadmap_title(title)}]]", before=("## 📝 Log",))
    text = add_to_section(text, "📝 Log", f"- Projeto criado pela aba Projetos da MÊTIS, com o [[{roadmap_title(title)}]] e o kanban em *Próximas ações*.")
    return text if text.endswith("\n") else text + "\n"


# --- loja ------------------------------------------------------------------------------------


class Roadmaps:
    def __init__(self, vault: Vault, today: Callable[[], date] = date.today) -> None:
        self.vault = vault
        self._today = today
        self._lock = threading.Lock()

    def _day(self) -> str:
        return self._today().isoformat()

    def path(self, name: str) -> Path:
        note = self.vault.project(name)
        return note.path.parent / f"{roadmap_title(note.name)}.md"

    def summary(self, name: str) -> dict:
        """Se o roadmap existe e quantas seções têm texto (para a lista da aba)."""
        path = self.path(name)
        if not path.is_file():
            return {"existe": False, "preenchidas": 0}
        try:
            sections = parse_roadmap(path.read_text(encoding="utf-8"))
        except OSError:
            return {"existe": True, "preenchidas": 0}
        return {"existe": True, "preenchidas": sum(1 for v in sections.values() if v)}

    def get(self, name: str) -> dict:
        note = self.vault.project(name)
        path = self.path(name)
        exists = path.is_file()
        text = path.read_text(encoding="utf-8") if exists else ""
        meta = split_frontmatter(text)[0] if exists else {}
        sections = parse_roadmap(text) if exists else {key: "" for key in SECTION_KEYS}
        return {
            "projeto": note.name,
            "titulo": roadmap_title(note.name),
            "caminho": self.vault.rel(path),
            "existe": exists,
            "atualizado": meta.get("atualizado", ""),
            "secoes": [{"chave": key, "titulo": title, "dica": hint, "texto": sections[key]} for key, title, hint in SECTIONS],
            "nota": self.vault.rel(note.path),
        }

    def _link_in_project(self, name: str) -> None:
        note = self.vault.project(name)
        text = note.path.read_text(encoding="utf-8")
        title = roadmap_title(note.name)
        if f"[[{title}" in text:
            return
        new = add_to_section(text, "📎 Recursos", f"- 🗺️ [[{title}]]", before=("## 📝 Log",))
        write_atomic(note.path, new if new.endswith("\n") else new + "\n")

    def ensure(self, name: str) -> dict:
        """Cria o roadmap (vazio) se ainda não existe e liga na nota do projeto."""
        with self._lock:
            self._ensure(name)
        return self.get(name)

    def _ensure(self, name: str) -> Path:
        note = self.vault.project(name)
        path = self.path(name)
        if not path.is_file():
            title = roadmap_title(note.name)
            other = next((p for p in iter_notes(self.vault.root) if p.stem.lower() == title.lower() and p != path), None)
            if other is not None:
                raise RoadmapError(f"já existe uma nota «{other.stem}» em {self.vault.rel(other)}; renomeie antes de criar o roadmap")
            write_atomic(path, new_roadmap(note.name, self._day()))
            self._link_in_project(note.name)
        return path

    def save_section(self, name: str, key: str, content: str) -> dict:
        if key not in SECTION_KEYS:
            raise RoadmapError(f"seção desconhecida: {key} (use {', '.join(SECTION_KEYS)})")
        clean_section(content)  # confere antes de criar a nota
        with self._lock:
            path = self._ensure(name)
            text = path.read_text(encoding="utf-8")
            text = set_section(text, key, content)
            text = set_frontmatter(text, "atualizado", self._day())
            write_atomic(path, text)
        return self.get(name)

    # --- projeto novo ------------------------------------------------------------------------

    def check_new(self, name: str) -> str:
        """O título limpo do projeto novo, se nada no Brain já usa o nome dele ou o do roadmap."""
        if not self.vault.available:
            raise RoadmapError("o Brain não está disponível (falta a pasta 01-PROJETOS)")
        title = clean_project_name(name)
        folder = self.vault.root / PROJECTS_DIR / title
        if folder.exists():
            raise RoadmapError(f"já existe um projeto «{title}» no Brain (escolha outro nome)")
        taken = {fold(title), fold(roadmap_title(title))}
        same = next((p for p in iter_notes(self.vault.root) if fold(p.stem) in taken), None)
        if same is not None:
            raise RoadmapError(f"já existe uma nota «{same.stem}» no Brain ({self.vault.rel(same)}): o título é o identificador, escolha outro nome")
        return title

    def create_project(self, name: str, *, objetivo: str = "", estagio: str = "ideia", diretorio: str = "") -> dict:
        if estagio and estagio not in STAGES:
            raise RoadmapError(f"estágio desconhecido: {estagio} (use {', '.join(STAGES)})")
        goal = "\n".join(" ".join(line.split()) for line in str(objetivo or "").strip().split("\n"))
        if len(goal) > OBJECTIVE_MAX:
            raise RoadmapError(f"objetivo longo demais (até {OBJECTIVE_MAX} caracteres)")
        with self._lock:
            title = self.check_new(name)
            template_file = self.vault.root / "_templates" / "T-projeto.md"
            try:
                template = template_file.read_text(encoding="utf-8") if template_file.is_file() else FALLBACK_TEMPLATE
            except OSError:
                template = FALLBACK_TEMPLATE
            if "tipo: projeto" not in template:
                template = FALLBACK_TEMPLATE
            today = self._day()
            folder = self.vault.root / PROJECTS_DIR / title
            folder.mkdir(parents=True)
            write_atomic(folder / f"{title}.md", new_project_note(template, title, today, objetivo=goal, estagio=estagio, diretorio=diretorio))
            write_atomic(folder / f"{roadmap_title(title)}.md", new_roadmap(title, today))
        return {"projeto": title, "nota": self.vault.rel(folder / f"{title}.md"), "roadmap": self.vault.rel(folder / f"{roadmap_title(title)}.md")}


def objective_of(body: str) -> str:
    """O objetivo da nota do projeto: o callout `[!abstract] Objetivo`, sem a fonte em itálico."""
    lines = body.split("\n")
    at = next((i for i, line in enumerate(lines) if "[!abstract]" in line and "objetivo" in fold(line)), None)
    if at is None:
        return ""
    out = []
    for line in lines[at + 1 :]:
        if not line.startswith(">"):
            break
        text = line.lstrip(">").strip()
        if text.startswith("*Fonte") or text.startswith("<!--"):
            continue
        out.append(text)
    text = " ".join(" ".join(out).split())
    if len(text) <= OBJECTIVE_SHOWN:
        return text
    return text[:OBJECTIVE_SHOWN].rsplit(" ", 1)[0].rstrip(",;:.") + "…"


# --- pedidos dos agentes ---------------------------------------------------------------------


def agent_prompt(role: str, project: str, roadmap_path: Path, note_path: Path, directory: str = "") -> str:
    if role not in ROLES:
        raise RoadmapError(f"papel desconhecido: {role} (use {', '.join(ROLES)})")
    head = [
        f"Pedido da aba Projetos da MÊTIS · projeto {project} · papel: {ROLES[role]['nome'].lower()}",
        "",
        f"Roadmap do projeto: {roadmap_path}",
        f"Nota do projeto (o kanban é a seção \"Próximas ações\"): {note_path}",
    ]
    if directory:
        head.append(f"Pasta do código: {directory}")
    if role == "gerente":
        body = [
            "",
            "O que fazer:",
            "1. Leia o roadmap (anotações, documentação, próximos passos e ideias) e as tarefas abertas do kanban (`metis tarefas` ou a ferramenta tarefas da central metis).",
            "2. Me proponha quais próximos passos e ideias viram tarefa no kanban, cada uma escrita no seu formato, e diga o que já está coberto por uma tarefa que existe.",
            "3. Só lance no kanban (tarefa_nova) as tarefas que eu aprovar nesta conversa. Depois, na seção \"Próximos passos\" do roadmap, marque o que virou tarefa com o nome dela.",
            "",
            "Não mexa nas tarefas que já existem nem nas outras seções do roadmap.",
        ]
    else:
        body = [
            "",
            "O que fazer:",
            "1. Leia o roadmap e a nota do projeto" + (", e veja o código da pasta" if directory else "") + ".",
            "2. Escreva ou atualize a seção \"Documentação\" do roadmap com o desenho do sistema: visão geral, componentes, dados, integrações, riscos e as decisões em aberto, com Mermaid onde um diagrama ajudar.",
            "3. Antes de propor uma decisão de arquitetura, consulte brain_conflitos. Não registre decisão no Brain sem o meu OK.",
            "",
            "Mexa só na seção Documentação (e em Ideias, se tiver sugestão). Não crie tarefa no kanban.",
        ]
    return "\n".join([*head, *body])
