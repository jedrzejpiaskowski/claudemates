#!/usr/bin/env bash
# Creates or updates the Claudemates labels in a GitHub repository. Safe to re-run.
# Needs only git and gh (no jq), so the installer can run it on a fresh machine.
# Usage: .ai-team/scripts/setup-labels.sh [owner/name]
set -euo pipefail

root="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
repo="${1:-$(gh repo view --json nameWithOwner -q .nameWithOwner)}"

while IFS=$'\t' read -r name color description; do
  [[ -z "$name" || "$name" == \#* ]] && continue
  gh label create "$name" --repo "$repo" --color "$color" --description "$description" --force >/dev/null
  echo "[ai-team] label ready: $name"
done <"$root/.ai-team/labels.tsv"
