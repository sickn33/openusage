#!/bin/bash
set -euo pipefail
[[ "$(uname -m)" == arm64 ]] || { echo "Expected an Apple Silicon signing runner." >&2; exit 1; }
sparkle_private_key="$ATLAS_SPARKLE_PRIVATE_KEY"
unset ATLAS_SPARKLE_PRIVATE_KEY

metadata="$1"
archive="$2"
source="$3"
script_dir="$(cd "$(dirname "$0")" && pwd)"
tag="$(jq -er .upstream "$metadata/release.json")"
build="$(jq -er .build "$metadata/release.json")"
base="$(jq -er .base "$metadata/release.json")"
candidate="$(jq -er .commit "$metadata/release.json")"
release_tag="atlas-$tag-$build"

# Use the version and checksum of the signing tool verified on the setup Mac.
tools_dir="$RUNNER_TEMP/sparkle-tools"
mkdir -p "$tools_dir"
gh release download 2.10.1 --repo sparkle-project/Sparkle \
  --pattern Sparkle-for-Swift-Package-Manager.zip --dir "$tools_dir"
printf '%s  %s\n' 4c2e48a3e50ebcc2c88a58a4c7264a1a99c3c31857ce754357afb9cdb323022a \
  "$tools_dir/Sparkle-for-Swift-Package-Manager.zip" | shasum -a 256 -c -
unzip -joq "$tools_dir/Sparkle-for-Swift-Package-Manager.zip" bin/sign_update -d "$tools_dir"

feed="$RUNNER_TEMP/feed"
git init --quiet --initial-branch=atlas-updates "$feed"
git -C "$feed" remote add origin "https://github.com/$GITHUB_REPOSITORY.git"
feed_ref="$(git -C "$feed" ls-remote origin refs/heads/atlas-updates)"
if [[ -n "$feed_ref" ]]; then
  git -C "$feed" fetch --quiet origin refs/heads/atlas-updates
  git -C "$feed" checkout --quiet -B atlas-updates FETCH_HEAD
fi

archive_signature="$(printf '%s\n' "$sparkle_private_key" |
  "$tools_dir/sign_update" --ed-key-file - -p "$archive")"
printf '%s\n' "$sparkle_private_key" |
  "$tools_dir/sign_update" --ed-key-file - --verify "$archive" "$archive_signature"
url="https://github.com/$GITHUB_REPOSITORY/releases/download/$release_tag/$(basename "$archive")"
ATLAS_ARCHIVE_SIGNATURE="$archive_signature" python3 "$script_dir/appcast.py" \
  "$feed/appcast.xml" "$archive" "$url" "$tag" "$build"
printf '%s\n' "$sparkle_private_key" |
  "$tools_dir/sign_update" --ed-key-file - "$feed/appcast.xml"
printf '%s\n' "$sparkle_private_key" |
  "$tools_dir/sign_update" --ed-key-file - --verify "$feed/appcast.xml"
unset sparkle_private_key

# A concurrent change to the fork must be included in a new validation run.
current="$(git -C "$source" ls-remote origin refs/heads/atlas-cloud-provider | cut -f1)"
[[ "$current" == "$base" || "$current" == "$candidate" ]]
git -C "$source" diff --exit-code "$base" "$candidate" -- .github/workflows
gh auth setup-git
if [[ "$current" != "$candidate" ]]; then
  git -C "$source" push origin "$candidate:refs/heads/atlas-cloud-provider"
fi
gh release create "$release_tag" "$archive" --repo "$GITHUB_REPOSITORY" --target "$candidate" \
  --title "OpenUsage ${tag#v} with Atlas Cloud ($build)" \
  --notes "Based on upstream OpenUsage $tag. Built and tested from commit $candidate." \
  --prerelease --latest=false

cp "$metadata/release.json" "$feed/release.json"
git -C "$feed" add appcast.xml release.json
git -C "$feed" -c user.name="github-actions[bot]" \
  -c user.email="41898282+github-actions[bot]@users.noreply.github.com" commit -m "Publish Atlas Cloud build $build"
git -C "$feed" push origin HEAD:refs/heads/atlas-updates
