"""Aplicar a versão nova da MÊTIS sozinha, com a tela das novidades e a volta automática (A4).

Plano em `docs/MIGRACAO-SWIFT.md`, seção 10.3, itens 4, 5, 6 e 8. Antes (v1.18.0), a versão pronta
(montada e testada em segundo plano pelo `preparar.py`) só entrava em uso pelo **Atualizar** de
Ajustes → Sobre, que abria um terminal com o `instalar.sh`, e depois era fechar e abrir a MÊTIS e
reiniciar o núcleo, tudo à mão.

**Gatilhos** (o primeiro que vier), só na MÊTIS instalada e só com a versão **pronta**: se ela ainda
está preparando, nenhum gatilho espera o build, ela entra no próximo.

- `ocioso`: com a janela aberta, ninguém trabalhando há `OCIOSO_MIN` minutos (5 de partida, o
  ajuste `atualizar_ocioso_min`, 0 desliga): nenhuma sessão em "trabalhando", nenhum lote, tarefa da
  coluna Auto ou automação rodando, nenhuma preparação ou lançamento no meio, e nada digitado nos
  terminais nem na janela (a janela conta tecla e clique) nem sessão que mudou de estado nesse tempo.
- `abertura`: a janela abriu (não um recarregar) e há versão pronta.
- `agora`: o botão **Atualizar agora** do sino ou de Ajustes → Sobre.

Na abertura e no Atualizar agora, um agente no meio do turno não segura: o guardião dos terminais
(A5) o mantém vivo durante o reinício. Só seguram o que morre num reinício (lote, automação,
preparação, lançamento) e, sem o guardião ligado, a sessão trabalhando. O Atualizar agora mostra o
que segura e pode **forçar**.

**O ajudante** (`python -m harness_core.aplicar`, solto do núcleo, numa sessão própria, rodando o
código da versão em uso, a que sabe voltar): a janela mostra a tela que cobre tudo e lê os passos
em `<home>/aplicar.json` (pela casca, porque o núcleo sai do ar no meio). Ele:

1. guarda o app em uso em `versoes/<anterior>/.pronta/MÊTIS.app`, marcado como pronto e testado (o
   mesmo formato do `preparar.py`: voltar fica instantâneo e o `instalar.sh` da anterior pula o build);
2. troca o `MÊTIS.app` pelo app pronto da versão nova e grava `versao-instalada`;
3. reinicia o núcleo: pede ao em uso para guardar as sessões e desligar mantendo os terminais (A2,
   A5) e sobe o da cópia nova com o mesmo ambiente (perfil, porta, Brain) e um token novo;
4. espera o núcleo novo responder com a versão certa (`ESPERA_NUCLEO`, 60 s): os terminais
   religam antes de ele responder;
5. pede à janela para fechar (passo `abrindo`), espera ela sair, sem ⌘Q, e abre o app novo, que se
   liga ao núcleo novo e mostra as novidades;
6. apaga as cópias velhas (ficam a nova, a anterior e qualquer uma com processo rodando).

**Volta** (item 8): se o núcleo novo não responde a tempo (ou a troca falha), o ajudante derruba o
núcleo novo, põe o app anterior de volta, sobe o núcleo anterior e marca a versão nova como **com
erro** na preparação (não é aplicada de novo sozinha; Ajustes → Sobre → Tentar de novo). A janela,
que ainda é a do app anterior, se religa ao núcleo e mostra o aviso; com a janela fechada, o núcleo
avisa pelo Mac ao subir.

**Voltar de propósito:** Ajustes → Sobre → **Voltar para vY** aplica a anterior pelo mesmo
caminho, porque o app dela ficou guardado pronto. Cópias de antes da A4, sem app guardado, voltam
pelo terminal com o `instalar.sh` (como antes).

**A MÊTIS nativa** (F1, o app em Swift que roda ao lado durante a migração): ela se apresenta ao
núcleo como cliente `nativa` e nunca toma o lugar da janela de hoje. Se ela está instalada e a versão
nova trouxe o app nativo pronto (`.pronta/MÊTIS nativa.app`), o ajudante troca os dois apps; a nativa
fecha sozinha no passo `abrindo` e abre de novo no fim, se estava aberta. Falha só na nativa não
volta a versão: ela segue com o app que tinha e se religa ao núcleo novo.

"O que há de novo" vem do `CHANGELOG.md` da cópia nova: as entradas depois da versão em uso até a
nova (`novidades`). A MÊTIS de desenvolvimento nunca aplica nada.
"""

from __future__ import annotations

import argparse
import contextlib
import json
import os
import re
import secrets
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Iterable

from . import preparar
from .updates import version_key

STATE_FILE = "aplicar.json"
LOG_DIR = "aplicar"
#: A versão que o Voltar deixou: os gatilhos sozinhos (ocioso, abertura) não a aplicam de novo.
HOLD_FILE = "aplicar-segura"
APP_NAME = preparar.APP_NAME
NATIVE_NAME = preparar.NATIVE_NAME

#: Minutos sem atividade que contam como "nenhum agente trabalhando" (o ajuste `atualizar_ocioso_min`).
OCIOSO_MIN = 5
#: Quanto o núcleo novo tem para responder antes de a MÊTIS voltar para a anterior.
ESPERA_NUCLEO = 60.0
#: Quanto a janela tem para fechar sozinha (passo `abrindo`) antes de o ajudante a encerrar.
ESPERA_JANELA = 20.0
#: Quanto o núcleo em uso tem para sair depois do `/desligar`.
ESPERA_DESLIGAR = 20.0
GATILHOS = ("ocioso", "abertura", "agora", "voltar")
#: Estados: `aplicando` (o ajudante trabalhando), `aplicada`, `voltou` (o novo não subiu e a anterior
#: voltou) e `parou` (o ajudante morreu no meio; o núcleo que sobe depois fecha o estado).
ESTADOS = ("aplicando", "aplicada", "voltou", "parou")

#: Os passos que a tela mostra, na ordem.
PASSOS = {
    "preparando": "Preparando a troca",
    "trocando": "Trocando o app",
    "reiniciando": "Reiniciando o núcleo",
    "religando": "Religando os terminais",
    "abrindo": "Abrindo a MÊTIS nova",
    "voltando": "Voltando para a versão anterior",
    "pronta": "Pronto",
}

HEADING = re.compile(r"^## (v\d+\.\d+\.\d+)\s*(?:·\s*(.*))?$")


class ApplyError(RuntimeError):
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


def write_state(home: Path, state: dict) -> None:
    home.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=".aplicar-", suffix=".tmp", dir=home)
    with os.fdopen(fd, "w", encoding="utf-8") as handle:
        json.dump(state, handle, ensure_ascii=False, indent=2)
    os.chmod(tmp, 0o600)
    os.replace(tmp, state_path(home))


def held(home: Path) -> str | None:
    """A versão deixada pelo Voltar, que só entra de novo pelo Atualizar agora (ou uma mais nova)."""
    try:
        tag = (home / HOLD_FILE).read_text(encoding="utf-8").strip()
    except OSError:
        return None
    return tag or None


def hold(home: Path, tag: str | None) -> None:
    """Segura `tag` (o Voltar saiu dela) ou, com None, solta (uma versão entrou para a frente)."""
    path = home / HOLD_FILE
    if tag:
        path.write_text(f"{tag}\n", encoding="utf-8")
    else:
        with contextlib.suppress(OSError):
            path.unlink()


def pid_alive(pid: int) -> bool:
    if pid <= 0:
        return False
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except OSError:
        return True
    with contextlib.suppress(ChildProcessError, OSError):
        if os.waitpid(pid, os.WNOHANG)[0] == pid:
            return False  # zumbi de um filho nosso (os testes)
    # Zumbi de outro pai: o núcleo que a janela subiu fica zumbi até o app o recolher, e a janela
    # segue aberta durante a troca. Para quem espera ele sair, zumbi já saiu.
    try:
        stat = subprocess.run(["ps", "-o", "stat=", "-p", str(pid)], capture_output=True, text=True, timeout=5).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return True
    return bool(stat) and not stat.startswith("Z")


#: O ajudante grava o pid dele logo ao começar; até lá, a troca recém-pedida conta como viva.
PARTIDA = 30.0


def _helper_alive(state: dict) -> bool:
    pid = int(state.get("ajudante") or 0)
    if pid:
        return pid_alive(pid)
    return time.time() - float(state.get("inicio") or 0) < PARTIDA


def running(home: Path) -> bool:
    """Um ajudante está trabalhando agora?"""
    state = read_state(home)
    return state.get("estado") == "aplicando" and _helper_alive(state)


def recover(home: Path) -> dict | None:
    """O ajudante morreu no meio (o Mac desligou, por exemplo): o estado preso em `aplicando` vira
    `parou`, para a janela não ficar com a tela de carregamento para sempre. None se não há o que fechar."""
    state = read_state(home)
    if state.get("estado") != "aplicando" or _helper_alive(state):
        return None
    passo = PASSOS.get(str(state.get("passo") or ""), state.get("passo") or "")
    state.update(estado="parou", erro=f"a troca parou no meio ({passo}); a MÊTIS seguiu com o que estava de pé", fim=time.time())
    write_state(home, state)
    return state


def mark_seen(home: Path) -> dict:
    """A tela das novidades (ou do aviso de volta) foi vista: não aparece de novo ao abrir."""
    state = read_state(home)
    if state and state.get("estado") != "aplicando":
        state["visto"] = True
        write_state(home, state)
    return state


# --- novidades ----------------------------------------------------------------------------


def novidades(changelog: str, de: str | None, ate: str) -> list[dict]:
    """As entradas do CHANGELOG.md depois de `de` até `ate` (inclusive), da mais nova para a mais
    velha: `{versao, titulo, texto}`, com o texto em Markdown como está no arquivo. Voltando para uma
    versão mais velha, nada."""
    low = version_key(de or "") or (0, 0, 0)
    high = version_key(ate)
    if high is None or high <= low:
        return []
    found: list[dict] = []
    current: dict | None = None
    for line in changelog.splitlines():
        match = HEADING.match(line.strip())
        if match or line.startswith("## "):
            current = None
            key = version_key(match[1]) if match else None
            if key is not None and low < key <= high:
                current = {"versao": match[1], "titulo": (match[2] or "").strip(), "linhas": []}
                found.append(current)
            continue
        if current is not None:
            current["linhas"].append(line)
    return [{"versao": item["versao"], "titulo": item["titulo"], "texto": "\n".join(item["linhas"]).strip()} for item in found]


def novidades_da_copia(home: Path, de: str | None, para: str) -> list[dict]:
    try:
        text = (preparar.copy_dir(home, para) / "CHANGELOG.md").read_text(encoding="utf-8")
    except OSError:
        return []
    return novidades(text, de, para)


# --- quando aplicar -----------------------------------------------------------------------


def motivos(
    *,
    gatilho: str,
    sessoes: Iterable[dict],
    lotes: int = 0,
    auto: int = 0,
    automacoes: int = 0,
    preparando: bool = False,
    lancando: bool = False,
    janela: float = 0.0,
    guardiao: bool = True,
    minutos: int = OCIOSO_MIN,
    agora: float | None = None,
) -> list[str]:
    """O que segura a aplicação agora (vazio: pode aplicar). `sessoes` traz, de cada sessão viva,
    `status`, `ultima_entrada` (a última tecla no terminal) e `status_desde`; `janela` é a última
    tecla ou clique na janela. Só o gatilho `ocioso` olha o tempo sem atividade."""
    now = time.time() if agora is None else agora
    lista = [s for s in sessoes if s.get("status") != "exited"]
    found: list[str] = []
    if lotes:
        found.append(f"{lotes} lote{'s' if lotes > 1 else ''} da coluna Auto rodando")
    if automacoes:
        found.append(f"{automacoes} automaç{'ões' if automacoes > 1 else 'ão'} rodando")
    if preparando:
        found.append("uma preparação de versão no meio")
    if lancando:
        found.append("um lançamento no meio")
    working = sum(s.get("status") == "working" for s in lista)
    if gatilho == "ocioso":
        if minutos <= 0:
            found.append("a aplicação sozinha está desligada em Ajustes → Sobre")
        if auto:
            found.append(f"{auto} tarefa{'s' if auto > 1 else ''} da coluna Auto rodando")
        if working:
            found.append(f"{working} agente{'s' if working > 1 else ''} trabalhando")
        last = max([janela, *(float(s.get("ultima_entrada") or 0) for s in lista), *(float(s.get("status_desde") or 0) for s in lista)], default=0.0)
        if minutos > 0 and now - last < minutos * 60:
            found.append(f"atividade há menos de {minutos} min")
    elif working and not guardiao:
        # Sem o guardião, o reinício fecha os terminais e o turno do meio se perde (o A2 reabre a conversa).
        found.append(f"{working} agente{'s' if working > 1 else ''} trabalhando, sem o guardião dos terminais")
    return found


def alvo(home: Path, info: dict, versao: str | None = None, gatilho: str = "agora") -> tuple[str | None, str]:
    """A versão a aplicar (a nova pronta, ou `versao` com o app pronto guardado) e, sem ela, o porquê.
    A versão deixada pelo Voltar não entra pelos gatilhos sozinhos: sem isso, a abertura da janela
    da anterior aplicava de novo, em segundos, a versão de que o Pedro acabou de sair."""
    if not info.get("instalada"):
        return None, "a MÊTIS de desenvolvimento não se atualiza: ela roda do repositório"
    tag = versao or info.get("nova")
    if not tag or not version_key(tag):
        return None, "não há versão nova"
    if tag == info.get("tag"):
        return None, f"a {tag} já é a versão em uso"
    if not versao and gatilho in ("ocioso", "abertura") and held(home) == tag:
        return None, f"a {tag} ficou de lado pelo Voltar: entra pelo Atualizar agora"
    if preparar.ready_app(home, tag) is None:
        if versao:
            return None, f"a {tag} não tem o app guardado pronto"
        state = preparar.for_tag(home, tag)
        if state and state.get("estado") == "erro":
            return None, f"a {tag} ficou com erro na preparação"
        return None, f"a {tag} ainda não está pronta"
    return tag, ""


def anterior(home: Path, info: dict) -> dict | None:
    """A versão para onde Ajustes → Sobre volta: a cópia guardada mais nova abaixo da em uso, e se o
    app dela ficou guardado pronto (voltar instantâneo) ou se volta pelo terminal (o `instalar.sh`)."""
    current = version_key(info.get("tag") or "")
    base = home / "versoes"
    if not info.get("instalada") or current is None or not base.is_dir():
        return None
    older = [p.name for p in base.iterdir() if (version_key(p.name) or current) < current and (p / ".git").exists()]
    if not older:
        return None
    tag = max(older, key=lambda t: version_key(t) or (0, 0, 0))
    return {"versao": tag, "pronta": preparar.ready_app(home, tag) is not None}


def find_bundle(hint: str = "") -> Path | None:
    """O MÊTIS.app instalado: o que a janela disse (o app que está rodando) ou o de sempre."""
    candidates = [hint] if hint else []
    if os.environ.get("METIS_APPS"):
        candidates.append(str(Path(os.environ["METIS_APPS"]) / APP_NAME))
    candidates += [f"/Applications/{APP_NAME}", str(Path.home() / "Applications" / APP_NAME)]
    for item in candidates:
        path = Path(item)
        if path.suffix == ".app" and path.is_dir():
            return path
    return None


def find_native(hint: str = "") -> Path | None:
    """F1: a MÊTIS nativa instalada (a que a janela dela disse, ou a de sempre em ~/Applications)."""
    candidates = [hint] if hint else []
    if os.environ.get("METIS_NATIVA_APPS"):  # os testes: vale sozinha, a nativa de verdade não entra
        candidates.append(str(Path(os.environ["METIS_NATIVA_APPS"]) / NATIVE_NAME))
    else:
        candidates += [str(Path.home() / "Applications" / NATIVE_NAME), f"/Applications/{NATIVE_NAME}"]
    for item in candidates:
        path = Path(item)
        if path.name == NATIVE_NAME and path.is_dir():
            return path
    return None


def native_plan(home: Path, para: str, pid: int = 0, hint: str = "") -> dict:
    """O que a troca faz com a MÊTIS nativa: a pasta dela, a janela aberta (0: fechada) e se o app é
    trocado (instalada e com o app nativo pronto na versão de destino)."""
    bundle = find_native(hint)
    alive = pid if pid and pid_alive(pid) else 0
    trocar = bundle is not None and preparar.ready_native(home, para) is not None
    return {"app": str(bundle or ""), "janela": alive, "trocar": trocar}


def bundle_of(exe: str) -> str:
    """`…/MÊTIS.app/Contents/MacOS/harness` → `…/MÊTIS.app` ("" fora de um .app)."""
    for parent in Path(exe).parents:
        if parent.suffix == ".app":
            return str(parent)
    return ""


def start(
    home: Path,
    *,
    de: str,
    para: str,
    gatilho: str,
    core_url: str,
    core_token: str,
    core_pid: int,
    app_pid: int = 0,
    bundle: str = "",
    python: str | None = None,
    extra_env: dict | None = None,
    nativa_pid: int = 0,
    nativa_app: str = "",
) -> dict:
    """Grava o plano e solta o ajudante (sessão própria: sobrevive ao núcleo e à janela)."""
    if running(home):
        raise ApplyError("já há uma troca de versão em andamento")
    app = find_bundle(bundle)
    if app is None:
        raise ApplyError("não achei o MÊTIS.app instalado para trocar")
    voltar = (version_key(para) or (0, 0, 0)) < (version_key(de) or (0, 0, 0))
    logs = home / LOG_DIR
    logs.mkdir(parents=True, exist_ok=True)
    state = {
        "estado": "aplicando", "passo": "preparando", "gatilho": gatilho, "de": de, "para": para,
        "voltar": voltar, "inicio": time.time(), "fim": 0.0, "erro": "", "visto": False,
        "app": str(app), "janela": int(app_pid or 0), "nucleo": core_url, "nucleo_pid": int(core_pid or 0),
        "log": str(logs / f"{para}.log"), "ajudante": 0,
        "novidades": [] if voltar else novidades_da_copia(home, de, para),
        "nativa": native_plan(home, para, nativa_pid, nativa_app),
    }  # fmt: skip
    write_state(home, state)
    env = {**os.environ, **(extra_env or {}), "METIS_APLICAR_TOKEN": core_token}
    env.pop("HARNESS_PARENT_PID", None)
    with open(state["log"], "w", encoding="utf-8") as sink:
        proc = subprocess.Popen(
            [python or sys.executable, "-I", "-m", "harness_core.aplicar", "--home", str(home)],
            env=env, stdin=subprocess.DEVNULL, stdout=sink, stderr=subprocess.STDOUT, start_new_session=True, cwd=str(home),
        )  # fmt: skip
    # O ajudante grava o próprio pid no primeiro passo (gravar daqui atropelaria o passo dele).
    return {**state, "ajudante": proc.pid}


# --- o ajudante ---------------------------------------------------------------------------


def _say(text: str) -> None:
    print(f"{time.strftime('%H:%M:%S')} {text}", flush=True)


def _request(url: str, path: str, token: str, method: str = "GET", timeout: float = 3.0) -> tuple[int, object]:
    request = urllib.request.Request(f"{url}{path}", headers={"X-Harness-Token": token}, method=method, data=b"" if method == "POST" else None)
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:  # noqa: S310 - só 127.0.0.1
            body = response.read().decode("utf-8", "replace")
            return response.status, json.loads(body) if body else None
    except urllib.error.HTTPError as exc:
        return exc.code, None
    except (OSError, ValueError):
        return 0, None


def _wait_exit(pid: int, seconds: float) -> bool:
    deadline = time.monotonic() + seconds
    while pid_alive(pid) and time.monotonic() < deadline:
        time.sleep(0.2)
    return not pid_alive(pid)


def _end(pid: int, seconds: float = 5.0) -> None:
    """SIGTERM e, se não sair, SIGKILL."""
    if not pid_alive(pid):
        return
    with contextlib.suppress(OSError):
        os.kill(pid, signal.SIGTERM)
    if not _wait_exit(pid, seconds):
        with contextlib.suppress(OSError):
            os.kill(pid, signal.SIGKILL)
        _wait_exit(pid, 3)


def _copy_app(source: Path, target: Path) -> None:
    """Copia o .app inteiro (com o `ditto` do Mac, que guarda os atributos; `copytree` fora dele)."""
    if target.exists():
        shutil.rmtree(target)
    target.parent.mkdir(parents=True, exist_ok=True)
    if shutil.which("ditto"):
        subprocess.run(["ditto", str(source), str(target)], check=True, capture_output=True, timeout=300)
    else:
        shutil.copytree(source, target, symlinks=True)


def swap_app(source: Path, bundle: Path) -> None:
    """Põe `source` no lugar de `bundle`: copia ao lado e troca por renomear (sem deixar o lugar vazio
    mais que um instante). O app que está rodando segue com o que já carregou."""
    fresh = bundle.with_name(bundle.name + ".novo")
    _copy_app(source, fresh)
    old = bundle.with_name(bundle.name + ".velho")
    if old.exists():
        shutil.rmtree(old, ignore_errors=True)
    if bundle.exists():
        os.replace(bundle, old)
    os.replace(fresh, bundle)
    shutil.rmtree(old, ignore_errors=True)


def keep_app(home: Path, tag: str, bundle: Path) -> Path | None:
    """Guarda o app em uso na cópia da versão dele, pronto e testado (é o que estava rodando): voltar
    para ela fica instantâneo, e o `instalar.sh` dela pula o build."""
    copy = preparar.copy_dir(home, tag)
    if not bundle.is_dir() or not (copy / ".git").exists():
        return None
    commit = preparar._git(copy, "rev-parse", "HEAD")
    if not commit:
        return None
    ready = copy / preparar.READY_DIR
    if preparar.ready_app(home, tag) is None:
        _copy_app(bundle, ready / APP_NAME)
        (ready / "commit").write_text(f"{commit}\n", encoding="utf-8")
        (ready / "testada").write_text(f"{commit}\n", encoding="utf-8")
        exclude = copy / ".git" / "info" / "exclude"
        with contextlib.suppress(OSError):
            if "/.pronta/" not in exclude.read_text(encoding="utf-8").split():
                with exclude.open("a", encoding="utf-8") as handle:
                    handle.write("/.pronta/\n")
    return ready / APP_NAME


def keep_native(home: Path, tag: str, bundle: Path) -> Path:
    """Guarda a MÊTIS nativa em uso junto do app da versão dela (para a volta e o Voltar)."""
    ready = preparar.copy_dir(home, tag) / preparar.READY_DIR
    target = ready / NATIVE_NAME if ready.is_dir() else home / LOG_DIR / f"anterior-{tag}" / NATIVE_NAME
    if not target.is_dir():
        _copy_app(bundle, target)
    return target


def swap_native(home: Path, state: dict, de: str, para: str) -> Path | None:
    """Troca a MÊTIS nativa pela da versão nova; devolve onde a de antes ficou guardada. Falha aqui
    não volta a versão: a nativa segue com o app que tinha (`trocar` vira False e o erro fica no estado)."""
    native = state.get("nativa") or {}
    if not native.get("trocar"):
        return None
    try:
        source = preparar.ready_native(home, para)
        if source is None:
            raise ApplyError(f"a {para} não tem a MÊTIS nativa pronta")
        bundle = Path(native["app"])
        kept = keep_native(home, de, bundle)
        swap_app(source, bundle)
        return kept
    except Exception as exc:  # noqa: BLE001 - a nativa nunca derruba a troca
        native.update(trocar=False, erro=str(exc) or exc.__class__.__name__)
        _say(f"a MÊTIS nativa não foi trocada: {native['erro']}")
        return None


def spawn_core(home: Path, tag: str) -> tuple[subprocess.Popen, str]:
    """Sobe o núcleo da cópia `tag` como a janela subiria (o ambiente do núcleo que chamou o
    ajudante: perfil, porta, Brain), com um token novo e saída no nucleo.log."""
    exe = preparar.copy_dir(home, tag) / "core" / ".venv" / "bin" / "harness-core"
    if not os.access(exe, os.X_OK):
        raise ApplyError(f"a cópia da {tag} não tem o núcleo montado ({exe})")
    token = secrets.token_hex(24)
    env = {k: v for k, v in os.environ.items() if k not in ("HARNESS_PARENT_PID", "METIS_APLICAR_TOKEN", "HARNESS_CORE_URL")}
    env.update(HARNESS_HOME=str(home), HARNESS_TOKEN=token, HARNESS_RUNTIME_FILE=str(home / LOG_DIR / "runtime-novo.json"))
    log = open(home / "nucleo.log", "a", encoding="utf-8")  # noqa: SIM115 - fica com o núcleo
    try:
        proc = subprocess.Popen([str(exe)], env=env, stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT, start_new_session=True, cwd=str(home))
    finally:
        log.close()
    return proc, token


def wait_core(home: Path, proc: subprocess.Popen, token: str, tag: str, seconds: float) -> str | None:
    """O endereço do núcleo novo quando ele responde com a versão certa; None se não responder a tempo."""
    expected = tag.removeprefix("v")
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if proc.poll() is not None:
            _say(f"o núcleo da {tag} saiu (código {proc.returncode}) antes de responder")
            return None
        try:
            runtime = json.loads((home / "runtime.json").read_text(encoding="utf-8"))
        except (OSError, ValueError):
            runtime = {}
        if runtime.get("token") == token and runtime.get("url"):
            status, body = _request(runtime["url"], "/health", "")
            if status == 200 and isinstance(body, dict) and body.get("version") == expected:
                status, _ = _request(runtime["url"], "/sessions", token, timeout=10)
                if status == 200:
                    return str(runtime["url"])
        time.sleep(0.5)
    return None


def stop_core(url: str, token: str, pid: int, seconds: float = ESPERA_DESLIGAR) -> None:
    """Desliga o núcleo em uso como um reinício: guarda as sessões (A2) e mantém os terminais no guardião (A5)."""
    if url and token:
        _request(url, "/sistema/reabrir/guardar", token, "POST", timeout=10)
        _request(url, "/desligar?terminais=manter", token, "POST", timeout=10)
    if pid and not _wait_exit(pid, seconds):
        _say("o núcleo em uso não saiu: SIGTERM")
        _end(pid, 10)


def mark_broken(home: Path, tag: str, why: str) -> None:
    """A versão que não subiu fica "com erro" na preparação: não é aplicada de novo sozinha."""
    with contextlib.suppress(OSError):
        (preparar.copy_dir(home, tag) / preparar.READY_DIR / "testada").unlink()
    state = preparar.read_state(home)
    if state.get("versao") != tag:
        state = {"versao": tag, "log": "", "pasta": str(preparar.copy_dir(home, tag)), "inicio": time.time(), "commit": "", "app": ""}
    state.update(estado="erro", passo="parou", erro=why, fim=time.time())
    with contextlib.suppress(OSError):
        preparar._write_state(home, state)


def prune(home: Path, keep: Iterable[str]) -> None:
    """Ficam a versão nova, a anterior, as mais novas que elas (preparadas) e qualquer uma com processo rodando."""
    keep = set(keep)
    floor = min((version_key(t) or (0, 0, 0) for t in keep), default=(0, 0, 0))
    base = home / "versoes"
    for item in sorted(base.iterdir()) if base.is_dir() else []:
        key = version_key(item.name)
        if key is None or item.name in keep or key > floor:
            continue
        busy = subprocess.run(["pgrep", "-a", "-f", str(item / "core")], capture_output=True).returncode == 0
        if busy:
            _say(f"mantendo {item.name}: há processo dela rodando")
            continue
        shutil.rmtree(item, ignore_errors=True)
        _say(f"apagada a cópia antiga {item.name}")


def _open_app(bundle: Path) -> None:
    if os.environ.get("METIS_APLICAR_SEM_ABRIR") == "1":  # testes
        _say(f"(teste) abriria {bundle}")
        return
    with contextlib.suppress(OSError, subprocess.SubprocessError):
        subprocess.run(["open", str(bundle)], timeout=30, capture_output=True)


def run(home: Path, *, espera_nucleo: float = ESPERA_NUCLEO, espera_janela: float = ESPERA_JANELA) -> dict:
    """O ajudante: troca o app, reinicia o núcleo, abre a janela nova e, se o núcleo novo não subir, volta."""
    state = read_state(home)
    if state.get("estado") != "aplicando":
        raise ApplyError("não há troca de versão esperando o ajudante")
    state["ajudante"] = os.getpid()
    de, para = str(state["de"]), str(state["para"])
    bundle = Path(state["app"])
    token = os.environ.get("METIS_APLICAR_TOKEN", "")
    window = int(state.get("janela") or 0)

    def step(passo: str, **extra) -> None:
        state.update(extra, passo=passo)
        write_state(home, state)
        _say(f"· {PASSOS.get(passo, passo)}")

    def finish_window() -> None:
        """Pede à janela para fechar (ela lê o passo `abrindo`) e espera; se não fechar, encerra. A
        MÊTIS nativa fecha junto só quando o app dela foi trocado; senão ela se religa sozinha."""
        native = state.get("nativa") or {}
        windows = [(window, "a janela")]
        if native.get("trocar") and native.get("janela"):
            windows.append((int(native["janela"]), "a MÊTIS nativa"))
        for pid, name in windows:
            if pid and not _wait_exit(pid, espera_janela):
                _say(f"{name} não fechou sozinha: SIGTERM")
                _end(pid, 10)

    step("trocando")
    new_app = preparar.ready_app(home, para)
    kept: Path | None = None
    proc: subprocess.Popen | None = None
    try:
        if new_app is None:
            raise ApplyError(f"a {para} não está pronta (o app preparado sumiu ou mudou)")
        kept = keep_app(home, de, bundle)
        if kept is None:
            _say(f"sem cópia da {de} para guardar o app: a volta automática usa o app em uso copiado à parte")
            kept = home / LOG_DIR / f"anterior-{de}" / APP_NAME
            _copy_app(bundle, kept)
        swap_app(new_app, bundle)
        (home / "versao-instalada").write_text(f"{para}\n", encoding="utf-8")
        kept_native = swap_native(home, state, de, para)
        state["nativa_guardada"] = str(kept_native or "")
        step("reiniciando")
        stop_core(str(state.get("nucleo") or ""), token, int(state.get("nucleo_pid") or 0))
        proc, new_token = spawn_core(home, para)
        step("religando")
        url = wait_core(home, proc, new_token, para, espera_nucleo)
        if url is None:
            raise ApplyError(f"o núcleo da {para} não respondeu em {int(espera_nucleo)} s")
    except Exception as exc:  # noqa: BLE001 - qualquer falha volta para a anterior
        why = str(exc) or exc.__class__.__name__
        _say(f"· parou: {why}")
        return rollback(home, state, why, proc, kept, step, finish_window)
    _say(f"· o núcleo da {para} respondeu em {url}")
    step("abrindo")
    finish_window()
    # Aplicada antes de abrir: a janela nova não pode ler o passo "abrindo" (ela fecharia).
    state.update(estado="aplicada", passo="pronta", fim=time.time())
    write_state(home, state)
    with contextlib.suppress(OSError):
        hold(home, de if state.get("voltar") else None)
    _say(f"· {para} aplicada")
    native = state.get("nativa") or {}
    # Só a nativa aberta: a janela de hoje não abre sem ter sido ela a pedir.
    if window or not native.get("janela"):
        _open_app(bundle)
    if native.get("trocar") and native.get("janela"):
        _open_app(Path(native["app"]))
    with contextlib.suppress(Exception):
        prune(home, {de, para})
    return state


def rollback(home: Path, state: dict, why: str, proc, kept: Path | None, step, finish_window) -> dict:
    """Volta para a versão anterior: o app guardado, o núcleo dela, e a nova marcada com erro."""
    de, para = str(state["de"]), str(state["para"])
    bundle = Path(state["app"])
    step("voltando", erro=why)
    if proc is not None and proc.poll() is None:
        with contextlib.suppress(OSError):
            os.killpg(proc.pid, signal.SIGTERM)
        try:
            proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            with contextlib.suppress(OSError):
                os.killpg(proc.pid, signal.SIGKILL)
    problems = []
    try:
        if kept is not None and kept.is_dir():
            swap_app(kept, bundle)
        (home / "versao-instalada").write_text(f"{de}\n", encoding="utf-8")
    except Exception as exc:  # noqa: BLE001
        problems.append(f"o app anterior não voltou ({exc}): rode `metis atualizar {de}`")
    native = state.get("nativa") or {}
    kept_native = Path(state.get("nativa_guardada") or "")
    if native.get("trocar") and state.get("nativa_guardada") and kept_native.is_dir():
        try:
            swap_app(kept_native, Path(native["app"]))
        except Exception as exc:  # noqa: BLE001
            problems.append(f"a MÊTIS nativa anterior não voltou ({exc})")
    if not state.get("voltar"):
        mark_broken(home, para, f"não subiu ao aplicar: {why}")
    # O núcleo anterior: se o de antes ainda está de pé (a troca parou antes de desligá-lo), fica.
    old_pid = int(state.get("nucleo_pid") or 0)
    if not pid_alive(old_pid):
        try:
            old, old_token = spawn_core(home, de)
            if wait_core(home, old, old_token, de, ESPERA_NUCLEO) is None:
                problems.append(f"o núcleo da {de} também não respondeu: a janela tenta subir um ao abrir")
        except Exception as exc:  # noqa: BLE001
            problems.append(f"o núcleo da {de} não subiu ({exc}): a janela tenta subir um ao abrir")
    state.update(estado="voltou", passo="pronta", fim=time.time(), erro=why + ("; " + "; ".join(problems) if problems else ""))
    write_state(home, state)
    _say(f"· voltou para a {de}: {state['erro']}")
    # A janela que pediu ainda é a do app anterior: ela se religa sozinha. Fechada, o app abre de novo.
    window = int(state.get("janela") or 0)
    native_window = int(native.get("janela") or 0)
    if not pid_alive(window) and (window or not native_window):
        _open_app(bundle)
    if native.get("trocar") and native_window and not pid_alive(native_window):
        _open_app(Path(native["app"]))
    return state


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="harness_core.aplicar", description="Ajudante que aplica a versão nova da MÊTIS")
    parser.add_argument("--home", required=True)
    args = parser.parse_args(argv)
    home = Path(args.home)
    try:
        state = run(home)
    except ApplyError as exc:
        _say(f"metis: {exc}")
        return 1
    return 0 if state.get("estado") == "aplicada" else 2


if __name__ == "__main__":
    raise SystemExit(main())
