#!/usr/bin/env bash
# scripts/agent-doctor.sh — wrapper for agent-doctor.py.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec python3 "$ROOT/scripts/agent-doctor.py" "$@"
