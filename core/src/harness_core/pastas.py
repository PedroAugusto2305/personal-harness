"""Pastas próprias da MÊTIS e a migração dos projetos que moravam na pasta antiga (v1.9.0).

Os projetos novos nascem em `~/metis/projetos` e as worktrees em `~/metis/worktrees/<repo>/<nome>`
(config.py). Até a v1.8.0 as duas coisas ficavam em `~/orca`, a pasta do app que a MÊTIS
substituiu; `metis projetos migrar` muda para as pastas novas o que ainda estiver lá:

- **Repositório** de um projeto da MÊTIS que mora em `~/orca/...` (fora de `workspaces`) vai para
  `<projetos>/<nome da pasta>`.
- **Worktree** em `~/orca/workspaces/<repo>/<nome>` de qualquer projeto da MÊTIS vai para
  `<worktrees>/<repo>/<nome>`. A que mora dentro do repositório (`.claude/worktrees`) vai junto
  com ele, e a que mora em outro lugar fica onde está.
- Depois de mover, `git worktree repair` refaz os vínculos do git nos dois sentidos, e os
  caminhos guardados são trocados: a lista de projetos, as tarefas da coluna Auto, o
  `diretorio:` das notas de projeto do Brain, a pasta e o texto dos agentes, das automações e
  das rotinas, o histórico das conversas do Claude (a pasta em `projects/`, que tem o caminho no
  nome) e a origem das versões instaladas da MÊTIS.
- O que mudou de lugar fica em `pastas-migradas.json`, para o uso dos modelos e a janela
  acharem pelo caminho novo o que foi gravado com o antigo.

Nada é apagado nem sobrescrito: destino que já existe é problema e o projeto fica onde está. A
migração não roda com o núcleo ligado (os terminais têm a pasta aberta) nem com outro programa
usando uma das pastas; e, se algo falha no meio de um projeto, o que já tinha mudado dele volta.
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import time
from dataclasses import dataclass, field
from pathlib import Path

from .gitops import parse_worktrees

#: A pasta antiga: os repositórios moravam nela (em `projects/` ou soltos) e as worktrees, em `workspaces/`.
LEGACY_ROOT = Path.home() / "orca"
LEGACY_WORKTREES = LEGACY_ROOT / "workspaces"
RECORD = "pastas-migradas.json"


class MigrationError(Exception):
    pass


@dataclass
class Move:
    source: Path
    target: Path


@dataclass
class ProjectMove:
    id: str
    name: str
    repo: Path
    #: Destino do repositório, ou None se ele fica onde está.
    repo_target: Path | None
    #: Worktrees que mudam de pasta por conta própria (as da pasta antiga de worktrees).
    worktrees: list[Move] = field(default_factory=list)
    #: Todas as worktrees ligadas (exceto a principal), com o caminho depois da migração: o repair precisa de todas.
    linked_after: list[Path] = field(default_factory=list)
    #: Pares antigo → novo de tudo o que muda de caminho (o repositório e cada worktree, também as de dentro dele).
    renamed: list[tuple[Path, Path]] = field(default_factory=list)

    @property
    def moves(self) -> list[Move]:
        first = [Move(self.repo, self.repo_target)] if self.repo_target else []
        return first + self.worktrees


@dataclass
class Plan:
    projects: list[ProjectMove]
    problems: list[str]

    @property
    def empty(self) -> bool:
        return not any(p.moves for p in self.projects)

    def mapping(self) -> dict[str, str]:
        return {str(old): str(new) for p in self.projects for old, new in p.renamed}


def _inside(path: Path, root: Path) -> bool:
    return path == root or root in path.parents


def _git(args: list[str], cwd: Path, timeout: int = 60) -> subprocess.CompletedProcess:
    return subprocess.run(["git", *args], cwd=str(cwd), capture_output=True, text=True, timeout=timeout)


def _worktrees(repo: Path) -> list[dict]:
    out = _git(["worktree", "list", "--porcelain"], repo)
    if out.returncode != 0:
        raise MigrationError((out.stderr or out.stdout).strip() or "git worktree list falhou")
    return parse_worktrees(out.stdout)


def build_plan(
    projects: list[dict],
    projects_root: Path,
    worktrees_root: Path,
    legacy_root: Path = LEGACY_ROOT,
    legacy_worktrees: Path = LEGACY_WORKTREES,
) -> Plan:
    """O que sai da pasta antiga e para onde vai. Não mexe em nada."""
    plan = Plan([], [])
    taken: set[Path] = set()
    for item in projects:
        repo = Path(item["path"]).expanduser()
        name = item.get("name") or repo.name
        if not repo.is_dir():
            plan.problems.append(f"{name}: a pasta {repo} não existe (o projeto fica como está)")
            continue
        repo_target: Path | None = None
        if _inside(repo, legacy_root) and not _inside(repo, legacy_worktrees):
            repo_target = projects_root / repo.name
            if repo_target.exists() or repo_target in taken:
                plan.problems.append(f"{name}: já existe {repo_target} (o projeto fica em {repo})")
                continue
        try:
            linked = [w for w in _worktrees(repo) if not w.get("main")]
        except (MigrationError, OSError, subprocess.TimeoutExpired) as exc:
            plan.problems.append(f"{name}: não deu para listar as worktrees ({exc})")
            continue
        move = ProjectMove(item["id"], name, repo, repo_target)
        if repo_target:
            move.renamed.append((repo, repo_target))
            taken.add(repo_target)
        for worktree in linked:
            path = Path(worktree["path"])
            if worktree.get("prunable") or not path.exists():
                plan.problems.append(f"{name}: a worktree {path} não existe mais (rode git worktree prune no projeto)")
                continue
            if _inside(path, legacy_worktrees):
                target = worktrees_root / path.relative_to(legacy_worktrees)
                if target.exists() or target in taken:
                    plan.problems.append(f"{name}: já existe {target} (a worktree fica em {path})")
                    move.linked_after.append(path)
                    continue
                taken.add(target)
                move.worktrees.append(Move(path, target))
                move.renamed.append((path, target))
                move.linked_after.append(target)
            elif repo_target and _inside(path, repo):
                after = repo_target / path.relative_to(repo)
                move.renamed.append((path, after))
                move.linked_after.append(after)
            else:
                move.linked_after.append(path)
        if move.moves:
            plan.projects.append(move)
    return plan


# --- quem está usando as pastas -------------------------------------------------------------


def busy_folders(roots: list[Path]) -> list[str]:
    """Programas com a pasta de trabalho dentro de uma das pastas (terminal, servidor, agente)."""
    try:
        out = subprocess.run(["lsof", "-a", "-d", "cwd", "-Fpcn"], capture_output=True, text=True, timeout=30).stdout
    except (OSError, subprocess.TimeoutExpired):
        return []
    found: list[str] = []
    pid = command = ""
    for line in out.splitlines():
        tag, value = line[:1], line[1:]
        if tag == "p":
            pid, command = value, ""
        elif tag == "c":
            command = value
        elif tag == "n" and pid != str(os.getpid()):
            cwd = Path(value)
            if any(_inside(cwd, root) for root in roots):
                found.append(f"{command or '?'} (pid {pid}) em {cwd}")
    return found


# --- caminhos guardados ---------------------------------------------------------------------


def translate(path: str, mapping: dict[str, str]) -> str:
    """O caminho depois da migração: troca o prefixo antigo mais longo que servir."""
    if not path or not mapping:
        return path
    best = ""
    for old in mapping:
        if (path == old or path.startswith(old.rstrip("/") + "/")) and len(old) > len(best):
            best = old
    return mapping[best] + path[len(best) :] if best else path


def _tilde(path: str) -> str:
    home = str(Path.home())
    return "~" + path[len(home) :] if path == home or path.startswith(home + "/") else path


def replace_in_text(text: str, mapping: dict[str, str]) -> str:
    """Troca nos textos os caminhos antigos, na forma absoluta e na com `~`, só em fronteira de caminho."""
    pairs: list[tuple[str, str]] = []
    for old, new in mapping.items():
        pairs.append((old, new))
        if _tilde(old) != old:
            pairs.append((_tilde(old), _tilde(new)))
    pairs.sort(key=lambda p: len(p[0]), reverse=True)
    pattern = re.compile("|".join(f"(?:{re.escape(old)})(?=[/\\s\"'`)\\],:;]|$)" for old, _ in pairs), re.M)
    lookup = dict(pairs)
    return pattern.sub(lambda m: lookup[m.group(0)], text) if pairs else text


def _rewrite_file(path: Path, change) -> bool:
    try:
        before = path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError):
        return False
    after = change(before)
    if after == before:
        return False
    tmp = path.with_name(path.name + ".migrando")
    tmp.write_text(after, encoding="utf-8")
    os.replace(tmp, path)
    return True


def _rewrite_json(path: Path, change) -> bool:
    if not path.is_file():
        return False
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return False
    if not change(data):
        return False
    tmp = path.with_name(path.name + ".migrando")
    tmp.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    os.replace(tmp, path)
    return True


def claude_folder_name(path: str) -> str:
    """O nome da pasta de histórico do Claude Code para uma pasta de trabalho."""
    return re.sub(r"[^A-Za-z0-9]", "-", path)


FRONTMATTER_DIR = re.compile(r'^(diretorio:[ \t]*)(["\']?)([^"\'\n]*)\2[ \t]*$', re.M)


def rewrite_brain(vault: Path, mapping: dict[str, str]) -> list[str]:
    """O `diretorio:` das notas de projeto (01-PROJETOS/*/*.md), na forma com `~` como já estava."""
    changed: list[str] = []
    root = vault / "01-PROJETOS"
    if not root.is_dir():
        return changed
    for note in sorted(root.glob("*/*.md")):

        def change(text: str) -> str:
            if not text.startswith("---"):
                return text
            end = text.find("\n---", 3)
            if end < 0:
                return text
            head = text[:end]

            def swap(m: re.Match) -> str:
                raw = m.group(3).strip()
                if not raw:
                    return m.group(0)
                moved = translate(str(Path(raw).expanduser()), mapping)
                if moved == str(Path(raw).expanduser()):
                    return m.group(0)
                shown = _tilde(moved) if raw.startswith("~") else moved
                return f'{m.group(1)}"{shown}"'

            return FRONTMATTER_DIR.sub(swap, head, count=1) + text[end:]

        if _rewrite_file(note, change):
            changed.append(str(note.relative_to(vault)))
    return changed


def rewrite_references(home: Path, vault: Path, mapping: dict[str, str], claude_homes: list[Path]) -> dict[str, list[str]]:
    """Troca nos dados da MÊTIS, no Brain e no histórico do Claude os caminhos que mudaram."""
    done: dict[str, list[str]] = {}

    def projects(data) -> bool:
        hit = False
        for item in data if isinstance(data, list) else []:
            new = translate(str(item.get("path", "")), mapping)
            if new != item.get("path"):
                item["path"], hit = new, True
        return hit

    if _rewrite_json(home / "projects.json", projects):
        done["projetos"] = ["projects.json"]

    def auto(data) -> bool:
        hit = False
        for item in (data.get("itens") if isinstance(data, dict) else None) or []:
            if isinstance(item, dict) and item.get("pasta"):
                new = translate(str(item["pasta"]), mapping)
                if new != item["pasta"]:
                    item["pasta"], hit = new, True
        return hit

    if _rewrite_json(home / "kanban-auto.json", auto):
        done["coluna Auto"] = ["kanban-auto.json"]

    def lotes(data) -> bool:
        """O lote guarda o repositório e a própria worktree, e cada tarefa dele a worktree dela."""
        hit = False
        for lote in (data.get("lotes") if isinstance(data, dict) else None) or []:
            if not isinstance(lote, dict):
                continue
            places = [(lote, "repo"), (lote, "pasta")] + [(t, "pasta") for t in lote.get("tarefas") or [] if isinstance(t, dict)]
            for holder, key in places:
                if holder.get(key):
                    new = translate(str(holder[key]), mapping)
                    if new != holder[key]:
                        holder[key], hit = new, True
        return hit

    if _rewrite_json(home / "kanban-lotes.json", lotes):
        done.setdefault("coluna Auto", []).append("kanban-lotes.json")

    texts = [*sorted((home / "agentes").glob("*.md")), *sorted((home / "rotinas").glob("*.md")), *sorted((home / "automacoes").rglob("*.yaml"))]
    changed = [str(p.relative_to(home)) for p in texts if _rewrite_file(p, lambda t: replace_in_text(t, mapping))]
    if changed:
        done["agentes, rotinas e automações"] = changed

    notes = rewrite_brain(vault, mapping)
    if notes:
        done["Brain"] = notes

    history: list[str] = []
    for claude_home in claude_homes:
        folder = claude_home / "projects"
        if not folder.is_dir():
            continue
        for old, new in mapping.items():
            source = folder / claude_folder_name(old)
            target = folder / claude_folder_name(new)
            if not source.is_dir():
                continue
            if not target.exists():
                source.rename(target)
            else:
                # Já há conversa na pasta nova: junta, sem sobrescrever nenhuma.
                for item in source.iterdir():
                    if not (target / item.name).exists():
                        item.rename(target / item.name)
                try:
                    source.rmdir()
                except OSError:
                    pass
            history.append(f"{claude_home.name}/projects/{target.name}")
    if history:
        done["conversas do Claude"] = history

    origins: list[str] = []
    for installed in sorted((home / "versoes").glob("*/")):
        out = _git(["remote", "get-url", "origin"], installed, timeout=10) if (installed / ".git").exists() else None
        if out is None or out.returncode != 0:
            continue
        url = out.stdout.strip()
        new = translate(url, mapping)
        if new != url and _git(["remote", "set-url", "origin", new], installed, timeout=10).returncode == 0:
            origins.append(installed.name)
    if origins:
        done["versões instaladas"] = origins
    return done


def load_record(home: Path) -> dict[str, str]:
    """O que já mudou de lugar, antigo → novo."""
    try:
        data = json.loads((home / RECORD).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    paths = data.get("caminhos") if isinstance(data, dict) else None
    return {str(k): str(v) for k, v in paths.items()} if isinstance(paths, dict) else {}


def save_record(home: Path, mapping: dict[str, str]) -> None:
    merged = {**load_record(home), **mapping}
    payload = {"atualizado": time.strftime("%Y-%m-%d %H:%M:%S"), "caminhos": merged}
    tmp = home / (RECORD + ".migrando")
    tmp.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    os.replace(tmp, home / RECORD)


# --- aplicar --------------------------------------------------------------------------------


def _move_project(project: ProjectMove) -> None:
    """Move o repositório e as worktrees e refaz os vínculos do git. Falhou: desfaz o que já mudou."""
    done: list[Move] = []
    try:
        for move in project.moves:
            move.target.parent.mkdir(parents=True, exist_ok=True)
            move.source.rename(move.target)
            done.append(move)
        repo = project.repo_target or project.repo
        _repair(repo, project.linked_after)
        alive = {os.path.realpath(w["path"]) for w in _worktrees(repo) if not w.get("prunable")}
        missing = [str(p) for p in project.linked_after if os.path.realpath(p) not in alive]
        if missing:
            raise MigrationError(f"o git não reconheceu depois de mover: {', '.join(missing)}")
    except BaseException:
        for move in reversed(done):
            try:
                move.target.rename(move.source)
            except OSError:
                pass
        if done:
            try:
                before = [old for old, _ in project.renamed if old != project.repo]
                _repair(project.repo, before)
            except (MigrationError, OSError, subprocess.TimeoutExpired):
                pass
        raise


def _repair(repo: Path, worktrees: list[Path]) -> None:
    out = _git(["worktree", "repair", *[str(p) for p in worktrees]], repo)
    if out.returncode != 0:
        raise MigrationError((out.stderr or out.stdout).strip() or "git worktree repair falhou")


def apply(
    plan: Plan,
    home: Path,
    vault: Path,
    claude_homes: list[Path],
    check_busy: bool = True,
) -> dict:
    """Executa o plano: projeto por projeto, depois os caminhos guardados. Devolve o relatório."""
    sources = [m.source for p in plan.projects for m in p.moves]
    if check_busy:
        busy = busy_folders(sources)
        if busy:
            raise MigrationError("feche antes o que está usando estas pastas:\n  " + "\n  ".join(busy))
    moved: list[ProjectMove] = []
    failed: list[str] = []
    for project in plan.projects:
        try:
            _move_project(project)
            moved.append(project)
        except (MigrationError, OSError, subprocess.TimeoutExpired) as exc:
            failed.append(f"{project.name}: {exc} (ficou onde estava)")
    mapping = {str(old): str(new) for p in moved for old, new in p.renamed}
    references = rewrite_references(home, vault, mapping, claude_homes) if mapping else {}
    if mapping:
        save_record(home, mapping)
    return {"movidos": [p.name for p in moved], "falhas": failed, "caminhos": mapping, "atualizados": references, "recriar": stale_envs(mapping.values())}


def stale_envs(folders) -> list[str]:
    """Ambientes Python (`.venv`) nas pastas que mudaram: os scripts deles guardam o caminho antigo
    na primeira linha e param de rodar até o ambiente ser recriado (`uv sync --reinstall`)."""
    found: set[str] = set()
    for folder in folders:
        root = Path(folder)
        for cfg in [*root.glob(".venv/pyvenv.cfg"), *root.glob("*/.venv/pyvenv.cfg")]:
            found.add(str(cfg.parent.parent))
    return sorted(found)
