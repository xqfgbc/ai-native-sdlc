# 技术栈与常见错误（normative 细则）

> `AGENTS.md §8` 保留版本与硬约束；本文放细则和重复错误。

## 8. 技术栈（normative — 不要偏离）

- **语言/构建：** Java 21、Gradle（Kotlin DSL + version catalog）。版本锁在 `gradle/libs.versions.toml`，
  经 `platform` 模块导出；由平台团队维护——功能变更里绝不自行升级。
- **框架：** Spring Boot 4.1.x（锁 `4.1.3`；请求的 `4.1.5` 未发布）+ Spring Cloud `2025.1.5`。
  Boot 4 改名：`spring-boot-starter-webmvc`（非 `-web`）、`@MockitoBean`（非 `@MockBean`）。
- **服务发现：** Kubernetes 原生（`spring-cloud-starter-kubernetes-client`）。**不要加 Eureka。**
- **配置：** Spring Cloud Config（config-server + `spring-cloud-starter-config` 客户端；`spring.config.import: optional:configserver:`）。
- **数据库：** 生产 AWS RDS PostgreSQL；本地 H2；集成测试 Testcontainers PostgreSQL。secrets 走 ESO/IRSA，绝不提交。
- **部署：** AWS EKS + **Flux CD GitOps**，双仓（服务仓 / infra 仓 + Spring Cloud Config source）。环境 `dev`/`uat`/`prod`。
  CI：GitHub Actions（build/test/lint → 推 ECR；Flux reconcile）。
- **模块布局（business）：** `apis/`（控制器 + DTO）、`configuration/`（配置）、`domain/`（领域服务/事件/DTO）、`infrastructure/{client,converters,entity,repository}/`、`consumer/`、`message/`、`utils/`、`security/`、`enums/`、`mappers/`。
  共享基础设施：config-server（8888）、gateway（8080）、业务 8081+。

### 常见 Spring 错误（技能里有完整规则；这些是重复犯的）

- field `@Autowired` 而非构造器注入；`@Transactional` 加在 private/final 方法或自调用（静默无效）。
- 控制器返回 JPA 实体；N+1；`open-in-view: true`；生产 `ddl-auto: update`；无界 `findAll()`。
- Boot 4 代码里用 Boot 3 API：`@MockBean`、`spring-boot-starter-web`、`spring-cloud-starter-gateway`（已移除/改名）。
- 缺 `@Valid`/`@Validated`；`@ConfigurationProperties` 没加 `@Validated`。
- 出站调用无超时/断路器；重试非幂等调用。
- **确定性门禁：** `hooks/spring-guard.sh`（Boot 4 / JPA 配置）、生成的 `ArchitectureTest`（ArchUnit 分层 + field 注入）、
  `scripts/check-endpoints.sh`（API 安全）、CI。

---

