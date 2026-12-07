#!/usr/bin/env bash
# scripts/ratchet.sh <management-repo> capture|report ...
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec python3 "$ROOT/scripts/ratchet.py" "$@"
