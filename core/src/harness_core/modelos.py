"""Modelos e forças que a barra de entrada da conversa oferece (v1.7.0).

- **Claude Code:** as versões que a própria CLI oferece para a conta (Opus 5.6, Opus 5.5…), com as
  forças de cada uma, e os apelidos (fable, opus, sonnet, haiku), que sempre apontam para a mais
  nova da família. A lista vem do pedido `initialize` do modo stream-json (o que o SDK oficial usa),
  que responde em cerca de 1 s sem mandar mensagem ao modelo. Fica guardada por conta e é lida de
  novo quando a CLI muda de versão, a cada `LIST_TTL` e quando alguém pede. Sem a lista (CLI antiga,
  sem login), ficam só os apelidos, como antes.
- **Codex:** a lista que o próprio Codex guarda em `models_cache.json` (na pasta da conta), na
  ordem dele, com as forças que cada modelo aceita.

A troca reabre a mesma conversa com as flags oficiais de cada CLI (`claude --resume <id> --model
--effort`, `codex resume <id> -m -c model_reasoning_effort=`), que valem só para a sessão. O
`/model <nome>` digitado no Claude interativo grava o modelo como padrão das sessões novas, e o do
Codex é um menu que não aceita o nome na linha: nenhum dos dois serve para "só esta conversa".
Nada é gravado no config.toml nem nas settings do Claude.

Versão que não está na lista: a escolha nova é recusada com o motivo (`problem`); a conversa e o
agente que já a usam seguem com ela e recebem um aviso (`notice`), porque a CLI ainda aceita versões
que deixou de listar. A aposentada ela troca pela mais nova sem dizer nada: a barra compara a versão
escolhida com a que a statusline informa.
"""

from __future__ import annotations

import json
import re
import shutil
import subprocess
import threading
import time
import tomllib
from pathlib import Path
from typing import Callable

from .model_usage import model_label
from .sessions import EFFORTS_BY_KIND, MODEL_RE

CLAUDE_MODELS: list[dict] = [
    {"id": "fable", "nome": "Fable"},
    {"id": "opus", "nome": "Opus"},
    {"id": "sonnet", "nome": "Sonnet"},
    {"id": "haiku", "nome": "Haiku"},
]

#: Por quanto tempo a lista guardada do Claude vale sem conferir de novo.
LIST_TTL = 6 * 3600.0
#: Depois de uma leitura que falhou, quanto esperar para tentar outra vez.
LIST_RETRY = 60.0
LIST_TIMEOUT = 20.0
EFFORT_NAMES = {"minimal": "Mínima", "low": "Baixa", "medium": "Média", "high": "Alta", "xhigh": "Extra alta", "max": "Máxima", "ultra": "Ultra"}

#: As forças do Codex que a barra mostra, na ordem (o cache traz as que cada modelo aceita).
CODEX_EFFORT_ORDER = EFFORTS_BY_KIND["codex"]


class AjusteError(ValueError):
    """Modelo ou força que a CLI desta sessão não aceita."""


# --- Claude: a lista da própria CLI -----------------------------------------------------------------


def read_claude_models(env: dict[str, str], cwd: Path) -> list[dict]:
    """Os modelos que o `claude` oferece para a conta do ambiente, no formato dele. Não gasta resposta."""
    executable = shutil.which("claude", path=env.get("PATH"))
    if not executable:
        raise AjusteError("claude não encontrado no PATH")
    # Sem settings (nenhum hook dispara), sem MCP e sem guardar sessão: só a apresentação da CLI.
    argv = [executable, "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
            "--strict-mcp-config", "--setting-sources", "", "--no-session-persistence", "--tools", ""]  # fmt: skip
    ask = json.dumps({"type": "control_request", "request_id": "metis", "request": {"subtype": "initialize"}}) + "\n"
    cwd.mkdir(parents=True, exist_ok=True)
    try:
        done = subprocess.run(argv, input=ask, env=env, cwd=cwd, capture_output=True, text=True, timeout=LIST_TIMEOUT)
    except (OSError, subprocess.TimeoutExpired) as exc:
        raise AjusteError(f"o Claude não disse quais modelos tem: {exc}") from exc
    for line in done.stdout.splitlines():
        try:
            data = json.loads(line)
        except ValueError:
            continue
        if not isinstance(data, dict) or data.get("type") != "control_response":
            continue
        answer = data.get("response")
        models = ((answer if isinstance(answer, dict) else {}).get("response") or {}).get("models")
        if isinstance(models, list) and models:
            return [m for m in models if isinstance(m, dict)]
    raise AjusteError("o Claude não disse quais modelos tem")


def _claude_version(model_id: str) -> tuple[int, ...]:
    return tuple(int(n) for n in re.findall(r"\d+", re.sub(r"-\d{8}.*$", "", model_id)))


def claude_models(raw: list[dict]) -> tuple[list[dict], str | None]:
    """(modelos para a tela, versão que a CLI usa sem escolha). Por família, na ordem da CLI: primeiro
    o apelido (a mais nova), depois cada versão, da mais nova para a mais velha."""
    default: str | None = None
    families: dict[str, list[dict]] = {}
    seen: set[str] = set()
    for item in raw:
        value = item.get("value")
        resolved = item.get("resolvedModel") or value
        if not isinstance(value, str) or not isinstance(resolved, str) or not MODEL_RE.match(value) or not MODEL_RE.match(resolved):
            continue
        if value == "default":
            default = resolved if resolved != "default" else None
            continue
        label = model_label(resolved)
        name = label if label != resolved else str(item.get("displayName") or resolved)
        family = name.split(" ")[0]
        levels = item.get("supportedEffortLevels")
        efforts = [e for e in EFFORTS_BY_KIND["claude"] if isinstance(levels, list) and e in levels]
        entry = {"esforcos": efforts, "esforco_padrao": None, "familia": family, "sem_forca": item.get("supportsEffort") is not True}
        rows = families.setdefault(family, [])
        if value.lower() == family.lower() and value != resolved:
            rows.append({"id": value, "nome": family, **entry, "resolve": resolved})
        elif value != resolved:
            resolved = value  # uma variação (opus[1m]): vai para a CLI com o nome que ela deu
            name = str(item.get("displayName") or value)
        if resolved not in seen:
            seen.add(resolved)
            rows.append({"id": resolved, "nome": name, **entry, "resolve": None})
    models: list[dict] = []
    for rows in families.values():
        models += [r for r in rows if r["resolve"]]
        models += sorted((r for r in rows if not r["resolve"]), key=lambda r: _claude_version(r["id"]), reverse=True)
    return models, default


class ClaudeCatalog:
    """A lista do Claude de cada conta, guardada em disco (`cache/modelos-claude.json`)."""

    def __init__(self, home: Path) -> None:
        self.path = home / "cache" / "modelos-claude.json"
        self.cwd = home / "juiz"
        self._lock = threading.Lock()
        self._reading: dict[str, threading.Lock] = {}
        self._failed: dict[str, float] = {}
        try:
            data = json.loads(self.path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            data = {}
        self._data: dict[str, dict] = {k: v for k, v in data.items() if isinstance(v, dict)} if isinstance(data, dict) else {}

    @staticmethod
    def _cli(env: dict[str, str]) -> str:
        """Muda quando o Claude Code se atualiza (o executável aponta para a pasta da versão)."""
        found = shutil.which("claude", path=env.get("PATH"))
        try:
            real = Path(found).resolve() if found else None
            return f"{real}@{real.stat().st_mtime_ns}" if real else ""
        except OSError:
            return ""

    def get(self, account: str, env: dict[str, str], force: bool = False) -> list[dict]:
        """A lista da conta. Vencida, devolve a guardada e lê a nova em segundo plano; sem nenhuma (ou
        com `force`), lê na hora. Vazia: a CLI não informou."""
        cli = self._cli(env)
        saved = self._data.get(account)
        fresh = bool(saved) and saved.get("cli") == cli and time.time() - float(saved.get("lida_em") or 0) < LIST_TTL
        if not force:
            if fresh:
                return saved["modelos"]
            if time.time() - self._failed.get(account, 0) < LIST_RETRY:
                return saved["modelos"] if saved else []
            if saved:
                threading.Thread(target=self._read, args=(account, env, cli), daemon=True, name="modelos-claude").start()
                return saved["modelos"]
        self._read(account, env, cli)
        return (self._data.get(account) or {}).get("modelos") or []

    def _read(self, account: str, env: dict[str, str], cli: str) -> None:
        with self._lock:
            turn = self._reading.setdefault(account, threading.Lock())
        asked = time.time()
        with turn:
            if float((self._data.get(account) or {}).get("lida_em") or 0) >= asked:
                return  # outra leitura terminou enquanto esta esperava a vez
            try:
                models = read_claude_models(env, self.cwd)
            except AjusteError:
                self._failed[account] = time.time()
                return
            with self._lock:
                self._failed.pop(account, None)
                self._data[account] = {"cli": cli, "lida_em": time.time(), "modelos": models}
                try:
                    self.path.parent.mkdir(parents=True, exist_ok=True)
                    part = self.path.with_suffix(".parte")
                    part.write_text(json.dumps(self._data, ensure_ascii=False), encoding="utf-8")
                    part.replace(self.path)
                except OSError:
                    pass  # sem disco, vale a da memória


def claude_defaults(folder: Path) -> dict:
    """O modelo e a força que a pessoa deixou como padrão nas settings do Claude da conta."""
    try:
        data = json.loads((folder / "settings.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        data = {}
    data = data if isinstance(data, dict) else {}
    model, effort = data.get("model"), data.get("effortLevel")
    return {
        "modelo": model if isinstance(model, str) and MODEL_RE.match(model) and model != "default" else None,
        "esforco": effort if effort in EFFORTS_BY_KIND["claude"] else None,
    }


# --- Codex ------------------------------------------------------------------------------------------


def codex_models(codex_home: Path) -> list[dict]:
    """Os modelos que o Codex lista no /model, com as forças de cada um (vazio sem o cache)."""
    try:
        data = json.loads((codex_home / "models_cache.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return []
    raw = data.get("models") if isinstance(data, dict) else data
    if not isinstance(raw, list):
        return []
    found: list[tuple[int, dict]] = []
    for index, model in enumerate(raw):
        if not isinstance(model, dict):
            continue
        slug = model.get("slug")
        if not isinstance(slug, str) or not MODEL_RE.match(slug) or model.get("visibility", "list") != "list":
            continue
        levels = [lvl.get("effort") for lvl in model.get("supported_reasoning_levels") or [] if isinstance(lvl, dict)]
        efforts = [e for e in CODEX_EFFORT_ORDER if e in levels]
        default = model.get("default_reasoning_level")
        priority = model.get("priority")
        found.append((
            priority if isinstance(priority, int) else 10_000 + index,
            {
                "id": slug,
                "nome": str(model.get("display_name") or slug),
                "esforcos": efforts,
                "esforco_padrao": default if default in efforts else None,
            },
        ))  # fmt: skip
    return [model for _, model in sorted(found, key=lambda pair: pair[0])]


def codex_defaults(codex_home: Path) -> dict:
    """O modelo e a força padrão do config.toml da conta (o que vale sem escolha na barra)."""
    try:
        with (codex_home / "config.toml").open("rb") as handle:
            config = tomllib.load(handle)
    except (OSError, tomllib.TOMLDecodeError):
        return {"modelo": None, "esforco": None}
    model, effort = config.get("model"), config.get("model_reasoning_effort")
    return {
        "modelo": model if isinstance(model, str) and model else None,
        "esforco": effort if isinstance(effort, str) and effort else None,
    }


def codex_exec_model(codex_home: Path) -> list[str]:
    """As flags de modelo de um `codex exec` da MÊTIS: nenhuma enquanto o padrão do config.toml vale.
    A OpenAI aposenta modelos, e o Codex recusa o pedido inteiro quando o padrão saiu da lista da
    conta ("model is not supported"): aí vai o mais novo da mesma família (gpt-5.6-sol → gpt-6.2-sol)
    ou, sem ela, o primeiro da lista. O config.toml da pessoa fica como está."""
    wanted, models = codex_defaults(codex_home)["modelo"], [m["id"] for m in codex_models(codex_home)]
    if not wanted or not models or wanted in models or "/" in wanted:
        return []
    family = wanted.rsplit("-", 1)[-1]
    return ["-m", next((m for m in models if m.rsplit("-", 1)[-1] == family), models[0])]


def catalog(kind: str, home: Path | None = None, claude: list[dict] | None = None) -> dict:
    """Modelos e forças de uma CLI, e o padrão dela. `home` é a pasta da conta na CLI; `claude`, a
    lista que o Claude Code informou. `da_cli`: a lista é a da CLI (dá para dizer que algo não está nela)."""
    if kind == "claude":
        efforts = list(EFFORTS_BY_KIND["claude"])
        defaults = claude_defaults(home) if home else {"modelo": None, "esforco": None}
        models, chosen = claude_models(claude or [])
        listed = bool(models)
        if not listed:
            models = [{**m, "esforcos": efforts, "esforco_padrao": None, "familia": m["nome"], "sem_forca": False, "resolve": None} for m in CLAUDE_MODELS]
        defaults["modelo"] = defaults["modelo"] or chosen
        return {"modelos": models, "esforcos": efforts, "padrao": defaults, "da_cli": listed}
    if kind == "codex":
        home = home or Path.home() / ".codex"
        models = codex_models(home)
        listed = bool(models)
        defaults = codex_defaults(home)
        efforts = [e for e in CODEX_EFFORT_ORDER if any(e in m["esforcos"] for m in models)] or ["low", "medium", "high", "xhigh"]
        # O padrão do config que não está na lista (um modelo novo, um nome antigo) também aparece.
        if defaults["modelo"] and MODEL_RE.match(defaults["modelo"]) and not any(m["id"] == defaults["modelo"] for m in models):
            models.append({"id": defaults["modelo"], "nome": defaults["modelo"], "esforcos": efforts, "esforco_padrao": None})
        return {"modelos": models, "esforcos": efforts, "padrao": defaults, "da_cli": listed}
    raise AjusteError("só o Claude e o Codex têm modelo e força")


def _key(model_id: str) -> str:
    """Compara sem maiúscula nem a data do lançamento (claude-haiku-4-5-20251001 é o claude-haiku-4-5)."""
    return re.sub(r"-\d{8}$", "", model_id.strip().lower())


def find(data: dict, modelo: str | None) -> dict | None:
    return next((m for m in data["modelos"] if modelo and _key(m["id"]) == _key(modelo)), None)


def missing(data: dict, kind: str, modelo: str | None) -> bool:
    """A versão não está na lista da CLI. Sem a lista, ou com um nome que a CLI resolve por conta
    própria (opusplan, best, um modelo de outro provedor), não dá para afirmar: False."""
    if not modelo or not data.get("da_cli") or find(data, modelo):
        return False
    if kind == "claude":
        return modelo.lower().startswith("claude-") or any(m["id"] == modelo.lower() for m in CLAUDE_MODELS)
    return "/" not in modelo


def name_of(data: dict, modelo: str) -> str:
    found = find(data, modelo)
    return found["nome"] if found else model_label(modelo)


def problem(data: dict, kind: str, modelo: str | None, esforco: str | None) -> str | None:
    """Por que esta escolha nova não serve (None: serve)."""
    cli = "Claude Code" if kind == "claude" else "Codex"
    if missing(data, kind, modelo):
        return f"o {name_of(data, modelo)} não está disponível no {cli} para esta conta: escolha outra versão"
    entry = find(data, modelo or data["padrao"].get("modelo"))
    if not esforco or entry is None:
        return None
    if entry.get("sem_forca"):
        return f"o {entry['nome']} não tem ajuste de força: deixe no padrão"
    if entry["esforcos"] and esforco not in entry["esforcos"]:
        accepted = ", ".join(EFFORT_NAMES.get(e, e).lower() for e in entry["esforcos"])
        return f"o {entry['nome']} não aceita a força {EFFORT_NAMES.get(esforco, esforco).lower()} (aceita {accepted})"
    return None


def notice(data: dict, kind: str, modelo: str | None) -> str | None:
    """O aviso da conversa que já usa uma versão fora da lista (None: nada a dizer)."""
    if not missing(data, kind, modelo):
        return None
    cli = "Claude Code" if kind == "claude" else "Codex"
    return f"O {name_of(data, modelo)} não está mais na lista do {cli} para esta conta. Se ele não responder, escolha outra versão no botão do modelo."


def validate(kind: str, modelo: str | None, esforco: str | None) -> tuple[str | None, str | None]:
    """Confere o pedido da barra; texto vazio volta ao padrão da CLI (None)."""
    modelo = (modelo or "").strip() or None
    esforco = (esforco or "").strip() or None
    if kind not in EFFORTS_BY_KIND:
        raise AjusteError("só o Claude e o Codex têm modelo e força")
    if modelo is not None and not MODEL_RE.match(modelo):
        raise AjusteError(f"modelo inválido: {modelo}")
    if esforco is not None and esforco not in EFFORTS_BY_KIND[kind]:
        raise AjusteError(f"força inválida para o {'Claude' if kind == 'claude' else 'Codex'}: {esforco}")
    return modelo, esforco
