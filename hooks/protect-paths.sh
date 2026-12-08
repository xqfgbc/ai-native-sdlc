#!/usr/bin/env bash
#
# hooks/protect-paths.sh — blocks edits to generated / protected paths.
# Universal: git pre-commit (staged files) or agent PreToolUse (stdin JSON).
# Exit 0 = allow; exit 1 = block a git commit; exit 2 = block an agent tool.
set -uo pipefail

HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HOOK_DIR/hook-input.sh"

root="$(hook_repo_root)"

files=""
hook_read_stdin
if [ -n "$HOOK_PAYLOAD" ]; then
  hook_require_field file_path protect-paths
  [ -n "$HOOK_REQUIRED_VALUE" ] && files="$HOOK_REQUIRED_VALUE"
fi
if [ -z "$files" ]; then
  if hook_agent_mode; then
    hook_fail_closed protect-paths "agent event without a file path"
  fi
  files="$(git -C "$root" diff --cached --name-only --diff-filter=ACM 2>/dev/null || true)"
fi
[ -n "$files" ] || { echo "protect-paths: nothing to check"; exit 0; }

found=0
while IFS= read -r f; do
  [ -n "$f" ] || continue
  rel="${f#"$root"/}"
  # SDLC artifact trees contain a stage named "build"; they are not build output.
  case "$rel" in
    execution/*|loop/*|wiki/*|knowledge/*|intake/*|sync/*) continue ;;
  esac
  case "$rel" in
    build/*|*/.gradle/*|*/build/*|*/*/build/*|*/generated/*|src/gen/*)
      echo "BLOCKED: protected/generated path: $rel" >&2
      found=1
      ;;
  esac
done <<< "$files"

if [ "$found" -eq 0 ]; then
  echo "protect-paths: clean"
  exit 0
fi
hook_block
