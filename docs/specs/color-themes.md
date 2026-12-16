# 色彩系统与传统色主题规范（Color Themes · 15-Token Architecture）

> 状态：生效（15-Token 统一语义架构 · 中国传统色三主题「素宣 / 松烟 / 玄漆」）  
> 核对日期：2026-12-02  
> 关联规范：[`docs/ui-design.md`](../ui-design.md)、[`docs/specs/design-system.md`](design-system.md)、[`docs/specs/index.md`](index.md)

---

## 1. 设计理念与器物美学

Dejavu 的色彩系统服务于 **Digital Broadsheet meets Precision Studio（数字精装报刊 × 精密阅读工作台）**，坚持**排印与留白先于色彩**：颜色是克制的编辑部标点，而非热闹的装饰贴片。

三套内置主题并非“换底色皮肤”，而是以三件中国传统器物的物理材质与光学属性为原型独立调校：

| 主题 | 标识 | 亮度模式 | 器物意象 | 核心色彩性格 | 典型阅读场景 |
|---|---|---|---|---|---|
| **素宣** | `xuanPaper` | 亮色（Light） | 净皮宣纸 · 八宝朱砂 · 国画花青 | 暖纸朱印、沉静舒展 | 日光长文精读 · 经典人文报刊 |
| **松烟** | `songYan` | 暗色（Dark） | 沉香松烟 · 赤金琥珀 · 天水碧 | 暖墨烛火、低蓝光护眼 | 深夜熄灯 · 长时间护眼阅读 |
| **玄漆** | `xuanQi` | 暗色（Dark） | 汉漆玄黑 · 珊瑚银朱 · 景泰星蓝 | 乌漆丹砂、冷峻典藏 | OLED 暗屏 · 黑漆朱绘精密工作台 |

### 光学护眼与双标无障碍依据（WCAG 2.2 × APCA-W3）
- **拒绝极端反差**：全站严禁纯白 `#FFFFFF` 与死黑 `#000000` 极端反差，消除暗室 OLED 散光光晕（Halation）。
- **正文护眼甜点区**：三套主题 `inkPrimary` 在 `bgCanvas` / `bgSurface` 上全部锁定在 **WCAG 2.2 `13.5:1–15.8:1`（远超 AAA `11:1` 基线）** 且 **APCA-W3 `Lc 87.9–98.2`（远超 `Lc ≥ 86` 门禁）**。
- **次要墨色、双声道与实心按钮**：`inkSecondary`、`inkMuted`、`accentPrimary`、`accentAi`、`semanticPositive`、`semanticWarning`、`semanticDanger` 在主画布与卡片表面均达到 **WCAG AA（`≥ 4.5:1`）**；实心按钮前景 `inkOnAccent` 在 `accentPrimary`、`accentAi`、`semanticDanger` 上均达到 **WCAG AA（`≥ 4.5:1`）**。
- **表面阶梯与微光学精密感**：放弃厚重阴影，依靠 4 级亮度阶梯 + `1px` 建筑发丝线建立层级；暗色浮层顶部附加 `1px` 微高光（`#FFFFFF @ 8%`），亮色浮层施加极柔和纸面落影（`#26211C @ 5%`）。

---

## 2. 15-Token 统一语义架构与扩展治理

当前 `DejavuThemeTokens` 默认收拢为 **15 个存储色彩 Token**（加 `brightness` 枚举），以克制色盘消除历史冗余字段（`accentEditorialFilled`、`accentAiFilled`、`accentWeb`、`accentWebSoft`、`contentDivider`、独立 `*Soft` 存储字段）以及业务层硬编码反白字、莫兰迪色板、视频平台原色与魔法 `Color.lerp`。

> **治理原则**：15 个 Token 是当前精简基线，**并非硬性上限约束**。优先复用现有语义 Token 与衍生光学规则；若后续设计确需新增独立语义 Token，**须经过 Owner 审核确认**，并在本规范、全部内置主题与双标对比度测试中同步落盘。

| 分组 | Token 名称 | 语义职责 |
|---|---|---|
| **纸面阶梯 (4)** | `bgCanvas` | 全局主背景、680px 阅读画布底色 |
| | `bgSurface` | 列表区、侧边栏、卡片、浮层与弹窗底色 |
| | `bgSubtle` | 引用块、代码块、输入框、次要按钮、1–99 常规回复徽标、已追平回复徽标淡底、Hover 轻态 |
| | `bgActive` | 桌面选中帖背景、导航激活态、按下态 |
| **建筑线框 (2)** | `borderSubtle` | 通用发丝边框、栏间竖线、零回复描边、**列表行与楼层底线**（取消双轨 `contentDivider` 特判） |
| | `borderStrong` | 输入框聚焦框、键帽描边、普通引用左竖线、按钮边框、逐日眉带刻痕 |
| **墨色体系 (4)** | `inkPrimary` | 主正文、未读/有新回标题、核心数值、1–99 回复计数 |
| | `inkSecondary` | 作者署名、引用正文、**有新回复书脊**、**已追平/已出标题**、次要图标 |
| | `inkMuted` | 时间戳、楼层号、**已追平署名与回复数**、占位符、客户端小尾巴、已删除楼层 |
| | `inkOnAccent` | 实心主按钮 / AI 按钮 / 高危按钮前景色（素宣为宣白 `#FAF7F0`，松烟/玄漆为浓漆反墨） |
| **主题双声道 (2)** | `accentPrimary` | 社区原声与主题主色：未读书脊、主操作按钮、楼主印章、精华「精」、**百楼热帖 `100+`**、选中右缘、新回复夹页线、可定位引用左线、相关帖引文 `[¶ T#]` |
| | `accentAi` | AI 情报声道：AI 实心按钮、AI 进度轨、楼层溯源芯片 `[#n]`、AI 已解析星标、情报局高亮 |
| **功能语义 (3)** | `semanticPositive` | 正态/交易/外链：买卖区价格与「包邮」、在线/已保存/成功反馈、**AI 网页溯源芯片 `[↗ domain]`** |
| | `semanticWarning` | 警示提醒：离线缓存降级条、预算预警、受限附件（与百楼热帖彻底解耦） |
| | `semanticDanger` | 高危阻断：登录失败、删除警告、传输失败、超预算阻断 |

### 衍生光学规则（不作为独立存储 Token）
- **统一轻底与细框派生**：`softTint(color)`（亮色 `11%` / 暗色 `15%`）与 `softBorder(color)`（亮色 `28%` / 暗色 `34%`），并暴露语义便捷 Getter（`accentPrimarySoft`/`accentPrimaryBorder`、`accentAiSoft`/`accentAiBorder`、`semanticPositiveSoft`/`semanticPositiveBorder` 等）。
- **物理光学常量**：`scrimGallery`、`floatingTopHighlight`（暗色 `#FFFFFF @ 8%`）、`floatingShadowColor`、`photoOverlayInk`/`photoOverlayBackground`/`photoProgressTrack`（以 `xuanQi` 为暗房基准）与 `darkPhotoFilter`（82% RGB 降亮）。

---

## 3. 符号与组件色彩收拢总表

| 组件 / 视觉符号 | 收拢后色彩契约 | 移除的旧实现 |
|---|---|---|
| **左缘未读书脊**（`feed_row.dart`） | `3×24px` 零圆角实心矩形，`accentPrimary` | 旧 `accentEditorial` |
| **左缘有新回复书脊**（`feed_row.dart`） | `3×24px` 零圆角实心矩形，`inkSecondary`（中性淡墨） | 移除 `_newRepliesSpineColor` 的 `Color.lerp` |
| **已追平 / 已出标题与署名**（`feed_row.dart`） | 标题 `inkSecondary` w400；署名与回复数 `inkMuted` w400 | 移除 `_mutedTitleColor` / `_caughtUpMetadataColor` |
| **右轨回复数徽标**（`feed_row.dart`） | `0` 透明+`borderSubtle`+`inkMuted`；`1–99` `bgSubtle`+`borderSubtle`+`inkPrimary` w600；`100+` **`accentPrimary` 轻底/细框/w700**；已追平时所有计数均使用 `bgSubtle` 以 65% 不透明度与 `bgSurface` 预混的圆角淡底，无描边，`inkMuted` w400 | 移除 `_regularReplyBackground` 混合；百楼热帖与 `semanticWarning` 解耦 |
| **列表行与楼层底线**（`feed_row.dart` / `thread_reader_pane.dart`） | 全主题统一使用 `borderSubtle` | 移除 `contentDivider` 双轨特判 |
| **实心按钮体系**（`primitives.dart` / `theme_bridge.dart`） | `primary`: `accentPrimary` + `inkOnAccent`；`ai`: `accentAi` + `inkOnAccent`；`subtle`: `bgSubtle` + `inkPrimary` + `borderSubtle`；`ghost`: 透明 + `inkSecondary` | 彻底移除 `accentEditorialFilled`、`accentAiFilled`、`editorialFilledInk` 及全部硬编码 `#FCFBF8`/`#0A0A0C` |
| **楼主（OP）与精华「精」印章** | 印章规范：`accentPrimarySoft` + `accentPrimaryBorder`（`rXs=4px`）+ `accentPrimary` w600/w700 | 原无细框印章 |
| **AI 三声道溯源芯片**（`citation_primitives.dart`） | 楼层 `[#n]` → `accentAi`；相关帖 `[¶ T#]` → `accentPrimary`；网页 `[↗ domain]` → `semanticPositive` | 移除 `accentWeb` / `accentWebSoft` |
| **单色头像 `MonogramAvatar`**（`primitives.dart`） | `bgSubtle` 按种子哈希微混 `10%`（亮）/`14%`（暗）主题特征色（`accentPrimary` / `accentAi` / `semanticPositive` / `borderStrong`） | 淘汰 12 色硬编码莫兰迪色板 |
| **外链视频卡**（`content_view.dart`） | 克制出版级徽标：`accentPrimary`（Bilibili / YouTube / Video Stream）与 `inkSecondary`（Douyin / External Media） | 移除硬编码 `#D64579` / `#CC2B2B` |

---

## 4. 三套主题精确色值与双标对比度表

### 4.1 精确 15-Token 色值表

| Token | 素宣 `xuanPaper`（亮） | 松烟 `songYan`（暗） | 玄漆 `xuanQi`（暗） |
|---|---|---|---|
| `bgCanvas` | `#F5F0E6`（净皮宣纸） | `#151311`（沉香松烟） | `#0E0E12`（汉漆玄黑） |
| `bgSurface` | `#FAF7F0`（素绢微白） | `#1C1916`（檀木案面） | `#15151B`（乌木漆面） |
| `bgSubtle` | `#EAE3D4`（淡楮纸槽） | `#26221D`（古砚凹槽） | `#1E1E26`（墨玉凹槽） |
| `bgActive` | `#DFD6C3`（折页印压） | `#322C25`（烛影选中） | `#282834`（暗纹选中） |
| `borderSubtle` | `#DCD2BF`（宣纸发丝） | `#302B25`（暗金发丝） | `#2A2A37`（乌金发丝） |
| `borderStrong` | `#C2B59D`（界格墨线） | `#4A4238`（铜胎界线） | `#424255`（漆器界线） |
| `inkPrimary` | `#26211C`（浓松烟墨） | `#EAE1D3`（暖绢微白） | `#ECE8E1`（月华素白） |
| `inkSecondary` | `#595146`（宿墨铅灰） | `#C1B5A5`（柔茶褐灰） | `#B9B4AC`（银灰） |
| `inkMuted` | `#70675B`（淡烟灰） | `#A19686`（浅香灰） | `#9D978F`（铅烟灰） |
| `inkOnAccent` | `#FAF7F0`（宣白反字） | `#15120F`（浓漆反墨） | `#120E0D`（玄漆反墨） |
| `accentPrimary` | `#B44026`（八宝朱砂） | `#E29546`（赤金琥珀） | `#F07E66`（珊瑚银朱） |
| `accentAi` | `#2F4E8C`（国画花青） | `#7CC3D4`（霁青天水碧） | `#9DA9FF`（景泰星蓝） |
| `semanticPositive` | `#1F6B48`（宣城竹青） | `#74C792`（嫩艾绿） | `#58D1A1`（翡翠碧） |
| `semanticWarning` | `#96580B`（雄黄赭） | `#ECD665`（明鹅黄） | `#ECC25A`（明黄） |
| `semanticDanger` | `#9E1F3A`（茜草绛） | `#F57D84`（浅丹砂） | `#F6788C`（石榴绯） |

### 4.2 双标无障碍对比度实测矩阵（WCAG 2.2 / APCA-W3 `|Lc|`）

| 组合 | 素宣 `xuanPaper` | 松烟 `songYan` | 玄漆 `xuanQi` | 门禁要求 |
|---|---|---|---|---|
| `inkPrimary` / `bgCanvas` | `14.04:1` · `Lc 94.2` | `14.30:1` · `Lc 88.5` | `15.77:1` · `Lc 92.8` | AAA `≥ 11:1` & `Lc ≥ 86` |
| `inkPrimary` / `bgSurface` | `14.91:1` · `Lc 98.2` | `13.51:1` · `Lc 87.9` | `14.89:1` · `Lc 92.3` | AAA `≥ 11:1` & `Lc ≥ 86` |
| `inkSecondary` / `bgSurface` | `7.30:1` · `Lc 82.4` | `8.68:1` · `Lc 61.9` | `8.82:1` · `Lc 61.2` | AA `≥ 4.5:1` |
| `inkMuted` / `bgSurface` | `5.19:1` · `Lc 73.1` | `6.02:1` · `Lc 45.1` | `6.28:1` · `Lc 45.7` | AA `≥ 4.5:1` |
| `accentPrimary` / `bgSurface` | `5.30:1` · `Lc 72.8` | `7.18:1` · `Lc 53.0` | `6.82:1` · `Lc 49.6` | AA `≥ 4.5:1` |
| `accentAi` / `bgSurface` | `7.58:1` · `Lc 83.1` | `8.84:1` · `Lc 63.0` | `8.27:1` · `Lc 58.1` | AA `≥ 4.5:1` |
| `semanticPositive` / `bgSurface` | `6.03:1` · `Lc 77.0` | `8.61:1` · `Lc 61.7` | `9.57:1` · `Lc 65.7` | AA `≥ 4.5:1` |
| `semanticWarning` / `bgSurface` | `5.31:1` · `Lc 73.3` | `11.98:1` · `Lc 80.2` | `10.76:1` · `Lc 72.0` | AA `≥ 4.5:1` |
| `semanticDanger` / `bgSurface` | `7.24:1` · `Lc 80.8` | `6.79:1` · `Lc 50.7` | `6.91:1` · `Lc 50.3` | AA `≥ 4.5:1` |
| `inkOnAccent` / `accentPrimary` | `5.30:1` · `Lc 77.6` | `7.66:1` · `Lc 55.5` | `7.20:1` · `Lc 52.1` | AA `≥ 4.5:1` |
| `inkOnAccent` / `accentAi` | `7.58:1` · `Lc 87.3` | `9.43:1` · `Lc 65.0` | `8.73:1` · `Lc 60.3` | AA `≥ 4.5:1` |
| `inkOnAccent` / `semanticDanger` | `7.24:1` · `Lc 85.1` | `7.24:1` · `Lc 53.2` | `7.30:1` · `Lc 52.7` | AA `≥ 4.5:1` |

---

## 5. 主题偏好、跟随系统映射与迁移契约

1. **枚举定义**：`enum DejavuThemePreference { system, xuanPaper, songYan, xuanQi }`。
2. **跟随系统映射**：`system` 在亮色系统下解析为 **`xuanPaper`（素宣）**，在暗色系统下解析为 **`xuanQi`（玄漆）**。
3. **动态装配（`DejavuApp`）**：
   - `themeMode`：`system → ThemeMode.system`、`xuanPaper → ThemeMode.light`、`songYan / xuanQi → ThemeMode.dark`。
   - `theme` 固定注入 `DejavuThemeTokens.xuanPaper`；`darkTheme` 当偏好为 `songYan` 时注入 `DejavuThemeTokens.songYan`，其余注入 `DejavuThemeTokens.xuanQi`。
   - 暗房图片画廊（`ImageGalleryPage`）与图片覆层以 `DejavuThemeTokens.xuanQi` 作为标准暗房基准。
4. **旧配置无损迁移（`AppSettingsController.parseThemePreference`）**：
   - `'paper'` → `DejavuThemePreference.xuanPaper`
   - `'obsidian'` → `DejavuThemePreference.xuanQi`
   - `'system'` 或未知值 → `DejavuThemePreference.system`
5. **快捷轮切与命令面板**：
   - `toggleThemeQuick({bool? currentlyDark})` 顺滑轮切：`xuanPaper → songYan → xuanQi → xuanPaper`；当前为 `system` 时，暗态切 `xuanPaper`，亮态切 `xuanQi`。
   - 命令面板（`Ctrl+K`）支持轮切及直达「素宣 / 松烟 / 玄漆 / 跟随系统」。
6. **四卡印章色卡选择器（`EditorialThemeSwatchRow`）**：
   - 展示「素宣（暖纸朱砂）」「松烟（暖墨琥珀）」「玄漆（汉漆丹砂）」「跟随系统（素宣 / 玄漆对剖）」四张结构标本卡（底色 + 左侧 `3px` 主题主色书脊 + 双行墨迹骨架 + 右下角 AI 声道色点），选中态为 `1.5px accentPrimary` 描边 + 触觉反馈；窄屏与 `320dp + 1.5x` 缩放下自动切换 `2×2` 网格零溢出。

---

## 6. 源码实现锚点 ↔ 自动化测试验证

| 契约 / 行为 | 源码锚点 | 自动化测试验证 |
|---|---|---|
| 15-Token 存储模型、三套中国传统色定义、`softTint`/`softBorder` 派生与 `lerp` | [`tokens.dart`](../../packages/dejavu_ui/lib/src/tokens.dart) | [`dejavu_ui_test.dart`](../../packages/dejavu_ui/test/dejavu_ui_test.dart)（三主题 WCAG AAA + APCA `Lc ≥ 86` + AA + 按钮对比度 + 两两插值） |
| Material `ColorScheme` 与 Forui `FThemeData` 零硬编码 `inkOnAccent` 桥接 | [`theme_bridge.dart`](../../packages/dejavu_ui/lib/src/theme_bridge.dart) | [`dejavu_ui_test.dart`](../../packages/dejavu_ui/test/dejavu_ui_test.dart) |
| 按钮体系、`MonogramAvatar` 主题微混、三声道引用芯片收拢 | [`primitives.dart`](../../packages/dejavu_ui/lib/src/primitives.dart)、[`citation_primitives.dart`](../../packages/dejavu_ui/lib/src/citation_primitives.dart) | [`dejavu_ui_test.dart`](../../packages/dejavu_ui/test/dejavu_ui_test.dart) |
| 四卡印章色卡选择器（4 列 / `2×2` 响应式防溢出） | [`interaction_primitives.dart`](../../packages/dejavu_ui/lib/src/interaction_primitives.dart) | [`dejavu_ui_test.dart`](../../packages/dejavu_ui/test/dejavu_ui_test.dart)（`320dp + 1.5x` 零溢出与点击回调） |
| 历史 `'paper'`/`'obsidian'` 无损迁移、三主题快捷轮切与 `DejavuApp` 系统映射 | [`settings_state.dart`](../../apps/dejavu/lib/core/settings_state.dart)、[`app.dart`](../../apps/dejavu/lib/core/app.dart) | [`settings_test.dart`](../../apps/dejavu/test/settings_test.dart)、[`keyboard_shortcuts_test.dart`](../../apps/dejavu/test/keyboard_shortcuts_test.dart) |
| 命令面板四主题直切与设置页中文名称摘要 | [`command_palette_dialog.dart`](../../apps/dejavu/lib/features/command_palette/command_palette_dialog.dart)、[`settings_page.dart`](../../apps/dejavu/lib/features/settings/settings_page.dart) | [`keyboard_shortcuts_test.dart`](../../apps/dejavu/test/keyboard_shortcuts_test.dart)、[`settings_test.dart`](../../apps/dejavu/test/settings_test.dart) |
| 列表书脊/已追平/百楼热帖主色徽标、楼主印章、外链视频卡与暗房画廊基准 | [`feed_row.dart`](../../apps/dejavu/lib/features/feed/feed_row.dart)、[`thread_reader_pane.dart`](../../apps/dejavu/lib/features/reader/thread_reader_pane.dart)、[`content_view.dart`](../../apps/dejavu/lib/features/reader/content_view.dart)、[`image_gallery_page.dart`](../../apps/dejavu/lib/features/gallery/image_gallery_page.dart) | [`feed_test.dart`](../../apps/dejavu/test/feed_test.dart)、[`reader_test.dart`](../../apps/dejavu/test/reader_test.dart)、[`scroll_perf_and_anchor_test.dart`](../../apps/dejavu/test/scroll_perf_and_anchor_test.dart) |

## 读图标注与暗房

[图注、柔雾和缩略图](../../apps/dejavu/lib/features/reader/image_reading_widgets.dart) 复用 accentAi、accentAiBorder、photoOverlayInk、photoOverlayBackground 与 darkPhotoFilter。暗房沿用玄漆，缩略图暗色降亮至 82%，画廊原图保持原色。未扩展存储色彩令牌。

## 花青划线

[划线原语](../../packages/dejavu_ui/lib/src/highlight_primitives.dart) 沿用 `accentAi` 虚线、`accentAiSoft` 底与 `accentAiBorder` 边。展开态 0.16 纸染固定，`expandedAiInk` 仅在需要时调整 `inkPrimary` 的 HSL 明度，无新增存储色。[三主题双表面回归](../../packages/dejavu_ui/test/dejavu_ui_test.dart) 验证正文至少 11:1，按钮文字至少 4.5:1。

[日报读态](../../apps/dejavu/lib/features/ai_studio/daily_reading.dart)只在确认钩和进度使用 semanticPositive，退墨用 inkSecondary 或 inkMuted，书脊用 borderSubtle。[日报回归](../../apps/dejavu/test/daily_catchup_hub_test.dart)

## 价格语义

[模型价签](../../apps/dejavu/lib/features/settings/model_autocomplete_field.dart)、[价格面板](../../apps/dejavu/lib/features/settings/model_price_panel.dart) 和[账本](../../apps/dejavu/lib/features/settings/usage_ledger_page.dart) 复用原有色彩。semanticPositive 表示金额、缓存节省、端点原价，accentAi 表示目录与激活项，accentPrimary 表示手改锁定和输出柱段。未计价的金额护栏与达到 80% 的预算用 semanticWarning，达到 100% 用 semanticDanger。无需新增存储色。
