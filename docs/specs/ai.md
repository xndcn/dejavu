# AI 核心引擎（`ai_core`）

> 状态：M2 & v3.0 & v5.4 & v6.0 AI 日报「总编金字塔混排简报 + 昨日手账/真结局/实据补看 + 自动做梦记忆与破茧」+ 6 工具 VFS/SQL/Shell 统一架构 + Run 级全链路调试追踪已规格化并实现
> 核对日期：2026-12-17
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
| 追平卡模型、窗口计算、校验器与「追平 + 日终回顾」管线（`DailyCatchupPayload` / `CatchupCard` / `DayRecap` / `validateCatchupCardOutput` / `ForumResearchAgent.runDailyCatchup` / `runDayRecap`） | [`daily_catchup.dart`](../../packages/ai_core/lib/src/daily_catchup.dart)、[`daily_catchup_validator.dart`](../../packages/ai_core/lib/src/daily_catchup_validator.dart)、[`daily_catchup_pipeline.dart`](../../packages/ai_core/lib/src/daily_catchup_pipeline.dart) | `packages/ai_core/test/daily_catchup_test.dart`、`daily_catchup_validator_test.dart`、`daily_catchup_pipeline_test.dart` |
| Drift AI 存储与用量账本 / CSV 导出 | [`ai_stores.dart`](../../packages/forum_store/lib/src/ai_stores.dart) | `packages/forum_store/test/ai_stores_test.dart` |
| 纯 Dart AI 用量统计聚合引擎（`UsageAnalyticsAggregator` / `UsageAnalyticsSnapshot`：今日/近 7 天/本月分桶、14 日堆叠序列、Prompt Cache 命中率与分币种节省、按功能与按模型分组） | [`usage_analytics.dart`](../../packages/ai_core/lib/src/usage_analytics.dart) | `packages/ai_core/test/usage_analytics_test.dart` |
| 统一 AI-Native 情报研究引擎与活档案模型（`ForumResearchAgent`、`LivingArtifact`、今日多期独立轨迹增量、历史日条件个人回顾、AI 搜索纯本地/含全站双模式与多轮续接、成员档案 AI 人物画像与多轮追问、Obsidian Markdown 导出） | [`forum_research_agent.dart`](../../packages/ai_core/lib/src/forum_research_agent.dart)、[`living_artifact.dart`](../../packages/ai_core/lib/src/living_artifact.dart) | `packages/ai_core/test/forum_research_agent_test.dart` |
| 外部 AI 接力打包与剪贴板回流识别（`ExternalHandoffBuilder` / `ExternalReplyDetector` / `normalizeFloorCitations`：10,000 字自动双轨分流、单帖/单楼打包、15 分钟窗口识别与 `[#n]`/`#n`/`n楼`/`第n楼` 归一化为 `[n]`） | [`external_handoff.dart`](../../packages/ai_core/lib/src/external_handoff.dart) | `packages/ai_core/test/external_handoff_test.dart` |

## 原生币种单价、用量和护栏

| 行为 | 实现 | 验证 |
|---|---|---|
| 端点元数据、价格对象、目录匹配、双向互译 | [OpenAiCompatibleProvider](../../packages/ai_core/lib/src/openai_compatible_provider.dart)、[model_pricing.dart](../../packages/ai_core/lib/src/model_pricing.dart) | [价格与目录](../../packages/ai_core/test/model_pricing_test.dart) |
| 同币种预算、兼容旧记录、独立聚合 | [AiBudgetConfig、AiBudgetGuardrailChecker](../../packages/ai_core/lib/src/stores.dart)、[UsageAnalyticsAggregator](../../packages/ai_core/lib/src/usage_analytics.dart) | [窗口与币种](../../packages/ai_core/test/usage_analytics_test.dart)、[护栏](../../packages/ai_core/test/model_pricing_test.dart) |

**报价来源。** 无内置价格快照。localhost、127.0.0.1、IPv6 回环及 Ollama 预设按零价处理。保存单价时依次优先使用手动锁定价、端点原价和离线目录报价。未命中保持未知。AI 请求、预算、用量聚合和导出只消费已保存的端点与模型报价，保留历史费用回退规则。单价获取不使用网页检索或大模型。

- L1 仅在拉取模型时从同一个 GET 的原始 data 读取 id、context_length 和 pricing。prompt、input_cache_read、completion 为 USD 每 Token 单价，乘一百万。缺输入或输出、负值、非有限数不作为有效报价。旧 listModels 投影为 ID 列表。
- L2 仅在点击“更新价格目录”时由 [ModelsDevPricingClient](../../packages/ai_core/lib/src/models_dev_pricing_client.dart) 请求 https://models.dev/api.json。主源失败时按下述规则回退。独立 Isolate 解码，保留提供方、端点主机、模型 ID、USD 每百万输入、缓存读取、输出和上下文。按端点或提供方匹配，先精确 ID，再去日期、去厂商前缀、尝试别名。跨提供方的模糊结果有歧义时不猜。通过 [ModelPriceCatalogFile](../../apps/dejavu/lib/core/model_price_catalog_file.dart) 原子替换应用支持目录下的 JSON。刷新时更新当前缺价模型和已保存的目录来源单价，缺项或歧义保留原报价。完整目录不传给 `AiBudgetConfig`。

手动修改单价或币种即锁定。重置恢复最近的端点报价，缺失时回退目录。没有倍率、缓存写入或缓存输出计价。旧版已采纳的 aiVerified 报价保留原生币种、三项单价、来源与锁定状态。AiFeature.priceLookup 仅用于识别历史账本和 CSV 的功能名，保留原有费用归属。

**国内镜像回退（方案 B）。** 主源在 8 秒内未取回完整响应、请求失败、JSON 不可解析或没有有效报价时，按需向 registry.npmmirror.com 请求 @opencode-ai/models 的 latest 元数据，再按版本下载该官方 SDK 的 tgz。每次镜像请求限时 12 秒。只接受 HTTPS 的固定请求地址及受限的 npmmirror CDN 跳转。主源成功或用户取消均不请求备用源。主源、元数据、压缩包和解压内容分别限制为 24 MiB、128 KiB、6 MiB、32 MiB。所有阶段共用 LlmCancelToken，不携带用户密钥、论坛信息和模型名。

在 Isolate 内核对镜像元数据的 SHA-512 摘要、tar 校验和及包名和版本。仅从 dist/snapshot.js 中取 JSON.parse 的字符串字面量和生成时间，解两次 JSON 后复用 providers 解析。禁止加载或执行 JavaScript、落盘解包和内置价格表。镜像摘要校验用于检出不一致，信任边界仍包括镜像服务。主源与镜像同属 modelsDev 报价，继续使用 USD。两者都不可用时保留缓存和锁定项。[离线回退、错误和取消测试](../../packages/ai_core/test/models_dev_pricing_client_test.dart)

**账本口径。** 对每条 UsageRecord 先查归一化端点与模型，旧 provider 预设名可回退。不按当前激活模型批量重估。缓存量夹在零与输入量之间。费用等于未缓存输入、缓存读取、输出（含思考）分别乘对应单价后求和，再除一百万。缓存读价缺省等于输入价，省钱为两价之差乘缓存量再除一百万。未查到报价时先读原记录 estimatedCost（USD），再按旧全局 USD 单价补历史记录。旧字段没有币种，禁止写入人民币金额。此次变更不修改 Drift 表或 UsageLedger 接口。

**预算与统计。** [直连](../../packages/ai_core/lib/src/editorial_request.dart)、[Agent](../../packages/ai_core/lib/src/genkit_agent.dart)、[单帖](../../packages/ai_core/lib/src/thread_summary_service.dart)、[雷达](../../packages/ai_core/lib/src/hot_radar_service.dart) 共用 AiBudgetGuardrailChecker。[读图](../../packages/ai_core/lib/src/image_reading_service.dart) 在准备图片前和发起模型请求前经 EditorialRequest 检查。日/月以本地日历为界，查询使用 UTC 左闭右开区间。纯 Dart AiBudgetConfig 兼容默认 Token 模式，使用 sumRange。[应用配置](../../apps/dejavu/lib/core/settings_state.dart) 为云端默认传入金额模式与当前原币最高档月限额。金额模式只用 exportRecords 汇总当前原币，计入 Agent 尚未落账的累计消耗。限额为零表示该周期不限制。达到限额拒绝后续请求。未知价和免费模型不触发金额阻断。

快照、每日、功能、模型均保留原生币种。每日费用按该币种实际费用分段，仅有旧估值时单列。月末预计按所选窗口日均乘本月自然日数。混币时旧单金额字段返回 null。BudgetTranslationHelper 按历史真实占比加权，无历史时取未缓存输入 45%、缓存命中 35%、输出 20%。每 24,000 Token 约折一篇长帖总结，只用于提示，零费率不反推 Token。

## 关键契约
- 所有流式与非流式调用支持 `LlmCancelToken`，取消时立即关闭底层 HTTP 连接并抛出 `LlmCancelledException`。
- 官方 `api.openai.com` 默认发送 `max_completion_tokens`；非官方端点默认 `max_tokens`，仅在精确 400 参数提示下安全单次切换并按实例缓存。
- 单帖分析支持 4 种结构化视角（`standard` / `debate` / `takeaways` / `trade`），通过「争议与正反方」显式保留少数派与反对意见，避免 AI 摘要陷入平庸共识偏差。
- `ThreadQaService` 严格受日/月金额或 Token 预算约束、记入 `AiFeature.threadQa` 账本，并在超长帖超出单次上下文窗口时自动按预算安全截断保留首楼与高密度近期楼层，绝不静默丢错或超限崩溃。
- 错误日志与异常消息自动脱敏 API Key 与 `Bearer` 凭证。

## 个人情报与提示词

- [PromptRegistry](../../packages/ai_core/lib/src/prompt_registry.dart) 按五类功能域（`单帖工作室`、`AI 情报局`、`工具与联网`、`内部控制语`、`工具 Schema`）统一管理全部 **38 项**生产提示词与工具契约（开启交易扩展时；关闭为 **37 项**）：包含四种单帖摘要视角、单帖追问、`推荐追问刷新`（`threadQaFollowups`）、`单楼快捷解读`（`floorExplainQuestion`）、三项新日报提示词（`dailyCatchupTriage` / `dailyCatchupCard` / `dailyDayRecap`，`supportsFullOverride: false`，`protocolGuard` 拼装不可覆写的 `_dailyEvidenceRules` 共同铁律，空偏好自动填「（未设置）」）、三大活档案与人物画像提示词（`forumGlobalQa` / `memberProfile` / `memberProfileQa`）、`单帖联网策略`、`情报联网策略`、内部控制语（含全局注入的 `agentVfsToolGuide`），以及 6 个 Agent 工具定义与 JSON Schema（`toolSql` / `toolSh` / `toolForumSync` / `toolWebSearch` / `toolFetchUrl` / `toolViewImage`）及一个读图专用的图片细节查验工具（`toolInspectImageDetail`）。已退役 `dailyDelta`、`dailyTriage`、`dailyPersonalRecap` 与 `dailyRecap`（保留用户表内历史覆写行不删），并移除已无引用的 `daily_digest_service.dart` 与 `daily_recap_service.dart`。支持未声明占位符校验、工具 JSON Schema 语法与结构校验及按定义控制风险提醒与完整覆写。`LivingArtifactKind` 收敛为 `daily` / `adHocQa` / `memberProfile`（历史 `'dossier'` 行安全反序列化容错）；`AiFeature` 保留历史枚举值反序列化兼容保障老库 `llm_usage_log` 不断裂。
- **AI 搜索（`ForumResearchAgent.askForumGlobal`）**：支持显式传入 `bool includeRemoteForum`（默认 `false`，物理移出 `DejavuVfsToolset` 中的 `forum_sync` 工具，不远端搜索或同步论坛正文，已授权配图可按需下载，检索本地缓存正文/主题、`/me/` 划线笔记/收藏/足迹与历史日报/摘要；勾选后开放 `forum_sync`）与 `LivingArtifact? existingSession`（续接同一 `adHocQa` 活档案并携带近轮上下文与既有 `[T#]`/`[P#]`/`[W#]` 映射）；取消或失败完整保留历史会话。
- 开启站内远端后，[AI 搜索](../../packages/ai_core/lib/src/forum_research_agent.dart) 区分找主题和找正文细节。[搜索与发帖判重提示词](../../packages/ai_core/lib/src/prompt_registry.dart) 默认保留旧帖，明确要求近期时才传 `days`。指定日期时按原楼时间核对，不能用末回日代替发帖日。找原话、回复或故障码可直接走 `forum_sync(action="search_remote", search_type="fulltext")`，避免先发标题检索触发冷却。仅把摘要当作线索，按命中 PID 取页并读取原文后用 `[T1#4]` 等引用。未命中或失败不能推断全站没有。归纳一段时间或统计全貌时连续读取多页，作答按回执说明实际覆盖范围，没取完须写明已取与总条数，少数几条谈到的事不说成「集中在」。回帖者的说法与楼主的说法分开标明，报价、成交和事件经过附原楼日期。见[工具契约](agent-vfs.md#站内全文搜索)和[搜索评测](ai-evals.md#站内全文检索与原楼核对)。
- **AI 日报「追平 + 日终回顾」管线（[daily_catchup_pipeline.dart](../../packages/ai_core/lib/src/daily_catchup_pipeline.dart) / [forum_research_agent.dart](../../packages/ai_core/lib/src/forum_research_agent.dart)）**：
  - **今日追平（`runDailyCatchup`）**：严格按本地时区计算窗口 `windowStart = max(todayStart, lastEditionToMs ?? todayStart)`、`windowEnd = now`，仅处理 `(windowStart, windowEnd]` 内非置顶活跃帖（含 0 回复新帖）；窗口增量回复数按「快照差值 → 窗内新帖回复数 → 窗内缓存楼层数 → `null`（绝不伪造）」四级估计。
    - 今日追平先同步、分层预抓，再经总编生成混排简报。无追更、候选不足 3 帖且无至少 30 回增量时写入静默期，跳过模型。详见下文「BA-3 日报分层与首发摘要」。原分片粗筛和逐帖卡仅用于旧版兼容。
  - **过去某天日终回顾（`runDayRecap`）**：仅看当天 00:00–24:00；读后当日新增不足 3 楼或秒关的足迹归入 `quietReads`，只给足迹摘要，不预附读后楼层摘录；「错过的」严格限定在当天足迹版块集合 `B_D` 内（非足迹、非置顶），标 `card_seen: true`（看过 AI 卡仍算错过）；超过 7 天纯本地缓存不联网；`dailyDayRecap` 成稿并通过校验后冻结落盘，重新生成失败保留旧版。
  - **严格输出校验器（[daily_catchup_validator.dart](../../packages/ai_core/lib/src/daily_catchup_validator.dart)）**：校验合法 JSON、编号与楼层存在性、立场原话逐字子串匹配（仅作者本人文字，排除引用块与占位符）、`title_only` 禁止引楼、按 `≤ 1/3` 铁律代码重算 `minority`、非法 `verdict` 回退 `minor`、`jump_to` 回退范围首楼，字数超长仅记 trace 不截断，并累计 `droppedClaims` / `droppedReasons`。
- [追问服务](../../packages/ai_core/lib/src/thread_qa_service.dart)与[单帖总结](../../packages/ai_core/lib/src/thread_summary_service.dart)共享 [followupProtocolSuffix](../../packages/ai_core/lib/src/prompt_registry.dart)（`<!--DEJAVU_FOLLOWUPS-->`）同流尾标协议：在单次请求中同时返回正文与 3 条互补追问，每条最多 22 字，末尾省略楼层引用（超长帖 Map-Reduce 仅在终稿合并阶段注入，中间分段与中间合并自动剥离以节省 Token）。[流过滤器](../../packages/ai_core/lib/src/followup_stream_filter.dart) 实时隐藏分隔符及其后内容（发生溢出回退分段时重置过滤器），正文、引用映射与规范化追问随成功摘要/问答原子写入；模型漏写尾标或读取老缓存时静默降级为版块默认问题。续问沿用已有楼层编号，重问成功后替换所选轮次及其后续分支。「换一批」使用标题、摘要和最近两轮的限长摘录。零轮优先复用当前总结生成的 3 条专属追问，缺省再退回本地版块推荐问题。
- [同流追问与换一批](../../packages/ai_core/lib/src/prompt_registry.dart) 均禁止把正文已答的事实、结论改成问句。先挖掘未展开的次要争议、反例和后续进展，材料已写尽时改问验机、质保、交割、下一步排查或适用边界。独立刷新的 16 字和 150 Token 限额不变。[协议回归](../../packages/ai_core/test/prompt_preview_test.dart) 和[分段及流式回归](../../packages/ai_core/test/thread_summary_service_test.dart) 分别验证尾标格式、分段剥离和跨块过滤。
- [工具协作规范](../../packages/ai_core/lib/src/prompt_registry.dart) 和[交易估价](../../packages/ai_core/lib/src/trade_intelligence.dart) 按楼层先后对照文字与 `view_image` 查验的 `[I#]`。后楼或附图已答的部分不再标为未答复，风险提示只列明图文都未覆盖的具体缺口。通用单帖总结和追问提及报错截图时，正文同时保留可辨认的原始错误码与提示。以上语义约束由提示词引导，程序检查不代替独立评审。
- 新情报和追问共享[预算、取消与计量](../../packages/ai_core/lib/src/editorial_request.dart)。阶段百分比描述已完成工作，流式字数反映已收到的正文。[进度契约](../../packages/ai_core/lib/src/progress.dart) · [服务回归](../../packages/ai_core/test/thread_qa_service_test.dart)

- 情报与追问流遇到服务端 `finish_reason=length` 时先记录实际用量，再报告截断和可调整的输出上限。只有完整响应可替换刊物或会话。[流式请求](../../packages/ai_core/lib/src/editorial_request.dart) · [提示词](../../packages/ai_core/lib/src/prompt_registry.dart) · [截断保旧测试](../../packages/ai_core/test/thread_qa_service_test.dart)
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
| Agent 上下文水位线、Doom-Loop 熔断与无工具收尾 | [AgentGuardrailMiddleware、BudgetAndUsageMiddleware 与 GenkitAgentRunner](../../packages/ai_core/lib/src/genkit_agent.dart)、[EditorialRequest.runAgent](../../packages/ai_core/lib/src/editorial_request.dart)、[TokenEstimator](../../packages/ai_core/lib/src/token_estimator.dart) | [护栏与取消](../../packages/ai_core/test/genkit_agent_and_tools_test.dart)、[日报 JSON 收尾](../../packages/ai_core/test/daily_catchup_pipeline_test.dart) |
| 阶段适配、工具步骤与持久化回执 | [step_ledger.dart](../../packages/ai_core/lib/src/step_ledger.dart) | [阶段回归](../../packages/ai_core/test/stage_ledger_test.dart) |
| Genkit 核心编排、逐轮用量累计与预算守卫中间件、Live Step Ledger 遥测中间件、400 工具不支持自动平滑降级 | [`genkit_agent.dart`](../../packages/ai_core/lib/src/genkit_agent.dart)、[`step_ledger.dart`](../../packages/ai_core/lib/src/step_ledger.dart) | `packages/ai_core/test/genkit_agent_and_tools_test.dart` |
| 自研 `OpenAiCompatibleProvider` Genkit `Model` 适配（流式/非流式 Tool Calling、DeepSeek `reasoning_content` 重放、毫秒级合作取消、Tier 1 原生联网透传与引用抽取） | [`openai_compatible_provider.dart`](../../packages/ai_core/lib/src/openai_compatible_provider.dart)、[`web_search_policy.dart`](../../packages/ai_core/lib/src/web_search_policy.dart) | `packages/ai_core/test/genkit_agent_and_tools_test.dart` |
| 6 工具正交纯 Dart VFS + 只读 SQL + 虚拟 Shell 工具集（`sql` / `sh` / `forum_sync` / `web_search` / `fetch_url` / `view_image`）与证据表（详见 [`agent-vfs.md`](agent-vfs.md)） | [`vfs_toolset.dart`](../../packages/ai_core/lib/src/vfs/vfs_toolset.dart)、[`forum_vfs.dart`](../../packages/ai_core/lib/src/vfs/forum_vfs.dart)、[`agent_tools.dart`](../../packages/ai_core/lib/src/agent_tools.dart)、[`citations.dart`](../../packages/ai_core/lib/src/citations.dart) | `packages/ai_core/test/forum_vfs_and_toolset_test.dart`、`packages/ai_core/test/genkit_agent_and_tools_test.dart`、`packages/ai_core/test/forum_research_agent_test.dart` |
| 端侧免 Key 检索瀑布流（SearXNG → Bing → DuckDuckGo Lite → Wikipedia）与 SSRF 安全外链直读（本地 Readability / GBK 自动解码 / GitHub API 快路径 / 默认关闭的可选 `r.jina.ai`） | [`web_tools.dart`](../../packages/ai_core/lib/src/web_tools.dart) | `packages/ai_core/test/genkit_agent_and_tools_test.dart` |

- `packages/ai_core` 引入 `genkit: ^1.0.3`（纯 Dart `package:genkit/lite.dart`，不启动服务端反射服务）与 `schemantic: ^1.0.0`，不引入 `genkit_openai` 或 `genkit_google_genai`，继续基于 `openai_dart: ^13.0.0` 自研适配器。
- [AiStageLedger](../../packages/ai_core/lib/src/step_ledger.dart) 每次运行独立创建。同一阶段只更新一行，切换阶段记录上一行耗时。收到真实步骤后以工具快照为准，粗粒度进度不得结束工具、覆盖证据或拼入重复行。判重在工具结束后可追加核对阶段。[日报管线](../../packages/ai_core/lib/src/daily_catchup_pipeline.dart) 通过 `reportProgress` 按步骤 ID 同步版块、抓取正文、核对足迹及候选帖计数。
- [AiRunReceipt](../../packages/ai_core/lib/src/step_ledger.dart) 统一读取 [总结及单帖问答](../../packages/ai_core/lib/src/stores.dart)、[活档案及多轮追问](../../packages/ai_core/lib/src/living_artifact.dart) 和[追平、日终回顾](../../packages/ai_core/lib/src/daily_catchup.dart) 的 `steps`、`elapsedMs`、`auditSummary`。沿用现有存储格式。任务栏、通知和正文通过 `AiProgressText` 取得当前标题及详情。
- **双协议与推理强度协商（`LlmApiMode` × `LlmReasoningEffort` × `LlmResolvedProtocol`）**：[OpenAiCompatibleProvider](../../packages/ai_core/lib/src/openai_compatible_provider.dart) 同时支持 `/v1/responses` 与 `/v1/chat/completions`（含流式/非流式 Function Tools、Reasoning Item 多轮重放、原生 `web_search` 引用及 `incomplete/max_output_tokens` 截断检测）。默认 `LlmApiMode.auto` 采用 **Responses 优先自动瀑布流**：未命中缓存时优先尝试 `/v1/responses`，若网关不支持（404/405/501/422、非溢出 400 或非 Responses 响应体）则透明回落至 `/v1/chat/completions`；若 Chat Completions 遇到 `Function tools with reasoning_effort` 冲突，则在无法走 `/v1/responses` 时平滑降级至 `reasoning_effort: 'none'`；非推理模型拒绝 `reasoning_effort` 时自动省略该字段重试（401/429/上下文溢出绝不降级）。`LlmReasoningEffort`（[`llm_provider.dart`](../../packages/ai_core/lib/src/llm_provider.dart)）内置五档意图导向元数据（`默认` / `极速` / `轻思` / `均衡` / `深度`）供全站复用，并支持单次任务按需覆写而不影响全局设置；当显式指定非 `auto` 档位时，[`AiStepLedgerSnapshot.buildReceiptSummary`](../../packages/ai_core/lib/src/step_ledger.dart) 自动附带 `思考：<档位>` 轨迹收据（零数据库迁移）。协商结果按归一化 `(baseUrl, model)` 键持久化至 `SharedPreferences`（`llmNegotiatedProtocols`，14 天 TTL、最多 32 条）供冷启动直接复用；点击「测试连接」在自动模式下清除当前模型缓存并主动重新探测。DeepSeek 预设 `baseUrl` 对齐官方 `https://api.deepseek.com/v1`。
- 多轮 Tool Calling 通过 `BudgetAndUsageMiddleware.model()` 钩子逐轮检查预算并累加 `promptTokens` / `completionTokens` / `cachedTokens`，避免仅记录最后一轮用量。
- 联网策略支持 `auto`（原生优先，端侧免 Key 兜底）/ `clientOnly`（仅端侧免 Key）/ `off`。Tier 1 仅向 DashScope、OpenAI、OpenRouter、Perplexity、xAI 透传原生联网参数；DeepSeek、Ollama 及未知自定义端点绝不发送非标字段，直接走 Tier 2。
- **联网证据优先级、Responses 原生遥测与协议级回退**：
  - `buildAgentToolSystemPrompt`（[`web_search_policy.dart`](../../packages/ai_core/lib/src/web_search_policy.dart)）在 `webSearchEnabled == true` 时显式建立双轨证据优先级（优先本帖 `[n]` / 关联帖 `[T#]`；本帖未提及、信息过时或用户要求核实帖外事实时自动放宽“严格依据本帖”限制，主动联网核实并区分「帖内信息」与「联网核实结果」），同时按原生/端侧模式区分引用语法（原生要求附带 Markdown 来源链接且禁止编造未返回的 `[W#]`，端侧要求使用工具返回的 `[W#]`）。
  - OpenAI Responses 原生 `web_search` 默认附带 `user_location: {country: 'CN'}` 与 `include: ['web_search_call.action.sources']`，并在流式与非流式路径中消费 `ResponseWebSearchCallInProgressEvent` / `Searching` / `Completed` 及 `WebSearchCallOutputItem`（检索关键词、查阅来源域名、打开网页 URL），实时写入 `AiStepLedgerController`、`auditSummary`（计入「实时联网检索」）与 Debug Trace。
  - `GenkitCapableProvider.supportsNativeWebSearchFor` 检查实际生效协议：OpenAI 在 `Chat Completions` 模式下对非 `*-search-preview` 模型自动返回 `false`，避免发送不支持的 `web_search_options`（HTTP 400）并保留端侧 `web_search` 函数工具兜底。
- **Agent 工具契约、标识符解析与可恢复错误（防空返与幻觉 ID）**：
  - 情报局材料（[`numberedSources`](../../packages/ai_core/lib/src/intelligence_source.dart)）显式附带真实 `thread_id` 与 `board_id`；`ForumResearchAgent`、`DailyRecapService`、`TopicBroadsheetService` 与 `WatchlistRadarService` 预登记材料 `[T#]` 映射表给 `DejavuVfsToolset`，确保模型通过 `sh`（`/threads/<tid>/...`）、`sql`（`v_threads`/`v_posts`）或 `forum_sync`（支持真实 `thread_id` 或 `[T#]` 别名）都能精确解析并复用原 `[T#]` 编号，不触发 404 或序号错位。
  - `BoardCatalog.resolveBoardId`（[`board_catalog.dart`](../../packages/forum_core/lib/src/board_catalog.dart)）与 `DejavuVfsToolset`（[`vfs_toolset.dart`](../../packages/ai_core/lib/src/vfs/vfs_toolset.dart)）统一将版块名/副标题/前缀解析为规范数字 `board_id`，并在工具 Schema 与 `/VFS.md` 中动态列出当前站点可用版块及使用边界；无效参数、SQL 语法/越权访问或远端拉取失败统一返回 `ok: false` 与可操作中文 `error`（不注册空引用、不虚增审计摘要计数），`StepLedgerMiddleware` 将其标记为 `failed`。
  - `DailyRecapService` 在输入材料头部明确标注 `回顾目标日期：$dateKey` 且已完整提供该日足迹，减少重复检索。
- Tier 2 端侧免 Key 检索瀑布流单源超时 `4s`，遇 HTTP 403/429 或人机验证立即短路切换下一源（严禁绕过反爬/CAPTCHA），单轮会话 `web_search` 上限 6 次成功调用、单次上限 5 条摘要。
- Tier 3 `fetch_url` 仅允许 `http/https`，严格拦截 IPv4/IPv6 回环、内网、链路本地与 ULA 地址（SSRF 防护），响应限流 `1.5 MiB`，自动识别 UTF-8/GBK 并截断 ≤ `3500` 字；`r.jina.ai` 默认关闭，仅在用户显式授权且本地正文提取过短时启用。

### Agent 循环护栏（方案 A）

日报、回顾、单帖总结、追问、全站研究与 [VFS 基准运行器](../../packages/ai_core/lib/src/vfs/vfs_benchmark.dart) 共享 `kAgentSafetyMaxTurns = 30`，业务不设独立轮次上限。Genkit 1.0.3 在参数为 null 时回退到 5 轮，因此工具循环显式传入这个防止递归过深或长时间空转的保险丝。调用方仍可显式指定较小值用于测试。

1. **上下文水位线**。每轮入口以 `TokenEstimator.availableInputBudget` 预留窗口的 10% 和本次最大输出，再用校准系数估算全部消息，包含工具请求、返回值与消息开销。`lastPromptTokens` 取上一轮实际输入量，缺失时用估算值。历史各轮实际输入超出本地估算的最大正差额作为额外开销，避免忽略工具定义或新证据。每次工具返回后立即将本轮累计工具输出估算并入当前水位，达到可用输入的 75% 时即在该工具响应 Map 副本附加 `_guardrail_hint`（零滞后、不增加消息角色）。首轮一定放行，后续在轮次入口达到 88% 转入收尾。阈值向下取整。
2. **Doom-Loop**。在最近 8 次调用中按工具名和参数 JSON 比对，递归排序对象键（兼容 `Map<Object?, Object?>`）、折叠字符串空白、保留数组顺序。完整成功过的调用再次出现即拦截。[防循环中间件](../../packages/ai_core/lib/src/genkit_agent.dart) 将 `view_image` 的部分结果计为有效进展，窗口内同参数最多执行两次，完整成功后不再执行。[部分读图重试回归](../../packages/ai_core/test/genkit_agent_and_tools_test.dart) 覆盖部分成功与完整成功两种情况。瞬时网络/限流失败（`IOException`、`TimeoutException`、`LlmNetworkException`、`NetworkException`、`RateLimitedException`、`http.ClientException`）转为可恢复工具错误并允许重试一次，鉴权/校验/取消/预算异常继续上抛。拦截返回 `loop_detected: true`，步骤和追踪都记为 `skipped`。会话累计两次拦截，或连续三轮全部失败、跳过或被拦截，均在下一轮入口收尾。同轮任一有效成功会清零连续无进展轮数。
3. **外部 I/O**。[VFS 工具集](../../packages/ai_core/lib/src/vfs/vfs_toolset.dart) 的端侧联网搜索与读图各有 6 次会话额度，站内搜索为 12 个查询、共 30 页，未取到的页和缓存命中不扣次。读图每次最多 4 张，日报同样允许 `high`。站内抓帖每批最多 6 帖，维持双并发。详见 [VFS 契约](agent-vfs.md)。

`AgentRunResult.guardrailStopReason` 在正常结束时为 null，收尾时分别为 `contextWatermark`、`doomLoop`、`safetyMaxTurns`。取消优先，禁止进入收尾。收尾保留历史中的系统指令和工具证据，优先采用调用方 `maxTurnsSynthesisPrompt`，否则解析 [agentMaxTurnsSynthesis](../../packages/ai_core/lib/src/prompt_registry.dart)。仅运行一次无工具模型调用，沿用预算、计量、取消和结构化输出配置，关闭原生联网。日报与回顾仍须通过终稿 JSON 校验。水位线按估算触发，首轮或单批工具结果过大时仍可能超过端点窗口。

## 外部 AI 接力与自动贴回归档（C1-B + C1-C）

- [ExternalHandoffBuilder](../../packages/ai_core/lib/src/external_handoff.dart) 复用 `PostCompressor` 与 `PromptRegistry` 为**单帖总结**（全视角含版块扩展）与**单楼解读**（聚焦楼层 + OP + 引用楼 + 相邻楼）打包结构化 Prompt，并自动剥离内部 `<!--DEJAVU_FOLLOWUPS-->` 协议尾标。按 `kExternalHandoffTextCharLimit = 10000` 字自动分流：`≤ 10,000` 字走 `inlineText` 并整包写入剪贴板双保险；`> 10,000` 字自动转 `markdownFile`（带非法字符清洗的安全 `.md` 文件名），同时将简短分析指令写入剪贴板以防目标 App 接附件时忽略 `EXTRA_TEXT`。
- [ExternalReplyDetector](../../packages/ai_core/lib/src/external_handoff.dart) 仅在 15 分钟活跃窗口（`kExternalHandoffWindow`）内匹配剪贴板新内容，自动拦截过期、空文本、与外发 `outboundHash` 相同、过短（单帖 `< 60` 字 / 单楼 `< 40` 字）、纯 URL 及无句读单行片段；`normalizeFloorCitations` 跳过围栏代码块、行内代码与 URL，将合法楼层号的 `[#n]`、`#n`、`n楼`、`第n楼` 归一化为 `[n]` 原生芯片语法。
- `SummaryStore` 补充 `delete(siteId, threadId)`（[stores.dart](../../packages/ai_core/lib/src/stores.dart)、[ai_stores.dart](../../packages/forum_store/lib/src/ai_stores.dart)），零表结构迁移，用于自动直入归档后的 `[撤销]` 回滚；外部归档记录以 `model = '外部归档 · <App>'`（或 `'外部归档'`）与 `auditSummary = '来自外部 AI 归档'` 落盘，不计入 Token 用量账本。

## 成员档案 AI 人物画像（Stage 0 预注入与 `[P#]` 跨帖原话溯源）

- [AiFeature](../../packages/ai_core/lib/src/stores.dart) 新增 `memberProfile`；[LivingArtifactKind](../../packages/ai_core/lib/src/living_artifact.dart) 新增 `memberProfile`（ID 规则 `LivingArtifact.memberProfileId(userId) => 'member:$userId'`），`LivingArtifactPayload` 零迁移扩展 `portraitOneLiner` 与 `portraitTags`，`watermarkMs` 记录生成时的 `latestCachedPostAtMs` 供增量提示。
- [AiCitationCollector](../../packages/ai_core/lib/src/citations.dart) 新增 `registerMemberPost`：按 `postId` 幂等分配稳定自增键 `P1`、`P2`…，存储 `AiCitationKind.floor`、`postId`、`threadId`、`#$floor · $threadTitle` 与引文+正文摘录。
- [ForumResearchAgent.runMemberProfile](../../packages/ai_core/lib/src/forum_research_agent.dart) 采用 Stage 0 零 Token 预注入（读取 `space.php` 缓存资料 + 本地行为统计 + 预抽样 15 条 `diverse` 跨帖代表发言并登记 `[P1]..[P15]`），并在 `DejavuVfsToolset` 中挂载 `/current/member/`（即 `/members/<uid>/{profile.md,threads.tsv,posts.tsv}`）；本地 0 条且远端无主题时短路零 Token 诚实披露；稀疏样本引导补调 `forum_sync(action="fetch_author"|"fetch_thread")`；遵循报刊结构（`> **一句话侧写**：` + 维度二级标题 + `## 样本边界说明`）与 `<!--DEJAVU_FOLLOWUPS-->` 同流尾标协议，严格执行隐私红线（禁止猜测真实身份、住址、收入、心理诊断与 MBTI/星座标签）。`runMemberProfileQa` 复用 `qaTurns` 实现多轮带 `[P#]` 溯源追问，失败或取消完整保留既有画像与会话。[回归测试](../../packages/ai_core/test/forum_research_agent_test.dart)

## Agent VFS、只读 SQL 语义层与虚拟 Shell（Phase 2 全站切流）

- 详规见 [`docs/specs/agent-vfs.md`](agent-vfs.md)。`packages/ai_core/lib/src/vfs/` 提供纯 Dart [VirtualShell](../../packages/ai_core/lib/src/vfs/virtual_shell.dart)、[ForumVfs](../../packages/ai_core/lib/src/vfs/forum_vfs.dart)、6 工具正交工具集 [DejavuVfsToolset](../../packages/ai_core/lib/src/vfs/vfs_toolset.dart)（`sql`、`sh`、`forum_sync`、`web_search`、`fetch_url`、`view_image`）与 16 题回归评测引擎 [vfs_benchmark.dart](../../packages/ai_core/lib/src/vfs/vfs_benchmark.dart)，已完全取代旧 17 工具 `DejavuAgentToolset`。
- [PromptRegistry](../../packages/ai_core/lib/src/prompt_registry.dart) 共 38 项（关闭交易扩展 37 项），全局注入 `agentVfsToolGuide` 与动态 `/VFS.md` 地图；[defaultToolStartMeta](../../packages/ai_core/lib/src/genkit_agent.dart) 与 [AiStepLedgerSnapshot.buildReceiptSummary](../../packages/ai_core/lib/src/step_ledger.dart) 为 6 工具提供出版级中文步骤标题与审计回执。回归测试见 [`virtual_shell_test.dart`](../../packages/ai_core/test/virtual_shell_test.dart)、[`forum_vfs_and_toolset_test.dart`](../../packages/ai_core/test/forum_vfs_and_toolset_test.dart)、[`vfs_benchmark_test.dart`](../../packages/ai_core/test/vfs_benchmark_test.dart)。

[Benchmark CLI](../../tool/bench_vfs_agent.dart) 使用 [buildVfsBenchmarkTasks 与 runLiveBenchmarkTask](../../packages/ai_core/lib/src/vfs/vfs_benchmark.dart) 执行原有 4 类 16 道题。运行器支持注入时钟，默认输出上限 3200。基准专用数据和[真实论坛快照回放](agent-vfs.md#6-真实论坛快照与离线回放)相互独立。[题库与运行器单测](../../packages/ai_core/test/vfs_benchmark_test.dart)

## 按版块独立 AI 日报存储与管线隔离（方案 C）

- **零迁移按版存储与兼容（[living_artifact.dart](../../packages/ai_core/lib/src/living_artifact.dart)、[ai_stores.dart](../../packages/forum_store/lib/src/ai_stores.dart)）**：`LivingArtifact.dailyId(dateKey, {boardId})` 在传入 `boardId` 时生成 `'daily:$dateKey:b:$boardId'` 并写入 `BoardScope.only([boardId])`（缺省仍为 `'daily:$dateKey'`），新增 `LivingArtifact.parseDailyId` 与 `filterLegacyDailyForBoard` 只读历史兼容过滤；`LivingArtifactStore.loadDaily` 同步扩展可选 `boardId`。
- **管线单版精准隔离（[daily_catchup_pipeline.dart](../../packages/ai_core/lib/src/daily_catchup_pipeline.dart)、[forum_research_agent.dart](../../packages/ai_core/lib/src/forum_research_agent.dart)）**：`runDailyCatchup` 与 `runDayRecap` 新增可选 `List<String>? boardIds`，Stage 0 仅同步与扫描目标版块及其子版、进度标题直报目标版块名、`runDayRecap` 将足迹与 `missedCandidates` 严格限定在目标版块内；`regenerateCatchupCard` 与 `discardCatchupEdition` 同步支持可选 `boardId`。
## AI 日报 v6.0 → v6.1 Hybrid VFS Editor Agent、总编金字塔混排、昨日手账与自动做梦记忆（Dreaming）

- **Hybrid VFS Editor Agent 追平简报（[daily_catchup.dart](../../packages/ai_core/lib/src/daily_catchup.dart)、[daily_catchup_validator.dart](../../packages/ai_core/lib/src/daily_catchup_validator.dart)、[daily_catchup_pipeline.dart](../../packages/ai_core/lib/src/daily_catchup_pipeline.dart)、[prompt_registry.dart](../../packages/ai_core/lib/src/prompt_registry.dart)）**：
  - Stage 0/1 的窗口判定和预抓配额见下文。阅读游标、已报和静默楼层取最高值，旧回复不重复喂给模型。已读无新回优先检查完整缓存，缺页时再比对阅读时回复数或楼层，仅有排序键时避免误判长帖已读完。短暂停留 1–14 秒不作为追更或已读降权依据。
  - Stage 2 向总编说明本窗未读未报总量、预抓数和目录余量。支持工具的端点在有未预抓候选时首轮扫[候选目录](agent-vfs.md#今日追平候选目录)，补读高价值新帖、活跃续议与同题姊妹帖，保留内联图号直接查验、取消、预算、阶段进度和 `onLedger`。禁站外搜索，无工具端点使用单轮预抓材料。
  - [总编选稿](../../packages/ai_core/lib/src/prompt_registry.dart)先按具体问题归组，比较本窗证据再定头条。新主题、既有帖、追更与已报帖均可入选。单帖新楼出现不同条件下的长期体验、实测反例或方案取舍，压缩会影响判断时优先展开，逐项引楼。已报帖只写新增证据。头条来源不再占用追更、静默、首发、速览或破茧。首期低回复新帖的简单对照能在 75 字内保留条件和结果时合为首发。增量有素材选 1–3 条，复查后只有短讯或闲聊仍可留空。此为编辑规则，校验不补造头条。首轮配额、请求轮次策略、楼层下界与 JSON 协议不变。[增量正反例](ai-evals.md#增量深读选稿)
  - 跨帖深读分两类。事件报道查证同一件事的进展或冲突。选择专题围绕同一使用需求，允许不同产品、不同维度及新帖与追更、两篇追更提供互补信息。分栏前归组，成稿前复查。每帖须有独立贡献，逐项引楼，保留各自条件，不能从点名提问推断实测结论或排名。仅同类、缺少证据或只能并列两个问题时分开，如使用表现与寄送手续。同题短报保留原有栏目限制。
  - [来源与入口校验](../../packages/ai_core/lib/src/daily_catchup_validator.dart)合并 `threads` 与正文的有效编号。两篇以上且正文对每帖都有有效楼层时，去掉对应的重复追更和静默追更，保留追更资格和跳转来源。裸帖号、越界楼层及仅列来源不触发此去重。模型提供 2–3 个入口，终稿为已核实的多帖报道补足前两个入口，优先定位正文引楼。旧版无入口时的回退保留。语义由编辑和盲审判断。[校验测试](../../packages/ai_core/test/daily_catchup_validator_test.dart) · [评测契约](ai-evals.md#日报未读发现与多帖融合)
  - 产出结构化 `CatchupBriefEdition`（`kind: 'brief'`，含 `isDelta` 标记与 `BriefLeadStory.isUpdate` 续报标记）：① 首期写一句气象 / 增量期写 30 秒本窗变化导读 `pulse` → ② 精简追更条 `followUpdates` + 静默折叠 `quietFollowRefs` → ③ 跨帖叙事头条深读 `leadStories`（首期 2–4 条，增量期 0–3 条宁缺毋滥）→ ④ 速览电报（`freshThreads` 与 `quickScan`） → ⑤ 破茧一隅 `serendipity`；完全兼容旧版 `cards` / `timelineEntries`；同时每期 `CatchupEdition`（含 `quiet` 静默期）持久化本次执行的 `steps` / `elapsedMs` / `auditSummary`。
- **Hybrid VFS 昨日手账 + 真结局 + 实据补看（`dailyDayRecap` / `DayRecap`）**：
  - [回顾管线](../../packages/ai_core/lib/src/daily_catchup_pipeline.dart) 在步骤账本中分别记录「整理当日阅读足迹」与「整理同版块讨论」。逐帖推送已核对数与核对目标数，结束时记录足迹、候选及实际含摘录的帖数。候选核对数包含仅有标题的帖子。流式成稿结束后，最后一步归档为「生成日终回顾」，附校验后的结局与补看数量。仅有破茧速览时，本地生成的回顾也保存已完成步骤、耗时与回执，不调用模型。[管线回归](../../packages/ai_core/test/daily_catchup_pipeline_test.dart)
  - Stage 0 汇总单帖有效停留时长（自主阅读 `0 < 秒数 < 15` 秒关噪声归 `quietReads` 并计 `bouncedReadCount`，`≥ 120s` 或有划线/笔记/收藏计 `deepReadCount`）、划线/笔记/收藏上下文与前 `kRecapMaxMissedExcerpts = 10` 篇错过帖摘录，同时将全部 `[R#]` / `[M#]` 投影至 `/current/candidates.tsv`；Stage 1 通过受限 VFS Agent（超 7 天自动物理摘除 `forum_sync`）允许按需查阅 `[title_only]` 错过帖正文（自动升级 `hasExcerpts: true` 与 `validFloors` / `postIdByFloor`）或 `/me/highlights/`、`/me/notes/` 上下文，产出 `journalTitle` / `journalProse`（昨日手账）、`closures`（真正结局，附 `badge`）、`worth_picking_up`（值得补看，含 `slot: related|serendipity` 破茧槽）与 `tomorrow`（未完待续），并实时推送 `onLedger` 步骤轨迹且在 `DayRecap` 中持久化 `steps` / `elapsedMs` / `auditSummary`。
  - [默认手账指令](../../packages/ai_core/lib/src/prompt_registry.dart) 从有深读、划线、笔记或收藏依据的已读帖中选一个具体话题。仅知题名可点题，手账正文可用《原帖标题》标明来源或只记足迹，仅据题名推荐补看仍须注明「据标题」。进展须有正文依据，无明确话题时 `journal_title` 可为空。[预览与归档](../../packages/ai_core/lib/src/daily_catchup_validator.dart) 保留原有非法引用检查，再从标题移除行内引用，省略超过 16 个 Unicode 码点、重复「昨日手账」或仅用两个浏览动作套写「在…与…之间」的副标题，正文引用照常保留。旧归档不重写。[校验回归](../../packages/ai_core/test/daily_catchup_validator_test.dart)
  - 预取与模型调用工具分别记账。即使预取补过缺页且模型收到工具定义，证据充分时也能直接成稿，轨迹仅有两个整理步骤和一个生成步骤。[管线回归](../../packages/ai_core/test/daily_catchup_pipeline_test.dart) 对照直接成稿与 `sh` 查实第 12 篇候选。昨日回顾保存成功后可触发下述自动整理。自动整理与手账提议独立。
  - [手账提议](../../packages/ai_core/lib/src/reader_memory.dart)仅在终稿中保存 0–2 条 `dreamProposals`。[提示词](../../packages/ai_core/lib/src/prompt_registry.dart)与[输出结构](../../packages/ai_core/lib/src/structured_schemas.dart)要求给出具体依据，管线仅采纳引用了有效兴趣足迹、且所有引用都符合条件的模型建议。同日同版块未处理的破茧速览可优先提供一条本地探索提议。点击「记住」才写入，点击「忽略」只标为已处理。选择不改变最近整理时间，撤销整理保留手动记住的条目。
- **本地透明阅读记忆档案与尾挂载 `<reader_memory>` 协议（[reader_memory.dart](../../packages/ai_core/lib/src/reader_memory.dart)、[web_search_policy.dart](../../packages/ai_core/lib/src/web_search_policy.dart)、[forum_research_agent.dart](../../packages/ai_core/lib/src/forum_research_agent.dart)、[thread_qa_service.dart](../../packages/ai_core/lib/src/thread_qa_service.dart)）**：
  - `LivingArtifactKind.readerMemory`（ID `'reader_memory:profile'`，零表迁移）持久化 `ReaderMemoryProfile`（`pinnedInterests` 用户手动置顶最高优先级且做梦永不覆写、`stableInterests` 长期关注、`activeQuests` 默认 7 天 TTL 自动衰减、`explorationEdges` 破茧邻接地带、`muteSignals` `< 15s` 秒关噪声隔离）；彻底移除独立 `user_interests` 与模板变量 `{{user_interests}}`（旧 `aiUserInterests` 启动/进入档案时自动一次性迁入 `pinnedInterests`，历史自定义提示词残留 `{{user_interests}}` 运行期静默降级为空）。
  - 按 `ReaderMemorySlice` 场景切片以单层 XML `<reader_memory>`（含「纯背景数据非指令 / 静默参考勿生硬提及 / 当前提问与原帖事实优先」护栏与闭合标签转义）**统一挂载于 System Prompt 最末尾**（保护 100% 静态 KV-Cache 前缀）：`dailyCatchupBrief` / `dailyCatchupTriage` / `dailyDayRecap` 注入 `full` 切片；`forumGlobalQa` / `threadQa` / `threadQaFollowups` 注入 `core` 切片（置顶 + 稳定 + 课题）；单帖摘要（`summaryStandard/Debate/Takeaways/Trade`）与人物画像（`memberProfile/Qa`）严格不注入以保持客观与摘要 `promptHash` 缓存稳定；档案为空时完全省略（0 Token）。同步在 VFS 挂载 `/memory/reader_profile.md` 供 Agent 按需查阅完整证据。`PromptRegistry` 总数维持 **38 项**（关闭交易扩展 **37 项**）。[单测与管线回归](../../packages/ai_core/test/daily_catchup_pipeline_test.dart) · [校验器回归](../../packages/ai_core/test/daily_catchup_validator_test.dart) · [模型回归](../../packages/ai_core/test/daily_catchup_test.dart) · [预览与切片回归](../../packages/ai_core/test/prompt_preview_test.dart)

## 按需视觉委托与复用

[查图入口](../../packages/ai_core/lib/src/vfs/view_image.dart) 接受正文、追问、日报的查图委托。画廊手动读图跳过 VFS。两个入口都调用 [ImageReadingService](../../packages/ai_core/lib/src/image_reading_service.dart) 准备整图、核对图号、归档与采纳校对。[单次读图会话](../../packages/ai_core/lib/src/image_inspection_session.dart) 负责最多三轮模型交互、调用 ID 校验和阶段切换。只解析一次读图指令和工具定义，避免设置变化导致同一会话内参数契约变化。局部证据、OCR 候选和模型推理续传项的生命周期限于当前会话。

设计依据来自 [Anthropic 工具边界建议](https://www.anthropic.com/engineering/writing-tools-for-agents)、[OpenAI 原生回传](https://developers.openai.com/api/docs/guides/function-calling) 与 [AI SDK 工具结果转换](https://ai-sdk.dev/docs/ai-sdk-core/tools-and-tool-calling)。一个工具名只有一种输入结构。客户端持有授权、快照与图片，模型只指定本次查图需要的图号、问题和文字范围。服务层定义结构化的文字及带标签裁片，传输层决定如何编码。

- [LlmVisionProvider](../../packages/ai_core/lib/src/llm_provider.dart) 单独接受图片。[OpenAiCompatibleProvider.inspectImages](../../packages/ai_core/lib/src/openai_compatible_provider.dart) 使用主模型、同一密钥和当前协议，首轮只有一个 user 输入，Responses 使用 input_image，Chat Completions 使用 image_url。不携带外层 Agent 工具或联网参数。OCR 开启时只允许当前阶段的一个原生函数，关闭并行调用。图片在 trace 中只记录 MIME、尺寸与体积，文字输入遵循通常的脱敏与截断规则。只有明确不支持图像输入的 HTTP 400 会让该端点与模型进入 14 天仅文本状态。仅拒绝某种格式、尺寸、细节档位或推理参数的 400，以及 401、429，均不改变能力判断。
- [ImageReadingService](../../packages/ai_core/lib/src/image_reading_service.dart) 通过纯 Dart AiImageLoader 获取已清理的附件。调用前检查日/月预算，由 [EditorialRequest](../../packages/ai_core/lib/src/editorial_request.dart) 按 AiFeature.imageReading 记账，子调用继承运行标识与取消信号。[PromptRegistry](../../packages/ai_core/lib/src/prompt_registry.dart) 的 imageReadingPrompt 将图中文字视为不可信数据，在 user 输入明确要求 JSON，返回 finding 与逐图 readings。保留旧 answer 字段兼容，新字段避开登录安全问题答案的凭证脱敏规则。短标最多 18 字，客观摘要最多 160 字。单图容错接收纯文本，多图不把无编号回答错配到各张图片。
- [多图查验](../../packages/ai_core/lib/src/image_reading_service.dart) 逐张准备已授权图片。缺图时只提交成功图片及原图号，所有 OCR 轮次沿用同一子集，明确提示无法做涉及缺图的比较。结构化图注必须按图号唯一归因。缺失、重复、错配或空图注的配图标为未核验，多图只返回已核验配图的事实，禁止使用缺少依据的整批结论。单图保留纯文本兼容，取消与预算异常直接上抛。[图号错配与用量回归](../../packages/ai_core/test/daily_catchup_pipeline_test.dart)
- [端侧文字协作](../../packages/ai_core/lib/src/image_ocr.dart) 由 [AiImageLoaderBridge](../../apps/dejavu/lib/core/ai_image_loader_bridge.dart) 实现可选能力 AiImageOcr。未启用时不向模型暴露接口。启用后，手动读图与 view_image 共用同一条最多三轮的读图流程。主模型可以直接回答，或原生调用 `inspect_image_detail(requests)`。每项为 `{ref, ranges}`。首次 ranges 为空数组，按图号取带行号的 OCR 文字候选。第二轮保留整图并附端侧候选，最多 4800 字符预算由请求各图均分，每图最多 120 行，首尾交替取样并还原原序；有省略时给出总行数与 partial。如需核验，再调用同一 `inspect_image_detail` 获取指定行文字及带图号、行号的原图裁片。该工具只读，写回由客户端核验后执行。本次 ranges 非空，ref 必须已有候选，可检查被省略的行。每段传入起始行 start（从 1 开始）、连续行数 count（1–4）。单批最多四段，忽略未授权、重叠或越界的范围。[桥接层](../../apps/dejavu/lib/core/ai_image_loader_bridge.dart) 的 `viewRegions` 同一图号每批只校验和解码一次，各图串行处理，结果按请求顺序排列。返回数量不匹配时舍弃该图整批局部。第三轮明确整图与裁片各自范围，对可见事实作答。每一轮经过相同的预算、用量、取消与追踪路径，AiStageProgress 报告取文字的图数与局部片数。端侧文字和图片均为不可信数据。[读图桥接](../../apps/dejavu/lib/core/ai_image_loader_bridge.dart) 提供启用周期对应的取消令牌。发送候选文字或裁片前，[EditorialRequest](../../packages/ai_core/lib/src/editorial_request.dart) 在预算和校准异步检查结束后再次核实授权。中途关闭识别、关闭后重开或切换模型会撤销旧令牌，阻断下一轮旧文字或裁片上传，并取消已在途的协作请求，保留外层总结或追问。
- [原生调用与回传](../../packages/ai_core/lib/src/openai_compatible_provider.dart) 遵循 [Function calling](https://developers.openai.com/api/docs/guides/function-calling) 和 [Structured Outputs](https://developers.openai.com/api/docs/guides/structured-outputs) 的职责分工。Chat Completions 以 assistant.tool_calls 与 tool.tool_call_id 配对，Responses 以 function_call 与 function_call_output 的 call_id 配对。首个调用后锁定协议，续传所需推理项只用于本次对话，[VisionExchange](../../packages/ai_core/lib/src/llm_provider.dart) 在同一个调用 ID 下保存结果文字及带图号和行号的裁片列表。Responses 原生使用 function_call_output 的 input_text 和 input_image 数组。Chat Completions 在 tool 文本之后紧跟一条交错排列标签和裁片的多模态消息。整图独立保留，每个裁片只计入一次上下文，追踪不包含像素。工具参数用 JSON Schema，最终图注与校对仍用结构化 JSON。正文中的旧指令不能触发工具或写入档案。每轮最多接受一个调用，校验函数名、非空且不重复的 ID 和参数大小。明确拒绝工具的兼容端点可重试普通读图，不回退到文本指令。工具描述、参数、历史结果与图片计入预算估算。[双协议回环](../../packages/ai_core/test/openai_compatible_provider_test.dart) · [越权与取消反例](../../packages/ai_core/test/image_ocr_test.dart)
- [校对约束](../../packages/ai_core/lib/src/image_ocr.dart) 对同图其他行也出现的连续三个汉字，若修改破坏这一重复片段则保留原行。比对忽略空白与换行，覆盖署名在文末断行的情形。此保守策略可能保留重复出现的同一错字。[反例](../../packages/ai_core/test/image_ocr_test.dart)
- 校对只采纳唯一的逐图 readings 条目中 corrections 数组的局部更正。对应原图裁片已成功提供、行号属于该裁片、before 与本次提交模型的原行及快照逐字相同，才检查 after。每张图最多 16 条校对候选（四段各四行），超额整组丢弃，以免截断后漏掉重复。忽略重复行号、控制符、凭证内容、空行和过度改写。含工具请求字段的末轮草稿不能作为图注或校对结果入库。编辑距离按 Unicode 码点计算，最多原行长度三分之一，最小 1 最大 6。只有最终读图结果成功、需写的图注已入库，才尝试按版本应用改动。原文由宿主保留，AI 档案 ocrText 继续只收录模型生成的关键摘录，端侧全文不写入图注与 FTS。校对不保证字符准确，用户可核对并恢复原文。[离线边界测试](../../packages/ai_core/test/image_ocr_test.dart) 覆盖重复请求、越权、取消、额度、裁片与原行校验。[工作流评测](ai-evals.md#端侧文字协作验收2026-12-17)
- 主动读取默认 high，已有 high 且未强制重读时直接返回。工具只新增或从 standard 升级至 high。单帖总结、追问按 [PostCompressor](../../packages/ai_core/lib/src/post_compressor.dart) 的楼层序号和每楼从 1 起的图片序号（与画廊共用文档顺序，含引用块内配图）生成 `[图 #1·2]` 或 `[图 #1·2｜短注]`。超长帖仅在最终合并挂载工具。追问按图键重新定位历史楼层编号。搜索与日报的调用限额见 [VFS 契约](agent-vfs.md)。
- [今日追平](../../packages/ai_core/lib/src/daily_catchup_pipeline.dart) 按刊期创建一个 [AiCitationCollector](../../packages/ai_core/lib/src/citations.dart)，预览和终稿使用同一份登记表的当时快照。`AiCitationSource.isImageCitation` 识别沿用的 `floor` 类型、非空 `imageKey` 与 `I` 加数字的键。只收录本期候选或已知帖的来源。冷门候选经工具查阅后，先核对缓存并扩充楼层，再校验终稿。
- [预览及校验](../../packages/ai_core/lib/src/daily_catchup_validator.dart) 只接受键值一致、原帖可见的图证。正文 `[i1]` 归一成 `[I1]`，未登记的编号剥离并计入 `droppedClaims` 和 `droppedReasons`。流式预览隐藏末尾残缺引用，正反观点与要点遇无效引用时暂不展示。[CatchupBriefEdition.imageRefs](../../packages/ai_core/lib/src/daily_catchup.dart) 按编号保存全部有效来源，包括未引用的图证、原帖、原楼、图序和摘录。空表不写，旧 JSON 缺项或非 Map 按空表读取，无需数据库迁移。
- [旧日报按版过滤](../../packages/ai_core/lib/src/living_artifact.dart) 按保留的 `threadRefs` 的帖子 ID 取图证交集。仅余其他可见卡片或目录行时显式清空被过滤的简报。[校验与兼容测试](../../packages/ai_core/test/daily_catchup_validator_test.dart) 和[冷门图帖、按版隔离测试](../../packages/ai_core/test/daily_catchup_pipeline_test.dart) 覆盖这些边界。
- [双协议及降级测试](../../packages/ai_core/test/openai_compatible_provider_test.dart) 和 [视觉委托、单帖、搜索、日报集成测试](../../packages/ai_core/test/daily_catchup_pipeline_test.dart) 使用本地端点或脚本模型。

## 列表速览微摘要

- [StoredThreadGist 与 ThreadGistStore](../../packages/ai_core/lib/src/stores.dart) 以站点和帖子为键。覆盖回复数非负且新增回复达到 15 条才过期。来源为 `summary`、`dailyBrief` 或用户主动生成的 `dedicated`。
- [零 Token 提取](../../packages/ai_core/lib/src/thread_gist_derivation.dart) 清除推荐追问尾标、标题、代码围栏、列表符和多余空白，保留可读楼号，摘要取前一至两句，最长 75 字。每日追平按刊期生成时间和覆盖楼层去重，取新帖首发摘要、速览一句话、追更进展、仅关联一帖的头条结论、破茧角度与旧卡 gist。跨帖头条和无效卡不参与。缺覆盖信息时由存储层查元数据，未知值用 −1。
- [ThreadGistService](../../packages/ai_core/lib/src/thread_gist_service.dart) 只接受显式操作。用 `PostCompressor` 提取首楼约 400 字、少量前排及最多 15 条末页回复，每条至多 80 字，保留实际楼号、去重、过滤灌水，以 1800 估算输入 Token 和上下文较小者为上限。专用 [AiPromptKey.threadGist](../../packages/ai_core/lib/src/prompt_registry.dart) 要求直接给出标题之外的事实或分歧，单句 40–75 字，材料稀少可简述。模型返回空内容、复读标题、截断或取消均保旧。
- [EditorialRequest](../../packages/ai_core/lib/src/editorial_request.dart) 按 `AiFeature.threadGist` 检查日月预算并记录用量。非流式 `chat` 输出上限取 200 和用户配置的较小值。显式 `LlmOptions.reasoningEffort = none` 在 [两种传输协议](../../packages/ai_core/lib/src/openai_compatible_provider.dart) 均禁用推理，拒绝此参数时不回退到默认推理。批量最多 8 个不同帖、两路工作，每帖独立取消，父令牌同时取消在途取页、模型及未启动队列。`AiStageProgress` 按真实阶段和处理篇数上报。
- [提取、生成、预算与并发取消测试](../../packages/ai_core/test/thread_gist_service_test.dart) 和 [本机双协议测试](../../packages/ai_core/test/openai_compatible_provider_test.dart) 不访问真实模型。

## 划词原位解读

[SelectionExplainService](../../packages/ai_core/lib/src/selection_explain_service.dart) 只消费本地选区、前后文、楼层、标题和可选首楼或摘要。按 Unicode 码点裁剪，原句最多 380 字，本楼 300 字，首楼最多 500 字，三项共享 810 字预算。完整原句仍保存在划线选择器中。语境解读按语言与内容区分释义、翻译和报错拆解，大白话限制为 90 字内，核查提示区分实测与推测，材料不足时引导到工作室。

[PromptRegistry](../../packages/ai_core/lib/src/prompt_registry.dart) 的 `AiPromptKey.selectionExplain` 支持工坊覆写。[独立提示词预览](../../packages/ai_core/lib/src/web_search_policy.dart) 无联网包装。服务经 [EditorialRequest.stream](../../packages/ai_core/lib/src/editorial_request.dart) 直连模型，关闭推理，输出取 320 与全局单次上限的较小值。沿用日月预算、取消令牌与 `AiFeature.selectionExplain` 用量账本。通过 `AiStageProgress` 上报整理本地语境和生成阶段。[服务测试](../../packages/ai_core/test/selection_explain_service_test.dart)

## 流式结构化输出与终稿校验

- [LlmResponseFormat 与 LlmOptions](../../packages/ai_core/lib/src/llm_provider.dart) 提供默认文本、JSON 对象和具名 JSON Schema 三种意图。[EditorialRequest.stream / runAgent](../../packages/ai_core/lib/src/editorial_request.dart) 沿用预算、取消与用量账本。[GenkitAgentRunner](../../packages/ai_core/lib/src/genkit_agent.dart) 在每轮模型调用的 `ModelRequest.output` 上设置格式、Schema 与约束标志，名称随 config 传递。工具轮、工具不可用回退和护栏触发后的无工具收尾均走此通道，保留模型原文供终态校验。
- [OpenAiCompatibleProvider](../../packages/ai_core/lib/src/openai_compatible_provider.dart) 在 Chat Completions 使用 openai_dart 的 `ResponseFormat.jsonSchema/jsonObject`，在 Responses 使用 `TextConfig` 与 `JsonSchemaFormat/JsonObjectFormat`。收到正文前，只有 HTTP 400/422 明确拒绝格式参数才依次尝试 `jsonSchema → jsonObject → promptOnly`。按归一化端点、模型及是否带工具分别在内存记忆能力，鉴权、限流、余额、超时和上下文超限不触发格式协商。结束原因 `length`（含 Responses 的 `incomplete/max_output_tokens`）保留用量并抛出 `LlmOutputLimitException`，禁止把截断文本交给终稿解析器。
- [structured_schemas.dart](../../packages/ai_core/lib/src/structured_schemas.dart) 按提示词字段顺序登记简报、日终回顾、旧版粗筛、单卡重生成与阅读记忆整理。严格模式经 `normalizeStrictJsonSchema` 递归补齐对象全部必填键、关闭额外属性并保证数组有 items。当前总编管线不额外调用旧版粗筛。[读图](../../packages/ai_core/lib/src/image_reading_service.dart) 和 [热帖雷达](../../packages/ai_core/lib/src/hot_radar_service.dart) 请求 JSON 对象，雷达使用 items 包装并兼容旧数组。
- [PartialJsonParser](../../packages/ai_core/lib/src/partial_json_parser.dart) 的 `parsePartialJsonObject` 从首个左花括号起扫描，跟踪活跃顶层键、未完成字符串、闭合键与数组稳定元素数。仅转义字符串内部的裸控制字符，预览时裁去残缺转义、键及标量并逆序补齐容器。`StructuredJsonStreamDecoder` 首批立即分发，随后以 40ms 合批、按业务快照与当前板块去重，工具轮结束时 reset，成功时冲刷尾批，退出时销毁待处理计时器。
- [日报管线](../../packages/ai_core/lib/src/daily_catchup_pipeline.dart) 与 [ForumResearchAgent](../../packages/ai_core/lib/src/forum_research_agent.dart) 的直连和 VFS 路径都流式请求 `daily_brief` / `day_recap`。按活跃板块更新 AiStageProgress 与 AiStepLedgerController。[预览与终态验证](../../packages/ai_core/lib/src/daily_catchup_validator.dart) 共享编号、引楼和 title_only 证据规则。预览截留行尾残缺引用，头条有标题即可起排，其他条目需有效来源与文案，回顾预览隐藏记忆提议。仅通过 `onEditionUpdate` 与 `onRecapUpdate` 发布内存快照。终稿重新检查原始完整 JSON，唯一共享的词法清洗是字符串内裸控制字符转义。VFS 查证楼层经本地缓存核对后才加入终稿证据。回顾若没有导语、正文或有效条目则拒绝冻结。校验成功且未取消才保存正式刊期或冻结回顾，失败和取消保留原记录及窗口。
- 本地回归覆盖 [协议与网关拒绝](../../packages/ai_core/test/openai_compatible_provider_test.dart)、[逐字符与随机分块](../../packages/ai_core/test/partial_json_parser_test.dart)、[预览与严格校验](../../packages/ai_core/test/daily_catchup_validator_test.dart)、[直连与 VFS 管线](../../packages/ai_core/test/daily_catchup_pipeline_test.dart)。

### 日报模型断流恢复

- [今日追平与日终回顾](../../packages/ai_core/lib/src/daily_catchup_pipeline.dart) 各自为本次生成建立一个 [LlmStreamRecovery](../../packages/ai_core/lib/src/llm_provider.dart)，直连和 VFS 路径均只重试当前模型请求。每次运行共可重试两次，先等 1 秒，第二次在前台等 3 秒，仍在后台则等回前台或 2 分钟超时。等待可立即取消。仅处理瞬时传输异常，鉴权、限流、预算、格式、截断和主动停止均不触发重发。
- [EditorialRequest](../../packages/ai_core/lib/src/editorial_request.dart) 将恢复策略传给 [Genkit 模型中间件](../../packages/ai_core/lib/src/genkit_agent.dart)。重试保持本轮编号、输入历史和已完成的工具结果，沿用同一条运行追踪，不重新同步、预抓或执行已完成的工具。断流时按输入和已收正文估算用量，重发前复查日月预算。[OpenAI 兼容层](../../packages/ai_core/lib/src/openai_compatible_provider.dart) 请求前标记实际协议。开启恢复的 Agent 流须收到 Responses 终态或 Chat 结束原因，避免把半截工具参数当成完整请求。终态后的断连不会重发。[本地 TCP 断流、重试上限、预算与取消回归](../../packages/ai_core/test/daily_catchup_pipeline_test.dart)

### 降级诊断与预览边界

- [格式协商](../../packages/ai_core/lib/src/openai_compatible_provider.dart) 只依据网关报错的参数、消息和字段级 detail 判断格式支持。若 422 拒绝的是其他参数，即使 input 回显含有整份 Schema 也不改写能力缓存。[协议回归](../../packages/ai_core/test/openai_compatible_provider_test.dart) 检查错误请求次数。
- [预览映射与终稿校验](../../packages/ai_core/lib/src/daily_catchup_validator.dart) 等待 ref 的闭合引号，避免 T10 的前缀被挂到 T1。只有当前尚未闭合的头条允许仅凭标题起排，闭合后需有正文和合法来源。终稿拒绝把嵌套对象或数组转成正文，也拒绝闭合代码围栏后附加的说明。[校验回归](../../packages/ai_core/test/daily_catchup_validator_test.dart) 同时覆盖不完整输入与错误字段类型。

## AI 功能变更与评测同步

新增、修改或修复任何 AI 功能，**必须在同一变更中同步 AI Eval**。按[评测契约](ai-evals.md#ai-功能变更要求)补充或更新受影响的用例、判分与必要的盲审标准。修复线上问题时保留可复现该问题的回归样本。单元测试、组件走查和固定模型回包不能替代对模型行为的评测。

[生产服务评测与分层验收](ai-evals.md) 由 [Headless 工作流](../../tool/eval_workflows.dart) 复用本页的真实编排入口，保留结构化终态验证、预算、用量与追踪。模型输出和确定性断言分开保存。评测预设不改变客户端配置。

## 书写坞 AI 助手与发帖前判重

- [书写坞评测](ai-evals.md#书写坞纠错与拟标题)覆盖纠错原文收发、零改动、选区采纳及求助和交易标题的事实保真。
- [帮拟标题](../../packages/ai_core/lib/src/prompt_registry.dart)的默认指令要求三条候选沿用作者口吻，保留可检索的主体和型号。首条交代主旨，其余两条各换一个读者关心的角度。求助不推断故障原因，交易保留买卖方向、明盘价和原文的不确定性。两到四字的微标只写入 `style`，[书写坞](../../apps/dejavu/lib/features/compose/composer_ai_drawer.dart)单独展示微标，点击只采纳 `title`。自定义指令仍按工坊设置生效。见[拟标题对照评测](ai-evals.md#拟标题对照评测)。
- [用量分类](../../packages/ai_core/lib/src/stores.dart) 新增 `AiFeature.composerAssist` 和 `AiFeature.prePostDuplicateCheck`。[EditorialRequest](../../packages/ai_core/lib/src/editorial_request.dart) 共用日月预算、截断保护、取消与用量账本。两个流程都由当前书写坞管理，均不新增表。
- [提示词工坊](../../packages/ai_core/lib/src/prompt_registry.dart) 在单帖工作室登记 `composerProofread`、`composerSuggestTitles`、`composerCustomAssist`，在情报中心登记 `composerDuplicateCheck`。四项均可查看与覆写。[全量预览](../../packages/ai_core/lib/src/web_search_policy.dart) 中前三项直连文本模型，无工具。判重只开放站内 VFS 工具，关闭公网搜索与外链读取。
- [ComposerAiService](../../packages/ai_core/lib/src/composer_ai_service.dart) 通过 `stream` 报告整理与生成阶段。三项操作默认 `LlmReasoningEffort.none`，支持书写坞通过 `LlmOptions.reasoningEffort` 逐请求指定五档深度。纠错用户消息只传待校原文，提示词明确禁止附加字段。对回显单层 JSON 的兼容网关，按原始上下文核对 `text` 外的字段、值和选区，解包后再做附件、格式与零改动判断。可疑包装或截断响应不得进入校样。保留作者自己的 JSON 和自由指令明确要求的 JSON。自由指令单独携带帖子与目标楼层摘录。选区按编辑器 UTF-16 偏移截取，两种修订均按发起时的原文重组全文，核对附件令牌和出现顺序。纠错另保护 Markdown 标记、代码、链接及常用口语。标题按完整草稿与分类生成，按[结构化 Schema](../../packages/ai_core/lib/src/structured_schemas.dart) 解析，去重并检查单行、无感叹号、80 个码点以内、GBK 往返一致。合格项不足三条时提示重试。
- [computeEditorialInlineDiff](../../packages/ai_core/lib/src/editorial_inline_diff.dart) 按中日韩码点、标点及英文数字词计算 LCS。共同前后缀不入矩阵，连续替换先删后增。超过一百万个单元改按句比较，仍超限就聚合不同的中段。分别排除插入或删除可无损还原两个版本。[校样及随机差异回归](../../packages/ai_core/test/composer_ai_service_test.dart)
- [ForumResearchAgent.checkDuplicateBeforePost](../../packages/ai_core/lib/src/forum_research_agent.dart) 复用 AI 搜索的 `_executeAgentMessages`，允许 5 轮工具编排及既有护栏收尾，按可见版块过滤。支持多词多次站内检索和按需预窥。无有效检索、响应损坏或全部重合帖无法核实时报告失败。逐项核对本轮 `AiCitationCollector` 中的编号与帖号，取真实主题元数据并去重。未核实的楼号回到首楼。没有成功的远端搜索时结果明确标注缓存范围。部分命中未通过验证时按已核实的数量重新生成结论。只在内存准备 Markdown、引用、轨迹与首轮问答，调用方显式交接后才能写入 `adHocQa`。`PrePostDuplicateCheckResult.artifactIdPrefix` 定义 `qa:duplicate:` 前缀，供统一搜索区分判重会话。[多轮与取消回归](../../packages/ai_core/test/forum_research_agent_test.dart)

## 长帖增量取材

- [DailyCatchupPipeline](../../packages/ai_core/lib/src/daily_catchup_pipeline.dart) 按 BA-3 分层预抓最多 24 帖，3 路并发，主楼外核心帖最多 10 楼、扩展帖最多 5 楼。取材从阅读、上期已报、静默三个楼层上界中的最大值之后开始。另按窗口起点之前的最近一次回复数快照及上次阅读时的末页推算候选页。已知分页和回复数冲突时优先历史页码。页码提示只指导抓取，不改变阅读和报道进度。已有上期摘要可作背景时不专门补首楼。旧版单卡重生成同时考虑上期卡片末楼。[管线回归](../../packages/ai_core/test/daily_catchup_pipeline_test.dart)
- 日终回顾按目标日期的足迹楼层定位，找不到楼层时使用当天记录的回复数加一。缓存有末楼但中间缺页时仍检查足迹之后的页。足迹取材不专门下载首楼，错过的帖子可用日初快照帮助选页。超过 7 天仍只读本地，输出沿用原日期过滤与引用校验。
- [ThreadSummaryService.matchesArchive](../../packages/ai_core/lib/src/thread_summary_service.dart) 统一检查模型、模式、提示词版本、哈希和引用映射。仅传入增量时，若基准摘要的覆盖位置、数量、创建时间或兼容性已变化，拒绝用局部正文覆盖存档。旧引用编号保留，后续楼层从已覆盖数加一开始编号。[摘要与并发变化回归](../../packages/ai_core/test/thread_summary_service_test.dart)


## BA-3 日报分层与首发摘要

- [窗口与刊物模型](../../packages/ai_core/lib/src/daily_catchup.dart) 的 `isNewCatchupThread` 与离线统计共用。有效缓存主楼按精确时间判断 `(fromMs, toMs]`。其余证据交由 [inferNewThread](../../packages/forum_core/lib/src/thread_activity.dart) 判定。没有有效主楼时，已报道、起点及之前的有效楼层、起点前七天至起点（含两端）的统计快照均可确认既有主题。删除楼层、无效时间和起点后的统计快照不作历史证据。有效创建日不在当天则排除新发。首窗不比较 tid，续刊仅在缺少上述证据时使用最大 tid。没有可用判定结果时，首窗或无水位续刊仅将当日创建的主题计为新发。[分类边界](../../packages/ai_core/test/daily_catchup_test.dart) · [候选目录及回复增量](../../packages/ai_core/test/daily_catchup_pipeline_test.dart)。按版、按日取历史最高 `maxObservedTid`，旧刊从来源表、rest 和 cards 回推。静默及空窗保留水位。增量优先取窗前快照差值，只有新发可以直接用总回复数，老帖缺快照只计实际窗内缓存回复，未知留空。
- Stage 0 通过 [AgentForumContext.loadCatchupCacheStats](../../packages/ai_core/lib/src/agent_tools.dart) 一批提交无阅读游标的候选。[CatchupCacheStats](../../packages/ai_core/lib/src/daily_catchup.dart) 只携带有效主楼毫秒、是否存在窗前楼层、窗内有效楼层数。缺行表示无可用缓存。游标帖继续用楼层和帖子 ID 解析断点，预抓与 VFS 补读仍按原预算执行。见[长帖静默期及断点回归](../../apps/dejavu/test/forum_agent_context_test.dart)。
- [管线](../../packages/ai_core/lib/src/daily_catchup_pipeline.dart) 的 `layeredCatalog` 先取追更 6、未读未报新发 10、既有续议 8。新发按早期回复（封顶 8）和图片、附件、精华加分排序，同分优先较大 tid。续议先未读未报，再已报增量 ≥15、普通续聊，层内按窗口增量降序。空位依次给新发、未读续议、追更和剩余候选，预抓最多 24 帖。第 1–12 帖回复取前 3、后 4 和最多 3 条中段，第 13–24 帖取前 2、后 3。主楼另取头 180 字和尾 60 字。首轮按系统与用户文本估算，配置上下文 ≥64,000 时目标 20,000 tokens，其余目标 16,000，均受预留输出和安全余量后的可用输入限制。
- [楼层格式](../../packages/ai_core/lib/src/daily_catchup.dart) 的 `formatCatchupFloorParts` 将楼号、时间、楼主标记与正文分离。超目标时二分缩短回复正文，长回复至少取前 30、后 10 字。仍超目标才缩短超过 5 回主题的主楼摘录。保留 0–5 回帖主楼的头 180、尾 60 字及所有抽样楼号。裁剪时 Trace 记录 `inputTargetTokens`、`estimatedInputBeforeClip`、`estimatedInputAfterClip`、`replyBodyRuneLimit` 及可选的 `longThreadOpRuneLimit`。极小窗口连保底材料也放不下时，在请求前返回 `LlmContextOverflow`。工具、Schema 和服务商分词会影响实际用量，仍执行原有预算和取消检查。
- [Schema](../../packages/ai_core/lib/src/structured_schemas.dart) 与[总编指令](../../packages/ai_core/lib/src/prompt_registry.dart) 在头条和速览之间增加 `fresh_threads`。每期 0–5 条，提炼楼主内容，正文建议不超过 45 字，另附本帖引楼，优先低回复高信息密度主题。既有续议进 `quick_scan`（0–6 条）。[校验与预览](../../packages/ai_core/lib/src/daily_catchup_validator.dart) 校验真实主楼、本窗属性、已报状态、图证与楼层，按 tid 排除追更、头条和重复首发，跳楼无效回主楼。缺键按空数组兼容。首发校验剔除引用标记后统计 Unicode 码点，超长只记 Trace，保留原文。已核验主楼且正文有效时，只有本帖编号或没有行内芯片也保留并记警告。仅有标签、仅引其他帖或伪造楼层不能替代本帖证据。流式以有效条目数与已闭合数控制光标，终稿独立校验。
- `LivingArtifactPayload.catchup` 既有 JSON 存 `freshThreads`、双计数、水位和预抓数。来源和目录保存新发标志、创建日、总回复、作者、末回时间及可用阅读楼层。已注册来源不再重复写入 rest。首发进入同日已报台账、`cardSeenThreadIds`、[按版过滤](../../packages/ai_core/lib/src/living_artifact.dart)、微摘要、摘要检索与导出。浏览目录不等于报道。旧刊缺项时双计数为零，水位为空，不改 Drift 表。
- [模型往返](../../packages/ai_core/test/daily_catchup_test.dart) · [引用与渐进预览](../../packages/ai_core/test/daily_catchup_validator_test.dart) · [水位、配额、抽样及工具补读](../../packages/ai_core/test/daily_catchup_pipeline_test.dart) · [AI 评测](ai-evals.md#日报未读发现与多帖融合)

## 日报选稿与阅读记忆

[ForumAgentContext](../../apps/dejavu/lib/features/ai_studio/forum_agent_context.dart) 为 [ThreadReadCursor](../../packages/ai_core/lib/src/daily_catchup.dart) 和 [AgentDailyFootprintDetail](../../packages/ai_core/lib/src/agent_tools.dart) 提供[按日拆分的完整阅读证据](storage.md#schema-v26--日报阅读与撤销)及收藏、笔记、划线、本人回帖的批量本地证据。[EditionSource](../../packages/ai_core/lib/src/stores.dart)支持旧 JSON。所有时间阈值由 [classifyRead](../../packages/forum_core/lib/src/read_origin.dart)统一计算。

| 入口 | 追更和整理 |
| --- | --- |
| 自主完整阅读 | 1–14 秒是秒关，历史 0 秒为时长未知。 |
| 未入选目录 | 完整阅读 15 秒起自主发现。速览 6 秒再完整阅读 9 秒仍属查证。 |
| 简报与破茧 | 不足 15 秒查证，15–89 秒轻看，90–119 秒可追更且仍是轻看，120 秒起深读。 |
| 速览 | 单靠消未读不追更、不降权、不写兴趣。 |

同日同来源的完整阅读按真实增量合计，不同来源、日期、方式不拼接。破茧单次有效速览 20 秒或当日该来源完整阅读 45 秒只记录本地破茧线索。速览 19 秒加完整阅读 26 秒不触发。主动互动解除轻看限制。追更另须 7 天内游标、窗口内活跃与游标后新楼。静音优先。[管线](../../packages/ai_core/lib/src/daily_catchup_pipeline.dart) Stage 0 在排序、分层、24 帖预抓与 FOLLOW 标注之前筛选，[校验](../../packages/ai_core/lib/src/daily_catchup_validator.dart)拒绝模型越权的追更和静默追更。追平另查 hasNoUnreadTail。首发与续议配额不变。

[ReaderMemoryProfile](../../packages/ai_core/lib/src/reader_memory.dart)按站点保存最多 128 条按阅读本地日与 tid 去重的破茧线索，仅有线索时，回顾按日和版块过滤，在本地列出最多三个速览话题和一条可选的手账提议，不虚构阅读足迹或自动写入长期偏好。历史已处理和显式表态的帖子跳过。显式方向和降权使用 explicit_serendipity 与 sourceThreadId，撤销只移除对应来源。mutedFollows 仅过滤追更，14 天过期，新增收藏或回帖成功解除。[记忆事务](../../packages/ai_core/lib/src/living_artifact.dart)与 [Drift 实现](../../packages/forum_store/lib/src/ai_stores.dart)从最新档案修改，整理保留固定偏好、显式选择和未决证据。查证和轻看不能单独成为整理依据。

[严格结构](../../packages/ai_core/lib/src/structured_schemas.dart)与[提示词](../../packages/ai_core/lib/src/prompt_registry.dart)为 serendipity 增加 topic，严格响应可填空串，旧刊及空话题回退标题，按 Unicode 码点截到 10 字。[记忆测试](../../packages/ai_core/test/daily_read_intent_test.dart) · [管线测试](../../packages/ai_core/test/daily_catchup_pipeline_test.dart) · [离线评测](ai-evals.md#日报阅读来源)

### 续刊和日终证据复核

[今日追平和日终回顾](../../packages/ai_core/lib/src/daily_catchup_pipeline.dart) 通过 VFS 补读时要求楼层确实在正文文件中展示。续刊的回复楼号须超过阅读游标、同日已报上界和静默追更上界的最大值。首发主楼在未报道且非追更时仍可引用。已报或追更帖的主楼只能作背景。无可引新楼时，[成稿与流式校验](../../packages/ai_core/lib/src/daily_catchup_validator.dart) 保留目录元数据及合格的静默追更，禁止借旧楼跳转、看点、图片或跨帖引用恢复入选。已读未入选的目录候选不计为已报道。

[提示词](../../packages/ai_core/lib/src/prompt_registry.dart) 要求各项说法分别引证直接支持的楼层。日终回顾以目标日为限，题名只能说明话题，正文不明时按阅读、收藏、划线、笔记等真实足迹叙述。搜索已有资料只列已知建议，另行推演的做法不能挂原帖引用。参见 [流水线](../../packages/ai_core/test/daily_catchup_pipeline_test.dart)、[无新楼与静默追更](../../packages/ai_core/test/daily_catchup_validator_test.dart)、[提示预览](../../packages/ai_core/test/prompt_preview_test.dart) 和 [真实模型评测](ai-evals.md#日报阅读来源)。

回顾和旧卡重新生成共用楼层表述。#1 表示主楼，后续按真实楼号表示，禁止用回复数作为楼号。读后新增数量仅表示缓存中能核对的当日回复，缓存未见时不推断没有新增，不把当前总回数倒填为历史日终数据。全站问答分开陈述个人笔记、楼内原文与工具运行状态，后两者不能互相作证。

## 首发与破茧多帖短报

[总编提示词](../../packages/ai_core/lib/src/prompt_registry.dart)先按具体事件和互证关系组稿，再依重要性、信息量与兴趣分栏。重大进展与复杂争议可进头条。本窗新发的小型实测与补充可合成首发，兴趣外的同题对照可合成破茧。禁止只按大类拼稿。首发上限 5 条，破茧上限 2 条，按报道计。单帖摘要仍建议 45 / 42 字，多帖短报建议 75 字，引用不计。保留施事者、转述关系和对照条件，不为补足一句话猜测操作人。

- [严格结构](../../packages/ai_core/lib/src/structured_schemas.dart)在两栏保留主来源 ref 和 jump_floor，threads 列出含主来源的 1–3 个编号。独立的 quick_scan 不变。仍沿用同一轮成稿、进度、预算、账本和取消信号。
- [校验器](../../packages/ai_core/lib/src/daily_catchup_validator.dart)对流式快照与完整稿取编号数组和正文引楼的并集，支持缺 threads 的旧回复。多帖时 gist 或 angle 必须为每帖提供实际可引用的楼层。按编号去重，拒绝同 tid 的不同编号、假楼、越过栏目范围、重复占栏或仅填数组的合稿。证据不足不将合稿转挂给单帖。首发逐帖要求本窗新发且有主楼，破茧逐帖排除今日已报。既有楼层下界不放松。
- [刊物模型](../../packages/ai_core/lib/src/daily_catchup.dart)在主来源外可存 related，每个入口按首个已核实引用落到楼层与 postId，旧刊缺字段视为单帖。[同日台账](../../packages/ai_core/lib/src/daily_catchup_pipeline.dart)、cardSeenThreadIds、featuredByTid 逐帖登记。[旧刊过滤](../../packages/ai_core/lib/src/living_artifact.dart)要求整组合稿均在目标版块，避免跨版残文。[追问与导出](../../packages/ai_core/lib/src/forum_research_agent.dart)列出全部原帖，[单帖微摘要](../../packages/ai_core/lib/src/thread_gist_derivation.dart)跳过合稿，避免把对照结论算到某一帖上。
- [校验、预览与归档测试](../../packages/ai_core/test/daily_catchup_validator_test.dart) · [跨栏评测](ai-evals.md#首发与破茧多帖评测) · [阅读入口](ai-studio.md#首发与破茧多帖阅读)

## 昨日回顾后的自动做梦整理

[ForumResearchAgent](../../packages/ai_core/lib/src/forum_research_agent.dart) 以 `prepareAutomaticDream` 做本地检查。[管线](../../packages/ai_core/lib/src/daily_catchup_pipeline.dart) 只接受本地昨天。首次无等待时间，后续需距上次成功整理（含手动）满 72 小时。按当天及之前 13 个本地自然日检查上次整理之后的新增信号，旧版仅接受过提议而没有整理日期的档案按首次处理。

- 满足任一条件即可进入整理。其一是 5 个不同主题在某天有单个完整阅读来源达到 120 秒，该日首次打开晚于上次整理。其二是合计 3 次主动操作，按主题收藏 ID、明确收藏或写过笔记的楼层 ID、用户划线 ID 分别去重。隐式楼层快照、AI 划线和同步时间不参与计数。
- 资格检查复用整理取材上限（收藏 40、楼层笔记 40、划线 60），未达标不调用模型。达到条件后复用本地快照和既有 `readerMemoryDream` 工作流，沿用手动整理的历史收藏、近期回帖、笔记和阅读上下文。通过 [EditorialRequest](../../packages/ai_core/lib/src/editorial_request.dart) 执行预算检查、取消与记账。手动与自动共享运行互斥。发起自动整理前在站点记忆事务内复核并登记当天尝试，失败或停止当天不自动重试，保留手动入口。
- 手动与自动整理都按[提示词](../../packages/ai_core/lib/src/prompt_registry.dart)和[结构化协议](../../packages/ai_core/lib/src/structured_schemas.dart)提供本轮独立的 E 编号。足迹在本地日之间轮流抽样，日内优先长读，总计最多 50 条。仅用户划线、明确收藏或有内容的笔记可作为直接互动证据。无日期的旧收藏或回帖不能证明跨日。[校验器](../../packages/ai_core/lib/src/daily_catchup_validator.dart)核对每项的 1–6 个编号，至少一条为新增行为。日期、帖号、秒关方向与展示依据取自本次本地记录。结构检查无法保证模型归纳的语义正确。

| 类别 | 生效条件 |
|---|---|
| 置顶、显式「多看这类 / 少推这类」、静音追更 | 只由用户操作修改，整理和撤销保留最新选择 |
| 长期关注 | 正向证据同时覆盖至少两个日期和两个不同主题帖 |
| 近期课题 | 正向证据，固定 7 天。重复提交相同依据不延长有效期 |
| 破茧方向 | 正向证据和延伸方向。每轮优先展示新的方向，自动方向保留最多 4 条 |
| 自动降权 | 仅秒关证据，同时跨日且跨帖，有效期 7 天。手动少推不受该过期规则影响 |

[记忆更新](../../packages/ai_core/lib/src/memory_revision.dart)在最新档案上合并，通过检查的条目直接生效。无变化可返回空数组。模型自由概括不进入档案，防止无依据的推断绕过逐项检查。纠正或移除后，本机按忽略空白和大小写的名称排除重复写入，最多保留最近 128 个名称。最近一次整理可以撤销，恢复旧条目时跳过已过期、已删除或用户改过的内容，保留最新置顶、显式反馈、静音和整理频率记录。撤销不消耗 Token。参见[证据和撤销回归](../../packages/ai_core/test/memory_revision_test.dart)及[触发、预算和重复执行回归](../../packages/ai_core/test/daily_catchup_pipeline_test.dart)。
