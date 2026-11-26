import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';

/// Bespoke `Aa` Typography & Reading Canvas Studio sheet replacing raw Material
/// Slider/Switch popovers with miniature Paper/Obsidian/System theme swatch cards,
/// tactile `A- / px / A+` font stepper + tickless bar, and Serif/Sans specimens.
Future<void> showEditorialTypographySheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) => Consumer(
      builder: (context, ref, _) {
        final settings = ref.watch(appSettingsProvider);
        final tokens = DejavuThemeTokens.of(context);
        final type = DejavuTypography.of(context);

        void stepSize(double delta) {
          final next = (settings.bodyFontSize + delta).clamp(14.0, 19.0);
          final rounded = (next * 2).round() / 2.0;
          if (rounded != settings.bodyFontSize) {
            unawaited(HapticFeedback.selectionClick());
            ref
                .read(appSettingsProvider.notifier)
                .updateAppearance(bodyFontSize: rounded);
          }
        }

        return EditorialSheetContainer(
          title: '排印与阅读画布',
          subtitle: '实时平滑生效，不重置当前阅读位置',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // 1. Miniature Architectural Paper / Obsidian / System Swatch Cards
              Text('纸面主题', style: type.microCaps),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _ThemeSwatchCard(
                      label: 'Editorial Paper',
                      caption: '暖棉纸',
                      previewBg: DejavuThemeTokens.paper.bgCanvas,
                      previewSurface: DejavuThemeTokens.paper.bgSurface,
                      previewInk: DejavuThemeTokens.paper.inkPrimary,
                      previewAccent: DejavuThemeTokens.paper.accentEditorial,
                      selected:
                          settings.themePreference ==
                          DejavuThemePreference.paper,
                      onTap: () {
                        unawaited(HapticFeedback.selectionClick());
                        ref
                            .read(appSettingsProvider.notifier)
                            .updateAppearance(
                              themePreference: DejavuThemePreference.paper,
                            );
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _ThemeSwatchCard(
                      label: 'Obsidian Ink',
                      caption: '暗夜墨',
                      previewBg: DejavuThemeTokens.obsidian.bgCanvas,
                      previewSurface: DejavuThemeTokens.obsidian.bgSurface,
                      previewInk: DejavuThemeTokens.obsidian.inkPrimary,
                      previewAccent: DejavuThemeTokens.obsidian.accentEditorial,
                      selected:
                          settings.themePreference ==
                          DejavuThemePreference.obsidian,
                      onTap: () {
                        unawaited(HapticFeedback.selectionClick());
                        ref
                            .read(appSettingsProvider.notifier)
                            .updateAppearance(
                              themePreference: DejavuThemePreference.obsidian,
                            );
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _ThemeSwatchCard(
                      label: '跟随系统',
                      caption: '自动',
                      previewBg: DejavuThemeTokens.paper.bgCanvas,
                      previewSurface: DejavuThemeTokens.obsidian.bgCanvas,
                      previewInk: tokens.inkPrimary,
                      previewAccent: tokens.accentEditorial,
                      isSplitSystem: true,
                      selected:
                          settings.themePreference ==
                          DejavuThemePreference.system,
                      onTap: () {
                        unawaited(HapticFeedback.selectionClick());
                        ref
                            .read(appSettingsProvider.notifier)
                            .updateAppearance(
                              themePreference: DejavuThemePreference.system,
                            );
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // 2. Tactile Font Size Stepper + Precision Track
              Row(
                children: <Widget>[
                  Text('正文字号', style: type.microCaps),
                  const Spacer(),
                  Text(
                    '${settings.bodyFontSize.toStringAsFixed(1)} px',
                    style: type.metaMono.copyWith(
                      color: tokens.accentEditorial,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  _FontStepButton(
                    label: 'A-',
                    enabled: settings.bodyFontSize > 14.0,
                    onTap: () => stepSize(-0.5),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _PrecisionRulerTrack(
                      value: (settings.bodyFontSize - 14.0) / 5.0,
                      steps: 10,
                      onChanged: (fraction) {
                        final raw = 14.0 + fraction * 5.0;
                        final snapped = ((raw * 2).round() / 2.0).clamp(
                          14.0,
                          19.0,
                        );
                        if (snapped != settings.bodyFontSize) {
                          unawaited(HapticFeedback.selectionClick());
                          ref
                              .read(appSettingsProvider.notifier)
                              .updateAppearance(bodyFontSize: snapped);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  _FontStepButton(
                    label: 'A+',
                    enabled: settings.bodyFontSize < 19.0,
                    onTap: () => stepSize(0.5),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // 3. Visual Heading Typography Specimen Toggle
              Text('标题字体风格', style: type.microCaps),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _TypeSpecimenCard(
                      specimen: 'Aa',
                      label: '衬线杂志体',
                      fontFamily: DejavuFonts.serif,
                      fontFallback: DejavuFonts.serifFallback,
                      selected: settings.useSerifHeadings,
                      onTap: () {
                        if (!settings.useSerifHeadings) {
                          unawaited(HapticFeedback.selectionClick());
                          ref
                              .read(appSettingsProvider.notifier)
                              .updateAppearance(useSerifHeadings: true);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _TypeSpecimenCard(
                      specimen: 'Aa',
                      label: '现代无衬线',
                      fontFamily: DejavuFonts.sans,
                      fontFallback: DejavuFonts.sansFallback,
                      selected: !settings.useSerifHeadings,
                      onTap: () {
                        if (settings.useSerifHeadings) {
                          unawaited(HapticFeedback.selectionClick());
                          ref
                              .read(appSettingsProvider.notifier)
                              .updateAppearance(useSerifHeadings: false);
                        }
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// Precision Haptic Page/Floor Scrubber sheet with custom hairline ruler ticks,
/// live tabular mono readout, haptic tick per page step, and 1-tap的首楼/末页 pills.
Future<void> showHapticPageScrubberSheet(
  BuildContext context, {
  required int currentPage,
  required int totalPages,
  required ValueChanged<int> onJumpToPage,
  required VoidCallback onJumpToLastPage,
}) {
  var selectedPage = currentPage.clamp(1, totalPages);

  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => StatefulBuilder(
      builder: (context, setModalState) {
        final tokens = DejavuThemeTokens.of(context);
        final type = DejavuTypography.of(context);
        final estStart = (selectedPage - 1) * 50 + 1;
        final estEnd = selectedPage * 50;
        final fraction = totalPages <= 1
            ? 0.0
            : (selectedPage - 1) / (totalPages - 1);

        return EditorialSheetContainer(
          title: '快速跳页',
          subtitle: '拖动刻度标尺定位目标页码',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Large live tabular-mono folio readout
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: tokens.bgCanvas,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
                  border: Border.all(color: tokens.borderHairline),
                ),
                child: Row(
                  children: <Widget>[
                    Column(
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
                            color: tokens.accentEditorial,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '约 #$estStart – #$estEnd 楼',
                          style: type.metaMono.copyWith(
                            color: tokens.inkTertiary,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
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
              // Custom precision hairline tick scrubber
              _PrecisionRulerTrack(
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
              Row(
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
                  const SizedBox(width: 8),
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
                  const Spacer(),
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
        );
      },
    ),
  );
}

class _ThemeSwatchCard extends StatelessWidget {
  const _ThemeSwatchCard({
    required this.label,
    required this.caption,
    required this.previewBg,
    required this.previewSurface,
    required this.previewInk,
    required this.previewAccent,
    required this.selected,
    required this.onTap,
    this.isSplitSystem = false,
  });

  final String label;
  final String caption;
  final Color previewBg;
  final Color previewSurface;
  final Color previewInk;
  final Color previewAccent;
  final bool selected;
  final VoidCallback onTap;
  final bool isSplitSystem;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return TactilePress(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
        child: AnimatedContainer(
          duration: DejavuMotion.micro(context),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: selected ? tokens.accentEditorialSoft : tokens.bgCanvas,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
            border: Border.all(
              color: selected ? tokens.accentEditorial : tokens.borderHairline,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              // Miniature book-page specimen
              ClipRRect(
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                child: Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: previewBg,
                    border: Border.all(color: tokens.borderHairline),
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  ),
                  child: isSplitSystem
                      ? Row(
                          children: <Widget>[
                            Expanded(
                              child: ColoredBox(
                                color: DejavuThemeTokens.paper.bgCanvas,
                                child: const SizedBox.expand(),
                              ),
                            ),
                            Expanded(
                              child: ColoredBox(
                                color: DejavuThemeTokens.obsidian.bgCanvas,
                                child: const SizedBox.expand(),
                              ),
                            ),
                          ],
                        )
                      : Padding(
                          padding: const EdgeInsets.all(7),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Container(
                                width: 22,
                                height: 3,
                                decoration: BoxDecoration(
                                  color: previewAccent,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Container(
                                height: 3.5,
                                width: double.infinity,
                                decoration: BoxDecoration(
                                  color: previewInk.withValues(alpha: 0.72),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Container(
                                height: 3,
                                width: 42,
                                decoration: BoxDecoration(
                                  color: previewInk.withValues(alpha: 0.35),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 7),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.uiLabel.copyWith(
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? tokens.accentEditorial : tokens.inkPrimary,
                ),
              ),
              Text(
                caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.metaMono.copyWith(
                  fontSize: 10,
                  color: tokens.inkTertiary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TypeSpecimenCard extends StatelessWidget {
  const _TypeSpecimenCard({
    required this.specimen,
    required this.label,
    required this.fontFamily,
    required this.fontFallback,
    required this.selected,
    required this.onTap,
  });

  final String specimen;
  final String label;
  final String fontFamily;
  final List<String> fontFallback;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return TactilePress(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
        child: AnimatedContainer(
          duration: DejavuMotion.micro(context),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: selected ? tokens.accentEditorialSoft : tokens.bgCanvas,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
            border: Border.all(
              color: selected ? tokens.accentEditorial : tokens.borderHairline,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: <Widget>[
              Text(
                specimen,
                style: TextStyle(
                  fontFamily: fontFamily,
                  fontFamilyFallback: fontFallback,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: selected ? tokens.accentEditorial : tokens.inkPrimary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.uiLabel.copyWith(
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected
                        ? tokens.accentEditorial
                        : tokens.inkSecondary,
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

class _FontStepButton extends StatelessWidget {
  const _FontStepButton({
    required this.label,
    required this.enabled,
    required this.onTap,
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
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          child: Container(
            width: 44,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tokens.bgSubtle,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(color: tokens.borderHairline),
            ),
            child: Text(
              label,
              style: type.uiLabel.copyWith(
                fontFamily: DejavuFonts.serif,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bespoke hairline-ticked precision horizontal track replacing raw Material Slider.
class _PrecisionRulerTrack extends StatelessWidget {
  const _PrecisionRulerTrack({
    required this.value,
    required this.steps,
    required this.onChanged,
  });

  final double value;
  final int steps;
  final ValueChanged<double> onChanged;

  void _updateFromLocalX(double localX, double width) {
    if (width <= 0) return;
    onChanged((localX / width).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final clamped = value.clamp(0.0, 1.0);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final thumbLeft = (clamped * (width - 20)).clamp(0.0, width - 20);

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _updateFromLocalX(d.localPosition.dx, width),
          onHorizontalDragStart: (d) =>
              _updateFromLocalX(d.localPosition.dx, width),
          onHorizontalDragUpdate: (d) =>
              _updateFromLocalX(d.localPosition.dx, width),
          child: SizedBox(
            height: 36,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: <Widget>[
                // Hairline ruler ticks
                Positioned.fill(
                  child: CustomPaint(
                    painter: _RulerTicksPainter(
                      steps: steps,
                      activeFraction: clamped,
                      activeColor: tokens.accentEditorial,
                      inactiveColor: tokens.borderStrong,
                    ),
                  ),
                ),
                // Precision track base
                Container(
                  height: 3,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: tokens.borderHairline,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                // Active filled track
                FractionallySizedBox(
                  widthFactor: clamped,
                  child: Container(
                    height: 3,
                    decoration: BoxDecoration(
                      color: tokens.accentEditorial,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                // Architectural thumb pill
                Positioned(
                  left: thumbLeft,
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: tokens.bgSurface,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: tokens.accentEditorial,
                        width: 2.5,
                      ),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: tokens.floatingShadowColor,
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RulerTicksPainter extends CustomPainter {
  const _RulerTicksPainter({
    required this.steps,
    required this.activeFraction,
    required this.activeColor,
    required this.inactiveColor,
  });

  final int steps;
  final double activeFraction;
  final Color activeColor;
  final Color inactiveColor;

  @override
  void paint(Canvas canvas, Size size) {
    final count = steps.clamp(2, 32);
    final midY = size.height / 2;
    for (var i = 0; i <= count; i++) {
      final frac = i / count;
      final x = 10 + frac * (size.width - 20);
      final isMajor = i == 0 || i == count || i % 5 == 0;
      final halfH = isMajor ? 7.0 : 4.0;
      final paint = Paint()
        ..color = (frac <= activeFraction
            ? activeColor.withValues(alpha: 0.45)
            : inactiveColor.withValues(alpha: 0.65))
        ..strokeWidth = isMajor ? 1.2 : 0.9;
      canvas.drawLine(Offset(x, midY - halfH), Offset(x, midY + halfH), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RulerTicksPainter oldDelegate) {
    return oldDelegate.activeFraction != activeFraction ||
        oldDelegate.steps != steps ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.inactiveColor != inactiveColor;
  }
}
