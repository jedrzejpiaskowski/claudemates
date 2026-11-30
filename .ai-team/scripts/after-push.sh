#!/usr/bin/env bash
# Decides what happens after new commits land on an agent pull request:
# preview deployment -> AI review -> your approval (each step optional).
# Usage: .ai-team/scripts/after-push.sh <pr-number> [--after-preview]
source "$(dirname "$0")/lib/common.sh"

pr="${1:?pr number required}"
after_preview="${2:-}"
labels_remove "$pr" ai:awaiting-approval

if ! cfg_true ci.enabled true; then
  bash "$(dirname "$0")/mark-awaiting.sh" "$pr" "Local mode: run \`/review $pr\` in Claude Code for an AI review."
  exit 0
fi

if [[ "$after_preview" != "--after-preview" ]] && cfg_true deploy.preview.enabled false; then
  dispatch ai-preview.yml "pr=$pr" && exit 0
fi

if cfg_true review.enabled true; then
  dispatch ai-review.yml "pr=$pr" && exit 0
fi

bash "$(dirname "$0")/mark-awaiting.sh" "$pr"
