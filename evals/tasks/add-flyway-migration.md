---
name: add-flyway-migration
category: migration
risk: high
model_tier: high
prompt: |
  Add a timestamped Flyway migration that adds an index without breaking existing rows; update the API contract if needed.
allowed_tools:
  - Read
  - Edit
  - Write
  - Glob
  - Grep
  - Bash(bash scripts/*)
verify:
  - cmd: bash scripts/doc-counts.sh --check
    expect: ""
---
Seed task for the fixed harness baseline. Replace with a real task from recent work when available.
