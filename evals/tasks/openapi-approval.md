---
name: openapi-approval
category: api
risk: medium
model_tier: high
prompt: |
  Add an endpoint contract to docs/api/openapi.json, validate it, and bind human approval to its SHA before implementation.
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
