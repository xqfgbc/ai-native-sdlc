---
name: bug-workflow
description: Run the file-backed bug lifecycle (backlog -> in_progress -> ready_for_test -> fixed/closed) with red-test and retest evidence. Use for any reported defect.
---

# Bug workflow

`bug.json` is the machine state; chat reports are not. A fix needs a red test,
and closing needs a passed retest.

## Steps

```bash
bash scripts/bug.sh create --id BUG-123 --title "..." --severity P2
bash scripts/bug.sh start --id BUG-123

# Reproduce: the red command must fail on an assertion, not a compile error.
bash scripts/bug.sh red --id BUG-123 --command "./gradlew test --tests '*YourTest'"

# Implement the fix, then mark it ready for test.
bash scripts/bug.sh fix --id BUG-123 --commit <sha>
```

QA/retest:

```bash
bash scripts/bug.sh retest --id BUG-123 --command "./gradlew test --tests '*YourTest'"
```

- Passed retest → `fixed`; then `close --reason "..."`.
- Failed retest → original becomes `closed` with a reason and a follow-up
  `<ID>-R2` is created at `backlog`. Do not rewrite history.
- `close` without a passed retest is rejected.

## Commit / evidence rules

- Use the bug id as the ticket: `[AI-Agent] #BUG-123 fix: ...`.
- Commit `sdlc/bugs/<id>/bug.json`; it is the audit trail.
- `scripts/bug.sh validate` runs in pre-push/CI and rejects:
  `ready_for_test` without red evidence, or `closed` without a passed retest
  (or a follow-up).
- Commit the fix + evidence with the scoped helper:

  ```bash
  bash scripts/bug-commit.sh BUG-123 --paths "src/main/**,src/test/**"
  ```

  It refuses staged files outside `sdlc/bugs/<ID>/**` and the declared fix
  paths, and the message must contain `#BUG-123`.
