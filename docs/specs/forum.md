# 论坛契约与 Discuz7 适配器

> 状态：M1.1 & M1.2 & 远端关键词搜索（`SearchForumAdapter`）& 远端主题收藏（`FavoriteForumAdapter`）& 出版级发帖与回帖（`WritableForumAdapter` · E1+）已实现  
> 核对日期：2026-12-17\
> 上游设计：[`docs/architecture.md`](../architecture.md) 第 4–5 节

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| 列表和日报的主题新旧判定 `inferNewThread`、创建日 `threadCreationDay` | [thread_activity.dart](../../packages/forum_core/lib/src/thread_activity.dart) | [判定优先级和日界测试](../../packages/forum_core/test/thread_activity_test.dart) |
| 领域模型与分页契约 | [`models.dart`](../../packages/forum_core/lib/src/models.dart)、[`user_profile.dart`](../../packages/forum_core/lib/src/user_profile.dart)、[`favorites.dart`](../../packages/forum_core/lib/src/favorites.dart)、[`forum_adapter.dart`](../../packages/forum_core/lib/src/forum_adapter.dart) | `packages/forum_core/test/forum_core_test.dart`、`packages/forum_core/test/favorites_test.dart` |
| 多色句级划线模型、W3C `TextQuoteSelector` 重锚与 M3-A 纯净 Markdown 导出器 | [`highlights.dart`](../../packages/forum_core/lib/src/highlights.dart)、[`notes_markdown_exporter.dart`](../../packages/forum_core/lib/src/notes_markdown_exporter.dart)、[`favorites.dart`](../../packages/forum_core/lib/src/favorites.dart) | `packages/forum_core/test/highlights_test.dart` |
| 类型化论坛异常 | [`exceptions.dart`](../../packages/forum_core/lib/src/exceptions.dart) | `packages/forum_core/test/forum_core_test.dart` |
| Canonical Content IR 与校验 | [`content.dart`](../../packages/forum_core/lib/src/content.dart)、[`content_validate.dart`](../../packages/forum_core/lib/src/content_validate.dart) | `packages/forum_core/test/forum_core_test.dart` |
| 紧凑 JSON Codec 与纯文本 | [`content_codec.dart`](../../packages/forum_core/lib/src/content_codec.dart)、[`content_plain_text.dart`](../../packages/forum_core/lib/src/content_plain_text.dart) | `packages/forum_core/test/forum_core_test.dart` |
| 买卖区轻量信号提取 | [`trade_signal.dart`](../../packages/forum_core/lib/src/trade_signal.dart) | `packages/forum_core/test/forum_core_test.dart` |
| Discuz7 适配器与传输层 | [`discuz7_adapter.dart`](../../packages/discuz7_adapter/lib/src/discuz7_adapter.dart)、[`http_client_factory.dart`](../../packages/discuz7_adapter/lib/src/http_client_factory.dart)、[`page_guard.dart`](../../packages/discuz7_adapter/lib/src/page_guard.dart) | `packages/discuz7_adapter/test/discuz7_adapter_test.dart` |
| GBK / 日期 / 内容哈希 | [`gbk.dart`](../../packages/discuz7_adapter/lib/src/gbk.dart)、[`dates.dart`](../../packages/discuz7_adapter/lib/src/dates.dart)、[`content_hash.dart`](../../packages/discuz7_adapter/lib/src/content_hash.dart) | `packages/discuz7_adapter/test/discuz7_adapter_test.dart` |
| 列表、正文、成员空间、远端关键词搜索、主题收藏与外链视频解析 | [`thread_list_parser.dart`](../../packages/discuz7_adapter/lib/src/thread_list_parser.dart)、[`thread_page_parser.dart`](../../packages/discuz7_adapter/lib/src/thread_page_parser.dart)、[`user_profile_parser.dart`](../../packages/discuz7_adapter/lib/src/user_profile_parser.dart)、[`user_threads_parser.dart`](../../packages/discuz7_adapter/lib/src/user_threads_parser.dart)、[`search_parser.dart`](../../packages/discuz7_adapter/lib/src/search_parser.dart)、[`favorites_parser.dart`](../../packages/discuz7_adapter/lib/src/favorites_parser.dart)、[`content_parser.dart`](../../packages/discuz7_adapter/lib/src/content_parser.dart)、[`video_link_recognizer.dart`](../../packages/discuz7_adapter/lib/src/video_link_recognizer.dart) | `discuz7_adapter_test.dart`、`favorites_test.dart` + 24 份真实 GBK Fixtures |
| Discuz 回复头、行内楼层链接与引用来源 | [`content_parser.dart`](../../packages/discuz7_adapter/lib/src/content_parser.dart)、[`content_codec.dart`](../../packages/forum_core/lib/src/content_codec.dart) | `discuz7_adapter_test.dart` 中 29 处真实回复头及其 `rawHtml` 重解析 |
| 站内链接解析与客户端小尾巴提取（Parser v4） | [`forum_link.dart`](../../packages/forum_core/lib/src/forum_link.dart)、[`forum_link_parser.dart`](../../packages/discuz7_adapter/lib/src/forum_link_parser.dart)、[`content_parser.dart`](../../packages/discuz7_adapter/lib/src/content_parser.dart) | `packages/discuz7_adapter/test/forum_link_parser_test.dart` |

## 会话与列表共用响应

可选的 [EntryForumAdapter](../../packages/forum_core/lib/src/forum_adapter.dart) 提供 `restoreSessionWithPage` 和 `loginWithPage`。[Discuz7Adapter](../../packages/discuz7_adapter/lib/src/discuz7_adapter.dart) 对请求版块的第一页做一次下载、解码和 DOM 构建，由 PageGuard 确认身份，在同一文档上解析主题。未确认身份、发生重定向、没有主题或页号不符时不交付该列表。仅查身份的 `restoreSession` 保留原有语义。[GBK 样本和请求计数](../../packages/discuz7_adapter/test/discuz7_adapter_test.dart)

## 关键契约与边界
- 全程使用统一桌面 UA（`kDiscuzDesktopUserAgent`），避免 WAP 版丢失未插入正文的附件图；关闭原生自动解压并在 Isolate 中执行单次 Gzip 解压 + GBK 解码 + DOM 解析。
- 登录支持可选 `questionid` / `answer`，明文密码仅在内存求 UTF-8 MD5 提交，绝不落盘；Linux cookie 目录收紧至 `0700`、文件 `0600`。
- [VideoShareRecognizer](../../packages/discuz7_adapter/lib/src/video_share_recognizer.dart) 提供独立的只读候选扫描与视觉去噪投影入口（`scan`、`projectTextBlock`、`projectEmbedBlock`、`isStandaloneXiaohongshuTailBlock`）。按顶层 IR 顺序解析 HTTPS 与升级后的历史 HTTP 链接、混排裸链、残缺 BBCode 锚点、直播间直链（`live.bilibili.com/{id}`、`live.douyin.com/{id}`、`webcast.amemv.com/.../reflow/{id}`、`xiaohongshu.com/livestream/{id}`）与既有 `EmbedBlock`（小红书短链同时覆盖 `xhslink.com` 与 `xhslink.cn`），跳过引用和代码，同段同址只返回一次；视觉去噪可剥离抖音标准/极速版/直播分享口令（含 `#在抖音，记录美好生活#【主播】正在直播...`）、新版「打开Dou音搜索」尾码、Cloudflare `__cf_email__`、B 站 `【标题-哔哩哔哩】` 与小红书多样化随机口令（含「拷走文字，去【小红书】探索这篇笔记~」），完整保留发帖人评语并将原始分享文本收纳供卡片内「口令」抽屉回看，绝不修改存储 IR、编辑哈希或缓存。[VideoMediaResolver](../../packages/discuz7_adapter/lib/src/video_media_resolver.dart) 提供纯客户端免登录按需轻拉元数据与点播/直播流解析（`DioVideoHttpTransport` 实现 `VideoHttpTransport` + `VideoHttpPostTransport`，手动跟随重定向并在同域会话间持久合并转发 `Set-Cookie`，按 `xiaohongshu.com`/`bilibili.com`/`douyin.com` 归桶；统一单飞访客会话缓存 `_ensureVisitorToken` + 通用 SSR 全局 JSON 提取器 `extractAssignedJsonObject`；B 站自动拉取 `buvid3/buvid4` 会话 Cookie 与每日 WBI `mixin_key`，优先走官方 WBI 签名 `/x/player/wbi/playurl` 并逐级回退旧版 `playurl` 与 `m.bilibili.com` 移动 SSR `__INITIAL_STATE__`，直播间走 `api.live.bilibili.com` `get_info` + `getRoomPlayInfo` 拉取 HLS/FLV 并区分直播中/未开播；抖音移动端 Feed 主备双节点未命中目标 `aweme_id` 时自动向 `ttwid.bytedance.com/ttwid/union/register/` 申请匿名 `ttwid` Cookie 并走 `iesdouyin.com` 分享页 SSR `window._ROUTER_DATA` 兜底，无水印清洗剥离 `logo_name` 并输出 `1080p`/`720p` 主备流，直播间按 `web_rid`（附 `ttwid`）或 `reflow/{roomId}` 提取开播状态、在线人数及 HLS/FLV 主备流；小红书按需多 UA 与短链重跳梯次绕过登录拦截页，移动端未取到正文时预热 `/explore` Cookie 桶并以桌面 UA 兜底，封面兼容 `url`/`urlDefault`/`urlPre`，提取主备全部 `h264`/`h265` 流与 `backupStreamUrls` 并附 `Referer: https://www.xiaohongshu.com/`，同时支持 `__INITIAL_STATE__` 宽松 JS 清洗、`originVideoKey` 与 `og:video`/`og:image` 元标签兜底，直播间严格校对 `roomId` 与 `monetizeType == 0` 杜绝 `nextRoomInfo` 推荐流污染），并支持 `VideoMetadataCachePersistence` 跨重启元数据持久化（仅落盘点播非临时字段，直播状态仅走 30 秒短内存 TTL、绝不持久化到磁盘）、并发去重、`addCacheListener` 通知与 `VideoCancellationToken` 取消。[20 楼 GBK 分享节选](../../packages/discuz7_adapter/test/fixtures/d-video-shares.html)、[离线识别与去噪测试](../../packages/discuz7_adapter/test/video_share_test.dart) 与 [解析器回归测试](../../packages/discuz7_adapter/test/video_media_resolver_test.dart) 覆盖全部真实点播/直播变体与非视频反例。
- [YouTube 分享投影](../../packages/discuz7_adapter/lib/src/video_share_recognizer.dart) 复用 [VideoLinkRecognizer.youtubeId](../../packages/discuz7_adapter/lib/src/video_link_recognizer.dart) 校验 11 位视频 ID。路径或参数解码失败时不进入站内播放器，额外路径段也不作为单视频投影。支持 watch、youtu.be、shorts、live、embed 和 youtube-nocookie.com/embed。仅保留视频 ID 和 `t` / `start` 起播秒数作为规范 watch 地址，原分享留在口令抽屉。既有 EmbedBlock 和混排链接均不改写 IR。[元数据解析](../../packages/discuz7_adapter/lib/src/video_media_resolver.dart) 只向固定 YouTube oEmbed 地址查询标题和作者，与播放请求共用单飞及点播缓存。封面由 ID 派生，忽略响应 HTML 与缩略图地址，不构造媒体直链，不根据 /live/ 推测开播状态。[识别](../../packages/discuz7_adapter/test/video_share_test.dart)和[请求次数](../../packages/discuz7_adapter/test/video_media_resolver_test.dart)均离线验证。

- `VideoLinkRecognizer` 在 Isolate 内执行零额外网络请求的确定性识别，覆盖 Bilibili（BV/b23.tv）、YouTube（watch/youtu.be/shorts，自动派生 `hqdefault.jpg`）、抖音与直链视频。
- Buy & Sell 版块（`fid=6` 及其子版块）在交易扩展开启时运行 `TradeSignalExtractor` 提取零 Token 价格/已出/包邮徽标。
- 23 份脱敏真实 GBK 样本（含 `d-space-self.html`、`d-space-141634.html`、`d-user-threads-141634.html`）的全部楼层与空间档案均通过 `Content.validate()`、`ContentCodec` 往返及解析回归验证。
- Discuz 回复头将 `<strong>` 内外的可选斜体作者和楼层链接解析为独立 `TextBlock`，并消费跟随的换行与空白。普通段落中的同站 `redirect.php?goto=findpost` 解析为行内 `PostRefInline`，引用正文内的链接也保留。`pid` 用于定位，链接存在 `ptid` 时保存可选主题 ID。`ContentCodec` 沿用 schema v1 并兼容旧记录，纯文本和 AI 压缩沿用已有引用表达。解析器版本为 `4`（同步增强末尾客户端小尾巴提取：`font[size="1"]`、`a > font[size="1"]`、`font[style*="font-size: 9..11px"]` 及已知客户端帖尾锚，并保存可选 `clientTagUrl`），缓存读取时以原始 HTML 更新。
- `DiscuzThreadPageParser` 在零额外网络请求下同步从 `td.postauthor` 提取 `AuthorPreview` 快照；`Discuz7Adapter` 实现 `UserProfileAdapter`，解析 `space.php?uid=...`（含在线总计/本月/升级剩余小时、威望/金钱、买/卖家信用评价）及 `search.php?srchuid=...`（含 `searchid` 分页）。

- [AuthorPreview](../../packages/forum_core/lib/src/user_profile.dart)的 JSON 往返保留楼层作者的可空字段、在线标记及 UTC 时间，供离线缓存重建成员预览。

- [UserThreadsPage](../../packages/forum_core/lib/src/user_profile.dart) 提供作者搜索页 JSON 往返，保留有序条目、日期、交易信号和服务端下一页路径，供离线读取及分页续查。

## 列表与日报共用的主题判定

[共享函数](../../packages/forum_core/lib/src/thread_activity.dart)只判定调用方已筛出的活跃主题。主楼的精确发布时间最优先，其次看主题是否早已存在。有效创建日早于起始日或超出指定的结束日时排除新发。创建日晚于起始日且在范围内时认作新发。同日或日期缺失时，只有可比较的正整数主题 ID 才用于估算。证据不足返回 `null`，由[列表快照](feed-reader.md)和[日报窗口](ai.md)分别处理。Discuz 创建日的 UTC 零点标记保留原日历日期，精确时间转本地日。核心层不访问存储、网络或系统时钟。

## 附件与编辑指纹

- Parser v3 保留行内 `[attach]` 的位置，消费紧邻的体积文本，从对应悬浮菜单读取次数、UTC 上传时间与说明。帖尾先解析稳定 ID，再按该 ID 关联同一附件区的独立弹层并读取元信息。按附件 ID 去重。Discuz 的附件装饰图标不进入正文或画廊。未提供预览的 WebP／AVIF 附件转为 `ImageBlock`。[解析器](../../packages/discuz7_adapter/lib/src/content_parser.dart) · [结构回归](../../packages/discuz7_adapter/test/attachments_test.dart)
- `FileBlock` 优先采用 DOM 数字 ID，其次解码签名中的数字 ID，兼容不透明的旧 aid。Content schema v1 保留三项／四项旧文件元组，并以可选第五位属性保存 URL、次数、UTC 时间和说明。编辑指纹剔除签名 URL 和次数，图片的附件 URL 用稳定 ID 替换 aid，引用内的附件沿用同一归一规则。[Codec](../../packages/forum_core/lib/src/content_codec.dart) · [哈希](../../packages/discuz7_adapter/lib/src/content_hash.dart)
- 版块和成员主题搜索分别读取附图与非图附件标记，两个标志可以同时成立。旧成员主题 JSON 中缺失的 `hasAttachment` 默认为 false。[版块解析](../../packages/discuz7_adapter/lib/src/thread_list_parser.dart) · [成员主题解析](../../packages/discuz7_adapter/lib/src/user_threads_parser.dart)

## 情报时间窗口

`ThreadListTimeQuery` 描述相对秒数、排序和页码。`ForumAdapter.fetchThreadList` 的普通调用沿用既有列表语义。时间查询复用桌面 UA、PageGuard 和 Isolate 列表解析器，请求 `forumdisplay.php` 的 `fid/filter/orderby/page`，保留分类与交易信号。列表及页号正文支持取消正在传输的请求。[领域契约](../../packages/forum_core/lib/src/forum_adapter.dart) · [Discuz7 实现](../../packages/discuz7_adapter/lib/src/discuz7_adapter.dart) · [GBK 请求与解析回归](../../packages/discuz7_adapter/test/discuz7_adapter_test.dart)

## 网络调试观测

[DiscuzNetworkObserver 与 Cookie 元数据](../../packages/discuz7_adapter/lib/src/network_observer.dart) 接收每次请求的独立计时、线长、解压后字节、DOM 登录判定与限长预览。登录报文正文完全屏蔽，Cookie 头仅保留名称。生产解析和调试探针共用 GBK/DOM Isolate。[debugProbe 与 inspectCookies](../../packages/discuz7_adapter/lib/src/discuz7_adapter.dart) 支持同源 GET、列表/楼层/成员解析和只读 Cookie 体检。探针禁止自动跟随重定向，忽略响应 Cookie，避免写入会话或业务库。[协议与脱敏测试](../../packages/discuz7_adapter/test/discuz7_adapter_test.dart)

[站点配置](../../packages/forum_core/lib/src/site_boards.dart)以 `defaultVisibleRootIds` 声明初始订阅，4D4Y 仅选 Discovery（2），其他未设默认值的站点显示全部根版。目录、交易扩展绑定与允许的 AI 取材 ID 保持独立。[目录回归](../../packages/forum_core/test/forum_core_test.dart) · [订阅与扩展回归](../../apps/dejavu/test/board_decoupling_test.dart)

[BoardCatalog](../../packages/forum_core/lib/src/board_catalog.dart)以站点内的版块 ID 和父 ID 表达归属。子版继承已绑定扩展与默认视角，未知版使用原 ID 作为标签。Discuz7 在列表响应中登记发现的子版，作者主题搜索使用同一目录。

[BoardScope](../../packages/forum_core/lib/src/board_scope.dart)表示本站全部版块或显式选择的 ID 集合，选择一个根版或子版时仅匹配其自身。目录层级负责导航和已声明的扩展配置继承。

## 远端关键词搜索（`SearchForumAdapter`）

- [forum_adapter.dart](../../packages/forum_core/lib/src/forum_adapter.dart) 定义 `ForumSearchType`（`title` / `fulltext`）、`ForumSearchFilter`（`all` / `digest` / `top`）、`ForumSearchQuery`、`ForumSearchPostHit`、`ForumSearchPage` 与可选契约 `SearchForumAdapter`（`searchThreads` 与 `resolvePostLocation`）。
- `ForumSearchQuery.days` 默认 0，标题和全文均不限制时间。`ForumSearchQuery.supportedDays` 与站方表单一致，供统一搜索筛选器与 Agent 工具校验共用。正数由适配器换算为 `srchfrom=days × 86400`，`before` 为空表示近 N 天。[表单回归](../../packages/discuz7_adapter/test/discuz7_adapter_test.dart) 核对默认标题、近月标题与近周全文的请求。
- [Discuz7Adapter.searchThreads](../../packages/discuz7_adapter/lib/src/discuz7_adapter.dart) 与 [DiscuzSearchParser](../../packages/discuz7_adapter/lib/src/search_parser.dart) 复用 `search.php`：首次检索拉取/复用会话 `formhash`，按 GBK 表单编码以 `followRedirects: false` POST 提交 `srchtxt` / `srchtype` / `srchuname` / `srchfilter` / `srchfid[]` / `srchfrom` / `orderby`，显式校验同源后以 GET 跟随 4D4Y 的 HTTP 302 `Location`（绕开 Dart `HttpClient` 不自动跟随 POST 302 导致空响应的问题），并兼容服务端 `meta[http-equiv="refresh"]` / `searchid` 跳转，后续分页直接沿用 `pagePath`；同时支持标题行（`table.datatable tbody tr`）与帖子全文卡片（`div.sp_list`，含正文摘要与 `gotopost.php?pid=...`），并由 `resolvePostLocation` 解析 `gotopost.php?pid=...` 重定向目标 `(threadId, page)`。
- 遇到 Discuz! 7.2 典型冷却提示（如“您在 X 秒内只能进行一次搜索”）时解析冷却秒数并抛出类型化 `RateLimitedException(retryAfter)`，遇到无匹配结果返回空 `ForumSearchPage`；绝不绕过反爬/CAPTCHA，全链路支持 `ForumCancellation` 取消。新增 5 套真实脱敏 GBK 样本（`d-search-form.html`、`d-search-title-results.html`、`d-search-fid6-cn.html`、`d-search-fulltext-cn.html`、`d-search-empty.html`）连同既有分页样本经 [适配器测试](../../packages/discuz7_adapter/test/discuz7_adapter_test.dart) 与 `scrub_fixture.dart --verify` 验证。
## 远端主题收藏（`FavoriteForumAdapter`）

- [favorites.dart](../../packages/forum_core/lib/src/favorites.dart) 与 [forum_adapter.dart](../../packages/forum_core/lib/src/forum_adapter.dart) 定义 `ForumCapability.favorites`、`FavoriteForumAdapter`、`FavoriteThreadEntry`、`FavoriteThreadsPage`、`LocalPostNote` 及 `LocalPostNoteLiveStatus`。
- [Discuz7Adapter](../../packages/discuz7_adapter/lib/src/discuz7_adapter.dart) 与 [DiscuzFavoritesParser](../../packages/discuz7_adapter/lib/src/favorites_parser.dart) 仅对接 4D4Y 主题收藏 `my.php?item=favorites&type=thread`（不接入 `attention`）：在 Isolate 中完成 Gzip + GBK + DOM 解析并通过 `PageGuard` 校验登录态；缺失的发帖日/末回时间保持可空绝不伪造 `00:00`；添加走 `my.php?item=favorites&tid=<tid>&inajax=1`，取消优先走 `action=remove` AJAX 并支持 `formhash` + `delete[]` + `favsubmit=true` 表单 POST 降级与失效重试；基于脱敏 GBK 真实样本 `d-favorites-thread.html` 回归验证。[回归测试](../../packages/discuz7_adapter/test/favorites_test.dart)


## 多色朱批划线、防腐重锚与纯净 Markdown 导出（M3-A）

- [highlights.dart](../../packages/forum_core/lib/src/highlights.dart) 定义纯 Dart `HighlightColor`（`c1`..`c4`，零预设语义词，固定映射 `🟡`/`🔴`/`🟢`/`🔵`）、`LocalPostHighlight` 与 `AnchoredHighlight`；[favorites.dart](../../packages/forum_core/lib/src/favorites.dart) 为 `LocalPostNote` 新增 `explicitBookmark`（默认 `true`），区分显式整楼收藏与因划线自动创建的隐式防删改底托快照。
- `reanchorHighlight` / `anchorPostHighlights` 实现 W3C `TextQuoteSelector` 三级纯函数定位：① 优先精确核对 `(blockIndex, startOffset, endOffset)`；② 偏移或编辑后结合 32 字符 `prefix`/`suffix` 在同块及相邻块打分重锚；③ 兜底全文唯一精确匹配，无法定位时返回 `HighlightAnchorStatus.unanchored` 绝不静默丢弃用户数据。
- [notes_markdown_exporter.dart](../../packages/forum_core/lib/src/notes_markdown_exporter.dart) 提供全站唯一的 M3-A（去 `==`、普通缩进子项 `  - `）纯净 Markdown 导出器与文件名净化规则（`YYYY-MM-DD-<净化标题>.md`），完整覆盖 4 种楼层状态、YAML 特殊字符安全转义与已删原楼本机快照轻注。[回归测试](../../packages/forum_core/test/highlights_test.dart)
## 发帖、回帖与 E1+ Markdown 一源双出编译器（`WritableForumAdapter`）

- [compose.dart](../../packages/forum_core/lib/src/compose.dart) 与 [forum_adapter.dart](../../packages/forum_core/lib/src/forum_adapter.dart) 定义 `ForumCapability.posting`、`WritableForumAdapter`（`prepareNewThread` / `prepareReply` / `uploadImage` / `createReply` / `createThread`）、`ComposeTarget`、`ReplyTargetMode`、`BoardThreadType`、`ComposeFormSpec`、`ComposeAttachment`、`UploadedAttachment`、`PostSubmitResult` 与 `ComposeOptions`；[content_validate.dart](../../packages/forum_core/lib/src/content_validate.dart) 允许本地预览 `ImageBlock` 使用 `file://` 协议。
- [MarkdownComposeCompiler](../../packages/discuz7_adapter/lib/src/markdown_compose_compiler.dart) 基于 `package:markdown`（CommonMark + GFM）解析单份 AST，一源双出：① Canonical `Content` IR（结构化注入回复头报刊引线或引用块、`attach:<localId>` 映射本地预览图、未插入正文的附件自动追附帖尾、裸链接走 `VideoLinkRecognizer` 生成智能视频卡，且 100% 通过 `Content.validate()`）；② Discuz! 7.2 BBCode（`wysiwyg=0`，行内代码 `` `code` `` 原样保留不加粗糙标签），并提供 `replaceQuoteExcerpt` 在裁剪引用摘录时完整保留 Discuz 作者/时间与 `redirect.php` + `back.gif` 尾部元信息。
- [gbk.dart](../../packages/discuz7_adapter/lib/src/gbk.dart) 新增 `inspectGbkCompatibility`、`stripAstralEmoji` 与 `encodeGbkFormComponentPreservingBmpEntities`：通过无损往返判定真·GBK 可编码性，将非 GBK BMP 符号（如 `⬆️`）转十进制数字实体 `&#11014;` 避免退化为 `?`，并对 Discuz! 7.2 会双重转义的 4 字节 Astral Emoji 提供识别与一键清理。
- [DiscuzPostFormParser](../../packages/discuz7_adapter/lib/src/post_form_parser.dart) 覆盖 6 份发帖表单脱敏 GBK 样本（`d-post-newthread-fid2.html`、`d-post-newthread-fid6.html`、`d-post-reply-3479930.html`、`d-post-reppost-3479930.html`、`d-post-repquote-3479930.html`、`d-thread-3479930.html`）及 2 份真网验证采集样本（`d-swfupload-image-ok.txt` 实证 4D4Y 返回 4 段 `DISCUZUPLOAD|0|<aid>|1`、`d-thread-3479930-after-reply.html` 实证 `post.php` 302 跳转至 `viewthread.php?tid=...&pid=...&page=1#pid...` 与回读 `#23` 带图楼层），解析 `formhash`/`posttime`/`typerequired`/`select#typeid`/`postminchars`/`postmaxchars`/`seccodecheck`/`secqaacheck`/`imgattachform`（`uid`/`hash`/`maxAttachBytes`/`imgexts`）及冷却/审核/跳转结果；遇到验证码校验时明确抛出 `ChallengeRequiredException` 绝不绕过。[回归测试](../../packages/discuz7_adapter/test/compose_posting_test.dart)

## 站内链接解析（`ForumLinkResolver`）

- [forum_link.dart](../../packages/forum_core/lib/src/forum_link.dart) 定义纯 Dart `ForumLinkTarget` 密封值族（`ThreadLinkTarget` / `PostOnlyLinkTarget` / `BoardLinkTarget` / `MemberLinkTarget`）与可选契约 `ForumLinkResolver`。
- [DiscuzForumLinkParser](../../packages/discuz7_adapter/lib/src/forum_link_parser.dart)（由 `Discuz7Adapter.resolveForumLink` 暴露）统一解析 `viewthread.php`（`tid`/`page`/`pid`/`#pid`/`#post_`/`#postmessage_`/`authorid`）、`redirect.php`（`findpost`/`lastpost`/`newpost`）、`gotopost.php`、伪静态 `thread-*.html`/`forum-*.html`、`forumdisplay.php`（含 `digest`/`hot`）与 `space.php`（`uid`/`username`），容错 GBK 百分号查询参数、单字符引号/尖括号文本、尾部标点及 `./` 相对路径，并提供 `parseLoose` 从粘贴分享文本中提取首个站内 URL；将 `4d4y.com` 与历史旧域名 `hi-pda.com`/`hipda.com` 归一至当前站点 `baseUri`，拒绝外站链接与不支持端点（如 `pm.php`/`attachment.php`）。[回归测试](../../packages/discuz7_adapter/test/forum_link_parser_test.dart)

## 我的发言与帖子编辑（`MyActivityForumAdapter` & `EditableForumAdapter`）

- [my_activity.dart](../../packages/forum_core/lib/src/my_activity.dart)、[compose.dart](../../packages/forum_core/lib/src/compose.dart)、[models.dart](../../packages/forum_core/lib/src/models.dart) 与 [forum_adapter.dart](../../packages/forum_core/lib/src/forum_adapter.dart) 定义 `ForumCapability.myActivity` / `ForumCapability.editing`、`MyActivityStatus`、`MyThreadEntry` / `MyThreadsPage`、`MyPostEntry` / `MyPostsPage`、`Post.canEdit`、`ExistingPostAttachment`、`EditPostRequest`、`MyActivityForumAdapter` 与 `EditableForumAdapter`。
- [DiscuzMyActivityParser](../../packages/discuz7_adapter/lib/src/my_activity_parser.dart) 解析 `my.php?item=threads`（主题/版块/状态/末回/分页）与 `my.php?item=posts`（双行 `<tr>`：`redirect.php?goto=findpost&pid=...&ptid=...` 与 `th.lighttxt` 正文摘录），并收录脱敏真实 GBK 样本 `d-my-threads.html` 与 `d-my-posts.html`；由于 4D4Y 服务端对 `my.php?item=posts&filter=...` 与 `srchfid=...` 存在原生 SQL 拼接缺陷，客户端统一拉取列表后在本地 SQLite 镜像上执行 0ms 状态/版块/关键词过滤。
- [DiscuzThreadPageParser](../../packages/discuz7_adapter/lib/src/thread_page_parser.dart) 依据楼层 DOM `a.editpost[href*="action=edit"]` 精确提取 `Post.canEdit`；[DiscuzPostFormParser](../../packages/discuz7_adapter/lib/src/post_form_parser.dart) 扩展解析 `post.php?action=edit` 隐藏字段（`fid`/`tid`/`pid`/`page`）、优先读取权威 JS `var isfirstpost` 判定首楼（`isFirstPost`）、`delete=1` 删楼权限、预填正文/标题/分类及既有附件列表（`td[id^="image_td_"]` 图片与 `#attachlist` 非图附件），收录脱敏样本 `d-post-edit-reply-3479930.html`；[Discuz7Adapter.editPost](../../packages/discuz7_adapter/lib/src/discuz7_adapter.dart) 使用 `encodeGbkFormEntries` 保留多值 `attachdel[]` 删减既有附件、`attachnew[aid][description]` 新增附图与可选 `delete=1` 删帖/删楼提交。[回归测试](../../packages/discuz7_adapter/test/compose_posting_test.dart)

## 配图身份

[forumImageKey](../../packages/forum_core/lib/src/image_key.dart) 在 URL 去片段后保留查询参数顺序与签名，按 UTF-8 字节执行 64 位 FNV-1a。磁盘缓存、VFS 和读图表共享 16 位十六进制键。见 [跨帖复用测试](../../packages/forum_store/test/image_reading_test.dart)。

## 划线来源

[LocalPostHighlight](../../packages/forum_core/lib/src/highlights.dart) 增加 `HighlightOrigin`（user / ai）和 `aiMode`，旧值与未知来源回退为手写。复制、相等性和散列包含两字段。[Markdown 导出](../../packages/forum_core/lib/src/notes_markdown_exporter.dart) 对 AI 原句使用 ✦，缩进项以 [AI 解读] 开头，手写保留原色点。[测试](../../packages/forum_core/test/highlights_test.dart)

[UserProfileAdapter.fetchUserThreads](../../packages/forum_core/lib/src/forum_adapter.dart) 接受可选的 ForumCancellation。[Discuz7Adapter](../../packages/discuz7_adapter/lib/src/discuz7_adapter.dart) 将它传入按作者查询的 search.php 请求，支持取消判重过程中的作者主题查询。[传输层回归](../../packages/discuz7_adapter/test/discuz7_adapter_test.dart)

## 阅读来源与独立证据

[ReadOrigin、fullReadSeconds 与 classifyRead](../../packages/forum_core/lib/src/read_origin.dart) 由 [forum_core](../../packages/forum_core/lib/forum_core.dart) 导出。持久值按同日优先级从高至低为 `feed`、`daily_catalog`、`daily_serendipity`、`daily_brief`、`peek`。旧值、空值和未知值回退 feed。只用优先级合并来源标签，[资格](ai.md#日报选稿与阅读记忆)逐项看有效证据，不用最大来源乘累计时长。[编解码、混合来源和阈值](../../packages/forum_core/test/read_origin_test.dart)

## 提醒与私人消息的协议样本（2026-12-16）

[取样顺序与请求](../../packages/discuz7_adapter/test/fixtures/README.md) · [离线契约测试](../../packages/discuz7_adapter/test/message_fixtures_test.dart)。生产实现见 [InboxForumAdapter](../../packages/forum_core/lib/src/inbox.dart)、[Discuz7Adapter](../../packages/discuz7_adapter/lib/src/discuz7_adapter.dart) 和 [InboxParser](../../packages/discuz7_adapter/lib/src/inbox_parser.dart)。

- 已登录首页和版块页的 `#myprompt.new` 是综合信号。分类读取 `#myprompt_menu #prompt_pm` 与 `#prompt_threads`，其余为公共、系统、好友消息。已观测到关注主题的回帖提醒，不能据此推断所有提醒类型都含楼层链接。
- 打开 `filter=newpm` 后下一次首页的私人消息数已归零，`filter=privatepm` 的两行 `.cite img[alt=NEW]` 均保留。查看一人后另一行仍未读。菜单数、未读会话、消息条数须分开。禁止用有已读副作用的页面做预取。
- 列表按 `.to` 链接的 uid 关联联系人，列表行 ID 与会话消息 ID 实测不同。会话以 `#pmlist li.self` 辨认发件方向，自己的回执也可能含 NEW。快速回复与新建表单字段不同。发送回执中的消息 ID 与历史行对应，首次立即回读最近三天暂缺该消息，随后全部记录和再次回读都可见。缺行不能作为重发依据。没有验证新建 POST、失败回执和多页分页。

[排版样本](../../packages/discuz7_adapter/test/fixtures/d-pm-rich.html)与[离线测试](../../packages/discuz7_adapter/test/message_fixtures_test.dart)验证私信新建和快速回复的 `.editor_tb .tb_img` 均只插入 `[img]网址[/img]`。一次真实回执与历史正文均将粗体、斜体、URL、引用、代码、图片转为 DOM，`[s]划线[/s]` 保持原文。两种表单未观察到文件上传入口。公开回帖的图片上传凭据、附件 ID 和权限不适用于这份证据。

### 收件箱实现与回执边界

[适配器回放](../../packages/discuz7_adapter/test/inbox_test.dart) 通过真实的 GBK、Isolate 和 DOM 链路读取样本。常规 HTML 在 PageGuard 确认身份后复用当前 DOM 提取两类计数，旧请求迟到、缺菜单和调试探针不覆盖新提示。注销重置最后快照。读取时核对页头账号和回复表单的收件 UID，按消息 ID 合并历史，方向只认 `li.self`。仅在有可验证的会话回复表单时允许发送。Markdown 编译为 BBCode，GBK 表单提交后只接受带本人消息节点和 appendpmnode 脚本标志的 AJAX 回执，不执行脚本。生产代码已在已有会话中对照一次真实发送回执与后续历史，消息 ID、方向、正文一致。新建表单的独立 POST 路径未启用。

帖子提醒只根据 `notice.php?filter=threads` 中有明确数字 tid 或 ptid 的主题链接提供跳转，有 pid 才定位楼层。[首次响应](../../packages/discuz7_adapter/test/fixtures/d-notice-threads-new.html) 的 `.feed .f_thread` 含作者名、主题标题、`em` 时间、NEW 和指向同一 pid 的标题与“查看”链接。只保留一条，排除“查看”和“取消提醒”。没有回复正文、数字作者 UID 或楼层号。按站点时区解析时间，保留原时间标签。缺 pid 时按主题打开。无法识别的非空页抛出解析异常，保留计数并显示重试。

首次 GET 仍显示旧计数，未跟随回帖链接时下一次首页即归零，[再次打开](../../packages/discuz7_adapter/test/fixtures/d-notice-threads-read.html) 仍返回同一条，NEW 已消失。[适配器](../../packages/discuz7_adapter/lib/src/discuz7_adapter.dart) 只在成功校验身份和解析后将该页的回复提示归零，避免异步旧提示重新点亮入口。保留时长、多页及其他通知类型尚无实测结论。[离线顺序回放](../../packages/discuz7_adapter/test/inbox_test.dart) · [历史保存](storage.md#schema-v28--回复提醒历史)

## HTTP 连接计时

[TimedHttpAdapter](../../packages/discuz7_adapter/lib/src/timed_http_adapter.dart) 沿用 Dio 的 IO 适配器与 SDK 连接池。按请求隔离计时，论坛与图片各自创建客户端，保持原 Cookie、压缩、超时、重试与私信排除规则。[论坛适配器](../../packages/discuz7_adapter/lib/src/discuz7_adapter.dart) 仅在允许录制时为可跟踪的请求采集 [HttpTiming](../../packages/discuz7_adapter/lib/src/http_timing.dart)。`DiscuzHttpTrace.toJson` 的 `transport` 不包含地址、端口、证书、异常原文或报文。HTTP 业务状态、PageGuard 和解析耗时仍看顶层字段。传输完成并不保证业务成功。

[TimedConnection](../../packages/discuz7_adapter/lib/src/timed_connection.dart) 仅对录制中的新直连分段，使用实际连接的解析结果。按当前 SDK 的节奏错开发起 IPv4 和 IPv6 查询（10 ms），按到达顺序尝试地址，遇失败、查找结束或等待 250 ms（回环 25 ms）推进后续地址，首个连接成功后取消其他尝试。HTTPS 以原始主机名完成 TLS 握手和系统证书验证。代理由 SDK 处理隧道，不向本机 DNS 另查目标。

- `dnsMs` 计至首个可用地址，`tcpMs` 从首次拨号计至胜出，可能与后续解析重叠，`tlsMs` 为直连 TLS 到请求可用的时间。失败中止时保留已耗时间和 `connectionPhase`。`tcpAttempts` 分地址族计数，`ipFamily` 仅报告已选连接的 IPv4 或 IPv6。
- 从连接池取得连接时 `connectionReused` 为 true，不生成 DNS、TCP、TLS 耗时。数字地址跳过 DNS，代理、自定义传输层按可观测范围提供字段。显式多跳开连接的明细按顺序保存在 `connections`，SDK 内部自动跟随的跳转计入等待响应。
- [连接失败、双栈回退、取消和复用回归](../../packages/discuz7_adapter/test/http_timing_test.dart) · [论坛抓包与探针](../../packages/discuz7_adapter/test/discuz7_adapter_test.dart) · [私信排除](../../packages/discuz7_adapter/test/inbox_test.dart)

### HTTP 抓包的重试与停顿证据

- [HttpTiming](../../packages/discuz7_adapter/lib/src/http_timing.dart) 给论坛与配图记录相同的连接字段。`peerId` 是本次运行中用随机密钥对对端地址生成的短代号，明文地址、端口、密钥不写入记录。相同代号仅说明地址匹配，不能据此认定是同一物理服务器。`poolIdleTimeoutMs` 是连接池配置，不代表已经空闲的时长。
- `tcpDials` 按尝试发起时间至多保留前 8 项，记录地址族、对端代号、相对本次开连接的起点、耗时与结果。区分选中、失败、被其他候选抢先和中断，未结束时标为 pending。各项可能并行，不相加。全部尝试次数仍见 `tcpAttempts`，超出部分计入 `omittedDials`。
- [响应特征与停顿](../../packages/discuz7_adapter/lib/src/http_evidence.dart) 的 `response` 记录白名单协议版本、是否发出 Range、服务端分段声明、ETag 强弱、是否有 Last-Modified 以及可识别的 CDN 特征。没有额外探测。Accept-Ranges 仅为声明，不能保证请求一定返回 206。
- `stalls` 聚合等待首块、相邻数据块之间及最终接收超时前达到 1 秒的停顿，总次数和合计时长覆盖全部长停顿。仅保存最长 4 段，含相对本次请求起点、当时累计字节、时长及收到数据或超时的结局。计时可能含本地调度与写入等待，不直接等于网络丢包。收尾校验及缓存入库不计入停顿。[离线回放与隐私回归](../../packages/discuz7_adapter/test/http_timing_test.dart)

### Cloudflare 响应头

[CloudflareEvidence](../../packages/discuz7_adapter/lib/src/http_evidence.dart) 从论坛和配图的已有响应中提取 `response.cdn`。2026-12-21 实测 `img02.4d4y.com` 的两张缩略图在 200 和 206 响应中均携带 `Server: cloudflare`、`CF-Ray`、`CF-Cache-Status` 与 `Age`。帖子页还返回了带 `cfEdge` 和 `cfOrigin` 的 `Server-Timing`。记录按实际字段生成，不预设机房或命中状态。

- 仅识别 Cloudflare 的 Server 值或格式有效的 CF-Ray。仅保留 [CF-Ray 的三字母数据中心代码](https://developers.cloudflare.com/fundamentals/reference/http-headers/#cf-ray) 为 `pop`，同一代码不能证明相同物理服务器。缺失、重复或格式异常时不推断。完整 Ray ID、任意描述及未知响应头值都不进入 CDN 诊断。
- `cacheStatus` 只接受白名单状态，`ageSeconds` 取非负整数秒。[缓存状态与 Age](https://developers.cloudflare.com/cache/concepts/cache-responses/) 描述响应缓存，不能据此确定具体机器。服务端计时 `cfEdgeMs` 和 `cfOriginMs` 只采集数值，不累加到客户端总耗时。
- [混合大小写、两种计时头格式、冲突字段与脱敏回归](../../packages/discuz7_adapter/test/http_timing_test.dart)
