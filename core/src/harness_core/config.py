"""Configuração do núcleo, lida das variáveis de ambiente."""

from __future__ import annotations

import os
import secrets
from dataclasses import dataclass
from pathlib import Path

DEFAULT_PORT = 47830
# v1.9.0: as pastas da MÊTIS. Os projetos novos (clonar e criar) nascem em `projetos` e as
# worktrees em `worktrees/<repo>/<nome>`; `metis projetos migrar` traz o que morava na pasta
# antiga (pastas.py).
DEFAULT_ROOT = Path.home() / "metis"
DEFAULT_PROJECTS = DEFAULT_ROOT / "projetos"
DEFAULT_WORKTREES = DEFAULT_ROOT / "worktrees"
# O vault Obsidian do Pedro; BRAIN_VAULT é a mesma variável que o brain.py usa.
DEFAULT_BRAIN = Path.home() / "Documents" / "Brain"
# Onde o Claude Code guarda as pastas confiáveis da conta padrão (as outras contas usam
# <CLAUDE_CONFIG_DIR>/.claude.json).
DEFAULT_CLAUDE_JSON = Path.home() / ".claude.json"


@dataclass(frozen=True)
class Settings:
    home: Path
    host: str
    port: int
    token: str
    worktrees: Path = DEFAULT_WORKTREES
    projects: Path = DEFAULT_PROJECTS
    brain: Path = DEFAULT_BRAIN
    claude_json: Path = DEFAULT_CLAUDE_JSON
    #: v0.9.8: o perfil deste núcleo (HARNESS_PROFILE); "principal" é a ~/.harness de sempre.
    profile: str = "principal"
    #: A pasta foi imposta pelo ambiente (HARNESS_HOME, como no app de desenvolvimento e nos
    #: testes): dá para ver os perfis, não dá para trocar daqui.
    locked: bool = False
    #: A5: os terminais moram no guardião (`guardiao.py`) e sobrevivem a reiniciar o núcleo.
    #: Ligado no núcleo de verdade; HARNESS_GUARDIAO=0 desliga. Nos testes, desligado (cada
    #: teste do guardião liga o seu).
    guardiao: bool = False

    @property
    def url(self) -> str:
        return f"http://{self.host}:{self.port}"

    @property
    def relay_path(self) -> Path:
        return self.home / "bin" / "relay.sh"


def load_settings() -> Settings:
    """Pasta, porta e Brain vêm do perfil (HARNESS_PROFILE, lido do registro de perfis);
    HARNESS_HOME, HARNESS_PORT e BRAIN_VAULT, quando vêm no ambiente, valem por cima."""
    from . import profiles

    profile_id, profile = profiles.resolve(os.environ.get("HARNESS_PROFILE"), DEFAULT_PORT)
    env_home = os.environ.get("HARNESS_HOME")
    if env_home:
        home = Path(env_home).expanduser()
    elif profile is not None and profile_id != profiles.MAIN_ID:
        home = profile.folder
    else:
        home = profiles.main_home()
    expected = profile.folder if profile is not None and profile_id != profiles.MAIN_ID else profiles.main_home()
    locked = bool(env_home) and home.resolve() != expected.resolve()
    port = int(os.environ.get("HARNESS_PORT") or (profile.porta if profile is not None and profile_id != profiles.MAIN_ID else DEFAULT_PORT))
    token = os.environ.get("HARNESS_TOKEN") or secrets.token_urlsafe(32)
    worktrees = Path(os.environ.get("HARNESS_WORKTREES_DIR") or DEFAULT_WORKTREES).expanduser()
    projects = Path(os.environ.get("HARNESS_PROJECTS_DIR") or DEFAULT_PROJECTS).expanduser()
    # BRAIN_VAULT do ambiente vale por cima, como diz a docstring: o app já passa nele o Brain
    # do perfil, e o app de desenvolvimento e os testes passam um vault de mentira, que não
    # pode perder para o vault real gravado no registro. Sem ele, vale o do perfil ou o padrão.
    env_brain = os.environ.get("BRAIN_VAULT")
    if env_brain:
        brain = Path(env_brain).expanduser()
    else:
        brain = (profile.brain if profile is not None and profile.brain else None) or DEFAULT_BRAIN
    claude_json = Path(os.environ.get("HARNESS_CLAUDE_JSON") or DEFAULT_CLAUDE_JSON).expanduser()
    return Settings(
        home=home,
        host="127.0.0.1",
        port=port,
        token=token,
        worktrees=worktrees,
        projects=projects,
        brain=brain,
        claude_json=claude_json,
        profile=profile_id,
        locked=locked,
        guardiao=os.environ.get("HARNESS_GUARDIAO", "1") != "0",
    )
