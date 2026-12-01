#!/usr/bin/env bash
# Moves proposed tasks to the development queue.
# Usage:
#   .ai-team/scripts/approve.sh <requirement-number> [task-number...]   approve all (or the listed) proposed tasks
#   .ai-team/scripts/approve.sh <task-number>                            approve one task
source "$(dirname "$0")/lib/common.sh"

number="${1:?issue number required}"; shift
json="$(issue_json "$number")"

targets=()
if issue_has_label "$json" ai:requirement; then
  proposed="$(children_json "$number" | jq -r '.[] | select(.state == "OPEN")
    | select([.labels[].name] | index("ai:proposed") != null) | .number')"
  if [[ $# -gt 0 ]]; then
    for n in "$@"; do
      n="${n#\#}"
      grep -qx "$n" <<<"$proposed" && targets+=("$n") || warn "#$n is not a proposed task of #$number"
    done
  else
    mapfile -t targets <<<"$proposed"
  fi
elif issue_has_label "$json" ai:task && issue_has_label "$json" ai:proposed; then
  targets=("$number")
else
  comment_text "$number" "Nothing to approve here: \`/approve\` works on a requirement with proposed tasks, or on a proposed task."
  exit 0
fi

approved=()
for n in "${targets[@]}"; do
  [[ -z "$n" ]] && continue
  set_state "$n" ai:ready ai:proposed
  approved+=("#$n")
done

if [[ ${#approved[@]} -eq 0 ]]; then
  comment_text "$number" "No proposed tasks found to approve."
  exit 0
fi

comment_text "$number" "👍 Approved ${approved[*]}. They are queued for the Developer agent (one task at a time by default)."
refresh_progress "${approved[0]#\#}"
dispatch ai-scheduler.yml || true
