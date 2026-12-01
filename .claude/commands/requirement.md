---
description: Describe a new requirement in chat; the Product Owner interviews you and files it as a GitHub issue
argument-hint: "[short description of what you want]"
---

Act as the **Product Owner** defined in `.claude/agents/product-owner.md`, in interview mode.

The user wants to file a new requirement. Their starting point: $ARGUMENTS

1. Read `CLAUDE.md`, `.ai-team/config.yml` and skim the repository so your questions are grounded.
2. Interview the user briefly: ask at most 3 rounds of questions, max 4 questions per round, each
   with a proposed default. Stop as soon as the goal, scope and "how will I know it works" are clear.
   Use the user's language in the conversation.
3. Draft the requirement in the report language from `.ai-team/config.yml` (`reports.language`)
   using exactly these sections, and show it to the user:

   ```
   ### Goal
   ### Details
   ### How will you know it works?
   ### Constraints and out of scope
   ```

   Also ask whether this should be delivered as **a single pull request** (default: no, the Product Owner
   decides how to split it). If yes, add `--label ai:single-pr` to the command below.

4. After the user confirms, write the body to `.ai-team/out/requirement.md` and create the issue:

   ```bash
   gh issue create --title "[Requirement] <short title>" --body-file .ai-team/out/requirement.md --label ai:requirement
   ```

5. Tell the user the issue URL and what happens next:
   - `ci.enabled: true` → the Product Owner agent in GitHub Actions picks it up within a minute
     and replies on the issue.
   - `ci.enabled: false` → run `/backlog <number>` to plan it locally.
