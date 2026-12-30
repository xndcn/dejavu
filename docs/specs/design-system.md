# 出版级设计系统（Design System）

> 状态：v4.1 15-Token 中国传统色三主题精修（素宣 / 松烟 / 玄漆，全站零原生 Material Slider/Switch，全主题 WCAG 2.2 × APCA-W3 双标门禁，桌面/移动自适应弹窗）  
> 核对日期：2026-12-17\
> 上游设计：[`docs/ui-design.md`](../ui-design.md)、[`docs/interaction-spec.md`](../interaction-spec.md)、[`docs/specs/color-themes.md`](color-themes.md)

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| 双影折页（方向 A）保留 512 单位画布与横移 −9，书脊、书页、回声、纸底分别使用 `accentPrimary`、`inkPrimary`、`accentAi`、`bgCanvas`。系统图标采用素宣，应用内跟随三主题 | [矢量图](../../apps/dejavu/linux/io.dejavu.reader.svg)、[应用字标](../../apps/dejavu/lib/core/wordmark.dart) | [登录页回归](../../apps/dejavu/test/login_page_test.dart) |
| 打包字体家族与 CJK 回退链（12 份 OFL 资产，含内嵌中文衬线体 `DejavuSerifCJK` 子集） | [`typography_fonts.dart`](../../packages/dejavu_ui/lib/src/typography_fonts.dart)、[`apps/dejavu/pubspec.yaml`](../../apps/dejavu/pubspec.yaml)、[`NotoSerifSC-SemiBold.otf`](../../apps/dejavu/assets/fonts/NotoSerifSC-SemiBold.otf) | `apps/dejavu/test/font_assets_test.dart`、`packages/dejavu_ui/test/smoke_test.dart` |
| 15-Token 统一语义色彩系统与三套中国传统色主题（素宣 `xuanPaper` / 松烟 `songYan` / 玄漆 `xuanQi`），含 `inkOnAccent` 反色前景、`softTint`/`softBorder` 衍生规则与动效节奏（详规见 [`color-themes.md`](color-themes.md)） | [`tokens.dart`](../../packages/dejavu_ui/lib/src/tokens.dart) | `packages/dejavu_ui/test/dejavu_ui_test.dart` |
| 统一结构底线 `borderSubtle` 用于主题列表行与楼层正文底线（取消双轨 `contentDivider` 特判），三套主题两两过渡连续插值 | [`tokens.dart`](../../packages/dejavu_ui/lib/src/tokens.dart) | [三主题对比度与两两插值断言](../../packages/dejavu_ui/test/dejavu_ui_test.dart) |
| 9 档出版级排印阶梯（支持实时字号与 `masthead` / `threadHeroTitle` / `sectionHeading` 衬线切换） | [`typography.dart`](../../packages/dejavu_ui/lib/src/typography.dart) | `packages/dejavu_ui/test/smoke_test.dart`、`dejavu_ui_test.dart` |
| 论坛 HTML 原色 WCAG AA 对比度自适应 | [`color_contrast.dart`](../../packages/dejavu_ui/lib/src/color_contrast.dart) | `dejavu_ui_test.dart` |
| Material + Forui 双主题桥接工厂（零硬编码反白字，统一使用 `inkOnAccent`） | [`theme_bridge.dart`](../../packages/dejavu_ui/lib/src/theme_bridge.dart) | `dejavu_ui_test.dart` |
| 出版级核心原语（Surface/Skeleton/Empty/Banner/Button/Citation[含悬浮引文预览]/KeyCap/主题微混 MonogramAvatar/Hairline） | [`primitives.dart`](../../packages/dejavu_ui/lib/src/primitives.dart) | `dejavu_ui_test.dart` |
| 阅读进度线 `ReadingProgressHairline` 从左缘按阅读进度插值，实际着色区域保持 2px 高，默认使用 `accentPrimary`。题头收起后进度线仍可见。 | [`primitives.dart`](../../packages/dejavu_ui/lib/src/primitives.dart) | [三主题填充尺寸与颜色](../../packages/dejavu_ui/test/dejavu_ui_test.dart)、[题头收展](../../apps/dejavu/test/scroll_perf_and_anchor_test.dart) |
| 光学精密纯图标书签原语（`EditorialBookmarkGlyph` 1.5px Lucide 描边/实心朱砂/带批注右下角墨点切口 + `EditorialBookmarkIconButton` 支持紧凑 `visualSize` 与外扩 `≥ 40dp` 命中盒的零可见文字图标触发器） | [`bookmark_glyph.dart`](../../packages/dejavu_ui/lib/src/bookmark_glyph.dart) | `dejavu_ui_test.dart` |
| 多色朱批划线原语（`EditorialHighlightSlot` / `EditorialHighlightStyle` 严格复用 15-Token 4 支纯色画笔并守护三主题 WCAG 2.2 AAA `>= 11:1` 柔底对比度；纯划线采用 `1.8px` 单实线下划线，手写批注采用 `1.35px` 双下划线，AI 批注采用 `1.6px` 花青虚线） | [`highlight_primitives.dart`](../../packages/dejavu_ui/lib/src/highlight_primitives.dart) | `packages/dejavu_ui/test/dejavu_ui_test.dart` |
| 文字划线绘制（`EditorialTextRules` + `RuledTextSpan` / `EditorialTextRule`）：下划线与底色按行绘制，不随字体变化，正文划线、原文链接、行内代码底色与搜索命中共用 | [`text_rules.dart`](../../packages/dejavu_ui/lib/src/text_rules.dart) | [真实字体回归](../../apps/dejavu/test/text_rules_test.dart) |
| 论坛高亮标题的逐行圆角底色 `ForumTitleWash` 与三主题取色 `resolve` | [`forum_title_wash.dart`](../../packages/dejavu_ui/lib/src/forum_title_wash.dart) | [8 色对比度](../../packages/dejavu_ui/test/dejavu_ui_test.dart)、[列表行几何](../../apps/dejavu/test/feed_test.dart) |
| 桌面共享锚定轻弹层原语（`showEditorialAnchoredPopover` / `editorialAnchorRectFromContext`：透明遮罩 + 暗色 `borderStrong` 与顶边 `1px` 微高光 + 亮色 `borderSubtle` 与纸面落影 + `Esc` 关闭，供 `Aa` 排印、批注编辑、阅读器视角筛选与收藏筛选下拉复用） | [`anchored_popover.dart`](../../packages/dejavu_ui/lib/src/anchored_popover.dart) | `apps/dejavu/test/reader_test.dart`、`collections_test.dart` |
| 触感交互、四卡印章色卡选择器（`EditorialThemeSwatchRow`）、对角双色圆形印章色点（`EditorialThemeSwatchDot`）、建筑风控件与 `showEditorialAdaptiveSheet`（桌面居中浮层卡 / 移动底部抽屉自适应） | [`interaction_primitives.dart`](../../packages/dejavu_ui/lib/src/interaction_primitives.dart) | `dejavu_ui_test.dart`、`apps/dejavu/test/shell_test.dart` |
| 统一思考深度刻度胶囊与 M1 精装纸槽双材质裂变钮（`EditorialEffortSelector<T>`、`EditorialEffortSplitButton<T>`、`EditorialEffortSplitSendButton<T>` / `EditorialEffortOption<T>` / `EditorialEffortBarsIcon`：统一「左深度纸槽 \| 右执行或纯 `↑` 发送」结构，桌面共享不穿透锚定浮层 + `Esc` 优先关闭注册表，移动 `showEditorialAdaptiveSheet` 自适应底栏） | [`effort_selector.dart`](../../packages/dejavu_ui/lib/src/effort_selector.dart) | `dejavu_ui_test.dart`、`apps/dejavu/test/ai_studio_test.dart`、`edge_regressions_test.dart` |
| 出版级 Markdown 轻着色控制器与书写原语（`MarkdownHighlightController` 零跳行 IME 安全着色 + 列表续写/粘贴 URL 封装/附件令牌，可将指定的代码绘制成行内图并整体编辑（输入框外须包 `InlineTokenEditing`）、`EditorialReplyTargetBar` 结构化回复↔引用目标条与原位裁剪引文卡、`EditorialComposerToolbar` T1 单行自适应工具条、`EditorialAttachmentStrip` 2px 进度发丝线与 `压缩·去EXIF` ⇄ `原图直传` 开关） | [`markdown_highlight_controller.dart`](../../packages/dejavu_ui/lib/src/markdown_highlight_controller.dart)、[`composer_primitives.dart`](../../packages/dejavu_ui/lib/src/composer_primitives.dart) | `packages/dejavu_ui/test/composer_primitives_test.dart` |
| 二维布局语义模型（`DejavuFormFactor` / `DejavuLayoutProfile`：区分手机竖屏/手机横屏/平板中屏/平板宽屏与桌面三档，提供 `showDesktopTitleBar`、`showKeyboardHints`、`usesMasterDetail`、`usesThreePaneDock`、`isShortViewport`、`usesSideDrawerPanels`、`prefersFullscreenCompactModals`） | [`layout_profile.dart`](../../packages/dejavu_ui/lib/src/layout_profile.dart) | `packages/dejavu_ui/test/dejavu_ui_test.dart`、`apps/dejavu/test/mobile_landscape_test.dart` |
| 安卓提问框的光标手柄淡出后不再拦截点击，避免末行写满时盖住下方的发送按钮（`composerSelectionControls`） | [`selection_controls.dart`](../../packages/dejavu_ui/lib/src/selection_controls.dart) | [`selection_controls_test.dart`](../../packages/dejavu_ui/test/selection_controls_test.dart) |

## 关键品质校验
- 打包 12 份 OFL 字体资产：`DejavuSerif`（`LiberationSerif` 西文）配合内置 `DejavuSerifCJK`（[`NotoSerifSC-SemiBold.otf`](../../apps/dejavu/assets/fonts/NotoSerifSC-SemiBold.otf)，覆盖 GB2312 一二级、应用内中文、常见港台用字与全套中文标点，置于 `serifFallback` 首位），确保 Android 与 Linux 双端离线一致渲染中文衬线主标题，不依赖系统预装宋体；`useSerifHeadings` 同步控制 `masthead`、`threadHeroTitle` 与 `sectionHeading`（`feedTitle` 维持无衬线以保证列表扫读效率）。
- 4 份 Inter 去掉了 `☀♥⚠❤⬆‼⁉` 的字符映射，否则 ❤️ 等会画成单色轮廓而不交给彩色字体。字形与排版表未改，更新字体时须重做，由[字体测试](../../apps/dejavu/test/font_assets_test.dart)守护。
- 素宣、松烟、玄漆三套主题正文对比度均 `>= 11:1`（WCAG AAA，实测 `13.5:1–15.8:1`）且 APCA `Lc >= 86`；次要文本、淡墨元信息、双声道强调色（`accentPrimary` / `accentAi`）、功能语义色与实心按钮前景（`inkOnAccent`）均 `>= 4.5:1`（WCAG AA），由单元测试自动守护（详规见 [`color-themes.md`](color-themes.md)）。
- 暗色主题（松烟 / 玄漆）浮层具备 `1px` 顶边微高光（`#FFFFFF @ 8%`）；亮色主题（素宣）浮层具备柔和纸面落影。
- 全站图标统一采用 `forui` 内置 `1.5px` 线性 Lucide 图标（`FIcons`）。
- [EditorialFloatingPill](../../packages/dejavu_ui/lib/src/interaction_primitives.dart) 与列表内联条共用 `EditorialPillLabel`、`EditorialPillDismissButton`。分隔点连接的短语按剩余宽度和系统字号换行，行首行尾不留分隔点，语义标签保留完整文案。胶囊文字居中，内联条文字靠左。关闭按钮使用 Lucide ×、40dp 方形热区和「关闭提示」提示文字。[列表双计数在 320dp、1.5 倍字号下的回归](../../apps/dejavu/test/feed_test.dart)
- [SwipeActionTile](../../packages/dejavu_ui/lib/src/interaction_primitives.dart)仅在存在横向偏移时启动回弹，触点离开或纵向列表滚动赢得手势竞争时，静止行无需逐帧更新。回归见 [dejavu_ui_test.dart](../../packages/dejavu_ui/test/dejavu_ui_test.dart)。

- 旧卡片式 `EditorialStageProgressCard` 已退役；全站 AI 与非 AI 进度统一收敛至 [`ai_progress_primitives.dart`](../../packages/dejavu_ui/lib/src/ai_progress_primitives.dart)（`EditorialAiHairline` / `EditorialLiveStepLedger` / `EditorialStreamingCaret` / `EditorialBreathingDot`），零原生 Material `LinearProgressIndicator` 与 `CircularProgressIndicator` 残留。[三主题与大字号控件测试](../../packages/dejavu_ui/test/dejavu_ui_test.dart)

- [studioEditorTheme](../../packages/dejavu_ui/lib/src/theme_bridge.dart) 统一提示词工坊和关注主题表单的焦点、光标与选区颜色。主要 AI 操作使用 `accentAi`，返回和次要操作使用中性色。[自适应面板](../../packages/dejavu_ui/lib/src/interaction_primitives.dart) 在紧凑端避开状态栏，桌面关闭按钮使用 Lucide 图标。

- [阅读节奏与主题插值](../../packages/dejavu_ui/lib/src/typography.dart)集中定义从紧凑到舒展的七组正文与引用行高、两级段距和楼底留白。三套主题由 [materialTheme](../../packages/dejavu_ui/lib/src/theme_bridge.dart) 注入同一档位，主题过渡对五个数值连续插值。[两个入口共用的七档刻度尺](../../packages/dejavu_ui/lib/src/interaction_primitives.dart)显示所选名称与等宽行高倍率。「收紧」「放宽」一次移动一档，尺上点按与拖动对齐到七个档位，跨档时提供选择触觉。四卡印章色卡选择器（素宣 / 松烟 / 玄漆 / 跟随系统）在窄屏与 `320dp + 1.5x` 缩放下自动切换 `2×2` 网格零溢出，保留中文副标与完整无障碍名称。[数值与三主题对比度测试](../../packages/dejavu_ui/test/dejavu_ui_test.dart)

- 正文已加载图片与设置预览共享 [darkPhotoFilter](../../packages/dejavu_ui/lib/src/tokens.dart)，三个 RGB 通道均取原值的 82%，保留 Alpha。画廊 Hero 使用同一亮度令牌，从正文亮度连续恢复到原色。

- [状态提示条](../../packages/dejavu_ui/lib/src/primitives.dart)可随可用宽度和系统字号将操作移到正文下一行。单帖工作室和情报局的截断提示启用此布局。

- [图片覆层](../../packages/dejavu_ui/lib/src/tokens.dart)以玄漆 `xuanQi` 为暗房基准统一提供暗底、柔白字与发丝轨底色；实心按钮统一采用 `inkOnAccent`。正文图片沿当前主题选择 `accentPrimary`，暗房沿玄漆主题选择主色进度和 `semanticPositive` 完成态。[分段控制](../../packages/dejavu_ui/lib/src/interaction_primitives.dart)支持设置页在窄宽度下按系统字号把网络策略标签分两行。

## AI 进度与三声道语义引用原语（v4.2 收拢至 15-Token · 光学 B 发丝线 & 无框步骤轨迹）

- **三声道语义引文收拢**：[resolveCitationColors](../../packages/dejavu_ui/lib/src/citation_primitives.dart) 统一将楼层引用 `[#n]` 映射至 `accentAi`、相关帖引用 `[¶ T#]` 映射至 `accentPrimary`、网页来源 `[↗ domain]` 映射至 `semanticPositive`，轻底与细框由 `softTint`/`softBorder` 统一派生，彻底移除独立 `accentWeb`/`accentWebSoft` 字段，三套主题均通过 WCAG AA（`>= 4.5:1`）自动化校验。
- **[EditorialAiHairline（光学 B）& EditorialLiveStepLedger（方案 A 单源去重轨 + A1 节奏）& EditorialStreamingCaret & EditorialBreathingDot](../../packages/dejavu_ui/lib/src/ai_progress_primitives.dart)**：
  - `EditorialAiHairline` 通过 `Stack` + `Positioned(left: 0, right: 0, bottom: 0, height: 2)` 零占位叠印于报头 `1px borderSubtle` 底线，默认 `accentAi` 声道并支持 `color`（如 `accentPrimary` 用于版块同步与搜索）及真实分母 `determinateProgress`（HTTP 字节进度；渲染 2px 轨道与 2px 实心填充，宽度按真实比例平滑插值，缺失高度约束时不得塌陷为 0），彻底抛弃假百分比：`tooling` 渲染 `1px softTint` 轨与 `32%` 宽两端羽化 `LinearGradient` 流光游丝（`1650ms` `Cubic(0.42, 0.0, 0.22, 1.0)`）；`streaming` 平滑过渡为全宽实线低频呼吸（`2200ms`, `0.42 ↔ 1.0`）；从运行态收笔进入 `completed` / `failed` / `cancelled` 时分别以 `semanticPositive`（`320ms`）/ `semanticDanger`（`420ms`）/ `inkMuted`（`360ms`）短促反馈后经 `260ms` `easeOutQuart` 淡隐（初次挂载已缓存内容绝不闪烁）；减少动效模式下退化为静态实线。
  - `EditorialLiveStepLedger` 彻底去卡片化并遵循单源去重铁律：运行态以左侧 `2px accentAi` 竖向导轨线融入报刊正文，完成态收敛为 `1px borderSubtle` 纯排版校勘眉注；单步运行不展开冗余 1 行子轨且不显示无效 `0/1`，直接在标题下呈等宽事实副文（`detail`）与可选跳过钮；多步运行自动展开 `1px borderSubtle` 建筑纵轴时间线，且对与 Header 同名的进行中节点直接提拔事实副文（严禁上下复读同一标题）；遵循 A1 节奏（首字到达 `streaming` / `completed` 时经 `AnimatedSize(240ms)` + `AnimatedOpacity` 丝滑收拢），配合 `200ms` 柔和秒表、`EditorialStreamingCaret`（2px 随行游标，替代文末冗余「正在撰写…」）与 `EditorialBreathingDot`（替代全站裸 Material 转圈）；在 `320dp + 1.5x` 字号窄屏自动折行零溢出。
- [AiCitationChip](../../packages/dejavu_ui/lib/src/primitives.dart) 的主题引用按 11px 标签的实际字号缩放调整内容宽度上限（168–280dp），受父容器剩余宽度约束。大字号时为楼号旁的标题保留空间，其他引用保持原有宽度。[大字号楼层标题回归](../../packages/dejavu_ui/test/dejavu_ui_test.dart)
- **[AiCitationChip / EditorialCitationPopover / EditorialCitationEvidenceSheet](../../packages/dejavu_ui/lib/src/citation_primitives.dart)**：支持结构化语义语境胶囊（向后兼容纯 `[n]`/`[T#]` 文本调用）、宽幅页面桌面端 `150ms` 悬停触发与 `160ms` 延迟关闭的边缘防裁切悬浮引文卡、单帖窄栏点击锁定停靠证据坞，以及移动端 `‹ 1 / N ›` 翻页证据抽屉。[三主题与大字号回归](../../packages/dejavu_ui/test/dejavu_ui_test.dart)

## 移动端横屏与矮屏弹窗自适应契约

- `DejavuLayoutProfile.of(context)` 结合 `MediaQuery.sizeOf(context)` 与 `Theme.of(context).platform` 输出二维布局语义，彻底取代全站裸 `width >= 760` 判定：非桌面端按 `shortestSide >= 600` 分界进入平板工作台，手机横屏（`width >= 640`）启用触控 Master-Detail，`< 640dp` 优雅退化单栏；桌面端 100% 保留 `760 / 1200` 断点、无边框标题栏与键鼠提示。
- `showEditorialAdaptiveSheet` 在 `isShortViewport`（`height < 520`）下将 Dialog 垂直 `insetPadding` 收紧至 `12px`，外层以 `SafeArea` + 按 `size.height - padding.vertical - viewInsets.bottom` 动态计算的 `ConstrainedBox(maxHeight)` 保护，杜绝短屏/弹键盘时底部裁切；`EditorialEffortSelector` 在 `prefersFullscreenCompactModals` 下自动走自适应底栏。

## 检片条

[EditorialLiveStepLedger](../../packages/dejavu_ui/lib/src/ai_progress_primitives.dart) 接受宿主注入的 thumbnailBuilder，36px 检片条最多显示四枚 48×36 图片与图号，展示运行扫描、跳过动作和完成微点。减少动画时使用静态发丝线。UI 包不访问数据库和网络。见 [组件回归](../../packages/dejavu_ui/test/dejavu_ui_test.dart)。

## 论坛高亮底色

[ForumTitleWash](../../packages/dejavu_ui/lib/src/forum_title_wash.dart) 按标题的每个可见行各画一条圆角底色，只绘制，不改变文字排版。底色以基线定位，高 1.26 倍字号，左右各外扩 0.2 倍字号，圆角 0.28 倍字号，在 1.42 行高下两行之间留出纸面。末行省略时延伸到文字区右缘。素宣取论坛原色 18%，暗色主题先经 `adaptForumColor` 提亮再取 30%，`muted` 时乘 0.55。底色不带下划线，与读者划线（7.5% 淡底加下划线）区分。[8 种论坛颜色在四级表面上的 4.5:1 对比度](../../packages/dejavu_ui/test/dejavu_ui_test.dart)

## 文字划线

`TextDecoration` 与 `backgroundColor` 按每种字体自己的度量绘制，Inter 与中文回退字体相接处会错开，粗细也不同。可能中英混排的下划线和文字底色改用 [EditorialTextRules](../../packages/dejavu_ui/lib/src/text_rules.dart)：

- 用 `RuledTextSpan` 标出文字，段落外包 `EditorialTextRules`，并把 `strutStyle` 设为 `EditorialTextRules.strut`。普通摘要直接用 `EditorialRuledText`。它跟随系统字号，直接用 `RichText` 时要自己传 `textScaler`。这个支柱只有 0.1px，不改变排版，用来取得每行的基线。
- 线宽是真实的逻辑像素，线位在基线下 0.14em。双线间隔 1.5px，虚线 4.5px 画、2.5px 空。
- `RuledTextSpan` 的样式不能带 `backgroundColor`。段落会在线之后画背景，把线盖住，底色一律写在 `EditorialTextRule.wash`，调试时有断言。
- 位置只在排版或文字变化后重算一次，滚动和拖选重绘时复用。
- 相邻且线型相同的文字连成一条线，中间的粗体或搜索命中不会打断它。换行处的空格不画线。

## 划线解读

[EditorialHighlightStyle.underlineMetrics](../../packages/dejavu_ui/lib/src/highlight_primitives.dart) 的 `isAi` 优先于 `hasNote`，流式未出字时也返回 dashed，沿用静息纸染 0.075 / 0.078 与展开 0.16。`expandedAiInk` 从 `inkPrimary` 微调明度，在画布和表面上均保持正文对比度至少 11:1。[EditorialStageProgressCard](../../packages/dejavu_ui/lib/src/ai_progress_primitives.dart) 的 inline 形态只显示阶段标题，语义保留进度，底边由抽屉绘制单条 `EditorialAiHairline`。[原语测试](../../packages/dejavu_ui/test/dejavu_ui_test.dart)

[EditorialLiveStepLedger](../../packages/dejavu_ui/lib/src/ai_progress_primitives.dart) 的窄屏大字号布局为停止操作单独留位。[统一轨迹适配](../../apps/dejavu/lib/features/ai_studio/ai_trajectory.dart) 启用 `wrapText`，标题、副文和详情自然换行。窄屏计时与操作独立成行。时间线默认限高 280dp，固定追平栏和判重条可按可用空间降低上限。超出高度时显示滚动条，给耗时和跳过按钮留出间距。多步在工具阶段自动展开，开始流式输出后自动折叠，同一轮中手动开合优先，工具与流式阶段往返时保留选择。带停止操作时收紧分隔符间距，保留完整的思考档位、步骤计数和秒表。秒表跨过 10 秒、100 秒时，按钮和下方阅读内容不因数字增位换行。[组件回归](../../packages/dejavu_ui/test/dejavu_ui_test.dart) 在 320dp、1.5 倍字号下核对坐标。

## 书写坞工具栏

[EditorialComposerToolbar](../../packages/dejavu_ui/lib/src/composer_primitives.dart) 接受可选的 `onToggleAi`、`aiActive` 和 `aiAvailable`。回调存在时固定配图与星芒操作，长格式条独立横滚。AI 入口使用 `accentAiSoft`、`accentAiBorder` 与 `accentAi`，紧凑或可用宽度不足 520 时只保留星芒和提示。底栏保持发布声道。[三主题、320dp 和 1.5 倍字号回归](../../packages/dejavu_ui/test/composer_primitives_test.dart)

[双行输入坞](../../apps/dejavu/lib/features/compose/composer_ai_drawer.dart) 采用 `bgCanvas`、`rMd` 和聚焦时的 `accentAi` 细框。指令与底行动作用一根发丝线分隔。窄屏优先保留动作文字、思考深度与发送区。校样和净稿用下划线表示当前视图，新增与删除只在[正文](../../apps/dejavu/lib/features/compose/composer_ai_proof.dart)内分别标注正向与危险语义色，并以删除线区分。原有社区发布栏不添加 AI 操作。私信与回帖复用同一输入坞。私信通过输入框提示说明 AI 的提交范围。[组件对照测试](../../apps/dejavu/test/compose_test.dart) 核对面板、输入框、纠错、深度和发送控件的边界。

[AiCitationChip](../../packages/dejavu_ui/lib/src/primitives.dart) 的 muted 使用 bgSubtle、borderSubtle、inkMuted，不判断业务读态。[日报回归](../../apps/dejavu/test/daily_catchup_hub_test.dart)

`EditorialAttachmentStrip` 的图片卡分别显示「排队中」「上传中 N%」「等论坛处理」「已上传」和失败。字节发完但论坛尚未应答时显示「等论坛处理」，不停在 99%。上传换到下一张或某张失败时，图片条自动滚到那张。

## 预算和单价

[EditorialSegmentedControl](../../packages/dejavu_ui/lib/src/interaction_primitives.dart) 可通过 activeColor 指定选中项文字与图标颜色，未传沿用 inkPrimary。`EditorialSegment.enabled` 为假时，该项变淡且不可点。[价格面板](../../apps/dejavu/lib/features/settings/model_price_panel.dart) 与[账本](../../apps/dejavu/lib/features/settings/usage_ledger_page.dart) 的 AI 分段选中态使用 accentAi，金额和互译使用 metaMono，三格表单按可用宽度和文字缩放换行。

[EditorialButton](../../packages/dejavu_ui/lib/src/primitives.dart) 的 monospace 参数默认关闭，预算预设与带数量的历史入口启用后按 metaMono 排版。

## 提醒与私信格式条

[ReminderEntry](../../apps/dejavu/lib/features/settings/reminder_marker.dart) 在现有左留白中绘制 3 × 24 的 accentPrimary 书脊，独立铃铛随图标高度显示短书脊，无未读时移除且布局不变。未读状态同时以语义标签和计数表达。[底栏和侧栏](../../apps/dejavu/lib/core/adaptive_shell.dart) 复用 AiStatusBreathingDot 的默认尺寸和同一偏移，私信不额外增加描边或底圈。[EditorialComposerToolbar](../../packages/dejavu_ui/lib/src/composer_primitives.dart) 的 privateMessage 模式复用加粗、斜体、引用、代码块、链接、配图与预览，隐藏未验证格式及公开发帖选项。

## 回复提醒与记录

[主题行与时间线](../../apps/dejavu/lib/features/profile/reply_notices.dart) 使用 feedTitle、metaMono、3 × 24 直角书脊和 1px 分隔。未读以 accentPrimary 及文字同时表达，桌面选中项用右侧 2dp 线，正文区上限 680dp，复用 MonogramAvatar 和 EditorialDatelineRule。手机时间线左侧用点和细线，正文预览两行，大字一行。桌面最多三行。仅有提醒时不显示虚构正文。[记录页](../../apps/dejavu/lib/features/profile/reply_history.dart) 复用收藏与足迹的 EditorialArchiveSearchBar 和阅读器跳页标尺。[320dp × 1.5 及三主题回归](../../apps/dejavu/test/reply_notices_test.dart)

[回复记录短屏](../../apps/dejavu/lib/features/profile/reply_history.dart) 的可用高度在 230 至 399dp 时，将返回、三个带计数的筛选项和原帖入口压到一行，保留本机搜索、排序与页脚翻页。高度不足 230dp 的输入场景优先保留返回、搜索、排序与结果，恢复高度后显示完整操作。筛选、翻页和编辑输入不消除 NEW。[横屏、大字号与输入法回归](../../apps/dejavu/test/reply_notices_test.dart)

## 我的 · 升级与未读并存

[手机底栏、触控侧栏与桌面 Rail](../../apps/dejavu/lib/core/adaptive_shell.dart) 在「我的」人像右上角绘制外径 13dp 的 semanticPositive 微章，内含 1.5dp bgSurface 轮廓与居中的 8.5dp inkOnAccent 上箭头。未读的 6dp accentPrimary 圆点平时位于右上，有升级徽章时移至左上。手机微章在 16dp 人像上使用 top = -5、right = -5，保留与「我的」文字的间距，徽章不超出选中胶囊。两者保留独立无障碍文字，桌面 Tooltip 附版本号。[位置与语义回归](../../apps/dejavu/test/shell_test.dart)

[升级胶囊和印章](../../apps/dejavu/lib/features/settings/update_widgets.dart) 使用 semanticPositive 与其派生轻底、细框，权限引导用 semanticWarning，阻断用 semanticDanger。版本、体积、速率和摘要用 metaMono，操作最小 40dp。档案标题旁的升级胶囊单行视觉高度为 28dp，上下各扩展 6dp 点击区域，长标签换行时允许增高。「应用与账号」的 3 × 24dp 书脊叠画在左侧留白中，不改变图标与标题的横坐标，见[档案布局回归](../../apps/dejavu/test/settings_test.dart)。检查与下载用顶部 2dp EditorialAiHairline，显式传入竹青，只有真实字节比例才传 determinateProgress。
