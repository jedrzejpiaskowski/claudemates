#!/usr/bin/env bash
# Turns a Developer result into a commit, a push and a pull request (or a question for the user).
# Usage: .ai-team/scripts/finish-task.sh <task-number> <dev-result.json>
source "$(dirname "$0")/lib/common.sh"

task="${1:?task number required}"
result="${2:?result file required}"
require_result "$result" '.status == "done" or .status == "blocked"'

branch="$(git rev-parse --abbrev-ref HEAD)"
[[ "$branch" == ai/"$task"-* ]] || die "expected to be on branch ai/$task-*, found $branch"
base="$(base_branch)"
status="$(jq -r .status "$result")"
title="$(jq -r '.pr_title // empty' "$result")"
[[ -n "$title" ]] || title="$(gh issue view "$task" --repo "$(repo)" --json title -q .title)"

DROPPED_WORKFLOW_CHANGES=false
commit_all "$title

Refs #$task" || true
ahead="$(git rev-list --count "origin/$base..HEAD")"

push_branch() { git_remote push -q origin "HEAD:refs/heads/$branch"; }

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT

# ------------------------------------------------------------------ blocked or empty
if [[ "$status" == "blocked" || "$ahead" -eq 0 ]]; then
  [[ "$ahead" -gt 0 ]] && push_branch
  {
    if [[ "$status" == "blocked" ]]; then
      echo "### ❓ Developer: I need your input to finish this task"
    else
      echo "### ❓ Developer: I finished without changing any files"
    fi
    echo
    jq -r .summary "$result"
    echo
    md_list "$result" '.questions' '1.'
    echo
    echo "_Reply in a comment below and the task goes back to the queue automatically._"
    [[ "$ahead" -gt 0 ]] && echo "_Work in progress is saved on branch \`$branch\`._"
  } >"$tmp"
  comment "$task" "$tmp" >/dev/null
  set_state "$task" ai:needs-input "${TASK_STATES[@]}"
  task_status "$task" "❓ Waiting for your answer (see the comment below)."
  refresh_progress "$task"
  dispatch ai-scheduler.yml || true
  exit 0
fi

# ------------------------------------------------------------------ pull request
# The body is built before the push, so a malformed result never leaves a pushed branch without a PR.
{
  echo "Closes #$task"
  echo
  echo "## Summary"
  echo
  jq -r .summary "$result"
  if [[ "$(verbosity_rank "$(verbosity_of dev)")" -ge 1 ]] && jq -e '(.changes // []) | length > 0' "$result" >/dev/null; then
    echo
    echo "## Changes"
    echo
    md_list "$result" '.changes'
  fi
  if jq -e '(.acceptance_criteria // []) | type == "array" and length > 0' "$result" >/dev/null; then
    echo
    echo "## Acceptance criteria"
    echo
    echo "| | Criterion | Evidence |"
    echo "|---|---|---|"
    jq -r '.acceptance_criteria[] | if type == "object"
      then "| \(if .met then "✅" else "❌" end) | \(.criterion) | \(.evidence // "") |"
      else "| | \(.) | |" end' "$result"
  fi
  # The schema asks for an object; a string or another shape is printed as it is.
  if jq -e '.tests != null' "$result" >/dev/null; then
    echo
    echo "## Tests"
    echo
    jq -r '.tests | if type == "object" then
        "\(if .passed then "✅ Passed" else "❌ Failing" end): \((.commands // []) | if type == "array" then map("`\(.)`") | join(", ") else tostring end)",
        (.details // empty | tostring)
      elif type == "string" then .
      else tojson end' "$result"
  fi
  if jq -e '(.suggested_config // {}) | to_entries | map(select(.value != "")) | length > 0' "$result" >/dev/null; then
    echo
    echo "## Suggested \`.ai-team/config.yml\` commands"
    echo
    echo '```yaml'
    echo "commands:"
    jq -r '.suggested_config | to_entries[] | select(.value != "") | "  \(.key): \"\(.value)\""' "$result"
    echo '```'
  fi
  if [[ "$DROPPED_WORKFLOW_CHANGES" == "true" ]]; then
    echo
    echo "> ⚠️ Changes to \`.github/workflows\` were dropped: the default token cannot push them. See docs/ai-team/troubleshooting.md."
  fi
  notes="$(jq -r '.notes_for_user // empty' "$result")"
  if [[ -n "$notes" ]]; then
    echo
    echo "## Notes for you"
    echo
    echo "$notes"
  fi
  echo
  echo "---"
  echo "🤖 Implemented by the Developer agent ($(run_url)). Comment \`/fix <what to change>\` or use **Request changes** to send it back."
} >"$tmp"

push_branch
pr="$(gh pr list --repo "$(repo)" --head "$branch" --state open --json number -q '.[0].number // empty')"
if [[ -n "$pr" ]]; then
  gh pr edit "$pr" --repo "$(repo)" --title "$title" --body-file "$tmp" >/dev/null
else
  url="$(gh pr create --repo "$(repo)" --base "$base" --head "$branch" --title "$title" --body-file "$tmp")"
  pr="${url##*/}"
fi

set_state "$task" ai:in-review "${TASK_STATES[@]}"
task_status "$task" "👀 Pull request #$pr is open and being checked."
refresh_progress "$task"
log "task #$task -> PR #$pr"
bash "$(dirname "$0")/after-push.sh" "$pr"
