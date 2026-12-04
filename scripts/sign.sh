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

if [ "$SIGN_ID" = "-" ]; then
    codesign --force --sign - "$APP"
    echo "Ad-hoc signed (local testing only, not distributable)."
else
    codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$APP"
    echo "Signed with: $SIGN_ID"
fi
codesign --verify --strict --verbose=2 "$APP"
