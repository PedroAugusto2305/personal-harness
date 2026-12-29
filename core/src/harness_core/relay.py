"""Script que o Claude Code executa para mandar a statusline e os hooks ao núcleo.

O Claude Code roda o comando da statusline e de cada hook passando um JSON no stdin.
O script repassa esse JSON ao núcleo por HTTP local e sai sempre com 0, para nunca
travar o agente se o núcleo estiver fora do ar.
"""

from __future__ import annotations

import os
import shlex
import sys
from pathlib import Path

RELAY_SCRIPT = """#!/bin/sh
# Gerado pelo Personal Harness. Não edite: é recriado a cada início do núcleo.
# Repassa ao núcleo o JSON que o Claude Code manda para a statusline e para os hooks.
kind="$1"
name="$2"
# A5: o terminal pode ter nascido num núcleo que já reiniciou (o guardião o segurou). O endereço e
# o token do núcleo de agora ficam em <pasta da MÊTIS>/nucleo.env, ao lado desta pasta bin.
if [ -n "$HARNESS_SESSION_ID" ]; then
  core_env="${0%/*}/../nucleo.env"
  if [ -r "$core_env" ]; then
    . "$core_env"
  fi
fi
# Hook que não achou o núcleo (ele reiniciava): espera o núcleo novo e manda de novo, para o estado
# do agente (terminou, pergunta) não ficar errado depois do reinício. A statusline e o
# UserPromptSubmit não esperam: o Claude segura a mensagem do Pedro até o hook acabar.
# O JSON vai num arquivo temporário: o pedido do UserPromptSubmit pode ser grande demais para um argumento.
post_hook() {
  tries=0
  while :; do
    curl -s -m 2 -o /dev/null -X POST -H "Content-Type: application/json" -H "X-Harness-Token: $HARNESS_TOKEN" \\
      --data-binary @"$1" "$HARNESS_CORE_URL/hooks/event?session=$HARNESS_SESSION_ID&name=$2" 2>/dev/null
    code=$?
    [ "$code" -ne 7 ] && break
    [ "$2" = "UserPromptSubmit" ] && break
    tries=$((tries + 1))
    [ "$tries" -ge 15 ] && break
    sleep 1
    if [ -r "${core_env:-}" ]; then
      . "$core_env"
    fi
  done
  rm -f "$1"
}
# Codex (v0.9.4): chamado pelo `notify` com o JSON no último argumento. Avisa o núcleo
# (fim de turno = Stop; pedido de aprovação = Notification) e chama o notify que já
# estava no config.toml da conta, se houver, com os mesmos argumentos.
if [ "$kind" = "codex" ]; then
  shift
  payload=""
  for payload; do :; done
  case "$payload" in
    *agent-turn-complete*) event=Stop ;;
    *approval*) event=Notification ;;
    *) event="" ;;
  esac
  if [ -n "$event" ] && [ -n "$HARNESS_CORE_URL" ] && [ -n "$HARNESS_SESSION_ID" ]; then
    body=$(mktemp "${TMPDIR:-/tmp}/metis-hook.XXXXXX") && printf '%s' "$payload" > "$body" && post_hook "$body" "$event"
  fi
  if [ "$#" -gt 1 ]; then
    exec "$@"
  fi
  exit 0
fi
if [ -z "$HARNESS_CORE_URL" ] || [ -z "$HARNESS_SESSION_ID" ]; then
  cat >/dev/null
  exit 0
fi
if [ "$kind" = "context" ]; then
  cat >/dev/null
  curl -s -m 6 -H "X-Harness-Token: $HARNESS_TOKEN" \\
    "$HARNESS_CORE_URL/brain/session-context?session=$HARNESS_SESSION_ID" 2>/dev/null
  exit 0
fi
if [ "$kind" = "statusline" ]; then
  curl -s -m 2 -X POST -H "Content-Type: application/json" -H "X-Harness-Token: $HARNESS_TOKEN" \\
    --data-binary @- "$HARNESS_CORE_URL/hooks/statusline?session=$HARNESS_SESSION_ID" 2>/dev/null
else
  body=$(mktemp "${TMPDIR:-/tmp}/metis-hook.XXXXXX") && cat > "$body" && post_hook "$body" "$name"
fi
exit 0
"""


def install_relay(path: Path) -> Path:
    """Grava o script no disco com permissão de execução e devolve o caminho."""
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(RELAY_SCRIPT, encoding="utf-8")
    path.chmod(0o755)
    return path


def write_core_env(settings) -> Path:
    """A5: o endereço e o token deste núcleo, para o relay dos terminais que nasceram num núcleo
    anterior (o guardião os segurou enquanto o núcleo reiniciava). Só o dono lê (0600)."""
    path = Path(settings.home) / "nucleo.env"
    path.parent.mkdir(parents=True, exist_ok=True)
    body = f"HARNESS_CORE_URL={shlex.quote(settings.url)}\nHARNESS_TOKEN={shlex.quote(settings.token)}\n"
    temp = path.with_suffix(f".{os.getpid()}.tmp")  # dois núcleos subindo juntos não disputam o mesmo arquivo
    fd = os.open(temp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as handle:
        handle.write(body)
    os.replace(temp, path)
    return path


def install_cli_shim(bin_dir: Path, home: Path, profile: str = "principal") -> Path:
    """Põe o comando `metis` em ~/.harness/bin, que entra no PATH dos terminais do app.

    O nome antigo, `harness`, continua instalado como apelido enquanto a troca de nome assenta.
    Num perfil que não é o principal (v0.9.8), o comando leva também HARNESS_PROFILE: o
    `metis` daquele terminal fala com o núcleo e com o Brain do próprio perfil.
    Devolve o caminho do `metis`.
    """
    bin_dir.mkdir(parents=True, exist_ok=True)
    extra = "" if profile in ("", "principal") else f"HARNESS_PROFILE={shlex.quote(profile)}\nexport HARNESS_PROFILE\n"
    body = (
        "#!/bin/sh\n"
        "# Gerado pela MÊTIS: o comando `metis` (e o antigo `harness`) dentro dos terminais do app.\n"
        f"HARNESS_HOME={shlex.quote(str(home))}\n"
        "export HARNESS_HOME\n"
        f"{extra}"
        f'exec {shlex.quote(sys.executable)} -m harness_core.cli "$@"\n'
    )
    for name in ("metis", "harness"):
        path = bin_dir / name
        path.write_text(body, encoding="utf-8")
        path.chmod(0o755)
    return bin_dir / "metis"
