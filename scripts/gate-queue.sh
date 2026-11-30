#!/usr/bin/env bash
# scripts/gate-queue.sh — deterministic gate work queue (control plane).
#
# A signed deterministic rule is not "done" until a gate exists. This queue is the
# AI-callable work list: promote-proposal.sh enqueues, an agent claims, implements
# the gate in the authoring repo, and closes with evidence.
#
# Usage:
#   gate-queue.sh add --proposal <id> --title <t> [--repo <authoring>] [--applies-to a,b]
#                [--priority P1|P2|P3] [--due YYYY-MM-DD] [--json]
#   gate-queue.sh list [--status open|in-progress|done|blocked] [--json]
#   gate-queue.sh show <id> [--json]
#   gate-queue.sh claim <id> --owner <name> [--json]
#   gate-queue.sh done <id> --evidence <text> [--json]
#   gate-queue.sh block <id> --reason <text> [--json]
#   gate-queue.sh due [--days N] [--json]
#   gate-queue.sh report
#   gate-queue.sh path
set -euo pipefail
ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
MGMT="$ROOT"
if [ -f "$ROOT/.sdlc/config.json" ]; then
  cand="$(jq -r '.managementRepo // empty' "$ROOT/.sdlc/config.json" 2>/dev/null || true)"
  [ -n "$cand" ] && [ -d "$cand" ] && MGMT="$cand"
fi
FILE="$MGMT/loop/04-build/gates/queue.json"
NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
TODAY="$(date -u +%Y-%m-%d)"

date_plus_days() {
  local n="$1"
  date -u -v+"${n}"d +%Y-%m-%d 2>/dev/null || date -u -d "+${n} days" +%Y-%m-%d
}

init() {
  mkdir -p "$(dirname "$FILE")"
  [ -f "$FILE" ] || printf '%s\n' '{"apiVersion":"sdlc/v1","kind":"GateQueue","updatedAt":"'"$NOW"'","items":[]}' > "$FILE"
}
write_registry() { # jq filter + args
  local filter="$1"; shift
  local tmp; tmp="$(mktemp)"
  jq --arg now "$NOW" "$@" "$filter | .updatedAt=\$now" "$FILE" > "$tmp" && mv "$tmp" "$FILE"
}

cmd="${1:-}"; shift || true
if [ "$cmd" = "path" ]; then init; echo "$FILE"; exit 0; fi
[ -n "$cmd" ] || { sed -n '2,20p' "$0" >&2; exit 1; }
init

case "$cmd" in
  add)
    PROP=""; TITLE=""; REPO="control-plane"; APPLIES=""; PRIORITY="P1"; DUE=""; JSON=0
    while [ $# -gt 0 ]; do
      case "$1" in
        --proposal) PROP="${2:-}"; shift 2 ;;
        --title) TITLE="${2:-}"; shift 2 ;;
        --repo) REPO="${2:-}"; shift 2 ;;
        --applies-to) APPLIES="${2:-}"; shift 2 ;;
        --priority) PRIORITY="${2:-}"; shift 2 ;;
        --due) DUE="${2:-}"; shift 2 ;;
        --json) JSON=1; shift ;;
        *) echo "gate-queue: unknown option $1" >&2; exit 1 ;;
      esac
    done
    [ -n "$PROP" ] && [ -n "$TITLE" ] || { echo "gate-queue: add needs --proposal and --title" >&2; exit 1; }
    case "$PRIORITY" in P1|P2|P3) ;; *) echo "gate-queue: priority must be P1|P2|P3" >&2; exit 1 ;; esac
    [ -n "$DUE" ] || DUE="$(date_plus_days 14)"
    ID="G-$PROP"
    APPLIES_JSON="$(printf '%s' "$APPLIES" | jq -R 'split(",")|map(select(length>0))')"
    [ -n "$APPLIES_JSON" ] || APPLIES_JSON='[]' 
    if jq -e --arg id "$ID" '[.items[]|select(.id==$id)]|length>0' "$FILE" >/dev/null 2>&1; then
      if [ "$JSON" = 1 ]; then jq --arg id "$ID" '.items[]|select(.id==$id)' "$FILE"
      else echo "gate-queue: $ID already queued"; fi
      exit 0
    fi
    write_registry '.items += [{id:$id,proposalId:$prop,title:$title,authoringRepo:$repo,
      appliesTo:$applies,priority:$priority,due:$due,status:"open",owner:"",evidence:"",
      createdAt:$now,updatedAt:$now}]' \
      --arg id "$ID" --arg prop "$PROP" --arg title "$TITLE" --arg repo "$REPO" \
      --argjson applies "$APPLIES_JSON" --arg priority "$PRIORITY" --arg due "$DUE"
    if [ "$JSON" = 1 ]; then jq --arg id "$ID" '.items[]|select(.id==$id)' "$FILE"
    else echo "gate-queue: queued $ID ($PRIORITY) $TITLE"; fi
    ;;
  list)
    STATUS=""; JSON=0
    while [ $# -gt 0 ]; do
      case "$1" in
        --status) STATUS="${2:-}"; shift 2 ;;
        --json) JSON=1; shift ;;
        *) echo "gate-queue: unknown option $1" >&2; exit 1 ;;
      esac
    done
    if [ "$JSON" = 1 ]; then
      jq --arg st "$STATUS" '[.items[]|select($st=="" or .status==$st)]|sort_by(.priority,.createdAt)' "$FILE"
    else
      jq -r --arg st "$STATUS" '.items[]|select($st=="" or .status==$st)
        |"\(.id)  \(.priority)  \(.status)  due=\(.due // "-")  \(.authoringRepo)  \(.title)"' "$FILE"
    fi
    ;;
  show)
    ID="${1:-}"; JSON=0; [ "${2:-}" = "--json" ] && JSON=1
    [ -n "$ID" ] || { echo "gate-queue: show needs an id" >&2; exit 1; }
    if [ "$JSON" = 1 ]; then jq --arg id "$ID" '.items[]|select(.id==$id)' "$FILE"
    else jq -r --arg id "$ID" '.items[]|select(.id==$id)
      |"\(.id)\n  status: \(.status)\n  due: \(.due // "-")\n  repo: \(.authoringRepo)\n  appliesTo: \([.appliesTo[]]|join(", "))\n  evidence: \(.evidence // "")\n  owner: \(.owner // "")"' "$FILE"; fi
    ;;
  due)
    DAYS=0; JSON=0
    while [ $# -gt 0 ]; do
      case "$1" in
        --days) DAYS="${2:-}"; shift 2 ;;
        --json) JSON=1; shift ;;
        *) echo "gate-queue: unknown option $1" >&2; exit 1 ;;
      esac
    done
    LIMIT="$(date_plus_days "$DAYS")"
    if [ "$JSON" = 1 ]; then
      jq --arg limit "$LIMIT" '[.items[]
        |select((.status=="open" or .status=="in-progress" or .status=="blocked")
                and (.due // "") != "" and .due <= $limit)]|sort_by(.due)' "$FILE"
    else
      jq -r --arg limit "$LIMIT" '.items[]
        |select((.status=="open" or .status=="in-progress" or .status=="blocked")
                and (.due // "") != "" and .due <= $limit)
        |"\(.id)  due=\(.due)  \(.priority)  \(.status)  \(.title)"' "$FILE" | sort
    fi
    ;;
  report)
    echo "# Gate queue — $TODAY"; echo
    echo "## Open by priority"; echo
    jq -r '[.items[]|select(.status=="open" or .status=="in-progress" or .status=="blocked")]
      |sort_by(.priority,.due)|group_by(.priority)|.[]
      |"### \(.[0].priority) (\(length))","",(.[]|"- \(.id) due=\(.due // "-") [\(.status)] — \(.title)"),""' "$FILE"
    echo "## Overdue"; echo
    jq -r --arg today "$TODAY" '[.items[]
      |select((.status=="open" or .status=="in-progress" or .status=="blocked")
              and (.due // "") != "" and .due < $today)]
      |if length==0 then "_None._" else (.[]|"- \(.id) due=\(.due) \(.priority) — \(.title)") end' "$FILE"
    ;;
  claim)
    ID="${1:-}"; shift || true; OWNER=""; JSON=0
    while [ $# -gt 0 ]; do
      case "$1" in
        --owner) OWNER="${2:-}"; shift 2 ;;
        --json) JSON=1; shift ;;
        *) echo "gate-queue: unknown option $1" >&2; exit 1 ;;
      esac
    done
    [ -n "$ID" ] && [ -n "$OWNER" ] || { echo "gate-queue: claim needs <id> --owner" >&2; exit 1; }
    write_registry '(.items[]|select(.id==$id)) |= (.status="in-progress" | .owner=$owner)' --arg id "$ID" --arg owner "$OWNER"
    if [ "$JSON" = 1 ]; then jq --arg id "$ID" '.items[]|select(.id==$id)' "$FILE"; else echo "gate-queue: $ID in-progress ($OWNER)"; fi
    ;;
  done)
    ID="${1:-}"; shift || true; EVIDENCE=""; JSON=0
    while [ $# -gt 0 ]; do
      case "$1" in
        --evidence) EVIDENCE="${2:-}"; shift 2 ;;
        --json) JSON=1; shift ;;
        *) echo "gate-queue: unknown option $1" >&2; exit 1 ;;
      esac
    done
    [ -n "$ID" ] && [ -n "$EVIDENCE" ] || { echo "gate-queue: done needs <id> --evidence" >&2; exit 1; }
    # A project gate that is not applied to its services is not done.
    if [ -f scripts/sync-project-gates.sh ] && ls guardrails/*/manifest.json >/dev/null 2>&1; then
      if ! bash scripts/sync-project-gates.sh "$MGMT" --check >/dev/null 2>&1; then
        echo "gate-queue: project gates are out of sync; run scripts/sync-project-gates.sh $MGMT --write first" >&2
        exit 1
      fi
    fi
    write_registry '(.items[]|select(.id==$id)) |= (.status="done" | .evidence=$ev | .closedAt=$now)' --arg id "$ID" --arg ev "$EVIDENCE"
    if [ "$JSON" = 1 ]; then jq --arg id "$ID" '.items[]|select(.id==$id)' "$FILE"; else echo "gate-queue: closed $ID"; fi
    ;;
  block)
    ID="${1:-}"; shift || true; REASON=""; JSON=0
    while [ $# -gt 0 ]; do
      case "$1" in
        --reason) REASON="${2:-}"; shift 2 ;;
        --json) JSON=1; shift ;;
        *) echo "gate-queue: unknown option $1" >&2; exit 1 ;;
      esac
    done
    [ -n "$ID" ] && [ -n "$REASON" ] || { echo "gate-queue: block needs <id> --reason" >&2; exit 1; }
    write_registry '(.items[]|select(.id==$id)) |= (.status="blocked" | .blockedReason=$r)' --arg id "$ID" --arg r "$REASON"
    if [ "$JSON" = 1 ]; then jq --arg id "$ID" '.items[]|select(.id==$id)' "$FILE"; else echo "gate-queue: blocked $ID"; fi
    ;;
  *) sed -n '2,20p' "$0" >&2; exit 1 ;;
esac
