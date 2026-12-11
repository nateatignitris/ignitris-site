#!/bin/bash
# Puts a new version of Ignitris on its update feed: the one command for "push live" once the Apple account is set
# up (see README, Shipping updates).
#
#   1. Builds with the Developer ID, sends the build to Apple and staples Apple's ticket to it (build.sh).
#   2. Adds the zip to build/updates, beside the versions before it.
#   3. Writes build/updates/appcast.xml: every version there, each signed with the update key in this Mac's Keychain.
#
# Then upload what is in build/updates to IGNITRIS_UPDATES_URL. Every copy of Ignitris built with that feed finds the
# new version within a day, or straight away from Ignitris > Check for Updates.
#
# Settings come from the environment or from mac/release.env (kept out of git):
#   IGNITRIS_SIGN_ID="Developer ID Application: Your Name (TEAMID)"
#   IGNITRIS_NOTARY_PROFILE="ignitris"
#   IGNITRIS_UPDATES_URL="https://…/mac/updates"
#   IGNITRIS_UPDATE_KEY="the public key generate_keys printed"
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -f release.env ]] && source release.env
for v in IGNITRIS_SIGN_ID IGNITRIS_NOTARY_PROFILE IGNITRIS_UPDATES_URL IGNITRIS_UPDATE_KEY; do
    [[ -n "${!v:-}" ]] || { echo "✗ Set $v (README, Shipping updates)"; exit 1; }
done
export IGNITRIS_SIGN_ID IGNITRIS_NOTARY_PROFILE IGNITRIS_UPDATES_URL IGNITRIS_UPDATE_KEY

[[ -z "$(git status --porcelain -- Sources Resources Package.swift VERSION)" ]] || { echo "✗ Commit the app's changes first, so this version can be traced to a commit"; exit 1; }
./build.sh

VERSION="$(cat VERSION)"
BUILD="$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" build/Ignitris.app/Contents/Info.plist)"
OUT=build/updates
mkdir -p "$OUT"
# Named by version and build, so a feed can list every version and the oldest copies can update in small steps.
cp "build/Ignitris-$VERSION.zip" "$OUT/Ignitris-$VERSION-$BUILD.zip"
echo "▸ Writing the update feed"
.build/artifacts/sparkle/Sparkle/bin/generate_appcast --download-url-prefix "${IGNITRIS_UPDATES_URL%/}/" "$OUT"
echo "✓ Ignitris $VERSION ($BUILD) is ready in $OUT"
echo "  Upload everything in it to ${IGNITRIS_UPDATES_URL%/}/"
