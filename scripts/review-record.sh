#!/usr/bin/env bash
# scripts/review-record.sh — thin wrapper for the review PASS binding.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec python3 "$ROOT/scripts/review-record.py" "$@"
