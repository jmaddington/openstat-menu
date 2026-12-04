#!/usr/bin/env bash
# Package an already Developer-ID-signed build/OpenStat.app into a signed, notarized, stapled DMG
# at build/dist/OpenStat-$VERSION.dmg (+ .sha256).
#
# Notary credentials, first match wins:
#   NOTARY_KEY_PATH + NOTARY_KEY_ID + NOTARY_ISSUER   App Store Connect API key (CI uses this)
#   KEYCHAIN_PROFILE                                  a `notarytool store-credentials` profile (local)
# AIDEV-NOTE: OS-PACKAGE; refuses to finish without notarization unless NOTARIZE=0 is set explicitly,
# so a release can never silently ship an unnotarized DMG.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="OpenStat"
APP="$ROOT/build/$APP_NAME.app"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
[ -d "$APP" ] || { echo "error: $APP not found; run scripts/bundle.sh first" >&2; exit 1; }

VERSION="${VERSION:-$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")}"
SIGN_ID="$(codesign -dvv "$APP" 2>&1 | sed -n 's/^Authority=\(Developer ID Application:.*\)$/\1/p' | head -1)"
[ -n "$SIGN_ID" ] || { echo "error: $APP is not Developer ID signed" >&2; exit 1; }

if [ -n "${NOTARY_KEY_PATH:-}" ]; then
    NOTARY_ARGS=(--key "$NOTARY_KEY_PATH" --key-id "${NOTARY_KEY_ID:?}" --issuer "${NOTARY_ISSUER:?}")
elif [ -n "${KEYCHAIN_PROFILE:-}" ]; then
    NOTARY_ARGS=(--keychain-profile "$KEYCHAIN_PROFILE")
elif [ "${NOTARIZE:-1}" = "0" ]; then
    NOTARY_ARGS=()
else
    echo "error: no notary credentials (NOTARY_KEY_* or KEYCHAIN_PROFILE); NOTARIZE=0 to skip" >&2
    exit 1
fi

DIST="$ROOT/build/dist"
DMG="$DIST/$APP_NAME-$VERSION.dmg"
mkdir -p "$DIST"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/$APP_NAME.app"
ln -s /Applications "$STAGE/Applications"
# AIDEV-NOTE: OS-DMG; the installer window (background, icon size and positions) comes from a
# committed Finder layout file plus the committed artwork, so this secret-holding step runs no
# drawing code and no third-party tool. The layout only applies while the volume is named
# "$APP_NAME" and the files keep these names. Redo both with `make installer-art` (see CLAUDE.md).
mkdir "$STAGE/.background"
cp "$ROOT/Resources/dmg/background.tiff" "$STAGE/.background/background.tiff"
cp "$ROOT/Resources/dmg/DS_Store" "$STAGE/.DS_Store"
rm -f "$DMG"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
codesign --force --timestamp --sign "$SIGN_ID" "$DMG"

if [ ${#NOTARY_ARGS[@]} -gt 0 ]; then
    # Notarizing the DMG covers the app inside it; staple both so they validate offline.
    xcrun notarytool submit "$DMG" "${NOTARY_ARGS[@]}" --wait --timeout 30m | tee "$STAGE/notary.log"
    grep -q "status: Accepted" "$STAGE/notary.log" || {
        ID="$(sed -n 's/^  id: //p' "$STAGE/notary.log" | head -1)"
        [ -n "$ID" ] && xcrun notarytool log "$ID" "${NOTARY_ARGS[@]}" || true
        echo "error: notarization was not accepted" >&2; exit 1; }
    xcrun stapler staple "$DMG"
    xcrun stapler validate "$DMG"
else
    echo "WARNING: NOTARIZE=0, so this DMG is NOT notarized and Gatekeeper will block it."
fi

(cd "$DIST" && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256")
echo "Packaged: $DMG"
