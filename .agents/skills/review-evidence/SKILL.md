---
name: review-evidence
description: Bind a code-review PASS to the current agent-run digest for high-risk changes (auth, money, DB migration, cross-service clients, prod config). Use after agent-run final and before push.
---

# Review evidence

A high-risk change needs a current review PASS, not a chat statement. The PASS is
bound to the `agent-run` report digest; any code change invalidates it.

## When review is required

`sdlc/review-policy.json` lists the high-risk globs. Defaults: `security/`,
`auth/`, `db/migration/`, `payment/`, `billing/`, `money/`, `client/`,
`application-prod*`. Low-risk changes do not need this step.

## Steps

1. Finish the task evidence first:

   ```bash
   bash scripts/agent-run.sh final
   bash scripts/agent-run.sh verify --id <task> --json
   ```

2. A **separate reviewer session/agent** records the verdict. The author cannot
   review their own task. A PASS requires all four groups verified or
   not-applicable:

   ```bash
   bash scripts/review-record.sh record --task <task> --verdict PASS \
     --reviewer <reviewer> --author <author> --independent \
     --checks '{"files-symbols":"verified","method-logic":"verified",
                "design-requirements":"verified","refactoring":"verified"}'
   ```

   For FAIL/BLOCKED, include the concrete issue and the failed group. Add
   `--publish` to copy the record to `sdlc/evidence/<task>/` for CI.

3. Check the gate locally:

   ```bash
   bash scripts/review-record.sh verify --task <task> --json
   ```

4. `pre-push` blocks a high-risk change without a current PASS. Deliberate
   shadow mode is `SDL_REVIEW_MODE=shadow`; do not use it to bypass a real review.
   CI (`scripts/ci-verify.sh`) verifies published evidence under `sdlc/evidence/`.

## Rules

- The same digest allows at most 5 FAIL records; after that, hand off to a human.
- A new digest invalidates the old PASS; rerun `agent-run final` and review.
- Checks are four groups: files-symbols, method-logic, design-requirements,
  refactoring. Do not substitute a score or "no findings" for the groups.
- The record is evidence, not merge approval; CODEOWNERS/branch protection still apply.
