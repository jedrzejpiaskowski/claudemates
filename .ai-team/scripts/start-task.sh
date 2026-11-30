#!/usr/bin/env bash
# Prepares a task for the Developer agent: labels, branch, context file.
# Usage: .ai-team/scripts/start-task.sh <task-number>
# Prints the branch name. In CI also writes branch= and context= to $GITHUB_OUTPUT.
source "$(dirname "$0")/lib/common.sh"

task="${1:?task number required}"
json="$(issue_json "$task")"
issue_has_label "$json" ai:task || die "#$task is not an ai:task issue"
[[ "$(jq -r .state <<<"$json")" == "open" ]] || die "#$task is closed"

if ! in_ci && [[ -n "$(git status --porcelain)" ]]; then
  die "your working tree has uncommitted changes; commit or stash them first"
fi

set_state "$task" ai:in-progress "${TASK_STATES[@]}"
setup_git_identity

base="$(base_branch)"
git_remote fetch -q origin "$base"

existing="$(git_remote ls-remote --heads origin "refs/heads/ai/$task-*" | awk '{print $2}' | sed 's#refs/heads/##' | head -n1)"
if [[ -n "$existing" ]]; then
  branch="$existing"
  git_remote fetch -q origin "$branch"
  git checkout -q -B "$branch" "origin/$branch"
  log "continuing on existing branch $branch"
else
  branch="ai/$task-$(slugify "$(jq -r .title <<<"$json")")"
  git checkout -q -B "$branch" "origin/$base"
  log "created branch $branch from $base"
fi

task_status "$task" "🔧 The Developer agent is working on this (branch \`$branch\`). Logs: $(run_url)"
context="$(bash "$(dirname "$0")/build-context.sh" dev "$task")"

if in_ci; then
  { echo "branch=$branch"; echo "context=$context"; } >>"$GITHUB_OUTPUT"
fi
echo "$branch"
