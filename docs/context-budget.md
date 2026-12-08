# 上下文预算与压缩

目标是让 Agent 看到“够用的地图”，而不是把所有规则塞进窗口。

## 预算

| 层 | 预算 | 策略 |
|---|---|---|
| `AGENTS.md` | ≤ 220 行 | 导航 + 硬规则 + 指针；细则进 docs/skills |
| `CLAUDE.md` | ≤ 120 行 | 快速入口；不得与 AGENTS 矛盾 |
| `CODEBUDDY.md` | ≤ 20 行 | WorkBuddy 指针；只指向 `AGENTS.md`，不复制规则 |
| 服务 `AGENTS.md` | ≤ 180 行 | 包结构、门禁、命令；细节进 skills |
| `.claude/rules/*.md` | 每文件 ≤ 80 行 | 目录级规则，按路径加载 |
| skills | 按需加载 | 只读当前阶段/任务相关技能 |
| MEMORY/HANDOFF | 摘要注入 | 只注入 active 摘要/交接前 30 行 |

`config/context-registry.json` 的 `budget.alwaysMaxLines` 是硬预算；`context-audit --strict` 检查。

## 何时压缩/隔离

- 任务切换、连续两次同一错误、或上下文接近窗口上限：先写 `HANDOFF.md`，再压缩。
- 大范围探索/日志检查：交给子 agent，只返回结论与路径。
- 大输出：写入文件（`/tmp` 或 `sdlc/`），上下文只留摘要。
- 不把完整 session-log、完整测试日志、整份 API 文档塞进主上下文。
- 目录规则优先于通用 skill；冲突按 context registry precedence 裁决。

## 计数生成

`bash scripts/doc-counts.sh --write` 生成 `docs/counts.json/md` 并更新核心文档中的技能/代理计数；
`--check` 在 CI/selftest 中检测漂移。不要手改这些计数。
