# Dejavu 规格说明索引（Spec ↔ Code 双向映射）

> 维护规则：每完成一个里程碑任务项，必须同步更新对应 spec 文档中的「实现锚点」与行为约束，确保文档与代码始终一致。

> **存储约定**　论坛业务数据及其派生数据优先存入 SQLite。若要单独保存为文件，须先取得开发者明确确认。详见[持久化边界](storage.md#持久化边界)。

## 顶层设计基线
- [系统架构设计](../architecture.md)
- [出版级 UI 设计系统](../ui-design.md)
- [交互与动效规范](../interaction-spec.md)
- [敏捷可执行开发计划](../implementation-plan.md)
- [全链路验证与品质自检报告](../validation.md)

## 风险与未决问题

- [AI 日报 · 跨天未读回复可能漏报](risks-and-open-questions.md)（暂缓处理）

## 模块级 Spec 索引

| Spec 文档 | 负责范围 | 主要代码目录 | 状态 |
|---|---|---|---|
| [系统架构与工作区边界](architecture.md) | Pub Workspace、依赖方向、门禁与安全卫生 | `pubspec.yaml`, `tool/`, `packages/`, `apps/dejavu/` | 生效（M0–M5.4） |
| [论坛契约与 Discuz7 适配器](forum.md) | 领域模型、Content IR、4D4Y 协议、HTTP/2 选路与[离线弱网回放](forum.md#离线弱网回放)、视频识别与 Fixtures | `packages/forum_core/`, `packages/discuz7_adapter/` | 生效（M1.1–M1.2） |
| [本地存储与响应式同步](storage.md) | Drift v35 · 38 表、回复提醒历史与未读、删改校正、预取调度、缓存淘汰与生命周期持久化 | `packages/forum_store/` | 生效（M1.3 & M2.5） |
| [缓存、请求合并与取数规则](cache.md) | 本地优先读取、键控单飞（引用计数取消 / 预取升级 / 强制取新）、各级缓存有效期、新增取数入口检查清单 | `packages/forum_store/lib/src/{single_flight,memory_cache,forum_repository,prefetcher}.dart`, `apps/dejavu/lib/features/reader/` | 生效（2026-12-16） |
| [首屏关键路径与后台工作调度](perf.md) | 主内容首帧优先、空闲推迟与急需提前（`runWhenIdle` / `IdleSlicer`）、全帖概览读取、批量重解析、预取只判定、启动并行与淘汰上界、红线与检查清单 | `apps/dejavu/lib/core/deferred_work.dart`, `apps/dejavu/lib/features/reader/minimap_outline_loader.dart`, `packages/forum_store/lib/src/{forum_repository,prefetcher,cache_evictor,reparser}.dart` | 生效（2026-12-16） |
| [AI 核心引擎](ai.md) | LLM Provider、4 视角单帖总结、列表微摘要、`ThreadQaService` 追问本帖、三核情报与 Token 账本 | `packages/ai_core/`, `packages/forum_store/` | 生效（v3.0 AI-Native） |
| [端侧语义搜索](semantic-search.md) | bge-small-zh-v1.5、独立向量库、后台整理、「精确 / 相似」开关与零命中预览、文末相似主题与以帖搜帖、公开与私有评测 | `packages/forum_store/lib/src/semantic/`, `apps/dejavu/lib/core/semantic/`, `apps/dejavu/lib/features/search/similar_{search,threads}.dart`, `apps/dejavu/lib/features/reader/similar_threads_footer.dart` | 生效（手机性能未测） |
| [AI 工作流评测](ai-evals.md) | 零 Token 门禁、真实服务、Inspect 盲审与私有回归 | `tool/eval_driver.dart`, `evals/`, `apps/dejavu/tool/simulated_forum/` | v1 |
| [Agent VFS、只读 SQL 语义层与虚拟 Shell](agent-vfs.md) | 全站生产 6 工具正交架构（`sql`/`sh`/`forum_sync`/`web_search`/`fetch_url`/`view_image`）、纯 Dart 虚拟 Shell、11 张 `v_*` 只读语义视图、`/me/` 个人知识库投影、调试沙盒、VFS 回归基准、真实论坛数据采集、脱敏与离线回放 | `packages/ai_core/lib/src/vfs/`, `packages/forum_store/lib/src/agent_sql_executor.dart`, `apps/dejavu/tool/`, `tool/scrub_forum.py`, `tool/replay_forum.dart`, `tool/bench_vfs_agent.dart` | 生效（Phase 2 全站生产） |
| [色彩系统与传统色主题](color-themes.md) | 15-Token 语义基线（新增 Token 须经 Owner 审核）、中国传统色三主题（素宣 / 松烟 / 玄漆）、WCAG 2.2 × APCA-W3 双标护眼校验、符号收拢契约、四卡印章色卡选择器与历史偏好迁移 | `packages/dejavu_ui/lib/src/tokens.dart`, `apps/dejavu/lib/core/{app,settings_state}.dart` | 生效（15-Token 传统色三主题） |
| [出版级设计系统](design-system.md) | 12 份 OFL 字体资产（含内嵌 `DejavuSerifCJK` 中文衬线体）、双端实时衬线主标题切换、七档排版节奏、Forui 桥接与全套定制触感/自适应弹层原语（色彩规范详见 `color-themes.md`） | `packages/dejavu_ui/`, `apps/dejavu/assets/fonts/` | 生效（v4.1 传统色三主题） |
| [应用外壳与桌面工作台](app-shell.md) | 三档自适应壳层（含 800px 窄窗防挤压与中屏 AI 遮罩）、窗口几何持久化、桌面无边框登录顶栏、严格分层 `Esc` 快捷键、`Ctrl+K` 与对称 `?` 速查 | `apps/dejavu/lib/core/`, `features/auth/`, `features/command_palette/` | 生效（v4.0 双端精修） |
| [列表、阅读画布与媒体画廊](feed-reader.md) | 折叠双层报头、列表速览、顶栏不遮挡内联/悬浮双态 SWR 提示、`j/k` 自动滚入视口、右键 AI 总结、内联 AI 脉络卡、沉浸顶部柔淡幕、桌面自适应弹窗与暗房画廊箭头 | `apps/dejavu/lib/features/feed/`, `features/reader/`, `features/gallery/` | 生效（v4.0 双端精修） |
| [AI Studio 与设置账本](ai-studio.md) | 4 视角摘要 + 追问本帖问答工作室、680px 阅读画布、昨日回顾、关注雷达、社区专题与提示词工坊、全定制设置与 CSV 导出 | `apps/dejavu/lib/features/ai_studio/`, `features/settings/` | 生效（v4.0 双端精修） |
