# AI 核心引擎（`ai_core`）

> 状态：M2 全部已实现（M2.1–M2.5）  
> 核对日期：2026-11-26  
> 上游设计：[`docs/architecture.md`](../architecture.md) 第 7 节

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| `LlmProvider` 契约、取消令牌与预设 | [`llm_provider.dart`](../../packages/ai_core/lib/src/llm_provider.dart) | `packages/ai_core/test/openai_compatible_provider_test.dart` |
| OpenAI 兼容协议与参数协商 | [`openai_compatible_provider.dart`](../../packages/ai_core/lib/src/openai_compatible_provider.dart) | `openai_compatible_provider_test.dart` |
| 存储与账本抽象契约 | [`stores.dart`](../../packages/ai_core/lib/src/stores.dart) | `thread_summary_service_test.dart` |
| 无损压缩与 CJK Token 估算 | [`post_compressor.dart`](../../packages/ai_core/lib/src/post_compressor.dart)、[`token_estimator.dart`](../../packages/ai_core/lib/src/token_estimator.dart) | `thread_summary_service_test.dart`（含真实 34 楼样本） |
| 单帖总结（流式/增量/分段/双视角） | [`thread_summary_service.dart`](../../packages/ai_core/lib/src/thread_summary_service.dart) | `thread_summary_service_test.dart` |
| 两阶段热帖雷达（零 Token 增速 + LLM 聚类） | [`hot_radar_service.dart`](../../packages/ai_core/lib/src/hot_radar_service.dart) | `hot_radar_service_test.dart` |
| 每日精装简报（`[T#]` 可点击头条） | [`daily_digest_service.dart`](../../packages/ai_core/lib/src/daily_digest_service.dart) | `daily_digest_service_test.dart` |
| Drift AI 存储与用量账本 / CSV 导出 | [`ai_stores.dart`](../../packages/forum_store/lib/src/ai_stores.dart) | `packages/forum_store/test/ai_stores_test.dart` |

## 关键契约
- 所有流式与非流式调用支持 `LlmCancelToken`，取消时立即关闭底层 HTTP 连接并抛出 `LlmCancelledException`。
- 官方 `api.openai.com` 默认发送 `max_completion_tokens`；非官方端点默认 `max_tokens`，仅在精确 400 参数提示下安全单次切换并按实例缓存。
- 错误日志与异常消息自动脱敏 API Key 与 `Bearer` 凭证。
