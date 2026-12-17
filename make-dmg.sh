#!/bin/bash
# Builds a universal Ilhota.dmg for sharing, signed with Developer ID and notarized by Apple.
#
# One-time setup:
#   1. A "Developer ID Application" certificate in the login keychain
#      (Xcode → Settings → Accounts → Manage Certificates → + → Developer ID Application).
#   2. Notary credentials saved in the keychain under the profile "Ilhota":
#      xcrun notarytool store-credentials Ilhota --apple-id <apple id> --team-id <team id>
#
# NOTARIZE=0 skips notarization (to test the DMG locally).
set -euo pipefail
cd "$(dirname "$0")"

PROFILE="${NOTARY_PROFILE:-Ilhota}"
if [[ -z "${SIGN_IDENTITY:-}" ]]; then
  SIGN_IDENTITY="$(security find-identity -v -p codesigning | grep -o '"Developer ID Application: [^"]*"' | head -1 | tr -d '"')"
fi
[[ -n "$SIGN_IDENTITY" ]] || { echo "No Developer ID Application certificate found (see the top of this file)."; exit 1; }
echo "Signing with: $SIGN_IDENTITY"

SIGN_IDENTITY="$SIGN_IDENTITY" UNIVERSAL=1 ./build.sh

VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' build/Ilhota.app/Contents/Info.plist)"
DMG="build/Ilhota-$VERSION.dmg"
VOLUME="Ilhota"
STAGE="$(mktemp -d)"; RW="$(mktemp -u).dmg"
cleanup() { hdiutil detach "/Volumes/$VOLUME" -quiet 2>/dev/null || true; rm -rf "$STAGE" "$RW"; }
trap cleanup EXIT

cp -R build/Ilhota.app "$STAGE/"
ln -s /Applications "$STAGE/Aplicativos"
mkdir "$STAGE/.background"
cp Resources/dmg-background.tiff "$STAGE/.background/background.tiff"

# A writable image first, so Finder can save the window layout into it.
hdiutil detach "/Volumes/$VOLUME" -quiet 2>/dev/null || true
hdiutil create -volname "$VOLUME" -srcfolder "$STAGE" -fs HFS+ -format UDRW -ov "$RW" >/dev/null
hdiutil attach "$RW" -noautoopen -quiet
# Window 640 x 400 with the background, app on the left, Applications on the right.
if ! osascript <<APPLESCRIPT
tell application "Finder"
  tell disk "$VOLUME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 840, 548}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 112
    set text size of opts to 13
    set background picture of opts to file ".background:background.tiff"
    set position of item "Ilhota.app" of container window to {170, 190}
    set position of item "Aplicativos" of container window to {470, 190}
    update without registering applications
    delay 1
    close
  end tell
end tell
APPLESCRIPT
then
  echo "Finder layout skipped (allow Terminal to control Finder for the styled window)."
fi
SetFile -a C "/Volumes/$VOLUME" 2>/dev/null || true
sync
hdiutil detach "/Volumes/$VOLUME" -quiet
rm -f "$DMG"
hdiutil convert "$RW" -format UDZO -imagekey zlib-level=9 -o "$DMG" >/dev/null
codesign -f -s "$SIGN_IDENTITY" --timestamp "$DMG"

if [[ "${NOTARIZE:-1}" == "1" ]]; then
  xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
  xcrun stapler staple "$DMG"
  spctl -a -vv -t open --context context:primary-signature "$DMG"
fi
echo "Ready: $DMG"
