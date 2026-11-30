#!/usr/bin/env bash
# scripts/e2e-knowledge-loop.sh — end-to-end verification of the knowledge loop
# in a throwaway project (no real repos, no Docker, no network).
#
# Covers: S1 local cognition -> collect -> analyze -> review -> sign-off -> gate
# queue -> guardrails sync -> distribution -> report chain/tamper -> retire ->
# reject tombstone -> final strict validation.
#
# The sign-off step uses a test owner; real projects still require a human.
#
# Usage: e2e-knowledge-loop.sh [--keep] [--json]
#   --keep  keep the temporary workspace (also kept on failure)
#   --json  print only a JSON summary on stdout (stage logs go to stderr)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KEEP=0; JSON=0
while [ $# -gt 0 ]; do
  case "$1" in
    --keep) KEEP=1; shift ;;
    --json) JSON=1; shift ;;
    *) echo "e2e-knowledge-loop: unknown option $1" >&2; exit 1 ;;
  esac
done
TMP="$(mktemp -d)"
MGMT="$TMP/e2e-control-plane"
SVC="$TMP/e2e-order-service-management"
cleanup() { [ "$KEEP" = "1" ] || rm -rf "$TMP"; }
trap cleanup EXIT
say() { if [ "$JSON" = 1 ]; then printf '%s\n' "$*" >&2; else printf '%s\n' "$*"; fi; }
step() { say ""; say "== $*"; }
die() { echo "E2E FAILED: $*" >&2; echo "temp kept at $TMP" >&2; KEEP=1; exit 1; }

step "0. scaffold project + service"
"$ROOT/scripts/new-project.sh" e2e "$MGMT" >/dev/null
"$ROOT/scripts/new-service-repo.sh" business order-service "$MGMT" "$SVC" >/dev/null
say "project=$MGMT"
say "service=$SVC"

step "1. capture: S1 local rule + [learn] commit"
( cd "$SVC" && bash scripts/local-cognition.sh add \
  --statement "order 名称必须非空" --problem "空名称导致下游失败" \
  --origin-type incident --origin-ref E2E-1 --enforcement deterministic \
  --gate-type archunit --gate-name noEmptyOrderName \
  --gate-path src/test/java/E2eGate.java --owner e2e-tester >/dev/null )
( cd "$SVC" && echo "e2e" >> README.md && git add -A \
  && git commit -q -m "[AI-Agent] #N/A feat: e2e loop probe [learn] prefer explicit e2e rule" )
local_id="$( cd "$SVC" && bash scripts/local-cognition.sh list --json | jq -r '.[0].id' )"
say "local rule: $local_id"

step "2. collect/upload"
( cd "$SVC" && bash .sdlc/collect.sh >/dev/null )
report="$(find "$MGMT/execution" -name '*.json' | head -1)"
[ -n "$report" ] || die "no report uploaded"
[ "$(jq '.spec.localCognition|length' "$report")" = "1" ] || die "local evidence missing"
if grep -q "order 名称必须非空" "$report"; then die "local statement leaked"; fi
say "report=$(basename "$report") localEvidence=$(jq '.spec.localCognition|length' "$report")"

step "3. analyze"
( cd "$MGMT" && bash scripts/analyze-reports.sh . >/dev/null )
prop="$(cd "$MGMT" && ls knowledge/proposals/*.json | head -1 | xargs -n1 basename | sed 's/\.json$//')"
[ -n "$prop" ] || die "no proposal"
say "proposal=$prop scope=$(jq -r .scope "$MGMT/knowledge/proposals/$prop.json")"

step "4. AI pre-judgement + clustering"
( cd "$MGMT" && bash scripts/review-proposals.sh . >/dev/null && bash scripts/review-proposals.sh cluster >/dev/null )
say "AI suggestion=$(jq -r '.ai.suggestion' "$MGMT/knowledge/reviews/$prop.json")"

step "5. human sign-off (simulated owner in this throwaway project)"
( cd "$MGMT" && bash scripts/promote-proposal.sh . "$prop" e2e-tester deterministic >/dev/null )
packv="$(jq -r '.metadata.version' "$MGMT/knowledge/pack.json")"
open="$(cd "$MGMT" && bash scripts/gate-queue.sh list --status open --json | jq 'length')"
[ "$open" = "1" ] || die "gate task not queued"
say "pack=v$packv openGateTasks=$open"

step "6. implement + sync one project gate, close with evidence"
( cd "$MGMT" && mkdir -p "guardrails/gate-$prop/files" \
  && printf '// e2e gate\n' > "guardrails/gate-$prop/files/E2eGate.java" \
  && jq -n --arg id "$prop" '{id:("gate-"+$id),proposalId:$id,appliesTo:["order-service"],
       files:[{src:"files/E2eGate.java",dest:"src/test/java/E2eGate.java"}],status:"active"}' \
       > "guardrails/gate-$prop/manifest.json" \
  && bash scripts/sync-project-gates.sh . --write >/dev/null \
  && bash scripts/gate-queue.sh done "G-$prop" --evidence "E2eGate.java + validate --strict" >/dev/null )
[ -f "$SVC/src/test/java/E2eGate.java" ] || die "project gate not synced"
( cd "$MGMT" && bash scripts/validate-project.sh . --strict >/dev/null ) || die "strict validate after gate"
say "gate synced; strict validate OK"

step "7. distribute cognition"
( cd "$MGMT" && bash scripts/sync-cognition.sh . "$SVC" >/dev/null )
pinned="$(jq -r '.cognitionPack.version' "$SVC/service.json")"
grep -q "$prop" "$SVC/CLAUDE.md" || die "rule not rendered in service"
say "service pinned=v$pinned rule rendered"

step "8. report hash chain + tamper detection"
( cd "$SVC" && echo "chain" >> README.md && git add -A \
  && git commit -q -m "[AI-Agent] #N/A chore: e2e chain probe" \
  && bash .sdlc/collect.sh >/dev/null )
( cd "$MGMT" && bash scripts/analyze-reports.sh . >/dev/null )
( cd "$MGMT" && bash scripts/verify-report-chain.sh . --json 2>/dev/null | jq -e '.ok==true' >/dev/null ) || die "chain not ok"
first_report="$(for f in "$MGMT"/execution/*/*/reports/*.json; do printf '%s\t%s\n' "$(jq -r .metadata.createdAt "$f")" "$f"; done | sort | head -1 | cut -f2)"
cp "$first_report" "$TMP/report.bak"
jq '.spec.facts.commits=[]' "$first_report" > "$TMP/r.tmp" && mv "$TMP/r.tmp" "$first_report"
if ( cd "$MGMT" && bash scripts/verify-report-chain.sh . >/dev/null 2>&1 ); then die "tamper not detected"; fi
cp "$TMP/report.bak" "$first_report"
say "chain OK; tamper detected"

step "9. retire the rule and clean the service"
( cd "$MGMT" && bash scripts/retire-cognition.sh . "$prop" e2e-tester --reason "e2e retirement" >/dev/null )
[ "$(jq -r --arg id "$prop" '.items[]|select(.id==$id)|.status' "$MGMT/knowledge/pack.json")" = "retired" ] || die "retire status"
( cd "$MGMT" && bash scripts/sync-cognition.sh . "$SVC" >/dev/null \
  && bash scripts/sync-project-gates.sh . --write >/dev/null )
if grep -q "$prop" "$SVC/CLAUDE.md"; then die "retired rule still rendered"; fi
[ ! -f "$SVC/src/test/java/E2eGate.java" ] || die "retired gate file not pruned"
( cd "$MGMT" && bash scripts/validate-project.sh . --strict >/dev/null ) || die "strict validate after retire"
say "retired; service block and gate file cleaned; strict validate OK"

step "10. rejection tombstone survives analyzer"
( cd "$SVC" && echo "reject" >> README.md && git add -A \
  && git commit -q -m "[AI-Agent] #N/A feat: e2e reject probe [learn] prefer reject probe" \
  && bash .sdlc/collect.sh >/dev/null )
( cd "$MGMT" && bash scripts/analyze-reports.sh . >/dev/null )
rej="$(cd "$MGMT" && ls knowledge/proposals/P-order-service-prefer-reject-probe.json | xargs -n1 basename | sed 's/\.json$//')"
( cd "$MGMT" && bash scripts/review-proposals.sh reject "$rej" --owner e2e-tester --reason "e2e duplicate" >/dev/null )
( cd "$MGMT" && bash scripts/analyze-reports.sh . >/dev/null )
[ "$(jq -r .status "$MGMT/knowledge/proposals/$rej.json")" = "rejected" ] || die "rejected tombstone lost"
say "rejected $rej; analyzer kept the tombstone"

step "11. final verification"
( cd "$MGMT" && bash scripts/verify-report-chain.sh . --json 2>/dev/null | jq -e '.ok==true' >/dev/null ) || die "final chain"
( cd "$MGMT" && bash scripts/validate-project.sh . --strict >/dev/null ) || die "final strict validate"
say "chain OK; strict validate OK"

final_pack="$(jq -r '.metadata.version' "$MGMT/knowledge/pack.json")"
reports="$(find "$MGMT/execution" -name '*.json' | wc -l | tr -d ' ')"
active="$(jq '[.items[]|select(.status=="active")]|length' "$MGMT/knowledge/pack.json")"
retired="$(jq '[.items[]|select(.status=="retired")]|length' "$MGMT/knowledge/pack.json")"
if [ "$JSON" = 1 ]; then
  jq -n --arg pack "$final_pack" --argjson active "$active" --argjson retired "$retired" \
    --argjson reports "$reports" --arg tmp "$TMP" \
    '{ok:true,packVersion:$pack,active:$active,retired:$retired,reports:$reports,temp:$tmp}'
else
  echo
  echo "E2E PASS"
  echo "  pack: $final_pack"
  echo "  active: $active"
  echo "  retired: $retired"
  echo "  reports: $reports"
  [ "$KEEP" = 1 ] && echo "  temp: $TMP"
fi
