# CLAUDE.md — {{PROJECT}} 项目管理仓（快速参考）

> 完整规则见 `AGENTS.md`。本文件是 Claude Code / 其他 agent 的快速入口；WorkBuddy/CodeBuddy 读 `CODEBUDDY.md`（指向 `AGENTS.md`）。

## 这是什么
项目控制平面 + 实时 wiki：`loop/`（外环 SDLC）、`execution/`（内环事实）、`knowledge/`（沉淀环）、`wiki/`（生成视图）。

## 常用命令（路径按实际调整）
- 统一入口：`bash scripts/sdlc <domain> <action>`（task/review/accept/api/bug/context/report/verify/gate/cognition/push）
- 启用护栏（clone 后首次）：`bash scripts/bootstrap-agent.sh --apply --local`（幂等）
- 分析报告：`bash <framework>/scripts/analyze-reports.sh .`
- 校验：`bash <framework>/scripts/validate-project.sh .`

## 约定
- 外环产物进 `loop/<阶段>/`，状态 `draft → accepted`。
- `execution/` 只追加、不手改（采集器写入）。
- `knowledge/pack.json` 的 active 条目只能人工签核后更新；AI 只写 `knowledge/proposals/`。
- 门禁：constitution/intent/spec/plan/build/test/deploy/maintain 各自有人类 owner。
- 提交信息：`[<姓名>] #<卡号> <类型>: <概述>`；无卡号 `#N/A`；AI 生成用 `[AI-Agent]`。
- 债务：`bash scripts/debt.sh due|add|list`（AI 可登记/备注；关闭需证据或人）
- 门禁队列：`bash scripts/gate-queue.sh list --status open --json` / `claim` / `done --evidence`
- 门禁下发：`bash scripts/sync-project-gates.sh . --check|--write`；严格校验 `validate-project.sh . --strict`
- S1 汇总：`bash scripts/local-cognition-report.sh . --json`
- S1→S2 草稿：`bash scripts/promote-local-cognition.sh . <index|key> --json`
- 报告归档：`bash scripts/archive-reports.sh . [--write]` / `bash scripts/prune-local-reports.sh <svc> --keep N`
- Harness 记分卡：`bash scripts/harness-score.sh . --json` / `--markdown`
- 棘轮：`bash scripts/ratchet.sh . capture ...` / `report --json`（失败→草稿，originFailure/复发）
- 退役规则：`bash scripts/retire-cognition.sh . <id> <owner> --reason "…"`（人工）
- 报告链：`bash scripts/verify-report-chain.sh . --json` / `bash scripts/chain-ledger.sh . --check`；断链/账本/链尾不一致时 validate 失败
- 远端 adopt：`bash scripts/adopt-cognition.sh . <service> --json`（或 `--all`）
- 推送验证：`.sdlc/verify/<sha>.json`；跳过必须带 `SDL_SKIP_REASON`
- 签核/驳回：`python3 scripts/signoff.py`；AI 预判 `bash scripts/review-proposals.sh .`；
  驳回 CLI `bash scripts/review-proposals.sh reject <id> --owner <你>`；不得自行 promote 或驳回
