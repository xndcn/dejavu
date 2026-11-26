# AI 核心引擎（`ai_core`）

> 状态：M2 & v3.0 AI-Native 升级（4 视角分析 + 追问本帖 Grounded Q&A）已规格化并实现  
> 核对日期：2026-11-27  
> 上游设计：[`docs/architecture.md`](../architecture.md) 第 7 节、[`docs/interaction-spec.md`](../interaction-spec.md)

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| `LlmProvider` 契约、取消令牌与预设 | [`llm_provider.dart`](../../packages/ai_core/lib/src/llm_provider.dart) | `packages/ai_core/test/openai_compatible_provider_test.dart` |
| OpenAI 兼容协议与参数协商 | [`openai_compatible_provider.dart`](../../packages/ai_core/lib/src/openai_compatible_provider.dart) | `openai_compatible_provider_test.dart` |
| 存储与账本抽象契约（4 种 `SummaryMode`、含 `threadQa` 的 `AiFeature`） | [`stores.dart`](../../packages/ai_core/lib/src/stores.dart) | `thread_summary_service_test.dart` |
| 无损压缩与 CJK Token 估算 | [`post_compressor.dart`](../../packages/ai_core/lib/src/post_compressor.dart)、[`token_estimator.dart`](../../packages/ai_core/lib/src/token_estimator.dart) | `thread_summary_service_test.dart`（含真实 34 楼样本） |
| 单帖总结（流式/增量/分段/4 大分析视角：综合脉络、争议与正反方、干货清单、买卖验机估价） | [`thread_summary_service.dart`](../../packages/ai_core/lib/src/thread_summary_service.dart) | `thread_summary_service_test.dart` |
| 追问本帖（`ThreadQaService`：多轮上下文、预算护栏、流式带 `[n]` 来源锚点回答与语境推荐问题） | [`thread_qa_service.dart`](../../packages/ai_core/lib/src/thread_qa_service.dart) | `packages/ai_core/test/thread_qa_service_test.dart` |
| 两阶段热帖雷达（零 Token 增速 + LLM 聚类） | [`hot_radar_service.dart`](../../packages/ai_core/lib/src/hot_radar_service.dart) | `hot_radar_service_test.dart` |
| 每日精装简报（`[T#]` 可点击头条） | [`daily_digest_service.dart`](../../packages/ai_core/lib/src/daily_digest_service.dart) | `daily_digest_service_test.dart` |
| Drift AI 存储与用量账本 / CSV 导出 | [`ai_stores.dart`](../../packages/forum_store/lib/src/ai_stores.dart) | `packages/forum_store/test/ai_stores_test.dart` |

## 关键契约
- 所有流式与非流式调用支持 `LlmCancelToken`，取消时立即关闭底层 HTTP 连接并抛出 `LlmCancelledException`。
- 官方 `api.openai.com` 默认发送 `max_completion_tokens`；非官方端点默认 `max_tokens`，仅在精确 400 参数提示下安全单次切换并按实例缓存。
- 单帖分析支持 4 种结构化视角（`standard` / `debate` / `takeaways` / `trade`），通过「争议与正反方」显式保留少数派与反对意见，避免 AI 摘要陷入平庸共识偏差。
- `ThreadQaService` 严格受日/月 Token 预算约束、记入 `AiFeature.threadQa` 账本，并在超长帖超出单次上下文窗口时自动按预算安全截断保留首楼与高密度近期楼层，绝不静默丢错或超限崩溃。
- 错误日志与异常消息自动脱敏 API Key 与 `Bearer` 凭证。
