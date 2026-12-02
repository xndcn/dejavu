# 列表、阅读画布与媒体画廊（`feed-reader`）

> 状态：M3.4–M3.5、v4.0 双端走查精修及 S3-C 列表读态已实现\
> 核对日期：2026-11-30\
> 上游设计：[`docs/ui-design.md`](../ui-design.md) §6.2–6.3、[`docs/interaction-spec.md`](../interaction-spec.md) §1、§3–4

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| S3-C 三轨列表行与分平台左内边距 `FeedRowGrid`、标题首行视觉对齐 `_RenderAlignedHeadline`、内联标题标签与共用底栏排印 `_FeedMetadataText`、键盘焦点高亮、桌面右键/移动长按「生成/查看 AI 总结」、移动横滑手势与 150ms 意图预取 | [`feed_row.dart`](../../apps/dejavu/lib/features/feed/feed_row.dart) | [列表测试](../../apps/dejavu/test/feed_test.dart)、[双端首行像素回归](../../apps/dejavu/integration_test/feed_headline_alignment_test.dart) |
| 最左缘读态书脊与 Android 曲屏留边 `_ReadStateSpine`、右缘选中和高亮 `EditorialFeedRow`、已追平退墨 `_AuthorRail` / `_ThreadHeadline` / `_Byline`、局部小字对比度 `_caughtUpMetadataColor`、回复跳转热区与纯热度回复数 `_ActivityRail` / `_ReplyBadge` | [`feed_row.dart`](../../apps/dejavu/lib/features/feed/feed_row.dart) | `apps/dejavu/test/feed_test.dart` |
| 列表 `onOpenReplies` 到阅读器 `_loadSelection`，精确回复落点与短楼层对齐 `_positionReplyLanding`，离线回复落点后的显式跳页与断点恢复 `_loadAnchor` | [`feed_page.dart`](../../apps/dejavu/lib/features/feed/feed_page.dart)、[`thread_reader_pane.dart`](../../apps/dejavu/lib/features/reader/thread_reader_pane.dart) | [阅读器测试](../../apps/dejavu/test/reader_test.dart)、[浏览集成测试](../../apps/dejavu/integration_test/browse_flow_test.dart) |
| 复用 `FeedRowGrid` 的双行标题加载骨架、双层折叠报头、原位展开置顶抽屉、分段排序、`j/k` 自动平滑滚入视口、顶部零遮挡内联条 / 下滑悬浮胶囊双态 SWR 更新提示、自适应子版块弹窗 | [`feed_page.dart`](../../apps/dejavu/lib/features/feed/feed_page.dart) | `apps/dejavu/test/feed_test.dart` |
| 最新主题按本地日期插入微沉眉带，日期分桶 `bucketFeedDates`、`_FeedDateDivider` 与行边线 `showBottomBorder` | [`feed_row.dart`](../../apps/dejavu/lib/features/feed/feed_row.dart)、[`feed_page.dart`](../../apps/dejavu/lib/features/feed/feed_page.dart) | `apps/dejavu/test/feed_test.dart` |
| 内容流底线由 `EditorialFeedRow` 与 `_FloorCard` 共用 `contentDivider`，各自通过 `showBottomBorder` 为交接标记让位 | [`feed_row.dart`](../../apps/dejavu/lib/features/feed/feed_row.dart)、[`thread_reader_pane.dart`](../../apps/dejavu/lib/features/reader/thread_reader_pane.dart) | [列表分隔、选中右缘、读态书脊与日期眉带](../../apps/dejavu/test/feed_test.dart)、[楼层分隔、书签与新回复夹页线](../../apps/dejavu/test/reader_test.dart) |
| 8 类 Block + 5 类 Inline IR 渲染、生命周期安全的 `_ManagedInlineRichText` 链接识别器释放、颜色对比度适配、智能视频卡片、正文图片与 A+B 融合多图拼版 | [`content_view.dart`](../../apps/dejavu/lib/features/reader/content_view.dart)、[`post_image_layout.dart`](../../apps/dejavu/lib/features/reader/post_image_layout.dart)、[`post_image_group.dart`](../../apps/dejavu/lib/features/reader/post_image_group.dart) | `apps/dejavu/test/post_image_layout_test.dart`、`apps/dejavu/test/reader_test.dart` |
| 楼层正文前置报刊引线、内联楼层定位、已缓存原楼预览与画廊 | [`reply_ribbon.dart`](../../apps/dejavu/lib/features/reader/reply_ribbon.dart)、[`content_view.dart`](../../apps/dejavu/lib/features/reader/content_view.dart)、[`thread_reader_pane.dart`](../../apps/dejavu/lib/features/reader/thread_reader_pane.dart) | `apps/dejavu/test/reader_test.dart` |
| 680px 阅读画布、响应式窄栏顶栏、按已存楼层续读、楼层吸顶元信息栏（作者/时间/楼层号随楼层吸顶并随底边顶出）、首楼下内联 AI 脉络速览卡、单楼「问 AI 解读本楼」、滚动联动标题栏、一键「只看楼主」、书页脚分割线、`← 返回 #X 楼` 上下文胶囊与前插页锚点补偿 | [`thread_reader_pane.dart`](../../apps/dejavu/lib/features/reader/thread_reader_pane.dart) | `apps/dejavu/test/reader_test.dart`、`scroll_perf_and_anchor_test.dart`、[双端续读集成测试](../../apps/dejavu/integration_test/browse_flow_test.dart) |
| 长帖「宏脊放大镜微图导航」（`H1 居中加权浮岛` + `S1 随镜收缩`）：内容体量加权单源坐标与自适应浮岛高度、三级出版级版面微缩绘制、单调真放大（`≥ 1.85×`）B3 放大镜、固定宽双栏轨、快慢左拉与 `Shift` 切换、随镜收缩磨砂日期/时段列、双端收起态手柄、慢速 500ms 可取消预窥与 `Aa`/设置页双入口同步 | [`thread_minimap_model.dart`](../../apps/dejavu/lib/features/reader/thread_minimap_model.dart)、[`thread_minimap_scrubber.dart`](../../apps/dejavu/lib/features/reader/thread_minimap_scrubber.dart)、[`thread_reader_pane.dart`](../../apps/dejavu/lib/features/reader/thread_reader_pane.dart)、[`reader_sheets.dart`](../../apps/dejavu/lib/features/reader/reader_sheets.dart) | `apps/dejavu/test/thread_minimap_test.dart`、`apps/dejavu/test/settings_test.dart` |
| 进入快照 `_entrySnapshot`、新回复计数与 `_NewRepliesDivider`，共用 `_StickyFloorItem` 的页眉槽位 | [`thread_reader_pane.dart`](../../apps/dejavu/lib/features/reader/thread_reader_pane.dart) | `apps/dejavu/test/reader_test.dart` |
| 自适应 `Aa` 排印工作室（桌面居中浮层卡 / 移动底部抽屉、含中文衬线/无衬线真实字体标本卡）与精密刻度触觉跳页器 | [`reader_sheets.dart`](../../apps/dejavu/lib/features/reader/reader_sheets.dart) | `apps/dejavu/test/reader_test.dart`、`shell_test.dart` |
| 共享缩略图和原图状态、「加载原图」与字节发丝线、长图展开与收起、双分区图片菜单 | [`post_image.dart`](../../apps/dejavu/lib/features/reader/post_image.dart)、[`post_image_menu.dart`](../../apps/dejavu/lib/features/reader/post_image_menu.dart) | `apps/dejavu/test/reader_test.dart` |
| 精装档案条、连续附件索引栈、双分区附件菜单与保存反馈 | [post_attachment.dart](../../apps/dejavu/lib/features/reader/post_attachment.dart)、[post_attachment_menu.dart](../../apps/dejavu/lib/features/reader/post_attachment_menu.dart) | `reader_test.dart`、`forum_attachment_service_test.dart` |
| 全屏暗房、Hero、捏合缩放、跟手平移、桌面滚轮与快捷键、进度环和胶片索引 | [`image_gallery_page.dart`](../../apps/dejavu/lib/features/gallery/image_gallery_page.dart)、[`gallery_slide.dart`](../../apps/dejavu/lib/features/gallery/gallery_slide.dart)、[`gallery_chrome.dart`](../../apps/dejavu/lib/features/gallery/gallery_chrome.dart)、[`photo_hero_flight.dart`](../../apps/dejavu/lib/features/gallery/photo_hero_flight.dart) | `apps/dejavu/test/reader_test.dart` |

## 关键交互契约
- 置顶帖在最新/热门/精华三种模式下均从主列表去重过滤，顶部「置顶 N」点击后在列表顶**原位平滑展开**归档抽屉（告别生硬弹层）；`最新/热门/精华` 采用无裁剪分段控件并在移动端向下滚动时柔和折叠。
- 版块「最新」主列表按可见主题的末回时间划分本地日历日。游标从今天起，仅在日期严格早于游标时插入眉带并推进游标，短暂时间倒挂也只出现一次同日眉带。昨天显示「昨天」、`MM-dd` 与 `YESTERDAY`，当年更早日期显示「M月d日 · 周X」与英文星期缩写，跨年显示「yyyy年M月d日 · 周X」与年份。Obsidian 暗色下眉带使用抬高一档的石板阶梯底、`borderStrong` 顶线、`inkSecondary` 刻痕与 `inkPrimary` 主标签，确保暗屏辨识度。眉带随主题挂在同一列表项内，键盘高亮、滚入视口和打开操作沿用主题索引，移动横滑作用于主题行。眉带顶边接替上一行底边，首项眉带紧接报头时省略顶边。
- S3-C 三轨网格由版块、作者主题行与骨架共用，左内边距为 Android 16px、桌面 14px，右 13px、上下各 11px。38px 左轨、弹性中栏、50–64px 右轨之间各留 10px。网格按缩放后的双行标题和署名计算最小内容高度，使单、双行帖高度差维持在约 10–14px，整条右轨热区至少 52px 高。标题以实际排版后的首行基线计算绘制位移，使首行主要笔画与头像、回复数徽标共用顶线。首行含中日韩字形时取缩放字号的 85% 作为参考笔画高度，其余取 Inter 的 74%。只有排在首行的字形参与这一选择，标题行盒仍按原排版参与行高计算。
- 列表行全宽底线与楼层正文容器底线均为 1px，使用 `contentDivider`。Obsidian 使用 `borderStrong`（`#34343F`），Paper 沿用 `borderHairline`。楼层底线占满正文容器宽度，正文左右内边距各 20px，标准节奏楼底留白 24px，下一楼作者页眉顶部留白 12px。`showBottomBorder` 为 `false` 时省去底线，由接续的日期眉带、书签或新回复夹页线承接。
- `_ReadStateSpine` 距行顶 16px，与 34px 头像槽垂直居中。Android 距行左缘 8px、距头像 7px，为微曲屏边缘留出余量。桌面距行左缘 4px、距头像 9px。书脊为 3×24px、`BorderRadius.zero` 的实心矩形。未读一律用 `accentEditorial`，有新回用 `Color.lerp(inkPrimary, inkSecondary, t)`（Paper 0.78，Obsidian 0.72），在各自的 `bgSurface` 上均超过 9:1。已追平不画书脊。桌面选中态用 `bgActive` 与 2.5px 朱砂右线，键盘高亮用 72% `bgSubtle` 与 2.5px `borderStrong` 右线，悬停使用同样淡底。静息态与骨架保留等宽右缘占位。
- 未读标题用 `inkPrimary` w600，有新回用 `inkPrimary` w500。已追平及已出用 w400 和 `Color.lerp(inkSecondary, inkTertiary, t)`（Paper 0.30，Obsidian 0.35），在两套主题的 `bgSurface` 和 `bgActive` 上达到 WCAG AA。已追平头像以 62% 不透明度及 65% 饱和度显示，发帖人、末回人（含自回「楼主」）与裸回复数共用列表局部派生色 `Color.lerp(inkSecondary, inkTertiary, t)`（Paper 0.32，Obsidian 0.40）。三者在 `bgSurface` 和 `bgActive` 上均达到 4.5:1，对比度低于同底色的已追平标题。其余状态的两位署名使用 `inkSecondary`。标题最多两行，依次内联「精」「已出」和分类，包邮同排，价格靠右。已出帖删除线仅绘于标题文字和价格，窄屏下前缀最多占一行。零回复时署名右端显示「暂无回复」。
- 头像下方居中显示五字符发帖日（当年 `MM-dd`、跨年 `yy/MM`），用 `metaMono`、`inkTertiary` w400 和 −0.2px 字距，Tooltip 保留原日期精度。末回时间使用右对齐 `metaMono`，本地当天显示 `HH:mm`，其他日期显示 `MM-dd`。有新回时用 `inkSecondary` w500，其余用 `inkTertiary` w400。日期、时间及两位署名共用 10.5px 基准字号、同一行盒和基线，放大上限由 38px 左轨与五个等宽字符决定。320px + 1.5 倍字号下，长署名在各自分配的宽度内省略。`EditorialFeedRow.now` 可注入格式化参考时刻。
- 整条右轨可点，并独立播报回复数、末回时间与跳转动作。有新回复为「跳到第一条新回复」，未打开或已追平为「跳到最后一条回复」，零回复为「查看首楼」。主行打开操作播报主题和「未读帖子」或「有新回复」。回复数与附图、附件、靛蓝 AI 图标共用头像的 34px 高槽位，图标同排并对齐头像底边。桌面悬停可查看图标说明，Android 长按图标打开帖子操作菜单，短屏或大字号下可滚动至最后一项。
- `_ReplyBadge` 对所有已追平帖显示右对齐的裸数字，包括零回复，使用透明底、无边框和已追平署名同色的 w400 数字。其余状态按热度使用三档样式。零回复用透明底、1px `borderHairline` 和 `inkTertiary` w400。1–99 回复用实体底和 `inkPrimary` w600，Paper 底色由 `bgSubtle` 向 `borderStrong` 混合 22%，Obsidian 由 `bgActive` 向 `borderStrong` 混合 12%。百楼热帖用 `semanticWarn` w700，Paper 底和 1px 框分别为 12% 和 28% 琥珀，Obsidian 为 14% 和 34%，有新回时沿用同一热度样式。
- 移动端列表行内建弹簧阻尼横滑手势。右滑、右轨、桌面右键和移动长按菜单共用回复跳转，左滑一键标为已读（已追平帖切为 AI 速览）。成功读取正文或明确标记已读并写入断点后才改变阅读标记。
- 启动缓存已呈现后，若后台 SWR 拉回更新内容，**绝不强行顶换视口**，改为缓冲并在顶部滑出非侵入式「`有 N 条新动态 · 点击更新`」胶囊（彻底取代 PoC「回溯」补丁），点击后平滑滚回顶部并优雅合入。
- 阅读画布正文严格限制在 `680px` 黄金测度内，使用 `SelectionArea` 支持自由划词复制；滚动越过首楼后顶栏自动淡入帖子标题与实时楼层；移动端深滚自动隐藏顶/底栏保留 `2px` 进度条，提供一键「只看楼主」筛选、书页脚分割线、统一拇指胶囊（短按下一楼/长按上一楼 + AI 摘要）及定制 `Aa` 纸面色卡与刻度触觉跳页器。
- 前插上一页时通过顶部可见楼层 `GlobalKey` 采样 + 最多 20 帧残差修正（阈值 `≤ 0.5px`）消除视口跳变；点击引用或 AI `[n]` 芯片跳转后播放 `650ms` 柔光脉冲并浮现 10 秒 `← 返回 #X 楼`（移动端 AI 跳转另附 `回到 AI 摘要`）胶囊。
- 桌面帖子行与阅读楼层的右键菜单在指针处直接显示全部菜单项，省去展开和逐项淡入。帖子行右键也不启动主键水波纹。实现见 [feed_row.dart](../../apps/dejavu/lib/features/feed/feed_row.dart) 与 [thread_reader_pane.dart](../../apps/dejavu/lib/features/reader/thread_reader_pane.dart)。
- 下载分块只驱动列表底部的进度条，缓存帖行在 SWR 数据合入前保持稳定。阅读时从布局后的实际可见范围更新楼层号、阅读进度与恢复位置，单次滚动条跳转也能落到目标楼层。楼层号与进度发丝线局部更新；合并楼层、页界和楼主筛选结果随加载页变化重算，同一份数据在滚动期间复用。回归覆盖 [feed_test.dart](../../apps/dejavu/test/feed_test.dart) 和 [scroll_perf_and_anchor_test.dart](../../apps/dejavu/test/scroll_perf_and_anchor_test.dart)。
- Android [帖子行](../../apps/dejavu/lib/features/feed/feed_row.dart)在按住 150ms 后预取落地页，移动超过设备触摸容差、提前松手或取消手势会撤销待执行的预取。纵向浏览及横滑操作由各自手势处理。[移动报头](../../apps/dejavu/lib/features/feed/feed_page.dart)随滚动局部折叠排序栏，仅在有待合入更新时因越过顶部阈值切换提示位置。回归见 [feed_test.dart](../../apps/dejavu/test/feed_test.dart)。
- [手机阅读页](../../apps/dejavu/lib/features/reader/thread_reader_pane.dart)在标题出现、手动深滚收起工具栏和反向滚动恢复工具栏时复用楼层列表。底部胶囊按自身含安全区的高度滑动；短按下一楼、长按上一楼会将相邻楼层对齐阅读区顶部，并保留胶囊供连续操作。窄屏大字号下页码和楼层允许分行显示，页眉随内容增高。[滚动回归测试](../../apps/dejavu/test/scroll_perf_and_anchor_test.dart)覆盖连续步进、反向步进、手动显隐和正文列表复用。
- 滚动浏览帖子正文时，通过 Sliver 管线原生吸顶层（`_SliverStickyFloorOverlay` + `AbstractLayoutBuilder` 同步布局回调）在 `RenderViewport.performLayout` 阶段（含 `SuperSliverList` 高度校正 `scrollOffsetCorrection` 重排后）直接将当前楼层的作者、发帖时间与楼层号元信息栏固定在视口坐标 `y = 0`，避免列表项重绘、双层位移抵消抖动与 1 帧滞后；楼层间（含首楼下内联 AI 脉络卡与跨页书页脚分割线）零间隙衔接，上一楼吸顶栏保持固定直至下一楼元信息栏触及其底边并逐像素平滑顶出接替，吸顶区拦截点击穿透且支持右键/长按楼层菜单；移动端隐藏顶栏时紧贴进度发丝线下方呈现。回归覆盖 [scroll_perf_and_anchor_test.dart](../../apps/dejavu/test/scroll_perf_and_anchor_test.dart)。
- 点击任意楼层（含吸顶栏）的作者头像或用户名弹出他人成员档案弹层/右侧抽屉（[member_dossier_sheet.dart](../../apps/dejavu/lib/features/profile/member_dossier_sheet.dart)）：利用楼层 `AuthorPreview` 零等待展示身份并后台 SWR 补齐 `space.php` 完整资料，支持一键「本帖只看 TA」、查看本地缓存交集与实时分页拉取 TA 的主题；阅读器同时以 90 秒闲置暂停策略采集有效阅读时长落入 `reading_activity`。回归覆盖 [settings_test.dart](../../apps/dejavu/test/settings_test.dart)。

- [帖子列表](../../apps/dejavu/lib/features/feed/feed_page.dart)的标题、键盘打开与意图预取共享落点。默认回到上次停留的楼层，关闭自动续读后从首页打开。近期足迹、全部足迹与成员档案中的已读帖标题也按此偏好打开。桌面「继续上次阅读」、回复跳转与指定楼层引用各自使用明确的目标。
- 回复跳转使用打开时的阅读进度，以严格晚于 `lastOpenedAt` 的第一条现存回复为落点，允许跨页。未打开或已追平时直达最后一条现存回复，零回复打开首楼。布局对齐期间显示阅读骨架，第一帧正文直接显示目标楼层及其夹页线。短楼层按对齐所需补足页尾滚动空间，作者栏和正文共用原有跳楼高亮。目标楼层距视口顶部不超过 0.5 个逻辑像素时，断点记在目标楼层。刷新失败时保留可用缓存、显示对应错误并提供重试，保留之前的阅读进度。此时手动跳页会向论坛复核目标页；先显示缓存期间仍保留旧断点，目标页刷新成功后清除离线提示，按当前可见楼层恢复保存。阅读器页码器的「末页」和 `Shift+G` 仍按页打开末页首楼。
- [阅读器](../../apps/dejavu/lib/features/reader/thread_reader_pane.dart)在本次打开前读取一次已存楼层 ID。该楼作者行上方显示 8×12 朱砂燕尾书签、「上次读到这里」和 1px 中性发丝线，页首断点合并显示「第 N 页」。标记跟随楼层离开视口，本次滚动、页内跳转、筛选和后台更新进度均保留原位置。首次打开或当前楼层集合中没有对应 ID 时不显示。关闭自动续读仍显示标记并保存新进度。[Android / Linux 场景回归](../../apps/dejavu/integration_test/browse_flow_test.dart)
- 同一进入快照还保存上次打开时间与当时的回复数，切帖或再次从列表触发回复跳转时重新读取。已访问主题在当前可见楼层中，与回复跳转共用同一时间判断，排除首楼和已删除楼层。已加载末页时显示当前可见流中的精确条数。未到末页时，全部楼层视图在列表回复数与快照差值足以覆盖可见新楼时显示该差值，其余情况显示「N+ 条」。筛选按可见作者重算起点和条数。夹页线挂在楼层吸顶布局的页眉槽内，页首由夹页线合并页码。同楼先显示书签。前一可见楼的底边由夹页线或书签接替。跳转高亮从该楼作者栏开始，夹页线保留画布底色。

- [阅读器](../../apps/dejavu/lib/features/reader/thread_reader_pane.dart)在切帖或退出时先捕获当前帖号、可见楼层和回复数，再异步写入活动与阅读断点。Android 和 Linux 重开帖子时将已存楼层的起点对齐阅读区顶部，以滚动后的首个可见楼层更新断点。恢复跳转完成布局前保留原断点。续读到页首时，后续滚动才触发自动前插上一页。前插控件在加载期间保持高度，阅读器在本帧布局完成后采样可见楼层进行位置补偿。在同一楼内小幅滚动后反复进出应仍回到该楼，主动回滚到较早楼层后则从较早楼层续读。档案首页和足迹列表可在写入完成后立即反映新的阅读位置。

- [EditorialFeedPane](../../apps/dejavu/lib/features/feed/feed_page.dart) 同时承载版块与作者主题。作者视图显示作者名、搜索结果总数和独立的未读筛选，使用论坛返回的下一页链接续查；搜索结果复用主列表的去重、读态书脊、续读、交易标记和帖子操作。翻页失败保留已加载结果并提供「重试下一页」。[双端导航与断网重试测试](../../apps/dejavu/test/settings_test.dart)

- 作者列表启动优先显示已缓存的完整分页结果；过期时后台复核，顺序或成员变化由更新提示合入。加载正文失败保留未读状态。子版块选择面板在根导航器打开，以便遮盖工作台与 HUD。桌面右键菜单使用根层菜单的本地坐标定位，换帖后的刷新与楼层跳转由新阅读器处理。[帖子列表](../../apps/dejavu/lib/features/feed/feed_page.dart)、[列表行](../../apps/dejavu/lib/features/feed/feed_row.dart)、[回归测试](../../apps/dejavu/test/settings_test.dart)

- [读帖面板的 loadAllPosts](../../apps/dejavu/lib/features/reader/thread_reader_pane.dart) 将当前页码及总页数回报给单帖 AI 面板。停止生成或切帖后中止后续抓取与跨帖写入。

- 从专题引用打开原帖后，切帖或关闭阅读器会撤销本次锚点页的网络请求。已退场页面的请求结束时，取消订阅可以正常完成；仍在阅读的页面继续显示真实网络错误。[阅读器](../../apps/dejavu/lib/features/reader/thread_reader_pane.dart) · [存储层回归](../../packages/forum_store/test/forum_store_test.dart)

- [楼主筛选与跳页](../../apps/dejavu/lib/features/reader/thread_reader_pane.dart)：筛选期间保存进入筛选前的楼层，关闭后按楼层 ID 和楼内偏移恢复视口。楼主徽标、吸顶栏与筛选共用经版块列表或首楼确认的作者 ID；直接打开后页且缺少本地身份时，点筛选才读取首页。显式跳页在收到目标页后重设页集合，布局完成后按目标页第一楼定位，以实际可见楼层保存断点。刷新失败时保留原阅读内容。
- [快速跳页器](../../apps/dejavu/lib/features/reader/reader_sheets.dart)显示已加载页实际楼层；未加载页依据已观察的分页边界估算、按已知总楼数截断，依据不足时显示待加载。操作按可用宽度换行，短屏可滚动。[双端集成回归](../../apps/dejavu/integration_test/browse_flow_test.dart)

- [Aa 浮层](../../apps/dejavu/lib/features/reader/reader_sheets.dart)与设置页共享七档节奏。[阅读画布](../../apps/dejavu/lib/features/reader/thread_reader_pane.dart)按节奏设置楼底留白，在排印动画的每次布局中按首个可见楼层校正滚动偏移，只忽略浮点计算误差，避免逐帧亚像素位移在连续换档后累积。吸顶作者栏跟随画布的主题色逐帧更新；窄屏大字号下标题字体名称可排到 Aa 字样下方。[锚点逐帧回归](../../apps/dejavu/test/scroll_perf_and_anchor_test.dart)
- [正文渲染](../../apps/dejavu/lib/features/reader/content_view.dart)使用主题的正文和引用段距。[长引用](../../apps/dejavu/lib/features/reader/collapsible_quote_body.dart)按实际宽度布局一次，正文高度超过「缩放后的引用行高 × 4.5 + 22px」时提供原位折叠。来源眉标始终可点，嵌套引用共用最外层展开动作，展开后可选字、打开链接及图片。在超过一屏的引文末尾收起时，视口随正文缩短而回移，使操作行留在原处。
- 楼层正文开头连续的纯 `PostRefInline` 文本块显示报刊引线。原楼先查已加载楼层索引，再按 ID 批量补读本地缓存。紧邻关系按当前筛选后的可见楼层顺序判断。远距命中显示压缩空白后的单行纯文本摘录（含图片、附件标记），删除楼显示「该楼层已删除」。楼号优先使用原楼实际楼号，再规范化链接标签。
- 点引线主体切换原位预览，超长内容复用 `CollapsibleQuoteBody`，预览内的楼层引用只提供定位。预览图片以独立 Hero 标识打开该原楼画廊。右端「定位」、未缓存时的整条引线及混排正文里的站内链接沿用 `ContainingPost`、定位高亮和回溯胶囊。回溯恢复离开前的楼层及楼内偏移，跨页返回也以该楼更新阅读断点。跨帖链接直接打开应用内对应主题和楼层。[引线回归](../../apps/dejavu/test/reader_test.dart)
- Obsidian 正文单图与多图拼版瓦片对已解码图片应用与[设置预览](../../apps/dejavu/lib/features/settings/settings_subpages.dart)共享的降亮矩阵，RGB 通道缩放至 82%，保留 Alpha。Hero 固定起飞时已解码的一帧，裁切跟随几何展开，亮度连续恢复，[全屏画廊](../../apps/dejavu/lib/features/gallery/image_gallery_page.dart)以原始颜色显示图片。[阅读器与画廊回归](../../apps/dejavu/test/reader_test.dart)

## 正文配图与暗房

- 单图与连续多图拼版优先读取已落盘原图。正文槽按布局宽度与设备像素比选用 64 物理像素解码档位，常规范围 160–2048，极长图将解码最长边限制在 4096 像素以内。单图缺少尺寸先使用 16:10 占位，多图拼版缺少尺寸先按 4:3 视为常规图占位；读取已记忆的比例或取得实际尺寸后立即重新拆段与排版。位于视口上方的单图或多图组改变高度时，统一经 `ImageReflowAnchorHost` 同帧回补阅读偏移。
- 连续 2 张及以上 `ImageBlock`（引用块外）由[纯几何求解器](../../apps/dejavu/lib/features/reader/post_image_layout.dart)与[多图组组件](../../apps/dejavu/lib/features/reader/post_image_group.dart)处理：遍历保序拆段，超长图（`h/w > 2.1`）与超宽图（`w/h > 2.4`）单独拆出全宽呈现（超长图复用 480px 顶部裁切与展开，超宽图完整宽度渲染并附右上角 `全景 · X.X:1` 徽标）；其余连续常规图（≥ 2 张）合并为接触印相画框（3 图用闭式零裁切不对称求解，2/4/5/6/7/8/9+ 图用 Knuth-Plass DP 等高齐行，外框 `8px` 圆角 + `1px` 发丝边，内部 `3px` 露画布底色零圆角瓦片）。超过 9 张默认在第 9 格叠加 `+N` /「展开余下拼版」暗幕，点击原位展开余下等高齐行拼版并在顶栏增加「折回 9 张」。2 张及以上图组顶部始终固定统一状态栏，支持「按原比例展开」为单列自然比例图流（左上角附 `1 / N` 序号标）与「收起为图组」；关闭「连续多图默认合并排布」后默认单列并在同位置保留「合并为图组」入口。引用块内部保持单列。回归覆盖 [post_image_layout_test.dart](../../apps/dejavu/test/post_image_layout_test.dart)、[reader_test.dart](../../apps/dejavu/test/reader_test.dart) 与 [scroll_perf_and_anchor_test.dart](../../apps/dejavu/test/scroll_perf_and_anchor_test.dart)。
- 有缩略图时先铺底，按「图片与流量」及实际视口排队升级。缩略图和原图共用底边 2px 发丝线与右下等宽进度；并行下载时优先显示首张缩略图的进度，首帧就绪后接力显示原图进度。没有原图传输时，缩略图首帧就绪后进度淡出，右下角显示「加载原图」。原图首帧解码后在 180ms 内交叉淡入，进度同步淡出并清除由旧预览触发的重试提示。缩略图阶段以 GIF 微标提示已识别动图。失败后可原位重试，也可打开画廊重试。减少动效时即时切换。
- 单图的逻辑高度超过 480px 且高宽比超过 1.35 时按顶部裁切，底部 72px 渐隐覆层居中放置「展开长图」胶囊。展开在正文内发生，图片主体仍打开画廊。展开后「收起长图」吸附于图片底边，收起时按其上方缩短的高度回补滚动。
- 正文图片长按打开可滚动的编辑式抽屉，桌面右键在指针处直接显示紧凑菜单。两端先显示楼号与原图可用状态，再平列图片操作和楼层操作。下载原图与等待进度共用当前传输。菜单关闭后，轻点图片主体仍可打开暗房，包括手动升级中的图片。
- 暗房优先铺已有解码缩略图，当前页提权接力同一原图传输。原图以全分辨率解码，替换前后保留同一个缩放与平移状态。入场时仅当前照片以原始比例从正文槽过渡到适配画布的尺寸，暗房底色先淡入，工具栏稍后出现。没有可用首帧或系统减少动效时使用淡入。1.02× 以内横向切页或竖向下拉退出，退出阈值为 100px 或 600px/s。捏合可暂缩至 0.8× 后回到 1.0×，放大后手势用于平移。缩放上限按原始像素和适配幅宽动态限制在 4–12×。双击在 100% 和 220% 间缓动切换，长图首档用适应宽倍率。桌面滚轮围绕指针缩放，支持方向键、加减、0、S 和 Esc。使用 0 或倍率按钮还原后，下一次滚轮缩放从 100% 接续。
- 点按画面同步显隐顶栏和底栏。底栏显示 18px 字节进度环、尺寸、格式、字节数、倍率、适应宽、原图保存和浏览器入口。窄屏下元信息可以换行，同一体积的数字与单位保持在一行。两图及以上显示可点击的胶片索引，当前图自动滚入中间，状态点标记原图下载与落盘。隐藏工具栏期间仅保留底部发丝线，传输完成后淡出。缩放、加载完成和保存提示使用规定的朱红或翡翠绿，画廊始终显示原色。当前画廊打开期间，每张图的「已保存 ✓」状态跨翻页与工具栏显隐保留，重复点击或按 S 不会再次导出。正文和画廊的成功提示首行以等宽字显示实际文件名，次行显示目录，「复制路径」包含文件名。


## 帖子附件

- 单个文件在原位显示精装档案条，只有相邻的两个及以上文件共享外框、计数和已知体积合计。格式印章与编辑色用于文件辨识，文件名从中间缩写并保留扩展名。状态文字使用固定排印行盒，五种状态与同一说明文字共享卡片高度。下载用同一条 2px 发丝进度，未知长度显示接收量，减少动态效果时停用脉动。窄栏动作收为图标并保留无障碍名称。WebP／AVIF 图片附件走正文配图、画廊和原图保存。AVIF 在正文和画廊显示首帧，导出保留原始文件。
- Linux 下载先选择保存位置，取消静默退出。确认后流式写入目标同目录、每次独占的 `.dejavu-attachment-*.part`，校验后原子替换。异常退出遗留的旧暂存文件不占用下一次传输的路径。Android 直接下载并提交至公共 `Download/Dejavu/`，旧系统在缺少必需权限时显示系统授权。完成提示显示真实文件名、目录和「打开」「复制路径」。重新下载失败或受限时保留原已保存文件和打开入口，同时显示本次结果。打开、查看目录或分享前复核目标，文件缺失时回退到未下载。
- 桌面右键或更多按钮显示指针处菜单，移动端长按或更多按钮显示可滚动抽屉，两端都保留附件与楼层操作，菜单信息头完整显示已知的下载次数和上传时间。窄屏附件在未下载、失败和受限状态也提供更多按钮。积分或权限受限时可读服务端提示并打开原帖。失效签名提示刷新当前页。列表右轨同排呈现附图、文件附件和 AI 标记，底边对齐头像底边。
- 浏览集成测试从档案回到版块，点击主题右轨验证已追平时跳到 #40 并写入断点。回到列表并写入早于新回复的打开时间后，同一热区跳到第 1 页的 #19，显示新回复夹页线并保存 #19。阅读器内按页跳到末页时，验证第 2 页的 #21。[列表行](../../apps/dejavu/lib/features/feed/feed_row.dart) · [浏览集成测试](../../apps/dejavu/integration_test/browse_flow_test.dart)

[列表页](../../apps/dejavu/lib/features/feed/feed_page.dart)根据站点根版生成入口，一至两个入口适配窄屏，更多入口支持横向滚动。阅读器按实际版块显示报头，缺失元数据时显示“未知版块”。列表与离线足迹按相同的交易绑定展示价格、包邮和已出标记。[列表与离线回归](../../apps/dejavu/test/feed_test.dart)

[楼主下方的摘要卡](../../apps/dejavu/lib/features/reader/thread_reader_pane.dart)从已安装视角的注册定义取得归档标签。缺失定义时显示保存的视角 ID，并保留原摘要入口。

- **长帖宏脊放大镜微图导航（`H1 居中加权浮岛` + `S1 随镜收缩`）**：
  - [微图数据模型](../../apps/dejavu/lib/features/reader/thread_minimap_model.dart)与[微图放大镜组件](../../apps/dejavu/lib/features/reader/thread_minimap_scrubber.dart)通过 `ForumRepository.loadCachedThreadPages` 零网络读取该帖本地全部稀疏缓存页，严格从 `DejavuThemeTokens` 15-Token 派生色彩（楼主 `accentPrimary`、普通作者四色微混、配图色块、AI 引用 `accentAi` 靛蓝微点、只看作者时非目标楼退墨、未缓存页斜纹占位绝不伪造楼层）。每楼按真实内容体量计算 `heightWeight`（首楼 `2.35`，普通楼 `0.58 + textWeight * 1.05 + (imageCount > 0 ? 0.85 : 0.0)`，未缓存页按估算楼数 `× 1.0`），以 `totalVisualWeight` 为单一真相源连续切分页槽与每楼 `[startProgress, endProgress]` 并经二分检索 `resolveProgress` / `postProgressRange` 保持拖动命中与视口高亮框 1:1 零偏差。
  - **自适应居中浮岛与三级出版级版面微缩**：`MinimapOpticalLayout` 按 `naturalHeight = totalVisualWeight * 9.2 + 19 + 8`（下限 `min(168, availHeight)`、上限 `availHeight`）收敛短/中帖为右侧垂直居中悬浮浮岛，长帖无缝撑满 100% 可用高度；高度变化在非减少动效下采用 `180ms Curves.easeOutQuart` 平滑过渡，移动端与桌面 hover 收起态手柄仍覆盖完整阅读高度 0–100% 轨迹。主微图与 B3 放大镜共用 `_paintFloorBlock` 按实际行高 `rowH` 自动切换三档精细度：① `rowH ≥ 15.5px` 印刷微缩卡（`0.75px` 底发丝线、OP `2.6px` 竖脊或圆角头像方块、2–4 行错落微缩段落线、最多 3 格迷你图瓦片条与右上角 AI 微点）；② `6.5px ≤ rowH < 15.5px` 加权 1–2 行微块；③ `rowH < 6.5px` 高密语义色带（`≥ 1.2px`）。
  - **单调真放大光学契约（`≥ 1.85×`，绝不倒挂缩小）**：B3 行内放大镜按 `targetAvgLensRowH = (avgMainRowH * 1.85).clamp(18.5, 26.5)`、`maxLoupeH = min(max(48, bodyHeight - 6), min(236, max(168, bodyHeight * 0.56)))` 动态计算 `dynamicMaxRows`（`4–12` 行）与 `lensHeight`，并在 `MinimapLensSlice` 内使用柔和加权 `0.55 + 0.45 * heightWeight` 产出归一化 `rowStarts` / `rowEnds`，由 `_paintInlineLens` 与 `_buildLensTicksLayer` 共享坐标确保左侧时段引线与对应楼层行像素级对齐。
  - 轨道保持固定总宽（桌面 `62px = 10px 宏书脊 + 52px 微图/放大镜`；移动 `50px = 8px + 42px`），快慢两档切换零跳宽；开启微图导航时阅读画布自动隐藏原生滚动条（`CustomScrollView` 传入 `scrollbars: false` 并移除外层 `Scrollbar`），关闭时自动恢复。桌面支持「常驻显示」与「默认隐藏 · 悬停唤出」双模式、悬停实时预览、单击跳楼、`Shift` 切精细放大镜与 `Esc` 取消拖拽；移动端静息隐藏，滚动显露右缘统一 `22×32px` 精装手柄（多页显示 `P1`/`P2` 等宽页码，单页退化为三线拨盘微胶囊，底层 `44×54dp` 热区），以全局坐标转换并从当前阅读位置接续拖动，拖放采用 `60ms` 抬手防漂移窗口。
  - 快速档左缘铺设与浮岛等高的磨砂宏脊日期列（仅交互激活时挂载 `BackdropFilter`），多楼概览卡紧贴微图并将被遮挡区间的宏脊日期自动淡隐；左拉越过阈值或按住 `Shift` 进入慢速精细档后，单楼详卡平滑左让，左侧毛玻璃背板随 B3 放大镜视窗 `1:1` 垂直收缩并切换为镜内精确跨日 / 3 小时整点刻度线。
  - 未缓存页在快速档绝不发请求；慢速档停顿 `500ms`（可在设置与 `Aa` 浮层同步关闭）触发单页可取消预窥（`LlmCancelToken`），滑离、切回快档、松手或切帖立即中止，拉回后原位刷新放大镜与详卡；跨度 `≥ 6` 楼跳转接入 `← 返回 #X 楼` 胶囊与 `650ms` 高亮脉冲。设置项 `readerMinimapEnabled` / `readerMinimapDesktopMode` / `readerMinimapDwellPrefetch` 在「我的 → 外观与阅读排印」与阅读器 `Aa` 浮层双向同步持久化。回归见 [thread_minimap_test.dart](../../apps/dejavu/test/thread_minimap_test.dart) 与 [settings_test.dart](../../apps/dejavu/test/settings_test.dart)。
