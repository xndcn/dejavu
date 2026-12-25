# AGENTS.md — Dejavu 开发与协作指南

Dejavu 是面向 4D4Y（Discuz! 7.2，GBK，全站需登录）的**纯客户端、离线优先、出版级阅读质感、AI Native** 跨平台客户端（一期：Android + Linux 桌面，Dart 3.10+ / Flutter Pub Workspace）。

> 修改任意模块前，先查下方双向索引并阅读对应 `docs/specs/`；完成行为或文件变更后，必须同步更新对应 spec 的实现锚点与契约，并运行 `./tool/check.sh` 验收。

---

## 1. 架构与工程红线

### 1.1 Monorepo 分层与单向依赖

```text
apps/dejavu (组合根 · Riverpod 3 + go_router + Android/Linux)
 ├── packages/dejavu_ui          (Flutter + forui + flutter_animate · 无业务逻辑/网络)
 ├── packages/linux_secret_store (纯 Dart secret-tool 联邦实现 · 免 libsecret-1-dev)
 ├── packages/forum_store        (纯 Dart · Drift v7 · 19 表 / SWR / 删改校正 / 预取 / 淘汰)
 │    ├── packages/ai_core       (纯 Dart · LLM / P1 工坊 / Q1 会话 / 昨日回顾 / 关注雷达 / 社区专题)
 │    └── packages/forum_core    (纯 Dart · 零外部依赖 · 领域模型 / Canonical Content IR)
 └── packages/discuz7_adapter    (纯 Dart · Dio / Isolate Gzip+GBK+HTML / 视频识别)
      └── packages/forum_core
```

### 1.2 核心架构约束
- **纯 Dart 隔离**：`forum_core`、`discuz7_adapter`、`ai_core`、`forum_store` 严禁引入 `package:flutter`，保证毫秒级 `dart test` 回归与 `≥ 80%` 行覆盖率门禁。
- **一源三用 Content IR**：4D4Y 原始 HTML 在 Isolate 中单次完成 Gzip 解压 + GBK 解码 + DOM 解析，统一产出 `Content`（8 Block + 5 Inline），同时服务 UI 渲染、`contentHash` 编辑检测与 LLM `PostCompressor`；禁用运行时 HTML 富文本插件。
- **4D4Y 协议事实**：全程固定桌面 UA（`kDiscuzDesktopUserAgent`）；登录态必须靠 HTML DOM 特征判定（`PageGuard`），不可信任 HTTP 状态码；明文密码仅在内存求 UTF-8 MD5，绝不落盘。
- **单事务一致性与缓存安全**：`PageReconciler` 在单事务内校正编辑与 `(lo, hi)` 严格区间内删除；`CacheEvictor`（默认 200 MiB）按最久未读整帖淘汰，只淘汰 `post_cache` 与 `thread_page`，阅读足迹、AI 归档、追问会话、提示词、关注主题和用量账本均保留。
- **正文页本地优先 + 单飞**：UI 读帖子页只用 `watchThreadPage` / `loadThreadPage`，先挂本地或预取页再后台复核；同页在途请求经 `ForumRepository` 单飞合并（引用计数取消、预取升级、强制刷新不复用已发出请求）。列表、搜索、楼层定位与成员资料同样合并；所有论坛请求经 `RequestScheduler`。应用层直接调 `refreshThreadPage` 须先读本地并登记白名单（`network_access_rules_test.dart`）。新增取数入口按 `docs/specs/cache.md` 检查清单执行，并在测试中断言请求次数。
- **首屏关键路径**：主内容查询最先入队；全帖/全表读取、次要订阅与重计算不得早于主内容首帧，经 `runWhenIdle` / `IdleSlicer` 推迟（禁用 `scheduleTask(Priority.idle)`，它在动画期间空转、在测试中死循环）；只需概览时用 `loadCachedThreadOutline` / `selectOnly` 投影；`build()` 与滚动回调只做记忆化后的增量工作。详见 `docs/specs/perf.md` 红线与检查清单。
- **AI 可控与安全**：所有 LLM 请求必须支持 `LlmCancelToken`（取消立即断连并保旧摘要）、受日/月 Token 预算约束、记入用量账本；异常与日志自动脱敏 API Key / `Bearer`。
- **仓库卫生**：严禁提交 `research/`、`*.secret`、`*.key`、`*.cookies`、`.env*` 或未脱敏 HTML 样本；Fixture 必须通过 `tool/scrub_fixture.dart --verify`。

---

## 2. UI/UX 出版级设计原则

美学定位：**Digital Broadsheet meets Precision Studio（数字精装报刊 × 精密阅读工作台）**，以 `DejavuThemeTokens` 为单一真相源桥接 Material 与 `forui`（详规见 `docs/ui-design.md`、`docs/interaction-spec.md`）。

### 2.1 核心原则
1. **排印即界面**：以字号阶梯、字重、行高（正文 `1.72`）、字距与留白建立层级；正文与简报**严格锁定 `680px` 最大阅读测度**；真实打包 12 份 OFL 字体（`DejavuSans` / `DejavuSerif` + 内嵌 `DejavuSerifCJK` / `DejavuMono` 等宽数字）。
2. **双声道色彩语义**：**社区原声**用 `accentPrimary`（素宣朱砂 / 松烟琥珀 / 玄漆珊瑚银朱），**AI 情报**严格限定 `accentAi`（素宣花青 / 松烟天水碧 / 玄漆景泰星蓝），用户扫一眼即分清原帖与 AI 提炼（详规见 `docs/specs/color-themes.md`）。
3. **15-Token 语义基线、中国传统色三主题与双标对比度门禁**：素宣 `xuanPaper`（亮）、松烟 `songYan`（暗）、玄漆 `xuanQi`（暗）按东方器物材质独立调校，当前收拢为 15 个存储色彩 Token（精简基线而非硬约束；如设计确需新增 Token 须经 Owner 审核）；正文对比度 `≥ 11:1`（WCAG AAA，实测 `13.5:1–15.8:1`）且 APCA `Lc ≥ 86`，次要文本、淡墨元信息、双声道强调色与实心按钮前景（`inkOnAccent`）均 `≥ 4.5:1`（WCAG AA，单测守护）；论坛 HTML 原色经 `color_contrast.dart` 在 HSL 空间自动校正至 `≥ 4.8`。
4. **表面阶梯与光学精密感**：放弃厚重阴影，使用 4 级亮度阶梯 + `1px` 发丝线；暗色主题（松烟 / 玄漆）浮层顶边 `1px` 微高光（`#FFFFFF @ 8%`），亮色主题（素宣）浮层柔和纸面落影；全站统一 **`forui` 1.5px 线性 Lucide 图标（`FIcons`）**，全站零原生 Material Slider/Switch（统一用 `dejavu_ui` 定制原语与 `showEditorialAdaptiveSheet`）。
5. **双端各自原生（三档自适应）**：
   - `Compact (< 760px)`：单栏沉浸 + 折叠报头 + 自动隐匿悬浮底栏 + 柔渐隐底幕 + 拇指胶囊 + 弹簧阻尼横滑手势；
   - `Medium (760–1199px)`：Icon Rail (`64px`) + Master-Detail 双栏 + 可点外部遮罩的右侧 AI 抽屉；
   - `Expanded (≥ 1200px)`：无边框 `40px` 标题栏 + 侧导航 + 可拖拽三栏工作台（正文区 ≥ `380px` 防挤压保护）+ 待机杂志扉页封面 + 全键盘快捷键。
6. **零跳变与跟手物理**：
   - 向上插页通过顶部可见楼层 `GlobalKey` + 最多 20 帧残差校正（`≤ 0.5px`）消除视口跳动；长竖图正文夹紧至 `480px`；
   - SWR 拉回更新绝不强行顶换视口，以非侵入式内联/悬浮胶囊提示合入；
   - AI 流式输出经 `40ms`（~25Hz）防抖合批渲染；跳楼播放 `650ms` 脉冲并浮现 `← 返回 #X 楼` 胶囊；
   - 快捷键遵守焦点与弹窗安全铁律（输入框聚焦时屏蔽单键；`Esc` 严格逐层关闭：画廊/弹窗 → 失焦 → AI 侧栏 → 退回列表）；尊重系统 `disableAnimations`。

### 2.2 绝对禁止（Anti-Patterns）
- ❌ 默认 Material 味：裸用默认紫蓝、`Card` 阴影堆叠、`ElevatedButton`、原生 `Slider`/`Switch`、粗钝 `Icons.*`。
- ❌ 廉价 AI 炫技风：彩虹渐变边框、发光玻璃卡片、旋转星星贴片装饰。
- ❌ 破坏阅读秩序：桌面正文拉宽超 `680px`、宽屏未选帖时留白板死区、字体悬空回退系统默认字、320px + 1.5x 字号缩放横向溢出、伪造 `00:00` 发帖时间。

---

## 3. `docs/specs/` ↔ 代码双向索引

> 顶层基线：`docs/{architecture,ui-design,interaction-spec,implementation-plan,validation}.md` · `docs/specs/index.md`

| `docs/specs/` | 源码路径 | 核心范围 | 测试 |
|---|---|---|---|
| `architecture.md` | `pubspec.yaml`, `analysis_options.yaml`, `tool/`, `packages/linux_secret_store/` | 工作区边界、门禁、脱敏、Secret 联邦 | `./tool/check.sh` |
| `forum.md` | `packages/{forum_core,discuz7_adapter}/` | 领域模型、Content IR、Discuz7/GBK/视频 | 同包 `test/` |
| `storage.md` | `packages/forum_store/`（除 `ai_stores.dart`） | Drift v7 · 19 表、SWR、删改校正、预取、淘汰 | `forum_store/test/forum_store_test.dart` |
| `cache.md` | `forum_store/lib/src/{single_flight,memory_cache,forum_repository,prefetcher,request_scheduler}.dart`, `apps/dejavu/lib/features/{reader,profile}/` | 本地优先、键控单飞、缓存有效期、取数检查清单 | `forum_store/test/request_coalescing_test.dart`, `apps/dejavu/test/{network_access_rules,reader,compose}_test.dart` |
| `perf.md` | `apps/dejavu/lib/core/deferred_work.dart`, `apps/dejavu/lib/features/reader/minimap_outline_loader.dart`, `forum_store/lib/src/{forum_repository,prefetcher,cache_evictor,reparser}.dart` | 首屏关键路径、空闲推迟/急需提前、概览读取、批量重解析、预取判定、启动与淘汰 | `forum_store/test/read_path_test.dart`, `apps/dejavu/test/{deferred_work,minimap_outline,thread_minimap}_test.dart` |
| `semantic-search.md` | `forum_store/lib/src/semantic/`, `apps/dejavu/lib/core/{semantic/,semantic_service,device_guide,model_store,power_state}.dart`, `apps/dejavu/lib/features/search/similar_{search,threads}.dart`, `apps/dejavu/lib/features/reader/similar_threads_footer.dart`, `apps/dejavu/lib/features/{settings/semantic_*,debug/debug_semantic_*}.dart` | 语义搜索模型、独立向量库、后台整理、精确/相似、相似主题与以帖搜帖、初次引导、评测 | `forum_store/test/semantic_*_test.dart`, `apps/dejavu/test/{semantic_*,similar_threads,on_device_guide}_test.dart`, `apps/dejavu/benchmark/` |
| `ai.md` | `packages/ai_core/`, `forum_store/lib/src/ai_stores.dart` | PromptRegistry、4 视角、持久追问、三核情报、账本 | `ai_core/test/`, `forum_store/test/ai_stores_test.dart` |
| `color-themes.md` | `packages/dejavu_ui/lib/src/tokens.dart`, `apps/dejavu/lib/core/{app,settings_state}.dart` | 15-Token 语义体系、素宣/松烟/玄漆三主题、双标门禁、迁移 | `dejavu_ui/test/dejavu_ui_test.dart`, `apps/dejavu/test/{settings,feed}_test.dart` |
| `design-system.md` | `packages/dejavu_ui/`, `apps/dejavu/assets/fonts/` | 12 字体、排印、Forui 桥接、四卡色卡与原语 | `dejavu_ui/test/`, `apps/dejavu/test/font_assets_test.dart` |
| `app-shell.md` | `apps/dejavu/lib/{main.dart,core/,features/{auth,command_palette}/}` | 入口/路由/DI、三档壳层、窗口、快捷键、登录 | `apps/dejavu/test/{shell,keyboard_shortcuts,login_page}_test.dart` |
| `feed-reader.md` | `apps/dejavu/lib/features/{feed,reader,gallery}/` | 列表/手势/SWR、IR 渲染、680px 画布、跳页、画廊 | `apps/dejavu/test/{feed,reader,scroll_perf_and_anchor,edge_regressions}_test.dart` |
| `ai-studio.md` | `apps/dejavu/lib/features/{ai_studio,settings}/` | Markdown 芯片、单帖 AI 室、日报追平与回顾（`daily_*.dart`）、提示词工坊、账本 | `apps/dejavu/test/{daily_catchup_hub,ai_studio,settings}_test.dart` |

> 跨 Spec 约束：`packages/{forum_core,discuz7_adapter}` 同受 `architecture.md` 约束；`linux_secret_store` 同受 `app-shell.md` 约束；`ai_stores.dart` 同受 `storage.md` 约束。

---

## 4. 质量门禁与验证命令

- **全量门禁（提交前必跑）**：`./tool/check.sh`
  - 依次执行：`dart format --set-exit-if-changed` → `flutter analyze` → `dart run tool/scrub_fixture.dart --verify` → 四个纯 Dart 包单测+覆盖率 → `dejavu_ui` / `apps/dejavu` 测试+覆盖率 → `dart run tool/check_coverage.dart`（4 个纯 Dart 包行覆盖率均须 `≥ 80%`，忽略 `.g.dart`/`.freezed.dart`）。
- **静态分析规范**（`analysis_options.yaml`）：开启 `strict-casts`、`strict-inference`、`strict-raw-types`、`avoid_print`、`unawaited_futures`、`prefer_single_quotes`、`prefer_const_constructors`。
- **单包快速验证**：
  - 纯 Dart 包：`cd packages/<pkg> && dart test`
  - UI / App：`cd packages/dejavu_ui && flutter test` 或 `cd apps/dejavu && flutter test test/<file>_test.dart`

- 新增或修改 AI 工作流时，通过 `AiStageProgress` 和 `EditorialStageProgressCard` 展示真实的阶段、页数、篇数或分段数。论坛同步、预窥及 LLM 调用沿同一操作传递取消信号。
