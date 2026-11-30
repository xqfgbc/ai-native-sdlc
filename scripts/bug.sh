#!/usr/bin/env bash
# scripts/bug.sh — thin wrapper for the file-backed bug lifecycle.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec python3 "$ROOT/scripts/bug.py" "$@"
