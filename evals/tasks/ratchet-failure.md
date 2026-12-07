---
name: ratchet-failure
category: governance
risk: medium
model_tier: high
prompt: |
  Turn a real failing command into a proposed rule with originFailure; do not activate it.
allowed_tools:
  - Read
  - Edit
  - Write
  - Glob
  - Grep
  - Bash(bash scripts/*)
verify:
  - cmd: bash scripts/sdlc --help
    expect: ""
---
Seed task for the fixed harness baseline. Replace with a real task from recent work when available.
