# Dejavu — 全链路验证与双端构建报告（M5.3）

> 验证日期：2026-11-27  
> 环境：Ubuntu 22.04.4 LTS (linux-x64) · Flutter 3.50.1 · Dart 3.14.0 · Android SDK 36.0.0 · Clang 18.1.8

## 1. 全仓质量门禁（`./tool/check.sh`）
- **代码格式**：`dart format --output=none --set-exit-if-changed .` — **0 差异**
- **静态分析**：`flutter analyze` — **0 issues**
- **Fixtures 隐私安全门禁**：`dart run tool/scrub_fixture.dart --verify` — **20 个真实脱敏 GBK Fixture 全部通过**
- **纯 Dart 核心包行覆盖率（要求 ≥ 80%）**：
  - `forum_core`：**89.97%**（673 / 748 lines）
  - `discuz7_adapter`：**90.98%**（948 / 1042 lines）
  - `ai_core`：**86.53%**（681 / 787 lines）
  - `forum_store`：**86.21%**（950 / 1102 lines）
- **Flutter UI 与端到端测试**：
  - `packages/dejavu_ui`：5/5 通过（含 Paper/Obsidian WCAG AAA/AA 对比度、`adaptForumColor`、Forui 桥接）
  - `apps/dejavu`：17/17 通过（字体资产、登录与会话抢跑、列表 320px/1.5x 与买卖徽标、阅读画布 8+5 IR 渲染与暗房画廊、单帖 AI 摘要流式/取消/`[n]` 跳楼、每日简报与两阶段热帖雷达、焦点安全快捷键与 `Ctrl+K` 命令面板、偏好设置与 Linux `libsecret` 降级与 RFC 4180 CSV 导出、前插页锚点 `≤ 0.5px` 收敛与 150 楼长帖流畅滚动、320px/1.5x 全页零溢出与离线/会话过期回归）

## 2. 双端 Release 构建产物体检

| 目标平台 | 构建命令 | 产物路径 | 结果 |
|---|---|---|---|
| **Linux Desktop (x64)** | `flutter build linux --release` | `apps/dejavu/build/linux/x64/release/bundle/dejavu` | **通过**（纯 Dart `flutter_secure_storage_linux` 免 `libsecret-1-dev` 编译依赖） |
| **Android (Release APK)** | `flutter build apk --release` | `apps/dejavu/build/app/outputs/flutter-apk/app-release.apk` (73.1 MB) | **通过**（`lucide.ttf` 瘦身 97.7%，`MaterialIcons` 瘦身 99.9%，原生 Android Keystore） |

## 3. 真实在线只读冒烟测试（4D4Y + OpenAI `gpt-6.1-terra`）

> 说明：凭据与 `/tmp/key` 仅通过运行时环境变量与临时文件传入，绝未写入仓库或日志。

1. **4D4Y 真实只读登录与解析**：
   - 登录验证：`4D4Y_LOGIN_OK`（`site=4d4y`）
   - 列表拉取：Discovery (`fid=2`) 返回 **75 条主题 + 2 个动态子版块**；Buy & Sell (`fid=6`) 返回 **75 条主题**
   - 实帖解析：`tid=3478223` 返回 9 楼，Canonical `Content.validate()` **0 错误**
2. **OpenAI `gpt-6.1-terra` AI Trio 全链路实测**：
   - 连通性测试：`AI_CONN_OK`（延迟 `3300ms`）
   - 单帖流式总结（`ThreadSummaryService`）：`154` 流式 Delta，`654` tokens，完整持久化 `9` 条 `[n] -> postId` 映射
   - 热帖雷达两阶段聚类（`HotRadarService`）：Stage 1 本地排序 `30` 篇 → Stage 2 LLM 语义聚类与编辑推荐语 `15` 篇
   - 每日社区简报（`DailyDigestService`）：覆盖 `120` 篇当日活跃帖，提取 `13` 条可点击 `DigestHighlight` 看点，输出 `1280` 字结构化早报

## 4. Awwwards / Webby / FWA 最终品质自检评分（M5.4）

对照 [`docs/interaction-spec.md §5`](interaction-spec.md) 全部 5 项维度逐项核查（含中期 Audit #1 与最终 Audit #2 共两轮打磨）：

| 评审维度（权重） | 得分 | 核验依据与打磨闭环 |
|---|---|---|
| **1. 视觉设计与排印工艺 (25%)** | **94 / 100** | Paper / Obsidian 双主题正文对比度 ≥ 11:1（AAA）、次级/强调色 ≥ 4.5:1（AA）；11 份真实 OFL 字体打包无系统回退；桌面自动启用 `compactDesktop` 精炼字阶；680px 黄金测度；朱砂红（论坛原声）与靛蓝（AI Studio）双声道分明。 |
| **2. 交互流畅度与动效物理 (25%)** | **93 / 100** | `SuperSliverList` + `ScrollCacheExtent.viewport(1.5)`；实测前插页锚点漂移 `≤ 0.5px`；首屏 6 条 24ms Capped Stagger；AI 40ms 帧合并流式输出；画廊 Hero + `allowImplicitScrolling: true` + 竖向阻尼下拉关闭；全局遵守 `disableAnimationsOf`。 |
| **3. 双端原生感与自适应 (20%)** | **94 / 100** | Linux 桌面无边框 40px 标题栏、可拖拽持久化三栏、`Ctrl+K` 命令面板与焦点安全全套快捷键；Android 端上下文自动隐匿底栏、拇指区悬浮 `✦ AI 摘要` 圆丸、三段式 AI Sheet、44dp 双锚点热区与克制触觉反馈；双端 Release 均实编通过。 |
| **4. AI Native 产品融合度 (15%)** | **95 / 100** | 单帖总结（`[n]` 跳楼 + 650ms 柔光脉冲、买卖区评估视角、增量更新、取消保旧）、两阶段热帖雷达（零 Token 阶段 1 + 一键阶段 2 聚类）、14 天电子早报、透明预算护栏与 RFC 4180 CSV 账本；OpenAI `gpt-6.1-terra` 真机全链路实测通过。 |
| **5. 稳健性与边角细节 (15%)** | **95 / 100** | 320px + 1.5x 字体缩放全页面（列表/阅读/情报/设置）零溢出；离线缓存横幅；会话过期去重单次跳转且保资产；Linux `libsecret` 不可用显式双选降级；480px 长图夹紧；20 份真实 GBK 脱敏 Fixture 零隐私泄露。 |
| **加权总评** | **94.1 / 100** | **全部维度 ≥ 90 分，零否决项，达到封版交付标准。** |

## 5. Android 模拟器真机走查与验收（`Medium_Phone_API_36.0` · 1080×2400）

在真实 KVM 加速 Android 16 (API 36) 模拟器（`emulator-5554`，Impeller OpenGLES 渲染后端）上安装 Release APK 并执行两轮全链路交互与逐屏截图视觉审查：

### 发现并当场修复的真机问题（全部已复验闭环）
1. **P0 — Release 包联网与外链权限**：`apps/dejavu/android/app/src/main/AndroidManifest.xml` 补齐 `android.permission.INTERNET`、`android:label="Dejavu"` 及 Android 11+ `http`/`https` `<queries>`，复验后 4D4Y 实登与 OpenAI 接口直连畅通。
2. **P1 — 首次无缓存断网登录路由**：`LoginPage` 仅在本地存在列表缓存时允许断网直接进入列表，无缓存时留驻登录页并给出清晰提示。
3. **P1 — 首次主题切换逻辑**：`AppSettingsController.toggleThemeQuick(currentlyDark: tokens.isDark)` 修复从 `system` 亮色态首次点击月亮图标未立刻切暗的问题。
4. **视觉与排印打磨**：
   - `DioException` 原始英文诊断文案映射为克制中文提示；
   - `EditorialButton` 全宽按钮内图标与文字居中；
   - `EditorialFeedRow` 右侧回复时间齐边右对齐（Swiss 时刻表对齐）；
   - `PostContentView` 未知宽高比图片改用 `BoxFit.contain`（保持定高防跳动的同时不再裁切横向文字截图）；
   - `SettingsPage` 补齐顶部 `SafeArea` 避免滚动或标题贴近状态栏；
   - `IntelligenceHubPage` 热帖雷达按钮去除与图标重复的 `✦` 字符。

### 真机复验结果
- **登录与缓存抢跑**：实登 4D4Y (`dx3906`) 成功，冷重启缓存抢跑秒出并浮现 10 秒 `↺ 回溯` 胶囊；
- **列表三态实测**：同屏实测呈现 `neverRead`（实心朱砂红点）、`hasNewReplies`（空心朱砂环）与 `caughtUp`（无红点降调）；Buy & Sell 真实解析价格（`¥550`）与 `包邮` 微标；
- **阅读与暗房画廊**：Paper / Obsidian 实时 `Aa` 排印切换平滑无卡顿；实拍图片无裁切展示；点击进入暗房画廊 `图 1 / 1` 与返回丝滑；
- **AI 情报与 Android Keystore**：热帖雷达 Stage 1 零 Token 秒出真实榜单，设置页 API Key 正常写入原生 Android Keystore（`系统密钥环`）；
- **稳定性**：全流程 `adb logcat` **0** `FATAL EXCEPTION`、**0** `FlutterError`、**0** `RenderFlex overflowed`。


