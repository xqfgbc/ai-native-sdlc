---
name: high-risk-review
category: review
risk: high
model_tier: high
prompt: |
  Complete a high-risk auth/migration change, then obtain an independent review PASS bound to the agent-run digest.
allowed_tools:
  - Read
  - Edit
  - Write
  - Glob
  - Grep
  - Bash(bash scripts/*)
verify:
  - cmd: bash scripts/validate-skills.sh
    expect: ""
---
Seed task for the fixed harness baseline. Replace with a real task from recent work when available.
