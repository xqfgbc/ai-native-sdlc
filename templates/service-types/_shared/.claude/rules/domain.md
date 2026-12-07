# Domain rules (domain/)

- No Spring Web, servlet, HTTP, or infrastructure imports.
- Constructor injection; `@Transactional` only on public service methods; read paths `readOnly=true`.
- Domain models are immutable records; never expose persistence entities.
- Outbound calls/events have explicit timeouts, retries, idempotency and failure semantics.
