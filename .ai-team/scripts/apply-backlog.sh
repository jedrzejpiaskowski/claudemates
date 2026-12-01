#!/usr/bin/env bash
# Applies a Product Owner result to GitHub: asks questions, or creates/updates task issues.
# Usage: .ai-team/scripts/apply-backlog.sh <requirement-number> <po-result.json>
source "$(dirname "$0")/lib/common.sh"

req="${1:?requirement number required}"
result="${2:?result file required}"
require_result "$result" '.status == "planned" or .status == "needs_input"'

status="$(jq -r .status "$result")"
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT

# ------------------------------------------------------------------ needs input
if [[ "$status" == "needs_input" ]]; then
  {
    echo "### 🤔 Product Owner: I need a few answers before planning"
    echo
    jq -r '.summary' "$result"
    echo
    echo "**Questions** (my proposed default is in brackets — reply in a comment, \"defaults are fine\" works too):"
    echo
    jq -r '(.questions // [])[] | "1. \(.)"' "$result"
    echo
    echo "_Reply in a comment below. I will re-plan automatically after your reply._"
  } >"$tmp"
  comment "$req" "$tmp" >/dev/null
  set_state "$req" ai:needs-input "${REQUIREMENT_STATES[@]}"
  log "requirement #$req: questions posted"
  exit 0
fi

# ------------------------------------------------------------------ planned
if cfg_true backlog.require_approval true; then
  task_state="ai:proposed"
else
  task_state="ai:ready"
fi
# One pull request requested: enforce it even if the agent split the work anyway.
if requirement_single_pr "$(issue_json "$req")" && [[ "$(jq '(.tasks // []) | length' "$result")" -gt 1 ]]; then
  warn "single pull request requested: merging $(jq '.tasks | length' "$result") tasks into one"
  req_title="$(jq -r .title <<<"$(issue_json "$req")" | sed -E 's/^[Requirement][[:space:]]*//' | cut -c1-70)"
  merged="$(mktemp)"
  jq --arg title "$req_title" '.tasks = [{
      key: .tasks[0].key,
      title: (if $title == "" then .tasks[0].title else $title end),
      type: (.tasks[0].type // "feature"),
      description: ([.tasks[] | "### " + .title + "

" + .description] | join("

")),
      acceptance_criteria: [.tasks[].acceptance_criteria[]],
      depends_on: [.tasks[].depends_on[]? | select(test("^#?[0-9]+$"))],
      existing_issue: .tasks[0].existing_issue
    } | with_entries(select(.value != null and .value != []))]' "$result" >"$merged"
  result="$merged"
fi
max_tasks="$(cfg backlog.max_tasks_per_requirement 10)"
task_count="$(jq '(.tasks // []) | length' "$result")"
[[ "$task_count" -gt 0 ]] || die "PO result has status planned but no tasks"
if [[ "$task_count" -gt "$max_tasks" ]]; then
  warn "PO proposed $task_count tasks; keeping the first $max_tasks (backlog.max_tasks_per_requirement)"
  task_count="$max_tasks"
fi

existing="$(children_json "$req")"
editable_state() {
  # Only tasks that nobody has started may be changed by a re-plan.
  jq -e --argjson n "$1" '.[] | select(.number == $n and .state == "OPEN")
    | [.labels[].name] | (index("ai:proposed") != null or index("ai:ready") != null)' <<<"$existing" >/dev/null
}

declare -A key_to_issue=()
created=()
updated=()

for ((i = 0; i < task_count; i++)); do
  task="$(jq -c ".tasks[$i]" "$result")"
  key="$(jq -r .key <<<"$task")"
  title="$(jq -r .title <<<"$task")"

  deps=()
  while IFS= read -r dep; do
    [[ -z "$dep" ]] && continue
    if [[ "$dep" =~ ^#?([0-9]+)$ ]]; then
      deps+=("${BASH_REMATCH[1]}")
    elif [[ -n "${key_to_issue[$dep]:-}" ]]; then
      deps+=("${key_to_issue[$dep]}")
    else
      warn "task $key depends on unknown key $dep; ignoring"
    fi
  done < <(jq -r '(.depends_on // [])[]' <<<"$task")
  deps_csv="$(IFS=,; echo "${deps[*]:-}")"

  {
    echo "<!-- ai-team:parent=$req -->"
    [[ -n "$deps_csv" ]] && echo "<!-- ai-team:depends=$deps_csv -->"
    echo "> Part of #$req · type: $(jq -r '.type // "feature"' <<<"$task") · planned by the Product Owner agent"
    echo
    echo "## Description"
    echo
    jq -r .description <<<"$task"
    echo
    echo "## Acceptance criteria"
    echo
    jq -r '.acceptance_criteria[] | "- [ ] \(.)"' <<<"$task"
    if [[ ${#deps[@]} -gt 0 ]]; then
      echo
      echo "## Depends on"
      echo
      printf -- '- #%s\n' "${deps[@]}"
    fi
  } >"$tmp"

  target="$(jq -r '.existing_issue // empty' <<<"$task")"
  if [[ -n "$target" ]] && editable_state "$target"; then
    gh issue edit "$target" --repo "$(repo)" --title "$title" --body-file "$tmp" >/dev/null
    number="$target"
    updated+=("$number|$title")
  else
    [[ -n "$target" ]] && warn "#$target is already in progress or closed; creating a new task instead"
    url="$(gh issue create --repo "$(repo)" --title "$title" --body-file "$tmp" --label ai:task --label "$task_state")"
    number="${url##*/}"
    link_sub_issue "$req" "$number"
    created+=("$number|$title")
  fi
  key_to_issue[$key]="$number"
done

closed=()
while IFS= read -r n; do
  [[ -z "$n" ]] && continue
  if editable_state "$n"; then
    gh issue close "$n" --repo "$(repo)" --reason "not planned" \
      --comment "Removed from the backlog by the Product Owner after re-planning #$req. $AI_MARK" >/dev/null
    closed+=("$n")
  else
    warn "not closing #$n: it is already in progress or closed"
  fi
done < <(jq -r '(.close_issues // [])[]' "$result")

# ------------------------------------------------------------------ report
{
  echo "### 📋 Product Owner: backlog ready"
  echo
  jq -r .summary "$result"
  echo
  echo "| # | Task | Status |"
  echo "|---|------|--------|"
  for entry in "${created[@]}"; do echo "| #${entry%%|*} | ${entry#*|} | new, \`$task_state\` |"; done
  for entry in "${updated[@]}"; do echo "| #${entry%%|*} | ${entry#*|} | updated |"; done
  for n in "${closed[@]}"; do echo "| #$n | (removed) | closed |"; done
  notes="$(jq -r '.notes_for_user // empty' "$result")"
  if [[ -n "$notes" ]]; then
    echo
    echo "**Notes:**"
    echo
    echo "$notes"
  fi
  echo
  if [[ "$task_state" == "ai:proposed" ]]; then
    echo "**Your move:**"
    echo "- \`/approve\` — approve all proposed tasks (or \`/approve #12 #13\` for some)"
    echo "- \`/revise <what to change>\` — I will re-plan"
  else
    echo "Tasks are queued for development (backlog approval is off). Comment \`/revise <what to change>\` to re-plan unstarted tasks."
  fi
} >"$tmp"
comment "$req" "$tmp" >/dev/null

set_state "$req" ai:planned "${REQUIREMENT_STATES[@]}"
bash "$(dirname "$0")/update-progress.sh" "$req"

if [[ "$task_state" == "ai:ready" ]]; then
  dispatch ai-scheduler.yml || true
fi
log "requirement #$req: created ${#created[@]}, updated ${#updated[@]}, closed ${#closed[@]} task(s)"
