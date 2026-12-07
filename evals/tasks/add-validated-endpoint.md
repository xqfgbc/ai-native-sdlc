---
name: add-validated-endpoint
category: add-endpoint
risk: high
model_tier: high
prompt: |
  Add a POST endpoint that validates a request body and returns 201 + Location. Use the accepted plan, spring-service-conventions and secure-api-review; run the verify loop before reporting done.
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
