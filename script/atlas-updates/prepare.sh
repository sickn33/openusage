#!/bin/bash
set -euo pipefail

output="$RUNNER_TEMP/candidate"
mkdir -p "$output"
tag="$(gh api 'repos/robinebers/openusage/releases?per_page=50' --jq '.[] | select(.draft == false) | .tag_name' |
  python3 -c '
import re
import sys

releases = {}
for tag in sys.stdin.read().splitlines():
    match = re.fullmatch(r"v(\d+)\.(\d+)\.(\d+)(?:-beta\.(\d+))?", tag)
    if match:
        major, minor, patch, beta = match.groups()
        releases[(int(major), int(minor), int(patch), beta is None, int(beta or 0))] = tag
if not releases:
    sys.exit("No supported upstream release tag")
print(releases[max(releases)])
')"

source="$RUNNER_TEMP/source"
git clone --quiet --single-branch --branch atlas-cloud-provider "https://github.com/$GITHUB_REPOSITORY.git" "$source"
base="$(git -C "$source" rev-parse HEAD)"
git -C "$source" fetch --quiet https://github.com/robinebers/openusage.git "refs/tags/$tag"
upstream="$(git -C "$source" rev-parse 'FETCH_HEAD^{commit}')"

# A failed merge stops here before any published branch or feed can change.
if ! git -C "$source" merge-base --is-ancestor "$upstream" "$base"; then
  if ! git -C "$source" -c user.name="github-actions[bot]" \
    -c user.email="41898282+github-actions[bot]@users.noreply.github.com" \
    -c core.hooksPath=/dev/null merge --no-ff --no-commit "$upstream"; then
    git -C "$source" rev-parse --verify MERGE_HEAD >/dev/null
  fi
  # The fork manages its workflows separately. The publishing token cannot update this directory.
  if ! git -C "$source" diff --quiet "$base" -- .github/workflows; then
    git -C "$source" restore --source="$base" --staged --worktree -- .github/workflows
  fi
  if [[ -n "$(git -C "$source" diff --name-only --diff-filter=U)" ]]; then
    git -C "$source" status --short
    exit 1
  fi
  git -C "$source" -c user.name="github-actions[bot]" \
    -c user.email="41898282+github-actions[bot]@users.noreply.github.com" \
    -c core.hooksPath=/dev/null commit -m "Merge upstream OpenUsage $tag for Atlas Cloud"
fi
candidate="$(git -C "$source" rev-parse HEAD)"
build="$((2000 + GITHUB_RUN_NUMBER)).$GITHUB_RUN_ATTEMPT"

feed_ref="$(git -C "$source" ls-remote origin refs/heads/atlas-updates)"
if [[ -n "$feed_ref" ]]; then
  git -C "$source" fetch --quiet origin refs/heads/atlas-updates
  previous="$(git -C "$source" show FETCH_HEAD:release.json)"
  if [[ "${ATLAS_REBUILD:-false}" != "true" ]] &&
    jq -e --arg sha "$candidate" --arg tag "$tag" '.commit == $sha and .upstream == $tag' <<< "$previous" >/dev/null; then
    echo "$tag is already published at $candidate."
    echo 'needed=false' >> "$GITHUB_OUTPUT"
    exit 0
  fi
  jq -e --arg build "$build" '(.build | split(".") | map(tonumber)) < ($build | split(".") | map(tonumber))'     <<< "$previous" >/dev/null || { echo "Start a new workflow run to advance the published build number." >&2; exit 1; }
fi

if [[ "$base" != "$candidate" ]]; then
  git -C "$source" branch atlas-candidate "$candidate"
  git -C "$source" bundle create "$output/merge.bundle" refs/heads/atlas-candidate "^$base"
fi
jq -n --arg base "$base" --arg commit "$candidate" --arg upstream "$tag" \
  --arg build "$build" \
  '{base: $base, commit: $commit, upstream: $upstream, build: $build}' > "$output/release.json"
echo 'needed=true' >> "$GITHUB_OUTPUT"
