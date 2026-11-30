---
description: Run the Product Owner locally on a requirement issue and publish the backlog (or questions)
argument-hint: "<requirement-issue-number> [analyze|revise|answer]"
---

Run the **Product Owner** locally for requirement $ARGUMENTS.

1. Parse the arguments: first = requirement number, second = mode (default `analyze`).
2. Collect the context:

   ```bash
   bash .ai-team/scripts/build-context.sh po <number> <mode>
   ```

   It prints the path of the context file. Read it.
3. Follow `.claude/agents/product-owner.md` exactly and write the result to `.ai-team/out/po-result.json`
   (schema: `.ai-team/schemas/po-result.schema.json`).
4. Show the user a short summary: questions, or the task list with one line per task.
5. Publish it:

   ```bash
   bash .ai-team/scripts/apply-backlog.sh <number> .ai-team/out/po-result.json
   ```

6. Tell the user the next step: answer the questions on the issue, or `/approve` (comment on GitHub)
   to queue the tasks, or `/implement <task>` to build one locally.
