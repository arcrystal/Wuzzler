#!/bin/bash
# Make a local, distribution-signed export. This script never uploads a build.
set -euo pipefail

usage() {
  echo "Usage: Scripts/export_testflight_build.sh TEAM_ID CONFIRMED_BUILD OUTPUT_DIR [--allow-provisioning-updates]" >&2
  exit 64
}

[[ $# -eq 3 || $# -eq 4 ]] || usage
team=$1
build=$2
output=$3
[[ "$team" =~ ^[A-Z0-9]{10}$ && "$build" =~ ^[1-9][0-9]*$ && -n "$output" ]] || usage
if [[ $# -eq 4 ]]; then
  [[ $4 == --allow-provisioning-updates ]] || usage
  set -- -allowProvisioningUpdates
else
  set --
fi

cd "$(dirname "$0")/.."
export PYTHONDONTWRITEBYTECODE=1
if [[ -e "$output" ]]; then
  echo "Choose a new export directory. Existing exports will not be overwritten." >&2
  exit 1
fi
if [[ -n $(git status --porcelain) ]]; then
  echo "Export from a clean checkout of the tested commit." >&2
  exit 1
fi

test "$(xcrun agvtool what-version -terse | sed '/^[[:space:]]*$/d' | sort -u)" = "$build" || {
  echo "The confirmed build number does not match all targets." >&2
  exit 1
}
xcode_build=$(xcodebuild -version | awk '/Build version/ { print $3 }')
sdk="iphoneos$(xcrun --sdk iphoneos --show-sdk-version)"
if [[ "$xcode_build" != 27C47 || "$sdk" != iphoneos27.3 ]]; then
  echo "Expected Xcode 27.3 (27C47) with the iOS 27.3 SDK. Found $xcode_build and $sdk." >&2
  exit 1
fi

Scripts/validate_puzzles.py --minimum-future-days 30
Scripts/check_content_endpoint.py --minimum-future-days 30 --match-source
python3 ReleaseAssets/GameCenter/validate.py

mkdir -p "$output"
output=$(cd "$output" && pwd)
git rev-parse HEAD > "$output/commit.txt"
archive="$output/Wuzzler.xcarchive"
options="$output/ExportOptions.plist"
python3 - "$options" "$team" <<'PYTHON'
import plistlib
import sys

with open(sys.argv[1], "wb") as file:
    plistlib.dump({
        "method": "app-store-connect",
        "destination": "export",
        "teamID": sys.argv[2],
        "signingStyle": "automatic",
        "manageAppVersionAndBuildNumber": False,
        "uploadSymbols": True,
    }, file)
PYTHON

xcodebuild archive -project Wuzzler.xcodeproj -scheme Wuzzler -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$archive" \
  -derivedDataPath "$output/DerivedData" "DEVELOPMENT_TEAM=$team" \
  "$@" 2>&1 | tee "$output/archive.log"

xcodebuild -exportArchive -archivePath "$archive" -exportPath "$output/export" \
  -exportOptionsPlist "$options" "$@" 2>&1 | tee "$output/export.log"

packages=("$output"/export/*.ipa)
[[ ${#packages[@]} -eq 1 && -f ${packages[0]} ]] || { echo "Expected one exported IPA." >&2; exit 1; }
Scripts/audit_release_archive.sh "$archive" --ipa "${packages[0]}" \
  --expected-build "$build" --expected-team "$team" --require-signed \
  --expected-xcode-build "$xcode_build" --expected-sdk "$sdk" | tee "$output/audit.log"

echo "Local export passed. No upload was made. Package at ${packages[0]}"
