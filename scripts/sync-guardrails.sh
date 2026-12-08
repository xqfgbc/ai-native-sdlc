#!/usr/bin/env bash
# scripts/sync-guardrails.sh — push the factory's hooks/scripts into existing repos.
#
# Generators copy guardrails once; fixes made in the framework afterwards (no-secrets,
# commit-msg, app-verify, collect, ...) otherwise drift per repo. This compares the
# registered service clones, and optionally the control-plane repo itself, with the
# framework and optionally writes the files.
#
# Usage: sync-guardrails.sh <control-plane-repo> [--target services|control-plane|all]
#                          [--source <framework-repo>] [--write] [--check]
#                          [--service <name>] [--json]
#   default          services: dry-run over the registered service clones
#   --target control-plane   sync the control plane itself (scripts/hooks/skills/workflows)
#   --target all             services + control plane
#   --write          copy the framework files into the target and re-install hooks
#   --check          exit 1 when any drift exists (CI)
#
# Content and state are never overwritten in either mode: AGENTS.md, CLAUDE.md,
# README.md, MEMORY.md, HANDOFF.md, knowledge/, loop/, execution/, intake/, wiki/.
# The control plane's sdlc/context-registry.json and sdlc/permissions.json are
# configuration and are synced.
set -euo pipefail
MGMT="${1:-}"; shift || true
[ -n "$MGMT" ] && [ -d "$MGMT" ] && [ -f "$MGMT/loop/04-build/services.json" ] || {
  echo "Usage: $0 <control-plane-repo> [--target services|control-plane|all] [--write] [--check] [--service <name>] [--json]" >&2
  echo "sync-guardrails: not a management repo: ${MGMT:-<unset>}" >&2
  exit 1; }
SOURCE="${SDL_FRAMEWORK_REPO:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
MGMT_ABS="$(cd "$MGMT" && pwd)"
REG="$MGMT_ABS/loop/04-build/services.json"

WRITE=0; CHECK=0; ONLY=""; JSON=0; TARGET_MODE="services"
while [ $# -gt 0 ]; do
  case "$1" in
    --write) WRITE=1; shift ;;
    --check) CHECK=1; shift ;;
    --target) TARGET_MODE="${2:-}"; shift 2 ;;
    --service) ONLY="${2:-}"; shift 2 ;;
    --source) SOURCE="${2:-}"; shift 2 ;;
    --json) JSON=1; shift ;;
    *) echo "sync-guardrails: unknown option $1" >&2; exit 1 ;;
  esac
done
say() { # progress goes to stderr under --json so stdout stays machine-readable
  if [ "$JSON" = "1" ]; then printf '%s\n' "$*" >&2; else printf '%s\n' "$*"; fi
}
case "$TARGET_MODE" in
  services|control-plane|all) ;;
  *) echo "sync-guardrails: --target must be services, control-plane or all" >&2; exit 1 ;;
esac
if [ -n "$ONLY" ] && [ "$TARGET_MODE" != "services" ]; then
  echo "sync-guardrails: --service only applies to --target services" >&2
  exit 1
fi
SOURCE="$(cd "$SOURCE" 2>/dev/null && pwd)" || {
  echo "sync-guardrails: framework source not found: ${SOURCE:-<unset>}" >&2; exit 1; }
[ -d "$SOURCE/templates/service-types" ] && [ -d "$SOURCE/templates/project-management" ] \
  && [ -f "$SOURCE/scripts/collect.sh" ] || {
  echo "sync-guardrails: $SOURCE is not the framework repo (use --source or SDL_FRAMEWORK_REPO)" >&2
  exit 1; }

# --- service repos: file pairs: <framework path>|<repo path> -------------------
SERVICE_PAIRS=(
  "scripts/app-verify.sh|scripts/app-verify.sh"
  "scripts/autopilot-gate.sh|scripts/autopilot-gate.sh"
  "scripts/agent-run.sh|scripts/agent-run.sh"
  "scripts/agent-run.py|scripts/agent-run.py"
  "scripts/review-record.sh|scripts/review-record.sh"
  "scripts/review-record.py|scripts/review-record.py"
  "scripts/api-contract.sh|scripts/api-contract.sh"
  "scripts/api-contract.py|scripts/api-contract.py"
  "scripts/acceptance.sh|scripts/acceptance.sh"
  "scripts/acceptance.py|scripts/acceptance.py"
  "scripts/bug.sh|scripts/bug.sh"
  "scripts/bug.py|scripts/bug.py"
  "scripts/bug-commit.sh|scripts/bug-commit.sh"
  "scripts/prune-local-reports.sh|scripts/prune-local-reports.sh"
  "scripts/push-approval.sh|scripts/push-approval.sh"
  "scripts/push-approval.py|scripts/push-approval.py"
  "scripts/context-audit.sh|scripts/context-audit.sh"
  "scripts/context-audit.py|scripts/context-audit.py"
  "scripts/sdlc|scripts/sdlc"
  "scripts/sdlc.py|scripts/sdlc.py"
  "scripts/cognition-entry.sh|scripts/cognition-entry.sh"
  "scripts/cognition-entry.py|scripts/cognition-entry.py"
  "scripts/handoff.sh|scripts/handoff.sh"
  "scripts/handoff.py|scripts/handoff.py"
  "scripts/test-quality.sh|scripts/test-quality.sh"
  "config/permissions.json|sdlc/permissions.json"
  "scripts/ci-verify.sh|scripts/ci-verify.sh"
  "scripts/change.sh|scripts/change.sh"
  "scripts/check-endpoints.sh|scripts/check-endpoints.sh"
  "scripts/red-check.sh|scripts/red-check.sh"
  "scripts/cognition.sh|scripts/cognition.sh"
  "scripts/collect.sh|.sdlc/collect.sh"
  "scripts/debt.sh|scripts/debt.sh"
  "scripts/install-hooks.sh|scripts/install-hooks.sh"
  "scripts/preflight.sh|scripts/preflight.sh"
  "scripts/agent-doctor.sh|scripts/agent-doctor.sh"
  "scripts/agent-doctor.py|scripts/agent-doctor.py"
  "scripts/bootstrap-agent.sh|scripts/bootstrap-agent.sh"
  "scripts/link-check.sh|scripts/link-check.sh"
  "scripts/link-check.py|scripts/link-check.py"
  "scripts/local-cognition.sh|scripts/local-cognition.sh"
  "scripts/replay-reports.sh|scripts/replay-reports.sh"
  "scripts/scan-findings.sh|scripts/scan-findings.sh"
  "scripts/upload-report.sh|scripts/upload-report.sh"
  "scripts/validate-skills.sh|scripts/validate-skills.sh"
  "docs/spec-template.md|docs/spec-template.md"
  "docs/plan-template.md|docs/plan-template.md"
  "docs/runbook-rollback-deploy.md|docs/runbook-rollback-deploy.md"
  "docs/github-automation.md|docs/github-automation.md"
  "config/agent-platforms.json|sdlc/agent-platforms.json"
  "config/repo-capabilities.json|sdlc/repo-capabilities.json"
  ".codex/config.toml|.codex/config.toml"
  "CODEBUDDY.md|CODEBUDDY.md"
  ".codebuddy/settings.json|.codebuddy/settings.json"
  ".claude/settings.json|.claude/settings.json"
  ".codex/hooks.json|.codex/hooks.json"
)
SERVICE_DIRS=("hooks|hooks" ".githooks|.githooks"
  ".claude/agents|.claude/agents" ".codex/agents|.codex/agents" ".opencode|.opencode"
  "tests/fixtures/agent|sdlc/agent-fixtures")

# --- control plane: the canonical set from new-project.sh ---------------------
CONTROL_SCRIPTS=(
  analyze-reports.sh validate-project.sh promote-proposal.sh sync-cognition.sh
  intake.sh intake-signal.sh install-hooks.sh signoff.py debt.sh
  review-proposals.sh sync-cognition-remote.sh cognition.sh sync-guardrails.sh
  gate-queue.sh sync-project-gates.sh local-cognition-report.sh retire-cognition.sh
  verify-report-chain.sh chain-ledger.sh adopt-cognition.sh promote-local-cognition.sh
  archive-reports.sh archive-reports.py prune-local-reports.sh
  push-approval.sh push-approval.py context-audit.sh context-audit.py
  harness-score.sh harness-score.py ratchet.sh ratchet.py
  sdlc sdlc.py cognition-entry.sh cognition-entry.py handoff.sh handoff.py
  validate-schema.py preflight.sh agent-doctor.sh agent-doctor.py bootstrap-agent.sh
  link-check.sh link-check.py
)
CONTROL_SKILLS=(commit-conventions debt-registry retro-to-rule review-proposals implement-gate)
CONTROL_PAIRS=(
  ".claude/settings.json|.claude/settings.json"
  ".codex/hooks.json|.codex/hooks.json"
  "templates/project-management/.claude/rules/project.md|.claude/rules/project.md"
  "templates/project-management/sdlc/permissions.json|sdlc/permissions.json"
  "templates/project-management/sdlc/context-registry.json|sdlc/context-registry.json"
  "docs/spec-template.md|docs/spec-template.md"
  "docs/plan-template.md|docs/plan-template.md"
  "docs/runbook-rollback-deploy.md|docs/runbook-rollback-deploy.md"
  "docs/github-automation.md|docs/github-automation.md"
  "config/agent-platforms.json|sdlc/agent-platforms.json"
  "config/repo-capabilities.json|sdlc/repo-capabilities.json"
  ".codex/config.toml|.codex/config.toml"
  "CODEBUDDY.md|CODEBUDDY.md"
  ".codebuddy/settings.json|.codebuddy/settings.json"
)
for s in "${CONTROL_SCRIPTS[@]}"; do
  CONTROL_PAIRS+=("scripts/$s|scripts/$s")
done
CONTROL_DIRS=(
  "hooks|hooks"
  ".githooks|.githooks"
  "schemas|sync/schemas"
  "templates/project-management/.github/workflows|.github/workflows"
  ".claude/agents|.claude/agents"
  ".codex/agents|.codex/agents"
  ".opencode|.opencode"
  "tests/fixtures/agent|sdlc/agent-fixtures"
)
for sk in "${CONTROL_SKILLS[@]}"; do
  CONTROL_DIRS+=(".agents/skills/$sk|.agents/skills/$sk" ".claude/skills/$sk|.claude/skills/$sk")
done

local_path_of() { # <repo> -> local clone path, exit 1 when absent
  local repo="$1" cand
  if [ -d "$repo" ] && [ -f "$repo/service.json" ]; then printf '%s\n' "$repo"; return 0; fi
  cand="$(dirname "$MGMT_ABS")/${repo##*/}"
  if [ -d "$cand" ] && [ -f "$cand/service.json" ]; then printf '%s\n' "$cand"; return 0; fi
  return 1
}

# Compare the current target against CUR_PAIRS/CUR_DIRS; fills CHANGES.
scan_changes() { # <target>
  local target="$1" dpair src dst pair src_rel dst_rel f rel
  CHANGES=()
  for dpair in "${CUR_DIRS[@]}"; do
    src="${dpair%%|*}"; dst="${dpair##*|}"
    [ -d "$SOURCE/$src" ] || continue
    while IFS= read -r -d '' f; do
      rel="${f#"$SOURCE/$src"/}"
      cmp -s "$f" "$target/$dst/$rel" || CHANGES+=("$dst/$rel")
    done < <(find "$SOURCE/$src" -type f -print0)
  done
  for pair in "${CUR_PAIRS[@]}"; do
    src_rel="${pair%%|*}"; dst_rel="${pair##*|}"
    [ -f "$SOURCE/$src_rel" ] || continue
    cmp -s "$SOURCE/$src_rel" "$target/$dst_rel" || CHANGES+=("$dst_rel")
  done
  # WorkBuddy/CodeBuddy mirrors the target's own Claude adapter (it may carry
  # service-local skill versions, so never copy the framework's mirror here).
  for mirror in skills agents; do
    [ -d "$target/.claude/$mirror" ] || continue
    while IFS= read -r -d '' f; do
      rel="${f#"$target/.claude/$mirror"/}"
      cmp -s "$f" "$target/.codebuddy/$mirror/$rel" || CHANGES+=(".codebuddy/$mirror/$rel")
    done < <(find "$target/.claude/$mirror" -type f -print0)
  done
}

# Copy CUR_PAIRS/CUR_DIRS from the framework into <target>.
write_changes() { # <target>
  local target="$1" dpair src dst pair src_rel dst_rel
  for dpair in "${CUR_DIRS[@]}"; do
    src="${dpair%%|*}"; dst="${dpair##*|}"
    [ -d "$SOURCE/$src" ] || continue
    mkdir -p "$target/$dst"
    cp -R "$SOURCE/$src/." "$target/$dst/"
  done
  for pair in "${CUR_PAIRS[@]}"; do
    src_rel="${pair%%|*}"; dst_rel="${pair##*|}"
    [ -f "$SOURCE/$src_rel" ] || continue
    mkdir -p "$(dirname "$target/$dst_rel")"
    cp "$SOURCE/$src_rel" "$target/$dst_rel"
  done
  for mirror in skills agents; do
    if [ -d "$target/.claude/$mirror" ]; then
      mkdir -p "$target/.codebuddy/$mirror"
      cp -R "$target/.claude/$mirror/." "$target/.codebuddy/$mirror/"
    fi
  done
  chmod +x "$target"/hooks/*.sh "$target"/.githooks/* 2>/dev/null || true
  chmod +x "$target"/scripts/*.sh "$target/scripts/sdlc" 2>/dev/null || true
}

changes_json() {
  if [ "${#CHANGES[@]}" -eq 0 ]; then
    printf '[]'
  else
    printf '%s\n' "${CHANGES[@]}" | jq -R -s 'split("\n")|map(select(length>0))'
  fi
}

changes_total=0
JSON_SERVICES="[]"
CP_JSON="null"

# --- services ----------------------------------------------------------------
if [ "$TARGET_MODE" = "services" ] || [ "$TARGET_MODE" = "all" ]; then
  CUR_PAIRS=("${SERVICE_PAIRS[@]}")
  CUR_DIRS=("${SERVICE_DIRS[@]}")
  while IFS=$'\t' read -r name repo; do
    [ -n "$name" ] || continue
    [ -n "$ONLY" ] && [ "$name" != "$ONLY" ] && continue
    target="$(local_path_of "$repo" || true)"
    if [ -z "$target" ]; then
      echo "sync-guardrails: skip $name (no local clone for $repo)" >&2
      JSON_SERVICES="$(printf '%s' "$JSON_SERVICES" | jq --arg n "$name" --arg r "$repo" \
        '. + [{name:$n,path:null,skipped:true,changes:[]}]')"
      continue
    fi

    scan_changes "$target"
    n="${#CHANGES[@]}"
    changes_total=$((changes_total + n))
    if [ "$n" -eq 0 ]; then
      say "sync-guardrails: $name up to date"
    else
      say "sync-guardrails: $name has $n difference(s)"
      for c in "${CHANGES[@]}"; do say "  ~ $c"; done
    fi

    if [ "$WRITE" = "1" ] && [ "$n" -gt 0 ]; then
      write_changes "$target"
      bash "$target/scripts/install-hooks.sh" >/dev/null 2>&1 || true
      say "sync-guardrails: wrote $n file(s) into $name"
    fi

    JSON_SERVICES="$(printf '%s' "$JSON_SERVICES" | jq --arg n "$name" --arg p "$target" \
      --argjson ch "$(changes_json)" \
      '. + [{name:$n,path:$p,skipped:false,changes:$ch}]')"
  done <<< "$(jq -r '.services[] | [.name,.repo]|@tsv' "$REG")"
fi

# --- control plane -----------------------------------------------------------
if [ "$TARGET_MODE" = "control-plane" ] || [ "$TARGET_MODE" = "all" ]; then
  CUR_PAIRS=("${CONTROL_PAIRS[@]}")
  CUR_DIRS=("${CONTROL_DIRS[@]}")
  scan_changes "$MGMT_ABS"
  n="${#CHANGES[@]}"
  changes_total=$((changes_total + n))
  if [ "$n" -eq 0 ]; then
    say "sync-guardrails: control-plane up to date"
  else
    say "sync-guardrails: control-plane has $n difference(s)"
    for c in "${CHANGES[@]}"; do say "  ~ $c"; done
  fi

  if [ "$WRITE" = "1" ] && [ "$n" -gt 0 ]; then
    write_changes "$MGMT_ABS"
    bash "$MGMT_ABS/scripts/install-hooks.sh" >/dev/null 2>&1 || true
    say "sync-guardrails: wrote $n file(s) into control-plane"
  fi

  CP_JSON="$(jq -n --arg p "$MGMT_ABS" --argjson ch "$(changes_json)" \
    '{path:$p,skipped:false,changes:$ch}')"
fi

if [ "$JSON" = "1" ]; then
  jq -n --arg mgmt "$MGMT_ABS" --arg target "$TARGET_MODE" \
    --argjson dry "$([ "$WRITE" = 1 ] && echo false || echo true)" \
    --argjson svc "$JSON_SERVICES" --argjson cp "$CP_JSON" --argjson total "$changes_total" \
    '{managementRepo:$mgmt,target:$target,dryRun:$dry,totalChanges:$total,controlPlane:$cp,services:$svc}'
else
  echo "sync-guardrails: $changes_total difference(s) [$TARGET_MODE]$([ "$WRITE" = 1 ] && echo ' (written)' || echo ' (dry-run)')"
fi
[ "$CHECK" = "1" ] && [ "$changes_total" -gt 0 ] && exit 1
exit 0
