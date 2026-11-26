# Dejavu — 敏捷可执行开发计划与验收方案

> 版本：1.0  
> 日期：2026-11-26  
> 开发策略：**先架构契约与纯 Dart 核心闭环 → 再最小可扩展垂直切片 → 逐层叠加出版级 UI、AI 三件套与双端精修 → 严格执行多轮 Awwwards / Webby / FWA 品质自审**

---

## 1. 工程规范与持续质量门禁

### 1.1 目标仓库目录布局（`/home/xiong/workspace/dejavu`）

```text
dejavu/
├── pubspec.yaml                  # Dart Pub Workspace 根配置
├── analysis_options.yaml         # 严格 Lint 规则（全仓统一）
├── tool/
│   ├── check.sh                  # 一键全仓质量门禁（格式 + 静态分析 + 全部单测 + 覆盖率）
│   ├── check_coverage.dart       # 纯 Dart 核心包 >= 80% 行覆盖率强制校验
│   └── scrub_fixture.dart        # 真实页面脱敏与敏感字段残留校验
├── docs/
│   ├── architecture.md           # 架构设计文档
│   ├── ui-design.md              # 出版级 UI 设计系统规范
│   ├── interaction-spec.md       # 交互与动效规范
│   └── implementation-plan.md    # 本文档
├── packages/
│   ├── forum_core/               # 纯 Dart 零依赖：领域模型、Canonical IR、ForumAdapter
│   ├── discuz7_adapter/          # 纯 Dart：4D4Y 协议、Isolate 解析、VideoRecognizer、20 份 Fixtures
│   ├── ai_core/                  # 纯 Dart：LlmProvider、单帖总结、热帖雷达、每日简报、Token 账本
│   ├── forum_store/              # 纯 Dart：Drift 9 表、响应式 Repository、删改校正、预取与自动淘汰
│   └── dejavu_ui/                # Flutter：Paper/Obsidian Token、打包字体、Forui 桥接、出版级原语
└── apps/
    └── dejavu/                   # Flutter App（Android + Linux 单代码库）
        ├── assets/fonts/         # 打包 OFL 字体资产（Inter / Newsreader / JetBrains Mono 等）
        ├── lib/
        │   ├── core/             # 路由、DI 组合根、AppLifecycle、桌面窗口管理、快捷键中枢
        │   └── features/         # auth · feed · reader · ai_studio · gallery · command_palette · settings
        ├── test/                 # Widget / Golden / 控制器测试
        └── integration_test/     # Linux & Android 端到端与滚动性能集成测试
```

### 1.2 全局质量红线（每个里程碑结束前必过）
1. **静态零告警**：`dart format --output=none --set-exit-if-changed .` 与 `flutter analyze` 退出码 `0`。
2. **核心覆盖率**：`forum_core`、`discuz7_adapter`、`forum_store`、`ai_core` 四个纯 Dart 包行覆盖率均 `≥ 80%`（排除 `.g.dart`）。
3. **脱敏与安全扫描**：`dart run tool/scrub_fixture.dart --verify` 必须通过；禁止出现真实密码、cookie 或未脱敏 token。
4. **性能预算**：
   - Linux & Android Profile 模式下长帖快速滚动：Frame Build P90 `< 4ms`，Raster P90 `< 12ms`；
   - 向上插页锚点漂移 `≤ 0.5px`；
   - 320px 窄屏 + 1.5x 系统字号缩放零 `RenderFlex overflow`。

---

## 2. 分阶段敏捷开发路线（M0 → M5）

### Milestone 0：工程骨架、Fixtures 迁移与质量门禁（最小可扩展底座）
**目标**：搭建干净的 Pub Workspace、引入 20 份脱敏 fixtures、落地自动化检查脚本，确保后续每一次提交皆可自动化验证。

| 任务项 | 产出 | 验收标准 |
|---|---|---|
| M0.1 初始化 Dart Pub Workspace 与 6 个子包 | 根 `pubspec.yaml`、`analysis_options.yaml` 及各子包脚手架 | `dart pub get` 成功，包依赖方向符合架构约束 |
| M0.2 复用迁移 20 份脱敏 GBK Fixtures | `packages/discuz7_adapter/test/fixtures/`（保持原始 GBK 字节不破坏）+ `tool/scrub_fixture.dart` | `scrub_fixture.dart --verify` 通过，20 份文件校验完整 |
| M0.3 搭建本地门禁脚本 `tool/check.sh` 与 `check_coverage.dart` | 一键跑通 format / analyze / test / coverage | 空骨架下 `./tool/check.sh` 退出码 `0` |
| M0.4 准备 OFL 字体资产清单 | `apps/dejavu/assets/fonts/` 打包 `Inter`、`Newsreader`、`JetBrains Mono` 及中文排印配置 | Flutter 加载字体校验通过，无系统兜底悬空 |

---

### Milestone 1：纯 Dart 论坛协议、Content IR 与本地响应式存储引擎
**目标**：不启动任何 UI，先用 TDD 跑通从真实 4D4Y GBK HTML → Canonical IR → Drift 持久化 → 删改校正 → 预取调度的完整数据引擎。

| 任务项 | 所属包 | 验收标准 |
|---|---|---|
| M1.1 领域模型、Canonical IR 与校验器 | `forum_core` | 实现 8 Block（含增强 `EmbedBlock` + `VideoPlatform`）+ 5 Inline、`Content.validate()`、紧凑稳定 JSON Codec、`plainText()`、`ForumAdapter` / `WritableForumAdapter` 与类型化异常；单测覆盖率 ≥ 85% |
| M1.2 Discuz7 登录、会话守卫与解析器 | `discuz7_adapter` | 实现桌面 UA `HttpClientFactory`、手动单次 Gzip + `Isolate.run` GBK 解码、`logging.php` 登录、`div#umenu` 守卫、`forumdisplay`（Discovery/B&S/Hot/Digest/Subforum/Sticky）、`viewthread` / `redirect`、`VideoLinkRecognizer`（B站/YT/抖音/直链）、Buy & Sell 轻信号提取；**20 份真实 Fixtures 全部通过金标与 `Content.validate()` 校验** |
| M1.3 Drift 9 表与响应式同步仓储 | `forum_store` | 实现 9 张表、单事务 `PageReconciler`（`sortKey` 区间删楼判定、重叠页抑制、规范 `contentHash` 编辑判定）、`RawHtmlReparser`、`watch*` 响应式流 + SWR 校验策略、统计快照写入、`RequestScheduler` + `Prefetcher` 闭环、`CacheEvictor`（200 MiB）与 `HistoryPruner`；单测覆盖率 ≥ 85% |

**M1 实弹验证**：使用测试账号在本地运行只读 smoke 脚本，验证真实登录、Discovery/Buy & Sell 列表、多页帖、末页定位、引用 `findpost` 定位、附件图地址与退出全绿。

---

### Milestone 2：纯客户端 AI Native 三件套引擎（`ai_core` + 存储闭环）
**目标**：完整交付纯 Dart 的 AI 引擎（单帖总结、热帖雷达、每日简报 + Token 预算与账本），全部经本地模拟 OpenAI SSE Server 自动化验证。

| 任务项 | 所属包 | 验收标准 |
|---|---|---|
| M2.1 `LlmProvider` 与 `OpenAiCompatibleProvider` | `ai_core` | 支持 `CancelToken` 随时中断流式连接、动态 `GET /models`、`max_tokens`/`max_completion_tokens` 并发安全协商、256-token 推理安全连接测试、API Key 日志脱敏 |
| M2.2 `ThreadSummaryService`（单帖总结） | `ai_core` | 实现无损 `PostCompressor`、CJK 校准 `TokenEstimator`、单次/分段层级 Map-Reduce、增量更新与 `[n] → postId` 持久化映射、**Discovery 标准视角 + Buy & Sell 交易视角**双模板 |
| M2.3 `HotRadarService`（当前热帖推荐） | `ai_core` | Stage 1 本地零 Token 热度增速公式（`thread_stat_snapshot` + `orderby=heats`）+ Stage 2 可选 LLM 主题聚类与编辑部推荐语 + 缓存 TTL |
| M2.4 `DailyDigestService`（每日总结） | `ai_core` | 近 24 小时 Discovery + Buy & Sell 简报编排、结构化 `[T#]` 帖子直达引用、按 `yyyy-MM-dd` 持久化回看 |
| M2.5 Drift AI 存储与用量账本/CSV 导出 | `forum_store` | 实现 `SummaryStore`、`HotRadarStore`、`DailyDigestStore`、`UsageLedger`（按 feature 统计、日/月预算硬拦截、校准系数计算、标准 RFC 4180 CSV 导出）；`ai_core` 覆盖率 ≥ 90% |

---

### Milestone 3：出版级 `dejavu_ui` 设计系统与核心阅读流 MVP（最小可运行高质量版本）
**目标**：跑通 Android + Linux 双端「登录 → 版块浏览 → 丝滑正文阅读 → 画廊 → 视频卡片」核心闭环，落地双主题与桌面 Master-Detail 骨架。

| 任务项 | 所属包/模块 | 验收标准 |
|---|---|---|
| M3.1 `dejavu_ui` 双主题 Token 与 `forui` 桥接 | `packages/dejavu_ui` | 完整实现 **Editorial Paper** & **Obsidian Ink** 两套 `DejavuThemeTokens`（含暗色 1px 微高光与浅色柔和纸影）、同步生成 `FThemeData` 与 `ThemeData`、统一 Lucide (`FIcons`) 图标、排印阶梯、`DejavuMotion`、论坛原色对比度自适应器、无扫光呼吸骨架与空态组件 |
| M3.2 自适应外壳与桌面窗口管理 | `apps/dejavu` | 实现 3 档断点壳层（Compact 移动自动隐匿底栏 / Medium 双栏 / Expanded 自定义 `window_manager` 标题栏 + `FResizable` 三栏工作台 + **桌面待机杂志扉页封面**）与 `AppLifecycleListener` 阅读进度即时持久化 |
| M3.3 登录与会话抢跑恢复 | `features/auth` | 建筑感单栏登录、安全提问折叠区、有缓存秒进首页、全局 `expired` 防循环重登 |
| M3.4 Editorial Feed 列表体验 | `features/feed` | Discovery / Buy & Sell 切换、子版块与置顶弹层、最新/热门/精华、只看未读、三态阅读圆点、Buy & Sell 价格/已出微标、UCenter 真实头像（独立文件缓存 30 天 TTL / 500 MiB 上限 + 衬线字标回退）、150ms 意图预取、真实字节下载进度条、启动刷新「回溯」胶囊 |
| M3.5 出版级正文画布、媒体与画廊 | `features/reader`, `gallery` | 首楼杂志报头（含阅读时长估算）、680px 黄金测度、**`Aa` 排印微调浮层**、**Quick Page/Floor Scrubber 跳页器**、单正向 `SuperSliverList` 双向连续加载 + 前插锚点零跳动补偿、固定槽位渐进图 + 超长图 `480px` 夹紧与 `长图` 徽标 + 多图优雅排版、**Smart Video Embed Card**、暗房 Hero 缩放与下拉关闭画廊、`CodeBlock` 一键复制、`SelectionArea`、已编辑/已删除微标 |

> **🔍 质量门禁 #1（Mid-Project Award-Quality Audit）**：在进入 M4 前，对 Linux 与 Android 真实运行截图与交互录屏执行首轮 Awwwards / Webby / FWA 自检，重点排查“Material 默认感”、字体排印节奏、双主题对比度、滚动帧率与插页跳动，修复全部不足后再进入 M4。

---

### Milestone 4：AI Intelligence Studio 全面接入与桌面效率闭环
**目标**：将 M2 的 AI 三件套以出版级视觉与交互无缝融入桌面第三栏与移动端工作流，并补齐桌面全键盘驱动与命令面板。

| 任务项 | 所属模块 | 验收标准 |
|---|---|---|
| M4.1 单帖 AI 总结工作台 | `features/ai_studio` | 桌面端可折叠第三栏 / 移动端三段式拖拽 Sheet；`40ms` 帧合并流式渲染；支持随时点击停止生成；`[n]` 芯片点击精准跳楼并触发 `650ms` 柔光脉冲；支持 Discovery / Buy & Sell 视角切换与 `+X 新楼增量更新` |
| M4.2 AI 情报中心（每日简报 + 热帖雷达） | `features/ai_studio` | 精装电子报式「每日简报」（支持历史日期胶囊回看、原帖直达跳转）+「热帖雷达」（本地零 Token 瞬出榜 + 一键 LLM 聚类推荐语） |
| M4.3 桌面全键盘快捷键与 Command Palette | `features/command_palette` | `Ctrl+K` 瞬时命令面板（切版块/子版块/AI 简报/主题/跳楼/设置）；完整 `j/k`、`Enter`、`Space`、`s`、`g g / G`、`1/2/3`、`r`、`u`、`t`、`Esc` 快捷键与严格输入框焦点保护；`FContextMenu` 桌面右键菜单 |
| M4.4 设置中心、安全存储与 Token 账本页 | `features/settings` | 基于 `forui` 表单：主题与字体偏好、LLM Endpoint 预设 + 模型拉取 + 连接测速、API Key 安全存储与 Linux `libsecret` 降级选择、日/月预算进度环、分项用量统计与 CSV 导出、缓存体积展示与一键清理（自动触发后台淘汰与历史清理接线） |

---

### Milestone 5：全维度性能压测、双端实机验收与 Award-Quality 终极打磨
**目标**：逐项过检性能、边界稳定性、视觉微末细节，直到满足 Awwwards / Webby / FWA 自检 ≥ 90 分标准并输出可发布构建。

| 任务项 | 验收动作与标准 |
|---|---|
| M5.1 滚动与内存性能基线验证 | Linux & Android Profile 运行可变高度长帖压测：Build P90 `< 4ms`、Raster P90 `< 12ms`、前插页锚点误差 `≤ 0.5px`、连续翻看 20 帖无内存泄漏 |
| M5.2 极端布局与边界回归测试 | 320px 窄屏 + 1.5x 字号缩放、超长标题/用户名、离线断网、慢网刷新回溯竞争、空列表、全置顶页、流式生成中断、双栏跨窗联动已读态全自动化覆盖 |
| M5.3 真实双端构建与人工走查 | 输出 Linux Release Bundle 与 Android Release APK；对照完整交互清单走查桌面键鼠与移动手势 |
| M5.4 **终极 Award-Quality 自检循环** | 对照 `docs/interaction-spec.md §5` 的 5 大维度（视觉排印 / 动效物理 / 双端原生 / AI 融合 / 边角稳健）逐项打分并记录微调项，**持续迭代打磨直至 5 个维度全部 ≥ 90 分** |

---

## 3. 敏捷执行约定

- **每完成一个 Milestone**：执行 `./tool/check.sh`，补充或更新验证记录，确保仓库时刻处于可运行、可构建、可演示状态；
- **严格克制范围蔓延**：二期项（发帖/回帖、`media_kit` 直链内嵌播放、Cloudflare WebView 质询、本地 FTS5 搜索、其他论坛适配器）仅保留清晰的接口钩子，不在一期增加实现复杂度；
- **下一步启动动作**：文档确认无异议后，立即进入 **M0（搭建 Pub Workspace + 迁移 20 份脱敏 Fixtures + 建立自动化检查基线）**。
