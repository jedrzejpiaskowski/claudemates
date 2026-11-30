---
description: Set up Vercel preview deployments for Claudemates pull requests (web apps)
---

Guide the user through enabling preview deployments with Vercel. Follow
`docs/ai-team/preview-deployments.md` and do the steps you can do yourself; ask the user only for
what needs their browser or account. Do one step at a time and confirm it worked.

1. Check prerequisites: `npx vercel --version` works, the user has a Vercel account
   (Hobby plan is free for non-commercial projects).
2. Link the project (interactive, the user runs it if login is needed):

   ```bash
   npx vercel login
   npx vercel link
   ```

3. Read `.vercel/project.json` and take `orgId` and `projectId`. Make sure `.vercel` is in `.gitignore`.
4. Ask the user to create a token at https://vercel.com/account/tokens, then store the secrets:

   ```bash
   gh secret set VERCEL_TOKEN
   gh secret set VERCEL_ORG_ID --body "<orgId>"
   gh secret set VERCEL_PROJECT_ID --body "<projectId>"
   ```

5. Tell the user to set `deploy.preview.enabled: true` and `project.type: web` in
   `.ai-team/config.yml` (agents never edit that file), then commit and push it to the base branch.
6. Optional check: `npx vercel build` locally to confirm the app builds on Vercel.
7. Explain what happens next: every agent pull request gets a "🌐 Preview deployment" comment
   with a link, and the Reviewer includes it in its manual checks.
