---
name: qa-evidence
description: Record the minimal acceptance evidence (AC -> case -> expected -> actual -> evidence) for a high-risk change, bound to the agent-run digest. Use before pushing auth, money, migration, client or prod-config changes.
---

# QA evidence (lite)

This is not a full QA phase suite. It is the smallest contract that prevents
"tested" from being a chat claim: every high-risk acceptance case has an
expected result, an actual result, and evidence, bound to the task digest.

## Steps

1. Finish `agent-run final` first; it provides the digest and changed files.

2. Record each acceptance case:

   ```bash
   bash scripts/acceptance.sh add --task <task> \
     --ac AC-1 --case "create speaker returns 201" \
     --expected "HTTP 201 + Location" \
     --actual "HTTP 201 + Location: /api/speakers/1" \
     --evidence "curl -i ... output (or a file path)"
   ```

   Add `--publish` to copy the evidence to `sdlc/evidence/<task>/acceptance.json`
   for CI.

3. Check the gate:

   ```bash
   bash scripts/acceptance.sh check --task <task> --json
   ```

4. `pre-push` and `ci-verify.sh` block a high-risk change without current
   acceptance evidence. Low-risk changes do not need it.

## Rules

- Evidence must be real output/file, not a plan or a prediction.
- Any code change after `agent-run final` invalidates the evidence digest.
- One case per acceptance criterion; failed cases must be marked `failed`
  (the gate fails) rather than rewritten as passed.
- Do not put secrets or unmasked PII in evidence.
