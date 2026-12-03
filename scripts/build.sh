#!/bin/zsh
# Builds the Mac app (Debug by default) signed with your own "Apple Development" certificate,
# so macOS keeps the permissions you grant (Calendars, Reminders, Accessibility…) across builds.
#   scripts/build.sh            → build/Build/Products/Debug/
#   scripts/build.sh Release    → needs a "Developer ID Application" certificate
set -e
CONFIG=${1:-Debug}
ROOT=${0:A:h:h}
IDENTITY=$([[ $CONFIG == Release ]] && echo "Developer ID Application" || echo "Apple Development")
TEAM=$(security find-certificate -c "$IDENTITY" -p 2>/dev/null \
  | openssl x509 -noout -subject -nameopt multiline | awk -F'= ' '/organizationalUnitName/{print $2}')
[[ -z $TEAM ]] && { echo "No \"$IDENTITY\" certificate in your keychain." >&2; exit 1; }
cd "$ROOT/Bobi"
xcodegen >/dev/null
xcodebuild -scheme Bobi -configuration "$CONFIG" -derivedDataPath "$ROOT/build" \
  DEVELOPMENT_TEAM="$TEAM" build 2>&1 | grep -E "error:|warning: .*(Calendar|Message|Weather|Today)|BUILD (SUCCEEDED|FAILED)" | sort -u
