#!/usr/bin/env bash
# Prints a status report (Markdown). Optionally posts it as a comment.
# Usage:
#   .ai-team/scripts/status.sh                 whole project
#   .ai-team/scripts/status.sh <number>        one requirement, task or pull request
#   .ai-team/scripts/status.sh <number> --post also comment it on that issue/PR
source "$(dirname "$0")/lib/common.sh"

number="${1:-}"
post="${2:-}"
out="$(mktemp)"
trap 'rm -f "$out"' EXIT

state_of() { jq -r '[.labels[].name] | map(select(startswith("ai:") and . != "ai:task" and . != "ai:requirement")) | join(", ")'; }

project_report() {
  local tasks reqs prs
  tasks="$(all_tasks_json)"
  reqs="$(gh issue list --repo "$(repo)" --label ai:requirement --state open --limit 100 --json number,title,labels)"
  prs="$(gh pr list --repo "$(repo)" --label ai:awaiting-approval --state open --json number,title,url)"

  echo "## Claudemates status — $(repo)"
  echo
  echo "### 🙋 Waiting for you"
  echo
  jq -r '.[] | "- PR #\(.number) \(.title) — review and merge"' <<<"$prs"
  jq -r '.[] | select([.labels[].name] | (index("ai:needs-input") != null or index("ai:failed") != null))
    | "- #\(.number) \(.title) — `\([.labels[].name] | map(select(. == "ai:needs-input" or . == "ai:failed")) | join(", "))`"' <<<"$reqs"
  jq -r '.[] | select(.state == "OPEN") | select([.labels[].name] | (index("ai:proposed") != null or index("ai:needs-input") != null or index("ai:failed") != null))
    | "- #\(.number) \(.title) — `\([.labels[].name] | map(select(. == "ai:proposed" or . == "ai:needs-input" or . == "ai:failed")) | join(", "))`"' <<<"$tasks"
  echo
  echo "### 🔧 Agents working on"
  echo
  jq -r '.[] | select(.state == "OPEN") | select([.labels[].name] | (index("ai:in-progress") != null or index("ai:in-review") != null))
    | "- #\(.number) \(.title)"' <<<"$tasks"
  echo
  echo "### 📥 Queue"
  echo
  jq -r '[.[] | select(.state == "OPEN") | select([.labels[].name] | index("ai:ready") != null)] | sort_by(.number)
    | if length == 0 then "- (empty)" else .[] | "- #\(.number) \(.title)" end' <<<"$tasks"
  echo
  echo "### 📋 Open requirements"
  echo
  jq -r 'if length == 0 then "- (none)" else .[] | "- #\(.number) \(.title)" end' <<<"$reqs"
  echo
  jq -r '"Tasks: \([.[] | select(.state == "CLOSED")] | length) done / \(length) total."' <<<"$tasks"
}

item_report() {
  local json state
  json="$(issue_json "$1")"
  state="$(state_of <<<"$json")"
  echo "## Status of #$1: $(jq -r .title <<<"$json")"
  echo
  echo "- State: \`${state:-none}\` ($(jq -r .state <<<"$json"))"
  if issue_has_label "$json" ai:requirement; then
    echo
    children_json "$1" | jq -r '.[] | if .state == "CLOSED" then "- [x] #\(.number) \(.title)"
      else "- [ ] #\(.number) \(.title) — `\([.labels[].name] | map(select(startswith("ai:") and . != "ai:task")) | join(", "))`" end'
  elif issue_has_label "$json" ai:task; then
    gh pr list --repo "$(repo)" --state all --search "head:ai/$1-" --json number,state,url \
      -q '.[] | "- Pull request #\(.number) (\(.state)): \(.url)"'
  fi
}

if [[ -z "$number" ]]; then project_report >"$out"; else item_report "$number" >"$out"; fi

if [[ "$post" == "--post" && -n "$number" ]]; then
  comment "$number" "$out" >/dev/null
fi
cat "$out"
