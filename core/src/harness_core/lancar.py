"""Lançar uma versão nova da MÊTIS sem passos à mão (v1.17.0, tarefa c43ec0ce).

Plano em `docs/MIGRACAO-SWIFT.md`, seção 10.3, itens 1 e 2. `metis lancar` faz, nesta ordem, e o
fim do lote da coluna Auto no repositório da MÊTIS chama o mesmo, sozinho:

1. **Repositório principal:** acha o repositório pelo `git rev-parse --git-common-dir`, nunca a
   worktree de onde o comando rodou.
2. **Main por fast-forward:** busca o main do GitHub. Se ele andou e o daqui está atrás, o daqui
   anda por fast-forward; se os dois divergiram, para e pede o Pedro.
3. **Versão pelo SemVer**, a partir dos commits desde a última tag no main: `feat:` sobe a menor,
   `fix:`/`perf:`/`refactor:`/`revert:` a correção, `!` depois do tipo ou `BREAKING CHANGE` a
   maior. Só `docs:`, `test:`, `chore:`, `style:`, `ci:` e `build:` não lançam nada. Se uma
   tarefa já subiu a versão nos arquivos (acima da última tag), vale a maior das duas.
4. **Numa worktree temporária** no topo do main: escreve a versão nos arquivos (pyproject, uv.lock,
   package.json, package-lock.json, tauri.conf.json, Cargo.toml e Cargo.lock), a entrada do
   `CHANGELOG.md` (se ainda não houver uma para a versão), roda a suíte do núcleo (main verde) e
   faz o commit `chore: vX.Y.Z`. A pasta do main não muda enquanto isso.
5. **Main e tag:** o main anda por fast-forward até o commit da versão (na pasta dele, se estiver
   aberta e sem mudança nos mesmos arquivos) e a tag anotada `vX.Y.Z` nasce nele.
6. **Push** do main e da tag juntos (`--atomic`). Se o push falhar (sem rede, sem permissão, a
   proteção do GitHub) ou ficar para o Pedro (rodado de dentro de um terminal de agente), a versão
   fica **pronta para publicar**: a tag já está no repositório (a MÊTIS instalada já a enxerga) e
   o sino mostra "Publicar vX" com um botão, que faz só o push.

O estado do último lançamento fica em `<home>/lancamento.json` e o registro de cada um em
`<home>/lancamento/<versão>.log`. Um lançamento por vez (trava em `<home>/lancamento.lock`).
"""

from __future__ import annotations

import fcntl
import json
import os
import re
import shutil
import subprocess
import tempfile
import time
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import Callable

from .updates import TAG, main_repo, version_key

STATE_FILE = "lancamento.json"
LOCK_FILE = "lancamento.lock"
LOG_DIR = "lancamento"
BRANCH = "main"
REMOTE = "origin"

#: Estados: `lancando` (em andamento), `publicar` (pronta, falta o push), `publicada`, `erro`
#: (nada mudou no main nem nas tags) e `nada` (nenhum commit que peça versão nova).
ESTADOS = ("lancando", "publicar", "publicada", "erro", "nada")

#: O que confere que o main está verde, rodado na worktree temporária: a pasta e o comando.
DEFAULT_CHECKS: list[tuple[str, list[str]]] = [
    ("core", ["uv", "sync", "--frozen", "--quiet"]),
    ("core", ["uv", "run", "--frozen", "pytest", "-q", "-x", "-p", "no:cacheprovider"]),
]
CHECK_TIMEOUT = 30 * 60

COMMIT = re.compile(r"^(?P<tipo>[a-zA-Z]+)(?:\([^)]*\))?(?P<quebra>!)?:\s*(?P<texto>.+)$")
#: O commit de versão (de uma tarefa ou do próprio lançamento) não entra no CHANGELOG.
RELEASE_COMMIT = re.compile(r"^chore(?:\([^)]*\))?:\s*v\d+\.\d+\.\d+\b")
LEVEL_OF = {"feat": "menor", "fix": "correcao", "perf": "correcao", "refactor": "correcao", "revert": "correcao"}
#: Não pedem versão nova sozinhos.
QUIET = {"docs", "test", "tests", "chore", "style", "ci", "build", "merge"}


class LaunchError(RuntimeError):
    pass


@dataclass
class Commit:
    sha: str
    tipo: str
    texto: str
    quebra: bool = False


@dataclass
class Plan:
    """O que o lançamento vai fazer, antes de mexer em nada (`metis lancar --simular`)."""

    repo: str
    anterior: str
    versao: str
    nivel: str
    commits: list[Commit] = field(default_factory=list)
    #: a versão que já estava nos arquivos do main
    arquivos: str = ""
    entrada: str = ""
    titulo: str = ""

    def to_dict(self) -> dict:
        data = asdict(self)
        data["commits"] = [f"{c.tipo}: {c.texto}" for c in self.commits]
        return data


# --- git ----------------------------------------------------------------------------------


def _env() -> dict:
    """O git e os testes sem nada da sessão da MÊTIS (dados, token, sessão) e sem perguntar senha."""
    env = {k: v for k, v in os.environ.items() if not k.startswith(("HARNESS_", "METIS_")) and k != "VIRTUAL_ENV"}
    env["GIT_TERMINAL_PROMPT"] = "0"
    return env


def git(cwd: str | Path, *args: str, timeout: float = 60, check: bool = True) -> str:
    try:
        done = subprocess.run(["git", "-C", str(cwd), *args], capture_output=True, text=True, timeout=timeout, env=_env())
    except subprocess.TimeoutExpired as exc:
        raise LaunchError(f"git {args[0]} demorou demais") from exc
    if check and done.returncode != 0:
        raise LaunchError((done.stderr or done.stdout).strip() or f"git {' '.join(args)} falhou")
    return done.stdout.strip()


def _ok(cwd: str | Path, *args: str, timeout: float = 60) -> bool:
    try:
        return subprocess.run(["git", "-C", str(cwd), *args], capture_output=True, timeout=timeout, env=_env()).returncode == 0
    except subprocess.TimeoutExpired:
        return False


def _holder(repo: Path, branch: str) -> Path | None:
    """A pasta (do repositório ou de uma worktree) que está com o branch aberto."""
    out = git(repo, "worktree", "list", "--porcelain")
    path = None
    for line in out.splitlines():
        if line.startswith("worktree "):
            path = Path(line[len("worktree ") :])
        elif line == f"branch refs/heads/{branch}" and path is not None:
            return path
    return None


def _advance(repo: Path, branch: str, tip: str) -> None:
    """O branch anda por fast-forward até `tip`: na pasta que o tem aberto, ou só a referência."""
    old = git(repo, "rev-parse", "--verify", f"refs/heads/{branch}")
    if old == tip:
        return
    if not _ok(repo, "merge-base", "--is-ancestor", old, tip):
        raise LaunchError(f"o {branch} não anda por fast-forward até {tip[:8]}")
    holder = _holder(repo, branch)
    if holder is None:
        git(repo, "update-ref", f"refs/heads/{branch}", tip, old)
        return
    try:
        git(holder, "merge", "--ff-only", "--quiet", tip)
    except LaunchError as exc:
        raise LaunchError(f"o {branch} não andou na pasta {holder}: {exc}. Guarde a mudança sem commit dela e lance de novo") from exc


# --- versão -------------------------------------------------------------------------------


def parse_commit(sha: str, subject: str, body: str = "") -> Commit:
    match = COMMIT.match(subject.strip())
    if not match:
        return Commit(sha, "", subject.strip(), "BREAKING CHANGE" in body)
    return Commit(sha, match["tipo"].lower(), match["texto"].strip(), bool(match["quebra"]) or "BREAKING CHANGE" in body)


def level(commits: list[Commit]) -> str | None:
    """`maior`, `menor`, `correcao` ou None (nada pede versão nova)."""
    found = None
    for c in commits:
        if c.quebra:
            return "maior"
        if RELEASE_COMMIT.match(f"{c.tipo}: {c.texto}"):
            continue
        step = LEVEL_OF.get(c.tipo) or (None if c.tipo in QUIET else "correcao")
        if step == "menor" or (step == "correcao" and found is None):
            found = step
    return found


def bump(tag: str, step: str) -> str:
    major, minor, patch = version_key(tag) or (0, 0, 0)
    if step == "maior":
        return f"v{major + 1}.0.0"
    if step == "menor":
        return f"v{major}.{minor + 1}.0"
    return f"v{major}.{minor}.{patch + 1}"


def last_tag(repo: Path, ref: str) -> str:
    """A maior tag `v*` que já está dentro do branch."""
    out = git(repo, "tag", "--merged", ref, "--list", "v*")
    found = [t for t in out.split() if version_key(t)]
    return max(found, key=lambda t: version_key(t) or (0, 0, 0)) if found else ""


def commits_since(repo: Path, since: str, ref: str) -> list[Commit]:
    span = f"{since}..{ref}" if since else ref
    out = git(repo, "log", "--no-merges", "--reverse", "--format=%H%x1f%s%x1f%b%x1e", span)
    commits = []
    for record in out.split("\x1e"):
        parts = record.strip("\n").split("\x1f")
        if len(parts) >= 2 and parts[0].strip():
            commits.append(parse_commit(parts[0].strip(), parts[1], parts[2] if len(parts) > 2 else ""))
    return commits


def file_version(repo: Path, ref: str) -> str:
    """A versão escrita no `core/pyproject.toml` do branch (vazia se não houver)."""
    text = git(repo, "show", f"{ref}:core/pyproject.toml", check=False)
    match = re.search(r'(?m)^version\s*=\s*"([^"]+)"', text)
    return f"v{match[1]}" if match and TAG.match(f"v{match[1]}") else ""


# --- CHANGELOG ----------------------------------------------------------------------------


def _clean(text: str) -> str:
    """O texto do commit sem a versão no fim ("… (v1.16.0)")."""
    return re.sub(r"\s*\(v\d+\.\d+\.\d+\)\s*$", "", text).strip()


def _plural(n: int, one: str, many: str) -> str:
    return f"{n} {one if n == 1 else many}"


def changelog_entry(versao: str, anterior: str, commits: list[Commit], origem: str = "mao") -> tuple[str, str]:
    """A entrada do CHANGELOG.md (e o título dela), no jeito das outras: título curto e itens."""
    useful = [c for c in commits if not RELEASE_COMMIT.match(f"{c.tipo}: {c.texto}")]
    feats = [c for c in useful if c.tipo == "feat"]
    fixes = [c for c in useful if c.tipo in ("fix", "revert")]
    inside = [c for c in useful if c.tipo in ("perf", "refactor")]
    other = [c for c in useful if not c.tipo]
    if len(feats) == 1:
        title = _clean(feats[0].texto)
    elif feats:
        title = _plural(len(feats), "novidade", "novidades") + (f" e {_plural(len(fixes), 'correção', 'correções')}" if fixes else "")
    elif len(fixes) == 1:
        title = _clean(fixes[0].texto)
    elif fixes:
        title = _plural(len(fixes), "correção", "correções")
    else:
        title = "melhorias por dentro"
    how = "no fim de um lote da coluna Auto" if origem == "lote" else "pelo `metis lancar`"
    since = f"desde a {anterior}" if anterior else "do começo"
    lines = [f"## {versao} · {title}", "", f"Lançada {how}, com os commits {since}.", ""]
    for name, group in (("Novidades", feats), ("Correções", fixes), ("Por dentro", inside), ("Outras mudanças", other)):
        if not group:
            continue
        if len(group) == 1:
            lines.append(f"- **{name}:** {_clean(group[0].texto)}.".replace("..", "."))
        else:
            lines.append(f"- **{name}:**")
            lines.extend(f"  - {_clean(c.texto)}" for c in group)
    if not any((feats, fixes, inside, other)):
        lines.append("- Nenhuma mudança além da versão.")
    return "\n".join(lines) + "\n", title


def add_changelog(text: str, versao: str, entry: str) -> str | None:
    """O CHANGELOG com a entrada antes da primeira versão; None se a versão já tiver entrada."""
    if re.search(rf"(?m)^##\s+{re.escape(versao)}\b", text):
        return None
    match = re.search(r"(?m)^## v", text)
    if match is None:
        return text.rstrip("\n") + "\n\n" + entry
    return text[: match.start()] + entry + "\n" + text[match.start() :]


# --- arquivos de versão -------------------------------------------------------------------


def _sub(path: Path, pattern: str, new: str, count: int = 1) -> bool:
    if not path.exists():
        return False
    text = path.read_text(encoding="utf-8")
    out, n = re.subn(pattern, lambda m: f"{m[1]}{new}{m[2]}", text, count=count)
    if n and out != text:
        path.write_text(out, encoding="utf-8")
    return bool(n)


def write_version(root: Path, versao: str) -> list[str]:
    """Escreve a versão (sem o `v`) em todos os arquivos que a guardam; devolve os que mudaram."""
    number = versao.lstrip("v")
    targets = [
        ("core/pyproject.toml", r'(?m)(^version\s*=\s*")[^"]+(")', 1),
        ("core/uv.lock", r'(name = "harness-core"\nversion = ")[^"]+(")', 1),
        ("app/package.json", r'("version":\s*")[^"]+(")', 1),
        # A versão do pacote e a de packages."" são as duas primeiras do arquivo.
        ("app/package-lock.json", r'("version":\s*")[^"]+(")', 2),
        ("app/src-tauri/tauri.conf.json", r'("version":\s*")[^"]+(")', 1),
        ("app/src-tauri/Cargo.toml", r'(?ms)(^\[package\].*?^version\s*=\s*")[^"]+(")', 1),
        ("app/src-tauri/Cargo.lock", r'(name = "harness"\nversion = ")[^"]+(")', 1),
    ]
    before = {name: (root / name).read_text(encoding="utf-8") for name, _, _ in targets if (root / name).exists()}
    for name, pattern, count in targets:
        _sub(root / name, pattern, number, count)
    lock = root / "app/package-lock.json"
    if lock.exists():
        data = json.loads(lock.read_text(encoding="utf-8"))
        if data.get("version") != number or data.get("packages", {}).get("", {}).get("version", number) != number:
            raise LaunchError("o app/package-lock.json não ficou com a versão nova nos dois lugares")
    return [name for name, text in before.items() if (root / name).read_text(encoding="utf-8") != text]


# --- estado -------------------------------------------------------------------------------


def state_path(home: Path) -> Path:
    return home / STATE_FILE


def read_state(home: Path) -> dict:
    try:
        data = json.loads(state_path(home).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def _write_state(home: Path, state: dict) -> None:
    home.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=".lancamento-", suffix=".tmp", dir=home)
    with os.fdopen(fd, "w", encoding="utf-8") as handle:
        json.dump(state, handle, ensure_ascii=False, indent=2)
    os.replace(tmp, state_path(home))


class _Lock:
    def __init__(self, home: Path) -> None:
        home.mkdir(parents=True, exist_ok=True)
        self.handle = open(home / LOCK_FILE, "w")  # noqa: SIM115 - fica aberto enquanto a trava vale

    def __enter__(self) -> "_Lock":
        try:
            fcntl.flock(self.handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError as exc:
            self.handle.close()
            raise LaunchError("já há um lançamento da MÊTIS rodando: espere ele terminar") from exc
        return self

    def __exit__(self, *_exc) -> None:
        fcntl.flock(self.handle, fcntl.LOCK_UN)
        self.handle.close()


def running(home: Path) -> bool:
    """Um lançamento está rodando agora (em qualquer processo)?"""
    try:
        with _Lock(home):
            return False
    except LaunchError:
        return True


# --- o lançamento -------------------------------------------------------------------------


Step = Callable[[dict], None]


def plan(path: str | Path, *, versao: str = "", origem: str = "mao", branch: str = BRANCH) -> Plan | None:
    """A versão e a entrada do CHANGELOG que o lançamento faria agora (None: nada a lançar)."""
    repo = main_repo(path)
    if repo is None:
        raise LaunchError(f"não é um repositório git: {path}")
    if not _ok(repo, "rev-parse", "--verify", f"refs/heads/{branch}"):
        raise LaunchError(f"o repositório {repo} não tem o branch {branch}")
    anterior = last_tag(repo, branch)
    commits = commits_since(repo, anterior, branch)
    in_files = file_version(repo, branch)
    step = level(commits)
    if versao:
        if not version_key(versao):
            raise LaunchError(f"versão inválida: {versao} (use vMAIOR.MENOR.CORREÇÃO)")
        chosen, step = versao, "pedida"
    else:
        candidates = []
        if step:
            candidates.append(bump(anterior or "v0.0.0", step))
        if in_files and (version_key(in_files) or (0, 0, 0)) > (version_key(anterior) or (0, 0, 0)):
            candidates.append(in_files)
            step = step or "arquivos"
        if not candidates:
            return None
        chosen = max(candidates, key=lambda t: version_key(t) or (0, 0, 0))
    if anterior and (version_key(chosen) or (0, 0, 0)) <= (version_key(anterior) or (0, 0, 0)):
        raise LaunchError(f"a {chosen} não é maior que a última versão ({anterior})")
    if _ok(repo, "rev-parse", "-q", "--verify", f"refs/tags/{chosen}"):
        raise LaunchError(f"a tag {chosen} já existe no repositório")
    entry, title = changelog_entry(chosen, anterior, commits, origem)
    return Plan(str(repo), anterior, chosen, step or "", commits, in_files, entry, title)


def _sync_remote(repo: Path, branch: str, log: Callable[[str], None]) -> str:
    """Traz o main do GitHub: o daqui anda por fast-forward se estiver atrás. Devolve um aviso
    (vazio se deu certo) quando não deu para buscar; diverge vira erro."""
    if not _ok(repo, "remote", "get-url", REMOTE):
        return "o repositório não tem origin: a versão fica só aqui"
    if not _ok(repo, "fetch", "--quiet", REMOTE, f"refs/heads/{branch}:refs/remotes/{REMOTE}/{branch}", timeout=60):
        log(f"não deu para buscar o {branch} do {REMOTE} (sem rede?): sigo com o daqui")
        return f"não deu para buscar o {branch} do {REMOTE}"
    remote = f"refs/remotes/{REMOTE}/{branch}"
    local = git(repo, "rev-parse", f"refs/heads/{branch}")
    there = git(repo, "rev-parse", remote)
    if local == there or _ok(repo, "merge-base", "--is-ancestor", there, local):
        return ""
    if _ok(repo, "merge-base", "--is-ancestor", local, there):
        log(f"o {branch} do {REMOTE} andou: o daqui vai junto por fast-forward ({local[:8]} → {there[:8]})")
        _advance(repo, branch, there)
        return ""
    raise LaunchError(f"o {branch} daqui e o do {REMOTE} divergiram: junte os dois à mão e lance de novo")


def _run_checks(root: Path, checks: list[tuple[str, list[str]]], log: Callable[[str], None]) -> None:
    for folder, command in checks:
        where = root / folder
        if not where.is_dir():
            log(f"pulando {' '.join(command)}: a pasta {folder} não existe nesta versão")
            continue
        log(f"$ (cd {folder} && {' '.join(command)})")
        try:
            done = subprocess.run(command, cwd=where, capture_output=True, text=True, timeout=CHECK_TIMEOUT, env=_env())
        except FileNotFoundError as exc:
            raise LaunchError(f"falta o {command[0]} no PATH para conferir o main") from exc
        except subprocess.TimeoutExpired as exc:
            raise LaunchError(f"{' '.join(command)} passou de {CHECK_TIMEOUT // 60} min") from exc
        output = (done.stdout + done.stderr).strip()
        if output:
            log(output[-20000:])
        if done.returncode != 0:
            tail = " ".join(output.splitlines()[-1:]) or f"saída {done.returncode}"
            raise LaunchError(f"o main não está verde: {' '.join(command)} falhou ({tail[:200]})")


def push(repo: str | Path, versao: str, branch: str = BRANCH, timeout: float = 120) -> str:
    """Manda o main e a tag ao GitHub juntos. Devolve o erro (vazio se foi)."""
    try:
        git(repo, "push", "--atomic", "--quiet", REMOTE, f"refs/heads/{branch}:refs/heads/{branch}", f"refs/tags/{versao}:refs/tags/{versao}", timeout=timeout)
    except LaunchError as exc:
        return str(exc).strip() or "o push falhou"
    return ""


def launch(
    path: str | Path,
    home: Path,
    *,
    versao: str = "",
    origem: str = "mao",
    do_push: bool = True,
    checks: list[tuple[str, list[str]]] | None = None,
    on_step: Step | None = None,
    branch: str = BRANCH,
) -> dict:
    """Lança a versão nova e devolve o estado final (também gravado em `<home>/lancamento.json`).
    Erro antes da tag deixa o main e as tags como estavam (só o main do GitHub pode ter vindo)."""
    checks = DEFAULT_CHECKS if checks is None else checks
    with _Lock(home):
        state: dict = {"estado": "lancando", "passo": "começando", "versao": "", "origem": origem, "inicio": time.time(), "fim": 0.0,
                       "repo": "", "commit": "", "anterior": "", "titulo": "", "erro": "", "push_erro": "", "log": ""}  # fmt: skip
        logs = home / LOG_DIR
        logs.mkdir(parents=True, exist_ok=True)
        log_path = logs / "atual.log"
        log_file = open(log_path, "w", encoding="utf-8")  # noqa: SIM115

        def log(text: str) -> None:
            log_file.write(text.rstrip("\n") + "\n")
            log_file.flush()

        def step(text: str, **extra) -> None:
            state.update(extra, passo=text)
            log(f"· {text}")
            _write_state(home, state)
            if on_step is not None:
                try:
                    on_step(dict(state))
                except Exception:  # noqa: BLE001 - avisar a janela nunca para o lançamento
                    pass

        tmp: Path | None = None
        repo: Path | None = None
        try:
            repo = main_repo(path)
            if repo is None:
                raise LaunchError(f"não é um repositório git: {path}")
            step("conferindo o main", repo=str(repo))
            if not _ok(repo, "rev-parse", "--verify", f"refs/heads/{branch}"):
                raise LaunchError(f"o repositório não tem o branch {branch}")
            offline = _sync_remote(repo, branch, log)
            found = plan(repo, versao=versao, origem=origem, branch=branch)
            if found is None:
                last = last_tag(repo, branch)
                step("nada a lançar", estado="nada", anterior=last, fim=time.time(),
                     erro=f"nenhum commit novo que peça versão (feat, fix…) desde a {last or 'primeira versão'}")  # fmt: skip
                return state  # o mesmo dicionário: o `finally` ainda acrescenta o registro
            state.update(versao=found.versao, anterior=found.anterior, titulo=found.titulo)
            step(f"preparando a {found.versao} (era {found.anterior or 'nenhuma'})")
            tip = git(repo, "rev-parse", f"refs/heads/{branch}")
            tmp = Path(tempfile.mkdtemp(prefix=f"lancar-{found.versao}-", dir=logs))
            git(repo, "worktree", "add", "--quiet", "--detach", str(tmp), tip)
            changed = write_version(tmp, found.versao)
            changelog = tmp / "CHANGELOG.md"
            if changelog.exists():
                text = add_changelog(changelog.read_text(encoding="utf-8"), found.versao, found.entrada)
                if text is not None:
                    changelog.write_text(text, encoding="utf-8")
                    changed.append("CHANGELOG.md")
            if checks:
                step(f"conferindo que o main está verde (testes da {found.versao})")
                _run_checks(tmp, checks, log)
            release = tip
            if changed:
                git(tmp, "add", "--", *changed)
                git(tmp, "commit", "--quiet", "--no-verify", "-m", f"chore: {found.versao}, {found.titulo}\n\nLançada pelo metis lancar.")
                release = git(tmp, "rev-parse", "HEAD")
            step(f"levando o {branch} à {found.versao} por fast-forward")
            _advance(repo, branch, release)
            git(repo, "tag", "-a", found.versao, "-m", f"MÊTIS {found.versao} · {found.titulo}", release)
            state.update(commit=release)
            if not do_push:
                step(f"{found.versao} pronta: falta publicar", estado="publicar", fim=time.time(),
                     push_erro="o push ficou para você: aperte Publicar no sino ou rode `metis lancar --publicar`")  # fmt: skip
                return state  # o mesmo dicionário: o `finally` ainda acrescenta o registro
            step(f"publicando a {found.versao} (push do {branch} e da tag)")
            failed = push(repo, found.versao, branch)
            if failed:
                why = f"{offline}; {failed}" if offline else failed
                step(f"{found.versao} pronta: o push não foi", estado="publicar", fim=time.time(), push_erro=why)
            else:
                step(f"{found.versao} publicada", estado="publicada", fim=time.time())
            return state  # o mesmo dicionário: o `finally` ainda acrescenta o registro
        except LaunchError as exc:
            step("parou", estado="erro", erro=str(exc), fim=time.time())
            return state  # o mesmo dicionário: o `finally` ainda acrescenta o registro
        except Exception as exc:  # noqa: BLE001 - o estado nunca fica preso em "lancando"
            step("parou", estado="erro", erro=f"erro inesperado: {exc}", fim=time.time())
            return state
        finally:
            if tmp is not None and repo is not None:
                git(repo, "worktree", "remove", "--force", str(tmp), check=False)
                shutil.rmtree(tmp, ignore_errors=True)
            log_file.close()
            final = logs / f"{state.get('versao') or 'sem-versao'}.log"
            try:
                os.replace(log_path, final)
                state["log"] = str(final)
                _write_state(home, state)
            except OSError:
                pass


def publish(home: Path, on_step: Step | None = None) -> dict:
    """O botão "Publicar vX": só o push do main e da tag que o lançamento deixou prontos."""
    with _Lock(home):
        state = read_state(home)
        if state.get("estado") != "publicar" or not state.get("versao") or not state.get("repo"):
            raise LaunchError("não há versão esperando para publicar")
        failed = push(state["repo"], state["versao"])
        if failed:
            state.update(push_erro=failed, fim=time.time(), passo=f"{state['versao']} pronta: o push não foi")
        else:
            state.update(estado="publicada", push_erro="", fim=time.time(), passo=f"{state['versao']} publicada")
        _write_state(home, state)
    if on_step is not None:
        try:
            on_step(dict(state))
        except Exception:  # noqa: BLE001
            pass
    return state


def recover(home: Path) -> dict | None:
    """O núcleo reiniciou (ou caiu) no meio de um lançamento: fecha o que ficou preso em "lancando".

    Junção da A1 com a A2 (lote a0138050): o lançamento do fim do lote roda numa thread do núcleo
    (a suíte leva minutos) e a A2 fez do reinício do núcleo uma coisa de rotina. A thread morre com
    o núcleo velho; sem isto o estado ficaria em "lancando" para sempre, sem aviso, e a worktree
    temporária ficaria largada. O núcleo novo chama ao subir:
    - com a tag já criada, a versão está pronta: vira "publicar" (o botão Publicar vX faz o push;
      se ele já tinha ido, o push só confirma);
    - antes da tag, vira "erro" com o passo onde parou, para rodar `metis lancar` de novo.
    None quando não há o que fechar (nenhum preso, ou um `metis lancar` de verdade rodando)."""
    state = read_state(home)
    if state.get("estado") != "lancando" or running(home):
        return None
    logs = home / LOG_DIR
    repo = main_repo(state.get("repo") or "")
    for leftover in sorted(logs.glob("lancar-*")) if logs.is_dir() else []:
        if not leftover.is_dir():
            continue
        if repo is not None:
            git(repo, "worktree", "remove", "--force", str(leftover), check=False)
        shutil.rmtree(leftover, ignore_errors=True)
    if repo is not None:
        git(repo, "worktree", "prune", check=False)
    versao = state.get("versao") or ""
    passo = state.get("passo") or "começando"
    tagged = bool(repo is not None and versao and _ok(repo, "rev-parse", "--verify", "--quiet", f"refs/tags/{versao}"))
    if tagged:
        commit = git(repo, "rev-list", "-n", "1", versao, check=False)
        state.update(estado="publicar", commit=state.get("commit") or commit, fim=time.time(), passo=f"{versao} pronta: falta publicar",
                     push_erro="o núcleo da MÊTIS reiniciou antes de confirmar o push: aperte Publicar no sino ou rode `metis lancar --publicar`")  # fmt: skip
    else:
        state.update(estado="erro", fim=time.time(), passo="parou",
                     erro=f"o núcleo da MÊTIS reiniciou no meio do lançamento{f' da {versao}' if versao else ''} ({passo}). Rode `metis lancar` de novo.")  # fmt: skip
    current = logs / "atual.log"
    if current.exists():
        final = logs / f"{versao or 'sem-versao'}.log"
        try:
            with current.open("a", encoding="utf-8") as handle:
                handle.write(f"· o núcleo reiniciou no meio do lançamento; fechado como {state['estado']}\n")
            os.replace(current, final)
            state["log"] = str(final)
        except OSError:
            pass
    _write_state(home, state)
    return state


def is_metis_repo(path: str | Path | None, metis_repo: str | Path | None) -> bool:
    """O repositório de `path` é o da MÊTIS (o fim de lote só lança a MÊTIS, não outros projetos)?"""
    a, b = main_repo(path), main_repo(metis_repo)
    return a is not None and b is not None and a == b
