#!/usr/bin/env bash
# scripts/context-audit.sh — validate/fingerprint the context registry.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec python3 "$ROOT/scripts/context-audit.py" "$@"
