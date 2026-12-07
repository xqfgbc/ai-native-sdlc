---
name: acceptance-evidence
category: qa
risk: high
model_tier: high
prompt: |
  Record AC, expected/actual results and real evidence for a high-risk change; verify the acceptance digest.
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
