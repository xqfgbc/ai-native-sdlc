#!/usr/bin/env bash
# scripts/chain-ledger.sh — append-only report ledger + latest-report anchor.
#
# verify-report-chain.sh checks links between reports. This adds two things:
#   execution/<service>/chain.jsonl  compact per-service ledger (toSha/createdAt/hash/prevHash)
#   execution/<service>/tip.json     hash of the newest report (protects the chain tip)
#
# The ledger is derived from reports; committing it makes later report edits visible
# in git even when someone also edits the tip. It is tamper-evident, not signed.
#
# Usage: chain-ledger.sh [<management-repo>] [--check|--write] [--json]
set -euo pipefail
MGMT="."; MODE="check"; JSON=0
while [ $# -gt 0 ]; do
  case "$1" in
    --check) MODE="check"; shift ;;
    --write) MODE="write"; shift ;;
    --json) JSON=1; shift ;;
    -*) echo "chain-ledger: unknown option $1" >&2; exit 1 ;;
    *) MGMT="$1"; shift ;;
  esac
done
cd "$MGMT"
files=()
while IFS= read -r f; do files+=("$f"); done < <(find execution -path '*/reports/*.json' -type f 2>/dev/null | sort || true)
hash_of() { printf '%s' "$(cat "$1")" | (command -v sha256sum >/dev/null && sha256sum || shasum -a 256) | awk '{print $1}'; }

SERVICES=""
[ "${#files[@]}" -gt 0 ] && SERVICES="$(jq -s -r '[.[].metadata.service]|unique[]' ${files[@]+"${files[@]}"})"
JSON_SERVICES="[]"; rc=0
for svc in $SERVICES; do
  order="$(
    for f in ${files[@]+"${files[@]}"}; do
      [ "$(jq -r '.metadata.service // ""' "$f" 2>/dev/null)" = "$svc" ] || continue
      to="$(jq -r '.metadata.toSha // ""' "$f")"; base="$(basename "$f" .json)"
      if [ "$to" != "$base" ] && [ -n "$(find execution -name "$to.json" -type f 2>/dev/null | head -1)" ]; then
        continue
      fi
      printf '%s\t%s\n' "$(jq -r '.metadata.createdAt // ""' "$f")" "$f"
    done | sort | cut -f2
  )"
  [ -n "$order" ] || continue
  tmp="$(mktemp)"
  count=0; last_to=""; last_hash=""
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    h="$(hash_of "$f")"
    to="$(jq -r '.metadata.toSha // ""' "$f")"
    created="$(jq -r '.metadata.createdAt // ""' "$f")"
    stage="$(jq -r '.spec.stage // ""' "$f")"
    prev="$(jq -r '.metadata.prevHash // ""' "$f")"
    jq -cn --arg to "$to" --arg at "$created" --arg st "$stage" --arg h "$h" --arg p "$prev" \
      '{toSha:$to,createdAt:$at,stage:$st,hash:$h,prevHash:$p}' >> "$tmp"
    last_to="$to"; last_hash="$h"; count=$((count+1))
  done <<< "$order"
  led="execution/$svc/chain.jsonl"; tip="execution/$svc/tip.json"
  if [ "$MODE" = "write" ]; then
    mkdir -p "execution/$svc"
    cp "$tmp" "$led"
    jq -n --arg to "$last_to" --arg h "$last_hash" '{lastToSha:$to,hash:$h}' > "$tip"
    [ "$JSON" = 1 ] || echo "chain-ledger: wrote $svc ($count entries)"
  else
    if [ ! -f "$led" ] || [ ! -f "$tip" ]; then
      [ "$JSON" = 1 ] || echo "chain-ledger: $svc has no ledger (run --write)" >&2
      rc=2
    elif ! cmp -s "$tmp" "$led"; then
      echo "chain-ledger: $svc ledger does not match reports" >&2
      rc=1
    else
      tip_hash="$(jq -r '.hash // ""' "$tip")"
      if [ "$tip_hash" != "$last_hash" ]; then
        echo "chain-ledger: $svc tip anchor does not match the newest report" >&2
        rc=1
      fi
    fi
  fi
  JSON_SERVICES="$(printf '%s' "$JSON_SERVICES" | jq --arg s "$svc" --argjson n "$count" \
    --arg l "$last_to" --arg h "$last_hash" \
    '. + [{service:$s,entries:$n,lastToSha:$l,lastHash:$h}]')"
  rm -f "$tmp"
done

if [ "$JSON" = 1 ]; then
  jq -n --arg mode "$MODE" --argjson ok "$([ "$rc" -eq 0 ] && echo true || echo false)" \
    --argjson services "$JSON_SERVICES" '{mode:$mode,ok:$ok,services:$services}'
else
  [ "$rc" -eq 0 ] && echo "chain-ledger: OK" || echo "chain-ledger: issue(s) found"
fi
exit "$rc"
