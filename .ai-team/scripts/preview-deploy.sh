#!/usr/bin/env bash
# Deploys the checked-out pull request branch as a preview and posts the link on the PR.
# Never fails the pipeline: a broken preview is reported, then the flow continues.
# Usage: .ai-team/scripts/preview-deploy.sh <pr-number>
# Env (Vercel): VERCEL_TOKEN, VERCEL_ORG_ID, VERCEL_PROJECT_ID
source "$(dirname "$0")/lib/common.sh"

pr="${1:?pr number required}"
cfg_true deploy.preview.enabled false || { log "preview deployments are disabled"; exit 0; }

provider="$(cfg deploy.preview.provider vercel)"
sha="$(git rev-parse --short HEAD)"
tmp="$(mktemp)"; logf="$(mktemp)"
trap 'rm -f "$tmp" "$logf"' EXIT

post() { printf '%s\n' "$1" >"$tmp"; upsert_comment "$pr" "preview" "$tmp"; }

case "$provider" in
  vercel)
    if [[ -z "${VERCEL_TOKEN:-}" || -z "${VERCEL_ORG_ID:-}" || -z "${VERCEL_PROJECT_ID:-}" ]]; then
      post "### 🌐 Preview deployment: not configured
Preview deployments are enabled, but the \`VERCEL_TOKEN\`, \`VERCEL_ORG_ID\` or \`VERCEL_PROJECT_ID\` secret is missing.
See \`docs/ai-team/preview-deployments.md\`."
      exit 0
    fi
    cli="vercel@$(cfg deploy.preview.vercel_cli_version latest)"
    # The build runs code from the pull request: hide the GitHub token from it.
    vercel() { env -u GH_TOKEN -u GITHUB_TOKEN -u AI_TEAM_TOKEN npx --yes "$cli" "$@" --token="$VERCEL_TOKEN"; }
    set +e
    {
      vercel pull --yes --environment=preview &&
      vercel build &&
      vercel deploy --prebuilt >"$AI_TEAM_OUT/preview-url.txt"
    } >"$logf" 2>&1
    code=$?
    set -e
    url="$(grep -o 'https://[^ ]*' "$AI_TEAM_OUT/preview-url.txt" 2>/dev/null | tail -n1 || true)"
    ;;
  *)
    post "### 🌐 Preview deployment: provider \`$provider\` is not supported yet"
    exit 0
    ;;
esac

if [[ "$code" -eq 0 && -n "$url" ]]; then
  post "### 🌐 Preview deployment
**[Open the preview]($url)** — commit \`$sha\`, updated $(date -u '+%Y-%m-%d %H:%M UTC')."
  log "preview: $url"
else
  tail -n 40 "$logf" >&2
  post "### 🌐 Preview deployment failed
Commit \`$sha\`. Logs: $(run_url)

\`\`\`
$(tail -n 15 "$logf")
\`\`\`"
fi
