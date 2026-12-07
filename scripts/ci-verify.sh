#!/usr/bin/env bash
# scripts/ci-verify.sh — authoritative service-repo gate used by GitHub Actions.
#
# Local hooks are fast feedback; CI is the authority. It runs the same script
# entrypoints a human/agent uses, then verifies any published task evidence in
# sdlc/evidence/. Old/stale reports are ignored; a current report is required
# when the change touches a high-risk path.
#
# Env:
#   CI_SKIP_BUILD=1   skip Gradle (selftest / non-Java smoke)
#   CI_BASE_REF       git base for high-risk detection (default origin/main)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT="$PWD"

if [ "${CI_SKIP_BUILD:-0}" != "1" ]; then
  echo "ci-verify: build"
  bash scripts/app-verify.sh build
  echo "ci-verify: test"
  bash scripts/app-verify.sh test
  echo "ci-verify: lint"
  bash scripts/app-verify.sh lint
fi

if [ -f scripts/validate-skills.sh ]; then
  echo "ci-verify: validate-skills"
  bash scripts/validate-skills.sh
fi
if [ -f scripts/test-quality.sh ] && [ -f sdlc/test-quality.json ]; then
  echo "ci-verify: test quality (coverage)"
  bash scripts/test-quality.sh . --coverage-only --json
fi

# A stale report must not block unrelated later changes. Verify all candidates,
# keep the newest one whose digest still matches the working tree.
latest=""
latest_ts=""
if [ -d sdlc/evidence ]; then
  for r in sdlc/evidence/*/report.json; do
    [ -f "$r" ] || continue
    if python3 scripts/agent-run.py verify --report "$r" >/dev/null 2>&1; then
      ts="$(jq -r '.createdAt // ""' "$r" 2>/dev/null || true)"
      if [ -z "$latest" ] || [[ "$ts" > "$latest_ts" ]]; then
        latest="$r"; latest_ts="$ts"
      fi
    fi
  done
fi

if [ -n "$latest" ]; then
  echo "ci-verify: task evidence $latest"
  python3 scripts/agent-run.py verify --report "$latest" --json
  python3 scripts/review-record.py verify --report "$latest" --review-dir "$(dirname "$latest")" --json
  if [ -f scripts/acceptance.sh ]; then
    python3 scripts/acceptance.py check --report "$latest" --file "$(dirname "$latest")/acceptance.json" --json
  fi
fi

BASE="${CI_BASE_REF:-origin/main}"

# Context registry must be valid and fresh.
if [ -f scripts/context-audit.sh ] && { [ -f sdlc/context-registry.json ] || [ -f config/context-registry.json ]; }; then
  python3 scripts/context-audit.py . --strict --json
fi

# Bug evidence must be internally consistent.
if [ -f scripts/bug.sh ] && [ -d sdlc/bugs ]; then
  python3 scripts/bug.py validate --json
fi

# API changes need a valid contract + current approval.
if [ -f scripts/api-contract.sh ]; then
  python3 scripts/api-contract.py verify --base "$BASE" --json
fi

# High-risk changes since the base require a current evidence report + review PASS.
risk="$(python3 scripts/review-record.py paths --base "$BASE" --json 2>/dev/null || echo '{"required":false}')"
required="$(printf '%s' "$risk" | jq -r '.required // false')"
if [ "$required" = "true" ]; then
  if [ -z "$latest" ]; then
    echo "ci-verify: high-risk change has no current task evidence under sdlc/evidence/." >&2
    echo "            Run scripts/agent-run.sh final --publish and scripts/review-record.sh record ... --publish." >&2
    exit 1
  fi
  missing=0
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    jq -e --arg f "$f" '.changedFiles | index($f)' "$latest" >/dev/null 2>&1 || missing=1
  done <<< "$(printf '%s' "$risk" | jq -r '.highRisk[]?')"
  if [ "$missing" -eq 1 ]; then
    echo "ci-verify: the current evidence report does not cover every high-risk file in this change." >&2
    exit 1
  fi
  echo "ci-verify: high-risk review PASS verified for $latest"
fi

echo "ci-verify: OK"
