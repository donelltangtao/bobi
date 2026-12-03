#!/usr/bin/env bash
# Builds Bobi (Debug, signed with your own "Apple Development" certificate, see build.sh) and
# makes it the only Bobi: installed in /Applications, the copy in build/ left alone.
#
# Why: macOS gives its permissions (Calendars, Reminders, Accessibility, microphone…) to one
# app signed one way, at one place. One signed app in /Applications keeps them from one
# build to the next.
#
#   ./scripts/dev-install.sh
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"${REPO_ROOT}/scripts/build.sh" Debug
BUILT="${REPO_ROOT}/build/Build/Products/Debug/Bobi.app"
[ -d "${BUILT}" ] || { echo "Build failed: ${BUILT} is missing." >&2; exit 1; }
osascript -e 'tell application id "app.bobi.mac" to quit' >/dev/null 2>&1 || true
sleep 1
rm -rf /Applications/Bobi.app
ditto "${BUILT}" /Applications/Bobi.app
open /Applications/Bobi.app
echo "Bobi installed in /Applications and started."
