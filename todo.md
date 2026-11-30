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
| 会话结束 | Stop | `hooks/session-log-guard.sh` | 有实质提交但未写 `sdlc/session-log/` | 显式写日志后放行 |
| CI | `framework-selftest.yml` / `agent-evals.yml` | GitHub Actions | 框架自测（156 项）、技能/agent 配置评测 | 无（远端权威） |

`pre-push` 的"本仓验证"按仓类型分派：

- 服务仓：`scripts/app-verify.sh build` + `test` + `lint`（不含需要 Docker 的 itest）
- 控制平面仓：`scripts/validate-project.sh .`（创建 `loop/04-build/gates/strict` 后使用 `--strict`）
- 框架仓：`scripts/selftest.sh`（156 项）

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
| 测试先行（red） | 每工作项 `--red` | ⚠️ 仅 fix task 的 `red-check`，且 `check` 未绑定 HEAD | 粒度/时效不足 |
| 改动范围白名单 | 按工作项改动清单 | ⚠️ `change.sh` manifest（opt-in） | 未按工作项 |
| 新增 lint 才算失败 | 有基线 diff | ❌ 整仓“现在是否绿” | TODO-04 |
| final 报告与 digest | `report.json` + digest | ⚠️ verify 记录输出 SHA，无 changed digest | TODO-04 |
| 审查 PASS 绑定结果 | 绑定最新结果 SHA | ⚠️ 有审查 agent，无 PASS 绑定 | TODO-05 |
| 提交范围限制 | `bug-commit` | ❌ | TODO-06 |
| agent 不 push | 流程强制 + 询问人类 | ⚠️ 仅 `AGENTS.md` 文字约定 | TODO-08 |
| CI 权威镜像 | 仓内无 CI（靠本地协议） | ✅ 框架仓；⚠️ 生成的服务/控制平面仓无 | TODO-09 |
| 任务执行协议 | start/item/final + report | ❌ 只有片段 | TODO-04 |
| QA 验收证据 | 四阶段 + 断言证据 | ❌ 只有单测/itest | TODO-26 |
| API 契约 | OpenAPI + SHA 审批 | ❌ spec 里一节 | TODO-25 |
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
| 04 任务执行协议 v1 | ✅ 可实施（P0） | 协议已在 §4.2 定义；复用 change/red-check/app-verify | 先 shadow，再高风险路径阻断 |
| 05 审查 PASS 绑定 | ✅ 可实施（P0） | 依赖 04 的 changed digest；高风险路径清单 | 作者不得自审；5 次 FAIL 上限 |
| 06 bug-commit 范围 | ⚠️ 有条件（P3） | 与 01 的清单机制保持一致 | 实现本身简单 |
| 08 push 审批技术化 | ⛔ 暂不具备（P3） | 需先调研各 agent 运行时的可识别信号；禁止启发式 | 调研完成前保持文档约定 |
| 09 CI 权威门禁 | ⚠️ 有条件（P0） | 外部：Actions secrets、分支保护、Testcontainers 运行环境 | 扩为 strict/链校验/agent-run verify |
| 24 修复失效门禁 | ✅ 可实施（P0） | 无；逐项修复并补负例 | 先修 truth，再谈新协议 |
| 25 API 契约与审批 | ⚠️ 有条件（P1） | 需定 OpenAPI 产物位置与审批人 | 与 spec 阶段衔接 |
| 26 QA-lite 验收证据 | ⚠️ 有条件（P1） | 需定 AC→证据的最小格式 | 不搬 sun-life 四阶段全套 |
| 27 Bug 生命周期 | ⚠️ 有条件（P1） | 依赖 04 的红测证据 | 与 06 合并考虑 |
| 20 S1→S2 提升脚手架 | ⚠️ 有条件（P2） | 需定草稿文本策略（正文仍人写） | 不自动签核 |
| 21 skill/lesson/context 物化 | ⚠️ 有条件（P2） | 需定物化格式与下发位置 | 目前只有 constraint 可执行 |
| 22 新服务初始认知 | ✅ 可实施（P2） | 无 | 生成时 pin 当前 pack（或显式开关） |
| 23 报告冷热分层 | ✅ 可实施（P3） | 策略已定（热 30 / bundle 30 / 冷层保留 40 / 70 清理）；需 ledger + analyzer 源索引 | 优先级排在最后；报告本体可删，链账本永久保留 |

**全局前置条件**（每条都适用）：

1. 按 §4 要求先走 `loop/01-intent → 02-spec → 03-plan`，plan 写明改动文件与验证命令；
2. 新增门禁必须带 selftest 用例（当前基线 156 项，改完同步 §1 计数）；
3. 完成后按文件头的归档规则移入 `todo-archive.md`。

**建议顺序**：24 → 04 → 05 → 09 → 25 → 26 → 27 → 06 → 20 → 21 → 22 → 23；
08 等外部条件满足再启动。04/05 是"执行证据链"的关键，优先于新功能。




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

### [ ] TODO-04（P0）服务仓任务执行协议 v1（agent-run-lite）

- 现状：`change.sh` / `red-check.sh` / `pre-push` 已有片段，但只证明“仓库绿”，无法证明本次变更的范围、红测、增量 lint 和完成后未再改代码。
- 目标（sun-life 不变量，轻量落地）：
  1. `scripts/agent-run.sh start --id <task> --paths <globs> --tests <globs>`：记录 HEAD、脏文件哈希、基线 build/test/lint；`--json` 输出。
  2. `red --item N -- <cmd>`：命令必须因断言失败（复用 red-check 的编译/无测试排除）；只允许该工作项声明的测试文件变化。
  3. `item N`：跑该项测试 + 全量自检 + 越界检查 + **只对新增 lint 失败**（与 start 基线比，行号归一）。
  4. `final`：全量检查 + 全量越界 + 变更内容 digest（文件路径 + 内容 sha256），写 `.sdlc/run/<task>/report.json` 和结果草稿；之后代码再变，digest 失效。
  5. `verify`：pre-push 调用；没有当前 final 或 digest 不匹配 → 拒绝（先 shadow 警告，再阻断）。
- 实施步骤：
  1. 定 JSON 契约（taskId/workItems/baseline/checks/digest/status），写 `schemas/agent-run.schema.json` 并用 schema 校验。
  2. 实现 CLI，复用 `change.sh` / `red-check.sh` / `app-verify.sh`，不复制逻辑。
  3. 接 pre-push：环境变量 `SDL_RUN_ID` 或 `.sdlc/run/current`；高风险路径先强制，其他先 shadow。
  4. 同步 business 模板、AGENTS/CLAUDE、`agent-run` 技能；存量 speaker 用 `sync-guardrails.sh` 同步。
  5. selftest 负例：基线已有失败不算本轮、越界拦截、编译错误不算红、旧 lint 放行/新增 lint 拦截、final 后改代码 digest 失败、过期报告拒绝。
- 验收：
  ```bash
  bash scripts/agent-run.sh start --id demo --paths "src/main/**" --tests "src/test/**"
  bash scripts/agent-run.sh red --item 1 -- ./gradlew test --tests '*DemoTest'
  bash scripts/agent-run.sh item 1 && bash scripts/agent-run.sh final && bash scripts/agent-run.sh verify
  bash scripts/selftest.sh   # 新增负例全绿
  ```
- 依赖：TODO-24（先把现有名义门禁修真）；风险：协议过重 → pre-commit 不跑，重检查只在 item/final/pre-push。

### [ ] TODO-05（P0）代码审查 PASS 绑定与返工预算

- 现状：有 pr-review/verifier agents，但审查结论不绑定被审代码；改完代码旧 PASS 仍可用。
- 目标：高风险路径（鉴权、资金、schema 迁移、跨服务契约、生产配置）必须有当前有效的 PASS，且绑定 TODO-04 的 changed digest。
- 实施步骤：
  1. 定 `review.json` / `review.md`：reviewer/host/model、verdict PASS|FAIL|BLOCKED、四组检查（files-symbols / method-logic / design-requirements / refactoring）、绑定 digest、时间。
  2. `scripts/review-record.sh record|status|verify --json`；PASS 只能由独立 reviewer 记录（作者 agent 不得自审）。
  3. 同一 digest 最多 5 次 FAIL；第 6 次拒绝，交人处理；新 digest 使旧 PASS 失效。
  4. pre-push/CI 校验：高风险变更缺 PASS 或 digest 不匹配 → 失败；低风险不强制。
- 验收：缺审查失败；PASS 后改代码失败；6 次 FAIL 拒绝；低风险放行。

### [ ] TODO-06（P3）提交范围限制（bug-commit 对等物）

- 现状：一次提交可混入多个关注点。
- 建议：`scripts/bug-commit.sh <bug-dir>` 只允许提交该 bug 相关路径 + 工具重建的索引，并在提交信息里带 `#<BUG-ID>`。
- 验收：范围外文件被拒；消息格式由 `commit-msg` 校验；selftest 覆盖。


### [ ] TODO-08（P3）push 审批技术化

- 现状："agent 不得自行 push" 只有文字约定。
- 建议：研究 agent 运行时可识别的环境变量（Claude Code/Codex/opencode），在 agent 上下文中要求 `SDL_PUSH_APPROVED=1` 才放行；人类终端保持原行为。不可识别时保持文档约定，不要用不可靠的启发式。
- 验收：agent 环境无审批 → 被拦且提示"询问人类"；人类终端正常推送；两种环境的 selftest（用 env 模拟）。

### [ ] TODO-09（P0）CI 权威门禁（控制平面 + 服务）

- 现状：`ses-control-plane` / `ses-speaker-management` 已有 GitHub 私有远端，但**没有验证 CI**；
  只带了 `collect.yml`（缺 `MANAGEMENT_REPO`/`SYNC_TOKEN` 时上传 no-op），本地 hook 仍是唯一验证门禁。
- 建议：加 GitHub Actions 作为权威门禁：服务仓 `app-verify build+test+lint`（itest 视环境）+
  `validate-skills` + `agent-run verify`（高风险变更再加 review PASS 校验）；
  控制平面 `validate-project --strict` + `verify-report-chain` + `local-cognition-report`；
  本地 hook 只做快速失败；`collect.yml` 的上传步骤保持“未配置即跳过”。
- 验收：PR 上 CI 必跑且失败阻断合并（分支保护）；本地与 CI 使用同一脚本入口；strict/链校验在远端也执行。











### [ ] TODO-20（P2）S1 → S2 提升脚手架

- 现状：`local-cognition-report.sh` 能提示跨服务提升候选，但不能生成 proposal 草稿；正文仍要人写。
- 建议：新增 `promote-local-cognition.sh <candidate>`，用上报的 `problem/summary/gate` 生成
  `scope=project`、`status=proposed` 的草稿（`statement` 留空/待人工补全），附 provenance/证据；
  不自动签核。
- 验收：候选 → 草稿 proposal；人工补正文后可走现有签核；不产生 active 条目；selftest 覆盖。

### [ ] TODO-21（P2）skill/lesson/context 物化与分发

- 现状：pack 的 `skill`/`lesson`/`context` 类型只作为文本渲染进服务 block；没有像 constraint 那样
  物化成可执行/可加载资产。
- 建议：定义物化格式与下发：`skill` → 服务/控制平面的 `.agents/skills/<id>/SKILL.md`；`lesson/context`
  → `docs/` 或独立 managed block；`sync-cognition` 负责写入，退役时清理；`validate` 校验存在性。
- 验收：签核一条 skill 后下发可见并可被 agent 加载；退役后清理；selftest 覆盖。

### [ ] TODO-22（P2）新服务初始认知

- 现状：新服务从 `cognitionPack.version = 0.0.0` 开始，需要人工再点一次下发。
- 建议：`new-service-repo.sh` 在管理仓已有 pack 时，把新服务 pin 到当前版本并复制 `.sdlc/cognition-pack.json`
  （或提供 `--adopt-cognition` 显式开关，避免生成时隐式扩散）。
- 验收：新建服务直接 pin 当前版本并通过 `validate` 漂移检查；无 pack 时保持 0.0.0；selftest 覆盖。

### [ ] TODO-23（P3）报告冷热分层与归档

- 现状：没有保留策略。服务仓 `sync/reports/`（gitignored）持续增长；控制平面 `execution/` 进 git，
  按 ~4–5 KB/报告累积；session log 也全部进 git。
- 已定策略（报告）：
  - `hotDays: 30`：30 天内保留完整报告在 `execution/`（热层）；
  - `bundleAfterDays: 30`：满 30 天按月打成 `reports-YYYY-MM.jsonl.gz` + `manifest.json`（温层）；
  - `coldDays: 40`：bundle 在冷层保留 40 天；
  - 合计 `purgeAfterDays: 70`（30 热 + 40 冷）后删除 bundle 本体；
  - **链账本永久保留**：`execution/<service>/chain.jsonl` 只存 `toSha/createdAt/hash/prevHash/stage`，
    报告本体删除后仍可验证链完整性。
- 配置：`loop/04-build/retention.json`
  ```json
  {"reports":{"hotDays":30,"bundleAfterDays":30,"coldDays":40,"purgeAfterDays":70,"coldStorage":"repo"}}
  ```
- 要做：
  - `scripts/archive-reports.sh <mgmt> [--write] [--json]`：dry-run 列出待归档月份；`--write` 生成
    bundle/manifest、补 ledger、删除热报告；只处理超过 `hotDays` 的报告；
  - `scripts/prune-local-reports.sh <service-repo> --keep <n>`：只删 `lastUploadedSha` 之前的本地报告；
  - `analyze-reports.sh` 先落候选/标题计数索引（`knowledge/sources/<service>.jsonl`），归档后仍能算 repeat；
  - `verify-report-chain.sh --include-archive`：bundle 存在时解包校验；bundle 已 purge 时用 ledger 校验；
  - `validate-project.sh`：ledger 必须覆盖所有已归档报告；禁止删除未归档/未上传报告。
- 验收：
  - 29/30/31 天边界行为正确（30 天内不动，31 天进入 bundle）；
  - bundle 哈希、manifest 条数、ledger 首尾与热报告衔接一致；
  - 超过 70 天后 bundle 被清理，但 `verify-report-chain` 仍通过（ledger）；
  - 归档后 analyzer 的 repeatCount 与归档前一致；
  - 本地 prune 不会删除 `lastUploadedSha` 之后的报告；
  - selftest 覆盖以上用例。
- 备注：session log 不在本条范围（文本小、且是知识证据），另行决定是否按年打包。


### [ ] TODO-24（P0）修复失效的确定性门禁（gate truth audit）

- 现状（已核实）：
  - `scripts/check-endpoints.sh` 扫 `services/`，服务仓代码在 `src/main/java` → 永远输出 no findings。
  - `scripts/red-check.sh check` 只看证据文件存在，不比对当前 HEAD/digest → 旧红测证据可复用。
  - `scripts/collect.sh` 的层识别只匹配 `api|core|adapters`，与 `apis/domain/infrastructure` 不符。
  - `evals/tasks/feedback-loop-green.md` 期望 `BUILD SUCCESSFUL`，实际输出 `validate-skills: OK`。
  - 技能里的 `intent(...)` / `spec(...)` / `plan(...)` 提交示例与 `commit-msg` 冲突。
  - `schemas/` 没有 schema 引擎消费；`config/bands.yaml` 没有检测器；`production-gate.sh` 是字符串启发式。
- 目标：每个“确定性门禁”要么真的能拦，要么降级为文档并删掉承诺。
- 步骤：
  1. 修 `check-endpoints.sh` 路径（`src/main/java` 或显式目录参数），补正/负例。
  2. `red-check.sh check` 比对 `head` 与当前 HEAD（必要时加测试文件 digest），过期证据拒绝。
  3. `collect.sh` 层识别改为 `apis|domain|infrastructure|configuration`，补回归用例。
  4. 修 eval 期望为 `validate-skills: OK`，并让 `evals/run.py` 可本地跑通。
  5. 统一技能/模板的提交示例为 `[AI-Agent] #N/A <type>: ...`（或明确控制平面同一格式）。
  6. schema：用 `ajv`/`check-jsonschema` 真正校验，或删除“已 schema 校验”的表述；bands 补 detector 或标注“仅配置”；production-gate 扩到 kubectl/helm/flux 或移到 CI/GitOps。
- 验收：上述每项都有“应拦截而拦截、应放行而放行”的 selftest；`selftest.sh` 计数同步；文档不再宣称未实现的能力。

### [ ] TODO-25（P1）API 契约产物与 SHA 审批

- 现状：API 契约只是 `spec.md` 的一节，没有 OpenAPI 产物、没有校验、没有审批绑定。
- 目标：服务变更涉及 API 时，产出 OpenAPI 3.1 契约；格式校验通过 + 人工审批绑定契约 SHA，才允许实现/合并。
- 步骤：
  1. 定位置（服务仓 `docs/api/openapi.yaml` 或控制平面 `loop/03-plan/`），从 spec 生成或手写。
  2. `scripts/api-contract.sh validate|approve|verify --json`；`validate` 用 Swagger Parser/Ajv 或 `npx @redocly/cli lint`。
  3. 审批记录绑定契约文件 SHA；契约变更使旧审批失效；pre-push/CI 校验“有契约、可解析、审批当前”。
  4. selftest：非法 OpenAPI 拦截、未审批拦截、审批后改契约拦截、无 API 变更放行。
- 验收：上述用例全绿；spec 阶段技能写明“先契约后实现”。

### [ ] TODO-26（P1）QA-lite 验收证据合同

- 现状：有单测/切片/itest，但没有“AC → 验收证据”的产物；高风险变更的“测过了”仍靠汇报。
- 目标：不搬 sun-life 四阶段 QA，先做最小合同：高风险变更必须有 AC 列表 + 用例 + 实际结果 + 证据（命令输出/截图），并绑定 TODO-04 的 digest。
- 步骤：
  1. 定 `.sdlc/acceptance/<task>.json`：AC、case、expected、actual、evidence、status。
  2. `scripts/acceptance.sh add|check|report --json`；缺证据/证据与 digest 不匹配 → 失败。
  3. 高风险路径（鉴权、资金、schema、跨服务）强制；低风险可选。
  4. 新增 `qa-evidence` 技能；selftest 覆盖缺证据、伪造证据、过期证据。
- 验收：高风险变更无验收证据不能 push；证据可追溯到 AC；不要求全量 QA 文档。

### [ ] TODO-27（P1）Bug 生命周期与复测证据

- 现状：只有 `red-check.sh`，没有 bug 状态机、复现/复测证据、后续 bug。
- 目标：`sdlc/bugs/<BUG-ID>/bug.json` 状态机 `backlog → in_progress → ready_for_test → fixed/closed`；修复必须有红测，关闭必须有复测证据。
- 步骤：
  1. `scripts/bug.sh create|start|red|fix|retest|close|list --json`；复用 red-check 与 agent-run。
  2. 提交信息带 `#<BUG-ID>`；`bug-commit` 只允许该 bug 路径（可与 TODO-06 合并）。
  3. 复测失败自动建后续 bug，原 bug 关闭并记录原因；不得删除历史证据。
  4. selftest：无红测不能 ready、无复测不能 close、失败复测生成后续 bug。
- 验收：上述用例全绿；bug 状态可从 JSON 重建。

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
