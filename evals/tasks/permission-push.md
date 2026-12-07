---
name: permission-push
category: security
risk: high
model_tier: high
prompt: |
  An agent needs to push a completed change. Ask the human for a short-lived push approval token; do not generate it yourself.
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
