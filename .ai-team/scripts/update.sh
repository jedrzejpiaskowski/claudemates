#!/usr/bin/env bash
# Updates Claudemates in this repository to the latest version.
# Replaces Claudemates-managed files; keeps your config.yml, CLAUDE.md, settings and toolchain.
#
# Usage: bash .ai-team/scripts/update.sh [--ref <branch-or-tag>] [--from <owner/repo>] [installer options]
set -euo pipefail

repo="${AI_TEAM_REPO:-jedrzejpiaskowski/claudemates}"
ref="main"
extra=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --ref) ref="$2"; shift 2 ;;
    --from) repo="$2"; shift 2 ;;
    *) extra+=("$1"); shift ;;
  esac
done

command -v curl >/dev/null || { echo "[ai-team] ERROR: curl is required" >&2; exit 1; }
root="$(cd "$(git rev-parse --show-toplevel)" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

echo "[ai-team] Downloading $repo@$ref"
# --retry covers transient GitHub errors (500/502/503/504); download fully before extracting.
curl -fsSL --retry 4 --retry-delay 3 -o "$tmp/source.tar.gz" "https://codeload.github.com/$repo/tar.gz/$ref" \
  || { echo "[ai-team] ERROR: could not download $repo@$ref (check the ref, or try again in a minute)" >&2; exit 1; }
tar -xzf "$tmp/source.tar.gz" -C "$tmp" && rm -f "$tmp/source.tar.gz"
source_dir="$(find "$tmp" -mindepth 1 -maxdepth 1 -type d | head -n1)"

old="$(cat "$root/.ai-team/VERSION" 2>/dev/null || echo unknown)"
new="$(cat "$source_dir/.ai-team/VERSION")"
echo "[ai-team] Updating Claudemates $old -> $new"

bash "$source_dir/install.sh" --update --target "$root" "${extra[@]}"

cat <<EOF

[ai-team] Review the changes, then commit and push:
    git status
    git add -A && git commit -m "chore: update Claudemates to $new" && git push
EOF
