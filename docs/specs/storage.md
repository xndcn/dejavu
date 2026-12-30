# 本地存储与响应式同步（`forum_store`）

> 状态：Schema v35（列表加分与标题高亮，v34 系统消息，v33 正文 OCR 来源质量，v32 媒体缓存与 AI 中断任务，v31 图片文字档案，v30 端侧图片文字检索，v29 回复提醒未读持久化，v28 回复提醒历史，v27 历史未读标记，v26 阅读来源、分来源完整阅读计时和撤销版本，v25 保存上次已知末页与末楼，v24 划线增加来源与解读模式，v23 新增列表微摘要，v22 新增 AI 读图档案，v21 新增 `board_list_page_cache` 持久化冻结版块「最新」分页快照，配合 `watchThreadList(..., deferRevalidationCommit)` 与 `commitThreadListPage` 彻底隔离后台 SWR 复核、AI 情报同步与增速采样对「最新」列表的跨重启污染；支持 v1–v34 数据库升级）
> 核对日期：2026-12-25
> 上游设计：[`docs/architecture.md`](../architecture.md) 第 6 节

## 持久化边界

论坛业务数据及其派生数据优先使用 SQLite，由 Drift 管理表结构和升级。该约定涵盖可查询内容、媒体索引、元数据、可恢复的 AI 任务等结构化缓存。按查询、更新和淘汰的粒度分行，复杂字段可在表内编码为 JSON。SharedPreferences 用于用户偏好，新增业务缓存不写入偏好。

**如果要把这类数据单独保存为文件，必须先取得开发者明确确认。** 确认前说明为什么需要文件、保存位置、敏感性、容量上限以及清理和恢复方式。现有图片和模型资源、Cookie 与密钥存储、崩溃记录、临时文件及用户主动导出的文件沿用各自契约。

**开发者确认的例外**　公共模型价格目录由 [ModelPriceCatalogFile](../../apps/dejavu/lib/core/model_price_catalog_file.dart) 存在应用支持目录 `models.dev.json`，供离线切换模型查价。上限 24 MiB，只存公共报价、提供方主机映射、同步时间和可选镜像时间，禁止写入用户端点配置、凭证或论坛内容。手动更新时在同一文件系统暂存、刷盘后重命名替换，仅保留一份当前目录。失败或取消时清理暂存文件并保留旧版本。缺失、损坏或超限时仍可使用已保存的单价，用户可再次手动更新。无旧缓存导入。[目录回归](../../apps/dejavu/test/model_price_catalog_file_test.dart)

**开发者确认的例外**　语义搜索的向量存在应用支持目录 `semantic-v1/index.sqlite`，与主库分开，便于单独删除和重建。它只存向量、内容标识和指纹，不存原文。清理和重建规则见[向量库](semantic-search.md#向量库)。

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| Drift 38 表定义与数据库（Schema v35，支持 v1–v34 数据库升级） | [`tables.dart`](../../packages/forum_store/lib/src/tables.dart)、[`database.dart`](../../packages/forum_store/lib/src/database.dart) | `packages/forum_store/test/forum_store_test.dart`、`intelligence_stores_test.dart`、`collections_store_test.dart`、`profile_stats_store_test.dart`、`ai_stores_test.dart` |
| 图片尺寸、缩略图角色和视频元数据 | [MediaCacheStore](../../packages/forum_store/lib/src/media_cache_store.dart) | [数据库重开与隔离](../../packages/forum_store/test/runtime_storage_test.dart)、[图片](../../apps/dejavu/test/forum_image_store_test.dart)、[视频](../../apps/dejavu/test/editorial_video_test.dart) |
| AI 中断任务 | [AiRuntimeStore](../../packages/forum_store/lib/src/ai_runtime_store.dart) | [事务和失败恢复](../../packages/forum_store/test/runtime_storage_test.dart)、[任务生命周期](../../apps/dejavu/test/ai_task_lifecycle_test.dart)、[价格与偏好](../../apps/dejavu/test/settings_test.dart) |
| 主题收藏镜像、本机楼层永久快照与多色划线存储（`CollectionsStore`） | [`collections_store.dart`](../../packages/forum_store/lib/src/collections_store.dart) | `packages/forum_store/test/collections_store_test.dart` |
| 响应式 Repository 与 SWR | [`forum_repository.dart`](../../packages/forum_store/lib/src/forum_repository.dart)、[`revalidation_policy.dart`](../../packages/forum_store/lib/src/revalidation_policy.dart) | `forum_store_test.dart` |
| `ForumRepository.resolveReplyLanding` 从上次已知末页按打开时间找首条新回、末楼回退与离线缓存 | [`forum_repository.dart`](../../packages/forum_store/lib/src/forum_repository.dart) | `forum_store_test.dart` |
| 按楼层 ID 批量读取缓存及按版本重解析 | [`ForumRepository.loadCachedPostsByIds`](../../packages/forum_store/lib/src/forum_repository.dart) | `forum_store_test.dart`、`apps/dejavu/test/reader_test.dart` |
| 按页号一次性读取主题全部本地稀疏缓存页（零网络、删楼过滤、重叠按新页覆盖） | [`ForumRepository.loadCachedThreadPages`](../../packages/forum_store/lib/src/forum_repository.dart) | `forum_store_test.dart` |
| 站内引用帖本地元信息批量查询（零网络查 `thread_meta` + 首楼摘录 + 阅读断点） | [`ForumRepository.loadCachedThreadLinkMetas`](../../packages/forum_store/lib/src/forum_repository.dart) | `forum_store_test.dart` |
| 本地阅读洞察、足迹、成员全量发言库/行为统计、成员本地交集与档案 SWR 缓存 | [`profile_stats_store.dart`](../../packages/forum_store/lib/src/profile_stats_store.dart) | `packages/forum_store/test/profile_stats_store_test.dart` |
| 编辑/删除区间校正与免网重解析 | [`page_reconciler.dart`](../../packages/forum_store/lib/src/page_reconciler.dart)、[`reparser.dart`](../../packages/forum_store/lib/src/reparser.dart) | `forum_store_test.dart` |
| 并发调度与统一预取 | [`request_scheduler.dart`](../../packages/forum_store/lib/src/request_scheduler.dart)、[`prefetcher.dart`](../../packages/forum_store/lib/src/prefetcher.dart) | `forum_store_test.dart` |
| 请求合并、本地优先与缓存有效期（详见 [`cache.md`](cache.md)） | [`single_flight.dart`](../../packages/forum_store/lib/src/single_flight.dart)、[`memory_cache.dart`](../../packages/forum_store/lib/src/memory_cache.dart)、[`forum_repository.dart`](../../packages/forum_store/lib/src/forum_repository.dart) | `request_coalescing_test.dart` |
| 容量淘汰与历史清理（先用页计数上界跳过全表统计） | [`cache_evictor.dart`](../../packages/forum_store/lib/src/cache_evictor.dart) | `forum_store_test.dart`、[`read_path_test.dart`](../../packages/forum_store/test/read_path_test.dart) |
| 只读全帖概览 `loadCachedThreadOutline`、低版本楼层批量重解析 `BatchRawHtmlReparser`、单列楼层号 `cachedPostFloor` | [`forum_repository.dart`](../../packages/forum_store/lib/src/forum_repository.dart)、[`reparser.dart`](../../packages/forum_store/lib/src/reparser.dart) | [`read_path_test.dart`](../../packages/forum_store/test/read_path_test.dart) |

## 关键契约
- [ForumRepository.countLocalWindowActivityBreakdown](../../packages/forum_store/lib/src/forum_repository.dart) 在当前站点和目标版块内筛选 `(fromMs,toMs]` 非置顶主题，通过 `loadThreadsActiveInWindow` 取数（默认上限 300，非正数显式省略 LIMIT，追平条传 0 统计全部），与日报共用 `loadCatchupCacheStats`，每批最多 400 个 tid，分批检查取消。在站点内按 tid 分组，仅对未删除楼层计算起点及之前的有效楼数、有效主楼时间与窗内楼数。时间戳须为正数。按相同批量从本站 `thread_stat_snapshot` 仅投影起点前七天至起点（含两端）的去重 tid，快照回复数为零也可证明当时已有该主题。与 [ForumAgentContext](../../apps/dejavu/lib/features/ai_studio/forum_agent_context.dart) 共用 `kCatchupSnapshotLookback`。复用 [isNewCatchupThread](../../packages/ai_core/lib/src/daily_catchup.dart) 和当日水位。仅返回新发和续议两个计数，零网络、无正文反序列化、无写入。日报首发摘要随原 JSON 存取，[SQL 投影](../../packages/forum_store/lib/src/agent_sql_executor.dart) 也保留摘要文本。见[边界回归](../../packages/forum_store/test/forum_store_test.dart)。
- 单事务内执行旧快照读取、`PageReconciler` 校正与落盘，消除并发写竞态。
- 删除校正仅针对严格落在 `(lo, hi)` 区间内且本次未出现的楼层；页边界与区间外楼层永不误标删除。
- `loadCachedPostsByIds` 按站点、主题和楼层 ID 读取 `post_cache`，返回以楼层 ID 为键的命中项，并保留删除标记。查询零网络，和普通缓存页共享 `_rowToPost`。旧版正文按对应适配器的解析器版本从 `raw_html` 重建，写回时核对原 HTML 和旧版本，保护并发更新的缓存。预取先于本地读取时也按同一解析器版本比较内容指纹，避免把解析升级计为楼层编辑。
- `watchReadStates` 与 `watchSummarizedThreadIds` 基于 Drift 持续响应式流，支持桌面 Master-Detail 跨栏实时联动。
- [ForumRepository.loadCachedReplyTail 与 resolveReplyLanding](../../packages/forum_store/lib/src/forum_repository.dart) 先从页码最大的可读本地页预览。查找新回复时，`ReadProgress._replyStartPage` 优先取进入快照的有效 `lastTailPage`，缺失时用上次打开时的非负 `lastReadReplyCount ~/ 50 + 1` 估算（4D4Y 每页 50 楼，回复数不含首楼）。估算仅决定从哪页开始复核，不写入断点。即使缓存仍有效，也向论坛核对起始页与相邻分界页。页内有新旧分界时立即返回。只有旧回复且总页数增长时复核下一页。整页都是新回复时向前逐页复核，直到找到分界或首页；页数缩减时采信论坛实际分页。严格晚于 `lastOpenedAt` 的现存回复才计入新回，排除首楼。时间缺失时可用已保存的末楼 ID 确认旧楼。
- 历史页码与回复数均不可用、页码已失效或连续两页都早于上次打开时间且仍有后页时，按论坛分页重新定位。首次访问直达末楼，旧记录按时间向前扩大范围再二分，时间不明时逐页核对。首次取页遇到网络异常可换一次入口，登录、权限、限流和解析错误不触发切换。所有请求共享取消信号。失败时只检查连续缓存并保留错误，预览与定位均不写断点或版块列表快照。[跨页、删楼、网络回退与取消回归](../../packages/forum_store/test/forum_store_test.dart)
- `CacheEvictor` 默认阈值 200 MiB，按 UTF-8 逻辑字节估算并按最久未读整帖淘汰，**永不淘汰 `read_state`、`reading_activity`、`ai_summary`、`ai_daily_digest`、`llm_usage_log`**。`evictIfNeeded` 先取 `estimateCacheBytesUpperBound`（`(page_count − freelist_count) × page_size` 加 `thread_page` 行数 × 64，不低于逻辑字节），不超过阈值即返回，不执行全表 `SUM(LENGTH(…))`。
- **读取路径的解码与重解析**：缓存行整批解码；低于当前 `parser_version` 的楼层整批重解析，重解析器实现 `BatchRawHtmlReparser` 时一次 Isolate 往返，回写在一个事务内完成（仍以 `raw_html` 与原版本号为条件，并发写入优先）。只服务概览的全帖读取用 `loadCachedThreadOutline`：不取 `raw_html`、作者预览与编辑元数据，不重解析不写库，按 `(sort_key, post_id)` 键集每块 400 行，单块达到 `backgroundDecodeThreshold`（默认 300）时在后台 Isolate 解码；返回的 `Post.rawHtml` 为空。规则见 [`perf.md`](perf.md)。
- `reading_activity` 按本地 `dateKey + hourBucket (0..23)` 聚合打开帖数与有效阅读秒数（90 秒闲置暂停防挂机），支撑星期一对齐的近 12/16 周 GitHub 风格热力图、`currentStreakDays`（截至今日或昨日的连续阅读天数）、`activeDaysInWindow`（窗口活跃天数）与昼夜光带 24h 阅读节律。版块占比使用阅读断点关联主题元数据，按帖子实际版块 ID 分组，缺失版块信息单列为未知。

- Schema v3 升级时按站点、本地日期和小时把已有阅读断点回填为打开次数。同一桶取实测次数和历史断点数的较大值，保留有效秒数。数据库版本保证回填只执行一次。热力图和七日窗口按本地日历日取值，跨夏令时仍有连续的 56 个日期。[迁移与时区测试](../../packages/forum_store/test/profile_stats_store_test.dart)
- 楼层作者预览随正文写入可空的 `post_cache.author_preview_json`。旧缓存可直接读取，收到新预览后补全。足迹在尚无版块列表元数据时使用阅读断点记录的已知回复数。成员档案的已读总数按完整集合统计，交易主题按原版 ID 分别计数，预览仍限量读取。[缓存读写](../../packages/forum_store/lib/src/forum_repository.dart)、[足迹查询](../../packages/forum_store/lib/src/profile_stats_store.dart)

- Schema v4 增加 `member_topic_page`。作者搜索按站点、作者和页号保存服务端实际返回的有序结果、总数和分页游标。重启可恢复连续的缓存页；新搜索失败保留旧结果，首页成员和顺序未变的后台刷新保留后续页，显式刷新成功或结果集变化后重新分页。[Repository](../../packages/forum_store/lib/src/forum_repository.dart)、[迁移及离线回归](../../packages/forum_store/test/profile_stats_store_test.dart)
- 显式标记已读在单事务内补齐缺失的主题元数据并保存断点；版块列表归属和现有断点保留。旧版已有断点但缺少元数据时，足迹按帖子 ID 提供续读入口。

## 取数、缓存与请求合并

正文页单飞、列表与搜索合并、本地优先读取、各缓存有效期与新增取数入口检查清单统一见 [`cache.md`](cache.md)。本文件只描述表结构与落盘语义。

[ForumRepository.cachedFloorExcerpt](../../packages/forum_store/lib/src/forum_repository.dart) 在 AI 搜索或单帖工作室点选具体楼层后查询。限定站点、主题、正楼号与未删除行，最多取两行判断唯一性，只投影 `plain_text` 的前 240 个字符。零网络，不解析 HTML 或全帖，缺失或冲突时返回空串。[读取回归](../../packages/forum_store/test/read_path_test.dart)

## Schema v5 与用户资产

- v4 已使用 12 张表。v5 新增 `daily_read_log`、`ai_thread_qa_session`、`ai_prompt_override`、`ai_watchlist_topic`、`ai_daily_recap`、`ai_topic_broadsheet`、`ai_watchlist_briefing`，为 `ai_summary` 增加默认空串的 `prompt_hash`。升级保留每帖最近一次旧断点能证明的本地日期。此前被覆盖的打开时间无法重建。[迁移](../../packages/forum_store/lib/src/database.dart)
- `saveReadProgress` 在同一事务内更新阅读断点和本地自然日足迹，保留当天首次打开时间。跨日重开保留前一天最后读到的楼层与已知回复数。缺少日记录时按本地午夜边界查询旧断点。`fetchThreadsInTimeWindow` 与 `refreshThreadList(..., updateListCache: false)`（供增速榜采样与日报增量同步使用）只记录元数据及速度快照，保留默认列表的页号、总页数与刷新时间，绝不覆盖「最新」列表页缓存。预窥只走正文缓存路径。[Repository](../../packages/forum_store/lib/src/forum_repository.dart) · [跨日与缓存隔离测试](../../packages/forum_store/test/forum_store_test.dart)
- 容量淘汰和清理正文缓存仅删除 `post_cache`、`thread_page`。七张新增表、阅读断点和活动、历史摘要与简报、用量账本均保留。会话写入比较之前读取的版本，防止慢请求覆盖新对话。[Drift Stores](../../packages/forum_store/lib/src/ai_stores.dart) · [重启与整帖淘汰回归](../../packages/forum_store/test/intelligence_stores_test.dart)

- `watchThreadPage` 接受操作级取消信号，并传给调度器和适配器。SWR 在请求撤销后停止发布结果，取消订阅可在传输失败后正常完成。[实现](../../packages/forum_store/lib/src/forum_repository.dart) · [在途取消与活动请求失败测试](../../packages/forum_store/test/forum_store_test.dart)

- [DriftThreadQaStore](../../packages/forum_store/lib/src/ai_stores.dart) 恢复动态芯片时复用新回答的追问解析规则；无需重写旧数据库，已完成轮次的原问题和引用映射均保留。[测试](../../packages/forum_store/test/intelligence_stores_test.dart)

## Schema v6 与附件

- `thread_meta.has_attachment` 随 v6 迁移新增，既有主题默认为 false。版块列表和时间窗口写入独立的附图与附件位，正文回填保留列表标记。成员缓存交集读回两个标记，成员搜索页继续使用兼容的 JSON 记录。[数据库](../../packages/forum_store/lib/src/database.dart) · [Repository](../../packages/forum_store/lib/src/forum_repository.dart) · [v5 升级回归](../../packages/forum_store/test/profile_stats_store_test.dart)
- Parser v3 在读取低版本正文缓存时从 `raw_html` 恢复行内附件。网络刷新仍持久化最新可用签名和下载次数。签名和计数变化保持正文编辑指纹稳定。[重解析与落盘](../../packages/forum_store/lib/src/forum_repository.dart)

## 调试器的只读视图与写入边界

[StorageInspector](../../packages/forum_store/lib/src/storage_inspector.dart) 按固定白名单暴露表统计和分页内容。统计为列值逻辑字节估算，分页搜索按绑定参数匹配字面子串。仅六张缓存表可整表清理，其他名称一律拒绝。按帖清理以站点与主题为键，在同一事务删除正文和分页。重解析预览只读，写回时核对原 HTML；整帖写回共享事务。SWR 视图按本地列表和帖子页的抓取时间、页型与 TTL 计算剩余时间。[存储回归](../../packages/forum_store/test/storage_inspector_test.dart)

[RequestScheduler](../../packages/forum_store/lib/src/request_scheduler.dart) 提供即时 snapshot 与广播 snapshots，包括两级队列、并发、累计退避和最近发起时间。[Prefetcher](../../packages/forum_store/lib/src/prefetcher.dart) 暴露只读在途键。手动历史清理调用 [HistoryPruner](../../packages/forum_store/lib/src/cache_evictor.dart) 的保留账本选项，后台定期维护仍执行既有保留期限。冷却等待期间取消请求会立即让出并发名额，等待时长经 `ForumRequestContext.onRateLimited` 告知发起方。

在途预取键于开始及结束时广播变化。调度器在排队时保留请求上下文，后台 SWR 刷新和预取在跨队列执行时仍保持各自的标识。[调度上下文](../../packages/forum_core/lib/src/request_context.dart) · [SWR 发起点](../../packages/forum_store/lib/src/forum_repository.dart)

- [主题作者的缓存来源](../../packages/forum_store/lib/src/forum_repository.dart)：后页可以先写入正文，但只有首楼或论坛列表能确认楼主。读取旧缓存时跳过仅由后页推断的作者，后续取得首楼时校正主题元数据。[存储回归](../../packages/forum_store/test/forum_store_test.dart)

## 应用侧配图缓存

[ForumImageStore](../../apps/dejavu/lib/core/forum_image_store.dart) 在应用缓存目录的 `post_images/` 保存附件图像。下载写入临时文件，核对已知响应长度、PNG/WebP 文件结构与首帧可解码性，原子重命名后才发布就绪状态。复用就绪状态时核对文件存在性和字节数，失效文件参与同一 URL 的重新下载。已落盘原图优先于缩略图，晋升时清理仅作缩略图的文件和 Flutter 解码缓存。一个 URL 同时用作另一附件的原图时，保留其文件与已持久化的原图角色。尺寸索引独立于字节淘汰，持久保存有限条目的纵横比与格式信息供首帧布局。初始化统计图片字节数，纳入待校验文件，下载替换、失效和删除按字节差维护总量。保存后仅在超过默认 300 MiB 时触发按文件访问时间修剪。显式维护和设置页统计仍以实际目录为准。启动不等待配图缓存：组合根在首帧光栅化后发起索引读取，提前到达的显式请求可先触发读取（SQLite 查询本站索引，后台 isolate 列目录并按文件键和字节数核对），读完前同步查询（`cached`、`imageInfo`、`watch`）返回空，所有请求、登记、容量修剪与清空都先等待 `ready`，所以已落盘的文件不会被重新下载，也不会在清空后被迟到的索引合并复活。索引合入后，早先发出的 `watch` 监听切换为就绪并递增 `revision`。索引未描述的文件（旧版本或损坏的索引）在首帧光栅化后逐个空闲校验，校验后批量写入变更项；某个 URL 在校验前被请求时先校验该文件，通过即复用，不通过才下载。AVIF 以容器标记识别，后台完成首帧校验并向正文与画廊提供解码后的首帧，缓存和导出继续共用原始容器。

正文可见任务、画廊查看和手动保存以规范化 URL 共享在途请求及字节状态。每次下载诊断中的 `writtenBytes` 只统计临时文件成功完成的写入，不含内存缓冲，也不保证刷新后仍有文件可用。`remainingBytes` 按已知总长度减实际接收量计算。续传按已保留的前缀加本次接收量计算进度，终态清理临时文件。缩略图默认四路并发，原图默认两路，手动与画廊优先于可见正文，可见正文优先于后台。视口按 URL 和组件登记需求，最后一个可见组件离开时撤回尚未开始的自动请求，保留其他组件、画廊或显式请求仍需的任务。在途缩略图继续接收，可见或手动请求的缩略图在超时、连接中断、已知长度短收或 HTTP 502/503/504 时最多原位重试一次，共享同一队列槽和取消令牌。默认图片连接超时上限 10 秒，传输层按选路历史采用 3–5 秒握手预算且不超过调用方值；缩略图等响应头与等待后续数据的接收超时上限分别为 6 秒，不是整次下载上限。响应头等待由传输层按首字节/握手历史在 4–15 秒内自适应（无历史时缩略图 6 秒上限、原图 8 秒），正文另由首字节或 TCP+TLS EWMA 计算 2–5 秒空闲预算，消费端本地暂停不计停顿；达到预算即主动结束本次尝试并原地续传剩余区间。`RequestTimeouts` 另设低速窗口与整体 deadline（缩略图 20 秒、原图 120 秒；窗口内低于 512 B/s 提前中止），整体超时不退役或降权健康连接。诊断 `attempts[].timeoutKind` 区分连接、响应头、首块、正文停顿、低速与整体超时，重试原因使用固定文案。请求携带 RFC 9218 `Priority`：可见缩略图/手动与画廊 `u=0`、可见原图 `u=2`、后台图片 `u=6`，图片均标 `i`。每次重试独立保留[脱敏诊断](app-shell.md#开发者观测与-hud)，不改变请求策略。取消、仅后台预取、403/404 和格式错误不自动重试。[同任务续传](../../apps/dejavu/lib/core/image_resume.dart)只使用本次 200 响应的强 ETag、明确的 bytes 分段声明、已知总长、无压缩的非空短收。可见、画廊与手动原图在有此前缀时也可重试一次。重试前刷出尾块并核验文件长度，只对原有效 URI 发送 Range 与 If-Range。206 须匹配强 ETag、完整剩余区间、总长、编码及可用的长度声明才可追加，200 截断重写，异常 206 拒绝拼接。还原文件头并通过完整长度、格式及首帧检查后才发布。无跨任务断点或验证器落盘。[续传与异常响应回归](../../apps/dejavu/test/image_trace_test.dart) · [HTTP/2 断流、续传和文件逐字节回放](forum.md#离线弱网回放) · [队列、断流和请求次数回归](../../apps/dejavu/test/forum_image_store_test.dart)设置页订阅缓存变更并提供字节数、张数、容量条及二次确认清理。清理范围限定在应用图片缓存文件、对应解码缓存和本站图片索引。[清理入口](../../apps/dejavu/lib/features/settings/settings_subpages.dart)等待本站索引删除成功再清文件。SQLite 失败时保留文件和索引并提示重试，文件部分删除时核对存留项并重建索引。两者之间若进程退出，下次启动会重新校验仍有效的文件。[存储回归](../../apps/dejavu/test/forum_image_store_test.dart) · [设置回归](../../apps/dejavu/test/settings_test.dart)

[档案统计](../../packages/forum_store/lib/src/profile_stats_store.dart)按原始版块 ID 汇总已读数。足迹在 SQL 中先按显式选择的 ID 集合过滤，再按时间和主题 ID 分页。Schema v7 将关注主题主键改为 site_id + id，v5/v6 旧关注项归属 4D4Y，保留关键词、范围、次序与启用状态。既有摘要、提示词覆盖、断点和追问会话沿用原记录。[迁移](../../packages/forum_store/lib/src/database.dart) · [跨站与升级回归](../../packages/forum_store/test/intelligence_stores_test.dart)

[摘要存储](../../packages/forum_store/lib/src/ai_stores.dart)按原始字符串往返视角 ID，并提供 `delete(siteId, threadId)` 供外部 AI 自动归档撤销回滚（零 Schema 变更）。打开或订阅归档时保留自定义 ID；当前安装列表缺少定义时，归档仍展示正文和保存的 ID。[读写与删除回归](../../packages/forum_store/test/ai_stores_test.dart) · [扩展回归](../../packages/forum_store/test/extension_summary_test.dart)

## Schema v8–v10 与 Agent 证据 / 总结追问 / 步骤轨迹持久化

- Schema v8 为 `ai_summary` 增加默认 `'[]'` 的 `citations_json` 与默认 `''` 的 `audit_summary`，为 `ai_daily_recap` 增加默认 `'[]'` 的 `web_citations_json` 与默认 `''` 的 `audit_summary`；`ai_topic_broadsheet.topics_json`、`ai_watchlist_briefing.hits_json` 及 `ai_thread_qa_session.turns_json` 向后兼容地扩展序列化 `citations`/`webCitations`、`auditSummary` 及执行步骤 `steps`/`elapsedMs`，确保 v1–v7 旧数据库平滑升级且不丢失既有用户资产。[迁移](../../packages/forum_store/lib/src/database.dart) · [Store 实现](../../packages/forum_store/lib/src/ai_stores.dart) · [迁移回归](../../packages/forum_store/test/intelligence_stores_test.dart)
- Schema v9 通过 `_addColumnIfMissing` 为 `ai_summary` 无损新增默认 `'[]'` 的 `suggested_followups_json`，随 [StoredSummary](../../packages/ai_core/lib/src/stores.dart) 持久化单帖总结同流生成的推荐追问；读取时经 `normalizeFollowups` 统一清洗末尾楼层引用与去重，旧缓存平滑返回空列表并由 UI 降级至版块默认问题。
- Schema v10 通过 `_addColumnIfMissing` 为 `ai_summary` 与 `ai_daily_recap` 无损新增 `steps_json`（默认 `'[]'`）与 `elapsed_ms`（默认 `0`），配合 `ai_topic_broadsheet.topics_json`、`ai_watchlist_briefing.hits_json` 与 `ai_thread_qa_session.turns_json` 中的 `steps`/`elapsedMs`，使全部五大 AI 场景（单帖总结、追问本帖、昨日回顾、关注雷达、社区专题）在生成完成及冷重启加载归档后均完整保留可展开的步骤轨迹。[迁移](../../packages/forum_store/lib/src/database.dart) · [Store 实现](../../packages/forum_store/lib/src/ai_stores.dart) · [v8→v10 迁移回归](../../packages/forum_store/test/intelligence_stores_test.dart)
- [ForumRepository.searchCachedThreads](../../packages/forum_store/lib/src/forum_repository.dart) 提供纯本地缓存帖标题与作者检索（先在 SQLite 层下推大小写不敏感字面子串过滤，不受近期 N 条扫描窗口截断；支持按版块及 `soldOnly` 筛选），支撑 Agent `search_forum_cache` 工具零网络查询历史行情与相关讨论。
- [ForumRepository.loadCachedThreadPages](../../packages/forum_store/lib/src/forum_repository.dart) 零网络一次性读取主题全部已缓存页（按页号升序分组、默认排除已删除楼层，跨页重叠边界与 `_readCachedThreadPage` 一致按更新的 `thread_page.fetched_at_ms` 归属），供阅读器微图导航初始化渲染全帖稀疏拓扑与跨日界线。

## Schema v11 与统一活档案 / 增量检索

- Schema v11 新增第 20 张表 `ai_living_artifact`（主键 `(site_id, id)`，索引 `ai_living_artifact_kind_idx(site_id, kind, updated_at_ms)`），持久化日报活版时间轴（每期 `TimelineDeltaEntry` 独立保存 `steps`/`elapsedMs`/`auditSummary`）、历史日条件个人回顾、持续追踪/一次性专题活档案与多轮追问会话。[tables.dart](../../packages/forum_store/lib/src/tables.dart) · [DriftLivingArtifactStore](../../packages/forum_store/lib/src/ai_stores.dart)
- **v10 → v11 无损迁移**：保留历史表（`ai_daily_recap`、`ai_topic_broadsheet`、`ai_watchlist_briefing`、`ai_daily_digest`、`llm_usage_log`），并自动将启用的 `ai_watchlist_topic` 迁入为初始 `ai_living_artifact(kind='dossier', pinned=true)`（关键词拼装为自然语言 `brief`）。`ai_living_artifact` 列入 `kProtectedTables` 永不淘汰白名单（`CacheEvictor` / `HistoryPruner` 严禁清理，`StorageInspector` 仅只读暴露统计）。[迁移](../../packages/forum_store/lib/src/database.dart) · [保护白名单](../../packages/forum_store/lib/src/storage_inspector.dart) · [回归测试](../../packages/forum_store/test/intelligence_stores_test.dart)
- [ForumRepository](../../packages/forum_store/lib/src/forum_repository.dart) 新增三大情报查询能力：
  - `loadBoardDelta({boardIds, since, unreadOnly, minVelocity = 1.5, prevMaxTid, previouslyReportedReplyCounts, limit = 250})`：直接过滤置顶帖；结合 `prevMaxTid`（日内增量）与发帖日（每日首刊）拆清真·新帖，排除“未读老帖被顶”混入；双快照（`spanHours >= 0.08`）无论 `delta == 0` 或 `> 0` 均置 `measured = true` 绝不跌落估算分支，无双快照时移除 168h 上限并采用重力衰减 + `replyCount >= 5` 门槛消除老高楼误报；结合当日已报回复数做跨期增量去重/降权，并返回真实总数（`totalScanned`/`totalNew`/`totalSurging`/`totalUpdatedRead`）与 `maxObservedTid`。[增量回归](../../packages/forum_store/test/intelligence_stores_test.dart)
  - `searchLocalMemory({query, scope, days, limit})`：零网络检索 `ai_summary`、`ai_living_artifact` 与 `daily_read_log`。
  - `searchRemoteThreads(ForumSearchQuery, {cancellation})`：若 adapter 实现 `SearchForumAdapter` 则走远端搜索，首页与本地缓存合并去重，带 `pagePath` 的后续页只返回站方结果，远端成功时 `totalCount` 为站方总数，遇冷却或离线透明退化至本地 `searchCachedThreads` 并附带冷却秒数提示。

## Schema v12 与收藏 / 读书笔记（`CollectionsStore`）

- Schema v12 新增 `forum_favorite_thread`（4D4Y 远端主题收藏本地 SWR 镜像，主键 `(site_id, thread_id)`，索引 `forum_favorite_thread_order_idx`）与 `local_post_note`（独立整楼永久快照与 L1 批注表，主键 `(site_id, post_id)`，索引 `local_post_note_thread_idx`、`local_post_note_saved_idx`）；支持 v1–v11 无损迁移升级。[tables.dart](../../packages/forum_store/lib/src/tables.dart) · [database.dart](../../packages/forum_store/lib/src/database.dart)
- **保护白名单与防腐烂快照契约**：`forum_favorite_thread` 与 `local_post_note` 均列入 `kProtectedTables`（[storage_inspector.dart](../../packages/forum_store/lib/src/storage_inspector.dart)），免疫 `CacheEvictor`（200 MiB）与 `HistoryPruner`；当 `ForumRepository._saveThreadPage` 经 `PageReconciler` 发现原楼内容哈希变化或被删除时，绝不覆盖或删除 `local_post_note` 中保存的原始 `content_json` / `plain_text` / `note_text`，仅更新 `live_status` 为 `'edited'` / `'deleted'`；读取低版本 `parser_version` 时支持按 `raw_html` 无损重解析。
- [CollectionsStore](../../packages/forum_store/lib/src/collections_store.dart) 提供响应式流（`watchFavoriteThreadIds`、`watchFavoriteThreads` LEFT JOIN `thread_meta`/`read_state`/`ai_summary`/`local_post_note` 计数并支持 `FavoriteThreadSort.savedOrder` / `lastReply` 诚实排序、`watchPostNotes` 支持 `boardId` 与 `annotatedOnly` 过滤、`watchThreadPostNotes`、`watchNoteCountsByThread` 按帖聚合笔记数供列表微标订阅、`watchFavoriteBoardCounts` / `watchNoteBoardCounts` 聚合非零版块计数、`watchCollectionCounts`）、0ms SQLite 下推跨栏瞬时搜索（`searchLocal`）、乐观增删与失败回滚、离线写操作防护，以及登出时的 `clearRemoteFavoritesMirror()` 防串号清理。[回归测试](../../packages/forum_store/test/collections_store_test.dart)

## Schema v13 与本地草稿箱（`ComposeDraftStore`）

- Schema v13 新增受保护表 `compose_draft`（主键 `id`，索引 `compose_draft_site_updated_idx(site_id, updated_at_ms)`、`compose_draft_lookup_idx(site_id, kind, thread_id)`），支持 v1–v12 无损升级迁移。[tables.dart](../../packages/forum_store/lib/src/tables.dart) · [database.dart](../../packages/forum_store/lib/src/database.dart)
- **永不淘汰白名单与登出防串号**：`compose_draft` 列入 `kProtectedTables`（[storage_inspector.dart](../../packages/forum_store/lib/src/storage_inspector.dart)），免疫 `CacheEvictor`（200 MiB）与 `HistoryPruner`；登出时调用 `clearRemoteAttachmentAids(siteId)` 清空未提交草稿的远端 `remoteAid`/`uploadHash` 缓存但保留本机正文与本地暂存图。
- [ComposeDraftStore](../../packages/forum_store/lib/src/compose_draft_store.dart) 提供 `watchAllDrafts`、`watchDraftCount`、`watchThreadDraft`、`watchDraftThreadIds`、`watchDraftBoardCounts`、`upsertDraft`、`deleteDraft` 与 `searchDrafts` 0ms SQLite 跨栏检索。[回归测试](../../packages/forum_store/test/compose_draft_store_test.dart)

## Schema v14 与多色朱批划线（`local_post_highlight`）

- Schema v14 新增受保护表 `local_post_highlight`（主键 `id`，索引 `local_post_highlight_post_idx(site_id, post_id)`、`local_post_highlight_thread_idx(site_id, thread_id)`），并在 `local_post_note` 新增默认 `true` 的 `explicit_bookmark` 列；v1–v13 → v14 无损升级迁移使所有老版楼层快照保持 `explicit_bookmark = 1`。[tables.dart](../../packages/forum_store/lib/src/tables.dart) · [database.dart](../../packages/forum_store/lib/src/database.dart)
- **永不淘汰白名单与只读保护**：`local_post_highlight` 列入 `kProtectedTables`（[storage_inspector.dart](../../packages/forum_store/lib/src/storage_inspector.dart)），免疫 `CacheEvictor`（200 MiB）与 `HistoryPruner` 并在调试台只读标注为「本机楼层多色划线与句级批注」。
- [CollectionsStore](../../packages/forum_store/lib/src/collections_store.dart) 全部划线写入走单事务：`upsertHighlight` 在目标楼尚无快照时同事务创建 `explicitBookmark = false` 隐式防删改快照，已有快照时保持 `explicitBookmark` 与 `noteText` 不变；提供 `updateHighlightColor`、`updateHighlightNote`、`deleteHighlight`（返回 `DeletedHighlightResult` 标明隐式空快照供撤销或清理）、`setExplicitBookmark`、`watchHighlightsForThread`、`watchHighlightsForPost`、`watchNoteHighlightRailCounts` 与 `watchNotesWithHighlights`（0ms SQLite 跨表检索同时命中 `local_post_note` 与 `local_post_highlight` 的 `exact_text`/`note_text`，支持版块/有批注/仅整楼/4 纯色筛选）。[回归测试](../../packages/forum_store/test/collections_store_test.dart)

## Schema v15 与成员本地全量发言库（`ProfileStatsStore`）

- Schema v15 为 `post_cache` 补建复合索引 `post_cache_author_idx(site_id, author_id, posted_at_ms)`（`onUpgrade(from < 15)` 与 `beforeOpen` 均幂等执行 `CREATE INDEX IF NOT EXISTS`），支撑按作者毫秒级扫描全部本地缓存发帖与回帖；`CacheEvictor` 仍仅淘汰 `post_cache` 与 `thread_page`，`ai_living_artifact` 中的成员画像（`member:<userId>`）永久受保护。[tables.dart](../../packages/forum_store/lib/src/tables.dart) · [database.dart](../../packages/forum_store/lib/src/database.dart)
- [ProfileStatsStore](../../packages/forum_store/lib/src/profile_stats_store.dart) 新增纯本地成员发言与统计接口（严禁网络调用，排除 `is_deleted = 1`）：
  - **三分类口径**：`starterOp`（`floor == 1`）、`opReply`（`floor > 1 && threadMeta.authorId == post.authorId`）、`otherReply`（`floor > 1 && threadMeta.authorId != post.authorId`）；`quoteReplyRatio` 分母使用全部 `floor > 1`（含楼主自回与他帖回帖），分子统计含 `QuoteBlock` 的条数。
  - `loadMemberActivityStats(siteId, userId)` 聚合缓存总数、三分类计数、跨帖数、相对 `space.php` 总发帖覆盖率、时间跨度、版块分布、24h 本地小时分布、平均/中位字数、引用互动率/带图率/编辑率、常用终端、高频参与主题与 `latestCachedPostAtMs` 增量水位。
  - `loadMemberCachedPosts(siteId, userId, {role, boardId, sort, query, limit, offset})` 支持 `recent`、`longest` 与 `diverse`（按 `threadId` 分组、组内优先 `charCount >= 10` 并按 `min(charCount, 400)` 降序、各组按最新时间倒序后跨组 Round-Robin 轮询抽样，防单帖吵架回复淹没画像）及多词空格 AND 搜索（匹配标题、正文与引用摘录）。
  - `countNewMemberPostsSince(siteId, userId, sinceMs)` 支撑成员档案页增量更新提示。[回归测试](../../packages/forum_store/test/profile_stats_store_test.dart)

## Schema v16 与统一本地全文检索（`UnifiedLocalSearchStore` + FTS5）

- Schema v16 为 `post_cache` 无损新增 `plain_text` 列，并幂等创建 FTS5 `trigram` 虚表 `post_cache_fts` 与 `INSERT/DELETE/UPDATE` 同步触发器（淘汰 `post_cache` 时自动清除索引，旧版缓存行在首次查询时由 `ensurePlainTextBackfilled` 从 `content_json` 惰性回填）。[tables.dart](../../packages/forum_store/lib/src/tables.dart) · [database.dart](../../packages/forum_store/lib/src/database.dart)
- [UnifiedLocalSearchStore](../../packages/forum_store/lib/src/unified_search_store.dart) 提供零网络 6 类本地全源 0ms 检索（`searchAll`：缓存正文 `post_cache_fts` trigram + 短词 `INSTR` 混合策略、缓存主题 `thread_meta`、朱批划线与笔记 `local_post_note`/`local_post_highlight`、主题收藏 `forum_favorite_thread`、阅读足迹 `read_state`、AI 摘要与活档案 `ai_summary`/`ai_living_artifact`，同时返回各类计数与上下文化摘要）、零输入近期足迹（`loadRecentLocal`）与本帖已缓存页检索（`searchThreadCachedPages`，明确回报 `cachedPagesCount`/`totalPages` 边界不私自抓网）；[ForumRepository](../../packages/forum_store/lib/src/forum_repository.dart) 补充纯远端通道 `searchForumRemoteOnly` 与 `resolveRemotePostLocation`（本地缓存优先命中，`gotopost.php` 兜底）。[回归测试](../../packages/forum_store/test/unified_search_store_test.dart)

## Agent 只读 SQL 语义层（`AgentSqlExecutor`）

- [AgentSqlExecutor](../../packages/forum_store/lib/src/agent_sql_executor.dart) 在会话级 `TEMP VIEW`（零 Schema 迁移、零落盘变更）暴露 11 个按当前 `site_id` 隔离的只读语义视图（`v_threads`、`v_posts`、`v_thread_snapshots`、`v_favorites`、`v_notes`、`v_highlights`、`v_reading_log`、`v_summaries`、`v_artifacts`、`v_image_readings` 与全文索引 `post_cache_fts`、`ai_image_reading_fts`），通过静态只读白名单校验 + `PRAGMA query_only = ON` + `500` 行/`600` 字单格裁剪上限，物理隔离 `compose_draft`、`llm_usage_log`、`ai_prompt_override` 与底层物理表。[回归测试](../../packages/forum_store/test/agent_sql_executor_test.dart) · [详细规格](agent-vfs.md)

[AgentSqlExecutor.loadLivingArtifacts](../../packages/forum_store/lib/src/agent_sql_executor.dart) 渲染阅读记忆时使用可注入的 clock，默认读取当前时间。App 层由 [ForumAgentContext](../../apps/dejavu/lib/features/ai_studio/forum_agent_context.dart) 传入仓库时钟，使 VFS 近期课题的剩余天数与模拟时间同步。仅影响投影，不改写记忆或迁移数据库。[离线时钟](agent-vfs.md#6-真实论坛快照与离线回放)

## Schema v18 与我的发言镜像 / 发帖源码索引（`MyActivityStore`）

- Schema v18 为 `post_cache` 无损新增 `can_edit` 列（默认 `false`），并新增 3 张受保护表：`my_thread_mirror`（主键 `(site_id, thread_id)`）、`my_post_mirror`（主键 `(site_id, post_id)`）与 `authored_post_source`（主键 `(site_id, post_id)`）；均列入 `kProtectedTables` 免疫容量淘汰，并在登出时经 `clearRemoteActivityMirror(siteId)` 清理用户远端发言镜像防串号；`ComposeDraftKind` 扩展 `editPost` 支持编辑中草稿持久化。[tables.dart](../../packages/forum_store/lib/src/tables.dart) · [database.dart](../../packages/forum_store/lib/src/database.dart) · [my_activity_store.dart](../../packages/forum_store/lib/src/my_activity_store.dart) · [回归测试](../../packages/forum_store/test/compose_draft_store_test.dart)
- `ai_living_artifact`（`kind = daily`，`id = daily:<dateKey>`）零 schema 迁移在 `payload_json` 顶层新增 `catchup` 字段（`DailyCatchupPayload`：`schema = 1`、`seenUpToMs` 来访游标、升序 `editions` 列表、冻结 `recap`、`dismissedCardIds`），`watermarkMs` 写入 `lastEditionToMs`；完全向后兼容老版本 `timelineEntries` / Markdown payload；`ForumRepository` 新增零网络窗口查询 `loadThreadsActiveInWindow`、`countLocalActiveThreadsInWindow`、`loadReadStatesForThreads` 与支持 `sinceMs` 的 `loadStatSnapshots`。[daily_catchup.dart](../../packages/ai_core/lib/src/daily_catchup.dart) · [forum_repository.dart](../../packages/forum_store/lib/src/forum_repository.dart) · [回归测试](../../packages/forum_store/test/ai_stores_test.dart)
- Schema v20 为 `read_state` 与 `daily_read_log` 新增 `active_seconds` 列（默认 0，无损升级并在 `beforeOpen` 防御性补列）；`ForumRepository.saveReadProgress` 新增可选 `activeSecondsDelta` 参数在单事务内同时累加 `read_state.active_seconds` 与当日 `daily_read_log.active_seconds`，`v_reading_log` 只读语义视图同步暴露 `active_seconds`；新增 `ForumRepository.loadRecentMyReplies` 供做梦记忆整理读取本地镜像回帖。[tables.dart](../../packages/forum_store/lib/src/tables.dart) · [database.dart](../../packages/forum_store/lib/src/database.dart) · [forum_repository.dart](../../packages/forum_store/lib/src/forum_repository.dart) · [agent_sql_executor.dart](../../packages/forum_store/lib/src/agent_sql_executor.dart) · [回归测试](../../packages/forum_store/test/forum_store_test.dart)
- Schema v21 新增 `board_list_page_cache`（主键 `(site_id, board_id, page)`，无损升级并在 `onUpgrade(from < 21)` 与 `beforeOpen` 自动把旧库 `thread_meta(list_page > 0)` 回填冻结为初始页快照；列入 `AgentSqlExecutor` 物理表屏蔽列表，随 `StorageInspector.clearCacheTable('thread_meta')` 联动清理），以与 `member_topic_page` 一致的 JSON 页快照持久保存版块「最新」列表的精确顺序、末回时间与回复数；`hasCachedThreadList`、`cachedEntryBoard` 与 `_readCachedThreadList` 均优先读取 `board_list_page_cache`，遇缺失快照行时回退 `thread_meta` 并即时惰性冻结。`watchThreadList` 新增 `deferRevalidationCommit` 参数（默认 `false`）：当已有本地缓存且非强制刷新时仅更新全局 `thread_meta` 与 `thread_stat_snapshot`，不覆写 `board_list_page_cache` 与 `list_page` 槽位，直至调用 `commitThreadListPage`（用户点击更新胶囊）或显式 `force: true` 刷新才落盘提交（且 `commitThreadListPage` 保留 `thread_meta` 中更新的统计字段、不追加重复速度快照）。[tables.dart](../../packages/forum_store/lib/src/tables.dart) · [database.dart](../../packages/forum_store/lib/src/database.dart) · [forum_repository.dart](../../packages/forum_store/lib/src/forum_repository.dart) · [回归测试](../../packages/forum_store/test/forum_store_test.dart)
- **「最新」列表缓存隔离红线（任何行为变更必须事先取得用户明确同意）**：`board_list_page_cache` 与 `thread_meta` 职责严格分离——全局 `thread_meta` / `thread_stat_snapshot` 可由后台 SWR、AI 情报同步、增速采样持续更新，但**严禁**任何非显式路径（`filtered: true` / `updateListCache: false` / 未经用户确认的后台 SWR）修改 `board_list_page_cache` 或影响重启后 `_readCachedThreadList` 返回的帖子集合、顺序、末回时间与回复数。

## Schema v22 · 读图档案与本地检索

- [表定义](../../packages/forum_store/lib/src/tables.dart) 与 [迁移](../../packages/forum_store/lib/src/database.dart) 在 v21 基础上增建 `ai_image_reading`。每个站点按 `(site_id, image_key)` 保留一份记录，保存来源帖、楼、图序、URL、可选附件号、图注、摘要、OCR、细节级别、来源、模型、提示词版本和两个时间戳。按站点与 thread_id、post_id、updated_at_ms 分别建索引。同图跨帖复用时，搜索定位记录存储的来源，正文展示当前楼的图序。
- [DriftImageReadingStore](../../packages/forum_store/lib/src/ai_stores.dart) 提供按键单查、批查、订阅、按帖列表与订阅、最近档案、覆盖和显式删除。[StorageInspector](../../packages/forum_store/lib/src/storage_inspector.dart) 将表列为受保护、只读。清理原帖缓存、图片文件和过期历史不清理图注。
- `beforeOpen` 检查 FTS5 trigram 外部内容表 `ai_image_reading_fts` 及三种同步触发器，修复后重建索引。[UnifiedLocalSearchStore](../../packages/forum_store/lib/src/unified_search_store.dart) 对短词或不支持 trigram 的环境使用 INSTR。全局结果在 SQL 限量前按可见版块过滤，归入 AI 分类并携带图键、图序、楼层和原帖位置。帖内检索限定未删除且仍有正文缓存的楼层，按 sortKey 合并。见 [v21 升级、检索、隔离与淘汰测试](../../packages/forum_store/test/image_reading_test.dart)。

## Schema v23 · 列表微摘要

- [表定义](../../packages/forum_store/lib/src/tables.dart) 与 [升级](../../packages/forum_store/lib/src/database.dart) 在 v22 上幂等创建第 30 张 Drift 表 `ai_thread_gist`。主键为 `(site_id, thread_id)`，索引 `ai_thread_gist_updated_idx(site_id, updated_at_ms)`。每帖保留一份纯文本、来源、覆盖回复数、可空末楼排序键、模型、提示词哈希及创建和更新时间。
- [DriftThreadGistStore](../../packages/forum_store/lib/src/ai_stores.dart) 支持单查、批查、按站点和帖号订阅、单写、事务批写与显式删除。空订阅直接返回空映射。SQLite 在冲突更新时同时比较覆盖回复数和更新时间，任一倒退即保旧，显式 `forceOverwrite` 除外。覆盖保留原始创建时间。单帖总结和日报与对应派生速览在同一事务保存。单帖使用实际覆盖楼层数减一（下限 0），避免把晚于取材的版块快照计入覆盖。[并发更新回归](../../packages/forum_store/test/thread_gist_store_test.dart) 确认已覆盖 20 条、版块显示 35 条时仍为过期。首进 Feed 按站点分批回填历史归档，成功后记录完成标志。
- [StorageInspector](../../packages/forum_store/lib/src/storage_inspector.dart) 将「列表微摘要缓存」列入 `kProtectedTables`。淘汰正文和清理历史均保留，禁止调试台清空及 [Agent 直接查物理表](../../packages/forum_store/lib/src/agent_sql_executor.dart)。见 [升级、订阅与保护回归](../../packages/forum_store/test/thread_gist_store_test.dart) 和 [检查器测试](../../packages/forum_store/test/storage_inspector_test.dart)。
- [ForumRepository.loadThreadPostsForGist](../../packages/forum_store/lib/src/forum_repository.dart) 仅在缺首楼时取第 1 页，末页按 TTL、回复增量、末回时间或显式刷新决定是否请求 `LastPage`，新取的单页帖无需再请求。统一走 `refreshThreadPage` 的预取优先级，既不写阅读断点，也不调用列表刷新、提交或写入 `board_list_page_cache`。[冻结快照回归](../../packages/forum_store/test/forum_store_test.dart)

- 列表悬停、触摸意图、阅读器邻页预取与微图停留预窥统一经 [Prefetcher.prefetchThreadPage](../../packages/forum_store/lib/src/prefetcher.dart) 或 `watchThreadPage` 走正文 SWR 判断，有效期内的本地页零请求。右键菜单退场恢复悬停时，已有的首末页不再重复抓取。需要更新时 [watchThreadPage](../../packages/forum_store/lib/src/forum_repository.dart) 保留预取优先级和取消作用域。[缓存复用测试](../../packages/forum_store/test/forum_store_test.dart) · [请求合并测试](../../packages/forum_store/test/request_coalescing_test.dart)

## Schema v24 · AI 划线批注

[表定义](../../packages/forum_store/lib/src/tables.dart)与[迁移](../../packages/forum_store/lib/src/database.dart)在受保护的 `local_post_highlight` 上通过 `_addColumnIfMissing` 幂等补齐 `origin TEXT NOT NULL DEFAULT 'user'` 和 `ai_mode TEXT NOT NULL DEFAULT ''`。既有快照、索引和选择器保持不变。

[CollectionsStore](../../packages/forum_store/lib/src/collections_store.dart) 在正文与快照 upsert、读取、删除撤销中保留这两列。`updateHighlightAiContent` 按站点与 ID 单次更新非空解读、来源、模式、颜色与修改时间，保留锚点和创建时间。解读提交时用生成前的修改时间、正文、模式、来源与颜色做条件更新。目标已删改、同选区被抢先写入或快照已移除时抛出 `HighlightConflictException` 并回滚，避免覆盖新笔记或留下孤立划线。`highlightAt` 按当前正文重锚比较区间。来源与颜色组合筛选作用于同一行，楼层仍携带全部划线用于整楼撤销。[迁移、回读、撤销、来源与 Agent 投影测试](../../packages/forum_store/test/collections_store_test.dart)

[AgentSqlExecutor](../../packages/forum_store/lib/src/agent_sql_executor.dart) 额外接收可选 allowedBoardIds。受限时无关联版块的楼层、历史统计、读图、阅读记录和摘要不可读。帖子与读图 FTS 以可见语义行原 rowid 建临时索引。[隔离回归](ai-evals.md)。

[ForumRepository.refreshMemberTopics](../../packages/forum_store/lib/src/forum_repository.dart) 将调用方的 ForumCancellation 同时传给调度器与适配器。判重中止会撤销排队和在途的作者主题查询。没有表结构变化。[传递与缓存回归](../../packages/forum_store/test/profile_stats_store_test.dart)

## Schema v25 · 上次阅读时的主题末页

[read_state](../../packages/forum_store/lib/src/tables.dart) 增加可空的 `last_tail_page` 与 `last_tail_post_id`。[迁移](../../packages/forum_store/lib/src/database.dart) 保留旧断点，不用今天的分页反推历史值。[saveReadProgress](../../packages/forum_store/lib/src/forum_repository.dart) 与续读楼层、打开时间同事务保存当时已知的总页数和对应末页缓存的末楼 ID。缺少末页正文时只保存已知页码，不额外联网。单条读取与列表订阅返回相同快照。后台刷新、预取、清空正文缓存均不改写这两列。[升级、重启与缓存淘汰回归](../../packages/forum_store/test/forum_store_test.dart)

## 稀疏正文分页复用

[ForumRepository](../../packages/forum_store/lib/src/forum_repository.dart) 的 `cachedThreadPageCount` 读取已知总页数。`groupCachedThreadPages` 复用已解码正文，从较新的页区间开始，按排序键二分定位并消除重叠。`_saveThreadPage` 仅取新页排序区间及本页 ID 对应的旧记录参与校正，保留跨区间编辑识别和严格开区间删楼规则。`loadThreadPage` 等待 SWR 最终结果，显式允许时可在网络错误后保留缓存，取消不转为缓存成功。`watchThreadPage` 的 `onRefresh` 在启动复核时通知调用者。[存储回归](../../packages/forum_store/test/forum_store_test.dart) · [AI 取页回归](../../apps/dejavu/test/forum_agent_context_test.dart)

## Schema v27 · 保留真实阅读的未读标记

[ReadStateTable.markedUnread](../../packages/forum_store/lib/src/tables.dart) 为 read_state 新增默认 false 的 marked_unread。[升级与重开](../../packages/forum_store/lib/src/database.dart) 对 v26 及更早版本补列，并在缺列时自动修复。日足迹不新增该字段。它与站点、帖子和读态同行，清理范围不变。

[markThreadUnread](../../packages/forum_store/lib/src/forum_repository.dart) 在事务内比较站点、版本、打开时间、断点、末页和原有标记，历史已读转未读仅设置该位并推进版本。旧窗口撤销凭据随之失效。读态时间、游标、分来源时长、日足迹与兴趣证据保留。主动标已读和完整阅读保存清除此位，本次标记的快照撤销还原该位。页面预取、后台校验和缓存淘汰不清标记。[升级、重启、监听与并发回归](../../packages/forum_store/test/forum_store_test.dart)

## Schema v26 · 日报阅读与撤销

- [表](../../packages/forum_store/lib/src/tables.dart)和[迁移](../../packages/forum_store/lib/src/database.dart)在 read_state、daily_read_log 添加 origin（默认 feed）、full_seconds（默认空串）、read_version（默认 0）。升级与重开均补缺表、缺列，保留 v25 两个可空末页字段。无需回填虚构的历史来源。[生成文件](../../packages/forum_store/lib/src/database.g.dart)在 forum_store 运行 `dart run build_runner build`。
- [ForumRepository._writeRead](../../packages/forum_store/lib/src/forum_repository.dart)以站点、本地日期、tid 读取当日行，按来源合并，单笔有效秒数限制 0–7200。active_seconds 分别保留历史总量与日合计。full_seconds 为该日本帖各入口完整阅读增量的 JSON 映射，read_state 镜像最近打开日，跨日重新开始。空串兼容旧时长，空对象表示仅消未读。普通速览写 peek，目录和破茧保留来源，均不增加阅读秒数或 reading_activity。两表用 Drift 类型化 upsert 同事务通知，旧库无日行时按原本地日回退。
- markPeekRead 比较进入版本与元数据，在事务内保留两张表的完整可空前像和写后行。覆盖不明时只更新读态、最后打开及已见回复数，保留楼层 ID、排序键、末页与末楼。restoreReadSnapshot 按凭据站点、帖号、写入日核对两张写后行，原行不存在则删除，否则逐字段 replace，重复撤销无副作用。新写入冲突拒绝回滚。独立收藏、显式反馈和破茧线索不在撤销范围内。
- [删除足迹](../../packages/forum_store/lib/src/profile_stats_store.dart)按站点与 tid 清理对应读态、日记录与破茧阅读线索。缓存淘汰不清阅读资产。[事务、迁移、跨日、并发和大批次回归](../../packages/forum_store/test/forum_store_test.dart)

## AI 费用导出

[encodeUsageCsv](../../packages/forum_store/lib/src/ai_stores.dart) 接受可选预算配置。未传配置时保留原始列和历史 USD 估值。传入时逐条使用 AiBudgetConfig.charge 重算 estimated_cost 并追加 currency，未计价行两列留空。账本复用既有 provider 与 model 列，价格与币种不新增 Drift 列。详见[计费契约](ai.md#原生币种单价用量和护栏)。

[CSV 回归](../../packages/forum_store/test/ai_stores_test.dart) 验证原始导出兼容及人民币缓存读价。[v24 断点与 v25 阅读数据迁移测试](../../packages/forum_store/test/forum_store_test.dart) 独立打开、关闭和重开文件库，不与组级内存库同时存活。

### 日报多帖短报的存储投影

[日报模型](../../packages/ai_core/lib/src/daily_catchup.dart)以现有 LivingArtifact JSON 可选 related 字段记录首发和破茧的其他原帖入口，无表迁移。[AgentSqlExecutor](../../packages/forum_store/lib/src/agent_sql_executor.dart)向历史日报正文投影两栏短报及合稿各来源编号和标题。单帖微摘要不采纳合稿。见[日报契约](ai.md#首发与破茧多帖短报)及[真实 Drift 回读](../../packages/forum_store/test/agent_sql_executor_test.dart)。

## 私信草稿隔离

[InboxState](../../apps/dejavu/lib/features/profile/inbox_controller.dart) 复用 [ComposeDraftStore](../../packages/forum_store/lib/src/compose_draft_store.dart)，siteId 使用 `pm:<站点>:<登录 UID>`，草稿 ID 追加收件 UID。正文按本机草稿存储，离开和后台切换刷写，成功才清稿。公开草稿计数及搜索不包含该命名空间，[存储检查器](../../packages/forum_store/lib/src/storage_inspector.dart) 的记录和检索结果排除这些行，Agent 无草稿表权限。偏好中按账号保存未读计数、隐藏预览选项。消息记录、联系人列表及回复凭据不写入帖子缓存。无需迁移 schema。

## Schema v28 · 回复提醒历史

[表定义](../../packages/forum_store/lib/src/tables.dart)与[迁移](../../packages/forum_store/lib/src/database.dart)新增 `thread_notice` 和 `thread_notice_order_idx`。按站点、登录 UID 与 [noticeKey](../../packages/forum_core/lib/src/inbox.dart) 隔离。用 tid 和 pid 标识回复，缺 pid 时以 tid、时间标签和作者作尽力去重，同一作者同时间且无 pid 的记录可能合并。仅保存主题标题、作者、原时间、排序时间和定位标识，未读保存规则见 v29。清理正文、历史修剪、存储检查器与 Agent 查询均不触及此表。

[ForumRepository](../../packages/forum_store/lib/src/forum_repository.dart) 批量 upsert，按时间和键倒序游标读取，每次 50 行，多读一行判断是否有后续。缺时间的排后，不补造发帖时间。空页不删除历史。无自动过期。仅保存本机实际获取过的提醒，不补抓正文或其他账号的数据。[升级、重启、权限与淘汰回归](../../packages/forum_store/test/thread_notice_test.dart)

## Schema v29 · 本机回复未读

[表定义](../../packages/forum_store/lib/src/tables.dart)和[迁移](../../packages/forum_store/lib/src/database.dart)为 `thread_notice` 增加 `is_new` 和 `thread_notice_unread_idx`。v28 旧记录没有未读证据，默认已读。以站点、账号、提醒键首次入库时的 NEW 作为初值。后续同一键只更新元信息，服务器移除 NEW 不覆盖本机未读，重复 NEW 也不把已读改回未读。新 pid 单独判断。

[ForumRepository](../../packages/forum_store/lib/src/forum_repository.dart) 在事务内合并提醒或按账号与主题清除所有既有 NEW。按索引计数包含尚未翻到的页。仅有菜单计数或提醒页仍在读取时，打开主题在 `pending_notice_visit` 留下账号、主题和时间。首次取得提醒时，若发帖时间不晚于该次打开则视为已读，时间缺失时保留论坛标记。此推断受论坛分钟精度和本机时钟影响。成功合并最后一页后清理该账号的临时记录。两个表均不进入 Agent 视图或存储检查器。[迁移和重启测试](../../packages/forum_store/test/thread_notice_test.dart)

1.3.2 及更早版本会把答复本人帖子的提醒存成两行，其中一行没有 pid。`saveThreadNotices` 收到带 pid 的同一条时删除无 pid 的旧行，并沿用旧行的未读状态。[合并测试](../../packages/forum_store/test/thread_notice_test.dart)

### 按主题读取回复记录

[NoticeHistory](../../packages/forum_store/lib/src/notice_history.dart) 通过 [forum_store](../../packages/forum_store/lib/forum_store.dart) 导出。按站点、账号、tid 聚合完整本机计数，以最新提醒时间排序。每个主题只取最新一条元信息及最多两条候选预览，优先 NEW，避免被历史数据的分页边界截断。预览通过 site、tid、pid 左连接有效正文，投影楼号和最多 320 字符的纯文本。没有缓存时不猜楼号，不复制正文到提醒表。

单帖查询将范围、字面搜索、排序及页码限制放在 SQLite 侧，同一事务内计算匹配条数、校正页码并读取一页。支持按提醒键重新定位分页。隐私模式排除作者、楼号和正文匹配。沿用 v29，无额外表。[长帖、删除、搜索和淘汰测试](../../packages/forum_store/test/notice_history_test.dart)

## Schema v33 · 正文自动 OCR 与搜索来源

- [来源表](../../packages/forum_store/lib/src/tables.dart)和[升级](../../packages/forum_store/lib/src/database.dart)为 local_image_source 增加 thumbnail，默认 false。v32 的原图记录无需重算，v30 占位仍由模型标记区分。档案按实际输入字节的 SHA-256、站点和模型版本共享，来源始终用原图 URL 和图键。
- [LocalImageTextStore.bindReader](../../packages/forum_store/lib/src/local_image_text_store.dart) 查命中只投影档案版本，未命中在识别完成后事务内复核。缩略图不能替换已绑定的原图，同一原图的后台 Tiny 不能替换画廊模型或校对。原图字节变化或旧版 Tiny 档案不满足当前版本时重新识别，命中当前 Small 原图时保持其绑定。画廊成功时把同图各楼切换到当前模型的原图档案，空结果也保留来源以防旧词重新命中。旧档案可按指纹复用，搜索仅关联当前来源。[迁移与多楼回归](../../packages/forum_store/test/local_image_text_test.dart)

从主线 v32 升级时，先补建可能缺少的图片文字和来源表，再补充缩略图标记。已有识别档案继续保留。

## Schema v31 · 端侧图片文字档案与来源

- [表定义](../../packages/forum_store/lib/src/tables.dart)和[迁移](../../packages/forum_store/lib/src/database.dart)将 v30 的逐楼文字拆为两张受[存储检查器](../../packages/forum_store/lib/src/storage_inspector.dart)保护的表。local_image_text 以站点、原图 SHA-256 和模型版本为主键，保存 original_text、可空 corrected_text、metadata_json、revision 和更新时间。ocr_text 是 COALESCE(corrected_text, original_text) 虚拟列，不另存第三份文字。local_image_source 按站点、图片键、帖子 PID 记录图序、楼层、URL 和当前档案键。
- 原数据库中的 v30 文字和来源在升级事务里保留为可搜索的临时档案，以 v30 标记隔离，不能用于选字。再次识别同图后转接来源并清除该占位。没有数据库记录的原图按需识别。旧 JSON 文件不参与升级。
- [LocalImageTextStore](../../packages/forum_store/lib/src/local_image_text_store.dart)把档案、来源、全文索引更新放在同一事务内。写入校对前核对快照版本，提交前检查取消。仅绑定新来源不会覆盖校对或刷新排序。外部内容 FTS5 trigram 对生效文字建立索引，更新原文或校对列时同步，短词及无 trigram 时回退 INSTR。
- [UnifiedLocalSearchStore](../../packages/forum_store/lib/src/unified_search_store.dart)在 SQL 侧关联来源，仅投影文字与定位字段。站点、版块、删除过滤与图证一致，帖内查找要求仍有楼层缓存。已识别图片优先匹配当前文字，保留 AI 图注和摘要检索。同图同楼同时命中优先展示图片文字。[升级和索引回归](../../packages/forum_store/test/local_image_text_test.dart)覆盖 v29、v30、事务回滚、短词、多词、跨站与跨版块隔离、FTS 修复及 SQL 边界。

## Schema v32 · 媒体与 AI 本地状态

[三张新表](../../packages/forum_store/lib/src/tables.dart)通过[升级逻辑](../../packages/forum_store/lib/src/database.dart)幂等建表。升级时不扫描旧 JSON，不读取旧偏好中的任务或价格目录，不补发网络请求。旧记录原地保留。三表不开放给 Agent SQL，正文缓存淘汰不触及它们。

| 表 | 主键 | 更新与恢复 |
|---|---|---|
| `image_cache_index` | 站点、图片键 | 宽高、格式、动图标志、文件字节数、缩略图角色、排版访问顺序。文件与尺寸可分别淘汰，文件字节数为空时仅作布局提示。最多持有 2048 条布局提示。下载、晋升、校验及修剪按变更键批量提交。 |
| `video_metadata` | 站点、视频缓存键 | 按缓存顺序恢复，逐视频存放稳定元数据。只写变化项，移除过期出列的键。直播、不可用结果和临时播放字段不入库。 |
| `ai_task_draft` | 站点、任务 ID | 每条只存轻量恢复描述。按调用顺序对比最近成功提交的快照，变更与删除在同一批事务执行。完成、取消和丢弃后移除。 |

[迁移和故障测试](../../packages/forum_store/test/runtime_storage_test.dart)覆盖 v29 升级、原有阅读记录、跨站隔离、冷重开、写入顺序、失败回滚和重试。[双端走查](../../apps/dejavu/integration_test/sqlite_runtime_walkthrough_test.dart)使用独立文件库和离线样本，在 Linux、Android 上验证重开后的中断队列、视频封面命中、目录更新、「应用与账号」图片清理失败与重试，最后重新打开三张 SQLite 表并独立核对 JSON 目录与已保存的单价。

## 库打开与列表批量写入

[DejavuDatabase.beforeOpen](../../packages/forum_store/lib/src/database.dart) 复用已有表名集合，按表一次检查 `read_state`、`daily_read_log`、`post_cache` 所需列，仅补缺失字段。[ForumRepository](../../packages/forum_store/lib/src/forum_repository.dart) 的 `hasCachedThreadList` 和候选版查询只投影所需字段。列表落盘在原事务内批量 UPSERT，省去按主题逐行查旧值。冲突时保留正文总页数和抓取时间，旁路抓取不改列表槽位，合入胶囊只更新槽位并保留现有统计。[读取次数](../../packages/forum_store/test/request_coalescing_test.dart) · [迁移和快照隔离](../../packages/forum_store/test/forum_store_test.dart)


[收藏](../../packages/forum_store/lib/src/collections_store.dart)和[回帖草稿](../../packages/forum_store/lib/src/compose_draft_store.dart)的列表标记只投影主题 ID。草稿总数及分版数量在 SQL 中聚合，不读取正文、引用和附件 JSON。[收藏测试](../../packages/forum_store/test/collections_store_test.dart) · [草稿测试](../../packages/forum_store/test/compose_draft_store_test.dart)

## 自动整理的本地状态

复用 [阅读记忆档案](../../packages/ai_core/lib/src/reader_memory.dart) 的 JSON 与 `editMemory` 事务，持久化 `revision`、`excludedTopics`、`recentFavoriteAtMs` 和 `lastAutoAttemptDay`，无需迁表。读取旧档案时忽略未确认的 `pendingDreams`。最近一次[整理快照](../../packages/ai_core/lib/src/memory_revision.dart)只保存整理前的概括和四类记忆，不嵌套旧快照或覆盖显式反馈。[收藏存储](../../packages/forum_store/lib/src/collections_store.dart) 只在本机首次主动收藏主题成功后登记时间，最多保留最近 40 个主题。取消收藏成功或清理远端镜像时清除相应登记。同步和失败的乐观写入不计数。[楼层笔记投影](../../packages/forum_store/lib/src/agent_sql_executor.dart) 提供更新时间供本地资格检查，保留原始保存时间。[收藏回归](../../packages/forum_store/test/collections_store_test.dart)

[手账提议事务](../../packages/ai_core/lib/src/living_artifact.dart)将提议状态保存在对应的 `DayRecap.dreamProposals` 中。按站点、归档 ID、生成时间和待处理提议 ID 核实后，在同一 [Drift 事务](../../packages/forum_store/lib/src/ai_stores.dart)中从最新记忆执行选择并保存回顾状态。旧页面和重复点击不覆盖新结果。手动记住不改整理时间和撤销快照，档案没有提议队列。[管线回归](../../packages/ai_core/test/daily_catchup_pipeline_test.dart) · [交互回归](../../apps/dejavu/test/daily_catchup_hub_test.dart)

## Schema v35 · 列表加分与标题高亮

`thread_meta` 新增 `is_rated` 与 `title_style_json`（论坛原色与粗体、斜体、下划线，无样式为 NULL），供增速榜和置顶抽屉等读取全局元数据的列表使用。[列表保存与首次标读](../../packages/forum_store/lib/src/forum_repository.dart)写入，正文页保存沿用旧值，论坛撤销后随下次列表抓取清除。旧行升级后为未加分、无样式。两列不参与 `board_list_page_cache`，后台抓取不改变冻结的「最新」列表。[升级、沿用与撤销回归](../../packages/forum_store/test/forum_store_test.dart)

## Schema v34 · 系统消息

[表定义](../../packages/forum_store/lib/src/tables.dart)与[迁移](../../packages/forum_store/lib/src/database.dart)新增 `system_notice`，以站点、登录 UID 和 [noticeKey](../../packages/forum_core/lib/src/inbox.dart)（时间标签加原文）为主键，保存原文、主题、操作者、动作、理由、时间和本机未读。正文清理、历史修剪、存储检查器与 Agent 查询均不触及此表。

[SystemNoticeHistory](../../packages/forum_store/lib/src/system_notices.dart) 由菜单计数与页面自身计数中的较大值推断未读：论坛返回的列表从新到旧，本机未见过的前 N 条记为未读，其余视为已读。已有记录不改写，重复返回既不清除也不重新点亮。确认已读按账号一次清除。[升级、重启、隔离与权限回归](../../packages/forum_store/test/system_notice_test.dart)
