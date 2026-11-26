# Dejavu 规格说明索引（Spec ↔ Code 双向映射）

> 维护规则：每完成一个里程碑任务项，必须同步更新对应 spec 文档中的「实现锚点」与行为约束，确保文档与代码始终一致。

## 顶层设计基线
- [系统架构设计](../architecture.md)
- [出版级 UI 设计系统](../ui-design.md)
- [交互与动效规范](../interaction-spec.md)
- [敏捷可执行开发计划](../implementation-plan.md)
- [全链路验证与品质自检报告](../validation.md)

## 模块级 Spec 索引

| Spec 文档 | 负责范围 | 主要代码目录 | 状态 |
|---|---|---|---|
| [系统架构与工作区边界](architecture.md) | Pub Workspace、依赖方向、门禁与安全卫生 | `pubspec.yaml`, `tool/`, `packages/`, `apps/dejavu/` | 生效（M0–M5.4） |
| [论坛契约与 Discuz7 适配器](forum.md) | 领域模型、Content IR、4D4Y 协议、视频识别与 Fixtures | `packages/forum_core/`, `packages/discuz7_adapter/` | 生效（M1.1–M1.2） |
| [本地存储与响应式同步](storage.md) | Drift 9 表、删改校正、预取调度、缓存淘汰与生命周期持久化 | `packages/forum_store/` | 生效（M1.3 & M2.5） |
| [AI 核心引擎](ai.md) | LLM Provider、单帖总结、热帖雷达、每日简报与 Token 账本 | `packages/ai_core/`, `packages/forum_store/` | 生效（M2.1–M2.5） |
| [出版级设计系统](design-system.md) | Paper/Obsidian 双主题、字体资产、Forui 桥接与触感交互原语 | `packages/dejavu_ui/`, `apps/dejavu/assets/fonts/` | 生效（v2.0 交互重构） |
| [应用外壳与桌面工作台](app-shell.md) | 三档自适应壳层、柔渐隐底幕、双栏淡切、快捷键、`Ctrl+K` 与 `?` 速查 | `apps/dejavu/lib/core/`, `features/auth/`, `features/command_palette/` | 生效（v2.0 交互重构） |
| [列表、阅读画布与媒体画廊](feed-reader.md) | 折叠双层报头、横滑手势、非侵入式新动态胶囊、只看楼主、跳回胶囊与定制排印/跳页抽屉 | `apps/dejavu/lib/features/feed/`, `features/reader/`, `features/gallery/` | 生效（v2.0 交互重构） |
| [AI Studio 与设置账本](ai-studio.md) | 摘要侧栏/建筑风 Sheet、每日简报去重主 CTA、热帖雷达、设置与 CSV 导出 | `apps/dejavu/lib/features/ai_studio/`, `features/settings/` | 生效（v2.0 交互重构） |
