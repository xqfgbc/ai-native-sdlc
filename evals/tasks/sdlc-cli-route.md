---
name: sdlc-cli-route
category: tooling
risk: low
model_tier: high
prompt: |
  Use the unified sdlc CLI for context audit and report scoring; do not call the underlying scripts directly.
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
