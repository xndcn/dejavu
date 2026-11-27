# 出版级设计系统（Design System）

> 状态：M3.1 & v4.0 双端出版级精修（全站零原生 Material Slider/Switch，Obsidian 实心按钮 WCAG AA ≥ 5.0:1，桌面/移动自适应弹窗）  
> 核对日期：2026-11-27  
> 上游设计：[`docs/ui-design.md`](../ui-design.md)、[`docs/interaction-spec.md`](../interaction-spec.md)

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| 打包字体家族与 CJK 回退链 | [`typography_fonts.dart`](../../packages/dejavu_ui/lib/src/typography_fonts.dart)、[`apps/dejavu/pubspec.yaml`](../../apps/dejavu/pubspec.yaml) | `apps/dejavu/test/font_assets_test.dart` |
| Editorial Paper & Obsidian Ink Token（含 `accentAiFilled` / `accentEditorialFilled` 暗色实心按钮 WCAG AA 色阶）与动效节奏 | [`tokens.dart`](../../packages/dejavu_ui/lib/src/tokens.dart) | `packages/dejavu_ui/test/dejavu_ui_test.dart` |
| 9 档出版级排印阶梯（支持实时字号/衬线切换） | [`typography.dart`](../../packages/dejavu_ui/lib/src/typography.dart) | `dejavu_ui_test.dart` |
| 论坛 HTML 原色 WCAG AA 对比度自适应 | [`color_contrast.dart`](../../packages/dejavu_ui/lib/src/color_contrast.dart) | `dejavu_ui_test.dart` |
| Material + Forui 双主题桥接工厂 | [`theme_bridge.dart`](../../packages/dejavu_ui/lib/src/theme_bridge.dart) | `dejavu_ui_test.dart` |
| 出版级核心原语（Surface/Skeleton/Empty/Banner/Button/Citation[含悬浮引文预览]/KeyCap/带发丝描边 MonogramAvatar/Hairline） | [`primitives.dart`](../../packages/dejavu_ui/lib/src/primitives.dart) | `dejavu_ui_test.dart` |
| 触感交互、建筑风控件与 `showEditorialAdaptiveSheet`（桌面居中浮层卡 / 移动底部抽屉自适应） | [`interaction_primitives.dart`](../../packages/dejavu_ui/lib/src/interaction_primitives.dart) | `dejavu_ui_test.dart`、`apps/dejavu/test/shell_test.dart` |

## 关键品质校验
- Paper 与 Obsidian 两套主题正文对比度均 `>= 11:1`（WCAG AAA），次要文本与双声道强调色（`accentEditorial` / `accentAi`）均 `>= 4.5:1`（WCAG AA），由单元测试自动守护。
- Obsidian 浮层具备 `1px` 顶边微高光；Paper 浮层具备柔和纸面落影。
- 全站图标统一采用 `forui` 内置 `1.5px` 线性 Lucide 图标（`FIcons`）。
