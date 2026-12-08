#!/usr/bin/env bash
# scripts/link-check.sh — wrapper for link-check.py.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
exec python3 "$ROOT/scripts/link-check.py" "$@"
