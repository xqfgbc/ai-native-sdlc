# todo.md — 门禁（确定性护栏）现状与改进方向

> 读者：在本框架仓工作的 AI agent 与人类。
> 目标：把"验证优先、环境 > 指令"落成可执行门禁，并记录从 sun-life 项目借鉴到的做法与剩余差距。
> 规则：每条 TODO 有 ID、优先级、现状、要做什么、验收命令。
> **归档**：做完的条目**移出本文件**，整条写入 `todo-archive.md`（保留 ID、完成日期、验证证据）。
> 本文件只保留未完成项，不要用 `[x]` 留在原地。
> 不要用"再加一段 prompt"解决重复问题：同一规则重复两次 → 落成 hook / lint / ArchUnit / CI。

---

## 1. 现在已生效的门禁（事实清单）

| 触发时机 | 门禁 | 实现 | 拦住什么 | 绕过方式 |
|---|---|---|---|---|
| Claude Code 会话开始 | SessionStart | `.claude/settings.json` → `scripts/install-hooks.sh` | 未启用 `core.hooksPath` 的 clone | 接受 workspace trust 后自动执行 |
| agent 编辑文件前 | PreToolUse | `hooks/{no-secrets,protect-paths,spring-guard,test-freeze,production-gate}.sh` | 写入 secret、受保护路径、Boot4/JPA 违规、测试冻结期改测试、无授权部署 | 不能绕过（agent 侧） |
| git commit | `pre-commit` | `.githooks/pre-commit` → `hooks/` 三个脚本 + `change.sh --staged` | staged 文件里的 secret / 生成物 / Boot4 违规 / 越界路径 | `--no-verify`（需人类明确批准） |
| git commit | `commit-msg` | `.githooks/commit-msg` | 不符合 `AGENTS.md §6` 的提交信息 | 同上 |
| git push | `pre-push` | `.githooks/pre-push` | `release*` 直推需走 PR；其余分支（含 main/master）可直推，但必须先通过变更范围、红测证据与本仓验证，并写 `.sdlc/verify/<sha>.json` | `SDL_SKIP_VERIFY=1` + `SDL_SKIP_REASON`（分支规则不可跳过） |
| git push | `agent-run verify` | `.githooks/pre-push` | 任务级范围/红测/新增 lint/changed digest；报告过期即失败 | 默认 `SDL_AGENT_RUN_MODE=shadow`；`block` 才阻断 |
| git push | `review-record verify` | `.githooks/pre-push` | 高风险路径缺当前 review PASS 即阻断；PASS 绑定同一 digest | `SDL_REVIEW_MODE=shadow`（仅试运行） |
| PR/push | GitHub Actions | 服务 `verify.yml` / 控制平面 `validate.yml` | `ci-verify.sh`（build/test/lint + 证据 + 高风险审查）/ `validate --strict` + 链校验 | 需在 GitHub 开启 required checks |
| git push | `api-contract verify` | `.githooks/pre-push` | API 变更缺有效 OpenAPI 3.1 契约/当前审批即阻断 | `SDL_API_CONTRACT_MODE=shadow`（仅试运行） |
| git push | `acceptance check` | `.githooks/pre-push` | 高风险变更缺 AC/结果/证据即阻断 | `SDL_ACCEPTANCE_MODE=shadow`（仅试运行） |
| git push | `bug validate` | `.githooks/pre-push` | `ready_for_test` 无红测 / `closed` 无复测或后续 bug 即阻断 | 无（证据文件可审计） |
| git commit | `bug-commit` | `scripts/bug-commit.sh` | 只允许 bug 目录/索引 + 声明修复路径 | 无 |
| 定时/手动 | 报告归档 | `scripts/archive-reports.sh` / `prune-local-reports.sh` | 30 天热层→月 bundle + 源索引；ledger 永久 | 无 |
| Agent Bash / git push | `permission-gate` / `push-approval` | PreToolUse + `.githooks/pre-push` | always 放行、ask 需人、never 拦截；Agent push 需 repo/branch/HEAD 绑定短时 token | 人类终端不受影响；token 可伪造仅限同机读取 secret |
| 会话/任务开始 | 上下文快照 | SessionStart + `agent-run start` | `context-audit` 校验 registry/owner/TTL/trust/budget；写入 contextVersion/contextHash | 无 registry 时记 unknown |
| 任务/分析 | Harness 记分卡 | `agent-run report` + `collect` + `harness-score.sh` | 首次通过率/耗时/门禁失败/review/acceptance/contextVersion | token/成本缺失记 unknown |
| 失败/推送 | 棘轮 | pre-push 失败 + `ratchet.sh` | 失败→proposed 草稿；缺 originFailure/激活后复发报告 | 不自动 active |
| Agent 操作 | `sdlc <domain> <action>` | `scripts/sdlc` | 统一入口，保留 --json/--help/退出码 | 单脚本仍可兼容 |
| 会话结束 | Stop | `hooks/session-log-guard.sh` | 有实质提交但未写 `sdlc/session-log/` | 显式写日志后放行 |
| CI | `framework-selftest.yml` / `agent-evals.yml` | GitHub Actions | 框架自测（261 项）、技能/agent 配置评测 | 无（远端权威） |

`pre-push` 的"本仓验证"按仓类型分派：

- 服务仓：`scripts/app-verify.sh build` + `test` + `lint`（不含需要 Docker 的 itest）
- 控制平面仓：`scripts/validate-project.sh .`（创建 `loop/04-build/gates/strict` 后使用 `--strict`）
- 框架仓：`scripts/selftest.sh`（261 项）

安装方式：`core.hooksPath` 是**本地配置**；生成器会写入并在 bootstrap 后启用，新 clone 靠 SessionStart 或 `AGENTS.md` 第 0 步恢复。

---

## 2. sun-life 项目的门禁模型（参考实现）

参考文件（在本机 `../sun-life-vibe-coding`，只读借鉴，不要修改）：

- `tools/shared/src/delivery-agent-check.mjs`（`agent-run-check` 实现）
- `tools/shared/src/delivery-agent-run.mjs`（`report.json` 如何被回写门禁消费）
- `standards/agent-run.md`（执行与回写契约）
- `standards/bug-swat.md`（提交范围与"永不 push"规则）
- `OPERATING_GUIDE.md`（执行者视角的操作序列）

它的核心是**命令 + 产物哈希绑定**，而不是自由文本承诺：

1. 设计提示词（`*-agent-run.md`，正文 v3）按工作项声明：改动清单（文件/symbol）、测试文件 + `bash check` 命令、方法逻辑步骤。
2. `agent-run-check --start`：记录提示词 SHA-256、Git 基线、未跟踪文件哈希，并跑一遍自检 + lint 存基线（执行前就失败的不算本轮）。
3. `--red --item N`：**红测门禁**。只允许改测试文件；`bash check` 必须失败，且必须是断言失败——编译错误、找不到模块/symbol、没有测试都不算红（内置关键字识别）。
4. `--item N`：跑第 N 项测试 + 全部自检；**越界检查**（相对基线的改动必须列在第 1..N 项的改动清单里）；**新增 lint 检查**（与基线比对，行号归一后按多重集比较，只有新增算失败）；结果写 `report.json`。
5. 最终运行（不带参数）：全量工作项检查 + 越界/lint + `changedDigest`（基线以来所有变更内容的哈希），生成 `report.json` 与结果草稿。
6. 回写 `completed` 只认 `report.json`：必须是最新 final、`promptSha256` 一致、越界/lint 通过、无失败测试；final 之后代码再改（digest 变化）必须重跑。
7. 代码审查 PASS 绑定最新一轮 results 的 SHA-256；`validate` 对"completed 但没有当前 PASS"报错；同一轮结果只能有一条 PASS/FAIL，最多 5 次 FAIL。
8. 提交纪律：提交只含声明的目录（`bug-commit`），消息 `[<user>] #<BUG-ID> <动作>：<标题>`；**执行 agent 永不 push**，提交后询问人类，人类确认才推。

可直接迁移的原则：

- 门禁读**记录下来的结果**（report/hash），不重新计算、不接受口头声明。
- 校验"变了什么"（范围）与"有没有变坏"（新增 lint/失败测试），而不只是"现在绿不绿"。
- 测试先行（red → green）是确定性门禁，不是建议。
- 报告与提示词/代码版本绑定，版本漂移自动失效。

---

## 3. 差距（我们 vs sun-life）

| 能力 | sun-life | 我们（2026-11-30） | 差距 |
|---|---|---|---|
| 提交信息规范 | `[id] #BUG-ID` | ✅ `commit-msg`（`[name] #ticket type:`） | 已对齐 |
| 推送前验证 | final check + 报告 | ✅ `pre-push` + `.sdlc/verify/<sha>.json`（粗粒度） | 缺逐项/增量 |
| 测试先行（red） | 每工作项 `--red` | ⚠️ `red-check` 已绑 HEAD；`agent-run red` 可按工作项记录，但未强制 | 可选→强制见 TODO-27 |
| 改动范围白名单 | 按工作项改动清单 | ✅ `agent-run` 按工作项 `--paths` 检查；`change.sh` 仍可用 | 已对齐 |
| 新增 lint 才算失败 | 有基线 diff | ✅ `agent-run item` 只对新增 lint 失败 | 已对齐 |
| final 报告与 digest | `report.json` + digest | ✅ `.sdlc/run/<task>/report.json` + changed digest | 已对齐 |
| 审查 PASS 绑定结果 | 绑定最新结果 SHA | ✅ `review-record` 绑定 agent-run digest；四组检查/5 次 FAIL 上限 | 已对齐 |
| 提交范围限制 | `bug-commit` | ✅ `bug-commit` 只提交 bug 目录 + 声明路径 | 已对齐 |
| agent 不 push | 流程强制 + 询问人类 | ✅ `permission-gate` + 人类签名短时 token；pre-push 二次校验 | 已对齐 |
| CI 权威镜像 | 仓内无 CI（靠本地协议） | ✅ 框架仓 + 生成服务 `verify.yml` + 控制平面 `validate.yml` | 已对齐 |
| 任务执行协议 | start/item/final + report | ✅ `agent-run start/red/item/final/verify` | 已对齐 |
| QA 验收证据 | 四阶段 + 断言证据 | ✅ `acceptance` 最小合同（AC/结果/证据绑定 digest） | 已对齐最小集 |
| Bug 生命周期 | `bug.json` + 红测/复测 | ✅ `bug.sh` 状态机 + 红测/复测/后续 bug | 已对齐 |
| API 契约 | OpenAPI + SHA 审批 | ✅ `api-contract` 校验 + 人工审批 SHA；pre-push/CI 校验 | 已对齐 |
| 技术栈知识 | 正例/反例/检查清单 | ⚠️ 技能偏规则 | 后续 P2 |

> 说明：✅ = 有确定性机制；⚠️ = 有片段但不完整；❌ = 缺失。不要把 ⚠️ 当成已闭合。

---

## 4. 改进方向（按优先级；做之前先在 `loop/` 走 intent→spec→plan）

> 选型约束（所有 TODO 都必须满足）：
> - `pre-commit` 不允许依赖网络/Docker，单次耗时 < 2s；重检查放 `pre-push`。
> - 新增门禁必须有 selftest 用例（生成仓库 → 触发 → 断言拦截/放行），并同步 README/CLAUDE/DELIVERY/DESIGN/docs 的自检计数。
> - 无法确定性判断的规则不要写成门禁，写成 skill/AGENTS 指引。
> - 生成器改动必须同时更新 `templates/` 与存量仓同步方式（见 `scripts/sync-guardrails.sh`，已归档的 TODO-07）。

### 4.0 背景：只 clone 服务仓（无 control-plane）的降级行为

实测对象：`ses-speaker-management`（已推到 GitHub 私有仓），证据来自仓内脚本源码与本地运行。

| 能力 | 单仓是否可用 | 现状与证据 | 风险 |
|---|---|---|---|
| 构建/启动/测试 | ✅ | local profile + H2，不依赖 control-plane | 无 |
| pre-commit / commit-msg / pre-push | ✅ | `hooks/` + `.githooks/` 随仓复制 | 无 |
| SessionStart 自动装 hook | ✅ | `.claude/settings.json` + `scripts/install-hooks.sh` | 无 |
| 技能/子代理 | ✅ | `.agents/skills` 25 个、`.claude/agents` 8 个随仓复制 | 无 |
| `collect.sh` 本地采集 | ⚠️ 降级 | control-plane 目录不存在时走 else 分支：报告留在 `sync/reports/<sha>.json`，**仍推进 `lastCollectedSha`** | 报告滞留后再也不会被采集 |
| 上传到 control-plane | ⚠️ 静默 no-op | `upload-report.sh` 在缺 `GH_TOKEN`/`MANAGEMENT_REPO` 时打印 skipped 并 exit 0 | CI 不会红，但也没人知道闭环断了 |
| analyze / promote / sync | ❌ 缺失 | 三个脚本只在 control-plane 仓 | 知识闭环后半段无法执行 |
| 认知 pack 更新 | ❌ 不更新 | 保持锁定版本（当前 `0.0.0`） | 不影响运行，但认知不增长 |
| 项目级流程（intent/spec/plan → `loop/`） | ❌ 缺失 | control-plane 职责 | 只能做服务内开发 |

三个已知坑：

1. `lastCollectedSha` 在控制平面缺席时仍前进 → 之后的 collect 不会重采这些 commit，也没有本地补传命令。
2. `managementRepo` 在 `.sdlc/config.json` / `service.json` 里是**绝对路径**（`/Users/<user>/.../ses-control-plane`）→
   换机器/换目录即失效，即使 control-plane 存在也不会被找到。
3. `upload-report.sh` 硬编码控制平面默认分支为 `main`（`gh repo clone --branch main`、`--base main`），
   而本项目控制平面默认是 `master` → 配好 token 后远端 PR 仍会失败。

> 2026-11-27：三个坑已修复（TODO-10/11/12 已归档）——managementRepo 按 `SDL_MGMT_REPO` →
> 同级 `<project>-control-plane` → config 解析；采集位/上传位分离并新增 `replay-reports.sh`；
> upload-report 自动探测默认分支。§4.0 保留为问题背景。

### 4.0.1 门禁验证结论（2026-11-26 speaker 实验，原型 `ses-speaker-management/scripts/gate.sh`）

| sun-life 能力 | 本次验证 | 结论 |
|---|---|---|
| `--start` 基线 | `gate.sh start` 记录 HEAD/基线检查 | ✅ 可用 |
| 工作项改动清单 | `gate.sh scope`（暂存越界文件被拒） | ✅ 可用，未接 hook |
| `--red` 红测 | `gate.sh red` 接受断言失败、拒绝编译错误 | ✅ 可用 |
| final 报告 + digest | `gate.sh final` / `verify`（代码变更后 digest 失配） | ✅ 可用 |
| pre-commit 秘密拦截 | 暂存假 AKIA → 提交被拦 | ✅ 已验证 |
| commit-msg 格式 | `bad message` 被拦 | ✅ 已验证 |
| release 分支必须 PR | **发现缺陷**：只看 HEAD，推别的 release 分支可绕过 | ❌→✅ 已修：读取推送 refs，selftest 增回归用例 |
| lint 基线 diff / 报告↔collect 哈希绑定 / 审查 PASS 绑定 | 未实现 | ❌ 仍缺 |

结论：sun-life 的"基线→范围→红测→final+digest"模型可在本框架落地；缺的是与 collect/review 的绑定和
把原型接进 hook。原型状态目录 `.sdlc/gate/`（gitignored），不参与提交。

### 4.1 实施条件评估（2026-11-27）

判定口径：**可实施** = 目标/验收明确、无未决决策、无外部阻塞；
**有条件** = 需先定一个约定/格式或依赖另一条 TODO；**暂不具备** = 依赖外部条件或研究结论。

| TODO | 状态 | 前置条件 / 依赖 | 备注 |
|---|---|---|---|
| 29 默认沙箱 + 凭证/网络隔离 | ⏸ 暂缓（P3） | 2026-12-07：暂不在框架实现 | 保留为已知风险；不阻塞 08/35/28 |
| 31 统一 CognitionEntry + HANDOFF | ✅ 可实施（P1） | 依赖 35 registry；兼容现有 S1/pack | 不新增 memory 类型/存储/评审 |
| 33 上下文瘦身与目录规则 | ✅ 可实施（P1） | 依赖 35 的 registry/优先级 | 瘦身是治理后的优化 |
| 34 Eval 任务集 + 行为 harness | ⚠️ 有条件（P2） | 需收集 20–50 个真实任务 | 固定基准，防止规则堆叠 |

**全局前置条件**（每条都适用）：

1. 按 §4 要求先走 `loop/01-intent → 02-spec → 03-plan`，plan 写明改动文件与验证命令；
2. 新增门禁必须带 selftest 用例（当前基线 261 项，改完同步 §1 计数）；
3. 完成后按文件头的归档规则移入 `todo-archive.md`。

**建议顺序**：31 → 33 → 34；29 暂缓。
先控制影响半径（08/29），再治理上下文（35），然后用版本化上下文做度量（28）；没有 35，28 的指标无法归因。




### 4.2 引入 sun-life 交付执行规范（2026-11-30）

**结论：值得，但只引入“执行不变量”，不整体移植。**

理由：

- 现在的 `pre-push` 证明“仓库是绿的”，不能证明“这次变更只改了声明范围、测试先失败、没有新增 lint、完成后代码没再变”。
- sun-life 的价值不在 Epic/HTML/QA 工具链，而在四个可迁移契约：**基线、范围、红测、final report + digest**；以及**审查 PASS 绑定同一结果**。
- 我们的优势是多仓、hooks、CI、知识闭环；应复用这些，不要把 Node CLI/HTML 产物照搬进 Java 服务仓。

**只引入 4 个不变量**：

1. 执行前有基线（HEAD、脏文件哈希、lint 基线）。
2. 改动必须在工作项声明的路径内。
3. 修复类任务先红后绿，红必须是**断言失败**。
4. 完成只认 final report（含 changed digest），不认聊天汇报；审查 PASS 绑定同一 digest。

**不引入（v1 不做）**：Epic/HTML/QA 四阶段全套、Epic CLI、模型档位路由、Solution/API 完整审批链（API 审批放 P1）。
**边界**：先在 business 服务仓试点（Java），确认后再模板化；控制平面已有 gate queue，不重复造。
**推进方式**：shadow（只记录不拦）→ 高风险路径拦截 → 全量服务变更拦截；每步保留 selftest 负例。

### 4.3 Harness Engineering 对照（2026-12-07）

用 wiki-qa 检索到的资料对照当前 harness，结论：**Guides、Sensors、Hooks、知识记忆、审计已较强；差距在度量、沙箱/权限、工具收敛、长任务编排、棘轮自动化。**

依据（wiki 是组织层，事实以其引用的原文小节为准）：

- 《Harness Engineering The Complete Guide (2026)》#The 10 Components of a Harness、#The Ratchet Principle、
  #Every agent mistake becomes a permanent fix.、#Step 1–6、#10 Best Practices
- 《Harness engineering for coding agent users》#Feedforward and Feedback、#Computational vs Inferential、
  #The steering loop、#Harnessability、#Behaviour harness
- 《5 页讲清 Harness 工程》#第 2–5 页、#总评
- 《My AI Adoption Journey》#Step 5: Engineer the Harness

对照缺口与 TODO 映射：

| 缺口 | 现状 | TODO |
|---|---|---|
| 没有 harness 有效性度量 | ✅ `agent-run metrics` + `harness-score` + `wiki/harness.md`；token/成本可空 | 已对齐 v1 |
| 没有默认沙箱/凭证/网络隔离 | hooks 防误操作，但 Agent 在宿主机、能访问本机凭证 | 29（暂缓，风险接受） |
| 权限三档与 push 审批 | ✅ `permission-gate` + 人类签名 token；pre-push 校验 | 已对齐 |
| 上下文无注册/优先级/版本/新鲜度 | ✅ `context-registry` + audit + snapshot；冲突仍有文档裁定 | 已对齐 v1 |
| 工具面过宽 | ✅ `sdlc` 统一入口；单脚本保留兼容 | 已对齐 v1 |
| 跨会话记忆/交接不标准 | 有 S1/S2/session-log，无 MEMORY/HANDOFF、自动写入 | 31 |
| 棘轮链路手工 | ✅ `ratchet capture/report`；originFailure + 复发候选退役 | 已对齐 v1 |
| 上下文偏厚、无目录规则 | AGENTS 254 行、无 `.claude/rules/`、计数手改 | 33（P1） |
| 评估与行为 harness 弱 | 1 个真实 eval 任务；无覆盖率/变异/flaky | 34 |

**不要重做**：hooks/CI/报告哈希链、S1/S2 签核与退役、agent-run/review/acceptance/API 契约、多 agent 适配与 selftest。

### [ ] TODO-29（P3，暂缓）默认沙箱 + 凭证/网络隔离

- **2026-12-07 决定：暂不在框架中实现。** 保留为已知风险与后续选项，不阻塞 08/35/28。
- 现状：Agent 直接在宿主机运行；只有路径/secret/production 的 hooks；没有每任务 worktree/容器、没有出站网络 allowlist、没有任务级短期凭证。
- 目标：默认降低影响半径；敏感凭证不进 Agent 环境；高风险任务可强制在隔离环境执行。
- 步骤：
  1. 任务默认 worktree（或容器）隔离；`agent-run start` 记录执行环境，`final` 校验环境。
  2. 凭证代理：按任务签发短期 token，Agent 只拿到代理地址；长期 token 不进入环境变量/日志。
  3. 出站网络 allowlist：至少对 push/deploy/package install 类命令限制目标；提供 `SDL_NETWORK_PROFILE`。
  4. 增加 prompt injection 威胁模型与数据边界测试：外部文档/网页内容不得直接触发工具调用。
  5. 沙箱不可用时 fail closed（或显式 `SDL_SANDBOX=off` + 人类理由）。
- 验收（恢复该 TODO 时）：默认任务在 worktree/容器内；Agent 环境看不到长期 secret；未授权出站被拦；提示注入 fixture 不触发危险工具；selftest 覆盖降级与拒绝。
- 当前风险接受：框架只用 hooks/权限/审计降低风险，不宣称提供运行时隔离；涉及凭证/生产数据时由人类在隔离环境执行。

### [ ] TODO-31（P1）统一 CognitionEntry + HANDOFF 文件

- 现状：S1/S2、MEMORY、HANDOFF 是四套概念，存储/评审/下发有重复；服务仓没有标准 `MEMORY.md`/`HANDOFF.md`，
  记忆写入靠手工，stale/conflict 无检查。
- 目标（收敛，不新增体系）：
  - **一个模型**：CognitionEntry = `scope(service|project)` + `type(constraint|skill|lesson|context)` + `status(proposed|active|retired)` + `owner/source/ttlDays/enforcement`。
  - **一个纯文件**：`HANDOFF.md` 任务状态，自动写、自动覆盖，不评审、不下发、不进 pack。
  - S1 = `scope=service`；S2 = `scope=project`；MEMORY = active `lesson/context` 渲染出的 `MEMORY.md`；evidence 仍是 session-log/report。
- 步骤：
  1. 扩展 `.sdlc/local-cognition.json` / `knowledge/pack.json` entry 到统一字段；**不新增 memory 类型**，偏好/决策/事实用 `lesson/context` 表达。
  2. 新增 `sdlc cognition add|list|search|verify|retire`：
     - `scope=service`：服务 owner 本地 active，正文不出仓；
     - `scope=project`：proposal → `review-proposals` → signoff → pack；
     - 同一状态机，按 scope 决定审批人，不建第二套评审。
  3. 自动触发：Stop / `agent-run final` / pre-push failure 生成 proposed entry（project）或本地 service entry；
     只对 project scope 强制人工签核，不自动 active。
  4. `HANDOFF.md` + `sdlc handoff write|read`：Done / Next / Blocked / Commands / Evidence；SessionStart 只注入摘要。
  5. `sync-cognition.sh`：constraint → block+gate，skill → `.agents/skills`，lesson/context → `docs/cognition` +
     `MEMORY.md` managed block；退役统一清理。
  6. context registry 增加 `cognition` / `handoff` 来源；`context-audit` 检查 owner、TTL、stale、冲突（owner + `supersedes`）。
  7. selftest：scope 审批、HANDOFF 覆盖、MEMORY 渲染/退役、自动触发、无重复存储、无 secrets。
- 非目标：不新增 memory 类型/存储/评审；不自动 active project 规则；不把 session-log 全量塞进 MEMORY；不把 HANDOFF 当规范。
- 依赖：TODO-35 context registry；TODO-32 ratchet 可作为 project entry 的来源。
- 验收：S1/S2/MEMORY/HANDOFF 只走一套 store + 一条评审/下发链路；HANDOFF 不评审；MEMORY 由 active
  lesson/context 渲染；stale/conflict 可检出；退役后不再注入；selftest 覆盖。

### [ ] TODO-33（P1）上下文瘦身与目录级规则

- 现状：`AGENTS.md` 254 行、`CLAUDE.md` 106 行；没有目录级 rules；计数/版本靠手改，容易过期。
- 目标：`AGENTS.md` 是地图不是手册；细节按需加载；上下文预算明确。
- 步骤：
  1. 把 `AGENTS.md` 压到“导航 + 硬规则 + 指针”，细节移到 skills/docs。
  2. 增加 `.claude/rules/` 目录级规则（apis/domain/infrastructure/tests）。
  3. 定义上下文预算与压缩策略（何时开子 agent、何时写文件、何时压缩）。
  4. 计数/技能数/版本由脚本生成，禁止手改；增加 docs freshness 检查。
- 验收：AGENTS/CLAUDE 行数下降且信息不丢失；目录规则被加载；计数由脚本生成；selftest 覆盖。

### [ ] TODO-34（P2）Eval 任务集 + 行为 harness

- 现状：`evals/tasks` 只有 1 个真实任务；selftest 是框架单测，不是 harness 对真实任务的有效性；行为层只有 itest，没有覆盖率/变异/flaky 策略。
- 目标：有固定任务集反复测一次通过率、成本、耗时；行为 harness 能覆盖高风险用户路径；传感器不可被 Agent 绕过。
- 步骤：
  1. 收集 20–50 个真实任务（含成功/失败/边界），每个带可接受标准与 verify。
  2. 固定模型/档位跑基线，记录首次通过率、返工、耗时、成本；harness 变更前后对比。
  3. 测试/lint 配置纳入受保护路径（不只 fix task）；增加覆盖率、变异测试、flaky 检测。
  4. 高风险行为建立 approved fixtures；Agent 修改测试必须带独立证据。
- 验收：eval 任务 ≥20；有基线报告；harness 变更可对比；测试/lint 配置不可被静默放宽；flaky/覆盖率有门禁；selftest 覆盖。

---

## 5. AI 接手方式（照做即可）

1. 读本文件 + `AGENTS.md` + `CLAUDE.md`；确认要做的 TODO 未完成。
2. 按框架规则走 `loop/01-intent` → `02-spec` → `03-plan`（小改动可合并，但 plan 必须写清改动文件与验证命令）。
3. 实现时先加 selftest 用例（失败）→ 再实现 → 跑到全绿。
4. 必跑：
   ```bash
   bash scripts/selftest.sh          # 全绿，计数与文档一致
   ./scripts/validate-skills.sh      # OK
   bash -n scripts/*.sh hooks/*.sh   # 语法
   ```
5. 完成条目：把整条从本文件移入 `todo-archive.md`（保留 ID、完成日期、验证证据）；`todo.md` 只保留未完成项；
   同步所有文档里的自检计数。
6. 提交信息遵循 `AGENTS.md §6`；**不要 push**，等人类确认。

---

## 6. 验收命令（通用）

```bash
# 门禁自身
bash scripts/selftest.sh
./scripts/validate-skills.sh

# 真实 push 门禁（本地裸仓，不触网）
git init -q --bare /tmp/gate.git
git remote add gate-test /tmp/gate.git
git checkout -b test/gate && git push gate-test test/gate    # 应通过（先跑验证）
git checkout main && git push gate-test main                 # 应被拦
```

---

## 7. 变更记录

- 2026-12-07：按“一个 CognitionEntry + 纯 HANDOFF 文件”方案重写 TODO-31，避免与 S1/S2 重复存储/评审。
- 2026-12-07：完成并归档 TODO-30（`sdlc` CLI 收敛）：统一入口映射 task/review/accept/api/bug/context/
  report/verify/gate/cognition/push，保留单脚本兼容；selftest 261 项。
- 2026-12-07：完成并归档 TODO-32（棘轮自动化）：`ratchet capture/report`、pre-push 失败自动草稿、
  originFailure 入 pack、review 标黄、复发候选退役；selftest 257 项。
- 2026-12-07：完成并归档 TODO-28（Harness 记分卡）：agent-run/collect metrics、`harness-score.sh`、
  `wiki/harness.md`、每周 workflow；contextVersion 分段；selftest 253 项。
- 2026-12-07：完成并归档 TODO-35（上下文管道治理 v1）：`context-registry`、owner/优先级/TTL/trust/budget
  审计、contextVersion/contextHash 快照、SessionStart/agent-run/CI 接入；selftest 250 项。
- 2026-12-07：完成并归档 TODO-08（权限三档 + push 审批）：`permission-gate`、人类签名短时 token、
  pre-push 校验、Claude/Codex 接线、生成器/同步下发；selftest 242 项。
- 2026-12-07：沙箱暂不在框架实现——TODO-29 标为 P3/暂缓并记录风险接受；建议顺序移除 29。
- 2026-12-07：按 wiki-qa 的 harness engineering 资料做对照，新增 TODO-28（记分卡）、29（沙箱/凭证）、
  30（sdlc CLI）、31（MEMORY/HANDOFF）、32（棘轮自动化）、33（上下文瘦身）、34（eval/行为 harness）；
  TODO-08 提升为 P0（权限三档 + push 审批）。
- 2026-12-07：治理优先级调整——新增 TODO-35（上下文管道治理 v1，P0-b），28 降为 P1 并依赖
  contextVersion/contextHash；顺序改为 08 → 35 → 28 → 29 → 32 → 30 → 31 → 33 → 34。
- 2026-12-01：完成并归档 TODO-20/21/22/23：S1→S2 草稿、skill/lesson/context 物化与退役清理、
  新服务自动 pin 当前 pack、报告 30/40/70 天归档 + 源索引 + ledger 永久保留 + 本地裁剪；
  selftest 230 项。
- 2026-11-30：完成并归档 TODO-06（bug-commit 范围）：`bug-commit.sh` 只提交 bug 目录/索引 +
  声明修复路径，拒绝越界 staged 文件；selftest 217 项。
- 2026-11-30：完成并归档 TODO-27（Bug 生命周期）：`bug.sh` 状态机 + 红测/复测/后续 bug，
  `bug.json` 审计证据；pre-push/CI 校验；selftest 215 项。
- 2026-11-30：完成并归档 TODO-26（QA-lite）：`acceptance add/check` 记录 AC/用例/实际结果/证据，
  绑定 agent-run digest；pre-push/CI 阻断高风险缺证据；selftest 208 项。
- 2026-11-30：完成并归档 TODO-25（API 契约）：OpenAPI 3.1 模板 + `api-contract validate/approve/verify`，
  审批绑定文件 SHA；pre-push/CI 阻断未批准 API 变更；selftest 203 项。
- 2026-11-30：完成并归档 TODO-09（CI 权威门禁）：服务仓 `verify.yml` + `ci-verify.sh`，
  控制平面 `validate.yml`；证据发布到 `sdlc/evidence/`，agent-run digest 改为 baseline 内容哈希
  （final → commit → push/CI 稳定）；selftest 195 项。
- 2026-11-30：完成并归档 TODO-05（审查 PASS 绑定）：`review-record` 四组检查、作者不可自审、
  5 次 FAIL 上限、PASS 绑定 agent-run digest；pre-push 高风险路径默认阻断；selftest 191 项。
- 2026-11-30：完成并归档 TODO-04（agent-run-lite）：`start/red/item/final/verify`，基线/范围/红测/新增 lint/
  changed digest，pre-push shadow/block，schema + `agent-run` 技能 + 模板下发；selftest 182 项。
- 2026-11-30：完成并归档 TODO-24（修复失效门禁）：check-endpoints 扫描真实源码并下发到服务仓；
  red-check 校验证据基线是否为本分支祖先；collect 层识别适配新包结构；eval 修正期望并支持 `--verify-only`；
  提交示例与 commit-msg 对齐；新增 stdlib JSON Schema 子集校验并接入 `validate-project`；
  production-gate 覆盖 kubectl/helm/flux/terraform；bands 标注为“仅配置”；selftest 171 项。
- 2026-11-30：评估引入 sun-life 交付执行规范；新增 §4.2，TODO-04/05/09 提升为 P0，
  新增 TODO-24（失效门禁修复）、TODO-25（API 契约）、TODO-26（QA-lite）、TODO-27（Bug 生命周期）；
  selftest 基线 156 项。
- 2026-11-26：新增 `commit-msg`、`pre-push` 验证；`no-secrets` 修复（内容检测与 stdin 挂起）；业务模板 `ArchitectureTest` 修复 checkstyle；selftest 59 项。
- 2026-11-26：本文件建立，记录 sun-life 门禁模型与 9 项改进方向。
- 2026-11-26：push 规则调整——只有 `release*` 必须走 PR，其余分支（含 main/master）可直推但必须先通过本仓验证；selftest 增 2 条分支策略用例（61 项）。
- 2026-11-26：speaker 实施（JPA + Flyway + Podman PG + W3C tracing）中验证 sun-life 门禁模型：基线/范围/红测/final+digest
  可用，发现并修复 pre-push 只看 HEAD 的绕过缺陷（selftest 62 项）；结论见 §4.0.1。
- 2026-11-26：记录“只 clone 服务仓（无 control-plane）”的降级行为（§4.0），新增 TODO-10～13：
  managementRepo 解析与显式失败、采集位/上传位分离 + 本地补传、upload-report 基线分支、README 独立开发小节；
  并按现状更新 TODO-09（SES 仓已有远端、仍无验证 CI）。
- 2026-11-27：新增 §4.1 实施条件评估（可实施/有条件/暂不具备 + 建议顺序）；完成条目改为归档到
  `todo-archive.md`，本文件不再保留已完成项。
- 2026-11-27：完成并归档 TODO-07（sync-guardrails）、TODO-10（managementRepo 解析）、
  TODO-11（采集/上传分离 + replay-reports）、TODO-12（upload-report 基线分支）；selftest 95 项。
- 2026-11-27：新增驳回流程——`review-proposals.sh reject` 与 signoff 页“驳回”按钮；`status=rejected`
  墓碑不再被 analyzer 重建、promote 会拒绝；selftest 99 项。
- 2026-11-27：知识分层 Phase 1——服务本地认知（S1）`local-cognition.sh`，正文只留服务仓；
  collect 只上报 origin/problem/summary/gate 证据；proposal/pack 增加 scope 校验；selftest 108 项。
- 2026-11-27：知识分层 Phase 2——`gate-queue.sh`（deterministic 签核自动入队）、
  `sync-project-gates.sh`（control-plane/guardrails 一份实现下发）、`local-cognition-report.sh`
  （S1 覆盖率/stale/跨服务提升候选）、`validate-project.sh --strict`；会话只注入一行后台待办；selftest 132 项。
- 2026-11-27：补齐 AI 可发现性——新增 `local-cognition` / `implement-gate` 技能（25 skills），
  存量仓同步技能与 AGENTS/CLAUDE；`validate --strict` 校验项目门禁已下发，`gate-queue done` 拒绝未同步的 gate；selftest 132 项。
- 2026-11-27：回填 10 条 deterministic 的门禁证据；control-plane 创建 `loop/04-build/gates/strict`，
  pre-push 改用 `--strict`；pack 0.1.11 下发到 speaker（注册表同步到 0.1.11）；selftest 132 项。
- 2026-11-27：补齐规则退役（`retire-cognition.sh`、signoff Active 列表、guardrail/队列联动、sync 清理）
  与报告哈希链校验（`verify-report-chain.sh`，validate 断链即失败）；selftest 132 项。
- 2026-11-27：把闭环审计缺口补进 TODO-14～22（远端 adopt 回执、门禁证据存在性、队列时效、
  哈希链最新锚定、多服务 fixture、E2E 脚本、S1→S2 脚手架、知识类型物化、新服务初始认知）；
  更新 §4.1 优先级；TODO-02 标注"链已完成，剩余验证结果落盘"。
- 2026-11-30：新增 TODO-23 报告冷热分层：热 30 天、bundleAfterDays 30 天、冷层保留 40 天、
  70 天后清理 bundle；优先级排在最后。链账本永久保留，归档前落 analyzer 源索引。

- 2026-11-30：完成并归档 TODO-19/13/15/16/18/14/17/02/01/03（E2E 脚本、独立开发文档、门禁 artifact 校验、
  队列时效、多服务 fixture、远端 adopt、链账本/链尾、验证记录、变更范围、红测）；selftest 153 项。
- 2026-11-30：修复 selftest 偶发失败：`verify-report-chain`/`chain-ledger` 改为按 `fromSha` 拓扑排序
  （collect 可在同一秒产生多条报告，原 `createdAt` 排序不稳定）；新增 same-second 回归用例；selftest 155 项。
