#!/bin/bash
# Monta a "MÊTIS nativa.app" a partir do pacote SwiftPM, sem projeto do Xcode (F0 e F1 do
# docs/MIGRACAO-SWIFT.md). Outro identificador e outro nome: fica ao lado da MÊTIS atual,
# que não é tocada.
#
#   mac/scripts/montar.sh            # debug, em mac/build/
#   mac/scripts/montar.sh release    # release, em mac/build/
#   mac/scripts/montar.sh release --instalar   # e copia para ~/Applications
#
# F1: o app leva as fontes da casa (Recursos/Fontes), o ícone e, no Info.plist, a pasta do núcleo
# desta cópia (MetisNucleoPasta), para subir o núcleo certo quando nenhum estiver no ar, como a
# MÊTIS atual faz com o caminho gravado no build. A versão é a do núcleo (core/pyproject.toml).
# METIS_SWIFT_BUILD=<pasta> guarda a compilação fora da cópia (a preparação em segundo plano usa
# uma pasta só para todas as versões, como o alvo do Rust).
set -euo pipefail
AQUI=$(cd "$(dirname "$0")/.." && pwd)
CONFIG=${1:-debug}
NOME="MÊTIS nativa"
ID="dev.pedroaquino.metis.nativo"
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
cp "$BIN" "$APP/Contents/MacOS/MetisNativo"
cp -R "$AQUI/Recursos/Fontes" "$APP/Contents/Resources/Fontes"
cp "$AQUI/Recursos/MetisNativa.icns" "$APP/Contents/Resources/MetisNativa.icns"
# F2: o script das páginas do navegador embutido é o mesmo da casca Tauri (um arquivo só nos dois apps).
cp "$AQUI/../app/src-tauri/src/browser.js" "$APP/Contents/Resources/navegador.js"
# Etapa 6: o Mermaid (12.2.0, MIT) desenha os diagramas da conversa num WebKit escondido.
cp "$AQUI/Recursos/mermaid.min.js" "$APP/Contents/Resources/mermaid.min.js"
# Etapa 7d: as marcas dos Conectores (simple-icons, CC0), geradas por scripts/marcas.mjs.
cp "$AQUI/Recursos/marcas.json" "$APP/Contents/Resources/marcas.json"
# Etapa 9a: o Templo de Métis, de dia e de noite (os mesmos desenhos da tela React).
cp "$AQUI/../app/src/assets/templo-dia.jpg" "$AQUI/../app/src/assets/templo-noite.jpg" "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$NOME</string>
  <key>CFBundleDisplayName</key><string>$NOME</string>
  <key>CFBundleIdentifier</key><string>$ID</string>
  <key>CFBundleExecutable</key><string>MetisNativo</string>
  <key>CFBundleIconFile</key><string>MetisNativa</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSAO</string>
  <key>CFBundleVersion</key><string>$VERSAO</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSMicrophoneUsageDescription</key><string>Para ditar mensagens aos agentes. O áudio é transcrito neste Mac.</string>
  <key>MetisNucleoPasta</key><string>$NUCLEO</string>
</dict>
</plist>
PLIST
# Assinatura ad-hoc, como a MÊTIS atual: basta para um Mac e um usuário.
codesign --force --sign - "$APP" >/dev/null 2>&1 || echo "aviso: codesign falhou (o app abre do mesmo jeito)"
echo "montado: $APP ($CONFIG, v$VERSAO, $(( $(date +%s) - INICIO )) s)"

if [[ "${2:-}" == "--instalar" ]]; then
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/$NOME.app"
  cp -R "$APP" "$HOME/Applications/"
  echo "instalado: $HOME/Applications/$NOME.app"
fi
