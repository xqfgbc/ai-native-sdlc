# CLAUDE.md — {{SERVICE}}（{{TYPE}}）

> 完整规则见 `AGENTS.md`。本文件是 Claude Code 的快速入口；WorkBuddy/CodeBuddy 读 `CODEBUDDY.md`（指向 `AGENTS.md`）。

## 提交信息（硬规则）

`[<姓名>] #<卡号> <类型>: <概述>`；无卡号用 `#N/A`；**AI 生成的代码用 `[AI-Agent]`**。
例：`[AI-Agent] #AC-1020 feat: add new processor for BMI3 calculation`
`commit-guard`（执行 `git commit` 前）和 `commit-msg`（提交时）会拦截不合规消息。

## 开工

1. 读 `AGENTS.md`；新 clone 的首个会话（Claude Code / WorkBuddy）会自动执行 `scripts/bootstrap-agent.sh --apply --local`（其他 agent 见 AGENTS 第 0 步）。
2. 按需加载 `.agents/skills/` 技能；没有接受的 plan 不写代码。
3. 改完先验证：`bash scripts/app-verify.sh all`（itest 需 Docker/Podman），把输出贴进结果。
4. **推送**：非 `release*` 分支可直推（含 `main`/`master`），推送前会先跑本仓验证；`release*` 必须走 PR；force/删除/`--no-verify` 需人类审批。
5. **延期/受阻**：`bash scripts/debt.sh add --kind <tech|test|ops|security|intent> --title "…" \
   --priority P2 --owner <你> --due YYYY-MM-DD`（登记到控制平面债务表）。
6. **本地规则（S1）**：`bash scripts/local-cognition.sh add …`（正文不出仓）。
7. **大改动**：`bash scripts/change.sh start --id <id> --paths "src/main/**" --owner <你>`。
8. **修 bug**：`SDL_FIX_TASK=<id>` + `bash scripts/red-check.sh run --task "$SDL_FIX_TASK" -- <test>`。
9. **推送验证**：pre-push 记录 `.sdlc/verify/<sha>.json`；跳过必须带 `SDL_SKIP_REASON`。
