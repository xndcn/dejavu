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
  - `packages/dejavu_ui`：6/6 通过（含 Paper/Obsidian WCAG AAA/AA 对比度、`adaptForumColor`、Forui 桥接、触感交互原语 `TactilePress`/`EditorialSheetContainer`/`SwipeActionTile`/`EditorialSegmentedControl`/`EditorialFloatingPill`/`BottomChromeScrim`）
  - `apps/dejavu`：18/18 通过（字体资产、登录与会话抢跑、列表 320px/1.5x 与买卖徽标、原位展开置顶抽屉、非侵入式「有 N 条新动态」SWR 缓冲、阅读画布 8+5 IR 渲染与暗房画廊、一键「只看楼主」、引用/AI 跳楼 `← 返回 #X 楼` 胶囊、定制 `Aa` 纸面色卡与刻度触觉跳页器、单帖 AI 摘要流式/取消/`[n]` 跳楼、每日简报去重主 CTA 与两阶段热帖雷达、焦点安全快捷键与 `Ctrl+K` / `?` 速查浮层、偏好设置与 Linux `libsecret` 降级与 RFC 4180 CSV 导出、前插页锚点 `≤ 0.5px` 收敛与 150 楼长帖流畅滚动、320px/1.5x 全页零溢出与离线/会话过期回归）

## 2. 双端 Release 构建产物体检

| 目标平台 | 构建命令 | 产物路径 | 结果 |
|---|---|---|---|
| **Linux Desktop (x64)** | `flutter build linux --release` | `apps/dejavu/build/linux/x64/release/bundle/dejavu` | **通过**（纯 Dart `flutter_secure_storage_linux` 免 `libsecret-1-dev` 编译依赖） |
| **Android (Release APK)** | `flutter build apk --release` | `apps/dejavu/build/app/outputs/flutter-apk/app-release.apk` (73.4 MB) | **通过**（`lucide.ttf` 瘦身 97.5%，`MaterialIcons` 瘦身 99.9%，原生 Android Keystore） |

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
- **登录与缓存抢跑**：实登 4D4Y (`dx3906`) 成功，冷重启缓存抢跑秒出；
- **列表三态实测**：同屏实测呈现 `neverRead`（实心朱砂红点）、`hasNewReplies`（空心朱砂环）与 `caughtUp`（无红点降调）；Buy & Sell 真实解析价格（`¥550`）与 `包邮` 微标；
- **阅读与暗房画廊**：Paper / Obsidian 实时 `Aa` 排印切换平滑无卡顿；实拍图片无裁切展示；点击进入暗房画廊 `图 1 / 1` 与返回丝滑；
- **AI 情报与 Android Keystore**：热帖雷达 Stage 1 零 Token 秒出真实榜单，设置页 API Key 正常写入原生 Android Keystore（`系统密钥环`）；
- **稳定性**：全流程 `adb logcat` **0** `FATAL EXCEPTION`、**0** `FlutterError`、**0** `RenderFlex overflowed`。

## 6. 交互范式 v2.0 全面重构与二次真机视觉精修（告别 PoC 遗留）

围绕 Readwise Reader / Matter / Apollo / Linear 行业标杆对全部沿用自 4d4y PoC 的旧交互进行彻底重构，并在 `Medium_Phone_API_36.0` 真机模拟器上完成两轮全屏像素级视觉审计与闭环修复：

### 重构核心升级
1. **彻底取代 PoC「回溯」补丁**：后台 SWR 刷新不再强行顶换已呈现列表，改为缓冲并在顶部滑出非侵入式 **`↑ 有 N 条新动态 · 点击更新`** 浮丸，零误触、零跳变。
2. **无裁剪双层折叠报头 + 原位展开置顶抽屉**：顶层 `Discovery ▾`（内联子版块切换）+ `Buy & Sell` + `置顶 N ▾` + 紧凑未读开关；次层无裁剪滑动分段控件 `最新 | 热门 | 精华`；点击 `置顶 N` 原位平滑展开归档抽屉，彻底告别笨重弹层。
3. **Apollo 级流体横滑手势 + 柔渐隐底部渐变幕**：移动端列表行支持弹簧阻尼横滑（右滑跳转回复，左滑标为已读/AI 速览）；悬浮底栏与阅读拇指胶囊背后覆盖 `BottomChromeScrim`，文字柔和淡隐零碰撞。
4. **阅读沉浸流、一键「只看楼主」与 `← 返回 #X 楼` 上下文胶囊**：滚动越过首楼后顶栏平滑淡入帖子标题与实时楼层；移动端深滚自动隐藏顶栏与底部双用胶囊（`[↓ 下一楼 / 长按上一楼 | ✦ AI 摘要]`）解锁 95%+ 纯净阅读画布；翻页采用精装书页脚分割线（`── 第 N 页 ──`）；引用/AI `[n]` 跳楼后浮现 10 秒 `← 返回 #X 楼`（移动端另附 `回到 AI 摘要`）。
5. **定制出版级工具抽屉（全面告别原生 Material Slider/Switch）**：全新 `Aa` 排印工作室抽屉（Paper / Obsidian / 跟随系统 纸张微缩色卡、`A- / px / A+` 步进器 + 精密刻度标尺、衬线/无衬线视觉标本）与触觉刻度跳页器；移动端 AI Sheet 统一建筑风圆角与精密拖拽手柄。
6. **AI 情报中心去重 + 桌面 `?` 快捷键速查**：每日简报空态收敛为单一 Studio Indigo 主 CTA；桌面端新增 `?` 快捷键速查浮层与双栏 `AnimatedSwitcher` 柔切。

### 二次真机视觉审计捕获并闭环修复的微瑕疵
1. **Feed 滚动底栏联动**：通过 `mobileChromeHiddenProvider` 让 `AdaptiveWorkspaceShell` 直接响应 `EditorialFeedPane` 滚动信号，实机复验向下滚动时次层排序条与底部悬浮胶囊同步优雅隐匿。
2. **移动端 AI Sheet 视觉层次**：将顶栏色带由 `0.45` 修正为羽量级 Studio Indigo 纸面浅染（亮 `0.055` / 暗 `0.12`），空态主按钮升级为统一 Studio Indigo 视觉声道，底部模型状态栏补齐 `SafeArea(top: false)` 避让手势条。
## 7. v3.0 全面品质跃升（UI 精修 · 交互逻辑 · AI-Native 体验）

对照 2025–2026 Awwwards / Webby / FWA 获奖出版类与 AI-Native 产品标杆（Readwise Ghostreader、Particle News、Perplexity Discover、Linear、Apple Books）对 UI、交互与 AI 能力实施深度重构与实机复验：

### 三大维度跃升
1. **全站零原生 Material 控件（UI 工艺跃升）**：
   - 新增共享出版级原语 `EditorialSwitch`、`EditorialRulerSlider`、`EditorialThemeSwatchRow` 与 `EditorialDatelineRule`，彻底替换 `SettingsPage` 中残余的原生 `Slider` 与 `Switch`，升级为含实时杂志排印标本（`DISCOVERY · 实时排印标本`）的统一工作室设计语言；
   - `LoginPage` 引入双发丝线版头 `EditorialDatelineRule` 与刊尾声明，树立杂志扉页质感；
   - `Buy & Sell` 列表行标价升级为右对齐等宽翡翠绿 **Market Price Pill**，缓存过 AI 摘要的帖子标注 `✦ AI 已析` 靛蓝微标；
   - `IntelligenceHubPage` 热帖雷达修复窄屏顶栏折行，新增 `全部版块 / Discovery / Buy & Sell` 过滤与 **Top 01 领衔主卡**，每日简报引入双发丝线报头。
2. **2026 AI-Native 阅读伙伴（AI 能力跃升）**：
   - **4 大结构化分析视角（破除共识偏差）**：`SummaryMode` 扩展为 `综合脉络` / `争议与正反方` / `干货清单` / `买卖验机估价`，显式保留少数派与反方质疑；
   - **交互式多轮「追问本帖」(`ThreadQaService`)**：支持语境推荐追问卡、多轮上下文、流式 40ms 合并输出、日/月预算护栏、记入 `AiFeature.threadQa` 账本，以及超长帖预算安全裁切；
   - **渐进式披露内联 AI 脉络速览卡 (`_InlineAiBriefCard`)**：在阅读画布首楼下方自然呈现 2 句精炼速览或长帖静默提示条；
   - **可查证引文预览与单楼问 AI**：`AiCitationChip` 支持悬浮/长按预览原楼作者与摘录；长按/右键任意楼层可直达「问 AI 解读本楼」聚焦问答；列表左滑「AI 速览」进帖自动唤出 AI Studio。
3. **全链路实测结果**：
   - **全仓门禁 `./tool/check.sh` 100% 通过**：0 格式差异（104 files）、0 静态分析告警、20/20 GBK Fixture 通过、纯 Dart 覆盖率 `86.21%–90.46%`（`ai_core` 86.50%）、`dejavu_ui` 7/7、`apps/dejavu` 18/18；
   - **OpenAI `gpt-6.1-terra` 实测**：在真实 34 楼 4D4Y 帖上，`SummaryMode.debate` 流式输出 484 deltas / 2098 tok（完整含正反方与 34 条 `[n]` 映射），`ThreadQaService` 流式输出 229 deltas / 1781 tok（含准确 `[n]` 引用并记入 `threadQa`）；
   - **双端 Release 与 Android API 36 真机实测**：Android Release APK (`73.1 MB`) 与 Linux x64 Release Bundle 均编出通过；Android 模拟器逐屏视觉复验 Obsidian Ink 设置页、热帖雷达 Top 01 领衔主卡、每日简报、Buy & Sell 右对齐价格丸、4 视角 AI Studio 与追问本帖，全流程 `logcat` 0 异常。

## 8. v4.0 严格对照交互文档的双端实机 UI 走查、Bug 排查与精修闭环

逐条对照 [`docs/interaction-spec.md`](interaction-spec.md) 在 **Linux Desktop Release（`xvfb-run` + 软件 OpenGL 实机渲染 + `xdotool` 全键鼠驱动）** 与 **Android 16 API 36 模拟器（`Medium_Phone_API_36.0` · 1080×2400 · Paper & Obsidian 双主题）** 执行两轮像素级视觉走查与交互压力排查，共定位并彻底修复 **15 项双端 Bug 与体验瑕疵**：

### 修复清单（全部实机截图二次复验闭环）
1. **快捷键与 `Esc` 弹窗分层拦截修复（双端/桌面）**：`DejavuKeyboardShortcutsLayer` 感知顶层弹窗/画廊路由与 `/login` 边界，确保 `Esc` 严格按「画廊/弹窗/速查层 → 失焦 → AI 侧栏 → 退回列表」逐层退出，弹窗打开期间完全屏蔽底层单键快捷键，`Ctrl+K` 与 `?` 支持重复按下开关。
2. **Linux 无边框登录页窗口控制缺失（Linux）**：新增 `DejavuDesktopLoginBar`，补齐 `/login` 页的 40px 拖拽区、双击最大化、主题切换与最小化/最大化/关闭按钮。
3. **Linux 窗口几何尺寸/位置持久化（Linux）**：`initDesktopWindow` 通过 `WindowListener` 防抖持久化并恢复 `width/height/x/y/maximized`（安全夹紧 ≥ `800×540`）；标题栏命令丸改为响应式 `ConstrainedBox(maxWidth: 280)` 并新增 `?` 快捷键速查入口。
4. **桌面 `800×540` 最小尺寸防挤压与中屏 AI 遮罩（Linux）**：`AdaptiveWorkspaceShell` 动态夹紧左侧列表与右侧 AI 栏宽确保阅读画布始终 ≥ `380px`，`ThreadReaderPane` 顶栏响应式折叠标签，中屏 AI 浮层补齐点击外部淡色遮罩与左边界落影。
5. **桌面自适应弹窗替代 1360px 拉伸底栏（Linux）**：新增 `showEditorialAdaptiveSheet`，在宽屏桌面以居中浮层 `Dialog`（`maxWidth: 440`、无拖拽横条、带 `×` 按钮）呈现 `Aa` 排印工作室、快速跳页器与子版块选择器，移动端保持原生 `EditorialSheetContainer` 底部抽屉。
6. **桌面 `j/k` 列表导航自动平滑滚入视口（Linux）**：`EditorialFeedPane` 维护行级 `GlobalKey` 并在 `j/k` 导航时自动 `Scrollable.ensureVisible`，补充键盘焦点高亮并同步鼠标点击索引。
7. **列表右键/长按补齐 AI 总结 & 修复桌面 AI 侧栏误关闭（双端）**：右键菜单与移动长按抽屉补齐 `✦ 生成 / 查看 AI 总结`；分离 `onToggleAiSummary`（顶栏开关）与 `onOpenAiSummary`（内联卡片与右键速览始终确保展开并切至摘要页，不再错误反关已展开侧栏）。
8. **顶部零遮挡内联 + 下滑悬浮双态 SWR 更新提示（双端）**：修复启动刷新时 `↑ 有 N 条新动态` 覆盖第一条帖子标题的视觉遮挡——位于顶部时以平滑 `AnimatedSize` 内联条呈现在报头下，下滑超过 `24px` 后优雅转为悬浮圆丸。
9. **Obsidian Ink 实心按钮 WCAG AA 对比度修复（双端）**：新增 `accentAiFilled` (`#525BE8`) 与 `accentEditorialFilled` (`#C84E38`)，使暗夜墨主题下所有实心 AI/主按钮文字对比度从 `2.9:1` 跃升至 **`5.05:1`（严格通过 WCAG AA）**。
10. **AI 情报中心 820px 栅格报头对齐（双端）**：修复顶栏 `AI 情报中心` 与 `[每日简报 | 热帖雷达]` 在桌面与移动端居中收缩问题，与下方 `820px` 报头双发丝线严格左右齐边。
11. **Android 沉浸阅读顶部柔淡幕（Android）**：阅读页自动隐藏顶栏后在状态栏下增加 `18px` 画布渐变淡出幕，彻底消除文字在状态栏边缘被硬切半行的观感。
12. **列表附图微标垂直韵律 & 头像发丝描边（双端）**：仅有附图标志时内联于元数据行回复数前，消除多余空行；`MonogramAvatar` 为实拍头像补齐 `1px borderHairline` 描边防止纯白/纯黑头像融入底色。
13. **暗房画廊刘海屏隐藏偏移与桌面翻页箭头（双端）**：顶栏隐藏偏移改为 `-(padding.top + 96)` 杜绝高刘海屏露边；桌面多图画廊新增左右半透明翻页箭头。
14. **命令面板底栏、对称速查表与待机扉页精修（Linux）**：`CommandPaletteDialog` 补齐键位图例底栏；`ShortcutsCheatsheetDialog` 重排为对称双栏四组（消除右下角空洞）；`IdleEditorialCover` 补齐 `EditorialDatelineRule`、羽量级 AI 导览与可点 `? 全部快捷键`。
15. **链接手势识别器内存安全（双端）**：`PostContentView` 提取 `_ManagedInlineRichText` 在 rebuild 与 dispose 时统一释放 `TapGestureRecognizer`。

### 最终验证结果（v4.0）
- **`./tool/check.sh` 100% 通过**：104 文件 0 格式差异、0 `flutter analyze` 问题、20/20 GBK Fixture 验证通过、纯 Dart 覆盖率 `86.21%–90.46%`、`dejavu_ui` 7/7、`apps/dejavu` **20/20**（新增 `Esc` 弹窗分层拦截、`800×540` 最小尺寸防溢出与 `showEditorialAdaptiveSheet` 双端回归测试）。
- **双端 Release 实编与实机复验**：Linux Release 与 Android Release APK (`73.1 MB`) 全部重新构建，并在 `xvfb-run` Linux 桌面与 Android API 36 模拟器完成全部修复项逐屏截图验收，`adb logcat` **0** 异常。





## 三核情报与持久追问的真实联调

2026-11-27，使用本机已登录的 4D4Y 会话和已配置的 OpenAI 模型 `gpt-6.1-terra`。业务数据使用本机数据库快照，真实推理用量写入本机账本。Linux 桌面通过 Flutter 集成测试驱动；论坛和模型请求均走生产适配器。

| 流程 | 实测结果 |
|---|---|
| 昨日回顾 | 昨日无读帖断点，从 30 篇候选生成补课回顾。第一篇完成后跳过，保留 1/6 篇首页摘录。完整运行取得 6/6 篇。桌面冷缓存点击「跳过此步」后正常归档，预窥未增加足迹。 |
| 关注雷达 | 同一主题命中 4 条二手信息。简报引用 4 篇，逐帖核对了 4 个主报价以及其中两项相差的 688 元。 |
| 社区专题 | 首次触及 900 个输出 Token，市场切面中途结束。收紧默认篇幅后，同一上限下对 100 篇候选生成 4 张专题卡，每卡关联 3 篇，含市场切面，实际输出 549 Token。点按卡内引用后，读帖页加载了映射到的真实主题。 |
| 持久追问 | 真实回答生成 3 条动态芯片。A 帖切至 B 帖保持独立，返回 A 后点击原芯片，问题原文一致，写入第二轮并返回 3 条新芯片。重启 Linux 测试进程后，2 轮历史与芯片可恢复。 |

联调还复现了旧 Linux 配置重启后密钥回退选择丢失，以及引用跳转后撤销在途正文订阅时产生的异步网络异常。两项修复均在桌面复验。活动页面的真实网络错误、截断输出保留旧刊物和旧版密钥恢复另有离线回归覆盖。

## 三核情报局的 Linux 与 Android 界面走查

2026-11-27，在 Linux 原生窗口、Android 16（API 36）只读模拟器中走查。桌面使用 1440px、900px 两档窗口；Android 额外将实际显示宽度设为 320dp，系统字号设为 1.5 倍。两端分别切换 Paper 和 Obsidian。

| 项目 | Linux | Android |
|---|---|---|
| 昨日回顾 | 点击跳过预窥后生成并归档 | 同样通过 |
| 关注雷达 | 编辑主题、同步、未读筛选，简报引用 7 篇 | 简报引用 8 篇 |
| 社区专题 | 展开卡片、点击正文引用，核对读帖页 ID | 同样通过，窄屏关联帖按引用编号换行 |
| 单帖 AI | 切帖保持会话独立，回到原帖点击动态芯片追加下一轮 | 同样通过，两轮各返回 3 条动态追问，系统键盘展开后发送按钮可达 |
| 提示词工坊 | 编辑、插入变量、预览、保存、确认恢复默认，返回分栏设置 | 同样通过，二级页返回入口可由辅助功能定位 |

Android 本地保存的密钥被模型端点拒绝（401）。复测确认错误提示可引导用户更新密钥，未显示密钥片段。在线生成阶段通过临时回环转发，使用 Linux 已验证的同一模型端点；原 Android 密钥配置保持原值。

窄屏复现了键盘遮挡关注主题操作栏，以及半展开 AI 抽屉摘要空态底部溢出 66px。修复后，在 320dp、1.5 倍字号下，系统键盘顶边为 437dp，「完成」按钮底边为 421dp，表单和摘要空态可滚动。两端均从已持久化会话复查了动态问题末尾的楼层标记清理。最终原生界面复验通过。

## UI 改版后的双端复核

2026-11-27 使用同一组示例帖子、专题归档和已缓存问答，在 Linux 原生窗口（1440 × 960，Paper）和 Android 16 模拟器（320 × 720dp，系统字号 1.5 倍，Obsidian）对照走查。本轮使用本地数据，在线生成的验证记录见上节。

| 操作 | 复验结果 |
|---|---|
| 切换三个情报页，展开社区专题并点引用 | 两端都打开了引用映射中的帖子，桌面进入阅读栏，手机进入读帖页。 |
| 打开缓存问答，复制、编辑后取消、长按动态追问 | 两端均显示复制反馈并将芯片原文填入输入框。窄屏重问说明已换行。 |
| 编辑长关注主题，在手机唤起系统键盘 | 两端均可取消编辑。窄屏标题收至两行，输入框保留全名；键盘顶边约 437dp，「完成」按钮底边约 425dp。 |
| 切换提示词场景、复制预览、保存和恢复默认 | 两端均保留未保存草稿，变量正确替换，预览显示复制反馈。桌面可用 Esc 关闭预览。 |

走查修复了场景切换时的草稿丢失，以及长关注主题、重问说明和用量账本预算行在窄屏大字号下的溢出。相关回归见 [AI 工作室测试](../apps/dejavu/test/ai_studio_test.dart) 与 [设置测试](../apps/dejavu/test/settings_test.dart)。

## 续读书签线的双端走查

2026-11-28，在 Linux 原生窗口（1280×720）与 Android 16 / API 36 模拟器上使用同一份两页、40 楼的测试帖子走查。两端均运行 Flutter 阅读页、设置页和 Drift 断点存储。论坛数据使用本地适配器。

- 首次打开无标记。滚动至 #32 后退出重进，重复轻滚和回退仍落在 #32；向上回读到 #27 和 #21 后，下一次打开分别回到对应楼层。书签所在楼层的起点与阅读区顶边偏差在 0.5 个逻辑像素以内。
- 从「我的 → 外观与阅读排印」关闭自动续读，点标题从首楼打开。在 #19 的视口内仍可看到 #21 上方的「上次读到这里 · 第 2 页」；退出后记录更新为 #19。从「近期阅读足迹」再次点开同帖也从首楼进入，翻到 #19 仍能看到上次的书签。当前集成回归还验证列表回复入口独立于续读设置，已追平时落到 #40，有新回复时跨页找到 #19。
- Android 另以 320dp、系统字号 1.5 倍、Obsidian 主题打开第 2 页首的书签，标记与页码完整同排。走查中修复了登录页安全提问入口的大字号换行。

使用 [browse_flow_test.dart](../apps/dejavu/integration_test/browse_flow_test.dart) 重跑默认尺寸流程：在 `apps/dejavu` 分别执行 `flutter test -d linux integration_test/browse_flow_test.dart` 和 `flutter test -d <android-device-id> integration_test/browse_flow_test.dart`。

### 楼主筛选、书签恢复与快速跳页

Android 16 / API 36 模拟器与 Linux 原生窗口使用同一份两页、40 楼测试帖。首楼及 #26 由楼主发布，#21、#22 是其他成员的回复。

- 在 #12 楼内打开楼主筛选，刷新本地断点仍得到 #12。关闭后，楼层相对阅读区的纵向位置误差 ≤ 0.5 个逻辑像素。直接打开第 2 页时，#21 没有楼主标记；启用筛选可见 #26，隐藏 #21、#22。
- 从阅读器的「快速跳页 → 末页」进入第 2 页，首楼离开视口，#21 可见，保存的断点为 #21。第 2 页的预览为 #21–#40。
- Android 在 320dp、1.5 倍系统字号、Obsidian 主题下，三个跳页按钮全部可点击，确认按钮换到第二行，无布局溢出。[原生集成回归](../apps/dejavu/integration_test/browse_flow_test.dart) · [窄屏排版回归](../apps/dejavu/test/reader_test.dart)

## 阅读节奏、长引用与暗色配图的双端走查（2026-11-28）

Linux 原生窗口（Xvfb，1280×720、960×620）与 Android API 36 模拟器（约 411×914dp，以及 320×507dp、系统字号 1.5 倍）使用同一份本地测试帖及白底色卡。

- 在第 2 楼通过 Aa 连续切换紧凑、标准、舒展并增大字号，关闭浮层后楼层纵坐标偏差为 0 个逻辑像素。短屏可滚动到两张标题字体卡，完整读出名称并点选。
- 在 Obsidian 中展开含嵌套引文的长引用，从末尾收起后仍能操作本楼引文，再点来源眉标回到原楼。吸顶作者栏随主题过渡到画布底色。[阅读器回归](../apps/dejavu/test/reader_test.dart) · [吸顶栏与排印锚点回归](../apps/dejavu/test/scroll_perf_and_anchor_test.dart)
- 色卡白底在暗色正文中显示为 `#D1D1D1`，打开全屏画廊后为 `#FFFFFF`。在设置页关闭降亮、查看双段排印标本，再次进入同一帖子，正文色卡也恢复白色。

### 七档节奏与主题预览复核

- 在 Linux 1280×720、960×620 窗口和 Android API 36 常规、320dp / 1.5 倍字号下，从第 2 楼的 Aa 面板逐档切换全部七档，再以 1.78× 返回阅读。Android 常规尺寸曾出现 1.208px 累计偏移；逐帧补偿亚像素位移后，四组复测结束时楼层坐标偏差均为 0px。[逐帧锚点回归](../apps/dejavu/test/scroll_perf_and_anchor_test.dart)
- 设置标本在 Paper 下使用纸面底色，开关禁用，色卡白底为 `#FFFFFF`。Obsidian 下开启降亮时白底为 `#D1D1D1`，关闭时恢复原色。分别保存开、关两种偏好，往返主题后均能恢复；Android 还通过系统夜间模式验证了「跟随系统」的浅色、暗色与再次浅色。[预览回归](../apps/dejavu/test/settings_test.dart)

## 9. AI-Native 统一情报工作台双端真机走查与验收（2026-12-04）

在 **Linux 原生桌面（1280×720）** 与 **Android 12 真机（`N1` / `7E3803BA68252136` · 480×752dp）** 上运行完整 `DejavuApp`（含 `AdaptiveWorkspaceShell` 侧导航/悬浮底栏），逐屏实拍验收素宣（`xuanPaper`）、松烟（`songYan`）、玄漆（`xuanQi`）三主题下的全部核心链路：

| 走查场景 | Linux 桌面（1280×720） | Android 真机（480×752dp） |
|---|---|---|
| 今日活版时间轴 + 节点级独立「轨迹 ▾」 | 双期节点纵轴清晰，单节点独立展开/收起互不干扰，底部追踪专刊栏完整呈现 | 零溢出，节点独立轨迹顺畅展开 |
| 来源抽屉（默认折叠）+ 双向聚焦 + 停靠证据坞 | 右侧 276px 抽屉折叠/展开流畅，聚焦后左侧 2px `accentAi` 导引线与非命中退墨分明，单行防迷失条完整对齐 | 底部自适应抽屉按三组清晰呈现，点选自动收起并保留防迷失聚焦条与停靠证据坞 |
| 历史日有/无足迹自适应双 Tab | 有足迹日展示报刊下划线眉带与默认展开的原始足迹清单，无足迹日自动隐藏个人回顾 Tab | 同上，单行阅读印记与卡片左竖线层次分明 |
| 专题活档案 + 新建专题/问社区弹层 | 左侧 236px 专题轨 + 右侧 680px 正反方双栏光谱，玄漆/松烟深色对比度清晰 | 顶部紧凑专题胶囊带 + 单栏正反方光谱，弹层自适应底部呈现零遮挡 |

### 走查捕获并当场闭环修复的 5 项双端体验问题
1. **P0 — Android 端悬浮底栏遮挡底部输入坞（`AdaptiveWorkspaceShell` + `IntelligenceComposerDock`）**：移动端悬浮底栏曾直接压在「续问当前档案 / 全站随手问 / 联网 / 发送」行上方。修复后输入坞在移动未聚焦态自动预留 `68dp` 净空，输入框获得焦点时自动通知 `mobileChromeHiddenProvider` 隐藏悬浮底栏并取消净空，实机复拍底部输入坞与悬浮底栏完全解耦、零遮挡。
2. **P1 — 追问进行期无流式反馈 & 已完成追问缺少独立轨迹展开**：在日报/专题追问区补充 `_buildRunningQaPlaceholder` 展示实时 `EditorialLiveStepLedger` + 40ms `StreamingAiMarkdown` 流式回答，并为每轮已完成追问新增独立的 `轨迹 · N步` 折叠胶囊。
3. **P1 — 桌面端 `SourceFocusBanner` 单行对齐**：当宽度 ≥ 420px 时使用 `Row(Expanded + actions)` 保证防迷失聚焦条紧凑单行左右齐边，窄屏自动折行避免截断。
4. **P2 — 新建专题暗色主题输入框视觉精细化**：为「新建专题研究 / 全站随手问」弹层输入框显式补齐 `enabledBorder`、`focusedBorder(accentAi)` 与 `labelStyle`/`hintStyle`，在玄漆暗色主题下文字与边框清晰可读。
5. **P2 — 视觉细节去重**：移除「你的持续追踪专题 · 今日新进展」标题中与左侧 `FLucideIcons.star` 重复的 `★` 字符，以及新建专题提交钮中与 `FLucideIcons.sparkles` 重复的 `✦` 字符。

## 网络与配图超时分层双端走查（2026-12-22）

在 **Linux 原生桌面** 与 **Android 16 / API 36 模拟器（`Medium_Phone_API_36.0`）** 上使用最终代码运行双端集成走查：

- `apps/dejavu` 下 `flutter test -d linux --no-pub integration_test/image_reading_walkthrough_test.dart` 与 `flutter test -d emulator-5554 --no-pub integration_test/image_reading_walkthrough_test.dart` 均完整通过 `01-reader` 至 `15-return` 全部 15 个阶段；`browse_flow_test.dart` 两端均通过。
- Android 模拟器需在 `/data` 预留安装空间（本次清空旧用户数据）；SwiftShader 模式下 `RenderThread` 会段错误退出，改用 `-gpu host` 后稳定完成整轮走查。

### 审查发现并修复的问题

1. 消费端背压暂停不再计入 HTTP/2 数据块间隔；恢复时重置计时基准，避免长暂停误退役健康连接并降权地址。
2. 整体 deadline 超时不再因历史累计停顿触发连接退役或切换记录，保持健康连接供其他请求使用。
3. 复用进行中的握手时，各加入请求按自己的整体 deadline 等待，不再被其他请求的较长连接预算拖延。
4. HTTP/2 新连接握手预算改为使用同源最快已知握手历史（3–5 秒自适应），不再忽略路由历史。
5. 重定向后的 HTTP/1.1 跳失败同样回报传输失败证据。
6. 图片 `Priority` 头改为合法的 Structured Fields 真值简写 `i`，修正所有单测断言。
7. 将 HTTP/2 与 HTTP/1.1 重复的空闲/低速/整体看门狗抽为共享 `TransferWatchdog`，并把 `_Exchange` 拆为 `h2_exchange.dart`，主连接池文件降到 800 行以内。

`./tool/check.sh static`、`dart`（`discuz7_adapter` 84.24%）与 `app`（618 项）全部通过。

### 页面正文超时、页面重试与诊断字段复核（2026-12-22）

- 页面响应正文空闲下限设为 8 秒（仍不超过调用方接收超时），缩略图/原图保持 2–5 秒自适应；页面 GET 遇 `firstChunk`/`bodyStall` 时在连接池退役旧连接后经新连接自动重试一次，其他超时、POST、调试探针与取消请求不重试。
- 请求诊断 `error` 改为稳定分类（如 `timeout.bodyStall`、`connectionTimeout`），响应头到达即记录状态码与响应头，正文阶段失败仍保留已收到的元数据。
- 最终代码在 Linux 原生桌面与 Android 16 / API 36 模拟器重新跑通 `image_reading_walkthrough_test.dart`（`01-reader` 至 `15-return`）与 `browse_flow_test.dart`。`./tool/check.sh static`、`dart`（`discuz7_adapter` 84.28%）与 `app`（618 项）全部通过；Android 模拟器并行运行时曾导致依赖计时的测试超时，关闭模拟器后单独及全量复跑通过，无代码回归。

### 路由退避优化复验（2026-12-23）

Review 修复：

1. **过期历史污染 POP 归因（适配层）**：超过 24 小时的路由记录虽已失效，失败仍可能读取旧 `lastPop` 并降权同机房新对端。现仅在原记录仍存活时归因已知 POP，并补「stale peer history does not attribute failures to an old POP」回归。
2. **弱网回放退避断言**：`sustainedStalls` 的降权窗口由 45 秒更新为 5 分钟指数退避，回放与适配器单测同步验证 `remainingMs` 与 `deferredCandidates`。

验收：`./tool/check.sh static`、`discuz7_adapter` 单测与弱网回放测试通过。


## 端侧 OCR 常驻 worker 与双端走查（2026-12-22）

在 **Linux 原生桌面** 与 **Android 16 / API 36 模拟器（`Medium_Phone_API_36.0`，x86_64）** 上使用本地回环模型服务与最终代码运行 `reader_ocr_walkthrough_test.dart`（Tiny 预览、Small 原图升级、Tiny 原图缓存复用、帖内查找、全局搜索与画廊）。

- Linux 与 Android 默认配置均完整通过 `01-small` 至 `06-gallery-12`，`calls` 为 `tiny(preview) → small(sample) → tiny(sample)`，论坛图片请求数保持 4 次。
- 走查日志核对 Provider：Linux 随包 ORT 1.22.0 仅报告 `CPUExecutionProvider`；Android x86_64 报告 `NnapiExecutionProvider,XnnpackExecutionProvider,CPUExecutionProvider`，引擎固定使用 `CPU`。Android ORT 1.23.2 的 XNNPACK 在 x86_64 模拟器与 arm64 真机的 PP-OCRv6 推理中均出现原生崩溃，因此不再启用 XNNPACK。
- 走查末尾通过 `service.diagnose()` 验证连续同模型运行 `sessionReused=true`，并核对诊断记录来源；复用后 Tiny 样图总耗时从 Linux 349 ms 降至 254 ms、Android 418 ms 降至 323 ms。
- 实测阶段耗时（CPU，含首次加载）：Linux Tiny 预览 517 ms（det 28 ms / rec 36 ms）、Small 原图 860 ms（det 185 ms / rec 184 ms）、Tiny 原图 349 ms（det 89 ms / rec 38 ms）、复用 254 ms；Android x86_64 Tiny 预览 711 ms（det 32 ms / rec 48 ms）、Small 原图 1053 ms（det 208 ms / rec 250 ms）、Tiny 原图 418 ms（det 108 ms / rec 60 ms）、复用 323 ms。

### 走查发现并修复的问题

1. `reader_ocr_walkthrough_test.dart` 仍按设置页拆分前的 `OnDeviceSettingsPanel` 直接入口查找「本机文字识别」；改为从「端侧智能」首页进入 OCR 详情并匹配新标题「图片识别」。
2. Android x86_64 模拟器上 XNNPACK 运行 Small PP-OCRv6 模型时在 `libonnxruntime.so` DartWorker 线程触发 `SIGSEGV`，Xiaomi 16 arm64 真机也在 XNNPACK 路径触发同类原生崩溃；OCR 引擎因此固定使用 CPU Execution Provider，不再启用 XNNPACK，调试工作台只展示可用 Provider 与 CPU 运行诊断。
3. 引擎初始化模型时重复上报 `.05` 进度，已改为独立取消检查，不再重复发送进度。

## Dart 侧 OCR 固定开销基准与 P0 优化（2026-12-22）

在 Linux 桌面（Flutter 测试 JIT）新增 [`ocr_dart_benchmark_test.dart`](../apps/dejavu/benchmark/ocr_dart_benchmark_test.dart)，使用内置 `ocr_sample.png`（1120×508）与 2 倍 JPEG 样本，预热 3 次、取 15 次中位数；P0 完成后以 30 次复测。基准仅覆盖 Dart 侧固定开销，不加载 ONNX 模型。

| 阶段 | 优化前 (ms) | 优化后 (ms) | 变化 |
|---|---:|---:|---:|
| 解码 PNG 样图 | 57.1 | 64.5 | 未改动（运行噪声） |
| 解码 2× JPEG | 59.5 | 59.1 | 未改动 |
| 检测预处理 | 12.2 | 9.4 | -23% |
| 识别预处理 24 行 | 5.4 | 3.7 | -31% |
| DB 后处理 | 3.8 | 3.4 | -10% |
| CTC Tiny 10 行 | 5.7 | 4.6 | -20% |
| CTC Small 10 行 | 14.8 | 12.1 | -19% |

P0 实现：

1. 解码后一次性得到紧凑 RGB `OcrImage`，检测与识别共用；`prepareOcrInput` 将裁剪、双线性缩放、BGR/NCHW 排布和 LUT 归一化融合为单遍，保持与原 `copyResize + getBytes + LUT` 逐字节一致的输出（新增等价性回归）。
2. 归一化 LUT 改为模块级常量；`OcrSession.runPrepared` 让预处理直接写入 ORT 输入张量，移除 Dart 侧 `Float32List` 分配与 `setAll` 拷贝。
3. DB 连通区域按最大 map 复用 `marked`/`queue` 缓冲，并在每次调用前清零；CTC 贪心解码单遍完成 argmax 与字符边界构建，去掉 `peaks` 列表和重复字符串转换。
4. worker 间图像字节改用 `TransferableTypedData`，避免 `SendPort` 额外复制。

`apps/dejavu/test/ocr_service_test.dart` 新增融合预处理与旧路径的等价性、复用缓冲清零和 DB 工作区复用回归，全部 20 项通过。

Linux 原生桌面使用本机 Tiny/Small 模型重新运行 `reader_ocr_walkthrough_test.dart`（`OCR_WALK_PORT=18237`）：全部通过，识别文本、搜索、画廊升级与缓存复用结果不变；CPU 总耗时 Tiny 预览 492ms（原 517ms）、Small 原图 780ms（原 860ms）、Tiny 原图 282ms（原 349ms）、会话复用 223ms（原 254ms）。


## OCR 解码、常驻摘要、预热与 TopK 后处理（2026-12-22）

在 Linux 桌面（Flutter 测试 JIT）用 `OCR_BENCH_ITERATIONS=30` 重跑 [`ocr_dart_benchmark_test.dart`](../apps/dejavu/benchmark/ocr_dart_benchmark_test.dart)，并补充平台解码、RGBA→RGB 转换、TopK 峰值解码与常驻摘要 worker 阶段：

| 阶段 | 优化前 p50 (ms) | 优化后 p50 (ms) | p95 (ms) |
|---|---:|---:|---:|
| 纯 Dart 解码 PNG 样图 | 57.1 | 55.7 | 62.2 |
| 平台解码 PNG 样图 | — | 4.7 | 7.2 |
| RGBA→RGB（PNG 样图，worker 内） | — | 2.4 | 3.8 |
| 纯 Dart 解码 2× JPEG | 59.5 | 56.4 | 62.7 |
| 平台解码 2× JPEG | — | 12.7 | 23.7 |
| RGBA→RGB（2× JPEG，worker 内） | — | 9.6 | 11.8 |
| 检测预处理 | 9.4 | 8.8 | 11.0 |
| 识别预处理 24 行 | 3.7 | 3.5 | 3.6 |
| DB 后处理 | 3.4 | 3.4 | 3.4 |
| CTC Small 30 行（全词表扫描） | — | 35.0 | 35.7 |
| CTC Small 30 行（TopK 峰值） | — | 0.09 | 0.28 |
| 常驻摘要 worker（单图） | — | 0.84 | 1.0 |

实现：

1. 非 AVIF 图像在 root isolate 用 `dart:ui` `ImageDescriptor` 平台解码（含 EXIF 方向），RGBA 经 `TransferableTypedData` 交 worker 白底合成并转紧凑 RGB；平台解码失败回退 worker 内 `package:image`，AVIF 仍走原生解码。PNG 样图解码从约 57 ms 降至平台解码 4.7 ms + 转换 2.4 ms。
2. 档案编解码改为同步；图片 sha256 改由常驻 `ImageDigestWorker` 计算，每张图不再派生临时 isolate。`OcrRunReport` 新增 `unattributedMs = wallMs - totalMs`，诊断 JSON 与调试工作台展示服务层未归属耗时。
3. 启用 OCR 后在空闲时（`runWhenIdle`）预热当前模型会话并执行一次空推理，跳过重复预热；禁用、切换模型或释放服务时取消待执行预热。
4. 识别输出经内嵌 238 字节 TopK ONNX 小图（`OcrTopK`）在 ORT 内完成每步 argmax，只向 Dart 暴露 `steps` 个索引与置信度；会话创建失败或输出异常时回退原全词表扫描。新增 `decodeLineFromPeaks` 与全词表 `decodeLine` 等价性、TopK 模型、RGBA 合成、平台解码与摘要 worker 回归测试（`ocr_service_test.dart`、`ocr_topk_test.dart`；无 ORT 动态库的环境自动跳过 TopK 模型测试）。

### 双端 OCR 走查与 review 修复（2026-12-22）

使用回环模型服务（清单校验通过的 PP-OCRv6 Tiny/Small 原始模型）在 Linux 原生桌面与 Android 16 / API 36 模拟器（`Medium_Phone_API_36.0`，x86_64，`-gpu host`）运行 `reader_ocr_walkthrough_test.dart`，两端均完整通过 `01-small` 至 `06-gallery-12`：调用序列为 `tiny(preview) → small(sample) → tiny(sample) → tiny(sample)`，论坛图片请求保持 4 次。

- Linux：Tiny 预览 338 ms、Small 原图 495 ms、Tiny 原图 219 ms、会话复用 159 ms（首次运行分别为 246 / 524 / 175 / 151 ms，存在运行波动）。
- Android 模拟器：Tiny 预览 383 ms、Small 原图 706 ms、Tiny 原图 266 ms、会话复用 234 ms。
- 真实模型验证 TopK 路径生效：Linux Tiny 7 行 `recDecode=1.223 ms`、Small 7 行 `recDecode=0.276 ms`，识别文本与预期一致。

Review 修复：

1. `_OcrWorkerClient._ensureStarted` 增加 `_starting` 合并，避免空闲预热与首次识别并发时重复 spawn OCR worker。
2. `OcrTopK.run` 在 `_run` 失败路径上先清空输出指针并纳入 `try/finally`，防止未初始化指针被释放或输出 OrtValue 泄漏。
3. Android 走查若设置 `OCR_WALK_OUT` 需使用模拟器可写路径，否则截图目录创建失败；走查本身不依赖该参数。

### 端侧智能设置页方案 B 双端走查（2026-12-22）

在 Linux 原生桌面（1280×720）与 Android 16 / API 36 模拟器（`Medium_Phone_API_36.0`，x86_64，393dp 宽）运行 `integration_test/on_device_settings_walkthrough_test.dart`，真实渲染 `SettingsPage`、首次引导瘦卡、菜单项、Hub、图片识字详情页、方案卡、模型明细展开、移除确认、缺失 Tiny 提示与样图区；仅模型传输用门闩替身。两端均完整通过 `01-guide` 至 `12-sample` 共 12 个状态截图，并复核截图。

同时用本地回环模型服务重跑 `reader_ocr_walkthrough_test.dart`：Linux 与 Android 均通过，调用序列 `tiny → small → tiny → tiny`，论坛图片请求保持 4 次（Android 日志 Tiny 490 ms / Small 649 ms / Tiny 269 ms / 会话复用 187 ms）。

走查发现并修复：

1. 桌面侧栏「端侧智能」副标题 `图片识字 · 画廊 Small（正文待补 Tiny）` 被单行截断，`_MeMenuRow` 支持 `subtitleMaxLines`，`on_device` 允许两行。
2. 手机 393px 宽方案卡「Tiny 单引擎全能」出现单字孤行，方案卡内边距改为 12、引擎行字号改为 10，双卡保持等高。
3. 手机模型明细行的下载/删除操作掉到说明下方且左对齐，按 `scale(14) * 16` 阈值判断窄屏并将操作区改為 `Align(centerRight)`。
4. 走查集成测试补充 `_StagedModels.remove` 清理已完成门闩，修复补齐 Tiny 时进度卡顿与静态分析 `use_super_parameters`。
### 端侧智能设置页双端复验（2026-12-23）

在 Linux 原生桌面（1280×720）与 Android 16 / API 36 模拟器（`Medium_Phone_API_36.0`，1080×2400）重新执行 `integration_test/on_device_settings_walkthrough_test.dart`，两端均通过 `01-guide` 至 `12-sample` 共 12 个状态截图，并逐张复核提示弹层、菜单进度、Hub、方案卡、模型明细、移除确认、缺失 Tiny 与样图区。

走查修复：移动端 Hub 顶栏已展示 `ON DEVICE / 端侧智能` 时正文重复显示 `ON-DEVICE INTELLIGENCE / 端侧智能`。`DeviceIntelligencePanel` 新增 `showHubHeader`，移动端设置子页关闭正文页头并保留「本机模型」徽标，桌面端保持原布局；补充移动端标题去重回归测试。

### 模型下载进度条与平滑度修复（2026-12-23）

排查发现 `EditorialAiHairline` 的 `determinateProgress` 填充位于 `Align` 的宽松约束中，`AnimatedFractionallySizedBox` 未指定 `heightFactor`，导致 `ColoredBox` 高度塌陷为 0，进度卡片与「我的」菜单仅剩 1px 轨道；同时百分比直接按分片更新。修复为 2px 轨道 + `heightFactor: 1.0` 实心填充，下载卡百分比与横条共用 240ms `standardCurve` 插值，`OcrService` 进度回调增加严格单调保护。`dejavu_ui_test.dart` 与 `on_device_settings_test.dart` 增加横条高度回归；Linux 设置走查截图 `06-progress` 确认卡片与菜单均正常显示 41% 蓝色进度横条。

### 骁龙 8 Elite Gen 5 开启识字即闪退（2026-12-25）

用户报告 Xiaomi 17 Ultra（SM8850，Android 17）开启图片识字后 1–2 秒闪退，之后每次启动都会闪退。现象与上游 ORT 1.23.2 的 SME 分派缺陷吻合：芯片只有 SME1，运行时却调用 SME2 内核，触发 `SIGILL`。尚未取得该设备的崩溃日志。修复与约束见[端侧推理原生崩溃防护](specs/architecture.md#端侧推理原生崩溃防护)。

- arm64 发布包：`libonnxruntime.so` 为 1.28.0，代码段与 Maven 官方 AAR 一致；清单无遥测组件；通过 16 KB 对齐检查。库体积由 19.3 MB 增至 28.6 MB。
- Android 16 / API 36 模拟器（x86_64）：`reader_ocr_walkthrough_test.dart` 单独运行时连续两次通过，覆盖 Small 与 Tiny 真实预热、正文、搜索和画廊，运行时为 1.28.0。另有一次与其他测试并行时，Small 画廊识别超过 35 秒而失败，当时磁盘 I/O 停顿约 30%；随后 Tiny 与 Small 交替识别 12 次均正常，未再复现。
- Linux 桌面（ORT 1.22.0）：同一走查通过。
- **未验证**：SM8850 或其他带 SME 的真机。模拟器为 x86_64，无法覆盖该指令路径。发布前需在此类设备上走一遍开启、样图测试、画廊识别与重启。

### 端侧智能合并引导双端走查（2026-12-25）

图片识字与语义搜索合并为一张首次引导卡后，在 Linux 原生桌面与 Android 16 / API 36 模拟器（`Medium_Phone_API_36.0`，x86_64）运行 `integration_test/on_device_settings_walkthrough_test.dart`，仅模型传输用门闩替身。两端均走完 `01-guide` 至 `12-sample` 共 14 个状态（新增 `01-guide-ocr-only`、`02-started`），并复核引导卡两项全选、取消语义搜索、下载提示条与 Hub 截图。

Linux 另用本地回环模型服务运行 `semantic_search_walkthrough_test.dart`：搜索页点「启用语义搜索」弹出同一张卡（只含语义搜索），真实模型下载、整理与两种搜索均通过，18 张截图。

走查环境说明：模拟器两次安装 debug 包报 `INSTALL_FAILED_INSUFFICIENT_STORAGE` 或无法启动，后一次 `/data` 只剩 569 MiB；只读重启并断网后通过。带 `ON_DEVICE_WALK_B64` 的一次虽显示通过，日志却只有 `01-guide` 一个标记（原因未查明），不计入结果；改用 `ON_DEVICE_WALK_HOLD` 直接取出 14 张截图核对。

### 合并引导 review 与完整应用双端走查（2026-12-25）

新增 `integration_test/device_guide_walkthrough_test.dart`：启动整个应用，灌入 9,223 条楼层的私有快照，用上游真实下载走过升级用户引导、「稍后」后不再弹出、两项合并引导、在帖子里点「查看进度」、取消下载和两项一起开启。Linux 与 API 36 模拟器（x86_64）均通过，7 张截图逐张看过。安卓另以真实模型跑通 `semantic_search_walkthrough_test.dart`，并用最终代码重跑 `on_device_settings_walkthrough_test.dart`；Linux 重跑 `semantic_app_walkthrough_test.dart`。

修复，前四项先有失败的测试：

1. 离开「我的」后点提示条的「查看进度」没有反应，因为设置页已随标签销毁。
2. 数据库繁忙时连点语义搜索开关会叠出两张引导卡。现在只开一张，最多等 0.3 秒。
3. 整理途中暂停后马上继续，可能要再等到 3 分钟间隔结束才接着整理。
4. 检索时发现索引损坏并清空后，没有安排重建，仍显示已就绪。
5. 示例从「精确」切到「相似」时两段文字短暂重叠，改为先淡出再淡入。

模拟器联网后应用商店会自动更新并占满 `/data`，走查前先停用；开机时的 System UI 无响应弹窗需先关掉，否则会挡住截图。
