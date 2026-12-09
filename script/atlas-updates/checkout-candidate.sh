#!/bin/bash
set -euo pipefail

metadata="$1"
source="$2"
base="$(jq -er .base "$metadata/release.json")"
candidate="$(jq -er .commit "$metadata/release.json")"
git init --quiet "$source"
git -C "$source" remote add origin "https://github.com/$GITHUB_REPOSITORY.git"
git -C "$source" fetch --quiet --no-tags origin "$base"
if [[ "$base" != "$candidate" ]]; then
  git -C "$source" fetch --quiet "$metadata/merge.bundle" refs/heads/atlas-candidate
fi
[[ "$(git -C "$source" rev-parse FETCH_HEAD)" == "$candidate" ]]
git -C "$source" checkout --quiet --detach "$candidate"
