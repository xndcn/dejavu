import 'dart:async';
import 'dart:math' as math;

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/board_visibility_sheet.dart';
import '../../core/network_policy_monitor.dart';
import '../../core/providers.dart';
import '../../core/settings_state.dart';
import '../reader/reader_sheets.dart' show ReaderMinimapSettingsSection;

enum _TypographyDrawerTab { theme, fontAndRhythm, mediaLayout }

/// Mode 3 Editorial Typography Studio & Reading Behavior panel.
///
/// Top-level segmented control separates:
/// 1. `排印与实时预览`: full-canvas realistic 4D4Y specimen + docked 3-tab drawer
///    covering the exact 6 visual typography settings.
/// 2. `行为、微图与扩展`: resume reading, minimap navigation, auto full image,
///    and Buy & Sell trade extension.
class TypographyAndBehaviorPanel extends ConsumerStatefulWidget {
  const TypographyAndBehaviorPanel({
    super.key,
    this.fillViewport = false,
    this.initialTab,
  });

  /// When true (e.g. inside mobile subpage or bounded desktop detail column),
  /// the Mode 3 preview canvas expands above a permanently docked bottom drawer.
  /// When false (e.g. inside an unbounded `SingleChildScrollView`), the preview
  /// uses a generous bounded height above the docked drawer so it never overflows.
  final bool fillViewport;
  final AppearanceSettingsTab? initialTab;

  @override
  ConsumerState<TypographyAndBehaviorPanel> createState() =>
      _TypographyAndBehaviorPanelState();
}

class _TypographyAndBehaviorPanelState
    extends ConsumerState<TypographyAndBehaviorPanel> {
  _TypographyDrawerTab _drawerTab = _TypographyDrawerTab.theme;
  bool _drawerCollapsed = false;
  final ScrollController _canvasScroll = ScrollController();
  final GlobalKey _galleryAnchorKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    final initial = widget.initialTab;
    if (initial != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(appearanceSettingsTabProvider.notifier).set(initial);
        }
      });
    }
  }

  @override
  void dispose() {
    _canvasScroll.dispose();
    super.dispose();
  }

  void _ensureGalleryVisible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _galleryAnchorKey.currentContext;
      if (ctx != null) {
        unawaited(
          Scrollable.ensureVisible(
            ctx,
            alignment: 0.3,
            duration: DejavuMotion.standard(context),
            curve: DejavuMotion.standardCurve,
          ),
        );
      }
    });
  }

  void _resetTypographyDefaults() {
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
    final activeTab = ref.watch(appearanceSettingsTabProvider);
    final tokens = DejavuThemeTokens.of(context);

    final topSegment = Padding(
      padding: widget.fillViewport
          ? const EdgeInsets.fromLTRB(16, 8, 16, 10)
          : const EdgeInsets.only(bottom: 14),
      child: EditorialSegmentedControl<AppearanceSettingsTab>(
        key: const Key('appearance_subtab_control'),
        maxLabelLines: 2,
        segments: const <EditorialSegment<AppearanceSettingsTab>>[
          EditorialSegment(
            value: AppearanceSettingsTab.typographyPreview,
            label: '排印与实时预览',
          ),
          EditorialSegment(
            value: AppearanceSettingsTab.behaviorAndExtensions,
            label: '行为、微图与扩展',
          ),
        ],
        selected: activeTab,
        onChanged: (tab) =>
            ref.read(appearanceSettingsTabProvider.notifier).set(tab),
      ),
    );

    if (activeTab == AppearanceSettingsTab.behaviorAndExtensions) {
      final behaviorBody = _BehaviorAndExtensionsBody(
        padding: widget.fillViewport
            ? const EdgeInsets.fromLTRB(16, 4, 16, 40)
            : EdgeInsets.zero,
      );
      if (widget.fillViewport) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            topSegment,
            Expanded(child: SingleChildScrollView(child: behaviorBody)),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[topSegment, behaviorBody],
      );
    }

    final profile = DejavuLayoutProfile.of(context);

    Widget buildStudioBody({
      required bool sideBySide,
      required bool bounded,
      double availableWidth = 600,
      double availableHeight = 600,
    }) {
      final specimenCanvas = _LiveTypographyCanvas(
        scrollController: _canvasScroll,
        galleryAnchorKey: _galleryAnchorKey,
        boundedScroll: bounded || sideBySide,
      );
      final dockedDrawer = _DockedTypographyDrawer(
        selectedTab: _drawerTab,
        collapsed: sideBySide ? false : _drawerCollapsed,
        sideBySide: sideBySide,
        onSelectTab: (tab) {
          setState(() {
            _drawerTab = tab;
            _drawerCollapsed = false;
          });
          if (tab == _TypographyDrawerTab.mediaLayout) {
            _ensureGalleryVisible();
          }
        },
        onToggleCollapsed: () {
          unawaited(HapticFeedback.selectionClick());
          setState(() => _drawerCollapsed = !_drawerCollapsed);
        },
        onResetDefaults: _resetTypographyDefaults,
        onMediaSettingChanged: _ensureGalleryVisible,
      );
      if (sideBySide) {
        final previewFlex = availableWidth < 540 ? 52 : 57;
        final controlsFlex = 100 - previewFlex;
        return Row(
          key: const Key('typography_side_by_side_studio'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              flex: previewFlex,
              child: KeyedSubtree(
                key: const Key('typography_preview_pane'),
                child: specimenCanvas,
              ),
            ),
            VerticalDivider(width: 1, thickness: 1, color: tokens.borderSubtle),
            Expanded(
              flex: controlsFlex,
              child: SingleChildScrollView(child: dockedDrawer),
            ),
          ],
        );
      }
      if (bounded) {
        final drawerWidget = availableHeight < 420
            ? ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: math.max(120.0, availableHeight * 0.56),
                ),
                child: SingleChildScrollView(child: dockedDrawer),
              )
            : dockedDrawer;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: KeyedSubtree(
                key: const Key('typography_preview_pane'),
                child: specimenCanvas,
              ),
            ),
            drawerWidget,
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          KeyedSubtree(
            key: const Key('typography_preview_pane'),
            child: specimenCanvas,
          ),
          dockedDrawer,
        ],
      );
    }

    if (widget.fillViewport) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final sideBySide =
              profile.isShortViewport && constraints.maxWidth >= 460;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (sideBySide)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                  child: EditorialSegmentedControl<AppearanceSettingsTab>(
                    key: const Key('appearance_subtab_control'),
                    maxLabelLines: 2,
                    segments: const <EditorialSegment<AppearanceSettingsTab>>[
                      EditorialSegment(
                        value: AppearanceSettingsTab.typographyPreview,
                        label: '排印与实时预览',
                      ),
                      EditorialSegment(
                        value: AppearanceSettingsTab.behaviorAndExtensions,
                        label: '行为、微图与扩展',
                      ),
                    ],
                    selected: activeTab,
                    onChanged: (tab) => ref
                        .read(appearanceSettingsTabProvider.notifier)
                        .set(tab),
                  ),
                )
              else
                topSegment,
              Expanded(
                child: Container(
                  margin: EdgeInsets.fromLTRB(12, 0, 12, sideBySide ? 8 : 0),
                  decoration: BoxDecoration(
                    color: tokens.bgCanvas,
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
                    border: Border.all(color: tokens.borderSubtle),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
                    child: buildStudioBody(
                      sideBySide: sideBySide,
                      bounded: true,
                      availableWidth: constraints.maxWidth,
                      availableHeight: constraints.maxHeight,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
    }

    // Embedded inside a parent SingleChildScrollView (e.g. unit tests or scroll panes)
    return LayoutBuilder(
      builder: (context, constraints) {
        final sideBySide =
            profile.isShortViewport && constraints.maxWidth >= 460;
        final sideHeight = (MediaQuery.sizeOf(context).height - 110).clamp(
          240.0,
          420.0,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            topSegment,
            Container(
              height: sideBySide ? sideHeight : null,
              decoration: BoxDecoration(
                color: tokens.bgCanvas,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
                border: Border.all(color: tokens.borderSubtle),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
                child: buildStudioBody(
                  sideBySide: sideBySide,
                  bounded: sideBySide,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _LiveTypographyCanvas extends ConsumerWidget {
  const _LiveTypographyCanvas({
    required this.scrollController,
    required this.galleryAnchorKey,
    required this.boundedScroll,
  });

  final ScrollController scrollController;
  final GlobalKey galleryAnchorKey;
  final bool boundedScroll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final settings = ref.watch(appSettingsProvider);
    final dimImages = tokens.isDark && settings.dimImagesInDarkMode;
    final merged = settings.mergeConsecutiveImages;

    final body = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: DejavuThemeTokens.maxReadingWidth,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Top masthead kicker + live numeric telemetry
              Wrap(
                spacing: 8,
                runSpacing: 4,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text(
                    'DISCOVERY · 实时排印画布',
                    style: type.microCaps.copyWith(
                      fontSize: 10,
                      color: tokens.accentPrimary,
                    ),
                  ),
                  Text(
                    '${settings.bodyFontSize.toStringAsFixed(1)}px · 行高 ${settings.readingRhythm.bodyHeight.toStringAsFixed(2)}',
                    key: const Key('typography_live_readout'),
                    style: type.metaMono.copyWith(
                      fontSize: 11,
                      color: tokens.inkMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // Hero title responding live to useSerifHeadings + bodyFontSize ratio
              Text(
                '克制的字距与留白，让长帖拥有精装书的呼吸感',
                key: const Key('typography_specimen_title'),
                style: type.threadHeroTitle.copyWith(
                  fontSize: (20 + (settings.bodyFontSize - 15.5) * 0.8).clamp(
                    18.0,
                    24.0,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              // Floor author bar
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.accentPrimarySoft,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rXs,
                      ),
                      border: Border.all(color: tokens.accentPrimaryBorder),
                    ),
                    child: Text(
                      '楼主',
                      style: type.metaMono.copyWith(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: tokens.accentPrimary,
                      ),
                    ),
                  ),
                  Text(
                    '林间听雨',
                    style: type.uiLabel.copyWith(
                      fontSize: 12.5,
                      color: tokens.inkSecondary,
                    ),
                  ),
                  Text(
                    '#1 楼 · 12 分钟前',
                    style: type.metaMono.copyWith(
                      fontSize: 11,
                      color: tokens.inkMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Divider(height: 1, color: tokens.borderSubtle),
              SizedBox(height: type.blockSpacing),
              // Paragraph 1
              Text(
                '窗边的光落在书页上。我把这张色卡夹在页间，给朋友留了个记号，顺手拍下几张书桌与旧镜头的小样。',
                key: const Key('typography_specimen_p1'),
                style: type.readingBody,
              ),
              SizedBox(height: type.blockSpacing),
              // Consecutive 3-image specimen group responding live to merge & dark dim
              Column(
                key: galleryAnchorKey,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      Text(
                        merged ? '连续附图 3 张 · 拼版合并模式' : '连续附图 3 张 · 单列展开模式',
                        key: const Key('typography_gallery_mode_label'),
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          color: tokens.inkSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        dimImages ? '暗色柔光 82%' : '原色呈现',
                        key: const Key('typography_gallery_dim_label'),
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          color: dimImages
                              ? tokens.accentPrimary
                              : tokens.inkMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  _SpecimenMediaGroup(merged: merged, dimImages: dimImages),
                ],
              ),
              SizedBox(height: type.blockSpacing),
              // Quote block specimen
              Container(
                padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
                decoration: BoxDecoration(
                  color: tokens.bgSubtle,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  border: Border(
                    left: BorderSide(color: tokens.accentPrimary, width: 2.5),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '引用 · 素宣纸面与行间节律',
                      style: type.metaMono.copyWith(
                        fontSize: 10.5,
                        color: tokens.inkMuted,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '好的数字排印应当退居文字之后，让你忘记工具本身，只听见坛友的娓娓道来。',
                      style: type.quoteBody,
                    ),
                  ],
                ),
              ),
              SizedBox(height: type.blockSpacing),
              // Paragraph 2
              Text(
                '隔了几天再翻开，色卡还在原处。页边多了一行铅笔字，是朋友接着写下的回答。',
                key: const Key('typography_specimen_p2'),
                style: type.readingBody,
              ),
            ],
          ),
        ),
      ),
    );

    if (boundedScroll) {
      return SingleChildScrollView(controller: scrollController, child: body);
    }
    return body;
  }
}

class _SpecimenMediaGroup extends StatelessWidget {
  const _SpecimenMediaGroup({required this.merged, required this.dimImages});

  final bool merged;
  final bool dimImages;

  Widget _applyDim(Widget child) {
    if (!dimImages) return child;
    return ColorFiltered(
      colorFilter: DejavuThemeTokens.darkPhotoFilter,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : DejavuMotion.standard(context);

    final primaryPhoto = _applyDim(
      Image.asset(
        'assets/images/print_sample.png',
        semanticLabel: '白纸上的五色色样',
        fit: BoxFit.cover,
      ),
    );
    final vectorPhotoA = _applyDim(
      CustomPaint(
        painter: _EditorialSpecimenArtPainter(variant: 0, tokens: tokens),
        child: const SizedBox.expand(),
      ),
    );
    final vectorPhotoB = _applyDim(
      CustomPaint(
        painter: _EditorialSpecimenArtPainter(variant: 1, tokens: tokens),
        child: const SizedBox.expand(),
      ),
    );

    return AnimatedSize(
      duration: duration,
      curve: DejavuMotion.standardCurve,
      alignment: Alignment.topCenter,
      child: merged
          ? Container(
              key: const Key('specimen_gallery_merged'),
              decoration: BoxDecoration(
                color: tokens.bgCanvas,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                border: Border.all(color: tokens.borderSubtle),
              ),
              clipBehavior: Clip.antiAlias,
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(flex: 11, child: primaryPhoto),
                    SizedBox(
                      width: 3,
                      child: ColoredBox(color: tokens.bgCanvas),
                    ),
                    Expanded(
                      flex: 7,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Expanded(child: vectorPhotoA),
                          SizedBox(
                            height: 3,
                            child: ColoredBox(color: tokens.bgCanvas),
                          ),
                          Expanded(child: vectorPhotoB),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            )
          : Column(
              key: const Key('specimen_gallery_single_column'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _SingleColumnSpecimenTile(
                  aspectRatio: 860 / 440,
                  child: primaryPhoto,
                ),
                const SizedBox(height: 8),
                _SingleColumnSpecimenTile(
                  aspectRatio: 16 / 9,
                  child: vectorPhotoA,
                ),
                const SizedBox(height: 8),
                _SingleColumnSpecimenTile(
                  aspectRatio: 16 / 9,
                  child: vectorPhotoB,
                ),
              ],
            ),
    );
  }
}

class _SingleColumnSpecimenTile extends StatelessWidget {
  const _SingleColumnSpecimenTile({
    required this.aspectRatio,
    required this.child,
  });

  final double aspectRatio;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: tokens.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: AspectRatio(aspectRatio: aspectRatio, child: child),
    );
  }
}

/// Pure vector offline architectural print specimens for Mode 3 multi-image preview.
class _EditorialSpecimenArtPainter extends CustomPainter {
  const _EditorialSpecimenArtPainter({
    required this.variant,
    required this.tokens,
  });

  final int variant;
  final DejavuThemeTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    // Always draw crisp paper-bright specimens so darkPhotoFilter (82%) visibly softens them.
    const lightPaper = DejavuThemeTokens.xuanPaper;
    final bg = Paint()
      ..color = variant == 0 ? lightPaper.bgSurface : lightPaper.bgCanvas;
    canvas.drawRect(Offset.zero & size, bg);

    final rule = Paint()
      ..color = lightPaper.borderStrong.withValues(alpha: 0.65)
      ..strokeWidth = 1;
    final accent = Paint()
      ..color = variant == 0
          ? lightPaper.accentPrimary.withValues(alpha: 0.85)
          : lightPaper.accentAi.withValues(alpha: 0.82);
    final secondary = Paint()
      ..color = variant == 0
          ? lightPaper.semanticPositive.withValues(alpha: 0.72)
          : lightPaper.semanticWarning.withValues(alpha: 0.78);

    if (variant == 0) {
      // Architectural broadsheet grid + vermilion seal circle
      canvas.drawLine(
        Offset(size.width * 0.14, size.height * 0.24),
        Offset(size.width * 0.86, size.height * 0.24),
        rule,
      );
      canvas.drawLine(
        Offset(size.width * 0.14, size.height * 0.76),
        Offset(size.width * 0.86, size.height * 0.76),
        rule,
      );
      canvas.drawCircle(
        Offset(size.width * 0.34, size.height * 0.50),
        size.shortestSide * 0.20,
        accent,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            size.width * 0.54,
            size.height * 0.34,
            size.width * 0.30,
            size.height * 0.32,
          ),
          const Radius.circular(4),
        ),
        secondary,
      );
    } else {
      // Mountain & ink wash geometry
      final path = Path()
        ..moveTo(0, size.height)
        ..lineTo(size.width * 0.34, size.height * 0.36)
        ..lineTo(size.width * 0.66, size.height * 0.72)
        ..lineTo(size.width * 0.82, size.height * 0.48)
        ..lineTo(size.width, size.height * 0.78)
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(path, accent);
      canvas.drawCircle(
        Offset(size.width * 0.76, size.height * 0.26),
        size.shortestSide * 0.12,
        secondary,
      );
      canvas.drawRect(
        Rect.fromLTWH(
          size.width * 0.08,
          size.height * 0.10,
          size.width * 0.84,
          size.height * 0.80,
        ),
        rule..style = PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_EditorialSpecimenArtPainter oldDelegate) =>
      oldDelegate.variant != variant || oldDelegate.tokens != tokens;
}

class _DockedTypographyDrawer extends ConsumerWidget {
  const _DockedTypographyDrawer({
    required this.selectedTab,
    required this.collapsed,
    required this.onSelectTab,
    required this.onToggleCollapsed,
    required this.onResetDefaults,
    required this.onMediaSettingChanged,
    this.sideBySide = false,
  });

  final _TypographyDrawerTab selectedTab;
  final bool collapsed;
  final bool sideBySide;
  final ValueChanged<_TypographyDrawerTab> onSelectTab;
  final VoidCallback onToggleCollapsed;
  final VoidCallback onResetDefaults;
  final VoidCallback onMediaSettingChanged;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final settings = ref.watch(appSettingsProvider);
    final dimImages = tokens.isDark && settings.dimImagesInDarkMode;

    return Container(
      key: const Key('typography_docked_drawer'),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: sideBySide
            ? null
            : Border(top: BorderSide(color: tokens.borderStrong)),
        boxShadow: (tokens.isDark || sideBySide)
            ? null
            : <BoxShadow>[
                BoxShadow(
                  color: tokens.floatingShadowColor,
                  blurRadius: 12,
                  offset: const Offset(0, -3),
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
          SafeArea(
            top: false,
            child: Padding(
              padding: sideBySide
                  ? const EdgeInsets.fromLTRB(12, 8, 12, 12)
                  : const EdgeInsets.fromLTRB(16, 8, 16, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  // Top grab handle + compact collapse / reset bar
                  Row(
                    children: <Widget>[
                      if (!sideBySide)
                        InkWell(
                          key: const Key('typography_drawer_toggle'),
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rSm,
                          ),
                          onTap: onToggleCollapsed,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 4,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Container(
                                  width: 22,
                                  height: 3,
                                  decoration: BoxDecoration(
                                    color: tokens.borderStrong,
                                    borderRadius: BorderRadius.circular(
                                      DejavuThemeTokens.rPill,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  collapsed ? '展开调参' : '收起',
                                  style: type.metaMono.copyWith(
                                    fontSize: 10.5,
                                    color: tokens.inkMuted,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Icon(
                                  collapsed
                                      ? FLucideIcons.chevronUp
                                      : FLucideIcons.chevronDown,
                                  size: 13,
                                  color: tokens.inkMuted,
                                ),
                              ],
                            ),
                          ),
                        )
                      else
                        Text(
                          '排印参数',
                          style: type.microCaps.copyWith(
                            fontSize: 10,
                            color: tokens.inkMuted,
                          ),
                        ),
                      const Spacer(),
                      InkWell(
                        key: const Key('typography_reset_defaults'),
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rSm,
                        ),
                        onTap: onResetDefaults,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                FLucideIcons.rotateCcw,
                                size: 12,
                                color: tokens.inkMuted,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '恢复默认',
                                style: type.metaMono.copyWith(
                                  fontSize: 10.5,
                                  color: tokens.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  // 3-tab segmented selector
                  EditorialSegmentedControl<_TypographyDrawerTab>(
                    key: const Key('typography_drawer_tabs'),
                    compact: true,
                    maxLabelLines: 2,
                    segments: const <EditorialSegment<_TypographyDrawerTab>>[
                      EditorialSegment(
                        value: _TypographyDrawerTab.theme,
                        label: '纸面主题',
                      ),
                      EditorialSegment(
                        value: _TypographyDrawerTab.fontAndRhythm,
                        label: '字号与节奏',
                      ),
                      EditorialSegment(
                        value: _TypographyDrawerTab.mediaLayout,
                        label: '配图排布',
                      ),
                    ],
                    selected: selectedTab,
                    onChanged: onSelectTab,
                  ),
                  if (!collapsed) ...<Widget>[
                    const SizedBox(height: 12),
                    switch (selectedTab) {
                      _TypographyDrawerTab.theme => EditorialThemeSwatchRow(
                        selected: settings.themePreference,
                        onSelected: (pref) => ref
                            .read(appSettingsProvider.notifier)
                            .updateAppearance(themePreference: pref),
                      ),
                      _TypographyDrawerTab.fontAndRhythm => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Text('正文字号', style: type.uiLabel),
                              const Spacer(),
                              Text(
                                '${settings.bodyFontSize.toStringAsFixed(1)} px',
                                style: type.metaMono.copyWith(
                                  color: tokens.accentPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: <Widget>[
                              _StudioFontStepButton(
                                key: const Key('typography_font_dec'),
                                label: 'A-',
                                enabled: settings.bodyFontSize > 14.0,
                                onTap: () {
                                  final next =
                                      ((settings.bodyFontSize - 0.5) * 2)
                                          .round() /
                                      2.0;
                                  unawaited(
                                    ref
                                        .read(appSettingsProvider.notifier)
                                        .updateAppearance(
                                          bodyFontSize: next.clamp(14.0, 19.0),
                                        ),
                                  );
                                },
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: EditorialRulerSlider(
                                  value: (settings.bodyFontSize - 14.0) / 5.0,
                                  steps: 10,
                                  onChanged: (fraction) {
                                    final raw = 14.0 + fraction * 5.0;
                                    final snapped = ((raw * 2).round() / 2.0)
                                        .clamp(14.0, 19.0);
                                    if (snapped != settings.bodyFontSize) {
                                      unawaited(
                                        HapticFeedback.selectionClick(),
                                      );
                                      unawaited(
                                        ref
                                            .read(appSettingsProvider.notifier)
                                            .updateAppearance(
                                              bodyFontSize: snapped,
                                            ),
                                      );
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              _StudioFontStepButton(
                                key: const Key('typography_font_inc'),
                                label: 'A+',
                                enabled: settings.bodyFontSize < 19.0,
                                onTap: () {
                                  final next =
                                      ((settings.bodyFontSize + 0.5) * 2)
                                          .round() /
                                      2.0;
                                  unawaited(
                                    ref
                                        .read(appSettingsProvider.notifier)
                                        .updateAppearance(
                                          bodyFontSize: next.clamp(14.0, 19.0),
                                        ),
                                  );
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          EditorialReadingRhythmControl(
                            selected: settings.readingRhythm,
                            onChanged: (value) => ref
                                .read(appSettingsProvider.notifier)
                                .updateAppearance(readingRhythm: value),
                          ),
                          const SizedBox(height: 12),
                          MergeSemantics(
                            child: Row(
                              children: <Widget>[
                                Expanded(
                                  child: Text(
                                    '主标题使用衬线体（杂志排印风格）',
                                    style: type.uiLabel,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                EditorialSwitch(
                                  key: const ValueKey('serif_headings_switch'),
                                  value: settings.useSerifHeadings,
                                  activeColor: tokens.accentPrimary,
                                  onChanged: (v) => ref
                                      .read(appSettingsProvider.notifier)
                                      .updateAppearance(useSerifHeadings: v),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      _TypographyDrawerTab.mediaLayout => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          MergeSemantics(
                            child: Row(
                              children: <Widget>[
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text('暗色模式柔和降低图片亮度', style: type.uiLabel),
                                      const SizedBox(height: 3),
                                      Text(
                                        tokens.isDark
                                            ? '仅作用于正文配图，点开画廊还原原色'
                                            : '切换至松烟或玄漆后可实时预览',
                                        style: type.metaMono.copyWith(
                                          fontSize: 11,
                                          color: tokens.inkSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                EditorialSwitch(
                                  key: const ValueKey('dim_images_switch'),
                                  value: dimImages,
                                  activeColor: tokens.accentPrimary,
                                  onChanged: tokens.isDark
                                      ? (value) {
                                          unawaited(
                                            ref
                                                .read(
                                                  appSettingsProvider.notifier,
                                                )
                                                .updateAppearance(
                                                  dimImagesInDarkMode: value,
                                                ),
                                          );
                                          onMediaSettingChanged();
                                        }
                                      : null,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          Divider(height: 1, color: tokens.borderSubtle),
                          const SizedBox(height: 12),
                          MergeSemantics(
                            child: Row(
                              children: <Widget>[
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text('连续多图/多视频合并排布', style: type.uiLabel),
                                      const SizedBox(height: 3),
                                      Text(
                                        '连续图片或连续视频分别拼版，超长图和超宽图单独显示。可在组内切换为单列。',
                                        style: type.metaMono.copyWith(
                                          fontSize: 11,
                                          color: tokens.inkSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                EditorialSwitch(
                                  key: const ValueKey(
                                    'merge_consecutive_images_switch',
                                  ),
                                  value: settings.mergeConsecutiveImages,
                                  activeColor: tokens.accentPrimary,
                                  onChanged: (value) {
                                    unawaited(
                                      ref
                                          .read(appSettingsProvider.notifier)
                                          .updateAppearance(
                                            mergeConsecutiveImages: value,
                                          ),
                                    );
                                    onMediaSettingChanged();
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    },
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BehaviorAndExtensionsBody extends ConsumerWidget {
  const _BehaviorAndExtensionsBody({this.padding = EdgeInsets.zero});

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final settings = ref.watch(appSettingsProvider);

    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text('阅读定位与进度', style: type.microCaps),
          const SizedBox(height: 8),
          DejavuSurface(
            padding: const EdgeInsets.all(16),
            child: MergeSemantics(
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('打开帖子时回到上次阅读位置', style: type.uiLabel),
                        const SizedBox(height: 3),
                        Text(
                          '从版块列表、足迹或成员档案打开已读帖时自动定位上次楼层',
                          style: type.metaMono.copyWith(
                            fontSize: 11,
                            color: tokens.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  EditorialSwitch(
                    key: const ValueKey('resume_reading_switch'),
                    value: settings.resumeReadingPosition,
                    activeColor: tokens.accentPrimary,
                    onChanged: ref
                        .read(appSettingsProvider.notifier)
                        .setResumeReadingPosition,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text('划线与批注', style: type.microCaps),
          const SizedBox(height: 8),
          DejavuSurface(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text('正文划线批注默认展示', style: type.uiLabel),
                const SizedBox(height: 8),
                EditorialSegmentedControl<ReaderInlineNoteDisplayMode>(
                  key: const Key('reader_inline_note_display_mode'),
                  maxLabelLines: 2,
                  segments:
                      const <EditorialSegment<ReaderInlineNoteDisplayMode>>[
                        EditorialSegment(
                          value: ReaderInlineNoteDisplayMode.hidden,
                          label: '默认隐藏',
                        ),
                        EditorialSegment(
                          value: ReaderInlineNoteDisplayMode.peek,
                          label: '段下缩略微露',
                        ),
                      ],
                  selected: settings.readerInlineNoteDisplayMode,
                  onChanged: ref
                      .read(appSettingsProvider.notifier)
                      .setReaderInlineNoteDisplayMode,
                ),
                const SizedBox(height: 8),
                Text(
                  settings.readerInlineNoteDisplayMode ==
                          ReaderInlineNoteDisplayMode.hidden
                      ? '正文保持零段下占位，含批注的划线以双下划线标识，点击原地展开。'
                      : '含批注的划线保持双下划线，并在段落下微露一行淡墨缩略预览，点击原地展开。',
                  style: type.uiLabel.copyWith(color: tokens.inkSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text('长帖微图滚动导航', style: type.microCaps),
          const SizedBox(height: 8),
          const DejavuSurface(
            padding: EdgeInsets.all(16),
            child: ReaderMinimapSettingsSection(keyPrefix: 'settings_minimap'),
          ),
          const SizedBox(height: 18),
          Text('图片与流量', style: type.microCaps),
          const SizedBox(height: 8),
          DejavuSurface(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text('正文自动加载原图', style: type.uiLabel),
                const SizedBox(height: 8),
                EditorialSegmentedControl<AutoFullImageMode>(
                  key: const Key('auto_full_image_mode'),
                  maxLabelLines: 2,
                  segments: const <EditorialSegment<AutoFullImageMode>>[
                    EditorialSegment(value: AutoFullImageMode.off, label: '关闭'),
                    EditorialSegment(
                      value: AutoFullImageMode.wifiOrEthernet,
                      label: '仅 Wi-Fi 或有线',
                    ),
                    EditorialSegment(
                      value: AutoFullImageMode.always,
                      label: '始终开启',
                    ),
                  ],
                  selected: settings.autoFullImageMode,
                  onChanged: (mode) => ref
                      .read(appSettingsProvider.notifier)
                      .updateAppearance(autoFullImageMode: mode),
                ),
                const SizedBox(height: 8),
                Text(switch (settings.autoFullImageMode) {
                  AutoFullImageMode.off =>
                    '有缩略图时优先显示缩略图。点击「加载原图」、打开画廊或保存时加载原图。',
                  AutoFullImageMode.wifiOrEthernet =>
                    '连接 Wi-Fi 或有线网络时，自动升级视口内图片。使用移动流量时可点击「加载原图」。',
                  AutoFullImageMode.always => '在所有网络下自动升级视口内图片，包括移动数据网络。',
                }, style: type.uiLabel.copyWith(color: tokens.inkSecondary)),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Builder(
            builder: (context) {
              BoardCatalog? catalog;
              List<String>? visibleIds;
              try {
                catalog = ref.watch(boardCatalogProvider);
                visibleIds = ref.watch(visibleRootBoardIdsProvider);
              } on Object {
                // Isolated settings widget tests may mount without forum DI.
              }
              final showBoardVisibility =
                  catalog != null && catalog.roots.length > 1;
              final tradeBoardVisible = catalog == null || visibleIds == null
                  ? true
                  : visibleIds.any(
                      (id) => catalog!.supports(TradeExtension.id, id),
                    );
              final dormant =
                  settings.tradeExtensionEnabled && !tradeBoardVisible;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (showBoardVisibility) ...<Widget>[
                    Text('版块显示与顺序', style: type.microCaps),
                    const SizedBox(height: 8),
                    const DejavuSurface(
                      key: Key('settings_board_visibility_card'),
                      padding: EdgeInsets.all(16),
                      child: BoardVisibilityPanel(),
                    ),
                    const SizedBox(height: 18),
                  ],
                  Text('版块扩展', style: type.microCaps),
                  const SizedBox(height: 8),
                  DejavuSurface(
                    padding: const EdgeInsets.all(16),
                    child: MergeSemantics(
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text('交易版块扩展', style: type.uiLabel),
                                const SizedBox(height: 4),
                                Text(
                                  dormant
                                      ? '已随 Buy & Sell 隐藏自动休眠（历史估价摘要保留）'
                                      : '在交易版显示价格标记、验机估价和行情简报',
                                  key: dormant
                                      ? const Key(
                                          'trade_extension_dormant_hint',
                                        )
                                      : null,
                                  style: type.metaMono.copyWith(
                                    color: tokens.inkSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          EditorialSwitch(
                            key: const ValueKey('trade_extension_switch'),
                            value: settings.tradeExtensionEnabled,
                            activeColor: tokens.accentPrimary,
                            onChanged: ref
                                .read(appSettingsProvider.notifier)
                                .setTradeExtensionEnabled,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _StudioFontStepButton extends StatelessWidget {
  const _StudioFontStepButton({
    required this.label,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return TactilePress(
      enabled: enabled,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.4,
        child: InkWell(
          onTap: enabled
              ? () {
                  unawaited(HapticFeedback.selectionClick());
                  onTap();
                }
              : null,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          child: Container(
            width: 38,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tokens.bgSubtle,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: Text(
              label,
              style: type.uiLabel.copyWith(
                fontFamily: DejavuFonts.serif,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
