#!/usr/bin/env bash
# scripts/test-quality.sh <service-repo> [--coverage-only] [--flaky-runs N] [--test-cmd "..."] [--json]
# Behavior harness v1: flaky detection + coverage threshold. Mutation runs only
# when enabled in sdlc/test-quality.json and the project has a pitest task.
set -euo pipefail
REPO="."; FLAKY=""; COVERAGE_ONLY=0; TEST_CMD=""; JSON=0
while [ $# -gt 0 ]; do
  case "$1" in
    --flaky-runs) FLAKY="${2:-}"; shift 2 ;;
    --coverage-only) COVERAGE_ONLY=1; shift ;;
    --test-cmd) TEST_CMD="${2:-}"; shift 2 ;;
    --json) JSON=1; shift ;;
    -*) echo "test-quality: unknown option $1" >&2; exit 1 ;;
    *) REPO="$1"; shift ;;
  esac
done
cd "$REPO"
ROOT="$(pwd)"
CFG="sdlc/test-quality.json"
[ -f "$CFG" ] || CFG="/dev/null"
cfg() { jq -r ".$1 // empty" "$CFG" 2>/dev/null || true; }
[ -n "$FLAKY" ] || FLAKY="$(cfg flakyRuns)"; [ -n "$FLAKY" ] || FLAKY=3
COVERAGE_MIN="$(cfg coverageMin)"; [ -n "$COVERAGE_MIN" ] || COVERAGE_MIN=0
MUTATION="$(cfg mutationEnabled)"; [ -n "$MUTATION" ] || MUTATION=false

results="[]"; failed=0
if [ "$COVERAGE_ONLY" != "1" ]; then
  statuses=""
  if [ -n "$TEST_CMD" ]; then
    for i in $(seq 1 "$FLAKY"); do
      rc=0; bash -c "$TEST_CMD" >/tmp/test-quality-$i.log 2>&1 || rc=$?
      statuses+="$rc"$'\n'
    done
  elif [ -x ./gradlew ]; then
    for i in $(seq 1 "$FLAKY"); do
      rc=0; ./gradlew test --rerun-tasks >/tmp/test-quality-$i.log 2>&1 || rc=$?
      statuses+="$rc"$'\n'
    done
  else
    echo "test-quality: no --test-cmd and no ./gradlew" >&2; exit 2
  fi
  distinct="$(printf '%s' "$statuses" | sort -u | grep -c . || true)"
  ok=true; [ "$distinct" -le 1 ] || { ok=false; failed=1; }
  results="$(printf '%s' "$results" | jq --argjson ok "$ok" --argjson n "$FLAKY" --arg s "$statuses" \
    '. + [{check:"flaky",ok:$ok,runs:$n,statuses:($s|split("\n")|map(select(length>0)))}]')"
fi

COVERAGE_FILE="build/reports/jacoco/test/jacocoTestReport.xml"
if [ -f "$COVERAGE_FILE" ]; then
  read -r covered missed < <(python3 - "$COVERAGE_FILE" <<'PY'
import sys, xml.etree.ElementTree as ET
root=ET.parse(sys.argv[1]).getroot()
for c in root.findall('.//counter'):
    if c.get('type')=='LINE':
        print(c.get('covered','0'), c.get('missed','0')); break
PY
)
  covered="${covered:-0}"; missed="${missed:-0}"
  pct="$(python3 -c "print(round(100*$covered/($covered+$missed),1) if ($covered+$missed) else 0)")"
  ok=true; python3 -c "exit(0 if $pct >= $COVERAGE_MIN else 1)" || { ok=false; failed=1; }
  results="$(printf '%s' "$results" | jq --argjson ok "$ok" --argjson p "$pct" --argjson min "$COVERAGE_MIN" \
    '. + [{check:"coverage",ok:$ok,linesPercent:$p,min:$min}]')"
elif python3 -c "exit(0 if $COVERAGE_MIN > 0 else 1)"; then
  results="$(printf '%s' "$results" | jq --argjson min "$COVERAGE_MIN" \
    '. + [{check:"coverage",ok:false,error:"no JaCoCo report",min:$min}]')"
  failed=1
else
  results="$(printf '%s' "$results" | jq '. + [{check:"coverage",ok:true,skipped:true,reason:"coverageMin=0"}]')"
fi

if [ "$MUTATION" = "true" ]; then
  if ./gradlew tasks --all 2>/dev/null | grep -q '^pitest'; then
    rc=0; ./gradlew pitest >/tmp/test-quality-pitest.log 2>&1 || rc=$?
    ok=true; [ "$rc" -eq 0 ] || { ok=false; failed=1; }
    results="$(printf '%s' "$results" | jq --argjson ok "$ok" '. + [{check:"mutation",ok:$ok,runner:"pitest"}]')"
  else
    results="$(printf '%s' "$results" | jq '. + [{check:"mutation",ok:false,error:"mutationEnabled but no pitest task"}]')"
    failed=1
  fi
fi

if [ "$JSON" = 1 ]; then
  jq -n --argjson ok "$([ "$failed" -eq 0 ] && echo true || echo false)" --argjson checks "$results" \
    '{ok:$ok,checks:$checks}'
else
  printf '%s' "$results" | jq -r '.[]|"\(.check): \(if .ok then "OK" else "FAIL" end)"'
  [ "$failed" -eq 0 ] && echo "test-quality: OK" || echo "test-quality: FAILED" >&2
fi
exit "$failed"
