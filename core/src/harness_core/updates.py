"""Versão instalada da MÊTIS e atualização (v0.9.4).

A MÊTIS de uso é uma cópia de uma versão marcada (tag `v*`) do repositório em
`<home>/versoes/<tag>`, montada pelo `scripts/instalar.sh`: o app em /Applications roda o
núcleo dessa pasta. Atualizar é rodar o script de novo com a tag nova. Cada versão tem a
própria pasta, então o núcleo em uso nunca troca de arquivo enquanto roda; ele só passa
para a versão nova quando o Pedro o reinicia (a janela nova oferece).

A MÊTIS de desenvolvimento (`scripts/dev.sh`) não é instalada: roda do repositório, com os
dados em ~/.harness-dev, e não se atualiza sozinha.

**Repositório fixo (v1.17.0, tarefa c43ec0ce):** a versão nova é procurada só no repositório
principal (o `git rev-parse --git-common-dir`), nunca na worktree de onde o instalador rodou. O
caminho fica em `<home>/repositorio` (o `instalar.sh` grava) e a origem da cópia instalada é
apontada para ele. Uma cópia antiga cuja origem é uma worktree apagada se acha de novo pelos
projetos da MÊTIS (o repositório com o mesmo primeiro commit).
"""

from __future__ import annotations

import json
import re
import shlex
import subprocess
from pathlib import Path

from . import __version__

TAG = re.compile(r"^v(\d+)\.(\d+)\.(\d+)$")
# core/src/harness_core/updates.py → core/
CORE_DIR = Path(__file__).resolve().parents[2]
#: Onde a MÊTIS guarda o caminho do repositório principal (dentro da pasta de dados).
REPO_FILE = "repositorio"


def version_key(tag: str) -> tuple[int, int, int] | None:
    match = TAG.match(tag or "")
    return (int(match[1]), int(match[2]), int(match[3])) if match else None


def git(cwd: str | Path, *args: str, timeout: float = 20) -> str | None:
    """Saída do git, ou None se falhar (sem rede, pasta que não é repositório, tempo esgotado)."""
    try:
        done = subprocess.run(["git", "-C", str(cwd), *args], capture_output=True, text=True, timeout=timeout)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return done.stdout.strip() if done.returncode == 0 else None


def main_repo(path: str | Path | None) -> Path | None:
    """O repositório principal de uma pasta (a pasta dele mesmo, numa worktree), ou None."""
    if not path or not Path(path).is_dir():
        return None
    out = git(path, "rev-parse", "--path-format=absolute", "--git-common-dir", timeout=10)
    if not out:
        return None
    common = Path(out).resolve()
    # Num clone normal o comum é `<repo>/.git`; num repositório sem pasta de trabalho, ele mesmo.
    return common.parent if common.name == ".git" else common


def _root_commit(path: str | Path) -> str:
    return ((git(path, "rev-list", "--max-parents=0", "HEAD", timeout=10) or "").split() or [""])[0]


def remember_repo(home: Path, repo: str | Path, copy: Path | None = None) -> None:
    """Guarda o repositório principal e, numa cópia instalada, aponta a origem dela para ele."""
    try:
        target = home / REPO_FILE
        if not target.exists() or target.read_text(encoding="utf-8").strip() != str(repo):
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(f"{repo}\n", encoding="utf-8")
    except OSError:
        pass
    if copy is not None and git(copy, "remote", "get-url", "origin") != str(repo):
        git(copy, "remote", "set-url", "origin", str(repo))


def find_repo(home: Path, copy: Path) -> Path | None:
    """O repositório principal de uma cópia instalada: o guardado, o da origem dela (levado ao
    principal) ou, com a origem apagada, o projeto da MÊTIS que tem o mesmo primeiro commit."""
    try:
        stored = (home / REPO_FILE).read_text(encoding="utf-8").strip()
    except OSError:
        stored = ""
    found = main_repo(stored)
    if found is None:
        found = main_repo(git(copy, "remote", "get-url", "origin"))
    if found is None:
        root = _root_commit(copy)
        try:
            known = json.loads((home / "projects.json").read_text(encoding="utf-8"))
        except (OSError, ValueError):
            known = []
        for item in known if isinstance(known, list) else []:
            candidate = main_repo(item.get("path") if isinstance(item, dict) else None)
            if candidate is not None and root and _root_commit(candidate) == root:
                found = candidate
                break
    if found is not None:
        remember_repo(home, found, copy)
    return found


def install_info(home: Path, core_dir: Path = CORE_DIR) -> dict:
    """De onde roda este núcleo: uma versão instalada (`<home>/versoes/<tag>/core`) ou um repositório de trabalho.
    `repositorio` é sempre o repositório principal (v1.17.0), nunca uma worktree."""
    root = core_dir.resolve().parent
    installed = root.parent == (home / "versoes").resolve() and version_key(root.name) is not None
    if installed:
        found = find_repo(home, root)
    else:
        found = main_repo(root) if (root / ".git").exists() else None
    repo = str(found) if found is not None else None
    return {
        "versao": __version__,
        "instalada": installed,
        "tag": root.name if installed else None,
        "pasta": str(root),
        "repositorio": repo,
    }


def tags(repo: str | Path, fetch: bool = False) -> list[str]:
    """Tags de versão do repositório, da mais nova para a mais velha. `fetch` busca as do GitHub antes."""
    if fetch:
        git(repo, "fetch", "--quiet", "--tags", timeout=30)
    out = git(repo, "tag", "--list", "v*") or ""
    found = [t for t in out.split() if version_key(t)]
    return sorted(found, key=lambda t: version_key(t) or (0, 0, 0), reverse=True)


def check(home: Path, fetch: bool = True, core_dir: Path = CORE_DIR) -> dict:
    """A versão em uso e, na instalada, a versão nova que houver no repositório."""
    info = install_info(home, core_dir)
    available = tags(info["repositorio"], fetch=fetch) if info["repositorio"] else []
    current = version_key(info["tag"] or f"v{__version__}") or (0, 0, 0)
    newest = available[0] if available else None
    info["ultima"] = newest
    info["nova"] = newest if info["instalada"] and newest and (version_key(newest) or (0, 0, 0)) > current else None
    return info


def update_command(repo: str, tag: str) -> str:
    """O que o terminal de atualização roda: o instalar.sh da própria versão nova.

    O script vai para um arquivo temporário antes de rodar (lido pelo stdin, o npm ou o uv
    poderiam comer o resto dele)."""
    if not version_key(tag):
        raise ValueError(f"versão inválida: {tag}")
    r, t = shlex.quote(repo), shlex.quote(tag)
    return (
        f'f="$(mktemp -t metis-instalar)" && git -C {r} show {t}:scripts/instalar.sh > "$f" '
        f'&& METIS_REPO={r} sh "$f" {t}; rm -f "$f"'
    )
