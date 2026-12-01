# Claudemates

**You say what you want. Claude agents plan it, build it and report back. You approve or send it back.**

Claudemates is a drop-in scaffold for any GitHub repository, whatever the tech stack. It gives you three Claude agents:

| Agent | What it does for you |
|---|---|
| 🧭 **Product Owner** | Reads your requirement, asks questions if needed, splits it into small tasks with acceptance criteria |
| 🔧 **Developer** | Implements one task at a time, runs the tests, opens a pull request with a report |
| 🔍 **Reviewer** *(optional)* | Reviews each pull request against the acceptance criteria before it reaches you |

Everything happens in GitHub issues and pull requests, so you can follow and approve it from your phone.

```mermaid
flowchart LR
  You([You]) -- "requirement" --> PO[🧭 Product Owner]
  PO -- "questions" --> You
  PO -- "proposed tasks" --> You
  You -- "/approve" --> Q[(Queue)]
  Q --> Dev[🔧 Developer]
  Dev -- "pull request" --> Prev[🌐 Preview<br/><i>optional</i>]
  Prev --> Rev[🔍 Reviewer<br/><i>optional</i>]
  Rev -- "changes needed" --> Dev
  Rev -- "ready" --> You
  You -- "/fix ..." --> Dev
  You -- "merge" --> Q
```

---

## Contents

- 1 · [What you need](#1-what-you-need)
- 2a · [Install: new project](#2a-install-new-project)
- 2b · [Install: existing project](#2b-install-existing-project)
- 3 · [Configure your project](#3-configure-your-project)
- 4 · [Your first requirement, step by step](#4-your-first-requirement-step-by-step)
- 5 · [Command cheat sheet](#5-command-cheat-sheet)
- 6 · [Optional features](#6-optional-features)
- 7 · [Models and token usage](#7-models-and-token-usage)
- 8 · [Updating](#8-updating)
- 9 · [More documentation](#9-more-documentation)

---

## 1. What you need

- [ ] A **GitHub** account and a repository (public or private).
- [ ] The **GitHub CLI** installed and logged in: <https://cli.github.com> → `gh auth login`.
- [ ] **Claude Code** installed: <https://docs.claude.com/en/docs/claude-code> → `claude`.
- [ ] A **Claude Pro or Max** subscription. The agents use it through a token (no API key needed).
- [ ] On Windows: **Git Bash** (comes with Git for Windows). All commands below run in it.
- [ ] For working locally with the chat commands: **jq** (`winget install jqlang.jq`, `brew install jq`, `apt install jq`).

**Costs:** GitHub Actions is free for public repositories and includes 2,000 minutes/month for private ones.
Agent runs count against your Claude subscription limits. Details: [costs and limits](docs/ai-team/costs-and-limits.md).

## 2a. Install: new project

1. On the Claudemates repository page, click **Use this template → Create a new repository**.
2. Clone your new repository and open a terminal in it:
   ```bash
   git clone https://github.com/<you>/<your-project>.git
   cd <your-project>
   ```
3. Create the Claude token (it opens a browser to log in, then prints a token):
   ```bash
   claude setup-token
   ```
4. Run the installer. It creates the labels, allows GitHub Actions to open pull requests and asks for the token from step 3:
   ```bash
   ./install.sh
   ```
5. Replace this README with your project's own README (the Claudemates docs stay in `docs/ai-team/`).
   You may also delete `install.sh` and `tests/`.
6. Continue with [Configure your project](#3-configure-your-project).

## 2b. Install: existing project

1. Open a terminal in your project (the repository must already be on GitHub).
2. Create the Claude token:
   ```bash
   claude setup-token
   ```
3. Run the installer:
   ```bash
   bash <(curl -fsSL https://raw.githubusercontent.com/jedrzejpiaskowski/claudemates/main/install.sh)
   ```
   Or, from a local clone of Claudemates: `/path/to/claudemates/install.sh`.

   **What it changes:** adds `.ai-team/`, `.claude/agents/`, `.claude/commands/`, `.github/workflows/ai-*.yml`,
   two issue forms and `docs/ai-team/`; creates the `ai:*` labels; asks before changing repository settings.

   **What it never overwrites:** your `CLAUDE.md` (it only adds one import line), `.ai-team/config.yml`,
   `.claude/settings.json`, and any of your existing files.
4. Continue with [Configure your project](#3-configure-your-project).

## 3. Configure your project

1. Open **`.ai-team/config.yml`** and fill in at least:
   ```yaml
   project:
     description: "Recipe sharing web app for home cooks"
     type: web            # or generic
   commands:              # leave empty and the Developer will detect and suggest them
     test: "npm test"
   ```
   Every option is explained in the file and in [configuration](docs/ai-team/configuration.md).
2. Open **`CLAUDE.md`** and describe the project under "Project notes": stack, structure, conventions.
   This is what every agent reads first. In an empty repository you can leave it for later.
3. *(Optional)* If your project needs specific tool versions in CI, edit
   `.github/actions/ai-team-toolchain/action.yml`.
4. Commit and push to your default branch. **The workflows only run once they are on the default branch.**
   ```bash
   git add -A
   git commit -m "chore: add Claudemates"
   git push
   ```
5. *(Recommended)* Protect your default branch: **Settings → Branches → Add rule → Require a pull request before merging**.

## 4. Your first requirement, step by step

**Step 1: Describe what you want.** On GitHub, go to **Issues → New issue → 🧭 Requirement (Claudemates)**, fill in
the goal and submit. Prefer chatting? Run `claude` in the project and type `/requirement`. The Product Owner
interviews you and files the issue.

*(Optional)* Tick **Deliver this as a single pull request** if you do not want the work split into several tasks.
The Product Owner then plans exactly one task, and you get one pull request.

**Step 2: Answer questions, if any.** Within a minute or two the Product Owner replies on the issue. If something
is unclear, it asks up to 5 questions, each with a proposed default. Reply in a normal comment
(*"defaults are fine"* works). It re-plans automatically.

**Step 3: Approve the backlog.** The Product Owner posts a table of proposed tasks (each is a linked issue with
acceptance criteria). Comment:
- `/approve` to queue all tasks, or `/approve #12 #13` for some of them
- `/revise <what to change>` to get a new plan

**Step 4: Wait for the pull request.** The Developer takes the first task. Each task issue has a live
**status** comment (🔧 working → 👀 PR open → ✅ waiting for you). When it's done, you get a pull request with:
a summary, the list of changes, test results and an ✅/❌ check for every acceptance criterion.
If preview deployments are on, a **🌐 Preview** link. If AI review is on, a **🔍 Reviewer** review.
When the Reviewer finds a real problem, the PR goes back to the Developer automatically first.

**Step 5: Decide.** When the PR is labeled `ai:awaiting-approval`:
- ✅ **Good:** approve and **merge**. The task closes, the requirement's progress updates, and the next task starts.
- 🔁 **Needs changes:** comment `/fix <what to change>`, or use **Files changed → Review changes → Request changes**
  with inline comments. The Developer updates the same PR and reports what it changed.

**Step 6: Done.** When every task is merged, the requirement gets a ✅ summary and closes.

At any time, comment `/status` on any issue (or run `/status` in Claude Code) to see what is waiting for you.

## 5. Command cheat sheet

**In GitHub comments** (only people with write access can use them):

| Where | Command | What happens |
|---|---|---|
| Requirement | `/approve` · `/approve #12 #13` | Proposed tasks go to the development queue |
| Requirement | `/revise <what to change>` | Product Owner re-plans the tasks nobody started yet |
| Proposed task | `/approve` | This task goes to the queue |
| Pull request | `/fix <what to change>` | Developer updates the pull request |
| Pull request | **Request changes** review | Same as `/fix`, with your inline comments |
| Pull request | `/review` | Reviewer agent reviews it (again), even if AI review is off |
| Anywhere | `/retry` | Re-runs the failed or paused step |
| Anywhere | `/status` | Status report |
| Anywhere | `/help` | This table |
| Issue with `ai:needs-input` | *any normal comment* | Your answer; the agent continues |

**In Claude Code** (local chat, run `claude` in the project):

| Command | What it does |
|---|---|
| `/requirement [idea]` | Interview → creates the requirement issue |
| `/backlog <issue> [revise]` | Runs the Product Owner locally |
| `/implement <task>` | Runs the Developer locally and opens the PR |
| `/fix <pr> [notes]` | Addresses feedback locally |
| `/review <pr>` | Runs the Reviewer locally |
| `/status [number]` | What is waiting for you |
| `/setup-deploy` | Guided setup of Vercel preview deployments |

## 6. Optional features

All switches are in `.ai-team/config.yml`. Commit and push after changing them.

| I want… | Set |
|---|---|
| No AI review: PRs come straight to me | `review.enabled: false` |
| AI review, but don't auto-send PRs back to the Developer | `review.auto_fix: false` |
| Tasks start without my `/approve` | `backlog.require_approval: false` |
| A preview link on every PR (web apps) | `deploy.preview.enabled: true` + [preview setup](docs/ai-team/preview-deployments.md) |
| Several tasks in parallel | `dev.max_parallel: 2` |
| Everything local, no GitHub Actions | `ci.enabled: false`, then use the Claude Code commands |
| Different models per agent | see [Models and token usage](#7-models-and-token-usage) |
| Shorter or longer agent reports | `reports.verbosity: brief` | `normal` | `detailed` | `exhaustive` (per role: `po.verbosity`, `dev.verbosity`, `review.verbosity`) |
| One requirement = one pull request, always | `backlog.single_pr: true` |
| One pull request for a single requirement | tick **Deliver this as a single pull request** in the Requirement form (or add the label `ai:single-pr`) |

## 7. Models and token usage

Each agent has its own model in `.ai-team/config.yml`. The defaults balance quality and usage:

```yaml
po:
  model: sonnet     # Product Owner: planning is short; Sonnet is plenty
dev:
  model: sonnet     # Developer: does most of the work, so this choice matters most
review:
  model: sonnet     # Reviewer: reads the diff and checks acceptance criteria
```

**To change a model:** edit the value, commit and push to the default branch. The next agent run uses it.

| Value | When to use it |
|---|---|
| `sonnet` | Default. Good quality at moderate usage |
| `opus` | Hard tasks: complex architecture, tricky bugs, large refactors. Uses your limits fastest |
| `haiku` | Cheapest and fastest. Fine for the Reviewer on simple projects; weaker at catching subtle bugs |
| `""` (empty) | Use `claude.model`; if that is empty too, the Claude Code default for your plan |
| full id, e.g. `claude-sonnet-5-5` | Pin an exact version. Aliases (`sonnet`, `opus`, `haiku`) always mean the latest |

Common setups:

- **Save usage:** `review.model: haiku`, or `review.enabled: false`.
- **Hard project:** `dev.model: opus`, keep the others on `sonnet`.
- **Same model everywhere:** empty all three role models and set `claude.model`.

Other settings that limit usage: `*.max_turns` (hard cap on steps per agent run),
`review.max_auto_fixes`, `backlog.max_tasks_per_requirement` and, most of all,
`backlog.require_approval: true`: nothing is built before you approve it.

**See what each run used:** open the run in the **Actions** tab. The summary shows the model, the number of
turns and the tokens in/out. More in [costs and limits](docs/ai-team/costs-and-limits.md).

## 8. Updating

In your project, run:

```bash
bash .ai-team/scripts/update.sh
```

It downloads the latest Claudemates, replaces the Claudemates files and keeps your `.ai-team/config.yml`,
`CLAUDE.md`, `.claude/settings.json` and toolchain. Then review the changes (`git status`), commit and push.

- A specific version: `bash .ai-team/scripts/update.sh --ref v0.2.1`
- New settings added in a release appear in the [configuration reference](docs/ai-team/configuration.md);
  copy the ones you want into your `config.yml` (missing keys use their defaults).
- Projects installed before 0.2.0 do not have `update.sh` yet. Update them once with:
  `bash <(curl -fsSL https://raw.githubusercontent.com/jedrzejpiaskowski/claudemates/main/install.sh) --update`

## 9. More documentation

- [How the workflow works](docs/ai-team/workflow.md): labels, states, what triggers what
- [Configuration reference](docs/ai-team/configuration.md)
- [Preview deployments (Vercel)](docs/ai-team/preview-deployments.md)
- [Costs and limits](docs/ai-team/costs-and-limits.md)
- [Security model](docs/ai-team/security.md)
- [Troubleshooting](docs/ai-team/troubleshooting.md)

### Repository layout

```
.ai-team/
  config.yml        your settings
  team-rules.md     rules every agent follows (imported by CLAUDE.md)
  scripts/          bash scripts that talk to GitHub (agents never touch GitHub directly)
  schemas/          JSON contracts for agent results
.claude/
  agents/           role definitions: product-owner, developer, reviewer
  commands/         Claude Code chat commands
.github/
  workflows/ai-*.yml           the automation
  actions/ai-team-toolchain/   your CI toolchain for the Developer
  ISSUE_TEMPLATE/ai-*.yml      Requirement and Task forms
docs/ai-team/       documentation
install.sh          installer / updater
tests/              tests for the scripts (bash tests/run.sh)
```
