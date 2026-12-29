#!/bin/bash
# Monta a "MÊTIS.app" a partir do pacote SwiftPM, sem projeto do Xcode, em mac/build/. Quem instala é o
# scripts/instalar.sh (a versão marcada com tag); aqui só monta.
#
#   mac/scripts/montar.sh                      # debug
#   mac/scripts/montar.sh release              # release
#   METIS_VARIANTE=dev mac/scripts/montar.sh   # "MÊTIS Dev.app", com outro identificador (scripts/dev.sh)
#
# O app leva as fontes da casa (Recursos/Fontes), o ícone e, no Info.plist, a pasta do núcleo desta
# cópia (MetisNucleoPasta), para subir o núcleo certo quando nenhum estiver no ar. A versão é a do
# núcleo (core/pyproject.toml). O identificador é o que a MÊTIS sempre teve (até a 1.21 ela era em
# Tauri): com ele vêm os logins do navegador embutido e a permissão dos avisos.
# METIS_SWIFT_BUILD=<pasta> guarda a compilação fora da cópia (a preparação em segundo plano usa
# uma pasta só para todas as versões: só a primeira é longa).
set -euo pipefail
AQUI=$(cd "$(dirname "$0")/.." && pwd)
CONFIG=${1:-debug}
NOME="MÊTIS"
ID="dev.pedroaquino.metis"
if [[ "${METIS_VARIANTE:-}" == dev ]]; then
  NOME="MÊTIS Dev"
  ID="dev.pedroaquino.metis.dev"
elif [[ "${METIS_VARIANTE:-}" == dots ]]; then
  NOME="MÊTIS Dots"  # protótipo: só a janela dos dots, sem núcleo
  ID="dev.pedroaquino.metis.dots"
fi
NUCLEO=$(cd "$AQUI/../core" && pwd -P)
VERSAO=$(sed -n 's/^version = "\(.*\)"/\1/p' "$NUCLEO/pyproject.toml" | head -n 1)
VERSAO=${VERSAO:-0.0.0}

cd "$AQUI"
INICIO=$(date +%s)
ESCRATCH=()
if [[ -n "${METIS_SWIFT_BUILD:-}" ]]; then
  ESCRATCH=(--scratch-path "$METIS_SWIFT_BUILD")
fi
swift build -c "$CONFIG" ${ESCRATCH[@]+"${ESCRATCH[@]}"} --product MetisNativo
BIN=$(swift build -c "$CONFIG" ${ESCRATCH[@]+"${ESCRATCH[@]}"} --show-bin-path)/MetisNativo

APP="$AQUI/build/$NOME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Metis"
cp -R "$AQUI/Recursos/Fontes" "$APP/Contents/Resources/Fontes"
cp "$AQUI/Recursos/Metis.icns" "$APP/Contents/Resources/Metis.icns"
# F2: o script que o navegador embutido põe nas páginas (seletor, console, rede e os comandos dos agentes).
cp "$AQUI/Recursos/navegador.js" "$APP/Contents/Resources/navegador.js"
# Etapa 6: o Mermaid (12.2.0, MIT) desenha os diagramas da conversa num WebKit escondido.
cp "$AQUI/Recursos/mermaid.min.js" "$APP/Contents/Resources/mermaid.min.js"
# Etapa 7d: as marcas dos Conectores (simple-icons, CC0), geradas por scripts/marcas.mjs.
cp "$AQUI/Recursos/marcas.json" "$APP/Contents/Resources/marcas.json"
# Etapa 9a: o Templo de Métis, de dia e de noite.
cp "$AQUI/Recursos/Templo/templo-dia.jpg" "$AQUI/Recursos/Templo/templo-noite.jpg" "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$NOME</string>
  <key>CFBundleDisplayName</key><string>$NOME</string>
  <key>CFBundleIdentifier</key><string>$ID</string>
  <key>CFBundleExecutable</key><string>Metis</string>
  <key>CFBundleIconFile</key><string>Metis</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSAO</string>
  <key>CFBundleVersion</key><string>$VERSAO</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSMicrophoneUsageDescription</key><string>Para ditar mensagens aos agentes. O áudio é transcrito neste Mac.</string>
  <key>MetisNucleoPasta</key><string>$NUCLEO</string>
$([[ "${METIS_VARIANTE:-}" != dots ]] || echo '  <key>MetisDots</key><true/>')
</dict>
</plist>
PLIST
# Assinatura ad-hoc: basta para um Mac e um usuário.
codesign --force --sign - "$APP" >/dev/null 2>&1 || echo "aviso: codesign falhou (o app abre do mesmo jeito)"
echo "montado: $APP ($CONFIG, v$VERSAO, $(( $(date +%s) - INICIO )) s)"
