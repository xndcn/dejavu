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
| 增速算法与旧热帖雷达兼容 | [`hot_radar_service.dart`](../../packages/ai_core/lib/src/hot_radar_service.dart) | `hot_radar_service_test.dart` |
| 历史每日简报兼容 | [`daily_digest_service.dart`](../../packages/ai_core/lib/src/daily_digest_service.dart) | `daily_digest_service_test.dart` |
| Drift AI 存储与用量账本 / CSV 导出 | [`ai_stores.dart`](../../packages/forum_store/lib/src/ai_stores.dart) | `packages/forum_store/test/ai_stores_test.dart` |

## 关键契约
- 所有流式与非流式调用支持 `LlmCancelToken`，取消时立即关闭底层 HTTP 连接并抛出 `LlmCancelledException`。
- 官方 `api.openai.com` 默认发送 `max_completion_tokens`；非官方端点默认 `max_tokens`，仅在精确 400 参数提示下安全单次切换并按实例缓存。
- 单帖分析支持 4 种结构化视角（`standard` / `debate` / `takeaways` / `trade`），通过「争议与正反方」显式保留少数派与反对意见，避免 AI 摘要陷入平庸共识偏差。
- `ThreadQaService` 严格受日/月 Token 预算约束、记入 `AiFeature.threadQa` 账本，并在超长帖超出单次上下文窗口时自动按预算安全截断保留首楼与高密度近期楼层，绝不静默丢错或超限崩溃。
- 错误日志与异常消息自动脱敏 API Key 与 `Bearer` 凭证。

## 个人情报与提示词

- [PromptRegistry](../../packages/ai_core/lib/src/prompt_registry.dart) 管理四种摘要、单帖追问与三种情报的编辑指令、变量和输出协议。完全接管使用自定义完整模板。最终文本的 SHA-256 前 12 位用于缓存判别。新账本分类与历史 `hotRadar/dailyDigest` 共存。
- [追问服务](../../packages/ai_core/lib/src/thread_qa_service.dart) 同次请求返回正文与三条互补问题。[流过滤器](../../packages/ai_core/lib/src/followup_stream_filter.dart) 保留可能属于分隔符的尾部，正文和引用映射随成功问答原子写入。续问沿用已有楼层编号，重问成功后替换所选轮次及其后续分支。「换一批」使用标题、摘要和最近两轮的限长摘录。零轮展示本地推荐问题。
- [昨日回顾](../../packages/ai_core/lib/src/daily_recap_service.dart) 依次整理阅读记录、按站点配置的情报范围同步回复与发表排序、双并发预窥六篇候选、流式写作。近两天使用 172800 秒，三至七天使用 604800 秒，更早的日期使用本地历史。足迹可关联旧摘要或[去引用摘录](../../packages/ai_core/lib/src/post_excerpt_builder.dart)。已读回复增量至少 5 条进入追更卡。跳过预窥保留已取得的摘录，停止整次生成则保留旧版。
- [关注雷达](../../packages/ai_core/lib/src/watchlist_radar_service.dart) 在本地按主题范围、关键词、分类和增速衰减分组匹配，按需生成关注主题简报。交易扩展可根据候选材料贡献比价指令。[社区专题](../../packages/ai_core/lib/src/topic_broadsheet_service.dart) 根据刊期时间范围选取至多 100 帖，用二级标题解析专题，保留有效引用。启用交易扩展且刊期有交易材料时生成独立市场切面。
- 新情报和追问共享[预算、取消与计量](../../packages/ai_core/lib/src/editorial_request.dart)。阶段百分比描述已完成工作，流式字数反映已收到的正文。[进度契约](../../packages/ai_core/lib/src/progress.dart) · [服务回归](../../packages/ai_core/test/thread_qa_service_test.dart)

- 情报与追问流遇到服务端 `finish_reason=length` 时先记录实际用量，再报告截断和可调整的输出上限。只有完整响应可替换刊物或会话。社区专题默认每个事件提炼 1–2 句话并引用代表帖，为市场切面预留篇幅。[流式请求](../../packages/ai_core/lib/src/editorial_request.dart) · [专题提示词](../../packages/ai_core/lib/src/prompt_registry.dart) · [截断保旧测试](../../packages/ai_core/test/thread_qa_service_test.dart)

- 模型端点拒绝密钥时返回可操作的中文错误。认证错误不回显端点原文；其他错误同时脱敏完整密钥、Bearer 和端点自行遮盖的密钥片段。[Provider](../../packages/ai_core/lib/src/openai_compatible_provider.dart) · [回归测试](../../packages/ai_core/test/openai_compatible_provider_test.dart)
- 动态追问列表在去重、字数校验前清理末尾楼层引用，保留句内有意义的楼层编号。读取旧会话时执行同一清理，历史问答保持原文。[追问解析](../../packages/ai_core/lib/src/followup_stream_filter.dart) · [持久化回归](../../packages/forum_store/test/intelligence_stores_test.dart)

## 调试追踪与提示词预览

[OpenAiCompatibleProvider](../../packages/ai_core/lib/src/openai_compatible_provider.dart) 可向 [LlmTraceObserver](../../packages/ai_core/lib/src/llm_trace.dart) 上报聊天、流、模型列表和连接测试。每次调用独立记录实际参数协商、首个非空文本块的延迟、文本块数、总耗时与用量；未收到首字时 TTFT 为空。输入输出逐项脱敏并各限 64 KiB。真实沙盒请求经过 [EditorialRequest](../../packages/ai_core/lib/src/editorial_request.dart) 的预算检查、取消与用量登记，以 debugProbe 分类。[传输与取消回归](../../packages/ai_core/test/openai_compatible_provider_test.dart)

[previewSummaryPrompt](../../packages/ai_core/lib/src/thread_summary_service.dart) 通过生产 PromptRegistry、PostCompressor 与单次请求消息构建器预览全帖重新生成，使用相同校准系数和分段预算。此方法没有模型、写库或账本依赖。[零 Token 回归](../../packages/ai_core/test/prompt_preview_test.dart)

## 输出长度与截断恢复

- [AI 预算配置](../../packages/ai_core/lib/src/stores.dart)默认单次最多输出 3200 Token。摘要提示词预览用同一默认值为输出预留空间。
- [单帖摘要](../../packages/ai_core/lib/src/thread_summary_service.dart)与[情报和追问请求](../../packages/ai_core/lib/src/editorial_request.dart)在模型返回 `length` 时登记本次用量（无回报时估算），抛出携带实际请求上限的 `LlmOutputLimitException`。单次、增量、分段与各层合并均在写入前终止。最终摘要可携带未保存的正文供当次预览，中间分段片段仅供内部计算。旧版正文、引用映射、覆盖楼层和会话保持完整。[摘要测试](../../packages/ai_core/test/thread_summary_service_test.dart) · [情报与追问测试](../../packages/ai_core/test/thread_qa_service_test.dart)
- [推荐追问刷新](../../packages/ai_core/lib/src/thread_qa_service.dart)使用独立的短问题指令，要求只返回三行、每问最多 16 字，专用额度为 150 Token，仍受全局单次上限约束。截断时保留原推荐并允许手动重试。

[BoardAiExtension](../../packages/ai_core/lib/src/board_intelligence.dart)贡献视角、建议问题、候选证据与专题栏目，使用宿主已有的请求、取消与预算流程。[交易扩展](../../packages/ai_core/lib/src/trade_intelligence.dart)仅为交易材料添加行情指令，跨帖比较至少需要两篇交易来源。旧视角 trade 和提示词键 summaryTrade 沿用原持久化标识，摘要模板按稳定键解析。回顾统计按原始版块 ID 计数，历史刊物可直接阅读。

[扩展视角](../../packages/ai_core/lib/src/board_intelligence.dart)随扩展的提示词定义声明稳定的视角 ID。宿主由同一份声明生成版块可选视角、工坊条目、预览和实际请求。重复的扩展 ID、提示词键或视角 ID 在注册时报告。关闭扩展后仍可解析已安装视角的归档标签。[摄影扩展端到端测试](../../packages/forum_store/test/extension_summary_test.dart)

[候选同步](../../packages/ai_core/lib/src/intelligence_source.dart)与[离线取材](../../apps/dejavu/lib/features/ai_studio/forum_intelligence_source.dart)使用同一份精确版块 ID。昨日回顾与社区专题使用站点配置的取材版块，未配置时选默认入口。关注雷达取启用订阅范围的并集，再与当前筛选取交集；单选子版会直接请求该子版。日报按每篇材料的实际版块分栏。
