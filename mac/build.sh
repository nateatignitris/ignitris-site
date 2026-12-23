#!/bin/bash
# Builds Ignitris.app into mac/build/.
#
#   ./build.sh               release build, checks run first, signed for this Mac
#   ./build.sh --debug       debug build
#   ./build.sh --universal   runs on Intel Macs as well as Apple silicon (always, with a Developer ID)
#   ./build.sh --out <dir>   puts the app and its zip in <dir> instead of build/, leaving build/Ignitris.app as it is
#
# For other Macs (see README, Shipping updates), set any of these:
#   IGNITRIS_SIGN_ID          a "Developer ID Application: …" identity. Without it the app is signed ad hoc and
#                             runs on this Mac only.
#   IGNITRIS_NOTARY_PROFILE   a notarytool keychain profile. With a Developer ID, the build is sent to Apple,
#                             and Apple's ticket is stapled to the app, so other Macs open it without a warning.
#   IGNITRIS_UPDATES_URL      the https folder the update feed (appcast.xml) and its zips are served from, and
#   IGNITRIS_UPDATE_KEY       the public key updates are signed with. With both, the app looks for updates.
set -euo pipefail

cd "$(dirname "$0")"
MAC_DIR="$(pwd)"
REPO_DIR="$(cd .. && pwd)"
CONFIG=release
UNIVERSAL=0
OUT=build
while [[ $# -gt 0 ]]; do
    case "$1" in
        --debug) CONFIG=debug ;;
        --universal) UNIVERSAL=1 ;;
        --out) [[ -n "${2:-}" ]] || { echo "✗ --out needs a folder"; exit 1; }; OUT="${2%/}"; shift ;;
        *) echo "✗ Unknown option $1"; exit 1 ;;
    esac
    shift
done
# A build for other Macs runs on both kinds: a gym's front desk may well have an Intel iMac.
[[ -n "${IGNITRIS_SIGN_ID:-}" ]] && UNIVERSAL=1

# Apple's command line tools 27.3 leave out the SwiftUI macros their own SDK needs (Xcode has them), so without
# Xcode the app is built with the 26.5 SDK, as every build so far has been.
if [[ -z "${SDKROOT:-}" && "$(xcode-select -p)" == */CommandLineTools ]]; then
    TOOLS="$(xcode-select -p)"
    if [[ ! -e "$TOOLS/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib" && -d "$TOOLS/SDKs/MacOSX26.5.sdk" ]]; then
        export SDKROOT="$TOOLS/SDKs/MacOSX26.5.sdk"
    fi
fi

VERSION="$(cat VERSION)"
BUILD_NUMBER="$(git -C "$REPO_DIR" rev-list --count HEAD 2>/dev/null || echo 1)"
APP="$OUT/Ignitris.app"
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
if [[ "$UNIVERSAL" == 1 ]]; then
    # Built a second time for Intel and joined into one program (a single two-chip build needs the whole of Xcode).
    echo "▸ Building for Intel Macs too"
    INTEL_TRIPLE="x86_64-apple-macosx$(cat Resources/Info.plist | plutil -extract LSMinimumSystemVersion raw -)"
    swift build -c "$CONFIG" --product Ignitris --triple "$INTEL_TRIPLE"
    lipo -create "$BIN" "$(swift build -c "$CONFIG" --triple "$INTEL_TRIPLE" --show-bin-path)/Ignitris" -output "$STAGE_DIR/Ignitris"
    BIN="$STAGE_DIR/Ignitris"
fi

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
# The update feed, or none: without a feed and its key the app never looks for updates.
UPDATES_URL="${IGNITRIS_UPDATES_URL:-}"
UPDATE_KEY="${IGNITRIS_UPDATE_KEY:-}"
if [[ -n "$UPDATES_URL" && -n "$UPDATE_KEY" ]]; then
    [[ "$UPDATES_URL" == https://* ]] || { echo "✗ IGNITRIS_UPDATES_URL must start with https://"; exit 1; }
    /usr/libexec/PlistBuddy -c "Set :SUFeedURL ${UPDATES_URL%/}/appcast.xml" -c "Set :SUPublicEDKey $UPDATE_KEY" "$STAGE/Contents/Info.plist"
    echo "  Looks for updates at ${UPDATES_URL%/}/appcast.xml"
else
    /usr/libexec/PlistBuddy -c "Delete :SUFeedURL" -c "Delete :SUPublicEDKey" "$STAGE/Contents/Info.plist"
fi
plutil -lint "$STAGE/Contents/Info.plist" >/dev/null
# Sparkle, which finds, checks and installs updates.
SPARKLE=".build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
[[ -d "$SPARKLE" ]] || { echo "✗ Sparkle.framework is missing: run swift package resolve"; exit 1; }
mkdir -p "$STAGE/Contents/Frameworks"
ditto "$SPARKLE" "$STAGE/Contents/Frameworks/Sparkle.framework"
printf 'APPL????' > "$STAGE/Contents/PkgInfo"

echo "▸ Signing"
# Inside out: Sparkle's helpers, then Sparkle, then the app, each with the same identity. A Developer ID build has
# Apple's hardened runtime, which notarizing requires. A build for this Mac alone is signed ad hoc and goes without:
# the hardened runtime only loads frameworks signed by the app's own team, and ad hoc signatures have no team.
if [[ -n "${IGNITRIS_SIGN_ID:-}" ]]; then SIGN=(--sign "$IGNITRIS_SIGN_ID" --timestamp --options runtime); else SIGN=(--sign -); fi
FW="$STAGE/Contents/Frameworks/Sparkle.framework/Versions/B"
codesign --force "${SIGN[@]}" "$FW/XPCServices/Installer.xpc"
codesign --force "${SIGN[@]}" --preserve-metadata=entitlements "$FW/XPCServices/Downloader.xpc"
codesign --force "${SIGN[@]}" "$FW/Autoupdate"
codesign --force "${SIGN[@]}" "$FW/Updater.app"
codesign --force "${SIGN[@]}" "$STAGE/Contents/Frameworks/Sparkle.framework"
codesign --force "${SIGN[@]}" --entitlements Resources/Ignitris.entitlements "$STAGE"
codesign --verify --deep --strict --verbose=1 "$STAGE"

ZIP="$OUT/Ignitris-$VERSION.zip"
if [[ -n "${IGNITRIS_NOTARY_PROFILE:-}" ]]; then
    [[ -n "${IGNITRIS_SIGN_ID:-}" ]] || { echo "✗ Notarizing needs IGNITRIS_SIGN_ID, a Developer ID"; exit 1; }
    echo "▸ Notarizing with Apple (a few minutes)"
    ditto -c -k --norsrc --noextattr --keepParent "$STAGE" "$STAGE_DIR/ForApple.zip"
    xcrun notarytool submit "$STAGE_DIR/ForApple.zip" --keychain-profile "$IGNITRIS_NOTARY_PROFILE" --wait
    xcrun stapler staple "$STAGE"
    spctl --assess --type execute --verbose=2 "$STAGE"
fi

echo "▸ Zipping"
ditto -c -k --norsrc --noextattr --keepParent "$STAGE" "$STAGE_DIR/Ignitris.zip"
LISTING="$(unzip -l "$STAGE_DIR/Ignitris.zip")"
for f in Resources/Fonts/Geist.ttf Resources/Fonts/GeistMono.ttf Resources/Fonts/OFL.txt Resources/Brand/ignitris-mark.png Resources/Brand/orb.bin \
         Frameworks/Sparkle.framework/Versions/B/Sparkle; do
    [[ "$LISTING" == *"Ignitris.app/Contents/$f"* ]] || { echo "✗ $f is not in $ZIP"; exit 1; }
done

echo "▸ Copying into $OUT/"
mkdir -p "$OUT"
rm -rf "$APP" "$ZIP"
ditto "$STAGE" "$APP"
cp "$STAGE_DIR/Ignitris.zip" "$ZIP"

echo "✓ $MAC_DIR/$APP"
echo "✓ $MAC_DIR/$ZIP"
