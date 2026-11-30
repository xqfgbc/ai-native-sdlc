#!/usr/bin/env bash
# scripts/agent-run.sh — thin wrapper so every agent uses one entrypoint.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec python3 "$ROOT/scripts/agent-run.py" "$@"
