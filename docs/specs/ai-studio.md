# AI Studio、情报中心与偏好设置（`ai-studio`）

> 状态：M4.1–M4.2、M4.4 & v3.0 AI-Native 工作室全面升级已实现  
> 核对日期：2026-11-27  
> 上游设计：[`docs/ui-design.md`](../ui-design.md) §6.4–6.5、[`docs/interaction-spec.md`](../interaction-spec.md) §1.2、§3–4

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| Studio Indigo 出版级 Markdown 渲染器（支持 `[n]` 跳楼芯片 + 悬浮原文摘录预览与 `[T#]` 简报芯片） | [`markdown_editorial_view.dart`](../../apps/dejavu/lib/features/ai_studio/markdown_editorial_view.dart) | `apps/dejavu/test/ai_studio_test.dart` |
| 单帖 AI 工作室（`脉络总结` 4 视角分析 + `追问本帖` 多轮带 `[n]` 溯源问答 + 语境推荐问题 + 单楼聚焦解读 + 40ms 防抖流式与取消保旧） | [`thread_summary_panel.dart`](../../apps/dejavu/lib/features/ai_studio/thread_summary_panel.dart) | `apps/dejavu/test/ai_studio_test.dart` |
| AI 情报中心（双发丝线报头每日简报 + 去重单一主 CTA + 热帖雷达 Top 01 领衔主卡、版块筛选与两阶段聚类推荐） | [`intelligence_hub_page.dart`](../../apps/dejavu/lib/features/ai_studio/intelligence_hub_page.dart) | `apps/dejavu/test/ai_studio_test.dart` |
| 「我的」精装个人档案室与分级设置（4D4Y `space.php` 档案、8 周阅读热力图、24h 节律、近期/全部足迹；桌面 Master-Detail / 移动二级推页承接外观排印、BYO LLM、`GET /models`、Linux `libsecret` 降级与缓存账号） | [`settings_page.dart`](../../apps/dejavu/lib/features/settings/settings_page.dart)、[`settings_subpages.dart`](../../apps/dejavu/lib/features/settings/settings_subpages.dart)、[`profile_widgets.dart`](../../apps/dejavu/lib/features/profile/profile_widgets.dart)、[`footprint_page.dart`](../../apps/dejavu/lib/features/profile/footprint_page.dart) | `apps/dejavu/test/settings_test.dart` |
| 他人成员档案弹层/抽屉（点击楼层头像零等待预览→SWR `space.php` 补齐、本帖只看 TA、本地交集含买卖区历史、跳转至作者主题列表） | [`member_dossier_sheet.dart`](../../apps/dejavu/lib/features/profile/member_dossier_sheet.dart) | `apps/dejavu/test/settings_test.dart` |
| Token 用量账本（含 `单帖脉络总结`/`追问本帖问答`/`热帖雷达聚类`/`每日社区简报` 分布与 RFC 4180 CSV 导出） | [`usage_ledger_page.dart`](../../apps/dejavu/lib/features/settings/usage_ledger_page.dart) | `apps/dejavu/test/settings_test.dart` |

## 关键交互契约
- 流式 SSE Delta 通过 `40ms` 合并缓冲（~25Hz）批量提交 UI，防止高频逐字符重排掉帧。
- 生成期间底部固定提供「停止生成」按钮，中断后完整保留此前缓存的 `StoredSummary` 不被损坏文本覆盖。
- 单帖工作室提供 4 种结构化分析视角（`综合脉络` / `争议与正反方` / `干货清单` / `买卖验机估价`）以及双模式切换至「追问本帖」交互式多轮问答；支持从阅读画布任意楼层长按/右键「问 AI 解读本楼」直达聚焦问答。
- 点击任意 `[n]` 芯片通过持久化 `postIdsBySequence[n]` 定位目标楼层并播放 `650ms` Studio Indigo 柔光脉冲；悬停/长按呈现原楼作者与摘录预览；移动端自动收起 Sheet 并浮现「`返回 #X 楼`」与「`回到 AI 摘要`」双上下文胶囊。
- 每日简报空态仅展示单一聚焦主 CTA；热帖雷达 Rank #01 采用领衔主卡视觉层级，并支持按 `全部版块 / Discovery / Buy & Sell` 与 AI 话题聚类即时过滤。
- 单帖摘要、追问与简报通过 [streaming_markdown.dart](../../apps/dejavu/lib/features/ai_studio/streaming_markdown.dart) 合批显示，文字到达只更新当前输出区。流式 Markdown 复用已换行的内容，每批继续解析尾行。替换文本或切换主题时重新排版，完成后由正式结果渲染可点击的引用。回归见 [ai_studio_test.dart](../../apps/dejavu/test/ai_studio_test.dart)。

- [档案首页](../../apps/dejavu/lib/features/settings/settings_page.dart)订阅读断点和本地阅读活动变更，手动刷新等待空间资料返回；失败时保留已有档案并显示错误。阅读占比的整数标签合计为 100%，汇总项和成员缓存交集在窄屏大字号下换行。
- [全部足迹](../../apps/dejavu/lib/features/profile/footprint_page.dart)按时间和主题 ID 稳定分页，每次加载 100 条。手机读帖返回保留列表、版块和关键词。[成员档案](../../apps/dejavu/lib/features/profile/member_dossier_sheet.dart)的「查看 TA 的主题」关闭档案并打开[主帖子列表](../../apps/dejavu/lib/features/feed/feed_page.dart)的作者视图。注册日与主题发表日按论坛日历字段显示。[回归测试](../../apps/dejavu/test/settings_test.dart)
