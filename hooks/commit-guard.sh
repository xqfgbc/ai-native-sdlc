#!/usr/bin/env bash
# hooks/commit-guard.sh — PreToolUse guard: reject a non-conforming `git commit -m ...`
# BEFORE it runs, so the agent can fix the subject immediately instead of after commit-msg.
set -uo pipefail

HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HOOK_DIR/hook-input.sh"

hook_read_stdin
[ -n "$HOOK_PAYLOAD" ] || exit 0

cmd="$(hook_field command)"
case "$cmd" in *"git commit"*) ;; *) exit 0 ;; esac

msg=""
# --message=<value> (quoted or bare)
if [[ "$cmd" =~ --message=\"([^\"]*)\" ]]; then
  msg="${BASH_REMATCH[1]}"
elif [[ "$cmd" =~ --message=\'([^\']*)\' ]]; then
  msg="${BASH_REMATCH[1]}"
elif [[ "$cmd" =~ --message=([^[:space:]]+) ]]; then
  msg="${BASH_REMATCH[1]}"
# --message <value>
elif [[ "$cmd" =~ --message[[:space:]]+\"([^\"]*)\" ]]; then
  msg="${BASH_REMATCH[1]}"
elif [[ "$cmd" =~ --message[[:space:]]+\'([^\']*)\' ]]; then
  msg="${BASH_REMATCH[1]}"
elif [[ "$cmd" =~ --message[[:space:]]+([^[:space:]]+) ]]; then
  msg="${BASH_REMATCH[1]}"
# -m / -am / -sm ... with a separate value
elif [[ "$cmd" =~ (^|[[:space:]])-[a-zA-Z]*m[[:space:]]+\"([^\"]*)\" ]]; then
  msg="${BASH_REMATCH[2]}"
elif [[ "$cmd" =~ (^|[[:space:]])-[a-zA-Z]*m[[:space:]]+\'([^\']*)\' ]]; then
  msg="${BASH_REMATCH[2]}"
elif [[ "$cmd" =~ (^|[[:space:]])-[a-zA-Z]*m[[:space:]]+([^[:space:]]+) ]]; then
  msg="${BASH_REMATCH[2]}"
# -m"..." / -am"..." (attached)
elif [[ "$cmd" =~ (^|[[:space:]])-[a-zA-Z]*m\"([^\"]*)\" ]]; then
  msg="${BASH_REMATCH[2]}"
elif [[ "$cmd" =~ (^|[[:space:]])-[a-zA-Z]*m\'([^\']*)\' ]]; then
  msg="${BASH_REMATCH[2]}"
fi
[ -n "$msg" ] || exit 0   # editor or -F: the commit-msg hook is the backstop

first="${msg%%$'\n'*}"
if printf '%s' "$first" | grep -Eq '^\[[^]]+\] #[A-Za-z0-9._/-]+ (feat|fix|refactor|docs|chore|test|perf|ci|build|revert): .+'; then
  exit 0
fi

echo "commit-guard: commit subject must be '[<name>] #<ticket> <type>: <summary>'" >&2
echo "commit-guard: AI-generated code uses [AI-Agent]; no ticket uses #N/A." >&2
echo "commit-guard: example '[AI-Agent] #AC-1020 feat: add new processor for BMI3 calculation'." >&2
echo "commit-guard: got: ${first:-<empty>}" >&2
exit 2
