#!/bin/bash
# Bancada da MÊTIS: um núcleo isolado (outra pasta de dados, outra porta, outro HOME), com
# projetos de exemplo e um `claude` de mentira, e o app aberto nele. Não toca no núcleo em uso, nas
# contas das CLIs nem nas preferências do app instalado.
#
#   mac/scripts/isolado.sh                                   # abre o app para mexer; fecha tudo ao sair
#   mac/scripts/isolado.sh --foto /tmp/a.png --espera 6      # o que vier depois vai para o app
#   METIS_BANCADA_SPRITES=~/.harness/agentes mac/scripts/isolado.sh --tela inicio   # com as suas sprites
#   METIS_BANCADA_DOTS=<pasta> mac/scripts/isolado.sh --tela agentes                # com dots de pelúcia (<id>.png e <id>-pose-<estado>.png)
#   METIS_BANCADA_KANBAN=1 mac/scripts/isolado.sh --tela kanban                     # com a coluna Auto cheia (de mentira)
#   METIS_BANCADA_GIT=mudancas|conflito mac/scripts/isolado.sh --painel mudancas    # o git da worktree com o que mostrar
#   METIS_BANCADA_AJUSTES=1 mac/scripts/isolado.sh --tela ajustes:contas            # com contas, 30 dias de uso, comandos e skills
#   METIS_BANCADA_WORKTREES=1 mac/scripts/isolado.sh --tela terminais                # com worktrees: fixada, apelido, cor, mudança sem commit
#   METIS_BANCADA_AUTOMACOES=1 mac/scripts/isolado.sh --tela automacoes               # com automações: publicada, na aprovação, com erro
#   METIS_BANCADA_MODELO=claude-opus-4-1 mac/scripts/isolado.sh                     # a 1ª conversa nessa versão (a 4.1 não existe mais: aparece o aviso)
#   METIS_BANCADA_ANTES='curl …' mac/scripts/isolado.sh …    # roda depois de criar as sessões ($URL, $TOKEN, $S1)
set -euo pipefail
AQUI=$(cd "$(dirname "$0")/.." && pwd)
CORE=${METIS_BANCADA_CORE:-$AQUI/../core/.venv/bin/harness-core}
APP=${METIS_BANCADA_APP:-$AQUI/build/MÊTIS.app/Contents/MacOS/Metis}
[[ -x "$CORE" ]] || { echo "falta o núcleo desta cópia: (cd core && uv sync)"; exit 1; }
[[ -x "$APP" ]] || { echo "falta o app: mac/scripts/montar.sh"; exit 1; }
# A bancada roda uma cópia com outro identificador: com o mesmo, ela gravaria a posição da janela e os dados do
# WebKit por cima dos da MÊTIS instalada. Refeita só quando o app muda.
if [[ -z "${METIS_BANCADA_APP:-}" ]]; then
  COPIA="$AQUI/build/bancada/MÊTIS bancada.app"
  if [[ ! -x "$COPIA/Contents/MacOS/Metis" || "$APP" -nt "$COPIA/Contents/MacOS/Metis" ]]; then
    NOVA=$(mktemp -d "$AQUI/build/bancada.XXXXXX")
    cp -Rc "$AQUI/build/MÊTIS.app" "$NOVA/app"
    plutil -replace CFBundleIdentifier -string dev.pedroaquino.metis.bancada "$NOVA/app/Contents/Info.plist"
    codesign --force --sign - "$NOVA/app" >/dev/null 2>&1; touch "$NOVA/app/Contents/MacOS/Metis"
    mkdir -p "$AQUI/build/bancada"; rm -rf "$COPIA"; mv "$NOVA/app" "$COPIA"; rmdir "$NOVA"
  fi
  APP="$COPIA/Contents/MacOS/Metis"
fi

# Com a tela bloqueada o macOS não desenha as janelas: a foto sairia em branco.
if [[ " $* " == *" --foto "* ]] && ioreg -n Root -d1 | grep -c '"CGSSessionScreenIsLocked"=Yes' >/dev/null; then echo "a tela está bloqueada: a foto sairia em branco"; exit 3; fi

TMP=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/metis-bancada.XXXXXX")" && pwd -P)
CASA="$TMP/casa"; export TOKEN; TOKEN=$(openssl rand -hex 16)
PORTA=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
export URL="http://127.0.0.1:$PORTA"
mkdir -p "$CASA/.harness" "$TMP/Brain/01-PROJETOS/Loja" "$TMP/worktrees" "$TMP/projetos/loja/Sources" "$TMP/projetos/vazia" "$TMP/perfis" "$TMP/bin"
cp "$AQUI/scripts/isolado/claude" "$AQUI/scripts/isolado/conversa.jsonl" "$TMP/bin/"
[[ -z "${METIS_BANCADA_LONGA:-}" ]] || echo "$METIS_BANCADA_LONGA" > "$TMP/bin/longa"
# Etapa 9a: o estúdio da sprite pede ao `codex` de mentira, com o Python do núcleo (ele usa o Pillow).
sed "1s|.*|#!$(dirname "$CORE")/python|" "$AQUI/scripts/isolado/codex" > "$TMP/bin/codex" && chmod +x "$TMP/bin/codex"
printf 'import Foundation\n\nstruct Barra {\n    var texto = ""\n}\n' > "$TMP/projetos/loja/Sources/Barra.swift"
python3 "$AQUI/scripts/isolado/semear.py" cofre "$TMP/Brain"
python3 "$AQUI/scripts/isolado/semear.py" artefatos "$CASA" "$TMP/projetos/loja"
printf -- '---\ntipo: decisao\nprojeto: Loja\n---\n# Entrega pelo núcleo\n' > "$TMP/Brain/01-PROJETOS/Loja/Entrega da mensagem é do núcleo.md"
(cd "$TMP/projetos/loja" && git init -q -b main && git add . && git -c user.name=bancada -c user.email=bancada@exemplo commit -qm inicial)

[[ "${METIS_BANCADA_CONECTORES:-}" != 1 ]] || python3 "$AQUI/scripts/isolado/semear.py" conectores "$CASA/.harness" "$TMP/cofre.json"
[[ "${METIS_BANCADA_AJUSTES:-}" != 1 ]] || python3 "$AQUI/scripts/isolado/semear.py" ajustes "$CASA" "$TMP/projetos/loja"
[[ -z "${METIS_BANCADA_GIT:-}" ]] || python3 "$AQUI/scripts/isolado/semear.py" git "$TMP/projetos/loja" "$METIS_BANCADA_GIT"

AMBIENTE=(env -u HARNESS_SESSION_ID -u HARNESS_CORE_URL "HOME=$CASA" "HARNESS_HOME=$CASA/.harness" "HARNESS_MAIN_HOME=$CASA/.harness" "HARNESS_PROFILES_DIR=$TMP/perfis"
  "HARNESS_PORT=$PORTA" "HARNESS_TOKEN=$TOKEN" "HARNESS_WORKTREES_DIR=$TMP/worktrees" "HARNESS_PROJECTS_DIR=$TMP/projetos"
  "HARNESS_CLAUDE_JSON=$CASA/.claude.json" "BRAIN_VAULT=$TMP/Brain" METIS_TESTE_RAPIDO=1 "PATH=$TMP/bin:$PATH"
  # O cofre dos conectores é um arquivo daqui, nunca o Keychain do Mac.
  "PYTHONPATH=$AQUI/scripts/isolado" PYTHON_KEYRING_BACKEND=cofre_de_arquivo.Cofre "METIS_BANCADA_COFRE=$TMP/cofre.json")
export METIS_BANCADA_SPRITES="${METIS_BANCADA_SPRITES:-}" METIS_BANCADA_DOTS="${METIS_BANCADA_DOTS:-}" POSES="$CASA/.harness/agentes/sprites"
"${AMBIENTE[@]}" "$CORE" > "$TMP/nucleo.log" 2>&1 &
NUCLEO=$!
fim() {
  curl -fsS -m 5 -X POST -H "X-Harness-Token: $TOKEN" "$URL/desligar?terminais=fechar" >/dev/null 2>&1 || true
  for _ in $(seq 40); do kill -0 "$NUCLEO" 2>/dev/null || break; sleep 0.25; done
  kill "$NUCLEO" 2>/dev/null || true
  # A pasta foi criada aqui em cima, por este script.
  if [[ "${METIS_BANCADA_GUARDAR:-}" == 1 ]]; then echo "dados: $TMP"; else rm -rf "$TMP"; fi
}
trap fim EXIT
for _ in $(seq 160); do curl -fsS -m 1 "$URL/health" >/dev/null 2>&1 && break; sleep 0.25; done
pedir() { curl -fsS -m 10 -X "$1" -H "X-Harness-Token: $TOKEN" -H 'Content-Type: application/json' "$URL$2" ${3:+-d "$3"}; }
for p in loja vazia; do pedir POST /projects "{\"path\":\"$TMP/projetos/$p\"}" >/dev/null || echo "aviso: projeto $p não entrou"; done
python3 "$AQUI/scripts/isolado/semear.py" nucleo || echo "aviso: agentes e rotinas não entraram"
# Sem o agendador (METIS_TESTE_RAPIDO) o núcleo não procura artefatos sozinho.
pedir GET "/artefatos?atualizar=true" >/dev/null || echo "aviso: artefatos não entraram"
criar() { pedir POST /sessions "{\"kind\":\"$1\",\"cwd\":\"$2\",\"title\":\"$3\"${4:+,\"agent\":\"$4\"}${5:+,\"model\":\"$5\"}}" | python3 -c 'import json,sys; print(json.load(sys.stdin)["id"])'; }
export S1 S2 S3
S1=$(criar claude "$TMP/projetos/loja" "Entrega da mensagem" "${METIS_BANCADA_AGENTE:-}" "${METIS_BANCADA_MODELO:-}"); S2=$(criar shell "$TMP/projetos/loja" "Terminal"); S3=$(criar claude "$TMP/projetos/vazia" "Conversa nova")
[[ "${METIS_BANCADA_QUADROS:-}" != 1 ]] || python3 "$AQUI/scripts/isolado/semear.py" quadros "$TMP/Brain" || echo "aviso: os quadros não entraram"
[[ "${METIS_BANCADA_AUTOMACOES:-}" != 1 ]] || python3 "$AQUI/scripts/isolado/semear.py" automacoes "$CASA" || echo "aviso: as automações não entraram"
[[ "${METIS_BANCADA_ESTUDO:-}" != 1 ]] || python3 "$AQUI/scripts/isolado/semear.py" estudo "$TMP/Brain" "$CASA" || echo "aviso: o estudo não entrou"
[[ "${METIS_BANCADA_WORKTREES:-}" != 1 ]] || python3 "$AQUI/scripts/isolado/semear.py" worktrees "$TMP/projetos/loja" "$TMP/preferencias" || echo "aviso: worktrees não entraram"
sleep 1.5
ARGS=("$@"); for i in "${!ARGS[@]}"; do case "${ARGS[$i]}" in @S1) ARGS[$i]=$S1;; @S2) ARGS[$i]=$S2;; @S3) ARGS[$i]=$S3;; esac; done  # as sessões semeadas, pelo nome
[[ " $* " == *" --tela "* ]] || ARGS=(--tela terminal --sessao "$S1" "$@")
if [[ "${METIS_BANCADA_KANBAN:-}" == 1 ]]; then python3 "$AQUI/scripts/isolado/semear.py" eventos "$TMP/kanban.jsonl" && ARGS+=(--eventos "$TMP/kanban.jsonl"); fi
[[ -n "${METIS_BANCADA_ANTES:-}" ]] && (eval "$METIS_BANCADA_ANTES") &
SAIU=0
"${AMBIENTE[@]}" "CFFIXED_USER_HOME=$CASA" "METIS_PREFERENCIAS=$TMP/preferencias" "METIS_DEPURAR=${METIS_DEPURAR:-0}" "$APP" "${ARGS[@]}" 2> "$TMP/app.log" || SAIU=$?
# Os testes ao vivo (ao-vivo.sh) rodam no lugar do app: mostra o resultado deles e devolve o código.
if [[ "${METIS_BANCADA_SAIDA:-}" == 1 ]]; then grep -E "✔|✘|↳|Test run|error" "$TMP/app.log" || true; exit "$SAIU"; fi
[[ "${METIS_DEPURAR:-}" == 1 ]] && { grep -E '^janela:' "$TMP/app.log" || true; }
[[ $SAIU == 0 ]] || { echo "o app saiu com erro:"; tail -20 "$TMP/app.log"; }
grep -vE '^$' "$TMP/app.log" | grep -iE 'fatal|error|crash' | head -5 || true
