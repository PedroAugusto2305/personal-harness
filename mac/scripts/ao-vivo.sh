#!/bin/bash
# Os testes que falam com um núcleo de verdade (as suítes `…AoVivoTests`), no núcleo isolado da bancada:
#   mac/scripts/ao-vivo.sh            # todas
#   mac/scripts/ao-vivo.sh Kanban     # só as do Kanban
set -euo pipefail
AQUI=$(cd "$(dirname "$0")/.." && pwd)
SAIDA=$(swift build --package-path "$AQUI" --build-tests 2>&1) || { grep error <<< "$SAIDA"; exit 1; }
RODAR=$(mktemp "${TMPDIR:-/tmp}/metis-ao-vivo.XXXXXX"); trap 'rm -f "$RODAR"' EXIT
# A bancada abre este arquivo no lugar do app, com $URL e $TOKEN do núcleo isolado; o HOME dela é outro.
printf '#!/bin/bash\nHOME=%q METIS_TESTE_URL="$URL" exec swift test --package-path %q --skip-build --filter %q >&2\n' "$HOME" "$AQUI" "${1:-}.*AoVivo" > "$RODAR"
chmod +x "$RODAR"
METIS_BANCADA_APP="$RODAR" METIS_BANCADA_SAIDA=1 "$AQUI/scripts/isolado.sh"
