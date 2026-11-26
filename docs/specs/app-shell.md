# 应用外壳、窗口管理与自适应布局（`app-shell`）

> 状态：M3.2–M3.5、M4.3 & 交互重构 v2.0 已全部实现  
> 核对日期：2026-11-27  
> 上游设计：[`docs/ui-design.md`](../ui-design.md) §4–6、[`docs/interaction-spec.md`](../interaction-spec.md) §2–3

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| 根应用入口、GoRouter 路由、会话失效单次跳转、Forui 主题桥接、建筑风移动 AI Sheet 与 AppLifecycleListener | [`app.dart`](../../apps/dejavu/lib/core/app.dart)、[`main.dart`](../../apps/dejavu/lib/main.dart) | `apps/dejavu/test/reader_test.dart` |
| 焦点安全全局快捷键（`Ctrl+K`、`?`、`1/2/3`、`j/k`、`Enter/o`、`Space`、`[/]`、`g g`/`Shift+G`、`s/r/u/t/Esc`） | [`keyboard_shortcuts.dart`](../../apps/dejavu/lib/core/keyboard_shortcuts.dart) | `apps/dejavu/test/keyboard_shortcuts_test.dart` |
| 模糊检索命令面板（`Ctrl+K`、上下键与回车执行）与 `?` 快捷键速查浮层 | [`command_palette_dialog.dart`](../../apps/dejavu/lib/features/command_palette/command_palette_dialog.dart)、[`shortcuts_cheatsheet_dialog.dart`](../../apps/dejavu/lib/features/command_palette/shortcuts_cheatsheet_dialog.dart) | `apps/dejavu/test/keyboard_shortcuts_test.dart` |
| 设置状态、安全存储与 Linux `0600` 降级 | [`settings_state.dart`](../../apps/dejavu/lib/core/settings_state.dart) | `apps/dejavu/test/shell_test.dart` |
| Riverpod 组合根与阅读进度 Flush 注册表 | [`providers.dart`](../../apps/dejavu/lib/core/providers.dart) | `shell_test.dart` |
| Isolate RawHtml 重解析器 | [`discuz_reparser.dart`](../../apps/dejavu/lib/core/discuz_reparser.dart) | `shell_test.dart` |
| 独立 UCenter 头像磁盘缓存（30d / 500MiB） | [`avatar_cache.dart`](../../apps/dejavu/lib/core/avatar_cache.dart) | `shell_test.dart` |
| Linux 无边框标题栏与窗口约束 | [`window_chrome.dart`](../../apps/dejavu/lib/core/window_chrome.dart) | `shell_test.dart` |
| 三档自适应壳层（移动柔渐隐底幕 `BottomChromeScrim` / 双栏 `AnimatedSwitcher` 淡切 / 可拖拽三栏） | [`adaptive_shell.dart`](../../apps/dejavu/lib/core/adaptive_shell.dart) | `shell_test.dart` |
| 桌面端待机杂志扉页封面 | [`idle_editorial_cover.dart`](../../apps/dejavu/lib/core/idle_editorial_cover.dart) | `shell_test.dart` |
| 建筑感登录页与缓存抢跑恢复 | [`login_page.dart`](../../apps/dejavu/lib/features/auth/login_page.dart) | `apps/dejavu/test/login_page_test.dart` |
