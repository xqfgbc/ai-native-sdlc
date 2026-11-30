#!/usr/bin/env bash
# scripts/change.sh — per-change scope manifest (declared paths + checks).
#
# A change manifest makes "what is allowed to change" explicit. No manifest means
# no restriction (backward compatible). Tests/docs/session-log are always allowed.
#
# Usage:
#   change.sh start --id <id> [--paths a,b] [--checks "cmd"] [--owner <name>]
#   change.sh list [--json]
#   change.sh show <id> [--json]
#   change.sh check [--staged|--range [base]] [--quiet]
#   change.sh close <id>
#   change.sh path
set -euo pipefail
ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
DIR="$ROOT/.sdlc/change"
NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
MF=""

pick_manifest() {
  local id="${SDL_CHANGE_ID:-}"
  if [ -n "$id" ]; then MF="$DIR/$id.json"; return 0; fi
  MF="$(ls -t "$DIR"/*.json 2>/dev/null | head -1 || true)"
}

allowed_file() { # <path> [manifest]
  local f="$1" m="${2:-$MF}" p
  case "$f" in
    src/test/*|src/itest/*|docs/*|sdlc/*|.sdlc/change/*|*.md) return 0 ;;
  esac
  [ -n "$m" ] && [ -f "$m" ] || return 1
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    case "$f" in $p) return 0 ;; esac
  done <<< "$(jq -r '.paths[]?' "$m" 2>/dev/null || true)"
  return 1
}

cmd="${1:-}"; shift || true
case "$cmd" in
  path) mkdir -p "$DIR"; echo "$DIR"; exit 0 ;;
esac

case "$cmd" in
  start)
    ID=""; PATHS=""; CHECKS=""; OWNER=""; JSON=0
    while [ $# -gt 0 ]; do
      case "$1" in
        --id) ID="${2:-}"; shift 2 ;;
        --paths) PATHS="${2:-}"; shift 2 ;;
        --checks) CHECKS="${2:-}"; shift 2 ;;
        --owner) OWNER="${2:-}"; shift 2 ;;
        --json) JSON=1; shift ;;
        *) echo "change: unknown option $1" >&2; exit 1 ;;
      esac
    done
    [ -n "$ID" ] || { echo "change: start needs --id" >&2; exit 1; }
    printf '%s' "$ID" | grep -qE '^[a-z0-9][a-z0-9-]*$' || {
      echo "change: id must be kebab-case" >&2; exit 1; }
    mkdir -p "$DIR"
    [ -f "$DIR/$ID.json" ] && { echo "change: manifest exists: $ID" >&2; exit 1; }
    PATHS_JSON="$(printf '%s' "$PATHS" | jq -R 'split(",")|map(select(length>0))')"
    [ -n "$PATHS_JSON" ] || PATHS_JSON='[]'
    CHECKS_JSON="$(printf '%s' "$CHECKS" | jq -R 'split(";")|map(select(length>0))')"
    [ -n "$CHECKS_JSON" ] || CHECKS_JSON='[]'
    jq -n --arg id "$ID" --arg owner "$OWNER" --arg at "$NOW" \
      --argjson paths "$PATHS_JSON" --argjson checks "$CHECKS_JSON" \
      '{apiVersion:"sdlc/v1",kind:"ChangeScope",id:$id,status:"active",
        paths:$paths,checks:$checks,owner:$owner,createdAt:$at}' > "$DIR/$ID.json"
    if [ "$JSON" = 1 ]; then jq . "$DIR/$ID.json"; else echo "change: started $ID"; fi
    ;;
  list)
    JSON=0; [ "${1:-}" = "--json" ] && JSON=1
    if [ "$JSON" = 1 ]; then
      jq -s '.' "$DIR"/*.json 2>/dev/null || echo '[]'
    else
      jq -r '"\(.id)  \(.status)  \(.paths|join(","))"' "$DIR"/*.json 2>/dev/null || true
    fi
    ;;
  show)
    ID="${1:-}"; JSON=0; [ "${2:-}" = "--json" ] && JSON=1
    [ -n "$ID" ] && [ -f "$DIR/$ID.json" ] || { echo "change: not found: ${ID:-<id>}" >&2; exit 1; }
    if [ "$JSON" = 1 ]; then jq . "$DIR/$ID.json"; else jq -r '"id: \(.id)\nstatus: \(.status)\npaths: \(.paths|join(", "))"' "$DIR/$ID.json"; fi
    ;;
  close)
    ID="${1:-}"; [ -n "$ID" ] || { echo "change: close needs an id" >&2; exit 1; }
    [ -f "$DIR/$ID.json" ] || { echo "change: not found: $ID" >&2; exit 1; }
    tmp="$(mktemp)"; jq --arg at "$NOW" '.status="closed" | .closedAt=$at' "$DIR/$ID.json" > "$tmp" && mv "$tmp" "$DIR/$ID.json"
    echo "change: closed $ID"
    ;;
  check)
    MODE=""; BASE=""; QUIET=0
    while [ $# -gt 0 ]; do
      case "$1" in
        --staged) MODE="staged"; shift ;;
        --range)
          MODE="range"
          if [ $# -ge 2 ] && [ "${2#-}" = "$2" ]; then BASE="$2"; shift 2; else shift; fi
          ;;
        --quiet) QUIET=1; shift ;;
        *) echo "change: unknown option $1" >&2; exit 1 ;;
      esac
    done
    pick_manifest
    if [ -z "$MF" ] || [ ! -f "$MF" ] || [ "$(jq -r '.status // "active"' "$MF")" = "closed" ]; then
      exit 0
    fi
    if [ "$MODE" = "staged" ]; then
      files="$(git diff --cached --name-only 2>/dev/null || true)"
    else
      if [ -z "$BASE" ]; then
        BASE="$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)"
      fi
      if [ -z "$BASE" ]; then
        [ "$QUIET" = 1 ] || echo "change: no upstream/base; range check skipped" >&2
        exit 0
      fi
      files="$(git diff --name-only "$BASE"...HEAD 2>/dev/null || true)"
    fi
    bad=0
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      allowed_file "$f" "$MF" || { echo "change: out of scope: $f (manifest $MF)" >&2; bad=1; }
    done <<< "$files"
    [ "$bad" -eq 0 ] || exit 1
    [ "$QUIET" = 1 ] || echo "change: scope check ok"
    ;;
  *) sed -n '2,18p' "$0" >&2; exit 1 ;;
esac
