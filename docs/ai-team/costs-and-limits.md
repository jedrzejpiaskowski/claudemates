# Costs and limits

## GitHub Actions

| Repository | Free minutes |
|---|---|
| Public | Unlimited on standard runners |
| Private (Free plan) | 2,000 minutes / month |

Typical usage per task (rough figures; they depend on the project):

| Workflow | Minutes |
|---|---|
| Router, scheduler | under 1 each (several per task) |
| Product Owner | 2–5 per requirement |
| Developer | 5–30 per task |
| Reviewer | 2–5 per review |
| Preview | 2–5 per push |

There is no cron job: everything is event-driven, so an idle repository uses no minutes.

## Claude

Agents use your Claude Pro/Max subscription through `CLAUDE_CODE_OAUTH_TOKEN`. Agent runs share the
usage limits with your own Claude and Claude Code use. When a limit is hit, the run fails with a
comment; wait for the limit to reset and comment `/retry`.

Ways to use less:

- Pick models per agent (`po.model`, `dev.model`, `review.model`): `haiku` for the Reviewer saves the most
  with the least risk; keep `opus` for the Developer on hard projects only. See the README section
  "Models and token usage".
- `review.enabled: false` or `review.auto_fix: false`: fewer agent runs per task.
- Smaller requirements and a lower `backlog.max_tasks_per_requirement`.
- Lower `*.max_turns`. Agents stop earlier, but large tasks may fail.

Every agent run shows its model, turns and tokens in/out in the run summary (Actions tab).

## Vercel (optional)

The Hobby plan is free for non-commercial use, with usage limits. See <https://vercel.com/pricing>.
