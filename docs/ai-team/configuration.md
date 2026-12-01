# Configuration reference

All settings live in `.ai-team/config.yml`. Changes take effect after you push them to the base branch.
The file is read by a small built-in parser: keep 2-space indentation, one `key: value` per line,
and quote values that contain `:` or `#`.

| Key | Default | Meaning |
|---|---|---|
| `project.description` | `""` | One or two sentences about the project, shown to every agent |
| `project.type` | `generic` | `web` makes the Product Owner suggest preview deployments |
| `project.base_branch` | `main` | Branch that agents branch off and target with pull requests |
| `commands.setup` / `build` / `test` / `lint` | `""` | Commands the Developer runs. Empty = detected; the PR suggests values |
| `backlog.require_approval` | `true` | `false` = tasks are queued without `/approve` |
| `backlog.max_tasks_per_requirement` | `10` | Upper limit of tasks per planning round |
| `po.model` / `dev.model` / `review.model` | `sonnet` | Model per agent: `sonnet`, `opus`, `haiku` or a full model id. Empty = `claude.model` |
| `dev.max_parallel` | `1` | Tasks in progress or in review at the same time |
| `dev.max_turns` | `80` | Claude Code turn limit for the Developer |
| `review.enabled` | `true` | `false` = no AI review, PRs go straight to you |
| `review.auto_fix` | `true` | Reviewer's "changes needed" goes back to the Developer automatically |
| `review.max_auto_fixes` | `2` | Automatic fix rounds per PR before it comes to you anyway |
| `review.max_turns` | `40` | Turn limit for the Reviewer |
| `po.max_turns` | `40` | Turn limit for the Product Owner |
| `deploy.preview.enabled` | `false` | Preview deployment for every agent PR ([setup](preview-deployments.md)) |
| `deploy.preview.provider` | `vercel` | Only `vercel` is implemented |
| `deploy.preview.vercel_cli_version` | `latest` | npm version of the Vercel CLI |
| `reports.language` | `English` | Language of task descriptions, questions and reports. Code is always English |
| `ci.enabled` | `true` | `false` = local-only mode: nothing is started in GitHub Actions |
| `claude.model` | `""` | Fallback model for agents whose own model is empty. Empty = Claude Code default for your plan |
| `claude.cli_version` | `latest` | npm version of `@anthropic-ai/claude-code` used in CI |

## Secrets

| Secret | Required | Purpose |
|---|---|---|
| `CLAUDE_CODE_OAUTH_TOKEN` | yes | Claude subscription token from `claude setup-token` |
| `AI_TEAM_TOKEN` | no | A fine-grained personal access token (Contents, Issues, Pull requests: read & write; Workflows: read & write). Agent PRs then trigger your other CI workflows, and agents may change `.github/workflows/` |
| `VERCEL_TOKEN`, `VERCEL_ORG_ID`, `VERCEL_PROJECT_ID` | only for previews | See [preview deployments](preview-deployments.md) |

Without `AI_TEAM_TOKEN`, pull requests are created with the built-in `GITHUB_TOKEN`. GitHub does not
start other workflows for them, so your own CI checks do not run automatically on agent PRs.
Re-run them manually, or add `AI_TEAM_TOKEN`.

## Toolchain

The Developer runs on `ubuntu-latest`, which already includes Node.js, Python, Java, Go, .NET and
Docker. For specific versions, edit `.github/actions/ai-team-toolchain/action.yml`. The installer
never overwrites that file.

## Agent behavior

- Project knowledge for all agents: `CLAUDE.md` ("Project notes").
- Team-wide rules: `.ai-team/team-rules.md` (managed by Claudemates; replaced by `update.sh`).
- Role definitions: `.claude/agents/*.md` (managed; to customize, edit them and re-apply your edits after `update.sh`
  for those files, or put project-specific rules in `CLAUDE.md`).
