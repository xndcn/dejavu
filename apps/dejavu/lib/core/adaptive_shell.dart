import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../features/ai_studio/ai_task_companion_widgets.dart';
import '../features/profile/inbox_controller.dart';
import 'ai_task_orchestrator.dart';
import 'app_update/app_update.dart';
import 'idle_editorial_cover.dart';
import 'device_guide.dart';
import 'providers.dart';
import 'window_chrome.dart';

enum _WorkspaceMode {
  compact,
  touchDual,
  touchExpanded,
  desktopMedium,
  desktopExpanded,
}

/// Adaptive multi-form-factor shell driven by [DejavuLayoutProfile]:
/// - Compact (phone portrait / ultra-narrow / desktop `< 760px`): single pane
///   + floating auto-hiding bottom bar.
/// - Touch Dual (phone landscape `>= 640dp` / tablet `< 1200dp`): SafeArea
///   52px touch rail + Plan B Master-Detail dual-pane with one-tap full-width
///   focus mode (`680px` measure) + right slide-over AI reference drawer; zero
///   desktop title bar.
/// - Touch Expanded (tablet/foldable `>= 1200dp`): SafeArea touch rail +
///   Master-Detail + dockable 3rd-pane AI Studio; zero desktop title bar.
/// - Desktop Medium (`760..1199px`) & Expanded (`>= 1200px`): Custom 40px
///   frameless desktop title bar + 60px icon rail + fixed/resizable panes.
class AdaptiveWorkspaceShell extends StatelessWidget {
  const AdaptiveWorkspaceShell({
    required this.feedBuilder,
    required this.readerBuilder,
    required this.aiSidePaneBuilder,
    required this.intelligenceHubBuilder,
    required this.settingsBuilder,
    required this.onOpenCommandPalette,
    this.onOpenUnifiedSearch,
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
  final VoidCallback? onOpenUnifiedSearch;
  final VoidCallback? onOpenShortcutsCheatsheet;
  final void Function(ThreadSelection selection) onMobileOpenThread;
  final bool hideMobileChrome;
  final bool enableWindowControls;

  @override
  Widget build(BuildContext context) {
    // Reuse the active subtree while resizing within a workspace mode. Its
    // Consumer still rebuilds normally for provider and inherited theme changes.
    late final compact = _workspace(_WorkspaceMode.compact);
    late final touchDual = _workspace(_WorkspaceMode.touchDual);
    late final touchExpanded = _workspace(_WorkspaceMode.touchExpanded);
    late final desktopMedium = _workspace(_WorkspaceMode.desktopMedium);
    late final desktopExpanded = _workspace(_WorkspaceMode.desktopExpanded);
    final platform = Theme.of(context).platform;
    final fallbackHeight = MediaQuery.sizeOf(context).height;
    return LayoutBuilder(
      builder: (_, constraints) {
        final size = Size(
          constraints.maxWidth,
          constraints.maxHeight.isFinite
              ? constraints.maxHeight
              : fallbackHeight,
        );
        final profile = DejavuLayoutProfile.fromSize(size, platform: platform);
        if (!profile.usesMasterDetail) {
          return compact;
        }
        if (profile.isDesktopPlatform) {
          return profile.usesThreePaneDock ? desktopExpanded : desktopMedium;
        }
        return profile.usesThreePaneDock ? touchExpanded : touchDual;
      },
    );
  }

  Widget _workspace(_WorkspaceMode mode) {
    return Consumer(
      builder: (context, ref, _) {
        final tokens = DejavuThemeTokens.of(context);
        final activeTab = ref.watch(activeNavTabProvider);
        if (mode == _WorkspaceMode.compact) {
          return _buildCompactMobile(
            context,
            ref,
            tokens: tokens,
            activeTab: activeTab,
          );
        }

        final profile = DejavuLayoutProfile.of(context);
        final selection = ref.watch(selectedThreadProvider);
        final aiPaneOpen = ref.watch(aiSidePaneOpenProvider);
        final settings = ref.watch(appSettingsProvider);
        final isDesktop =
            mode == _WorkspaceMode.desktopMedium ||
            mode == _WorkspaceMode.desktopExpanded;
        final isExpanded =
            mode == _WorkspaceMode.desktopExpanded ||
            mode == _WorkspaceMode.touchExpanded;
        final focusExpanded =
            !isDesktop &&
            !isExpanded &&
            selection != null &&
            ref.watch(readerFocusExpandedProvider);
        final showAiDock =
            activeTab == 0 &&
            selection != null &&
            aiPaneOpen &&
            settings.aiEnabled;

        void onSelectNav(int index) {
          ref.read(activeNavTabProvider.notifier).set(index);
          ref
              .read(aiTaskOrchestratorProvider.notifier)
              .updateActiveViewContext(
                AiActiveViewContext(
                  navTab: index,
                  onThreadRoute: false,
                  activeThreadId: ref.read(selectedThreadProvider)?.threadId,
                  threadStudioOpen:
                      index == 0 && ref.read(aiSidePaneOpenProvider),
                ),
              );
        }

        return Scaffold(
          backgroundColor: tokens.bgCanvas,
          body: Column(
            children: <Widget>[
              if (isDesktop)
                DejavuDesktopTitleBar(
                  onOpenCommandPalette: onOpenCommandPalette,
                  onOpenUnifiedSearch: onOpenUnifiedSearch,
                  onOpenShortcutsCheatsheet: onOpenShortcutsCheatsheet,
                  onToggleTheme: () => ref
                      .read(appSettingsProvider.notifier)
                      .toggleThemeQuick(currentlyDark: tokens.isDark),
                  onToggleAiPane: () =>
                      ref.read(aiSidePaneOpenProvider.notifier).toggle(),
                  aiStatusPill: DesktopTitleBarAiPill(
                    onNavigateTask: (task) => ref
                        .read(aiTaskNavigationHandleProvider)
                        .navigateToTask
                        ?.call(task),
                  ),
                  aiPaneOpen: aiPaneOpen,
                  showAiToggle:
                      activeTab == 0 && selection != null && settings.aiEnabled,
                  enableWindowControls: enableWindowControls,
                ),
              Expanded(
                child: Row(
                  children: <Widget>[
                    if (isDesktop)
                      _DesktopIconRail(
                        activeIndex: activeTab,
                        onSelect: onSelectNav,
                      )
                    else
                      _TouchSideRail(
                        activeIndex: activeTab,
                        onSelect: onSelectNav,
                        onOpenSearch: onOpenUnifiedSearch,
                      ),
                    VerticalDivider(width: 1, color: tokens.borderSubtle),
                    Expanded(
                      child: MediaQuery.removePadding(
                        context: context,
                        removeLeft: !isDesktop,
                        child: switch (activeTab) {
                          0 => _buildMasterDetailWorkspace(
                            context,
                            ref,
                            tokens: tokens,
                            profile: profile,
                            selection: selection,
                            isDesktop: isDesktop,
                            focusExpanded: focusExpanded,
                            masterWidth: mode == _WorkspaceMode.desktopExpanded
                                ? settings.masterPaneWidth
                                : null,
                            aiWidth: settings.aiPaneWidth,
                            showAiDock: showAiDock && isExpanded,
                            showAiOverlay: showAiDock && !isExpanded,
                          ),
                          1 => intelligenceHubBuilder(context),
                          _ => settingsBuilder(context),
                        },
                      ),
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
    required DejavuLayoutProfile profile,
    required ThreadSelection? selection,
    required bool isDesktop,
    required bool focusExpanded,
    required double? masterWidth,
    required double aiWidth,
    required bool showAiDock,
    required bool showAiOverlay,
  }) {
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
                'detail_${selection.threadId}_${selection.locator}_${selection.openReplies}_${selection.filterAuthorId ?? ''}',
              ),
              child: readerBuilder(context, selection),
            ),
    );

    final screenW = MediaQuery.sizeOf(context).width;
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    final overlayWidth = profile.isPhoneLandscape
        ? (screenW * 0.48).clamp(330.0, 420.0)
        : 380.0;

    return Stack(
      children: <Widget>[
        if (isDesktop)
          _DesktopPanes(
            masterWidth: masterWidth,
            aiWidth: aiWidth,
            feed: feedBuilder(context, true),
            detail: detailPane,
            ai: showAiDock && selection != null
                ? aiSidePaneBuilder(context, selection)
                : null,
            onCommit: ref.read(appSettingsProvider.notifier).updatePaneWidths,
          )
        else
          _TouchDualPanes(
            isPhoneLandscape: profile.isPhoneLandscape,
            focusExpanded: focusExpanded,
            aiWidth: aiWidth,
            feed: feedBuilder(context, true),
            detail: detailPane,
            ai: showAiDock && selection != null
                ? SafeArea(
                    top: true,
                    right: true,
                    bottom: viewInsetsBottom == 0,
                    left: false,
                    child: aiSidePaneBuilder(context, selection),
                  )
                : null,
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
            width: overlayWidth,
            child: Container(
              key: const Key('ai_side_overlay_drawer'),
              decoration: BoxDecoration(
                color: tokens.bgSurface,
                border: Border(
                  left: BorderSide(color: tokens.borderStrong),
                  top: tokens.isDark
                      ? BorderSide(color: tokens.floatingTopHighlight)
                      : BorderSide.none,
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: tokens.floatingShadowColor,
                    blurRadius: 28,
                    offset: const Offset(-6, 0),
                  ),
                ],
              ),
              child: SafeArea(
                top: !isDesktop,
                right: !isDesktop,
                bottom: !isDesktop && viewInsetsBottom == 0,
                left: false,
                child: aiSidePaneBuilder(context, selection),
              ),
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
    final body = switch (activeTab) {
      0 => feedBuilder(context, false),
      1 => intelligenceHubBuilder(context),
      _ => settingsBuilder(context),
    };

    void selectTab(int index) {
      ref.read(mobileChromeHiddenProvider.notifier).set(false);
      ref.read(activeNavTabProvider.notifier).set(index);
      ref
          .read(aiTaskOrchestratorProvider.notifier)
          .updateActiveViewContext(
            AiActiveViewContext(navTab: index, onThreadRoute: false),
          );
    }

    return Scaffold(
      backgroundColor: tokens.bgCanvas,
      body: Consumer(
        child: body,
        builder: (context, ref, body) {
          final effectiveHideChrome =
              hideMobileChrome ||
              (activeTab == 2 &&
                  ref.watch(meWorkspaceSectionProvider) !=
                      MeWorkspaceSection.overview) ||
              ((activeTab == 0 || activeTab == 1) &&
                  ref.watch(mobileChromeHiddenProvider));
          final aiState = ref.watch(aiTaskOrchestratorProvider);
          final updateTag = ref.watch(appUpdateProvider.select((u) => u.badge));
          final deviceGuide = ref.watch(deviceGuideProvider);
          final showMeDot = ref.watch(
            inboxProvider.select((box) => box.total > 0),
          );
          final showIntelDot = aiState.hasAnyAttention;
          final intelDotRunning = aiState.hasActiveTasks;
          final showCompanionPill =
              activeTab != 1 &&
              aiState.hasAnyAttention &&
              !aiState.pillCollapsed;
          return Stack(
            children: <Widget>[
              Positioned.fill(child: body!),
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
              // Contextual auto-hiding editorial bottom navigation pill +
              // Plan A Companion Pill ("印记底囊") sliding in lockstep.
              Positioned(
                left: 20,
                right: 20,
                bottom: 0,
                child: AnimatedSlide(
                  duration: DejavuMotion.standard(context),
                  curve: DejavuMotion.standardCurve,
                  offset: effectiveHideChrome
                      ? const Offset(0, 1)
                      : Offset.zero,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: SafeArea(
                      top: false,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          if (showCompanionPill) ...<Widget>[
                            Center(
                              child: AiCompanionPill(
                                onNavigateTask: (task) => ref
                                    .read(aiTaskNavigationHandleProvider)
                                    .navigateToTask
                                    ?.call(task),
                                onOpenQueue: () => ref
                                    .read(aiTaskNavigationHandleProvider)
                                    .openQueueSheet
                                    ?.call(),
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                          Center(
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
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceEvenly,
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
                                      showAttentionDot: showIntelDot,
                                      attentionDotRunning: intelDotRunning,
                                      onTap: () => selectTab(1),
                                    ),
                                    ListenableBuilder(
                                      listenable: deviceGuide,
                                      builder: (context, _) {
                                        final guide = deviceGuide.pending;
                                        return _MobileNavItem(
                                          icon: FLucideIcons.user,
                                          showAttentionDot: showMeDot || guide,
                                          guideAttentionDot:
                                              !showMeDot && guide,
                                          showGuideBorder:
                                              guide && activeTab != 2,
                                          updateTag: updateTag,
                                          label: '我的',
                                          selected: activeTab == 2,
                                          onTap: () => selectTab(2),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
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
    );
  }
}

class _DesktopIconRail extends ConsumerWidget {
  const _DesktopIconRail({required this.activeIndex, required this.onSelect});

  final int activeIndex;
  final void Function(int index) onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = DejavuThemeTokens.of(context);
    final aiState = ref.watch(aiTaskOrchestratorProvider);
    final updateTag = ref.watch(appUpdateProvider.select((u) => u.badge));
    final deviceGuide = ref.watch(deviceGuideProvider);
    final showMeDot = ref.watch(inboxProvider.select((box) => box.total > 0));
    final showIntelDot = aiState.hasAnyAttention;
    final intelDotRunning = aiState.hasActiveTasks;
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
            accentColor: tokens.accentPrimary,
            onTap: () => onSelect(0),
          ),
          const SizedBox(height: 8),
          _RailButton(
            icon: FLucideIcons.sparkles,
            tooltip: 'AI 日报 · 活版时间轴与个人回顾 (3)',
            selected: activeIndex == 1,
            accentColor: tokens.accentAi,
            showAttentionDot: showIntelDot,
            attentionDotRunning: intelDotRunning,
            onTap: () => onSelect(1),
          ),
          const Spacer(),
          ListenableBuilder(
            listenable: deviceGuide,
            builder: (context, _) {
              final guide = deviceGuide.pending;
              return _RailButton(
                icon: FLucideIcons.user,
                showAttentionDot: showMeDot || guide,
                guideAttentionDot: !showMeDot && guide,
                updateTag: updateTag,
                tooltip:
                    '我的档案与偏好设置${guide ? ' · 可开启端侧智能' : ''}${updateTag == null ? "" : " · 发现新版本 $updateTag"}',
                selected: activeIndex == 2,
                accentColor: tokens.accentPrimary,
                onTap: () => onSelect(2),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// SafeArea-aware 52px touch side rail for phone landscape and tablets.
/// Background extends behind display cutouts; controls stay inside SafeArea
/// with >= 44x44dp touch targets.
class _TouchSideRail extends ConsumerWidget {
  const _TouchSideRail({
    required this.activeIndex,
    required this.onSelect,
    this.onOpenSearch,
  });

  final int activeIndex;
  final void Function(int index) onSelect;
  final VoidCallback? onOpenSearch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = DejavuThemeTokens.of(context);
    final aiState = ref.watch(aiTaskOrchestratorProvider);
    final updateTag = ref.watch(appUpdateProvider.select((u) => u.badge));
    final deviceGuide = ref.watch(deviceGuideProvider);
    final showMeDot = ref.watch(inboxProvider.select((box) => box.total > 0));
    final showIntelDot = aiState.hasAnyAttention;
    final intelDotRunning = aiState.hasActiveTasks;
    return ColoredBox(
      key: const Key('touch_side_rail'),
      color: tokens.bgSurface,
      child: SafeArea(
        top: true,
        bottom: true,
        left: true,
        right: false,
        child: SizedBox(
          width: 52,
          child: LayoutBuilder(
            builder: (context, railConstraints) {
              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: railConstraints.maxHeight,
                  ),
                  child: IntrinsicHeight(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        children: <Widget>[
                          _TouchRailButton(
                            icon: FLucideIcons.newspaper,
                            label: '版块',
                            selected: activeIndex == 0,
                            accentColor: tokens.accentPrimary,
                            onTap: () => onSelect(0),
                          ),
                          const SizedBox(height: 6),
                          _TouchRailButton(
                            icon: FLucideIcons.sparkles,
                            label: '情报',
                            selected: activeIndex == 1,
                            accentColor: tokens.accentAi,
                            showAttentionDot: showIntelDot,
                            attentionDotRunning: intelDotRunning,
                            onTap: () => onSelect(1),
                          ),
                          const Spacer(),
                          if (onOpenSearch != null) ...<Widget>[
                            _TouchRailButton(
                              key: const Key('touch_rail_search_button'),
                              icon: FLucideIcons.search,
                              label: '搜索',
                              selected: false,
                              accentColor: tokens.accentPrimary,
                              onTap: onOpenSearch!,
                            ),
                            const SizedBox(height: 6),
                          ],
                          ListenableBuilder(
                            listenable: deviceGuide,
                            builder: (context, _) {
                              final guide = deviceGuide.pending;
                              return _TouchRailButton(
                                icon: FLucideIcons.user,
                                showAttentionDot: showMeDot || guide,
                                guideAttentionDot: !showMeDot && guide,
                                updateTag: updateTag,
                                label: '我的',
                                selected: activeIndex == 2,
                                accentColor: tokens.accentPrimary,
                                onTap: () => onSelect(2),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _TouchRailButton extends StatelessWidget {
  const _TouchRailButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.accentColor,
    required this.onTap,
    super.key,
    this.showAttentionDot = false,
    this.guideAttentionDot = false,
    this.attentionDotRunning = false,
    this.updateTag,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;
  final bool showAttentionDot;
  final bool guideAttentionDot;
  final bool attentionDotRunning;
  final String? updateTag;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final color = selected ? accentColor : tokens.inkSecondary;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: TactilePress(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              AnimatedContainer(
                duration: DejavuMotion.micro(context),
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: selected
                      ? accentColor.withValues(alpha: 0.13)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Icon(icon, size: 17, color: color),
                    const SizedBox(height: 2),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      style: type.uiLabel.copyWith(
                        fontSize: 9,
                        height: 1.1,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: color,
                      ),
                    ),
                  ],
                ),
              ),
              if (updateTag != null)
                Positioned(
                  top: 1,
                  right: 1,
                  child: _UpdateBadge('touch_rail', updateTag!),
                ),
              if (showAttentionDot)
                Positioned(
                  top: 4,
                  right: updateTag == null ? 5 : null,
                  left: updateTag == null ? null : 5,
                  child: _NavAttentionDot(
                    community: icon == FLucideIcons.user && !guideAttentionDot,
                    guide: guideAttentionDot,
                    running: attentionDotRunning,
                    placement: 'touch_rail',
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Plan B touch dual-pane layout with smooth collapse/expand into 680px focus
/// mode. Uses [ClipRect] + [OverflowBox] so the feed pane never shrinks below
/// its layout width or loses Navigator state during the animation.
class _TouchDualPanes extends StatelessWidget {
  const _TouchDualPanes({
    required this.isPhoneLandscape,
    required this.focusExpanded,
    required this.aiWidth,
    required this.feed,
    required this.detail,
    required this.ai,
  });

  final bool isPhoneLandscape;
  final bool focusExpanded;
  final double aiWidth;
  final Widget feed;
  final Widget detail;
  final Widget? ai;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration = reduceMotion
        ? Duration.zero
        : DejavuMotion.standard(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final availW = constraints.maxWidth;
        final feedWidth = isPhoneLandscape
            ? (availW * 0.37).clamp(256.0, 320.0)
            : (availW * 0.34).clamp(296.0, 340.0);
        final effectiveAiWidth = ai == null
            ? 0.0
            : aiWidth.clamp(
                320.0,
                (availW - feedWidth - 380.0).clamp(320.0, 420.0),
              );
        return TweenAnimationBuilder<double>(
          tween: Tween<double>(end: focusExpanded ? 0.0 : 1.0),
          duration: duration,
          curve: DejavuMotion.standardCurve,
          child: feed,
          builder: (context, factor, feedChild) {
            final collapsed = factor <= 0.001;
            return Row(
              children: <Widget>[
                ClipRect(
                  child: SizedBox(
                    width: feedWidth * factor,
                    child: ExcludeSemantics(
                      excluding: collapsed,
                      child: IgnorePointer(
                        ignoring: factor < 0.99,
                        child: OverflowBox(
                          alignment: AlignmentDirectional.centerEnd,
                          minWidth: feedWidth,
                          maxWidth: feedWidth,
                          child: MediaQuery.removePadding(
                            context: context,
                            removeRight: true,
                            child: SizedBox(width: feedWidth, child: feedChild),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (!collapsed)
                  VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: tokens.borderSubtle,
                  ),
                Expanded(
                  child: MediaQuery.removePadding(
                    context: context,
                    removeRight: ai != null,
                    child: detail,
                  ),
                ),
                if (ai != null) ...<Widget>[
                  VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: tokens.borderSubtle,
                  ),
                  SizedBox(width: effectiveAiWidth, child: ai),
                ],
              ],
            );
          },
        );
      },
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
    this.showAttentionDot = false,
    this.guideAttentionDot = false,
    this.attentionDotRunning = false,
    this.updateTag,
  });

  final IconData icon;
  final String tooltip;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;
  final bool showAttentionDot;
  final bool guideAttentionDot;
  final bool attentionDotRunning;
  final String? updateTag;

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
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              AnimatedContainer(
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
              if (widget.updateTag != null)
                Positioned(
                  top: 1,
                  right: 0,
                  child: _UpdateBadge('desktop_rail', widget.updateTag!),
                ),
              if (widget.showAttentionDot)
                Positioned(
                  top: 4,
                  right: widget.updateTag == null ? 4 : null,
                  left: widget.updateTag == null ? null : 4,
                  child: _NavAttentionDot(
                    community:
                        widget.icon == FLucideIcons.user &&
                        !widget.guideAttentionDot,
                    guide: widget.guideAttentionDot,
                    running: widget.attentionDotRunning,
                    placement: 'desktop_rail',
                  ),
                ),
            ],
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
    this.showAttentionDot = false,
    this.guideAttentionDot = false,
    this.showGuideBorder = false,
    this.attentionDotRunning = false,
    this.updateTag,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? accentColor;
  final bool showAttentionDot;
  final bool guideAttentionDot;
  final bool showGuideBorder;
  final bool attentionDotRunning;
  final String? updateTag;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final color = selected
        ? (accentColor ?? tokens.accentPrimary)
        : tokens.inkSecondary;

    return TactilePress(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
        child: AnimatedContainer(
          duration: DejavuMotion.micro(context),
          constraints: const BoxConstraints(minHeight: 40),
          padding: EdgeInsets.symmetric(
            horizontal: MediaQuery.sizeOf(context).width <= 360 ? 8 : 14,
            vertical: 7,
          ),
          decoration: BoxDecoration(
            color: selected
                ? color.withValues(alpha: 0.12)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
            border: showGuideBorder && !selected
                ? Border.all(color: tokens.accentAiBorder)
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  Icon(icon, size: 16, color: color),
                  if (updateTag != null)
                    Positioned(
                      top: -5,
                      right: -5,
                      child: _UpdateBadge('mobile_nav', updateTag!),
                    ),
                  if (showAttentionDot)
                    Positioned(
                      top: -2,
                      right: updateTag == null ? -3 : null,
                      left: updateTag == null ? null : -3,
                      child: _NavAttentionDot(
                        community:
                            icon == FLucideIcons.user && !guideAttentionDot,
                        guide: guideAttentionDot,
                        running: attentionDotRunning,
                        placement: 'mobile_nav',
                      ),
                    ),
                ],
              ),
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

/// Keep drag previews local so pointer events only relayout the existing panes.
class _DesktopPanes extends StatefulWidget {
  const _DesktopPanes({
    required this.masterWidth,
    required this.aiWidth,
    required this.feed,
    required this.detail,
    required this.ai,
    required this.onCommit,
  });

  final double? masterWidth;
  final double aiWidth;
  final Widget feed;
  final Widget detail;
  final Widget? ai;
  final void Function({double? masterWidth, double? aiWidth}) onCommit;

  @override
  State<_DesktopPanes> createState() => _DesktopPanesState();
}

class _DesktopPanesState extends State<_DesktopPanes> {
  double? _masterPreview;
  double? _aiPreview;

  @override
  void didUpdateWidget(_DesktopPanes oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.masterWidth == null) _masterPreview = null;
    if (widget.ai == null) _aiPreview = null;
  }

  void _finishDrag() {
    if (_masterPreview != null || _aiPreview != null) {
      widget.onCommit(masterWidth: _masterPreview, aiWidth: _aiPreview);
    }
    setState(() {
      _masterPreview = null;
      _aiPreview = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const readerMin = 380.0;
        final dividerBudget = widget.ai == null ? 7.0 : 14.0;
        final available = constraints.maxWidth - readerMin - dividerBudget;
        final aiMax = (available - 320).clamp(320.0, 460.0);
        final aiWidth = widget.ai == null
            ? 0.0
            : (_aiPreview ?? widget.aiWidth).clamp(320.0, aiMax);
        final masterMax = (available - aiWidth).clamp(280.0, 480.0);
        final masterWidth = (_masterPreview ?? widget.masterWidth ?? 332.0)
            .clamp(280.0, masterMax);
        return Row(
          children: [
            SizedBox(width: masterWidth, child: widget.feed),
            if (widget.masterWidth != null)
              _PaneDragDivider(
                onDelta: (dx) => setState(() {
                  _masterPreview = ((_masterPreview ?? masterWidth) + dx).clamp(
                    320.0,
                    masterMax,
                  );
                }),
                onFinish: _finishDrag,
              )
            else
              VerticalDivider(
                width: 7,
                thickness: 1,
                color: DejavuThemeTokens.of(context).borderSubtle,
              ),
            Expanded(child: widget.detail),
            if (widget.ai != null) ...[
              _PaneDragDivider(
                onDelta: (dx) => setState(() {
                  _aiPreview = ((_aiPreview ?? aiWidth) - dx).clamp(
                    340.0,
                    aiMax,
                  );
                }),
                onFinish: _finishDrag,
              ),
              SizedBox(width: aiWidth, child: widget.ai),
            ],
          ],
        );
      },
    );
  }
}

/// 1px hairline divider with 8px invisible drag hit-target for resizing desktop panes.
class _PaneDragDivider extends StatefulWidget {
  const _PaneDragDivider({required this.onDelta, required this.onFinish});

  final void Function(double dx) onDelta;
  final VoidCallback onFinish;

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
        onHorizontalDragEnd: (_) {
          setState(() => _dragging = false);
          widget.onFinish();
        },
        child: SizedBox(
          width: 7,
          child: Center(
            child: AnimatedContainer(
              duration: DejavuMotion.micro(context),
              width: active ? 2 : 1,
              color: active ? tokens.borderStrong : tokens.borderSubtle,
            ),
          ),
        ),
      ),
    );
  }
}

class _NavAttentionDot extends StatelessWidget {
  const _NavAttentionDot({
    required this.community,
    required this.running,
    required this.placement,
    this.guide = false,
  });
  final bool community, running, guide;
  final String placement;
  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final dot = AiStatusBreathingDot(
      key: Key(
        '${placement}_${community ? 'me' : (guide ? 'guide' : 'ai')}_dot',
      ),
      running: !community && !guide && running,
      color: community
          ? tokens.accentPrimary
          : (guide ? tokens.accentAi : null),
    );
    if (community) return Semantics(label: '有未读提醒', child: dot);
    if (guide) return Semantics(label: '可开启端侧智能', child: dot);
    return dot;
  }
}

class _UpdateBadge extends StatelessWidget {
  const _UpdateBadge(this.placement, this.tag);
  final String placement, tag;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    return Semantics(
      label: '发现新版本 $tag',
      child: Container(
        key: Key('${placement}_update_badge'),
        width: 13,
        height: 13,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: tokens.semanticPositive,
          border: Border.all(color: tokens.bgSurface, width: 1.5),
        ),
        child: Icon(FLucideIcons.arrowUp, size: 8.5, color: tokens.inkOnAccent),
      ),
    );
  }
}
