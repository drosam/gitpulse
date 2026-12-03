#!/usr/bin/env bash
# Checks a universal GitPulse.app before it ships: both slices, a valid signature
# with the hardened runtime, and the expected version. Used by CI and the release job.
#
# Usage: Scripts/verify-app.sh <version> [path/to/GitPulse.app]
set -euo pipefail

version="${1:?usage: verify-app.sh <version> [app]}"
app="${2:-.build/app/GitPulse.app}"

fail() {
  echo "::error::$1" >&2
  exit 1
}

archs="$(lipo -archs "$app/Contents/MacOS/GitPulse")"
for required in arm64 x86_64; do
  grep -qw "$required" <<<"$archs" || fail "missing $required slice (have: $archs)"
done

codesign --verify --deep --strict --verbose "$app"
codesign -dv "$app" 2>&1 | grep -Eq '^CodeDirectory .*flags=[^ ]*runtime' || fail "app is not signed with the hardened runtime"

plist_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
[[ "$plist_version" == "$version" ]] || fail "Info.plist version $plist_version != $version"

echo "Verified $app ($archs, version $version)"
