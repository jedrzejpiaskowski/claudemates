---
description: Show what the Claudemates agents are doing and what is waiting for you
argument-hint: "[issue-or-pr-number]"
---

Run:

```bash
bash .ai-team/scripts/status.sh $ARGUMENTS
```

Present the output to the user, starting with the section **Waiting for you** (that is what they
need to act on). Then give one concrete next step, for example "Review PR #14" or "Answer the
questions on #9".
