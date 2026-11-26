# 列表、阅读画布与媒体画廊（`feed-reader`）

> 状态：M3.4–M3.5 已实现（列表、680px 阅读画布、全部 IR 节点渲染、智能视频卡片与暗房画廊）  
> 核对日期：2026-11-27  
> 上游设计：[`docs/ui-design.md`](../ui-design.md) §6.2–6.3、[`docs/interaction-spec.md`](../interaction-spec.md) §1、§3–4

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| 出版级列表行、三态阅读点、买卖区徽标与 150ms 意图预取 | [`feed_row.dart`](../../apps/dejavu/lib/features/feed/feed_row.dart) | `apps/dejavu/test/feed_test.dart` |
| 版块列表、子版块/置顶弹层、排序、未读筛选与启动回溯胶囊 | [`feed_page.dart`](../../apps/dejavu/lib/features/feed/feed_page.dart) | `apps/dejavu/test/feed_test.dart` |
| 8 类 Block + 5 类 Inline IR 渲染、颜色对比度适配、智能视频卡片、480px 长图夹紧与 2-up 网格 | [`content_view.dart`](../../apps/dejavu/lib/features/reader/content_view.dart) | `apps/dejavu/test/reader_test.dart` |
| 680px 阅读画布、SuperSliverList 双向翻页、前插页锚点补偿、Aa 实时排印、快速跳页器与 650ms 柔光定位 | [`thread_reader_pane.dart`](../../apps/dejavu/lib/features/reader/thread_reader_pane.dart) | `apps/dejavu/test/reader_test.dart` |
| 全屏暗房图片画廊、Hero 共享转场、缩放与下拉阻尼关闭 | [`image_gallery_page.dart`](../../apps/dejavu/lib/features/gallery/image_gallery_page.dart) | `apps/dejavu/test/reader_test.dart` |

## 关键交互契约
- 置顶帖在最新/热门/精华三种模式下均从主列表去重过滤，保留顶部「置顶 N」入口弹层。
- 列表行左右双列单行元数据在 320px + 1.5x 系统字号缩放下无横向溢出；发帖日期永不伪造 `00:00`。
- 点击标题优先恢复上次阅读楼层，点击右侧最后回复区直接进入 `LastPage()` 顶部；点击瞬间即切换为已追平样式。
- 启动缓存后自动刷新完成时浮现 10 秒「回溯」胶囊，可恢复刷新前分页与滚动位置而不撤回已读状态。
- 阅读画布正文严格限制在 `680px` 黄金测度内，使用 `SelectionArea` 支持自由划词复制；单图高度超 `480px` 自动夹紧并呈现「长图 · 点击展开」微标；未知尺寸图片预锁 16:10 槽位防止布局跳动。
- 前插上一页时通过顶部可见楼层 `GlobalKey` 采样 + 最多 20 帧残差修正（阈值 `≤ 0.5px`）消除视口跳变；点击引用或 AI `[n]` 芯片后自动跳转/重锚并播放 `650ms` 柔光脉冲。
