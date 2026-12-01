#!/usr/bin/env bash
# Routes a GitHub event to the right Claudemates action. Cheap: never runs Claude itself.
# Usage: .ai-team/scripts/route-event.sh <event-name> <event-payload.json>
#
# Handled:
#   issues labeled ai:requirement     -> Product Owner analyzes
#   issues labeled ai:ready           -> scheduler
#   issue_comment  /approve /revise /fix /review /retry /status /help, or an answer to ai:needs-input
#   pull_request_review changes_requested on an ai/* PR -> Developer fixes
#   pull_request closed (ai/* branch) -> progress update + scheduler
source "$(dirname "$0")/lib/common.sh"

event="${1:?event name required}"
payload="$(cat "${2:?event payload file required}")"
scripts="$(dirname "$0")"

field() { jq -r "$1 // empty" <<<"$payload"; }

react() {
  # Acknowledge a command with 👀 on the comment.
  gh api "repos/$(repo)/issues/comments/$1/reactions" -f content=eyes >/dev/null 2>&1 || true
}

guard() {
  if ! is_collaborator "$1"; then
    log "ignoring event from @$1: no write access"
    exit 0
  fi
}

help_text() {
  cat <<'EOF'
### 🤖 Claudemates commands

| Where | Command | What happens |
|---|---|---|
| Requirement | `/approve` or `/approve #12 #13` | Proposed tasks go to the development queue |
| Requirement | `/revise <what to change>` | The Product Owner re-plans unstarted tasks |
| Proposed task | `/approve` | This task goes to the queue |
| Pull request | `/fix <what to change>` | The Developer updates the pull request |
| Pull request | `/review` | The Reviewer agent reviews it (again) |
| Anywhere | `/retry` | Re-run the failed or paused step |
| Anywhere | `/status` | Status report |

When an agent asks you questions (label `ai:needs-input`), just reply in a normal comment.
EOF
}

case "$event" in
  # -------------------------------------------------------------- labels
  issues)
    [[ "$(field .action)" == "labeled" ]] || exit 0
    guard "$(field .sender.login)"
    number="$(field .issue.number)"
    case "$(field .label.name)" in
      ai:requirement) dispatch ai-po.yml "issue=$number" "mode=analyze" ;;
      ai:ready)       dispatch ai-scheduler.yml ;;
    esac
    ;;

  # -------------------------------------------------------------- comments
  issue_comment)
    [[ "$(field .action)" == "created" ]] || exit 0
    body="$(field .comment.body)"
    [[ "$body" == *"$AI_MARK"* ]] && exit 0
    [[ "$(field .comment.user.type)" == "Bot" ]] && exit 0
    guard "$(field .comment.user.login)"

    number="$(field .issue.number)"
    comment_id="$(field .comment.id)"
    issue="$(jq -c .issue <<<"$payload")"
    first_line="$(head -n1 <<<"$body" | tr -d '\r')"
    command="$(awk '{print tolower($1)}' <<<"$first_line")"
    args="$(cut -s -d' ' -f2- <<<"$first_line")"
    is_pr=false; is_pull_request "$issue" && is_pr=true
    is_ai_pr=false
    if [[ "$is_pr" == "true" ]]; then
      head_ref="$(gh pr view "$number" --repo "$(repo)" --json headRefName -q .headRefName)"
      [[ "$head_ref" == ai/* ]] && is_ai_pr=true
    fi

    case "$command" in
      /approve)
        react "$comment_id"
        # shellcheck disable=SC2086
        bash "$scripts/approve.sh" "$number" $args
        ;;

      /revise)
        react "$comment_id"
        if issue_has_label "$issue" ai:requirement; then
          dispatch ai-po.yml "issue=$number" "mode=revise"
        else
          comment_text "$number" "\`/revise\` works on the requirement issue. Comment it there with what to change."
        fi
        ;;

      /fix)
        react "$comment_id"
        if [[ "$is_ai_pr" == "true" ]]; then
          labels_remove "$number" ai:awaiting-approval
          dispatch ai-fix.yml "pr=$number" "source=user" "feedback=comment:$comment_id"
        else
          comment_text "$number" "\`/fix\` works on pull requests opened by Claudemates agents (branches \`ai/*\`)."
        fi
        ;;

      /review)
        react "$comment_id"
        if [[ "$is_ai_pr" == "true" ]]; then
          labels_remove "$number" ai:awaiting-approval
          dispatch ai-review.yml "pr=$number" "force=true"
        else
          comment_text "$number" "\`/review\` works on pull requests opened by Claudemates agents (branches \`ai/*\`)."
        fi
        ;;

      /retry)
        react "$comment_id"
        if [[ "$is_ai_pr" == "true" ]]; then
          bash "$scripts/after-push.sh" "$number"
        elif issue_has_label "$issue" ai:requirement; then
          dispatch ai-po.yml "issue=$number" "mode=analyze"
        elif issue_has_label "$issue" ai:task; then
          set_state "$number" ai:ready "${TASK_STATES[@]}"
          task_status "$number" "📥 Back in the queue."
          dispatch ai-scheduler.yml
        fi
        ;;

      /status)
        react "$comment_id"
        bash "$scripts/status.sh" "$number" --post >/dev/null
        ;;

      /help)
        comment_text "$number" "$(help_text)"
        ;;

      /*) log "unknown command $command; ignoring" ;;

      *)
        # A plain reply to an agent that asked questions.
        issue_has_label "$issue" ai:needs-input || exit 0
        react "$comment_id"
        if issue_has_label "$issue" ai:requirement; then
          dispatch ai-po.yml "issue=$number" "mode=answer"
        elif issue_has_label "$issue" ai:task; then
          set_state "$number" ai:ready ai:needs-input
          task_status "$number" "📥 Thanks — back in the queue with your answer."
          dispatch ai-scheduler.yml
        fi
        ;;
    esac
    ;;

  # -------------------------------------------------------------- "Request changes"
  pull_request_review)
    [[ "$(field .review.state)" == "changes_requested" ]] || exit 0
    [[ "$(field .pull_request.head.ref)" == ai/* ]] || exit 0
    [[ "$(field .review.user.type)" == "Bot" ]] && exit 0
    guard "$(field .review.user.login)"
    pr="$(field .pull_request.number)"
    labels_remove "$pr" ai:awaiting-approval
    dispatch ai-fix.yml "pr=$pr" "source=user" "feedback=review:$(field .review.id)"
    ;;

  # -------------------------------------------------------------- merged / closed
  pull_request)
    [[ "$(field .action)" == "closed" ]] || exit 0
    head_ref="$(field .pull_request.head.ref)"
    task="$(task_number_from_branch "$head_ref")"
    [[ -n "$task" ]] || exit 0
    pr="$(field .pull_request.number)"
    labels_remove "$pr" ai:awaiting-approval

    if [[ "$(field .pull_request.merged)" == "true" ]]; then
      labels_remove "$task" "${TASK_STATES[@]}"
      # "Closes #n" only works for the default branch; close explicitly to be sure.
      gh issue close "$task" --repo "$(repo)" --reason completed >/dev/null 2>&1 || true
      task_status "$task" "🎉 Merged in #$pr."
      parent="$(marker_value "$(issue_json "$task" | jq -r '.body // ""')" parent)"
      [[ -n "$parent" ]] && bash "$scripts/update-progress.sh" "$parent"
    else
      set_state "$task" ai:on-hold "${TASK_STATES[@]}"
      task_status "$task" "⏸️ Pull request #$pr was closed without merging. Comment \`/retry\` to try again."
      refresh_progress "$task"
    fi
    dispatch ai-scheduler.yml || true
    ;;

  *) log "event $event is not handled" ;;
esac
