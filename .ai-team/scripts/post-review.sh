#!/usr/bin/env bash
# Posts a Reviewer result as a pull request review, then sends the PR back to the
# Developer (auto-fix) or hands it over to the user.
# Usage: .ai-team/scripts/post-review.sh <pr-number> <review-result.json>
source "$(dirname "$0")/lib/common.sh"

pr="${1:?pr number required}"
result="${2:?result file required}"
require_result "$result" '.verdict == "approve" or .verdict == "request_changes"'

verdict="$(jq -r .verdict "$result")"
body="$(mktemp)"; payload="$(mktemp)"
trap 'rm -f "$body" "$payload"' EXIT

{
  if [[ "$verdict" == "approve" ]]; then
    echo "### 🔍 Reviewer: looks good to merge"
  else
    echo "### 🔍 Reviewer: changes needed"
  fi
  echo
  jq -r '"Risk: **\(.risk // "unknown")**"' "$result"
  echo
  jq -r .summary "$result"
  # At brief verbosity the table is dropped when everything is met.
  show_criteria=true
  if [[ "$(verbosity_rank "$(verbosity_of review)")" -eq 0 ]]      && jq -e '(.acceptance_criteria // []) | (length > 0 and all(.met))' "$result" >/dev/null; then
    show_criteria=false
    echo
    echo "All acceptance criteria are met."
  fi
  if [[ "$show_criteria" == "true" ]] && jq -e '(.acceptance_criteria // []) | length > 0' "$result" >/dev/null; then
    echo
    echo "| | Acceptance criterion | Evidence |"
    echo "|---|---|---|"
    jq -r '.acceptance_criteria[] | "| \(if .met then "✅" else "❌" end) | \(.criterion) | \(.evidence // "") |"' "$result"
  fi
  if jq -e '(.manual_checks // []) | length > 0' "$result" >/dev/null; then
    echo
    echo "**How you can check it:**"
    echo
    md_list "$result" '.manual_checks' '1.'
  fi
  echo
  echo "$AI_MARK"
} >"$body"

jq -n --rawfile body "$body" --slurpfile r "$result" '{
  event: "COMMENT",
  body: $body,
  comments: [($r[0].comments // [])[] | {
    path, line, side: "RIGHT",
    body: ((if .severity == "blocking" then "🔴 **Blocking:** " else "💡 " end) + .body)
  }]
}' >"$payload"

if ! review_id="$(gh api -X POST "repos/$(repo)/pulls/$pr/reviews" --input "$payload" --jq .id 2>/dev/null)"; then
  warn "inline comments rejected (lines outside the diff?); posting them in the review body"
  {
    cat "$body"
    echo
    echo "**Comments:**"
    echo
    jq -r '(.comments // [])[] | "- `\(.path):\(.line)` — \(.body)"' "$result"
  } >"$body.full"
  jq -n --rawfile body "$body.full" '{event: "COMMENT", body: $body}' >"$payload"
  review_id="$(gh api -X POST "repos/$(repo)/pulls/$pr/reviews" --input "$payload" --jq .id)"
  rm -f "$body.full"
fi
log "posted review $review_id on PR #$pr ($verdict)"

if [[ "$verdict" == "request_changes" ]] && cfg_true review.auto_fix true; then
  max="$(cfg review.max_auto_fixes 2)"
  done_rounds="$(count_comments_with "$pr" auto-fix)"
  if [[ "$done_rounds" -lt "$max" ]]; then
    task="$(task_number_from_branch "$(gh pr view "$pr" --repo "$(repo)" --json headRefName -q .headRefName)")"
    [[ -n "$task" ]] && task_status "$task" "🔁 The Reviewer requested changes; the Developer is fixing them (round $((done_rounds + 1)) of $max)."
    dispatch ai-fix.yml "pr=$pr" "source=reviewer" "feedback=review:$review_id" && exit 0
  fi
  bash "$(dirname "$0")/mark-awaiting.sh" "$pr" "⚠️ The Reviewer still requests changes after $done_rounds automatic fix round(s). Read the review above and decide."
  exit 0
fi

if [[ "$verdict" == "approve" ]]; then
  bash "$(dirname "$0")/mark-awaiting.sh" "$pr" "The Reviewer agent found no blocking problems."
else
  bash "$(dirname "$0")/mark-awaiting.sh" "$pr" "⚠️ The Reviewer requests changes (automatic fixing is off). Use \`/fix\` to send it back."
fi
