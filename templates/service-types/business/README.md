# {{SERVICE}} — business service (Spring Boot 4.1.3 / JDK 21)

**目的**：{{SERVICE}} 是项目的业务服务，负责 **（待填写）本项目拥有的数据、对外 API、依赖的上下游**。
以本仓 `AGENTS.md` 与控制平面仓 `loop/02-spec/REQ-*/spec.md` 为准，本段随 spec 更新。

当前是生成器脚手架：示例接口 `GET /api/hello`（`apis/HelloController` → `domain/HelloService`）；包结构见 `AGENTS.md`。
实现第一个真实需求时替换它，并在 `feature-map.md` 登记“功能 → 需求 → 验证命令 → 状态”。

## 本地启动与调试

前置：JDK 21 + Podman。本地 `local` profile 使用 Podman 里的 PostgreSQL 17，Flyway 负责建表，
不连 Config Server、关闭 K8s discovery。

```bash
bash scripts/dev-db.sh up                                   # 幂等；首次会自动启动 podman machine
./gradlew bootRun --args='--spring.profiles.active=local'    # http://localhost:8081，Flyway 自动迁移
curl -fsS http://localhost:8081/actuator/health              # {"status":"UP"}
bash scripts/app-verify.sh smoke                             # 起服务并轮询 /actuator/health
```

- 端口：`SERVER_PORT`（默认 8081）；数据库：`DB_URL` / `DB_USERNAME` / `DB_PASSWORD`（默认 {{SERVICE}}/{{SERVICE}}/{{SERVICE}}）。
- 本地配置：`src/main/resources/application-local.yml`。
- itest 需要 Testcontainers 能连到 Podman：

```bash
SOCK=$(podman machine inspect <machine-name> --format '{{.ConnectionInfo.PodmanSocket.Path}}')
DOCKER_HOST="unix://$SOCK" TESTCONTAINERS_RYUK_DISABLED=true \
TESTCONTAINERS_DOCKER_SOCKET_OVERRIDE=/var/run/docker.sock ./gradlew check
```

检查：

```bash
./gradlew test                            # 单测 + ArchitectureTest
./gradlew checkstyleMain checkstyleTest   # 风格
./gradlew check                           # 含 src/itest（Testcontainers，需要 Docker/Podman 运行中）
bash scripts/app-verify.sh build|test|lint|itest|all|smoke
```

## 独立开发（无 control-plane）

只 clone 本服务仓也能开发、测试和提交；知识闭环的"分析 / 签核 / 下发"需要控制平面。

| 能力 | 单仓是否可用 | 说明 |
|---|---|---|
| build / test / lint、local profile | ✅ | `bash scripts/app-verify.sh build|test|lint` |
| pre-commit / commit-msg / pre-push | ✅ | hooks 随仓；新 clone 首个会话自动安装 |
| collect | ⚠️ 降级 | 报告写到 `sync/reports/<sha>.json`，`lastCollectedSha` 前进，`lastUploadedSha` 不动 |
| 补传到 control-plane | ✅ 有控制平面时 | `bash scripts/replay-reports.sh <mgmt>` |
| analyze / 签核 / 认知下发 | ❌ | 只在控制平面仓 |

### 找到控制平面

解析顺序：`SDL_MGMT_REPO` → 同级 `<project>-control-plane` → `.sdlc/config.json` 的 `managementRepo`。
`SDL_MGMT_REPO` 显式设置但目录不存在时会报错，不会回落到别的项目。

```bash
bash .sdlc/collect.sh --resolve-mgmt        # 打印解析到的路径；找不到 exit 1
SDL_MGMT_REPO=/path/to/control-plane bash .sdlc/collect.sh
```

### 离线采集后补传

```bash
bash .sdlc/collect.sh                       # 没有控制平面：报告留本地并打印警告
bash scripts/replay-reports.sh <mgmt> --dry-run
bash scripts/replay-reports.sh <mgmt>       # 幂等；已存在的报告跳过
```

报告链由控制平面的 `verify-report-chain.sh` 校验；不要手工修改 `sync/reports/`，
也不要绕过 `lastUploadedSha` 直接删除未上传报告。

## 数据库迁移（Flyway）

- 文件名固定为 `V<yyyy_MM_dd_HH_mm>__<Description>.sql`，例如 `V2026_11_30_15_30__Add_Speaker_Status.sql`。
- 描述只需可读；建议 `Create_Table_<table>`、`Alter_Table_<table>_<change>` 这类风格，但不强制。
- 已应用的迁移**不可修改**（checksum 会变）；任何变更都新建文件。
- `spring.flyway.out-of-order=true`：并行分支的较晚时间戳可以先应用、后补，Flyway 允许乱序。
- 本地历史里若还有旧的 `V1/V2` 版本号，用一次性 SQL 更新 `flyway_schema_history` 的 `version/script`
  （或重置本地库）；生产环境走正常的迁移评审，不要手工改历史。

## AI 如何使用本项目

0. **统一入口**：优先用 `bash scripts/sdlc <domain> <action>`（task/review/accept/api/bug/context/report/verify/cognition/handoff）。
1. **开工前**：读 `AGENTS.md`（本仓规则）。新 clone 的首个 Claude Code / WorkBuddy 会话会自动执行
   `scripts/bootstrap-agent.sh --apply --local`；其他 agent 按 `AGENTS.md` 第 0 步手动跑一次（幂等）。
2. **变更循环**：`intent → spec → plan → build → test → deploy → maintain`；没有接受的 plan 不写代码。
   按需加载 `.agents/skills/`（spring-service-conventions、spring-data-jpa、spring-testing、
   secure-api-review、resiliency-review、verify-work …），不要即兴发挥。
3. **开发约定**：构造器注入；金额用 `BigDecimal`；请求体 `@Valid`；错误用 RFC 9457 `ProblemDetail`；
   列表用 `PagedModel`；出站调用显式超时 + Resilience4j；禁止 field `@Autowired`、返回 JPA 实体、N+1、
   生产 `ddl-auto: update`。细节见 skills 与 `AGENTS.md`。
4. **链路追踪**：入站 W3C `traceparent` 自动提取，日志 correlation 带 `[service,traceId,spanId]`；
   出站必须使用自动配置的 `RestClient.Builder`（或 `WebClient.Builder`）构建客户端，traceparent 才会自动注入；
   不要手写 HTTP 客户端。跨线程用注入的 `taskExecutor`（AsyncConfig 已配置上下文与 MDC 传播），
   禁止裸线程池/`new Thread`/默认池 `CompletableFuture`（ArchUnit 拦截）。已验证：入站 traceparent 被尊重、出站自动注入（`TracingPropagationIT`），
   日志 correlation 带 traceId/spanId。CloudWatch 走 OTLP→ADOT：AWS 环境设 `OTLP_TRACING_ENABLED=true` 与
   `MANAGEMENT_OPENTELEMETRY_TRACING_EXPORT_OTLP_ENDPOINT=<adot collector>`。
5. **验证后再说完成**：`bash scripts/app-verify.sh all`（itest 需 Docker/Podman）或至少 build+test+lint，
   把输出贴进结果；同步 `feature-map.md`。测试失败改代码，不改测试（bug 修复流程除外）。
6. **提交与门禁**：消息遵循 `AGENTS.md §6`（如 `[AI-Agent] #N/A feat: add {{SERVICE}} lookup`）。
   `pre-commit`（secret / 受保护路径 / Boot4 违规）、`commit-msg`、`pre-push`（推送前 build+test+lint）
   会自动执行；`release*` 分支必须走 PR，其他分支可直推但必须先过验证。
7. **采集与会话**：commit 后运行 `bash .sdlc/collect.sh`，增量报告上传到控制平面仓 `execution/`；
   会话结束写 `sdlc/session-log/<YYYYMMDD-HHMM>.md`。
8. **部署**：`docker build` 镜像 → ECR → `{{PROJECT}}-aws-infra` 仓的 Flux ImagePolicy 跟进 dev；
   uat/prod 走 infra 仓 tag-bump PR，生产需要发布经理授权（`production-gate` hook）。
   CI 已接入：`.github/workflows/verify.yml` 运行 `scripts/ci-verify.sh`（build/test/lint + 上下文审计 + 证据 + 高风险审查）；
   ECR 尚未接入。本地 hook 只做快速失败，**以 CI 结果为准**。
9. **认知与交接**：`bash scripts/sdlc cognition ...` 管理 S1/S2 条目；`MEMORY.md` 是 active lesson/context 的渲染；
   `HANDOFF.md` 是任务状态（自动覆盖，不评审/不下发）。
10. **测试质量**：`bash scripts/test-quality.sh . --coverage-only`（CI）与每周 `test-quality.yml` 跑 flaky；
    配置 `sdlc/test-quality.json`。测试/lint 弱化需 `SDL_TEST_CHANGE_APPROVED=1` + reason。
