#!/usr/bin/env bash
#
# hooks/test-freeze.sh — during a bug-fix task (CLAUDE_FIX_TASK=1), block edits
# to test files so the agent cannot weaken the check on the code it is fixing.
# PreToolUse hook for Claude Code / Codex. Reads JSON on stdin; exit 2 blocks.
set -uo pipefail

HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HOOK_DIR/hook-input.sh"

fix_task=0
[ "${CLAUDE_FIX_TASK:-}" = "1" ] && fix_task=1
[ -n "${SDL_FIX_TASK:-}" ] && fix_task=1
[ "$fix_task" -eq 1 ] || exit 0

hook_read_stdin
hook_require_field file_path test-freeze
path="$HOOK_REQUIRED_VALUE"
case "$path" in
  src/test/*|src/itest/*)
    echo "Bug-fix task in progress: test files are frozen (write the failing test first, then fix the code without editing tests)." >&2
    exit 2
    ;;
esac
exit 0
