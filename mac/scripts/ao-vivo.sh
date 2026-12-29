#!/bin/bash
# Os testes que falam com um núcleo de verdade (as suítes `…AoVivoTests`), no núcleo isolado da bancada:
#   mac/scripts/ao-vivo.sh            # todas
#   mac/scripts/ao-vivo.sh Kanban     # só as do Kanban
set -euo pipefail
AQUI=$(cd "$(dirname "$0")/.." && pwd)
SAIDA=$(swift build --package-path "$AQUI" --build-tests 2>&1) || { grep error <<< "$SAIDA"; exit 1; }
PASTA=$(mktemp -d "${TMPDIR:-/tmp}/metis-ao-vivo.XXXXXX"); trap 'rm -rf "$PASTA"' EXIT
# A bancada abre este arquivo no lugar do app, com $URL e $TOKEN do núcleo isolado; o HOME dela é outro.
rodar() {
  local rodar="$PASTA/$1"; shift
  printf '#!/bin/bash\nHOME=%q METIS_TESTE_URL="$URL" exec swift test --package-path %q --skip-build %s >&2\n' "$HOME" "$AQUI" "$*" > "$rodar"
  chmod +x "$rodar"
  METIS_BANCADA_APP="$rodar" METIS_BANCADA_SAIDA=1 "$AQUI/scripts/isolado.sh"
}
if [[ -n "${1:-}" ]]; then rodar uma "--filter '$1.*AoVivo'"; exit; fi
# A dos Ajustes importa um backup, que troca os dados do núcleo inteiro: ela tem um núcleo só dela.
rodar ajustes "--filter 'Ajustes.*AoVivo'" & AJUSTES=$!
SAIU=0; rodar outras "--filter AoVivo --skip AjustesAoVivo" || SAIU=$?
wait "$AJUSTES" || SAIU=$?
exit "$SAIU"
