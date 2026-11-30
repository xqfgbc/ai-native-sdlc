#!/usr/bin/env bash
# scripts/promote-local-cognition.sh — turn an S1 cross-service candidate into a
# draft S2 proposal. The statement is intentionally empty: a human writes the
# normative text and signs off; this script never activates anything.
#
# Usage: promote-local-cognition.sh <management-repo> <candidate-index|key> [--json]
set -euo pipefail
MGMT="."; CAND=""; JSON=0; POS=0
while [ $# -gt 0 ]; do
  case "$1" in
    --json) JSON=1; shift ;;
    -*) echo "promote-local-cognition: unknown option $1" >&2; exit 1 ;;
    *) if [ "$POS" -eq 0 ]; then MGMT="$1"; else CAND="$1"; fi; POS=$((POS+1)); shift ;;
  esac
done
[ -n "$CAND" ] || { echo "usage: promote-local-cognition.sh <management-repo> <index|key> [--json]" >&2; exit 1; }
[ -d "$MGMT" ] || { echo "promote-local-cognition: not a directory: $MGMT" >&2; exit 1; }
MGMT_ABS="$(cd "$MGMT" && pwd)"
REPORT="$(cd "$MGMT_ABS" && bash scripts/local-cognition-report.sh . --json 2>/dev/null || true)"
[ -n "$REPORT" ] || { echo "promote-local-cognition: no local cognition report" >&2; exit 1; }

if printf '%s' "$CAND" | grep -qE '^[0-9]+$'; then
  PICK="$(printf '%s' "$REPORT" | jq -c --argjson i "$CAND" '.promotionCandidates[$i] // empty')"
else
  PICK="$(printf '%s' "$REPORT" | jq -c --arg k "$CAND" '[.promotionCandidates[]|select(.key==$k)]|first // empty')"
fi
[ -n "$PICK" ] && [ "$PICK" != "null" ] || { echo "promote-local-cognition: candidate not found: $CAND" >&2; exit 1; }

KEY="$(printf '%s' "$PICK" | jq -r '.key')"
KIND="$(printf '%s' "$PICK" | jq -r '.kind')"
SLUG="$(printf '%s' "$KEY" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-*//; s/-*$//' | cut -c1-50)"
ID="P-local-${SLUG:-candidate}"
PROP="$MGMT_ABS/knowledge/proposals/$ID.json"
mkdir -p "$MGMT_ABS/knowledge/proposals"
if [ -f "$PROP" ]; then
  echo "promote-local-cognition: proposal already exists: $PROP" >&2
  exit 1
fi

NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
jq -n --arg id "$ID" --arg kind "$KIND" --arg key "$KEY" --arg at "$NOW" \
  --argjson candidate "$PICK" '
  {apiVersion:"sdlc/v1", kind:"KnowledgeProposal", id:$id, type:"constraint",
   scope:"project", title:$key, statement:"", status:"proposed",
   source:"local-cognition", candidate:{kind:$kind,key:$key,
     services:($candidate.services // [])},
   provenance:($candidate.items // []),
   recommendation:"human fills the statement and signs off; never auto-activate",
   createdAt:$at}' > "$PROP"
if [ "$JSON" = 1 ]; then
  jq --arg file "$PROP" '. + {file:$file}' "$PROP"
else
  echo "promote-local-cognition: draft -> $PROP (statement empty; human sign-off required)"
fi
