#!/bin/zsh
# One-time: copy the Sparkle update-signing key from the login keychain (account sparkle-openstat)
# into this repo's `release` environment as SPARKLE_ED_PRIVATE_KEY. Run in a real Terminal.
# AIDEV-NOTE: OS-UPDATE; the keychain copy is the only backup. If it is lost, installed copies can
# never verify another update. Never commit or print the key.
set -euo pipefail
cd "$(dirname "$0")/../.."
REPO=${1:-jmaddington/openstat-menu}
BIN=$(scripts/ci/sparkle-tools.sh)
KEY=$(mktemp); chmod 600 "$KEY"
trap 'rm -f "${KEY:?}"' EXIT
rm -f "$KEY"   # generate_keys refuses to overwrite
"$BIN/generate_keys" --account sparkle-openstat -x "$KEY" >/dev/null
[[ -s "$KEY" ]] || { echo "could not export the key from the keychain" >&2; exit 1; }
gh secret set SPARKLE_ED_PRIVATE_KEY -R "$REPO" --env release < "$KEY"
gh secret list -R "$REPO" --env release
