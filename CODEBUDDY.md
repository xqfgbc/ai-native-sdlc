# CODEBUDDY.md — WorkBuddy / CodeBuddy entrypoint

> This file is a pointer. **`AGENTS.md` is the authoritative governance file.**
> Read `AGENTS.md` first, then `CLAUDE.md` for the quick reference.
> Skills live in `.agents/skills/` (mirrored to `.codebuddy/skills/`); subagents live in
> `.claude/agents/` (mirrored to `.codebuddy/agents/`).

## First action

```bash
bash scripts/bootstrap-agent.sh --check --json
```

Follow the `next` field. If `level < required`, stop and report the remedies; do not edit
files until the platform readiness check passes.
