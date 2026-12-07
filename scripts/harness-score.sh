#!/usr/bin/env bash
# scripts/harness-score.sh <management-repo> [--json|--markdown]
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec python3 "$ROOT/scripts/harness-score.py" "$@"
