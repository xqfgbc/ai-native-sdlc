# CLAUDE.md — {{SERVICE}}（{{TYPE}}）

> 完整规则见 `AGENTS.md`。本文件是 Claude Code 的快速入口；WorkBuddy/CodeBuddy 读 `CODEBUDDY.md`（指向 `AGENTS.md`）。

## 提交信息（硬规则）

`[<姓名>] #<卡号> <类型>: <概述>`；无卡号用 `#N/A`；**AI 生成的代码用 `[AI-Agent]`**。
例：`[AI-Agent] #AC-1020 feat: add new processor for BMI3 calculation`
`commit-guard`（执行 `git commit` 前）和 `commit-msg`（提交时）会拦截不合规消息。

## 包结构

`apis/` controller + DTO；`configuration/` 配置；`domain/` 服务/事件/DTO；`infrastructure/{client,converters,entity,repository}`；`consumer/`、`message/`、`utils/`、`security/`、`enums/`、`mappers/`。详见 `AGENTS.md`。

## 统一入口

认知/交接：`sdlc cognition add/list/... --scope service|project`；`sdlc handoff write/read`。
MEMORY.md 是 active lesson/context 的渲染；HANDOFF.md 不评审、不下发。


优先用 `bash scripts/sdlc <domain> <action>`（task/review/accept/api/bug/context/report/verify/gate/cognition/push）；
单脚本仍可用但作为内部实现。

## 开工

1. 读 `AGENTS.md`；新 clone 的首个会话（Claude Code / WorkBuddy）会自动执行 `scripts/bootstrap-agent.sh --apply --local`（其他 agent 见 AGENTS 第 0 步）。
2. 按需加载 `.agents/skills/` 技能；没有接受的 plan 不写代码。
3. 跨线程：用注入的 `taskExecutor`（已带 trace/MDC 传播）；禁止裸 `Executors`/`new Thread`/默认池 `CompletableFuture`（ArchUnit 会拦）。
4. 改完先验证：`bash scripts/app-verify.sh all`（itest 需 Docker/Podman），把输出贴进结果。
5. **推送**：非 `release*` 分支可直推（含 `main`/`master`），推送前会先跑本仓验证；`release*` 必须走 PR；
   force/删除/`--no-verify` 需人类签发 `scripts/push-approval.sh approve --owner <name>`；
   权限三档见 `sdlc/permissions.json`。
6. **延期/受阻**：`bash scripts/debt.sh add --kind <tech|test|ops|security|intent> --title "…" \
   --priority P2 --owner <你> --due YYYY-MM-DD`（登记到控制平面债务表）。
7. **服务本地规则（S1）**：`bash scripts/local-cognition.sh add --statement "…" --problem "…" \
   --origin-ref <来源> --enforcement deterministic --gate-type archunit --gate-name <规则>`；
   statement 只在本仓，collect 只上报证据，不进控制平面签核。
8. **大改动**：`bash scripts/change.sh start --id <id> --paths "src/main/**" --owner <你>` 声明范围；
   越界文件会被 pre-commit/pre-push 拦截；没有 manifest 时不限制。
9. **修 bug**：`export SDL_FIX_TASK=<id>`；先 `bash scripts/red-check.sh run --task "$SDL_FIX_TASK" -- <test>`，
   断言失败才算红；pre-push 会要求该证据（编译错误不算）。
9b. **任务证据**：多文件变更用 `bash scripts/agent-run.sh start/red/item/final/verify`；
   `.sdlc/run/<task>/report.json` 绑定 changed digest，改代码后需重跑 `final`。
9c. **高风险审查**：鉴权/资金/迁移/跨服务 client/生产配置变更需 `bash scripts/review-record.sh`
   记录独立 reviewer 的 PASS；PASS 绑定 agent-run digest，改代码即失效。CI 需要证据时用
   `agent-run final --publish` / `review-record record ... --publish`。
9d. **API 契约**：端点/DTO 变更先写 `docs/api/openapi.json`，`bash scripts/api-contract.sh approve --owner ...`
   后提交；改契约需重新批准，pre-push/CI 校验 SHA。
9e. **QA-lite**：高风险变更用 `bash scripts/acceptance.sh add --task <task> ...` 记录 AC/实际结果/证据；
   `check` 通过才推送；证据绑定 agent-run digest。
9f. **Bug**：`bash scripts/bug.sh create/start/red/fix/retest/close`；修复先红测，关闭先复测；
   状态与证据在 `sdlc/bugs/<id>/bug.json`；提交用 `scripts/bug-commit.sh <ID> --paths ...`。
10. **结束前**：写 `sdlc/session-log/<YYYYMMDD-HHMM>.md`（人的指令/实际改动/纠正/规则缺口/未决问题）并随改动提交；
   Stop hook 会在有实质提交却没写日志时阻止结束。
