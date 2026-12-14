#!/usr/bin/env bash
# Commits and reports the Developer's fixes on an existing pull request.
# Usage: .ai-team/scripts/finish-fix.sh <pr-number> <dev-result.json> [user|reviewer]
source "$(dirname "$0")/lib/common.sh"

pr="${1:?pr number required}"
result="${2:?result file required}"
source_of_feedback="${3:-user}"
require_result "$result" '.status == "done" or .status == "blocked"'

branch="$(gh pr view "$pr" --repo "$(repo)" --json headRefName -q .headRefName)"
[[ "$(git rev-parse --abbrev-ref HEAD)" == "$branch" ]] || die "expected to be on $branch"

DROPPED_WORKFLOW_CHANGES=false
changed=true
commit_all "fix: address review feedback (#$pr)" || changed=false

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
{
  if [[ "$(jq -r .status "$result")" == "blocked" ]]; then
    echo "### ❓ Developer: I need your input to finish the fixes"
  else
    echo "### 🔁 Developer: feedback addressed"
  fi
  echo
  jq -r .summary "$result"
  if jq -e '(.addressed // []) | type == "array" and length > 0' "$result" >/dev/null; then
    echo
    echo "| Feedback | Resolution |"
    echo "|---|---|"
    jq -r 'def cell: tostring | gsub("\n"; " ");
      .addressed[] | if type == "object"
        then "| \(.feedback // "" | cell) | \(.resolution // "" | cell) |"
        else "| \(cell) | |" end' "$result"
  fi
  if jq -e '(.questions // []) | length > 0' "$result" >/dev/null; then
    echo
    md_list "$result" '.questions' '1.'
    echo
    echo "_Answer with \`/fix <your answer>\`._"
  fi
  # The schema asks for an object; a string or another shape is printed as it is.
  if jq -e '.tests != null' "$result" >/dev/null; then
    echo
    jq -r '.tests | "Tests: \(if type == "object" then (if .passed then "✅ passed" else "❌ failing" end)
      elif type == "string" then . else tojson end)"' "$result"
  fi
  [[ "$DROPPED_WORKFLOW_CHANGES" == "true" ]] && echo && echo "> ⚠️ Changes to \`.github/workflows\` were dropped (needs AI_TEAM_TOKEN)."
  [[ "$changed" == "false" ]] && echo && echo "_No files changed in this round._"
  echo
  echo "<!-- ai-team:fix-report -->"
  [[ "$source_of_feedback" == "reviewer" ]] && echo "<!-- ai-team:auto-fix -->"
  true
} >"$tmp"
comment "$pr" "$tmp" >/dev/null

if [[ "$changed" == "true" ]]; then
  git_remote push -q origin "HEAD:refs/heads/$branch"
  bash "$(dirname "$0")/after-push.sh" "$pr"
else
  bash "$(dirname "$0")/mark-awaiting.sh" "$pr" "The Developer made no further changes — please decide."
fi
