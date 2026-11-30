#!/usr/bin/env bash
# scripts/api-contract.sh — thin wrapper for OpenAPI validation/approval.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec python3 "$ROOT/scripts/api-contract.py" "$@"
