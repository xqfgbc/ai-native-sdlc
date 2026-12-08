#!/usr/bin/env bash
#
# hooks/no-secrets.sh — deterministic secret scan. Universal: runs from the git
# pre-commit hook (see .githooks/pre-commit) and as an agent PreToolUse guard.
# Exit 0 = clean; exit 1 = findings (git commit blocked); exit 2 = agent tool blocked.
#
# Git mode: scans staged files. Agent-tool mode: scans the file in stdin JSON.
set -uo pipefail

HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HOOK_DIR/hook-input.sh"

root="$(hook_repo_root)"

files=""
hook_read_stdin
if [ -n "$HOOK_PAYLOAD" ]; then
  hook_require_field file_path no-secrets
  [ -n "$HOOK_REQUIRED_VALUE" ] && files="$HOOK_REQUIRED_VALUE"
fi
# Fall back to staged files (git mode).
if [ -z "$files" ]; then
  if hook_agent_mode; then
    hook_fail_closed no-secrets "agent event without a file path"
  fi
  files="$(git -C "$root" diff --cached --name-only --diff-filter=ACM 2>/dev/null || true)"
fi
[ -n "$files" ] && echo "$files" || { echo "no-secrets: nothing to scan"; exit 0; }

# Filename blocklist.
blocked_name='\.env$|\.pem$|\.key$|\.p12$|\.pfx$|id_rsa$|credentials$'
# Content patterns (one per line, ERE).
blocked_content='-----BEGIN [A-Z ]*PRIVATE KEY-----|AKIA[0-9A-Z]{16}|ASIA[0-9A-Z]{16}|aws_secret_access_key[[:space:]]*[:=][[:space:]]*[^[:space:]]+|ghp_[A-Za-z0-9]{20,}|gho_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|xox[baprs]-|sk-[A-Za-z0-9]{20,}'

found=0
while IFS= read -r f; do
  [ -n "$f" ] || continue
  case "$f" in
    build/*|*/.gradle/*|*/build/*) continue ;;  # ignored paths, not secret material
  esac
  rel="${f#"$root"/}"
  if printf '%s' "$rel" | grep -Eq "$blocked_name"; then
    echo "BLOCKED: secret-looking file staged: $rel" >&2
    found=1
    continue
  fi
  if [ -f "$f" ]; then
    # -e is required: the pattern starts with "-----BEGIN", which grep would
    # otherwise parse as an option.
    if grep -InE -e "$blocked_content" "$f" 2>/dev/null; then
      found=1
    fi
  fi
done <<< "$files"

if [ "$found" -ne 0 ]; then
  echo "no-secrets: remove secrets or add an approved exception (never commit them)." >&2
  hook_block
fi
echo "no-secrets: clean"
exit 0
