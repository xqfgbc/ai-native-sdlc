# todo archive — 已完成的门禁改进

> `todo.md` 只保留**未完成**项。完成一条时，把整条从 `todo.md` 移到这里：
> 保留原 ID 与验收内容，补上完成日期与验证证据（命令 + 关键输出）。
> 不要在两处重复；本文件只做历史索引与证据留存。

## 索引

| ID | 标题 | 完成日期 | 验证证据 |
|---|---|---|---|
| TODO-07 | 存量仓同步护栏 | 2026-11-27 | `selftest: 95 passed`；speaker 同步 2 个文件 |
| TODO-10 | managementRepo 解析与显式失败 | 2026-11-27 | `collect --resolve-mgmt` 三种路径；selftest 用例 |
| TODO-11 | 采集位/上传位分离 + 本地补传 | 2026-11-27 | 离线 collect + replay；speaker 报告 `520e68b` 上传 |
| TODO-12 | upload-report 基线分支可配置 | 2026-11-27 | gh stub 探测 `master` / `--base develop` |
| TODO-01 | 变更范围白名单（scope guard） | 2026-11-30 | 见条目 |
| TODO-02 | 验证报告与哈希绑定（verify report） | 2026-11-30 | 见条目 |
| TODO-03 | 测试先行门禁（red-first） | 2026-11-30 | 见条目 |
| TODO-13 | 服务仓 README 的“独立开发（无 control-plane）”小节 | 2026-11-30 | 见条目 |
| TODO-14 | 远端下发回执（adopt） | 2026-11-30 | 见条目 |
| TODO-15 | 门禁证据存在性校验 | 2026-11-30 | 见条目 |
| TODO-16 | 门禁队列时效与报告 | 2026-11-30 | 见条目 |
| TODO-17 | 哈希链最新报告锚定 | 2026-11-30 | 见条目 |
| TODO-18 | 多服务下发 fixture | 2026-11-30 | 见条目 |
| TODO-19 | E2E 闭环脚本入库 | 2026-11-30 | 见条目 |
| TODO-24 | 修复失效的确定性门禁 | 2026-11-30 | `selftest: 171 passed`；见条目 |
| TODO-04 | 服务仓任务执行协议 v1（agent-run-lite） | 2026-11-30 | `selftest: 182 passed`；见条目 |
| TODO-05 | 代码审查 PASS 绑定与返工预算 | 2026-11-30 | `selftest: 191 passed`；见条目 |
| TODO-09 | CI 权威门禁（控制平面 + 服务） | 2026-11-30 | `selftest: 195 passed`；见条目 |
| TODO-25 | API 契约产物与 SHA 审批 | 2026-11-30 | `selftest: 203 passed`；见条目 |
| TODO-26 | QA-lite 验收证据合同 | 2026-11-30 | `selftest: 208 passed`；见条目 |
| TODO-27 | Bug 生命周期与复测证据 | 2026-11-30 | `selftest: 215 passed`；见条目 |
| TODO-06 | 提交范围限制（bug-commit） | 2026-11-30 | `selftest: 217 passed`；见条目 |
| TODO-08 | 权限三档 + push 审批 | 2026-12-07 | `selftest: 242 passed`；见条目 |
| TODO-35 | 上下文管道治理 v1 | 2026-12-07 | `selftest: 250 passed`；见条目 |
| TODO-28 | Harness 记分卡与度量 | 2026-12-07 | `selftest: 253 passed`；见条目 |
| TODO-32 | 棘轮自动化：失败 → 规则 → 门禁 | 2026-12-07 | `selftest: 257 passed`；见条目 |
| TODO-30 | `sdlc` CLI 收敛 | 2026-12-07 | `selftest: 261 passed`；见条目 |
| TODO-31 | 统一 CognitionEntry + HANDOFF 文件 | 2026-12-07 | `selftest: 268 passed`；见条目 |
| TODO-33 | 上下文瘦身与目录级规则 | 2026-12-07 | `selftest: 272 passed`；见条目 |
| TODO-34 | Eval 任务集 + 行为 harness | 2026-12-07 | `selftest: 280 passed`；见条目 |
| TODO-20 | S1 → S2 提升脚手架 | 2026-12-01 | `selftest: 230 passed`；见条目 |
| TODO-21 | skill/lesson/context 物化与分发 | 2026-12-01 | `selftest: 230 passed`；见条目 |
| TODO-22 | 新服务初始认知 | 2026-12-01 | `selftest: 230 passed`；见条目 |
| TODO-23 | 报告冷热分层与归档 | 2026-12-01 | `selftest: 230 passed`；见条目 |

## 条目

### [x] TODO-07（P3）存量仓同步护栏

- 完成：2026-11-27
- 改动：`scripts/sync-guardrails.sh`（dry-run / `--write` / `--check` / `--service` / `--source` / `--json`；
  源码根默认脚本所在仓，控制平面内运行时用 `--source` 或 `SDL_FRAMEWORK_REPO` 指向框架仓）；
  `new-project.sh` 把它复制进控制平面；对比 `hooks/`、`.githooks/`、`.claude/settings.json`、
  `.codex/hooks.json` 与 10 个公共脚本（含 `collect.sh → .sdlc/collect.sh`），写完后重新 `install-hooks.sh`。
- 验收：dry-run 列差异不写；`--check` 有漂移退出 1；`--write` 后 `cmp` 一致且 `--check` 通过。
- 验证证据：
  ```bash
  bash scripts/sync-guardrails.sh ../ses-control-plane --write
  # sync-guardrails: speaker has 2 difference(s)  (hooks/README.md, .sdlc/collect.sh)
  # sync-guardrails: wrote 2 file(s) into speaker
  bash scripts/selftest.sh    # 95 passed, 0 failed
  ```

### [x] TODO-10（P1）managementRepo 解析与显式失败

- 完成：2026-11-27
- 改动：`scripts/collect.sh` 解析顺序 `SDL_MGMT_REPO` → 同级 `<project>-control-plane` → config；
  `SDL_MGMT_REPO` 显式但目录不存在时**不回落**、打印 `management repo not found at <path>` 并保留本地报告；
  新增 `--resolve-mgmt` 便于 AI/CI 查询；六类 `config.json.tpl` 增加 `project` 字段。
- 验收：只放服务仓时报告生成 + 警告 + exit 0；`SDL_MGMT_REPO` 生效；同级克隆自动找到。
- 验证证据：
  ```bash
  bash .sdlc/collect.sh --resolve-mgmt          # /Users/.../ses-control-plane
  SDL_MGMT_REPO=/tmp/missing bash .sdlc/collect.sh --resolve-mgmt
  # collect: management repo not found ...; exit=1
  bash scripts/selftest.sh                      # 95 passed, 0 failed
  ```

### [x] TODO-11（P1）采集位与上传位分离 + 本地补传

- 完成：2026-11-27
- 改动：`scripts/collect.sh` 增加 `lastUploadedSha`（仅本地上传成功才推进）；
  新增 `scripts/replay-reports.sh <management-repo> [--dry-run] [--json]`，按报告时间顺序补传、
  已存在的报告跳过、成功后推进上传位；配置文件增加 `lastUploadedSha`；`new-service-repo.sh` 复制 replay 脚本。
- 验收：离线连续 collect → 报告在本地、上传位不动；replay 后进入控制平面；重复 replay 幂等。
- 验证证据：
  ```bash
  bash scripts/selftest.sh    # 95 passed, 0 failed（离线/replay/幂等 6 条用例）
  # speaker：collect 上传 520e68b 后 lastCollectedSha=lastUploadedSha=520e68b
  ```

### [x] TODO-12（P2）upload-report 的基线分支可配置

- 完成：2026-11-27
- 改动：`scripts/upload-report.sh` 新增 `--base <branch>`；未指定时用
  `gh repo view --json defaultBranchRef` 探测默认分支，clone 与 PR 使用同一分支；
  新增 `--dry-run` / `--json` 便于验证。
- 验收：默认分支 `master` 的控制平面可用；`--base develop` 生效；无 token 时保持 skipped/exit 0。
- 验证证据：
  ```bash
  GH_TOKEN=dummy bash scripts/upload-report.sh org/demo r.json build order-service abc --dry-run
  # upload-report: dry-run repo=org/demo base=master ...
  # selftest: 95 passed, 0 failed
  ```

### [x] TODO-01（P1）变更范围白名单（scope guard）

- 完成：2026-11-30
- 验证：`scripts/change.sh` + pre-commit/pre-push 越界拦截；selftest 覆盖

- 进展（2026-11-26）：`gate.sh scope` 原型已验证（越界文件被拒），待产品化进 `pre-commit`/`pre-push`。

- 现状：`pre-commit` 只看内容违规，不看"这次允许改哪些文件"。
- 建议最小实现：每次变更在 `.sdlc/change/<id>.json`（或 commit trailer `Scope: a,b,c`）声明允许改动的路径 + 验证命令；`pre-commit` 校验 staged 文件 ⊆（声明路径 ∪ 测试 ∪ 文档）；`pre-push` 复用同一清单。
- 验收：
  - 生成的服务仓里，声明 `src/main/java/**` 后，提交 `src/main/java/...` 通过；
  - 同一提交夹带 `docs/other.md`（未声明）→ 被拦，错误信息指出文件与清单；
  - 未提供清单时行为与现在一致（向后兼容，默认不拦）；
  - selftest 增 3 条用例；文档说明清单格式与示例。
- 风险：清单与真实意图脱节 → 清单必须由 plan 生成，或在 PR 模板里显式列出。

### [x] TODO-02（P1）验证报告与哈希绑定（verify report）

- 完成：2026-11-30
- 验证：pre-push 写 `.sdlc/verify/<HEAD>.json`，collect 带进 `spec.verify`，跳过必须有 reason；selftest 覆盖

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

### [x] TODO-03（P2）测试先行门禁（red-first）

- 完成：2026-11-30
- 验证：`scripts/red-check.sh` + pre-push 证据要求；编译错误不算红；selftest 覆盖

- 进展（2026-11-26）：`gate.sh red` 已验证"断言失败=红、编译错误不算红"；待接进修复流程。

- 现状：修 bug 时 `test-freeze` 只阻止改测试，不能证明测试先红。
- 建议：为服务仓提供 `scripts/red-check.sh`：指定测试类/方法，先跑必须失败（且失败原因是断言），再用 `git` 校验本轮仅改测试文件；接入 `CLAUDE_FIX_TASK=1` 流程与 skill。
- 验收：
  - 未先跑 red 就改实现 → `pre-commit` 或 `app-verify` 报错（开关：`SDL_FIX_TASK=1`）；
  - 编译失败/找不到测试不算红；
  - selftest 覆盖红/非红两类用例。

### [x] TODO-13（P3）服务仓 README 的“独立开发（无 control-plane）”小节

- 完成：2026-11-30
- 验证：business 模板与 speaker README 增加“独立开发（无 control-plane）”

- 现状：模板 README 只描述完整闭环路径，未说明单仓降级行为（见 4.0）。
- 依赖：已满足（TODO-10/11 已归档；`SDL_MGMT_REPO`、`--resolve-mgmt`、`replay-reports.sh` 可直接写进文档）。
- 内容：4.0 的降级表 + 单仓可用的验证命令 + 补传步骤 + 何时必须要有 control-plane。
- 验收：模板 README 与已生成服务仓 README 同步；命令可复制执行；不承诺尚未实现的能力。

### [x] TODO-14（P0）远端下发回执（adopt）

- 完成：2026-11-30
- 验证：`adopt-cognition.sh` + workflow；gh 实测 speaker 0.1.11，pending 清空

- 现状：`sync-cognition-remote.sh` 只记录 `pendingVersion`/`pendingPr`；PR 合并后注册表不会自动转成 adopted，
  可能长期显示旧版本（`validate` 只校验"注册表 vs 本地 clone"的漂移，远端合并后无人回写）。
- 建议：新增 `scripts/adopt-cognition.sh <mgmt> <service>`：读取远端 `service.json` 的 pin，回写注册表并清
  `pendingVersion/pendingPr`；控制平面用 workflow 或定时任务检查 pendingPr 的合并状态；人工也能一键执行。
- 验收：PR 合并后注册表变为实际 pin；pending 字段清空；`validate` 通过；无权限/无 gh 时明确失败；
  selftest 用本地模拟或 gh stub 覆盖。

### [x] TODO-15（P1）门禁证据存在性校验

- 完成：2026-11-30
- 验证：`implementation.artifacts` 迁移 10 条；validate 校验文件存在；selftest 覆盖

- 现状：`implementation.artifact` 是文本路径，`validate --strict` 只认 `status=synced`；门禁文件被删/改名后
  strict 仍通过。
- 建议：`validate`/`have_gate` 校验每条 implementation 的 artifact 在声明的 repo 中真实存在；
  本地 clone 不可见时给 warning（strict 可配置为失败）。
- 验收：删除门禁文件后 `--strict` 失败；恢复后通过；selftest 覆盖"文件存在/缺失/仓库不可见"。

### [x] TODO-16（P1）门禁队列时效与报告

- 完成：2026-11-30
- 验证：`gate-queue --due/due/report`；默认 +14 天；周报与会话提示；selftest 覆盖

- 现状：`gate-queue.sh` 的 open 任务没有 due，也没有积压扫描；deterministic 规则可以永远停在 open。
- 建议：`add --due`；`gate-queue.sh due [--days]` / `report`；`knowledge-review.yml` 汇总 open/overdue；
  SessionStart 一行提示优先显示逾期项。
- 验收：逾期任务可查询并进入周报；不会自动关闭；selftest 覆盖 due/report。

### [x] TODO-17（P1）哈希链最新报告锚定

- 完成：2026-11-30
- 验证：`chain-ledger.sh` 账本 + `tip.json` 链尾锚定；最新报告篡改可检测

- 现状：链校验保护"每条报告与上一条"的链接；最新一条报告没有后继，单独篡改无法发现。
- 建议：collect 上传时附带锚定文件（如 `reports/<toSha>.sha256`）或把 `lastHash` 写入注册表/签名文件；
  `validate` 比对最新报告哈希与锚定值。锚定文件必须与报告分开存放，不能由报告自身推导。
- 验收：篡改最新报告 → `validate` 失败；正常 collect/replay 通过；历史链行为不变；selftest 覆盖。

### [x] TODO-18（P1）多服务下发 fixture

- 完成：2026-11-30
- 验证：selftest 两服务 appliesTo/部分缺失/退役清理

- 现状：真实项目只有 speaker 一个服务；`appliesTo` 多服务、同名门禁、跨服务提升候选只用合成报告测过。
- 建议：selftest/E2E 生成两个 business 服务，同一 project gate `appliesTo` 两者；验证 `--check`/`--write`
  覆盖两个服务、部分缺失时 strict 失败、退役时两边都清理。
- 验收：新增 5~6 条 selftest 用例；不依赖 Docker/网络。

### [x] TODO-19（P1）E2E 闭环脚本入库

- 完成：2026-11-30
- 验证：`scripts/e2e-knowledge-loop.sh`（`--keep/--json`），E2E PASS

- 现状：2026-11-27 的端到端验证使用临时脚本跑通（scaffold → S1 → collect → analyze → sign-off → gate →
  sync → chain → retire → reject），但脚本未入库。
- 建议：整理为 `scripts/e2e-knowledge-loop.sh`（阶段化输出、`--keep` 保留临时目录、默认清理），
  可选接入 CI 的独立 job（不与 selftest 互相调用）。
- 验收：一键运行输出 `E2E PASS`；失败时保留现场并指出阶段；文档给出命令。

### [x] TODO-24（P0）修复失效的确定性门禁（gate truth audit）

- 完成：2026-11-30
- 改动：
  - `scripts/check-endpoints.sh`：默认扫描 `src/main/java`，支持多目录与 `--json`；生成器/同步脚本下发到服务仓。
  - `scripts/red-check.sh`：`check` 要求证据 `head` 是本仓提交且为当前 HEAD 的祖先；过期/无关证据拒绝。
  - `scripts/collect.sh`：层识别改为 `apis|configuration|domain|infrastructure`。
  - `evals/run.py`：无 PyYAML 时使用内置 frontmatter 解析；新增 `--verify-only`；修正期望输出。
  - 技能/模板提交示例统一为 `[AI-Agent] #N/A <type>: ...`。
  - `scripts/validate-schema.py`：stdlib JSON Schema 子集校验；`validate-project.sh` 校验 registry/pack/report。
  - `hooks/production-gate.sh`：覆盖 kubectl/helm/flux/terraform/argocd/ecs 等生产变更，保留只读放行。
  - `config/bands.yaml`、AGENTS/维护 README：标注“仅配置，未接检测器”。
- 验证：
  - `bash scripts/selftest.sh` → `selftest: 171 passed, 0 failed`（新增 15 条负例）。
  - `./scripts/validate-skills.sh` → OK（25 skills / 8 agents）。
  - `python3 evals/run.py --verify-only --threshold 1.0` → PASS。
  - 真实 `ses-control-plane` registry/pack/reports 通过 schema 校验。

### [x] TODO-04（P0）服务仓任务执行协议 v1（agent-run-lite）

- 完成：2026-11-30
- 改动：
  - `scripts/agent-run.py` + `scripts/agent-run.sh`：`start/red/item/final/verify/status`，`--json`，状态在 `.sdlc/run/<task>/`。
  - `start` 记录 HEAD、脏文件哈希、build/test/lint 基线；`item` 拒绝越界文件，只对新增 lint 失败；
    `final` 写 `report.json`（changed digest）与 `result.md`；`verify` 重算 digest 并拒绝过期报告。
  - `red` 复用断言失败判定（编译错误不算），且只允许该工作项测试文件变化。
  - `.githooks/pre-push` 接入：默认 shadow 警告，`SDL_AGENT_RUN_MODE=block` 阻断；`SDL_SKIP_VERIFY` 不能绕过。
  - 新增 `schemas/agent-run.schema.json`、`.agents/skills/agent-run/SKILL.md`；
    生成器/sync-guardrails 下发 `agent-run`，服务模板 `.gitignore` 忽略 `.sdlc/run/`。
- 验证：
  - `bash scripts/selftest.sh` → `selftest: 182 passed, 0 failed`（新增 11 条 agent-run 用例）。
  - `./scripts/validate-skills.sh` → OK（26 skills / 8 agents）。
  - `python3 evals/run.py --verify-only --threshold 1.0` → 100%。
  - 手工验证：final 后改代码 `verify` 失败；block 模式下 pre-push 拒绝过期报告。

### [x] TODO-05（P0）代码审查 PASS 绑定与返工预算

- 完成：2026-11-30
- 改动：
  - `scripts/review-record.py` + `scripts/review-record.sh`：`record/status/verify`，`--json`；
    记录 reviewer/author/host/model、verdict、四组检查、绑定 agent-run digest。
  - 高风险路径由 `sdlc/review-policy.json` 定义（默认 security/auth/db migration/payment/billing/money/client/prod config）。
  - PASS 必须独立 reviewer + author 不同 + 四组 `verified|not-applicable`；同一 digest 最多 5 次 FAIL。
  - `.githooks/pre-push` 高风险缺 PASS 或 digest 过期即阻断；`SDL_REVIEW_MODE=shadow` 仅试运行。
  - 生成器/`sync-guardrails` 下发脚本；服务模板新增 `sdlc/review-policy.json`，`.gitignore` 忽略 `.sdlc/review/`。
- 验证：
  - `bash scripts/selftest.sh` → `selftest: 191 passed, 0 failed`（新增 9 条 review 用例）。
  - `./scripts/validate-skills.sh` → OK（27 skills / 8 agents）。
  - 手工验证：低风险不需审查；高风险缺 PASS 失败；自审/缺组失败；5 次 FAIL 后第 6 次拒绝；
    PASS 后改代码 verify 失败。

### [x] TODO-09（P0）CI 权威门禁（控制平面 + 服务）

- 完成：2026-11-30
- 改动：
  - 服务仓模板（business/gateway/config-server）新增 `.github/workflows/verify.yml`，运行 `scripts/ci-verify.sh`：
    build/test/lint + `validate-skills` + `sdlc/evidence` 的任务报告/高风险 review PASS 校验。
  - 控制平面模板新增 `.github/workflows/validate.yml`：`validate-project --strict` +
    `verify-report-chain` + `local-cognition-report`。
  - `agent-run final --publish` / `review-record record --publish` 把证据写入 `sdlc/evidence/<task>/`（tracked）。
  - `agent-run` digest 改为基于 `baselineHead` 的文件内容哈希，final → commit → push/CI 稳定。
  - `review-record paths --base` 用于 CI 判断高风险变更；缺证据/缺 PASS 阻断。
- 验证：
  - `bash scripts/selftest.sh` → `selftest: 195 passed, 0 failed`（新增 4 条 CI 用例）。
  - `./scripts/validate-skills.sh` → OK（27 skills / 8 agents）。
  - CI 用例：已发布高风险证据通过；移除证据后高风险失败；低风险无证据通过。
  - 仍需用户在 GitHub 开启 required checks / 分支保护，CI 才会阻断合并。

### [x] TODO-25（P1）API 契约产物与 SHA 审批

- 完成：2026-11-30
- 改动：
  - 服务模板新增 `docs/api/openapi.json`（OpenAPI 3.1 示例）与 `sdlc/api-contract-policy.json`。
  - `scripts/api-contract.py` + `.sh`：`validate/approve/verify/status`，`--json`；
    校验 3.1 版本、info、paths、operationId 唯一、responses、仅内部 `$ref`。
  - `approve --owner` 写 `sdlc/api-contract/approval.json`，绑定契约 SHA；契约变更即失效。
  - pre-push/`ci-verify.sh` 对 API 相关变更要求有效契约 + 当前审批；低风险变更不需要。
  - 新增 `api-contract` 技能；spec 模板/requirements-and-design 写明“先契约后实现”。
- 验证：
  - `bash scripts/selftest.sh` → `selftest: 203 passed, 0 failed`（新增 7 条 API 契约用例）。
  - `./scripts/validate-skills.sh` → OK（28 skills / 8 agents）。
  - 用例：无 API 变更放行；未批准 API 变更拦截；重复 operationId 拒绝；批准后通过；改契约后失效。

### [x] TODO-26（P1）QA-lite 验收证据合同

- 完成：2026-11-30
- 改动：
  - `scripts/acceptance.py` + `.sh`：`add/check/verify`，`--json`；
    每条记录 AC、用例、期望、实际、证据与证据哈希，整体绑定 agent-run digest。
  - `add --publish` 写 `sdlc/evidence/<task>/acceptance.json`，供 CI 校验。
  - pre-push / `ci-verify.sh`：高风险路径缺当前验收证据即阻断；低风险不需要。
  - 新增 `qa-evidence` 技能；服务 AGENTS/CLAUDE 写明最小合同，不搬四阶段 QA 全套。
- 验证：
  - `bash scripts/selftest.sh` → `selftest: 208 passed, 0 failed`（新增 5 条 QA-lite 用例）。
  - `./scripts/validate-skills.sh` → OK（29 skills / 8 agents）。
  - 用例：低风险放行；高风险缺证据拦截；有证据通过；改代码后证据失效；CI 证据校验通过。

### [x] TODO-27（P1）Bug 生命周期与复测证据

- 完成：2026-11-30
- 改动：
  - `scripts/bug.py` + `.sh`：`create/start/red/fix/retest/close/list/show/validate`，`--json`；
    状态 `backlog → in_progress → ready_for_test → fixed/closed`。
  - `fix` 必须有红测（断言失败，非编译错误）；`close` 必须有通过的复测；
    复测失败自动关闭原 bug 并创建 `<ID>-R2` 后续 bug，保留历史。
  - 证据写入 `sdlc/bugs/<id>/bug.json`（tracked）；pre-push/CI 运行 `bug.sh validate`。
  - 新增 `bug-workflow` 技能；服务 AGENTS/CLAUDE 写明流程；提交信息使用 `#BUG-ID`。
  - 提交路径级限制仍由 TODO-06（bug-commit）负责。
- 验证：
  - `bash scripts/selftest.sh` → `selftest: 215 passed, 0 failed`（新增 7 条 bug 用例）。
  - `./scripts/validate-skills.sh` → OK（30 skills / 8 agents）。
  - 用例：无红测不能 fix；无复测不能 close；复测失败生成后续 bug；通过路径到 fixed/closed。

### [x] TODO-06（P3）提交范围限制（bug-commit 对等物）

- 完成：2026-11-30
- 改动：
  - `scripts/bug.py commit` + `scripts/bug-commit.sh <BUG-ID> [--paths ...]`：
    只 stage/提交 `sdlc/bugs/<ID>/**`、`sdlc/bugs/index.*` 和显式声明的修复路径；
    任一 staged 文件越界即拒绝；消息必须含 `#<BUG-ID>`。
  - 生成器/`sync-guardrails` 下发；bug-workflow 技能/服务 AGENTS/CLAUDE 更新。
- 验证：
  - `bash scripts/selftest.sh` → `selftest: 217 passed, 0 failed`（新增 2 条 scoped commit 用例）。
  - 用例：声明的 bug 目录/修复路径可提交；无关 staged 文件被拒。

### [x] TODO-20（P2）S1 → S2 提升脚手架

- 完成：2026-12-01
- `scripts/promote-local-cognition.sh <mgmt> <index|key>` 从 `local-cognition-report.sh --json` 的
  `promotionCandidates` 生成 `scope=project`、`status=proposed` 草稿；`statement` 留空，provenance 附
  service/item/evidence；不改 pack、不自动签核。
- 验证：candidate→草稿；pack 版本不变；无 active 条目。

### [x] TODO-21（P2）skill/lesson/context 物化与分发

- 完成：2026-12-01
- `sync-cognition.sh` 将 active `skill` 写成 `.agents/skills/<id>/SKILL.md` + `.claude` 副本；
  `lesson/context` 写成 `docs/cognition/<id>.md`；索引写 `docs/cognition/README.md`；退役时删除旧资产。
- `validate-project.sh` 对“已 adopt 当前 pack”的服务校验物化资产存在（strict 失败）。
- 验证：签核/下发后可见并可被 `validate-skills` 加载；退役后清理；selftest 覆盖。

### [x] TODO-22（P2）新服务初始认知

- 完成：2026-12-01
- `new-service-repo.sh` 在控制平面存在 `knowledge/pack.json` 时调用 `sync-cognition.sh`，
  新服务直接 pin 当前版本并复制 `.sdlc/cognition-pack.json`；无 pack 保持 0.0.0。
- 验证：新服务 pin 当前版本；registry/服务/本地文件一致；无 pack 不扩散。

### [x] TODO-23（P3）报告冷热分层与归档

- 完成：2026-12-01
- `scripts/archive-reports.sh`：按 `retention.json`（30/30/40/70）把热报告打成
  `execution/<service>/archive/reports-YYYY-MM.jsonl.gz` + manifest，写
  `knowledge/sources/<service>.jsonl` 保留候选标题，删除热报告；超过 70 天清除 bundle，ledger 永久。
- `chain-ledger.sh` / `verify-report-chain.sh` 支持 `--include-archive`（解包后按原始字节验证）；
  `analyze-reports.sh` 的 repeat 计数合并源索引；`prune-local-reports.sh` 只删 `lastUploadedSha` 之前的本地报告。
- 验证：29/30 天边界、bundle/manifest/source index、归档后链/ledger 通过、repeat 标题保留、
  本地裁剪不删已上传头。selftest 230 项。

### [x] TODO-08（P0）权限三档 + push 审批技术化

- 完成：2026-12-07
- 改动：
  - `config/permissions.json` / 服务 `sdlc/permissions.json`：`always` / `ask` / `never` 三档；
    覆盖读/测/构建、安装/推送/部署/云、sudo/破坏性删除/push secret。
  - `hooks/permission-gate.sh`：PreToolUse Bash 执行三档策略；`git push` 无人类 token 即拦截；
    Claude/Codex 均已接线。
  - `scripts/push-approval.py/.sh`：人类在独立终端 `approve --owner`，生成 HMAC 签名、repo/branch/HEAD
    绑定、短时 token；`verify` 校验签名/仓库/分支/HEAD/过期；审计写入 `~/.sdlc/push-approvals.jsonl`。
  - `.githooks/pre-push` 在 `SDL_AGENT_CONTEXT=1` 时二次校验；人类终端保持原行为。
  - 生成器/`sync-guardrails` 下发策略与脚本；`.claude/settings.json` 拒绝读取 `~/.sdlc/**`。
- 验证：
  - `bash scripts/selftest.sh` → `selftest: 242 passed, 0 failed`（新增 12 条权限/token 用例）。
  - `./scripts/validate-skills.sh` → OK（30 skills / 8 agents）。
  - 用例：无 token 拦 push、有 token 放行、伪造/过期失败、npm install 需人、sudo 拒绝、
    Agent pre-push 无 token 拒绝、人类终端正常。
- 已知限制：token 密钥在同一用户 HOME，无法防御同机恶意 Agent 读取；真正隔离依赖 TODO-29（暂缓）。

### [x] TODO-35（P0-b）上下文管道治理 v1

- 完成：2026-12-07
- 改动：
  - `sdlc/context-registry.json` / `config/context-registry.json`：来源、owner、scope、precedence、
    load、TTL、trust、redaction；项目/服务/框架各一份。
  - `scripts/context-audit.py/.sh`：校验必填/重复/source 存在/owner/scope/trust/redaction/TTL/budget；
    `--snapshot` 生成 contextVersion/contextHash；`--strict` 让 stale/budget 失败。
  - `hooks/cognition-context.sh` 在 SessionStart 写 `.sdlc/context-snapshot.json` 并输出快照版本。
  - `agent-run report.json` 记录 contextVersion/contextHash；schema 已补字段。
  - `ci-verify.sh` / `validate-project.sh` 接入 context-audit；新增 `context-governance` 技能。
- 验证：
  - `bash scripts/selftest.sh` → `selftest: 250 passed, 0 failed`（新增 8 条上下文用例）。
  - `./scripts/validate-skills.sh` → OK（31 skills / 8 agents）。
  - 用例：模板 registry 通过；快照稳定；缺 owner/stale/external always 失败；服务与控制平面均通过；
    agent-run report 含 contextVersion/contextHash。
- 已知限制：v1 只做注册/校验/快照，冲突由文档优先级与 owner 裁定，未实现自动冲突消解；预算超限为 warning，strict 才失败。

### [x] TODO-28（P1）Harness 记分卡与度量

- 完成：2026-12-07
- 改动：
  - `agent-run report.json` 新增 `metrics`：agentRunStatus、durationMs、testRuns、lintRuns、redRuns、
    gateFailures 分类、reviewAttempts/acceptanceCases（collect 补）、tokens/costUsd（缺失为 null）。
  - `collect.sh` 从当前 task report + review/acceptance 本地证据补 metrics，写入 ExecutionReport `spec.metrics`。
  - `scripts/harness-score.py/.sh`：聚合热报告与归档 bundle，输出 JSON 或 `wiki/harness.md`；
    `analyze-reports.sh` 自动生成 scorecard；控制平面模板新增每周 `harness-score.yml`。
  - metrics 包含 contextVersion/contextHash 分段；未知保持 `unknown`，不当 0。
- 验证：
  - `bash scripts/selftest.sh` → `selftest: 253 passed, 0 failed`（新增 3 条 metrics/scorecard 用例）。
  - `./scripts/validate-skills.sh` → OK（31 skills / 8 agents）。
  - 用例：report 含 metrics；analyzer 生成 wiki/harness.md；合成报告聚合 first-pass/acceptance 正确。
- 已知限制：token/成本依赖 agent CLI 提供，当前为 null；规则级 originFailure/复发率仍属 TODO-32。

### [x] TODO-32（P1）棘轮自动化：失败 → 规则 → 门禁

- 完成：2026-12-07
- 改动：
  - `scripts/ratchet.py/.sh`：`capture` 从真实失败日志生成 `proposed` 草稿，记录 `originFailure`
    （stage/command/exitCode/logSha256/commit/signature/occurrences）；同一签名复发只累加，不重复建。
  - `report`：列出缺少 `originFailure` 的 active 规则，以及 deterministic 规则“激活后原失败仍复发”的
    `candidateRetire`；写 `knowledge/ratchet/report.{json,md}`。
  - `.githooks/pre-push` 验证失败时自动 capture 到控制平面；`promote-proposal` 把 originFailure/activatedAt
    带入 pack；`review-proposals` 对缺 originFailure 的 proposal 标黄；`validate-project` 告警。
  - retro-to-rule 技能/项目 AGENTS/CLAUDE 更新。
- 验证：
  - `bash scripts/selftest.sh` → `selftest: 257 passed, 0 failed`（新增 4 条棘轮用例）。
  - `./scripts/validate-skills.sh` → OK（31 skills / 8 agents）。
  - 用例：失败→proposed；重复失败去重并累加；激活后复发进入 candidateRetire；缺 originFailure 被列出。
- 已知限制：复发判定基于同一 failure signature；规则是否真正有效仍需结合 TODO-28 的 scorecard 与人工复盘。

### [x] TODO-30（P1）`sdlc` CLI 收敛

- 完成：2026-12-07
- 改动：
  - 新增 `scripts/sdlc` + `scripts/sdlc.py`：域 `task/review/accept/api/bug/context/report/verify/gate/cognition/push`，
    参数（含 `--json/--help`）与退出码透传给原脚本；单脚本保留为内部实现/兼容入口。
  - 生成器/`sync-guardrails` 下发；服务/控制平面模板 AGENTS/CLAUDE 统一指向 `sdlc`。
- 验证：
  - `bash scripts/selftest.sh` → `selftest: 261 passed, 0 failed`（新增 4 条 CLI 用例）。
  - `./scripts/validate-skills.sh` → OK（31 skills / 8 agents）。
  - 用例：help 列出域；context audit/api validate 通过 sdlc 路由；服务仓带入口。
- 已知限制：v1 是公平转发，不做参数校验/统一错误码映射；typed schema/MCP 后续再做。

### [x] TODO-31（P1）统一 CognitionEntry + HANDOFF 文件

- 完成：2026-12-07
- 改动：
  - `scripts/cognition-entry.py/.sh` + `sdlc cognition add/list/search/verify/retire`：
    scope=service 走本地 active；scope=project 生成 proposed，人工 verify/promote 后入 pack。
  - `scripts/handoff.py/.sh` + `sdlc handoff write/read/list`：`HANDOFF.md` 纯任务状态，自动覆盖，
    不评审、不下发；`agent-run final` 自动写任务 HANDOFF。
  - `local-cognition.sh` / `sync-cognition.sh` 渲染 `MEMORY.md` 的服务/项目 managed block；
    SessionStart 注入 MEMORY/HANDOFF 摘要；context registry 增加 memory/handoff 来源。
  - 服务/控制平面模板增加 MEMORY.md、HANDOFF.md；`sdlc` 统一入口更新。
- 验证：
  - `bash scripts/selftest.sh` → `selftest: 268 passed, 0 failed`（新增 7 条 cognition/handoff 用例）。
  - `./scripts/validate-skills.sh` → OK（31 skills / 8 agents）。
  - 用例：service entry active + MEMORY 渲染；HANDOFF 写入/注入；agent-run 自动 HANDOFF；
    project proposal→verify→active；无第二套存储。
- 已知限制：HANDOFF 是纯文件，不做历史版本/冲突检测；stale/conflict 由 owner/TTL/人工处理。

### [x] TODO-33（P1）上下文瘦身与目录级规则

- 完成：2026-12-07
- 改动：
  - `AGENTS.md` 265→203 行：阶段细则移到 `docs/stage-handbook.md`，技术栈/常见错误移到 `docs/stack-rules.md`；
    正文只保留导航、硬规则、指针。
  - 新增 `docs/context-budget.md`：AGENTS/CLAUDE/服务 AGENTS/rules/skills 的行数预算与压缩/子 agent 规则。
  - 服务模板新增 `.claude/rules/{apis,domain,infrastructure,tests}.md`；控制平面 `.claude/rules/project.md`。
  - `scripts/doc-counts.sh --write/--check` 生成/校验技能、代理、selftest 计数；`docs/generated/counts.{json,md}`。
  - README 文档索引补充阶段/技术栈/上下文预算/生成计数。
- 验证：
  - `bash scripts/selftest.sh` → `selftest: 272 passed, 0 failed`（新增 4 条上下文/计数/规则用例）。
  - `./scripts/validate-skills.sh` → OK（31 skills / 8 agents）。
  - 用例：AGENTS ≤220 行；`doc-counts --check` 通过；服务仓带四个目录规则文件。

### [x] TODO-34（P2）Eval 任务集 + 行为 harness

- 完成：2026-12-07
- 改动：
  - `evals/tasks/` 新增 20 个种子任务（共 21 个真实任务定义），含 category/risk/model_tier；
    `evals/run.py --report` 写 JSON 基线（pass rate/耗时/任务明细）。
  - `scripts/test-quality.sh`：flaky 重复运行、JaCoCo 覆盖率阈值、可选 PIT 变异；配置 `sdlc/test-quality.json`。
  - `hooks/test-weakening-guard.sh`：拦截删除断言/测试、`@Disabled`、`ignoreFailures` 等；
    `SDL_TEST_CHANGE_APPROVED=1` + reason 才放行；接入 pre-commit。
  - 行为 fixture 政策：`src/itest/resources/fixtures/README.md`、`docs/behavior-harness.md`；
    服务 CI 增 `test-quality.yml` 每周 flaky，`ci-verify` 跑 coverage-only。
- 验证：
  - `bash scripts/selftest.sh` → `selftest: 280 passed, 0 failed`（新增 8 条 eval/quality/guard 用例）。
  - `./scripts/validate-skills.sh` → OK（31 skills / 8 agents）。
  - 用例：eval ≥20 + 基线报告；覆盖率上下限；稳定重复运行；删除断言被拦；批准后放行。
- 已知限制：20 个任务目前是 seed 任务，需逐步替换为真实项目任务；变异测试默认关闭；测试防弱化主要在 pre-commit，CI 侧依赖分支保护。
