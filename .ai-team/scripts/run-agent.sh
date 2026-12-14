#!/usr/bin/env bash
# Runs one Claudemates agent headless with Claude Code (used in CI).
# Usage: run-agent.sh <po|dev|review> <mode> <context-file>
#   po:     mode = analyze | revise | answer
#   dev:    mode = implement | fix
#   review: mode = review
# Env: CLAUDE_CODE_OAUTH_TOKEN (required). Any GitHub token is removed before Claude starts.
source "$(dirname "$0")/lib/common.sh"

role="${1:?role required}"
mode="${2:?mode required}"
context="${3:?context file required}"

[[ -n "${CLAUDE_CODE_OAUTH_TOKEN:-}" ]] || die "secret CLAUDE_CODE_OAUTH_TOKEN is not set. Run 'claude setup-token' and add it with: gh secret set CLAUDE_CODE_OAUTH_TOKEN"

base="$(base_branch)"
branch="$(git rev-parse --abbrev-ref HEAD)"

case "$role" in
  po)
    agent="product-owner"; result="po-result"; turns="$(cfg po.max_turns 40)"
    allowed="Read,Glob,Grep,Write,Bash(git log:*),Bash(git ls-files:*),Bash(ls:*)"
    disallowed="Edit,MultiEdit,WebFetch,WebSearch"
    extra="Do not modify any file except the result file."
    ;;
  dev)
    agent="developer"; result="dev-result"; turns="$(cfg dev.max_turns 80)"
    allowed="Bash,Read,Write,Edit,MultiEdit,Glob,Grep,TodoWrite,WebFetch,WebSearch"
    disallowed="Bash(git push:*),Bash(git switch:*),Bash(git checkout:*),Bash(git rebase:*),Bash(git remote:*),Bash(gh:*)"
    extra="You are on branch $branch. Do not switch branches, commit or push: the pipeline does that."
    ;;
  review)
    agent="reviewer"; result="review-result"; turns="$(cfg review.max_turns 40)"
    allowed="Read,Glob,Grep,Write,Bash(git diff:*),Bash(git log:*),Bash(git show:*)"
    disallowed="Edit,MultiEdit,WebFetch,WebSearch"
    extra="Review the changes with: git diff origin/$base...HEAD. Do not modify any file except the result file."
    ;;
  *) die "unknown role: $role" ;;
esac

result_file=".ai-team/out/$result.json"
rm -f "$AI_TEAM_ROOT/$result_file"

prompt="You are the $agent agent of this repository's Claudemates team.
Follow the role definition in .claude/agents/$agent.md exactly.
Mode: $mode
Context file: $context
$extra
When you are done, write your result as JSON to $result_file, matching .ai-team/schemas/$result.schema.json.
Before you finish, read the schema again and check that every field has its type (for example, tests is an object, not a string)."

if ! command -v claude >/dev/null 2>&1; then
  log "installing Claude Code"
  npm install --global --no-fund --no-audit "@anthropic-ai/claude-code@$(cfg claude.cli_version latest)" >&2
fi

args=(-p "$prompt" --max-turns "$turns" --permission-mode acceptEdits
      --allowedTools "$allowed" --disallowedTools "$disallowed" --output-format json)
# Per-role model (po.model, dev.model, review.model), falling back to claude.model.
model="$(cfg "$role.model" "$(cfg claude.model)")"
[[ -n "$model" ]] && args+=(--model "$model")
log "running $agent ($mode) with model: ${model:-Claude Code default}, max turns: $turns"

run_log="$AI_TEAM_OUT/$role-run.json"
set +e
# No GitHub tokens for the agent. No API keys either: Claude Code would prefer them over the
# subscription token and bill API usage separately.
env -u GH_TOKEN -u GITHUB_TOKEN -u AI_TEAM_TOKEN -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN \
  claude "${args[@]}" >"$run_log"
code=$?
set -e

# One correction round when the result file does not match its schema, while the agent's session
# still has the context to fix it. The finish scripts tolerate common mistakes, but not every one.
problems=""
if [[ "$code" -eq 0 && -s "$AI_TEAM_ROOT/$result_file" ]]; then
  problems="$(result_problems "$AI_TEAM_ROOT/$result_file" "$AI_TEAM_ROOT/.ai-team/schemas/$result.schema.json" | head -n 20)"
fi
session="$(jq -r '.session_id // empty' "$run_log" 2>/dev/null || true)"
if [[ -n "$problems" && -n "$session" ]]; then
  log "result file does not match its schema, asking the agent to correct it:"$'\n'"$problems"
  fix_args=(-p "Your result file $result_file does not match .ai-team/schemas/$result.schema.json:
$problems
Rewrite only $result_file so that it matches the schema. Keep its content; change only the shape. Do not change any other file."
            --resume "$session" --max-turns 5 --permission-mode acceptEdits
            --allowedTools "Read,Write,Edit" --disallowedTools "$disallowed" --output-format json)
  [[ -n "$model" ]] && fix_args+=(--model "$model")
  env -u GH_TOKEN -u GITHUB_TOKEN -u AI_TEAM_TOKEN -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN \
    claude "${fix_args[@]}" >"$AI_TEAM_OUT/$role-schema-fix-run.json" \
    || log "the correction round failed; the finish script will use the result as it is"
elif [[ -n "$problems" ]]; then
  log "result file does not match its schema (no session to resume):"$'\n'"$problems"
fi

if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  {
    echo "### $agent ($mode) · model: ${model:-default}"
    jq -r '"Turns: \(.num_turns // "?") · result: \(.subtype // "?") · tokens in/out: \(
      (.usage.input_tokens // 0) + (.usage.cache_read_input_tokens // 0) + (.usage.cache_creation_input_tokens // 0)
      )/\(.usage.output_tokens // "?")\n\n\(.result // "")"' "$run_log" 2>/dev/null \
      || head -c 4000 "$run_log"
  } >>"$GITHUB_STEP_SUMMARY"
fi
exit "$code"
