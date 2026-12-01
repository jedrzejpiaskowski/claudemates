# Troubleshooting

Start with `/status` on the issue, then open the **Actions** tab and look at the latest `Claudemates:` run.

| Symptom | Cause | Fix |
|---|---|---|
| Nothing happens after creating a requirement | Workflows are not on the default branch, or Actions is disabled | Push `.github/workflows/ai-*.yml` to the default branch; check **Settings → Actions → General** |
| Router run says "ignoring event … no write access" | The issue was created or labeled by a non-collaborator | Comment `/retry` as a collaborator |
| `Secret CLAUDE_CODE_OAUTH_TOKEN is not set` | Missing secret | `claude setup-token`, then `gh secret set CLAUDE_CODE_OAUTH_TOKEN` |
| Agent run failed: authentication error | Token expired or revoked | Create a new token and set the secret again, then `/retry` |
| Agent run failed: usage limit | Subscription limit reached | Wait for the reset, then `/retry` |
| `error_max_turns` | The task is too big for the turn limit | Raise `dev.max_turns`, or `/revise` the requirement into smaller tasks |
| `GitHub Actions is not permitted to create or approve pull requests` | Repository setting | **Settings → Actions → General → Allow GitHub Actions to create and approve pull requests**, then `/retry` on the task |
| `could not start ai-…yml` | Workflow file missing on the default branch, or missing `actions: write` permission | Push the workflows; run `bash .ai-team/scripts/update.sh` |
| Your own CI does not run on agent PRs | PRs created with `GITHUB_TOKEN` do not trigger workflows | Add the `AI_TEAM_TOKEN` secret ([configuration](configuration.md#secrets)) or re-run checks manually |
| "Changes to `.github/workflows` were dropped" | `GITHUB_TOKEN` cannot push workflow files | Add `AI_TEAM_TOKEN`, or make that change yourself |
| Inline review comments appear in the review body | The Reviewer pointed at lines outside the diff | Harmless; the comments are still there |
| A task stays `ai:ready` | Another task is in progress or in review (`dev.max_parallel`), or a dependency is still open | Merge or close the open PR; check "Depends on" in the task |
| Task is `ai:on-hold` | Its PR was closed without merging | `/retry` to try again, or close the task |
| Preview comment says "not configured" | Vercel secrets missing | [Preview setup](preview-deployments.md) |

## Running scripts locally

All scripts work locally with `gh` (logged in), `git` and `jq`:

```bash
bash .ai-team/scripts/status.sh            # project overview
bash .ai-team/scripts/schedule.sh          # start the next ready task (dispatches the workflow)
bash .ai-team/scripts/update-progress.sh 12
```

## Resetting a stuck item

Labels are the whole state. To reset a task, set its labels by hand (for example remove
`ai:in-progress` and add `ai:ready`) and comment `/retry`.
