#!/usr/bin/env bash
# Local release build: Developer ID sign + notarize + staple a DMG on this Mac. CI does the same
# thing in .github/workflows/release.yml (push a vX.Y.Z tag); prefer that for real releases.
#
# Uses the `notary` keychain profile (already set up on the dev box). To create it:
#   xcrun notarytool store-credentials notary \
#       --apple-id you@example.com --team-id TEAMID --password <app-specific-password>
# Then:
#   DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)" scripts/notarize.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
: "${DEVELOPER_ID:?set DEVELOPER_ID to your 'Developer ID Application: Name (TEAMID)' identity}"
export KEYCHAIN_PROFILE="${KEYCHAIN_PROFILE:-notary}"
"$ROOT/scripts/bundle.sh" "$DEVELOPER_ID"
"$ROOT/scripts/package.sh"
