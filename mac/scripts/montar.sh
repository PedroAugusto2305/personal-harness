#!/bin/bash
# Monta a "MÊTIS nativa.app" a partir do pacote SwiftPM, sem projeto do Xcode (F0 do
# docs/MIGRACAO-SWIFT.md). Outro identificador e outro nome: fica ao lado da MÊTIS atual,
# que não é tocada.
#
#   mac/scripts/montar.sh            # debug, em mac/build/
#   mac/scripts/montar.sh release    # release, em mac/build/
#   mac/scripts/montar.sh release --instalar   # e copia para ~/Applications
set -euo pipefail
AQUI=$(cd "$(dirname "$0")/.." && pwd)
CONFIG=${1:-debug}
NOME="MÊTIS nativa"
ID="dev.pedroaquino.metis.nativo"
VERSAO="0.0.1-f0"

cd "$AQUI"
INICIO=$(date +%s)
swift build -c "$CONFIG" --product MetisNativo
BIN=$(swift build -c "$CONFIG" --show-bin-path)/MetisNativo

APP="$AQUI/build/$NOME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MetisNativo"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$NOME</string>
  <key>CFBundleDisplayName</key><string>$NOME</string>
  <key>CFBundleIdentifier</key><string>$ID</string>
  <key>CFBundleExecutable</key><string>MetisNativo</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSAO</string>
  <key>CFBundleVersion</key><string>$VERSAO</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST
# Assinatura ad-hoc, como a MÊTIS atual: basta para um Mac e um usuário.
codesign --force --sign - "$APP" >/dev/null 2>&1 || echo "aviso: codesign falhou (o app abre do mesmo jeito)"
echo "montado: $APP ($CONFIG, $(( $(date +%s) - INICIO )) s)"

if [[ "${2:-}" == "--instalar" ]]; then
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/$NOME.app"
  cp -R "$APP" "$HOME/Applications/"
  echo "instalado: $HOME/Applications/$NOME.app"
fi
