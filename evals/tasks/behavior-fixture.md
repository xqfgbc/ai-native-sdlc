---
name: behavior-fixture
category: testing
risk: high
model_tier: high
prompt: |
  Add an approved fixture for a high-risk user path and make the behavior test fail before the fix.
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
