# 应用外壳、窗口管理与自适应布局（`app-shell`）

> 状态：M3.2–M3.5、M4.3、v4.0 双端走查精修 & B1·L1 收藏入口已实现  
> 核对日期：2026-12-14  \
> 上游设计：[`docs/ui-design.md`](../ui-design.md) §4–6、[`docs/interaction-spec.md`](../interaction-spec.md) §2–3

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| 根应用入口、GoRouter 路由、会话失效单次跳转、Forui 主题桥接、桌面 AI 侧栏开关/确保打开分离、建筑风移动 AI Sheet 与 AppLifecycleListener | [`app.dart`](../../apps/dejavu/lib/core/app.dart)、[`main.dart`](../../apps/dejavu/lib/main.dart) | `apps/dejavu/test/reader_test.dart` |
| 焦点与弹窗分层安全全局快捷键（`Ctrl+K` / `?` 双向开关、`Esc` 严格逐层关闭画廊/弹窗→失焦→列表窥视→AI 侧栏→退回列表、弹窗期屏蔽底层单键） | [`keyboard_shortcuts.dart`](../../apps/dejavu/lib/core/keyboard_shortcuts.dart) | `apps/dejavu/test/keyboard_shortcuts_test.dart` |
| 模糊检索命令面板（带底部键位图例底栏）与对称双栏四组 `?` 快捷键速查浮层 | [`command_palette_dialog.dart`](../../apps/dejavu/lib/features/command_palette/command_palette_dialog.dart)、[`shortcuts_cheatsheet_dialog.dart`](../../apps/dejavu/lib/features/command_palette/shortcuts_cheatsheet_dialog.dart) | `apps/dejavu/test/keyboard_shortcuts_test.dart` |
| 设置状态、安全存储与 Linux `0600` 降级 | [`settings_state.dart`](../../apps/dejavu/lib/core/settings_state.dart) | `apps/dejavu/test/shell_test.dart` |
| Riverpod 组合根、当前登录 Session 持久化、我的工作台分区深链与阅读进度 Flush 注册表 | [`providers.dart`](../../apps/dejavu/lib/core/providers.dart) | `shell_test.dart` |
| Isolate RawHtml 重解析器 | [`discuz_reparser.dart`](../../apps/dejavu/lib/core/discuz_reparser.dart) | `shell_test.dart` |
| 正文配图缓存、单飞队列、网络策略、原图导出 | [`forum_image_store.dart`](../../apps/dejavu/lib/core/forum_image_store.dart)、[`network_policy_monitor.dart`](../../apps/dejavu/lib/core/network_policy_monitor.dart)、[`image_save_service.dart`](../../apps/dejavu/lib/core/image_save_service.dart)、[`ImageAlbumChannel.kt`](../../apps/dejavu/android/app/src/main/kotlin/io/dejavu/reader/ImageAlbumChannel.kt) | `forum_image_store_test.dart`、`image_save_service_test.dart`、`settings_test.dart` |
| 附件传输与导出 | [forum_attachment_service.dart](../../apps/dejavu/lib/core/forum_attachment_service.dart)、[AttachmentChannel.kt](../../apps/dejavu/android/app/src/main/kotlin/io/dejavu/reader/AttachmentChannel.kt) | `forum_attachment_service_test.dart` |
| 外部 AI 接力通道与偏好记忆（Android `dejavu/external_ai_handoff` 定向分享 / `cache-path` `ai_handoff/` FileProvider 临时 `.md` + 24h 自动清理、Linux 剪贴板/导出、生命周期门控剪贴板回流、`lastExternalAiPackage` 持久化） | [external_ai_handoff.dart](../../apps/dejavu/lib/core/external_ai_handoff.dart)、[ExternalAiHandoffChannel.kt](../../apps/dejavu/android/app/src/main/kotlin/io/dejavu/reader/ExternalAiHandoffChannel.kt)、[attachment_paths.xml](../../apps/dejavu/android/app/src/main/res/xml/attachment_paths.xml)、[settings_state.dart](../../apps/dejavu/lib/core/settings_state.dart) | `apps/dejavu/test/ai_studio_test.dart` |
| 全站 AI 任务编排与 Android 后台 FGS 保活桥（`AiTaskOrchestrator` 3 并发 + 目标键去重 + 中断草稿恢复；仅在退后台且存在活跃任务时启动 `AiRunForegroundService` (`dataSync` + `PARTIAL_WAKE_LOCK` + API 35 `onTimeout` + API 36 `ProgressStyle` 渐进适配)，回前台立即撤下保活通知；后台成稿发送可划除通知点击直达源页；移动「印记底囊」与底栏同曲线隐匿；桌面 `40px` 标题栏内嵌 `26px` 印记胶囊 + `360px` 队列 Popover） | [ai_task_orchestrator.dart](../../apps/dejavu/lib/core/ai_task_orchestrator.dart)、[ai_background_service.dart](../../apps/dejavu/lib/core/ai_background_service.dart)、[ai_task_companion_widgets.dart](../../apps/dejavu/lib/features/ai_studio/ai_task_companion_widgets.dart)、[AiRunForegroundService.kt](../../apps/dejavu/android/app/src/main/kotlin/io/dejavu/reader/AiRunForegroundService.kt)、[AiBackgroundChannel.kt](../../apps/dejavu/android/app/src/main/kotlin/io/dejavu/reader/AiBackgroundChannel.kt)、[adaptive_shell.dart](../../apps/dejavu/lib/core/adaptive_shell.dart)、[window_chrome.dart](../../apps/dejavu/lib/core/window_chrome.dart) | [ai_task_lifecycle_test.dart](../../apps/dejavu/test/ai_task_lifecycle_test.dart) |
| 独立 UCenter 头像磁盘缓存（30d / 500MiB） | [`avatar_cache.dart`](../../apps/dejavu/lib/core/avatar_cache.dart) | `shell_test.dart` |
| Linux 无边框标题栏（含 `?` 速查入口）、登录页无边框控制栏（`DejavuDesktopLoginBar`）与 `SharedPreferences` 窗口尺寸/位置/最大化持久化 | [`window_chrome.dart`](../../apps/dejavu/lib/core/window_chrome.dart) | `shell_test.dart` |
| 三档自适应壳层（移动柔渐隐底幕 / 双栏 `AnimatedSwitcher` 淡切 / 可拖拽三栏与 ≥380px 正文保护夹紧 / 中屏 AI 浮层点击外部遮罩） | [`adaptive_shell.dart`](../../apps/dejavu/lib/core/adaptive_shell.dart) | `shell_test.dart` |
| `ThreadSelection.openReplies` 经桌面阅读窗或移动路由传递列表回复跳转意图，桌面同帖可再次触发 | [`providers.dart`](../../apps/dejavu/lib/core/providers.dart)、[`adaptive_shell.dart`](../../apps/dejavu/lib/core/adaptive_shell.dart) | [浏览集成测试](../../apps/dejavu/integration_test/browse_flow_test.dart) |
| 桌面端待机杂志扉页封面（`EditorialDatelineRule`、羽量级 AI 导览与可点 `? 全部快捷键`） | [`idle_editorial_cover.dart`](../../apps/dejavu/lib/core/idle_editorial_cover.dart) | `shell_test.dart` |
| 建筑感登录页（桌面无边框控制栏 + 缓存抢跑恢复 + Cloudflare 质询卡片与内嵌验证页） | [`login_page.dart`](../../apps/dejavu/lib/features/auth/login_page.dart)、[`challenge_browser.dart`](../../apps/dejavu/lib/features/auth/challenge_browser.dart)、[`challenge_browser.cc`](../../apps/dejavu/linux/runner/challenge_browser.cc) | `apps/dejavu/test/login_page_test.dart` |
| 移动端横屏方案 B（触控安全区 52px 微轨 `_TouchSideRail`、`_TouchDualPanes` 与 `readerFocusExpandedProvider` 一键全幅 680px 专注态、非桌面剥离 `DejavuDesktopTitleBar` 与键鼠提示、竖屏 `/thread/:id` ↔ 横屏 `selectedThreadProvider` 双向旋转同步、横屏对称双栏登录页） | [`adaptive_shell.dart`](../../apps/dejavu/lib/core/adaptive_shell.dart)、[`app.dart`](../../apps/dejavu/lib/core/app.dart)、[`providers.dart`](../../apps/dejavu/lib/core/providers.dart)、[`idle_editorial_cover.dart`](../../apps/dejavu/lib/core/idle_editorial_cover.dart)、[`login_page.dart`](../../apps/dejavu/lib/features/auth/login_page.dart) | `apps/dejavu/test/mobile_landscape_test.dart`、`apps/dejavu/test/shell_test.dart` |

## 启动恢复的所有权

[根组件](../../apps/dejavu/lib/core/app.dart) 在登录路由把恢复交给 [LoginPage](../../apps/dejavu/lib/features/auth/login_page.dart)，直接进入工作台且缺身份时才自行启动。没有待迁移的旧兴趣时跳过阅读记忆查询。[CurrentSessionController](../../apps/dejavu/lib/core/providers.dart) 在登录页销毁后仍处理本次恢复，和[设置页](../../apps/dejavu/lib/features/settings/settings_page.dart)共享在途结果，只写变更的身份字段。过期、退出或新登录使旧恢复失效。离线仍可进入可见版块的缓存。登录页与列表页共同使用 [ForumEntry](../../packages/forum_store/lib/src/forum_repository.dart) 的缓存判定，读盘失败不阻断远端首屏。[回归](../../apps/dejavu/test/login_page_test.dart)

## 应用标识与品牌

[Android namespace 和 applicationId](../../apps/dejavu/android/app/build.gradle.kts)、[Kotlin 包](../../apps/dejavu/android/app/src/main/kotlin/io/dejavu/reader/)、[R8 规则](../../apps/dejavu/android/app/proguard-rules.pro)、[Linux APPLICATION_ID](../../apps/dejavu/linux/CMakeLists.txt) 与 [Secret Service 服务名](../../packages/linux_secret_store/lib/flutter_secure_storage_linux.dart) 统一为 `io.dejavu.reader`。Android 使用独立应用沙箱，附件授权随 applicationId 派生。Linux 的偏好、Cookie、文件密钥和缓存使用新 ID，Drift 数据库仍位于文档目录。客户端不查找旧 ID。[采集工具](../../apps/dejavu/tool/capture_forum.dart)与[评测说明](../../evals/README.md)使用新目录。

[双影折页](../../apps/dejavu/lib/core/wordmark.dart)用于[桌面两种标题栏](../../apps/dejavu/lib/core/window_chrome.dart)、[登录和恢复页](../../apps/dejavu/lib/features/auth/login_page.dart)与[待机扉页](../../apps/dejavu/lib/core/idle_editorial_cover.dart)。[GTK 窗口](../../apps/dejavu/linux/runner/my_application.cc)从打包目录加载 SVG。Android 使用[自适应图标](../../apps/dejavu/android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml)、[主题单色层](../../apps/dejavu/android/app/src/main/res/mipmap-anydpi-v33/ic_launcher.xml)与五档 PNG，前台服务通知使用无底色的[折页图形](../../apps/dejavu/android/app/src/main/res/drawable/ic_fold.xml)。

[YouTube 播放会话](../../apps/dejavu/lib/features/reader/youtube_video_session.dart) 的本地页面以 `https://io.dejavu.reader` 为基址和 origin。应用改名时须同步两端标识，遵守[嵌入播放器来源要求](https://developers.google.com/youtube/terms/required-minimum-functionality)。[GTK 窗口](../../apps/dejavu/linux/runner/my_application.cc) 的 GtkOverlay 只在暗房播放期间挂载 [WebKitGTK](../../apps/dejavu/linux/runner/youtube_player.cc)，保留顶部退出和原站按钮。[Linux 入口](../../apps/dejavu/linux/runner/main.cc)默认禁用 WebKit 的 GStreamer GL 输出，避免虚拟显示器上创建 EGL 上下文失败。已有环境设置优先，Flutter 和 libmdk 的渲染配置不变。

## Linux 桌面交互性能契约

- 登录页和工作台的标题栏空白区在鼠标主键按下时即把移动交给窗口管理器，保留双击最大化/还原。命令面板按钮独立命中，点击打开面板。
- Expanded 分栏在拖动期间只更新当前布局的预览宽度，同一帧内的多次位移累计生效。拖动结束后仅保存有变化的栏宽。Medium 使用固定列表宽度。实现见 [adaptive_shell.dart](../../apps/dejavu/lib/core/adaptive_shell.dart) 和 [settings_state.dart](../../apps/dejavu/lib/core/settings_state.dart)，回归见 [shell_test.dart](../../apps/dejavu/test/shell_test.dart)。
- [头像缓存](../../apps/dejavu/lib/core/avatar_cache.dart)异步读取文件元数据，容量检查在后台 isolate 遍历目录，超限才按修改时间排序并淘汰。并发检查共享同一个任务，扫描中收到的新请求会再检查一次。[回归测试](../../apps/dejavu/test/shell_test.dart)覆盖合并、容量上限和未完成下载文件的保留。
- [自适应外壳](../../apps/dejavu/lib/core/adaptive_shell.dart)在同一宽度档内复用工作台。连续调整窗口大小仅重排栏宽与正文布局，跨档时切换壳层，主题和业务状态继续独立更新。[shell_test.dart](../../apps/dejavu/test/shell_test.dart)覆盖同档连续缩放与跨档切换。

## 手机滚动交互

- [Compact 壳层](../../apps/dejavu/lib/core/adaptive_shell.dart)局部监听底栏显隐，列表滚动时复用当前页面，底栏按自身含安全区的高度滑出和滑入。回归见 [shell_test.dart](../../apps/dejavu/test/shell_test.dart)。

- [MeWorkspaceSection.onDevice](../../apps/dejavu/lib/core/providers.dart) 在「我的」共用分区状态，位置在 AI 引擎之前。[端侧智能](ai-studio.md#端侧智能与内置测试图) 沿用设置分区的双栏、二级页和返回行为。
- [设置分区](../../apps/dejavu/lib/features/settings/settings_page.dart)在可用宽度 840 像素处切换双栏和二级页，两个布局共享当前分区。窄屏使用工作台路由的本地返回记录，并在二级页隐藏悬浮底栏；恢复宽屏后保留所选分区和标题栏。二级页内容向顶对齐。[外壳](../../apps/dejavu/lib/core/adaptive_shell.dart)、[回归测试](../../apps/dejavu/test/settings_test.dart)

- [成员主题导航](../../apps/dejavu/lib/core/app.dart)在手机使用 `/members/:uid/threads`，打开帖子后返回作者列表，再返回原帖；桌面在工作台左栏内压入作者列表，右栏继续承担阅读。左栏返回恢复先前列表和滚动位置，数字键 1/2 和命令面板使用相同的切版入口，退出作者栈并加载指定版块。[双端回归](../../apps/dejavu/test/settings_test.dart)

- 工作台的列表 Navigator 在 Compact 与桌面布局间复用，作者栈、未读筛选、分页及列表位置随窗口缩放保留。读帖和列表快捷键只调用当前有效的组件回调；旧阅读器退场不影响新阅读器。[导航](../../apps/dejavu/lib/core/app.dart)、[快捷键](../../apps/dejavu/lib/core/keyboard_shortcuts.dart)、[双端回归](../../apps/dejavu/test/settings_test.dart)

- [命令面板](../../apps/dejavu/lib/features/command_palette/command_palette_dialog.dart) 提供「AI 情报 · 日报（活版时间轴）」与「AI 搜索 · 查本地知识库与全站论坛」（直达统一搜索 `AI 搜索` Tab）直达项；[桌面待机封面](../../apps/dejavu/lib/core/idle_editorial_cover.dart)优先展示今日最新活版时间轴导语，缺省回退昨日回顾导语；[全局快捷键](../../apps/dejavu/lib/core/keyboard_shortcuts.dart)在情报页执行 `Esc` 逐层关闭（弹窗 → 失焦 → 停靠证据坞 → 来源抽屉 → 清除双向聚焦）；[组合根](../../apps/dejavu/lib/core/providers.dart) 装配 `livingArtifactStoreProvider` 与 `intelligenceHubKeyboardHandleProvider`。

- Linux 启动按已选密钥存储方式恢复 AI 配置。旧版未保存选择时优先读取密钥环，若没有可用密钥，再识别用户先前保存的应用专用 0600 普通文件。显式选择仅在内存保存后，重启保持空密钥。[设置状态](../../apps/dejavu/lib/core/settings_state.dart) · [重启回归](../../apps/dejavu/test/settings_test.dart)

- [手机单帖 AI 抽屉](../../apps/dejavu/lib/core/app.dart) 在软键盘弹出后按剩余高度计算可拖动范围，发送按钮位于键盘上方。[双端走查](../validation.md#三核情报局的-linux-与-android-界面走查)

## 开发者观测与 HUD

[DebugHub](../../apps/dejavu/lib/core/debug/debug_hub.dart) 用纯 Dart Talker 统一内存事件。HTTP、LLM、结构化错误记录（`DiagnosticErrorRecord`，含完整脱敏堆栈、来源、路由/帖号/楼层上下文及构建指纹 `AppBuildInfo`）和统一时间线分别最多保留 100、30、100、200 条，可暂停与清理；错误记录同步环形持久化至 `supportDir/crash_ring.jsonl`（最多 20 条，单条 ≤16KB），并在下一次冷启动时于[版块列表](../../apps/dejavu/lib/features/feed/feed_page.dart)以非侵入 `ColdStartCrashRecoveryBanner` 提示一键补报或忽略确认。诊断包只包含构建指纹、上下文、环境、计数与脱敏摘要（可选含 `ContentIrSkeleton` 脱敏结构骨架），JSON 序列化后再对字符串做一次清洗。[Riverpod 3 观察者](../../apps/dejavu/lib/core/debug/riverpod_debug_observer.dart) 只记录 Provider 标识，滚动底栏更新按 500 ms 合并。[入口](../../apps/dejavu/lib/main.dart) 与 [DejavuApp](../../apps/dejavu/lib/core/app.dart) 转发框架、平台与 Isolate 错误，并安装出版级全局 [EditorialErrorRecoveryCard](../../apps/dejavu/lib/features/feedback/editorial_error_recovery.dart)（`ErrorWidget.builder`，外层异常兜底，支持一键复制反馈摘要、快捷反馈、返回与浏览器打开原帖）彻底消灭 Release 全灰屏。

[配图诊断](../../apps/dejavu/lib/core/debug/image_trace.dart)由 [ForumImageStore](../../apps/dejavu/lib/core/forum_image_store.dart) 单独记录最近 100 次缩略图和原图加载，避免多图帖挤掉论坛 HTTP 请求。与 DebugHub 共用录制开关，暂停时丢弃未完成项，清空 HTTP 或全部记录时同步清空。默认仅存内存，无额外探测或上传。来源字段仅保留 4D4Y 允许列表内的主机或「其他来源」、数字帖号、图片短散列、网络类型、匿名对端代号与白名单 CDN 特征。禁止原始异常、URL、请求头、本地路径、图片内容。完整诊断包包含 images 数组，选择「图片/视频异常」的快捷反馈优先附上当前帖最近三条失败、重试或慢请求，没有异常时附最近样本。[脱敏与录制回归](../../apps/dejavu/test/image_trace_test.dart)

[HTTP 抓包](../../apps/dejavu/lib/features/debug/debug_network_probe_tab.dart)在同一时间线展示两类记录。图片行复用论坛请求的展开样式，只有收到响应才标记 HTTP 状态码，图片详情只提供脱敏摘要与 JSON。图片按请求合并记录排队、缓存目录准备、等待响应（含重定向）、接收与写盘、格式与首帧校验、缓存入库。重试累计各段时间并保留首次原因，状态与字节数取最后一次。正文就绪至首帧回调延迟另计，包含绘制调度，不能当作纯解码耗时。缓存命中仅标记已复用文件。每包只更新字节和时间统计，抓包列表按阶段变化刷新，有在途请求时每秒采样，复制时才序列化当前筛选结果。

[逐次下载诊断](../../apps/dejavu/lib/core/debug/image_attempt.dart)在原 JSON 中增加按发起顺序排列的 `attempts`，不改变顶层累计耗时或最后一次的字节口径。每次记录相对起点、当时在途原图与缩略图数（含自身）、连接和接收超时配置、网络类型及结束时变化、结果与终止阶段、状态码、预期和实收字节。区分连接超时、等待响应头超时、等待首块与中途超时。缓存命中不产生尝试。[网络监视](../../apps/dejavu/lib/core/network_policy_monitor.dart)按已有系统事件区分移动网络、Wi-Fi、有线、VPN、离线、其他或未知。网络类型变化通知[组合根](../../apps/dejavu/lib/core/providers.dart)重置论坛与配图共享的短期选路记录。为覆盖同类型切换，Android [DefaultNetworkChannel](../../apps/dejavu/android/app/src/main/kotlin/io/dejavu/reader/DefaultNetworkChannel.kt) 经 `io.dejavu.reader/default_network` EventChannel 在默认 Network 变化时只发通知，由 MainActivity 注册并释放。Linux 订阅系统 D-Bus 上 NetworkManager 的 PrimaryConnection 属性变化。同时订阅默认网络和类型变更时，把连续 120 ms 内的变更合并为一次连接池重置。离线和计费网络策略即时生效，销毁时取消待处理重置。[切网与取消回归](../../apps/dejavu/test/forum_image_store_test.dart)。缺少平台服务时保留原类型监听，不保存 IP、SSID 或网络标识。

[HTTP 计时](../../packages/discuz7_adapter/lib/src/http_timing.dart)由图片和论坛共用。论坛请求在 `transport` 下提供连接、等待响应、分块、网络切换、超时配置、错误分类和终止阶段。图片保留原有 `attempts[]` 和文件写入指标。协议见 `response.httpVersion`，共享握手标记为 `joinedHandshake`。每跳附[选路与 HTTP/2 观测](forum.md#http2-连接健康与诊断)，多次尝试按各自协议和连接关联。确认续传后以 `resumedFromBytes` 标明前缀，实收与写入只计本次新增字节。单次 `headersMs` 含请求准备和各跳，`connectionOpenMs` 为取得连接的总时间，`responseWaitMs` 从取得连接到收到响应，可能含请求上传和自动重定向。两者都是子项，不能再加到总时间上。图片 `bodyMs` 含文件打开、写入、刷新和关闭的 `fileIoMs`。首块等待、最大块间隔和末块至结束均为客户端观测值，可能包含调度和文件背压。HTTP/2 流与 HTTP/1.1 响应体共用字节进展看门狗，主动中止在连接诊断中标 `stallTimedOut` 与 `stallTimeoutMs`，所有超时尝试标 `timeoutKind`（连接、响应头、首块、正文停顿、低速、整体）。`error` 记录稳定错误分类而非 `runtimeType`；响应头到达后即记录状态码与响应头，正文阶段失败时仍保留。各次只保留聚合统计，不保存分块样本。连接字段及缺省规则见[论坛传输契约](forum.md#http-连接计时)。

[配图重试对照](../../apps/dejavu/lib/core/debug/image_trace.dart)的 `totalReceivedBytes` 含所有尝试实际收到的图片字节，顶层 `receivedBytes` 仍表示最后一次。两次都有可用证据时才提供 `samePeerOnRetry`、`sameStrongEtagOnRetry` 和 `sameCdnPopOnRetry`。后者仅比较两次响应报告的机房代码，与匿名对端地址独立。论坛记录位置为 `transport.response.cdn`，配图为 `attempts[].response.cdn`，见 [Cloudflare 响应头](forum.md#cloudflare-响应头)。比较强 ETag 时只在内存中使用临时摘要，不导出原值或摘要。共享字段见[重试与停顿证据](forum.md#http-抓包的重试与停顿证据)。[图片回归](../../apps/dejavu/test/image_trace_test.dart)

**方案 B 极净锚定浮卡反馈（[quick_feedback_popover.dart](../../apps/dejavu/lib/features/feedback/quick_feedback_popover.dart)、[content_ir_skeleton.dart](../../apps/dejavu/lib/core/debug/content_ir_skeleton.dart)）**：不占读帖页顶栏位置，统一收口于崩溃恢复卡、单楼隔离条、楼层右键/长按「反馈本楼问题」、冷启动恢复条、「我的 → 应用与账号 → 反馈问题」及命令面板 `Ctrl+K`；桌面端优先以 `344px` 透明遮罩锚定 Popover 呈现、移动端以低遮罩超轻量底抽屉呈现，提供症状单选胶囊、可选一句话说明、可切换 `IR骨架:开/关`（仅保留节点类型/域名/标点边界特征，零正文与密钥泄露）、可折叠所见即所得脱敏预览以及「一键复制诊断 / JSON」双出口。[回归测试](../../apps/dejavu/test/feedback_recovery_test.dart)
[实时 HUD](../../apps/dejavu/lib/core/debug/debug_hud_overlay.dart) 由应用根层持有同一实例，在可见调试模式和持久化 HUD 开关同时生效时叠于工作台与移动阅读页，胶囊采用磨砂半透明表面、微点拖拽握把、光晕状态灯、HTTP/AI 实时指标、平滑边缘吸附，展开态内嵌紧凑耗时瀑布图与录制快捷开关。紧凑端默认安全区右上，宽屏默认右下，拖动可吸附两侧。列表与帖子往返期间，胶囊保持挂载和拖动后的吸附位置。弹窗与画廊覆盖 HUD，退场完成后恢复显示。Android 系统返回和桌面 Esc 先收起展开的 HUD，再处理底层设置子页、阅读器或 AI 侧栏。[跨路由位置与系统返回回归](../../apps/dejavu/test/settings_test.dart) · [快捷键回归](../../apps/dejavu/test/keyboard_shortcuts_test.dart)

- [阅读偏好](../../apps/dejavu/lib/core/settings_state.dart)用本机 SharedPreferences 保存 `resumeReadingPosition`，缺少此键的旧配置默认开启。[threadTitleLocator](../../apps/dejavu/lib/core/providers.dart)统一选择版块与足迹标题的落点。[偏好重载回归](../../apps/dejavu/test/settings_test.dart)
- [登录页](../../apps/dejavu/lib/features/auth/login_page.dart)的安全提问入口在窄屏大字号下随可用宽度换行，整行可点开；展开后自动读取登录页安全提问选项，通过自适应选择面板按真实问题名称选择，选中后才显示答案输入框，读取失败提供原地重试。遇到 Cloudflare 质询时展示质询卡片，提供「在应用内完成验证」（Android 系统 WebView / Linux WebKitGTK，同 UA、同源限制，仅回写 Cloudflare Cookie）与「在系统浏览器打开」及「重试」；遇到 Discuz 登录图形验证码时仅提供「重试」并提示冷却后自动消失，不自动绕过。[回归](../../apps/dejavu/test/login_page_test.dart)

- [外观偏好](../../apps/dejavu/lib/core/settings_state.dart)按枚举名保存七档 `readingRhythm`，兼容原有 compact、standard、airy 三个值，缺失、类型错误或无法识别时回退标准节奏。`dimImagesInDarkMode` 默认开启。[应用根主题](../../apps/dejavu/lib/core/app.dart)将阅读节奏传给明暗两套主题。[偏好回归](../../apps/dejavu/test/settings_test.dart)

- [模型配置](../../apps/dejavu/lib/core/settings_state.dart)优先读取本机已保存的 `maxOutputTokens`，缺少该偏好时默认 3200 Token。可设置 200–4000，并按所选上下文窗口为输入保留至少 512 Token 及 10% 安全余量；读取历史配置时校正越界值。AI 设置页随「保存配置」写入该偏好，下一次请求生效。[输入预算](../../packages/ai_core/lib/src/token_estimator.dart) · [设置回归](../../apps/dejavu/test/settings_test.dart)

## 图片与流量

- [组合根](../../apps/dejavu/lib/core/providers.dart)在首帧光栅化后启动 SQLite 配图索引核对，提前请求可以触发同一次读取（就绪门控见 [应用侧配图缓存](storage.md#应用侧配图缓存)），延迟启动容量扫描，并在应用生命周期内共用图片下载、网络监测和保存服务。返回前台复核网络状态。Wi-Fi 与 Ethernet 都允许默认的自动升级，移动数据下保留手动「加载原图」、查看画廊与保存入口。
- [图片偏好](../../apps/dejavu/lib/core/settings_state.dart)在 SharedPreferences 按枚举名存储。缺失或无效值回退「仅 Wi-Fi 或有线」。「外观与阅读排印 → 图片与流量」提供关闭、仅 Wi-Fi 或有线、始终开启三个选项，并实时说明流量行为。
- 图片传输沿用 Discuz 桌面 UA。同源请求使用当前会话与 Referer，4D4Y 图片子域使用自身来源作为 Referer。跨源跳转重新判断凭据适用范围。
- [保存服务](../../apps/dejavu/lib/core/image_save_service.dart)等待原图通过格式完整性与首帧解码校验，按 Magic Bytes 确定扩展名并制备临时原图副本。如果系统在制备副本前回收了缓存文件，保存会重新等待同一 URL 的原图请求，再从新文件制备副本。Android 用 Gal 写入 Dejavu 相册，存储权限声明限 API 29 及以下，旧系统保存到相册时由 Gal 处理系统授权。Linux 用原生 GTK 保存对话框，取消后静默返回。正文和画廊的成功提示首行显示实际文件名，下一行显示目录，「复制路径」涵盖两者。Linux 使用用户选定的绝对路径。Android 在 Gal 写入前后比较 Dejavu 相册的匹配项，读取系统落盘的名称及重名后缀。API 30 及以上使用应用自己创建的 MediaStore 条目，API 26–29 使用 Gal 写入的公共相册目录。位置核对失败时保留成功提示和相册目录。保存失败显示轻量反馈。


- [附件服务](../../apps/dejavu/lib/core/forum_attachment_service.dart)在组合根共用 Discuz Cookie 读取回调，仅对同源附件端点发送凭据与桌面 UA。GBK 错误页使用 PageGuard，确认登录过期时复用全局会话失效事件。Linux 每次传输独占目标目录中的暂存文件并在退出时清理本次文件。重新下载失败时保留上一份已保存的位置。Android API 29 起用 MediaStore 下载集合与待提交状态原子发布，旧系统使用限于 Dejavu 下载子目录的 FileProvider 提供临时读权限。

[目录恢复](../../apps/dejavu/lib/core/board_directory.dart)按站点保存已发现的父子关系和名称。命令面板枚举根版，数字键 1/2 打开目录中的前两项。[登录恢复](../../apps/dejavu/lib/features/auth/login_page.dart)优先使用默认版的首页缓存，其次进入本站已有首页缓存的版块。子版恢复所属根版和子版选择。

## 收藏工作台入口与快捷键

- 保持顶层 3 Tab（`版块 / 情报 / 我的`）克制架构，在 [providers.dart](../../apps/dejavu/lib/core/providers.dart) 新增 `MeWorkspaceSection.collections`、`collectionsStoreProvider`、`favoriteThreadIdsProvider`、`collectionCountsProvider`、`collectionsLaunchIntentProvider` 与 `collectionsKeyboardHandleProvider`。
- [我的档案](../../apps/dejavu/lib/features/settings/settings_page.dart)在 Compact 窄屏（`< 840px`）的身份卡正下方、热力图上方放置「收藏 / 足迹」成对高频资产卡（首屏 1 步直达，进二级页自动隐藏底栏并接入预测性返回）；宽屏（`>= 840px`）置于左侧工作台导航第 2–3 项并接入关键词搜索与 [命令面板](../../apps/dejavu/lib/features/command_palette/command_palette_dialog.dart)「打开收藏与读书笔记」「打开本地草稿箱」（通过 `footprintLaunchIntentProvider` 直达「足迹 → 本地草稿」）。
- [全局快捷键](../../apps/dejavu/lib/core/keyboard_shortcuts.dart)在收藏页与足迹页接入 `Esc` 逐层退出（批注编辑 → 搜索失焦 → 清空搜索 → 返回）；[退出登录](../../apps/dejavu/lib/features/settings/settings_subpages.dart)同步清理远端收藏镜像避免串号。[回归测试](../../apps/dejavu/test/collections_test.dart)

## 发帖/回帖快捷键、命令面板与本地草稿集成

- [组合根](../../apps/dejavu/lib/core/providers.dart) 注入 `composeDraftStoreProvider`、`composeImageProcessorProvider`、`composeDraftCountProvider` 与 `draftThreadIdsProvider`，并在 [退出登录](../../apps/dejavu/lib/features/settings/settings_subpages.dart) 清理未提交草稿的远端 `aid`/`uploadHash` 防串号。
- [全局快捷键](../../apps/dejavu/lib/core/keyboard_shortcuts.dart) 新增 `Shift+R` 打开快速回复底坞、`Shift+N` 在当前版块发布新主题，并将书写坞收起接入 `Esc` 逐层退出链（编辑器内支持 `Ctrl/Cmd+Enter` 发送与 `Ctrl/Cmd+B/I/K/E` 格式化）；[命令面板](../../apps/dejavu/lib/features/command_palette/command_palette_dialog.dart) 与 [快捷键速查](../../apps/dejavu/lib/features/command_palette/shortcuts_cheatsheet_dialog.dart) 同步增加「打开本地草稿箱」「在当前版块发布新主题」「打开当前主题快速回复」。[回归测试](../../apps/dejavu/test/compose_test.dart)

## 方案 A1 + 微方案 A3 三轨统一搜索入口与快捷键

- 保持顶层 3 Tab（`版块 / 情报 / 我的`）克制架构：移动端各一级顶栏（版块、AI 情报、我的档案）右上角固定放置 `EditorialSearchAnchorButton`（`32×32` `🔍`）直达 [UnifiedSearchSurface](../../apps/dejavu/lib/features/search/unified_search_sheet.dart)（其中版块顶栏操作胶囊组在窄屏与大字号下自适应横向滚动，确保右上角 `🔍` 永不被挤出）；桌面端 `40px` 标题栏（[window_chrome.dart](../../apps/dejavu/lib/core/window_chrome.dart)）居中并置「搜索正文、笔记、足迹与 4D4Y… (`Ctrl+Shift+F`)」与独立「指令 (`Ctrl+K`)」双胶囊，在 `800px` 窄窗自动隐藏次级文字/键帽徽标保证零挤压溢出，互不干扰原有命令面板心智。
- **三轨顺序与微方案 A3（零双框）**：固定轨道顺序为 **`本地即时`（左）｜ `AI 搜索`（中）｜ `4D4Y 论坛`（右）**，`Tab` 键按 `local → ai → remote → local` 循环；桌面端严格保持 `740px` 居中精装浮层，移动端保持全屏出版级路由。切至 `本地即时` 或 `4D4Y 论坛` 时顶部显示单行关键词搜索框；切至 `AI 搜索`（[ai_search_track_view.dart](../../apps/dejavu/lib/features/search/ai_search_track_view.dart)）时顶部收拢为紧凑会话顶栏（底边 `2px EditorialAiHairline`，含「新搜索」按钮），全部首问与多轮追问统一在底部双行自增长输入坞（装配 M1 `AiEffortSplitSendButton`）完成，并自动将前两轨非空词预填进底坞。次栏左置出版级自定义勾选胶囊「含 4D4Y 全站搜索」（`AppSettings.aiSearchIncludeRemote`，默认 `false` 仅本地零远端请求，持久化记住上次偏好；严格遵循全局联网设置单一真相源，不新增独立联网按钮），右置 `来源 (N)` 抽屉开关（复用 `IntelligenceSourcesDrawer`，自动区分「正文已引用」与可折叠「检索过程收录」，多来源时提供即时筛选，桌面为右侧 276px 抽屉、移动端为自适应底抽屉）与 `历史 (N)`（零迁移复用 `LivingArtifactKind.adHocQa`）。结果区提供无框 `EditorialLiveStepLedger`、`DockedEvidenceBar`、纯本地一键「勾选全站补充查证 →」及 3 条一行一问追问；前两轨底部/空态桥接直达 `AI 搜索`，接入 `AiTaskOrchestrator` 支持按 `Esc`（严格逐层收起：浮层 → 来源抽屉 → 证据坞 → 弹窗）或跳帖后后台续跑并由印记胶囊重开定位。
- [全局快捷键](../../apps/dejavu/lib/core/keyboard_shortcuts.dart) 接入 `Ctrl+Shift+F`（全路由生效）与非输入态 `/` 唤起统一三轨搜索，`Ctrl+F` 在帖子正文 / 收藏 / 足迹页优先展开按需页内查找条（其余场景回退统一搜索），并将输入失焦、证据坞与查找条收起严格纳入 `Esc` 逐层退出链；搜索输入框按回车在 `本地即时` 仅立即检索并收起输入焦点、在 `4D4Y 论坛` 发起远端检索，均不直接跳转帖子或链接（桌面端在失焦并按 `↑↓` 显式选中本地命中后方可按 `Enter` 打开选中项）；移动端全屏搜索页在跳转帖子（本地命中 / 远端结果 / AI 来源 / 粘贴链接）后保留搜索路由于栈中，返回即回到原搜索页与结果状态（底层隐藏路由不拦截上层 `Esc`，AI 任务路由识别同步覆盖搜索栈上的帖子页）。[providers.dart](../../apps/dejavu/lib/core/providers.dart) 装配 `unifiedLocalSearchStoreProvider` 与 `globalSearchLauncherProvider`（支持 `startInAi`、`initialIncludeRemote`、`initialAiArtifactId`）。[回归测试](../../apps/dejavu/test/unified_search_test.dart)
- [组合根](../../apps/dejavu/lib/core/providers.dart)为本站 OCR 档案和全局搜索提供相同数据库。检索直接读取数据库，不遍历文件。全局本地检索的「全部」「正文」包含图片文字，点击命中定位原帖并以社区原声色高亮。[ReadingThumbnail](../../apps/dejavu/lib/features/reader/image_reading_widgets.dart) 通过 [ForumImageStore.previewByKey](../../apps/dejavu/lib/core/forum_image_store.dart) 优先展示缓存原图，缺图时尝试本次运行已登记的缩略图。两者都不可用时显示图片图标，不追加网络请求。

- 「本地即时」的分类条右侧固定「精确 | 相似」开关，默认精确。桌面可用 `Alt+S` 切换，底栏有提示。零命中预览、相似排序与各状态见[语义搜索](semantic-search.md#搜索与界面)。以帖搜帖时模式固定为相似，不提示 `Alt+S`，由 `GlobalSearchLauncher.openSimilar` 打开，见[找相似](semantic-search.md#找相似)。

## 全站站内链接路由、AI 面板拦截与搜索/命令面板粘贴直达

- [app.dart](../../apps/dejavu/lib/core/app.dart)、[providers.dart](../../apps/dejavu/lib/core/providers.dart) 与 [keyboard_shortcuts.dart](../../apps/dejavu/lib/core/keyboard_shortcuts.dart) 装配 `readerHistoryStackProvider`、`forumLinkNavigationHandleProvider` 与 `Alt+←` 桌面跨帖返回快捷键（严格限定阅读 Tab 活跃且无弹窗/浮层时生效，同步收录于 `?` 快捷键速查）；版块链接跳转自动清理顶部浮层与非 GoRouter 推栈页返回首页。
- [AiEditorialMarkdownView](../../apps/dejavu/lib/features/ai_studio/markdown_editorial_view.dart)、[ThreadSummaryPanel](../../apps/dejavu/lib/features/ai_studio/thread_summary_panel.dart) 与 [IntelligenceHubPage](../../apps/dejavu/lib/features/ai_studio/intelligence_hub_page.dart) 统一将站内链接接入 C1 速览（含统一 `¶` /「应用内速览」标识与桌面返回栈接入），外站链接保持浏览器打开。
- [UnifiedSearchSurface](../../apps/dejavu/lib/features/search/unified_search_sheet.dart) 与 [CommandPaletteDialog](../../apps/dejavu/lib/features/command_palette/command_palette_dialog.dart) 实时识别粘贴的 4D4Y / 旧 Hi-PDA 链接（含分享文本内嵌 URL）并置顶直达卡片（窄屏/大字号自动双行堆叠零溢出）；命令面板支持 `Enter` 直达，统一搜索由用户点击「直达打开」或「速览」按钮触发，移动端跳转帖子后返回仍回到搜索页。[回归测试](../../apps/dejavu/test/forum_link_routing_test.dart)

## 方案 C 版块解耦：全局订阅偏好、动态快捷键、命令面板与隐藏版块 C1 速览安全网

- **全局版块订阅单一真相源（[settings_state.dart](../../apps/dejavu/lib/core/settings_state.dart)、[providers.dart](../../apps/dejavu/lib/core/providers.dart)）**：`AppSettings.enabledRootBoardsBySite` 按站点持久化有序启用根版列表（缺省或有效选择为空时按站点预设恢复，4D4Y 只启用 Discovery，仍可手动启用 Buy & Sell，`resolveVisibleRootBoards` 强制去重、校验与至少保留 1 个根版不变量）；`setBoardEnabled` 阻止关闭最后一个启用版块并返回 `false`，`reorderEnabledBoards` 决定冷启动默认首版。派生 `visibleRootBoardsProvider`、`visibleRootBoardIdsProvider`、`isBoardVisibleProvider` 与 `tradeExtensionEffectiveProvider`（隐藏交易版时交易扩展自动休眠但不覆写用户原有偏好，重新启用即无损恢复）；当前活跃版块被隐藏时自动切换至新首位可见版块。
- **启动恢复、快捷键与命令面板（[login_page.dart](../../apps/dejavu/lib/features/auth/login_page.dart)、[keyboard_shortcuts.dart](../../apps/dejavu/lib/core/keyboard_shortcuts.dart)、[command_palette_dialog.dart](../../apps/dejavu/lib/features/command_palette/command_palette_dialog.dart)）**：`ForumRepository.cachedEntryBoard` 支持 `allowedRootIds` 限定仅恢复可见根版首页缓存；数字键 `1/2` 按 `visibleRootBoardsProvider` 动态映射（仅 1 版时 `2` 静默无操作）；[BoardVisibilityManager](../../apps/dejavu/lib/core/board_visibility_sheet.dart) 接入全局 `Esc` 优先关闭注册表并在 Popover 开启期间屏蔽底层单键快捷键；命令面板仅列出可见版块导航，新增「管理可见版块与默认首版」并在末尾为已隐藏版块提供一键「重新启用 `<Board>`（已隐藏）」。
- **隐藏版块站内链接 C1 速览安全网（[forum_link_router.dart](../../apps/dejavu/lib/core/forum_link_router.dart)、[thread_peek_sheet.dart](../../apps/dejavu/lib/features/reader/thread_peek_sheet.dart)）**：打开属于已隐藏版块的主题链接时绝不报错、不死链、不静默改写订阅，自动落入 C1 速览抽屉并在顶栏下方渲染 `softTint(semanticWarning)` 提示条（「来自已隐藏版块「…」· 临时查看」）与「重新启用」即时恢复按钮；指向已隐藏版块本身的 `BoardLinkTarget` 弹出自适应确认抽屉提供「临时启用并前往 / 取消」。

## 移动端横屏与平板自适应外壳（方案 B）

- **非桌面去桌面窗控**：`AdaptiveWorkspaceShell` 由 `DejavuLayoutProfile` 驱动 5 态工作台（`compact` / `touchDual` / `touchExpanded` / `desktopMedium` / `desktopExpanded`）；仅桌面端（`showDesktopTitleBar`）挂载 `DejavuDesktopTitleBar`，手机横屏与平板一律使用 `SafeArea` 保护的 `52px` 左侧触控微轨（`版块 / 情报 / 搜索 / 我的`，热区 `≥ 44×44dp`，背景延展至挖孔下方），待机封面 `IdleEditorialCover` 隐藏键鼠提示行并收紧矮屏留白。
- **一键全幅专注态**：手机横屏双栏左列占 `(availW * 0.37).clamp(256, 320)` + `1px` 发丝线分隔，阅读器顶栏左侧提供 `全幅 ⇄ 分栏` 切换（`readerFocusExpandedProvider`），通过 `ClipRect` + `OverflowBox` 平滑折叠左列并保持 `_workspaceFeedNav` 状态与零溢出，全幅居中呈现 `680px` 黄金测度。
- **竖↔横双向旋转同步**：非桌面端跨 `usesMasterDetail` 边沿时通过 `addPostFrameCallback` + 防重入守卫执行单次同步：竖→横通过 `ActiveReadFlusher.snapshotActiveSelection()` 捕获实时可见楼层写入 `selectedThreadProvider` 并回退至工作台；横→竖自动复位 `readerFocusExpandedProvider` / `aiSidePaneOpenProvider` 并携带实时楼层推入 `/thread/:id`（桌面缩放保持原有零自动推栈行为）。
- **横屏对称双栏登录页**：`LoginPage` 在 `isShortViewport && maxWidth >= 640` 时自动切为 `680px` 居中左右对称双栏（左 44% 品牌与安全摘要 / 右 56% 紧凑登录卡），`393dp` 高屏内一屏完整显示用户名、密码与登录按钮且兼容软键盘滚动。

[站内链接路由](../../apps/dejavu/lib/core/forum_link_router.dart) 将工作室引用的 `targetFloor` 转交速览核对楼号。工作室与 AI 搜索共享 [citationFloorExcerptProvider](../../apps/dejavu/lib/core/providers.dart)，按帖子和楼层自动释放本地摘录。定位跨帖图证时沿用原 PID，追问携带一次性图片焦点。

## 主模型读图

[组合根](../../apps/dejavu/lib/core/providers.dart) 装配图键订阅，[AppSettingsController](../../apps/dejavu/lib/core/settings_state.dart) 以标准端点和模型键保存仅文本到期时间。[任务路由](../../apps/dejavu/lib/core/app.dart) 返回图所在楼层。图片追问使用一次性的 AiStudioLaunchIntent.forImage 传递图键和图号，工作室消费后仅保留面板内焦点，退出后普通楼层解读不会继承图片焦点。AI 搜索带图进入桌面追问时保留原启动意图。本地图证点击后关闭搜索并定位原楼，其他移动搜索结果沿用返回搜索页的导航策略。见 [搜索与聚焦回归](../../apps/dejavu/test/unified_search_test.dart)。[加载桥](../../apps/dejavu/lib/core/ai_image_loader_bridge.dart) 复用 ForumImageStore，高清要求原图，缺图沿用站点凭据规则并检查重定向。取消时只中止无人共享的下载。后台解码首帧、矫正方向，low、auto、high 的长边和像素上限依次为 768/589824、1024/1048576、1568/2097152。重建纯 RGB 像素并按质量 84 编码 JPEG，原始元数据不出端。见 [缩放、EXIF、AVIF 回归](../../apps/dejavu/test/forum_image_store_test.dart)。

[读图桥](../../apps/dejavu/lib/core/ai_image_loader_bridge.dart) 获取原图失败时传递固定分类或 HTTP 状态码，包含超时、连接中断、安全校验、文件读写和格式错误。诊断不携带原始异常、URL、签名、响应体或凭据。重试与共享取消见[配图缓存](cache.md#原图与识别结果)。

## 列表速览开关与取消

[AppSettingsController](../../apps/dejavu/lib/core/settings_state.dart) 将 `feedGistEnabled` 存入 `dejavu_feed_gist_enabled`，缺省关闭。[快捷键](../../apps/dejavu/lib/core/keyboard_shortcuts.dart) 仅在工作台版块 Tab 无输入焦点、无覆盖弹窗时用单键 `V` 切换。`gg` 与 `Shift+G` 继续由阅读器处理。`Esc` 在弹窗、失焦及编辑层之后，先收起当前 Feed 窥视，再处理 AI 侧栏及退回列表。[命令面板](../../apps/dejavu/lib/features/command_palette/command_palette_dialog.dart) 和 [速查表](../../apps/dejavu/lib/features/command_palette/shortcuts_cheatsheet_dialog.dart) 同步登记。[快捷键回归](../../apps/dejavu/test/keyboard_shortcuts_test.dart)

[providers.dart](../../apps/dejavu/lib/core/providers.dart) 通过 [FeedGistController](../../apps/dejavu/lib/core/feed_gist_controller.dart) 装配存储、仅本地回填、按需服务与任务状态。每帖使用同一个实现 `ForumCancellation` 的 `LlmCancelToken` 抓取和生成。单帖停止只影响本帖，批量停止同时传递给两个工作任务。速览在创建客户端之前拦截空白 API Key。模型未配置、认证或预算错误由列表提示，提供直达 AI 连接或预算设置的操作。批量的范围固定为发起时所在的版块、子版和排序，关闭速览或切换版块、子版、排序、主标签时停止该批次，避免按钮消失后继续消耗 Token。[开关取消测试](../../apps/dejavu/test/feed_gist_cases.dart) · [双端走查](../../apps/dejavu/integration_test/feed_gist_walkthrough_test.dart)

## 原位解读与追问衔接

[依赖注入](../../apps/dejavu/lib/core/providers.dart) 以功能区分速览和划词的模型客户端，二者共用预算和配置逻辑。[路由](../../apps/dejavu/lib/core/app.dart) 打开桌面追问时保留已有选区问题，移动侧由 AI 底抽屉消费相同意图。[Esc](../../apps/dejavu/lib/core/keyboard_shortcuts.dart) 优先取消正在聚焦的批注编辑。[回归](../../apps/dejavu/test/highlights_and_export_test.dart)

[全局 AI 任务编排](../../apps/dejavu/lib/core/ai_task_orchestrator.dart) 在日报任务运行期持有简报或回顾的结构化快照及活跃板块。切换页面继续运行，终止时统一清空，不将预览写入中断恢复草稿。交互见 [日报渐进排版](ai-studio.md#日报渐进排版与停止恢复) 和 [工作台回归](../../apps/dejavu/test/daily_catchup_hub_test.dart)。

[AI 任务编排器](../../apps/dejavu/lib/core/ai_task_orchestrator.dart) 按运行实例校验所有托管任务的阶段、步骤、流式文本、日报预览和完成结果。停止后可用同一任务键立即重试。旧实例晚到的异常或取消信号不能结束替代任务。[快速重试回归](../../apps/dejavu/test/ai_task_lifecycle_test.dart) 在第一稿出字时立即停止并启动第二稿，核对预览和最终保存的内容。

[任务编排器](../../apps/dejavu/lib/core/ai_task_orchestrator.dart) 在首次进入后台时创建回前台信号，重复隐藏和暂停共享同一个信号。回前台时先唤醒等待中的日报，再撤下后台服务。[ForumResearchAgent](../../packages/ai_core/lib/src/forum_research_agent.dart) 仅在日报模型连续断流后按需获取信号。正常生成在后台继续。通知栏停止沿用任务取消令牌，解锁后不会重发已取消的请求。[生命周期测试](../../apps/dejavu/test/ai_task_lifecycle_test.dart)

## 书写坞快捷键与会话生命周期

[组合根](../../apps/dejavu/lib/core/providers.dart) 按功能提供带预算和提示词工坊的请求，判重继承全局推理深度，书写助手默认极速，按当前书写坞选择的档位发送请求。[书写坞](../../apps/dejavu/lib/features/compose/editorial_composer.dart) 在桌面用 Ctrl+J 切换并聚焦校样，Esc 先收起校样并停止在途判重，再交给[阅读器](../../apps/dejavu/lib/features/reader/thread_reader_pane.dart) 或弹窗处理。关闭、最小化、切换草稿、提交或卸载取消当前请求。两项即时辅助都不进入后台任务队列。[快捷键、取消及草稿回归](../../apps/dejavu/test/compose_test.dart)

私信与回帖共用 [ComposerAiDrawer](../../apps/dejavu/lib/features/compose/composer_ai_drawer.dart) 的快捷键与焦点逻辑。桌面点击「净稿」或「校样」后焦点回到指令框。Enter 发送有内容的指令，Shift+Enter 换行，输入法组字时不抢 Enter。空指令时 Enter 可采纳已核验的纠错。移动端打开校样或运行判重时焦点移到书写坞内的非输入区域，释放键盘占用的空间并保留正文选区。

[ThreadSelection](../../apps/dejavu/lib/core/providers.dart)默认 feed。readOrigin 与 readTopic 跟随完整阅读、切帖前保存、历史与旋屏快照，returnToDaily 只控制返回。[日报回归](../../apps/dejavu/test/daily_catchup_hub_test.dart)

## AI 模型价格偏好

[AppSettingsController](../../apps/dejavu/lib/core/settings_state.dart) 以 SharedPreferences 保存 budgetGuardrailMode、dailyCostLimit、monthlyCostLimit 和 modelPricingOverrides。[组合根](../../apps/dejavu/lib/core/providers.dart)在启动时通过 [AiRuntimeStore](../../packages/forum_store/lib/src/ai_runtime_store.dart) 读取本站 SQLite 中断草稿。[入口](../../apps/dejavu/lib/main.dart)把应用支持目录路径传给设置控制器。启动仅恢复已保存单价及供界面显示的同步日期（`priceCatalogDates`），不打开公共 JSON。价格键为去凭证、去查询参数、统一大小写和尾斜杠后的端点与模型。endpointPricing 保留锁定项下的端点报价。首次迁移绑定已有全局 USD 价格至当时模型，旧字段仍可读写，legacyPricingUntilMs 避免新模型沿用旧全局价。模型切换时仅在缺少已有报价且非本地免费端点时查离线目录，命中后先存单价再发布新配置。

[AppSettings](../../apps/dejavu/lib/core/settings_state.dart) 在没有显式护栏方式时默认按金额。本地免费端点和曾自定义日或月 Token 限额的旧配置沿用 Token。旧连接保存时也会写入 300,000 / 5,000,000 的默认值，这组值本身不视为手动选择。未设置月金额时，随激活模型取最高档（USD 15、CNY 80），未设单价时暂用 USD 预设且不阻断。默认每日不限。修改日限额或保存连接不会写入默认月金额，显式月限额含 0 在重启后保留。

[依赖注入](../../apps/dejavu/lib/core/providers.dart) 提供按需价格目录客户端，快捷请求随价格及预算配置更新。[键盘层](../../apps/dejavu/lib/core/keyboard_shortcuts.dart) 优先关闭模型浮层，输入失焦后再退出当前路由的单价和预算编辑区。[设置回归](../../apps/dejavu/test/settings_test.dart)


[价格目录任务](../../apps/dejavu/lib/features/settings/model_price_panel.dart)透传同一取消令牌和真实阶段回调，直到[目录文件](../../apps/dejavu/lib/core/model_price_catalog_file.dart)替换前。设置控制器串行处理刷新、切换模型和编辑单价，保存或替换失败时尝试恢复旧单价。目录与单价处于不同存储，崩溃后以已保存的单价计费。镜像同时保留 snapshotAtMs 表示上游生成时间。镜像与主源共用本地价目表和锁定优先级。

## 我的 · 提醒与私信

[导航栏](../../apps/dejavu/lib/core/adaptive_shell.dart) 的「我的」与「情报」共用 6dp 状态点和各档定位。私信点固定为社区强调色，无呼吸动效。三端壳层（Compact 悬浮胶囊底栏、Touch 侧栏、Desktop Icon Rail）的「我的」按钮在 [DeviceGuide](../../apps/dejavu/lib/core/device_guide.dart) 还有未介绍的端侧能力（图片识字或语义搜索）时呈现 `accentAi` 引导点：若同时存在社区未读提醒，优先仅显示 `accentPrimary` 社区圆点；否则显示 `accentAi` 引导圆点；同时存在应用更新 `↑` 徽章时圆点按既有规则自动移至左上角互不遮挡。Compact 未选中态「我的」叠加极轻 `accentAiBorder` 细描边（选中后不叠加），Desktop Rail 的 tooltip 附注「· 可开启端侧智能」。引导卡展示后三端圆点立即消除。[设置](../../apps/dejavu/lib/features/settings/settings_page.dart) 的「提醒」在「足迹」之前，有未读时显示固定[书脊](../../apps/dejavu/lib/features/settings/reminder_marker.dart)，保留个人空间外链。[提醒页](../../apps/dejavu/lib/features/profile/inbox_page.dart) 分回复与消息两栏，无发送按钮。会话行打开成员档案的消息页，头像打开概览。可用宽度达到 724 时列表与档案并排，较窄时推入会话。桌面 [Esc](../../apps/dejavu/lib/core/keyboard_shortcuts.dart) 优先处理遮罩和焦点，再依次退出会话与提醒。[双端走查](../../apps/dejavu/integration_test/inbox_walkthrough_test.dart) 使用独立内存库与模拟服务。

[回复列表](../../apps/dejavu/lib/features/profile/inbox_page.dart) 按主题合并，以最近提醒日期归组。标题行优先显示未读条数，已读主题淡化计数。右上角筛选独立于消息会话的未读筛选。回复只有一条且无可见预览时，窄屏点行直接进入原帖。其余主题点行切换时间线，窄屏一次只展开一帖，可用宽度 ≥724dp 时保留 302–358dp 主题栏，在右侧查看当前主题。选中或展开不改变未读。点击具体回复用真实 pid 定位并高亮，缺 pid 或点“打开原帖”回到主题首页。隐藏预览时不显示作者、楼号、正文，记录搜索只匹配日期时间。写入历史失败在底栏提示。[本机历史与重试](../../apps/dejavu/test/inbox_controller_test.dart)

[时间线](../../apps/dejavu/lib/features/profile/reply_notices.dart) 有新回复时只预览未读，默认至多两条，14dp 缩放至 18.2dp 及以上时至多一条。已读集中为一行入口。无未读且总数超上限时只预览最新一条。已读记录少于上限时直接展示。只看新回复时隐藏已读入口。

[回复记录](../../apps/dejavu/lib/features/profile/reply_history.dart) 在单栏内覆盖主题列表，双栏内替换右栏。全部、未读、已读按本机数据统计。搜索仅在输入法结束组词后延迟 180ms 执行。即使确认候选前后文字一致，也按组词区间变化触发。支持作者、日期、时间和缓存正文，最新或最早优先，每页 20 条。输入、筛选、排序、翻页和返回不访问论坛，也不确认已读。打开原帖后返回按提醒键重新确定所在页，原未读筛选在本帖确认后改为全部。桌面沿用 Esc 逐层退出，窄屏[系统返回](../../apps/dejavu/lib/features/settings/settings_page.dart)先回提醒，再回我的。切号销毁视图状态。[双端走查](../../apps/dejavu/integration_test/reply_history_walkthrough_test.dart) · [单条 GBK 回放](../../apps/dejavu/test/reply_fixture_test.dart) · [长帖及窄屏测试](../../apps/dejavu/test/reply_notices_test.dart)

[提醒页](../../apps/dejavu/lib/features/profile/inbox_page.dart) 对本机 NEW 条目在左侧距边 6dp 显示 3 × 24 的社区色书脊，语义标为“新回复”，并计入回复标签、我的提醒与侧栏提示。隐藏预览不改变读态。进入原帖并显示正文才将同一主题的现有提醒置为已读。[读态测试](../../apps/dejavu/test/inbox_controller_test.dart)

### 回复记录跨布局与阅读器往返

[设置工作台](../../apps/dejavu/lib/features/settings/settings_page.dart) 以账号对应的 InboxState 标识提醒子树，[提醒页](../../apps/dejavu/lib/features/profile/inbox_page.dart) 以当前记录游标标识历史子树。布局切换保留选中主题、记录筛选、页码、搜索词与滚动位置。桌面从历史打开阅读器后回到“我的”时沿用本机状态。不能因布局切换或阅读器返回而再请求会清除论坛 NEW 的列表。切换账号时沿用不同的状态对象。

[完整应用走查](../../apps/dejavu/integration_test/reply_navigation_test.dart) 在模拟论坛和独立内存库中从“我的”打开 1 未读及 100 已读的主题，校验中文搜索、历史第 2 页、Android 横竖切换、Linux Esc、真实阅读器定位、未读清除和返回时的所在页。全程只访问一次提醒列表。[控件回归](../../apps/dejavu/test/reply_notices_test.dart)另测已读列表在插入最新一行后跨页的目标定位。

## 我的 · 系统消息

[InboxPageView](../../apps/dejavu/lib/features/profile/inbox_page.dart) 将系统消息作为「消息」里的一个会话，不增加标签。账号没有记录且菜单计数为 0 时不出现。未读时置顶，读过后按时间插入会话之间，无法识别时间的会话不参与比较，都比不出时排在末尾。桌面阅读期间保持原位，关闭后才归位。计数并入「消息」标签、「我的」卡片和导航圆点，进页落点沿用原规则。隐藏预览时不显示摘要。

[SystemNoticesPane](../../apps/dejavu/lib/features/profile/system_notices.dart) 在窄屏覆盖列表，桌面使用右栏，沿用系统返回和 Esc。展示后即全部已读，本次打开期间保留新消息标色，跨断点缩放不丢失。被原帖盖住时不取数也不确认已读，返回后若计数有变化再取一次，失败不自动重复。仅“被某人执行某动作”的已知句式缩写成“主题被设置高亮”，其余显示论坛原文。有 tid 才显示主题卡片，打开主题首页。桌面从原帖回到「我的」时恢复该视图，不重发请求。[三档宽度、排序、失败重试与返回回归](../../apps/dejavu/test/system_notices_test.dart) · [完整应用走查](../../apps/dejavu/integration_test/inbox_walkthrough_test.dart)

## 昨日回顾的后续任务

[编排器](../../apps/dejavu/lib/core/ai_task_orchestrator.dart) 先发布已保存的日终回顾并排队清理恢复草稿，再检查自动整理条件。今日追平、往期补生成、仅破茧速览的零 Token 回顾、取消或失败均不发起整理。符合条件时使用独立 `memory_dream` 键、并发槽位、Provider、取消令牌及进度。已有整理或无空闲槽位时跳过。整理异常和停止不修改回顾状态。[任务队列](../../apps/dejavu/lib/features/ai_studio/ai_task_companion_widgets.dart)与[通知导航](../../apps/dejavu/lib/core/app.dart)打开阅读记忆档案。自动整理完成后展示新增、更新条数，手账内可选的记忆提议与此任务独立。中断后可从档案手动整理，队列不重放自动任务。[生命周期回归](../../apps/dejavu/test/ai_task_lifecycle_test.dart)

## 应用更新

[生产入口](../../apps/dejavu/lib/main.dart) 为[工作台路由](../../apps/dejavu/lib/core/app.dart) 启用 [UpdateStartup 和 AppUpdate](../../apps/dejavu/lib/core/app_update/app_update.dart)。进入工作台并完成首帧光栅化后才经 runWhenIdle 执行一次，退出工作台取消尚未执行的空闲任务。先回收 Android 私有 cacheDir/updates/ 中上次留下的 .apk 与 .part，再按默认开启的 appUpdateAutoCheck 与 12 小时冷却静默检查。手动检查立即执行。自动检查失败不打断阅读，不在版块、情报或正文追加提示。

[UpdateService](../../apps/dejavu/lib/core/app_update/update_service.dart) 使用独立 Dio，以 Dejavu/版本号 和 application/vnd.github+json 匿名访问 https://api.github.com/repos/xndcn/dejavu/releases/latest 。不共享论坛凭据。SharedPreferences 保存 appUpdateEtag、appUpdateCachedReleaseJson 与 appUpdateLastCheckedAtMs。仅缓存有效时发送 If-None-Match，304 复用解析结果并刷新时间。[GitHub 的条件请求说明](https://docs.github.com/en/rest/using-the-rest-api/best-practices-for-using-the-rest-api#use-conditional-requests) 只保证正确认证的 304 免计主限额，匿名客户端依靠冷却减少请求。

[版本和资产](../../apps/dejavu/lib/core/app_update/release.dart) 只接受可选 v 前缀的三段数字，过滤 draft 和 prerelease。远端严格更高才进入 available。appUpdateSkippedTag 隐藏该版及更低版本的提醒，手动查看或更高版本恢复。复查已就绪的包时，304 可沿用上次校验，新的 200 仅当资产地址、大小和有效摘要仍匹配时保留。仅靠 SHA256SUMS 的资产不能因两个 digest 都为空而沿用旧结果。文件已被系统回收时恢复下载入口。Linux 只打开或复制发行页。Android 按系统 ABI 有序选择或回退通用包。下载地址仅从固定仓库、合法标签和安全文件名构造，浏览器可随时直达发行页。

downloading 报告实收字节、资产大小及平均速率。取消传递 CancelToken，关闭文件并删除 .part。优先资产 sha256 摘要，缺失时精确匹配同版 SHA256SUMS 的唯一文件名。流结束后先检查接收长度，字节不足时删除临时文件，进入 verifyFailed 并提示「安装包下载不完整」，不显示校验进度或摘要不匹配。长度符合才进入 verifying，在 Isolate.run 流式读取文件，摘要通过才重命名为 .apk。缺少摘要或校验失败进入 verifyFailed 并阻断安装。inspectUpdateCacheBytes 与 clearUpdateCache 只处理专用目录，清理后撤销就绪资格。仅当前台更新页仍可见时继续用户发起的下载并安装，离页完成后保留 ready。

[平台桥](../../apps/dejavu/lib/core/app_update/platform.dart) 通过 io.dejavu.reader/app_update 调用 [AppUpdateChannel](../../apps/dejavu/android/app/src/main/kotlin/io/dejavu/reader/AppUpdateChannel.kt)，由 [MainActivity](../../apps/dejavu/android/app/src/main/kotlin/io/dejavu/reader/MainActivity.kt) 注册与释放。getSupportedAbis 读取设备偏好。canRequestPackageInstalls 未授权进入 permissionRequired，用户调用 openUnknownSourcesSettings 后由 AppLifecycleListener.onResume 复检并续接一次。installApk 接收 filePath 和已核实的 sha256，仅接受私有更新目录中的 APK。工作线程向 PackageInstaller.Session 写入时再次计算实际字节摘要，匹配后才 fsync 和 commit。不匹配时 abandonSession，Dart 撤销就绪资格、删除变动文件并提示重新下载。显式 PendingIntent 指向[非导出接收器](../../apps/dejavu/android/app/src/main/AndroidManifest.xml)，按 sessionId 核对回调。通道注册时读取 Activity 的 RESUMED 状态，此后随 onResume 和 onPause 同步，仅在前台启动系统确认。成功、取消和失败通过原方法结果返回，取消或安装失败保留就绪包。STATUS_FAILURE_CONFLICT 单独返回 conflict，提示核对签名及调试版与正式版的兼容性。

[离线更新回归](../../apps/dejavu/test/app_update_test.dart) · [三主题状态回归](../../apps/dejavu/test/update_panel_test.dart) · [版本发布契约](architecture.md#github-actions-与-android-正式发布)

### 更新双端走查

在 apps/dejavu 运行 [应用更新集成测试](../../apps/dejavu/integration_test/app_update_walkthrough_test.dart)，命令为 `flutter test -d linux integration_test/app_update_walkthrough_test.dart`，Android 将 linux 换为测试设备 ID。使用模拟论坛、内存库和本地 Release 响应，实际经过首帧空闲检查、双标导航、设置、说明、忽略和 304。默认 Android 流程读取真实 ABI，使用模拟安装回调，验证取消、坏包删除、授权、就绪与清理。设置 UPDATE_CAPTURE 为输出目录时保存截图，Android 保存在应用 files/update-shots，Linux 同时检查系统剪贴板。

原生安装走查只在一次性模拟器上显式启用。先构建同应用 ID 和调试签名的高版本目标 APK。用 `flutter build apk --debug --build-name=1.0.0 --build-number=10000 --dart-define=UPDATE_TEST_APK_SHA256=目标包摘要 -t integration_test/app_update_walkthrough_test.dart` 构建测试入口，安装后在首次启动前用 run-as 将目标包放入应用私有 files/staged.apk。测试入口核对预置摘要后，经模拟 HTTP 字节流、真实私有目录和原生通道安装。系统授权返回后首次取消，验证就绪、请求数没有增加，另用变动字节验证原生拒绝。再次确认更新会替换进程，须在系统侧核对目标版本码、首次安装时间及预置的私有数据标记。此路径不使用线上签名密钥。
