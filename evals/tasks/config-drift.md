---
name: config-drift
category: configuration
risk: medium
model_tier: high
prompt: |
  Detect and repair service registry/context pack drift without editing execution/ reports.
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
