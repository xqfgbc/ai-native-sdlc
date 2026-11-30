#!/usr/bin/env bash
# scripts/adopt-cognition.sh — record the cognition version a service actually adopted.
#
# Remote distribution opens a PR and records pendingVersion/pendingPr. After the PR
# merges, the registry must follow the service's real pin. This reads the remote
# service.json via gh (or the local clone with --local) and updates the registry.
#
# Usage: adopt-cognition.sh <management-repo> <service> [--local] [--json]
#        adopt-cognition.sh <management-repo> --all [--json]
set -euo pipefail
MGMT="${1:-}"; shift || true
SERVICE=""
if [ $# -gt 0 ] && [ "${1#-}" = "$1" ]; then SERVICE="$1"; shift; fi
ALL=0; LOCAL=0; JSON=0
while [ $# -gt 0 ]; do
  case "$1" in
    --all) ALL=1; shift ;;
    --local) LOCAL=1; shift ;;
    --json) JSON=1; shift ;;
    *) echo "adopt-cognition: unknown option $1" >&2; exit 1 ;;
  esac
done
[ -n "$MGMT" ] && [ -d "$MGMT" ] && [ -f "$MGMT/loop/04-build/services.json" ] || {
  echo "Usage: $0 <management-repo> <service> [--local] [--json] | <management-repo> --all [--json]" >&2
  exit 1; }
cd "$MGMT"
REG="loop/04-build/services.json"
NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

local_path_of() {
  local svc="$1" repo cand
  repo="$(jq -r --arg n "$svc" '.services[]|select(.name==$n)|.repo // empty' "$REG")"
  [ -n "$repo" ] || return 1
  if [ -d "$repo" ] && [ -f "$repo/service.json" ]; then printf '%s\n' "$repo"; return 0; fi
  cand="$(dirname "$(pwd)")/${repo##*/}"
  if [ -d "$cand" ] && [ -f "$cand/service.json" ]; then printf '%s\n' "$cand"; return 0; fi
  return 1
}

decode_b64() { base64 --decode 2>/dev/null || base64 -D; }

remote_version() { # <service>
  local svc="$1" repo path content ver
  repo="$(jq -r --arg n "$svc" '.services[]|select(.name==$n)|.repo // empty' "$REG")"
  [ -n "$repo" ] || { echo "adopt-cognition: $svc has no repo" >&2; return 1; }
  if [ "$LOCAL" = "1" ]; then
    path="$(local_path_of "$svc" || true)"
    [ -n "$path" ] || { echo "adopt-cognition: no local clone for $svc" >&2; return 1; }
    jq -r '.cognitionPack.version // empty' "$path/service.json"
    return
  fi
  if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    content="$(gh api "repos/$repo/contents/service.json" --jq '.content' 2>/dev/null | tr -d '\n' || true)"
    if [ -n "$content" ]; then
      ver="$(printf '%s' "$content" | decode_b64 | jq -r '.cognitionPack.version // empty' 2>/dev/null || true)"
      [ -n "$ver" ] && { printf '%s\n' "$ver"; return; }
    fi
    echo "adopt-cognition: cannot read service.json from $repo (gh API)" >&2
    return 1
  fi
  path="$(local_path_of "$svc" || true)"
  if [ -n "$path" ]; then
    echo "adopt-cognition: gh unavailable; using local clone for $svc" >&2
    jq -r '.cognitionPack.version // empty' "$path/service.json"
    return
  fi
  echo "adopt-cognition: gh is not installed/authenticated and $svc has no local clone" >&2
  echo "  install gh + gh auth login, or set GH_TOKEN, or pass --local with a clone" >&2
  return 1
}

adopt_one() {
  local svc="$1" ver pending tmp
  ver="$(remote_version "$svc")" || return 1
  [ -n "$ver" ] || { echo "adopt-cognition: empty version for $svc" >&2; return 1; }
  pending="$(jq -r --arg n "$svc" '.services[]|select(.name==$n)|.cognitionPack.pendingVersion // empty' "$REG")"
  [ -n "$pending" ] && [ "$pending" != "$ver" ] && \
    echo "adopt-cognition: $svc pending=$pending but remote pin=$ver; adopting remote" >&2
  tmp="$(mktemp)"
  jq --arg n "$svc" --arg v "$ver" --arg at "$NOW" '
    (.services[]|select(.name==$n)) |= (
      .cognitionPack.version=$v
      | del(.cognitionPack.pendingVersion, .cognitionPack.pendingPr)
      | .updatedAt=$at
    )' "$REG" > "$tmp" && mv "$tmp" "$REG"
  if [ "$JSON" = 1 ]; then
    jq -n --arg s "$svc" --arg v "$ver" --arg p "$pending" \
      '{service:$s,adoptedVersion:$v,pendingVersion:$p}'
  else
    echo "adopt-cognition: $svc -> v$ver${pending:+ (was pending $pending)}"
  fi
}

if [ "$ALL" = "1" ]; then
  names="$(jq -r '.services[]|select(.cognitionPack.pendingVersion? != null)|.name' "$REG")"
  [ -n "$names" ] || { [ "$JSON" = 1 ] && echo '[]' || echo "adopt-cognition: no pending services"; exit 0; }
  rc=0
  for svc in $names; do adopt_one "$svc" || rc=1; done
  exit "$rc"
fi
[ -n "$SERVICE" ] || { echo "adopt-cognition: service name required (or --all)" >&2; exit 1; }
adopt_one "$SERVICE"
