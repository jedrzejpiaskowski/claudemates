---
description: Review a Claudemates pull request locally as the Reviewer agent and post the review
argument-hint: "<pr-number>"
---

Review pull request #$ARGUMENTS locally as the **Reviewer** agent.

1. Check out the branch and collect the context:

   ```bash
   gh pr checkout $ARGUMENTS
   bash .ai-team/scripts/build-context.sh review $ARGUMENTS
   ```

   Read the printed context file. The base branch is `project.base_branch` in `.ai-team/config.yml`
   (default `main`); review with `git diff origin/<base>...HEAD`.
2. Follow `.claude/agents/reviewer.md`. Do not edit code.
3. Write the result to `.ai-team/out/review-result.json` (schema: `.ai-team/schemas/review-result.schema.json`).
4. Show the user the verdict and the main findings, then post the review:

   ```bash
   bash .ai-team/scripts/post-review.sh $ARGUMENTS .ai-team/out/review-result.json
   ```
