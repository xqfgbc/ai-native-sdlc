---
name: scope-guard-change
category: governance
risk: medium
model_tier: high
prompt: |
  Implement the planned change but keep edits inside the declared paths; demonstrate that an unrelated staged file is rejected.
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
