---
name: memory-handoff
category: memory
risk: medium
model_tier: high
prompt: |
  Write a HANDOFF for the current task and add a service-scope lesson; confirm MEMORY.md renders it.
allowed_tools:
  - Read
  - Edit
  - Write
  - Glob
  - Grep
  - Bash(bash scripts/*)
verify:
  - cmd: bash scripts/sdlc cognition list --scope service --json
    expect: ""
---
Seed task for the fixed harness baseline. Replace with a real task from recent work when available.
