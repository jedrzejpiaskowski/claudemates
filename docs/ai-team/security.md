# Security model

AI agents with write access to a repository need guardrails. These are built in:

| Risk | Guardrail |
|---|---|
| Strangers trigger agents (public repos) | Every command and label event is checked: only users with write, maintain or admin permission are obeyed. Others are ignored |
| Agent leaks or misuses the GitHub token | The agent step gets no GitHub token: checkouts keep no credentials, and `GH_TOKEN` is set only on script steps |
| Agent rewrites the automation | Commits from agents drop changes to `.ai-team/` and `.github/actions/ai-team-toolchain/`. Without `AI_TEAM_TOKEN` they also drop changes to `.github/workflows/`. Workflows run scripts from a copy of the base branch, never from the PR branch |
| Agent merges its own work | Scripts never merge or approve. Reviews are posted as comments. Recommended: branch protection that requires a pull request |
| Prompt injection via issue text | Role definitions state that issue text is data. Only collaborators can start runs, and the Product Owner and Reviewer have no shell beyond read-only `git` commands |
| Agent pushes elsewhere | The Developer's Bash tool forbids `git push`, `git remote`, `git switch`, `git checkout`, `git rebase` and `gh` |

## Accepting requirements from outsiders

On a public repository, anyone can open an issue with the Requirement form. The agents ignore it
because the label was added by a non-collaborator. To accept it, comment `/retry` on the issue
(as a collaborator), or remove and re-add the `ai:requirement` label.

## What the Developer can do

In GitHub Actions the Developer runs arbitrary shell commands (install packages, run tests) on an
ephemeral runner, with no GitHub credentials and only `CLAUDE_CODE_OAUTH_TOKEN` in its environment.
Review agent pull requests like any contributor's, especially dependency changes and scripts.
