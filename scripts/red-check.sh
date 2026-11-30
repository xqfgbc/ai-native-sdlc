#!/usr/bin/env bash
# scripts/red-check.sh — red-first evidence for bug fixes.
#
# A fix task must first show a failing test whose failure is an assertion, not a
# compile/import error. The evidence is local (gitignored) and checked by pre-push
# when SDL_FIX_TASK (or CLAUDE_FIX_TASK) is set.
#
# Usage:
#   red-check.sh run --task <id> [--json] -- <command...>
#   red-check.sh check --task <id> [--quiet] [--json]
#   red-check.sh path
set -euo pipefail
ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
DIR="$ROOT/.sdlc/red"
NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
cmd="${1:-}"; shift || true
case "$cmd" in
  path) mkdir -p "$DIR"; echo "$DIR"; exit 0 ;;
  run)
    TASK=""; JSON=0
    while [ $# -gt 0 ]; do
      case "$1" in
        --task) TASK="${2:-}"; shift 2 ;;
        --json) JSON=1; shift ;;
        --) shift; break ;;
        *) echo "red-check: unknown option $1" >&2; exit 1 ;;
      esac
    done
    [ -n "$TASK" ] || { echo "red-check: run needs --task" >&2; exit 1; }
    [ $# -gt 0 ] || { echo "red-check: missing test command after --" >&2; exit 1; }
    printf '%s' "$TASK" | grep -qE '^[A-Za-z0-9._-]+$' || { echo "red-check: invalid task id" >&2; exit 1; }
    out="$(mktemp)"
    set +e
    "$@" > "$out" 2>&1
    rc=$?
    set -e
    if [ "$rc" -eq 0 ]; then
      echo "red-check: test passed; a red test must fail first" >&2; rm -f "$out"; exit 1
    fi
    if grep -qiE 'cannot find symbol|compilation failure|compilation failed|package .* does not exist|error: cannot find|BUILD FAILED.*compil' "$out"; then
      echo "red-check: failure is a compile/import error, not an assertion" >&2; rm -f "$out"; exit 1
    fi
    if ! grep -qiE 'AssertionError|AssertionFailedError|Assertion failed|expected[: ]|FAILED' "$out"; then
      echo "red-check: no assertion failure detected in output" >&2; rm -f "$out"; exit 1
    fi
    mkdir -p "$DIR"
    h="$( (command -v sha256sum >/dev/null && sha256sum "$out" || shasum -a 256 "$out") | awk '{print $1}')"
    snap="$(head -c 400 "$out" | tr '\n' ' ')"
    jq -n --arg task "$TASK" --arg cmd "$*" --argjson rc "$rc" --arg at "$NOW" \
      --arg head "$(git rev-parse HEAD 2>/dev/null || true)" --arg h "$h" --arg snap "$snap" \
      '{apiVersion:"sdlc/v1",kind:"RedEvidence",task:$task,command:$cmd,exitCode:$rc,
        head:$head,outputSha256:$h,outputSnippet:$snap,createdAt:$at}' > "$DIR/$TASK.json"
    rm -f "$out"
    if [ "$JSON" = 1 ]; then jq . "$DIR/$TASK.json"; else echo "red-check: recorded red evidence for $TASK"; fi
    ;;
  check)
    TASK=""; QUIET=0; JSON=0
    while [ $# -gt 0 ]; do
      case "$1" in
        --task) TASK="${2:-}"; shift 2 ;;
        --quiet) QUIET=1; shift ;;
        --json) JSON=1; shift ;;
        *) echo "red-check: unknown option $1" >&2; exit 1 ;;
      esac
    done
    [ -n "$TASK" ] || { echo "red-check: check needs --task" >&2; exit 1; }
    f="$DIR/$TASK.json"
    if [ ! -f "$f" ] || [ "$(jq -r '.task // ""' "$f" 2>/dev/null)" != "$TASK" ]; then
      [ "$QUIET" = 1 ] || echo "red-check: no red evidence for $TASK" >&2
      [ "$JSON" = 1 ] && jq -n --arg t "$TASK" '{task:$t,ok:false,reason:"missing"}'
      exit 1
    fi
    # Evidence recorded before the fix must still belong to this branch history.
    # An unrelated/stale baseline is not proof that the test failed for this change.
    ev_head="$(jq -r '.head // ""' "$f" 2>/dev/null || true)"
    if [ -n "$ev_head" ]; then
      if ! git cat-file -e "${ev_head}^{commit}" 2>/dev/null; then
        [ "$QUIET" = 1 ] || echo "red-check: evidence head $ev_head is not a commit in this repo" >&2
        [ "$JSON" = 1 ] && jq -n --arg t "$TASK" --arg h "$ev_head" '{task:$t,ok:false,reason:"unknown-head",head:$h}'
        exit 1
      fi
      if ! git merge-base --is-ancestor "$ev_head" HEAD 2>/dev/null; then
        [ "$QUIET" = 1 ] || echo "red-check: evidence head $ev_head is not an ancestor of HEAD; re-record the red test" >&2
        [ "$JSON" = 1 ] && jq -n --arg t "$TASK" --arg h "$ev_head" '{task:$t,ok:false,reason:"stale-head",head:$h}'
        exit 1
      fi
    fi
    if [ "$JSON" = 1 ]; then jq '. + {ok:true}' "$f"; else [ "$QUIET" = 1 ] || echo "red-check: $TASK ok"; fi
    exit 0
    ;;
  *) sed -n '2,14p' "$0" >&2; exit 1 ;;
esac
