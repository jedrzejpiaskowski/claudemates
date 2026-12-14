#!/usr/bin/env bash
# Tests for the Claudemates scripts. Uses a fake `gh` (tests/stubs/gh); needs bash, git and jq.
# Usage: bash tests/run.sh
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
S="$ROOT/.ai-team/scripts"
export PATH="$ROOT/tests/stubs:$PATH"
export GITHUB_REPOSITORY="o/r"
export AI_TEAM_ROOT="$ROOT"
unset GITHUB_ACTIONS GH_TOKEN
case "$(uname -s)" in MINGW* | MSYS* | CYGWIN*) jq() { command jq --binary "$@"; } ;; esac

passed=0; failed=0
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# ------------------------------------------------------------------ helpers
setup() {
  # setup <test name>: fresh fixtures, log and output dir
  CURRENT="$1"
  export STUB_DIR="$WORK/$1"; mkdir -p "$STUB_DIR"
  export GH_LOG="$STUB_DIR/gh.log"; : >"$GH_LOG"
  export AI_TEAM_OUT="$STUB_DIR/out"
  export AI_TEAM_CONFIG="$ROOT/.ai-team/config.yml"
  export STUB_COLLABORATORS="alice"
}
ok()   { passed=$((passed + 1)); printf '  \033[32m✓\033[0m %s\n' "$CURRENT: $1"; }
fail() { failed=$((failed + 1)); printf '  \033[31m✗\033[0m %s\n' "$CURRENT: $1"; }
expect_log()    { grep -qF -- "$1" "$GH_LOG" && ok "$2" || { fail "$2 (missing: $1)"; sed 's/^/      /' "$GH_LOG"; }; }
expect_no_log() { grep -qF -- "$1" "$GH_LOG" && { fail "$2 (unexpected: $1)"; sed 's/^/      /' "$GH_LOG"; } || ok "$2"; }
expect_eq()     { [[ "$1" == "$2" ]] && ok "$3" || fail "$3 (expected '$2', got '$1')"; }

issue() {
  # issue <number> <labels-csv> [body] [title]  -> fixture issue-<n>.json
  jq -n --argjson n "$1" --arg l "$2" --arg b "${3:-}" --arg t "${4:-Issue $1}" \
    '{number: $n, title: $t, state: "open", body: $b, user: {login: "alice"},
      labels: ($l | split(",") | map(select(. != "") | {name: .}))}' >"$STUB_DIR/issue-$1.json"
}
task() {
  # task <number> <OPEN|CLOSED> <labels-csv> [body]  -> one entry for tasks.json
  jq -n --argjson n "$1" --arg s "$2" --arg l "$3" --arg b "${4:-}" \
    '{number: $n, title: "Task \($n)", state: $s, body: $b, createdAt: "2026-01-01T00:00:00Z",
      labels: ($l | split(",") | map({name: .}))}'
}
tasks() { jq -s . >"$STUB_DIR/tasks.json"; }
event() { jq -n "$1" >"$STUB_DIR/event.json"; echo "$STUB_DIR/event.json"; }

# ------------------------------------------------------------------ config reader
echo "config"
setup config
source "$S/lib/config.sh"
cat >"$STUB_DIR/c.yml" <<'EOF'
# comment
project:
  description: "Shop: fast # and cheap"
  type: web   # inline comment
commands:
  test: 'npm test'
  lint: ""
review:
  enabled: false
deploy:
  preview:
    enabled: true
EOF
export AI_TEAM_CONFIG="$STUB_DIR/c.yml"
expect_eq "$(cfg project.description)" "Shop: fast # and cheap" "double-quoted value with : and #"
expect_eq "$(cfg project.type)" "web" "inline comment stripped"
expect_eq "$(cfg commands.test)" "npm test" "single-quoted value"
expect_eq "$(cfg commands.lint fallback)" "fallback" "empty value uses default"
expect_eq "$(cfg missing.key dflt)" "dflt" "missing key uses default"
expect_eq "$(cfg deploy.preview.enabled)" "true" "third level"
cfg_true review.enabled true && fail "cfg_true false value" || ok "cfg_true on false"
expect_eq "$(AI_TEAM_CONFIG="$ROOT/.ai-team/config.yml" cfg dev.max_parallel)" "1" "shipped config readable"

# ------------------------------------------------------------------ router
echo "router"
setup label-requirement
issue 5 "ai:requirement"
bash "$S/route-event.sh" issues "$(event '{action:"labeled", label:{name:"ai:requirement"}, sender:{login:"alice"}, issue:{number:5}}')" 2>/dev/null
expect_log "workflow run ai-po.yml" "requirement label starts the Product Owner"
expect_log "issue=5" "with the issue number"

setup label-outsider
bash "$S/route-event.sh" issues "$(event '{action:"labeled", label:{name:"ai:requirement"}, sender:{login:"mallory"}, issue:{number:5}}')" 2>/dev/null
expect_no_log "workflow run" "outsiders are ignored"

setup agent-comment
bash "$S/route-event.sh" issue_comment "$(event '{action:"created", comment:{id:1, body:"/approve\n<!-- ai-team -->", user:{login:"alice", type:"User"}}, issue:{number:5, labels:[]}}')" 2>/dev/null
expect_no_log "workflow run" "agent comments are never commands"

setup approve
issue 5 "ai:requirement,ai:planned"
issue 11 "ai:task,ai:proposed" "<!-- ai-team:parent=5 -->"
{ task 11 OPEN "ai:task,ai:proposed" "<!-- ai-team:parent=5 -->"
  task 12 OPEN "ai:task,ai:proposed" "<!-- ai-team:parent=6 -->"; } | tasks
bash "$S/route-event.sh" issue_comment "$(event '{action:"created", comment:{id:1, body:"/approve", user:{login:"alice", type:"User"}}, issue:{number:5, labels:[{name:"ai:requirement"}]}}')" 2>/dev/null
expect_log "repos/o/r/issues/11/labels -f labels\[\]=ai:ready" "child task becomes ready"
expect_no_log "issues/12/labels -f" "other requirement's task untouched"
expect_log "workflow run ai-scheduler.yml" "scheduler started"
grep -q 'Progress:' "$STUB_DIR/bodies.log" && ok "progress comment refreshed on approve" || fail "progress comment refreshed on approve"

setup fix-comment
issue 20 "" "" "feat: x"
echo '{"headRefName":"ai/11-login"}' >"$STUB_DIR/pr-20.json"
bash "$S/route-event.sh" issue_comment "$(event '{action:"created", comment:{id:42, body:"/fix rename the button", user:{login:"alice", type:"User"}}, issue:{number:20, labels:[], pull_request:{url:"x"}}}')" 2>/dev/null
expect_log "workflow run ai-fix.yml" "/fix starts the Developer fix"
expect_log "feedback=comment:42" "with the comment id"

setup answer
issue 5 "ai:requirement,ai:needs-input"
bash "$S/route-event.sh" issue_comment "$(event '{action:"created", comment:{id:3, body:"Use SQLite please", user:{login:"alice", type:"User"}}, issue:{number:5, labels:[{name:"ai:requirement"},{name:"ai:needs-input"}]}}')" 2>/dev/null
expect_log "mode=answer" "a plain reply re-runs the Product Owner"

setup chatter
bash "$S/route-event.sh" issue_comment "$(event '{action:"created", comment:{id:3, body:"just a note", user:{login:"alice", type:"User"}}, issue:{number:5, labels:[{name:"ai:requirement"}]}}')" 2>/dev/null
expect_no_log "workflow run" "plain comments without needs-input are ignored"

setup review-changes
bash "$S/route-event.sh" pull_request_review "$(event '{review:{id:9, state:"changes_requested", user:{login:"alice", type:"User"}}, pull_request:{number:20, head:{ref:"ai/11-login"}}}')" 2>/dev/null
expect_log "feedback=review:9" "Request changes starts a fix"

setup merged
issue 11 "ai:task,ai:in-review" "<!-- ai-team:parent=5 -->"
issue 5 "ai:requirement,ai:planned"
task 11 CLOSED "ai:task" "<!-- ai-team:parent=5 -->" | tasks
bash "$S/route-event.sh" pull_request "$(event '{action:"closed", pull_request:{number:20, merged:true, head:{ref:"ai/11-login"}}}')" 2>/dev/null
expect_log "gh issue close 11" "task closed on merge"
expect_log "gh issue close 5" "requirement closed when all tasks are done"
expect_log "workflow run ai-scheduler.yml" "next task scheduled"

# ------------------------------------------------------------------ scheduler
echo "scheduler"
setup schedule
{ task 30 OPEN "ai:task,ai:ready" "<!-- ai-team:depends=29 -->"
  task 31 OPEN "ai:task,ai:ready" ""
  task 29 OPEN "ai:task,ai:proposed" ""; } | tasks
bash "$S/schedule.sh" 2>/dev/null
expect_log "issue=31" "picks the first task whose dependencies are closed"
expect_no_log "issue=30" "skips a task with an open dependency"

setup schedule-busy
{ task 40 OPEN "ai:task,ai:in-review" ""
  task 41 OPEN "ai:task,ai:ready" ""; } | tasks
bash "$S/schedule.sh" 2>/dev/null
expect_no_log "workflow run ai-dev.yml" "waits while a task is in review (max_parallel 1)"

# ------------------------------------------------------------------ backlog
echo "backlog"
setup plan
issue 5 "ai:requirement,ai:analyzing"
cat >"$STUB_DIR/po.json" <<'EOF'
{"status":"planned","summary":"Login feature.","tasks":[
  {"key":"T1","title":"Add registration","description":"Users table.","acceptance_criteria":["Can register"]},
  {"key":"T2","title":"Add login","description":"Form.","acceptance_criteria":["Can log in"],"depends_on":["T1"]}]}
EOF
bash "$S/apply-backlog.sh" 5 "$STUB_DIR/po.json" 2>/dev/null
expect_log "--title Add\ registration" "creates the first task"
expect_log "--label ai:proposed" "tasks wait for approval by default"
expect_log "issues/5/labels -f labels\[\]=ai:planned" "requirement marked planned"
grep -q 'ai-team:parent=5' "$STUB_DIR/bodies.log" && ok "task body links the requirement" || fail "task body links the requirement"
grep -q 'ai-team:depends=100' "$STUB_DIR/bodies.log" && ok "dependency key resolved to issue number" || fail "dependency key resolved to issue number"
grep -q -- '- \[ \] Can log in' "$STUB_DIR/bodies.log" && ok "acceptance criteria as checklist" || fail "acceptance criteria as checklist"

setup questions
issue 5 "ai:requirement,ai:analyzing"
echo '{"status":"needs_input","summary":"Unclear.","questions":["Which DB? (default: SQLite)"]}' >"$STUB_DIR/po.json"
bash "$S/apply-backlog.sh" 5 "$STUB_DIR/po.json" 2>/dev/null
expect_log "issues/5/labels -f labels\[\]=ai:needs-input" "questions set ai:needs-input"
expect_no_log "issue create" "no tasks created"

setup bad-result
echo '{"status":"oops"}' >"$STUB_DIR/po.json"
bash "$S/apply-backlog.sh" 5 "$STUB_DIR/po.json" 2>/dev/null && fail "invalid result rejected" || ok "invalid result rejected"

# ------------------------------------------------------------------ developer: finish-task
echo "developer"
setup finish-task
issue 11 "ai:task,ai:in-progress" "<!-- ai-team:parent=5 -->" "Add login"
git init -q --bare "$STUB_DIR/origin.git"
git clone -q "$STUB_DIR/origin.git" "$STUB_DIR/repo" 2>/dev/null
(
  cd "$STUB_DIR/repo"
  git config user.name test; git config user.email test@example.com
  mkdir -p .ai-team && echo "rules" >.ai-team/team-rules.md && echo "hello" >app.txt
  git add -A && git commit -qm init && git branch -M main && git push -q origin main
  git checkout -qb ai/11-add-login
  echo "login" >>app.txt
  echo "hacked" >.ai-team/team-rules.md
  cat >"$STUB_DIR/dev.json" <<'EOF'
{"status":"done","pr_title":"feat: add login","summary":"Users can log in.",
 "changes":["`app.txt`: login"],"tests":{"commands":["make test"],"passed":true},
 "acceptance_criteria":[{"criterion":"Can log in","met":true,"evidence":"test_login"}]}
EOF
  AI_TEAM_ROOT="$STUB_DIR/repo" bash "$S/finish-task.sh" 11 "$STUB_DIR/dev.json" 2>/dev/null
)
expect_log "gh pr create --repo o/r --base main --head ai/11-add-login --title feat:\ add\ login" "opens the pull request"
grep -q 'Closes #11' "$STUB_DIR/bodies.log" && ok "PR body closes the task" || fail "PR body closes the task"
grep -q '| ✅ | Can log in | test_login |' "$STUB_DIR/bodies.log" && ok "acceptance criteria table" || fail "acceptance criteria table"
pushed="$(git -C "$STUB_DIR/origin.git" log --format=%s -1 ai/11-add-login 2>/dev/null)"
expect_eq "$pushed" "feat: add login" "branch pushed with the PR title as commit message"
protected_file="$(cd "$STUB_DIR/origin.git" && MSYS_NO_PATHCONV=1 git show ai/11-add-login:.ai-team/team-rules.md 2>/dev/null)"
expect_eq "$protected_file" "rules" "agent changes to .ai-team/ are dropped"
expect_log "issues/11/labels -f labels\[\]=ai:in-review" "task moves to in-review"
expect_log "workflow run ai-review.yml" "AI review started (review.enabled default)"

setup finish-blocked
issue 11 "ai:task,ai:in-progress" "" "Add login"
git init -q --bare "$STUB_DIR/origin.git"
git clone -q "$STUB_DIR/origin.git" "$STUB_DIR/repo" 2>/dev/null
(
  cd "$STUB_DIR/repo"
  git config user.name test; git config user.email test@example.com
  echo "hello" >app.txt && git add -A && git commit -qm init && git branch -M main && git push -q origin main
  git checkout -qb ai/11-add-login
  echo '{"status":"blocked","summary":"Need a decision.","questions":["Which provider? (default: email)"]}' >"$STUB_DIR/dev.json"
  AI_TEAM_ROOT="$STUB_DIR/repo" bash "$S/finish-task.sh" 11 "$STUB_DIR/dev.json" 2>/dev/null
)
expect_no_log "pr create" "no PR when blocked"
expect_log "issues/11/labels -f labels\[\]=ai:needs-input" "task waits for input"
grep -q 'Which provider' "$STUB_DIR/bodies.log" && ok "questions posted" || fail "questions posted"

dev_repo() {
  # dev_repo <branch>: origin + clone in $STUB_DIR with one commit on main and the branch checked out
  git init -q --bare "$STUB_DIR/origin.git"
  git clone -q "$STUB_DIR/origin.git" "$STUB_DIR/repo" 2>/dev/null
  (
    cd "$STUB_DIR/repo"
    git config user.name test; git config user.email test@example.com
    echo "hello" >app.txt && git add -A && git commit -qm init && git branch -M main && git push -q origin main
    git checkout -qb "$1" && echo "change" >>app.txt
  )
}

setup finish-tests-string
issue 11 "ai:task,ai:in-progress" "" "Add login"
dev_repo ai/11-add-login
cat >"$STUB_DIR/dev.json" <<'EOF'
{"status":"done","pr_title":"feat: add login","summary":"Users can log in.","changes":"one string",
 "tests":"Lint, typecheck, tests and build all pass.",
 "acceptance_criteria":[{"criterion":"Can log in","met":true}]}
EOF
(cd "$STUB_DIR/repo" && AI_TEAM_ROOT="$STUB_DIR/repo" bash "$S/finish-task.sh" 11 "$STUB_DIR/dev.json" 2>/dev/null) \
  && ok "tests written as a string does not stop the step" || fail "tests written as a string does not stop the step"
expect_log "gh pr create" "the pull request is still opened"
grep -q 'build all pass' "$STUB_DIR/bodies.log" && ok "the tests string is printed under Tests" || fail "the tests string is printed under Tests"
grep -q '^- one string' "$STUB_DIR/bodies.log" && ok "changes written as a string become one item" || fail "changes written as a string become one item"

setup finish-fix-tests-string
dev_repo ai/11-add-login
echo '{"headRefName":"ai/11-add-login"}' >"$STUB_DIR/pr-20.json"
echo '{"status":"done","summary":"Fixed.","addressed":["the typo"],"tests":"All green."}' >"$STUB_DIR/dev.json"
(cd "$STUB_DIR/repo" && AI_TEAM_ROOT="$STUB_DIR/repo" bash "$S/finish-fix.sh" 20 "$STUB_DIR/dev.json" 2>/dev/null) \
  && ok "fix: tests written as a string does not stop the step" || fail "fix: tests written as a string does not stop the step"
grep -q 'Tests: All green.' "$STUB_DIR/bodies.log" && ok "fix: the tests string is reported" || fail "fix: the tests string is reported"

setup result-problems
source "$S/lib/common.sh"
schema="$ROOT/.ai-team/schemas/dev-result.schema.json"
echo '{"status":"done","summary":"s","tests":{"commands":["make"],"passed":true}}' >"$STUB_DIR/ok.json"
expect_eq "$(result_problems "$STUB_DIR/ok.json" "$schema")" "" "a valid result has no problems"
echo '{"status":"finished","tests":"all pass","acceptance_criteria":[{"criterion":"c","met":"yes"}]}' >"$STUB_DIR/bad.json"
problems="$(result_problems "$STUB_DIR/bad.json" "$schema")"
grep -qF '`tests` must be object, found string' <<<"$problems" && ok "tests as a string is reported" || fail "tests as a string is reported ($problems)"
grep -qF '`summary` is required' <<<"$problems" && ok "missing required field is reported" || fail "missing required field is reported"
grep -qF '`status` must be one of' <<<"$problems" && ok "enum mismatch is reported" || fail "enum mismatch is reported"
grep -qF '`acceptance_criteria[0].met` must be boolean' <<<"$problems" && ok "nested item type is reported" || fail "nested item type is reported"
echo 'not json' >"$STUB_DIR/broken.json"
expect_eq "$(result_problems "$STUB_DIR/broken.json" "$schema")" "the file is not valid JSON" "invalid JSON is reported"

setup failure-auth
issue 11 "ai:task,ai:in-progress" "" "Add login"
mkdir -p "$AI_TEAM_OUT"
echo '{"type":"result","subtype":"success","is_error":true,"result":"Failed to authenticate. API Error: 401 Invalid bearer token"}' >"$AI_TEAM_OUT/dev-run.json"
bash "$S/report-failure.sh" 11 dev 2>/dev/null
grep -q 'Invalid bearer token' "$STUB_DIR/bodies.log" && ok "auth error message is reported" || fail "auth error message is reported"
grep -qF '`success`' "$STUB_DIR/bodies.log" && fail "no 'Reason: success'" || ok "no 'Reason: success'"

setup failure-fix-run-log
echo '{"headRefName":"ai/11-add-login"}' >"$STUB_DIR/pr-20.json"
mkdir -p "$AI_TEAM_OUT"
echo '{"type":"result","subtype":"error_max_turns","is_error":false}' >"$AI_TEAM_OUT/dev-run.json"
bash "$S/report-failure.sh" 20 fix 2>/dev/null
grep -qF '`error_max_turns`' "$STUB_DIR/bodies.log" && ok "fix mode reads the Developer run log" || fail "fix mode reads the Developer run log"

# ------------------------------------------------------------------ reviewer: post-review
echo "reviewer"
setup review-request-changes
echo '{"headRefName":"ai/11-add-login"}' >"$STUB_DIR/pr-20.json"
echo '{"verdict":"request_changes","summary":"Missing test.","comments":[{"path":"a.js","line":3,"severity":"blocking","body":"Add a test"}]}' >"$STUB_DIR/r.json"
bash "$S/post-review.sh" 20 "$STUB_DIR/r.json" 2>/dev/null
expect_log "repos/o/r/pulls/20/reviews --input" "review posted"
expect_log "feedback=review:777" "changes go back to the Developer automatically"

setup review-limit
echo '{"headRefName":"ai/11-add-login"}' >"$STUB_DIR/pr-20.json"
printf '[{"id":1,"body":"<!-- ai-team:auto-fix -->"},{"id":2,"body":"<!-- ai-team:auto-fix -->"}]' >"$STUB_DIR/comments-20.json"
echo '{"verdict":"request_changes","summary":"Still missing."}' >"$STUB_DIR/r.json"
bash "$S/post-review.sh" 20 "$STUB_DIR/r.json" 2>/dev/null
expect_no_log "workflow run ai-fix.yml" "stops after review.max_auto_fixes rounds"
expect_log "labels\[\]=ai:awaiting-approval" "hands the PR to the user"

setup review-approve
echo '{"headRefName":"ai/11-add-login"}' >"$STUB_DIR/pr-20.json"
echo '{"verdict":"approve","summary":"Good."}' >"$STUB_DIR/r.json"
bash "$S/post-review.sh" 20 "$STUB_DIR/r.json" 2>/dev/null
expect_log "issues/20/labels -f labels\[\]=ai:awaiting-approval" "approved PR waits for the user"
grep -q 'Ready for your review' "$STUB_DIR/bodies.log" && ok "ready comment posted" || fail "ready comment posted"

# ------------------------------------------------------------------ verbosity
echo "verbosity"
setup verbosity
source "$S/lib/common.sh"
expect_eq "$(verbosity_of dev)" "normal" "default verbosity is normal"
printf 'reports:\n  verbosity: detailed\nreview:\n  verbosity: brief\n' >"$STUB_DIR/v.yml"
expect_eq "$(AI_TEAM_CONFIG="$STUB_DIR/v.yml" verbosity_of dev)" "detailed" "reports.verbosity applies to all roles"
expect_eq "$(AI_TEAM_CONFIG="$STUB_DIR/v.yml" verbosity_of review)" "brief" "role verbosity overrides the global one"
printf 'reports:\n  verbosity: loud\n' >"$STUB_DIR/v.yml"
expect_eq "$(AI_TEAM_CONFIG="$STUB_DIR/v.yml" verbosity_of po 2>/dev/null)" "normal" "unknown verbosity falls back to normal"
issue 11 "ai:task,ai:in-progress" "" "Add login"
ctx="$(bash "$S/build-context.sh" dev 11 2>"$STUB_DIR/ctx.err")"
grep -q 'Verbosity: normal' "$ctx" && ok "context tells the agent its verbosity" || fail "context tells the agent its verbosity"
grep -qF -- '- `summary`: 2-3 sentences' "$ctx" && ok "field names are kept in the verbosity text" || fail "field names are kept in the verbosity text"
grep -q 'command not found' "$STUB_DIR/ctx.err" && fail "verbosity text runs no commands" || ok "verbosity text runs no commands"
printf 'dev:\n  verbosity: exhaustive\n' >"$STUB_DIR/v.yml"
ctx="$(AI_TEAM_CONFIG="$STUB_DIR/v.yml" bash "$S/build-context.sh" dev 11 2>/dev/null)"
grep -qF 'Everything in "detailed"' "$ctx" && ok "quotes in the verbosity text are kept" || fail "quotes in the verbosity text are kept"

# ------------------------------------------------------------------ single pull request
echo "single-pr"
write_two_task_plan() {
  cat >"$STUB_DIR/po.json" <<'EOF'
{"status":"planned","summary":"s","tasks":[
 {"key":"T1","title":"Part one","description":"One.","acceptance_criteria":["a1"]},
 {"key":"T2","title":"Part two","description":"Two.","acceptance_criteria":["a2","a3"],"depends_on":["T1","#7"]}]}
EOF
}
setup single-pr
write_two_task_plan
issue 5 "ai:requirement,ai:single-pr,ai:analyzing" "" "[Requirement] Login page"
bash "$S/apply-backlog.sh" 5 "$STUB_DIR/po.json" 2>/dev/null
expect_eq "$(grep -c 'issue create' "$GH_LOG")" "1" "label ai:single-pr merges the plan into one task"
expect_log 'Login\ page' "the task is named after the requirement"
grep -q 'a3' "$STUB_DIR/bodies.log" && grep -q 'Part two' "$STUB_DIR/bodies.log" && ok "merged task keeps every criterion and description" || fail "merged task keeps every criterion and description"
grep -q 'ai-team:depends=7' "$STUB_DIR/bodies.log" && ok "external dependencies are kept" || fail "external dependencies are kept"
ctx="$(bash "$S/build-context.sh" po 5 analyze 2>/dev/null)"
grep -q 'SINGLE PULL REQUEST' "$ctx" && ok "PO context asks for one task" || fail "PO context asks for one task"

setup single-pr-checkbox
write_two_task_plan
issue 5 "ai:requirement,ai:analyzing" $'### Delivery\n\n- [x] Deliver this as a single pull request (one task)' "[Requirement] Login page"
bash "$S/apply-backlog.sh" 5 "$STUB_DIR/po.json" 2>/dev/null
expect_eq "$(grep -c 'issue create' "$GH_LOG")" "1" "the checked form box merges the plan into one task"

setup single-pr-off
write_two_task_plan
issue 5 "ai:requirement,ai:analyzing" $'### Delivery\n\n- [ ] Deliver this as a single pull request (one task)' "[Requirement] Login page"
bash "$S/apply-backlog.sh" 5 "$STUB_DIR/po.json" 2>/dev/null
expect_eq "$(grep -c 'issue create' "$GH_LOG")" "2" "an unchecked box keeps the split"

# ------------------------------------------------------------------ transient GitHub errors
echo "retries"
setup retry-safe
echo '{"headRefName":"ai/11-add-login"}' >"$STUB_DIR/pr-20.json"
STUB_FAIL_ONCE="issues/20/labels" bash "$S/mark-awaiting.sh" 20 2>/dev/null
[[ $? -eq 0 ]] && ok "a transient failure is retried and the step succeeds" || fail "a transient failure is retried and the step succeeds"
expect_eq "$(grep -c 'issues/20/labels' "$GH_LOG")" "2" "the failed label call ran twice"

setup retry-unsafe
issue 5 "ai:requirement,ai:analyzing"
echo '{"status":"planned","summary":"x","tasks":[{"key":"T1","title":"Only","description":"d","acceptance_criteria":["a"]}]}' >"$STUB_DIR/po.json"
STUB_FAIL_ONCE="issue create" bash "$S/apply-backlog.sh" 5 "$STUB_DIR/po.json" 2>/dev/null \
  && fail "a failed issue creation stops the step" || ok "a failed issue creation stops the step"
expect_eq "$(grep -c 'issue create' "$GH_LOG")" "1" "issue creation is never retried (no duplicates)"

# ------------------------------------------------------------------ models: run-agent
echo "models"
run_agent() {
  # run_agent <role> <mode> [config-file]
  export CLAUDE_LOG="$STUB_DIR/claude.log"; : >"$CLAUDE_LOG"
  export AI_TEAM_CONFIG="${3:-$ROOT/.ai-team/config.yml}"
  CLAUDE_CODE_OAUTH_TOKEN=test GH_TOKEN=secret ANTHROPIC_API_KEY=paid \
    bash "$S/run-agent.sh" "$1" "$2" ctx.md 2>/dev/null
}

setup model-default-config
run_agent dev implement
grep -q -- '--model sonnet' "$CLAUDE_LOG" && ok "shipped config: Developer uses sonnet" || fail "shipped config: Developer uses sonnet"
grep -q 'ANTHROPIC_API_KEY=' "$CLAUDE_LOG" && fail "API key hidden from the agent (subscription only)" || ok "API key hidden from the agent (subscription only)"
grep -q 'GH_TOKEN=' "$CLAUDE_LOG" && fail "GitHub token hidden from the agent" || ok "GitHub token hidden from the agent"

setup model-per-role
printf 'po:\n  model: opus\ndev:\n  model: ""\nclaude:\n  model: haiku\n' >"$STUB_DIR/c.yml"
run_agent po analyze "$STUB_DIR/c.yml"
grep -q -- '--model opus' "$CLAUDE_LOG" && ok "role model wins" || fail "role model wins"
run_agent dev implement "$STUB_DIR/c.yml"
grep -q -- '--model haiku' "$CLAUDE_LOG" && ok "empty role model falls back to claude.model" || fail "empty role model falls back to claude.model"

setup model-none
printf 'po:\n  max_turns: 5\n' >"$STUB_DIR/c.yml"
run_agent po analyze "$STUB_DIR/c.yml"
grep -q -- '--model' "$CLAUDE_LOG" && fail "no model flag when nothing is configured" || ok "no model flag when nothing is configured"
grep -q -- '--max-turns 5' "$CLAUDE_LOG" && ok "max turns passed" || fail "max turns passed"

setup schema-fix-round
mkdir -p "$STUB_DIR/root/.ai-team" && cp -r "$ROOT/.ai-team/schemas" "$STUB_DIR/root/.ai-team/"
export STUB_CLAUDE_WRITE="$STUB_DIR/root/.ai-team/out/dev-result.json"
export STUB_CLAUDE_RESULT='{"status":"done","summary":"s","tests":"all pass"}'
AI_TEAM_ROOT="$STUB_DIR/root" run_agent dev implement
expect_eq "$(grep -c '^claude' "$CLAUDE_LOG")" "2" "a malformed result gets one correction round"
grep -q -- '--resume sess-1' "$CLAUDE_LOG" && ok "the correction resumes the agent's session" || fail "the correction resumes the agent's session"
grep -qF 'must be object, found string' "$CLAUDE_LOG" && ok "the agent is told what is wrong" || fail "the agent is told what is wrong"
export STUB_CLAUDE_RESULT='{"status":"done","summary":"s","tests":{"passed":true}}'
AI_TEAM_ROOT="$STUB_DIR/root" run_agent dev implement
expect_eq "$(grep -c '^claude' "$CLAUDE_LOG")" "1" "a valid result needs no correction round"
unset STUB_CLAUDE_WRITE STUB_CLAUDE_RESULT

# ------------------------------------------------------------------ summary
echo
echo "passed: $passed, failed: $failed"
[[ "$failed" -eq 0 ]]
