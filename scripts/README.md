# scripts/ — 命令台（"刀架"）

所有可复用的确定性操作集中在这里；skills 只写"调用哪个命令"，不抄参数。

## 生成

| 命令 | 用途 |
|---|---|
| `new-project.sh <project> [target] [--allow-custom-name]` | 生成控制平面仓（`<project>-control-plane`：loop/execution/knowledge/wiki/sync + 自包含脚本） |
| `new-project.sh --print-name <project>` | 只打印推导出的控制平面仓名（无副作用） |
| `new-service-repo.sh <type> <name> <mgmt> [target] [--allow-custom-name]` | 生成服务仓并登记到管理仓；目录名按命名规则推导（见下） |
| `new-service-repo.sh --print-name <type> <name> <mgmt>` | 只打印按规则推导的仓库名（无副作用） |

命名规则（`<project>` = 管理仓名去掉 `-management`）：`business`/`frontend-vue` → `<project>-<service>-management`；
`gateway` → `<project>-<usage>-gateway`；`infra` → `<project>-<cloud>-infra`；
`config-server` → `<project>-config-server`；`configuration-data` → `<project>-<prod|devops>-configuration-data`。

## 闭环

| 命令 | 用途 |
|---|---|
| `collect.sh`（在服务仓） | commit 触发增量采集 → 报告 + hash 链 |
| `analyze-reports.sh [mgmt]` | 生成 wiki / proposals / 测试结果 / DORA |
| `validate-project.sh [mgmt] [--strict]` | 校验管理仓一致性、报告链/账本、门禁证据（strict 时失败） |
| `promote-proposal.sh <mgmt> <id> <owner> [advisory\|deterministic]` | 人工签核 → pack active + guardrail 存根 |
| `sync-cognition.sh <mgmt> <svc>` | cognition pack 下发 + 版本锁定 |
| `upload-report.sh <org/repo> <report> <stage> <svc> <sha> [--base b] [--dry-run] [--json]` | 跨仓 PR 上传（P2） |
| `replay-reports.sh <mgmt> [--dry-run] [--json]` | 离线采集后按顺序补传报告（幂等） |
| `chain-ledger.sh [mgmt] [--write\|--check] [--json]` | 报告链账本 + 最新报告锚点 |
| `verify-report-chain.sh [mgmt] [--json]` | 校验报告 `prevHash` 链与文件名 |
| `local-cognition-report.sh [mgmt] [--json]` | 汇总 S1 证据、stale gate、跨服务提升候选 |
| `gate-queue.sh add/list/show/claim/done/block/due/report` | 确定性门禁任务队列（一条规则一条任务） |
| `sync-project-gates.sh <mgmt> [--write\|--check] [--service s] [--json]` | 把 `guardrails/` 中的项目门禁下发到 appliesTo 服务 |
| `retire-cognition.sh <mgmt> <id> <owner> --reason <t>` | 人工退役 active 规则（含门禁/队列联动） |
| `adopt-cognition.sh <mgmt> <service> [--local] [--all] [--json]` | PR 合并后按远端 pin 回写注册表 |
| `intake.sh` | 聚类 intake/signals → candidates |
| `intake-signal.sh <tag> <title> [body]` | 追加一条 intake 信号（Slack/Linear/邮件） |

## 验证 / 信任

| 命令 | 用途 |
|---|---|
| `install-hooks.sh` | 启用本仓 `.githooks`（`core.hooksPath`）；幂等，`bootstrap-agent.sh` 的内部步骤 |
| `bootstrap-agent.sh [--check\|--apply] [--platform] [--json]` | 初次自检/本机平台适配：装 hooks、写 `.sdlc/agent-profile.json`、跑 doctor |
| `agent-doctor.sh [--platform] [--required] [--live] [--json]` | 平台能力检测 C0-C5；`--live` 在临时克隆里跑无头探针；required 未达标 exit 1 |
| `link-check.sh [--path DIR] [--json] [--warn]` | Markdown 相对链接检查（skills/AGENTS/CI 引用的文档） |
| `preflight.sh [--json] [--strict]` | 环境依赖检查（bash/git/jq/python3/java/容器） |
| `signoff.py [--port 8765]` | 本地网页签核工具（仅 127.0.0.1）：AI 预判 + owner/enforcement → promote/reject/retire/debt/sync |
| `cognition.sh [version|list|show|context] [--json]` | 读取已签核 active 认知（服务仓取 `.sdlc/cognition-pack.json`） |
| `debt.sh <add|list|due|close|report>` | 项目债务登记表（control-plane `loop/07-maintain/debt/debt.json`） |
| `review-proposals.sh [stats|record|cluster|reject]` | AI 预判、聚类、人工驳回墓碑、一致率统计（不激活） |
| `sync-cognition-remote.sh <mgmt> <org/repo>` | 对无本地副本的服务仓开认知包升级 PR |
| `app-verify.sh [build\|test\|lint\|itest\|all\|smoke]` | **统一验证 CLI**（Java/Node 自动识别） |
| `autopilot-gate.sh` | L3 autopilot 确定性门禁（信任阶梯） |
| `scan-findings.sh` | 确定性 foot-gun 扫描 → findings/inbox.md |
| `check-endpoints.sh [--json] [dir...]` | 端点安全启发式检查（默认 `src/main/java`；支持多目录） |
| `validate-schema.py <schema> <instance> [--json]` | JSON Schema 子集校验（stdlib；`validate-project` 使用） |
| `selftest.sh` | 框架端到端自测 |
| `e2e-knowledge-loop.sh [--keep|--json]` | 临时项目里跑完整知识闭环 |
| `validate-skills.sh` | 技能/子代理配置校验 |
| `sync-guardrails.sh <mgmt> [--target services\|control-plane\|all] [--write\|--check] [--json]` | 框架 hooks/scripts/skills/workflows/schemas、平台适配（`.claude`/`.codex`/`.opencode`）、manifest 与 fixtures 同步到存量仓（内容/状态文件不覆盖） |
| `change.sh start/check/close` | 变更范围清单（pre-commit/pre-push 使用） |
| `red-check.sh run/check` | 修 bug 的断言失败证据（pre-push 使用） |
| `agent-run.sh start/red/item/final/verify` | 任务级范围/红测/新增 lint/digest 证据（`.sdlc/run/`） |
| `review-record.sh record/status/verify` | 高风险变更审查 PASS 绑定 agent-run digest（`.sdlc/review/`） |
| `ci-verify.sh` | 服务仓 CI 权威门禁：build/test/lint + 证据 + 高风险审查 |
| `sdlc <domain> <action>` | **统一入口**；映射 task/review/accept/api/bug/context/report/verify/gate/cognition/push |
| `cognition-entry.sh add/list/search/verify/retire` | 统一 S1/S2 CognitionEntry（scope=service/project） |
| `handoff.sh write/read/list` | `HANDOFF.md` 任务状态（不评审、不下发） |
| `push-approval.sh approve/verify` | 人类短时 token：force/删除/`--no-verify`，或 `SDL_PUSH_REQUIRE_APPROVAL=1` 的仓库 |
| `context-audit.sh [repo] [--strict] [--snapshot]` | 上下文注册表校验、新鲜度、预算、信任边界与 contextHash |
| `harness-score.sh <mgmt> [--json|--markdown]` | 从执行报告聚合首次通过率/耗时/门禁失败/成本 |
| `doc-counts.sh --write/--check` | 生成/校验核心文档中的技能、代理与 selftest 计数 |
| `test-quality.sh <svc> [--coverage-only|--flaky-runs N]` | flaky/覆盖率/可选变异检查（`sdlc/test-quality.json`） |
| `ratchet.sh <mgmt> capture/report` | 失败→proposed 规则（originFailure）；缺来源/复发规则报告 |
| `api-contract.sh validate/approve/verify` | OpenAPI 3.1 契约校验与人工审批 SHA 绑定（`sdlc/api-contract/`） |
| `acceptance.sh add/check` | 高风险变更的 AC→结果→证据最小合同（`sdlc/evidence/<task>/acceptance.json`） |
| `promote-local-cognition.sh <mgmt> <index|key>` | S1 跨服务候选 → proposed 草稿（statement 留空） |
| `archive-reports.sh <mgmt> [--write]` | 30 天热报告 → 月 bundle/manifest + 源索引；ledger 永久保留 |
| `prune-local-reports.sh <svc> [--keep N]` | 只删 lastUploadedSha 之前的本地报告 |
| `bug.sh create/start/red/fix/retest/close/list/validate` | 文件化 bug 状态机与红测/复测证据（`sdlc/bugs/<id>/bug.json`） |
| `bug-commit.sh <BUG-ID> [--paths ...]` | 只提交该 bug 目录/索引 + 声明的修复路径 |
| `local-cognition.sh add/list/show/deprecate` | S1 服务本地规则（正文不出仓） |
| `sync-agent-adapters.sh` | `.agents/skills` → `.claude/skills` + `.codebuddy/skills`；`.claude/agents` → `.codebuddy/agents` |

> 约定：新增脚本 = 可复用、幂等、fail-closed、**AI 可调用（非交互 + `--json` 结构化输出）**；写进本表，并在对应 skill 里只引用命令名。只有网页/人工入口的功能不算完成。
