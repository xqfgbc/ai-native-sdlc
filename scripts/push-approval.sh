#!/usr/bin/env bash
# scripts/push-approval.sh — human approval token for git push.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec python3 "$ROOT/scripts/push-approval.py" "$@"
