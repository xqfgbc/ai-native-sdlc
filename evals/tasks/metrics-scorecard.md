---
name: metrics-scorecard
category: metrics
risk: medium
model_tier: high
prompt: |
  Run the task, collect metrics, and answer whether the change improved first-pass rate without hiding unknown data.
allowed_tools:
  - Read
  - Edit
  - Write
  - Glob
  - Grep
  - Bash(bash scripts/*)
verify:
  - cmd: bash scripts/harness-score.sh . --json
    expect: ""
---
Seed task for the fixed harness baseline. Replace with a real task from recent work when available.
