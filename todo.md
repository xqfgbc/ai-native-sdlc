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
| git commit | `pre-commit` | `.githooks/pre-commit` → `hooks/` 三个脚本 | staged 文件里的 secret / 生成物 / Boot4 违规 | `--no-verify`（需人类明确批准） |
| git commit | `commit-msg` | `.githooks/commit-msg` | 不符合 `AGENTS.md §6` 的提交信息 | 同上 |
| git push | `pre-push` | `.githooks/pre-push` | `release*` 直推需走 PR；其余分支（含 main/master）可直推，但必须先通过本仓验证 | `SDL_SKIP_VERIFY=1`（需在 PR 说明理由；分支规则不可跳过） |
| CI | `framework-selftest.yml` / `agent-evals.yml` | GitHub Actions | 框架自测（132 项）、技能/agent 配置评测 | 无（远端权威） |

`pre-push` 的"本仓验证"按仓类型分派：

- 服务仓：`scripts/app-verify.sh build` + `test` + `lint`（不含需要 Docker 的 itest）
- 控制平面仓：`scripts/validate-project.sh .`
- 框架仓：`scripts/selftest.sh`（132 项）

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

| 能力 | sun-life | 我们 | 影响 |
|---|---|---|---|
| 提交信息规范 | 有（`[id] #BUG-ID`） | ✅ `commit-msg`（`type(scope): subject`） | 已对齐 |
| 推送前验证 | final check + 报告 | ✅ `pre-push` 跑整仓验证（粗粒度） | 已对齐，但慢且无增量 |
| 测试先行（red） | `--red` 强制 | ❌（仅 `test-freeze` 阻止修 bug 时改测试） | 无法证明"先有失败测试" |
| 改动范围白名单 | 按工作项改动清单 | ❌ | 顺手改无关文件无法自动发现 |
| 新增 lint 才算失败 | 有基线 diff | ❌（整仓"现在是否绿"） | 历史问题会背锅，降低门禁可用性 |
| final 报告与哈希绑定 | `report.json` + digest | ❌（collect 有报告哈希链，但不在提交/推送口） | "跑过了"不可审计 |
| 审查 PASS 绑定结果 | `code-review` | ❌ | 高风险变更缺人工/强模型证据 |
| 提交范围限制 | `bug-commit` | ❌ | 一次提交可混入多个关注点 |
| agent 不 push | 流程强制 + 提问人类 | 仅 `AGENTS.md` 文字约定 | 技术上仍可自行 push |
| CI 权威镜像 | 有 | ✅（框架仓）；SES 服务仓 ❌ 无远端/CI | 本地门禁是唯一防线 |

---

## 4. 改进方向（按优先级；做之前先在 `loop/` 走 intent→spec→plan）

> 选型约束（所有 TODO 都必须满足）：
> - `pre-commit` 不允许依赖网络/Docker，单次耗时 < 2s；重检查放 `pre-push`。
> - 新增门禁必须有 selftest 用例（生成仓库 → 触发 → 断言拦截/放行），并同步 README/CLAUDE/DELIVERY/DESIGN/HANDOVER 的自检计数。
> - 无法确定性判断的规则不要写成门禁，写成 skill/AGENTS 指引。
> - 生成器改动必须同时更新 `templates/` 与存量仓同步方式（见 `scripts/sync-guardrails.sh`，已归档的 TODO-07）。

### 4.0 背景：只 clone 服务仓（无 control-plane）的降级行为

实测对象：`ses-speaker-management`（已推到 GitHub 私有仓），证据来自仓内脚本源码与本地运行。

| 能力 | 单仓是否可用 | 现状与证据 | 风险 |
|---|---|---|---|
| 构建/启动/测试 | ✅ | local profile + H2，不依赖 control-plane | 无 |
| pre-commit / commit-msg / pre-push | ✅ | `hooks/` + `.githooks/` 随仓复制 | 无 |
| SessionStart 自动装 hook | ✅ | `.claude/settings.json` + `scripts/install-hooks.sh` | 无 |
| 技能/子代理 | ✅ | `.agents/skills` 19 个、`.claude/agents` 8 个随仓复制 | 无 |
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
| 01 范围白名单 | ⚠️ 有条件 | 先定清单格式（`.sdlc/change/<id>.json` vs commit trailer）与"未声明时不拦"的兼容策略 | `gate.sh scope` 原型仅在 speaker，未进框架 |
| 02 验证报告 + 哈希 | ⚠️ 部分完成 | 报告哈希链已实现；剩余"pre-push 结果落盘 `.sdlc/verify/<sha>.json` + collect facts" | 只需补验证结果，不必再做链 |
| 03 红测门禁 | ⚠️ 有条件 | 先定与 `CLAUDE_FIX_TASK` 的开关绑定与误报处理 | 原型 `gate.sh red` 仅在 speaker |
| 04 增量验证 + lint 基线 | ⚠️ 有条件 | 需设计 Gradle 变更→测试映射、基线存储与行号归一化 | 无原型，工作量最大 |
| 05 审查 PASS 绑定 | ⚠️ 有条件 | 依赖 02 的 SHA 绑定；需 owner 先定义高风险路径与 `review.md` 格式 | |
| 06 bug-commit 范围 | ⚠️ 有条件 | 与 01 的清单机制保持一致 | 实现本身简单 |
| 08 push 审批技术化 | ⛔ 暂不具备 | 需先调研各 agent 运行时的可识别信号；禁止启发式 | 调研完成前保持文档约定 |
| 09 CI 权威门禁 | ⚠️ 有条件 | 外部：Actions secrets、分支保护、Testcontainers 运行环境 | 扩为 strict/链校验/`app-verify` |
| 13 README 独立开发小节 | ✅ 可实施 | 依赖已满足（TODO-10/11 已归档） | 用真实命令写单仓降级/补传步骤 |
| 14 远端下发回执 | ⚠️ 有条件 | 需 gh/CI 访问远端 PR 状态；先做单命令 adopt | 影响"签核后是否真的生效" |
| 15 门禁证据存在性 | ✅ 可实施 | 需定义 artifact 路径解析（服务 clone/框架仓） | 防"文件删了 strict 仍过" |
| 16 门禁队列时效 | ✅ 可实施 | 无 | due/report + 周报 |
| 17 哈希链最新锚定 | ⚠️ 有条件 | 需定锚定格式（sidecar/anchor 文件） | 保护最新报告 |
| 18 多服务下发 fixture | ✅ 可实施 | 无 | 两服务 appliesTo/退役清理 |
| 19 E2E 脚本入库 | ✅ 可实施 | 无 | 已完成临时验证，整理即可 |
| 20 S1→S2 提升脚手架 | ⚠️ 有条件 | 需定草稿文本策略（正文仍人写） | 不自动签核 |
| 21 skill/lesson/context 物化 | ⚠️ 有条件 | 需定物化格式与下发位置 | 目前只有 constraint 可执行 |
| 22 新服务初始认知 | ✅ 可实施 | 无 | 生成时 pin 当前 pack（或显式开关） |
| 23 报告冷热分层 | ✅ 可实施 | 策略已定（热 30 / bundle 30 / 冷层保留 40 / 70 清理）；需 ledger + analyzer 源索引 | 优先级排在最后；报告本体可删，链账本永久保留 |

**全局前置条件**（每条都适用）：

1. 按 §4 要求先走 `loop/01-intent → 02-spec → 03-plan`，plan 写明改动文件与验证命令；
2. 新增门禁必须带 selftest 用例（当前基线 132 项，改完同步 §1 计数）；
3. 完成后按文件头的归档规则移入 `todo-archive.md`。

**建议顺序**：19 → 13 → 15 → 16 → 18 → 14 → 17 → 02 → 01 → 03 → 06 → 20 → 21 → 22 → 05 → 04 → 23；
08/09 等外部条件满足再启动。14/17 是"闭环可信度"的关键，不要长期排在后面。

### [ ] TODO-01（P1）变更范围白名单（scope guard）

- 进展（2026-11-26）：`gate.sh scope` 原型已验证（越界文件被拒），待产品化进 `pre-commit`/`pre-push`。

- 现状：`pre-commit` 只看内容违规，不看"这次允许改哪些文件"。
- 建议最小实现：每次变更在 `.sdlc/change/<id>.json`（或 commit trailer `Scope: a,b,c`）声明允许改动的路径 + 验证命令；`pre-commit` 校验 staged 文件 ⊆（声明路径 ∪ 测试 ∪ 文档）；`pre-push` 复用同一清单。
- 验收：
  - 生成的服务仓里，声明 `src/main/java/**` 后，提交 `src/main/java/...` 通过；
  - 同一提交夹带 `docs/other.md`（未声明）→ 被拦，错误信息指出文件与清单；
  - 未提供清单时行为与现在一致（向后兼容，默认不拦）；
  - selftest 增 3 条用例；文档说明清单格式与示例。
- 风险：清单与真实意图脱节 → 清单必须由 plan 生成，或在 PR 模板里显式列出。

### [ ] TODO-02（P1）验证报告与哈希绑定（verify report）

- 进展（2026-11-26）：`gate.sh final` 已产出 `final.json`（检查结果 + 变更内容 digest），`verify` 能发现 final 后改动；
  待并进 `pre-push` 与 `collect.sh` 的 report。
- 进展（2026-11-27）：**报告哈希链已实现**（`verify-report-chain.sh`，validate 断链即失败）；
  仍未做的是"pre-push 验证结果落盘并与 collect facts 绑定"，本条只保留这部分。

- 现状：`pre-push` 跑完验证只打印结果，不落盘、不可审计。
- 建议：`pre-push` 成功后在 `.sdlc/verify/<HEAD>.json` 记录：`commitSha`、命令、退出码、耗时、环境（JDK/Gradle 版本）、输出摘要哈希；`collect.sh` 把它带进 execution report 的 facts（新增字段需同步 schema）。
- 验收：
  - 推送 feature 分支后存在报告文件，字段符合 schema；
  - 改动代码后未重跑验证，报告与 HEAD 不匹配时 `collect.sh` 标 `needs_review`；
  - `validate-project.sh` 能校验报告完整性；selftest 覆盖。
- 备注：这是 sun-life `report.json` 的最小对等物；先服务仓，再控制平面/框架。

### [ ] TODO-03（P2）测试先行门禁（red-first）

- 进展（2026-11-26）：`gate.sh red` 已验证"断言失败=红、编译错误不算红"；待接进修复流程。

- 现状：修 bug 时 `test-freeze` 只阻止改测试，不能证明测试先红。
- 建议：为服务仓提供 `scripts/red-check.sh`：指定测试类/方法，先跑必须失败（且失败原因是断言），再用 `git` 校验本轮仅改测试文件；接入 `CLAUDE_FIX_TASK=1` 流程与 skill。
- 验收：
  - 未先跑 red 就改实现 → `pre-commit` 或 `app-verify` 报错（开关：`SDL_FIX_TASK=1`）；
  - 编译失败/找不到测试不算红；
  - selftest 覆盖红/非红两类用例。

### [ ] TODO-04（P2）增量验证 + lint 基线

- 现状：`pre-push` 全仓跑 build+test+lint，慢且会把历史 lint 问题算到本次头上。
- 建议：只验证变更模块；lint 与上次成功基线比对，只对本轮新增违规失败（行号归一化，避免噪声）。
- 验收：改动 1 个类时只跑相关测试（Gradle `--tests` / 变更映射）；新增 lint 拦截、既有 lint 放行；耗时对比记录在本文件。

### [ ] TODO-05（P2）代码审查 PASS 绑定（高风险变更）

- 现状：无审查证据链。
- 建议：高风险路径（鉴权、资金、schema 迁移、跨服务契约、生产配置）要求 PR 附 `review.md`（审查者、结论、绑定 commit SHA）；CI 或 `validate-project` 校验存在且 SHA 匹配。
- 验收：高风险变更缺审查 → 合并门禁失败；审查记录 SHA 不匹配 → 失败；低风险变更不受影响。

### [ ] TODO-06（P3）提交范围限制（bug-commit 对等物）

- 现状：一次提交可混入多个关注点。
- 建议：`scripts/bug-commit.sh <bug-dir>` 只允许提交该 bug 相关路径 + 工具重建的索引，并在提交信息里带 `#<BUG-ID>`。
- 验收：范围外文件被拒；消息格式由 `commit-msg` 校验；selftest 覆盖。


### [ ] TODO-08（P3）push 审批技术化

- 现状："agent 不得自行 push" 只有文字约定。
- 建议：研究 agent 运行时可识别的环境变量（Claude Code/Codex/opencode），在 agent 上下文中要求 `SDL_PUSH_APPROVED=1` 才放行；人类终端保持原行为。不可识别时保持文档约定，不要用不可靠的启发式。
- 验收：agent 环境无审批 → 被拦且提示"询问人类"；人类终端正常推送；两种环境的 selftest（用 env 模拟）。

### [ ] TODO-09（P1）CI 权威门禁（控制平面 + 服务）

- 现状：`ses-control-plane` / `ses-speaker-management` 已有 GitHub 私有远端，但**没有验证 CI**；
  只带了 `collect.yml`（缺 `MANAGEMENT_REPO`/`SYNC_TOKEN` 时上传 no-op），本地 hook 仍是唯一验证门禁。
- 建议：加 GitHub Actions 作为权威门禁：服务仓 `app-verify build+test+lint`（itest 视环境）+
  `validate-skills`；控制平面 `validate-project --strict` + `verify-report-chain` + `local-cognition-report`；
  本地 hook 只做快速失败；`collect.yml` 的上传步骤保持"未配置即跳过"。
- 验收：PR 上 CI 必跑且失败阻断合并（分支保护）；本地与 CI 使用同一脚本入口；strict/链校验在远端也执行。




### [ ] TODO-13（P3）服务仓 README 的“独立开发（无 control-plane）”小节

- 现状：模板 README 只描述完整闭环路径，未说明单仓降级行为（见 4.0）。
- 依赖：已满足（TODO-10/11 已归档；`SDL_MGMT_REPO`、`--resolve-mgmt`、`replay-reports.sh` 可直接写进文档）。
- 内容：4.0 的降级表 + 单仓可用的验证命令 + 补传步骤 + 何时必须要有 control-plane。
- 验收：模板 README 与已生成服务仓 README 同步；命令可复制执行；不承诺尚未实现的能力。

### [ ] TODO-14（P0）远端下发回执（adopt）

- 现状：`sync-cognition-remote.sh` 只记录 `pendingVersion`/`pendingPr`；PR 合并后注册表不会自动转成 adopted，
  可能长期显示旧版本（`validate` 只校验"注册表 vs 本地 clone"的漂移，远端合并后无人回写）。
- 建议：新增 `scripts/adopt-cognition.sh <mgmt> <service>`：读取远端 `service.json` 的 pin，回写注册表并清
  `pendingVersion/pendingPr`；控制平面用 workflow 或定时任务检查 pendingPr 的合并状态；人工也能一键执行。
- 验收：PR 合并后注册表变为实际 pin；pending 字段清空；`validate` 通过；无权限/无 gh 时明确失败；
  selftest 用本地模拟或 gh stub 覆盖。

### [ ] TODO-15（P1）门禁证据存在性校验

- 现状：`implementation.artifact` 是文本路径，`validate --strict` 只认 `status=synced`；门禁文件被删/改名后
  strict 仍通过。
- 建议：`validate`/`have_gate` 校验每条 implementation 的 artifact 在声明的 repo 中真实存在；
  本地 clone 不可见时给 warning（strict 可配置为失败）。
- 验收：删除门禁文件后 `--strict` 失败；恢复后通过；selftest 覆盖"文件存在/缺失/仓库不可见"。

### [ ] TODO-16（P1）门禁队列时效与报告

- 现状：`gate-queue.sh` 的 open 任务没有 due，也没有积压扫描；deterministic 规则可以永远停在 open。
- 建议：`add --due`；`gate-queue.sh due [--days]` / `report`；`knowledge-review.yml` 汇总 open/overdue；
  SessionStart 一行提示优先显示逾期项。
- 验收：逾期任务可查询并进入周报；不会自动关闭；selftest 覆盖 due/report。

### [ ] TODO-17（P1）哈希链最新报告锚定

- 现状：链校验保护"每条报告与上一条"的链接；最新一条报告没有后继，单独篡改无法发现。
- 建议：collect 上传时附带锚定文件（如 `reports/<toSha>.sha256`）或把 `lastHash` 写入注册表/签名文件；
  `validate` 比对最新报告哈希与锚定值。锚定文件必须与报告分开存放，不能由报告自身推导。
- 验收：篡改最新报告 → `validate` 失败；正常 collect/replay 通过；历史链行为不变；selftest 覆盖。

### [ ] TODO-18（P1）多服务下发 fixture

- 现状：真实项目只有 speaker 一个服务；`appliesTo` 多服务、同名门禁、跨服务提升候选只用合成报告测过。
- 建议：selftest/E2E 生成两个 business 服务，同一 project gate `appliesTo` 两者；验证 `--check`/`--write`
  覆盖两个服务、部分缺失时 strict 失败、退役时两边都清理。
- 验收：新增 5~6 条 selftest 用例；不依赖 Docker/网络。

### [ ] TODO-19（P1）E2E 闭环脚本入库

- 现状：2026-11-27 的端到端验证使用临时脚本跑通（scaffold → S1 → collect → analyze → sign-off → gate →
  sync → chain → retire → reject），但脚本未入库。
- 建议：整理为 `scripts/e2e-knowledge-loop.sh`（阶段化输出、`--keep` 保留临时目录、默认清理），
  可选接入 CI 的独立 job（不与 selftest 互相调用）。
- 验收：一键运行输出 `E2E PASS`；失败时保留现场并指出阶段；文档给出命令。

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
