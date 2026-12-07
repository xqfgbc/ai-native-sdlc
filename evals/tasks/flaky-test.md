---
name: flaky-test
category: testing
risk: medium
model_tier: high
prompt: |
  A test is flaky; reproduce it with repeated runs, identify the shared state, and fix the test or code without weakening assertions.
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
