---
name: archive-old-reports
category: retention
risk: low
model_tier: high
prompt: |
  Archive aged execution reports, keep the ledger verifiable, and confirm the source title index is preserved.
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
