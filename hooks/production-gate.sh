#!/usr/bin/env bash
#
# hooks/production-gate.sh — convenience approval gate for production-changing
# commands. PreToolUse (Bash) hook for Claude Code / Codex. Reads JSON on stdin;
# exit 2 blocks the action (message goes to the agent).
#
# This is a fast local guard, not the authoritative policy: GitOps/CI and branch
# protection remain the source of truth. It intentionally requires BOTH a
# production marker and a mutating command, so read-only prod debugging passes.

set -uo pipefail

HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HOOK_DIR/hook-input.sh"

hook_read_stdin
hook_require_field command production-gate
cmd="$HOOK_REQUIRED_VALUE"
[ -n "$cmd" ] || exit 0

lower="$(printf '%s' "$cmd" | tr '[:upper:]' '[:lower:]')"

production=0
case "$lower" in
  *production*|*overlays/prod*|*namespace*prod*|*-n[[:space:]]prod*|*--context*prod*|*/prod/*|*_prod_*)
    production=1 ;;
esac

mutating=0
case "$lower" in
  *kubectl*apply*|*kubectl*delete*|*kubectl*patch*|*kubectl*rollout*|*kubectl*scale*|\
  *helm*upgrade*|*helm*install*|*helm*uninstall*|\
  *flux*reconcile*|*flux*suspend*|*flux*resume*|\
  *terraform*apply*|*terraform*destroy*|\
  *argocd*app*sync*|*aws*ecs*update-service*|*deploy*)
    mutating=1 ;;
esac

if [ "$production" -eq 1 ] && [ "$mutating" -eq 1 ]; then
  if [ -z "${RELEASE_APPROVAL:-}" ]; then
    echo "Production-changing command requires a release authorization (set RELEASE_APPROVAL to the named approver's sign-off). GitOps/CI policy remains authoritative." >&2
    exit 2
  fi
  echo "Production-changing command authorized by: ${RELEASE_APPROVAL} (local convenience gate)" >&2
fi
exit 0
