#!/usr/bin/env bash
# Reports a failed agent run on the issue/PR it was working on.
# Usage: .ai-team/scripts/report-failure.sh <number> <po|dev|fix|review>
source "$(dirname "$0")/lib/common.sh"

number="${1:?number required}"
role="${2:?role required}"

reason=""
message=""
# run-agent.sh names the log after the agent role; fix mode runs the Developer.
run_file="$AI_TEAM_OUT/${role/#fix/dev}-run.json"
if [[ -s "$run_file" ]]; then
  reason="$(jq -r 'select(.subtype != "success") | .subtype // empty' "$run_file" 2>/dev/null || true)"
  # Auth errors come back as is_error with subtype "success"; the real message is in .result.
  message="$(jq -r 'select(.is_error == true) | (.result // "" | tostring)[0:300]' "$run_file" 2>/dev/null || true)"
fi

case "$role" in
  po) who="Product Owner" ;;
  dev | fix) who="Developer" ;;
  review) who="Reviewer" ;;
  *) who="$role" ;;
esac

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
{
  echo "### ⚠️ The $who agent run failed"
  echo
  [[ -n "$reason" ]] && echo "Reason reported by Claude Code: \`$reason\`" && echo
  [[ -n "$message" ]] && echo "Message from Claude Code:" && echo && sed 's/^/> /' <<<"$message" && echo
  echo "Logs: $(run_url)"
  echo
  echo "Common causes: missing or expired \`CLAUDE_CODE_OAUTH_TOKEN\`, subscription usage limit reached,"
  echo "the agent ran out of turns (\`error_max_turns\`, raise \`max_turns\` in \`.ai-team/config.yml\`)."
  echo
  echo "Fix the cause, then comment \`/retry\`."
} >"$tmp"
comment "$number" "$tmp" >/dev/null

case "$role" in
  po) set_state "$number" ai:failed "${REQUIREMENT_STATES[@]}" ;;
  dev)
    set_state "$number" ai:failed "${TASK_STATES[@]}"
    task_status "$number" "⚠️ The Developer run failed. Comment \`/retry\` after fixing the cause."
    refresh_progress "$number"
    ;;
  fix | review)
    bash "$(dirname "$0")/mark-awaiting.sh" "$number" "⚠️ The $who run failed, so this pull request comes to you as it is. Comment \`/retry\` to run it again."
    ;;
esac
