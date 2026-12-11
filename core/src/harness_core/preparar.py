"""Preparar a versão nova da MÊTIS em segundo plano, com teste rápido (v1.18.0, A3, tarefa 3d50fc95).

Plano em `docs/MIGRACAO-SWIFT.md`, seção 10.3, item 3. Antes, o build da versão (uv sync, npm ci e
3 a 4 minutos de Rust no Mac Intel) acontecia na frente do Pedro, na hora de atualizar. Agora a
MÊTIS instalada, quando vê uma tag mais nova que a dela no repositório principal:

1. **Monta** a cópia em `<home>/versoes/<tag>` com o `instalar.sh --preparar` da própria versão
   nova (ela sabe se montar), com prioridade baixa (`nice` e, no Mac, `taskpolicy -b`). O app
   pronto fica em `<cópia>/.pronta/MÊTIS.app`; o app instalado e a versão em uso não mudam.
2. **Testa rápido:** sobe o núcleo novo, pelo executável do `.venv` da cópia, numa porta à parte e
   com tudo de mentira (HOME, pasta de dados, Brain, pastas de projeto e o `.claude.json` numa pasta
   temporária, `METIS_TESTE_RAPIDO=1` desliga o agendador). Nenhuma rotina, automação ou tarefa da
   coluna Auto roda em dobro: ele não enxerga as de verdade. Confere `/health` (com a versão certa)
   e `/sessions` (com o token) e derruba o núcleo de teste.
3. **Marca** a versão como `pronta` (grava `<cópia>/.pronta/testada` com o commit, que a instalação
   normal usa para pular o build) ou `com erro` (o estado `erro`, com o log em
   `<home>/preparo/<tag>.log`). Versão com erro não é oferecida nem tentada de novo sozinha: o
   `metis preparar` (ou o botão em Ajustes → Sobre) tenta de novo.

Quando: logo ao subir o núcleo, logo depois de um lançamento (`metis lancar` ou o fim do lote) e
a cada `INTERVALO` (2 h). O estado fica em `<home>/preparo.json`. Uma preparação por vez (trava em
`<home>/preparo.lock`; o `instalar.sh` tem a dele, `versoes/.montando`, que vale também para a
instalação feita à mão). A MÊTIS de desenvolvimento não prepara nada.
"""

from __future__ import annotations

import contextlib
import fcntl
import json
import os
import re
import secrets
import shlex
import shutil
import signal
import socket
import subprocess
import tempfile
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Callable

from .updates import version_key

STATE_FILE = "preparo.json"
LOCK_FILE = "preparo.lock"
LOG_DIR = "preparo"
READY_DIR = ".pronta"
APP_NAME = "MÊTIS.app"
#: F1: o app em Swift (`mac/`), montado na mesma cópia quando o Mac tem o Swift. É opcional: sem ele,
#: ou com o build dele falhando, a versão fica pronta do mesmo jeito (só o app de hoje é obrigatório).
NATIVE_NAME = "MÊTIS nativa.app"

#: Estados de uma versão: `preparando` (montando ou testando), `pronta` e `erro` ("com erro").
ESTADOS = ("preparando", "pronta", "erro")
#: De quanto em quanto tempo o núcleo procura tag nova (além de ao subir e depois de lançar).
INTERVALO = 2 * 3600
#: A montagem roda com prioridade baixa: no Intel, com o Rust do zero, passa fácil dos 10 min.
BUILD_TIMEOUT = 90 * 60
#: Quanto o núcleo novo tem para responder no teste rápido.
SMOKE_TIMEOUT = 90.0
#: O `instalar.sh --preparar` sai com 75 quando outra montagem está rodando: fica para depois.
TEMPFAIL = 75

ANSI = re.compile(r"\x1b\[[0-9;]*m")

Step = Callable[[dict], None]


class PrepError(RuntimeError):
    pass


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
    fd, tmp = tempfile.mkstemp(prefix=".preparo-", suffix=".tmp", dir=home)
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
            raise PrepError("já há uma preparação da MÊTIS rodando: espere ela terminar") from exc
        return self

    def __exit__(self, *_exc) -> None:
        fcntl.flock(self.handle, fcntl.LOCK_UN)
        self.handle.close()


def running(home: Path) -> bool:
    """Uma preparação está rodando agora (em qualquer processo)?"""
    try:
        with _Lock(home):
            return False
    except PrepError:
        return True


def copy_dir(home: Path, tag: str) -> Path:
    return home / "versoes" / tag


def ready_app(home: Path, tag: str) -> Path | None:
    """O app pronto da versão, se ela foi preparada e passou no teste rápido no commit da cópia."""
    copy = copy_dir(home, tag)
    ready = copy / READY_DIR
    try:
        commit = (ready / "commit").read_text(encoding="utf-8").strip()
        tested = (ready / "testada").read_text(encoding="utf-8").strip()
    except OSError:
        return None
    head = _git(copy, "rev-parse", "HEAD")
    return ready / APP_NAME if commit and commit == tested == head and (ready / APP_NAME).is_dir() else None


def ready_native(home: Path, tag: str) -> Path | None:
    """F1: o app nativo pronto da versão, quando a versão está pronta e o build do Swift saiu."""
    app = ready_app(home, tag)
    native = app.parent / NATIVE_NAME if app is not None else None
    return native if native is not None and native.is_dir() else None


def recover(home: Path) -> dict | None:
    """O núcleo reiniciou no meio de uma preparação (a thread morreu com ele): o estado preso em
    "preparando" volta a ser procurado na próxima rodada. None quando não há o que fechar."""
    state = read_state(home)
    if state.get("estado") != "preparando" or running(home):
        return None
    try:
        state_path(home).unlink()
    except OSError:
        pass
    return state


def for_tag(home: Path, tag: str | None) -> dict | None:
    """O estado da preparação de uma versão (None se a última preparação foi de outra)."""
    state = read_state(home)
    return state if tag and state.get("versao") == tag else None


# --- montar e testar ------------------------------------------------------------------------


def _git(cwd: str | Path, *args: str) -> str:
    try:
        done = subprocess.run(["git", "-C", str(cwd), *args], capture_output=True, text=True, timeout=20)
    except (OSError, subprocess.TimeoutExpired):
        return ""
    return done.stdout.strip() if done.returncode == 0 else ""


def low_priority() -> list[str]:
    """O prefixo que põe a montagem em prioridade baixa: CPU com `nice` e, no Mac, CPU e disco na
    faixa de segundo plano (`taskpolicy -b`), para o Pedro não sentir o build enquanto trabalha."""
    prefix = ["nice", "-n", "19"] if shutil.which("nice") else []
    if shutil.which("taskpolicy"):
        prefix += ["taskpolicy", "-b"]
    return prefix


def build_command(repo: str | Path, tag: str) -> list[str]:
    """Roda o `instalar.sh --preparar` da versão nova, tirado do repositório principal (como o
    `metis atualizar`: o script vai a um arquivo temporário antes, para o npm e o uv não comerem
    o resto dele pelo stdin)."""
    if not version_key(tag):
        raise PrepError(f"versão inválida: {tag}")
    r, t = shlex.quote(str(repo)), shlex.quote(tag)
    script = (
        f'f="$(mktemp -t metis-preparar)" && git -C {r} show {t}:scripts/instalar.sh > "$f" '
        f'&& METIS_REPO={r} sh "$f" --preparar {t}; s=$?; rm -f "$f"; exit $s'
    )
    return [*low_priority(), "sh", "-c", script]


def _free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as probe:
        probe.bind(("127.0.0.1", 0))
        return probe.getsockname()[1]


def _get(url: str, token: str = "", timeout: float = 2.0, method: str = "GET") -> tuple[int, object]:
    request = urllib.request.Request(url, headers={"X-Harness-Token": token} if token else {}, method=method)
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:  # noqa: S310 - só 127.0.0.1
            body = response.read().decode("utf-8", "replace")
            return response.status, json.loads(body) if body else None
    except urllib.error.HTTPError as exc:
        return exc.code, None
    except (OSError, ValueError):
        return 0, None


#: Variáveis do ambiente do núcleo em uso que o de teste não pode herdar (apontariam para os dados,
#: o Brain, as contas e a janela de verdade).
_PRIVATE = ("HARNESS_", "METIS_", "BRAIN_", "CLAUDE_CONFIG_DIR", "CODEX_HOME", "MAESTRI_")


def _stop(proc: subprocess.Popen) -> None:
    """Derruba o grupo de processos (SIGTERM, e SIGKILL se não sair em 10 s)."""
    if proc.poll() is not None:
        return
    try:
        os.killpg(proc.pid, signal.SIGTERM)
        proc.wait(timeout=10)
    except (OSError, subprocess.TimeoutExpired):
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except OSError:
            pass
        proc.wait(timeout=5)


def _guardians_of(home: Path) -> list[int]:
    """Os guardiões dos terminais (A5) que servem a pasta de dados `home`, pela linha de comando."""
    try:
        out = subprocess.run(["ps", "-axww", "-o", "pid=,command="], capture_output=True, text=True, timeout=10).stdout
    except (OSError, subprocess.SubprocessError):
        return []
    found = []
    for line in out.splitlines():
        pid, _, command = line.strip().partition(" ")
        flag = f"--home {home}"
        served = f"{flag} " in command or command.endswith(flag)  # não a de uma pasta de nome parecido
        if "harness_core.guardiao" in command and served and pid.isdigit():
            found.append(int(pid))
    return found


def _stop_guardians(home: Path, log: Callable[[str], None]) -> None:
    """Lote 611bbfa2 (A3 × A5): o núcleo de teste sobe o guardião dos terminais da pasta temporária,
    numa sessão própria (o `killpg` não chega nele) e feito para sobreviver ao núcleo. O fim pelo
    `/desligar?terminais=fechar` já o fecha; o que sobrar (núcleo que não respondeu, morto no SIGKILL)
    sai aqui, para não ficar um guardião largado numa pasta apagada."""
    pids = _guardians_of(home)
    if pids:
        log(f"· teste rápido: o guardião de teste ficou de pé depois do núcleo; derrubado ({', '.join(map(str, pids))})")
    for pid in pids:
        with contextlib.suppress(OSError):
            os.kill(pid, signal.SIGTERM)
    deadline = time.monotonic() + 5
    while pids and time.monotonic() < deadline:
        time.sleep(0.1)
        pids = [pid for pid in pids if _alive(pid)]
    for pid in pids:
        with contextlib.suppress(OSError):
            os.kill(pid, signal.SIGKILL)
    try:
        from .guardiao import socket_path
    except ImportError:
        return
    with contextlib.suppress(OSError):
        socket_path(home).unlink()  # o do /tmp, quando o caminho da pasta é comprido; o da pasta sai com ela


def _alive(pid: int) -> bool:
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except OSError:
        return True
    # Zumbi de um filho nosso conta como fora: não segura terminal nenhum.
    with contextlib.suppress(ChildProcessError, OSError):
        if os.waitpid(pid, os.WNOHANG)[0] == pid:
            return False
    return True


def smoke_test(copy: Path, tag: str, log: Callable[[str], None], timeout: float = SMOKE_TIMEOUT) -> None:
    """Sobe o núcleo da cópia isolado de tudo e confere se ele responde. Erro vira PrepError."""
    exe = copy / "core" / ".venv" / "bin" / "harness-core"
    if not os.access(exe, os.X_OK):
        raise PrepError(f"a cópia não tem o núcleo montado ({exe})")
    expected = tag.removeprefix("v")
    tmp = Path(tempfile.mkdtemp(prefix="metis-teste-rapido-"))
    casa = tmp / "casa"
    dados = casa / ".harness"
    for folder in (dados, tmp / "Brain", tmp / "worktrees", tmp / "projetos", tmp / "perfis"):
        folder.mkdir(parents=True, exist_ok=True)
    port, token = _free_port(), secrets.token_urlsafe(24)
    env = {key: value for key, value in os.environ.items() if not key.startswith(_PRIVATE)}
    env.update({
        "HOME": str(casa),
        "HARNESS_HOME": str(dados),
        "HARNESS_MAIN_HOME": str(dados),
        "HARNESS_PROFILES_DIR": str(tmp / "perfis"),
        "HARNESS_PORT": str(port),
        "HARNESS_TOKEN": token,
        "HARNESS_PARENT_PID": str(os.getpid()),  # se quem testa morrer, o núcleo de teste sai junto
        "HARNESS_WORKTREES_DIR": str(tmp / "worktrees"),
        "HARNESS_PROJECTS_DIR": str(tmp / "projetos"),
        "HARNESS_CLAUDE_JSON": str(casa / ".claude.json"),
        "BRAIN_VAULT": str(tmp / "Brain"),
        "METIS_TESTE_RAPIDO": "1",
    })  # fmt: skip
    output = tmp / "nucleo.log"
    url = f"http://127.0.0.1:{port}"
    log(f"· teste rápido: núcleo da {tag} em {url}, com dados numa pasta temporária")
    proc: subprocess.Popen | None = None
    try:
        with output.open("w", encoding="utf-8") as sink:
            proc = subprocess.Popen([str(exe)], cwd=tmp, env=env, stdin=subprocess.DEVNULL, stdout=sink, stderr=subprocess.STDOUT, start_new_session=True)
        deadline = time.monotonic() + timeout
        health = None
        while time.monotonic() < deadline:
            if proc.poll() is not None:
                raise PrepError(f"o núcleo da {tag} saiu (código {proc.returncode}) antes de responder")
            status, body = _get(f"{url}/health")
            if status == 200 and isinstance(body, dict):
                health = body
                break
            time.sleep(0.5)
        if health is None:
            raise PrepError(f"o núcleo da {tag} não respondeu em {int(timeout)} s")
        if not health.get("ok") or health.get("version") != expected:
            raise PrepError(f"o núcleo da {tag} respondeu errado no /health: {json.dumps(health, ensure_ascii=False)[:200]}")
        status, sessions = _get(f"{url}/sessions", token, timeout=10)
        if status != 200 or not isinstance(sessions, list):
            raise PrepError(f"o núcleo da {tag} subiu, mas o /sessions respondeu {status or 'nada'}")
        log(f"· teste rápido: o núcleo da {tag} respondeu (/health e /sessions)")
        status, guardian = _get(f"{url}/sistema/guardiao", token, timeout=10)
        if status == 200 and isinstance(guardian, dict):
            ligado = guardian.get("ativo") and guardian.get("ligado")
            log(f"· teste rápido: guardião dos terminais {'ligado' if ligado else 'fora (os terminais abririam no núcleo)'}")
    finally:
        if proc is not None:
            # Desligar de vez (A5): fecha os terminais e o guardião de teste. SIGTERM sozinho seria
            # um reinício, e o guardião ficaria vivo esperando o núcleo seguinte.
            if proc.poll() is None and _get(f"{url}/desligar?terminais=fechar", token, timeout=5, method="POST")[0] == 202:
                with contextlib.suppress(subprocess.TimeoutExpired):
                    proc.wait(timeout=15)
            _stop(proc)
        _stop_guardians(dados, log)
        try:
            text = output.read_text(encoding="utf-8", errors="replace").strip()
        except OSError:
            text = ""
        if text:
            log("--- saída do núcleo de teste ---")
            log(text[-20000:])
        shutil.rmtree(tmp, ignore_errors=True)


def prepare(
    home: Path,
    repo: str | Path,
    tag: str,
    *,
    command: list[str] | None = None,
    smoke: Callable[[Path, str, Callable[[str], None]], None] | None = None,
    on_step: Step | None = None,
    timeout: float = BUILD_TIMEOUT,
) -> dict | None:
    """Monta e testa a versão; devolve o estado final (também em `<home>/preparo.json`).
    None quando outra montagem estava rodando (o `instalar.sh` saiu com 75): o estado anterior fica."""
    if not version_key(tag):
        raise PrepError(f"versão inválida: {tag}")
    smoke = smoke_test if smoke is None else smoke
    with _Lock(home):
        before = read_state(home)
        copy = copy_dir(home, tag)
        logs = home / LOG_DIR
        logs.mkdir(parents=True, exist_ok=True)
        log_path = logs / f"{tag}.log"
        state: dict = {"versao": tag, "estado": "preparando", "passo": "começando", "inicio": time.time(), "fim": 0.0,
                       "erro": "", "log": str(log_path), "pasta": str(copy), "commit": "", "app": ""}  # fmt: skip
        log_file = open(log_path, "w", encoding="utf-8")  # noqa: SIM115

        def log(text: str) -> None:
            log_file.write(text.rstrip("\n") + "\n")
            log_file.flush()

        def step(text: str, **extra) -> None:
            state.update(extra, passo=text)
            _write_state(home, state)
            if on_step is not None:
                try:
                    on_step(dict(state))
                except Exception:  # noqa: BLE001 - avisar a janela nunca para a preparação
                    pass

        try:
            step(f"montando a {tag} em segundo plano")
            argv = command if command is not None else build_command(repo, tag)
            env = {**os.environ, "HARNESS_HOME": str(home)}
            env.pop("METIS_DEV", None)
            log(f"$ {' '.join(shlex.quote(a) for a in argv)}")
            proc = subprocess.Popen(argv, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                    text=True, errors="replace", start_new_session=True)  # fmt: skip
            # Montagem travada (sem saída nenhuma) também para: o relógio derruba o grupo inteiro.
            expired = threading.Event()

            def expire() -> None:
                expired.set()
                _stop(proc)

            watchdog = threading.Timer(timeout, expire)
            watchdog.daemon = True
            watchdog.start()
            assert proc.stdout is not None
            tail: list[str] = []
            try:
                for line in proc.stdout:
                    clean = ANSI.sub("", line).rstrip()
                    log(clean)
                    if clean.startswith("· "):
                        tail = []  # o motivo do erro é o que veio depois do último passo
                        step(clean[2:])
                    elif clean and len(tail) < 400:
                        tail.append(clean)
                code = proc.wait()
            finally:
                watchdog.cancel()
            if expired.is_set():
                raise PrepError(f"a montagem da {tag} passou de {int(timeout // 60)} min")
            if code == TEMPFAIL:
                log("· outra montagem estava rodando: fica para a próxima rodada")
                if before:
                    _write_state(home, before)
                else:
                    state_path(home).unlink(missing_ok=True)
                return None
            if code != 0:
                raise PrepError(f"a montagem da {tag} falhou ({state['passo']}): {reason(tail)[:200] or f'saída {code}'}")
            commit = _git(copy, "rev-parse", "HEAD")
            app = copy / READY_DIR / APP_NAME
            if not app.is_dir() or not commit:
                raise PrepError(f"a montagem da {tag} terminou sem deixar o app em {app}")
            state.update(commit=commit)
            step("teste rápido do núcleo novo")
            smoke(copy, tag, log)
            (copy / READY_DIR / "testada").write_text(f"{commit}\n", encoding="utf-8")
            log(f"· {tag} pronta")
            step(f"{tag} pronta", estado="pronta", fim=time.time(), app=str(app))
            return state
        except PrepError as exc:
            log(f"· parou: {exc}")
            step("parou", estado="erro", erro=str(exc), fim=time.time())
            return state
        except Exception as exc:  # noqa: BLE001 - o estado nunca fica preso em "preparando"
            log(f"· parou: erro inesperado: {exc}")
            step("parou", estado="erro", erro=f"erro inesperado: {exc}", fim=time.time())
            return state
        finally:
            log_file.close()


#: Linhas que não dizem o que deu errado (o npm termina apontando o log dele).
_NOISE = re.compile(r"complete log of this run|^npm (error|ERR!) *$|^error: *$|^metis: ", re.I)
_FAILURE = re.compile(r"\b(error|erro|err!|failed|falhou|fatal)\b", re.I)


def reason(lines: list[str]) -> str:
    """Por que a montagem parou, das linhas depois do último passo: as duas primeiras com cara de
    erro (o npm e o cargo dizem a causa primeiro e o resumo depois), sem o ruído do npm; sem
    nenhuma, a última linha que não seja ruído."""
    useful = [line for line in lines if not _NOISE.search(line)]
    failures = [line for line in useful if _FAILURE.search(line)]
    return " · ".join(failures[:2]) if failures else (useful or lines or [""])[-1]


def due(home: Path, info: dict) -> str | None:
    """A versão que precisa ser preparada agora, ou None. Só na MÊTIS instalada, só a mais nova, e
    nunca de novo sozinha a que já está pronta ou com erro (com erro só pelo `metis preparar`)."""
    tag = info.get("nova")
    if not info.get("instalada") or not tag or not info.get("repositorio"):
        return None
    state = for_tag(home, tag)
    if state and state.get("estado") in ("pronta", "erro", "preparando"):
        if state["estado"] != "pronta" or ready_app(home, tag) is not None:
            return None
    return tag
