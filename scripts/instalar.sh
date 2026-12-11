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
# quando vê uma tag nova. Monta a cópia, roda o uv sync, o npm ci e o build, e guarda o app pronto em
# <cópia>/.pronta/MÊTIS.app com o commit em .pronta/commit; não toca no app instalado nem na versão
# em uso. O núcleo faz depois o teste rápido e grava .pronta/testada. Quando a instalação normal
# acha a cópia já preparada e testada no mesmo commit, ela pula o npm ci e o build.
# Uma montagem por vez (trava em <dados>/versoes/.montando): a instalação normal espera a outra
# terminar; a preparação desiste com o código 75 e tenta na próxima rodada.
#
# MÊTIS nativa (F1 da migração para Swift): quando ela está instalada (~/Applications ou
# /Applications, `MÊTIS nativa.app`) e o Mac tem o Swift, a preparação monta também o app em Swift da
# versão (mac/scripts/montar.sh) em <cópia>/.pronta/MÊTIS nativa.app, e a instalação troca a nativa
# instalada. É opcional: se o build do Swift falhar, a versão segue pronta só com a MÊTIS de hoje.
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
NATIVE_NAME="MÊTIS nativa.app"

say() { printf '\033[1m· %s\033[0m\n' "$*"; }
fail() { printf '\033[31mmetis: %s\033[0m\n' "$*" >&2; exit 1; }

# F1: a MÊTIS nativa instalada, se houver (a de ~/Applications primeiro, onde o montar.sh instala).
native_installed() {
  # METIS_NATIVA_APPS (os testes) vale sozinha: a nativa de verdade do Mac não entra.
  if [ -n "${METIS_NATIVA_APPS:-}" ]; then set -- "$METIS_NATIVA_APPS"; else set -- "$HOME/Applications" /Applications; fi
  for dir in "$@"; do
    if [ -d "$dir/$NATIVE_NAME" ]; then
      printf '%s\n' "$dir/$NATIVE_NAME"
      return 0
    fi
  done
  return 1
}

# Monta a nativa desta cópia em $1 (a pasta .pronta). Nunca para o script: devolve 1 se não montou.
build_native() {
  [ -x "$DEST/mac/scripts/montar.sh" ] || return 1
  if ! command -v swift >/dev/null 2>&1; then
    printf 'aviso: sem o Swift no PATH, a MÊTIS nativa desta versão não foi montada\n'
    return 1
  fi
  say "MÊTIS nativa (swift build; opcional)"
  native_log="$DATA/versoes/.nativa-$TAG.log"
  if METIS_SWIFT_BUILD="${METIS_BUILD:-$DATA/build}/swift" "$DEST/mac/scripts/montar.sh" release >"$native_log" 2>&1 \
    && [ -d "$DEST/mac/build/$NATIVE_NAME" ]; then
    tail -n 1 "$native_log"
    rm -f "$native_log"
    rm -rf "$1/$NATIVE_NAME"
    ditto "$DEST/mac/build/$NATIVE_NAME" "$1/$NATIVE_NAME"
    return 0
  fi
  printf 'aviso: a MÊTIS nativa não montou (registro em %s); a versão segue sem ela\n' "$native_log"
  return 1
}

PREPARAR=0
if [ "${1:-}" = "--preparar" ]; then
  PREPARAR=1
  shift
  [ -n "${1:-}" ] || fail "--preparar pede a versão (ex.: --preparar v1.18.0)"
fi

for tool in git uv npm cargo; do
  command -v "$tool" >/dev/null 2>&1 || fail "falta o $tool no PATH"
done

TAG="${1:-$(git -C "$REPO" tag --list 'v*' --sort=-v:refname | head -n 1)}"
[ -n "$TAG" ] || fail "nenhuma versão marcada (tag v*) em $REPO"
git -C "$REPO" rev-parse -q --verify "refs/tags/$TAG" >/dev/null || fail "a versão $TAG não existe em $REPO"
DEST="$DATA/versoes/$TAG"
READY="$DEST/.pronta"

mkdir -p "$DATA/versoes"
# Uma montagem por vez: duas no mesmo alvo do Rust ou na mesma cópia se atropelam.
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
  say "app já preparado em segundo plano e testado: sem npm ci nem build"
  BUILT="$READY/$APP_NAME"
else
  say "tela (npm ci)"
  (cd "$DEST/app" && npm ci --no-audit --no-fund --loglevel=error)

  # O alvo do Rust fica fora da cópia e é o mesmo para todas as versões: só a primeira
  # compilação é longa (vários minutos num Mac Intel); as próximas reaproveitam as dependências.
  say "app (tauri build; a primeira vez demora)"
  TARGET_DIR="${METIS_BUILD:-$DATA/build}/target"
  (cd "$DEST/app" && env -u METIS_DEV CARGO_TARGET_DIR="$TARGET_DIR" npm run tauri -- build --bundles app)
  BUILT="$TARGET_DIR/release/bundle/macos/$APP_NAME"
  [ -d "$BUILT" ] || fail "o build não gerou $BUILT"
fi

if [ "$PREPARAR" = 1 ]; then
  # O alvo do Rust é de todas as versões: o app desta fica guardado na cópia dela.
  mkdir -p "$READY"
  ditto "$BUILT" "$READY/$APP_NAME"
  printf '%s\n' "$COMMIT" > "$READY/commit"
  if native_installed >/dev/null; then
    build_native "$READY" || true
  fi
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

# F1: a MÊTIS nativa instalada acompanha a versão (a preparada, ou montada agora).
if NATIVE="$(native_installed)"; then
  NATIVE_READY=""
  if [ "$PREPARED" = 1 ] && [ -d "$READY/$NATIVE_NAME" ]; then
    NATIVE_READY="$READY/$NATIVE_NAME"
  else
    TMP_NATIVE="$(mktemp -d)"
    if build_native "$TMP_NATIVE"; then
      NATIVE_READY="$TMP_NATIVE/$NATIVE_NAME"
    fi
  fi
  if [ -n "$NATIVE_READY" ]; then
    say "instalando a MÊTIS nativa em $NATIVE"
    rm -rf "$NATIVE.novo"
    ditto "$NATIVE_READY" "$NATIVE.novo"
    rm -rf "$NATIVE"
    mv "$NATIVE.novo" "$NATIVE"
  fi
  [ -z "${TMP_NATIVE:-}" ] || rm -rf "$TMP_NATIVE"
fi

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
