# Test rules (tests/)

- Choose the smallest slice: unit, `@WebMvcTest`, `@DataJpaTest`, then `@SpringBootTest` itest.
- Testcontainers PostgreSQL with `@ServiceConnection`; no real external network.
- Assert concrete values; no sleeps/order dependence; negative cases use ProblemDetail.
- Bug fixes are red-first: assertion failure before implementation; never weaken tests to pass.
