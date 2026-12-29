#!/bin/sh
# Instala (ou atualiza) a MÊTIS de uso a partir de uma versão marcada do repositório.
#
#   scripts/instalar.sh            a versão mais nova (a maior tag v*)
#   scripts/instalar.sh v0.9.4     uma versão específica (também serve para voltar)
#   scripts/instalar.sh --preparar v1.18.0
#                                  só monta a cópia e o app da versão, sem instalar (v1.18.0, A3)
#
# Cada versão vira uma cópia própria em ~/.harness/versoes/<versão>, com o núcleo dela, e o
# app vai para /Applications/MÊTIS.app (ou ~/Applications, sem permissão de escrita lá).
# O núcleo em uso nunca troca de arquivo: a versão nova só entra quando a MÊTIS é reaberta
# e o núcleo reiniciado (a janela nova oferece). Os dados ficam onde estão, em ~/.harness.
# A MÊTIS de desenvolvimento (scripts/dev.sh) é outra: roda do repositório, em ~/.harness-dev.
#
# A versão nova vem sempre do repositório principal, mesmo quando o script roda de uma worktree
# (v1.17.0): a cópia instalada aponta para ele e o caminho fica em ~/.harness/repositorio, onde a
# MÊTIS procura a versão nova. Antes, a cópia apontava para a pasta de onde o script rodou, e uma
# worktree apagada deixava a MÊTIS sem achar versão nova.
#
# Preparar (v1.18.0, A3): o núcleo em uso chama `--preparar` em segundo plano, com prioridade baixa,
# quando vê uma tag nova. Monta a cópia, roda o uv sync e o build do Swift, e guarda o app pronto em
# <cópia>/.pronta/MÊTIS.app com o commit em .pronta/commit; não toca no app instalado nem na versão
# em uso. O núcleo faz depois o teste rápido e grava .pronta/testada. Quando a instalação normal
# acha a cópia já preparada e testada no mesmo commit, ela pula o build.
# Uma montagem por vez (trava em <dados>/versoes/.montando): a instalação normal espera a outra
# terminar; a preparação desiste com o código 75 e tenta na próxima rodada.
#
# Desde a 2.0.0 o app é um só, em Swift (mac/scripts/montar.sh). As versões de antes tinham a janela em
# Tauri e React: para voltar a uma delas, este script passa a vez ao instalar.sh dela.
#
# Variáveis para teste: METIS_REPO (o repositório), HARNESS_HOME (os dados), METIS_APPS
# (a pasta do app) e METIS_BUILD (o cache de compilação, padrão ~/.harness/build).
set -eu

FROM="${METIS_REPO:-$(cd "$(dirname "$0")/.." && pwd)}"
COMMON="$(cd "$FROM" 2>/dev/null && cd "$(git rev-parse --git-common-dir 2>/dev/null)" 2>/dev/null && pwd -P)" \
  || { printf '\033[31mmetis: %s não é um repositório git\033[0m\n' "$FROM" >&2; exit 1; }
case "$COMMON" in
  */.git) REPO="${COMMON%/.git}" ;;
  *) REPO="$COMMON" ;;
esac
DATA="${HARNESS_HOME:-$HOME/.harness}"
APP_NAME="MÊTIS.app"

say() { printf '\033[1m· %s\033[0m\n' "$*"; }
fail() { printf '\033[31mmetis: %s\033[0m\n' "$*" >&2; exit 1; }

PREPARAR=0
if [ "${1:-}" = "--preparar" ]; then
  PREPARAR=1
  shift
  [ -n "${1:-}" ] || fail "--preparar pede a versão (ex.: --preparar v1.18.0)"
fi

command -v git >/dev/null 2>&1 || fail "falta o git no PATH"
TAG="${1:-$(git -C "$REPO" tag --list 'v*' --sort=-v:refname | head -n 1)}"
[ -n "$TAG" ] || fail "nenhuma versão marcada (tag v*) em $REPO"
git -C "$REPO" rev-parse -q --verify "refs/tags/$TAG" >/dev/null || fail "a versão $TAG não existe em $REPO"
if git -C "$REPO" cat-file -e "$TAG:app/src-tauri/tauri.conf.json" 2>/dev/null; then
  say "a $TAG é de antes do app em Swift: quem instala é o instalar.sh dela"
  OLD="$(mktemp -t metis-instalar)"
  git -C "$REPO" show "$TAG:scripts/instalar.sh" > "$OLD"
  code=0
  if [ "$PREPARAR" = 1 ]; then set -- --preparar "$TAG"; else set -- "$TAG"; fi
  METIS_REPO="$REPO" sh "$OLD" "$@" || code=$?
  rm -f "$OLD"
  exit "$code"
fi
for tool in uv swift; do
  command -v "$tool" >/dev/null 2>&1 || fail "falta o $tool no PATH"
done
DEST="$DATA/versoes/$TAG"
READY="$DEST/.pronta"

mkdir -p "$DATA/versoes"
# Uma montagem por vez: duas na mesma pasta de compilação ou na mesma cópia se atropelam.
LOCK="$DATA/versoes/.montando"
waited=""
while ! mkdir "$LOCK" 2>/dev/null; do
  other="$(cat "$LOCK/pid" 2>/dev/null || true)"
  if [ -n "$other" ] && ! kill -0 "$other" 2>/dev/null; then
    rm -rf "$LOCK"  # sobra de uma montagem que morreu no meio
    continue
  fi
  if [ "$PREPARAR" = 1 ]; then
    printf 'metis: outra montagem da MÊTIS está rodando (pid %s): a preparação fica para depois\n' "${other:-?}" >&2
    exit 75
  fi
  [ -n "$waited" ] || say "esperando a montagem em segundo plano terminar (pid ${other:-?})"
  waited=1
  sleep 5
done
printf '%s\n' "$$" > "$LOCK/pid"
trap 'rm -rf "$LOCK"' EXIT
trap 'rm -rf "$LOCK"; exit 130' INT TERM

if [ "$PREPARAR" = 1 ] && pgrep -a -f "$DEST/core" >/dev/null 2>&1; then
  fail "a $TAG é a versão em uso: não há o que preparar"
fi

if [ "$PREPARAR" = 1 ]; then
  say "MÊTIS $TAG: preparando a cópia em $DEST (sem instalar)"
else
  say "MÊTIS $TAG: cópia em $DEST"
fi
if [ ! -d "$DEST/.git" ]; then
  git clone --quiet --local --no-checkout "$REPO" "$DEST"
fi
# Cópia feita por um instalador antigo pode apontar para uma worktree (que pode ter sumido).
git -C "$DEST" remote set-url origin "$REPO"
printf '%s\n' "$REPO" > "$DATA/repositorio"
git -C "$DEST" fetch --quiet --tags origin
git -C "$DEST" -c advice.detachedHead=false checkout --quiet --force "$TAG"
# A pasta do app pronto não é do repositório (nem aparece como mudança na cópia).
grep -qx '/.pronta/' "$DEST/.git/info/exclude" 2>/dev/null || printf '/.pronta/\n' >> "$DEST/.git/info/exclude"
COMMIT="$(git -C "$DEST" rev-parse HEAD)"

# Já preparada em segundo plano e testada neste mesmo commit: o app está pronto, sem build.
PREPARED=0
if [ "$PREPARAR" = 0 ] && [ -d "$READY/$APP_NAME" ] \
  && [ "$(cat "$READY/commit" 2>/dev/null)" = "$COMMIT" ] && [ "$(cat "$READY/testada" 2>/dev/null)" = "$COMMIT" ]; then
  PREPARED=1
fi
[ "$PREPARAR" = 0 ] || rm -rf "$READY"  # o que houver de uma preparação anterior não vale mais

say "núcleo (uv sync)"
(cd "$DEST/core" && uv sync --quiet --frozen)

if [ "$PREPARED" = 1 ]; then
  say "app já preparado em segundo plano e testado: sem build"
  BUILT="$READY/$APP_NAME"
else
  # A compilação do Swift fica fora da cópia e é a mesma para todas as versões: só a primeira é longa.
  say "app (swift build; a primeira vez demora)"
  METIS_SWIFT_BUILD="${METIS_BUILD:-$DATA/build}/swift" "$DEST/mac/scripts/montar.sh" release
  BUILT="$DEST/mac/build/$APP_NAME"
  [ -d "$BUILT" ] || fail "o build não gerou $BUILT"
fi

if [ "$PREPARAR" = 1 ]; then
  mkdir -p "$READY"
  ditto "$BUILT" "$READY/$APP_NAME"
  printf '%s\n' "$COMMIT" > "$READY/commit"
  # Preparadas que ficaram para trás (mais novas que a instalada e mais velhas que esta) só
  # gastam disco: saem, menos a que tiver núcleo rodando.
  installed="$(cat "$DATA/versao-instalada" 2>/dev/null || true)"
  ls -1 "$DATA/versoes" | sort -V | while read -r old; do
    [ "$old" = "$TAG" ] && break
    [ -n "$installed" ] || break
    [ "$(printf '%s\n%s\n' "$installed" "$old" | sort -V | tail -n 1)" = "$old" ] && [ "$old" != "$installed" ] || continue
    if ! pgrep -a -f "$DATA/versoes/$old/core" >/dev/null 2>&1; then
      rm -rf "$DATA/versoes/$old"
      say "apagada a preparação antiga $old"
    fi
  done
  say "pronto: $TAG montada em $DEST, falta o teste rápido"
  exit 0
fi

if [ -n "${METIS_APPS:-}" ]; then
  APPS="$METIS_APPS"
elif [ -w /Applications ]; then
  APPS=/Applications
else
  APPS="$HOME/Applications"
fi
mkdir -p "$APPS"
say "instalando em $APPS/$APP_NAME"
rm -rf "$APPS/$APP_NAME.novo"
ditto "$BUILT" "$APPS/$APP_NAME.novo"
rm -rf "$APPS/$APP_NAME"
mv "$APPS/$APP_NAME.novo" "$APPS/$APP_NAME"
printf '%s\n' "$TAG" > "$DATA/versao-instalada"

# Ficam as duas versões mais novas e qualquer uma cujo núcleo ainda esteja rodando.
# `pgrep -a` (v1.17.1): no Mac o pgrep deixa de fora os próprios ancestrais, e o `metis atualizar`
# roda num terminal da MÊTIS, filho do núcleo em uso. Sem o -a, a cópia dele era apagada com ele no ar.
count=$(ls -1 "$DATA/versoes" | wc -l | tr -d ' ')
if [ "$count" -gt 2 ]; then
  ls -1 "$DATA/versoes" | sort -V | head -n $((count - 2)) | while read -r old; do
    [ "$old" = "$TAG" ] && continue
    if pgrep -a -f "$DATA/versoes/$old/core" >/dev/null 2>&1; then
      say "mantendo $old: o núcleo dela ainda está rodando"
    else
      rm -rf "$DATA/versoes/$old"
      say "apagada a cópia antiga $old"
    fi
  done
fi

say "pronto: MÊTIS $TAG instalada"
echo "  Feche a MÊTIS (⌘Q) e abra de novo. Os terminais continuam abertos: quando quiser,"
echo "  a janela oferece reiniciar o núcleo para a $TAG (os agentes seguem no guardião dos terminais)."
