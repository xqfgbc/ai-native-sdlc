#!/usr/bin/env bash
# hooks/hook-input.sh — platform-neutral hook input contract.
#
# Hooks source this file instead of parsing stdin directly. It accepts the
# payload shapes used by Claude Code, Codex and generic agent bridges:
#
#   Claude/Codex: {"tool_name":"Bash","tool_input":{"command":"..."}}
#                 {"tool_name":"Edit","tool_input":{"file_path":"..."}}
#   Generic:      {"tool":"Bash","input":{"command":"..."}}
#                 {"command":"..."} / {"file_path":"..."}
#
# Agent mode is explicit when SDL_AGENT_EVENT=1 (set by the platform bridge in
# .claude/settings.json / .codex/hooks.json), or inferred from a recognized
# payload. In agent mode a missing required field is a hard error (exit 2):
# hooks must never silently pass because a platform sent an unknown schema.
# Git mode (no payload) keeps the existing fallback to staged files.

if [ -n "${SDL_HOOK_INPUT_SOURCED:-}" ]; then return 0 2>/dev/null || exit 0; fi
SDL_HOOK_INPUT_SOURCED=1

HOOK_PAYLOAD_READ="${HOOK_PAYLOAD_READ:-0}"
HOOK_PAYLOAD="${HOOK_PAYLOAD:-}"

hook_read_stdin() {
  [ "$HOOK_PAYLOAD_READ" = "1" ] && return 0
  HOOK_PAYLOAD_READ=1
  HOOK_PAYLOAD=""
  [ -t 0 ] && return 0
  if [ -f /dev/stdin ]; then
    HOOK_PAYLOAD="$(cat 2>/dev/null || true)"
  else
    # Agent hooks send one JSON line. Never block on an open pipe with no data.
    IFS= read -r -t 1 HOOK_PAYLOAD || true
  fi
}

hook_field() { # <command|file_path|stop_active|tool_name|event|any-key>
  hook_read_stdin
  [ -n "$HOOK_PAYLOAD" ] || return 0
  command -v jq >/dev/null 2>&1 || return 0
  case "$1" in
    command)
      printf '%s' "$HOOK_PAYLOAD" | jq -r '.tool_input.command // .input.command // .command // .args.command // empty' 2>/dev/null || true ;;
    file_path)
      printf '%s' "$HOOK_PAYLOAD" | jq -r '.tool_input.file_path // .tool_input.path // .input.file_path // .input.path // .file_path // empty' 2>/dev/null || true ;;
    stop_active)
      printf '%s' "$HOOK_PAYLOAD" | jq -r '(.stop_hook_active // .stop_hook_active // false) | tostring' 2>/dev/null || echo false ;;
    tool_name)
      printf '%s' "$HOOK_PAYLOAD" | jq -r '.tool_name // .tool // .input.tool // empty' 2>/dev/null || true ;;
    event)
      printf '%s' "$HOOK_PAYLOAD" | jq -r '.hook_event_name // .event // empty' 2>/dev/null || true ;;
    *)
      printf '%s' "$HOOK_PAYLOAD" | jq -r --arg k "$1" '.[$k] // empty' 2>/dev/null || true ;;
  esac
}

hook_agent_mode() {
  [ "${SDL_AGENT_EVENT:-0}" = "1" ] && return 0
  [ -n "$(hook_field tool_name)" ] && return 0
  [ -n "$(hook_field command)" ] && return 0
  [ -n "$(hook_field file_path)" ] && return 0
  return 1
}

hook_require_field() { # <field> <hook-name>; sets HOOK_REQUIRED_VALUE
  hook_read_stdin
  HOOK_REQUIRED_VALUE="$(hook_field "$1")"
  if [ -z "$HOOK_REQUIRED_VALUE" ] && hook_agent_mode; then
    echo "$2: agent event is missing '$1'; refusing to pass silently." >&2
    echo "$2: wire this platform with scripts/bootstrap-agent.sh, or invoke the hook in git mode." >&2
    exit 2
  fi
}

hook_repo_root() {
  local root=""
  [ -n "${SDL_REPO_ROOT:-}" ] && root="$SDL_REPO_ROOT"
  [ -n "$root" ] || root="$(git rev-parse --show-toplevel 2>/dev/null || true)"
  [ -n "$root" ] || root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  printf '%s' "$root"
}

hook_block() { # exit code for a finding: 2 blocks an agent tool, 1 blocks git
  if hook_agent_mode; then exit 2; fi
  exit 1
}

hook_fail_closed() { # <hook-name> <reason>
  echo "$1: $2" >&2
  exit 2
}
