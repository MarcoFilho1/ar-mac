#!/bin/zsh
# Monta o ar-mac.app: compila em release e coloca o binário num .app assinado.
# Base: scripts/build-app.sh do Falaí. Saída: build/ar-mac.app
#
#   scripts/build-app.sh            # release
#   scripts/build-app.sh --debug    # debug
#
# O modo demonstração (ARMAC_DEMO=1) usa dados embutidos no código: nada de fixtures no .app.
set -euo pipefail
export PATH=/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin
cd "${0:a:h}/.."

CONFIG=release
[[ "${1:-}" == "--debug" ]] && CONFIG=debug

echo "1/4 Swift ($CONFIG)"
swift build -c "$CONFIG" --product ArMac
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

echo "2/4 ar-mac.app"
APP=build/ar-mac.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/ArMac" "$APP/Contents/MacOS/ArMac"
[[ -f Resources/AppIcon.icns ]] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
VERSION="$(git describe --tags --always 2>/dev/null || echo dev)"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>ar-mac</string>
  <key>CFBundleDisplayName</key><string>ar-mac</string>
  <key>CFBundleIdentifier</key><string>dev.marcofilho.armac</string>
  <key>CFBundleExecutable</key><string>ArMac</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSLocalNetworkUsageDescription</key><string>O ar-mac usa a rede local para controlar a TV.</string>
</dict>
</plist>
PLIST

# Assinatura estável ("Falai Dev"): o Keychain não pede acesso de novo a cada versão.
if security find-identity -v -p codesigning | grep -q "Falai Dev"; then
  IDENTITY="Falai Dev"
else
  IDENTITY="-"
fi
echo "3/4 assinatura ($IDENTITY)"
codesign --force --deep --sign "$IDENTITY" "$APP" >/dev/null
echo "4/4 pronto: $PWD/$APP"
