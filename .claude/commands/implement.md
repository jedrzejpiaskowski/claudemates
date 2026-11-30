---
description: Implement a task locally as the Developer agent and open a pull request
argument-hint: "<task-issue-number>"
---

Implement task #$ARGUMENTS locally as the **Developer** agent.

1. Prepare the branch and context (requires a clean working tree; it labels the task `ai:in-progress`):

   ```bash
   bash .ai-team/scripts/start-task.sh $ARGUMENTS
   ```

   It prints the branch name. The context file is `.ai-team/out/context-dev-$ARGUMENTS.md`. Read it.
2. Follow `.claude/agents/developer.md` in `implement` mode. Do not commit or push yourself.
3. Write the result to `.ai-team/out/dev-result.json` (schema: `.ai-team/schemas/dev-result.schema.json`).
4. Show the user a 3-5 line summary and the test result, then publish:

   ```bash
   bash .ai-team/scripts/finish-task.sh $ARGUMENTS .ai-team/out/dev-result.json
   ```

   This commits, pushes, opens the pull request and starts the preview/review steps that are enabled.
5. Give the user the pull request URL and the next step (review it, or run `/review <pr>` locally).
