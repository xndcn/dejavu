# 列表、阅读画布与媒体画廊（`feed-reader`）

> 状态：M3.4–M3.5 & v4.0 双端走查精修已完整实现  
> 核对日期：2026-11-27  
> 上游设计：[`docs/ui-design.md`](../ui-design.md) §6.2–6.3、[`docs/interaction-spec.md`](../interaction-spec.md) §1、§3–4

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| 出版级列表行、三态阅读点、键盘焦点高亮、右对齐买卖价格徽标、内联附图微标、`✦ AI 已析`、桌面右键/移动长按「生成/查看 AI 总结」、移动横滑手势与 150ms 意图预取 | [`feed_row.dart`](../../apps/dejavu/lib/features/feed/feed_row.dart) | `apps/dejavu/test/feed_test.dart` |
| 双层折叠报头、原位展开置顶抽屉、分段排序、`j/k` 自动平滑滚入视口、顶部零遮挡内联条 / 下滑悬浮胶囊双态 SWR 更新提示、自适应子版块弹窗 | [`feed_page.dart`](../../apps/dejavu/lib/features/feed/feed_page.dart) | `apps/dejavu/test/feed_test.dart` |
| 8 类 Block + 5 类 Inline IR 渲染、生命周期安全的 `_ManagedInlineRichText` 链接识别器释放、颜色对比度适配、智能视频卡片、480px 长图夹紧与 2-up 网格 | [`content_view.dart`](../../apps/dejavu/lib/features/reader/content_view.dart) | `apps/dejavu/test/reader_test.dart` |
| 680px 阅读画布、响应式窄栏顶栏、首楼下内联 AI 脉络速览卡、单楼「问 AI 解读本楼」、滚动联动标题栏、移动端沉浸隐藏顶栏柔和渐变幕、一键「只看楼主」、书页脚分割线、`← 返回 #X 楼` 上下文胶囊与前插页锚点补偿 | [`thread_reader_pane.dart`](../../apps/dejavu/lib/features/reader/thread_reader_pane.dart) | `apps/dejavu/test/reader_test.dart`、`scroll_perf_and_anchor_test.dart` |
| 自适应 `Aa` 排印工作室（桌面居中浮层卡 / 移动底部抽屉、含中文衬线/无衬线真实字体标本卡）与精密刻度触觉跳页器 | [`reader_sheets.dart`](../../apps/dejavu/lib/features/reader/reader_sheets.dart) | `apps/dejavu/test/reader_test.dart`、`shell_test.dart` |
| 全屏暗房图片画廊、Hero 共享转场、刘海屏安全隐藏偏移、桌面鼠标左右翻页箭头与下拉阻尼关闭 | [`image_gallery_page.dart`](../../apps/dejavu/lib/features/gallery/image_gallery_page.dart) | `apps/dejavu/test/reader_test.dart` |

## 关键交互契约
- 置顶帖在最新/热门/精华三种模式下均从主列表去重过滤，顶部「置顶 N」点击后在列表顶**原位平滑展开**归档抽屉（告别生硬弹层）；`最新/热门/精华` 采用无裁剪分段控件并在移动端向下滚动时柔和折叠。
- 列表行左右双列单行元数据在 320px + 1.5x 系统字号缩放下无横向溢出；发帖日期永不伪造 `00:00`。
- 移动端列表行内建弹簧阻尼横滑手势：向右滑直达 `LastPage()` 最新回复，向左滑一键标为已读（已追平帖切为 AI 速览）；同时保留右侧回复·时间辅助快达热区，点击瞬间即切换为已追平样式。
- 启动缓存已呈现后，若后台 SWR 拉回更新内容，**绝不强行顶换视口**，改为缓冲并在顶部滑出非侵入式「`有 N 条新动态 · 点击更新`」胶囊（彻底取代 PoC「回溯」补丁），点击后平滑滚回顶部并优雅合入。
- 阅读画布正文严格限制在 `680px` 黄金测度内，使用 `SelectionArea` 支持自由划词复制；滚动越过首楼后顶栏自动淡入帖子标题与实时楼层；移动端深滚自动隐藏顶/底栏保留 `2px` 进度条，提供一键「只看楼主」筛选、书页脚分割线、统一拇指胶囊（短按下一楼/长按上一楼 + AI 摘要）及定制 `Aa` 纸面色卡与刻度触觉跳页器。
- 前插上一页时通过顶部可见楼层 `GlobalKey` 采样 + 最多 20 帧残差修正（阈值 `≤ 0.5px`）消除视口跳变；点击引用或 AI `[n]` 芯片跳转后播放 `650ms` 柔光脉冲并浮现 10 秒 `← 返回 #X 楼`（移动端 AI 跳转另附 `回到 AI 摘要`）胶囊。
