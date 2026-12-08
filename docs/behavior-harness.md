# 行为 harness（v1）

## 目标

单测/itest 证明代码可运行，行为 harness 证明**高风险用户路径没有被破坏**，并防止 Agent 通过弱化测试让门禁变绿。

## 组成

1. **固定 eval 任务集**：`evals/tasks/*.md`，20–50 个真实任务；每个带 prompt、category、risk、model_tier、verify。
2. **基线报告**：`python3 evals/run.py --agent <claude|codex|opencode|dsh|workbuddy> --report evals/baseline/<date>.json`；
   harness 变更前后比较首次通过率、耗时、成本。
3. **行为测试**：高风险路径使用 approved fixtures（`src/itest/resources/fixtures/`），
   先让行为测试失败，再修实现。
4. **测试质量**：`scripts/test-quality.sh` 检查 flaky、JaCoCo 覆盖率与（可选）PIT 变异；
   配置在 `sdlc/test-quality.json`。
5. **测试防弱化**：`hooks/test-weakening-guard.sh` 拦截删除断言/测试、加 `@Disabled`、
   `ignoreFailures` 等；需要显式 `SDL_TEST_CHANGE_APPROVED=1` + reason 才能提交。

## 基线规则

- 固定模型/档位与任务集；不要用“今天感觉更好”替代对比。
- 任务组合变化时必须重新建基线，不能直接比较。
- 先记录基线，再改 harness；没有基线的改动不宣称有效。
