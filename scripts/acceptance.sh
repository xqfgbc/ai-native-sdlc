#!/usr/bin/env bash
# scripts/acceptance.sh — thin wrapper for the minimal acceptance evidence contract.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec python3 "$ROOT/scripts/acceptance.py" "$@"
