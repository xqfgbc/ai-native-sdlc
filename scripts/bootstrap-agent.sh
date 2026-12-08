#!/usr/bin/env bash
# scripts/bootstrap-agent.sh — activate this repo for the platform running here.
#
# One platform-neutral command:
#   bash scripts/bootstrap-agent.sh --check --json   # read-only readiness report
#   bash scripts/bootstrap-agent.sh --apply --local  # install git hooks + wire this platform
#   bash scripts/bootstrap-agent.sh --print-prompt    # prompt to paste into a new agent
#
# Platform-specific work is selected from config/agent-platforms.json. Unknown
# platforms fall back to generic/git-only and are reported as degraded, never
# silently "OK".
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

MODE="apply"
PLATFORM=""
JSON=0
while [ $# -gt 0 ]; do
  case "$1" in
    --check) MODE="check" ;;
    --apply) MODE="apply" ;;
    --local) : ;;                       # accepted for clarity; writes stay repo-local
    --platform) PLATFORM="${2:-}"; shift ;;
    --json) JSON=1 ;;
    --print-prompt) MODE="prompt" ;;
    -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
    *) echo "bootstrap-agent: unknown option $1" >&2; exit 2 ;;
  esac
  shift
done

if [ "$MODE" = "prompt" ]; then
  cat <<'EOF'
这个仓库使用 AI-Native SDLC 框架。在任何阅读或编辑之前，先执行：

  bash scripts/bootstrap-agent.sh --check --json

按输出的 next 执行下一步，然后运行它给出的 doctor 命令，
把 doctor 的 JSON 原样报告给我。
如果 level < required：停止，不要修改任何文件，只列出 remedies。
EOF
  exit 0
fi

detect_platform() {
  [ -n "${SDL_AGENT_PLATFORM:-}" ] && { printf '%s' "$SDL_AGENT_PLATFORM"; return; }
  [ -n "${WORKBUDDY:-}${CODEBUDDY_PROJECT_DIR:-}${CODEBUDDY_SESSION_ID:-}${CODEBUDDY_CODE_PATH:-}" ] && { printf 'workbuddy'; return; }
  [ -n "${CLAUDECODE:-}${CLAUDE_CODE_ENTRYPOINT:-}" ] && { printf 'claude'; return; }
  [ -n "${CODEX_HOME:-}${CODEX:-}" ] && { printf 'codex'; return; }
  [ -n "${OPENCODE:-}" ] && { printf 'opencode'; return; }
  [ -n "${DSH_HOME:-}${DSH:-}" ] && { printf 'dsh'; return; }
  if [ -f .sdlc/agent-profile.json ]; then
    local p
    p="$(jq -r '.platform // empty' .sdlc/agent-profile.json 2>/dev/null || true)"
    [ -n "$p" ] && { printf '%s' "$p"; return; }
  fi
  command -v codebuddy >/dev/null 2>&1 && { printf 'workbuddy'; return; }
  [ -f .codebuddy/settings.json ] && { printf 'workbuddy'; return; }
  command -v claude >/dev/null 2>&1 && { printf 'claude'; return; }
  command -v codex >/dev/null 2>&1 && { printf 'codex'; return; }
  command -v opencode >/dev/null 2>&1 && { printf 'opencode'; return; }
  printf 'generic'
}

detect_repo_type() {
  if [ -d templates/service-types ] && [ -d templates/project-management ]; then
    printf 'framework'
  elif [ -f service.json ]; then
    jq -r '.type // "unknown"' service.json 2>/dev/null || printf 'unknown'
  elif [ -f loop/04-build/services.json ]; then
    printf 'control-plane'
  else
    printf 'unknown'
  fi
}

[ -n "$PLATFORM" ] || PLATFORM="$(detect_platform)"
REPO_TYPE="$(detect_repo_type)"

wire_platform() {
  case "$PLATFORM" in
    claude)
      if [ -f .claude/settings.json ]; then
        local tmp
        tmp="$(mktemp)"
        jq '
          def prefix: if startswith("SDL_AGENT_EVENT=1 ") then . else "SDL_AGENT_EVENT=1 " + . end;
          .hooks.PreToolUse |= map(.hooks |= map(.command |= prefix))
          | .hooks.Stop |= map(.hooks |= map(.command |= prefix))
        ' .claude/settings.json > "$tmp" && mv "$tmp" .claude/settings.json
      fi
      if [ -x scripts/sync-agent-adapters.sh ]; then
        bash scripts/sync-agent-adapters.sh >/dev/null 2>&1 || true
      fi
      ;;
    codex)
      mkdir -p .codex
      if [ ! -f .codex/config.toml ]; then
        printf '[features]\nhooks = true\n' > .codex/config.toml
      elif ! grep -q '^[[:space:]]*hooks[[:space:]]*=[[:space:]]*true' .codex/config.toml; then
        if grep -q '^\[features\]' .codex/config.toml; then
          echo "bootstrap-agent: .codex/config.toml has [features] but not hooks=true; add it manually" >&2
        else
          printf '\n[features]\nhooks = true\n' >> .codex/config.toml
        fi
      fi
      if [ -f .codex/hooks.json ]; then
        local tmp
        tmp="$(mktemp)"
        jq '
          def prefix: if startswith("SDL_AGENT_EVENT=1 ") then . else "SDL_AGENT_EVENT=1 " + . end;
          .hooks.PreToolUse |= map(.hooks |= map(.command |= prefix))
        ' .codex/hooks.json > "$tmp" && mv "$tmp" .codex/hooks.json
      fi
      ;;
    opencode)
      # Policies are generated with the repo; bootstrap only reports.
      ;;
    workbuddy)
      mkdir -p .codebuddy/skills .codebuddy/agents
      [ -d .agents/skills ] && cp -R .agents/skills/. .codebuddy/skills/ 2>/dev/null || true
      [ -d .claude/agents ] && cp .claude/agents/*.md .codebuddy/agents/ 2>/dev/null || true
      if [ ! -f CODEBUDDY.md ]; then
        printf '# CODEBUDDY.md\n\n> Read `AGENTS.md`; it is the authoritative governance file.\n' > CODEBUDDY.md
      fi
      if [ -f .codebuddy/settings.json ]; then
        local tmp_cb
        tmp_cb="$(mktemp)"
        jq '
          def prefix: if startswith("SDL_AGENT_EVENT=1 ") then . else "SDL_AGENT_EVENT=1 " + . end;
          .hooks.PreToolUse |= map(.hooks |= map(.command |= prefix))
          | .hooks.Stop |= map(.hooks |= map(.command |= prefix))
        ' .codebuddy/settings.json > "$tmp_cb" && mv "$tmp_cb" .codebuddy/settings.json
      fi
      ;;
    *)
      # generic/dsh: git hooks + CI are the authoritative layer.
      ;;
  esac
}

if [ "$MODE" = "apply" ]; then
  bash scripts/install-hooks.sh >/dev/null 2>&1 || echo "bootstrap-agent: install-hooks failed; run it manually" >&2
  wire_platform
fi

hooks_path="$(git config --get core.hooksPath 2>/dev/null || true)"
skills=0; [ -d .agents/skills ] && skills="$(find .agents/skills -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')"
claude_skills=0; [ -d .claude/skills ] && claude_skills="$(find .claude/skills -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')"
subagents=0; [ -d .claude/agents ] && subagents="$(find .claude/agents -maxdepth 1 -name '*.md' | wc -l | tr -d ' ')"
manifest_file="config/agent-platforms.json"
[ -f "$manifest_file" ] || manifest_file="sdlc/agent-platforms.json"
manifest_hash="$(git hash-object "$manifest_file" 2>/dev/null || true)"

doctor_json="$(bash scripts/agent-doctor.sh --json --platform "$PLATFORM" 2>/dev/null || true)"
printf '%s' "$doctor_json" | jq -e . >/dev/null 2>&1 || doctor_json="null"
doctor_level="$(printf '%s' "$doctor_json" | jq -r '.level // "none"')"
doctor_required="$(printf '%s' "$doctor_json" | jq -r '.required // "C1"')"
doctor_ok="$(printf '%s' "$doctor_json" | jq -r '.ok // false')"

profile_write() { # <doctor-json>
  mkdir -p .sdlc
  jq -n \
    --arg schema "sdlc/agent-profile/v1" \
    --arg platform "$PLATFORM" \
    --arg repoType "$REPO_TYPE" \
    --arg mode "$MODE" \
    --arg hooksPath "$hooks_path" \
    --argjson skills "$skills" \
    --argjson claudeSkills "$claude_skills" \
    --argjson subagents "$subagents" \
    --arg manifestHash "$manifest_hash" \
    --arg createdAt "$(date -u +%FT%TZ)" \
    --argjson doctor "$1" \
    '{schema:$schema,platform:$platform,repoType:$repoType,mode:$mode,hooksPath:$hooksPath,
      skills:{canonical:$skills,claude:$claudeSkills},subagents:{canonical:$subagents},
      manifestHash:$manifestHash,createdAt:$createdAt,
      doctor:($doctor|if .==null then null else {level,required,ok} end)}' \
    > .sdlc/agent-profile.json
}

if [ "$MODE" = "apply" ]; then
  # Write the profile before the check so profile.local is not falsely
  # degraded on the first bootstrap run; refresh it with the doctor summary.
  profile_write "null"
  doctor_json="$(bash scripts/agent-doctor.sh --json --platform "$PLATFORM" 2>/dev/null || true)"
  printf '%s' "$doctor_json" | jq -e . >/dev/null 2>&1 || doctor_json="null"
  doctor_level="$(printf '%s' "$doctor_json" | jq -r '.level // "none"')"
  doctor_required="$(printf '%s' "$doctor_json" | jq -r '.required // "C1"')"
  doctor_ok="$(printf '%s' "$doctor_json" | jq -r '.ok // false')"
  profile_write "$doctor_json"
fi

if [ "$JSON" -eq 1 ]; then
  jq -n \
    --arg schema "sdlc/agent-bootstrap/v1" \
    --arg platform "$PLATFORM" \
    --arg repoType "$REPO_TYPE" \
    --arg mode "$MODE" \
    --arg hooksPath "$hooks_path" \
    --argjson doctor "$doctor_json" \
    '{schema:$schema,platform:$platform,repoType:$repoType,mode:$mode,
      applied:($mode=="apply"),hooksPath:$hooksPath,
      profile:(if $mode=="apply" then ".sdlc/agent-profile.json" else null end),
      doctor:$doctor}'
else
  echo "bootstrap-agent: platform=$PLATFORM repo=$REPO_TYPE mode=$MODE (doctor: $doctor_level / required $doctor_required)"
  bash scripts/agent-doctor.sh --platform "$PLATFORM" || true
fi

[ "$doctor_ok" = "true" ] || exit 1
exit 0
