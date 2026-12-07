# Infrastructure rules (infrastructure/)

- Entities live in `infrastructure.entity`; adapters map entity <-> domain.
- No `@Data` on entities; no `open-in-view`; LAZY associations; no N+1.
- Enums persist via explicit converters; migrations are Flyway timestamped and immutable.
- No secrets in config or logs; credentials come from ESO/IRSA.
