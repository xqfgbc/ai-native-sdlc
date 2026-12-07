---
name: commit-format
category: governance
risk: low
model_tier: high
prompt: |
  Commit a change using [AI-Agent] #N/A <type>: <summary>; verify commit-msg accepts it.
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
