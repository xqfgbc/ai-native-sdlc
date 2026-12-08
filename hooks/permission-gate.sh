#!/usr/bin/env bash
#
# hooks/permission-gate.sh — three-tier command policy for agent Bash calls.
#
# Policy: sdlc/permissions.json (service) or config/permissions.json (framework).
# Tiers: always -> allow, ask -> require a human (force/delete pushes may use a
# signed push-approval token), never -> block. Normal pushes to non-release
# branches are allowed; release* is blocked by the git pre-push hook (PR only).
# Read-only/verification commands stay frictionless; package install, deploy,
# cloud and destructive push actions are gated.
#
# PreToolUse (Bash) hook for Claude Code / Codex. Exit 2 blocks the action.
set -uo pipefail

HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HOOK_DIR/hook-input.sh"

root="$(hook_repo_root)"
policy="$root/sdlc/permissions.json"
[ -f "$policy" ] || policy="$root/config/permissions.json"

hook_read_stdin
hook_require_field command permission-gate
cmd="$HOOK_REQUIRED_VALUE"
[ -n "$cmd" ] || exit 0

tier() { # <name>
  if [ -f "$policy" ]; then
    jq -r --arg t "$1" '.tiers[$t][]? // empty' "$policy" 2>/dev/null
  fi
}

matches() { # <patterns> <command>
  local pat
  while IFS= read -r pat; do
    [ -n "$pat" ] || continue
    case "$2" in $pat) return 0 ;; esac
  done <<< "$1"
  return 1
}

if matches "$(tier never)" "$cmd"; then
  echo "permission-gate: command is in the 'never' tier" >&2
  exit 2
fi

if matches "$(tier ask)" "$cmd"; then
  case "$cmd" in
    git\ push*)
      if [ -f "$root/scripts/push-approval.sh" ] \
         && bash "$root/scripts/push-approval.sh" verify --quiet >/dev/null 2>&1; then
        exit 0
      fi
      echo "permission-gate: force/delete push needs a human approval token; ask the human to run scripts/push-approval.sh approve --owner <name>" >&2
      exit 2
      ;;
    *)
      echo "permission-gate: command requires human approval; run it yourself or ask the human" >&2
      exit 2
      ;;
  esac
fi

# Explicit allow or unknown: keep normal development work frictionless.
exit 0
