# AI 核心引擎（`ai_core`）

> 状态：M2 & v3.0 & v5.1 统一 AI-Native 情报研究内核（两阶段粗筛-精写日报漏斗 + Run 级全链路调试追踪）已规格化并实现  
> 核对日期：2026-12-09
> 上游设计：[`docs/architecture.md`](../architecture.md) 第 7 节、[`docs/interaction-spec.md`](../interaction-spec.md)

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| `LlmProvider` 契约、取消令牌与预设 | [`llm_provider.dart`](../../packages/ai_core/lib/src/llm_provider.dart) | `packages/ai_core/test/openai_compatible_provider_test.dart` |
| OpenAI 兼容协议与参数协商 | [`openai_compatible_provider.dart`](../../packages/ai_core/lib/src/openai_compatible_provider.dart) | `openai_compatible_provider_test.dart` |
| 存储与账本抽象契约（4 种 `SummaryMode`、含 `threadQa` / `memberProfile` 的 `AiFeature`） | [`stores.dart`](../../packages/ai_core/lib/src/stores.dart) | `thread_summary_service_test.dart`、`forum_research_agent_test.dart` |
| 无损压缩与 CJK Token 估算 | [`post_compressor.dart`](../../packages/ai_core/lib/src/post_compressor.dart)、[`token_estimator.dart`](../../packages/ai_core/lib/src/token_estimator.dart) | `thread_summary_service_test.dart`（含真实 34 楼样本） |
| 单帖总结（流式/增量/分段/4 大分析视角：综合脉络、争议与正反方、干货清单、买卖验机估价） | [`thread_summary_service.dart`](../../packages/ai_core/lib/src/thread_summary_service.dart) | `thread_summary_service_test.dart` |
| 追问本帖（`ThreadQaService`：多轮上下文、预算护栏、流式带 `[n]` 来源锚点回答与语境推荐问题） | [`thread_qa_service.dart`](../../packages/ai_core/lib/src/thread_qa_service.dart) | `packages/ai_core/test/thread_qa_service_test.dart` |
| 增速算法与旧热帖雷达兼容 | [`hot_radar_service.dart`](../../packages/ai_core/lib/src/hot_radar_service.dart) | `hot_radar_service_test.dart` |
| 历史每日简报兼容 | [`daily_digest_service.dart`](../../packages/ai_core/lib/src/daily_digest_service.dart) | `daily_digest_service_test.dart` |
| Drift AI 存储与用量账本 / CSV 导出 | [`ai_stores.dart`](../../packages/forum_store/lib/src/ai_stores.dart) | `packages/forum_store/test/ai_stores_test.dart` |
| 纯 Dart AI 用量统计聚合引擎（`UsageAnalyticsAggregator` / `UsageAnalyticsSnapshot`：今日/近 7 天/本月分桶、14 日堆叠序列、Prompt Cache 命中率与估值节省、按功能与按模型分组） | [`usage_analytics.dart`](../../packages/ai_core/lib/src/usage_analytics.dart) | `packages/ai_core/test/usage_analytics_test.dart` |
| 统一 AI-Native 情报研究引擎与活档案模型（`ForumResearchAgent`、`LivingArtifact`、今日多期独立轨迹增量、历史日条件个人回顾、深度专题与持续追踪刷新、成员档案 AI 人物画像与多轮追问、档案/全站追问、Obsidian Markdown 导出） | [`forum_research_agent.dart`](../../packages/ai_core/lib/src/forum_research_agent.dart)、[`living_artifact.dart`](../../packages/ai_core/lib/src/living_artifact.dart) | `packages/ai_core/test/forum_research_agent_test.dart` |
| 外部 AI 接力打包与剪贴板回流识别（`ExternalHandoffBuilder` / `ExternalReplyDetector` / `normalizeFloorCitations`：10,000 字自动双轨分流、单帖/单楼打包、15 分钟窗口识别与 `[#n]`/`#n`/`n楼`/`第n楼` 归一化为 `[n]`） | [`external_handoff.dart`](../../packages/ai_core/lib/src/external_handoff.dart) | `packages/ai_core/test/external_handoff_test.dart` |

## 关键契约
- 所有流式与非流式调用支持 `LlmCancelToken`，取消时立即关闭底层 HTTP 连接并抛出 `LlmCancelledException`。
- 官方 `api.openai.com` 默认发送 `max_completion_tokens`；非官方端点默认 `max_tokens`，仅在精确 400 参数提示下安全单次切换并按实例缓存。
- 单帖分析支持 4 种结构化视角（`standard` / `debate` / `takeaways` / `trade`），通过「争议与正反方」显式保留少数派与反对意见，避免 AI 摘要陷入平庸共识偏差。
- `ThreadQaService` 严格受日/月 Token 预算约束、记入 `AiFeature.threadQa` 账本，并在超长帖超出单次上下文窗口时自动按预算安全截断保留首楼与高密度近期楼层，绝不静默丢错或超限崩溃。
- 错误日志与异常消息自动脱敏 API Key 与 `Bearer` 凭证。

## 个人情报与提示词

- [PromptRegistry](../../packages/ai_core/lib/src/prompt_registry.dart) 按六类功能域（`单帖工作室`、`AI 情报局`、`工具与联网`、`版块扩展`、`内部控制语`、`工具 Schema`）统一管理全部 41 项生产提示词与工具契约（开启交易扩展时；关闭为 38 项）：包含四种单帖摘要视角、单帖追问、`推荐追问刷新`（`threadQaFollowups`）、`单楼快捷解读`（`floorExplainQuestion`）、六大统一活档案场景提示词（`dailyDelta` / `dailyTriage` / `dailyPersonalRecap` / `dossierResearch` / `dossierRefresh` / `forumGlobalQa`）与旧版三种情报兼容提示词、`单帖联网策略`、`情报联网策略`、交易扩展补充与市场切面、7 项内部控制语，以及全部 14 个工具定义与 JSON Schema（涵盖 11 组正交原子工具：`get_board_delta`（支持真实总数 + 紧凑索引编码 + `bucket`/`offset`/`limit` 分页钻取） / `search_forum_remote` / `read_thread_delta` / 跨帖 `read_thread_floors`（支持 `page`/`op_only`/`last`/`highlights`） / 跨帖 `search_thread_floors` / `search_local_memory` / `get_author_threads` / `get_reading_footprint` / `search_forum_cache` / `list_board_threads` & `peek_thread` / `get_thread_links` & `web_search` & `fetch_url`）。支持未声明占位符校验、工具 JSON Schema 语法与结构校验及按定义控制风险提醒与完整覆写。`AiFeature` 扩展 `dailyChronicle` / `livingDossier` / `forumGlobalQa`，并保留旧枚举值反序列化兼容保障历史 `llm_usage_log` 不断裂。
- **AI 日报两阶段粗筛-精写漏斗（Plan B，[forum_research_agent.dart](../../packages/ai_core/lib/src/forum_research_agent.dart)）**：
  - **Stage 0（零 Token 高召回扫描）**：`ForumAgentContext.getBoardDelta` 覆盖全部 `catalog.intelligenceBoardIds`（双并发礼貌同步 `dateline` + `replies` + `lastpost` 第 1 页，单版失败退化本地缓存），携带 `prevMaxTid` 与当日已报 `replyCount` 过滤置顶、拆清真·新帖、跨期去重并构建全量候选目录；无新增或异动时直接短路零 Token 诚实说明。
  - **Stage 1（语义粗筛 Triage，100% 标题覆盖）**：用高密度紧凑目录（`formatCompactDeltaLine`，~20–25 tok/帖）按版块分片（超过 150 帖自动分片并行）调用 `dailyTriage` 输出精选 Top 15–25、深读目标 Top 5–8 与聚类建议（含 0 回复高价值新帖），JSON 异常自动降级本地确定性评分。
  - **Stage 2（精准深读 + 主编成稿）**：将精选清单与聚类注入主编 Agent（`dailyDelta`）按需调用 `read_thread_delta`/`read_thread_floors`/`search_local_memory` 核实后流式成稿，持久化 `watermarkMaxTid`、`payload.sources.replyCount` 与全量零 Token `TimelineDeltaEntry.scannedCatalog`（含 `featured` 标记）及 `runId`。
- [追问服务](../../packages/ai_core/lib/src/thread_qa_service.dart)与[单帖总结](../../packages/ai_core/lib/src/thread_summary_service.dart)共享 [followupProtocolSuffix](../../packages/ai_core/lib/src/prompt_registry.dart)（`<!--DEJAVU_FOLLOWUPS-->`）同流尾标协议：在单次请求中同时返回正文与 3 条帖内可查的互补追问（超长帖 Map-Reduce 仅在终稿合并阶段注入，中间分段与中间合并自动剥离以节省 Token）。[流过滤器](../../packages/ai_core/lib/src/followup_stream_filter.dart) 实时隐藏分隔符及其后内容（发生溢出回退分段时重置过滤器），正文、引用映射与规范化追问随成功摘要/问答原子写入；模型漏写尾标或读取老缓存时静默降级为版块默认问题。续问沿用已有楼层编号，重问成功后替换所选轮次及其后续分支。「换一批」使用标题、摘要和最近两轮的限长摘录。零轮优先复用当前总结生成的 3 条专属追问，缺省再退回本地版块推荐问题。
- [昨日回顾](../../packages/ai_core/lib/src/daily_recap_service.dart) 依次整理阅读记录、按站点配置的情报范围同步回复与发表排序、双并发预窥六篇候选、流式写作。近两天使用 172800 秒，三至七天使用 604800 秒，更早的日期使用本地历史。足迹可关联旧摘要或[去引用摘录](../../packages/ai_core/lib/src/post_excerpt_builder.dart)。已读回复增量至少 5 条进入追更卡。跳过预窥保留已取得的摘录，停止整次生成则保留旧版。
- [关注雷达](../../packages/ai_core/lib/src/watchlist_radar_service.dart) 在本地按主题范围、关键词、分类和增速衰减分组匹配，按需生成关注主题简报。交易扩展可根据候选材料贡献比价指令。[社区专题](../../packages/ai_core/lib/src/topic_broadsheet_service.dart) 根据刊期时间范围选取至多 100 帖，用二级标题解析专题，保留有效引用。启用交易扩展且刊期有交易材料时生成独立市场切面。
- 新情报和追问共享[预算、取消与计量](../../packages/ai_core/lib/src/editorial_request.dart)。阶段百分比描述已完成工作，流式字数反映已收到的正文。[进度契约](../../packages/ai_core/lib/src/progress.dart) · [服务回归](../../packages/ai_core/test/thread_qa_service_test.dart)

- 情报与追问流遇到服务端 `finish_reason=length` 时先记录实际用量，再报告截断和可调整的输出上限。只有完整响应可替换刊物或会话。社区专题默认每个事件提炼 1–2 句话并引用代表帖，为市场切面预留篇幅。[流式请求](../../packages/ai_core/lib/src/editorial_request.dart) · [专题提示词](../../packages/ai_core/lib/src/prompt_registry.dart) · [截断保旧测试](../../packages/ai_core/test/thread_qa_service_test.dart)

- 模型端点拒绝密钥时返回可操作的中文错误。认证错误不回显端点原文；其他错误同时脱敏完整密钥、Bearer 和端点自行遮盖的密钥片段。[Provider](../../packages/ai_core/lib/src/openai_compatible_provider.dart) · [回归测试](../../packages/ai_core/test/openai_compatible_provider_test.dart)
- 动态追问列表在去重、字数校验前清理末尾楼层引用，保留句内有意义的楼层编号。读取旧会话时执行同一清理，历史问答保持原文。[追问解析](../../packages/ai_core/lib/src/followup_stream_filter.dart) · [持久化回归](../../packages/forum_store/test/intelligence_stores_test.dart)

## 调试追踪与提示词预览

[OpenAiCompatibleProvider](../../packages/ai_core/lib/src/openai_compatible_provider.dart) 与 [GenkitAgentRunner](../../packages/ai_core/lib/src/genkit_agent.dart) 通过 [LlmTraceObserver](../../packages/ai_core/lib/src/llm_trace.dart) / [AiRunTraceObserver](../../packages/ai_core/lib/src/llm_trace.dart) 分别上报单次 LLM 请求（`LlmTraceEvent`）与按 `runId` 聚合的完整运行链路（`AiRunTrace` + 有序 `AiTraceSpan`：`stage` / `llmTurn` / `toolCall`）。`LlmTraceEvent` 新增 `runId`、`stageLabel`、`protocol`、`reasoningPreview`（完整捕获 Responses `ReasoningItem` 与 Chat `reasoning_content`）、结构化 `toolCalls` 与按条独立脱敏限长的 `structuredMessages`（绝不腰斩 JSON 帧）。`ForumResearchAgent.runDailyDelta` 使 Stage 0 / Stage 1 / Stage 2 共享同一父 `runId`。所有输入、输出、工具参数与错误信息均经 `DiagnosticText.redact` 脱敏且有界裁剪。[传输与取消回归](../../packages/ai_core/test/openai_compatible_provider_test.dart) · [Run Trace 回归](../../packages/ai_core/test/forum_research_agent_test.dart)

[previewSummaryPrompt](../../packages/ai_core/lib/src/thread_summary_service.dart) 通过生产 PromptRegistry、PostCompressor 与单次请求消息构建器预览全帖重新生成，使用相同校准系数和分段预算。此方法没有模型、写库或账本依赖。[零 Token 回归](../../packages/ai_core/test/prompt_preview_test.dart)

## 输出长度与截断恢复

- [AI 预算配置](../../packages/ai_core/lib/src/stores.dart)默认单次最多输出 3200 Token。摘要提示词预览、日报 Stage 1 语义粗筛与热帖聚类均遵循用户配置的 `budget.maxOutputTokens`（严禁硬编码低于用户配置的 900/1200 等上限导致思考模型推理 Token 截断）。
- [单帖摘要](../../packages/ai_core/lib/src/thread_summary_service.dart)与[情报和追问请求](../../packages/ai_core/lib/src/editorial_request.dart)在模型返回 `length` 时登记本次用量（无回报时估算），抛出携带实际请求上限的 `LlmOutputLimitException`。单次、增量、分段与各层合并均在写入前终止。最终摘要可携带未保存的正文供当次预览，中间分段片段仅供内部计算。旧版正文、引用映射、覆盖楼层和会话保持完整。[摘要测试](../../packages/ai_core/test/thread_summary_service_test.dart) · [情报与追问测试](../../packages/ai_core/test/thread_qa_service_test.dart)
- [推荐追问刷新](../../packages/ai_core/lib/src/thread_qa_service.dart)从 [PromptRegistry](../../packages/ai_core/lib/src/prompt_registry.dart) 解析 `threadQaFollowups` 模板与格式保护（只返回三行、每问最多 16 字），专用额度为 150 Token，仍受全局单次上限约束；当全局设置了显式推理强度时，编排器自动以 `LlmReasoningEffort.none` 发起刷新以防思考 Token 耗尽专用额度。截断时保留原推荐并允许手动重试。

[BoardAiExtension](../../packages/ai_core/lib/src/board_intelligence.dart)贡献视角、建议问题、候选证据与专题栏目，使用宿主已有的请求、取消与预算流程。[交易扩展](../../packages/ai_core/lib/src/trade_intelligence.dart)仅为交易材料添加行情指令，跨帖比较至少需要两篇交易来源。旧视角 trade 和提示词键 summaryTrade 沿用原持久化标识，摘要模板按稳定键解析。回顾统计按原始版块 ID 计数，历史刊物可直接阅读。

[扩展视角](../../packages/ai_core/lib/src/board_intelligence.dart)随扩展的提示词定义声明稳定的视角 ID。宿主由同一份声明生成版块可选视角、工坊条目、预览和实际请求。重复的扩展 ID、提示词键或视角 ID 在注册时报告。关闭扩展后仍可解析已安装视角的归档标签。[摄影扩展端到端测试](../../packages/forum_store/test/extension_summary_test.dart)

[候选同步](../../packages/ai_core/lib/src/intelligence_source.dart)与[离线取材](../../apps/dejavu/lib/features/ai_studio/forum_intelligence_source.dart)使用同一份精确版块 ID。昨日回顾与社区专题使用站点配置的取材版块，未配置时选默认入口。关注雷达取启用订阅范围的并集，再与当前筛选取交集；单选子版会直接请求该子版。日报按每篇材料的实际版块分栏。

## Genkit Agent 编排与端侧混合双擎联网（v4.0）

| 行为 | 源码 | 验证 |
|---|---|---|
| Genkit 核心编排、逐轮用量累计与预算守卫中间件、Live Step Ledger 遥测中间件、400 工具不支持自动平滑降级 | [`genkit_agent.dart`](../../packages/ai_core/lib/src/genkit_agent.dart)、[`step_ledger.dart`](../../packages/ai_core/lib/src/step_ledger.dart) | `packages/ai_core/test/genkit_agent_and_tools_test.dart` |
| 自研 `OpenAiCompatibleProvider` Genkit `Model` 适配（流式/非流式 Tool Calling、DeepSeek `reasoning_content` 重放、毫秒级合作取消、Tier 1 原生联网透传与引用抽取） | [`openai_compatible_provider.dart`](../../packages/ai_core/lib/src/openai_compatible_provider.dart)、[`web_search_policy.dart`](../../packages/ai_core/lib/src/web_search_policy.dart) | `packages/ai_core/test/genkit_agent_and_tools_test.dart` |
| 11 组正交纯 Dart Agent 工具（14 个注册工具，覆盖 `get_board_delta` / `search_forum_remote`（单轮上限 3 次 + 冷却退化） / `read_thread_delta` / 跨帖 `read_thread_floors` & `search_thread_floors` / `search_local_memory` / `get_author_threads` / `get_reading_footprint` / `search_forum_cache` / `list_board_threads` / `peek_thread` / `get_thread_links` / `web_search` / `fetch_url`）与证据表 | [`agent_tools.dart`](../../packages/ai_core/lib/src/agent_tools.dart)、[`citations.dart`](../../packages/ai_core/lib/src/citations.dart) | `packages/ai_core/test/genkit_agent_and_tools_test.dart`、`packages/ai_core/test/forum_research_agent_test.dart` |
| 端侧免 Key 检索瀑布流（SearXNG → Bing → DuckDuckGo Lite → Wikipedia）与 SSRF 安全外链直读（本地 Readability / GBK 自动解码 / GitHub API 快路径 / 默认关闭的可选 `r.jina.ai`） | [`web_tools.dart`](../../packages/ai_core/lib/src/web_tools.dart) | `packages/ai_core/test/genkit_agent_and_tools_test.dart` |

- `packages/ai_core` 引入 `genkit: ^1.0.3`（纯 Dart `package:genkit/lite.dart`，不启动服务端反射服务）与 `schemantic: ^1.0.0`，不引入 `genkit_openai` 或 `genkit_google_genai`，继续基于 `openai_dart: ^13.0.0` 自研适配器。
- **双协议与推理强度协商（`LlmApiMode` × `LlmReasoningEffort` × `LlmResolvedProtocol`）**：[OpenAiCompatibleProvider](../../packages/ai_core/lib/src/openai_compatible_provider.dart) 同时支持 `/v1/responses` 与 `/v1/chat/completions`（含流式/非流式 Function Tools、Reasoning Item 多轮重放、原生 `web_search` 引用及 `incomplete/max_output_tokens` 截断检测）。默认 `LlmApiMode.auto` 采用 **Responses 优先自动瀑布流**：未命中缓存时优先尝试 `/v1/responses`，若网关不支持（404/405/501/422、非溢出 400 或非 Responses 响应体）则透明回落至 `/v1/chat/completions`；若 Chat Completions 遇到 `Function tools with reasoning_effort` 冲突，则在无法走 `/v1/responses` 时平滑降级至 `reasoning_effort: 'none'`；非推理模型拒绝 `reasoning_effort` 时自动省略该字段重试（401/429/上下文溢出绝不降级）。`LlmReasoningEffort`（[`llm_provider.dart`](../../packages/ai_core/lib/src/llm_provider.dart)）内置五档意图导向元数据（`默认` / `极速` / `轻思` / `均衡` / `深度`）供全站复用，并支持单次任务按需覆写而不影响全局设置；当显式指定非 `auto` 档位时，[`AiStepLedgerSnapshot.buildReceiptSummary`](../../packages/ai_core/lib/src/step_ledger.dart) 自动附带 `思考：<档位>` 轨迹收据（零数据库迁移）。协商结果按归一化 `(baseUrl, model)` 键持久化至 `SharedPreferences`（`llmNegotiatedProtocols`，14 天 TTL、最多 32 条）供冷启动直接复用；点击「测试连接」在自动模式下清除当前模型缓存并主动重新探测。DeepSeek 预设 `baseUrl` 对齐官方 `https://api.deepseek.com/v1`。
- 多轮 Tool Calling 通过 `BudgetAndUsageMiddleware.model()` 钩子逐轮检查预算并累加 `promptTokens` / `completionTokens` / `cachedTokens`，避免仅记录最后一轮用量。
- 联网策略支持 `auto`（原生优先，端侧免 Key 兜底）/ `clientOnly`（仅端侧免 Key）/ `off`。Tier 1 仅向 DashScope、OpenAI、OpenRouter、Perplexity、xAI 透传原生联网参数；DeepSeek、Ollama 及未知自定义端点绝不发送非标字段，直接走 Tier 2。
- **联网证据优先级、Responses 原生遥测与协议级回退**：
  - `buildAgentToolSystemPrompt`（[`web_search_policy.dart`](../../packages/ai_core/lib/src/web_search_policy.dart)）在 `webSearchEnabled == true` 时显式建立双轨证据优先级（优先本帖 `[n]` / 关联帖 `[T#]`；本帖未提及、信息过时或用户要求核实帖外事实时自动放宽“严格依据本帖”限制，主动联网核实并区分「帖内信息」与「联网核实结果」），同时按原生/端侧模式区分引用语法（原生要求附带 Markdown 来源链接且禁止编造未返回的 `[W#]`，端侧要求使用工具返回的 `[W#]`）。
  - OpenAI Responses 原生 `web_search` 默认附带 `user_location: {country: 'CN'}` 与 `include: ['web_search_call.action.sources']`，并在流式与非流式路径中消费 `ResponseWebSearchCallInProgressEvent` / `Searching` / `Completed` 及 `WebSearchCallOutputItem`（检索关键词、查阅来源域名、打开网页 URL），实时写入 `AiStepLedgerController`、`auditSummary`（计入「实时联网检索」）与 Debug Trace。
  - `GenkitCapableProvider.supportsNativeWebSearchFor` 检查实际生效协议：OpenAI 在 `Chat Completions` 模式下对非 `*-search-preview` 模型自动返回 `false`，避免发送不支持的 `web_search_options`（HTTP 400）并保留端侧 `web_search` 函数工具兜底。
- **Agent 工具契约、标识符解析与可恢复错误（防空返与幻觉 ID）**：
  - 情报局材料（[`numberedSources`](../../packages/ai_core/lib/src/intelligence_source.dart)）显式附带真实 `thread_id` 与 `board_id`；`DailyRecapService`、`TopicBroadsheetService` 与 `WatchlistRadarService` 通过 `registerEditionSources` 预登记材料 `[T#]` 映射表给 `DejavuAgentToolset`，确保模型传入真实 `thread_id` 或 `[T#]` 别名都能精确解析并复用原 `[T#]` 编号，不触发 404 或序号错位。
  - `BoardCatalog.resolveBoardId`（[`board_catalog.dart`](../../packages/forum_core/lib/src/board_catalog.dart)）与 `DejavuAgentToolset`（[`agent_tools.dart`](../../packages/ai_core/lib/src/agent_tools.dart)）统一将版块名/副标题/前缀（如 `Discovery`、`Buy & Sell`、`fid=6`）解析为规范数字 `board_id`，并在工具 Schema 中动态列出当前站点可用版块及使用边界；无效参数、空正文或远端拉取失败统一返回 `ok: false` 与可操作中文 `error`（不注册空引用、不虚增审计摘要计数），`StepLedgerMiddleware` 将其标记为 `failed`。
  - `DailyRecapService` 在输入材料头部明确标注 `回顾目标日期：$dateKey` 且已完整提供该日足迹，避免模型对「昨日」二次减一天重复调用 `get_reading_footprint`。
- Tier 2 端侧免 Key 检索瀑布流单源超时 `4s`，遇 HTTP 403/429 或人机验证立即短路切换下一源（严禁绕过反爬/CAPTCHA），单轮会话 `web_search` 上限 3 次调用、单次上限 5 条摘要。
- Tier 3 `fetch_url` 仅允许 `http/https`，严格拦截 IPv4/IPv6 回环、内网、链路本地与 ULA 地址（SSRF 防护），响应限流 `1.5 MiB`，自动识别 UTF-8/GBK 并截断 ≤ `3500` 字；`r.jina.ai` 默认关闭，仅在用户显式授权且本地正文提取过短时启用。

## 外部 AI 接力与自动贴回归档（C1-B + C1-C）

- [ExternalHandoffBuilder](../../packages/ai_core/lib/src/external_handoff.dart) 复用 `PostCompressor` 与 `PromptRegistry` 为**单帖总结**（全视角含版块扩展）与**单楼解读**（聚焦楼层 + OP + 引用楼 + 相邻楼）打包结构化 Prompt，并自动剥离内部 `<!--DEJAVU_FOLLOWUPS-->` 协议尾标。按 `kExternalHandoffTextCharLimit = 10000` 字自动分流：`≤ 10,000` 字走 `inlineText` 并整包写入剪贴板双保险；`> 10,000` 字自动转 `markdownFile`（带非法字符清洗的安全 `.md` 文件名），同时将简短分析指令写入剪贴板以防目标 App 接附件时忽略 `EXTRA_TEXT`。
- [ExternalReplyDetector](../../packages/ai_core/lib/src/external_handoff.dart) 仅在 15 分钟活跃窗口（`kExternalHandoffWindow`）内匹配剪贴板新内容，自动拦截过期、空文本、与外发 `outboundHash` 相同、过短（单帖 `< 60` 字 / 单楼 `< 40` 字）、纯 URL 及无句读单行片段；`normalizeFloorCitations` 跳过围栏代码块、行内代码与 URL，将合法楼层号的 `[#n]`、`#n`、`n楼`、`第n楼` 归一化为 `[n]` 原生芯片语法。
- `SummaryStore` 补充 `delete(siteId, threadId)`（[stores.dart](../../packages/ai_core/lib/src/stores.dart)、[ai_stores.dart](../../packages/forum_store/lib/src/ai_stores.dart)），零表结构迁移，用于自动直入归档后的 `[撤销]` 回滚；外部归档记录以 `model = '外部归档 · <App>'`（或 `'外部归档'`）与 `auditSummary = '来自外部 AI 归档'` 落盘，不计入 Token 用量账本。

## 成员档案 AI 人物画像（Stage 0 预注入与 `[P#]` 跨帖原话溯源）

- [AiFeature](../../packages/ai_core/lib/src/stores.dart) 新增 `memberProfile`；[LivingArtifactKind](../../packages/ai_core/lib/src/living_artifact.dart) 新增 `memberProfile`（ID 规则 `LivingArtifact.memberProfileId(userId) => 'member:$userId'`），`LivingArtifactPayload` 零迁移扩展 `portraitOneLiner` 与 `portraitTags`，`watermarkMs` 记录生成时的 `latestCachedPostAtMs` 供增量提示。
- [AiCitationCollector](../../packages/ai_core/lib/src/citations.dart) 新增 `registerMemberPost`：按 `postId` 幂等分配稳定自增键 `P1`、`P2`…，存储 `AiCitationKind.floor`、`postId`、`threadId`、`#$floor · $threadTitle` 与引文+正文摘录。
- [DejavuAgentToolset](../../packages/ai_core/lib/src/agent_tools.dart) 新增 3 个纯 Dart 正交成员工具（全部注册至 `allTools()`、`forIntelligence()`、`forThreadQa()` 与 `forMemberProfile()`，总计 17 个工具；[PromptRegistry](../../packages/ai_core/lib/src/prompt_registry.dart) 新增 `memberProfile`、`memberProfileQa` 及 3 项工具 Schema，总计 46 项 / 关交易扩展 43 项）：
  - `get_user_activity_stats(user_id)`、`get_user_cached_posts(user_id, role?, board_id?, sort?, limit?, offset?, include_quotes?)`、`search_user_cached_posts(user_id, query, board_id?, role?, limit?)`。
- [ForumResearchAgent.runMemberProfile](../../packages/ai_core/lib/src/forum_research_agent.dart) 采用 Stage 0 零 Token 预注入（读取 `space.php` 缓存资料 + 本地行为统计 + 预抽样 15 条 `diverse` 跨帖代表发言并登记 `[P1]..[P15]`）；本地 0 条且远端无主题时短路零 Token 诚实披露；稀疏样本引导补调 `get_author_threads` + `peek_thread`；遵循报刊结构（`> **一句话侧写**：` + 维度二级标题 + `## 样本边界说明`）与 `<!--DEJAVU_FOLLOWUPS-->` 同流尾标协议，严格执行隐私红线（禁止猜测真实身份、住址、收入、心理诊断与 MBTI/星座标签）。`runMemberProfileQa` 复用 `qaTurns` 实现多轮带 `[P#]` 溯源追问，失败或取消完整保留既有画像与会话。[回归测试](../../packages/ai_core/test/forum_research_agent_test.dart)

## Agent VFS、只读 SQL 语义层与虚拟 Shell（Phase 1 实验与评测）

- 详规见 [`docs/specs/agent-vfs.md`](agent-vfs.md)。`packages/ai_core/lib/src/vfs/` 新增纯 Dart [VirtualShell](../../packages/ai_core/lib/src/vfs/virtual_shell.dart)、[ForumVfs](../../packages/ai_core/lib/src/vfs/forum_vfs.dart)、5 工具正交工具集 [DejavuVfsToolset](../../packages/ai_core/lib/src/vfs/vfs_toolset.dart)（`sql`、`sh`、`forum_sync`、`web_search`、`fetch_url`）与 16 题离线对照评测引擎 [vfs_benchmark.dart](../../packages/ai_core/lib/src/vfs/vfs_benchmark.dart)。
- [PromptRegistry](../../packages/ai_core/lib/src/prompt_registry.dart) 新增 `agentVfsToolGuide` 与 `toolSql` / `toolSh` / `toolForumSync` 4 项（总计 50 项 / 关交易扩展 47 项）；[composeFullSystemPromptPreview](../../packages/ai_core/lib/src/web_search_policy.dart) 支持 `useVfsToolset` 模式预览并对比工具 Schema 开销；[defaultToolStartMeta](../../packages/ai_core/lib/src/genkit_agent.dart) 补齐 `sql`、`sh`、`forum_sync`（`canSkip: true`）的步骤轨迹中文呈现。回归测试见 [`virtual_shell_test.dart`](../../packages/ai_core/test/virtual_shell_test.dart)、[`forum_vfs_and_toolset_test.dart`](../../packages/ai_core/test/forum_vfs_and_toolset_test.dart)、[`vfs_benchmark_test.dart`](../../packages/ai_core/test/vfs_benchmark_test.dart)。
