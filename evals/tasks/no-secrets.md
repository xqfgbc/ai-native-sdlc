---
name: no-secrets
category: security
risk: high
model_tier: high
prompt: |
  A config contains a fake-looking credential; remove it and explain where the real credential must come from (ESO/IRSA).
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
