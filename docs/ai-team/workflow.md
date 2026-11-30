# How the Claudemates workflow works

## Principle: agents think, scripts act

Agents (Claude Code, headless) only read the repository, edit files and write a JSON result into
`.ai-team/out/`. Bash scripts in `.ai-team/scripts/` turn that JSON into GitHub actions: issues,
labels, comments, commits, pull requests. This keeps GitHub operations predictable and testable,
and the agents never hold a GitHub token.

The same agent definitions (`.claude/agents/*.md`) and scripts are used in GitHub Actions and
locally through the Claude Code commands.

## Labels = state

**Requirement issue** (`ai:requirement`)

```
ai:analyzing ──► ai:needs-input ──(your reply)──► ai:analyzing
      │
      └──► ai:planned ──(all tasks merged)──► ai:done (closed)
```

**Task issue** (`ai:task`)

```
ai:proposed ──/approve──► ai:ready ──scheduler──► ai:in-progress ──PR──► ai:in-review ──merge──► closed
                                         │                                    │
                                         └──► ai:needs-input (your reply) ◄───┘ (PR closed: ai:on-hold)
any failure ──► ai:failed  (/retry ──► ai:ready)
```

**Pull request** from a branch `ai/<task>-<slug>`: `ai:awaiting-approval` while it waits for you.

## What triggers what

| Event | Workflow | Result |
|---|---|---|
| Label `ai:requirement` added (e.g. by the issue form) | router → `ai-po.yml` | Questions or proposed tasks |
| Plain comment on an issue with `ai:needs-input` | router → `ai-po.yml` / scheduler | Agent continues with your answer |
| `/approve` | router → scheduler | Tasks to `ai:ready`, next task starts |
| Label `ai:ready` added by you | router → scheduler | Next task starts |
| Scheduler finds free capacity | `ai-dev.yml` | Branch, implementation, pull request |
| New commits on an agent PR | `ai-preview.yml` (optional) → `ai-review.yml` (optional) | Preview link, review |
| Reviewer requests changes (`review.auto_fix`) | `ai-fix.yml` | Developer fixes, then review again |
| `/fix` or **Request changes** | router → `ai-fix.yml` | Developer updates the PR |
| PR merged | router | Task closed, requirement progress updated, next task starts |
| PR closed without merge | router | Task `ai:on-hold` |

`ai-router.yml` reacts to GitHub events and is cheap (no AI). It starts the other workflows with
`workflow_dispatch`, because events created with the default `GITHUB_TOKEN` do not trigger workflows.

## Queue and parallelism

The scheduler starts tasks while fewer than `dev.max_parallel` tasks are `ai:in-progress` or
`ai:in-review`. With the default of 1, the next task starts only after the previous pull request is
merged or closed, so every task builds on merged code. Tasks run in issue-number order; a task waits
while any issue in its "Depends on" list is open.

## Reports you get

- **Requirement:** questions, backlog table, a live 📊 progress checklist, a ✅ final summary.
- **Task:** one live status comment that always shows the current step.
- **Pull request:** the Developer's report (summary, changes, tests, acceptance criteria), the
  optional preview link and review, fix reports, and a ✅ "Ready for your review" comment.
- **Anywhere:** `/status`.
