#!/bin/bash
# Builds Ignitris.app into mac/build/.
#
#   ./build.sh            release build, checks run first, signed for this Mac
#   ./build.sh --debug    debug build
#
# Signing: set IGNITRIS_SIGN_ID to a "Developer ID Application: …" identity to sign for other Macs.
# Without it the app is signed ad hoc, which runs on this Mac only.
set -euo pipefail

cd "$(dirname "$0")"
MAC_DIR="$(pwd)"
REPO_DIR="$(cd .. && pwd)"
CONFIG=release
[[ "${1:-}" == "--debug" ]] && CONFIG=debug

VERSION="$(cat VERSION)"
BUILD_NUMBER="$(git -C "$REPO_DIR" rev-list --count HEAD 2>/dev/null || echo 1)"
APP="build/Ignitris.app"

echo "▸ Checking the numbers and the ledger"
swift build -c debug --product IgnitrisChecks >/dev/null
.build/debug/IgnitrisChecks "$REPO_DIR/demo/sample_data.json"

echo "▸ Building Ignitris $VERSION ($BUILD_NUMBER), $CONFIG"
swift build -c "$CONFIG" --product Ignitris
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Ignitris"

if [[ ! -f Resources/AppIcon.icns ]]; then
    echo "▸ Drawing the app icon"
    ICONSET="$(mktemp -d)/AppIcon.iconset"
    swift Tools/make_icon.swift "$ICONSET" >/dev/null
    iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns
fi

echo "▸ Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Ignitris"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp "$REPO_DIR/demo/sample_data.json" "$APP/Contents/Resources/sample_data.json"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" Resources/Info.plist > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist" >/dev/null
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "▸ Signing"
if [[ -n "${IGNITRIS_SIGN_ID:-}" ]]; then
    codesign --force --options runtime --timestamp --entitlements Resources/Ignitris.entitlements --sign "$IGNITRIS_SIGN_ID" "$APP"
else
    codesign --force --options runtime --entitlements Resources/Ignitris.entitlements --sign - "$APP"
fi
codesign --verify --strict --verbose=1 "$APP"

echo "✓ $MAC_DIR/$APP"
