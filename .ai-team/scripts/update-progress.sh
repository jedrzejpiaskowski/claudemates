#!/usr/bin/env bash
# Refreshes the live progress comment on a requirement. Closes the requirement when every task is done.
# Usage: .ai-team/scripts/update-progress.sh <requirement-number>
source "$(dirname "$0")/lib/common.sh"

req="${1:?requirement number required}"
tasks="$(children_json "$req")"
total="$(jq 'length' <<<"$tasks")"
[[ "$total" -gt 0 ]] || { log "requirement #$req has no tasks yet"; exit 0; }

done_count="$(jq '[.[] | select(.state == "CLOSED")] | length' <<<"$tasks")"
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT

{
  echo "### 📊 Progress: $done_count / $total tasks done"
  echo
  jq -r '.[] |
    ([.labels[].name] | map(select(startswith("ai:") and . != "ai:task")) | join(", ")) as $state |
    if .state == "CLOSED" then "- [x] #\(.number) \(.title)"
    else "- [ ] #\(.number) \(.title) — `\(if $state == "" then "open" else $state end)`" end' <<<"$tasks"
  echo
  echo "_Updated $(date -u '+%Y-%m-%d %H:%M UTC'). Comment \`/status\` for a full report._"
} >"$tmp"
upsert_comment "$req" "progress" "$tmp"

if [[ "$done_count" -eq "$total" ]]; then
  set_state "$req" ai:done "${REQUIREMENT_STATES[@]}"
  comment_text "$req" "### ✅ All $total tasks of this requirement are merged
Closing this requirement. Reopen it or open a new requirement if something is missing."
  gh issue close "$req" --repo "$(repo)" --reason completed >/dev/null
  log "requirement #$req completed"
fi
