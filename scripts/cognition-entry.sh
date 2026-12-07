#!/usr/bin/env bash
# scripts/cognition-entry.sh — one CognitionEntry model (S1/S2); inserts repo '.'
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec python3 "$ROOT/scripts/cognition-entry.py" . "$@"
