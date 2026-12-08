# AGENTS.md — {{SERVICE}}（configuration-data）

服务级（内环）SDLC。项目级规则见管理仓。

## 变更循环
`intent → spec → plan → build → test → deploy → maintain`；无接受的 plan 不写配置。

## 会话协议

> 会话开始先运行 `bash scripts/bootstrap-agent.sh --apply --local`（幂等，启用 `.githooks`；Claude Code / WorkBuddy 会自动执行）。
每次会话结束写 `sdlc/session-log/<YYYYMMDD-HHMM>.md`：人的指令、AI 实际改动、纠正、规则缺口、未决问题。Stop hook `session-log-guard.sh` 会在有实质提交却没写日志时阻止结束。

## AI 协议补充（所有服务通用）

- 变更范围：`bash scripts/change.sh start --id <id> --paths "src/main/**" --owner <你>`；越界会被 pre-commit/pre-push 拦截。
- 红测：`export SDL_FIX_TASK=<id>`；`bash scripts/red-check.sh run --task "$SDL_FIX_TASK" -- <test>`；断言失败才算红。
- 推送验证：pre-push 写 `.sdlc/verify/<sha>.json`；跳过必须 `SDL_SKIP_VERIFY=1` + `SDL_SKIP_REASON`。
- 服务本地规则（S1）：`bash scripts/local-cognition.sh add …`；正文不出本仓，collect 只上报证据。

## 采集与上传
commit 触发 `.sdlc/collect.sh`（增量 facts + AI 候选认知）→ 上传管理仓。

## 配置专项
- 命名遵循 Spring Cloud Config：`application.yml`、`<service>.yml`、`<service>-<env>.yml`。
- 本仓只放该环境的值；跨环境共享的默认值放 `application.yml`。
- 生产仓变更需发布经理授权；非生产仓变更也走 PR + 评审。

## 硬规则
不写 secrets；不绕过 hooks/CI；cognition pack 版本锁定，不私自改。

## AI-first

任何操作、改进、知识都必须提供 AI 可调用入口：CLI/API + 结构化输出（`--json`）+ AGENTS/skill 说明；
网页或人工流程只能是补充。只有人类入口的功能视为未完成。

## 提交信息

`[<姓名>] #<卡号> <类型>: <概述>`；无卡号用 `#N/A`；AI 生成的代码用 `[AI-Agent]`。
例：`[AI-Agent] #AC-1020 feat: add new processor for BMI3 calculation`
