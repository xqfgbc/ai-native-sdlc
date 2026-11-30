#!/usr/bin/env bash
# scripts/archive-reports.sh <management-repo> [--write] [--json]
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec python3 "$ROOT/scripts/archive-reports.py" "$@"
