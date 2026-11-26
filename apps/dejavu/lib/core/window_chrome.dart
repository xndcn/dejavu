import 'dart:io';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

/// Initializes frameless Linux/Desktop window constraints (`min 800x540`).
Future<void> initDesktopWindow() async {
  if (kIsWeb || !(Platform.isLinux || Platform.isMacOS || Platform.isWindows)) {
    return;
  }
  await windowManager.ensureInitialized();
  const options = WindowOptions(
    size: Size(1360, 860),
    minimumSize: Size(800, 540),
    center: true,
    title: 'DÉJÀ VU',
    titleBarStyle: TitleBarStyle.hidden,
  );
  await windowManager.waitUntilReadyToShow(options, () async {
    await windowManager.show();
    await windowManager.focus();
  });
}

/// 40px architectural desktop titlebar with drag region, Command Palette trigger,
/// quick theme switch, AI drawer toggle, and window controls.
class DejavuDesktopTitleBar extends StatelessWidget {
  const DejavuDesktopTitleBar({
    required this.onOpenCommandPalette,
    required this.onToggleTheme,
    required this.onToggleAiPane,
    required this.aiPaneOpen,
    required this.showAiToggle,
    super.key,
    this.enableWindowControls = true,
  });

  final VoidCallback onOpenCommandPalette;
  final VoidCallback onToggleTheme;
  final VoidCallback onToggleAiPane;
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
        border: Border(bottom: BorderSide(color: tokens.borderHairline)),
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
              color: tokens.accentEditorial,
              shape: BoxShape.circle,
            ),
          ),
          // Center draggable area + Command Palette pill
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: isDesktopOs
                  ? (_) => windowManager.startDragging()
                  : null,
              onDoubleTap: isDesktopOs
                  ? () async {
                      if (await windowManager.isMaximized()) {
                        await windowManager.unmaximize();
                      } else {
                        await windowManager.maximize();
                      }
                    }
                  : null,
              child: Center(
                child: Material(
                  color: tokens.bgSubtle,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  child: InkWell(
                    onTap: onOpenCommandPalette,
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                    child: Container(
                      width: 280,
                      height: 26,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rSm,
                        ),
                        border: Border.all(color: tokens.borderHairline),
                      ),
                      child: Row(
                        children: <Widget>[
                          Icon(
                            FLucideIcons.search,
                            size: 13,
                            color: tokens.inkTertiary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '快速跳转版块、简报与指令…',
                              style: type.uiLabel.copyWith(
                                fontSize: 11.5,
                                color: tokens.inkTertiary,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const KeyCapBadge('Ctrl+K'),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Right utility controls
          if (showAiToggle)
            _TitleIconButton(
              icon: FLucideIcons.sparkles,
              tooltip: '切换 AI Studio (S)',
              active: aiPaneOpen,
              activeColor: tokens.accentAi,
              onTap: onToggleAiPane,
            ),
          _TitleIconButton(
            icon: tokens.isDark ? FLucideIcons.sun : FLucideIcons.moon,
            tooltip: '切换主题 Paper / Obsidian (T)',
            onTap: onToggleTheme,
          ),
          if (isDesktopOs) ...<Widget>[
            Container(
              width: 1,
              height: 16,
              margin: const EdgeInsets.symmetric(horizontal: 6),
              color: tokens.borderHairline,
            ),
            _TitleIconButton(
              icon: FLucideIcons.minus,
              tooltip: '最小化',
              onTap: () => windowManager.minimize(),
            ),
            _TitleIconButton(
              icon: FLucideIcons.square,
              tooltip: '最大化',
              onTap: () async {
                if (await windowManager.isMaximized()) {
                  await windowManager.unmaximize();
                } else {
                  await windowManager.maximize();
                }
              },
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
        ? (widget.activeColor ?? tokens.accentEditorial)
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
                  ? (widget.activeColor ?? tokens.accentEditorial).withValues(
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
