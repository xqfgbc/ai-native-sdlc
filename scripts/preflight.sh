#!/usr/bin/env bash
# scripts/preflight.sh — check the tools this repo's SDLC loop needs.
#
# Required tools fail the check; optional tools are reported (WARN) so an agent
# knows why a later build/itest may fail. Use --strict to make optional tools
# fatal. --json is the contract consumed by agent-doctor.sh.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
JSON=0; STRICT=0; REPO_TYPE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --json) JSON=1 ;;
    --strict) STRICT=1 ;;
    --repo-type) REPO_TYPE="${2:-}"; shift ;;
    -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
    *) echo "preflight: unknown option $1" >&2; exit 2 ;;
  esac
  shift
done

if [ -z "$REPO_TYPE" ]; then
  if [ -d "$ROOT/templates/service-types" ] && [ -d "$ROOT/templates/project-management" ]; then
    REPO_TYPE="framework"
  elif [ -f "$ROOT/service.json" ]; then
    REPO_TYPE="$(jq -r '.type // "service"' "$ROOT/service.json" 2>/dev/null || echo service)"
  elif [ -f "$ROOT/loop/04-build/services.json" ]; then
    REPO_TYPE="control-plane"
  else
    REPO_TYPE="unknown"
  fi
fi

TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT

add() { # name required ok path remedy
  jq -cn --arg name "$1" --argjson required "$2" --argjson ok "$3" \
    --arg path "$4" --arg remedy "$5" \
    '{name:$name,required:$required,ok:$ok,path:$path,remedy:$remedy}' >> "$TMP"
}

check_cmd() { # name required remedy
  local path
  path="$(command -v "$1" 2>/dev/null || true)"
  if [ -n "$path" ]; then add "$1" "$2" true "$path" ""; else add "$1" "$2" false "" "$3"; fi
}

for t in bash git jq python3 perl grep sed awk; do
  check_cmd "$t" true "install $t and ensure it is on PATH"
done

java_required=false
if [ -f "$ROOT/build.gradle.kts" ] || [ -f "$ROOT/gradlew" ]; then java_required=true; fi
java_path="$(command -v java 2>/dev/null || true)"
if [ -n "$java_path" ]; then
  add "java" "$java_required" true "$java_path" ""
elif [ -d /opt/homebrew/opt/openjdk@21 ]; then
  add "java" "$java_required" false "" "export JAVA_HOME=/opt/homebrew/opt/openjdk@21; export PATH=\$JAVA_HOME/bin:\$PATH"
else
  add "java" "$java_required" false "" "install JDK 21 and set JAVA_HOME/PATH"
fi

if [ -f "$ROOT/gradlew" ]; then
  if [ -x "$ROOT/gradlew" ]; then add "gradlew" true true "$ROOT/gradlew" ""; else add "gradlew" true false "$ROOT/gradlew" "chmod +x gradlew"; fi
fi

container="$(command -v docker 2>/dev/null || command -v podman 2>/dev/null || true)"
# The container runtime is needed for itest, not for the static SDLC loop:
# report it as WARN (use --strict to make it fatal).
container_required=false
if [ -n "$container" ]; then
  add "container-runtime" "$container_required" true "$container" ""
else
  add "container-runtime" "$container_required" false "" "install Docker or Podman for Testcontainers/itest"
fi

if [ "$JSON" -eq 1 ]; then
  jq -s --arg repoType "$REPO_TYPE" --arg root "$ROOT" '
    {schema:"sdlc/preflight/v1",repoType:$repoType,repoRoot:$root,checks:.,
     ok: ([.[]|select(.required and (.ok|not))]|length==0)}' "$TMP"
else
  jq -r '.[] |
    (if .ok then "PASS" elif .required then "FAIL" else "WARN" end) + "  " + .name +
    (if .path != "" then "  " + .path else "" end) +
    (if .remedy != "" then "  -> " + .remedy else "" end)' "$TMP"
  if jq -e 'map(select(.ok|not))|length==0' "$TMP" >/dev/null 2>&1; then
    echo "preflight: all checks pass"
  else
    echo "preflight: some tools are missing (see FAIL/WARN above)" >&2
  fi
fi

if [ "$STRICT" -eq 1 ]; then
  fail="$(jq -s '[.[]|select(.ok|not)]|length' "$TMP")"
else
  fail="$(jq -s '[.[]|select(.required and (.ok|not))]|length' "$TMP")"
fi
[ "$fail" -eq 0 ]
