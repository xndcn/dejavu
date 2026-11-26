# 论坛契约与 Discuz7 适配器

> 状态：M1.1 已实现（`forum_core`）；M1.2 进行中（`discuz7_adapter`）  
> 核对日期：2026-11-26  
> 上游设计：[`docs/architecture.md`](../architecture.md) 第 4–5 节

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| 领域模型与分页契约 | [`models.dart`](../../packages/forum_core/lib/src/models.dart)、[`forum_adapter.dart`](../../packages/forum_core/lib/src/forum_adapter.dart) | `packages/forum_core/test/forum_core_test.dart` |
| 类型化论坛异常 | [`exceptions.dart`](../../packages/forum_core/lib/src/exceptions.dart) | `packages/forum_core/test/forum_core_test.dart` |
| Canonical Content IR 与校验 | [`content.dart`](../../packages/forum_core/lib/src/content.dart)、[`content_validate.dart`](../../packages/forum_core/lib/src/content_validate.dart) | `packages/forum_core/test/forum_core_test.dart` |
| 紧凑 JSON Codec 与纯文本 | [`content_codec.dart`](../../packages/forum_core/lib/src/content_codec.dart)、[`content_plain_text.dart`](../../packages/forum_core/lib/src/content_plain_text.dart) | `packages/forum_core/test/forum_core_test.dart` |
| 买卖区轻量信号提取 | [`trade_signal.dart`](../../packages/forum_core/lib/src/trade_signal.dart) | `packages/forum_core/test/forum_core_test.dart` |

## 关键契约
- 所有 ID 统一为 `String`；`Post.sortKey` 为帖内单调递增整数，`floor` 仅作展示。
- `Content` 为两层结构（8 种 Block + 5 种扁平 Inline），`EmbedBlock` 携带 `VideoPlatform`、`mediaId` 与可选 `thumbnailUrl`。
- `ForumAdapter` 与 `WritableForumAdapter` 遵循接口隔离原则（ISP），一期仅实现只读协议。
