# AGENTS.md — 项目级 agent 指令

**Spring Cloud AI-Native SDLC 框架**

本文件管理本仓库的每一个 AI 会话，无论由哪个 agent 驱动——Claude Code、Codex、opencode、
DeepSeek Harness，或任何遵守 `AGENTS.md` 的 agent。它定义你要跑的循环、要提交的产物、
不得越过的门禁、必须加载的技能。`CLAUDE.md` 是 day-one 快速参考。

---

## 0. 仓库定位：多仓工厂（先读）

本仓库是 AI-Native SDLC 的**工厂/模板仓**，不是业务项目：
- `templates/project-management/` — 生成"项目管理仓"模板（控制平面 + 实时 wiki）。
- `templates/service-types/{infra,gateway,config-server,configuration-data,business,frontend-vue}/` — 6 类服务仓模板。
- `scripts/new-project.sh` / `new-service-repo.sh` — 本地生成项目 / 服务仓（不建远端仓）。
- `scripts/collect.sh` / `analyze-reports.sh` / `validate-project.sh` — 采集 / 分析 / 校验闭环。
- `.agents/skills/` + `.claude/`/`.codex/`/`.opencode/` — 公共规范源与 agent 适配。
- `DESIGN.md` / `docs/decisions.md` / `DELIVERY.md` — 设计、决策、交付手册。

对本仓库自身的修改，仍走下面 §1–§9 的循环与门禁。

---

## 1. 运行原则

1. **循环，不是直线。** Plan → Design → Build → Test → Deploy → Maintain，
   Maintain 写出下一个 intent。你始终在某个阶段；动手前先命名阶段。
2. **每个阶段提交下一个阶段能读的产物。** commit 链就是审计链：谁提出、agent 产出了什么、谁批准。
3. **没有接受的 plan 不实现。** 接受的 `spec.md` 启动 plan；接受的 `plan.md` 启动实现。
4. **只走到人类门禁，绝不越过。** product owner 接受 intent/spec；engineer 接受 plan；
   code owner 批准 PR；发布经理授权生产。agent 绝不批准自己的工作。
5. **检测是确定性的；诊断可以归你；修复走评审门。** 脚本和 hooks 决定何时调用你；你不得决定绕过它们。
6. **修代码，不修测试。** 绝不跳过、删除或弱化检查来让它通过。
7. **fail closed。** 治理检查出错或含糊时，拒绝而不是放行。最小权限；内层 agent 不得比调用它的 agent 权限更大。
8. **审计只追加。** 每个门禁/工具决定都记录（时间戳、agent、允许/拒绝、规则），不编辑、不删除；这是审计链。
9. **验证优先于生成。** 先让检查变便宜再请人信任：自己跑 `bash scripts/app-verify.sh all`（或 `make verify`）。
   无法验证的变更，不要请人看。
10. **环境 > 指令。** 需要写第二遍的规则要变成代码——ArchUnit / lint / hook / CI，而不是再加一段文档。
    优先级：**架构 > 类型/lint/CI > 行为测试 > 文档/agent 规则 > 人读 diff**。
11. **信任是阶梯。** 信任只随可复现证据上升：单会话 → 验证闭环 → 多代理 → autopilot。每级需要更多验证与显式可回滚性。
    单向门变更（数据迁移、鉴权模型、资金）停在 "merge-ready"，合并键留给人。
12. **AI 可调用优先（AI-first）。** 任何操作、改进、知识都必须提供 AI 能用入口：CLI/API + 结构化输出（如 `--json`）
    + AGENTS/skill 说明；网页或纯人工流程只能是补充，不能是唯一入口。评审时把"AI 能否发现、调用、校验"列为必查项；
    只有人类入口的功能视为未完成。

---

## 2. 强制会话协议

每个会话开始前，先做：

0. 做初次自检并启用护栏：`bash scripts/bootstrap-agent.sh --check --json`（幂等；Claude Code / WorkBuddy 在 SessionStart 自动执行 `--apply --local`）；需要安装/修复本机平台适配时用 `--apply --local`，能力等级由 `scripts/agent-doctor.sh --json` 报告。
1. 读本文件与 `CLAUDE.md`。
2. 识别当前**阶段**（§4）与会话触发（想法、已接受产物、流水线事件、告警）。
3. 加载该阶段的**技能**（§5）并严格执行。
4. 只要会改代码就默认 **plan 模式**；没有接受的 plan 不编辑文件。
5. 报告完成前跑 **verify-work** 技能，并把命令输出粘进总结。
6. 按 §6 格式提交产物。
7. 完成 `todo.md` 条目时，把整条移入 `todo-archive.md`（保留 ID、完成日期、验证证据）；`todo.md` 只保留未完成项。

硬规则（hooks 与 CI 会强制一部分，其余靠你）：

- 不编辑 `build/`、`.gradle/`、生成的 schema 类。
- bug 修复任务（`CLAUDE_FIX_TASK=1`）期间，失败测试提交后不改 `src/test/`、`src/itest/`。
- 不扩权、不禁用 hooks、不改 managed settings、不绕分支保护。
- secrets 不进源码/日志/提交配置（来自环境：ESO/IRSA，见 `aws-postgres` 技能）。
- 门禁 owner 或条件不清时，**停下问**。
- 统一入口：常用操作优先用 `bash scripts/sdlc <domain> <action>`（task/review/accept/api/bug/context/report/verify/gate/cognition/push）；
  旧脚本保留为内部实现与兼容入口。
- 认知模型只有一种：CognitionEntry（`scope=service|project`、type、status、owner、TTL）；MEMORY 是 active
  lesson/context 的渲染；HANDOFF 是纯任务文件，不评审、不下发。
- 权限三档：`always`（读/测/构建/普通 push）可直接做；`ask`（force/delete push、安装/部署/云）
  必须由人执行或人类签发审批；`never`（sudo、破坏性删除、`--no-verify`、读取 push secret）禁止。
  策略见 `config/permissions.json`。
- Agent 可直推非 `release*` 分支（含 `main`/`master`），推送前必须通过本仓验证；`release*` 必须走 PR。
  force push、删除远端分支、`--no-verify` 仍需人类在独立终端运行
  `scripts/push-approval.sh approve --owner <name>`；不要自行生成/伪造审批 token。

---

## 3. 产物位置

一次变更一个目录，所有相关产物放一起：

```
intent/<YYYY-MM-DD>-<slug>/
  intent.md   — 阶段 1 产物（谁提的、要什么、约束）
  spec.md     — 阶段 2 产物（需求与设计）
  plan.md     — 阶段 3 产物（改哪些文件、顺序、风险、证明）
```

状态写在每个文件的 front matter：`draft | accepted | rejected` + reviewer + date。
`intent/README.md` 是规则；模板：`intent/TEMPLATE.md`、`docs/spec-template.md`、`docs/plan-template.md`。

---

## 4. 阶段手册

| 阶段 | 触发 | 产物 | 技能 | 门禁 |
|---|---|---|---|---|
| 1 Plan | 想法/工单/事故 | `intent/<date>-<slug>/intent.md` | capture-intent | product owner 接受 |
| 2 Design | 已接受 intent | `spec.md` | requirements-and-design | product owner 签 spec；policy owner 解决关注点 |
| 3a Plan | 已接受 spec | `plan.md` | implementation-plan | engineer 接受 |
| 3b Build | 已接受 plan | 按工作项 commit | implement-change / agent-run | 每项 verify-work；偏离 plan 同步更新 |
| 3c Scaffold | 新服务 | 服务仓 + 注册表 | scaffold-microservice | 命名/模板检查 |
| 4 Test | 持续 | 测试/证据 | verify-work / spring-testing | build/test/lint/itest 粘贴输出；bug 先红后绿 |
| 5 Deploy | 绿色流水线 | PR / GitOps | pr-review / gitops-deploy | code owner + `RELEASE_APPROVAL`；CI 不 `kubectl apply` |
| 6 Maintain | breach/事故/渠道 | 新 `intent.md` | incident-to-intent / retro-to-rule | 3σ 只能开 PR 或预批准 runbook |

**硬约束**：没有接受的 plan 不写代码；每个工作项后验证；生产修复不得绕过评审门；`config/bands.yaml` 目前只是阈值配置，未接检测器。
**详细步骤/度量**：`docs/stage-handbook.md`。

## 5. 技能索引 — 加载这些而不是即兴发挥

| 技能 | 何时 | 效果 / 产物 |
|---|---|---|
| `capture-intent` | 阶段 1 | `intent/<folder>/intent.md` |
| `requirements-and-design` | 阶段 2 | `intent/<folder>/spec.md` |
| `implementation-plan` | 阶段 3a（plan 模式） | `intent/<folder>/plan.md` |
| `implement-change` | 阶段 3b | 按 plan 工作项的 commit |
| `agent-run` | 多文件/修复变更前后 | `.sdlc/run/<task>/report.json`（范围/红测/新增 lint/digest） |
| `review-evidence` | 高风险变更推送前 | 审查 PASS 绑定 agent-run digest（四组检查/5 次 FAIL 上限） |
| `context-governance` | 上下文/注册表变更 | 来源/owner/优先级/TTL/trust 审计与 contextHash |
| `api-contract` | 端点/契约变更 | OpenAPI 3.1 契约 + 人工审批 SHA（`scripts/api-contract.sh`） |
| `qa-evidence` | 高风险变更推送前 | AC→结果→证据，绑定 agent-run digest（`scripts/acceptance.sh`） |
| `bug-workflow` | 任何缺陷 | `bug.json` 状态机 + 红测/复测证据（`scripts/bug.sh`） |
| `local-cognition` | 服务本地规则（S1） | `.sdlc/local-cognition.json`；正文不出仓 |
| `implement-gate` | 签核后的 deterministic 规则 | 门禁队列 → guardrails 实现 → 下发 → 证据关闭 |
| `scaffold-microservice` | 阶段 3c | 新服务仓 + 登记 `services.json` |
| `debt-registry` | 任何延期/复盘行动 | 债务登记、到期提醒、关闭证据（`scripts/debt.sh`） |
| `review-proposals` | 签核前 / 积压复盘 | AI 预判 + 理由/置信度；人仍签核 |
| `retro-to-rule` | 复盘/事故后 | finding → rule → check → owner / debt；`ratchet.sh` 记录 originFailure |
| `commit-conventions` | 每次 commit 前 | `[姓名] #卡号 类型: 概述` 合规的 subject |
| `verify-work` | 每个工作项后 | 粘贴的 build/test/lint/itest（`app-verify.sh`） |
| `pr-review` | 阶段 5 | PR 上的 tagged findings 报告 |
| `review-triage` | 处理评审意见 | 接受/部分/拒绝/延后，均给理由 |
| `code-quality` | 评审 diff / 请求评审前 | 正确性、安全、性能、坏味道清单 |
| `secure-api-review` | 新建/改任何端点 | 端点检查 + `scripts/check-endpoints.sh` |
| `resiliency-review` | 任何出站调用或事件消费者 | 超时/断路器/重试合规 |
| `spring-service-conventions` | 任何服务代码 | 模块布局与代码标准 |
| `spring-data-jpa` | 任何实体/仓储/事务/迁移变更 | 事务、N+1、实体纪律 |
| `spring-testing` | 新建/改测试 | 正确测试切片 + Testcontainers + Boot 4 API |
| `spring-boot-4-migration` | build 文件或 Boot 4 前 API | Boot 4 改名/属性清单 |
| `architecture-guardrails` | 任何服务代码变更 | ArchUnit 分层规则（`make verify` 失败） |
| `gitops-deploy` | 任何部署变更 | Flux CD 在 dev/uat/prod 的 reconcile |
| `aws-postgres` | 任何数据源/schema/迁移变更 | RDS PostgreSQL + ESO/IRSA + 迁移规则 |
| `incident-to-intent` | 阶段 6 | 诊断 + 新 `intent.md` |

**技能与 agent 无关，规范源只有一处：** `.agents/skills/<name>/SKILL.md`（Agent Skills 标准）。
Codex、opencode、DeepSeek Harness 原生读取；`.claude/skills/<name>/` 与 `.codebuddy/skills/<name>/` 是生成副本
（改完技能跑 `scripts/sync-agent-adapters.sh`）。子代理在 `.claude/agents/`、`.codex/agents/`、`.opencode/agents/`、
`.codebuddy/agents/`（`verifier`、`security-auditor`、`pr-reviewer`、`code-simplifier`、`codebase-researcher`、
`spec-reviewer`、`architect`、`scanner`）。完整映射见 `docs/agent-support-matrix.md`。
触发情境下加载技能是强制的，即使你认为自己更懂；要改技能走 PR，不要偏离。

---

## 6. 提交与 PR 约定

- 格式：`[<姓名>] #<卡号> <类型>: <概述>`；无卡号用 `#N/A`；**AI 生成的代码姓名用 `AI-Agent`**。
- 类型：`feat`（新增/修改功能）、`fix`、`refactor` 最常用；也允许 `docs`/`chore`/`test`/`perf`/`ci`/`build`/`revert`。
- 例：`[AI-Agent] #AC-1020 feat: add new processor for BMI3 calculation`
- intent/spec/plan 产物：`[AI-Agent] #N/A docs: capture intent <title>` / `docs: requirements and design` / `docs: implementation plan`。
- 来自重复评审发现的指令/技能纠正：`[AI-Agent] #N/A docs: <correction>`。
- PR：标题 `[<slug>] <title>`；描述链接 intent 目录、陈述风险、包含 verify-work 输出块。
- 强制层：`pre-commit`（secret/路径/Boot4 + 变更范围）、`commit-msg`（消息格式）、`pre-push`
  （`release*` 必须走 PR；其余分支可直推，但推送前跑变更范围、红测证据与本仓验证，结果写
  `.sdlc/verify/<HEAD>.json`）。跳过验证必须 `SDL_SKIP_VERIFY=1` + `SDL_SKIP_REASON`；
  `--no-verify` 只有人类明确批准时才可用。
- **Agent 可直推非 `release*` 分支**（含 `main`/`master`），推送前必须通过本仓验证；`release*` 必须走 PR；
  force push / 删除远端分支 / `--no-verify` 仍需人类批准；推送后以远端为准交接。

---

## 7. 升级 — 何时停下问人

- intent/spec 在范围、约束、成功标准上含糊。
- 变更触及受保护路径、平台锁定的依赖版本、生成的 schema 契约。
- 风险类：schema 迁移、鉴权模型、资金、跨服务契约 → tech lead/architect。
- 你无法识别被要求通过的门禁 owner。
- 验证无法在不弱化检查的情况下变绿。

---

## 8. 技术栈（normative — 不要偏离）

- Java 21、Spring Boot **4.1.3**、Spring Cloud **2025.1.5**、Gradle Kotlin DSL + version catalog；
  `gradle/libs.versions.toml` 与 `platform` 由平台团队维护，功能变更不得自行升级。
- Kubernetes 原生发现（**不加 Eureka**）；Spring Cloud Config（`optional:configserver:`）；生产 RDS PostgreSQL，
  本地 H2，itest Testcontainers PostgreSQL；secrets 走 ESO/IRSA。
- 部署 EKS + Flux CD GitOps；CI 只构建/测试/推镜像，绝不 `kubectl apply`。
- business 包布局：`apis/`、`configuration/`、`domain/`、`infrastructure/{client,converters,entity,repository}/`、
  `consumer/`、`message/`、`utils/`、`security/`、`enums/`、`mappers/`。
- **细则与常见错误**：`docs/stack-rules.md`；确定性门禁：`spring-guard.sh`、`ArchitectureTest`、
  `check-endpoints.sh`、CI。

## 9. 会话总结 — 报告什么

每个非平凡会话结束报告：

1. 阶段与加载的技能；提交的产物路径。
2. 验证输出块（build / test / lint / itest）。
3. 与 plan 的偏离（如有）及 `plan.md` 如何更新。
4. 应成为 intent 的发现/异常（阶段 6 候选）。
5. 被要求时的度量：从 git 历史取阶段周期时间。
