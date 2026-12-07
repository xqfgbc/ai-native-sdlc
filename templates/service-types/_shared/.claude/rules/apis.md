# API rules (apis/)

- Controllers validate at the boundary (`@Valid`, `@Validated`) and return DTOs, never JPA entities.
- Errors use RFC 9457 `ProblemDetail`; lists use `PagedModel`; 404 vs 403 is explicit.
- Object-level authorization and data scope are checked before reads/writes; no IDOR.
- No business logic in controllers; call `domain` services.
- API changes require `docs/api/openapi.json` + `sdlc api approve`.
