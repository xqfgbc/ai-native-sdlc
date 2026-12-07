# Approved behavior fixtures

High-risk user paths should use approved fixtures rather than inline ad-hoc data.
- Keep one fixture per scenario, with a stable name.
- Fixtures are data: do not put real customer PII or secrets in them.
- A test that depends on a fixture must reference its name and expected observable outcome.
- Changing an approved fixture requires review evidence (same as a behavior change).
