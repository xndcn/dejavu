# 首屏关键路径与后台工作调度（`perf`）

> 状态：生效（阅读器正文首帧、微图全帖概览、预取、启动与淘汰）\
> 核对日期：2026-12-16\
> 上游：[`cache.md`](cache.md)（本地优先与单飞）· [`storage.md`](storage.md)（表结构、重解析、淘汰）· [`feed-reader.md`](feed-reader.md)（微图与阅读画布）· [`architecture.md`](architecture.md)（Isolate 与纯 Dart 边界）

本文规定「什么必须在主内容首帧之前完成，什么必须让路」，以及让路的工作怎样调度才不制造新的卡顿。新增读取、初始化或后台任务时，先按文末检查清单核对。缓存与请求合并仍以 `cache.md` 为准。

## 术语与指标

| 指标 | 含义 | 本仓库的对应时刻 |
|---|---|---|
| **系统首帧（TTID）** | Android 首次绘制应用界面 | 可能仍在显示登录恢复页或骨架 |
| **主内容首帧** | 第一行实际内容所在帧 | 版块普通主题行或阅读器正文。列表为空时单独统计空态 |
| **完整可用（TTFD）** | 应用已可交互 | 需应用显式报告，不能从请求结束或首行构建时间推算 |
| **长帧** | 单帧主 Isolate 占用超过帧预算（60Hz 16.7ms，120Hz 8.3ms） | 用 `IdleSlicer` 切片或移入 Isolate |

首帧与首行的间隔要单独度量。缓存命中时，进入工作台只需本地首页。缓存缺失时，身份确认和可用列表决定首行何时可挂载。确认同一页面的两次 GET 已发出，可以判定重复请求。单凭请求记录不能把两段耗时相加。

在 profile 构建的 DevTools 时间线查看 [登录页](../../apps/dejavu/lib/features/auth/login_page.dart) 的 `ForumEntry.start`、`ForumEntry.cacheHit` 或 `ForumEntry.cacheMiss`、`ForumEntry.restoreFinished` 与 [列表](../../apps/dejavu/lib/features/feed/feed_page.dart) 的 `Feed.firstRowFrame`。后者是首个普通行构建所在帧的框架结束回调，实际呈现时间仍需对齐栅格帧或录屏。按有缓存、无缓存和离线分组，在同设备同版本数据上比较系统首帧到首行的 P50、P95、请求数及 SQL 数。挂起网络验证缓存首行的[组件测试](../../apps/dejavu/test/login_page_test.dart)只验证顺序。

## 有缓存启动的 I/O 对照

用 [d-fid2.html](../../packages/discuz7_adapter/test/fixtures/d-fid2.html) 替换 HTTP 响应，先写入 75 条主题的首页，关闭再打开 SQLite 文件。从开库到后台复核完成，统计适配器 GET 和 Drift `runSelect`（含迁移执行器的 PRAGMA）。基线 `6cb25ea` 并行调用 `cachedEntryBoard`、`restoreSession`，再订阅延迟提交的 `watchThreadList`。改后使用 `openEntry` 和同一条列表流。各运行三轮，计数一致。

| 指标 | 基线 | 改后 |
|---|---:|---:|
| 同版 GET | 2 | 1 |
| 读取调用总计 | 98 | 9 |
| 其中三张表的列检查 | 14 | 3 |
| 其中首页快照读取 | 2 | 1 |
| 其中写入前查询主题元数据 | 75 | 0 |

改后一次批处理提交 150 条写操作。上述数字不含应用的其他订阅，并且包含首行可见之后可能发生的工作，不能直接换算成启动时延。[回归断言](../../packages/forum_store/test/request_coalescing_test.dart)

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| 「空闲时运行、急需时立刻运行」原语 `runWhenIdle` / `IdleTask`、时间切片 `IdleSlicer`（逐帧检查，不用 `scheduleTask`） | [`deferred_work.dart`](../../apps/dejavu/lib/core/deferred_work.dart) | [`deferred_work_test.dart`](../../apps/dejavu/test/deferred_work_test.dart) |
| 微图全帖概览：首帧后空闲加载、分析预热切片、查找栏急需加载 | [`minimap_outline_loader.dart`](../../apps/dejavu/lib/features/reader/minimap_outline_loader.dart)、[`thread_reader_pane.dart`](../../apps/dejavu/lib/features/reader/thread_reader_pane.dart) `_maybeScheduleMinimapOutline` / `_mergeMinimapOutline` | [`minimap_outline_test.dart`](../../apps/dejavu/test/minimap_outline_test.dart)「reads only after the frame」、[`thread_minimap_test.dart`](../../apps/dejavu/test/thread_minimap_test.dart) 稀疏缓存走查 |
| 每楼微图分析记忆化 `MinimapAnalysisCache`（按 `Post` 实例，视频元数据变化时整体失效） | [`thread_minimap_model.dart`](../../apps/dejavu/lib/features/reader/thread_minimap_model.dart) | `minimap_outline_test.dart`「cached builds match uncached builds」 |
| 只读全帖概览 `loadCachedThreadOutline`：不取 `raw_html`、不重解析不写库、按 `(sort_key, post_id)` 键集分块（每块 400 行）、大块后台解码 | [`forum_repository.dart`](../../packages/forum_store/lib/src/forum_repository.dart) | [`read_path_test.dart`](../../packages/forum_store/test/read_path_test.dart) |
| 低版本楼层批量重解析 `BatchRawHtmlReparser`（每次读取一次 Isolate、一个写事务） | [`reparser.dart`](../../packages/forum_store/lib/src/reparser.dart)、[`discuz_reparser.dart`](../../apps/dejavu/lib/core/discuz_reparser.dart)、`ForumRepository._rowsToPosts` | 同上「outdated floors of a page are reparsed in one batch」 |
| 预取只判定不解码 `warmThreadPage`（索引行 + 末楼整数列） | `ForumRepository.warmThreadPage`、[`prefetcher.dart`](../../packages/forum_store/lib/src/prefetcher.dart) | 同上 `warmThreadPage` 组 |
| 正文页读取复用同一次 `thread_meta` 读取；`ContainingPost` 只取 `sort_key` 一列 | `ForumRepository.watchThreadPage` / `_locateCachedPage` | [`forum_store_test.dart`](../../packages/forum_store/test/forum_store_test.dart) |
| 阅读器每帧派生值记忆化：`_visiblePosts`、`_newReplies` | `thread_reader_pane.dart` | `scroll_perf_and_anchor_test.dart` |
| AI 搜索与单帖工作室证据坞点选后按帖号和楼号单次投影，关闭后释放 | [共享楼层摘录](../../apps/dejavu/lib/core/providers.dart)、[ThreadSummaryPanel](../../apps/dejavu/lib/features/ai_studio/thread_summary_panel.dart)、[AiSearchTrackView](../../apps/dejavu/lib/features/search/ai_search_track_view.dart)、[cachedFloorExcerpt](../../packages/forum_store/lib/src/forum_repository.dart) | [单楼投影与歧义](../../packages/forum_store/test/read_path_test.dart)、[引用切换](../../apps/dejavu/test/unified_search_test.dart) |
| 速览抽屉：正文读取先发，末读楼层号后取且只取一列 `cachedPostFloor` | [`thread_peek_sheet.dart`](../../apps/dejavu/lib/features/reader/thread_peek_sheet.dart) | `read_path_test.dart`「cachedPostFloor reads one column」 |
| AI 工作室面板：楼层索引改用概览读取，交接字数估算移到空闲 | [`thread_summary_panel.dart`](../../apps/dejavu/lib/features/ai_studio/thread_summary_panel.dart) `_loadCachedAndInspectPosts` / `_scheduleHandoffEstimate` | `ai_studio_test.dart` |
| 列表：首页读取先入队，行徽标订阅随后 | [`feed_page.dart`](../../apps/dejavu/lib/features/feed/feed_page.dart) `_watchRowBadges` | `feed_test.dart` |
| 启动：崩溃环与偏好、视频元数据、版块目录和任务恢复并行读取；配图索引不等待，价格目录不预读 | [`providers.dart`](../../apps/dejavu/lib/core/providers.dart) `createProduction` | `shell_test.dart` |
| [价格目录](../../apps/dejavu/lib/core/model_price_catalog_file.dart) 的 JSON 编解码和别名索引构建放在后台 isolate，按需读取并合并在途请求，模型列表关闭后释放预览 | [设置控制器](../../apps/dejavu/lib/core/settings_state.dart) | [价格回归](../../apps/dejavu/test/model_price_catalog_file_test.dart) |
| 正文缩略图优先。图片连接空闲保留 30 秒，同源 HTTP/2 共享握手与连接，仍受原图和缩略图队列约束。活跃连接无字节进展达到自适应空闲预算的一半（上限 3 秒）时，仅当 `switchBenefit` 判断换路有收益（多流恢复，或当前降权，或候选预计剩余时间至少省 25% 且 250 ms）才允许一个带 `avoidPeer` 的[备用握手](forum.md#http2-连接健康与诊断)，不预发图片 GET，不为单流另设轮询；停顿达到空闲预算即中止该流并按既有 Range 校验迁移；迁移后 10 秒内抑制投机性预建。若同连接其他流在最后一条流停顿后完成，跳过无用的备用握手。[弱网回放](forum.md#离线弱网回放)验证单流和多流故障的区别。可见预览尚未完成时，同主机有预览的自动原图在可调度时最多让行 1200ms，首批预览提前完成则立即放行。手动加载、保存与画廊不等待。小数据块按 64 KiB 阈值合并写盘，首块立即报告真实字节，此后传输进度通知至少间隔 50ms，终态即时送达。拼版不因字节进度重算宽高比。 | [ForumImageStore](../../apps/dejavu/lib/core/forum_image_store.dart) 和 [PostImageRun](../../apps/dejavu/lib/features/reader/post_image_group.dart) | [小块传输、八图滚动和原图提权](../../apps/dejavu/test/forum_image_store_test.dart) |
| 配图缓存就绪门控：同一个后台 isolate 通过 Drift `computeWithDatabase` 读取本站索引、映射行并核对目录，主 isolate 直接接收结果，读完前请求、登记、修剪与清空都等 `ready`；未入索引的文件首帧后逐个空闲校验，被请求时先校验再决定是否下载 | [`forum_image_store.dart`](../../apps/dejavu/lib/core/forum_image_store.dart) `ready` / `_adopt` / `_adoptUnindexed` | [`forum_image_store_test.dart`](../../apps/dejavu/test/forum_image_store_test.dart) `lazy index` 组 |
| 淘汰先用页计数上界，低于上限时跳过全表字节统计 | [`cache_evictor.dart`](../../packages/forum_store/lib/src/cache_evictor.dart) `estimateCacheBytesUpperBound` | `read_path_test.dart`「CacheEvictor upper bound」 |

## 业界对照与选型

- **Android 启动指标 TTID / TTFD**（[App startup time](https://developer.android.com/topic/performance/vitals/launch-time)）：系统只自动记录首帧，完整就绪须由应用自行标记。Facebook 的启动优化经验（[Improving app startup: Facebook](https://android-developers.googleblog.com/2021/11/improving-app-startup-facebook-app.html)）要求逐项审视首屏路径上「不必要的工作」，并警告在 TTID 与 TTFD 之间不要让内容位移。本仓库据此把阅读器拆成「正文首帧」与「次要就绪」两段，并用「不引起版面变化」作为能否推迟的判据（见下文红线 4）。
- **Idle Until Urgent**（[Philip Walton](https://philipwalton.com/articles/idle-until-urgent/)）：非关键初始化放到空闲时执行，用户需要结果时立刻同步执行。`requestIdleCallback` 可能迟迟等不到空闲，所以必须有兜底。对应 `runWhenIdle(maxDelay:)` + `IdleTask.runNow()`。
- **Flutter 调度器**（[`SchedulerBinding.scheduleTask`](https://api.flutter.dev/flutter/scheduler/SchedulerBinding/scheduleTask.html)）：`defaultSchedulingStrategy` 在存在瞬态帧回调（路由转场、惯性滚动、Ticker）时拒绝低于 `Priority.animation` 的任务。**但被拒绝时 `handleEventLoopCallback` 返回 `true`，`_runTasks` 立刻再排一次 `Timer.run`**：动画期间事件循环会空转、占满一个核；在 widget 测试的 `FakeAsync` 中则永不结束，零时长计时器不断堆积直至内存耗尽（本次重构中实际触发过两次）。因此 `runWhenIdle` 不用 `Priority.idle`，而是每帧结束时检查一次 `transientCallbackCount`：为 0 才在下一个事件循环里运行；当前既无待绘帧也无动画时直接运行。持续的 Ticker 会让它一直等，所以另设计时器上限（默认 1.2s）。
- **Dart Isolate**（[Concurrency and isolates](https://docs.flutter.dev/perf/isolates)）：`Isolate.run` 通过 `Isolate.exit` 移交结果而不复制，但移交前仍要校验对象图（[resqlite 实测](https://danreynolds.github.io/resqlite/blog/stories/2026-04-06-zero-copy.html)：2 万行 Map 结果中校验约占 38%），发送参数仍是复制。所以只把「输入是扁平字符串、计算量大」的工作移入 Isolate（Content JSON 解码、HTML 重解析），并按阈值决定是否值得一次 Isolate 往返。
- **长任务切片**（Chrome Long Tasks 50ms 阈值、React 并发渲染的时间切片）：一次性大计算按时间预算切成多段，段间让出事件循环。对应 `IdleSlicer` 与 `MinimapAnalysisCache.warm(budget: 6ms)`。
- **数据库单连接 FIFO**：生产库是 `driftDatabase(name: 'dejavu')` 的单个后台连接，查询按发出顺序执行。先发出的大查询会排在主内容查询前面。这一点决定了「发出顺序」本身就是关键路径的一部分。

## 关键路径红线

1. **主内容查询必须最先入队。** `initState` 里先发主内容读取（阅读器的读档点与正文页、列表首页），再订阅次要流。不能在主内容之前发全帖、全表或分组统计查询。
2. **全帖/全表读取不得早于主内容首帧。** 只服务概览的读取（微图、统计、索引）在首个主内容事件之后，经 `runWhenIdle` 发出。用户动作需要结果时用 `IdleTask.runNow()` / `MinimapOutlineLoader.urgent()` 提前，不另起一条无条件路径。
3. **概览读取用概览接口。** 只需结构、计数或楼层号时，不用 `loadCachedThreadPosts` / `loadCachedThreadPages`（它们取 `raw_html`、可能重解析并写库），改用 `loadCachedThreadOutline`、`cachedFloorCounts`、`cachedPostFloor` 或 `selectOnly` 投影所需列。概览接口返回的 `Post.rawHtml` 为空，不得用于编辑、引用、导出或 AI 输入。
4. **能否推迟，以「是否改变版面」为判据。** 会插入或改变正文上方/行内高度、编号的内容（AI 脉络卡、划线、读书笔记标记、引用芯片楼层号）留在首帧路径，但必须走轻量查询。只改变图标状态、不移动版面的内容（收藏星标、交接字数统计）推迟到空闲。
5. **`build()` 与滚动回调只做常数或增量工作。** 每次滚动都会读取的派生值（过滤后的楼层表、新回复定位、微图快照）必须按输入记忆化。微图快照按版本键缓存，每楼重计算由 `MinimapAnalysisCache` 承担。
6. **不用 `scheduleTask(Priority.idle)` 等待空闲。** 它在动画期间空转事件循环，在测试中死循环。统一用 `runWhenIdle` / `IdleSlicer`。
7. **主 Isolate 上的单段工作不超过一帧预算。** 超过的计算切片（`IdleSlicer`，单片 ≤ 6ms）。输入扁平且计算量大的工作移入 `Isolate.run`，闭包只捕获参数（写成静态函数，避免捕获 `this`）。
8. **按行批处理，不按行等待。** 解码与重解析整批完成：一次 Isolate 往返、一个写事务。不在循环里对每行 `await` 一个 Future，否则每行都要排一次微任务，并会推迟同一事件循环中的其他读取。
9. **预取只判定、不读取。** 预取用 `warmThreadPage`：新鲜页只读索引行和末楼整数列，不解码正文；过期页加入单飞。
10. **周期性维护先用廉价上界。** 先用 `PRAGMA page_count/freelist_count/page_size` 这类 O(1) 统计判断是否需要精确扫描，低于阈值直接返回。
11. **启动只等首帧所需。** 相互独立的初始化并行等待（Dart 3 记录的 `.wait`），各自处理失败。会被同步查询的状态改为惰性时必须先加就绪门控（参照 `ForumImageStore.ready`）：读完前同步查询返回「未知」而不是「不存在」的结论被用于发请求；所有会据此下载、写盘或删除的路径先等待就绪；早先交出的监听在就绪后刷新。门控的 Future 不得以错误结束，否则所有等待者一起失败。

## 实测（2026-12-16，Linux 桌面，JIT 测试环境，合成 4,000 楼帖：80 页 × 50 楼）

| 场景 | 优化前 | 优化后 |
|---|---|---|
| 首页本地读取单独执行 | 2–3 ms | 1–3 ms（再省一次 `thread_meta` 查询） |
| 首页读取排在全帖微图读取之后（原 `initState` 顺序） | ~190 ms | 不再排队：全帖读取在首帧后空闲发出 |
| 全帖读取 `loadCachedThreadPages`（含逐行 `await`） | ~190 ms | ~85 ms（整批解码） |
| 微图概览读取的最长主 Isolate 停顿 | ~190 ms（逐行解码） | 5–10 ms（`loadCachedThreadOutline`：分块 + 后台解码） |
| 微图快照构建（`build()` 内同步执行） | 400–570 ms，每次笔记/划线/筛选/摘要变化都重跑 | 首次分析预热 ~500 ms，切成约 78 片、每片 ≤ 6ms；之后每次重建 22–28 ms |
| 重解析一页 50 个低版本楼层 | 50 次 Isolate 往返 + 50 次单独 UPDATE | 1 次 Isolate 往返 + 1 个写事务 |
| 预取已新鲜的页 | 读取并解码整页正文 | 2 个小查询，不解码 |
| 启动后淘汰检查（低于上限） | 全表 `SUM(LENGTH(raw_html)+…)` | 一次页计数查询 |
| 启动等待配图缓存 | 读索引 + 列目录；索引缺失时还要在 `runApp` 前逐个解码全部配图文件 | 不等待：索引后台读取，缺失索引的文件首帧后空闲校验 |

基准脚本未入库。复现方法：用 `NativeDatabase.createInBackground` 灌入同规模帖子后计时 `watchThreadPage().first`，并用 1ms 定时器的最大延迟衡量主 Isolate 停顿。

## 新增读取 / 初始化检查清单

1. 它是主内容吗？不是的话，它会改变版面吗（红线 4）？
2. 它在主内容查询之前入队了吗（红线 1）？
3. 它读了比所需更多的列或行吗？能否用 `selectOnly` 投影、计数或概览接口（红线 3）？
4. 它在 `build()`、`ValueListenableBuilder` 或滚动回调里重复计算全量数据吗（红线 5）？
5. 最坏规模（≥ 4,000 楼、≥ 300 MiB 缓存）下单段主 Isolate 耗时多少？超过一帧就切片或移入 Isolate（红线 7）。
6. 推迟的工作有没有急需路径（`runNow` / `urgent`）？有没有在 `dispose` 中取消？
7. 测试是否断言了「首帧前没有发出全量读取」或「调用次数」？只看 UI 结果发现不了排队与长帧。

## 已知限制与后续

- `_saveThreadPage` 在写事务内对「低版本且原文已变」的旧楼层逐条重解析以比对哈希。这只在解析器升级后、遇到被编辑的楼层时发生，暂未批处理。
- 配图索引读完之前（首帧后启动或按需提前）挂载的配图先按占位布局，索引到达后经 `watch` 刷新并由锚点校正补偿高度变化。AI 加载桥的同步 `isCached` 在此窗口内返回 false。
- 淘汰的页计数上界包含 AI、搜索索引等其他表。总库超过 200 MiB 时仍会执行一次精确扫描；可改为维护运行计数。
- 「日报」页首帧前串行加载 13 天足迹、逐卡全帖读取用于失效判定；收藏页首次 `build()` 同时打开两个 Tab 的 6 个流；「我的发言」页同时启动 4 个流和 2 次同步；列表 `build()` 订阅整个 `aiTaskOrchestratorProvider`，导致每次日报预览更新都重排合并列表。以上为首轮代码审计的发现，尚未逐一复核，按本文红线排期处理。
- 微图首次分析预热在 JIT 下约 500 ms（切片执行，不产生长帧）。若需更快，可把与视频元数据无关的文本统计移入 Isolate。

[日报批量订阅](../../apps/dejavu/lib/features/ai_studio/daily_reading.dart)在 runWhenIdle 按保存的 payload 去重，稳定集合复用订阅，分批最多 800 个 tid。只投影最后活跃时间，速览进度由局部监听绘制。[日报回归](../../apps/dejavu/test/daily_catchup_hub_test.dart)

### 端侧文字识别

[OCR 服务](../../apps/dejavu/lib/core/ocr_service.dart) 在首次订阅后异步核实已安装模型，启动与论坛列表不等待识别。画廊只在当前原图解码后的帧回调发起识别。单队列限制峰值并发，图像字节上限 48 MiB、像素上限 3200 万（由 `OcrEngineConfig` 统一配置）。[识别引擎](../../apps/dejavu/lib/core/ocr/engine.dart) 在常驻 worker isolate 执行解码、检测和识别，按模型文件指纹与配置签名复用 ONNX 会话，按分片和逐行批次反馈进度、检查取消。固定使用 CPU Execution Provider，不启用 XNNPACK；Android ORT 1.23.2 的 XNNPACK 在 PP-OCRv6 推理中会原生崩溃，Linux 随包 ORT 1.22.0 也仅暴露 CPU；检测保持长边约 1600、面积约 150 万像素上限；高宽比超过 2 且高于 2400px 的长图按高度分片，上下扩 112px，按检测中心归属消重。非 AVIF 图像在 root isolate 用 Flutter 平台解码器（`dart:ui` `ImageDescriptor`）解码并处理 EXIF 方向，RGBA 像素经 `TransferableTypedData` 交给 worker 转为紧凑 RGB（白底合成半透明像素）；平台解码失败时回退 worker 内 `package:image` 解码，AVIF 仍走原生解码。检测与识别共用同一份图像；双线性缩放、裁剪、BGR/NCHW 排布与归一化融合为单遍写入 ORT 输入张量，静态复用归一化 LUT，避免中间缩放图与输入拷贝。DB 连通区域复用 `marked`/`queue` 缓冲；识别输出由常驻 `OcrTopK` 小图（TopK k=1）在 ORT 内归约为每步索引与置信度，Dart 侧只做峰值解码，TopK 会话不可用时回退全词表 argmax 扫描。worker 间图像字节与像素经 `TransferableTypedData` 传递。基于轴对齐连通区域做 DB 后处理，双栏仅在存在连续空隙时分区，按原像素裁行并使用 CTC 峰值估算字符边界。超过 1500 个候选框时终止。引擎在 isolate 内记录解码、检测/识别预处理、模型推理、DB/CTC 后处理与模型加载耗时，`OcrService.diagnostics` 保留最近 30 次运行（含来源、模型、Provider、会话复用、墙钟、`unattributedMs` 与错误）并记录缓存命中计数；图片摘要经常驻 `ImageDigestWorker` 计算，档案编解码同步完成，不再为每张图派生临时 isolate；启用 OCR 后在空闲时预热模型会话并跑一次空推理，首次推理受[崩溃标记](architecture.md#端侧推理原生崩溃防护)保护；开发者调试工作台「端侧 OCR 诊断」可运行内置样图、查看阶段耗时与可用 Provider 并导出脱敏 JSON。正文、测试入口、画廊、AI 共享相同推理路径；测试图不进入论坛图缓存。旋转文字和混排表格的区域与顺序不保证精确。[Dart 固定开销基准](../../apps/dejavu/benchmark/ocr_dart_benchmark_test.dart) 覆盖纯 Dart 与平台解码、RGBA 转换、检测/识别预处理、DB 后处理、全词表与 TopK 峰值 CTC 解码及常驻摘要 worker（输出 p50/p95/min/max），可在 apps/dejavu 运行 `flutter test benchmark/ocr_dart_benchmark_test.dart`；[TopK 模型回归](../../apps/dejavu/test/ocr_topk_test.dart)；[诊断回归](../../apps/dejavu/test/ocr_service_test.dart) · [调试工作台回归](../../apps/dejavu/test/debug_workbench_test.dart)

[正文自动 OCR](../../apps/dejavu/lib/features/reader/reader_image_ocr.dart)在可见配图首帧后经 runWhenIdle 排队。移出视口时跳过未开始的工作，已进入推理的图片可完成索引。后台一次仅向共享队列提交一张，避免画廊等待整组图片。进度只重绘对应图片的覆盖层，命中缓存不显示识别进度。

[档案编解码](../../apps/dejavu/lib/core/ocr/archive.dart)在 isolate 中完成，复用同站点、同模型版本和相同输入字节的档案。[本地检索](../../packages/forum_store/lib/src/unified_search_store.dart)不取坐标 JSON，不为 OCR 扫描文件或回读历史帖子。只有请求识别结果的画廊和工具需要恢复行框。

### 端侧语义搜索

[语义服务](../../apps/dejavu/lib/core/semantic_service.dart)在首帧后读取，启动 6 秒后经 runWhenIdle 开始对账。推理、向量库和检索都在[worker isolate](../../apps/dejavu/lib/core/semantic/engine.dart)中运行，主 isolate 只传递指纹与文字。精确搜索有命中时不加载模型。两次完整对账至少隔 3 分钟，枚举按 500 行分页沿 rowid 走，避免长时间占住唯一的数据库连接。对账、批次与安卓让出时间的规则见[后台整理](semantic-search.md#后台整理)。
