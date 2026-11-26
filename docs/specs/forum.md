# 论坛契约与 Discuz7 适配器

> 状态：M1.1 & M1.2 已实现  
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
| Discuz7 适配器与传输层 | [`discuz7_adapter.dart`](../../packages/discuz7_adapter/lib/src/discuz7_adapter.dart)、[`http_client_factory.dart`](../../packages/discuz7_adapter/lib/src/http_client_factory.dart)、[`page_guard.dart`](../../packages/discuz7_adapter/lib/src/page_guard.dart) | `packages/discuz7_adapter/test/discuz7_adapter_test.dart` |
| GBK / 日期 / 内容哈希 | [`gbk.dart`](../../packages/discuz7_adapter/lib/src/gbk.dart)、[`dates.dart`](../../packages/discuz7_adapter/lib/src/dates.dart)、[`content_hash.dart`](../../packages/discuz7_adapter/lib/src/content_hash.dart) | `packages/discuz7_adapter/test/discuz7_adapter_test.dart` |
| 列表、正文与外链视频解析 | [`thread_list_parser.dart`](../../packages/discuz7_adapter/lib/src/thread_list_parser.dart)、[`thread_page_parser.dart`](../../packages/discuz7_adapter/lib/src/thread_page_parser.dart)、[`content_parser.dart`](../../packages/discuz7_adapter/lib/src/content_parser.dart)、[`video_link_recognizer.dart`](../../packages/discuz7_adapter/lib/src/video_link_recognizer.dart) | `discuz7_adapter_test.dart` + 20 份真实 GBK Fixtures |

## 关键契约与边界
- 全程使用统一桌面 UA（`kDiscuzDesktopUserAgent`），避免 WAP 版丢失未插入正文的附件图；关闭原生自动解压并在 Isolate 中执行单次 Gzip 解压 + GBK 解码 + DOM 解析。
- 登录支持可选 `questionid` / `answer`，明文密码仅在内存求 UTF-8 MD5 提交，绝不落盘；Linux cookie 目录收紧至 `0700`、文件 `0600`。
- `VideoLinkRecognizer` 在 Isolate 内执行零额外网络请求的确定性识别，覆盖 Bilibili（BV/b23.tv）、YouTube（watch/youtu.be/shorts，自动派生 `hqdefault.jpg`）、抖音与直链视频。
- Buy & Sell 版块（`fid=6` 及其子版块）自动运行 `TradeSignalExtractor` 提取零 Token 价格/已出/包邮徽标。
- 20 份脱敏真实 GBK 样本的全部楼层均通过 `Content.validate()`、`ContentCodec` 往返及 `rawHtml` 重解析验证。
