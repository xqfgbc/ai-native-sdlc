---
name: context-governance
description: Audit and update the context registry (sources, owners, precedence, TTL, trust) before adding rules or changing what agents read. Use at spec/plan and when a context conflict or stale doc appears.
---

# Context governance

The registry is metadata, not content. It makes "what the agent sees, who owns
it, which version, and which rule wins" explicit and auditable.

## Commands

```bash
bash scripts/context-audit.sh . --json             # validate/fingerprint
bash scripts/context-audit.sh . --strict --json    # CI gate
```

- `contextVersion/contextHash` are recorded in `agent-run` reports.
- Missing owner, source, TTL, trust or redaction is an error.
- Stale sources and always-loaded budget overruns are warnings; `--strict` fails.
- External sources must be `load=on-demand` and have a redaction policy.

## Precedence

When sources conflict, use the registry ladder:

```
safety/policy > user current instruction > project constitution > project AGENTS
> S2 pack > service AGENTS/CLAUDE > stage skill > spec/plan > local memory > external
```

Do not resolve a conflict by picking the most convenient file. If two sources
disagree, record it and ask the owner; safety/policy is an absolute cap.

## Change rules

- Adding/changing a source: PR with registry entry + content; owner signs.
- Changing precedence/trust/redaction: steward + policy owner approve.
- Agents may propose changes; they must not self-approve or edit safety entries.
- Retire stale sources instead of leaving them in the registry.
