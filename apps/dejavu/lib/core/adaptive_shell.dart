import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import 'idle_editorial_cover.dart';
import 'providers.dart';
import 'window_chrome.dart';

/// Adaptive 3-breakpoint shell:
/// - Compact (<760px): Mobile edge-to-edge single pane + floating auto-hiding bottom bar
/// - Medium (760..1199px): 64px Icon Rail + Master-Detail split
/// - Expanded (>=1200px): Custom Desktop TitleBar + Icon Rail + Resizable Master Feed
///                        + 680px Reading Canvas + Dockable 3rd-Pane AI Studio
class AdaptiveWorkspaceShell extends ConsumerWidget {
  const AdaptiveWorkspaceShell({
    required this.feedBuilder,
    required this.readerBuilder,
    required this.aiSidePaneBuilder,
    required this.intelligenceHubBuilder,
    required this.settingsBuilder,
    required this.onOpenCommandPalette,
    required this.onMobileOpenThread,
    super.key,
    this.onOpenShortcutsCheatsheet,
    this.hideMobileChrome = false,
    this.enableWindowControls = true,
  });

  final Widget Function(BuildContext context, bool isWide) feedBuilder;
  final Widget Function(BuildContext context, ThreadSelection selection)
  readerBuilder;
  final Widget Function(BuildContext context, ThreadSelection selection)
  aiSidePaneBuilder;
  final WidgetBuilder intelligenceHubBuilder;
  final WidgetBuilder settingsBuilder;
  final VoidCallback onOpenCommandPalette;
  final VoidCallback? onOpenShortcutsCheatsheet;
  final void Function(ThreadSelection selection) onMobileOpenThread;
  final bool hideMobileChrome;
  final bool enableWindowControls;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = DejavuThemeTokens.of(context);
    final activeTab = ref.watch(activeNavTabProvider);
    final selection = ref.watch(selectedThreadProvider);
    final aiPaneOpen = ref.watch(aiSidePaneOpenProvider);
    final settings = ref.watch(appSettingsProvider);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final isCompact = width < DejavuThemeTokens.mediumBreakpoint;
        final isExpanded = width >= DejavuThemeTokens.expandedBreakpoint;

        if (isCompact) {
          return _buildCompactMobile(
            context,
            ref,
            tokens: tokens,
            activeTab: activeTab,
          );
        }

        final showAiDock =
            activeTab == 0 &&
            selection != null &&
            aiPaneOpen &&
            settings.aiEnabled;

        return Scaffold(
          backgroundColor: tokens.bgCanvas,
          body: Column(
            children: <Widget>[
              DejavuDesktopTitleBar(
                onOpenCommandPalette: onOpenCommandPalette,
                onOpenShortcutsCheatsheet: onOpenShortcutsCheatsheet,
                onToggleTheme: () => ref
                    .read(appSettingsProvider.notifier)
                    .toggleThemeQuick(currentlyDark: tokens.isDark),
                onToggleAiPane: () =>
                    ref.read(aiSidePaneOpenProvider.notifier).toggle(),
                aiPaneOpen: aiPaneOpen,
                showAiToggle:
                    activeTab == 0 && selection != null && settings.aiEnabled,
                enableWindowControls: enableWindowControls,
              ),
              Expanded(
                child: Row(
                  children: <Widget>[
                    _DesktopIconRail(
                      activeIndex: activeTab,
                      onSelect: (index) =>
                          ref.read(activeNavTabProvider.notifier).set(index),
                    ),
                    VerticalDivider(width: 1, color: tokens.borderHairline),
                    Expanded(
                      child: switch (activeTab) {
                        0 => _buildMasterDetailWorkspace(
                          context,
                          ref,
                          tokens: tokens,
                          selection: selection,
                          availableWidth: (width - 61).clamp(320.0, 9999.0),
                          masterWidth: isExpanded
                              ? settings.masterPaneWidth
                              : 332,
                          aiWidth: settings.aiPaneWidth,
                          showAiDock: showAiDock && isExpanded,
                          showAiOverlay: showAiDock && !isExpanded,
                        ),
                        1 => intelligenceHubBuilder(context),
                        _ => settingsBuilder(context),
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMasterDetailWorkspace(
    BuildContext context,
    WidgetRef ref, {
    required DejavuThemeTokens tokens,
    required ThreadSelection? selection,
    required double availableWidth,
    required double masterWidth,
    required double aiWidth,
    required bool showAiDock,
    required bool showAiOverlay,
  }) {
    // Guarantee Reading Canvas always keeps >= 380px even at narrow window widths
    // or with maxed-out user-dragged panes.
    const minReaderWidth = 380.0;
    final dividerBudget = (showAiDock && selection != null) ? 14.0 : 7.0;
    final effectiveAiWidth = (showAiDock && selection != null)
        ? aiWidth.clamp(
            320.0,
            (availableWidth - minReaderWidth - 320.0 - dividerBudget).clamp(
              320.0,
              460.0,
            ),
          )
        : 0.0;
    final maxMasterAllowed =
        (availableWidth - minReaderWidth - effectiveAiWidth - dividerBudget)
            .clamp(280.0, 480.0);
    final effectiveMasterWidth = masterWidth.clamp(280.0, maxMasterAllowed);

    final detailPane = AnimatedSwitcher(
      duration: DejavuMotion.standard(context),
      switchInCurve: DejavuMotion.standardCurve,
      switchOutCurve: DejavuMotion.microCurve,
      child: selection == null
          ? IdleEditorialCover(
              key: const ValueKey<String>('idle_cover'),
              onSelectThread: (sel) =>
                  ref.read(selectedThreadProvider.notifier).select(sel),
              onOpenIntelligence: () =>
                  ref.read(activeNavTabProvider.notifier).set(1),
              onOpenShortcutsCheatsheet: onOpenShortcutsCheatsheet,
            )
          : KeyedSubtree(
              key: ValueKey<String>(
                'detail_${selection.threadId}_${selection.locator}',
              ),
              child: readerBuilder(context, selection),
            ),
    );

    return Stack(
      children: <Widget>[
        Row(
          children: <Widget>[
            SizedBox(
              width: effectiveMasterWidth,
              child: feedBuilder(context, true),
            ),
            _PaneDragDivider(
              onDelta: (dx) {
                ref
                    .read(appSettingsProvider.notifier)
                    .updatePaneWidths(masterWidth: effectiveMasterWidth + dx);
              },
            ),
            Expanded(child: detailPane),
            if (showAiDock && selection != null) ...<Widget>[
              _PaneDragDivider(
                onDelta: (dx) {
                  ref
                      .read(appSettingsProvider.notifier)
                      .updatePaneWidths(aiWidth: effectiveAiWidth - dx);
                },
              ),
              SizedBox(
                width: effectiveAiWidth,
                child: aiSidePaneBuilder(context, selection),
              ),
            ],
          ],
        ),
        if (showAiOverlay && selection != null) ...<Widget>[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => ref.read(aiSidePaneOpenProvider.notifier).set(false),
              child: ColoredBox(
                color: Colors.black.withValues(
                  alpha: tokens.isDark ? 0.36 : 0.16,
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            bottom: 0,
            right: 0,
            width: availableWidth < 460 ? availableWidth - 40 : 380,
            child: Container(
              decoration: BoxDecoration(
                color: tokens.bgSurface,
                border: Border(left: BorderSide(color: tokens.borderStrong)),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: tokens.floatingShadowColor,
                    blurRadius: 28,
                    offset: const Offset(-6, 0),
                  ),
                ],
              ),
              child: aiSidePaneBuilder(context, selection),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildCompactMobile(
    BuildContext context,
    WidgetRef ref, {
    required DejavuThemeTokens tokens,
    required int activeTab,
  }) {
    final effectiveHideChrome =
        hideMobileChrome ||
        (activeTab == 0 && ref.watch(mobileChromeHiddenProvider));
    final body = switch (activeTab) {
      0 => feedBuilder(context, false),
      1 => intelligenceHubBuilder(context),
      _ => settingsBuilder(context),
    };

    void selectTab(int index) {
      ref.read(mobileChromeHiddenProvider.notifier).set(false);
      ref.read(activeNavTabProvider.notifier).set(index);
    }

    return Scaffold(
      backgroundColor: tokens.bgCanvas,
      body: Stack(
        children: <Widget>[
          Positioned.fill(child: body),
          // Soft bottom gradient veil so scrolling content dissolves gently behind the floating pill
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: AnimatedOpacity(
              duration: DejavuMotion.standard(context),
              opacity: effectiveHideChrome ? 0.0 : 1.0,
              child: const BottomChromeScrim(height: 86),
            ),
          ),
          // Contextual auto-hiding editorial bottom navigation pill
          AnimatedPositioned(
            duration: DejavuMotion.standard(context),
            curve: DejavuMotion.standardCurve,
            left: 20,
            right: 20,
            bottom: effectiveHideChrome ? -96 : 12,
            child: SafeArea(
              top: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: DejavuSurface(
                    elevated: true,
                    borderRadius: DejavuThemeTokens.rPill,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: <Widget>[
                        _MobileNavItem(
                          icon: FLucideIcons.newspaper,
                          label: '版块',
                          selected: activeTab == 0,
                          onTap: () => selectTab(0),
                        ),
                        _MobileNavItem(
                          icon: FLucideIcons.sparkles,
                          label: '情报',
                          selected: activeTab == 1,
                          accentColor: tokens.accentAi,
                          onTap: () => selectTab(1),
                        ),
                        _MobileNavItem(
                          icon: FLucideIcons.slidersHorizontal,
                          label: '我的',
                          selected: activeTab == 2,
                          onTap: () => selectTab(2),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DesktopIconRail extends StatelessWidget {
  const _DesktopIconRail({required this.activeIndex, required this.onSelect});

  final int activeIndex;
  final void Function(int index) onSelect;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    return Container(
      width: 60,
      color: tokens.bgSurface,
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(
        children: <Widget>[
          _RailButton(
            icon: FLucideIcons.newspaper,
            tooltip: '版块浏览 (1 / 2)',
            selected: activeIndex == 0,
            accentColor: tokens.accentEditorial,
            onTap: () => onSelect(0),
          ),
          const SizedBox(height: 8),
          _RailButton(
            icon: FLucideIcons.sparkles,
            tooltip: 'AI 情报中心 · 简报与热帖 (3)',
            selected: activeIndex == 1,
            accentColor: tokens.accentAi,
            onTap: () => onSelect(1),
          ),
          const Spacer(),
          _RailButton(
            icon: FLucideIcons.slidersHorizontal,
            tooltip: '设置与 Token 账本',
            selected: activeIndex == 2,
            accentColor: tokens.inkPrimary,
            onTap: () => onSelect(2),
          ),
        ],
      ),
    );
  }
}

class _RailButton extends StatefulWidget {
  const _RailButton({
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.accentColor,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  State<_RailButton> createState() => _RailButtonState();
}

class _RailButtonState extends State<_RailButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: DejavuMotion.micro(context),
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: widget.selected
                  ? widget.accentColor.withValues(alpha: 0.13)
                  : _hovered
                  ? tokens.bgSubtle
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            ),
            child: Icon(
              widget.icon,
              size: 18,
              color: widget.selected
                  ? widget.accentColor
                  : _hovered
                  ? tokens.inkPrimary
                  : tokens.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _MobileNavItem extends StatelessWidget {
  const _MobileNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.accentColor,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final color = selected
        ? (accentColor ?? tokens.accentEditorial)
        : tokens.inkSecondary;

    return TactilePress(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
        child: AnimatedContainer(
          duration: DejavuMotion.micro(context),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? color.withValues(alpha: 0.12)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Text(
                label,
                style: type.uiLabel.copyWith(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 1px hairline divider with 8px invisible drag hit-target for resizing desktop panes.
class _PaneDragDivider extends StatefulWidget {
  const _PaneDragDivider({required this.onDelta});

  final void Function(double dx) onDelta;

  @override
  State<_PaneDragDivider> createState() => _PaneDragDividerState();
}

class _PaneDragDividerState extends State<_PaneDragDivider> {
  bool _hovered = false;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final active = _hovered || _dragging;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: (_) => setState(() => _dragging = true),
        onHorizontalDragUpdate: (details) => widget.onDelta(details.delta.dx),
        onHorizontalDragEnd: (_) => setState(() => _dragging = false),
        child: SizedBox(
          width: 7,
          child: Center(
            child: AnimatedContainer(
              duration: DejavuMotion.micro(context),
              width: active ? 2 : 1,
              color: active ? tokens.borderStrong : tokens.borderHairline,
            ),
          ),
        ),
      ),
    );
  }
}
