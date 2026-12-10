import 'dart:async';
import 'dart:io';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

const String _kWinWidthKey = 'dejavu.window.width';
const String _kWinHeightKey = 'dejavu.window.height';
const String _kWinXKey = 'dejavu.window.x';
const String _kWinYKey = 'dejavu.window.y';
const String _kWinMaximizedKey = 'dejavu.window.maximized';

_DesktopWindowBoundsPersister? _boundsPersister;

/// Initializes frameless Linux/Desktop window constraints (`min 800x540`) and
/// restores/persists the last window size, position, and maximized state.
Future<void> initDesktopWindow({SharedPreferences? prefs}) async {
  if (kIsWeb || !(Platform.isLinux || Platform.isMacOS || Platform.isWindows)) {
    return;
  }
  await windowManager.ensureInitialized();
  final store = prefs ?? await SharedPreferences.getInstance();

  final savedW = (store.getDouble(_kWinWidthKey) ?? 1360.0).clamp(
    800.0,
    3840.0,
  );
  final savedH = (store.getDouble(_kWinHeightKey) ?? 860.0).clamp(
    540.0,
    2160.0,
  );
  final savedX = store.getDouble(_kWinXKey);
  final savedY = store.getDouble(_kWinYKey);
  final savedMaximized = store.getBool(_kWinMaximizedKey) ?? false;

  final options = WindowOptions(
    size: Size(savedW, savedH),
    minimumSize: const Size(800, 540),
    center: savedX == null || savedY == null,
    title: 'DÉJÀ VU',
    titleBarStyle: TitleBarStyle.hidden,
  );
  await windowManager.waitUntilReadyToShow(options, () async {
    if (savedX != null &&
        savedY != null &&
        savedX >= -40 &&
        savedY >= -40 &&
        savedX <= 3600 &&
        savedY <= 2000) {
      await windowManager.setPosition(Offset(savedX, savedY));
    }
    if (savedMaximized) {
      await windowManager.maximize();
    }
    await windowManager.show();
    await windowManager.focus();
  });

  if (_boundsPersister == null) {
    _boundsPersister = _DesktopWindowBoundsPersister(store);
    windowManager.addListener(_boundsPersister!);
  }
}

class _DesktopWindowBoundsPersister with WindowListener {
  _DesktopWindowBoundsPersister(this._prefs);

  final SharedPreferences _prefs;
  Timer? _debounce;

  void _scheduleSave() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _persistNow);
  }

  Future<void> _persistNow() async {
    try {
      final maximized = await windowManager.isMaximized();
      await _prefs.setBool(_kWinMaximizedKey, maximized);
      if (!maximized) {
        final bounds = await windowManager.getBounds();
        if (bounds.width >= 800 && bounds.height >= 540) {
          await _prefs.setDouble(_kWinWidthKey, bounds.width);
          await _prefs.setDouble(_kWinHeightKey, bounds.height);
          await _prefs.setDouble(_kWinXKey, bounds.left);
          await _prefs.setDouble(_kWinYKey, bounds.top);
        }
      }
    } catch (_) {}
  }

  @override
  void onWindowResized() => _scheduleSave();

  @override
  void onWindowMoved() => _scheduleSave();

  @override
  void onWindowMaximize() => _scheduleSave();

  @override
  void onWindowUnmaximize() => _scheduleSave();

  @override
  void onWindowClose() {
    _debounce?.cancel();
    unawaited(_persistNow());
  }
}

Future<void> _toggleWindowMaximized() async {
  if (await windowManager.isMaximized()) {
    await windowManager.unmaximize();
  } else {
    await windowManager.maximize();
  }
}

/// Give the Linux window manager the mouse grab at the original press position.
class _TitleBarDragArea extends StatelessWidget {
  const _TitleBarDragArea({required this.enabled});

  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return const SizedBox.expand();
    return Listener(
      onPointerDown: (event) {
        if (Platform.isLinux &&
            event.kind == PointerDeviceKind.mouse &&
            event.buttons == kPrimaryMouseButton) {
          unawaited(windowManager.startDragging());
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: _toggleWindowMaximized,
        onPanStart: (details) {
          if (!Platform.isLinux || details.kind != PointerDeviceKind.mouse) {
            unawaited(windowManager.startDragging());
          }
        },
        child: const SizedBox.expand(),
      ),
    );
  }
}

/// Minimal 40px frameless desktop title bar for the Login screen so Linux/macOS/Windows
/// users can drag, maximize, toggle theme, and close cleanly before signing in.
class DejavuDesktopLoginBar extends StatelessWidget {
  const DejavuDesktopLoginBar({
    required this.onToggleTheme,
    super.key,
    this.enableWindowControls = true,
  });

  final VoidCallback onToggleTheme;
  final bool enableWindowControls;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final isDesktopOs =
        !kIsWeb &&
        enableWindowControls &&
        (Platform.isLinux || Platform.isWindows || Platform.isMacOS);

    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: tokens.bgCanvas,
        border: Border(
          bottom: BorderSide(color: tokens.borderSubtle.withValues(alpha: 0.6)),
        ),
      ),
      child: Row(
        children: <Widget>[
          const SizedBox(width: 14),
          Text(
            'DÉJÀ VU',
            style: type.microCaps.copyWith(
              fontFamily: DejavuFonts.serif,
              fontSize: 12,
              letterSpacing: 2.0,
              color: tokens.inkSecondary,
            ),
          ),
          const SizedBox(width: 8),
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(
              color: tokens.accentPrimary,
              shape: BoxShape.circle,
            ),
          ),
          Expanded(child: _TitleBarDragArea(enabled: isDesktopOs)),
          _TitleIconButton(
            icon: tokens.isDark ? FLucideIcons.sun : FLucideIcons.moon,
            tooltip: '轮切主题（素宣 / 松烟 / 玄漆）',
            onTap: onToggleTheme,
          ),
          if (isDesktopOs) ...<Widget>[
            Container(
              width: 1,
              height: 16,
              margin: const EdgeInsets.symmetric(horizontal: 6),
              color: tokens.borderSubtle,
            ),
            _TitleIconButton(
              icon: FLucideIcons.minus,
              tooltip: '最小化',
              onTap: () => windowManager.minimize(),
            ),
            const _TitleIconButton(
              icon: FLucideIcons.square,
              tooltip: '最大化',
              onTap: _toggleWindowMaximized,
            ),
            _TitleIconButton(
              icon: FLucideIcons.x,
              tooltip: '关闭',
              dangerHover: true,
              onTap: () => windowManager.close(),
            ),
          ],
          const SizedBox(width: 6),
        ],
      ),
    );
  }
}

/// 40px architectural desktop titlebar with drag region, Command Palette trigger,
/// shortcuts cheatsheet button, quick theme switch, AI drawer toggle, and window controls.
class DejavuDesktopTitleBar extends StatelessWidget {
  const DejavuDesktopTitleBar({
    required this.onOpenCommandPalette,
    required this.onToggleTheme,
    required this.onToggleAiPane,
    required this.aiPaneOpen,
    required this.showAiToggle,
    super.key,
    this.onOpenUnifiedSearch,
    this.aiStatusPill,
    this.onOpenShortcutsCheatsheet,
    this.enableWindowControls = true,
  });

  final VoidCallback onOpenCommandPalette;
  final VoidCallback? onOpenUnifiedSearch;
  final VoidCallback onToggleTheme;
  final VoidCallback onToggleAiPane;
  final VoidCallback? onOpenShortcutsCheatsheet;
  final Widget? aiStatusPill;
  final bool aiPaneOpen;
  final bool showAiToggle;
  final bool enableWindowControls;
  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final isDesktopOs =
        !kIsWeb &&
        enableWindowControls &&
        (Platform.isLinux || Platform.isWindows || Platform.isMacOS);

    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Row(
        children: <Widget>[
          const SizedBox(width: 14),
          // Brand wordmark
          Text(
            'DÉJÀ VU',
            style: type.microCaps.copyWith(
              fontFamily: DejavuFonts.serif,
              fontSize: 12.5,
              letterSpacing: 2.0,
              color: tokens.inkPrimary,
            ),
          ),
          const SizedBox(width: 10),
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(
              color: tokens.accentPrimary,
              shape: BoxShape.circle,
            ),
          ),
          // Center draggable area + responsive Command Palette pill
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                _TitleBarDragArea(enabled: isDesktopOs),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Center(
                    child: GestureDetector(
                      onPanStart: isDesktopOs
                          ? (_) => windowManager.startDragging()
                          : null,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final showCommandText = constraints.maxWidth >= 340;
                          final showSearchShortcut =
                              constraints.maxWidth >= 300;
                          return Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              if (onOpenUnifiedSearch != null) ...<Widget>[
                                Flexible(
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 276,
                                    ),
                                    child: Material(
                                      color: tokens.bgSubtle,
                                      borderRadius: BorderRadius.circular(
                                        DejavuThemeTokens.rSm,
                                      ),
                                      child: InkWell(
                                        key: const Key(
                                          'desktop_titlebar_search_pill',
                                        ),
                                        onTap: onOpenUnifiedSearch,
                                        borderRadius: BorderRadius.circular(
                                          DejavuThemeTokens.rSm,
                                        ),
                                        child: Container(
                                          height: 26,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                          ),
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(
                                              DejavuThemeTokens.rSm,
                                            ),
                                            border: Border.all(
                                              color: tokens.borderSubtle,
                                            ),
                                          ),
                                          child: Row(
                                            children: <Widget>[
                                              Icon(
                                                FLucideIcons.search,
                                                size: 13,
                                                color: tokens.inkMuted,
                                              ),
                                              const SizedBox(width: 7),
                                              Expanded(
                                                child: Text(
                                                  '搜索正文、笔记、足迹与 4D4Y…',
                                                  style: type.uiLabel.copyWith(
                                                    fontSize: 11.5,
                                                    color: tokens.inkMuted,
                                                  ),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                              if (showSearchShortcut) ...<
                                                Widget
                                              >[
                                                const SizedBox(width: 6),
                                                const KeyCapBadge(
                                                  'Ctrl+Shift+F',
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Material(
                                  color: tokens.bgSubtle,
                                  borderRadius: BorderRadius.circular(
                                    DejavuThemeTokens.rSm,
                                  ),
                                  child: InkWell(
                                    key: const Key(
                                      'desktop_titlebar_command_pill',
                                    ),
                                    onTap: onOpenCommandPalette,
                                    borderRadius: BorderRadius.circular(
                                      DejavuThemeTokens.rSm,
                                    ),
                                    child: Container(
                                      height: 26,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(
                                          DejavuThemeTokens.rSm,
                                        ),
                                        border: Border.all(
                                          color: tokens.borderSubtle,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: <Widget>[
                                          Icon(
                                            FLucideIcons.command,
                                            size: 12,
                                            color: tokens.inkMuted,
                                          ),
                                          if (showCommandText) ...<Widget>[
                                            const SizedBox(width: 5),
                                            Text(
                                              '指令',
                                              style: type.uiLabel.copyWith(
                                                fontSize: 11.5,
                                                color: tokens.inkSecondary,
                                              ),
                                            ),
                                          ],
                                          const SizedBox(width: 5),
                                          const KeyCapBadge('Ctrl+K'),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ] else
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 280,
                                  ),
                                  child: Material(
                                    color: tokens.bgSubtle,
                                    borderRadius: BorderRadius.circular(
                                      DejavuThemeTokens.rSm,
                                    ),
                                    child: InkWell(
                                      onTap: onOpenCommandPalette,
                                      borderRadius: BorderRadius.circular(
                                        DejavuThemeTokens.rSm,
                                      ),
                                      child: Container(
                                        height: 26,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                        ),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            DejavuThemeTokens.rSm,
                                          ),
                                          border: Border.all(
                                            color: tokens.borderSubtle,
                                          ),
                                        ),
                                        child: Row(
                                          children: <Widget>[
                                            Icon(
                                              FLucideIcons.search,
                                              size: 13,
                                              color: tokens.inkMuted,
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                '快速跳转版块、简报与指令…',
                                                style: type.uiLabel.copyWith(
                                                  fontSize: 11.5,
                                                  color: tokens.inkMuted,
                                                ),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            const KeyCapBadge('Ctrl+K'),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Right utility controls
          ?aiStatusPill,
          if (showAiToggle)
            _TitleIconButton(
              icon: FLucideIcons.sparkles,
              tooltip: '切换 AI Studio (S)',
              active: aiPaneOpen,
              activeColor: tokens.accentAi,
              onTap: onToggleAiPane,
            ),
          if (onOpenShortcutsCheatsheet != null)
            _TitleIconButton(
              icon: FLucideIcons.keyboard,
              tooltip: '快捷键速查 (?)',
              onTap: onOpenShortcutsCheatsheet!,
            ),
          _TitleIconButton(
            icon: tokens.isDark ? FLucideIcons.sun : FLucideIcons.moon,
            tooltip: '轮切主题：素宣 / 松烟 / 玄漆 (T)',
            onTap: onToggleTheme,
          ),
          if (isDesktopOs) ...<Widget>[
            Container(
              width: 1,
              height: 16,
              margin: const EdgeInsets.symmetric(horizontal: 6),
              color: tokens.borderSubtle,
            ),
            _TitleIconButton(
              icon: FLucideIcons.minus,
              tooltip: '最小化',
              onTap: () => windowManager.minimize(),
            ),
            const _TitleIconButton(
              icon: FLucideIcons.square,
              tooltip: '最大化',
              onTap: _toggleWindowMaximized,
            ),
            _TitleIconButton(
              icon: FLucideIcons.x,
              tooltip: '关闭',
              dangerHover: true,
              onTap: () => windowManager.close(),
            ),
          ],
          const SizedBox(width: 6),
        ],
      ),
    );
  }
}

class _TitleIconButton extends StatefulWidget {
  const _TitleIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
    this.activeColor,
    this.dangerHover = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;
  final Color? activeColor;
  final bool dangerHover;

  @override
  State<_TitleIconButton> createState() => _TitleIconButtonState();
}

class _TitleIconButtonState extends State<_TitleIconButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final fg = widget.active
        ? (widget.activeColor ?? tokens.accentPrimary)
        : (_hovered && widget.dangerHover)
        ? tokens.semanticDanger
        : _hovered
        ? tokens.inkPrimary
        : tokens.inkSecondary;

    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: DejavuMotion.micro(context),
            width: 30,
            height: 26,
            margin: const EdgeInsets.symmetric(horizontal: 1),
            decoration: BoxDecoration(
              color: widget.active
                  ? (widget.activeColor ?? tokens.accentPrimary).withValues(
                      alpha: 0.14,
                    )
                  : _hovered
                  ? tokens.bgSubtle
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
            ),
            child: Icon(widget.icon, size: 14, color: fg),
          ),
        ),
      ),
    );
  }
}
