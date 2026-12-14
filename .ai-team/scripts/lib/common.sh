#!/usr/bin/env bash
# Shared helpers for Claudemates scripts. Source it; do not execute it.
# Requires: bash 4+, git, gh (authenticated), jq.

set -euo pipefail

AI_TEAM_ROOT="${AI_TEAM_ROOT:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
AI_TEAM_OUT="${AI_TEAM_OUT:-$AI_TEAM_ROOT/.ai-team/out}"
mkdir -p "$AI_TEAM_OUT"

# shellcheck source=.ai-team/scripts/lib/config.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/config.sh"

# Every comment written by the scripts carries this marker, so the router never
# mistakes an agent comment for a user command.
AI_MARK="<!-- ai-team -->"

log()  { echo "[ai-team] $*" >&2; }
warn() { echo "[ai-team] WARNING: $*" >&2; }
die()  { echo "[ai-team] ERROR: $*" >&2; exit 1; }

require_tools() {
  local tool
  for tool in "$@"; do
    command -v "$tool" >/dev/null 2>&1 || die "missing required tool: $tool"
  done
}
require_tools git gh jq

# GitHub's API occasionally fails transiently (5xx, or an empty body: "unexpected end of JSON input").
# Retry calls that are safe to repeat; never retry creations or dispatches (they would duplicate),
# and never retry 4xx answers (they are final, e.g. 404 for a non-collaborator).
gh() {
  local out err rc attempt
  out="$(mktemp)"; err="$(mktemp)"
  for attempt in 1 2 3; do
    command gh "$@" >"$out" 2>"$err" && rc=0 || rc=$?
    if [[ $rc -eq 0 ]]; then
      cat "$out"; cat "$err" >&2; rm -f "$out" "$err"; return 0
    fi
    if [[ $attempt -eq 3 ]] || ! _gh_retryable "$err" "$@"; then
      cat "$out"; cat "$err" >&2; rm -f "$out" "$err"; return "$rc"
    fi
    echo "[ai-team] WARNING: gh $1 ${2:-} failed (attempt $attempt): $(head -c 200 "$err"); retrying" >&2
    sleep $((attempt * 3))
  done
}

_gh_retryable() {
  local err_file="$1"; shift
  local args=" $* "
  grep -qE 'HTTP 4[0-9]{2}' "$err_file" && return 1
  case "$args" in
    *" issue create "* | *" pr create "* | *" workflow run "*) return 1 ;;
  esac
  # POSTs that create comments, reviews or sub-issue links are not idempotent.
  if [[ "$args" =~ /(comments|reviews|sub_issues)\  ]] && [[ "$args" != *" PATCH "* ]] \
     && [[ "$args" =~ \ (-f|-F|--input)\  ]]; then
    return 1
  fi
  return 0
}

# Native jq.exe on Windows (Git Bash) writes CRLF line endings; --binary keeps LF.
case "$(uname -s)" in
  MINGW* | MSYS* | CYGWIN*) jq() { command jq --binary "$@"; } ;;
esac

in_ci() { [[ "${GITHUB_ACTIONS:-}" == "true" ]]; }

repo() {
  if [[ -z "${_AI_TEAM_REPO:-}" ]]; then
    _AI_TEAM_REPO="${GITHUB_REPOSITORY:-$(gh repo view --json nameWithOwner -q .nameWithOwner)}"
  fi
  printf '%s' "$_AI_TEAM_REPO"
}

base_branch() { cfg project.base_branch main; }

run_url() {
  if in_ci; then
    printf '%s/%s/actions/runs/%s' "${GITHUB_SERVER_URL:-https://github.com}" "$GITHUB_REPOSITORY" "$GITHUB_RUN_ID"
  else
    printf 'a local Claude Code session'
  fi
}

# ---------------------------------------------------------------- issues & labels

issue_json() { gh api "repos/$(repo)/issues/$1"; }

issue_has_label() {
  # issue_has_label <issue-json> <label>
  jq -e --arg l "$2" '[.labels[].name] | index($l) != null' <<<"$1" >/dev/null
}

is_pull_request() { jq -e '.pull_request != null' <<<"$1" >/dev/null; }

urlencode() { jq -rn --arg s "$1" '$s | @uri'; }

labels_add() {
  # labels_add <number> <label>...
  local number="$1"; shift
  [[ $# -gt 0 ]] || return 0
  local args=() label
  for label in "$@"; do args+=(-f "labels[]=$label"); done
  gh api -X POST "repos/$(repo)/issues/$number/labels" "${args[@]}" >/dev/null
}

labels_remove() {
  # labels_remove <number> <label>...  (missing labels are ignored)
  local number="$1"; shift
  local label
  for label in "$@"; do
    gh api -X DELETE "repos/$(repo)/issues/$number/labels/$(urlencode "$label")" >/dev/null 2>&1 || true
  done
}

set_state() {
  # set_state <number> <new-label> [labels-to-remove...]
  local number="$1" new="$2"; shift 2
  labels_remove "$number" "$@"
  labels_add "$number" "$new"
}

TASK_STATES=(ai:proposed ai:ready ai:in-progress ai:in-review ai:needs-input ai:on-hold ai:failed)
REQUIREMENT_STATES=(ai:analyzing ai:needs-input ai:planned ai:done ai:failed)

# ---------------------------------------------------------------- comments

comment() {
  # comment <number> <body-file>   (adds the ai-team marker)
  local number="$1" file="$2" tmp
  tmp="$(mktemp)"
  { cat "$file"; printf '\n\n%s\n' "$AI_MARK"; } >"$tmp"
  gh api "repos/$(repo)/issues/$number/comments" -F "body=@$tmp" --jq .id
  rm -f "$tmp"
}

comment_text() {
  # comment_text <number> <markdown>
  local tmp
  tmp="$(mktemp)"
  printf '%s\n' "$2" >"$tmp"
  comment "$1" "$tmp" >/dev/null
  rm -f "$tmp"
}

upsert_comment() {
  # upsert_comment <number> <id> <body-file>
  # Keeps exactly one comment per <id> on the issue/PR and updates it in place.
  local number="$1" id="$2" file="$3" tmp existing
  local marker="<!-- ai-team:$id -->"
  tmp="$(mktemp)"
  { cat "$file"; printf '\n\n%s\n%s\n' "$AI_MARK" "$marker"; } >"$tmp"
  existing="$(gh api --paginate "repos/$(repo)/issues/$number/comments" \
    --jq ".[] | select(.body | contains(\"$marker\")) | .id" | head -n1)"
  if [[ -n "$existing" ]]; then
    gh api -X PATCH "repos/$(repo)/issues/comments/$existing" -F "body=@$tmp" >/dev/null
  else
    gh api "repos/$(repo)/issues/$number/comments" -F "body=@$tmp" >/dev/null
  fi
  rm -f "$tmp"
}

count_comments_with() {
  # count_comments_with <number> <marker-id>
  gh api --paginate "repos/$(repo)/issues/$1/comments" \
    --jq "[.[] | select(.body | contains(\"<!-- ai-team:$2 -->\"))] | length" \
    | awk '{ s += $1 } END { print s + 0 }'
}

task_status() {
  # task_status <task-number> <markdown line>  -> one live status comment per task
  local tmp
  tmp="$(mktemp)"
  printf '**Claudemates status:** %s\n\n_Updated %s_\n' "$2" "$(date -u '+%Y-%m-%d %H:%M UTC')" >"$tmp"
  upsert_comment "$1" "task-status" "$tmp"
  rm -f "$tmp"
}

# ---------------------------------------------------------------- task <-> requirement links

marker_value() {
  # marker_value <text> <name>  -> value of <!-- ai-team:<name>=<value> -->
  grep -o "ai-team:$2=[0-9,]*" <<<"$1" | head -n1 | cut -d= -f2 || true
}

all_tasks_json() {
  gh issue list --repo "$(repo)" --label ai:task --state all --limit 1000 \
    --json number,title,state,labels,body,createdAt
}

children_json() {
  # children_json <requirement-number>  -> JSON array of its tasks, oldest first
  all_tasks_json | jq --arg m "ai-team:parent=$1" \
    '[.[] | select(.body | contains($m))] | sort_by(.number)'
}

link_sub_issue() {
  # Best effort: shows the task as a sub-issue of the requirement in the GitHub UI.
  local parent="$1" child="$2" child_id
  child_id="$(gh api "repos/$(repo)/issues/$child" --jq .id)"
  gh api -X POST "repos/$(repo)/issues/$parent/sub_issues" -F "sub_issue_id=$child_id" >/dev/null 2>&1 \
    || warn "could not link #$child as a sub-issue of #$parent (feature unavailable?)"
}

refresh_progress() {
  # refresh_progress <task-number>  -> updates the progress comment of the task's requirement.
  # Best effort: a failed refresh never breaks the calling step.
  local parent
  parent="$(marker_value "$(issue_json "$1" | jq -r '.body // ""')" parent)"
  [[ -n "$parent" ]] || return 0
  bash "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/update-progress.sh" "$parent" \
    || warn "could not refresh progress of #$parent"
}

task_number_from_branch() {
  # ai/<number>-slug -> number
  sed -n 's#^ai/\([0-9][0-9]*\).*#\1#p' <<<"$1"
}

slugify() {
  tr '[:upper:]' '[:lower:]' <<<"$1" | sed -e 's/[^a-z0-9]\{1,\}/-/g' -e 's/^-//' -e 's/-$//' | cut -c1-40 | sed 's/-$//'
}

# ---------------------------------------------------------------- permissions & dispatch

is_collaborator() {
  # Only people with write access may drive the agents.
  local permission
  permission="$(gh api "repos/$(repo)/collaborators/$1/permission" --jq .permission 2>/dev/null || echo none)"
  [[ "$permission" == "admin" || "$permission" == "maintain" || "$permission" == "write" ]]
}

dispatch() {
  # dispatch <workflow-file> [key=value...]
  local workflow="$1"; shift
  if ! cfg_true ci.enabled true; then
    log "ci.enabled is false: not starting $workflow"
    return 0
  fi
  local args=() pair
  for pair in "$@"; do args+=(-f "$pair"); done
  if gh workflow run "$workflow" --repo "$(repo)" --ref "$(base_branch)" "${args[@]}"; then
    log "started $workflow $*"
  else
    warn "could not start $workflow (is it pushed to $(base_branch)?)"
    return 1
  fi
}

# ---------------------------------------------------------------- git

git_remote() {
  # Runs a git command that talks to GitHub. In CI the checkout keeps no credentials
  # (so the agent never sees a token); the token is passed per command instead.
  if in_ci && [[ -n "${GH_TOKEN:-}" ]]; then
    local auth
    auth="$(printf 'x-access-token:%s' "$GH_TOKEN" | base64 | tr -d '\n')"
    git -c "http.https://github.com/.extraheader=AUTHORIZATION: basic $auth" "$@"
  else
    git "$@"
  fi
}

setup_git_identity() {
  if in_ci; then
    git config user.name "claudemates[bot]"
    git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
  fi
}

commit_all() {
  # commit_all <message>  -> commits every change except protected paths; returns 1 when nothing changed
  local message="$1"
  git add -A
  # Agents never change Claudemates itself (its scripts run with repository tokens).
  local protected
  for protected in .ai-team .github/actions/ai-team-toolchain; do
    if ! git diff --cached --quiet -- "$protected" 2>/dev/null; then
      warn "dropping agent changes in $protected (edit it yourself if needed)"
      drop_staged_path "$protected"
    fi
  done
  # GITHUB_TOKEN cannot push workflow changes; drop them unless a personal token is configured.
  if in_ci && [[ "${AI_TEAM_HAS_PAT:-false}" != "true" ]] \
     && ! git diff --cached --quiet -- .github/workflows 2>/dev/null; then
    warn "dropping changes in .github/workflows (needs the AI_TEAM_TOKEN secret)"
    drop_staged_path .github/workflows
    DROPPED_WORKFLOW_CHANGES=true
  fi
  git diff --cached --quiet && return 1
  git commit -q -m "$message"
}

drop_staged_path() {
  git reset -q -- "$1"
  git checkout -q -- "$1" 2>/dev/null || true
  git clean -fdq -- "$1"
}

# ---------------------------------------------------------------- results

require_result() {
  # require_result <json-file> <jq-filter-that-must-be-true>
  local file="$1" filter="$2"
  [[ -s "$file" ]] || die "agent did not write its result file: $file"
  jq -e "$filter" "$file" >/dev/null || die "result file $file does not match the expected schema ($filter)"
}

md_list() {
  # md_list <json-file> <jq-path-to-string-array> [prefix]
  # A single string instead of an array becomes one item.
  jq -r --arg p "${3:--}" "($2 // []) | (if type == \"array\" then .[] else . end) | \"\(\$p) \(.)\"" "$1"
}

result_problems() {
  # result_problems <json-file> <schema-file>  -> one line per mismatch, nothing when the file fits.
  # Checks type, enum, required and items, which is all the Claudemates schemas use.
  local file="$1" schema="$2"
  if ! jq -e . "$file" >/dev/null 2>&1; then
    echo "the file is not valid JSON"
    return 0
  fi
  jq -r --slurpfile schema "$schema" '
    def is($t): if $t == "integer" then type == "number" and . == floor else type == $t end;
    def at($p; $k): if $p == "" then "\($k)" else "\($p).\($k)" end;
    def check($s; $p):
      if ($s.type | type) == "string" and (is($s.type) | not) then
        "`\(if $p == "" then "(root)" else $p end)` must be \($s.type), found \(type)"
      else
        (if $s.enum and (. as $v | $s.enum | any(.[]; . == $v) | not) then
           "`\($p)` must be one of \($s.enum | map(tojson) | join(", ")), found \(tojson)" else empty end),
        (if type == "object" and $s.properties then
           (. as $o | ($s.required // [])[] | select($o[.] == null) | "`\(at($p; .))` is required"),
           (to_entries[] | .key as $k | select($s.properties[$k] != null)
             | .value | check($s.properties[$k]; at($p; $k)))
         else empty end),
        (if type == "array" and $s.items then
           to_entries[] | .key as $i | .value | check($s.items; "\($p)[\($i)]")
         else empty end)
      end;
    check($schema[0]; "")' "$file"
}

# ---------------------------------------------------------------- verbosity & delivery

verbosity_of() {
  # verbosity_of <po|dev|review>  -> brief | normal | detailed | exhaustive
  local level
  level="$(cfg "$1.verbosity" "$(cfg reports.verbosity normal)")"
  case "$level" in
    brief | normal | detailed | exhaustive) printf '%s' "$level" ;;
    *) warn "unknown verbosity '$level' for $1 (use brief, normal, detailed or exhaustive); using normal"
       printf 'normal' ;;
  esac
}

verbosity_rank() {
  case "$1" in brief) echo 0 ;; normal) echo 1 ;; detailed) echo 2 ;; *) echo 3 ;; esac
}

requirement_single_pr() {
  # requirement_single_pr <issue-json>
  # True when the requirement must be delivered as one task and one pull request:
  # backlog.single_pr, the label ai:single-pr, or the checked box in the Requirement form.
  cfg_true backlog.single_pr false && return 0
  issue_has_label "$1" ai:single-pr && return 0
  jq -r '.body // ""' <<<"$1" | grep -qiE '^[[:space:]]*- \[x\][[:space:]]+deliver this as a single pull request'
}
