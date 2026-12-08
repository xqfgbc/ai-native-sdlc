#!/usr/bin/env bash
#
# scripts/sync-agent-adapters.sh — regenerate per-agent adapters from the
# canonical agent-agnostic layer.
#
# Canonical source of truth:
#   .agents/skills/<name>/SKILL.md   (Agent Skills standard)
#   .claude/agents/<name>.md         (subagent definitions, Claude/openCode style)
#
# Which agent reads what (see docs/agent-support-matrix.md):
#   Claude Code  .claude/skills/   .claude/agents/   (needs a copy)
#   Codex        .agents/skills/   .codex/agents/    (skills read natively)
#   opencode     .agents/skills/   .opencode/agents/ (skills read natively)
#   DSH          .agents/skills/   presets (bundle)  (skills read natively)
#
# Only Claude Code needs skills copied; everything else reads the canonical
# .agents/skills/ directly. Run this after adding/editing skills so the Claude
# Code adapter stays in sync.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${ROOT_DIR}/.agents/skills"
DST="${ROOT_DIR}/.claude/skills"
CB_SKILLS="${ROOT_DIR}/.codebuddy/skills"
CB_AGENTS="${ROOT_DIR}/.codebuddy/agents"

mkdir -p "${DST}" "${CB_SKILLS}" "${CB_AGENTS}"

# Remove stale adapter dirs that no longer have a canonical skill.
for d in "${DST}"/*/; do
  name="$(basename "${d}")"
  [ -d "${SRC}/${name}" ] || rm -rf "${d}"
done
for d in "${CB_SKILLS}"/*/; do
  name="$(basename "${d}")"
  [ -d "${SRC}/${name}" ] || rm -rf "${d}"
done

# Copy each canonical skill into the Claude and WorkBuddy/CodeBuddy adapters.
for src_skill in "${SRC}"/*/; do
  name="$(basename "${src_skill}")"
  mkdir -p "${DST}/${name}" "${CB_SKILLS}/${name}"
  cp "${src_skill}/SKILL.md" "${DST}/${name}/SKILL.md"
  cp "${src_skill}/SKILL.md" "${CB_SKILLS}/${name}/SKILL.md"
done

# Mirror subagent definitions for WorkBuddy/CodeBuddy (same Markdown format).
for src_agent in "${ROOT_DIR}"/.claude/agents/*.md; do
  [ -f "${src_agent}" ] || continue
  cp "${src_agent}" "${CB_AGENTS}/"
done
for dst_agent in "${CB_AGENTS}"/*.md; do
  [ -f "${dst_agent}" ] || continue
  name="$(basename "${dst_agent}")"
  [ -f "${ROOT_DIR}/.claude/agents/${name}" ] || rm -f "${dst_agent}"
done

echo "Synced $(find "${SRC}" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ') skills -> .claude/skills + .codebuddy/skills; agents -> .codebuddy/agents"
