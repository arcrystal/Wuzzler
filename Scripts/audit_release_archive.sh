#!/bin/bash
set -euo pipefail

usage() {
  cat >&2 <<'EOF'
Usage: Scripts/audit_release_archive.sh ARCHIVE \
  --expected-build BUILD_NUMBER \
  --expected-xcode-build XCODE_BUILD \
  --expected-sdk SDK_NAME \
  [--require-signed --expected-team TEAM_ID [--ipa EXPORTED_IPA]]

Example SDK names: iphoneos26.5, iphoneos27.3
EOF
  exit 64
}

archive_path=${1:-}
[[ -n "$archive_path" ]] || usage
shift

expected_build=""
expected_xcode_build=""
expected_sdk=""
require_signed=false
expected_team=""
ipa=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --expected-build)
      [[ $# -ge 2 ]] || usage
      expected_build=$2
      shift 2
      ;;
    --expected-xcode-build)
      [[ $# -ge 2 ]] || usage
      expected_xcode_build=$2
      shift 2
      ;;
    --expected-sdk)
      [[ $# -ge 2 ]] || usage
      expected_sdk=$2
      shift 2
      ;;
    --expected-team)
      [[ $# -ge 2 ]] || usage
      expected_team=$2
      shift 2
      ;;
    --ipa)
      [[ $# -ge 2 ]] || usage
      ipa=$2
      shift 2
      ;;
    --require-signed)
      require_signed=true
      shift
      ;;
    *) usage ;;
  esac
done

[[ "$expected_build" =~ ^[1-9][0-9]*$ ]] || usage
[[ -n "$expected_xcode_build" && -n "$expected_sdk" ]] || usage

if [[ "$require_signed" == true ]]; then
  [[ "$expected_team" =~ ^[A-Z0-9]{10}$ ]] || usage
else
  [[ -z "$ipa" && -z "$expected_team" ]] || usage
fi

project_root=$(cd "$(dirname "$0")/.." && pwd)
app_path="$archive_path/Products/Applications/Wuzzler.app"
test -d "$app_path"
audit_dir=$(mktemp -d)
cleanup() {
  rm -rf "$audit_dir"
}
trap cleanup EXIT
if [[ -n "$ipa" ]]; then
  # Xcode can apply the distribution signature only at export. Audit the
  # payload the tester will receive against the archive's matching dSYM.
  test -f "$ipa"
  ditto -x -k "$ipa" "$audit_dir/ipa"
  app_path="$audit_dir/ipa/Payload/Wuzzler.app"
fi
binary_path="$app_path/Wuzzler"
info_path="$app_path/Info.plist"
privacy_path="$app_path/PrivacyInfo.xcprivacy"
dsym_path="$archive_path/dSYMs/Wuzzler.app.dSYM"
dsym_binary="$dsym_path/Contents/Resources/DWARF/Wuzzler"

test -d "$app_path"
test -f "$binary_path"
test -f "$info_path"
test -f "$privacy_path"
test -d "$dsym_path"
test -f "$dsym_binary"

plist_value() {
  /usr/libexec/PlistBuddy -c "Print :$1" "$info_path"
}

test "$(plist_value CFBundleIdentifier)" = "CotterCrystal.Wuzzler"
test "$(plist_value CFBundleDisplayName)" = "Wuzzler Daily"
test "$(plist_value CFBundleShortVersionString)" = "1.0"
test "$(plist_value CFBundleVersion)" = "$expected_build"
test "$(plist_value MinimumOSVersion)" = "17.0"
test "$(plist_value ITSAppUsesNonExemptEncryption)" = "false"
test "$(plist_value DTXcodeBuild)" = "$expected_xcode_build"
test "$(plist_value DTSDKName)" = "$expected_sdk"

architectures=$(lipo -archs "$binary_path")
test "$architectures" = "arm64"

binary_uuids="$audit_dir/binary-uuids"
dsym_uuids="$audit_dir/dsym-uuids"
entitlements_path="$audit_dir/entitlements.plist"
profile_path="$audit_dir/profile.plist"

dwarfdump --uuid "$binary_path" | sed -E 's#^UUID: ([^ ]+) \(([^)]+)\).*$#\1 \2#' | sort > "$binary_uuids"
dwarfdump --uuid "$dsym_binary" | sed -E 's#^UUID: ([^ ]+) \(([^)]+)\).*$#\1 \2#' | sort > "$dsym_uuids"
test -s "$binary_uuids"
cmp -s "$binary_uuids" "$dsym_uuids"

plutil -lint "$privacy_path" >/dev/null
plutil -extract NSPrivacyTracking raw "$privacy_path" | grep -qx false
plutil -extract NSPrivacyAccessedAPITypes.0.NSPrivacyAccessedAPIType raw "$privacy_path" | grep -qx NSPrivacyAccessedAPICategoryUserDefaults
plutil -extract NSPrivacyAccessedAPITypes.0.NSPrivacyAccessedAPITypeReasons.0 raw "$privacy_path" | grep -qx CA92.1

python3 - "$project_root" "$app_path" <<'PYTHON'
import json
import plistlib
import sys
from pathlib import Path

root, app = map(Path, sys.argv[1:])
privacy = plistlib.loads((app / "PrivacyInfo.xcprivacy").read_bytes())
if privacy != plistlib.loads((root / "Wuzzler/PrivacyInfo.xcprivacy").read_bytes()):
    raise SystemExit("Archived privacy manifest differs from source")
info = plistlib.loads((app / "Info.plist").read_bytes())
if "UILaunchScreen" not in info and not info.get("UILaunchStoryboardName"):
    raise SystemExit("Missing launch screen")
if set(info.get("UIDeviceFamily", [])) != {1, 2}:
    raise SystemExit("Expected both iPhone and iPad support")
default_orientations = info.get("UISupportedInterfaceOrientations", [])
phone = info.get("UISupportedInterfaceOrientations~iphone", default_orientations)
if set(phone) != {"UIInterfaceOrientationPortrait"}:
    raise SystemExit("iPhone must stay in portrait")
orientations = info.get("UISupportedInterfaceOrientations~ipad", default_orientations)
expected = {"UIInterfaceOrientation" + direction for direction in
            ("Portrait", "PortraitUpsideDown", "LandscapeLeft", "LandscapeRight")}
if info.get("UIRequiresFullScreen~ipad", info.get("UIRequiresFullScreen")) or set(orientations) != expected:
    raise SystemExit("iPad must support resizing and all four orientations")
if info.get("UIApplicationSceneManifest", {}).get("UIApplicationSupportsMultipleScenes"):
    raise SystemExit("Concurrent game windows can overwrite a shared daily save")

sources = list((root / "Wuzzler/Games").glob("*/Puzzles/*.json"))
if len(sources) != 3:
    raise SystemExit("Expected all three game resources")
for source in sources:
    if json.loads(source.read_bytes()) != json.loads((app / source.name).read_bytes()):
        raise SystemExit(f"Archived schedule differs from {source.name}")
if b"-WuzzlerUITest" in (app / "Wuzzler").read_bytes():
    raise SystemExit("UI test arguments present in production executable")
PYTHON

for icon in "$project_root"/Wuzzler/Assets.xcassets/AppIcon.appiconset/*.png; do
  test "$(sips -g hasAlpha "$icon" 2>/dev/null | awk '/hasAlpha/{print $2}')" = "no"
done

grep -q '<key>com.apple.developer.game-center</key>' "$project_root/Wuzzler/Wuzzler.entitlements"

if [[ "$require_signed" == true ]]; then
  embedded_profile="$app_path/embedded.mobileprovision"
  if [[ ! -f "$embedded_profile" ]]; then
    echo "ERROR: no provisioning profile in $app_path" >&2
    exit 1
  fi
  codesign --verify --deep --strict "$app_path"
  codesign -dvvv "$app_path" 2>&1 | grep -E '^Authority=(Apple Distribution|iPhone Distribution):' >/dev/null
  codesign -d --entitlements - --xml "$app_path" > "$entitlements_path" 2>/dev/null
  security cms -D -i "$embedded_profile" > "$profile_path"
  python3 - "$profile_path" "$entitlements_path" "$expected_team" <<'PYTHON'
import datetime
import plistlib
import sys
from pathlib import Path

profile = plistlib.loads(Path(sys.argv[1]).read_bytes())
signed = plistlib.loads(Path(sys.argv[2]).read_bytes())
team = sys.argv[3]
if profile["TeamIdentifier"] != [team] or signed.get("com.apple.developer.team-identifier") != team:
    raise SystemExit("Signing team mismatch")
if "ProvisionedDevices" in profile or profile.get("ProvisionsAllDevices"):
    raise SystemExit("Development, ad hoc and enterprise profiles cannot be used for TestFlight")
app_id = profile["ApplicationIdentifierPrefix"][0] + ".CotterCrystal.Wuzzler"
for source, entitlements in (("profile", profile["Entitlements"]), ("signature", signed)):
    if entitlements.get("application-identifier") != app_id:
        raise SystemExit(f"Application identifier mismatch in {source}")
    if entitlements.get("com.apple.developer.game-center") is not True:
        raise SystemExit(f"Game Center entitlement missing in {source}")
    if entitlements.get("get-task-allow", False) is not False:
        raise SystemExit(f"Debugger entitlement enabled in {source}")
if profile["Entitlements"].get("beta-reports-active") is not True:
    raise SystemExit("Missing TestFlight distribution entitlement")
expiration = profile["ExpirationDate"]
if expiration.tzinfo is None:
    expiration = expiration.replace(tzinfo=datetime.timezone.utc)
if expiration <= datetime.datetime.now(datetime.timezone.utc):
    raise SystemExit("Provisioning profile is expired")
PYTHON
fi

echo "Release archive audit passed for $archive_path"
echo "Build: $expected_build; Xcode build: $expected_xcode_build; SDK: $expected_sdk; architecture: arm64"
if [[ "$require_signed" == true ]]; then
  echo "App Store signature/profile, get-task-allow=false, team, application identifier, Game Center entitlement, and profile expiry passed."
else
  echo "Signature checks skipped for this unsigned CI archive."
fi
