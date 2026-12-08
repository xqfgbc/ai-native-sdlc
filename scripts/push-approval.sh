#!/usr/bin/env bash
# scripts/push-approval.sh — human approval token for gated pushes
# (force/delete/--no-verify, or repos with SDL_PUSH_REQUIRE_APPROVAL=1).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec python3 "$ROOT/scripts/push-approval.py" "$@"
