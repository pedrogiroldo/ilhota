#!/bin/bash
# Builds Ilhota.app into ./build and (with --install) copies it to ~/Applications.
set -euo pipefail
cd "$(dirname "$0")"

APP_ID="com.giroldo.ilhota"
VERSION="1.0.0"
BUILD_NUMBER="1"
# mediaremoted (macOS 15.4+) only answers clients signed with a "com.apple." identifier.
HELPER_ID="com.apple.ilhota.mediahelper"
# Signing: the local certificate from ./make-cert.sh when it exists (macOS then keeps the
# permissions across rebuilds), otherwise ad-hoc. SIGN_IDENTITY overrides both.
SIGN_DIR="$HOME/Library/Application Support/IlhotaSigning"
SIGN_ARGS=()
if [[ -z "${SIGN_IDENTITY:-}" && -f "$SIGN_DIR/signing.keychain-db" ]]; then
  SIGN_IDENTITY="Ilhota Local Signing"
  SIGN_ARGS=(--keychain "$SIGN_DIR/signing.keychain-db")
  security unlock-keychain -p "$(cat "$SIGN_DIR/password")" "$SIGN_DIR/signing.keychain-db"
fi
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

# UNIVERSAL=1 builds for Apple Silicon and Intel (for sharing); the default is this Mac only.
ARCH_ARGS=()
[[ "${UNIVERSAL:-}" == "1" ]] && ARCH_ARGS=(--arch arm64 --arch x86_64)
swift build -c release ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"}
BIN="$(swift build -c release ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"} --show-bin-path)"

APP="build/Ilhota.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"
cp "$BIN/Ilhota" "$APP/Contents/MacOS/Ilhota"
cp "$BIN/IlhotaMediaHelper" "$APP/Contents/Helpers/IlhotaMediaHelper"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>Ilhota</string>
  <key>CFBundleIdentifier</key><string>${APP_ID}</string>
  <key>CFBundleName</key><string>Ilhota</string>
  <key>CFBundleDisplayName</key><string>Ilhota</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>NSHumanReadableCopyright</key><string>Ilhota</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSUIElement</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSCalendarsFullAccessUsageDescription</key><string>A Ilhota mostra seus próximos eventos no notch.</string>
  <key>NSBluetoothAlwaysUsageDescription</key><string>A Ilhota avisa quando um fone conecta e mostra a bateria dele.</string>
  <key>NSAudioCaptureUsageDescription</key><string>A Ilhota usa o som do Mac só para mover as barras do waveform. Nada é gravado.</string>
</dict>
</plist>
PLIST

# Hardened runtime + secure timestamp are what notarization requires; ad-hoc can't timestamp.
RUNTIME_ARGS=()
[[ "$SIGN_IDENTITY" != "-" ]] && RUNTIME_ARGS=(--options runtime --timestamp)
[[ "$SIGN_IDENTITY" == "Ilhota Local Signing" ]] && RUNTIME_ARGS=(--options runtime)
codesign -f -s "$SIGN_IDENTITY" ${SIGN_ARGS[@]+"${SIGN_ARGS[@]}"} ${RUNTIME_ARGS[@]+"${RUNTIME_ARGS[@]}"} \
  -i "$HELPER_ID" "$APP/Contents/Helpers/IlhotaMediaHelper"
codesign -f -s "$SIGN_IDENTITY" ${SIGN_ARGS[@]+"${SIGN_ARGS[@]}"} ${RUNTIME_ARGS[@]+"${RUNTIME_ARGS[@]}"} \
  --entitlements Ilhota.entitlements -i "$APP_ID" "$APP"
echo "Built $APP (signed with: $SIGN_IDENTITY)"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x Ilhota 2>/dev/null || true
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/Ilhota.app"
  cp -R "$APP" "$HOME/Applications/"
  open "$HOME/Applications/Ilhota.app"
  echo "Installed to ~/Applications/Ilhota.app"
fi
