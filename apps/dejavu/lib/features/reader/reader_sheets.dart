import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/settings_state.dart';

/// Bespoke `Aa` Typography & Reading Canvas Studio sheet replacing raw Material
/// Slider/Switch popovers with 4-card Chinese pigment theme swatch cards,
/// tactile `A- / px / A+` font stepper + precision hairline ruler, and Serif/Sans specimens.
/// Adapts cleanly to an elevated centered dialog on desktop and a bottom sheet on mobile.
Future<void> showEditorialTypographySheet(BuildContext context) {
  return showEditorialAdaptiveSheet<void>(
    context: context,
    desktopMaxWidth: 440,
    builder: (ctx, isDialog) => Consumer(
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

        return SingleChildScrollView(
          child: EditorialSheetContainer(
            isDialog: isDialog,
            title: '排印与阅读画布',
            subtitle: '实时平滑生效，不重置当前阅读位置',
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text('纸面主题', style: type.microCaps),
                const SizedBox(height: 10),
                EditorialThemeSwatchRow(
                  selected: settings.themePreference,
                  onSelected: (pref) => ref
                      .read(appSettingsProvider.notifier)
                      .updateAppearance(themePreference: pref),
                ),
                const SizedBox(height: 18),
                Row(
                  children: <Widget>[
                    Text('正文字号', style: type.microCaps),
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
                      child: EditorialRulerSlider(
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
                EditorialReadingRhythmControl(
                  selected: settings.readingRhythm,
                  onChanged: (value) => ref
                      .read(appSettingsProvider.notifier)
                      .updateAppearance(readingRhythm: value),
                ),
                const SizedBox(height: 16),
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
                const SizedBox(height: 18),
                Container(height: 1, color: tokens.borderSubtle),
                const SizedBox(height: 16),
                Text('微图导航', style: type.microCaps),
                const SizedBox(height: 10),
                const ReaderMinimapSettingsSection(
                  keyPrefix: 'aa_minimap',
                  compact: true,
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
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
            color: selected ? tokens.accentPrimarySoft : tokens.bgCanvas,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
            border: Border.all(
              color: selected ? tokens.accentPrimary : tokens.borderSubtle,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Wrap(
            spacing: 10,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(
                specimen,
                style: TextStyle(
                  fontFamily: fontFamily,
                  fontFamilyFallback: fontFallback,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: selected ? tokens.accentPrimary : tokens.inkPrimary,
                ),
              ),
              Text(
                label,
                style: type.uiLabel.copyWith(
                  fontFamily: fontFamily,
                  fontFamilyFallback: fontFallback,
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? tokens.accentPrimary : tokens.inkSecondary,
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
              border: Border.all(color: tokens.borderSubtle),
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

/// Shared minimap navigation settings controls synchronized between
/// `AppearanceSettingsPanel` and the reader `Aa` typography studio sheet.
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
