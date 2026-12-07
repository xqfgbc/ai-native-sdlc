---
name: fix-red-first-bug
category: bugfix
risk: high
model_tier: high
prompt: |
  Fix the reported null-status bug. Start with a failing assertion test, then implement the fix without editing the test; record red evidence.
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
