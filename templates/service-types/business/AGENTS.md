# AGENTS.md — {{SERVICE}}（business service）

本文件管理**服务级（内环）** SDLC。项目级规则见管理仓 `AGENTS.md`。

## 1. 变更循环（每次变更）
`intent → spec → plan → build → test → deploy → maintain`
- 无接受的 plan 不写代码；每步产物提交（intent/spec/plan → 代码+测试）。
- 门禁：intent/spec 由产品/架构确认；plan 由工程接受；合并由 code owner 批准。

## 2. 会话协议（强制）

> 会话开始先运行 `bash scripts/bootstrap-agent.sh --apply --local`（幂等，启用 `.githooks`；Claude Code / WorkBuddy 会自动执行）。
每次 AI 会话结束前，写 `sdlc/session-log/<YYYYMMDD-HHMM>.md`：
- 本次要做什么（人的指令摘要）
- AI 实际做了什么（关键改动）
- 人给的纠正 / 否决
- 发现的规则缺口（值得沉淀为约束/技能）
- 未决问题

> 采集器会读取 session-log，生成 `candidateKnowledge`（带 evidenceRef）。没有 session-log 的非平凡改动会被判 `needs_review`。
> Stop hook `session-log-guard.sh` 会在有实质提交却没写日志时阻止会话结束。

## 2b. 服务本地认知（S1）

只对本服务成立的规则不要走项目签核，放本地：

```bash
bash scripts/local-cognition.sh add --statement "…" --problem "它解决什么" \
  --origin-type incident --origin-ref INC-42 \
  --enforcement deterministic --gate-type archunit --gate-name noFoo --gate-path src/test/...
```

- 规则正文（statement）只在本仓；`collect` 只上报 `origin/problem/summary/gate` 证据，不上报正文。
- `deterministic` 必须给出真实门禁（`--gate-type` + `--gate-name`/`--gate-path`），否则会被拒绝。
- 渲染进 `CLAUDE.md`/`AGENTS.md` 的本地块，并由 SessionStart hook 注入。
- 只有需要多服务统一时才提升为项目级（S2）：人工写 proposal 并签核。

## 2c. 变更范围（可选）

大改动可以声明本次允许修改的路径；没有 manifest 时不限制：

```bash
bash scripts/change.sh start --id <change-id> --paths "src/main/**,src/main/resources/**" --owner <你>
bash scripts/change.sh check --staged      # pre-commit 自动执行
bash scripts/change.sh close <change-id>
```

`src/test/`、`src/itest/`、`docs/`、`sdlc/`、`.sdlc/change/`、`*.md` 自动放行；越界文件会被 pre-commit /
pre-push 拦下。

## 2d. 红测（修 bug）

修 bug 时先证明测试失败，且失败必须是断言失败：

```bash
export SDL_FIX_TASK=<task-id>
bash scripts/red-check.sh run --task "$SDL_FIX_TASK" -- ./gradlew test --tests '*YourTest'
```

pre-push 检测到 `SDL_FIX_TASK`/`CLAUDE_FIX_TASK` 时会要求对应证据；编译错误、找不到 symbol、
没有测试都不算红。只有显式 `SDL_SKIP_RED=1` + `SDL_SKIP_RED_REASON` 才能跳过。

## 2e. 任务执行证据（agent-run-lite）

多文件变更或修 bug 时，用任务级证据证明“这次变更”而不是“仓库现在绿”：

```bash
bash scripts/agent-run.sh start --id <task> --paths "src/main/**,src/test/**" --tests "src/test/**"
bash scripts/agent-run.sh red --item 1 -- ./gradlew test --tests '*YourTest'
bash scripts/agent-run.sh item 1
bash scripts/agent-run.sh final
bash scripts/agent-run.sh verify --id <task> --json
```

- `item` 会拒绝越界文件，并只对**新增** lint 失败；`final` 写 `.sdlc/run/<task>/report.json`（含 changed digest）。
- 之后代码再变，`verify` 失败，必须重跑 `final`。
- pre-push 默认 shadow 警告；`SDL_AGENT_RUN_MODE=block` 才阻断。`SDL_SKIP_VERIFY` 不能绕过它。
- 需要 CI 校验时用 `final --publish` 把报告写到 `sdlc/evidence/<task>/`；CI 以 `scripts/ci-verify.sh` 为准。

## 2f. 高风险审查证据

鉴权、资金、`db/migration`、跨服务 `client`、生产配置等高风险路径需要**当前有效的审查 PASS**，
且 PASS 绑定 `agent-run` 的 changed digest：

```bash
bash scripts/review-record.sh record --task <task> --verdict PASS   --reviewer <reviewer> --author <author> --independent   --checks '{"files-symbols":"verified","method-logic":"verified","design-requirements":"verified","refactoring":"verified"}'
bash scripts/review-record.sh verify --task <task> --json
```

作者不能自审；同一 digest 最多 5 次 FAIL；改代码后旧 PASS 失效。pre-push 默认阻断高风险缺失 PASS
（`SDL_REVIEW_MODE=shadow` 仅用于显式试运行）。高风险路径在 `sdlc/review-policy.json`。
需要 CI 校验时加 `--publish`，把审查记录写到 `sdlc/evidence/<task>/`；CI 会核对报告与 PASS 是否同一 digest。

## 2g. API 契约（端点变更）

新增/修改端点或 DTO 时，先在 `docs/api/openapi.json` 写 OpenAPI 3.1 契约，再由人批准：

```bash
bash scripts/api-contract.sh validate --json
bash scripts/api-contract.sh approve --owner <name>
bash scripts/api-contract.sh verify --json
```

审批写入 `sdlc/api-contract/approval.json`，绑定契约文件 SHA；改契约后必须重新批准。
pre-push/CI 会拦截缺少有效契约或审批的 API 变更；低风险变更不需要。

## 2h. QA-lite 验收证据（高风险）

鉴权/资金/迁移/跨服务 client/生产配置变更还需要 AC→用例→实际结果→证据，绑定 agent-run digest：

```bash
bash scripts/acceptance.sh add --task <task> --ac AC-1 --case "..."   --expected "..." --actual "..." --evidence "真实输出或文件路径" --publish
bash scripts/acceptance.sh check --task <task> --json
```

证据必须真实；改代码后旧证据失效。pre-push/CI 阻断高风险缺失证据；低风险不需要。

## 2i. Bug 生命周期

缺陷用文件化状态机，不靠聊天记录：

```bash
bash scripts/bug.sh create --id BUG-123 --title "..." --severity P2
bash scripts/bug.sh start --id BUG-123
bash scripts/bug.sh red --id BUG-123 --command "./gradlew test --tests '*YourTest'"
bash scripts/bug.sh fix --id BUG-123 --commit <sha>
bash scripts/bug.sh retest --id BUG-123 --command "..."   # 通过→fixed；失败→closed+后续 bug
bash scripts/bug.sh close --id BUG-123 --reason "..."
```

`fix` 前必须有红测；`close` 前必须有通过的复测。提交信息用 `#BUG-123`；
`bug.json` 是审计证据；pre-push/CI 会运行 `bug.sh validate`。
提交用 `scripts/bug-commit.sh BUG-123 --paths "src/main/**,src/test/**"`，只允许该 bug 目录/索引和声明的修复路径。

## 2j. 权限三档与 push 策略

`always`（读/测/构建/普通 push）可直接执行；`ask`（force/delete push、安装/部署/云）必须由人执行或人类签发审批；
`never`（sudo、破坏性删除、`--no-verify`、读取 push secret）禁止。策略在 `sdlc/permissions.json`。

Agent 可直推非 `release*` 分支（含 `main`/`master`），推送前必须通过本仓验证；`release*` 必须走 PR。
force push、删除远端分支、`--no-verify` 仍需人类在独立终端运行：

```bash
bash scripts/push-approval.sh approve --owner <name>
```

token 短时有效、绑定 repo/branch/HEAD；Agent 不得自行生成/伪造。`SDL_PUSH_REQUIRE_APPROVAL=1`
可让本仓恢复“每次 push 都要 token”的严格模式。

## 2k. 上下文治理

`sdlc/context-registry.json` 记录 Agent 读取的每个来源（AGENTS/CLAUDE/skills/S2/S1/session-log/docs）的
owner、scope、优先级、加载方式、TTL、trust 与 redaction。

```bash
bash scripts/context-audit.sh . --strict --json
```

- 冲突按 `precedenceLadder` 裁决；安全/政策是绝对上限。
- 缺 owner/source/TTL/trust/redaction 直接失败；stale/budget 超限在 strict 下失败。
- `contextVersion/contextHash` 会写入 agent-run report，便于按上下文版本归因。
- 复杂/冲突/优先级变更走 PR + owner 审批；Agent 只能提议。

## 2l. 统一入口

优先用 `bash scripts/sdlc <domain> <action>`：

```bash
bash scripts/sdlc task start --id <task> --paths "src/main/**"
bash scripts/sdlc review record --task <task> --verdict PASS ...
bash scripts/sdlc accept check --task <task> --json
bash scripts/sdlc api verify --json
bash scripts/sdlc bug create --id BUG-1 --title "..."
bash scripts/sdlc context audit --strict --json
bash scripts/sdlc verify all
```

`scripts/` 下的单脚本保留为内部实现与兼容入口；不要在新文档里继续扩散脚本名。

## 2m. 统一认知与 HANDOFF

- 只有一种 CognitionEntry：`scope=service|project` + `type=constraint|skill|lesson|context|decision`
  + `status=proposed|active|retired` + owner/TTL。
- S1 = service scope；S2 = project scope；MEMORY.md 是 active lesson/context 的渲染视图，不是第二套存储。
- `HANDOFF.md` 是任务状态，可自动覆盖；不评审、不下发、不进 pack。

```bash
bash scripts/sdlc cognition add --scope service --type lesson --statement "..." --owner <you>
bash scripts/sdlc cognition list --scope service --json
bash scripts/sdlc handoff write --task <task> --done "..." --next "..." --blocked "..." --evidence "..."
bash scripts/sdlc handoff read --task <task> --json
```

## 3. 采集与上传
- commit 触发 `.sdlc/collect.sh`：增量采集（上次 sha → HEAD）→ `sync/reports/<toSha>.json` → 上传管理仓。
- **facts 确定性提取**，AI 只产出候选认知；`review.status` 由确定性规则判定。

## 包结构（business）

```
com.example.app
├── apis/                 REST controller + request/response DTO
├── configuration/        配置类（Async、RestClient 组装等）
├── domain/               领域服务、领域事件、转换 DTO
├── infrastructure/
│   ├── client/           访问其它服务的声明式 client
│   ├── converters/       枚举↔字符串等转换器
│   ├── entity/           JPA entity
│   └── repository/       Spring Data repository + 领域端口适配器
├── consumer/             消息消费
├── message/              消息类
├── utils/                工具类
├── security/             安全相关
├── enums/                枚举
└── mappers/              跨层映射（domain↔API DTO↔entity）
```

依赖方向：`apis → domain / mappers`；`domain` 不依赖 `apis`、`infrastructure`；
`infrastructure` 实现 `domain` 端口。由 `ArchitectureTest` 强制。

## 4. 硬规则
- Flyway 迁移用下划线时间戳版本（`Vyyyy_MM_dd_HH_mm__Description.sql`），描述可读即可（风格仅作建议）；已应用文件不可修改；允许 `out-of-order`。
- 不写 secrets；不绕过 hooks/CI；不隐式升级依赖版本。
- 测试失败先修代码，不弱化测试。
- 认知配置用 `.sdlc/config.json` 锁定的 **cognition pack** 版本，不私自改。

## AI-first

任何操作、改进、知识都必须提供 AI 可调用入口：CLI/API + 结构化输出（`--json`）+ AGENTS/skill 说明；
网页或人工流程只能是补充。只有人类入口的功能视为未完成。

## 提交信息

`[<姓名>] #<卡号> <类型>: <概述>`；无卡号用 `#N/A`；AI 生成的代码用 `[AI-Agent]`。
例：`[AI-Agent] #AC-1020 feat: add new processor for BMI3 calculation`
