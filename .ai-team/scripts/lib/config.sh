#!/usr/bin/env bash
# Config access. Source this file (common.sh does it for you).
#
#   cfg <dotted.key> [default]   -> prints the value, or the default when missing/empty
#   cfg_true <dotted.key> [default] -> exit 0 when the value is "true"

_AI_TEAM_CONFIG_AWK="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/config.awk"

cfg() {
  local key="$1" default="${2-}"
  local file="${AI_TEAM_CONFIG:-${AI_TEAM_ROOT:-.}/.ai-team/config.yml}"
  local value=""
  if [[ -f "$file" ]]; then
    value="$(awk -v want="$key" -f "$_AI_TEAM_CONFIG_AWK" "$file")"
  fi
  if [[ -z "$value" ]]; then
    printf '%s' "$default"
  else
    printf '%s' "$value"
  fi
}

cfg_true() {
  [[ "$(cfg "$1" "${2:-false}")" == "true" ]]
}
