#!/usr/bin/env bash
#
# scripts/check-endpoints.sh — heuristic security check used by the
# secure-api-review skill. Flags controller files that declare state-changing
# endpoints (POST/PUT/PATCH/DELETE) without visible @Valid / @Validated.
#
# Usage: check-endpoints.sh [--json] [dir...]
#
# Default roots: ./src/main/java (service repos) and ./services (control planes
# that vendor service sources). Pass one or more directories to scan a specific
# tree. Exit 0 = no findings. Exit 1 = findings (agent must include them).

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
JSON=0
ROOTS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --json) JSON=1; shift ;;
    -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
    -*) echo "check-endpoints: unknown option $1" >&2; exit 1 ;;
    *) ROOTS+=("$1"); shift ;;
  esac
done

if [ "${#ROOTS[@]}" -eq 0 ]; then
  if [ -d "$ROOT_DIR/src/main/java" ]; then ROOTS+=("$ROOT_DIR/src/main/java"); fi
  if [ -d "$ROOT_DIR/services" ]; then ROOTS+=("$ROOT_DIR/services"); fi
  # No source tree in this repo (e.g. the framework factory): a clean no-op is correct.
  [ "${#ROOTS[@]}" -gt 0 ] || ROOTS+=("$ROOT_DIR/src/main/java")
fi

FINDINGS=()
for root in "${ROOTS[@]}"; do
  [ -d "$root" ] || continue
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    mappings=$(grep -cE '@(Post|Put|Patch|Delete)Mapping' "$f" || true)
    [ "$mappings" -gt 0 ] || continue
    if ! grep -qE '@(Valid|Validated)' "$f"; then
      rel=${f#"$ROOT_DIR/"}
      FINDINGS+=("${rel}: ${mappings} state-changing endpoint(s) without @Valid/@Validated")
    fi
  done < <(find "$root" -type f -name '*Controller.java' \
             -not -path '*/build/*' -not -path '*/generated/*' 2>/dev/null | sort)
done

if [ "$JSON" = 1 ]; then
  if [ "${#FINDINGS[@]}" -eq 0 ]; then
    jq -n '{apiVersion:"sdlc/v1",kind:"EndpointCheck",ok:true,findings:[]}'
    exit 0
  fi
  printf '%s\n' "${FINDINGS[@]}" | jq -R -s \
    '{apiVersion:"sdlc/v1",kind:"EndpointCheck",ok:false,findings:(split("\n")|map(select(length>0)))}'
  exit 1
fi

if [ "${#FINDINGS[@]}" -eq 0 ]; then
  echo "check-endpoints: no findings under ${ROOTS[*]}."
  exit 0
fi
for finding in "${FINDINGS[@]}"; do
  echo "FINDING: ${finding}"
done
exit 1
