# 出版级设计系统（Design System）

> 状态：M3.1 & v4.0 双端出版级精修（全站零原生 Material Slider/Switch，Obsidian 实心按钮 WCAG AA ≥ 5.0:1，桌面/移动自适应弹窗）  
> 核对日期：2026-11-27  
> 上游设计：[`docs/ui-design.md`](../ui-design.md)、[`docs/interaction-spec.md`](../interaction-spec.md)

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| 打包字体家族与 CJK 回退链（12 份 OFL 资产，含内嵌中文衬线体 `DejavuSerifCJK` 子集） | [`typography_fonts.dart`](../../packages/dejavu_ui/lib/src/typography_fonts.dart)、[`apps/dejavu/pubspec.yaml`](../../apps/dejavu/pubspec.yaml)、[`NotoSerifSC-SemiBold.otf`](../../apps/dejavu/assets/fonts/NotoSerifSC-SemiBold.otf) | `apps/dejavu/test/font_assets_test.dart`、`packages/dejavu_ui/test/smoke_test.dart` |
| Editorial Paper & Obsidian Ink Token（含 `accentAiFilled` / `accentEditorialFilled` 暗色实心按钮 WCAG AA 色阶）与动效节奏 | [`tokens.dart`](../../packages/dejavu_ui/lib/src/tokens.dart) | `packages/dejavu_ui/test/dejavu_ui_test.dart` |
| `contentDivider` 用于主题列表行与楼层正文底线。Paper 使用 `borderHairline`，Obsidian 使用 `borderStrong`（`#34343F`）。切换主题时在两端分隔色之间连续插值 | [`tokens.dart`](../../packages/dejavu_ui/lib/src/tokens.dart) | [双主题分隔色与过渡逐帧断言](../../packages/dejavu_ui/test/dejavu_ui_test.dart) |
| 9 档出版级排印阶梯（支持实时字号与 `masthead` / `threadHeroTitle` / `sectionHeading` 衬线切换） | [`typography.dart`](../../packages/dejavu_ui/lib/src/typography.dart) | `packages/dejavu_ui/test/smoke_test.dart`、`dejavu_ui_test.dart` |
| 论坛 HTML 原色 WCAG AA 对比度自适应 | [`color_contrast.dart`](../../packages/dejavu_ui/lib/src/color_contrast.dart) | `dejavu_ui_test.dart` |
| Material + Forui 双主题桥接工厂 | [`theme_bridge.dart`](../../packages/dejavu_ui/lib/src/theme_bridge.dart) | `dejavu_ui_test.dart` |
| 出版级核心原语（Surface/Skeleton/Empty/Banner/Button/Citation[含悬浮引文预览]/KeyCap/带发丝描边 MonogramAvatar/Hairline） | [`primitives.dart`](../../packages/dejavu_ui/lib/src/primitives.dart) | `dejavu_ui_test.dart` |
| 触感交互、建筑风控件与 `showEditorialAdaptiveSheet`（桌面居中浮层卡 / 移动底部抽屉自适应） | [`interaction_primitives.dart`](../../packages/dejavu_ui/lib/src/interaction_primitives.dart) | `dejavu_ui_test.dart`、`apps/dejavu/test/shell_test.dart` |

## 关键品质校验
- 打包 12 份 OFL 字体资产：`DejavuSerif`（`LiberationSerif` 西文）配合内置 `DejavuSerifCJK`（[`NotoSerifSC-SemiBold.otf`](../../apps/dejavu/assets/fonts/NotoSerifSC-SemiBold.otf)，覆盖 GB2312 一二级、应用内中文、常见港台用字与全套中文标点，置于 `serifFallback` 首位），确保 Android 与 Linux 双端离线一致渲染中文衬线主标题，不依赖系统预装宋体；`useSerifHeadings` 同步控制 `masthead`、`threadHeroTitle` 与 `sectionHeading`（`feedTitle` 维持无衬线以保证列表扫读效率）。
- Paper 与 Obsidian 两套主题正文对比度均 `>= 11:1`（WCAG AAA），次要文本与双声道强调色（`accentEditorial` / `accentAi`）均 `>= 4.5:1`（WCAG AA），由单元测试自动守护。
- Obsidian 浮层具备 `1px` 顶边微高光；Paper 浮层具备柔和纸面落影。
- 全站图标统一采用 `forui` 内置 `1.5px` 线性 Lucide 图标（`FIcons`）。
- [SwipeActionTile](../../packages/dejavu_ui/lib/src/interaction_primitives.dart)仅在存在横向偏移时启动回弹，触点离开或纵向列表滚动赢得手势竞争时，静止行无需逐帧更新。回归见 [dejavu_ui_test.dart](../../packages/dejavu_ui/test/dejavu_ui_test.dart)。

- [EditorialStageProgressCard](../../packages/dejavu_ui/lib/src/primitives.dart) 采用 Studio Indigo `4.5px` 胶囊确定性进度轨、阶段指示节段、微染发丝边框及等宽步骤徽标，操作区附 Lucide 图标并允许换行。减少动态效果时即时更新轨道；预窥可跳过，所有生成可停止。[双主题与大字号控件测试](../../packages/dejavu_ui/test/dejavu_ui_test.dart)

- [studioEditorTheme](../../packages/dejavu_ui/lib/src/theme_bridge.dart) 统一提示词工坊和关注主题表单的焦点、光标与选区颜色。主要 AI 操作使用 Studio Indigo，返回和次要操作使用中性色。[自适应面板](../../packages/dejavu_ui/lib/src/interaction_primitives.dart) 在紧凑端避开状态栏，桌面关闭按钮使用 Lucide 图标。

- [阅读节奏与主题插值](../../packages/dejavu_ui/lib/src/typography.dart)集中定义从紧凑到舒展的七组正文与引用行高、两级段距和楼底留白。两个纸面主题由 [materialTheme](../../packages/dejavu_ui/lib/src/theme_bridge.dart) 注入同一档位，主题过渡对五个数值连续插值。[两个入口共用的七档刻度尺](../../packages/dejavu_ui/lib/src/interaction_primitives.dart)显示所选名称与等宽行高倍率。「收紧」「放宽」一次移动一档，尺上点按与拖动对齐到七个档位，跨档时提供选择触觉。纸面色卡的完整名称放不下时显示 Paper / Ink / 系统，保留中文副标与完整无障碍名称。[数值与双主题对比度测试](../../packages/dejavu_ui/test/dejavu_ui_test.dart)

- 正文已加载图片与设置预览共享 [darkPhotoFilter](../../packages/dejavu_ui/lib/src/tokens.dart)，三个 RGB 通道均取原值的 82%，保留 Alpha。画廊 Hero 使用同一亮度令牌，从正文亮度连续恢复到原色。

- [状态提示条](../../packages/dejavu_ui/lib/src/primitives.dart)可随可用宽度和系统字号将操作移到正文下一行。单帖工作室和情报局的截断提示启用此布局。

- [图片覆层](../../packages/dejavu_ui/lib/src/tokens.dart)统一提供暗底、柔白字、发丝轨底色及朱红实心按钮文字。正文图片沿当前主题选择朱红，暗房沿 Obsidian 主题选择朱红进度和翡翠绿完成态。[分段控制](../../packages/dejavu_ui/lib/src/interaction_primitives.dart)支持设置页在窄宽度下按系统字号把网络策略标签分两行。

## AI 进度与三声道语义引用原语（v4.0）

- **Editorial Teal 网页引用色阶**：[DejavuThemeTokens](../../packages/dejavu_ui/lib/src/tokens.dart) 新增 `accentWeb`（Paper `#0F766E` / Obsidian `#2DD4BF`）与 `accentWebSoft`（Paper `#170F766E` / Obsidian `#212DD4BF`），在 `bgSurface` 与 `bgCanvas` 对比度均通过 WCAG AA（`>= 4.5:1`）自动化校验，与 `accentAi`（楼层引用）及 `accentEditorial`（相关帖引用）构成三声道视觉语义体系。
- **[EditorialAiHairline & EditorialLiveStepLedger](../../packages/dejavu_ui/lib/src/ai_progress_primitives.dart)**：2px 流光/呼吸顶栏发丝线与内联可折叠步骤轨迹账本；在 `MediaQuery.disableAnimationsOf(context)` 下自动退化为静态色条；在 `320dp + 1.5x` 字号窄屏自动将元数据与停止胶囊折行，零溢出。
- **[AiCitationChip / EditorialCitationPopover / EditorialCitationEvidenceSheet](../../packages/dejavu_ui/lib/src/citation_primitives.dart)**：支持结构化语义语境胶囊（向后兼容纯 `[n]`/`[T#]` 文本调用）、桌面端 `150ms` 悬停触发与 `160ms` 延迟关闭的边缘防裁切悬浮引文卡，以及移动端 `‹ 1 / N ›` 翻页证据抽屉。[双主题与大字号回归](../../packages/dejavu_ui/test/dejavu_ui_test.dart)
