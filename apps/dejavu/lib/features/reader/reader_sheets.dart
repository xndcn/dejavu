import 'dart:async';
import 'dart:math' as math;

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/settings_state.dart';

enum _AaDrawerTab { typography, mediaAndMinimap }

/// Ultra-compact Variant 3 (`极净双轨格`) `Aa` typography & media/minimap popover
/// and mobile bottom sheet.
///
/// - **Compact (`< mediumBreakpoint`)**: lightweight bottom sheet with gentle
///   low-opacity scrim so 70%+ of the live reading canvas stays unobstructed.
/// - **Desktop / Medium+ (`>= mediumBreakpoint`)**: transparent-barrier anchored
///   `344px` popover right-aligned beneath [anchorRect] (the top-bar `Aa`
///   trigger), clamped within viewport bounds and dismissible via outside click
///   or `Esc`.
Future<void> showEditorialTypographySheet(
  BuildContext context, {
  Rect? anchorRect,
  ValueChanged<AppearanceSettingsTab>? onOpenAppearanceSettings,
}) {
  final isWide =
      MediaQuery.sizeOf(context).width >= DejavuThemeTokens.mediumBreakpoint;
  if (isWide) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final duration = disableAnimations
        ? Duration.zero
        : DejavuMotion.micro(context);
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭排印浮层',
      barrierColor: Colors.transparent,
      transitionDuration: duration,
      pageBuilder: (dialogCtx, _, _) => _DesktopAnchoredTypographyPopover(
        anchorRect: anchorRect,
        onClose: () => Navigator.of(dialogCtx).maybePop(),
        onOpenAppearanceSettings: onOpenAppearanceSettings == null
            ? null
            : (tab) {
                Navigator.of(dialogCtx).pop();
                onOpenAppearanceSettings(tab);
              },
      ),
      transitionBuilder: (ctx, animation, _, child) {
        if (MediaQuery.disableAnimationsOf(ctx)) {
          return child;
        }
        final curved = CurvedAnimation(
          parent: animation,
          curve: DejavuMotion.microCurve,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: AnimatedBuilder(
            animation: curved,
            builder: (context, inner) => Transform.translate(
              offset: Offset(0, -6 * (1 - curved.value)),
              child: inner,
            ),
            child: child,
          ),
        );
      },
    );
  }

  final tokens = DejavuThemeTokens.of(context);
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: tokens.isDark ? 0.22 : 0.14),
    builder: (sheetCtx) => _CompactTypographyBottomSheet(
      onOpenAppearanceSettings: onOpenAppearanceSettings == null
          ? null
          : (tab) {
              Navigator.of(sheetCtx).pop();
              onOpenAppearanceSettings(tab);
            },
    ),
  );
}

class _DesktopAnchoredTypographyPopover extends StatefulWidget {
  const _DesktopAnchoredTypographyPopover({
    required this.anchorRect,
    required this.onClose,
    required this.onOpenAppearanceSettings,
  });

  final Rect? anchorRect;
  final VoidCallback onClose;
  final ValueChanged<AppearanceSettingsTab>? onOpenAppearanceSettings;

  @override
  State<_DesktopAnchoredTypographyPopover> createState() =>
      _DesktopAnchoredTypographyPopoverState();
}

class _DesktopAnchoredTypographyPopoverState
    extends State<_DesktopAnchoredTypographyPopover> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    super.dispose();
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return false;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      widget.onClose();
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    const radius = BorderRadius.all(Radius.circular(DejavuThemeTokens.rMd));
    final screenSize = MediaQuery.sizeOf(context);
    final panelWidth = math.min(344.0, math.max(240.0, screenSize.width - 24));

    return CustomSingleChildLayout(
      delegate: _AnchoredPopoverLayoutDelegate(
        anchorRect: widget.anchorRect,
        panelWidth: panelWidth,
        margin: 12,
        gap: 7,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SizedBox(
          width: panelWidth,
          child: ClipRRect(
            key: const Key('aa_desktop_popover_card'),
            borderRadius: radius,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: tokens.bgSurface,
                borderRadius: radius,
                border: Border.all(
                  color: tokens.isDark
                      ? tokens.borderStrong
                      : tokens.borderSubtle,
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: tokens.floatingShadowColor,
                    blurRadius: tokens.isDark ? 26 : 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Stack(
                children: <Widget>[
                  if (tokens.isDark)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: 1,
                      child: ColoredBox(color: tokens.floatingTopHighlight),
                    ),
                  SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: _CompactTypographyStudioBody(
                      isDesktop: true,
                      onClose: widget.onClose,
                      onOpenAppearanceSettings: widget.onOpenAppearanceSettings,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AnchoredPopoverLayoutDelegate extends SingleChildLayoutDelegate {
  const _AnchoredPopoverLayoutDelegate({
    required this.anchorRect,
    required this.panelWidth,
    required this.margin,
    required this.gap,
  });

  final Rect? anchorRect;
  final double panelWidth;
  final double margin;
  final double gap;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final maxW = math.min(
      panelWidth,
      math.max(0.0, constraints.maxWidth - 2 * margin),
    );
    final maxH = math.max(0.0, constraints.maxHeight - 2 * margin);
    return BoxConstraints(maxWidth: maxW, maxHeight: maxH);
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final anchor = anchorRect;
    if (anchor == null) {
      // Fallback near top-right reader action bar when invoked without anchor.
      final dx = (size.width - childSize.width - margin)
          .clamp(
            margin,
            math.max(margin, size.width - childSize.width - margin),
          )
          .toDouble();
      final dy = math.min(
        56.0,
        math.max(margin, size.height - childSize.height - margin),
      );
      return Offset(dx, dy);
    }

    final maxX = math.max(margin, size.width - childSize.width - margin);
    final dx = (anchor.right - childSize.width).clamp(margin, maxX).toDouble();

    final belowY = anchor.bottom + gap;
    final fitsBelow = belowY + childSize.height <= size.height - margin;
    final aboveY = anchor.top - gap - childSize.height;
    final maxY = math.max(margin, size.height - childSize.height - margin);
    final double dy;
    if (fitsBelow) {
      dy = belowY.clamp(margin, maxY).toDouble();
    } else if (aboveY >= margin) {
      dy = aboveY;
    } else {
      dy = belowY.clamp(margin, maxY).toDouble();
    }
    return Offset(dx, dy);
  }

  @override
  bool shouldRelayout(_AnchoredPopoverLayoutDelegate oldDelegate) =>
      oldDelegate.anchorRect != anchorRect ||
      oldDelegate.panelWidth != panelWidth ||
      oldDelegate.margin != margin ||
      oldDelegate.gap != gap;
}

class _CompactTypographyBottomSheet extends StatelessWidget {
  const _CompactTypographyBottomSheet({required this.onOpenAppearanceSettings});

  final ValueChanged<AppearanceSettingsTab>? onOpenAppearanceSettings;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    const radius = BorderRadius.vertical(
      top: Radius.circular(DejavuThemeTokens.rLg),
    );
    return ClipRRect(
      key: const Key('aa_mobile_bottom_sheet'),
      borderRadius: radius,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.bgSurface,
          borderRadius: radius,
          border: Border(
            top: BorderSide(
              color: tokens.isDark ? tokens.borderStrong : tokens.borderSubtle,
            ),
          ),
        ),
        child: Stack(
          children: <Widget>[
            if (tokens.isDark)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 1,
                child: ColoredBox(color: tokens.floatingTopHighlight),
              ),
            SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Center(
                      child: Container(
                        width: 34,
                        height: 3.5,
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: tokens.borderStrong,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rPill,
                          ),
                        ),
                      ),
                    ),
                    _CompactTypographyStudioBody(
                      isDesktop: false,
                      onClose: null,
                      onOpenAppearanceSettings: onOpenAppearanceSettings,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactTypographyStudioBody extends ConsumerStatefulWidget {
  const _CompactTypographyStudioBody({
    required this.isDesktop,
    required this.onClose,
    required this.onOpenAppearanceSettings,
  });

  final bool isDesktop;
  final VoidCallback? onClose;
  final ValueChanged<AppearanceSettingsTab>? onOpenAppearanceSettings;

  @override
  ConsumerState<_CompactTypographyStudioBody> createState() =>
      _CompactTypographyStudioBodyState();
}

class _CompactTypographyStudioBodyState
    extends ConsumerState<_CompactTypographyStudioBody> {
  _AaDrawerTab _activeTab = _AaDrawerTab.typography;

  bool _isDefaultVisualSettings(AppSettings s) =>
      s.themePreference == DejavuThemePreference.system &&
      s.bodyFontSize == 15.5 &&
      s.readingRhythm == DejavuReadingRhythm.standard &&
      s.useSerifHeadings &&
      s.dimImagesInDarkMode &&
      s.mergeConsecutiveImages;

  void _resetVisualDefaults() {
    unawaited(HapticFeedback.mediumImpact());
    unawaited(
      ref
          .read(appSettingsProvider.notifier)
          .updateAppearance(
            themePreference: DejavuThemePreference.system,
            bodyFontSize: 15.5,
            readingRhythm: DejavuReadingRhythm.standard,
            useSerifHeadings: true,
            dimImagesInDarkMode: true,
            mergeConsecutiveImages: true,
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final isDefaults = _isDefaultVisualSettings(settings);

    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(12) / 12.0;
        final isTightWidth =
            constraints.maxWidth < (widget.isDesktop ? 310 : 300) * textScale;
        final singleColumn = constraints.maxWidth < 268 * textScale;

        final topBar = _buildTopControlBar(
          context,
          tokens: tokens,
          type: type,
          isDefaults: isDefaults,
          isTightWidth: isTightWidth,
          singleColumn: singleColumn,
        );

        final grid = _activeTab == _AaDrawerTab.typography
            ? _buildTypographyGrid(
                context,
                settings: settings,
                tokens: tokens,
                type: type,
                singleColumn: singleColumn,
              )
            : _buildMediaAndMinimapGrid(
                context,
                settings: settings,
                tokens: tokens,
                type: type,
                singleColumn: singleColumn,
              );

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[topBar, const SizedBox(height: 8), grid],
        );
      },
    );
  }

  Widget _buildTopControlBar(
    BuildContext context, {
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required bool isDefaults,
    required bool isTightWidth,
    required bool singleColumn,
  }) {
    final segment = EditorialSegmentedControl<_AaDrawerTab>(
      key: const Key('aa_drawer_tab_control'),
      compact: true,
      segments: const <EditorialSegment<_AaDrawerTab>>[
        EditorialSegment<_AaDrawerTab>(
          value: _AaDrawerTab.typography,
          label: '排印',
        ),
        EditorialSegment<_AaDrawerTab>(
          value: _AaDrawerTab.mediaAndMinimap,
          label: '配图与微图',
        ),
      ],
      selected: _activeTab,
      onChanged: (tab) => setState(() => _activeTab = tab),
    );

    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Tooltip(
          message: '恢复默认排印',
          child: Opacity(
            opacity: isDefaults ? 0.40 : 1.0,
            child: TactilePress(
              enabled: !isDefaults,
              child: InkWell(
                key: const Key('aa_reset_defaults_button'),
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                onTap: isDefaults ? null : _resetVisualDefaults,
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: Icon(
                    FLucideIcons.rotateCcw,
                    size: 13,
                    color: tokens.inkSecondary,
                  ),
                ),
              ),
            ),
          ),
        ),
        if (widget.onOpenAppearanceSettings != null) ...<Widget>[
          const SizedBox(width: 2),
          TactilePress(
            child: InkWell(
              key: const Key('aa_full_settings_button'),
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              onTap: () {
                unawaited(HapticFeedback.selectionClick());
                widget.onOpenAppearanceSettings!(
                  _activeTab == _AaDrawerTab.typography
                      ? AppearanceSettingsTab.typographyPreview
                      : AppearanceSettingsTab.behaviorAndExtensions,
                );
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      isTightWidth ? '设置' : '完整设置',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.uiLabel.copyWith(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.accentPrimary,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      FLucideIcons.arrowUpRight,
                      size: 13,
                      color: tokens.accentPrimary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        if (widget.isDesktop && widget.onClose != null) ...<Widget>[
          const SizedBox(width: 2),
          Tooltip(
            message: '关闭 (Esc)',
            child: TactilePress(
              child: InkWell(
                key: const Key('aa_desktop_close_button'),
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                onTap: widget.onClose,
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: Icon(
                    FLucideIcons.x,
                    size: 14,
                    color: tokens.inkSecondary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );

    if (singleColumn) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          segment,
          const SizedBox(height: 6),
          Align(alignment: Alignment.centerRight, child: actions),
        ],
      );
    }

    return Row(
      children: <Widget>[
        Expanded(child: segment),
        const SizedBox(width: 4),
        actions,
      ],
    );
  }

  Widget _buildTypographyGrid(
    BuildContext context, {
    required AppSettings settings,
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required bool singleColumn,
  }) {
    final themeSlot = _AaThemeSwatchSlot(
      selected: settings.themePreference,
      onSelected: (pref) {
        unawaited(HapticFeedback.selectionClick());
        unawaited(
          ref
              .read(appSettingsProvider.notifier)
              .updateAppearance(themePreference: pref),
        );
      },
    );

    final serifCard = _AaSerifHeadingCard(
      enabled: settings.useSerifHeadings,
      onToggle: () {
        unawaited(HapticFeedback.selectionClick());
        unawaited(
          ref
              .read(appSettingsProvider.notifier)
              .updateAppearance(useSerifHeadings: !settings.useSerifHeadings),
        );
      },
    );

    final fontStepper = _AaFontSizeCapsule(
      fontSize: settings.bodyFontSize,
      onStep: (delta) {
        final next = (settings.bodyFontSize + delta).clamp(14.0, 19.0);
        final snapped = (next * 2).round() / 2.0;
        if (snapped != settings.bodyFontSize) {
          unawaited(HapticFeedback.selectionClick());
          unawaited(
            ref
                .read(appSettingsProvider.notifier)
                .updateAppearance(bodyFontSize: snapped),
          );
        }
      },
    );

    final rhythmStepper = _AaReadingRhythmCapsule(
      selected: settings.readingRhythm,
      onChanged: (next) {
        unawaited(HapticFeedback.selectionClick());
        unawaited(
          ref
              .read(appSettingsProvider.notifier)
              .updateAppearance(readingRhythm: next),
        );
      },
    );

    return _AaTwoByTwoGrid(
      singleColumn: singleColumn,
      topLeft: themeSlot,
      topRight: serifCard,
      bottomLeft: fontStepper,
      bottomRight: rhythmStepper,
    );
  }

  Widget _buildMediaAndMinimapGrid(
    BuildContext context, {
    required AppSettings settings,
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required bool singleColumn,
  }) {
    final minimapEnabled = settings.readerMinimapEnabled;
    final minimapMasterCard = _AaSwitchTile(
      tileKey: const Key('aa_minimap_enabled_tile'),
      switchKey: const ValueKey<String>('aa_minimap_enabled_switch'),
      title: '微图导航',
      subtitle: minimapEnabled ? '右缘宏书脊' : '已关闭',
      value: minimapEnabled,
      minHeight: 50,
      onChanged: (next) => ref
          .read(appSettingsProvider.notifier)
          .updateAppearance(readerMinimapEnabled: next),
    );

    final Widget minimapDetailCard;
    if (widget.isDesktop) {
      final isAlways =
          settings.readerMinimapDesktopMode == ReaderMinimapDesktopMode.always;
      minimapDetailCard = _AaModeBadgeTile(
        tileKey: const Key('aa_minimap_desktop_mode_tile'),
        title: '微图显隐',
        subtitle: isAlways ? '常驻显示' : '悬停唤出',
        badge: isAlways ? '常驻' : '悬停',
        enabled: minimapEnabled,
        active: minimapEnabled,
        minHeight: 50,
        onTap: () {
          unawaited(HapticFeedback.selectionClick());
          unawaited(
            ref
                .read(appSettingsProvider.notifier)
                .updateAppearance(
                  readerMinimapDesktopMode: isAlways
                      ? ReaderMinimapDesktopMode.hover
                      : ReaderMinimapDesktopMode.always,
                ),
          );
        },
      );
    } else {
      minimapDetailCard = _AaSwitchTile(
        tileKey: const Key('aa_minimap_dwell_prefetch_tile'),
        switchKey: const ValueKey<String>('aa_minimap_dwell_prefetch_switch'),
        title: '停顿预窥',
        subtitle: '左拉 0.5s 预窥',
        value: settings.readerMinimapDwellPrefetch,
        enabled: minimapEnabled,
        minHeight: 50,
        onChanged: (next) => ref
            .read(appSettingsProvider.notifier)
            .updateAppearance(readerMinimapDwellPrefetch: next),
      );
    }

    final dimDarkEnabled = tokens.isDark;
    final dimActive = dimDarkEnabled && settings.dimImagesInDarkMode;
    final dimImagesCard = _AaSwitchTile(
      tileKey: const Key('aa_dim_images_tile'),
      switchKey: const ValueKey<String>('aa_dim_images_switch'),
      title: '暗色降亮',
      subtitle: dimDarkEnabled ? '配图 82% 柔光' : '暗色主题生效',
      value: dimActive,
      enabled: dimDarkEnabled,
      minHeight: 44,
      onChanged: (next) => ref
          .read(appSettingsProvider.notifier)
          .updateAppearance(dimImagesInDarkMode: next),
    );

    final mergeImagesCard = _AaSwitchTile(
      tileKey: const Key('aa_merge_images_tile'),
      switchKey: const ValueKey<String>('aa_merge_images_switch'),
      title: '多图合并',
      subtitle: settings.mergeConsecutiveImages ? '接触印相拼版' : '单列原比例',
      value: settings.mergeConsecutiveImages,
      minHeight: 44,
      onChanged: (next) => ref
          .read(appSettingsProvider.notifier)
          .updateAppearance(mergeConsecutiveImages: next),
    );

    return _AaTwoByTwoGrid(
      singleColumn: singleColumn,
      topLeft: minimapMasterCard,
      topRight: minimapDetailCard,
      bottomLeft: dimImagesCard,
      bottomRight: mergeImagesCard,
    );
  }
}

class _AaTwoByTwoGrid extends StatelessWidget {
  const _AaTwoByTwoGrid({
    required this.singleColumn,
    required this.topLeft,
    required this.topRight,
    required this.bottomLeft,
    required this.bottomRight,
  });

  final bool singleColumn;
  final Widget topLeft;
  final Widget topRight;
  final Widget bottomLeft;
  final Widget bottomRight;

  @override
  Widget build(BuildContext context) {
    if (singleColumn) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          topLeft,
          const SizedBox(height: 7),
          topRight,
          const SizedBox(height: 7),
          bottomLeft,
          const SizedBox(height: 7),
          bottomRight,
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(child: topLeft),
              const SizedBox(width: 7),
              Expanded(child: topRight),
            ],
          ),
        ),
        const SizedBox(height: 7),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(child: bottomLeft),
              const SizedBox(width: 7),
              Expanded(child: bottomRight),
            ],
          ),
        ),
      ],
    );
  }
}

class _AaThemeSwatchSlot extends StatelessWidget {
  const _AaThemeSwatchSlot({required this.selected, required this.onSelected});

  final DejavuThemePreference selected;
  final ValueChanged<DejavuThemePreference> onSelected;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final items =
        <
          ({
            Key key,
            DejavuThemePreference pref,
            String shortLabel,
            String fullLabel,
            Color bg,
            Color accent,
          })
        >[
          (
            key: const Key('aa_theme_xuanPaper'),
            pref: DejavuThemePreference.xuanPaper,
            shortLabel: '素宣',
            fullLabel: '素宣',
            bg: DejavuThemeTokens.xuanPaper.bgCanvas,
            accent: DejavuThemeTokens.xuanPaper.accentPrimary,
          ),
          (
            key: const Key('aa_theme_songYan'),
            pref: DejavuThemePreference.songYan,
            shortLabel: '松烟',
            fullLabel: '松烟',
            bg: DejavuThemeTokens.songYan.bgCanvas,
            accent: DejavuThemeTokens.songYan.accentPrimary,
          ),
          (
            key: const Key('aa_theme_xuanQi'),
            pref: DejavuThemePreference.xuanQi,
            shortLabel: '玄漆',
            fullLabel: '玄漆',
            bg: DejavuThemeTokens.xuanQi.bgCanvas,
            accent: DejavuThemeTokens.xuanQi.accentPrimary,
          ),
          (
            key: const Key('aa_theme_system'),
            pref: DejavuThemePreference.system,
            shortLabel: '跟随',
            fullLabel: '跟随系统',
            bg: DejavuThemeTokens.xuanPaper.bgCanvas,
            accent: DejavuThemeTokens.xuanQi.bgCanvas,
          ),
        ];

    return Container(
      constraints: const BoxConstraints(minHeight: 50),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      decoration: BoxDecoration(
        color: tokens.bgCanvas,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          for (final item in items)
            Expanded(
              child: _AaLabeledThemeDot(
                key: item.key,
                shortLabel: item.shortLabel,
                fullLabel: item.fullLabel,
                bgColor: item.bg,
                accentColor: item.accent,
                selected: selected == item.pref,
                onTap: () => onSelected(item.pref),
              ),
            ),
        ],
      ),
    );
  }
}

class _AaLabeledThemeDot extends StatelessWidget {
  const _AaLabeledThemeDot({
    required this.shortLabel,
    required this.fullLabel,
    required this.bgColor,
    required this.accentColor,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String shortLabel;
  final String fullLabel;
  final Color bgColor;
  final Color accentColor;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return Tooltip(
      message: fullLabel,
      child: Semantics(
        button: true,
        selected: selected,
        label: '切换主题：$fullLabel',
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 1),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                IgnorePointer(
                  child: EditorialThemeSwatchDot(
                    tooltip: fullLabel,
                    bgColor: bgColor,
                    accentColor: accentColor,
                    selected: selected,
                    size: 22,
                    onTap: onTap,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  shortLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.uiLabel.copyWith(
                    fontSize: 9.5,
                    height: 1.15,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? tokens.accentPrimary : tokens.inkMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AaSerifHeadingCard extends StatelessWidget {
  const _AaSerifHeadingCard({required this.enabled, required this.onToggle});

  final bool enabled;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return Semantics(
      button: true,
      toggled: enabled,
      label: '衬线标题，${enabled ? '杂志报头风' : '现代无衬线'}',
      child: TactilePress(
        child: InkWell(
          key: const Key('aa_serif_headings_card'),
          onTap: onToggle,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          child: AnimatedContainer(
            duration: DejavuMotion.micro(context),
            curve: DejavuMotion.microCurve,
            constraints: const BoxConstraints(minHeight: 50),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: enabled ? tokens.accentPrimarySoft : tokens.bgCanvas,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(
                color: enabled
                    ? tokens.accentPrimaryBorder
                    : tokens.borderSubtle,
              ),
            ),
            child: Row(
              children: <Widget>[
                Text(
                  'Aa',
                  key: const Key('aa_serif_specimen_glyph'),
                  style: TextStyle(
                    fontFamily: enabled ? DejavuFonts.serif : DejavuFonts.sans,
                    fontFamilyFallback: enabled
                        ? DejavuFonts.serifFallback
                        : DejavuFonts.sansFallback,
                    fontSize: 18,
                    height: 1.0,
                    fontWeight: FontWeight.w700,
                    color: enabled ? tokens.accentPrimary : tokens.inkSecondary,
                  ),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        '衬线标题',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.uiLabel.copyWith(
                          fontSize: 11.5,
                          height: 1.2,
                          fontWeight: FontWeight.w600,
                          color: enabled
                              ? tokens.accentPrimary
                              : tokens.inkPrimary,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        enabled ? '杂志报头风' : '现代无衬线',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.uiLabel.copyWith(
                          fontSize: 9.5,
                          height: 1.15,
                          fontWeight: FontWeight.w400,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 2),
                IgnorePointer(
                  child: SizedBox(
                    width: 34,
                    height: 20,
                    child: FittedBox(
                      fit: BoxFit.contain,
                      alignment: Alignment.centerRight,
                      child: EditorialSwitch(
                        key: const ValueKey<String>('aa_serif_headings_switch'),
                        value: enabled,
                        activeColor: tokens.accentPrimary,
                        onChanged: (_) => onToggle(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AaFontSizeCapsule extends StatelessWidget {
  const _AaFontSizeCapsule({required this.fontSize, required this.onStep});

  final double fontSize;
  final ValueChanged<double> onStep;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final canDec = fontSize > 14.0;
    final canInc = fontSize < 19.0;

    return Container(
      constraints: const BoxConstraints(minHeight: 44),
      decoration: BoxDecoration(
        color: tokens.bgCanvas,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm - 1),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _CapsuleStepButton(
                key: const Key('aa_font_dec_button'),
                tooltip: '减小字号',
                enabled: canDec,
                onTap: () => onStep(-0.5),
                child: Text(
                  'A-',
                  style: type.uiLabel.copyWith(
                    fontFamily: DejavuFonts.serif,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
              VerticalDivider(
                width: 1,
                thickness: 1,
                color: tokens.borderSubtle,
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 6,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        '${fontSize.toStringAsFixed(1)}px',
                        key: const Key('aa_font_size_readout'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.metaMono.copyWith(
                          fontSize: 11.5,
                          height: 1.15,
                          fontWeight: FontWeight.w700,
                          color: tokens.accentPrimary,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        '正文字号',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.uiLabel.copyWith(
                          fontSize: 9.5,
                          height: 1.15,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              VerticalDivider(
                width: 1,
                thickness: 1,
                color: tokens.borderSubtle,
              ),
              _CapsuleStepButton(
                key: const Key('aa_font_inc_button'),
                tooltip: '增大字号',
                enabled: canInc,
                onTap: () => onStep(0.5),
                child: Text(
                  'A+',
                  style: type.uiLabel.copyWith(
                    fontFamily: DejavuFonts.serif,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AaReadingRhythmCapsule extends StatelessWidget {
  const _AaReadingRhythmCapsule({
    required this.selected,
    required this.onChanged,
  });

  final DejavuReadingRhythm selected;
  final ValueChanged<DejavuReadingRhythm> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    const levels = DejavuReadingRhythm.values;
    final index = selected.index;
    final last = levels.length - 1;
    final canTighten = index > 0;
    final canLoosen = index < last;

    String announce(int i) =>
        '第 ${i + 1} 档，共 ${levels.length} 档，${levels[i].label}，${levels[i].bodyHeight.toStringAsFixed(2)}× 行距';

    return Semantics(
      label: '排版节奏',
      value: announce(index),
      onDecrease: canTighten ? () => onChanged(levels[index - 1]) : null,
      decreasedValue: canTighten ? announce(index - 1) : null,
      onIncrease: canLoosen ? () => onChanged(levels[index + 1]) : null,
      increasedValue: canLoosen ? announce(index + 1) : null,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        decoration: BoxDecoration(
          color: tokens.bgCanvas,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          border: Border.all(color: tokens.borderSubtle),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm - 1),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _CapsuleStepButton(
                  key: const Key('aa_rhythm_tighten_button'),
                  tooltip: '收紧排版',
                  semanticsLabel: '收紧排版',
                  enabled: canTighten,
                  onTap: () => onChanged(levels[index - 1]),
                  child: Icon(
                    FLucideIcons.foldVertical,
                    size: 14,
                    color: tokens.inkPrimary,
                  ),
                ),
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: tokens.borderSubtle,
                ),
                Expanded(
                  child: Stack(
                    children: <Widget>[
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(4, 5, 4, 8),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                selected.label,
                                key: const Key('aa_rhythm_label'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.uiLabel.copyWith(
                                  fontSize: 11.5,
                                  height: 1.15,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.accentPrimary,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                '${selected.bodyHeight.toStringAsFixed(2)}× 行距',
                                key: const Key('aa_rhythm_height_readout'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.metaMono.copyWith(
                                  fontSize: 9.5,
                                  height: 1.15,
                                  color: tokens.inkMuted,
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Positioned(
                        left: 5,
                        right: 5,
                        bottom: 3,
                        height: 2,
                        child: Row(
                          key: const Key('aa_rhythm_micro_ticks'),
                          children: <Widget>[
                            for (var i = 0; i < levels.length; i++) ...<Widget>[
                              if (i > 0) const SizedBox(width: 1.5),
                              Expanded(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: i == index
                                        ? tokens.accentPrimary
                                        : i < index
                                        ? tokens.accentPrimary.withValues(
                                            alpha: 0.50,
                                          )
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(1),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: tokens.borderSubtle,
                ),
                _CapsuleStepButton(
                  key: const Key('aa_rhythm_loosen_button'),
                  tooltip: '放宽排版',
                  semanticsLabel: '放宽排版',
                  enabled: canLoosen,
                  onTap: () => onChanged(levels[index + 1]),
                  child: Icon(
                    FLucideIcons.unfoldVertical,
                    size: 14,
                    color: tokens.inkPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CapsuleStepButton extends StatelessWidget {
  const _CapsuleStepButton({
    required this.tooltip,
    required this.enabled,
    required this.onTap,
    required this.child,
    this.semanticsLabel,
    super.key,
  });

  final String tooltip;
  final String? semanticsLabel;
  final bool enabled;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: semanticsLabel ?? tooltip,
        child: TactilePress(
          enabled: enabled,
          child: Opacity(
            opacity: enabled ? 1.0 : 0.32,
            child: InkWell(
              onTap: enabled ? onTap : null,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 34),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Center(child: child),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AaSwitchTile extends StatelessWidget {
  const _AaSwitchTile({
    required this.tileKey,
    required this.switchKey,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    required this.minHeight,
    this.enabled = true,
  });

  final Key tileKey;
  final Key switchKey;
  final String title;
  final String subtitle;
  final bool value;
  final bool enabled;
  final double minHeight;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final active = enabled && value;

    return Semantics(
      toggled: value,
      enabled: enabled,
      label: '$title，$subtitle',
      child: Opacity(
        opacity: enabled ? 1.0 : 0.42,
        child: IgnorePointer(
          ignoring: !enabled,
          child: TactilePress(
            enabled: enabled,
            child: InkWell(
              key: tileKey,
              onTap: () {
                unawaited(HapticFeedback.selectionClick());
                onChanged(!value);
              },
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              child: AnimatedContainer(
                duration: DejavuMotion.micro(context),
                curve: DejavuMotion.microCurve,
                constraints: BoxConstraints(minHeight: minHeight),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(
                  color: active ? tokens.accentPrimarySoft : tokens.bgCanvas,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  border: Border.all(
                    color: active
                        ? tokens.accentPrimaryBorder
                        : tokens.borderSubtle,
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type.uiLabel.copyWith(
                              fontSize: 11.5,
                              height: 1.2,
                              fontWeight: FontWeight.w600,
                              color: active
                                  ? tokens.accentPrimary
                                  : tokens.inkPrimary,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type.uiLabel.copyWith(
                              fontSize: 9.5,
                              height: 1.15,
                              color: tokens.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 2),
                    IgnorePointer(
                      child: SizedBox(
                        width: 34,
                        height: 20,
                        child: FittedBox(
                          fit: BoxFit.contain,
                          alignment: Alignment.centerRight,
                          child: EditorialSwitch(
                            key: switchKey,
                            value: value,
                            activeColor: tokens.accentPrimary,
                            onChanged: enabled ? onChanged : null,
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
      ),
    );
  }
}

class _AaModeBadgeTile extends StatelessWidget {
  const _AaModeBadgeTile({
    required this.tileKey,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.enabled,
    required this.active,
    required this.minHeight,
    required this.onTap,
  });

  final Key tileKey;
  final String title;
  final String subtitle;
  final String badge;
  final bool enabled;
  final bool active;
  final double minHeight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return Semantics(
      button: true,
      enabled: enabled,
      label: '$title，$subtitle',
      child: Opacity(
        opacity: enabled ? 1.0 : 0.42,
        child: IgnorePointer(
          ignoring: !enabled,
          child: TactilePress(
            enabled: enabled,
            child: InkWell(
              key: tileKey,
              onTap: onTap,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              child: AnimatedContainer(
                duration: DejavuMotion.micro(context),
                curve: DejavuMotion.microCurve,
                constraints: BoxConstraints(minHeight: minHeight),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(
                  color: active ? tokens.accentPrimarySoft : tokens.bgCanvas,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  border: Border.all(
                    color: active
                        ? tokens.accentPrimaryBorder
                        : tokens.borderSubtle,
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type.uiLabel.copyWith(
                              fontSize: 11.5,
                              height: 1.2,
                              fontWeight: FontWeight.w600,
                              color: active
                                  ? tokens.accentPrimary
                                  : tokens.inkPrimary,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type.uiLabel.copyWith(
                              fontSize: 9.5,
                              height: 1.15,
                              color: tokens.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.bgSurface,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rXs,
                        ),
                        border: Border.all(color: tokens.accentPrimaryBorder),
                      ),
                      child: Text(
                        badge,
                        key: const Key('aa_minimap_desktop_mode_badge'),
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: tokens.accentPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Precision Haptic Page/Floor Scrubber sheet with custom hairline ruler ticks,
/// live tabular mono readout, haptic tick per page step, and 1-tap 首楼/末页 pills.
Future<void> showHapticPageScrubberSheet(
  BuildContext context, {
  required int currentPage,
  required int totalPages,
  required String? Function(int page) floorRange,
  required ValueChanged<int> onJumpToPage,
  required VoidCallback onJumpToLastPage,
}) {
  var selectedPage = currentPage.clamp(1, totalPages);

  return showEditorialAdaptiveSheet<void>(
    context: context,
    desktopMaxWidth: 420,
    builder: (ctx, isDialog) => StatefulBuilder(
      builder: (context, setModalState) {
        final tokens = DejavuThemeTokens.of(context);
        final type = DejavuTypography.of(context);
        final range = floorRange(selectedPage);
        final fraction = totalPages <= 1
            ? 0.0
            : (selectedPage - 1) / (totalPages - 1);

        return SingleChildScrollView(
          child: EditorialSheetContainer(
            isDialog: isDialog,
            title: '快速跳页',
            subtitle: '拖动刻度标尺定位目标页码',
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.bgCanvas,
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
                    border: Border.all(color: tokens.borderSubtle),
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '第 $selectedPage / $totalPages 页',
                              style: type.sectionHeading.copyWith(
                                fontSize: 20,
                                fontFamily: DejavuFonts.mono,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                                color: tokens.accentPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              range ?? '楼层范围待加载',
                              style: type.metaMono.copyWith(
                                color: tokens.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${(fraction * 100).round()}%',
                        style: type.metaMono.copyWith(
                          fontSize: 13,
                          color: tokens.inkSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                EditorialRulerSlider(
                  value: fraction,
                  steps: (totalPages - 1).clamp(1, 36),
                  onChanged: (nextFraction) {
                    final nextPage = (1 + nextFraction * (totalPages - 1))
                        .round()
                        .clamp(1, totalPages);
                    if (nextPage != selectedPage) {
                      unawaited(HapticFeedback.selectionClick());
                      setModalState(() => selectedPage = nextPage);
                    }
                  },
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  children: <Widget>[
                    EditorialButton(
                      label: '首楼 1#',
                      icon: FLucideIcons.arrowUpToLine,
                      compact: true,
                      variant: EditorialButtonVariant.subtle,
                      onPressed: () {
                        Navigator.pop(ctx);
                        onJumpToPage(1);
                      },
                    ),
                    EditorialButton(
                      label: '末页',
                      icon: FLucideIcons.arrowDownToLine,
                      compact: true,
                      variant: EditorialButtonVariant.subtle,
                      onPressed: () {
                        Navigator.pop(ctx);
                        onJumpToLastPage();
                      },
                    ),
                    EditorialButton(
                      label: '跳至第 $selectedPage 页',
                      compact: true,
                      onPressed: () {
                        Navigator.pop(ctx);
                        onJumpToPage(selectedPage);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Shared minimap navigation settings controls used by `AppearanceSettingsPanel`.
class ReaderMinimapSettingsSection extends ConsumerWidget {
  const ReaderMinimapSettingsSection({
    required this.keyPrefix,
    super.key,
    this.compact = false,
  });

  final String keyPrefix;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final settings = ref.watch(appSettingsProvider);
    final enabled = settings.readerMinimapEnabled;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        MergeSemantics(
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('启用微图滚动导航', style: type.uiLabel),
                    const SizedBox(height: 3),
                    Text(
                      '右缘宏书脊与左拉精细放大镜，关闭后仍可点击顶栏页码跳页',
                      style: type.metaMono.copyWith(
                        fontSize: compact ? 11 : 11.5,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              EditorialSwitch(
                key: ValueKey<String>('${keyPrefix}_enabled_switch'),
                value: enabled,
                activeColor: tokens.accentPrimary,
                onChanged: (value) => ref
                    .read(appSettingsProvider.notifier)
                    .updateAppearance(readerMinimapEnabled: value),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Opacity(
          opacity: enabled ? 1.0 : 0.48,
          child: IgnorePointer(
            ignoring: !enabled,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  '桌面端显示方式',
                  style: type.uiLabel.copyWith(
                    fontSize: compact ? 12.5 : 13,
                    color: tokens.inkSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                EditorialSegmentedControl<ReaderMinimapDesktopMode>(
                  key: ValueKey<String>('${keyPrefix}_desktop_mode'),
                  maxLabelLines: 2,
                  segments: const <EditorialSegment<ReaderMinimapDesktopMode>>[
                    EditorialSegment<ReaderMinimapDesktopMode>(
                      value: ReaderMinimapDesktopMode.always,
                      label: '常驻显示',
                    ),
                    EditorialSegment<ReaderMinimapDesktopMode>(
                      value: ReaderMinimapDesktopMode.hover,
                      label: '默认隐藏 · 悬停唤出',
                    ),
                  ],
                  selected: settings.readerMinimapDesktopMode,
                  onChanged: (mode) => ref
                      .read(appSettingsProvider.notifier)
                      .updateAppearance(readerMinimapDesktopMode: mode),
                ),
                const SizedBox(height: 12),
                MergeSemantics(
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text('慢速停顿 0.5s 自动预窥未缓存页', style: type.uiLabel),
                            const SizedBox(height: 3),
                            Text(
                              '左拉放大镜停留在未缓存页半秒自动拉取该页，滑离或松手即取消',
                              style: type.metaMono.copyWith(
                                fontSize: compact ? 11 : 11.5,
                                color: tokens.inkSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      EditorialSwitch(
                        key: ValueKey<String>(
                          '${keyPrefix}_dwell_prefetch_switch',
                        ),
                        value: settings.readerMinimapDwellPrefetch,
                        activeColor: tokens.accentPrimary,
                        onChanged: (value) => ref
                            .read(appSettingsProvider.notifier)
                            .updateAppearance(
                              readerMinimapDwellPrefetch: value,
                            ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
