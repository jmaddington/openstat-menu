#!/usr/bin/env bash
# Sign a release DMG for Sparkle and write appcast.xml next to it.
#
#   SPARKLE_ED_PRIVATE_KEY=… VERSION=1.2.0 BUILD=42 scripts/make-appcast.sh build/dist/OpenStat-1.2.0.dmg
#   SPARKLE_KEYCHAIN_ACCOUNT=sparkle-openstat …   # locally: use the key in the login keychain
#
# The app reads the feed from the latest GitHub Release (SUFeedURL in Info.plist), so each release
# carries an appcast with just its own item. Sparkle compares sparkle:version against
# CFBundleVersion (the release workflow's run number), so it must keep increasing.
# AIDEV-NOTE: OS-UPDATE; the DMG must already be notarized + stapled; stapling afterwards would
# break the EdDSA signature. Same layout as Alaria's make-appcast.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
DMG="${1:?usage: make-appcast.sh <dmg>}"
[ -f "$DMG" ] || { echo "error: no such file: $DMG" >&2; exit 1; }
VERSION="${VERSION:?set VERSION}"
BUILD="${BUILD:?set BUILD}"
[[ "$BUILD" =~ ^[0-9]+$ ]] || { echo "error: BUILD must be a whole number, got '$BUILD'" >&2; exit 1; }
REPO="${GITHUB_REPOSITORY:-jmaddington/openstat-menu}"
MIN_OS="$(plutil -extract LSMinimumSystemVersion raw Resources/Info.plist)"
BIN="$(scripts/ci/sparkle-tools.sh)"

if [ -n "${SPARKLE_ED_PRIVATE_KEY:-}" ]; then
    KEYFILE="$(mktemp)"; chmod 600 "$KEYFILE"
    trap 'rm -f "${KEYFILE:?}"' EXIT
    printf '%s\n' "$SPARKLE_ED_PRIVATE_KEY" > "$KEYFILE"
    SIG="$("$BIN/sign_update" --ed-key-file "$KEYFILE" "$DMG")"
elif [ -n "${SPARKLE_KEYCHAIN_ACCOUNT:-}" ]; then
    SIG="$("$BIN/sign_update" --account "$SPARKLE_KEYCHAIN_ACCOUNT" "$DMG")"
else
    echo "::error title=Sparkle key missing::Set SPARKLE_ED_PRIVATE_KEY (CI secret) or SPARKLE_KEYCHAIN_ACCOUNT (local)."
    exit 1
fi
# sign_update prints: sparkle:edSignature="…" length="…"
[[ "$SIG" == *'sparkle:edSignature="'*'length="'* ]] || { echo "::error title=sign_update failed::$SIG"; exit 1; }

NAME="$(basename "$DMG")"
URL="https://github.com/$REPO/releases/download/v$VERSION/$NAME"
NOTES="https://github.com/$REPO/releases/tag/v$VERSION"
DATE="$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")"
OUT="$(dirname "$DMG")/appcast.xml"
cat > "$OUT" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>OpenStat</title>
    <link>https://github.com/$REPO</link>
    <item>
      <title>OpenStat $VERSION</title>
      <pubDate>$DATE</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$MIN_OS</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>$NOTES</sparkle:fullReleaseNotesLink>
      <description><![CDATA[<p>OpenStat $VERSION is available. <a href="$NOTES">Release notes</a></p>]]></description>
      <enclosure url="$URL" type="application/octet-stream" $SIG />
    </item>
  </channel>
</rss>
XML
xmllint --noout "$OUT"
echo "Wrote $OUT (build $BUILD -> $URL)"
