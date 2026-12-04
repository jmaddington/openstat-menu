#!/usr/bin/env bash
# Code-sign OpenStat.app. Identity "-" = ad-hoc (local testing); anything else is a Developer ID
# identity, signed with hardened runtime + secure timestamp (both required for notarization).
#
# Usage: scripts/sign.sh <path/to/OpenStat.app> <identity|->
# AIDEV-NOTE: OS-SIGN; used by bundle.sh locally and by the release workflow's secret-holding `sign`
# job, which must not build or run project code, so keep this script free of swift invocations.
set -euo pipefail
APP="${1:?usage: sign.sh <app> <identity|->}"
SIGN_ID="${2:?usage: sign.sh <app> <identity|->}"

# AIDEV-NOTE: OS-UPDATE; sign Sparkle inside-out (XPCs, Autoupdate, Updater.app, framework) BEFORE
# the app, never --deep. Order and flags follow Sparkle's "Distributing outside Xcode" docs.
SP="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
if [ -d "$SP" ]; then
    TS=(); [ "$SIGN_ID" != "-" ] && TS=(--timestamp)
    codesign -f -s "$SIGN_ID" -o runtime ${TS[@]+"${TS[@]}"} "$SP/XPCServices/Installer.xpc"
    codesign -f -s "$SIGN_ID" -o runtime ${TS[@]+"${TS[@]}"} --preserve-metadata=entitlements "$SP/XPCServices/Downloader.xpc"
    codesign -f -s "$SIGN_ID" -o runtime ${TS[@]+"${TS[@]}"} "$SP/Autoupdate"
    codesign -f -s "$SIGN_ID" -o runtime ${TS[@]+"${TS[@]}"} "$SP/Updater.app"
    codesign -f -s "$SIGN_ID" -o runtime ${TS[@]+"${TS[@]}"} "$APP/Contents/Frameworks/Sparkle.framework"
fi

# AIDEV-NOTE: OS-HELPER; the helper gets its own identifier: the app only connects to code signed as
# com.openstat.app.helper by our team (HelperShared.requirement), and the helper checks the app likewise.
HELPER="$APP/Contents/MacOS/OpenStatHelper"
if [ -f "$HELPER" ]; then
    TS=(); [ "$SIGN_ID" != "-" ] && TS=(--timestamp)
    codesign -f -s "$SIGN_ID" -o runtime ${TS[@]+"${TS[@]}"} -i com.openstat.app.helper "$HELPER"
fi

if [ "$SIGN_ID" = "-" ]; then
    codesign --force --sign - "$APP"
    echo "Ad-hoc signed (local testing only, not distributable)."
else
    codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$APP"
    echo "Signed with: $SIGN_ID"
fi
codesign --verify --strict --verbose=2 "$APP"
