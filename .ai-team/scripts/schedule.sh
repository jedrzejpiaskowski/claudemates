#!/usr/bin/env bash
# Starts the next ready task(s) while fewer than dev.max_parallel tasks are active.
# A task is picked when it is labeled ai:ready, open, and all its dependencies are closed.
# Usage: .ai-team/scripts/schedule.sh
source "$(dirname "$0")/lib/common.sh"

if ! cfg_true ci.enabled true; then
  log "ci.enabled is false: run /implement <task> locally instead"
  exit 0
fi

max="$(cfg dev.max_parallel 1)"
tasks="$(all_tasks_json)"

active="$(jq '[.[] | select(.state == "OPEN")
  | select([.labels[].name] | (index("ai:in-progress") != null or index("ai:in-review") != null))] | length' <<<"$tasks")"
log "active tasks: $active / $max"

closed_numbers="$(jq -r '.[] | select(.state == "CLOSED") | .number' <<<"$tasks")"

ready="$(jq -r '[.[] | select(.state == "OPEN")
  | select([.labels[].name] | index("ai:ready") != null)]
  | sort_by(.number) | .[] | "\(.number)\t\(.body | gsub("\n"; " "))"' <<<"$tasks")"

while [[ "$active" -lt "$max" ]] && [[ -n "$ready" ]]; do
  picked=""
  while IFS=$'\t' read -r number body; do
    [[ -z "$number" ]] && continue
    deps="$(marker_value "$body" depends)"
    blocked=""
    for dep in ${deps//,/ }; do
      grep -qx "$dep" <<<"$closed_numbers" || { blocked="$dep"; break; }
    done
    if [[ -n "$blocked" ]]; then
      log "#$number waits for #$blocked"
      continue
    fi
    picked="$number"
    break
  done <<<"$ready"

  [[ -n "$picked" ]] || { log "no ready task with finished dependencies"; break; }

  set_state "$picked" ai:in-progress ai:ready
  if dispatch ai-dev.yml "issue=$picked"; then
    task_status "$picked" "🔧 Queued for the Developer agent."
    refresh_progress "$picked"
    active=$((active + 1))
  else
    set_state "$picked" ai:ready ai:in-progress
    break
  fi
  ready="$(grep -v "^$picked"$'\t' <<<"$ready" || true)"
done
