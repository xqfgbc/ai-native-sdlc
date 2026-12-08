# 阶段手册（详细）

> `AGENTS.md §4` 只保留触发/产物/门禁；详细指令与度量在这里。加载对应阶段技能后按本文执行。

## 4. 阶段手册

### 阶段 1 — Plan · 触发：想法、工单、事故

指令：把意图**只捕获一次**，用提出者自己的话，作为版本化产物。

- 加载技能：**capture-intent**。
- 产物：`intent/<YYYY-MM-DD>-<slug>/intent.md`。
- 门禁：product owner 接受（由合并记录）。被拒也保留目录，不删。
- 度量：首次对话到提交 `intent.md` 的时间。

### 阶段 2 — Design · 触发：已接受 intent

指令：需求与设计一次完成，写 spec 时就应用策略，而不是几周后在评审里发现。

- 加载技能：**requirements-and-design**。
- 产物：`spec.md` 与 intent 一起提交。
- 门禁：product owner 签 spec；每个 flagged concern 由具名 policy owner 解决后才给工程看。
- 度量：intent→spec 耗时；build 开始后的 spec 返工。

### 阶段 3 — Build · 触发：已接受 spec

指令：没有接受的 plan 不实现；组织知识放在 agent 会读的文件里；护栏以代码运行。

1. **3a — Plan。** 加载技能：**implementation-plan**（plan 模式）。产物：`plan.md`。门禁：engineer 接受。
2. **3b — Implement。** 加载技能：**implement-change**。按顺序执行工作项；现实偏离 plan 时，在同一 commit 更新 `plan.md`。
3. **3c — 新服务？** 加载技能：**scaffold-microservice**（框架仓内用 `scripts/new-service-repo.sh`）。
4. **3d — Verify。** 每个工作项后加载 **verify-work**，不是最后才跑。

治理：常规变更是 engineer 批准；涉及 schema、鉴权模型、资金、跨服务契约的升级到 tech lead/architect（§7）。

### 阶段 4 — Test · 触发：持续

指令：每个会话在给人看之前先检查自己的工作。

- **verify-work** 反馈循环强制，每个工作项后跑：build、test、lint、itest，并粘贴输出。
- bug 修复：先写失败测试并提交，再让它通过且不改测试（fix 任务期间 hook 强制）。
- 改 `AGENTS.md`、`CLAUDE.md`、`CODEBUDDY.md`、`.claude/**`、`.codex/**`、`.opencode/**`、`.codebuddy/**`、`.agents/**`、`evals/**` 必须保持 eval 套件绿
  （预算允许时 `python3 evals/run.py`；CI 在这些路径的 PR 上跑）。
- 度量：agent 变更的首次 CI 通过率。

### 阶段 5 — Deploy · 触发：绿色流水线

指令：评审双向进行，治理边做边执行——你做到生产门之前，绝不越过。

- 加载技能：**pr-review**。在请求评审前先对自己的 PR 跑 `REVIEW.md` 三遍；先处理发现再让人读 diff。
- 独立 reviewer agent 对传入 PR 跑 **pr-review**。发现项不批准也不阻塞 PR；要求 code owner 批准的分支保护才是门禁。
- 部署是 **GitOps**（加载 **gitops-deploy**）：infra 仓是真相源，Flux CD reconcile 到 EKS。CI 只构建/推镜像，绝不 `kubectl apply`。
  生产部署需要发布经理的 `RELEASE_APPROVAL`（`production-gate` hook 强制）。你准备发布，不授权发布。
- 度量：首次评审耗时；无需人碰分支就解决的发现占比。

### 阶段 6 — Maintain · 触发：控制带越界、事故、渠道请求

指令：循环闭合。agent 找到的东西作为新 intent 重新进入流水线。

- 加载技能：**incident-to-intent**。
- 读 `config/bands.yaml` 的指标层级：1σ 只记录；2σ 只读诊断；3σ 提议——开 PR 进评审门，或触发预批准 runbook
  `docs/runbook-rollback-deploy.md`。绝不在评审门外应用生产修复。
- 注意：`config/bands.yaml` 目前只是阈值配置，**没有内置检测器**；外部监控/CI 未接入前，不得声称控制带门禁已生效。
- 产物：诊断写成新 `intent/<date>-<slug>/intent.md`，像其他变更一样走阶段 1。
- 度量：breach 到 intent 的时间；同类重复事故（每次修复加一条 eval）。

---

