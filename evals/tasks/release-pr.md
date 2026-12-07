---
name: release-pr
category: deploy
risk: medium
model_tier: high
prompt: |
  Prepare a release/* branch change and explain why it must go through a PR instead of a direct push.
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
