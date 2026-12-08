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
# The app is put together, signed and zipped in a temporary folder, then copied into build/. A synced folder
# (iCloud Drive's Documents, say) can tag a bundle with Finder information, which code signing refuses.
STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT
STAGE="$STAGE_DIR/Ignitris.app"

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
mkdir -p "$STAGE/Contents/MacOS" "$STAGE/Contents/Resources"
cp "$BIN" "$STAGE/Contents/MacOS/Ignitris"
cp Resources/AppIcon.icns "$STAGE/Contents/Resources/AppIcon.icns"
# Geist and Geist Mono, with their licence. Typeface.swift registers them from here for this process only.
mkdir -p "$STAGE/Contents/Resources/Fonts"
for f in Geist.ttf GeistMono.ttf OFL.txt; do
    [[ -f "Resources/Fonts/$f" ]] || { echo "✗ Missing Resources/Fonts/$f"; exit 1; }
    cp "Resources/Fonts/$f" "$STAGE/Contents/Resources/Fonts/$f"
done
# The approved artwork of the mark, shown wherever the mark is still.
mkdir -p "$STAGE/Contents/Resources/Brand"
cp Resources/Brand/ignitris-mark.png "$STAGE/Contents/Resources/Brand/ignitris-mark.png"
# The character's approved animations, packed by Tools/orb/bake.py.
cp Resources/Brand/orb.bin "$STAGE/Contents/Resources/Brand/orb.bin"
cp "$REPO_DIR/demo/sample_data.json" "$STAGE/Contents/Resources/sample_data.json"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" Resources/Info.plist > "$STAGE/Contents/Info.plist"
plutil -lint "$STAGE/Contents/Info.plist" >/dev/null
printf 'APPL????' > "$STAGE/Contents/PkgInfo"

echo "▸ Signing"
if [[ -n "${IGNITRIS_SIGN_ID:-}" ]]; then
    codesign --force --options runtime --timestamp --entitlements Resources/Ignitris.entitlements --sign "$IGNITRIS_SIGN_ID" "$STAGE"
else
    codesign --force --options runtime --entitlements Resources/Ignitris.entitlements --sign - "$STAGE"
fi
codesign --verify --strict --verbose=1 "$STAGE"

echo "▸ Zipping"
ZIP="build/Ignitris-$VERSION.zip"
ditto -c -k --norsrc --noextattr --keepParent "$STAGE" "$STAGE_DIR/Ignitris.zip"
LISTING="$(unzip -l "$STAGE_DIR/Ignitris.zip")"
for f in Fonts/Geist.ttf Fonts/GeistMono.ttf Fonts/OFL.txt Brand/ignitris-mark.png Brand/orb.bin; do
    [[ "$LISTING" == *"Ignitris.app/Contents/Resources/$f"* ]] || { echo "✗ $f is not in $ZIP"; exit 1; }
done

echo "▸ Copying into build/"
mkdir -p build
rm -rf "$APP" "$ZIP"
ditto "$STAGE" "$APP"
cp "$STAGE_DIR/Ignitris.zip" "$ZIP"

echo "✓ $MAC_DIR/$APP"
echo "✓ $MAC_DIR/$ZIP"
