#!/usr/bin/env bash
# Claudemates installer: adds the Claudemates workflow to an existing git repository.
#
# From a local clone of the Claudemates repository:
#   /path/to/claudemates/install.sh                 install into the current repository
# Without a clone:
#   bash <(curl -fsSL https://raw.githubusercontent.com/jedrzejpiaskowski/claudemates/main/install.sh)
#
# Options:
#   --update          replace Claudemates managed files with the new version (your config is kept)
#   --target <dir>    repository to install into (default: current directory)
#   --from <o/r>      GitHub repository to download Claudemates from (default: $AI_TEAM_REPO)
#   --ref <ref>       branch or tag to download (default: main)
#   --skip-github     only copy files; do not create labels, secrets or change repo settings
#   --yes             do not ask for confirmations
set -euo pipefail

AI_TEAM_REPO="${AI_TEAM_REPO:-jedrzejpiaskowski/claudemates}"
ref="main"
target="$(pwd)"
update=false
skip_github=false
assume_yes=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --update) update=true ;;
    --target) target="$2"; shift ;;
    --from) AI_TEAM_REPO="$2"; shift ;;
    --ref) ref="$2"; shift ;;
    --skip-github) skip_github=true ;;
    --yes | -y) assume_yes=true ;;
    -h | --help) sed -n '2,17p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

say()  { printf '\033[1m[ai-team]\033[0m %s\n' "$*"; }
ok()   { printf '  \033[32m✓\033[0m %s\n' "$*"; }
skip() { printf '  \033[33m•\033[0m %s\n' "$*"; }
die()  { printf '\033[31m[ai-team] ERROR:\033[0m %s\n' "$*" >&2; exit 1; }
confirm() {
  $assume_yes && return 0
  local answer
  read -r -p "  $1 [Y/n] " answer </dev/tty || answer=""
  [[ -z "$answer" || "$answer" =~ ^[Yy] ]]
}

# ------------------------------------------------------------------ 1. checks
command -v git >/dev/null || die "git is required"
target="$(cd "$target" && pwd)"
git -C "$target" rev-parse --show-toplevel >/dev/null 2>&1 || die "$target is not a git repository (run 'git init' first)"
# cd + pwd normalizes the path format (git on Windows prints C:/..., bash uses /c/...).
target="$(cd "$(git -C "$target" rev-parse --show-toplevel)" && pwd)"

# ------------------------------------------------------------------ 2. source
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd || true)"
cleanup=""
# Use the files next to this script, unless this is an update run from inside the project
# itself (template checkout): then download the latest version instead.
if [[ -n "$script_dir" && -f "$script_dir/.ai-team/manifest.txt" ]] \
   && ! [[ "$update" == "true" && "$script_dir" == "$target" ]]; then
  source_dir="$script_dir"
else
  [[ "$AI_TEAM_REPO" != OWNER/* ]] || die "set the Claudemates source with --from <owner/repo> or AI_TEAM_REPO"
  command -v curl >/dev/null || die "curl is required to download Claudemates"
  cleanup="$(mktemp -d)"
  trap 'rm -rf "$cleanup"' EXIT
  say "Downloading $AI_TEAM_REPO@$ref"
  # --retry covers transient GitHub errors (500/502/503/504); download fully before extracting.
  curl -fsSL --retry 4 --retry-delay 3 -o "$cleanup/source.tar.gz" "https://codeload.github.com/$AI_TEAM_REPO/tar.gz/$ref" \
    || die "could not download $AI_TEAM_REPO@$ref (check the name and ref, or try again in a minute)"
  tar -xzf "$cleanup/source.tar.gz" -C "$cleanup" && rm -f "$cleanup/source.tar.gz"
  source_dir="$(find "$cleanup" -mindepth 1 -maxdepth 1 -type d | head -n1)"
fi
version="$(cat "$source_dir/.ai-team/VERSION")"
in_place=false
if [[ "$source_dir" == "$target" ]]; then
  in_place=true
  say "Claudemates $version files are already here (created from the template): configuring GitHub only"
else
  say "Installing Claudemates $version into $target"
fi

# ------------------------------------------------------------------ 3. files
copy_file() {
  # copy_file <relative-path> <managed|seed>
  local rel="$1" mode="$2" src="$source_dir/$1" dst="$target/$1"
  if [[ ! -e "$dst" ]]; then
    mkdir -p "$(dirname "$dst")"; cp "$src" "$dst"; ok "added $rel"
  elif cmp -s "$src" "$dst"; then
    :
  elif [[ "$mode" == "managed" && "$update" == "true" ]]; then
    cp "$src" "$dst"; ok "updated $rel"
  elif [[ "$mode" == "managed" ]]; then
    skip "kept your $rel (differs from Claudemates $version; use --update to replace)"
  else
    skip "kept your $rel"
  fi
}

$in_place || while read -r mode path; do
  [[ -z "$mode" || "$mode" == \#* ]] && continue
  case "$mode" in
    managed | seed)
      if [[ "$path" == */ ]]; then
        while IFS= read -r file; do
          copy_file "${file#"$source_dir"/}" "$mode"
        done < <(find "$source_dir/$path" -type f | sort)
      else
        copy_file "$path" "$mode"
      fi
      ;;
    claude)
      if [[ ! -e "$target/$path" ]]; then
        cp "$source_dir/$path" "$target/$path"; ok "added $path"
      elif ! grep -q '@.ai-team/team-rules.md' "$target/$path"; then
        printf '\n## Claudemates\n\n@.ai-team/team-rules.md\n' >>"$target/$path"; ok "linked the Claudemates rules in your $path"
      fi
      ;;
  esac
done <"$source_dir/.ai-team/manifest.txt"

# ------------------------------------------------------------------ 4. GitHub
if [[ "$skip_github" == "true" ]]; then
  say "Skipping GitHub setup (--skip-github)"
elif ! command -v gh >/dev/null || ! gh auth status >/dev/null 2>&1; then
  skip "GitHub CLI missing or not logged in: skipped labels, settings and secrets."
  skip "Install https://cli.github.com, run 'gh auth login', then re-run this installer."
elif ! repo="$(cd "$target" && gh repo view --json nameWithOwner -q .nameWithOwner 2>/dev/null)"; then
  skip "No GitHub remote found: push the repository to GitHub, then re-run this installer."
else
  say "Configuring GitHub repository $repo"

  (cd "$target" && bash .ai-team/scripts/setup-labels.sh "$repo" >/dev/null) && ok "labels created"

  can_create_prs="$(gh api "repos/$repo/actions/permissions/workflow" --jq .can_approve_pull_request_reviews 2>/dev/null || echo unknown)"
  if [[ "$can_create_prs" == "true" ]]; then
    ok "GitHub Actions may create pull requests"
  elif confirm "Allow GitHub Actions to create pull requests in $repo? (required for the Developer agent)"; then
    default_permissions="$(gh api "repos/$repo/actions/permissions/workflow" --jq .default_workflow_permissions 2>/dev/null || echo read)"
    gh api -X PUT "repos/$repo/actions/permissions/workflow" \
      -f "default_workflow_permissions=$default_permissions" -F can_approve_pull_request_reviews=true >/dev/null \
      && ok "GitHub Actions may create pull requests" \
      || skip "could not change it; enable it in Settings → Actions → General"
  else
    skip "enable 'Allow GitHub Actions to create and approve pull requests' in Settings → Actions → General"
  fi

  if gh secret list --repo "$repo" 2>/dev/null | grep -q '^CLAUDE_CODE_OAUTH_TOKEN'; then
    ok "secret CLAUDE_CODE_OAUTH_TOKEN is set"
  elif ! $assume_yes && confirm "Set the CLAUDE_CODE_OAUTH_TOKEN secret now? (run 'claude setup-token' in another terminal first)"; then
    gh secret set CLAUDE_CODE_OAUTH_TOKEN --repo "$repo" && ok "secret CLAUDE_CODE_OAUTH_TOKEN set"
  else
    skip "later: claude setup-token && gh secret set CLAUDE_CODE_OAUTH_TOKEN"
  fi
fi

# ------------------------------------------------------------------ 5. next steps
cat <<EOF

$(say "Done. Next steps:")
  1. Fill in .ai-team/config.yml (project description, commands) and the "Project notes" in CLAUDE.md.
  2. Commit and push to your default branch:
       git add -A && git commit -m "chore: add Claudemates" && git push
  3. Open a new issue with the "Requirement (Claudemates)" form, or run /requirement in Claude Code.

  Docs: docs/ai-team/ · Status any time: comment /status on an issue.
EOF
