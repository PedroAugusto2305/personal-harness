"""Agentes em arquivo: um `.md` por agente, com os campos no topo e o papel no corpo.

    ---
    nome: Aurora
    descricao: Coach de Estudo
    tipo: estudo
    cli: claude
    modelo:
    conta:
    pasta: ~/Documents/Brain
    cor: "#AF52DE"
    migrado: maestri:CA4671E7-…
    ---
    Você é o coach de constância do Pedro...

Ficam em ~/.harness/agentes/. Tudo é editável e a sprite é um PNG em
~/.harness/agentes/sprites/<id>.png. Apagar manda o arquivo para .lixeira.
O dot de pelúcia (o outro visual) fica à parte, em ~/.harness/agentes/dots/, com os mesmos nomes:
trocar de visual não mexe na arte pintada, nem o contrário.

v1.6.0: só os agentes da MÊTIS. O que veio do Maestri pela importação da v0.3 (`origem:
maestri:<id>`) e não foi migrado não aparece na lista nem abre (maestri.py); o migrado guarda
de onde veio em `migrado` e funciona como qualquer outro. A MÊTIS não lê mais o Maestri.
"""

from __future__ import annotations

import json
import re
import shlex
import shutil
import time
from dataclasses import asdict, dataclass, field
from pathlib import Path

from . import maestri
from .accounts import ENV_VAR, slugify

#: "outra" (v0.9.8): qualquer CLI de agente (opencode, aider, gemini…) num terminal comum.
CLIS = ("claude", "codex", "outra")
#: Tipo do agente: o de estudo, aberto pela tela de Agentes, abre a conversa no painel do Estudo;
#: o de trabalho abre em Terminais. Sem o campo no arquivo (os agentes de antes), é de trabalho.
TIPOS = ("trabalho", "estudo")
#: Estudo é só do Claude e do Codex: o modo de estudo vai no papel de sistema e a conversa do
#: Estudo é desenhada do transcript deles.
STUDY_CLIS = ("claude", "codex")
FIELDS = (
    "nome", "descricao", "tipo", "dor", "cli", "comando", "modelo", "conta", "pasta", "cor",
    "efeitos", "efeito_cor", "efeito_forca", "origem", "migrado", "conectores", "args", "env",
)
#: v1.13.0: os efeitos vivos que a tela desenha em volta da sprite pintada (raios que estalam no
#: contorno, aura que pulsa, faíscas que sobem da magia, brilho que pisca no que a sprite tem de
#: aceso). São da tela, não do desenho: não gastam o plano e não tremem como quadros pintados.
EFFECTS = ("raios", "aura", "faiscas", "brilho")
#: A força dos efeitos; a cor vazia é a automática (a da magia pintada na sprite, senão a do agente).
STRENGTHS = ("suave", "normal", "forte")
HEX_COLOR = re.compile(r"^#[0-9a-fA-F]{6}$")
ENV_KEY = re.compile(r"^[A-Z_][A-Z0-9_]*$")
MAX_SPRITE_BYTES = 2 * 1024 * 1024
PNG_MAGIC = b"\x89PNG\r\n\x1a\n"


class AgentError(ValueError):
    pass


def split_args(text: str, what: str = "argumentos") -> list[str]:
    """Texto do Pedro em sintaxe de shell → lista de argumentos (nunca passa por um shell)."""
    try:
        return shlex.split(text or "")
    except ValueError as exc:
        raise AgentError(f"{what} com aspas sem fechar") from exc


def parse_env(text: str) -> dict[str, str]:
    """Variáveis do agente, uma por linha (CHAVE=valor); linhas vazias e # são ignoradas.
    As da MÊTIS (HARNESS_*, METIS_*), a pasta da conta (CLAUDE_CONFIG_DIR, CODEX_HOME) e o PATH
    ficam de fora: são dela, não do agente. Aspas em volta do valor, como num .env, saem."""
    env: dict[str, str] = {}
    for number, raw in enumerate((text or "").splitlines(), start=1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        key, sep, value = line.partition("=")
        key = key.strip()
        if not sep or not ENV_KEY.match(key):
            raise AgentError(f"variável inválida na linha {number}: use CHAVE=valor, com a chave em maiúsculas")
        if key == "PATH" or key.startswith(("HARNESS_", "METIS_")):
            raise AgentError(f"a variável {key} é da MÊTIS e não pode ser trocada pelo agente")
        if key in ENV_VAR.values():
            # Trocada aqui, a sessão rodaria noutra conta sem a MÊTIS saber (uso, histórico, retomar).
            raise AgentError(f"a variável {key} escolhe a conta da CLI: use o campo Conta do agente")
        value = value.strip()
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
            value = value[1:-1]
        env[key] = value
    return env


@dataclass
class Agent:
    id: str
    name: str
    description: str = ""
    #: Qual dor do Pedro o agente resolve ("um agente, uma tarefa": agente novo só com dor real).
    pain: str = ""
    cli: str = "claude"
    model: str = ""
    account: str = ""
    folder: str = ""
    color: str = "#82a0ff"
    #: "maestri:<id>" = importado do Maestri e não migrado (fica de fora da MÊTIS, v1.6.0).
    origin: str = ""
    #: v1.6.0: de onde veio o agente migrado para a MÊTIS ("maestri:<id>"); só registro.
    migrated: str = ""
    #: Contas de conector que o agente usa pela central de MCP: vazio = todas; "nenhum" = nenhuma.
    connectors: str = ""
    prompt: str = ""
    sprite: bool = False
    #: v0.9.9: quadros do movimento parado (a tira `<id>-parado.png`); 0 = só a sprite parada.
    sprite_frames: int = 0
    #: v1.12.0: os estados com pose pintada própria (`<id>-pose-<estado>.png`), na ordem de POSES.
    poses: list[str] = field(default_factory=list)
    #: v1.13.0: os efeitos vivos em volta da sprite (na ordem de EFFECTS), a cor deles ("" = automática)
    #: e a força.
    effects: list[str] = field(default_factory=list)
    effect_color: str = ""
    effect_strength: str = "normal"
    #: O dot de pelúcia feito pelo GPT (sem ele, a tela desenha o dot) e os estados com pose própria.
    dot: bool = False
    dot_poses: list[str] = field(default_factory=list)
    updated_at: float = 0.0
    #: v0.9.8: argumentos extras da CLI (sintaxe de shell), variáveis (uma por linha,
    #: CHAVE=valor) e, quando cli é "outra", a linha de comando da CLI.
    args: str = ""
    env: str = ""
    command: str = ""
    #: "trabalho" (o padrão) ou "estudo".
    tipo: str = "trabalho"

    def to_dict(self) -> dict:
        return asdict(self)


#: v1.12.0: os estados que podem ter pose pintada própria (o GPT pinta as cinco numa folha só, a
#: partir da sprite parada). Parado ("idle") é a própria sprite.
POSES = ("working", "waiting", "sleeping", "done", "error")

#: Os dois visuais do agente: a arte pintada ("arte") e o dot de pelúcia ("dots"). Cada um tem a
#: própria imagem, as próprias poses e os próprios rascunhos.
LOOKS = ("arte", "dots")


def _strip_frames(path: Path) -> int:
    """Quantos quadros a tira tem: largura ÷ altura (cada quadro é quadrado), lido do cabeçalho do PNG."""
    try:
        with open(path, "rb") as handle:
            head = handle.read(24)
    except OSError:
        return 0
    if len(head) < 24 or not head.startswith(PNG_MAGIC):
        return 0
    width = int.from_bytes(head[16:20], "big")
    height = int.from_bytes(head[20:24], "big")
    frames = width // height if height else 0
    return frames if frames > 1 else 0


def parse_effects(text: str) -> list[str]:
    """`raios,brilho` → os efeitos conhecidos, sem repetir, na ordem de EFFECTS."""
    chosen = {part.strip().lower() for part in (text or "").split(",")}
    return [effect for effect in EFFECTS if effect in chosen]


def parse_agent(text: str) -> tuple[dict[str, str], str]:
    """Campos do topo (uma linha cada, valor cru ou entre aspas) e o corpo."""
    meta: dict[str, str] = {}
    body = text
    if text.startswith("---\n"):
        end = text.find("\n---", 4)
        if end != -1:
            header = text[4:end]
            body = text[end + 4 :].lstrip("\n")
            for line in header.splitlines():
                key, sep, value = line.partition(":")
                if not sep:
                    continue
                value = value.strip()
                if value.startswith('"') and value.endswith('"') and len(value) >= 2:
                    try:
                        value = json.loads(value)
                    except json.JSONDecodeError:
                        value = value[1:-1]
                meta[key.strip()] = value
    return meta, body.rstrip() + ("\n" if body.strip() else "")


def render_agent(meta: dict[str, str], body: str) -> str:
    lines = ["---"]
    for key in FIELDS:
        value = str(meta.get(key, "") or "")
        needs_quotes = value != value.strip() or any(c in value for c in ':#"\n') or value.startswith(("'", "[", "{"))
        lines.append(f"{key}: {json.dumps(value, ensure_ascii=False) if needs_quotes else value}".rstrip())
    lines.append("---")
    return "\n".join(lines) + "\n\n" + body.strip() + "\n"


class AgentStore:
    def __init__(self, home: Path) -> None:
        self.dir = home / "agentes"
        self.sprites = self.dir / "sprites"
        self.dots = self.dir / "dots"

    def _folder(self, look: str) -> Path:
        if look not in LOOKS:
            raise AgentError(f"visual desconhecido: {look} (use {' ou '.join(LOOKS)})")
        return self.dots if look == "dots" else self.sprites

    @staticmethod
    def _poses_in(folder: Path, agent_id: str) -> list[Path]:
        """As poses de um agente num dos visuais; sem a imagem parada, nenhuma vale."""
        if not (folder / f"{agent_id}.png").is_file():
            return []
        return [path for path in (folder / f"{agent_id}-pose-{state}.png" for state in POSES) if path.is_file()]

    def _file(self, agent_id: str) -> Path:
        if not agent_id or agent_id != slugify(agent_id):
            raise AgentError(f"id de agente inválido: {agent_id}")
        return self.dir / f"{agent_id}.md"

    def _read(self, path: Path) -> Agent:
        meta, body = parse_agent(path.read_text(encoding="utf-8"))
        agent_id = path.stem
        sprite = self.sprites / f"{agent_id}.png"
        idle = self.sprites / f"{agent_id}-parado.png"
        frames = _strip_frames(idle) if sprite.is_file() else 0
        poses = self._poses_in(self.sprites, agent_id)
        dot = self.dots / f"{agent_id}.png"
        dot_poses = self._poses_in(self.dots, agent_id)
        cli = meta.get("cli", "claude")
        cli = cli if cli in CLIS else "claude"
        tipo = meta.get("tipo", "")
        return Agent(
            id=agent_id,
            name=meta.get("nome") or agent_id,
            description=meta.get("descricao", ""),
            pain=meta.get("dor", ""),
            cli=cli,
            tipo="estudo" if tipo == "estudo" and cli in STUDY_CLIS else "trabalho",
            args=meta.get("args", ""),
            env=meta.get("env", ""),
            command=meta.get("comando", ""),
            model=meta.get("modelo", ""),
            account=meta.get("conta", ""),
            folder=meta.get("pasta", ""),
            color=meta.get("cor") or "#82a0ff",
            effects=parse_effects(meta.get("efeitos", "")),
            effect_color=meta.get("efeito_cor", "") if HEX_COLOR.match(meta.get("efeito_cor", "")) else "",
            effect_strength=meta.get("efeito_forca", "") if meta.get("efeito_forca", "") in STRENGTHS else "normal",
            origin=meta.get("origem", ""),
            migrated=meta.get("migrado", ""),
            connectors=meta.get("conectores", ""),
            prompt=body.strip(),
            sprite=sprite.is_file(),
            sprite_frames=frames,
            poses=[pose.stem.rsplit("-pose-", 1)[1] for pose in poses],
            dot=dot.is_file(),
            dot_poses=[pose.stem.rsplit("-pose-", 1)[1] for pose in dot_poses],
            # A sprite conta: trocar só a imagem também muda a versão (a URL da imagem usa isso).
            updated_at=max(
                path.stat().st_mtime,
                sprite.stat().st_mtime if sprite.is_file() else 0,
                idle.stat().st_mtime if frames else 0,
                dot.stat().st_mtime if dot.is_file() else 0,
                *(pose.stat().st_mtime for pose in (*poses, *dot_poses)),
            ),
        )

    def list(self) -> list[dict]:
        """Os agentes da MÊTIS: os criados nela e os migrados do Maestri, nunca os não migrados."""
        if not self.dir.is_dir():
            return []
        agents = []
        for path in sorted(self.dir.glob("*.md")):
            try:
                agent = self._read(path)
            except (OSError, UnicodeDecodeError):
                continue
            if not maestri.is_leftover(agent.origin):
                agents.append(agent.to_dict())
        return sorted(agents, key=lambda a: a["name"].lower())

    def get(self, agent_id: str) -> Agent:
        """Um agente da MÊTIS. O importado do Maestri e não migrado conta como não encontrado:
        nada o abre (sessão, rotina, automação, Auto, Estudo), nem pelo id."""
        path = self._file(agent_id)
        if not path.is_file():
            raise AgentError(f"agente não encontrado: {agent_id}")
        agent = self._read(path)
        if maestri.is_leftover(agent.origin):
            raise AgentError(f"agente não encontrado: {agent_id} (veio do Maestri e não foi migrado para a MÊTIS)")
        return agent

    def save(self, data: dict, agent_id: str | None = None) -> Agent:
        name = str(data.get("name", "")).strip()
        if not name:
            raise AgentError("o agente precisa de um nome")
        cli = data.get("cli", "claude")
        if cli not in CLIS:
            raise AgentError(f"CLI desconhecida: {cli}")
        args = str(data.get("args", "") or "").strip()
        env = str(data.get("env", "") or "").strip()
        command = str(data.get("command", "") or "").strip()
        split_args(args)
        parse_env(env)
        if cli == "outra":
            if not split_args(command, "o comando"):
                raise AgentError("a CLI \"outra\" precisa da linha de comando (ex.: opencode, aider --model sonnet)")
        else:
            command = ""
        if agent_id is None:
            base = slugify(name)
            agent_id, n = base, 2
            while self._file(agent_id).exists():
                agent_id, n = f"{base}-{n}", n + 1
        path = self._file(agent_id)
        previous = parse_agent(path.read_text(encoding="utf-8"))[0] if path.exists() else {}
        # Sem tipo no pedido (cliente antigo, importação), fica o do arquivo; sem nenhum, trabalho.
        tipo = str(data.get("tipo") or "").strip()
        if not tipo:
            kept = previous.get("tipo", "")
            tipo = kept if kept in TIPOS and (kept != "estudo" or cli in STUDY_CLIS) else "trabalho"
        if tipo not in TIPOS:
            raise AgentError(f"tipo de agente desconhecido: {tipo} (use estudo ou trabalho)")
        if tipo == "estudo" and cli not in STUDY_CLIS:
            raise AgentError("o agente de estudo precisa ser do Claude ou do Codex: a Outra CLI fica de trabalho")
        meta = {
            "nome": name,
            "descricao": str(data.get("description", "")).strip(),
            "tipo": tipo,
            "dor": str(data.get("pain", "") or "").strip(),
            "cli": cli,
            "modelo": str(data.get("model", "")).strip(),
            "conta": str(data.get("account", "")).strip(),
            "pasta": str(data.get("folder", "")).strip(),
            "cor": str(data.get("color", "") or "#82a0ff").strip(),
            # Os efeitos vivos são do estúdio da sprite (set_effects): salvar o formulário os mantém.
            "efeitos": previous.get("efeitos", ""),
            "efeito_cor": previous.get("efeito_cor", ""),
            "efeito_forca": previous.get("efeito_forca", ""),
            # Origem e migração só vêm do arquivo: a MÊTIS não importa mais do Maestri (v1.6.0).
            "origem": previous.get("origem", ""),
            "migrado": previous.get("migrado", ""),
            "conectores": str(data.get("connectors", "") or "").strip(),
            "args": args,
            "env": env,
            "comando": command,
        }
        self.dir.mkdir(parents=True, exist_ok=True)
        tmp = path.with_suffix(".tmp")
        tmp.write_text(render_agent(meta, str(data.get("prompt", ""))), encoding="utf-8")
        tmp.replace(path)
        return self._read(path)

    def set_effects(self, agent_id: str, effects: list[str], color: str = "", strength: str = "normal") -> Agent:
        """v1.13.0: os efeitos vivos do agente. O resto do arquivo (campos e papel) fica como está."""
        path = self._file(agent_id)
        self.get(agent_id)
        unknown = [effect for effect in effects if effect not in EFFECTS]
        if unknown:
            raise AgentError(f"efeito desconhecido: {unknown[0]} (use {', '.join(EFFECTS)})")
        color = (color or "").strip()
        if color and not HEX_COLOR.match(color):
            raise AgentError("cor do efeito inválida: use #rrggbb ou deixe vazia para a automática")
        if strength not in STRENGTHS:
            raise AgentError(f"força do efeito desconhecida: {strength} (use {', '.join(STRENGTHS)})")
        meta, body = parse_agent(path.read_text(encoding="utf-8"))
        meta["efeitos"] = ",".join(parse_effects(",".join(effects)))
        meta["efeito_cor"] = color.lower()
        meta["efeito_forca"] = "" if strength == "normal" else strength
        tmp = path.with_suffix(".tmp")
        tmp.write_text(render_agent(meta, body), encoding="utf-8")
        tmp.replace(path)
        return self._read(path)

    def delete(self, agent_id: str) -> None:
        path = self._file(agent_id)
        if not path.is_file():
            raise AgentError(f"agente não encontrado: {agent_id}")
        trash = self.dir / ".lixeira"
        trash.mkdir(parents=True, exist_ok=True)
        stamp = time.strftime("%Y%m%d-%H%M%S")
        shutil.move(str(path), trash / f"{agent_id}-{stamp}.md")
        for look in LOOKS:
            for suffix in ("", "-parado", *(f"-pose-{state}" for state in POSES)):
                sprite = self._folder(look) / f"{agent_id}{suffix}.png"
                if sprite.exists():
                    mark = "-dot" if look == "dots" else ""
                    shutil.move(str(sprite), trash / f"{agent_id}-{stamp}{mark}{suffix}.png")

    # --- sprite ------------------------------------------------------------

    def set_sprite(self, agent_id: str, png: bytes, idle: bytes | None = None, look: str = "arte") -> None:
        """A sprite parada e, se vier, a tira do movimento parado (quadros quadrados lado a lado).
        Sem tira (um PNG enviado à mão), a animação antiga sai: as duas sempre são do mesmo desenho.
        `look`: de qual visual é a imagem; o outro fica como está."""
        self.get(agent_id)
        folder = self._folder(look)
        for data in (png, idle):
            if data is None:
                continue
            if not data.startswith(PNG_MAGIC):
                raise AgentError("a sprite precisa ser um PNG")
            if len(data) > MAX_SPRITE_BYTES:
                raise AgentError("sprite grande demais (máximo 2 MB)")
        folder.mkdir(parents=True, exist_ok=True)
        still = folder / f"{agent_id}.png"
        # v1.12.0: as poses foram pintadas a partir da sprite; outra sprite, outras poses. A mesma
        # imagem de novo (o `metis sprites` avisando a janela) mantém as poses.
        if not (still.is_file() and still.read_bytes() == png):
            self.clear_poses(agent_id, look)
        still.write_bytes(png)
        strip = folder / f"{agent_id}-parado.png"
        if idle is not None:
            strip.write_bytes(idle)
        else:
            strip.unlink(missing_ok=True)

    def clear_sprite(self, agent_id: str, look: str = "arte") -> None:
        agent_id, folder = self.get(agent_id).id, self._folder(look)
        (folder / f"{agent_id}.png").unlink(missing_ok=True)
        (folder / f"{agent_id}-parado.png").unlink(missing_ok=True)
        self.clear_poses(agent_id, look)

    def sprite_path(self, agent_id: str, anim: bool = False, look: str = "arte") -> Path | None:
        path = self._folder(look) / f"{self.get(agent_id).id}{'-parado' if anim else ''}.png"
        return path if path.is_file() else None

    # --- poses dos estados (v1.12.0) -----------------------------------------

    def set_poses(self, agent_id: str, poses: dict[str, bytes], look: str = "arte") -> None:
        """As poses pintadas de cada estado (as que não vierem saem). Só para agente com sprite:
        as poses são pintadas a partir dela."""
        agent_id, folder = self.get(agent_id).id, self._folder(look)
        if not (folder / f"{agent_id}.png").is_file():
            raise AgentError("o agente não tem imagem neste visual: as poses saem dela")
        for state, data in poses.items():
            if state not in POSES:
                raise AgentError(f"estado sem pose: {state}")
            if not data.startswith(PNG_MAGIC):
                raise AgentError("a pose precisa ser um PNG")
            if len(data) > MAX_SPRITE_BYTES:
                raise AgentError("pose grande demais (máximo 2 MB)")
        for state in POSES:
            path = folder / f"{agent_id}-pose-{state}.png"
            if state in poses:
                path.write_bytes(poses[state])
            else:
                path.unlink(missing_ok=True)

    def clear_poses(self, agent_id: str, look: str = "arte") -> None:
        agent_id, folder = self.get(agent_id).id, self._folder(look)
        for state in POSES:
            (folder / f"{agent_id}-pose-{state}.png").unlink(missing_ok=True)

    def pose_path(self, agent_id: str, state: str, look: str = "arte") -> Path | None:
        if state not in POSES:
            raise AgentError(f"estado sem pose: {state}")
        path = self._folder(look) / f"{self.get(agent_id).id}-pose-{state}.png"
        return path if path.is_file() else None


def agent_args(agent: Agent) -> list[str]:
    """Argumentos extras da CLI para o papel e o modelo do agente (Claude e Codex), mais os
    argumentos próprios do agente no fim. A CLI "outra" monta o comando na sessão."""
    args: list[str] = []
    if agent.cli == "claude":
        if agent.model:
            args += ["--model", agent.model]
        args += ["-n", agent.name]
        if agent.prompt:
            args += ["--append-system-prompt", agent.prompt]
    elif agent.cli == "codex":
        if agent.model:
            args += ["-m", agent.model]
        if agent.prompt:
            # O -c do Codex lê o valor como TOML; string JSON sem DEL é string TOML válida.
            text = json.dumps(agent.prompt.replace("\x7f", ""), ensure_ascii=False)
            args += ["-c", f"developer_instructions={text}"]
    return args + split_args(agent.args)


def allowed_connectors(agent: Agent | None) -> set[str] | None:
    """Contas de conector liberadas para o agente; None = todas (sessão sem agente também)."""
    if agent is None or not agent.connectors.strip():
        return None
    if agent.connectors.strip() == "nenhum":
        return set()
    return {c.strip() for c in agent.connectors.split(",") if c.strip()}
