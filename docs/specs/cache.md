# 缓存、请求合并与取数规则（`cache`）

> 状态：生效（正文页单飞、列表与搜索合并、本地优先翻页、列表翻页优先级、活动镜像有效期）\
> 核对日期：2026-12-16\
> 上游：[`storage.md`](storage.md)（表结构、SWR 落盘、删改校正）· [`feed-reader.md`](feed-reader.md)（阅读器翻页交互）· [`app-shell.md`](app-shell.md)（配图缓存）

本文汇总全站「何时读本地、何时联网、并发请求怎样合并」的规则，作为防止重复下载与性能回退的唯一依据。表结构和落盘细节仍以 `storage.md` 为准。

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| 键控单飞：引用计数取消、仅排队期的作用域释放、优先级继承、强制刷新取新、跨键加入 `tryJoin` | [`single_flight.dart`](../../packages/forum_store/lib/src/single_flight.dart) | [`request_coalescing_test.dart`](../../packages/forum_store/test/request_coalescing_test.dart) |
| 预取升级 `RequestPromotion`、作用域信号 `scopeSignal` | [`request_scheduler.dart`](../../packages/forum_store/lib/src/request_scheduler.dart) | 同上 |
| 有界 TTL 内存缓存（LRU 淘汰，失败不入缓存） | [`memory_cache.dart`](../../packages/forum_store/lib/src/memory_cache.dart) | 同上 |
| 正文页、版块列表、时间窗口、远端搜索、楼层定位的合并入口 `_coalesce`；末页与第 n 页同页共享 `_joinEquivalentThreadPage` 及按实际页号的落盘排序 | [`forum_repository.dart`](../../packages/forum_store/lib/src/forum_repository.dart) | 同上、[`forum_store_test.dart`](../../packages/forum_store/test/forum_store_test.dart) |
| 成员资料 SWR 合并 | [`profile_stats_store.dart`](../../packages/forum_store/lib/src/profile_stats_store.dart) | 同上 |
| 发言镜像有效期 `isMirrorFresh` | [`my_activity_store.dart`](../../packages/forum_store/lib/src/my_activity_store.dart)、[`my_activity_page.dart`](../../apps/dejavu/lib/features/profile/my_activity_page.dart) | 同上、[`compose_test.dart`](../../apps/dejavu/test/compose_test.dart) |
| 主题列表翻页：优先级分场景、排队请求升级、忙时补发 | [`feed_page.dart`](../../apps/dejavu/lib/features/feed/feed_page.dart) `_loadNextPage` / `_scheduleNextPageCheck`、`ForumRepository.promoteThreadListRequest` | [`feed_test.dart`](../../apps/dejavu/test/feed_test.dart)、[`request_coalescing_test.dart`](../../packages/forum_store/test/request_coalescing_test.dart) |
| 统一预取（缓存判定后再合并；判定只读索引行与末楼整数列，不解码正文） | [`prefetcher.dart`](../../packages/forum_store/lib/src/prefetcher.dart)、`ForumRepository.warmThreadPage` | 同上、[`read_path_test.dart`](../../packages/forum_store/test/read_path_test.dart) |
| 阅读器本地优先翻页、微图停留预窥 | [`thread_reader_pane.dart`](../../apps/dejavu/lib/features/reader/thread_reader_pane.dart) `_loadAdjacentPage` / `_handleMinimapDwellPrefetch` | [`reader_test.dart`](../../apps/dejavu/test/reader_test.dart)「boundary paging is local-first」 |
| 应用层直连 `refreshThreadPage` 白名单、适配器读取必须经调度器 | [`network_access_rules_test.dart`](../../apps/dejavu/test/network_access_rules_test.dart) | 本身即守护测试 |
| 远端收藏分页经调度器 | [`collections_store.dart`](../../packages/forum_store/lib/src/collections_store.dart) `syncRemoteFavorites` | `collections_store_test.dart` |
| 统一搜索按钮强制取新，切换模式复用近期结果。下一页或楼层定位失败时保留已载入的结果，重试只请求失败的那一页 | [`unified_search_sheet.dart`](../../apps/dejavu/lib/features/search/unified_search_sheet.dart) | [`unified_search_test.dart`](../../apps/dejavu/test/unified_search_test.dart) |

## 业界对照与选型

- **TanStack Query**：按查询键去重在途请求，`staleTime` 内的预取不联网。对应本仓库的 SWR 策略与 `Prefetcher`。
- **Go `x/sync/singleflight`**：同键并发调用只执行一次。本仓库在此之上加了调用方引用计数，每个调用方可以单独取消。
- **Glide 预取**：预取用低优先级，不抢占正在执行的请求。对应调度器的两级队列，以及排队中任务的升级。
- **`package:async` 的 `AsyncCache.ephemeral`**：只能合并单个无键调用，不支持取消、优先级或强制取新，所以不采用。Riverpod 的 family 去重仅限应用层，无法覆盖纯 Dart 包。因此在 `forum_store` 中自建约 200 行的 `SingleFlight` 与 `ExpiringMemoryCache`，不引入新依赖。

## 从登录到首页

[ForumRepository.openEntry](../../packages/forum_store/lib/src/forum_repository.dart) 并行读取首选版的本地快照和登录状态。[Flutter 离线优先](https://docs.flutter.dev/app-architecture/design-patterns/offline-first)中的本地先发模式让缓存先显示。[singleflight](https://pkg.go.dev/golang.org/x/sync/singleflight) 只合并重叠的调用，而恢复请求可能在工作台挂载前完成。参考 [SWR 去重](https://swr.vercel.app/docs/advanced/performance)，这里把复用范围限定为一次导航。

- `ForumEntry` 把本地和远端结果交给同一仓库的首次非强制「最新」首页订阅，随后失效。快照内的版块、页号与模式必须匹配缓存键，否则回退到对应版块的主题索引。启动读盘异常视为未命中，登录页和列表页仍可共享已验证身份的远端响应。匹配首选版时复用在途或已完成的响应，仍走列表写代际、统计采样和更新胶囊。手动刷新、其他模式或页码不会接手。手动登录成功后也可复用确认身份的列表，凭据提交不参与自动重试。
- 缓存落在其他可见版时只接手本地页。不同版块、缺少可用列表或适配器不支持联合读取时，按列表策略单独获取。恢复请求失败时，同版不自动补发第二次，保留缓存供阅读和手动重试。
- 普通首页在 60 秒内已有子版导航时直接使用缓存。缺少导航、过期、强刷仍可请求。若登录已请求同版，消费该响应无需再发包。

[请求次数、顺序与 SQL 断言](../../packages/forum_store/test/request_coalescing_test.dart) · [从登录到首行](../../apps/dejavu/test/login_page_test.dart)

## 缓存层级一览

| 数据 | 存放 | 有效期 / 上限 | 失效与淘汰 |
|---|---|---|---|
| 正文页 `thread_page` + `post_cache` | Drift | 末页 10 分钟，或列表回复数、末回时间领先时立即复核；其余页 24 小时 | `CacheEvictor` 200 MiB 整帖淘汰 |
| 版块「最新」列表页 | Drift `board_list_page_cache` | 首页 60 秒（`listFirstPageTtl`） | 后台复核可延迟提交，见 `storage.md` |
| 成员主题搜索页 | Drift `member_topic_page` | 首页 60 秒 | 显式刷新或成员变化时重新分页 |
| 成员资料 | Drift `user_profile_cache` | 15 分钟 | `force` 刷新 |
| 远端主题收藏 | Drift `forum_favorite_thread` | 收藏页自动同步间隔 5 分钟 | 手动同步；分页抓取经调度器 |
| 我的主题 / 回帖镜像 | Drift 镜像表 + 会话游标 | 本会话 5 分钟（`MyActivityStore.mirrorTtl`） | 之后本机发帖、手动同步或重启 |
| 系统消息 | Drift `system_notice` | 按站点和登录 UID 长期保留 | 菜单计数大于 0、首次同步或打开系统消息时合并，远端消失不删除 |
| 回复提醒历史 | Drift `thread_notice` | 按站点和登录 UID 长期保留 | 打开回复页或主动刷新合并，远端消失不删除 |
| 远端搜索结果 | 内存 `ExpiringMemoryCache` | 3 分钟，32 条 | 失败不缓存；搜索按钮（`force`）总是重新请求 |
| 楼层 ID → 主题与页码 | 先查 `post_cache`，再查内存 | 6 小时，256 条 | 未找到不缓存 |
| 正文配图 | 图片文件 + SQLite 尺寸索引 | 300 MiB | 见 `storage.md`「应用侧配图缓存」 |
| 头像 | 磁盘 | 30 天，500 MiB | 按修改时间修剪 |
| 语义向量 | 独立 SQLite `semantic-v1/index.sqlite` | 无过期时间 | 每次对账按指纹更新，主库已无的内容随之删除，见 `semantic-search.md` |
| 视频元数据 | 内存 + SQLite | 点播 6 小时，直播 30 秒（直播不落盘） | 见 `forum.md` |

[图片索引](../../apps/dejavu/lib/core/forum_image_store.dart)与[视频缓存](../../apps/dejavu/lib/core/video_metadata_cache.dart)经 [MediaCacheStore](../../packages/forum_store/lib/src/media_cache_store.dart) 按站点写入变更行。仅有尺寸信息不能判定原图已落盘。无索引的已有图片按字节校验后复用。清空图片缓存同时清空本站尺寸索引，保留 OCR 档案。新旧版本切换无需导入 JSON。视频元数据的加载和差量提交共享同一队列，加载能看到之前排队的提交。坏行独立忽略，清理失败也能使用其余封面和标题。[视频回归](../../apps/dejavu/test/editorial_video_test.dart)

## 请求合并（单飞）契约

所有经 `ForumRepository._coalesce` 或 `SingleFlight` 发出的请求都满足：

1. **同键一飞**：键由请求的语义参数组成。正文页为 `threadId + 页号 / 末页 / 楼层 ID`。列表为 `版块 + 模式 + 页号`，时间窗口另加秒数和排序。搜索为全部查询字段，关键词去除首尾空白。定位为楼层 ID，资料为 `站点 + 用户`。
2. **引用计数取消**：调用方通过自己的 `cancellation` 离开时，立即收到 `RequestCancelledException`，其他调用方不受影响。最后一个调用方离开后才中止共享请求，并将其移出在途表，后来者不会加入已取消的请求。
3. **作用域只释放排队中的调用方**：`scope` 经 `scopeSignal` 观察 `cancelScope`。请求发出后不因作用域被中止，与调度器原有语义一致。共享任务本身不挂作用域，版块页撤销预取不会影响已经加入同一请求的阅读器。
4. **优先级继承**：用户优先级的调用方加入仍在排队的预取时，任务移到用户队列队尾，诊断上下文同步记为 `user`。已经执行的请求不被抢占，也不会降级。
5. **强制刷新取新**：`watchThreadPage(force: true)`、`watchThreadList(force: true)` 与资料 `force` 以 `joinDispatched: false` 调用，只加入尚未发出的请求。已发出的旧请求继续服务原来的调用方。
6. **落盘一次且有序**：正文页在飞行内只落一次盘。重叠的请求按发出序号提交（排序键见第 9 条），较早发出但较晚到达的响应不写库，并把较新的缓存页返回给它的调用方。列表合并的是网络响应，各调用方的写入策略（`updateListCache`、写代际）保持各自独立。资料在飞行内只写一次。
7. **进度回调**：只有发起者的 `onProgress` 接收传输进度，后加入的调用方没有字节进度。
8. **末页与第 n 页同页共享**：仓库记住每帖最近一次已知总页数 n（来自响应与 `thread_meta`，最多 512 帖）。`PageNumber(n)` 与 `LastPage` 互相加入对方在途的请求，但不改写请求本身：`LastPage` 仍表示「此刻的末页」。共享响应先校验：`PageNumber(n)` 要求返回第 n 页，`LastPage` 要求返回页即末页。不符时（帖子已增页或删减）该调用方再发自己的请求。强制刷新同样只加入尚未发出的请求。
9. **按实际页号排序落盘**：正文页的提交序号按帖子与**服务端返回的页号**记录，而非按定位器。较早发出的 `LastPage` 响应晚到时，不会覆盖较新的 `PageNumber(n)` 写入，反之亦然。

## 本地优先规则（红线）

- **UI 读帖子页一律用 `watchThreadPage` / `loadThreadPage`**。首个本地页立即呈现，只有缺页或过期页才联网，复核失败时保留本地页。`refreshThreadPage` 是纯网络接口：应用层直接调用必须先读本地（如 `cachedFirstPage`），并登记在 `network_access_rules_test.dart` 白名单中，写明原因。
- **预取即 SWR**：`Prefetcher.prefetchThreadPage` 经 `ForumRepository.warmThreadPage` 先按缓存策略判定，再加入单飞，有效期内零请求、零正文解码。不要再写无条件抓取的预取，也不要用 `watchThreadPage().drain()` 代替判定。首屏关键路径规则见 [`perf.md`](perf.md)。
- **阅读器翻页**：向下挂载新页后预取下一页，保持一页预读。仅当复核页整页位于视口顶楼之上时才做锚点补偿；向下追加不移动视口，也不打断惯性滚动。回复跳转预览期间不翻页、不预取。
- **用户动作可强制取新**：下拉刷新、发帖后跳末页、增速采样等以 `force` 语义取数，绝不复用发出时间早于用户操作的响应。
- **所有论坛请求经 `RequestScheduler`**：包括适配器的扩展接口（「我的主题 / 回帖」、远端收藏分页）。调度器提供并发上限、间隔抖动与 429 退避。应用层不直接调用适配器的读取方法，必须调用时包在 `scheduler.schedule` 内，并由 `network_access_rules_test.dart` 守护。
- **有服务端频控的接口必须有内存缓存**（如远端搜索），相同查询在有效期内不再请求。
- **不可变映射永久复用**：楼层 ID 所属主题不会变化，解析结果缓存复用。只缓存成功结果。

## 发帖结果核对

[SubmissionChecker](../../packages/forum_store/lib/src/submission_check.dart) 在发帖或回帖没有收到结果时，经 `RequestScheduler` 查「我的回帖」或「我的主题」第一页。不查帖子末页，因为倒序浏览和待审核内容都会让末页漏掉新帖。

- 最多查三次，间隔 3 秒和 8 秒，合计不超过 30 秒。查到即停。重发前再查一次（`once: true`）。
- 时间下限取发帖表单的 `posttime`，用论坛时钟，不受本机时间影响。列表时间只到分钟，按分钟比较。
- 回帖比对主题 ID、时间和摘要。摘要只比字母与数字，去掉「回复 名字」首行后须整段相等，或在约 100 字节处被截断。论坛摘要会连文字一起去掉链接与代码块，比对时同样处理。只有图片或表情的回帖没有可比内容，一律归为 `unknown`，因为误判成功会删掉草稿和图片。新主题比对版块、时间和标题。列表只有最后回复时间，同名旧主题有了新回复也会显得很新，所以还要求主题 ID 在列表中最大、最后回复人是本人，否则归为 `unknown`。
- 结果分三种。`found` 表示论坛已有，按发送成功处理。`notFound` 表示论坛给出了有效列表且暂时没有这条。响应慢的论坛可能稍后才入库，不能写成「没有发出去」。`unknown` 表示请求失败、列表为空，或有相似但不一致的内容，不能当作没发出。

[匹配规则、多次查询与超时](../../packages/forum_store/test/submission_check_test.dart)

## 主题列表翻页

[EditorialFeedPane._loadNextPage](../../apps/dejavu/lib/features/feed/feed_page.dart) 是唯一入口：

- **触发**：滚动到可滚动距离的 80%，或点列表底部「加载下一页」、筛选空态的「加载下一页」、失败横幅的「重试下一页」。增速榜模式、已无下一页、该页已请求过时不发请求。
- **每次联网，不读本地缓存**：第 1 页是冻结展示的，第 2 页起若用旧缓存拼接会错位，所以第 2 页起始终请求论坛。跨页重复的主题按 ID 去重。同一会话内切走再回来，用内存快照恢复已加载的分页。
- **不预读下一页**：80% 阈值本身起预取作用。`Prefetcher` 不再提供列表页预取。
- **优先级分场景**：滚动触发属于投机加载，用预取优先级。点按钮或重试用用户优先级。滚动触发的请求仍在排队、而页尾骨架已露出（`extentAfter < 1`）或用户点了按钮时，经 [ForumRepository.promoteThreadListRequest](../../packages/forum_store/lib/src/forum_repository.dart) 把排队中的请求升为用户优先级。升级只调整调度队列，不新发请求，也不多写一次库。
- **忙时不丢请求**：第 1 页后台复核等列表请求进行期间，滚动触发会跳过；这期间的点按会记下（仅限当前版块与模式的代际）。请求结束后的下一帧重新检查：有记下的点按，或仍越过 80% 阈值，就补发翻页。
- **成员主题翻页**：`refreshMemberTopics` 按 `用户 + 页号 + 分页路径` 合并请求；重新开始（`restart`）时不复用已发出的请求。

[请求升级与成员主题合并测试](../../packages/forum_store/test/request_coalescing_test.dart) · [忙时补发与优先级回归](../../apps/dejavu/test/feed_test.dart)「pagination resumes after page one revalidates」

### AI 全文搜索取页

[ForumAgentContext](../../apps/dejavu/lib/features/ai_studio/forum_agent_context.dart) 复用 [ForumRepository](../../packages/forum_store/lib/src/forum_repository.dart) 的搜索、定位和正文单飞。全文请求走 `searchForumRemoteOnly`，与标题查询分键。每个结果页按下一页地址分键，会话内已读页不再请求。手动搜索加载下一页时，全文命中按 PID、标题结果按主题 ID 去重。两种模式均按 `days` 区分缓存，省略和 0 共享不限时间的结果与会话 TSV。会话内仅复用远端成功结果。离线或冷却时返回的本地标题匹配不消耗成功查询额度，网络恢复或冷却结束后可用相同条件重试。只有选中可见 PID 时才调用 `resolveRemotePostLocation`，再通过 `loadThreadPage` 读取返回页码，缺页码时用 `ContainingPost`。搜索、定位和取页沿用对应工具调用的取消令牌。[请求次数回归](../../apps/dejavu/test/eval_driver_test.dart) 覆盖同词切换模式、重复检索、定位重试、复读和隐藏版块。

## 新增取数入口检查清单

1. 是否已有本地数据，能否先呈现、再在后台复核？
2. 同一数据是否可能被多个入口同时请求（阅读器、预取、AI、预窥、设置页）？若可能，接入 `_coalesce` / `SingleFlight`，并确定键。
3. 是否存在「必须取新」的用户动作？给这些调用传 `joinDispatched: false`。
4. 取消信号是否由每个调用方单独传入，作用域是否只用于批量撤销排队中的工作？
5. 写入是否幂等，重叠响应是否可能覆盖较新的数据？
6. 测试是否断言请求次数（`requestedLocators`、`calls`、`listCalls` 等）？只断言 UI 结果不够，重复下载在界面上看不出来。

## 已知限制

- `ContainingPost` 在响应返回前不知道落在哪一页，仍按楼层 ID 单独请求；它与同页请求的落盘顺序仍受第 9 条保护。
- 共享请求在发起者的 Zone 中运行，`ForumRequestContext.isRevalidation` 反映的是发起者。若任务在调度间隔等待期间被升级，诊断标签可能仍是 `prefetch`。两者都只影响诊断。
- 升级后不降级：唯一的用户调用方离开后，任务仍留在用户队列。

[日报速览](../../apps/dejavu/lib/features/reader/thread_peek_sheet.dart)只复用目标页 SWR。断点检查、目录与反馈限本地，禁止为自动已读补抓其他页。[日报回归](../../apps/dejavu/test/daily_catchup_hub_test.dart)

## 提醒与会话

[ForumRepository](../../packages/forum_store/lib/src/forum_repository.dart) 对话列表、帖子提醒和单人历史各自通过 RequestScheduler 和 SingleFlight 调度，键包含当前账号和页码，历史还包括收件人。用户刷新不加入已派发请求，写入不参与合并，限流不自动重发。菜单观察不增加请求，列表、会话及通知只在用户显式打开或刷新时获取。成员头像默认档案不会读取私信，宽屏不自动打开首封。

[InboxState](../../apps/dejavu/lib/features/profile/inbox_controller.dart) 按站点与登录 UID 隔离，已有列表与历史先展示，网络失败保留原记录。快速关闭再打开同一联系人会等待原请求，展示成功才移除对应会话的未读，完整列表返回时用 NEW 校准。只在内存合并已确认回执，避免短时漏行导致重复发送。切换账号销毁订阅并取消该作用域请求。[请求次数与故障回归](../../apps/dejavu/test/inbox_controller_test.dart) · [调度门禁](../../apps/dejavu/test/network_access_rules_test.dart)。

[回复提醒](../../apps/dejavu/lib/features/profile/inbox_controller.dart) 首次打开及刷新时先读本机主题概览，初始最多 50 个主题，再复用 [loadThreadNotices](../../packages/forum_store/lib/src/forum_repository.dart) 单飞请求。回读同一楼更新记录，空响应、失败和重启不清历史。成功取到远端列表后只清论坛菜单提示，保留本机 NEW。入口显示菜单提示与本机未读数的较大值，避免重复计数。两者分别按账号保存到偏好，本机条数在读库、同步或打开正文时依数据库校准。加载更多先按 50 个主题增加本机列表上限，本机主题全部可见后才按用户请求继续远端分页。单帖历史按 20 条独立翻页，不消耗远端页码。本机写失败保留内存行并在下次成功取数时重试。被动菜单观察不访问 notice.php。私信不进入回复历史。[离线、请求次数、重试回归](../../apps/dejavu/test/inbox_controller_test.dart)

[loadSystem](../../apps/dejavu/lib/features/profile/inbox_controller.dart) 在会话列表返回后执行，该页菜单已带最新计数。计数大于 0，或该账号从未成功同步过时才请求 `notice.php?filter=systempm`，平时打开「消息」只有一次请求，会话列表失败时不再追加请求。打开系统消息时，本次启动尚未取过或计数大于 0 才再取一页，手动刷新始终请求。计数与本机未读按账号存入偏好，写库失败时保留计数，下次重取。[请求次数、重启与写入失败回归](../../apps/dejavu/test/inbox_controller_test.dart)

[threadDisplayed](../../apps/dejavu/lib/features/profile/inbox_controller.dart) 只由正式阅读器挂入正文后触发。打开提醒列表、点刷新、回看本地历史和预取均不消除 NEW。直接进帖且只有菜单数字时，不提前请求会改变论坛读态的提醒页，等首次读到目标 ID 后再按[本机打开时间](storage.md#schema-v29--本机回复未读)核对。此时菜单提示可能暂时保留。[跨重启、先读后同步与二次来信回归](../../apps/dejavu/test/inbox_controller_test.dart)

[本机主题概览和历史](../../packages/forum_store/lib/src/notice_history.dart) 只联查同站同主题且未删除的 `post_cache`，无需额外论坛请求。缓存被淘汰后仅保留提醒字段。网络错误保留本机记录。使用“只看新回复”从所有主题筛选，避免被首页上限截断。[本机翻页与请求计数](../../apps/dejavu/test/reply_notices_test.dart)

[InboxState.load](../../apps/dejavu/lib/features/profile/inbox_controller.dart) 在非翻页读取时重新投影缓存摘要，即使内存中已有列表，离线刷新也不复用已清理的正文。空页且无待补写记录时无需第二次查询概览。退出原帖返回记录和横竖屏切换只恢复当前视图，不重发列表请求。[清缓存后离线刷新](../../apps/dejavu/test/reply_notices_test.dart) · [双端请求计数](../../apps/dejavu/integration_test/reply_navigation_test.dart)

[ForumImageStore](../../apps/dejavu/lib/core/forum_image_store.dart) 的视觉原图请求遇到超时、连接中断或 HTTP 502/503/504 时，在原任务内最多重试一次，共享并发槽、取消令牌和临时文件。重试重新检查每跳地址，仅在相同有效 URI 且验证器匹配时[续传临时文件](storage.md#应用侧配图缓存)，不增加重试次数。同一任务须仍有视觉等待者且带地址校验，取消、404、安全校验或格式失败不重试。[共享重试、取消与脱敏回归](../../apps/dejavu/test/forum_image_store_test.dart)

### 原图与识别结果

[OcrService](../../apps/dejavu/lib/core/ocr_service.dart) 在 SQLite 中以站点、输入图片 SHA-256 和模型版本复用识别档案，同一图片的不同网址和楼层各自保留来源。画廊与 AI 仅处理原图。正文只用已解码的缓存图片，按原图图键关联[搜索来源](storage.md#schema-v33--正文自动-ocr-与搜索来源)。缩略图和后台 Tiny 不向画廊或 AI 发布行框。命中相同原图和模型版本后，画廊直接恢复档案并切换搜索来源。搜索预览仅使用已登记的缓存原图或缩略图，原图专用查找 byKey 仍只按精确键命中。[缩略图晋升回归](../../apps/dejavu/test/forum_image_store_test.dart)单个进程保留最近 32 个空闲图槽，正在监听或排队的图槽不会被淘汰。相同缓存对象的在途识别合并。重新读取已完成的结果时，先重新核对原图指纹再复用，避免同一路径被覆盖后发送旧文字。画廊与 AI 共享任务，暂停读图只释放 AI 等待者，禁用或切换模型取消旧代任务。档案布局损坏时从原图重新生成。已完成结果含原文、置信分、行框、字符边界与可单独撤销的校对值。AI 写前检查原图指纹和快照版本，事务成功后刷新同图订阅。关闭功能保留档案，移除模型仅删除对应权重和暂存下载。

