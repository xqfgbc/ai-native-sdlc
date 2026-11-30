---
name: api-contract
description: Produce and approve an OpenAPI 3.1 contract before implementing an endpoint change. Use in spec/design and before pre-push when controllers, DTOs, or docs/api change.
---

# API contract

An API change is not implemented until its contract is valid and approved. The
approval is bound to the contract file's SHA-256; editing the contract
invalidates it.

## Steps

1. In spec/design, write `docs/api/openapi.json` (JSON is easiest; YAML is also
   accepted). Minimum per operation: `operationId`, `responses`, and no external
   `$ref` (only `#/...`).

2. Validate:

   ```bash
   bash scripts/api-contract.sh validate --json
   ```

3. A human approves the exact file:

   ```bash
   bash scripts/api-contract.sh approve --owner <name>
   ```

   This writes `sdlc/api-contract/approval.json` (tracked). Commit it with the
   contract.

4. Before push/merge:

   ```bash
   bash scripts/api-contract.sh verify --json
   ```

   It detects API-related changes (default: `**/apis/**`, `**/*Controller.java`,
   `docs/api/openapi.*`; override in `sdlc/api-contract-policy.json`). Low-risk
   changes pass without a contract.

## Enforcement

- `pre-push` blocks an API change without a valid/current approval.
- `ci-verify.sh` runs the same check in GitHub Actions.
- `SDL_API_CONTRACT_MODE=shadow` is only for deliberate rollout; do not use it
  to ship an unapproved API.

## Rules

- Contract change → re-approve; do not reuse an old approval.
- Do not put secrets or real customer data in examples.
- Error responses, auth, and pagination belong in the contract, not only in prose.
