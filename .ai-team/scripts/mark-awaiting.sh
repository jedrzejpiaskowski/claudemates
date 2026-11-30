#!/usr/bin/env bash
# Hands a pull request over to the user for approval.
# Usage: .ai-team/scripts/mark-awaiting.sh <pr-number> [note]
source "$(dirname "$0")/lib/common.sh"

pr="${1:?pr number required}"
note="${2:-}"

labels_add "$pr" ai:awaiting-approval

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
{
  echo "### ✅ Ready for your review"
  [[ -n "$note" ]] && echo && echo "$note"
  echo
  echo "**Your move:**"
  echo "1. Check the changes (and the preview link, if there is one)."
  echo "2. Happy? **Approve** and **merge**. The next task starts automatically."
  echo "3. Not happy? Comment \`/fix <what to change>\`, or use **Request changes** with inline comments."
} >"$tmp"
upsert_comment "$pr" "ready" "$tmp"

task="$(task_number_from_branch "$(gh pr view "$pr" --repo "$(repo)" --json headRefName -q .headRefName)")"
if [[ -n "$task" ]]; then
  task_status "$task" "✅ Pull request #$pr is waiting for your approval."
fi
