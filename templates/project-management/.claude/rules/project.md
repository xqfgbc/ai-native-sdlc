# Project rules (control plane)

- `execution/` is append-only; never hand-edit collector reports.
- `knowledge/pack.json` active items require human sign-off; AI writes proposals only.
- `sdlc/context-registry.json` is authoritative for context owner/precedence/TTL.
- MEMORY.md is rendered; HANDOFF.md is task state, not a rule.
