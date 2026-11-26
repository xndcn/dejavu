# AI Studio、情报中心与偏好设置（`ai-studio`）

> 状态：M4.1–M4.2、M4.4 & 交互重构 v2.0 已全部实现  
> 核对日期：2026-11-27  
> 上游设计：[`docs/ui-design.md`](../ui-design.md) §6.4–6.5、[`docs/interaction-spec.md`](../interaction-spec.md) §1.2、§3–4

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| Studio Indigo 出版级 Markdown 渲染器（支持 `[n]` 跳楼芯片与 `[T#]` 简报芯片） | [`markdown_editorial_view.dart`](../../apps/dejavu/lib/features/ai_studio/markdown_editorial_view.dart) | `apps/dejavu/test/ai_studio_test.dart` |
| 单帖 AI 摘要工作室（桌面三栏侧栏 / 移动建筑风拖拽手柄三段式 Sheet、40ms 防抖流式输出、取消回退旧摘要、买卖评估视角切换） | [`thread_summary_panel.dart`](../../apps/dejavu/lib/features/ai_studio/thread_summary_panel.dart) | `apps/dejavu/test/ai_studio_test.dart` |
| AI 情报中心（每日简报去重单一主 CTA、14 天历史胶囊 + `01/02/03` 可点击看点卡 + 热帖雷达零 Token 阶段 1 与一键阶段 2 聚类推荐） | [`intelligence_hub_page.dart`](../../apps/dejavu/lib/features/ai_studio/intelligence_hub_page.dart) | `apps/dejavu/test/ai_studio_test.dart` |
| 偏好设置（Paper/Obsidian、BYO LLM 预设、`GET /models`、连接延迟检测、Linux `libsecret` 显式双选降级、清缓存保资产与登出） | [`settings_page.dart`](../../apps/dejavu/lib/features/settings/settings_page.dart) | `apps/dejavu/test/settings_test.dart` |
| Token 用量账本（日/月预算进度条、按功能分布、估算费用与 RFC 4180 CSV 导出） | [`usage_ledger_page.dart`](../../apps/dejavu/lib/features/settings/usage_ledger_page.dart) | `apps/dejavu/test/settings_test.dart` |

## 关键交互契约
- 流式 SSE Delta 通过 `40ms` 合并缓冲（~25Hz）批量提交 UI，防止高频逐字符重排掉帧。
- 生成期间底部固定提供「停止生成」按钮，中断后完整保留此前缓存的 `StoredSummary` 不被损坏文本覆盖。
- 点击任意 `[n]` 芯片通过持久化 `postIdsBySequence[n]` 定位目标楼层并播放 `650ms` Studio Indigo 柔光脉冲；移动端自动收起 Sheet 并浮现「`返回 #X 楼`」与「`回到 AI 摘要`」双上下文胶囊。
- 每日简报空态仅展示单一聚焦主 CTA，消除顶栏与空态按钮重复；已有简报后顶栏方呈现「重新生成」。
- Buy & Sell 版块默认选中「买卖评估」视角，Discovery 默认「标准讨论」，可随时切换并增量更新新楼层。
