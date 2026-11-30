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
MGMT="."; MODE="check"; JSON=0; INCLUDE_ARCHIVE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --check) MODE="check"; shift ;;
    --write) MODE="write"; shift ;;
    --json) JSON=1; shift ;;
    --include-archive) INCLUDE_ARCHIVE=1; shift ;;
    -*) echo "chain-ledger: unknown option $1" >&2; exit 1 ;;
    *) MGMT="$1"; shift ;;
  esac
done
cd "$MGMT"
files=()
while IFS= read -r f; do files+=("$f"); done < <(find execution -path '*/reports/*.json' -type f 2>/dev/null | sort || true)
ARCHIVE_TMP=""
if [ "$INCLUDE_ARCHIVE" = "1" ]; then
  ARCHIVE_TMP="$(mktemp -d)"
  trap 'rm -rf "$ARCHIVE_TMP"' EXIT
  while IFS= read -r bundle; do
    [ -f "$bundle" ] || continue
    svc="$(basename "$(dirname "$(dirname "$bundle")")")"
    mkdir -p "$ARCHIVE_TMP/$svc"
    gzip -dc "$bundle" 2>/dev/null | while IFS= read -r line; do
      [ -n "$line" ] || continue
      to="$(printf '%s' "$line" | jq -r '.toSha // empty' 2>/dev/null || true)"
      [ -n "$to" ] || continue
      printf '%s' "$line" | jq -j '.content' > "$ARCHIVE_TMP/$svc/$to.json"
    done
  done < <(find execution -path '*/archive/reports-*.jsonl.gz' -type f 2>/dev/null | sort)
  while IFS= read -r f; do files+=("$f"); done < <(find "$ARCHIVE_TMP" -name '*.json' -type f 2>/dev/null | sort)
fi
hash_of() { printf '%s' "$(cat "$1")" | (command -v sha256sum >/dev/null && sha256sum || shasum -a 256) | awk '{print $1}'; }

# Order reports by the fromSha -> toSha chain, not by timestamp: collect can emit
# two reports within the same second, and filename order is random. tsort gives a
# deterministic chain order; leftovers fall back to createdAt + toSha.
order_service_reports() { # <service> (uses the global files array)
  local svc="$1" f from to base edges="" node order printed="" svc_files=""
  for f in ${files[@]+"${files[@]}"}; do
    [ "$(jq -r '.metadata.service // ""' "$f" 2>/dev/null)" = "$svc" ] || continue
    to="$(jq -r '.metadata.toSha // ""' "$f")"; base="$(basename "$f" .json)"
    if [ "$to" != "$base" ] && [ -n "$(find execution -name "$to.json" -type f 2>/dev/null | head -1)" ]; then
      continue
    fi
    svc_files+="$f"$'\n'
  done
  [ -n "$svc_files" ] || return 0
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    from="$(jq -r '.metadata.fromSha // ""' "$f")"
    to="$(jq -r '.metadata.toSha // ""' "$f")"
    [ -n "$from" ] && [ -n "$to" ] && edges+="$from $to"$'\n'
  done <<< "$svc_files"
  if [ -n "$edges" ]; then order="$(printf '%s' "$edges" | tsort 2>/dev/null || true)"; fi
  while IFS= read -r node; do
    [ -n "$node" ] || continue
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      [ "$(jq -r '.metadata.toSha // ""' "$f")" = "$node" ] || continue
      local seen=0 p
      while IFS= read -r p; do [ "$p" = "$f" ] && { seen=1; break; }; done <<< "$printed"
      [ "$seen" = 1 ] && continue
      printf '%s\n' "$f"; printed+="$f"$'\n'
    done <<< "$svc_files"
  done <<< "$order"
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    local seen=0 p
    while IFS= read -r p; do [ "$p" = "$f" ] && { seen=1; break; }; done <<< "$printed"
    [ "$seen" = 1 ] && continue
    printf '%s\n' "$f"
  done <<< "$(
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      printf '%s\t%s\t%s\n' "$(jq -r '.metadata.createdAt // ""' "$f")" "$(jq -r '.metadata.toSha // ""' "$f")" "$f"
    done <<< "$svc_files" | sort | cut -f3
  )"
}

SERVICES=""
[ "${#files[@]}" -gt 0 ] && SERVICES="$(jq -s -r '[.[].metadata.service]|unique[]' ${files[@]+"${files[@]}"})"
JSON_SERVICES="[]"; rc=0
for svc in $SERVICES; do
  # After a cold-layer purge there are no report files left; the permanent
  # ledger is the only remaining evidence. Treat it as authoritative for that
  # service instead of silently rebuilding an empty ledger.
  if [ "$INCLUDE_ARCHIVE" = "1" ] \
     && [ -z "$(find execution -path "*/$svc/reports/*.json" -type f 2>/dev/null | head -1)" ] \
     && [ -z "$(find execution/$svc/archive -name 'reports-*.jsonl.gz' 2>/dev/null | head -1)" ] \
     && [ -f "execution/$svc/chain.jsonl" ]; then
    continue
  fi
  order="$(order_service_reports "$svc")"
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
