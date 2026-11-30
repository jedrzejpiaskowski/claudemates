# Preview deployments (Vercel)

For web apps, every agent pull request can get its own live URL, so you check the feature in the
browser before you merge. This step is optional; enable it only for projects that Vercel can build
(Next.js, Vite, SvelteKit, Astro, static sites, and others).

The flow becomes: Developer opens PR → **🌐 preview deployed** → Reviewer (with the link) → you.

## Setup (about 10 minutes)

The fastest way: run `/setup-deploy` in Claude Code. It walks you through these steps.

1. **Create a Vercel account** at <https://vercel.com/signup>. The Hobby plan is free for personal,
   non-commercial projects. Commercial projects need a paid plan.
2. **Link the project** from a terminal in your repository:
   ```bash
   npx vercel login
   npx vercel link
   ```
   This creates `.vercel/project.json`. Make sure `.vercel` is in `.gitignore`.
3. **Read the IDs** from `.vercel/project.json`: `orgId` and `projectId`.
4. **Create a token** at <https://vercel.com/account/tokens>.
5. **Add the secrets** to the GitHub repository:
   ```bash
   gh secret set VERCEL_TOKEN
   gh secret set VERCEL_ORG_ID --body "<orgId>"
   gh secret set VERCEL_PROJECT_ID --body "<projectId>"
   ```
6. **Enable it** in `.ai-team/config.yml`, then commit and push:
   ```yaml
   project:
     type: web
   deploy:
     preview:
       enabled: true
   ```

## How it works

`ai-preview.yml` checks out the PR branch and runs:

```bash
vercel pull --yes --environment=preview
vercel build
vercel deploy --prebuilt
```

It posts (and on each new commit updates) a **🌐 Preview deployment** comment with the link. A failed
deployment is reported in the same comment with the log tail, and the flow continues to the review.

Notes:

- Environment variables your app needs at build time must be set in the Vercel project
  (Settings → Environment Variables → Preview).
- Vercel protects preview URLs with Vercel Authentication by default. You can open them while logged
  in to Vercel. Change it in Settings → Deployment Protection if others need access.
- If your app needs a specific Node.js version, change `node-version` in `ai-preview.yml`, or set it
  in the Vercel project settings.

## Alternative: Vercel's GitHub integration

You can instead connect the repository in the Vercel dashboard (Import Project). Vercel then deploys
every branch itself and comments on pull requests, with no secrets in GitHub. In that case keep
`deploy.preview.enabled: false`. The Reviewer will not see the link, and the PR may reach you before
the preview is ready. Vercel's Git integration has its own plan limits (for example, for repositories
owned by GitHub organizations), so check the current Vercel docs.

## Other providers

Netlify and Cloudflare Pages offer similar free preview deployments. They are not built in yet: add a
case to `.ai-team/scripts/preview-deploy.sh` that prints the URL, following the Vercel example.
