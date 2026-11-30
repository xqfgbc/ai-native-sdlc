#!/usr/bin/env bash
# scripts/prune-local-reports.sh <service-repo> [--keep N] [--write] [--json]
# Deletes only local sync/reports/*.json that are ancestors of lastUploadedSha,
# keeping the N newest files. Never deletes unuploaded reports.
set -euo pipefail
SVC="."; KEEP=10; WRITE=0; JSON=0
while [ $# -gt 0 ]; do
  case "$1" in
    --keep) KEEP="${2:-10}"; shift 2 ;;
    --write) WRITE=1; shift ;;
    --json) JSON=1; shift ;;
    -*) echo "prune-local-reports: unknown option $1" >&2; exit 1 ;;
    *) SVC="$1"; shift ;;
  esac
done
cd "$SVC"
LAST="$(jq -r '.lastUploadedSha // empty' .sdlc/config.json 2>/dev/null || true)"
[ -n "$LAST" ] || { echo "prune-local-reports: no lastUploadedSha; nothing to prune" >&2; exit 0; }
deleted=(); kept=()
i=0
while IFS= read -r f; do
  [ -n "$f" ] || continue
  i=$((i+1))
  to="$(basename "$f" .json)"
  if [ "$i" -le "$KEEP" ] || [ "$to" = "$LAST" ]; then kept+=("$f"); continue; fi
  if git cat-file -e "${to}^{commit}" 2>/dev/null && git merge-base --is-ancestor "$to" "$LAST" 2>/dev/null; then
    deleted+=("$f")
  else
    kept+=("$f")
  fi
done < <(ls -t sync/reports/*.json 2>/dev/null || true)
if [ "$WRITE" = "1" ]; then
  for f in ${deleted[@]+"${deleted[@]}"}; do rm -f "$f"; done
fi
if [ "$JSON" = "1" ]; then
  printf '%s\n' "${deleted[@]+"${deleted[@]}"}" | jq -R -s --argjson n "${#deleted[@]}" --argjson k "${#kept[@]}" --arg last "$LAST" \
    '{ok:true,lastUploadedSha:$last,deleted:$n,kept:$k,files:(split("\n")|map(select(length>0)))}'
else
  echo "prune-local-reports: ${#deleted[@]} to delete, ${#kept[@]} kept (lastUploadedSha $LAST)"
fi
