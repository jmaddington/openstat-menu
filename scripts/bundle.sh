#!/usr/bin/env bash
# Assemble OpenStat.app from the release SPM build.
#
# AIDEV-NOTE: OS-BUNDLE; SPM produces a bare Mach-O binary — this wraps it in a proper .app bundle
# (Contents/MacOS + Info.plist). Ad-hoc signs by default so the pipeline is verifiable without a
# Developer ID; pass a Developer ID Application identity as $1 to sign for distribution (hardened
# runtime + timestamp, required before notarization — see scripts/notarize.sh).
#
# Usage:
#   scripts/bundle.sh                                  # ad-hoc signed (local testing)
#   scripts/bundle.sh "Developer ID Application: Name (TEAMID)"   # distribution signing
#   VERSION=1.2.3 BUILD=42 scripts/bundle.sh                       # stamp version (CI does this)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="OpenStat"
CONFIG="release"
SIGN_ID="${1:--}"   # "-" = ad-hoc

cd "$ROOT"
# SwiftUI macros (@State) need Xcode's toolchain, not the CLT one (see Makefile AIDEV-NOTE).
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
swift build -c "$CONFIG" --product "$APP_NAME"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
BIN="$BIN_DIR/$APP_NAME"
[ -x "$BIN" ] || { echo "error: $BIN not found/executable" >&2; exit 1; }

APP="$ROOT/build/$APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"   # regenerate with `make icon`
if [ -n "${VERSION:-}" ]; then
    plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
    plutil -replace CFBundleVersion -string "${BUILD:-$VERSION}" "$APP/Contents/Info.plist"
fi
plutil -lint "$APP/Contents/Info.plist" >/dev/null

"$ROOT/scripts/sign.sh" "$APP" "$SIGN_ID"
echo "Built $APP"
