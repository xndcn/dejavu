# AI Studio、情报中心与偏好设置（`ai-studio`）

> 状态：M4.1–M4.2、M4.4、v3.0–v4.2 & v5.1 统一 AI-Native 情报双核工作台（两阶段日报漏斗 + 零 Token 全览条 + Run 级调试台）已实现  
> 核对日期：2026-12-07  
> 上游设计：[`docs/ui-design.md`](../ui-design.md) §6.4–6.5、[`docs/interaction-spec.md`](../interaction-spec.md) §1.2、§3–4

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| Studio Indigo 出版级 Markdown 渲染器（支持 `[n]` 跳楼芯片 + 悬浮原文摘录预览与 `[T#]` 简报芯片） | [`markdown_editorial_view.dart`](../../apps/dejavu/lib/features/ai_studio/markdown_editorial_view.dart) | `apps/dejavu/test/ai_studio_test.dart` |
| 单帖 AI 工作室（`脉络总结` 通用与扩展视角 + `追问本帖` 多轮带 `[n]` 溯源问答 + 语境推荐问题 + 单楼聚焦解读 + 40ms 防抖流式与取消保旧） | [`thread_summary_panel.dart`](../../apps/dejavu/lib/features/ai_studio/thread_summary_panel.dart) | `apps/dejavu/test/ai_studio_test.dart` |
| 统一 AI-Native 情报工作台（双核切换「日报 / 专题」、FT Live Blog 活版时间轴与节点级独立「轨迹 ▾」、底部持续追踪专题栏、历史日有足迹报刊下划线眉带切换「活版时间轴 / 个人回顾（原始足迹默认展开）」、桌面默认折叠来源抽屉与双向聚焦防迷失条、停靠证据坞、底部双行自增长输入坞与新建专题/问社区自适应弹层） | [`intelligence_hub_page.dart`](../../apps/dejavu/lib/features/ai_studio/intelligence_hub_page.dart)、[`intelligence_hub_widgets.dart`](../../apps/dejavu/lib/features/ai_studio/intelligence_hub_widgets.dart) | `apps/dejavu/test/ai_studio_test.dart`、`apps/dejavu/test/edge_regressions_test.dart` |
| 「我的」精装个人档案室与方案 C 设置工作台（4D4Y `space.php` 档案、GitHub 星期对齐 12/16 周热力图与零长按读数条、昼夜光带 24h 节律直方图、近期/全部足迹；关键词瞬时检索 + `2×2` 高频快捷控制带 + 三大工作台入口：模式 3 全画布排印预览与阅读行为双 Tab、AI 引擎/联网与提示词/用量预算三 Tab、本地缓存与账号） | [`settings_page.dart`](../../apps/dejavu/lib/features/settings/settings_page.dart)、[`settings_subpages.dart`](../../apps/dejavu/lib/features/settings/settings_subpages.dart)、[`typography_studio_panel.dart`](../../apps/dejavu/lib/features/settings/typography_studio_panel.dart)、[`profile_widgets.dart`](../../apps/dejavu/lib/features/profile/profile_widgets.dart)、[`footprint_page.dart`](../../apps/dejavu/lib/features/profile/footprint_page.dart) | `apps/dejavu/test/settings_test.dart` |
| 他人成员档案弹层/抽屉（点击楼层头像零等待预览→SWR `space.php` 补齐、本帖只看 TA、本地交集含买卖区历史、跳转至作者主题列表） | [`member_dossier_sheet.dart`](../../apps/dejavu/lib/features/profile/member_dossier_sheet.dart) | `apps/dejavu/test/settings_test.dart` |
| AI 用量分析与预算账本（原型 3 倒金字塔：`今日`/`近 7 天`/`本月` 切换、条件 80%/100% 警示条、三枚 KPI 卡含估值与 Prompt Cache 命中率、双水位护栏 + 内联预算/单价实时编辑、近 14 日堆叠趋势图、按功能/按模型分布切换与 0 次/探针折叠、RFC 4180 CSV 导出） | [`usage_ledger_page.dart`](../../apps/dejavu/lib/features/settings/usage_ledger_page.dart)、[`usage_analytics.dart`](../../packages/ai_core/lib/src/usage_analytics.dart) | `apps/dejavu/test/settings_test.dart`、`packages/ai_core/test/usage_analytics_test.dart` |

## 关键交互契约
- 流式 SSE Delta 通过 `40ms` 合并缓冲（~25Hz）批量提交 UI，防止高频逐字符重排掉帧。
- 生成期间底部固定提供「停止生成」按钮，中断后完整保留此前缓存的 `StoredSummary` 不被损坏文本覆盖。
- 单帖工作室按版块提供通用与扩展视角（`综合脉络` / `争议与正反方` / `干货清单` / `买卖验机估价`）以及双模式切换至「追问本帖」交互式多轮问答；支持从阅读画布任意楼层长按/右键「问 AI 解读本楼」直达聚焦问答。
- 点击任意 `[n]` 芯片通过持久化 `postIdsBySequence[n]` 定位目标楼层并播放 `650ms` Studio Indigo 柔光脉冲；悬停/长按呈现原楼作者与摘录预览；移动端自动收起 Sheet 并浮现「`返回 #X 楼`」与「`回到 AI 摘要`」双上下文胶囊。
- 情报工作台废除独立「关注雷达」Tab 与旧三套割裂流水线，收敛为顶栏双核切换（`日报` / `专题 N`）+ 右侧轻量操作区（`问社区 / 建专题`、`来源 (N)` 抽屉开关）。14 日日期标尺首位为「今日 · 增量」（绿点），有本地阅读足迹的历史日期附 `5px accentPrimary` 朱砂微点；选中今日时以 `1px` 左侧垂直活版时间轴串联当日多期增量，每期节点在各自头部独立展开/收起持久化 `轨迹 ▾`（互不覆盖），并在底部专属栏位展示有新进展的持续追踪专题；选中过去日期时，有足迹显示零外框报刊下划线眉带切换「活版时间轴」与「个人回顾（单行阅读印记 + AI 足迹脉络 + 已读剧情续报 + 未读遗珠 + 默认展开的原始足迹清单）」，无足迹则隐藏回顾 Tab。
- 来源抽屉桌面端默认折叠（`276px` 侧栏，移动端为底部自适应抽屉），按「你已读过的原帖 / AI 自主翻读与新发现 / 联网核实来源」分组；点选任意来源开启双向聚焦（匹配条目保留全对比度并点亮左侧 `2px accentAi` 导引线，其余柔和退墨至 `0.30` 透明度，正文顶常驻防迷失聚焦条，折叠抽屉后仍可见）；点击正文芯片或聚焦条「预览摘录」在底部双行自增长输入坞（支持「续问当前档案 / 全站随手问」、思考深度刻度胶囊与全站问一键「升格为专题档案」）上方停靠展示证据坞。
- 单帖摘要、追问与简报通过 [streaming_markdown.dart](../../apps/dejavu/lib/features/ai_studio/streaming_markdown.dart) 合批显示，文字到达只更新当前输出区。流式 Markdown 复用已换行的内容，每批继续解析尾行。替换文本或切换主题时重新排版，完成后由正式结果渲染可点击的引用。回归见 [ai_studio_test.dart](../../apps/dejavu/test/ai_studio_test.dart)。

- [档案首页](../../apps/dejavu/lib/features/settings/settings_page.dart)订阅读断点和本地阅读活动变更，手动刷新等待空间资料返回；失败时保留已有档案并显示错误。阅读占比的整数标签合计为 100%，汇总项和成员缓存交集在窄屏大字号下换行。
- [全部足迹](../../apps/dejavu/lib/features/profile/footprint_page.dart)按时间和主题 ID 稳定分页，每次加载 100 条。手机读帖返回保留列表、版块和关键词。[成员档案](../../apps/dejavu/lib/features/profile/member_dossier_sheet.dart)的「查看 TA 的主题」关闭档案并打开[主帖子列表](../../apps/dejavu/lib/features/feed/feed_page.dart)的作者视图。注册日与主题发表日按论坛日历字段显示。[回归测试](../../apps/dejavu/test/settings_test.dart)

## 阅读与生成

[三页情报工作台](../../apps/dejavu/lib/features/ai_studio/intelligence_hub_page.dart) 采用精装报头栏、双发丝线日期标尺、微动效三段切换与桌面悬浮微光反馈，主生成按钮固定于首屏报头区；打开时读取本地刊物、双色占比阅读印记与实时关注命中，关注雷达的主题动态简报置顶于命中流上方，显式同步或生成时展示确定性阶段进度条、停止与可用跳过操作。追更项带 Editorial Vermilion 新回复徽标并通过上次楼层 ID 恢复位置；历史社区刊期可打开旧每日简报。[数据装配](../../apps/dejavu/lib/features/ai_studio/forum_intelligence_source.dart) · [关注主题编辑器](../../apps/dejavu/lib/features/ai_studio/watchlist_editor.dart)

[单帖面板](../../apps/dejavu/lib/features/ai_studio/thread_summary_panel.dart) 恢复每帖独立的问答、动态追问和楼层映射，采用非对称问题气泡、Studio Indigo 左侧回答发丝线与桌面悬浮箭头微动效，支持编辑重问横幅、重试、带瞬态「已复制」反馈的复制与自适应确认新对话。页码、分段与生成状态可见，流式正文合批显示。点按 AI 动态追问卡直接生成，长按填入输入框微调。

[提示词工坊](../../apps/dejavu/lib/features/settings/prompt_workshop.dart) 按六类功能域（单帖阅读 / AI 情报中心 / 工具与联网策略 / 版块扩展 / 内部控制语 · 高级 / 工具定义与 Schema · 高级，默认开启交易扩展时共 41 项，关闭时 38 项）呈现全部生产提示词、内部控制语与全部 14 个 Agent 工具描述/JSON Schema，内置搜索框与「仅看已自定义」筛选、顶栏「查看全量拼装」总览面板（支持按运行场景与离线/端侧联网/原生联网模式拼装全部系统提示词、查看本次拼装模块链路、可选附带工具 Schema 并与出厂默认对比）、高级分组风险警示横幅、场景作用说明、未保存更改提示、变量芯片点击插入及说明图例、未知占位符实时警告、自动保护的输出格式约束折叠卡、工具 JSON Schema 二次确认解锁与实时语法/结构校验（校验失败禁用保存与预览）、变量替换预览（支持「当前草稿 / 对比出厂默认」切换与带反馈复制）、单项二次确认恢复默认及全局弹窗确认「全部恢复默认」。阅读偏好与提示词入口以独立分组卡片呈现在设置页，预窥默认开启。[设置入口](../../apps/dejavu/lib/features/settings/settings_subpages.dart) · [设置回归](../../apps/dejavu/test/settings_test.dart) · [情报与问答回归](../../apps/dejavu/test/ai_studio_test.dart)

- 2026-11-27 使用已登录的 4D4Y 会话和配置的模型端点实际验证了预窥与跳过、跨帖比价、从专题引用打开原帖以及跨帖恢复动态追问。[联调记录](../validation.md#三核情报与持久追问的真实联调)

- 手机上编辑关注词和追问时，弹层按系统键盘的实际遮挡高度缩小。关注主题的操作栏固定在可用区域底部，长表单可独立滚动；窄屏大字号下，关键词说明可换行。半展开单帖工作室的摘要空态也可滚动到生成按钮。[主题编辑器](../../apps/dejavu/lib/features/ai_studio/watchlist_editor.dart) · [单帖工作室](../../apps/dejavu/lib/features/ai_studio/thread_summary_panel.dart) · [窄屏键盘回归](../../apps/dejavu/test/edge_regressions_test.dart)
- 专题卡展开后，关联帖按正文宽度左对齐，逐行显示与正文一致的来源编号。提示词预览使用带标题的自适应面板，移动端设置子页提供可被辅助技术识别的返回按钮。[情报局](../../apps/dejavu/lib/features/ai_studio/intelligence_hub_page.dart) · [工坊](../../apps/dejavu/lib/features/settings/prompt_workshop.dart)

- 在同一次打开提示词工坊期间，重选场景保留当前输入和光标，切换场景再返回会恢复该场景的草稿。只有点击「保存」才写入自定义提示词并更新计数，确认恢复默认只清理当前场景。[工坊](../../apps/dejavu/lib/features/settings/prompt_workshop.dart) · [草稿切换回归](../../apps/dejavu/test/settings_test.dart)
- 窄屏编辑长关注主题时，标题最多显示两行并为「取消编辑」预留宽度，名称输入框保留完整文本。[编辑器](../../apps/dejavu/lib/features/ai_studio/watchlist_editor.dart) · [窄屏回归](../../apps/dejavu/test/ai_studio_test.dart)
- 追问编辑栏的替换说明和账本的预算、费用数字在窄屏按可用宽度换行。[追问编辑栏](../../apps/dejavu/lib/features/ai_studio/thread_summary_panel.dart) · [用量账本](../../apps/dejavu/lib/features/settings/usage_ledger_page.dart)

## 开发者调试工作台

[设置入口](../../apps/dejavu/lib/features/settings/settings_page.dart) 和命令面板按 Debug 构建或持久化解锁状态显示。连续轻触缓存与账号页版本条五次解锁，关闭时一并收起 HUD。桌面调试详情可用到 960 px，手机复用设置二级页。窄屏或大字号时，清理与退出登录按钮置于说明下方。[工作台](../../apps/dejavu/lib/features/debug/debug_workbench_page.dart) 采用出版级报头、单层工具栏与底发丝线双声道 Tab 导轨，提供概览与调度（含 5 层堆叠存储频谱、200 MiB 标尺水位与并发槽位灯）、缓存与 IR 透视（桌面 248 px 分组目录 Master-Detail + 一源三用流水线 + JSON/HTML 语法高亮与一键全屏放大）、4D4Y 网络与探针（含 28 槽网络/Isolate 耗时瀑布图与错误信标点、压缩率及头/HTML/JSON 子视图）、AI 追踪与沙盒（含 TTFT/流式瀑布图与上下文标尺）、Talker 状态流，全部弹窗采用自适应 `EditorialSheetContainer` 并支持脱敏 JSON 预览、瞬态复制反馈与本地保存。

[缓存透视](../../apps/dejavu/lib/features/debug/debug_cache_ir_tab.dart) 展示楼层原 HTML、IR、压缩文本（透视区横跨表目录和行列表，内部宽度达到 720 px 时三栏并排，更窄时上下对照，也可聚焦单栏）以及结构化字段级重解析 Diff 卡。点选楼层后视口定位到透视区，可返回原来选中的记录。目录版本取自当前 Drift 数据库。清理、写回与真实模型探针均需显式确认。五张用户资产表标注只读；只读预览和本地重放不产生用量。[AI 沙盒](../../apps/dejavu/lib/features/debug/debug_ai_lab_tab.dart) 可按帖子和视角分角色预览生产提示词与上下文预算占比，Trace 详情自动解码多角色消息与输出。[双主题窄屏与桌面工作台回归](../../apps/dejavu/test/debug_workbench_test.dart)

沙盒可载入一条完整脱敏 Trace 的多角色消息，临时修改模型、温度、输出限额和流式选项后确认重发。输入预览截断时拒绝还原不完整请求。单独回放已录制输出始终在本地运行。[DebugHub](../../apps/dejavu/lib/core/debug/debug_hub.dart) 扩容至 `30` 次完整 `AiRunTrace` 与 `100` 条 `LlmTraceEvent` 实时流式刷新并纳入诊断包导出；[AI 追踪与沙盒](../../apps/dejavu/lib/features/debug/debug_ai_lab_tab.dart) 与 [Run 检视器](../../apps/dejavu/lib/features/debug/debug_ai_run_inspector.dart) 提供「运行链路（Run）↔ 单次请求（LLM）」双视图切换、阶段耗时频谱条、垂直发丝时间轴（Stage / LLM Turn 多标签含按条折叠消息、思考链 Reasoning、工具请求、Markdown/原文切换 / Tool Call 入参本地时间注释与出参计数）、按功能/状态/关键词即时筛选，以及 `DebugCodeWell` 全屏大视窗检视器（全文搜索高亮 + Markdown 渲染 + 一键复制复盘报告）。开启开发者模式后，日报增量节点与单帖 AI 室结果页眉均提供低调直达按钮一键打开对应 `AiRunTrace` 弹层；日报增量条目底部默认折叠渲染「同期新帖全览 · 共 N 篇（AI 精选 M 篇）」（[DeltaScannedCatalogStrip](../../apps/dejavu/lib/features/ai_studio/intelligence_hub_widgets.dart)），支持按版块与分桶/未入选遗珠零 Token 过滤并点击直跳原帖。[工作台回归](../../apps/dejavu/test/debug_workbench_test.dart) · [情报回归](../../apps/dejavu/test/ai_studio_test.dart)

- [外观与阅读排印](../../apps/dejavu/lib/features/settings/settings_subpages.dart)提供「打开帖子时回到上次阅读位置」开关。手机二级页与桌面详情栏使用同一控件，点击[近期足迹](../../apps/dejavu/lib/features/settings/settings_page.dart)、[全部足迹](../../apps/dejavu/lib/features/profile/footprint_page.dart)或[成员档案中的已读帖](../../apps/dejavu/lib/features/profile/member_dossier_sheet.dart)时读取当前偏好。有断点且开启时续读，关闭时从首页打开。[设置回归](../../apps/dejavu/test/settings_test.dart)

- [排印预览与阅读行为](../../apps/dejavu/lib/features/settings/typography_studio_panel.dart)通过顶部双段切换清晰解耦「排印与实时预览（模式 3 全画布 680px 样帖 + 底部停靠三标签抽屉：`纸面主题` / `字号与节奏` / `配图排布`，严格收敛 6 项视觉排版设置，支持 `print_sample.png` 与矢量样图三图拼版/单列实时切换及暗色 82% 降亮预览）」与「行为、微图与扩展（续读开关、长帖微图导航、正文自动加载原图三态与交易版块扩展）」，与阅读器 `Aa` 共享状态源。
- [AI 引擎、工坊与账本](../../apps/dejavu/lib/features/settings/settings_subpages.dart)通过顶部三段切换拆分为 `引擎连接`（渐进披露折叠区收拢协议/推理强度/单次最大输出 Token，`AiEngineSettingsPage.openAtOutputLimit` 自动选中连接 Tab、展开高级参数并滚至 `OutputLimitField`）、`联网与提示词`（双擎联网、`{{user_interests}}` 独立就地保存与失焦持久化、提示词工坊入口）及 `用量与预算`（内联预算与单价护栏实时重算联动）。[设置页](../../apps/dejavu/lib/features/settings/settings_page.dart) · [设置回归](../../apps/dejavu/test/settings_test.dart) · [工作室回归](../../apps/dejavu/test/ai_studio_test.dart)
- [单帖工作室](../../apps/dejavu/lib/features/ai_studio/thread_summary_panel.dart)和[情报局](../../apps/dejavu/lib/features/ai_studio/intelligence_hub_page.dart)的截断提示显示本次请求额度，空间受限时操作按钮换到下一行。「调整输出上限」在手机和桌面均导航至完整的[AI 引擎与预算账本](../../apps/dejavu/lib/features/settings/settings_subpages.dart)，首次进入即滚动到输出上限字段，上方留出模型名的显示空间。与常规入口共用表单和「保存配置」，返回后可查看原来的摘要片段、追问草稿或刊期，再手动生成。未完成的最终摘要可当场阅读，也可切回已保存摘要。追问恢复原问题供修改发送，「换一批」达到专用额度时可单独重试。[双端交互回归](../../apps/dejavu/test/ai_studio_test.dart)

- 外观与本地存储设置面板同时承载图片流量偏好与缓存清理，流量说明沿用正文按钮「加载原图」的名称。源码见 [settings_subpages.dart](../../apps/dejavu/lib/features/settings/settings_subpages.dart)。图片与流量契约见 [应用外壳](app-shell.md#图片与流量)，磁盘和清理边界见 [应用侧配图缓存](storage.md#应用侧配图缓存)。

“我的 → 外观与阅读排印 → 交易扩展”保存本机偏好，缺省开启。关闭后，交易徽标、交易摘要入口、交易建议问题和工坊交易模板收起，新简报使用通用指令。历史估价摘要和用户模板保留，重新启用后恢复入口。4D4Y 的交易版默认选择估价，其他站点可以单独配置默认视角。[偏好](../../apps/dejavu/lib/core/settings_state.dart) · [设置开关](../../apps/dejavu/lib/features/settings/settings_subpages.dart) · [工作室回归](../../apps/dejavu/test/ai_studio_test.dart)

[单帖工作室](../../apps/dejavu/lib/features/ai_studio/thread_summary_panel.dart)的标题和操作按实际可用宽度换行。320dp、1.5 倍字号时，更新摘要与关闭按钮各自保留点击区域。工坊预览和视角标签使用当前注册定义。[窄屏开关与归档回归](../../apps/dejavu/test/ai_studio_test.dart)

足迹、关注编辑器和雷达共用[版块选择器](../../apps/dejavu/lib/core/board_scope_picker.dart)。普通点击切换至单个版块，开启“多选”后可增减版块，“全部版块”清除限制。生成定向简报遵守当前版块范围；历史简报仅在全部引用来源符合当前范围时显示。[足迹界面回归](../../apps/dejavu/test/settings_test.dart)

## 出版级进度轨迹、语义引用、单帖工作室精修与联网开关（v4.2）

- **进度交互（光学 B 发丝线 + 无框步骤轨迹 Plan A + A1）**：[单帖工作室](../../apps/dejavu/lib/features/ai_studio/thread_summary_panel.dart)与[情报中心](../../apps/dejavu/lib/features/ai_studio/intelligence_hub_page.dart)顶栏底边通过 `Stack` + `Positioned` 零占位叠印 `2px` [EditorialAiHairline](../../packages/dejavu_ui/lib/src/ai_progress_primitives.dart)（无界羽化游丝、流式低频呼吸、运行结束收笔定稿微光淡隐，无假百分比；[AiStepLedgerController](../../packages/ai_core/lib/src/step_ledger.dart) 的 `fraction` 亦严格单调非递减）；正文中以无外框 [EditorialLiveStepLedger](../../packages/dejavu_ui/lib/src/ai_progress_primitives.dart) 展示 `1px` 建筑纵轴时间线、实时走秒与单步跳过，首字到达时平滑收拢为单行校勘眉注；全部五大 AI 生成面（单帖总结、追问本帖、昨日回顾、关注雷达、社区专题）均持久化步骤列表（`steps` / `elapsedMs`），生成完成及冷重启重开归档后均可点击「轨迹 ▾」展开复查执行明细。
- **单帖 AI 工作室深度精修（[thread_summary_panel.dart](../../apps/dejavu/lib/features/ai_studio/thread_summary_panel.dart)）**：
  - **单行报头瘦身与下划线视角眉带**：顶部压缩为约 `46px` 单行报头（左侧 `脉络总结` / `追问本帖 N` 分段切换，右侧紧凑刷新或「新对话」与关闭按钮）；总结页 4 视角改为无胶囊下划线眉带，右侧聚合覆盖楼层数与复制摘要图标。
  - **新问顶置锚定（Turn-Top Pinning）与防遮挡**：运行中的无框步骤条直接挂载于当前活跃问题气泡正下方、流式回答正上方；发送新追问时将新问题气泡锚定至视口顶部并提供动态尾部净空，流式超出一屏时温和贴底跟随，用户手动上滑超过 `48px` 自动解除跟随并浮现「回到最新回复」胶囊；滚动区底边叠置 `20px` 线性渐隐幕。
  - **一行一问后续追问列表与总结↔追问联动**：总结正文下方固定展示本次总结同流生成的 3 条本帖专属追问（无「换一批」按钮以保持轻盈与零额外请求；老缓存或模型未输出尾标时静默降级为版块默认问题），「追问本帖」零轮空态同样优先复用该 3 条总结专属追问；追问对话底部展示会话动态追问并保留紧凑 `↻ 换一批` 按钮（轻点直发并自动切入 `追问本帖`、长按填入输入框微调），当系统软键盘弹起（`viewInsets.bottom > 0`）时追问页自动隐藏追问列表，保证 320dp + 1.5x 缩放下零遮挡零溢出。
  - **双行自增长精装输入坞与同槽形态变形钮**：首行独占全宽 `1–4` 行自增长多行输入框（桌面 `Enter` 发送 / `Shift+Enter` 换行），底行承载思考深度刻度胶囊、聚焦楼层芯片与右侧同槽变形动作钮（空输入静息 → 有字 `140ms` 点亮 `accentAi` 圆钮 → 生成期原地变形为 `■ 停止`）。
  - **桥接 α（总结页底部单行直问栏）与点击锁定证据坞**：总结页底部常驻单行直问输入框，提交即切入 `追问本帖` 并立即发起问答；单帖窄栏内通过 [AiEditorialMarkdownView](../../apps/dejavu/lib/features/ai_studio/markdown_editorial_view.dart) 关闭桌面 hover 弹窗干扰，点击 `[#n]` / `[↗ domain]` 芯片在输入坞正上方停靠展开紧凑证据坞（展示摘录、定位原楼 / 浏览器打开 / 追问此楼与关闭）。
- **宽幅情报页语义引用**：[intelligence_hub_page.dart](../../apps/dejavu/lib/features/ai_studio/intelligence_hub_page.dart) 继续支持三色语义胶囊（`[n]` / `[T#]` / `[W#]` / 内联 Markdown 链接）、桌面端 `150ms` 悬浮 [EditorialCitationPopover](../../packages/dejavu_ui/lib/src/citation_primitives.dart) 与移动端 [EditorialCitationEvidenceSheet](../../packages/dejavu_ui/lib/src/citation_primitives.dart) `‹ 1 / N ›` 翻页抽屉。
- **全站统一思考深度刻度胶囊（方案 A）与统一联网策略**：
  - 全站 6 类 AI 任务入口（单帖总结空态/顶栏/截断恢复栏、单帖追问底栏、情报日报报头、专题刷新操作区、情报底部输入坞、新建专题/全站问弹层）统一装配 [`AiEffortSelectorChip`](../../apps/dejavu/lib/features/ai_studio/ai_studio_ui_bridge.dart)（封装 `EditorialEffortSelector<LlmReasoningEffort>`，5 档意图导向中文：`默认 / 极速 / 轻思 / 均衡 / 深度`，其中 `默认` 使用 `slidersHorizontal`、`极速` 使用高对比度 `zap`、`轻思/均衡/深度` 使用 1/2/3 格刻度；桌面浮层使用不穿透外部遮罩 `HitTestBehavior.opaque` 并屏蔽单键及 `?` 快捷键）：各面板默认继承 `settings.llmReasoningEffort`，局部覆写仅保留在当前面板会话且不反向污染全局设置；修改全局默认深度时未手动覆写的面板自动同步；运行期间通过 `EditorialLiveStepLedger.effortLabel` 在步骤条头部持续展示显式思考深度（如 `思考：深度 · 1/2 · 1.4s`），完成后在轨迹收据与摘要元信息中保留呈现。
  - 前端彻底移除全部手动「联网 / 联网关」按钮，全站 AI 任务统一遵循「设置 → AI 引擎 → 联网与提示词」（`settings.toWebSearchConfig()`）为唯一真相源；开启联网后由双轨提示词按需自动联网，运行期间继续在 `EditorialLiveStepLedger` 展示联网步骤并支持单步跳过。[AI 引擎设置页](../../apps/dejavu/lib/features/settings/settings_subpages.dart)提供「接口协议与默认思考深度」（`llmApiMode`: `自动/Chat/Responses`，自动模式下展示当前 `(baseUrl, model)` 已缓存的自动协商协议状态；`llmReasoningEffort`: `默认/极速/轻思/均衡/深度`；「测试连接」主动探测 Responses → Chat Completions 并持久化结果与回显 `连接正常 · <协议> · <耗时>`）与「联网检索与外链直读」（`aiWebSearchMode`、`aiSearxngUrl`、默认关闭的 `aiAllowJinaReader`）独立分组。[数据桥接](../../apps/dejavu/lib/features/ai_studio/forum_agent_context.dart) · [真实 Drift 工具集成回归](../../apps/dejavu/test/forum_agent_context_test.dart) · [工作室与设置回归](../../apps/dejavu/test/ai_studio_test.dart) · [窄屏与键盘回归](../../apps/dejavu/test/edge_regressions_test.dart) · [设置与协商缓存回归](../../apps/dejavu/test/settings_test.dart)
- **外部 AI 接力与自动贴回归档（C1-B 外壳 + C1-C 回流，[external_ai_handoff.dart](../../apps/dejavu/lib/core/external_ai_handoff.dart)、[external_ai_handoff_widgets.dart](../../apps/dejavu/lib/features/ai_studio/external_ai_handoff_widgets.dart)）**：
  - **最小侵入外壳**：顶栏与视角眉带零改动，移动长按楼层菜单零改动。无 Key 总结空态与单楼聚焦空态放置紧凑 **C1 裂变单钮**（左侧一键直达上次记忆的外部 AI，右侧 `▾` 经 `EditorialSheetContainer` 弹出低矮目标底栏并展示 `N 楼 · X.XK 字 · 文本直传 / 自动转 .md 附件` 规格眉注；桌面端优雅降级为复制 Prompt / 导出 `.md`）；已配置 BYOK 用户在空态主钮下方、已有摘要元信息行末尾及单楼聚焦胶囊旁获得低存在感次级外发入口。
  - **门控自动识别与保旧回流**：仅在 15 分钟活跃接力窗口内切回前台（`AppLifecycleState.resumed`）检测一次剪贴板（每个剪贴板哈希至多触发一次）。无旧摘要或单楼解读命中时自动归档并顶部展示 `EditorialStatusBanner(ai)` + `[撤销]`；已有旧摘要时绝不覆盖，退化为 `ExternalReplyReplaceBanner`（支持展开前 3 行预览、`[替换归档]` 与 `[忽略]`）；AI 面板收起时在阅读页 AI 入口点亮 `6px` 圆点并于浮栏上方挂单行胶囊提示。[单帖面板](../../apps/dejavu/lib/features/ai_studio/thread_summary_panel.dart) · [阅读器提示](../../apps/dejavu/lib/features/reader/thread_reader_pane.dart) · [回归测试](../../apps/dejavu/test/ai_studio_test.dart) · [窄屏大字号回归](../../apps/dejavu/test/edge_regressions_test.dart)

## 全站 AI 任务生命周期、后台续跑与「方案 A · 印记底囊」跨页进度系统

- **全局 Riverpod `keepAlive` 编排器（[ai_task_orchestrator.dart](../../apps/dejavu/lib/core/ai_task_orchestrator.dart)）**：统一接管情报中心 6 项（`dailyDelta` / `dailyHistorical` / `dossierCreate` / `dossierRefresh` / `artifactQa` / `globalQa`）与单帖 AI 工作室 3 项（`threadSummary` / `threadQa` / `threadFollowups`）工作流的 `LlmProvider`、`LlmCancelToken` 与 `AiTextBuffer`（40ms 防抖合批）生命周期。Widget `dispose()` 与 `didUpdateWidget()` 严禁取消任何 AI 任务；仅显式点击「■ 停止」或通知栏「停止」时取消。全局最多 **3 个活跃任务并发**（`maxConcurrency = 3`），按稳定目标键去重，超限时克制展示「并发槽位已满 3/3 + 管理队列」提示。单帖任务在阅读器卸载或从版块页后台发起时自动改由 `ForumRepository` 独立拉取全帖楼层并对瞬时网络重置做轻量退避重试；关键步骤推进与退后台时落盘轻量中断草稿，遭遇系统极端强杀冷重启后恢复为 `interrupted` 态提供「一键重跑 / 丢弃」。
- **情报工作台与单帖工作室无损水合（[intelligence_hub_page.dart](../../apps/dejavu/lib/features/ai_studio/intelligence_hub_page.dart)、[thread_summary_panel.dart](../../apps/dejavu/lib/features/ai_studio/thread_summary_panel.dart)）**：选中的日期与专题 ID 提升至 `selectedHubDateProvider` / `selectedHubDossierIdProvider`；发起新建专题立即在专题目录顶部与正文区呈现原位「`<专题标题> · 编研中`」活卡（内嵌无框 `EditorialLiveStepLedger` + 流式预览 + 底边 `2px EditorialAiHairline`），彻底消除运行中同时显示「尚无专题活档案」的空态割裂；日报与专题跨子 Tab 运行时在顶栏 `[日报 | 专题]` 对应分段点亮 `5.5px` 呼吸微点（运行态 `accentAi`，未读成稿态 `semanticPositive`），不叠底囊以免遮挡底部 `IntelligenceComposerDock`。[回归测试](../../apps/dejavu/test/ai_task_lifecycle_test.dart)
- **方案 A「印记底囊」与任务队列（[ai_task_companion_widgets.dart](../../apps/dejavu/lib/features/ai_studio/ai_task_companion_widgets.dart)）**：提供移动端 `36px` `rPill` `AiCompanionPill`（单任务直达 / 多任务进 `EditorialSheetContainer` 队列抽屉 / 右侧 `×` 或横滑暂收为导航微点）、桌面 `40px` 标题栏内嵌同高 `26px` `DesktopTitleBarAiPill` + `360px` 右上锚定任务队列 Popover（严格遵循 `Esc` 优先关闭铁律），以及全站统一的 `AiStatusBreathingDot`（严格遵守 `disableAnimations` 与 15-Token 双声道语义）。
