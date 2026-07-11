#!/usr/bin/env bash
# Sign (Developer ID), notarize, and staple OpenStat.app, then produce a distributable DMG.
#
# AIDEV-NOTE: OS-NOTARIZE; requires an Apple Developer ID + notarytool credentials — this is the one
# release step that can't be done without the maintainer's Apple account. Everything up to here
# (build, bundle, ad-hoc sign) is automated and credential-free.
#
# One-time credential setup (stores an app-specific password in the keychain):
#   xcrun notarytool store-credentials openstat-notary \
#       --apple-id you@example.com --team-id TEAMID --password <app-specific-password>
#
# Then:
#   DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)" scripts/notarize.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="OpenStat"
APP="$ROOT/build/$APP_NAME.app"
KEYCHAIN_PROFILE="${KEYCHAIN_PROFILE:-openstat-notary}"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

: "${DEVELOPER_ID:?set DEVELOPER_ID to your 'Developer ID Application: Name (TEAMID)' identity}"

# 1. Build + sign with the real identity (hardened runtime).
"$ROOT/scripts/bundle.sh" "$DEVELOPER_ID"

# 2. Zip for submission (notarytool wants a zip/dmg/pkg, not a bare .app).
ZIP="$ROOT/build/$APP_NAME.zip"
ditto -c -k --keepParent "$APP" "$ZIP"

# 3. Submit and wait for the notarization verdict.
xcrun notarytool submit "$ZIP" --keychain-profile "$KEYCHAIN_PROFILE" --wait

# 4. Staple the ticket onto the .app so it validates offline.
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"

# 5. Package a distributable DMG with an /Applications symlink.
DMG="$ROOT/build/$APP_NAME.dmg"
STAGE="$(mktemp -d)"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
rm -rf "$STAGE"

echo "Notarized + stapled. Distributable: $DMG"
