#!/usr/bin/env bash
# Creates or updates the Claudemates labels in a GitHub repository. Safe to re-run.
# Needs only git and gh (no jq), so the installer can run it on a fresh machine.
# Each label is retried on transient GitHub errors; one failing label does not stop the others.
# Usage: .ai-team/scripts/setup-labels.sh [owner/name]
set -uo pipefail

root="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
repo="${1:-$(gh repo view --json nameWithOwner -q .nameWithOwner)}"
failed=0

while IFS=$'\t' read -r name color description; do
  [[ -z "$name" || "$name" == \#* ]] && continue
  for attempt in 1 2 3; do
    if gh label create "$name" --repo "$repo" --color "$color" --description "$description" --force >/dev/null; then
      echo "[ai-team] label ready: $name"
      break
    fi
    if [[ $attempt -eq 3 ]]; then
      echo "[ai-team] WARNING: could not create or update label $name" >&2
      failed=$((failed + 1))
    else
      sleep $((attempt * 3))
    fi
  done
done <"$root/.ai-team/labels.tsv"

[[ $failed -eq 0 ]]
