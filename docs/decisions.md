# 设计决策与需求基线

> 原 `HANDOVER.md` 中需要长期保留的背景、需求、D1–D30 决策、风险与参考来源。
> 当前状态/路线见 `DELIVERY.md`；架构见 `DESIGN.md`。

## 1. 背景与目标

**来源**：Anthropic《The AI-Native SDLC Playbook》（Louis Claxton，54 页）。核心论点：**代码不再是瓶颈，流程才是**。回答是 AI-Native SDLC：保留控制目标、更换执行方式，把线性流水线变成以 AI 为中心的循环，人类在"环之上"判断与问责。

**用户愿景**：做一个**软件项目 SDLC 的 Framework**（不是真实项目），覆盖**需求收集 → 设计 → 开发 → 测试 → 部署上线 → 维护**全生命周期，**以 AI 为主、围绕 AI 组织**。框架要能**生成真实项目**，并**强有力地约束 AI 行为**。

---

## 2. 需求清单

### 2.1 框架定位
- 要的是 **framework**，不用真实创建项目；但必须**能生成真实项目**、**强约束 AI 行为**。
- 原型中没用的文件要删除，缺失内容按需求补齐。

### 2.2 多 AI Agent 支持
- 支持 **Codex、DeepSeek Harness、opencode、Claude Code、WorkBuddy/CodeBuddy** 等；一套规范源 + 按 agent 适配。

### 2.3 技术栈（硬性）
- Spring Cloud **2025.1.5** + Spring Boot **4.1.5**（实际不存在→4.1.3，D7）+ **JDK 21**。
- **AWS EKS**；**Flux CD + GitOps**（**双仓**）；**GitHub Actions**；**GitHub**。
- **K8s 原生发现**（不用 Eureka）；**AWS PostgreSQL**；**dev/uat/prod**；**Gradle**；**Spring Cloud Config**。

### 2.4 多仓项目工厂
- 以本框架为模板，每个新项目生成一个**项目实例**。
- 实例中管理：**客户意图、真正的需求、页面设计、功能/架构设计**。
- 通过模板分别创建微服务，**每个微服务是单独 repo**（本地生成，D2）。
- **6 类服务模板**：基础设施（Helm/Terraform/GitOps）、gateway、config server、配置数据（prod/devops 分仓）、业务服务、前端（Vue）。
- 生成服务时**登记到开发管理**；服务状态/技术决策/架构变更**自动同步回管理仓**，闭环。
- **测试管理**纳入管理仓。

### 2.5 三环模型（术语统一：外环 / 内环 / 沉淀环）
- **外环（项目级）**：完整 SDLC `intent → spec → plan → build → test → deploy → maintain`。
- **内环（服务级）**：每阶段 AI 真实执行——做了什么、和 AI 交流了什么、哪些规则 → **沉淀为约束/skills**。
- **沉淀环**：项目认知，让 AI 认知**自我迭代**。

### 2.6 采集 / 分析 / 闭环
- 客户端（服务仓）**commit 时增量采集**（上次采集 sha → HEAD）：AI 操作、人给的指令、真实实现，**分类与总结**。
- 值得作为项目层面真实行为与经验的：**形成本服务约束**并**自动传给管理仓**。
- 管理仓**定时/手动**分析上传报告 → 项目真实情况 + 知识沉淀 wiki。
- **蒸馏有歧义→人工；否则自动**（项目级 pack 例外，见 D19）。
- 管理仓 = **实时自动更新、掌握项目最新最全知识的 wiki**。

### 2.7 参考与学习
- 从 GitHub 收集开源 AI 开发用例完善 skills/agents（已完成 `research/`）。
- 指定学习：`piomin/claude-ai-spring-boot`、`github/awesome-copilot`。

### 2.8 三个子目标与结构性保险
- **目标**：AI 管 AI（治理）、AI 检查 AI（验证）、一切为了 AI 理解与实施项目。
- **结论**：三者能力上均成立；但"AI 管 AI / AI 检查 AI"**必须保留人类门禁 + 确定性校验**，不做 100% 自治闭环。
- **为什么必须有保险**：① **自评偏差**（模型评自己刚产出的动作会偏宽松）；② **共模盲区**（writer 与 reviewer 同模型族会继承同样偏见、在都错处达成一致）；③ **共识≠正确**（"AI reviewed" 会诱发人类降低审查强度，且 AI 协作 PR 缺陷密度更高）。LLM judge 自身判决不稳定（重跑/辩论会翻转且多偏离正确）。
- **结构保险（本框架已具备或补强）**：
  1. **agent 不批准自己**（CODEOWNERS 硬化）；
  2. **确定性优先**：hooks / CI / JSON Schema / ArchUnit 是最终裁决，AI reviewer 只做广度覆盖；
  3. **append-only 审计** + **hash 链**（D22）；
  4. **变更门留给人**：cognition pack / 项目级 constraint 升 `active` 必须 policy owner 人工签 PR（D19）。

---

## 3. 已确认的设计决策

| # | 决策 | 结论 |
|---|---|---|
| D1 | 服务仓认知配置 | **cognition pack**（管理仓版本化，服务仓 `service.json` 锁版本，PR 升级） |
| D2 | GitHub 自动化 | **只做本地生成** |
| D3 | 采集触发 | **commit 触发（客户端增量）** |
| D4 | 分析触发 | **管理仓定时 / 手动** |
| D5 | 蒸馏生效 | **歧义人工，否则自动**（服务内；项目级 pack 见 D19） |
| D6 | 同步方向 | **客户端 push 报告 + 管理仓下发 cognition pack** |
| D7 | 版本修正 | Spring Boot **4.1.3**、Cloud **2025.1.5**、JDK 21 |
| D8 | 多 Agent 规范源 | `.agents/skills/` 规范源；`.claude/skills/` 与 `.codebuddy/skills/` 生成副本；子代理镜像到 `.codebuddy/agents/`；`validate-skills.sh` 校验 |
| D9 | 采集分工 | **facts 100% 确定性**；`candidateKnowledge` 仅 AI 摘要且**强制 evidenceRef**；`review.status` 确定性规则判定 |
| D10 | 报告幂等 | 幂等键 = **`toSha`** |
| D11 | schemas 去留 | **保留**，升级为正式契约（`sync/schemas/`）；`validate-project` 用 stdlib 子集校验，控制平面 `validate.yml` 在 CI 执行 |
| D12 | 报告流转 | 服务仓 `sync/reports/<toSha>.json` → 管理仓 `execution/<stage>/<service>/reports/<toSha>.json`（见 `DESIGN.md` §6） |
| D13 | 模板统一要求 | 多 agent 规范源 + 版本/环境落位（见 `DESIGN.md` §9） |
| D14 | 度量 | 对齐 **DORA 四键** |
| D15 | 策略执行面 | **hooks + validate（stdlib schema 子集）+ CI（verify/validate）** |
| D16 | 门禁硬化 | 人类门禁 **CODEOWNERS** 固化 |
| D17 | Spec Kit 对齐 | `loop/00-constitution.md` + spec 阶段 **clarify** |
| D18 | 脱敏 | 采集器对 session-log / 报告强制过 **no-secrets** |
| **D19** | **认知生效边界** | **服务内约束**：明确→自动、歧义→人工；**项目级 cognition pack**：AI 只产 `proposed`，**policy owner 人工签 PR 才 `active`**，analyzer 不得自动提升 |
| **D20** | **交叉评审** | 模板允许 **writer 与 reviewer 使用不同模型族**（Codex ↔ DSH ↔ Claude）；"共模盲区"列为已知限制 |
| **D21** | **analyzer 自审** | analyzer 输出本身也进审计链，需**定期人工抽检**，防蒸馏自我循环 |
| **D22** | **防篡改** | `execution/` 报告增加 **hash 链（prevHash）** |
| **D23** | **迁移版本** | Flyway 迁移用 `Vyyyy_MM_dd_HH_mm__Description.sql`，描述风格仅作建议，开启 `out-of-order`；已应用文件不可变 |
| **D24** | **交付执行证据** | agent-run（基线/范围/红测/final digest）+ review PASS + acceptance + API 审批；final 后改代码即失效 |
| **D25** | **上下文治理** | `context-registry` 记录 owner/scope/precedence/load/TTL/trust/redaction；`contextHash` 写入 task report；冲突按阶梯 fail closed |
| **D26** | **权限与审批** | Bash 三档 always/ask/never；Agent push 默认需人类签发 repo/branch/HEAD 绑定短时 token（D32 放宽非 `release*` 分支）；不提供运行时沙箱 |
| **D27** | **Harness 度量** | agent-run/collect 产 metrics；`harness-score` 出首次通过率/耗时/门禁失败/contextVersion；unknown 不当 0 |
| **D28** | **棘轮** | 失败日志 → proposed 规则（originFailure）；缺来源标黄；激活后原失败复发 → candidate-retire |
| **D29** | **统一认知** | 只有一个 CognitionEntry：scope=service(S1)/project(S2)；MEMORY 是 active lesson/context 的渲染；HANDOFF 是纯文件，不评审/不下发 |
| **D30** | **工具收敛** | `sdlc <domain> <action>` 为统一入口；单脚本保留为内部实现/兼容入口 |
| **D31** | **Eval/行为 harness** | 固定 20–50 个真实任务 + 基线报告；flaky/覆盖率/可选变异；测试/lint 防弱化需显式批准 |
| **D32** | **推送策略** | 非 `release*` 分支允许 agent 直推（含 `main`/`master`），推送前必须通过本仓验证；`release*` 必须走 PR；force push / 删除远端分支 / `--no-verify` 仍需人类短时 token；`SDL_PUSH_REQUIRE_APPROVAL=1` 可恢复全量审批 |
| **D33** | **WorkBuddy/CodeBuddy 适配** | 项目配置 `.codebuddy/`；`CODEBUDDY.md` 指针到 `AGENTS.md`；skills/agents 镜像；hooks 在 `.codebuddy/settings.json`（事件/payload 与 Claude 兼容，`CODEBUDDY_PROJECT_DIR`）；CLI `codebuddy -p`；doctor/bootstrap/evals/CI/文档同步 |

---

## 4. 风险与待定

1. Spring Boot 4.1.5 不存在 → 4.1.3。
2. Testcontainers 2.x 命名 → 当前 `postgresql`（1.20.6，已验证）。
3. 跨仓权限（P2+）→ GitHub App / fine-grained token；本地阶段规避。
4. cognition pack 升级（P3）→ P1 预留契约，P3 落"本地 diff 模拟 PR"。
5. **共模盲区**：writer/reviewer 同模型族是已知限制（D20 参数化缓解，不能消除）。
6. Gradle 首次下载慢 → 保留 `.gradle-home` 缓存。

---

## 5. 业界对齐（参考）

- **三子目标能力/缺口**：AI 管 AI ~80%（D19 补 policy owner）、AI 检查 AI ~70%（D20 补跨模型族）、AI 理解/实施 ~95%（远端语义检索 P4+）。
- **结构保险**：自评偏差（Self-Attribution Bias）、共模盲区、共识≠正确、LLM judge 不稳定 → "AI 提速 + 确定性裁决 + 人类变更门"。
- **四支柱**：Context / Knowledge / Collaboration / Governance 均有对应实体（cognition pack+wiki+services.json / knowledge+provenance / AGENTS+skills+sessions / hooks+CI+append-only）。
- **Agent Skills 标准**、**Spec Kit**（constitution+clarify）、**Playbook 忠实度**、**DORA**、**policy as code**、**CODEOWNERS** 已纳入。
- **远期可选（P4 后）**：hash 链增强、MCP server、embedding 检索、Backstage `catalog-info.yaml` 对齐。

---

## 6. 参考文件与来源

- 原始材料：Playbook PDF、`AI-Native-SDLC-Playbook-总结.md`
- 本仓库研究：`research/`（4 份）
- 上游：`piomin/claude-ai-spring-boot`、`github/awesome-copilot`
- 契约：`schemas/*.schema.json`

---
