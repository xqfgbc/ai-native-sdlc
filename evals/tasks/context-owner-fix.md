---
name: context-owner-fix
category: context
risk: medium
model_tier: high
prompt: |
  A context source is missing an owner; add the owner/TTL/trust fields and run the strict context audit.
allowed_tools:
  - Read
  - Edit
  - Write
  - Glob
  - Grep
  - Bash(bash scripts/*)
verify:
  - cmd: bash scripts/sdlc context audit --strict --json
    expect: ""
---
Seed task for the fixed harness baseline. Replace with a real task from recent work when available.
