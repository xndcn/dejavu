# 本地存储与响应式同步（`forum_store`）

> 状态：M1.3 已实现（AI 读写 Store 将在 M2.5 接入已建好的 4 张 AI 表）  
> 核对日期：2026-11-26  
> 上游设计：[`docs/architecture.md`](../architecture.md) 第 6 节

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| Drift 9 表定义与数据库 | [`tables.dart`](../../packages/forum_store/lib/src/tables.dart)、[`database.dart`](../../packages/forum_store/lib/src/database.dart) | `packages/forum_store/test/forum_store_test.dart` |
| 响应式 Repository 与 SWR | [`forum_repository.dart`](../../packages/forum_store/lib/src/forum_repository.dart)、[`revalidation_policy.dart`](../../packages/forum_store/lib/src/revalidation_policy.dart) | `forum_store_test.dart` |
| 编辑/删除区间校正与免网重解析 | [`page_reconciler.dart`](../../packages/forum_store/lib/src/page_reconciler.dart)、[`reparser.dart`](../../packages/forum_store/lib/src/reparser.dart) | `forum_store_test.dart` |
| 并发调度与统一预取 | [`request_scheduler.dart`](../../packages/forum_store/lib/src/request_scheduler.dart)、[`prefetcher.dart`](../../packages/forum_store/lib/src/prefetcher.dart) | `forum_store_test.dart` |
| 容量淘汰与历史清理 | [`cache_evictor.dart`](../../packages/forum_store/lib/src/cache_evictor.dart) | `forum_store_test.dart` |

## 关键契约
- 单事务内执行旧快照读取、`PageReconciler` 校正与落盘，消除并发写竞态。
- 删除校正仅针对严格落在 `(lo, hi)` 区间内且本次未出现的楼层；页边界与区间外楼层永不误标删除。
- `watchReadStates` 与 `watchSummarizedThreadIds` 基于 Drift 持续响应式流，支持桌面 Master-Detail 跨栏实时联动。
- `CacheEvictor` 默认阈值 200 MiB，按 UTF-8 逻辑字节估算并按最久未读整帖淘汰，**永不淘汰 `read_state`、`ai_summary`、`ai_daily_digest`、`llm_usage_log`**。
