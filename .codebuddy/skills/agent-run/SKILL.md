---
name: agent-run
description: Record task-scoped execution evidence (baseline, scope, red test, new lint, final digest) before pushing a service change. Use at Stage 3b/4 when a change spans multiple files or needs review evidence.
---

# Agent Run (lite)

Prove the narrower claim that the repo is green *for this change*: it stayed in
its declared paths, the red test failed on an assertion, and the final report
still matches the working tree. State stays in `.sdlc/run/<task>/`.

## When to use

- Service changes touching more than one file, or any bug fix.
- Before `git push` when you want the push gate to check task evidence.
- Skip for docs-only, formatting-only, or one-line changes.

## Steps

1. Declare the work item(s) before editing:

   ```bash
   bash scripts/agent-run.sh start --id <task> \
     --paths "src/main/**,src/test/**" --tests "src/test/**"
   ```

   `--paths` is the allowed change scope; `--tests` is the test-file scope.
   For several items use `--work-items items.json` (`[{id,paths,tests,testCmd}]`).
   The command records HEAD, dirty-file hashes, and a build/test/lint baseline.

2. For a bug fix, run the red test before changing production code:

   ```bash
   bash scripts/agent-run.sh red --item 1 -- ./gradlew test --tests '*YourTest'
   ```

   It must fail on an assertion (compile errors do not count), and only the
   item's test files may have changed.

3. After each work item:

   ```bash
   bash scripts/agent-run.sh item 1
   ```

   It runs the item test command, checks the declared scope, and fails only on
   **new** lint lines relative to the start baseline.

4. When all items pass:

   ```bash
   bash scripts/agent-run.sh final
   bash scripts/agent-run.sh verify --id <task> --json
   ```

   `final` writes `report.json` with a changed-content digest; any later edit
   makes `verify` fail until you rerun `final`. Add `--publish` to copy the
   report to `sdlc/evidence/<task>/` for CI.

## Push gate

`pre-push` reads `SDL_RUN_ID` or `.sdlc/run/current`. Default is **shadow**
(warn only). Set `SDL_AGENT_RUN_MODE=block` to make a missing/stale report fail
the push. `SDL_SKIP_VERIFY` does not bypass this check. CI (`scripts/ci-verify.sh`)
verifies published evidence under `sdlc/evidence/`; local hooks are only fast feedback.

## Guardrails

- Never edit `.sdlc/run/` by hand to make `verify` pass; rerun `final`.
- Never widen `--paths` just to silence a scope violation; update the plan first.
- The report is evidence, not approval: human review/merge gates still apply.
