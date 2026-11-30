#!/usr/bin/env bash
# scripts/bug-commit.sh <BUG-ID> [--paths "src/main/**,src/test/**"] [--message "..."]
# Only commits the bug directory/index and explicitly declared fix paths.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ID="${1:-}"
[ -n "$ID" ] || { echo "usage: bug-commit.sh <BUG-ID> [--paths ...] [--message ...]" >&2; exit 1; }
shift
exec python3 "$ROOT/scripts/bug.py" commit --id "$ID" "$@"
