# 列表、阅读画布与媒体画廊（`feed-reader`）

> 状态：M3.4 已实现（列表）；M3.5 进行中（阅读画布、视频卡片与暗房画廊）  
> 核对日期：2026-11-26  
> 上游设计：[`docs/ui-design.md`](../ui-design.md) §6.2–6.3、[`docs/interaction-spec.md`](../interaction-spec.md) §3–4

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| 出版级列表行、三态阅读点、买卖区徽标与 150ms 意图预取 | [`feed_row.dart`](../../apps/dejavu/lib/features/feed/feed_row.dart) | `apps/dejavu/test/feed_test.dart` |
| 版块列表、子版块/置顶弹层、排序、未读筛选与启动回溯胶囊 | [`feed_page.dart`](../../apps/dejavu/lib/features/feed/feed_page.dart) | `apps/dejavu/test/feed_test.dart` |

## 关键交互契约
- 置顶帖在最新/热门/精华三种模式下均从主列表去重过滤，保留顶部「置顶 N」入口弹层。
- 列表行左右双列单行元数据在 320px + 1.5x 系统字号缩放下无横向溢出；发帖日期永不伪造 `00:00`。
- 点击标题优先恢复上次阅读楼层，点击右侧最后回复区直接进入 `LastPage()` 顶部；点击瞬间即切换为已追平样式。
- 启动缓存后自动刷新完成时浮现 10 秒「回溯」胶囊，可恢复刷新前分页与滚动位置而不撤回已读状态。
