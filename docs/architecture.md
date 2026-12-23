# Dejavu — 4D4Y 跨平台 AI Native 客户端架构设计文档

> 版本：1.0  
> 日期：2026-11-26  
> 目标平台：一期优先 Android + Linux 桌面（Flutter 单代码库）；二期可扩展 macOS / Windows / iOS  
> 产品定位：纯客户端、离线优先、出版级阅读质感、AI Native 的现代社区客户端（首发适配 4D4Y Discuz! 7.2：Discovery 与 Buy & Sell）

---

## 1. 目标、决策结论与硬约束

### 1.1 一期核心范围（已对齐决策）

| 维度 | 一期范围（MVP） | 二期演进预留 |
|---|---|---|
| **目标平台** | Android + Linux 桌面（单套 Flutter 代码） | macOS / Windows / iOS |
| **目标版块** | Discovery（`fid=2`）与 Buy & Sell（`fid=6`），含动态解析的真实子版块（如 `fid=63/64/70`） | 全版块扩展；其他论坛适配器（V2EX / NGA / Discourse） |
| **论坛操作** | **极致只读浏览**（登录、会话保持、列表、置顶、排序、未读筛选、连续分页正文、引用跳楼、图片画廊） | 发帖 / 回帖 / 引用回复 / 收藏（预留 `WritableForumAdapter` 接口） |
| **外链视频** | **智能视频链接识别**（B站、YouTube、抖音、直链 `.mp4/.m3u8`），渲染高质感视频卡片并外部打开 | 接入 `media_kit`（libmpv）实现直链视频应用内播放 |
| **AI Native** | **AI 三件套**：① 单帖总结（流式/增量/跳楼/取消/买卖区视角）、② 当前热帖推荐（Hot Radar）、③ 每日总结（Daily Digest） | 多轮帖子追问（Thread Q&A）、Anthropic/Gemini 原生协议、定时后台通知 |
| **视觉与交互** | Awwwards / Webby / FWA 品质标杆：Editorial Paper & Obsidian Ink 双主题；桌面三栏工作台 + 全键盘快捷键；移动端拇指单手流体交互 | 自定义插件主题、更多手势自定义 |
| **后端依赖** | **零独立后端服务器**（直连论坛 + 直连用户自带 LLM Endpoint） | 可选轻量 Cloudflare Worker 元数据加速（保留 `RemoteCache` 扩展点） |

### 1.2 硬性工程约束

1. **4D4Y 协议事实**：论坛基于 Discuz! 7.2，采用 **GBK** 编码，无现代 REST API，全站需登录访问。未登录状态可能返回 HTTP 500 或 HTTP 200 空壳页，**登录态必须依赖 HTML DOM 特征判定，不能依赖 HTTP 状态码**。
2. **复用成熟开源生态**：不重复造网络、SQLite、长列表、手势画廊、OpenAI 协议、桌面窗口控制、通用表单弹窗等轮子；将工程精力集中于 **Canonical Content IR、精准删改校正、丝滑连续滚动、纯客户端 AI 编排、以及出版级 `dejavu_ui` 阅读体验**。
3. **PoC 资产策略**：复用 `~/workspace/4d4y/` 中经过实测验证的 **20 份脱敏真实 GBK HTML fixtures**，并在当前仓库 `/home/xiong/workspace/dejavu` 中按洁净新架构重构所有纯 Dart 核心包，彻底补齐响应式数据流、生命周期持久化、预取与缓存淘汰闭环、以及 AI 三件套引擎。
4. **隐私与安全底线**：论坛明文密码与 `md5(password)` 绝不落盘；帖子内容与 API Key 仅发往用户配置的 Endpoint；开源仓库严禁提交未脱敏页面或 Discuz 非开源脚本。

---

## 2. 总体架构与 Monorepo 分层

采用 **Dart Pub Workspace Monorepo** 结构，严格执行单向依赖与“纯 Dart 核心与 Flutter UI 解耦”原则：

```text
┌─────────────────────────────────────────────────────────────────────────────┐
│  apps/dejavu  (Flutter App · Android & Linux)                               │
│  ├── Adaptive Shell: Desktop 3-Pane Workspace / Mobile Edge-to-Edge Shell   │
│  ├── Features: auth · feed · reader · ai_studio (summary/radar/digest)      │
│  │             gallery · command_palette · settings · usage_ledger          │
│  └── DI & Lifecycle: Riverpod 3.x + go_router + AppLifecycleListener        │
└──────────────────┬─────────────────────────────┬────────────────────────────┘
                   │                             │
     ┌─────────────▼─────────────┐               │
     │ packages/dejavu_ui        │               │
     │ (Flutter Design System)   │               │
     │ · Paper & Obsidian Tokens │               │
     │ · Typography & Motion     │               │
     │ · Editorial Primitives    │               │
     │ · Forui Theme Bridge      │               │
     └───────────────────────────┘               │
                                                 │
┌───────────────────────────▼──────────────┐  ┌──▼────────────────────────────┐
│ packages/forum_store  (纯 Dart · Drift)  │  │ packages/ai_core  (纯 Dart)   │
│ · SQLite Schema (9 tables)               │  │ · LlmProvider (支持 Cancel)   │
│ · Reactive Queries + SWR Repository      │  │ · OpenAiCompatibleProvider    │
│ · PageReconciler (编辑/删除/重叠校正)     │◄─┤ · PostCompressor & Chunker    │
│ · RequestScheduler + Prefetcher (闭环)   │  │ · TokenEstimator (历史校准)   │
│ · CacheEvictor + HistoryPruner (自动调度) │  │ · ThreadSummaryService        │
│ · ReadProgress + StatSnapshotCollector   │  │ · HotRadarService             │
│ · Summary / Digest / Radar / Usage Store │  │ · DailyDigestService          │
└───────────────────────────┬──────────────┘  └───────────────────────────────┘
                            │
┌───────────────────────────▼─────────────────────────────────────────────────┐
│ packages/forum_core  (纯 Dart · 零第三方依赖)                                │
│ · 通用领域模型 (Board / ThreadSummary / Post / ThreadPage / Session)        │
│ · Canonical Content IR (8 Block + 5 Inline + VideoEmbed + Codec + Validate) │
│ · ForumAdapter / WritableForumAdapter (预留) / Typed ForumException         │
└───────────────────────────▲─────────────────────────────────────────────────┘
                            │ 实现（未来可平行接入 v2ex_adapter / discourse_adapter）
┌───────────────────────────┴─────────────────────────────────────────────────┐
│ packages/discuz7_adapter  (纯 Dart)                                         │
│ · Dio Factory (可替换传输层) + PersistCookieJar + 固定桌面 UA                │
│ · Isolate.run: 手动单次 Gzip 解压 + GBK 编解码 + package:html 解析           │
│ · PageGuard (登录态/Cloudflare检测) + PageLocator                           │
│ · VideoLinkRecognizer (B站/YouTube/抖音/直链视频智能识别)                    │
│ · 20 份脱敏真实 GBK Fixtures 回归套件                                        │
└─────────────────────────────────────────────────────────────────────────────┘
```

### 2.1 依赖方向规则

- `forum_core`：零外部依赖，任何业务包皆可依赖它。
- `discuz7_adapter` → `forum_core`。
- `ai_core` → `forum_core`（不依赖 Drift、不依赖 Discuz、不依赖 Flutter）。
- `forum_store` → `forum_core` + `ai_core`（仅为实现 `ai_core` 声明的存储与账本接口）。
- `dejavu_ui` → `flutter` + `forui` + `flutter_animate`（不依赖任何业务逻辑或网络层）。
- `apps/dejavu` → 装配全部包，作为唯一的组合根（Composition Root）。

> **工程收益**：`forum_core`、`discuz7_adapter`、`forum_store`、`ai_core` 四个核心包完全脱离 Flutter 引擎，可直接用 `dart test` 在毫秒/秒级完成高覆盖率回归测试。

---

## 3. 技术选型与开源复用清单

| 领域 | 选型 | 理由与边界 |
|---|---|---|
| **框架与语言** | Flutter + Dart 3.10+ (Pub Workspace) | 单套代码原生编译 Android (Impeller) 与 Linux Desktop (ELF)，60/120fps 渲染可控 |
| **状态管理与 DI** | `flutter_riverpod` (`^3.5.0`) + `riverpod_generator` | 类型安全依赖注入、细粒度局部重建、天然适配流式异步状态与多栏联动 |
| **路由与导航** | `go_router` (`^18.x`) | `StatefulShellRoute` 保留 Tab 状态，与桌面 Master-Detail 路由状态同步 |
| **UI 混合基础与图标** | 自建 `dejavu_ui` + `forui` (`^0.27.x`，内置 Lucide `FIcons`) | 核心列表/阅读流/导航/动效完全自控（冲刺奖项质感）；表单、弹窗、选择器、右键菜单、`FResizable` 与统一 `1.5px` 线性 Lucide 图标复用 `forui` 并桥接双主题 Token |
| **动效与物理** | `flutter_animate` (`^4.5.x`) + Flutter 原生 `SpringSimulation` | 声明式入场/交错微动效 + 物理弹簧反馈，区分桌面端与移动端节奏 |
| **桌面窗口管理** | `window_manager` (`^0.5.1`) | Linux 自定义无边框标题栏、窗口最小尺寸（`800×540`）、退出前记忆窗口几何尺寸（采用稳定 CMake 插件版，避免 `flutter test` 强依赖 native-assets clang 构建钩子） |
| **HTTP 与会话** | `dio` + `cookie_jar` + `dio_cookie_manager` | 持久化 Cookie、拦截器链、可替换底层 Adapter（为二期 Cronet / WebView 质询留口） |
| **GBK 与 HTML** | `enough_convert` + `package:html` + `crypto` | 完整 GBK 编解码；Dart 官方 HTML5 容错解析器；MD5 登录哈希与 SHA-256 内容指纹 |
| **本地数据库** | `drift` (`^2.35.x`) + `drift_flutter` + `sqlite3_flutter_libs` | 强类型 SQLite、原生 Reactive Stream、跨端内置 SQLite 二进制、平滑支持后续 FTS5 |
| **连续长列表** | `super_sliver_list` (`^0.4.1`) | 解决可变高度深楼跳转与高帧率滚动的核心组件 |
| **图片与画廊** | `extended_image` (`^10.x`) + 独立 `AvatarCache` | 缩略图→原图、按显示宽度×DPR 解码、全屏手势缩放与滑动关闭、磁盘容量上限控制 |
| **外链打开** | `url_launcher` | 一期处理普通外链与视频卡片外部跳转 |
| **密钥安全存储** | `flutter_secure_storage` (`^11.x`) | Android 走 Keystore；Linux 走 `libsecret`，并在不可用时提供显式降级（仅内存或 `0600` 明文文件） |
| **LLM 客户端** | `openai_dart` (`^13.x` / 兼容最新稳定版) | 纯 Dart、SSE 流式、兼容 DeepSeek / 通义千问 / OpenAI / OpenRouter / Ollama |

---

## 4. 核心领域模型与 Canonical Content IR

### 4.1 为什么采用独立 Content IR 而非 `flutter_widget_from_html`

1. **性能与确定性**：4D4Y 原始 HTML 含有 ~40% 与正文无关的悬浮附件菜单与残缺标签；将 HTML 解析前置到 Isolate 中生成紧凑 IR，UI 层直接线性构建轻量原生 Widget，零运行时 HTML 解析开销。
2. **一源三用**：同一份 Canonical IR 同时驱动 **① 出版级 UI 渲染**、**② 免疫易变 Token 的 `contentHash`（编辑检测）**、**③ 面向 LLM 的无损 `PostCompressor`**。
3. **跨论坛演进**：未来接入 V2EX（HTML/Markdown）或 Discourse（Markdown/HTML），只需产出同一套 IR，UI 与 AI 引擎零改动。

### 4.2 Content IR 定义（Schema v1）

```dart
final class Content {
  static const int schemaVersion = 1;
  final List<Block> blocks;
}

sealed class Block { const Block(); }

final class TextBlock extends Block {
  final List<Inline> inlines;
  final int heading;             // 0 = 正文, 1..3 = 标题
  final ListMark? list;          // 扁平列表标记 (ordered, level 0..5)
  final BlockAlign align;        // start | center | end
}

final class ImageBlock extends Block {
  final String url;
  final String? thumbUrl;
  final String? attachmentId;
  final int? width;
  final int? height;
}

final class QuoteBlock extends Block {
  final String? authorName;
  final String? postId;
  final DateTime? postedAt;
  final List<Block> blocks;      // 嵌套上限 2 层，超出展平
}

final class CodeBlock extends Block {
  final String code;
  final String? language;
}

final class FileBlock extends Block {
  final String attachmentId;
  final String filename;
  final int? sizeBytes;
}

/// 一期重点增强：智能外链视频与富媒体卡片
final class EmbedBlock extends Block {
  final EmbedKind kind;          // video | audio | link
  final VideoPlatform? platform; // bilibili | youtube | douyin | directVideo | null
  final String url;
  final String? title;
  final String? mediaId;         // 如 BV号 / YouTube videoId
  final String? thumbnailUrl;    // 若可确定性派生（如 YouTube hqdefault）则填充
}

final class NoticeBlock extends Block {
  final NoticeKind kind;         // blocked | hidden | system
  final String text;
}

final class FallbackBlock extends Block {
  final String source;
  final String text;
}

sealed class Inline { const Inline(); }

final class TextRun extends Inline {
  final String text;
  final int marks;               // 位掩码: bold=1, italic=2, underline=4, strike=8, code=16, sup=32, sub=64
  final TextSize size;           // small | normal | large | xLarge
  final int? color;              // 论坛原始 ARGB（渲染层做对比度自适应）
  final String? href;            // 链接作为属性而非嵌套容器，保证行内永远单层扁平
}

final class EmojiInline extends Inline { final String code; final String? url; }
final class PostRefInline extends Inline { final String postId, label; final String? authorName; }
final class MentionInline extends Inline { final String userId, name; }
final class FallbackInline extends Inline { final String source, text; }
```

**规范化不变量（Canonical Invariants，由 `Content.validate()` 强制保障）**：
- 无空 `TextRun` / 空 `TextBlock` / 空 `QuoteBlock`；
- 相邻且 `marks/size/color/href` 完全相同的 `TextRun` 必须合并；
- `&nbsp;` 归为空格，连续空白折叠，统一使用 `\n`，单换行保留段内、双及以上换行切分新 `TextBlock`；
- 非表情图片一律提升为独立 `ImageBlock`；
- 独立成行的受支持视频链接提升为 `EmbedBlock(kind: video, ...)`，行内夹杂的视频链接保留为 `TextRun(href)` 并在楼层底部或段后可提取为视频卡片（不破坏原句语义）；
- 紧凑 JSON 序列化按固定键序输出，确保同一内容逐字节一致，可直接用于 SHA-256 指纹与金标比对。

### 4.3 通用领域模型与接口分离（ISP）

```dart
abstract interface class ForumAdapter {
  String get siteId;                         // '4d4y'
  String get displayName;                    // '4D4Y'
  Set<ForumCapability> get capabilities;

  Future<Session> login(LoginRequest request);
  Future<Session?> restoreSession();
  Future<void> logout();
  Stream<SessionState> get sessionChanges;   // 发射 expired 等全局会话事件

  Future<List<Board>> fetchBoards();
  Future<ThreadListPage> fetchThreadList(
    String boardId, {
    int page = 1,
    ThreadListMode mode = ThreadListMode.latest,
    TransferProgressCallback? onProgress,
  });
  Future<ThreadPage> fetchThreadPage(String threadId, PageLocator at);
}

/// 二期写操作契约（一期不实现，保持只读与写接口清晰隔离）
abstract interface class WritableForumAdapter implements ForumAdapter {
  Future<Post> createReply(ReplyRequest request);
  Future<ThreadSummary> createThread(CreateThreadRequest request);
}

sealed class PageLocator { const PageLocator(); }
final class PageNumber extends PageLocator { const PageNumber(this.page); final int page; }
final class LastPage extends PageLocator { const LastPage(); }
final class ContainingPost extends PageLocator { const ContainingPost(this.postId); final String postId; }
```

所有 ID 一律使用 `String`；`Post.sortKey` 为单调递增整数（Discuz 映射为 `int.parse(pid)`），彻底解耦展示楼层 `floor` 与数据定位键。

---

## 5. Discuz7Adapter 协议与解析规范

基于 20 份真实脱敏样本与线上 100 帖抽样实测沉淀：

1. **统一桌面端 UA**：登录、列表、正文全程共用单一桌面浏览器 UA，拒绝 WAP 版（实测 WAP 会丢失未插入正文的 `div.postattachlist` 图片，且未来 Cloudflare `cf_clearance` 与 UA 强绑定）。
2. **传输层与解码管线**：
   - `Dio` 由 `HttpClientFactory` 构造（方便二期在 Android 切换 `native_dio_adapter`/Cronet 对齐浏览器 TLS 指纹）；
   - 关闭原生 `HttpClient` 自动解压，以便 `onReceiveProgress` 的 `received` 与 `Content-Length` 保持同一网络压缩字节口径，随后在 `Isolate.run` 中按头/Magic Bytes 执行单次 Gzip 解压 + GBK 解码 + DOM 解析。
3. **会话与守卫 (`PageGuard`)**：
   - 登录：`GET logging.php?action=login` 解析 8 位十六进制 `formhash`、隐藏 `sid` 与 `select#questionid` 安全提问选项（`fetchLoginForm` 预取可复用于当次提交）→ `POST logging.php?action=login&loginsubmit=yes&inajax=1`（UTF-8 计算 `md5(password)`，表单 GBK 百分号编码，按用户选择提交 `questionid` + `answer`，`cookietime=2592000`）；登录页或响应出现 `seccodeverify` / 验证码文案抛出 `ChallengeRequiredException`，失败次数冷静期抛出 `RateLimitedException`；
   - 鉴权判定：优先检测 Cloudflare 标记（`cf_chl_opt` / `challenges.cloudflare.com` → `ChallengeRequiredException`），再检查 `div#umenu` 是否包含 `space.php?uid=`（已登录）或 `logging.php?action=login`（未登录 → `AuthRequiredException` 并触发防重 `expired` 事件）。
   - 质询处理：登录页展示质询卡片，提供「在应用内完成验证」与「在系统浏览器打开」。Android 复用 `webview_flutter`，Linux 复用动态加载的 WebKitGTK，均使用同一桌面 UA 且只允许 4D4Y / Cloudflare 挑战域导航；用户手动完成验证后，仅将 `cf_clearance` / `__cf_bm` / `__cflb` 写回 `PersistCookieJar`，不导入或覆盖 Discuz 会话 Cookie，随后重试原操作。绝不自动绕过。
4. **列表解析 (`forumdisplay.php`)**：
   - 固定主版块：`fid=2`（Discovery）、`fid=6`（Buy & Sell）；动态从 `#subforum h2 a` 发现并注册真实子版块（含预置已验证 `fid=63/64/70`）；
   - 排序参数：默认最新无附加参数、热门 `orderby=heats`、精华 `filter=digest`；
   - 置顶判定：结合“版块主题”分隔行位置区分（4D4Y 置顶帖也使用 `normalthread_` 前缀）；
   - 每页 75 条，日期月/日不补零，容错解析。
5. **正文与媒体解析 (`viewthread.php` / `redirect.php`)**：
   - 标题取 `div#nav` 末段文本（每页都有，不依赖仅第 1 页出现的 `h1`）；总页数严格取 `div.pages` 分页条；
   - 每楼同时采集 `td#postmessage_{pid}` 与兄弟节点 `div.postattachlist` 写入 `rawHtml`；
   - 附件图兼容 `zoom(this, '原图')` + `.thumb.jpg` 与 `src="none.gif"` + `file="相对路径"` 两种形式；`img02.4d4y.com` 实测免 Cookie/Referer；
   - `[data-cfemail]` 异或还原为纯文本（不误转为 `mailto:`）；末尾独立 `font[size=1]` 摘入 `Post.clientTag`；丢弃 40% 体积的附件悬浮菜单与签名区；
   - **视频外链识别器 (`VideoLinkRecognizer`)**：在 URL 合法性校验后，于 Isolate 内执行纯确定性正则与 URI 模式匹配（**零额外网络请求，绝不拖慢正文加载**），覆盖 Bilibili（`bilibili.com/video/BV...`、`b23.tv/...`）、YouTube（`youtube.com/watch?v=...`、`youtu.be/...`、`youtube.com/shorts/...`，确定性派生 `https://i.ytimg.com/vi/{id}/hqdefault.jpg` 封面）、抖音（`douyin.com` / `v.douyin.com`）以及直链视频（`.mp4` / `.webm` / `.m3u8`），转换为结构化 `EmbedBlock`。
6. **Buy & Sell 轻量结构化信号（零 Token 解析辅助）**：
   - 针对 `fid=6` 列表标题与首楼文本，客户端提供轻量正则提取器（如识别 `[出]` / `[收]` / `[已出]`、价格标签如 `¥1200` / `1200元` / `1200包邮`），作为 UI 辅助徽标与 AI Prompt 提示，不污染核心领域模型。

---

## 6. 本地存储、响应式同步与丝滑分页引擎

### 6.1 Drift SQLite Schema（9 张表，全站 `site_id` 隔离）

| 表名 | 核心字段与职责 | 淘汰策略 |
|---|---|---|
| `post_cache` | `(site_id, post_id)` 主键；`thread_id`, `sort_key`, `floor`, 元数据, `raw_html`, `content_json`, `parser_version`, `content_hash`, `changed_at`, `is_deleted`, `fetched_at`；二级索引 `(site_id, thread_id, sort_key)` | 计入 200 MiB 缓存上限，按最久未读整帖 LRU 淘汰 |
| `thread_page` | `(site_id, thread_id, page)` 主键；`first_sort_key`, `last_sort_key`, `post_count`, `fetched_at` | 随对应帖子的 `post_cache` 一同淘汰 |
| `thread_meta` | `(site_id, thread_id)` 主键；`board_id`, 标题/分类/作者/回复数/浏览数/最后回复, `is_sticky`, `has_image`, `total_pages`, `list_page`, `list_total_pages`, `list_fetched_at`, `fetched_at` | 保留轻量元数据 |
| `thread_stat_snapshot` | `(site_id, thread_id, ts)` 主键；`reply_count`, `view_count` —— **热帖增速计算基石** | 自动清理 14 天以前记录 |
| `read_state` | `(site_id, thread_id)` 主键；`last_read_post_id`, `last_read_sort_key`, `last_opened_at`, `last_read_reply_count` | **用户资产，永不淘汰** |
| `ai_summary` | `(site_id, thread_id)` 主键；`covered_until_sort_key`, `covered_post_count`, `summary_md`, `post_ids_by_sequence`, `mode`（standard/trade）, `model`, `prompt_version`, `created_at` | **用户资产，永不淘汰** |
| `ai_hot_radar` | 自增 `id` 主键，索引 `(site_id, board_scope, generated_at DESC)`；JSON 化热帖推荐列表（`threadId`, `score`, `velocity`, `cluster`, `reason`）、`model` | 自动清理 30 天以前记录 |
| `ai_daily_digest` | `(site_id, date_key, board_scope)` 主键（如 `2026-11-26`）；`digest_md`, `highlights_json`, `covered_thread_count`, `model`, `created_at` | **用户资产，永不淘汰**（支持历史回看） |
| `llm_usage_log` | 自增 `id`；`ts`, `site_id`, `provider`, `model`, `feature`（`thread_summary`/`hot_radar`/`daily_digest`）, `estimated_prompt_tokens`, `prompt_tokens`, `completion_tokens`, `cached_tokens`, `estimated_cost` | 自动清理 12 个月以前记录 |

> **关键升级（对比 PoC）**：
> 1. **真正响应式观测**：`read_state`、`ai_summary`、`ai_daily_digest` 与 `thread_meta` 提供 Drift 持续响应式 `watch*()` 流，保证桌面端 Master-Detail 双栏中“右侧阅读帖子 → 左侧列表已读状态、AI 摘要徽标实时同步”。
> 2. **生命周期持久化闭环**：引入 `AppLifecycleListener`，当 Android 进入 `inactive`/`paused` 或 Linux 窗口失焦/关闭时，立即 flush 当前阅读进度，杜绝强制杀进程丢进度。
> 3. **后台维护闭环**：应用启动后延迟 5 秒（低优先级后台任务）及每次退出阅读后按节流间隔自动运行 `CacheEvictor.evictIfNeeded()`（200 MiB Drift 逻辑上限 + 500 MiB 头像缓存 + 500 MiB 正文图片缓存）与 `HistoryPruner.prune()`。

### 6.2 重新校验（SWR）与编辑/删除校正算法

| 对象 | 触发后台网络校验条件（严格 `>` 比较） |
|---|---|
| 默认列表第 1 页 | 无缓存，或 `now - list_fetched_at > 60s`，或用户手动刷新，或缺少子版块导航元数据 |
| 热门 / 精华列表 | 每次直连网络，UI 内存分页，不污染默认列表持久缓存 |
| 帖子最后一页 | 无缓存，或列表 `reply_count` / `last_post_at` 新于本地，或 `now - fetched_at > 10m`，或手动刷新 |
| 帖子非末页 | 无缓存，或 `now - fetched_at > 24h`，或手动刷新 |

**编辑与删除校正（在单一数据库事务内执行快照比对 + 写入，避免竞态）**：
1. **编辑判定**：计算 `contentHash = sha256(canonicalContentJson + editedAt + clientTag)`。仅当指纹变化且非 `parser_version` 升级导致时更新 `changed_at`，UI 显示克制的「已编辑」微标。
2. **删除判定**：记本次网络页最小/最大 `sortKey` 为 `[lo, hi]`。同一帖内，本地缓存满足 `lo < sort_key < hi` 但未出现在本次结果中的楼层，标记 `is_deleted = 1`（展示「该楼已删除」占位）；区间外楼层保持不动，防止因前面删楼引发翻页漂移而误判。
3. **重叠页抑制**：删楼后局部刷新可能导致新旧 `thread_page` 的 `sort_key` 区间重叠；查询某页时自动过滤已被更新抓取页覆盖的楼层，杜绝连续列表中出现重复楼层。
4. **免网重解析**：读取缓存若发现 `parser_version < currentParserVersion`，在 Isolate 中用保留的 `raw_html` 重建 `content_json` 并回写，不触发网络请求，不误标编辑。

### 6.3 请求调度、统一预取与丝滑连续滚动

- **`RequestScheduler` + `Prefetcher` 统一入口**：所有列表与正文请求统一经由 `Prefetcher` 与 `RequestScheduler`（并发上限 2，请求间隔 100–300ms 随机抖动，User 优先级绝对高于 Prefetch，按页面/版块 `scope` 精确取消排队中的预取，`RateLimitedException` 指数退避 1s/2s/4s）。
- **三类智能预取**：
  1. 列表滚动至最后 20% → 预取下一页列表；
  2. 正文距顶/距底 ≤ 200px → 预加载前/后一页并无缝合入连续列表；
  3. 意图预取：Android 按下持续 150ms 或 Linux 鼠标悬停超过 150ms → 静默预取目标帖的锚点页（上次阅读页或第 1 页）。
- **正文连续滚动模型**：
  - 采用单正向 `CustomScrollView` + `SuperSliverList.builder`（`scrollCacheExtent = 1.5 × viewportHeight`），彻底规避 `CustomScrollView(center:)` 不支持深楼跳转的问题；
  - 所有图片在首帧前通过**固定媒体槽位**确定高度（已知宽高用 `AspectRatio`，未知尺寸锁定稳定容器并在画廊查看全图），从根源消灭滚动时的回流抖动；
  - 向上插页（加载前一页）采用“记录锚点楼 ID + 视口 top + totalExtent → 插入后一次主补偿 + 最多 20 帧亚像素残差收敛”；引用跳楼 / AI `[n]` 跳楼统一重锚定位至 `ContainingPost(postId)`，落地后对目标楼触发 600ms 柔光高亮脉冲提示。

---

## 7. AI Native 核心引擎（`ai_core`）

纯客户端、零后端服务器前提下，以**极高信噪比、Token 透明可控、随时可中断**为核心设计原则。

### 7.1 `LlmProvider` 与协议兼容层

```dart
abstract interface class LlmProvider {
  String get id;
  Future<LlmResponse> chat(List<LlmMessage> messages, {LlmOptions? opts, CancelToken? cancelToken});
  Stream<LlmChunk> stream(List<LlmMessage> messages, {LlmOptions? opts, CancelToken? cancelToken});
  Future<List<String>> listModels({CancelToken? cancelToken});
}
```

- 一期内置 `OpenAiCompatibleProvider`（基于 `openai_dart`），预设 DeepSeek、通义千问（兼容模式）、OpenAI、OpenRouter、Ollama（本地）与自定义；
- **动态模型列表**：通过 `GET /models` 拉取，失败允许手填，绝不在代码硬编码过时型号；
- **输出 Token 参数自动协商**：官方 `api.openai.com` 默认 `max_completion_tokens`，其余默认 `max_tokens`，遇明确 HTTP 400 参数提示时单次安全回退并按实例缓存；连接测试预留 `256` tokens 防止推理模型（Reasoning Tokens）误报失败；
- **随时可中断**：支持 `CancelToken` 在流式生成任意时刻立即中止 HTTP 连接，保留已有旧摘要并准确记账。

### 7.2 能力一：单帖总结（`ThreadSummaryService`）

- **无损输入压缩 (`PostCompressor`)**：将 IR 转为紧凑纯文本 `[n] 作者 | 时间\n正文`，折叠引用至前 30 字并映射 `↪[n] @作者`，跳过 `rawHtml`/`clientTag`/签名，保持完整顺序与讨论脉络。
- **自适应路径**：
  - 可用上下文 = `contextWindow - maxOutputTokens - floor(contextWindow × 10%)`；
  - 未超预算走**单次流式生成**；超出预算（或遇 `LlmContextOverflow` 兜底一次）自动走**整楼分块 + 层级 Map-Reduce 合并**（最多 32 层，仅最终合并层向 UI 流式输出，过程显示精确阶段进度如「正在分析第 2/4 段…」）。
- **场景化 Prompt 视角**：
  - **Discovery 标准视角**：输出 `## 概要` / `## 要点`（最多 5 条，带可点击 `[n]` 来源）/ `## 分歧`；
  - **Buy & Sell 交易视角**（`boardId == '6'` 自动启用，可手动切换）：输出 `## 交易概况`（物品/标价/成色/交易方式/当前状态）/ `## 关键补充`（带 `[n]` 来源）/ `## 风险与争议提示`。
- **增量更新与序号映射**：`ai_summary` 持久化 `covered_until_sort_key` 与 `post_ids_by_sequence`；有新回复时仅发送“旧摘要 + 新楼层”，旧 `[n]` 映射稳定不漂移，点击任意 `[n]` 直接跳楼高亮。

### 7.3 能力二：当前热帖推荐（`HotRadarService` —— 两阶段纯客户端引擎）

解决“无后端如何做出精准且省 Token 的热帖推荐”：

1. **Stage 1：本地零 Token 热度计算（瞬间出结果）**
   - 数据源：结合 Discovery & Buy & Sell 最近缓存的列表、论坛原生 `orderby=heats` 榜单、以及 `thread_stat_snapshot` 时间序列；
   - 热度公式（纯 Dart 确定性计算）：
     $$\text{Score} = \left(w_1 \cdot \frac{\Delta \text{replies}}{\max(\Delta t_{\text{hours}}, 0.5)} + w_2 \cdot \ln(1 + \text{replies}) + w_3 \cdot \text{heatRankBonus}\right) \cdot e^{-\lambda \cdot \text{ageHours}}$$
   - 即使未配置 LLM 或离线状态，Stage 1 也能立即呈现**本地热议榜与热度趋势指示**（零 Token 消耗）。
2. **Stage 2：可选 LLM 语义精选与主题聚类（约 2,000–4,000 tokens）**
   - 将 Stage 1 选出的 Top 35 候选帖（编号 `[T1]`–`[T35]`、版块、标题、分类、回复数、近小时增量）发送给 LLM；
   - 输出结构化推荐（流式/JSON 容错解析）：划分为 3–5 个热点主题簇（如「数码硬件」「生活消费」「时事讨论」「买卖区好价」），为每条推荐生成 **1 句编辑部风格推荐语** 与推荐标签，点击直接打开对应帖子。
   - 结果缓存至 `ai_hot_radar`（默认 30 分钟内复用，用户可随时点击「重新扫描」）。

### 7.4 能力三：每日总结（`DailyDigestService` —— 出版级今日简报）

- **采集范围**：客户端自动拉取/汇总近 24 小时活跃的 Discovery 前 1–2 页（约 75–150 帖）与 Buy & Sell 第 1 页（约 75 帖）的标题、分类、回复/浏览量与高热度标志（默认纯标题+元数据模式，仅消耗 ~2k–4k tokens；设置中提供可选开关「为 Top 5 热帖补充首楼摘要」，关闭时绝不额外拉取正文或消耗 Token）。
- **输出形态**：生成一份如《The Economist / Readwise Daily》般的**每日社区早/晚报**：
  - **今日头条（Top Stories）**：3–5 条最值得关注的讨论及核心看点，每条附可点击 `[T#]` 帖子直达卡片；
  - **版块风向（Discovery Pulse）**：按话题归纳当日社区讨论氛围；
  - **买卖区行情雷达（Buy & Sell Watch）**：精选当日热门交易品、稀缺好价或高频交易品类；
- **持久化与回溯**：按本地日期 `date_key`（`yyyy-MM-dd`）持久化至 `ai_daily_digest`，支持像翻阅电子报纸一样回看历史每一天的社区简报。
- **触发方式**：支持**一键手动生成**，以及可选的**打开应用时今日尚未生成则提示轻胶囊「生成今日简报」**（绝不未经允许在后台静默偷跑用户 Token）。

### 7.5 Token 预算与透明账本

- **CJK 感知估算器**：CJK/假名/韩文每 rune 计 1 token，其余 `ceil(n / 4)`，并基于 `llm_usage_log` 中同 `provider + model` 的历史 `AVG(actual / estimated)` 自动校准系数；
- **双阈值保护**：默认日预算 `300,000` tokens、月预算 `5,000,000` tokens（`0` 为不限），超限自动暂停并提示；单次估算 > `20,000` tokens 展示温和提示；
- **全功能分项记账**：按 `thread_summary` / `hot_radar` / `daily_digest` 分类统计今日/本月用量与可选单价费用，支持一键导出标准 CSV。

---

## 8. 安全、隐私与开源规范

1. **零密码落盘**：登录仅在内存中对密码做 UTF-8 MD5 提交，登录后仅持久化 `PersistCookieJar`（Android 应用沙箱；Linux 收紧目录 `0700`、文件 `0600`）。
2. **API Key 保护**：优先 `flutter_secure_storage`（Android Keystore / Linux `libsecret`）；Linux 无 keyring 服务时，弹窗明确告知风险并由用户二选一：**仅本次会话内存保留** 或 **`0600` 权限应用私有文件存储**。日志与错误提示对 API Key / Bearer Token 自动脱敏。
3. **开源仓库卫生**：复用 `~/workspace/4d4y/` 的 20 份已脱敏 fixtures 及脱敏校验脚本思路，禁止提交原始登录响应头、未脱敏 cookie/formhash 或 Discuz 原始 JS/PHP 文件。

---

## 9. 可扩展性地图（面向二期及未来）

| 扩展方向 | 已预留架构钩子 | 预计改动面 |
|---|---|---|
| 接入新论坛（V2EX / NGA / Discourse） | `ForumAdapter` + `site_id` 全表隔离 + 通用 IR | 仅新增一个 `packages/<site>_adapter` |
| 发帖 / 回帖 / 引用回复 | `WritableForumAdapter` 接口 + 表单编码工具 | 适配器实现 + 编辑器弹窗，零破坏只读链路 |
| 应用内直链视频播放 | `EmbedBlock(platform: directVideo)` | 在 `dejavu_ui` 视频卡片内挂载 `media_kit` 播放器 |
| Cloudflare 质询用户协助通过 | 统一桌面 UA + `ChallengeBrowserAdapter` + 内嵌 WebView / WebKitGTK | 已实现 Android WebView 与 Linux WebKitGTK 同源验证页，仅回写 `cf_clearance` / `__cf_bm` / `__cflb`；绝不自动绕过 |
| 本地全文搜索 | Drift SQLite + `Content.plainText()` | 新增 FTS5 虚拟表与 Command Palette 搜索源 |
| Anthropic / Gemini 原生协议 | `LlmProvider` 接口 | 新增 Provider 实现类，AI 引擎零修改 |
