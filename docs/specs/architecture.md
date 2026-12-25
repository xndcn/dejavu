# 系统架构与工作区边界

> 状态：当前实现（M0–M5.3）  
> 核对日期：2026-11-27  
> 上游设计：[`docs/architecture.md`](../architecture.md) · 验证报告：[`docs/validation.md`](../validation.md)

## 实现锚点

| 模块 | 源码入口 | 依赖边界 |
|---|---|---|
| 开源许可 | [MIT License](../../LICENSE) | 项目代码采用 MIT，随附字体和第三方组件遵循各自许可证。 |
| Workspace 根配置 | [`pubspec.yaml`](../../pubspec.yaml)、[`analysis_options.yaml`](../../analysis_options.yaml) | 统一 Dart 3.10+ Workspace 与严格 Lint |
| 质量门禁脚本 | [`tool/check.sh`](../../tool/check.sh)、[`tool/check_coverage.dart`](../../tool/check_coverage.dart) | 格式、分析、脱敏校验、全包单测与 80% 覆盖率门槛 |
| [离线弱网回放](forum.md#离线弱网回放) | [应用场景](../../apps/dejavu/test/weak_network_replay_test.dart)、[内存 CDN](../../packages/discuz7_adapter/test/support/replay_cdn.dart)、[HTTP/2 套接字](../../packages/discuz7_adapter/test/support/memory_h2_socket.dart) | 仅测试代码引入模拟环境，使用合成数据与独立临时目录，不访问外网。随应用测试运行，支持按场景输出 JSON。 |
| VFS 回归基准 | [Benchmark CLI](../../tool/bench_vfs_agent.dart)、[题库](../../packages/ai_core/lib/src/vfs/vfs_benchmark.dart) | 独立内存数据库与基准专用合成数据，仅由基准命令加载。[离线验证与模型模式](agent-vfs.md#63-独立的-vfs-benchmark) |
| 真实论坛快照与离线回放 | [显式采集](../../apps/dejavu/tool/capture_forum.dart)、[离线回放](../../tool/replay_forum.dart)、[工具侧组合根](../../apps/dejavu/tool/simulated_forum/simulated_forum.dart)、[App 开发依赖](../../apps/dejavu/pubspec.yaml) | cookie_jar 仅供采集工具读取现有会话，sqlite3 提供独立时钟。私有快照存于仓库外并忽略 `*.snapshot.json.gz`。[随仓库数据](../../tool/fixtures/README.md)由[离线导出程序](../../tool/scrub_forum.py)制作，使用开发依赖 crypto 校验 SHA-256。详见[快照契约](agent-vfs.md#6-真实论坛快照与离线回放) |
| Android 发布打包与符号反混淆 | [`tool/build_android_release.sh`](../../tool/build_android_release.sh)、[`tool/symbolize_report.sh`](../../tool/symbolize_report.sh)、[`build_info.dart`](../../apps/dejavu/lib/core/build_info.dart)、[`apps/dejavu/android/app/build.gradle.kts`](../../apps/dejavu/android/app/build.gradle.kts)、[`proguard-rules.pro`](../../apps/dejavu/android/app/proguard-rules.pro) | 按 ABI 拆分发布 APK（默认 `arm64-v8a` / `armeabi-v7a`）、注入构建指纹（`DEJAVU_APP_VERSION`/`DEJAVU_GIT_SHA`/`DEJAVU_BUILD_TIME`）、Dart 混淆与按 `symbols/v<ver>-<sha>/` 归档符号、一键 `symbolize_report.sh` 反混淆、R8 代码/资源裁剪及 `zh`/`en` 资源限定 |
| Fixture 脱敏校验 | [`tool/scrub_fixture.dart`](../../tool/scrub_fixture.dart)、[`packages/discuz7_adapter/test/fixtures/`](../../packages/discuz7_adapter/test/fixtures/README.md) | 逐项核验已登记的 GBK 脱敏样本、禁止文件及[论坛快照摘要](../../tool/forum_fixture.dart)，拒绝未审核的压缩包 |
| `forum_core` | [`packages/forum_core/lib/forum_core.dart`](../../packages/forum_core/lib/forum_core.dart) | 纯 Dart，零外部依赖 |
| `discuz7_adapter` | [`packages/discuz7_adapter/lib/discuz7_adapter.dart`](../../packages/discuz7_adapter/lib/discuz7_adapter.dart) | 依赖 `forum_core`，以纯 Dart `http2` 实现双端共用的[只读多路复用](forum.md#http-连接计时) |
| `ai_core` | [`packages/ai_core/lib/ai_core.dart`](../../packages/ai_core/lib/ai_core.dart) | 依赖 `forum_core`（不依赖 Drift 或 Flutter） |
| `forum_store` | [`packages/forum_store/lib/forum_store.dart`](../../packages/forum_store/lib/forum_store.dart) | 依赖 `forum_core`、`ai_core`、`drift`、`sqlite3` |
| `dejavu_ui` | [`packages/dejavu_ui/lib/dejavu_ui.dart`](../../packages/dejavu_ui/lib/dejavu_ui.dart) | 依赖 `flutter`、`forui`、`flutter_animate` |
| `linux_secret_store` | [`packages/linux_secret_store/lib/flutter_secure_storage_linux.dart`](../../packages/linux_secret_store/lib/flutter_secure_storage_linux.dart) | 纯 Dart Linux Secret Service (`secret-tool`) 联邦实现，免 `libsecret-1-dev` 编译依赖 |
| `apps/dejavu` | [`apps/dejavu/pubspec.yaml`](../../apps/dejavu/pubspec.yaml) | 组合根，装配所有包，支持 Android + Linux |

[视频分享样本](../../packages/discuz7_adapter/test/fixtures/d-video-shares.html)（20 楼 GBK 节选）在 [脱敏工具](../../tool/scrub_fixture.dart) 登记。该 GBK 样本由多个帖子的局部 DOM 组合，原链接标识和分享尾码均替换，离线测试禁止跟随短链。应用组合根（`apps/dejavu`）通过 `video_player` + `fvp`（libmdk）提供 Android 与 Linux 双端应用内视频与直播流播放；纯 Dart 核心包继续保持零 Flutter 依赖。

YouTube 播放由应用层 [YouTubeVideoSession](../../apps/dejavu/lib/features/reader/youtube_video_session.dart) 承载[官方 IFrame API](https://developers.google.com/youtube/iframe_api_reference)。Android 依赖 `webview_flutter` 和系统 WebView，使用 Hybrid Composition 避免旋屏时沿用旧纹理尺寸。Linux [GTK runner](../../apps/dejavu/linux/runner/youtube_player.cc) 在用户点播后动态加载 WebKitGTK 4.1 或 4.0，需要系统 GStreamer 解码支持。构建不依赖 WebKit 开发包，缺少运行库时保留原站入口。

## 约束
- **数据库优先。** 论坛业务记录、索引、元数据、可恢复的任务状态和目录缓存优先通过 `forum_store` 写入 SQLite。需要单独存文件时，须在动手前说明原因、路径和清理策略，并取得开发者明确确认。结构化载荷可以使用表内 JSON 列。具体边界见[存储规范](storage.md#持久化边界)。
- 纯 Dart 核心包（`forum_core`、`discuz7_adapter`、`ai_core`、`forum_store`）禁止依赖 `package:flutter`。
- 仓库 [`.gitignore`](../../.gitignore) 严格忽略签名密钥、口令文件、age 私钥、Dart 符号、 `research/`、`*.secret`、`*.key`、`*.cookies` 与 `.env*`，防止敏感凭据和未脱敏样本入库。

调试传输层和存储检查器继续使用纯 Dart。论坛与应用配图复用 [discuz7_adapter 的连接计时](forum.md#http-连接计时)，独立管理 Dio 和凭据，连接统计仅在内存聚合。系统默认网络变更由应用层监听，Android 通过原生回调，Linux 通过已有纯 Dart dbus 包订阅 NetworkManager 信号，适配器不依赖平台插件。凭证清洗和 UTF-8 预览上限共用 [DiagnosticText](../../packages/forum_core/lib/src/diagnostic_text.dart)。Talker 仅由[应用组合根](../../apps/dejavu/lib/core/debug/debug_hub.dart)使用，记录默认保存在有界内存中。[脱敏回归](../../packages/forum_core/test/diagnostic_text_test.dart)


AVIF 解码由应用的 [ForumAvifFileImage](../../apps/dejavu/lib/core/forum_avif.dart) 和 [AiImageLoaderBridge](../../apps/dejavu/lib/core/ai_image_loader_bridge.dart) 共享首帧解码实现。[工作区配置](../../pubspec.yaml)选择 libavif/dav1d 的仅解码原生资产。纯 Dart 领域包继续仅处理图片 IR。

[站点配置](../../packages/forum_core/lib/src/site_boards.dart)提供离线目录、扩展绑定、默认摘要视角与 AI 选材范围。[应用组合根](../../apps/dejavu/lib/core/providers.dart)把已安装的编译期扩展注册到 [BoardIntelligence](../../packages/ai_core/lib/src/board_intelligence.dart)。站点归属和用户的开关共同决定扩展是否生效。

[AI 视角注册](../../packages/ai_core/lib/src/board_intelligence.dart)由组合根传入所有已安装的扩展。扩展开关控制可执行贡献，提示词定义同时服务于有效视角和既存归档标签。

同一站点的浏览、统计和 AI 过滤共用[精确版块范围](../../packages/forum_core/lib/src/board_scope.dart)。站点可显式列出多个 AI 取材 ID。

新增或修改 AI 功能时必须[同步 AI Eval](ai-evals.md#ai-功能变更要求)。Python 依赖仅用于显式实验，Dart 自检随 app 测试自动运行。根开发依赖 http 用于观测生产模型请求的有限参数，enough_convert 用于复核论坛标题的 GBK 兼容性。

调试导出复用应用层的 [4d4y-snapshot-v1 编解码](../../apps/dejavu/lib/core/debug/forum_snapshot/)，原工具文件保持重导出。应用直接依赖工作区已有的 drift 用于本地关联行读取，无 Schema 变更。

[主题新旧判定](../../packages/forum_core/lib/src/thread_activity.dart)由纯 Dart 的 `forum_core` 提供。[列表](feed-reader.md)传入已加载主题的证据，[日报](ai.md)传入窗口与缓存证据。版块范围和查询由调用方决定。

[阅读判定](../../packages/forum_core/lib/src/read_origin.dart)位于纯 Dart 核心，Drift 保留逐日证据，UI 只接收判定和语义色。[迁移](storage.md#schema-v26--日报阅读与撤销)[日报回归](../../apps/dejavu/test/daily_catchup_hub_test.dart)

[按需价格目录](../../packages/ai_core/lib/src/models_dev_pricing_client.dart) 在纯 Dart 包中通过 http、crypto 与 archive 读取受限大小的数据包。[应用侧](../../apps/dejavu/lib/core/model_price_catalog_file.dart)保存精简的公共 JSON，AI 核心预算和用量统计只接收已保存的模型单价。应用的 http 开发依赖用于[双端走查](../../apps/dejavu/integration_test/pricing_catalog_walkthrough_test.dart)注入可控的主源故障。

日报[增量深读](ai-evals.md#增量深读选稿)与多帖短报的合成材料由[评测驱动](../../tool/eval_driver.dart)在内存生成。[程序判分](../../tool/eval_checks.dart)核对实际归档的来源和引楼，独立判定续报对照证据、空头条、首发、破茧及[跨帖专题与误拼](ai-evals.md#跨帖选择专题)。参见[评测说明](ai-evals.md#首发与破茧多帖评测)。

## 提醒与私信样本的审核边界

[GBK 最小节选及顺序](../../packages/discuz7_adapter/test/fixtures/README.md)仅用于离线测试。[scrub_fixture.dart](../../tool/scrub_fixture.dart) 对这组私信样本先校验人工复核后的 SHA-256，再执行 GBK 与残留敏感字段检查。仅无页头的 AJAX 回执 `d-pm-send.xml` 免于 HTML 身份检查。回复提醒按[四次请求顺序](../../packages/discuz7_adapter/test/fixtures/README.md)复用清零首页，替换账号、标题、时间和定位标识，去除资源 URL 和撤销操作。禁止加入真实私信文本、Cookie、原始页面或可用提交凭据。

[私信排版样本说明](../../packages/discuz7_adapter/test/fixtures/README.md)补充新建工具栏与会话排版回读。含回复提醒与系统消息在内共 17 份，均经 [SHA-256 登记](../../tool/scrub_fixture.dart)及 GBK 校验，私信正文的图片及链接替换为保留域 example.invalid，测试不联网。

[Discuz7Adapter](../../packages/discuz7_adapter/lib/src/discuz7_adapter.dart) 的 pm.php 和 notice.php 请求跳过 HTTP 调试跟踪并拒绝直接调试探针。正文不出现在诊断样本或错误提示，[离线回放](../../packages/discuz7_adapter/test/inbox_test.dart) 校验收件人、认证与跟踪边界。

## GitHub Actions 与 Android 正式发布

[CI](../../.github/workflows/ci.yml) 在 PR、推送 main、推送 `v*.*.*` Tag 及手动运行时使用 Flutter 3.50.1 和锁文件执行[全量门禁](../../tool/check.sh)。static、dart、ui 和 app 三个分片并行运行。四个纯 Dart 包行覆盖率各自至少 80%。重复推送同一 PR 会取消旧检查。

只有 Tag 触发签名发版，手动运行也须选择对应 Tag。推送 main 不发布。**仓库 Settings → Environments → android-release 的部署保护规则须放行 `v*.*.*` Tag**。维护者应保护正式版 Tag 的创建权限。先修改并提交 [pubspec](../../apps/dejavu/pubspec.yaml) 的 `version`，再在该提交创建同名 `vX.Y.Z` Tag。[版本脚本](../../tool/android_version.sh) 在构建前拒绝不一致、预发布后缀和越界值。minor、patch 均小于 100，`versionCode = major * 10000 + minor * 100 + patch`，取值 1 至 2100000000。`v1.3.3` 注入 `DEJAVU_BUILD_NUMBER=10303`，不依赖 pubspec 的 +build。普通构建和未注入版本的开发环境也使用 `1.3.3+10303`。发版时同步 pubspec 与 AppBuildInfo 的回退值。[外壳与设置测试样本](../../apps/dejavu/test/support/update_fixture.dart)根据当前版本生成更高的测试版本。

[打包脚本](../../tool/build_android_release.sh) 在本机与 CI 共用同一公式，仅列出本次指定架构的 APK，避免误取增量构建目录中的旧包。[Gradle](../../apps/dejavu/android/gradle.properties) 关闭拆包 ABI 偏移。[AppBuildInfo](../../apps/dejavu/lib/core/build_info.dart) 的 semanticVersion 供展示及比较，version 保留 +build，符号归档为 `v1.3.3+10303-<sha>`。普通 Flutter 构建读取 FLUTTER_BUILD_NAME 和 FLUTTER_BUILD_NUMBER。Gradle 和 Android Lint 使用 JDK 21，Java/Kotlin 编译目标 17。CI 以 DEJAVU_UNSIGNED_APK=true 构建 arm64-v8a，上传前检查 libapp.so 不含 .debug_info。

仅当检查和构建都成功，独立 release 作业才读取 android-release 环境的 ANDROID_KEYSTORE_BASE64（PKCS12，别名 dejavu）和 ANDROID_KEYSTORE_PASSWORD。该作业不检出源码，独占 contents 写权限。apksigner 验证证书 SHA-256 为 `9b2c84fbd409b50166794701c60ea71b3f9c00ff0c1cfc7cb8ce1231f5a71907`，aapt 核对应用 ID、版本名、版本码与 ABI。调试签名不能直接覆盖正式版。

[最新正式版](https://github.com/xndcn/dejavu/releases/latest) 由 gh release create --verify-tag --latest --generate-notes 发布，保留安装和符号说明。资产固定为 `dejavu-vX.Y.Z-arm64-v8a.apk`、`dejavu-vX.Y.Z-symbols.tar.gz.age` 和 `SHA256SUMS`。参见[客户端下载与校验](app-shell.md#应用更新)。

Dart 混淆符号和 R8 的 mapping.txt 必须与 APK 同次生成。构建作业使用 age 公钥加密后才上传，解密私钥由维护者在仓库外保管。下载同版附件到仓库根目录后，可用以下命令恢复。Java/Kotlin 堆栈使用解出的 mapping.txt 配合 retrace。

```sh
sha256sum -c SHA256SUMS
mkdir -p apps/dejavu/build/app/outputs/symbols
age -d -i "$SYMBOLS_IDENTITY" "$SYMBOLS_ARCHIVE" |
  tar -xz -C apps/dejavu/build/app/outputs/symbols
./tool/symbolize_report.sh "$REPORT"
```

## 端侧 OCR 运行时

应用层依赖 [onnxruntime_v2](https://pub.dev/packages/onnxruntime_v2) 1.23.2+2，Linux x64 随插件打包 libonnxruntime.so.1.22.0，Android 由 [app/build.gradle.kts](../../apps/dejavu/android/app/build.gradle.kts) 以 `strictly("1.28.0")` 覆盖插件自带的 Microsoft 1.23.2 AAR（原因见[原生崩溃防护](#端侧推理原生崩溃防护)）。[FFI 适配](../../apps/dejavu/lib/core/ocr/ort.dart) 限定为单输入输出的浮点张量，会话选项由 `OcrSessionOptions` 统一创建，按会话缓存 C API 函数指针、输入输出名与原生名称数组，借用原生缓冲区时禁止逃逸回调，升级插件时同时复测 C API 和原生包；`runPrepared` 允许预处理直接写入 ORT 输入张量，避免 Dart 侧中间缓冲区与拷贝。[识别引擎](../../apps/dejavu/lib/core/ocr/engine.dart) 使用常驻 worker isolate，按模型目录、文件时间戳与配置签名复用 det/rec 会话和 ORT 环境，模型切换或关闭时释放旧会话；固定使用 CPU Execution Provider，不注册 XNNPACK 或 NNAPI；Android ORT 1.23.2 的 XNNPACK 在 PP-OCRv6 推理中会原生崩溃（arm64 真机与 x86_64/ia32 模拟器均已复现），Linux 随包 ORT 1.22.0 也仅暴露 CPU。可用 Provider 仍记录在诊断中。引擎配置统一管理线程数、检测尺寸、识别最小宽度与图像上限。纯 Dart 层只看 [AiImageOcr](../../packages/ai_core/lib/src/image_ocr.dart)，不加载 Flutter 或原生库。

### 端侧推理原生崩溃防护

ORT 1.23.2 只判断 CPU 有无 SME 就调用 SME2 内核。骁龙 8 Elite Gen 5（SM8850）等只有 SME1 的芯片因此触发 `SIGILL`（上游 [#26377](https://github.com/microsoft/onnxruntime/issues/26377)、[#27282](https://github.com/microsoft/onnxruntime/issues/27282)）。原生信号不经过 Dart 的异常处理。防护分三层：

1. **运行时版本**：Android 严格锁定 1.28.0。该版本含 SME1 与 SME2 分派修复，以及 1.24–1.27 在 SME 芯片上运行 PP-OCR 检测模型变慢的修复（[#28571](https://github.com/microsoft/onnxruntime/pull/28571)）。1.29 起的 AAR 会合入遥测 `ContentProvider` 与微软上报端点，与本项目的本机隐私承诺冲突。升级前须检查 AAR 的清单与端点。
2. **不走 SME 路径**：`OcrSessionOptions` 对 det、rec、TopK 与语义搜索的文本编码会话统一写入 `mlas.disable_kleidiai=1`，使用通用 NEON 内核，不依赖上游对芯片的识别。新增 ORT 会话须沿用此类。
3. **崩溃标记**：[InferenceCrashGuard](../../apps/dejavu/lib/core/inference_crash_guard.dart) 由图片识字与语义搜索共用。每个模型的首次推理进入原生代码前，把 `<功能>.probe.<模型>`（`ocr` 或 `semantic`）写为 `run|应用版本|系统版本|进程号|此前未明次数`，返回后改为 `ok|…`，此后不再写入。识字包住首次识别或开启后的自动预热；语义搜索包住一次专门的[模型自检](semantic-search.md#闪退后自动关闭)。应用或系统更新后重新验证。Dart 异常不算崩溃。首次推理成功后才出现的原生崩溃不在此保护范围内。新增端侧推理功能须沿用此类。

下次启动仍见到当前环境的 `run|…`，说明进程在推理途中结束，也可能只是用户划掉了应用。[process_exit.dart](../../apps/dejavu/lib/core/process_exit.dart) 经 [ProcessExitChannel](../../apps/dejavu/android/app/src/main/kotlin/io/dejavu/reader/ProcessExitChannel.kt) 按标记里的进程号查询 Android 11 起提供的 [ApplicationExitInfo](https://developer.android.com/reference/android/app/ApplicationExitInfo)：

| 系统记录 | 处理 |
|---|---|
| `CRASH_NATIVE`，或因 SIGILL、SIGSEGV 等故障信号结束 | 判为崩溃，立即关闭该功能并说明，用户可重新开启重试 |
| 用户划掉或强行停止、应用自行退出、更新、权限变化等 | 与推理无关，照常重试，不计次数 |
| 没有记录（Android 10 及以下、Linux），或 SIGKILL、内存不足、ANR 等两可的原因 | 第一次照常重试，连续第二次才判为崩溃。中间推理成功一次即清零 |

尚未验证过的模型在各功能之间也逐个运行，崩溃时只有正在运行的那一个被关闭。Firefox 的 [DriverCrashGuard](https://searchfox.org/mozilla-central/source/gfx/src/DriverCrashGuard.h) 用同样的标记保护显卡驱动初始化，但不区分用户主动结束。

见[崩溃标记回归](../../apps/dejavu/test/inference_crash_guard_test.dart)、[语义搜索服务回归](../../apps/dejavu/test/semantic_service_test.dart)与 [TopK 及会话选项回归](../../apps/dejavu/test/ocr_topk_test.dart)。正文 OCR 走查会执行真实预热，并核对 Android 运行时版本。

[模型清单](../../apps/dejavu/lib/core/ocr/models.dart) 固定 PaddlePaddle 发布的 [PP-OCRv6](https://www.paddleocr.ai/latest/en/version3.x/algorithm/PP-OCRv6/PP-OCRv6.html) Tiny 或 Small 两个 ONNX 文件和识别字典配置的字节数、SHA-256 与上游修订。模型不入库、不随 APK 分发，使用独立的 HTTPS 客户端访问 Hugging Face，连接失败、收流中断或长度不足时可回退同一发布方的魔搭仓库。两边使用同一校验值。取消、超量或完整文件哈希不符时不换源。清除未完成的文件，重试复用已校验的完整文件。全部校验成功才发布模型目录。见[传输异常与取消回归](../../apps/dejavu/test/ocr_models_test.dart)。内置测试图为[合成活动通知](../../apps/dejavu/assets/images/ocr_sample.png)。[原生冒烟测试](../../apps/dejavu/integration_test/ocr_smoke_test.dart) 需要显式联网开关，可在 apps/dejavu 运行 `flutter test -d linux --dart-define=DEJAVU_LIVE_OCR=true integration_test/ocr_smoke_test.dart`，也可指定 Android 设备 ID。默认门禁只使用离线用例。

[语义搜索](semantic-search.md)复用同一 ORT 运行时，由 [OrtTextEncoder](../../apps/dejavu/lib/core/ocr/ort.dart) 接收整数张量。两类模型的下载、校验和换源共用 [ModelStore](../../apps/dejavu/lib/core/model_store.dart)。`forum_store` 因独立向量库直接依赖 `sqlite3`，仍为纯 Dart。

[正文 OCR 双端走查](../../apps/dejavu/integration_test/reader_ocr_walkthrough_test.dart)使用内置样图及其缩略图、合成论坛、真实 ONNX 推理与 SQLite。用本机只读 HTTP 服务在回环地址提供 tiny 和 small 两个目录，每个目录包含清单对应的 det.onnx、rec.onnx、rec.yml，客户端仍校验完整性。在 apps/dejavu 运行 `flutter test -d linux --dart-define=OCR_WALK_PORT=18237 integration_test/reader_ocr_walkthrough_test.dart`，端口改为实际服务端口。Android 先用 `adb -s 设备ID reverse tcp:18237 tcp:18237` 映射服务，再替换设备参数串行运行。可选 `--dart-define=OCR_WALK_OUT=路径` 写入设备可写目录。覆盖只装 Small 后补装 Tiny、正文进度、帖内查找和全局搜索、画廊原图升级、重复打开与原图 Tiny 缓存复用。
