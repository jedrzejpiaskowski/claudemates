---
description: Address feedback on a Claudemates pull request locally as the Developer agent
argument-hint: "<pr-number> [what to change]"
---

Address feedback on pull request $ARGUMENTS locally as the **Developer** agent.

1. Parse the arguments: first = pull request number, the rest = extra feedback from the user (optional).
2. Check out the branch and collect the context:

   ```bash
   gh pr checkout <pr>
   bash .ai-team/scripts/build-context.sh fix <pr>
   ```

   Read the printed context file. If the user gave extra feedback in the arguments, treat it as the
   PRIMARY FEEDBACK TO ADDRESS.
3. Follow `.claude/agents/developer.md` in `fix` mode. Do not commit or push yourself.
4. Write the result to `.ai-team/out/dev-result.json`, show the user what you changed, then publish:

   ```bash
   bash .ai-team/scripts/finish-fix.sh <pr> .ai-team/out/dev-result.json user
   ```
