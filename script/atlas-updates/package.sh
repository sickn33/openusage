#!/bin/bash
set -euo pipefail

metadata="$1"
source="$2"
output="$3"
tag="$(jq -er .upstream "$metadata/release.json")"
build="$(jq -er .build "$metadata/release.json")"
script_dir="$(cd "$(dirname "$0")" && pwd)"

(cd "$source" && CONFIG=debug ./script/build_and_run.sh build)
app="$source/dist/OpenUsage.app"
resources="$app/Contents/Resources"
for executable in "$app/Contents/MacOS/OpenUsage" "$app/Contents/Helpers/openusage"; do
  [[ "$(lipo -archs "$executable")" == arm64 ]] || { echo "Expected an arm64 executable: $executable" >&2; exit 1; }
done
test -n "$(find "$resources" -name atlascloud.svg -print -quit)"
test -d "$resources/KeyboardShortcuts_KeyboardShortcuts.bundle"
test -d "$resources/zh-Hans.lproj"

python3 "$script_dir/configure-app.py" "$app" \
  "https://raw.githubusercontent.com/$GITHUB_REPOSITORY/atlas-updates/appcast.xml" "${tag#v}" "$build"
codesign --force --sign - --entitlements "$source/script/OpenUsage.local.entitlements.plist" "$app"
codesign --verify --deep --strict "$app"
[[ "$("$app/Contents/Helpers/openusage" --version)" == "openusage ${tag#v}" ]]
ditto -c -k --sequesterRsrc --keepParent "$app" "$output/OpenUsage-Atlas-Cloud-macOS.zip"
