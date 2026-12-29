"""Registro das sessões, contas, status dos agentes e eventos para a interface."""

from __future__ import annotations

import asyncio
import json
import re
import os
import shutil
import sys
import time
import tomllib
import uuid
from dataclasses import dataclass, field, replace
from pathlib import Path
from typing import Any, Callable

from . import maestri
from .accounts import PROVIDERS, AccountStore
from .agents import Agent, AgentError, agent_args, parse_env, split_args
from .claude_settings import claude_argv, mcp_args
from .codex_usage import read_codex_limits
from .config import Settings
from .ports import ports_by_session
from .guardiao_cliente import GuardiaoCliente, GuardiaoIndisponivel, PtyRemota
from .pty_session import BRACKETED_PASTE, Historico, PtySession
from .prefs import Prefs, codex_trust_args, permission_args, trust_claude_folder
from .model_usage import load_plan_usage, save_plan_usage
from .statusline import parse_statusline

# Variáveis que não podem vazar para os agentes. As ORCA_* (do app que a MÊTIS substituiu) ficam
# de fora para os ganchos que ele deixou no ~/.claude/settings.json não acharem a quem avisar:
# sem elas, cada gancho sai na hora, sem abrir nada nem esperar resposta. As do Claude Code são marcadores da sessão que
# abriu o núcleo: marcam sessão aninhada (desliga o histórico) e uma delas é token.
# Configuração do usuário (CLAUDE_CONFIG_DIR, ANTHROPIC_*, CLAUDE_CODE_USE_*) passa.
BLOCKED_ENV_PREFIXES = ("ORCA_", "HARNESS_")
BLOCKED_ENV_KEYS = {
    "CLAUDECODE",
    "CLAUDE_PID",
    "CLAUDE_EFFORT",
    "CLAUDE_CODE_CHILD_SESSION",
    "CLAUDE_CODE_ENTRYPOINT",
    "CLAUDE_CODE_EXECPATH",
    "CLAUDE_CODE_MESSAGING_SOCKET",
    "CLAUDE_CODE_MESSAGING_TOKEN",
    "CLAUDE_CODE_PLUGIN_DIRS",
    "CLAUDE_CODE_SESSION_ATTENDED",
    "CLAUDE_CODE_SESSION_ID",
    "CLAUDE_CODE_SSE_PORT",
    # Um núcleo Dev pode nascer dentro de um terminal da MÊTIS instalada. O token da
    # central daquela sessão nunca pertence aos filhos (shell ou outro agente).
    "METIS_MCP_TOKEN",
}

# Hook do Claude Code → status do agente na interface.
HOOK_STATUS = {
    "SessionStart": "waiting",
    "UserPromptSubmit": "working",
    "Stop": "waiting",
    "Notification": "waiting",
}

# Hook → atenção (v0.9.8, painel de agentes): o que o agente espera de você.
HOOK_ATTENTION = {
    "Stop": "terminou",
    "Notification": "pergunta",
    "UserPromptSubmit": None,
    "SessionStart": None,
}
#: O "estou esperando sua resposta" que o Claude manda depois de um minuto parado não é pergunta.
IDLE_NOTICE = "claude is waiting for your input"

KINDS = ("claude", "codex", "shell")
CODEX_POLL_SECONDS = 180
PORTS_POLL_SECONDS = 4
#: O Claude pode parar numa pergunta antes de abrir (confiar na pasta, retomar pelo resumo): nenhum
#: hook roda até você responder. De quanto em quanto o núcleo olha a tela, e quanto ela precisa parar.
OPENING_LOOK = 0.5
OPENING_QUIET = 0.8
#: Pedido inicial de uma CLI "outra": entra digitado quando a saída dela para por este tempo
#: (a tela já se desenhou), ou no limite, se ela não disser nada.
OTHER_PROMPT_QUIET = 1.5
OTHER_PROMPT_WAIT = 15.0
#: v1.8.0: entrega de mensagem ao Claude e ao Codex. Antes de a CLI ligar o modo cru e a colagem,
#: o texto se perde (o macOS corta a linha em 1024 bytes e a CLI descarta ao trocar de modo, ou ele
#: fica parado na caixa sem o Enter). Na primeira mensagem, a tela de abertura também precisa parar
#: de se desenhar por um instante, para a janela ver um menu (confiar na pasta, atualizar, hooks)
#: antes de o texto cair nele. Com menu na tela, a mensagem espera ele fechar.
DELIVER_READY_WAIT = 60.0
DELIVER_QUIET = 0.5
DELIVER_SETTLED_AFTER = 8.0
DELIVER_MENU_WAIT = 30 * 60.0
#: O menu precisa estar fechado por este tempo: a tela pisca enquanto a CLI redesenha.
DELIVER_MENU_SETTLE = 0.4
# v1.8.0: depois de um menu fechar, até quanto esperar a tela da CLI parar antes de escrever.
DELIVER_AFTER_MENU = 15.0
#: A5: depois de religar ao guardião, as mensagens esperam este tempo pela janela religar e dizer
#: se há um menu na tela do agente (ela manda o menu de novo ao religar o terminal).
REATTACH_MENU_WAIT = 4.0
#: F2 (MÊTIS nativa): os apps que abrem o terminal de uma sessão. Cada sessão fica aberta num só
#: por vez (o `dono`): dois apps na mesma sessão brigariam pelo tamanho do PTY.
CLIENTES = ("janela", "nativa")
#: Quanto o dono segura a sessão depois de o último terminal dele se desligar: uma queda curta da
#: ligação (o Mac acordando) não passa a sessão para o outro app.
DONO_FOLGA = 3.0
#: Depois de o núcleo reiniciar (A5), quanto o dono guardado espera o app dele religar.
DONO_RELIGAR = 20.0
#: Pausa entre a colagem e o Enter (as CLIs fecham a colagem antes de aceitar o Enter); cresce um
#: pouco com o tamanho, depois de a colagem inteira já ter saído para o terminal.
ENTER_GAP = 0.15


class UnknownKind(ValueError):
    pass


class ExecutableNotFound(RuntimeError):
    pass


class CommandError(ValueError):
    """Linha de comando de uma CLI "outra" (ou argumentos do agente) que não dá para rodar."""


#: Etiquetas de sessão que nunca hibernam: o motor das automações e as rotinas esperam por elas.
#: v1.9.0: o orquestrador do lote (tag "lote") espera as tarefas parado, e o núcleo escreve nele.
NO_HIBERNATE_TAGS = ("automacao", "rotina", "lote")
EFFORTS = ("low", "medium", "high", "xhigh")
#: v1.7.0: a força (nível de raciocínio) que cada CLI aceita. O Claude Code recebe `--effort` e
#: o `/effort`; o Codex, `model_reasoning_effort` (cada modelo aceita uma parte, na lista dele).
EFFORTS_BY_KIND: dict[str, tuple[str, ...]] = {
    "claude": ("low", "medium", "high", "xhigh", "max"),
    "codex": ("minimal", "low", "medium", "high", "xhigh", "max", "ultra"),
}
#: Nome de modelo que pode ir para a linha de comando e para o `/model` digitado no terminal.
#: A2: id de sessão que pode voltar depois de reiniciar o núcleo (o mesmo formato que nasce aqui).
SESSION_ID_RE = re.compile(r"^[A-Za-z0-9]{4,32}$")
MODEL_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._:/\[\]-]{0,79}$")


ANSI_RE = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]|\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)|\x1b[()][0-9A-Za-z]|\x1b[@-Z\\\]^_=>78]|[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]")
#: A CLI pula colunas em vez de escrever espaços, e pula linhas em vez de quebrá-las.
COLUMN_RE = re.compile(r"\x1b\[\d*[GC]")
PLACE_RE = re.compile(r"\x1b\[[\d;]*[Hf]")
#: Uma pergunta na tela: a opção marcada ("❯ No, exit", "❯ 1. Yes") e, no fim, a dica do Enter.
OPTION_RE = re.compile(r"^\s*[❯›▶]\s*\S")
CONFIRM_RE = re.compile(r"\benter to (confirm|select|submit|continue)\b", re.I)


class EventBus:
    """Eventos para a janela. Pode ser chamado de uma thread (ferramenta do MCP, varredura do
    Brain): aí o evento entra na fila pelo loop dono dela."""

    def __init__(self) -> None:
        self._subscribers: dict[asyncio.Queue[dict], asyncio.AbstractEventLoop | None] = {}
        #: v0.9.8: quem dentro do núcleo quer saber de cada evento (gatilhos das automações).
        self._listeners: list[Callable[[dict], None]] = []

    def listen(self, fn: Callable[[dict], None]) -> None:
        """Chama fn(evento) a cada publish, na thread de quem publica. fn não pode travar."""
        self._listeners.append(fn)

    def subscribe(self) -> asyncio.Queue[dict]:
        queue: asyncio.Queue[dict] = asyncio.Queue()
        try:
            loop = asyncio.get_running_loop()
        except RuntimeError:
            loop = None
        self._subscribers[queue] = loop
        return queue

    def unsubscribe(self, queue: asyncio.Queue[dict]) -> None:
        self._subscribers.pop(queue, None)

    @property
    def listeners(self) -> int:
        """Quantas janelas estão ligadas agora (0 = a MÊTIS está fechada e o núcleo segue sozinho)."""
        return len(self._subscribers)

    def publish(self, event: dict) -> None:
        try:
            current = asyncio.get_running_loop()
        except RuntimeError:
            current = None
        for queue, loop in list(self._subscribers.items()):
            if loop is not None and loop is not current:
                if not loop.is_closed():
                    loop.call_soon_threadsafe(queue.put_nowait, event)
            else:
                queue.put_nowait(event)
        for listener in list(self._listeners):
            try:
                listener(event)
            except Exception:  # noqa: BLE001 - quem escuta nunca derruba quem publica
                pass


def question_on_screen(lines: list[str]) -> bool:
    """A tela termina numa pergunta com opções? A dica do Enter fecha o menu: precisa ser a última linha,
    senão a pergunta já foi respondida e a CLI escreveu outra coisa embaixo."""
    return bool(lines) and bool(CONFIRM_RE.search(lines[-1])) and any(OPTION_RE.match(line) for line in lines[:-1])


@dataclass
class Session:
    id: str
    kind: str
    title: str
    cwd: str
    created_at: float
    #: O terminal: dentro do núcleo (`PtySession`) ou no guardião (`PtyRemota`, A5).
    pty: Historico
    account: str | None = None
    tag: str | None = None
    agent: str | None = None
    ports: list[int] = field(default_factory=list)
    status: str = "starting"
    statusline: dict | None = None
    exit_code: int | None = None
    #: v0.9.8: parada (SIGSTOP) depois de muito tempo esperando; qualquer escrita acorda.
    hibernando: bool = False
    #: v0.9.8: "pergunta" (Notification), "terminou" (Stop) ou None; e desde quando está assim.
    atencao: str | None = None
    status_desde: float = field(default_factory=time.time)
    #: Id da conversa do Codex (o thread-id que ele manda no notify a cada fim de turno). Com ele,
    #: dois Codex na mesma pasta não trocam de conversa ao copiar o id, retomar ou passar o trabalho.
    conversa: str | None = None
    #: v1.7.0: modelo e força escolhidos para esta conversa (na abertura ou na barra); None é o
    #: padrão da CLI. Valem só para a sessão e a acompanham quando ela reinicia ou continua.
    modelo: str | None = None
    esforco: str | None = None
    #: v1.7.0: o modo de permissão pedido para esta sessão (None é o dos Ajustes). Também vai
    #: junto quando ela reabre, para a troca de modelo não mudar o que o agente pode fazer.
    permissao: str | None = None
    #: v1.8.0: o menu que cada janela ligada vê na tela deste agente (a chave é a conexão do
    #: terminal), a fila das mensagens (uma por vez, cada uma com o próprio Enter) e se a CLI já
    #: ficou pronta para receber texto uma vez.
    menus: dict[int, bool] = field(default_factory=dict)
    menu_mudou: float = 0.0
    #: O Claude parou numa pergunta antes de abrir, vista pelo núcleo na tela. Vale até o primeiro hook.
    pergunta_abertura: bool = False
    entrega: asyncio.Lock | None = None
    pronta: bool = False
    #: A2: a sessão voltou depois de o núcleo reiniciar ("conversa", "nova", "shell") ou voltou
    #: depois de perder o turno que estava no meio ("interrompida"). None: aberta neste núcleo.
    reaberta: str | None = None
    #: A5: as mensagens da barra que esperam a vez (o guardião guarda uma cópia, para o núcleo
    #: seguinte entregar o que este não chegou a entregar) e o token da central de MCP da sessão.
    fila: list[dict] = field(default_factory=list)
    mcp_token: str | None = None
    #: F2: o app em que o terminal está aberto agora ("janela" ou "nativa"; None: em nenhum), os
    #: terminais ligados (conexão → app) com o que fecha cada um, e até quando o dono segura a
    #: sessão sem nenhum terminal ligado.
    dono: str | None = None
    vistas: dict[int, str] = field(default_factory=dict)
    expulsar: dict[int, Callable[[str], None]] = field(default_factory=dict)
    dono_ate: float = 0.0

    @property
    def menu_aberto(self) -> bool:
        """O que a janela disse vale mais; sem ela (fechada, ou sem ver o menu), o que o núcleo leu."""
        return any(self.menus.values()) if self.menus else self.pergunta_abertura

    def to_dict(self) -> dict[str, Any]:
        return {
            "id": self.id,
            "kind": self.kind,
            "title": self.title,
            "cwd": self.cwd,
            "created_at": self.created_at,
            "account": self.account,
            "tag": self.tag,
            "agent": self.agent,
            "ports": self.ports,
            "status": self.status,
            "statusline": self.statusline,
            "exit_code": self.exit_code,
            "pid": self.pty.pid,
            "hibernando": self.hibernando,
            "atencao": self.atencao,
            "status_desde": self.status_desde,
            "modelo": self.modelo,
            "esforco": self.esforco,
            "reaberta": self.reaberta,
            "dono": self.dono,
        }


@dataclass
class Usage:
    """Uso do plano por provedor e por conta. Os limites são da conta, não da sessão."""

    claude: dict[str, dict] = field(default_factory=dict)
    codex: dict[str, dict] = field(default_factory=dict)

    def to_dict(self) -> dict:
        return {"claude": self.claude, "codex": self.codex}


def _venv_bin() -> str | None:
    """Pasta bin do ambiente virtual do núcleo (o `uv run` a põe na frente do PATH)."""
    return str(Path(sys.prefix) / "bin") if sys.prefix != sys.base_prefix else None


def clean_env() -> dict[str, str]:
    env = {
        key: value
        for key, value in os.environ.items()
        if not key.startswith(BLOCKED_ENV_PREFIXES) and key not in BLOCKED_ENV_KEYS
    }
    # Sem isso, `python3` e `pip` nos terminais seriam os do núcleo, não os do usuário.
    venv_bin = _venv_bin()
    if venv_bin and "PATH" in env:
        env["PATH"] = os.pathsep.join(p for p in env["PATH"].split(os.pathsep) if p and p != venv_bin)
    if env.get("VIRTUAL_ENV") == sys.prefix:
        del env["VIRTUAL_ENV"]
    return env


def child_env(settings: Settings, session_id: str, extra: dict[str, str] | None = None) -> dict[str, str]:
    env = clean_env()
    env.update(extra or {})
    env.update(
        {
            "TERM": "xterm-256color",
            "COLORTERM": "truecolor",
            "LANG": env.get("LANG") or "pt_BR.UTF-8",
            # No fim, para nunca passar na frente de um comando do usuário.
            "PATH": f"{env.get('PATH') or '/usr/bin:/bin'}:{settings.relay_path.parent}",
            "HARNESS_SESSION_ID": session_id,
            "HARNESS_CORE_URL": settings.url,
            "HARNESS_TOKEN": settings.token,
        }
    )
    return env


def codex_notify_args(relay: Path, config_file: Path) -> list[str]:
    """Aviso do Codex (v0.9.4): ele não tem hooks, mas chama o programa do `notify` ao fim
    de cada turno, com um JSON no último argumento. A sessão passa a chamar o relay da MÊTIS,
    que avisa o núcleo e em seguida chama o `notify` que já estava no config.toml da conta
    (o do Computer Use do Codex, por exemplo), para não desligar o que o Pedro já usa."""
    try:
        with config_file.open("rb") as handle:
            current = tomllib.load(handle).get("notify")
    except (OSError, tomllib.TOMLDecodeError):
        current = None
    chained = [str(x) for x in current] if isinstance(current, list) and all(isinstance(x, str) for x in current) else []
    # Lista de strings em JSON é um array válido em TOML.
    return ["-c", "notify=" + json.dumps([str(relay), "codex", *chained], ensure_ascii=False)]


def resolve_argv(kind: str, settings: Settings) -> list[str]:
    if kind in ("claude", "codex"):
        executable = shutil.which(kind)
        if not executable:
            raise ExecutableNotFound(f"{kind} não encontrado no PATH")
        return claude_argv(executable, settings.relay_path) if kind == "claude" else [executable]
    if kind == "shell":
        return [os.environ.get("SHELL") or "/bin/zsh", "-l"]
    raise UnknownKind(kind)


class SessionManager:
    def __init__(self, settings: Settings, accounts: AccountStore | None = None) -> None:
        self.settings = settings
        self.accounts = accounts or AccountStore(settings.home)
        self.sessions: dict[str, Session] = {}
        self.events = EventBus()
        # v1.8.0: as entregas em andamento (o loop só guarda referência fraca às tarefas).
        self._deliveries: set[asyncio.Future] = set()
        # v0.9.9: o último limite visto do Claude volta depois de reiniciar (só vem da statusline).
        self.usage = Usage(claude=load_plan_usage(settings.home))
        # Central de MCP: dá um token por sessão de agente e esquece ao fechar (ligada pelo app).
        self.mcp_token: Callable[[str], str] | None = None
        self.mcp_forget: Callable[[str], None] | None = None
        #: A5: aceita de novo o token de uma sessão religada (o agente segue com o mesmo).
        self.mcp_adopt: Callable[[str, str], None] | None = None
        #: A5: o guardião dos terminais (ligado pelo app). Sem ele, os terminais nascem no núcleo.
        self.guardiao: GuardiaoCliente | None = None
        # Ajustes (v0.9.2): modo de permissão e pastas confiáveis (ligados pelo app).
        self.prefs = Prefs(settings.home)
        self.trusted_roots: Callable[[], list[str]] = lambda: [str(settings.worktrees)]
        # Mudança de estado de uma sessão (antes, depois) e hook recebido (nome, mensagem, aviso).
        self.on_status: Callable[[Session, str, str], None] | None = None
        self.on_hook: Callable[[Session, str, str | None, dict | None], None] | None = None
        #: v1.16.0: o aviso do Mac que o hook pede, já no padrão de `avisos.py` (título, subtítulo
        #: com a sessão de origem e corpo), ou None. Vai no evento `session.hook` para a janela
        #: avisar com o mesmo texto que o núcleo usa com ela fechada.
        self.describe_hook: Callable[[Session, str, str | None, dict], dict | None] | None = None
        #: v0.9.8: a Atividade dos agentes ("inicio", "hook", "saiu", "hibernou", "acordou").
        self.on_activity: Callable[[Session, str, dict], None] | None = None

    # --- sessões -----------------------------------------------------------

    def list(self) -> list[dict]:
        return [s.to_dict() for s in sorted(self.sessions.values(), key=lambda s: s.created_at)]

    def get(self, session_id: str) -> Session | None:
        return self.sessions.get(session_id)

    def session_env(self, kind: str, session_id: str, account_id: str | None) -> tuple[dict[str, str], str | None]:
        """Ambiente do processo e a conta usada (só Claude e Codex têm conta)."""
        if kind not in PROVIDERS:
            return child_env(self.settings, session_id), None
        account = self.accounts.get(kind, account_id) if account_id else self.accounts.active(kind)
        return child_env(self.settings, session_id, self.accounts.env(kind, account)), account.id

    def create(
        self,
        kind: str,
        cwd: str | None = None,
        cols: int = 120,
        rows: int = 32,
        title: str | None = None,
        account_id: str | None = None,
        tag: str | None = None,
        agent: Agent | None = None,
        prompt: str | None = None,
        resume: str | None = None,
        permission: str | None = None,
        extra_args: list[str] | None = None,
        model: str | None = None,
        effort: str | None = None,
        session_id: str | None = None,
    ) -> Session:
        """`session_id` (A2): o id que a sessão tinha no núcleo anterior. Reaberta com o mesmo id,
        ela volta à mesma aba e ao mesmo painel da divisão, que a janela guarda pelo id."""
        other_cli = agent is not None and agent.cli == "outra"
        if agent is not None:
            kind = agent.cli
            cwd = cwd or agent.folder or None
            title = title or agent.name
            account_id = account_id or agent.account or None
            if model and kind in PROVIDERS:
                agent = replace(agent, model=model)  # o modelo do pedido vence o do agente
        if kind != "outra" and kind not in KINDS:
            raise UnknownKind(kind)
        if session_id is None or not SESSION_ID_RE.match(session_id) or session_id in self.sessions:
            session_id = uuid.uuid4().hex[:8]
        workdir = str(Path(cwd or Path.home()).expanduser())
        try:
            agent_env = parse_env(agent.env) if agent is not None else {}
            if kind == "outra":
                # v0.9.8: qualquer CLI de agente, num terminal comum (sem a central de MCP).
                argv = split_args(agent.command if agent else "", "o comando") + split_args(agent.args if agent else "")
                if not argv:
                    raise CommandError("o agente não tem a linha de comando da CLI")
                found = shutil.which(argv[0])
                if not found:
                    raise CommandError(f"não achei {argv[0]} no PATH")
                argv[0] = found
                kind = "shell"
            else:
                argv = resolve_argv(kind, self.settings)
                if agent is not None:
                    argv = argv + agent_args(agent)
        except AgentError as exc:
            raise CommandError(str(exc)) from exc
        if model and kind in PROVIDERS and not MODEL_RE.match(model):
            raise CommandError(f"modelo inválido: {model}")
        if model and kind in PROVIDERS and (agent is None or not agent.model):
            argv = argv + (["--model", model] if kind == "claude" else ["-m", model])
        if effort and kind in PROVIDERS:
            if effort not in EFFORTS_BY_KIND[kind]:
                raise CommandError(f"esforço inválido: {effort}")
            # v1.7.0: o Claude também recebe a força (antes ela só valia para o Codex).
            argv = argv + (["--effort", effort] if kind == "claude" else ["-c", f'model_reasoning_effort="{effort}"'])
        env, account = self.session_env(kind, session_id, account_id)
        env.update(agent_env)
        if kind in PROVIDERS:
            prefs = self.prefs.get()
            argv = argv + permission_args(kind, permission or prefs[f"permissao_{kind}"])
            if prefs["confiar_pastas"] and self._trusted(workdir):
                if kind == "claude":
                    folder = env.get("CLAUDE_CONFIG_DIR")
                    trust_claude_folder(Path(folder) / ".claude.json" if folder else self.settings.claude_json, workdir)
                else:
                    argv = argv + codex_trust_args(workdir)
            if kind == "codex":
                codex_home = Path(env["CODEX_HOME"]) if env.get("CODEX_HOME") else Path.home() / ".codex"
                argv = argv + codex_notify_args(self.settings.relay_path, codex_home / "config.toml")
                # v1.6.0: as skills do Maestri ficam desligadas (falam com os agentes do canvas dele).
                argv = argv + maestri.codex_args([Path.home() / ".agents" / "skills", codex_home / "skills"], codex_home / "config.toml")
            if extra_args:
                argv = argv + list(extra_args)
            if resume:
                # Retomar: no Claude é --resume <id>; no Codex, o subcomando `codex resume <id>`.
                argv = argv + ["--resume", resume] if kind == "claude" else [argv[0], "resume", resume, *argv[1:]]
        token = None
        if kind in ("claude", "codex") and self.mcp_token is not None:
            token = self.mcp_token(session_id)
            argv = argv + mcp_args(kind, self.settings.url, token)
            env["METIS_MCP_TOKEN"] = token
        if prompt and kind in ("claude", "codex") and not resume:
            # Primeira mensagem da sessão interativa (rotinas). Vai logo depois do executável:
            # no Claude, o --mcp-config aceita vários valores e engoliria o que viesse depois.
            argv = [argv[0], prompt, *argv[1:]]
        pty = self._new_pty(session_id, argv, workdir, env, cols, rows)
        pty.on_wake = lambda: self._woke(session_id)
        default_title = {"claude": "Claude", "codex": "Codex"}.get(kind, Path(argv[0]).name)
        session = Session(
            id=session_id,
            kind=kind,
            title=self._unique_title(title or default_title),
            cwd=workdir,
            created_at=time.time(),
            pty=pty,
            account=account,
            tag=tag,
            agent=agent.id if agent else None,
            status="starting" if kind == "claude" else "running",
            mcp_token=token,
        )
        if kind == "codex" and resume:
            session.conversa = resume  # v1.2.0: a conversa retomada já é conhecida, antes do primeiro turno
        if kind in PROVIDERS:
            session.modelo = model or (agent.model if agent is not None and agent.model else None)
            session.esforco = effort or None
            session.permissao = permission or None
        self.sessions[session_id] = session
        if isinstance(pty, PtyRemota):
            pty.meta = self.meta(session)  # vai junto no `abrir`
        try:
            pty.start()
        except BaseException:
            self.sessions.pop(session_id, None)
            raise
        if prompt and other_cli:
            # A CLI "outra" não tem flag conhecida para o pedido: ele entra digitado, como se viesse
            # da barra, quando ela terminar de se desenhar (antes, ele sumia sem aviso).
            asyncio.get_running_loop().call_later(0.25, self._type_prompt, session_id, prompt, time.time() + OTHER_PROMPT_WAIT)
        if kind == "claude":
            asyncio.get_running_loop().call_later(OPENING_LOOK, self._watch_opening, session_id)
        self.events.publish({"type": "session.created", "session": session.to_dict()})
        self._activity(session, "inicio")
        return session

    def _new_pty(self, session_id: str, argv: list[str], cwd: str, env: dict[str, str], cols: int, rows: int) -> Historico:
        """A5: o terminal nasce no guardião (sobrevive a reiniciar o núcleo). Sem guardião (desligado
        nos Ajustes do ambiente, ou ele não subiu), nasce no núcleo, como antes."""
        on_exit = lambda code: self._on_exit(session_id, code)  # noqa: E731
        if self.guardiao is not None:
            try:
                self.guardiao.conectar()
                return PtyRemota(self.guardiao, session_id, argv, cwd, env, cols, rows, on_exit)
            except (GuardiaoIndisponivel, OSError) as exc:
                print(f"metis: guardião dos terminais indisponível ({exc}); o terminal abre no núcleo", flush=True)
        return PtySession(argv=argv, cwd=cwd, env=env, cols=cols, rows=rows, on_exit=on_exit)

    # --- A5: o que o guardião guarda para o núcleo seguinte -----------------------------------

    #: O que vai na `meta` de cada sessão (o resto vem do próprio terminal: pasta, tamanho, pid).
    META_FIELDS = ("kind", "title", "created_at", "account", "tag", "agent", "status", "statusline", "exit_code",
                   "atencao", "status_desde", "conversa", "modelo", "esforco", "permissao", "pronta", "reaberta",
                   "mcp_token", "dono", "pergunta_abertura")  # fmt: skip

    def meta(self, session: Session) -> dict:
        return {name: getattr(session, name) for name in self.META_FIELDS}

    def _sync(self, session: Session) -> None:
        """Manda ao guardião o que o núcleo sabe da sessão (estado, conversa, atenção)."""
        pty = getattr(session, "pty", None)
        if isinstance(pty, PtyRemota) and pty.alive:
            pty.save_meta(self.meta(session))

    def adopt(self, states: list[dict]) -> list[Session]:
        """Depois de reiniciar: as sessões cujos terminais seguiram vivos no guardião voltam com o
        mesmo id, estado e histórico, e as mensagens da barra que esperavam a vez são entregues."""
        adopted: list[Session] = []
        assert self.guardiao is not None
        for state in sorted(states, key=lambda st: (st.get("meta") or {}).get("created_at") or 0):
            session_id = str(state.get("id") or "")
            if not session_id or session_id in self.sessions:
                continue
            meta = state.get("meta") or {}
            pty = PtyRemota.adotar(self.guardiao, state, on_exit=lambda code, sid=session_id: self._on_exit(sid, code))
            pty.on_wake = lambda sid=session_id: self._woke(sid)
            kind = meta.get("kind") if meta.get("kind") in KINDS else "shell"
            session = Session(
                id=session_id,
                kind=kind,
                title=self._unique_title(str(meta.get("title") or {"claude": "Claude", "codex": "Codex"}.get(kind, "Terminal"))),
                cwd=pty.cwd,
                created_at=float(meta.get("created_at") or time.time()),
                pty=pty,
            )
            for name in ("account", "tag", "agent", "statusline", "atencao", "conversa", "modelo", "esforco", "permissao", "reaberta", "mcp_token"):
                if meta.get(name) is not None:
                    setattr(session, name, meta[name])
            session.status = str(meta.get("status") or ("starting" if kind == "claude" else "running"))
            session.status_desde = float(meta.get("status_desde") or session.created_at)
            session.pronta = bool(meta.get("pronta"))
            session.pergunta_abertura = bool(meta.get("pergunta_abertura"))
            session.hibernando = pty.paused
            # F2: o app que tinha o terminal aberto segura a sessão até religar (ou desistir).
            if meta.get("dono") in CLIENTES:
                session.dono = meta["dono"]
                session.dono_ate = time.monotonic() + DONO_RELIGAR
                self._conferir_dono_depois(session_id, DONO_RELIGAR)
            # O menu que a janela via morreu com o núcleo anterior: até ela religar e contar de novo,
            # a entrega segura como se um menu tivesse acabado de mudar.
            session.menu_mudou = time.monotonic() + REATTACH_MENU_WAIT
            if not pty.alive:
                session.status, session.exit_code = "exited", pty.exit_code
            if session.mcp_token and self.mcp_adopt is not None:
                self.mcp_adopt(session_id, session.mcp_token)
            self.sessions[session_id] = session
            if kind == "claude" and session.status == "starting" and pty._loop is not None:
                pty._loop.call_soon_threadsafe(self._watch_opening, session_id)
            self.events.publish({"type": "session.created", "session": session.to_dict()})
            for item in state.get("fila") or []:
                if isinstance(item, dict) and item.get("id") and pty.alive:
                    session.fila.append(item)
                    self._schedule(session, item, new=False)
            adopted.append(session)
        return adopted

    def detach(self) -> int:
        """A5: o núcleo vai reiniciar. Guarda no guardião o estado de cada sessão e se solta dele;
        os terminais seguem vivos para o núcleo seguinte. Devolve quantos seguem."""
        if self.guardiao is None or not self.guardiao.conectado:
            return 0
        alive = 0
        for session in self.sessions.values():
            if isinstance(session.pty, PtyRemota) and session.pty.alive:
                self._sync(session)
                alive += 1
        self.guardiao.soltar()
        return alive

    def _type_prompt(self, session_id: str, prompt: str, deadline: float) -> None:
        """Digita o pedido inicial de uma CLI "outra" quando a saída dela para por um instante
        (ou no limite). Com a colagem ligada pela CLI vai inteiro; sem ela, numa linha só, para
        cada quebra de linha não virar um Enter."""
        session = self.sessions.get(session_id)
        if session is None or not session.pty.alive or session.pty._loop is None:
            return
        pty, now = session.pty, time.time()
        if now < deadline and (not pty._buffer or now - pty.last_output < OTHER_PROMPT_QUIET):
            pty._loop.call_later(0.25, self._type_prompt, session_id, prompt, deadline)
            return
        paste = pty.modes.get(BRACKETED_PASTE)
        self.send_text(session_id, prompt if paste else " ".join(prompt.split()), paste=paste)

    def _activity(self, session: Session, kind: str, data: dict | None = None) -> None:
        if self.on_activity is None:
            return
        try:
            self.on_activity(session, kind, data or {})
        except Exception:  # a Atividade nunca derruba a sessão
            pass

    def _trusted(self, folder: str) -> bool:
        """Pasta de um projeto da MÊTIS ou de uma worktree dele: entra como confiável na CLI."""
        target = Path(folder).resolve()
        for root in self.trusted_roots():
            try:
                target.relative_to(Path(root).expanduser().resolve())
                return True
            except ValueError:
                continue
        return False

    def _unique_title(self, base: str) -> str:
        """Claude, Claude 2, Claude 3…: abas e a barra de entrada precisam distinguir."""
        taken = {s.title for s in self.sessions.values()}
        title, n = base, 2
        while title in taken:
            title, n = f"{base} {n}", n + 1
        return title

    def send_text(self, session_id: str, text: str, paste: bool = True, enter: bool = True, force: bool = False) -> bool:
        """Mensagem para a sessão como se viesse da barra de baixo: colagem e, logo depois, Enter.

        `paste=False` digita o texto puro, linha a linha: é o caso de um shell que acabou de
        nascer e ainda não ligou o modo de colagem (as marcas apareceriam como lixo na tela).
        `enter=False` só cola (o ⌥⏎ da barra). `force` manda mesmo com um menu na tela: a barra
        decidiu escrever nele (a opção marcada é a de escrever uma resposta).

        v1.8.0: a entrega é do núcleo, que vê o terminal. No Claude e no Codex ela espera a CLI
        ficar pronta e o menu fechar; as mensagens vão uma por vez (duas seguidas não se juntam
        numa só), e o Enter só sai depois de a colagem inteira ter chegado ao terminal.

        Pode vir de uma rota síncrona (thread): a escrita vai pelo loop dono do terminal, que é
        quem pode registrar a espera de escrita do PTY."""
        session = self.sessions.get(session_id)
        loop = session.pty._loop if session is not None else None
        if session is None or not session.pty.alive or loop is None or loop.is_closed():
            return False
        item = {"id": uuid.uuid4().hex[:12], "texto": text.replace("\x1b", ""), "paste": paste, "enter": enter, "force": force}
        self._schedule(session, item, new=True)
        return True

    def _schedule(self, session: Session, item: dict, new: bool) -> None:
        """Põe a entrega na fila da sessão, no loop dono do terminal (a rota pode ser de outra thread).
        A5: `new` é a mensagem que acabou de chegar; as que voltam do guardião já estão guardadas lá."""
        loop = session.pty._loop
        if loop is None or loop.is_closed():
            return
        future = asyncio.run_coroutine_threadsafe(self._deliver(session, item, new), loop)
        self._deliveries.add(future)
        future.add_done_callback(self._deliveries.discard)

    async def _deliver(self, session: Session, item: dict, new: bool = True) -> None:
        pty = session.pty
        if new:
            # Antes de qualquer espera: se o núcleo reiniciar enquanto ela espera a CLI ficar pronta
            # ou o menu fechar, o guardião a devolve ao núcleo seguinte.
            session.fila.append(item)
            pty.queue_message(item)
        if session.entrega is None:
            session.entrega = asyncio.Lock()
        async with session.entrega:
            if session.kind in PROVIDERS:
                await self._until_ready(session, bool(item.get("force")))
            if item in session.fila:
                session.fila.remove(item)
            if not pty.alive:
                pty.drop_message(item["id"])
                return
            text = str(item.get("texto") or "")
            if item.get("paste", True):
                # Como o xterm cola: cada quebra de linha vira \r, e entre as marcas quando a CLI pede.
                body = text.replace("\r\n", "\n").replace("\n", "\r").encode("utf-8", "replace")
                payload = b"\x1b[200~" + body + b"\x1b[201~" if pty.modes.get(BRACKETED_PASTE) else body
            else:
                payload = "\r".join(text.splitlines()).encode("utf-8", "replace")
            # A colagem, a espera de ela chegar ao terminal, a pausa e o Enter (no guardião, de uma vez).
            entered = await pty.deliver(payload, bool(item.get("enter", True)), ENTER_GAP + min(0.85, len(payload) / 120_000), item["id"])
            if entered:
                self.note_input(session.id, "\r")

    async def _until_ready(self, session: Session, force: bool) -> None:
        """Espera o Claude ou o Codex poder receber texto: modo cru, colagem ligada e, na primeira
        vez, a tela de abertura parada. Depois, espera o menu que a janela vê na tela fechar."""
        pty = session.pty
        deadline = time.monotonic() + DELIVER_READY_WAIT
        while pty.alive and not session.pronta and time.monotonic() < deadline:
            settled = (
                time.time() - pty.last_output >= DELIVER_QUIET
                or time.time() - session.created_at >= DELIVER_SETTLED_AFTER
                or (session.kind == "claude" and session.status != "starting" and not session.pergunta_abertura)
            )
            if pty.input_raw and pty.modes.get(BRACKETED_PASTE) and settled:
                break
            await asyncio.sleep(0.05)
        session.pronta = True  # no limite, vai assim mesmo (e não espera de novo)
        if force:
            return
        deadline = time.monotonic() + DELIVER_MENU_WAIT

        def holding() -> bool:
            return session.menu_aberto or time.monotonic() - session.menu_mudou < DELIVER_MENU_SETTLE

        while pty.alive and holding() and time.monotonic() < deadline:
            # Fechado o menu, a CLI pode estar terminando de abrir (o Codex depois do aviso de
            # atualização e da revisão de hooks liga os MCPs): o Enter que chega nesse meio some e a
            # mensagem fica parada na caixa. Espera a tela parar de novo, e outro menu que abrir.
            while pty.alive and holding() and time.monotonic() < deadline:
                await asyncio.sleep(0.1)
            calm = time.monotonic() + DELIVER_AFTER_MENU
            while (
                pty.alive
                and not session.menu_aberto
                and time.time() - pty.last_output < DELIVER_QUIET
                and time.monotonic() < calm
            ):
                await asyncio.sleep(0.05)

    def _watch_opening(self, session_id: str, seen: float = 0.0) -> None:
        """O Claude que ainda não abriu pode estar parado numa pergunta (confiar na pasta). Nenhum hook
        roda antes da resposta, então quem percebe é o núcleo, lendo a tela quando ela para: a sessão
        passa a esperar você, e a mensagem da barra não cai na pergunta (o Enter escolheria "No, exit")."""
        session = self.sessions.get(session_id)
        if session is None or not session.pty.alive or session.pty._loop is None or session.status != "starting":
            return
        last = session.pty.last_output
        if last != seen and time.time() - last >= OPENING_QUIET:
            seen = last
            if question_on_screen(self.tail_lines(session_id, 24)):
                session.pergunta_abertura = True
                session.atencao = "pergunta"
                self._set_status(session, "waiting")
                return
        session.pty._loop.call_later(OPENING_LOOK, self._watch_opening, session_id, seen)

    def _opened(self, session: Session) -> bool:
        """O primeiro sinal do Claude depois da pergunta da abertura: ela foi respondida."""
        if not session.pergunta_abertura:
            return False
        session.pergunta_abertura = False
        session.menu_mudou = time.monotonic()  # a mensagem que esperava ainda espera a tela parar
        return True

    def note_menu(self, session_id: str, viewer: int, open_: bool | None) -> None:
        """O que a janela vê na tela do agente: menu aberto ou não (None: a janela se desligou)."""
        session = self.sessions.get(session_id)
        if session is None:
            return
        if open_ is None:
            session.menus.pop(viewer, None)
        elif session.menus.get(viewer) != open_:
            session.menus[viewer] = open_
            session.menu_mudou = time.monotonic()

    # --- F2: um app por sessão ---------------------------------------------------------------

    def entrar(self, session_id: str, viewer: int, cliente: str, tomar: bool, expulsar: Callable[[str], None]) -> str | None:
        """Um terminal de `cliente` quer se ligar à sessão. Devolve None se pode, ou o app que está
        com ela. Com `tomar` (o Pedro abriu a sessão neste app), os terminais do outro app são
        fechados (eles mostram "aberta na outra MÊTIS") e a sessão passa para este."""
        session = self.sessions.get(session_id)
        if session is None:
            return None
        outros = [v for v, c in session.vistas.items() if c != cliente]
        segura = session.dono not in (None, cliente) and (outros or time.monotonic() < session.dono_ate)
        if segura and not tomar:
            return session.dono
        for v in outros:
            session.vistas.pop(v, None)
            session.menus.pop(v, None)
            fechar = session.expulsar.pop(v, None)
            if fechar is not None:
                try:
                    fechar(cliente)
                except Exception:  # noqa: BLE001 - a conexão do outro já pode ter caído
                    pass
        session.vistas[viewer] = cliente
        session.expulsar[viewer] = expulsar
        session.dono_ate = 0.0
        self._mudar_dono(session, cliente)
        return None

    def sair(self, session_id: str, viewer: int) -> None:
        """O terminal se desligou. Sem nenhum outro do dono, a sessão fica com ele por `DONO_FOLGA` e
        depois fica livre (o outro app religa sozinho ao ver o evento)."""
        session = self.sessions.get(session_id)
        if session is None:
            return
        session.vistas.pop(viewer, None)
        session.expulsar.pop(viewer, None)
        if session.dono is not None and session.dono not in session.vistas.values():
            session.dono_ate = time.monotonic() + DONO_FOLGA
            self._conferir_dono_depois(session_id, DONO_FOLGA)

    def _conferir_dono_depois(self, session_id: str, segundos: float) -> None:
        try:
            loop = asyncio.get_running_loop()
        except RuntimeError:
            return  # sem laço (adoção fora dele): a folga vence sozinha no próximo `entrar`
        loop.call_later(segundos + 0.05, self._conferir_dono, session_id)

    def _conferir_dono(self, session_id: str) -> None:
        session = self.sessions.get(session_id)
        if session is None or session.dono is None or session.dono in session.vistas.values():
            return
        if time.monotonic() < session.dono_ate:
            return
        self._mudar_dono(session, None)

    def _mudar_dono(self, session: Session, dono: str | None) -> None:
        if session.dono == dono:
            return
        session.dono = dono
        self._sync(session)
        self.events.publish({"type": "session.dono", "id": session.id, "dono": dono})

    def tail_lines(self, session_id: str, count: int = 8) -> list[str]:
        """O fim do terminal sem cores nem comandos de tela (aproximado: a TUI redesenha a tela)."""
        session = self.sessions.get(session_id)
        if session is None:
            return []
        raw = bytes(session.pty._buffer[-24000:]).decode("utf-8", errors="replace")
        text = ANSI_RE.sub("", PLACE_RE.sub("\n", COLUMN_RE.sub(" ", raw)))
        lines = []
        for line in text.split("\n"):
            # O terminal põe um \r a mais quando a CLI já manda \r\n: só conta o que vem no meio da linha.
            line = line.rstrip("\r").rsplit("\r", 1)[-1].rstrip()
            if line.strip() and not set(line.strip()) <= set("─━═-_│ "):
                lines.append(line[:200])
        return lines[-count:]

    async def close(self, session_id: str) -> bool:
        session = self.sessions.pop(session_id, None)
        if session is None:
            return False
        if session.hibernando:
            session.pty.resume()  # acorda antes de terminar
            session.hibernando = False
        await session.pty.terminate()
        session.pty.discard()
        if self.mcp_forget is not None:
            self.mcp_forget(session_id)
        self.events.publish({"type": "session.closed", "id": session_id})
        return True

    async def close_all(self) -> None:
        for session_id in list(self.sessions):
            await self.close(session_id)

    # --- hibernação (v0.9.8) -------------------------------------------------

    def hibernate_idle(self, now: float | None = None) -> list[str]:
        """Para (SIGSTOP) os agentes que esperam há mais de hibernar_min minutos sem saída nem
        entrada. Fora: automações e rotinas, que o núcleo espera. Devolve os ids parados."""
        minutes = int(self.prefs.get().get("hibernar_min") or 0)
        if minutes <= 0:
            return []
        now = time.time() if now is None else now
        stopped: list[str] = []
        for session in list(self.sessions.values()):
            if (
                session.kind in PROVIDERS
                and session.pty.alive
                and session.status == "waiting"
                and not session.hibernando
                and session.tag not in NO_HIBERNATE_TAGS
                # Porta aberta é servidor que o agente subiu (npm run dev): o SIGSTOP vai para o
                # grupo inteiro e o derrubaria junto.
                and not session.ports
                and now - session.pty.last_activity >= minutes * 60
                and session.pty.pause()
            ):
                session.hibernando = True
                self.events.publish({"type": "session.hibernate", "id": session.id, "hibernando": True})
                self._activity(session, "hibernou")
                stopped.append(session.id)
        return stopped

    def wake(self, session_id: str) -> Session | None:
        """Acorda um agente que hibernava (a tela pede ao focar o terminal)."""
        session = self.sessions.get(session_id)
        if session is None:
            return None
        if session.hibernando:
            session.pty.resume()
            # Acordar conta como atividade: sem isso, a próxima volta do hibernate_watch (até 30 s)
            # pararia o agente de novo, porque a última entrada e a última saída continuam antigas.
            session.pty.last_input = time.time()
            self._woke(session_id)
        return session

    def _woke(self, session_id: str) -> None:
        session = self.sessions.get(session_id)
        if session is None or not session.hibernando:
            return
        session.hibernando = False
        self.events.publish({"type": "session.hibernate", "id": session_id, "hibernando": False})
        self._activity(session, "acordou")

    def _set_status(self, session: Session, status: str) -> None:
        if session.status == status:
            return
        before, session.status = session.status, status
        session.status_desde = time.time()
        if status == "working":
            session.atencao = None  # voltou a trabalhar: não espera mais nada de você
        event: dict[str, Any] = {"type": "session.status", "id": session.id, "status": status, "atencao": session.atencao, "status_desde": session.status_desde}
        if status == "exited":
            event["exit_code"] = session.exit_code  # a faixa do agente que saiu mostra o código
        self._sync(session)
        self.events.publish(event)
        if self.on_status is not None:
            self.on_status(session, before, status)
        if status == "exited":
            self._activity(session, "saiu")

    def _publish_attention(self, session: Session) -> None:
        """O estado é o mesmo, mas mudou o que o agente espera de você."""
        session.status_desde = time.time()
        self._sync(session)
        self.events.publish(
            {"type": "session.status", "id": session.id, "status": session.status, "atencao": session.atencao, "status_desde": session.status_desde}
        )

    def _on_exit(self, session_id: str, code: int | None) -> None:
        session = self.sessions.get(session_id)
        if session is None:
            return
        session.exit_code = code
        if self._opened(session):
            session.atencao = None  # saiu pela pergunta da abertura ("No, exit"): não espera mais nada
        self._set_status(session, "exited")

    # --- telemetria do Claude Code -----------------------------------------

    def record_statusline(self, session_id: str, payload: dict) -> dict | None:
        session = self.sessions.get(session_id)
        if session is None:
            return None
        parsed = parse_statusline(payload)
        before_line = session.statusline or {}
        session.statusline = parsed
        if session.status == "starting":
            self._set_status(session, "waiting")
        elif self._opened(session):
            session.atencao = None
            self._publish_attention(session)
        elif (before_line.get("session_id"), before_line.get("transcript")) != (parsed.get("session_id"), parsed.get("transcript")):
            self._sync(session)  # A5: a conversa do Claude, para continuar depois de reiniciar
        self.events.publish({"type": "session.statusline", "id": session_id, "statusline": parsed})
        # Só o Claude Code manda statusline; os limites são da conta, não da sessão.
        if parsed["rate_limits"]:
            account = session.account or self.accounts.active("claude").id
            before = {k: v for k, v in (self.usage.claude.get(account) or {}).items() if k != "updated_at"}
            self.usage.claude[account] = {**parsed["rate_limits"], "updated_at": time.time()}
            # A statusline chega a cada resposta: o arquivo só é regravado quando o limite muda.
            if before != parsed["rate_limits"]:
                save_plan_usage(self.settings.home, self.usage.claude)
            self._publish_usage()
        return parsed

    def note_input(self, session_id: str, data: str) -> None:
        """Enter num Codex parado é um turno novo: ele não tem o UserPromptSubmit do Claude."""
        session = self.sessions.get(session_id)
        if session is not None and session.kind == "codex" and "\r" in data and session.status in ("waiting", "running") and session.pty.alive:
            self._set_status(session, "working")

    def record_hook(self, session_id: str, name: str, payload: dict | None = None) -> bool:
        session = self.sessions.get(session_id)
        if session is None:
            return False
        message = (payload or {}).get("message") if isinstance((payload or {}).get("message"), str) else None
        thread = (payload or {}).get("thread-id")
        if session.kind == "codex" and isinstance(thread, str) and thread:
            session.conversa = thread  # o notify do Codex diz qual conversa é a deste terminal
        self._opened(session)
        changed = False
        idle = name == "Notification" and (message or "").lower().startswith(IDLE_NOTICE)
        if name in HOOK_ATTENTION and not idle and session.atencao != HOOK_ATTENTION[name]:
            session.atencao = HOOK_ATTENTION[name]
            changed = True
        status = HOOK_STATUS.get(name)
        if status and status != session.status:
            self._set_status(session, status)  # o evento já leva a atenção nova
        elif changed:
            self._publish_attention(session)
        if changed or (session.kind == "codex" and isinstance(thread, str) and thread):
            self._sync(session)
        event = {"type": "session.hook", "id": session_id, "name": name, "message": message, "atencao": session.atencao}
        if self.describe_hook is not None and not idle:
            try:
                notice = self.describe_hook(session, name, message, payload or {})
            except Exception:  # noqa: BLE001 - o aviso nunca segura o hook
                notice = None
            if notice:
                event["aviso"] = notice
        self.events.publish(event)
        self._activity(session, "hook", {"name": name, "message": message, "payload": payload or {}, "idle": idle})
        if self.on_hook is not None:
            self.on_hook(session, name, message, event.get("aviso"))
        return True

    def forget(self, session_id: str) -> bool:
        """Tira da lista uma sessão que já saiu (reiniciar no lugar dela, com o mesmo nome)."""
        session = self.sessions.get(session_id)
        if session is None or session.pty.alive:
            return False
        self.sessions.pop(session_id, None)
        session.pty.discard()
        if self.mcp_forget is not None:
            self.mcp_forget(session_id)
        self.events.publish({"type": "session.closed", "id": session_id})
        return True

    # --- contas e cota -----------------------------------------------------

    def accounts_changed(self) -> None:
        self.events.publish({"type": "accounts", "accounts": self.accounts.list()})

    def _publish_usage(self) -> None:
        self.events.publish({"type": "usage", "usage": self.usage.to_dict()})

    async def refresh_codex_usage(self) -> dict | None:
        executable = shutil.which("codex")
        if not executable:
            return None
        account = self.accounts.active("codex")
        env = {**clean_env(), **self.accounts.env("codex", account)}
        limits = await read_codex_limits(executable, env)
        if limits is not None:
            self.usage.codex[account.id] = {**limits, "updated_at": time.time()}
            self._publish_usage()
        return limits

    # --- portas ---------------------------------------------------------------

    def refresh_ports(self) -> bool:
        roots = {s.id: s.pty.pid for s in self.sessions.values() if s.pty.pid and s.status != "exited"}
        found = ports_by_session(roots)
        changed = False
        for session in self.sessions.values():
            ports = found.get(session.id, [])
            if ports != session.ports:
                session.ports = ports
                changed = True
        if changed:
            self.events.publish({"type": "ports", "ports": {s.id: s.ports for s in self.sessions.values()}})
        return changed

    async def poll_ports(self) -> None:
        loop = asyncio.get_running_loop()
        while True:
            await asyncio.sleep(PORTS_POLL_SECONDS)
            if not self.sessions:
                continue
            try:
                await loop.run_in_executor(None, self.refresh_ports)
            except Exception:  # lsof ou ps falharam: tenta de novo na próxima volta
                pass

    async def poll_codex_usage(self) -> None:
        while True:
            try:
                await self.refresh_codex_usage()
            except Exception:  # a cota nunca derruba o núcleo
                pass
            await asyncio.sleep(CODEX_POLL_SECONDS)
