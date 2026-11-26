# 出版级设计系统（Design System）

> 状态：部分实现（M0.4 字体资产已落地，双主题与原语在 M3.1 补全）  
> 核对日期：2026-11-26  
> 上游设计：[`docs/ui-design.md`](../ui-design.md)

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| 打包字体家族与 CJK 回退链 | [`packages/dejavu_ui/lib/src/typography_fonts.dart`](../../packages/dejavu_ui/lib/src/typography_fonts.dart)、[`apps/dejavu/pubspec.yaml`](../../apps/dejavu/pubspec.yaml) | `packages/dejavu_ui/test/smoke_test.dart`、`apps/dejavu/test/font_assets_test.dart` |

## 1. 打包字体资产（OFL）
- `DejavuSans`：`Inter`（400/600 + Italic）+ `Noto Sans CJK SC` 等中文字体回退链。
- `DejavuSerif`：`Liberation Serif`（400/700 + Italic）+ `Noto Serif CJK SC` 等中文衬线回退链，用于报头、首楼标题与引用装饰。
- `DejavuMono`：`JetBrains Mono`（400/500/600/700），用于楼层号、时间戳、回复数、买卖区价格、Token 计数与代码块。
