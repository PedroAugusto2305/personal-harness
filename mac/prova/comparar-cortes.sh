#!/bin/bash
# Compara SwiftTerm e xterm.js em vários momentos de uma gravação: depois de cada pedaço que
# chegou do WebSocket, de N em N pedaços, e no fim. Usa o BASE.tempos.json da gravação.
#   NODE_PATH=<pasta com @xterm/headless> prova/comparar-cortes.sh BASE [cols] [rows] [passo]
set -u
BASE=$1; COLS=${2:-120}; ROWS=${3:-32}; PASSO=${4:-10}
AQUI=$(cd "$(dirname "$0")" && pwd)
PROVA="$AQUI/../.build/debug/metis-terminal-prova"
TMP=$(mktemp -d)
CORTES=$(python3 - "$BASE.tempos.json" "$PASSO" <<'PY'
import json, sys
t = json.load(open(sys.argv[1]))["linha_do_tempo"]
passo = int(sys.argv[2])
total, cortes = 0, []
pedacos = [e for e in t if isinstance(e[1], int)]
for i, (_, n) in enumerate(pedacos):
    total += n
    if i % passo == passo - 1 or i == len(pedacos) - 1:
        cortes.append(total)
print(" ".join(map(str, cortes)))
PY
)
IGUAIS=0; DIFERENTES=0
for N in $CORTES; do
  "$PROVA" reproduzir "$BASE.bin" --cols "$COLS" --rows "$ROWS" --ate "$N" --saida "$TMP/s.json" 2>/dev/null
  node "$AQUI/xterm-headless.mjs" "$BASE.bin" --cols "$COLS" --rows "$ROWS" --ate "$N" --saida "$TMP/x.json" 2>/dev/null
  if python3 "$AQUI/comparar.py" "$TMP/s.json" "$TMP/x.json" > "$TMP/r.txt"; then
    IGUAIS=$((IGUAIS + 1))
  else
    DIFERENTES=$((DIFERENTES + 1))
    echo "--- corte em $N bytes:"; head -20 "$TMP/r.txt"
  fi
done
echo "cortes iguais: $IGUAIS · diferentes: $DIFERENTES"
rm -rf "$TMP"
