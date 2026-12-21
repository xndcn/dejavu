import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

import '../ai_studio/markdown_editorial_view.dart';

enum DebugTone { editorial, ai, trade, warn, danger, neutral }

enum DebugSyntaxKind { plain, json, html }

String pretty(Object? data) => const JsonEncoder.withIndent('  ').convert(data);

String formatDebugClock(DateTime dt) {
  final local = dt.toLocal();
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  final ss = local.second.toString().padLeft(2, '0');
  return '$hh:$mm:$ss';
}

String formatDebugClockMs(DateTime dt) {
  final local = dt.toLocal();
  final ms = local.millisecond.toString().padLeft(3, '0');
  return '${formatDebugClock(local)}.$ms';
}

({Color fg, Color bg, Color border}) debugTonePalette(
  BuildContext context,
  DebugTone tone,
) {
  final tokens = DejavuThemeTokens.of(context);
  return switch (tone) {
    DebugTone.editorial => (
      fg: tokens.accentPrimary,
      bg: tokens.accentPrimarySoft,
      border: tokens.accentPrimary.withValues(
        alpha: tokens.isDark ? 0.40 : 0.28,
      ),
    ),
    DebugTone.ai => (
      fg: tokens.accentAi,
      bg: tokens.accentAiSoft,
      border: tokens.accentAi.withValues(alpha: tokens.isDark ? 0.42 : 0.30),
    ),
    DebugTone.trade => (
      fg: tokens.semanticPositive,
      bg: tokens.semanticPositive.withValues(
        alpha: tokens.isDark ? 0.16 : 0.10,
      ),
      border: tokens.semanticPositive.withValues(
        alpha: tokens.isDark ? 0.38 : 0.24,
      ),
    ),
    DebugTone.warn => (
      fg: tokens.semanticWarning,
      bg: tokens.semanticWarning.withValues(alpha: tokens.isDark ? 0.16 : 0.10),
      border: tokens.semanticWarning.withValues(
        alpha: tokens.isDark ? 0.40 : 0.28,
      ),
    ),
    DebugTone.danger => (
      fg: tokens.semanticDanger,
      bg: tokens.semanticDanger.withValues(alpha: tokens.isDark ? 0.16 : 0.10),
      border: tokens.semanticDanger.withValues(
        alpha: tokens.isDark ? 0.40 : 0.28,
      ),
    ),
    DebugTone.neutral => (
      fg: tokens.inkSecondary,
      bg: tokens.bgSubtle,
      border: tokens.borderSubtle,
    ),
  };
}

Widget mono(BuildContext c, String value, {Color? color, double? fontSize}) =>
    SelectableText(
      DiagnosticText.redact(value),
      style: DejavuTypography.of(
        c,
      ).metaMono.copyWith(color: color, fontSize: fontSize, height: 1.48),
    );

Widget action(
  String label,
  VoidCallback? run, {
  bool ai = false,
  IconData? icon,
  EditorialButtonVariant? variant,
}) => EditorialButton(
  label: label,
  icon: icon,
  onPressed: run,
  compact: true,
  variant:
      variant ??
      (ai ? EditorialButtonVariant.ai : EditorialButtonVariant.subtle),
);

Widget group(
  List<Widget> children, {
  double spacing = 8,
  double runSpacing = 8,
}) => Wrap(
  spacing: spacing,
  runSpacing: runSpacing,
  crossAxisAlignment: WrapCrossAlignment.center,
  children: children,
);

Future<void> copySafe(String value) async {
  await Clipboard.setData(ClipboardData(text: DiagnosticText.redact(value)));
  unawaited(HapticFeedback.lightImpact());
}

/// Precision optical status indicator dot with concentric translucent halo.
class DebugStatusDot extends StatelessWidget {
  const DebugStatusDot({
    required this.color,
    super.key,
    this.active = true,
    this.size = 7,
  });

  final Color color;
  final bool active;
  final double size;

  @override
  Widget build(BuildContext context) {
    final halo = active ? color.withValues(alpha: 0.24) : Colors.transparent;
    return AnimatedContainer(
      duration: DejavuMotion.micro(context),
      curve: DejavuMotion.microCurve,
      width: size + 6,
      height: size + 6,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: halo, shape: BoxShape.circle),
      child: AnimatedContainer(
        duration: DejavuMotion.micro(context),
        width: size,
        height: size,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
  }
}

/// Crisp micro badge with tabular figures and dual-channel semantic tones.
class DebugBadge extends StatelessWidget {
  const DebugBadge({
    required this.label,
    super.key,
    this.tone = DebugTone.neutral,
    this.icon,
    this.dot = false,
    this.pill = true,
  });

  final String label;
  final DebugTone tone;
  final IconData? icon;
  final bool dot;
  final bool pill;

  @override
  Widget build(BuildContext context) {
    final palette = debugTonePalette(context, tone);
    final type = DejavuTypography.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: palette.bg,
        borderRadius: BorderRadius.circular(
          pill ? DejavuThemeTokens.rPill : DejavuThemeTokens.rXs,
        ),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (dot) ...<Widget>[
            Container(
              width: 5.5,
              height: 5.5,
              decoration: BoxDecoration(
                color: palette.fg,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
          ],
          if (icon != null) ...<Widget>[
            Icon(icon, size: 11, color: palette.fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.metaMono.copyWith(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: palette.fg,
                height: 1.15,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Architectural editorial card section with hairline framing and semantic accent.
class DebugSectionCard extends StatelessWidget {
  const DebugSectionCard({
    required this.title,
    required this.children,
    super.key,
    this.kicker,
    this.icon,
    this.trailing,
    this.tone = DebugTone.editorial,
    this.padding = const EdgeInsets.all(16),
    this.topSpacing = 12,
    this.tintedBorder = false,
  });

  final String title;
  final String? kicker;
  final IconData? icon;
  final Widget? trailing;
  final DebugTone tone;
  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  final double topSpacing;
  final bool tintedBorder;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final palette = debugTonePalette(context, tone);

    return Padding(
      padding: EdgeInsets.only(top: topSpacing),
      child: DejavuSurface(
        padding: padding,
        borderColor: tintedBorder ? palette.border : tokens.borderSubtle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (icon != null) ...<Widget>[
                      Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: palette.bg,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rXs + 2,
                          ),
                          border: Border.all(color: palette.border),
                        ),
                        child: Icon(icon, size: 13.5, color: palette.fg),
                      ),
                      const SizedBox(width: 9),
                    ],
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          if (kicker != null)
                            Text(
                              kicker!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: type.microCaps.copyWith(
                                fontSize: 9.5,
                                color: palette.fg,
                              ),
                            ),
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: type.uiLabel.copyWith(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: tokens.inkPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// Tactile filter/selection pill with crisp desktop hover feedback.
class DebugFilterPill extends StatefulWidget {
  const DebugFilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
    this.count,
    this.icon,
    this.tone = DebugTone.editorial,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int? count;
  final IconData? icon;
  final DebugTone tone;

  @override
  State<DebugFilterPill> createState() => _DebugFilterPillState();
}

class _DebugFilterPillState extends State<DebugFilterPill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final palette = debugTonePalette(context, widget.tone);

    final bg = widget.selected
        ? palette.bg
        : (_hovered ? tokens.bgActive : tokens.bgSubtle);
    final border = widget.selected
        ? palette.border
        : (_hovered ? tokens.borderStrong : tokens.borderSubtle);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: TactilePress(
        pressedScale: 0.975,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () {
              unawaited(HapticFeedback.selectionClick());
              widget.onTap();
            },
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
            child: AnimatedContainer(
              duration: DejavuMotion.micro(context),
              curve: DejavuMotion.microCurve,
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 5.5,
              ),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
                border: Border.all(
                  color: border,
                  width: widget.selected ? 1.15 : 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (widget.icon != null) ...<Widget>[
                    Icon(
                      widget.icon,
                      size: 12,
                      color: widget.selected
                          ? palette.fg
                          : (_hovered
                                ? tokens.inkPrimary
                                : tokens.inkSecondary),
                    ),
                    const SizedBox(width: 5),
                  ],
                  Flexible(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.uiLabel.copyWith(
                        fontSize: 12,
                        fontWeight: widget.selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: widget.selected
                            ? palette.fg
                            : (_hovered
                                  ? tokens.inkPrimary
                                  : tokens.inkSecondary),
                      ),
                    ),
                  ),
                  if (widget.count != null) ...<Widget>[
                    const SizedBox(width: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: widget.selected
                            ? palette.fg.withValues(alpha: 0.14)
                            : tokens.bgSurface,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rPill,
                        ),
                      ),
                      child: Text(
                        '${widget.count}',
                        style: type.metaMono.copyWith(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: widget.selected
                              ? palette.fg
                              : tokens.inkSecondary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Studio-styled architectural text input with clear affordance and hairline border.
class DebugInputField extends StatefulWidget {
  const DebugInputField({
    required this.label,
    super.key,
    this.controller,
    this.initialValue,
    this.hint,
    this.onChanged,
    this.onSubmitted,
    this.icon,
    this.ai = false,
    this.mono = false,
    this.keyboardType,
    this.maxLines = 1,
    this.enabled = true,
  });

  final String label;
  final TextEditingController? controller;
  final String? initialValue;
  final String? hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final IconData? icon;
  final bool ai;
  final bool mono;
  final TextInputType? keyboardType;
  final int maxLines;
  final bool enabled;

  @override
  State<DebugInputField> createState() => _DebugInputFieldState();
}

class _DebugInputFieldState extends State<DebugInputField> {
  TextEditingController? _owned;

  TextEditingController get _ctrl => widget.controller ?? _owned!;

  @override
  void initState() {
    super.initState();
    if (widget.controller == null) {
      _owned = TextEditingController(text: widget.initialValue ?? '');
    }
    _ctrl.addListener(_onTextChanged);
  }

  @override
  void didUpdateWidget(covariant DebugInputField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      (oldWidget.controller ?? _owned)?.removeListener(_onTextChanged);
      if (widget.controller == null) {
        _owned ??= TextEditingController(text: widget.initialValue ?? '');
      }
      _ctrl.addListener(_onTextChanged);
    }
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onTextChanged);
    _owned?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final accent = widget.ai ? tokens.accentAi : tokens.accentPrimary;
    final hasText = _ctrl.text.isNotEmpty;

    final field = TextField(
      controller: _ctrl,
      enabled: widget.enabled,
      keyboardType: widget.keyboardType,
      maxLines: widget.maxLines,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      style: widget.mono
          ? type.metaMono.copyWith(fontSize: 12.5, color: tokens.inkPrimary)
          : type.uiLabel.copyWith(fontSize: 13),
      decoration: InputDecoration(
        hintText: widget.hint ?? widget.label,
        hintStyle: type.uiLabel.copyWith(
          fontSize: 12.5,
          color: tokens.inkMuted,
          fontWeight: FontWeight.w400,
        ),
        filled: true,
        fillColor: tokens.bgSubtle,
        isDense: true,
        prefixIcon: widget.icon == null
            ? null
            : Icon(widget.icon, size: 15, color: tokens.inkSecondary),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 34,
          minHeight: 34,
        ),
        suffixIcon: hasText && widget.enabled
            ? IconButton(
                tooltip: '清空',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  FLucideIcons.x,
                  size: 13,
                  color: tokens.inkSecondary,
                ),
                onPressed: () {
                  _ctrl.clear();
                  widget.onChanged?.call('');
                },
              )
            : null,
        suffixIconConstraints: const BoxConstraints(
          minWidth: 32,
          minHeight: 32,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 11,
          vertical: 9.5,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          borderSide: BorderSide(color: tokens.borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          borderSide: BorderSide(color: tokens.borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          borderSide: BorderSide(color: accent, width: 1.35),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          widget.label,
          style: type.microCaps.copyWith(
            fontSize: 10,
            color: tokens.inkSecondary,
          ),
        ),
        const SizedBox(height: 5),
        widget.ai
            ? Theme(
                data: DejavuThemeFactory.studioEditorTheme(context),
                child: field,
              )
            : field,
      ],
    );
  }
}

/// Metric card with tabular numeral headline, subtle accent hairline, and hover lift.
class DebugMetricTile extends StatefulWidget {
  const DebugMetricTile({
    required this.label,
    required this.value,
    super.key,
    this.subtitle,
    this.tone = DebugTone.neutral,
    this.icon,
  });

  final String label;
  final String value;
  final String? subtitle;
  final DebugTone tone;
  final IconData? icon;

  @override
  State<DebugMetricTile> createState() => _DebugMetricTileState();
}

class _DebugMetricTileState extends State<DebugMetricTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final palette = debugTonePalette(context, widget.tone);
    final valueColor = widget.tone == DebugTone.neutral
        ? tokens.inkPrimary
        : palette.fg;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: DejavuMotion.micro(context),
        curve: DejavuMotion.microCurve,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: _hovered ? tokens.bgSurface : tokens.bgCanvas,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          border: Border.all(
            color: _hovered
                ? (widget.tone == DebugTone.neutral
                      ? tokens.borderStrong
                      : palette.border)
                : tokens.borderSubtle,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                if (widget.icon != null) ...<Widget>[
                  Icon(
                    widget.icon,
                    size: 12,
                    color: widget.tone == DebugTone.neutral
                        ? tokens.inkSecondary
                        : palette.fg,
                  ),
                  const SizedBox(width: 5),
                ],
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.microCaps.copyWith(
                      fontSize: 9.5,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              widget.value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.metaMono.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: valueColor,
              ),
            ),
            if (widget.subtitle != null &&
                widget.subtitle!.isNotEmpty) ...<Widget>[
              const SizedBox(height: 3),
              Text(
                widget.subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.metaMono.copyWith(
                  fontSize: 10.5,
                  color: tokens.inkMuted,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Responsive metric grid adapting gracefully from 4 columns down to 1 at 320px.
class DebugMetricGrid extends StatelessWidget {
  const DebugMetricGrid({
    required this.children,
    super.key,
    this.minTileWidth = 152,
    this.spacing = 8,
  });

  final List<Widget> children;
  final double minTileWidth;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, box) {
        final cols = (box.maxWidth / (minTileWidth + spacing)).floor().clamp(
          1,
          children.length.clamp(1, 4),
        );
        final rows = <Widget>[];
        for (var i = 0; i < children.length; i += cols) {
          final slice = children.sublist(
            i,
            math.min(i + cols, children.length),
          );
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (var j = 0; j < cols; j++) ...<Widget>[
                    if (j > 0) SizedBox(width: spacing),
                    Expanded(
                      child: j < slice.length
                          ? slice[j]
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (var r = 0; r < rows.length; r++) ...<Widget>[
              if (r > 0) SizedBox(height: spacing),
              rows[r],
            ],
          ],
        );
      },
    );
  }
}

/// Segment descriptor for [DebugSpectrumBar].
@immutable
class DebugSpectrumSegment {
  const DebugSpectrumSegment({
    required this.value,
    required this.color,
    this.label,
  });

  final double value;
  final Color color;
  final String? label;
}

/// Precision stacked spectrum bar replacing raw Material progress bars.
class DebugSpectrumBar extends StatelessWidget {
  const DebugSpectrumBar({required this.segments, super.key, this.height = 7});

  final List<DebugSpectrumSegment> segments;
  final double height;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final positive = segments.where((s) => s.value > 0).toList();
    final total = positive.fold<double>(0, (acc, s) => acc + s.value);

    return ClipRRect(
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
      child: Container(
        height: height,
        color: tokens.bgSubtle,
        child: total <= 0
            ? const SizedBox.shrink()
            : Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (var i = 0; i < positive.length; i++) ...<Widget>[
                    if (i > 0)
                      SizedBox(
                        width: 1.5,
                        child: ColoredBox(color: tokens.bgSurface),
                      ),
                    Expanded(
                      flex: (positive[i].value / total * 1000).round().clamp(
                        1,
                        1000,
                      ),
                      child: ColoredBox(color: positive[i].color),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}

/// Architectural hairline-ticked ruler gauge (25/50/75/100%) echoing Dejavu's
/// signature EditorialRulerSlider motif for quotas and context budgets.
class DebugRulerGauge extends StatelessWidget {
  const DebugRulerGauge({
    required this.fraction,
    required this.color,
    super.key,
    this.height = 14,
  });

  final double fraction;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final clamped = fraction.clamp(0.0, 1.0);
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _RulerGaugePainter(
          fraction: clamped,
          fillColor: color,
          trackColor: tokens.bgSubtle,
          tickColor: tokens.borderStrong,
        ),
      ),
    );
  }
}

class _RulerGaugePainter extends CustomPainter {
  const _RulerGaugePainter({
    required this.fraction,
    required this.fillColor,
    required this.trackColor,
    required this.tickColor,
  });

  final double fraction;
  final Color fillColor;
  final Color trackColor;
  final Color tickColor;

  @override
  void paint(Canvas canvas, Size size) {
    final barH = 6.0;
    final barRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width, barH),
      const Radius.circular(999),
    );
    canvas.drawRRect(barRect, Paint()..color = trackColor);
    if (fraction > 0) {
      final fillW = math.max(barH, size.width * fraction);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, 0, fillW.clamp(0.0, size.width), barH),
          const Radius.circular(999),
        ),
        Paint()..color = fillColor,
      );
    }
    final tickPaint = Paint()
      ..color = tickColor
      ..strokeWidth = 1;
    const majorStops = 4;
    for (var i = 0; i <= 16; i++) {
      final x = size.width * (i / 16);
      final isMajor = i % (16 ~/ majorStops) == 0;
      canvas.drawLine(
        Offset(x, barH + 2),
        Offset(x, barH + (isMajor ? 6.5 : 4.2)),
        tickPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RulerGaugePainter old) =>
      old.fraction != fraction ||
      old.fillColor != fillColor ||
      old.trackColor != trackColor ||
      old.tickColor != tickColor;
}

/// Precision LED concurrency slot indicator (`[■][□]`) for RequestScheduler.
class DebugSlotMeter extends StatelessWidget {
  const DebugSlotMeter({
    required this.active,
    required this.capacity,
    super.key,
    this.tone = DebugTone.editorial,
  });

  final int active;
  final int capacity;
  final DebugTone tone;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final palette = debugTonePalette(context, tone);
    final total = capacity.clamp(1, 8);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (var i = 0; i < total; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: 4),
          AnimatedContainer(
            duration: DejavuMotion.micro(context),
            width: 18,
            height: 7,
            decoration: BoxDecoration(
              color: i < active ? palette.fg : tokens.bgSubtle,
              borderRadius: BorderRadius.circular(2),
              border: Border.all(
                color: i < active ? palette.fg : tokens.borderSubtle,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Sample point for [DebugLatencyWaterfallChart].
@immutable
class DebugLatencyBarSample {
  const DebugLatencyBarSample({
    required this.primaryMs,
    required this.secondaryMs,
    this.isError = false,
  });

  final int primaryMs;
  final int secondaryMs;
  final bool isError;

  int get totalMs => primaryMs + secondaryMs;
}

/// Bespoke architectural micro-bar latency ribbon (Vercel / Braun aesthetic).
class DebugLatencyWaterfallChart extends StatelessWidget {
  const DebugLatencyWaterfallChart({
    required this.samples,
    required this.primaryColor,
    required this.secondaryColor,
    required this.primaryLabel,
    required this.secondaryLabel,
    super.key,
    this.height = 46,
    this.compact = false,
  });

  final List<DebugLatencyBarSample> samples;
  final Color primaryColor;
  final Color secondaryColor;
  final String primaryLabel;
  final String secondaryLabel;
  final double height;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    if (samples.isEmpty) return const SizedBox.shrink();

    final maxSlots = compact ? 14 : 28;
    final ordered = samples.take(maxSlots).toList().reversed.toList();
    final totals = ordered.map((s) => s.totalMs).toList()..sort();
    final p50 = totals[totals.length ~/ 2];
    final maxMs = totals.last;
    final avgMs = (totals.fold<int>(0, (a, b) => a + b) / totals.length)
        .round();
    final hasErrors = ordered.any((s) => s.isError);

    return Container(
      padding: EdgeInsets.fromLTRB(
        compact ? 9 : 12,
        compact ? 7 : 10,
        compact ? 9 : 12,
        compact ? 7 : 10,
      ),
      decoration: BoxDecoration(
        color: tokens.bgCanvas,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: <Widget>[
                  _LegendDot(color: primaryColor, label: primaryLabel),
                  _LegendDot(color: secondaryColor, label: secondaryLabel),
                  if (hasErrors && !compact)
                    _LegendDot(color: tokens.semanticDanger, label: '异常'),
                ],
              ),
              Text(
                compact
                    ? 'P50 ${p50}ms · MAX ${maxMs}ms'
                    : 'P50 ${p50}ms · AVG ${avgMs}ms · MAX ${maxMs}ms',
                style: type.metaMono.copyWith(
                  fontSize: compact ? 10 : 10.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.inkSecondary,
                ),
              ),
            ],
          ),
          SizedBox(height: compact ? 6 : 8),
          SizedBox(
            height: height,
            width: double.infinity,
            child: CustomPaint(
              painter: _LatencyWaterfallPainter(
                samples: ordered,
                slotCount: ordered.length <= 12
                    ? 14
                    : math.min(maxSlots, ordered.length),
                primaryColor: primaryColor,
                secondaryColor: secondaryColor,
                errorColor: tokens.semanticDanger,
                gridColor: tokens.borderSubtle,
                emptyBarColor: tokens.bgSubtle,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final type = DejavuTypography.of(context);
    final tokens = DejavuThemeTokens.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: type.metaMono.copyWith(
            fontSize: 10.5,
            color: tokens.inkSecondary,
          ),
        ),
      ],
    );
  }
}

class _LatencyWaterfallPainter extends CustomPainter {
  const _LatencyWaterfallPainter({
    required this.samples,
    required this.slotCount,
    required this.primaryColor,
    required this.secondaryColor,
    required this.errorColor,
    required this.gridColor,
    required this.emptyBarColor,
  });

  final List<DebugLatencyBarSample> samples;
  final int slotCount;
  final Color primaryColor;
  final Color secondaryColor;
  final Color errorColor;
  final Color gridColor;
  final Color emptyBarColor;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, size.height - 0.5),
      Offset(size.width, size.height - 0.5),
      gridPaint,
    );
    canvas.drawLine(
      Offset(0, size.height * 0.5),
      Offset(size.width, size.height * 0.5),
      gridPaint..color = gridColor.withValues(alpha: 0.45),
    );

    final slots = slotCount.clamp(6, 28);
    const gap = 3.5;
    final barW = ((size.width - gap * (slots - 1)) / slots).clamp(3.0, 22.0);
    final totalChartW = barW * slots + gap * (slots - 1);
    final offsetX = (size.width - totalChartW).clamp(0.0, double.infinity);
    final maxVal = math.max(
      1,
      samples.fold<int>(0, (m, s) => math.max(m, s.totalMs)),
    );
    final startSlot = slots - samples.length;

    for (var sIdx = 0; sIdx < slots; sIdx++) {
      final x = offsetX + sIdx * (barW + gap);
      if (sIdx < startSlot) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, size.height - 3, barW, 2),
            const Radius.circular(1),
          ),
          Paint()..color = emptyBarColor,
        );
        continue;
      }
      final sample = samples[sIdx - startSlot];
      final usableH = size.height - 9;
      final totalH = ((sample.totalMs / maxVal) * usableH).clamp(4.0, usableH);
      final primaryH = sample.totalMs == 0
          ? totalH
          : (sample.primaryMs / sample.totalMs) * totalH;
      final secondaryH = (totalH - primaryH).clamp(0.0, totalH);
      final topY = size.height - totalH - 1;

      if (sample.isError) {
        // High-contrast error beacon dot above error bar so 4xx/5xx/429 pops instantly.
        canvas.drawCircle(
          Offset(x + barW / 2, math.max(3.0, topY - 4.0)),
          2.2,
          Paint()..color = errorColor,
        );
      }

      if (secondaryH > 0.5) {
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(x, topY, barW, secondaryH),
            topLeft: const Radius.circular(2),
            topRight: const Radius.circular(2),
          ),
          Paint()..color = sample.isError ? errorColor : secondaryColor,
        );
      }
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(x, topY + secondaryH, barW, primaryH),
          topLeft: secondaryH <= 0.5 ? const Radius.circular(2) : Radius.zero,
          topRight: secondaryH <= 0.5 ? const Radius.circular(2) : Radius.zero,
          bottomLeft: const Radius.circular(1),
          bottomRight: const Radius.circular(1),
        ),
        Paint()
          ..color = sample.isError
              ? errorColor.withValues(alpha: 0.72)
              : primaryColor,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LatencyWaterfallPainter old) =>
      old.samples != samples ||
      old.slotCount != slotCount ||
      old.primaryColor != primaryColor ||
      old.secondaryColor != secondaryColor;
}

/// Tactile copy button showing brief inline confirmation (`已复制`).
class DebugCopyButton extends StatefulWidget {
  const DebugCopyButton({
    this.value,
    this.valueBuilder,
    super.key,
    this.label = '复制',
    this.copiedLabel = '已复制',
    this.variant = EditorialButtonVariant.subtle,
  }) : assert((value == null) != (valueBuilder == null));

  final String? value;
  final String Function()? valueBuilder;
  final String label;
  final String copiedLabel;
  final EditorialButtonVariant variant;

  @override
  State<DebugCopyButton> createState() => _DebugCopyButtonState();
}

class _DebugCopyButtonState extends State<DebugCopyButton> {
  bool _copied = false;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _handleTap() async {
    await copySafe(widget.value ?? widget.valueBuilder!());
    if (!mounted) return;
    setState(() => _copied = true);
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return EditorialButton(
      label: _copied ? widget.copiedLabel : widget.label,
      icon: _copied ? FLucideIcons.check : FLucideIcons.copy,
      compact: true,
      variant: widget.variant,
      onPressed: _handleTap,
    );
  }
}

/// Zero-dependency editorial syntax highlighter for JSON and HTML specimens.
TextSpan _buildHighlightedSpan(
  String source, {
  required DebugSyntaxKind syntax,
  required TextStyle baseStyle,
  required DejavuThemeTokens tokens,
}) {
  if (syntax == DebugSyntaxKind.plain || source.length > 12000) {
    return TextSpan(text: source, style: baseStyle);
  }

  final spans = <InlineSpan>[];
  if (syntax == DebugSyntaxKind.json) {
    final pattern = RegExp(
      r'("(?:\\.|[^"\\])*")\s*:|("(?:\\.|[^"\\])*")|\b(true|false|null)\b|(-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)|([\{\}\[\],:])',
    );
    var cursor = 0;
    for (final m in pattern.allMatches(source)) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: source.substring(cursor, m.start)));
      }
      if (m.group(1) != null) {
        spans.add(
          TextSpan(
            text: m.group(1),
            style: TextStyle(
              color: tokens.accentAi,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
        final rest = source.substring(m.start + m.group(1)!.length, m.end);
        spans.add(
          TextSpan(
            text: rest,
            style: TextStyle(color: tokens.inkMuted),
          ),
        );
      } else if (m.group(2) != null) {
        spans.add(
          TextSpan(
            text: m.group(2),
            style: TextStyle(color: tokens.inkPrimary),
          ),
        );
      } else if (m.group(3) != null) {
        spans.add(
          TextSpan(
            text: m.group(3),
            style: TextStyle(
              color: tokens.semanticWarning,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
      } else if (m.group(4) != null) {
        spans.add(
          TextSpan(
            text: m.group(4),
            style: TextStyle(color: tokens.semanticPositive),
          ),
        );
      } else if (m.group(5) != null) {
        spans.add(
          TextSpan(
            text: m.group(5),
            style: TextStyle(color: tokens.inkMuted),
          ),
        );
      }
      cursor = m.end;
    }
    if (cursor < source.length) {
      spans.add(TextSpan(text: source.substring(cursor)));
    }
    return TextSpan(style: baseStyle, children: spans);
  }

  // HTML lightweight tokenizer
  final htmlPattern = RegExp(
    r'(<!--[\s\S]*?-->)|(</?[a-zA-Z0-9:-]+)|(\s+[a-zA-Z0-9:-]+=)("[^"]*"|'
    r"'[^']*')|(/?>)",
  );
  var cursor = 0;
  for (final m in htmlPattern.allMatches(source)) {
    if (m.start > cursor) {
      spans.add(TextSpan(text: source.substring(cursor, m.start)));
    }
    if (m.group(1) != null) {
      spans.add(
        TextSpan(
          text: m.group(1),
          style: TextStyle(color: tokens.inkMuted, fontStyle: FontStyle.italic),
        ),
      );
    } else if (m.group(2) != null) {
      spans.add(
        TextSpan(
          text: m.group(2),
          style: TextStyle(
            color: tokens.accentPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    } else if (m.group(3) != null) {
      spans.add(
        TextSpan(
          text: m.group(3),
          style: TextStyle(color: tokens.accentAi),
        ),
      );
      if (m.group(4) != null) {
        spans.add(
          TextSpan(
            text: m.group(4),
            style: TextStyle(color: tokens.semanticPositive),
          ),
        );
      }
    } else if (m.group(5) != null) {
      spans.add(
        TextSpan(
          text: m.group(5),
          style: TextStyle(
            color: tokens.accentPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }
    cursor = m.end;
  }
  if (cursor < source.length) {
    spans.add(TextSpan(text: source.substring(cursor)));
  }
  return TextSpan(style: baseStyle, children: spans);
}

/// Recessed editorial code / JSON / HTML specimen well with syntax highlighting,
/// one-click fullscreen expand sheet, optional Markdown toggle, and tactile copy.
class DebugCodeWell extends StatelessWidget {
  const DebugCodeWell({
    required this.content,
    super.key,
    this.title,
    this.badge,
    this.tone = DebugTone.neutral,
    this.syntax = DebugSyntaxKind.plain,
    this.maxHeight = 260,
    this.showCopy = true,
    this.expandable = true,
    this.allowMarkdown = false,
    this.textColor,
  });

  final String content;
  final String? title;
  final String? badge;
  final DebugTone tone;
  final DebugSyntaxKind syntax;
  final double? maxHeight;
  final bool showCopy;
  final bool expandable;
  final bool allowMarkdown;
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final palette = debugTonePalette(context, tone);
    final safe = DiagnosticText.redact(content);
    final baseStyle = type.metaMono.copyWith(
      fontSize: 11.5,
      height: 1.54,
      color: textColor ?? tokens.inkPrimary,
    );

    final body = syntax == DebugSyntaxKind.plain
        ? SelectableText(safe, style: baseStyle)
        : SelectableText.rich(
            _buildHighlightedSpan(
              safe,
              syntax: syntax,
              baseStyle: baseStyle,
              tokens: tokens,
            ),
          );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.bgCanvas,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(
          color: tone == DebugTone.neutral
              ? tokens.borderSubtle
              : palette.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (title != null || badge != null || showCopy)
            Container(
              padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
              decoration: BoxDecoration(
                color: tokens.bgSubtle.withValues(
                  alpha: tokens.isDark ? 0.65 : 0.72,
                ),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(DejavuThemeTokens.rSm - 1),
                ),
                border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      if (title != null)
                        Text(
                          title!,
                          style: type.microCaps.copyWith(
                            fontSize: 10,
                            color: tone == DebugTone.neutral
                                ? tokens.inkSecondary
                                : palette.fg,
                          ),
                        ),
                      if (badge != null) DebugBadge(label: badge!, tone: tone),
                    ],
                  ),
                  if (showCopy)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (expandable && safe.length > 80) ...<Widget>[
                          Tooltip(
                            message: '全屏放大检视与全文搜索',
                            child: InkWell(
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rXs,
                              ),
                              onTap: () => showDebugText(
                                context,
                                title ?? '完整内容预览',
                                safe,
                                syntax: syntax,
                                allowMarkdown: allowMarkdown,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(5),
                                child: Icon(
                                  FLucideIcons.maximize2,
                                  size: 13,
                                  color: tokens.inkSecondary,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                        ],
                        DebugCopyButton(value: safe, label: '复制'),
                      ],
                    ),
                ],
              ),
            ),
          if (maxHeight != null)
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight!),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(10),
                child: body,
              ),
            )
          else
            Padding(padding: const EdgeInsets.all(10), child: body),
        ],
      ),
    );
  }
}

/// Hairline-separated key-value ledger safe for narrow 320px/1.5x layouts.
class DebugKvLedger extends StatelessWidget {
  const DebugKvLedger({required this.entries, super.key});

  final List<({String label, String value, DebugTone? tone})> entries;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (var i = 0; i < entries.length; i++) ...<Widget>[
          if (i > 0) Divider(height: 1, color: tokens.borderSubtle),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7.5),
            child: entries[i].tone == null && entries[i].value.length > 34
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        entries[i].label,
                        style: type.uiLabel.copyWith(
                          fontSize: 11.5,
                          color: tokens.inkSecondary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      SelectableText(
                        DiagnosticText.redact(entries[i].value),
                        style: type.metaMono.copyWith(
                          fontSize: 11.5,
                          color: tokens.inkPrimary,
                          height: 1.4,
                        ),
                      ),
                    ],
                  )
                : Wrap(
                    spacing: 10,
                    runSpacing: 3,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      Text(
                        entries[i].label,
                        style: type.uiLabel.copyWith(
                          fontSize: 12,
                          color: tokens.inkSecondary,
                        ),
                      ),
                      if (entries[i].tone != null)
                        DebugBadge(
                          label: entries[i].value,
                          tone: entries[i].tone!,
                        )
                      else
                        SelectableText(
                          DiagnosticText.redact(entries[i].value),
                          style: type.metaMono.copyWith(
                            fontSize: 11.5,
                            color: tokens.inkPrimary,
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ],
    );
  }
}

/// Structured semantic diff card comparing before/after reparse field values.
class DebugDiffEntryCard extends StatelessWidget {
  const DebugDiffEntryCard({
    required this.postId,
    required this.changes,
    super.key,
  });

  final String postId;
  final List<({String field, String before, String after})> changes;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final changed = changes.isNotEmpty;
    final afterPalette = debugTonePalette(context, DebugTone.trade);

    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: tokens.bgCanvas,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(
          color: changed
              ? debugTonePalette(context, DebugTone.warn).border
              : tokens.borderSubtle,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 6,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(
                'post_id · $postId',
                style: type.metaMono.copyWith(
                  fontWeight: FontWeight.w700,
                  color: tokens.inkPrimary,
                ),
              ),
              DebugBadge(
                label: changed ? '${changes.length} 项字段变化' : '无变化',
                tone: changed ? DebugTone.warn : DebugTone.trade,
              ),
            ],
          ),
          if (changed) ...<Widget>[
            const SizedBox(height: 8),
            for (var i = 0; i < changes.length; i++) ...<Widget>[
              if (i > 0) const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: tokens.bgSurface,
                  borderRadius: BorderRadius.circular(
                    DejavuThemeTokens.rXs + 2,
                  ),
                  border: Border.all(color: tokens.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      changes[i].field,
                      style: type.microCaps.copyWith(
                        fontSize: 9.5,
                        color: tokens.accentPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.bgSubtle,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rXs,
                        ),
                      ),
                      child: SelectableText(
                        '− ${DiagnosticText.preview(DiagnosticText.redact(changes[i].before), maxBytes: 240)}',
                        style: type.metaMono.copyWith(
                          fontSize: 11,
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: afterPalette.bg,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rXs,
                        ),
                        border: Border.all(color: afterPalette.border),
                      ),
                      child: SelectableText(
                        '+ ${DiagnosticText.preview(DiagnosticText.redact(changes[i].after), maxBytes: 240)}',
                        style: type.metaMono.copyWith(
                          fontSize: 11,
                          color: afterPalette.fg,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// Subtle inline status callout strip for action outcomes and safety notes.
class DebugNoticeStrip extends StatelessWidget {
  const DebugNoticeStrip({
    required this.message,
    super.key,
    this.tone = DebugTone.trade,
    this.icon,
  });

  final String message;
  final DebugTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final palette = debugTonePalette(context, tone);
    final type = DejavuTypography.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: palette.bg,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            icon ??
                switch (tone) {
                  DebugTone.trade => FLucideIcons.checkCheck,
                  DebugTone.warn => FLucideIcons.triangleAlert,
                  DebugTone.danger => FLucideIcons.shieldAlert,
                  DebugTone.ai => FLucideIcons.sparkles,
                  _ => FLucideIcons.info,
                },
            size: 14,
            color: palette.fg,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SelectableText(
              DiagnosticText.redact(message),
              style: type.metaMono.copyWith(
                fontSize: 11.5,
                color: palette.fg,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<bool> confirmDebug(
  BuildContext context,
  String operation, {
  String? detail,
}) async =>
    await showEditorialAdaptiveSheet<bool>(
      context: context,
      desktopMaxWidth: 420,
      builder: (c, isDialog) {
        final tokens = DejavuThemeTokens.of(c);
        final type = DejavuTypography.of(c);
        final dangerPalette = debugTonePalette(c, DebugTone.danger);
        return EditorialSheetContainer(
          isDialog: isDialog,
          title: operation,
          subtitle: '安全级调试操作确认',
          trailing: Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: dangerPalette.bg,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(color: dangerPalette.border),
            ),
            child: Icon(
              FLucideIcons.shieldAlert,
              size: 14,
              color: dangerPalette.fg,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                detail ??
                    '此操作仅作用于可恢复缓存或受控探针，永不修改阅读进度、足迹统计、AI 摘要、每日简报与 Token 账本。',
                style: type.quoteBody.copyWith(
                  fontSize: 12.5,
                  color: tokens.inkSecondary,
                ),
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: <Widget>[
                  EditorialButton(
                    label: '取消',
                    compact: true,
                    variant: EditorialButtonVariant.subtle,
                    onPressed: () => Navigator.pop(c, false),
                  ),
                  EditorialButton(
                    label: '确认执行',
                    icon: FLucideIcons.check,
                    compact: true,
                    variant: EditorialButtonVariant.primary,
                    onPressed: () {
                      unawaited(HapticFeedback.mediumImpact());
                      Navigator.pop(c, true);
                    },
                  ),
                ],
              ),
            ],
          ),
        );
      },
    ) ??
    false;

Future<void> showDebugText(
  BuildContext context,
  String title,
  String value, {
  Future<String> Function()? save,
  DebugSyntaxKind syntax = DebugSyntaxKind.json,
  bool allowMarkdown = false,
  String? secondaryCopyLabel,
  String? secondaryCopyValue,
}) => showEditorialAdaptiveSheet<void>(
  context: context,
  desktopMaxWidth: 860,
  builder: (c, isDialog) => _DebugTextSheetBody(
    title: title,
    value: value,
    isDialog: isDialog,
    save: save,
    syntax: syntax,
    allowMarkdown: allowMarkdown,
    secondaryCopyLabel: secondaryCopyLabel,
    secondaryCopyValue: secondaryCopyValue,
  ),
);

class _DebugTextSheetBody extends StatefulWidget {
  const _DebugTextSheetBody({
    required this.title,
    required this.value,
    required this.isDialog,
    required this.syntax,
    required this.allowMarkdown,
    this.save,
    this.secondaryCopyLabel,
    this.secondaryCopyValue,
  });

  final String title;
  final String value;
  final bool isDialog;
  final DebugSyntaxKind syntax;
  final bool allowMarkdown;
  final Future<String> Function()? save;
  final String? secondaryCopyLabel;
  final String? secondaryCopyValue;

  @override
  State<_DebugTextSheetBody> createState() => _DebugTextSheetBodyState();
}

class _DebugTextSheetBodyState extends State<_DebugTextSheetBody> {
  bool _saving = false;
  String? _savedStatus;
  bool _saveFailed = false;
  bool _renderMarkdown = false;
  String _search = '';

  Future<void> _saveFile() async {
    final fn = widget.save;
    if (fn == null || _saving) return;
    setState(() {
      _saving = true;
      _savedStatus = null;
      _saveFailed = false;
    });
    try {
      final path = await fn();
      if (!mounted) return;
      unawaited(HapticFeedback.lightImpact());
      setState(() {
        _saving = false;
        _savedStatus = '已保存至 $path';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveFailed = true;
        _savedStatus = '保存失败 · $e';
      });
    }
  }

  TextSpan _buildSearchHighlightedSpan(
    String source,
    String query, {
    required TextStyle baseStyle,
    required DejavuThemeTokens tokens,
  }) {
    final q = query.trim();
    if (q.isEmpty) {
      return widget.syntax == DebugSyntaxKind.plain
          ? TextSpan(text: source, style: baseStyle)
          : _buildHighlightedSpan(
              source,
              syntax: widget.syntax,
              baseStyle: baseStyle,
              tokens: tokens,
            );
    }
    final lower = source.toLowerCase();
    final lowerQ = q.toLowerCase();
    final spans = <InlineSpan>[];
    var cursor = 0;
    while (cursor < source.length) {
      final hit = lower.indexOf(lowerQ, cursor);
      if (hit < 0) {
        spans.add(TextSpan(text: source.substring(cursor)));
        break;
      }
      if (hit > cursor) {
        spans.add(TextSpan(text: source.substring(cursor, hit)));
      }
      spans.add(
        TextSpan(
          text: source.substring(hit, hit + q.length),
          style: TextStyle(
            backgroundColor: tokens.accentAiSoft,
            color: tokens.accentAi,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
      cursor = hit + q.length;
    }
    return TextSpan(style: baseStyle, children: spans);
  }

  int _countMatches(String source, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return 0;
    final lower = source.toLowerCase();
    var count = 0;
    var pos = 0;
    while (true) {
      final idx = lower.indexOf(q, pos);
      if (idx < 0) break;
      count++;
      pos = idx + q.length;
    }
    return count;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final screenH = MediaQuery.sizeOf(context).height;
    final maxCodeH = (screenH * 0.54).clamp(180.0, 520.0);
    final safe = DiagnosticText.redact(widget.value);
    final matches = _countMatches(safe, _search);

    return EditorialSheetContainer(
      isDialog: widget.isDialog,
      title: widget.title,
      subtitle: 'REDACTION VERIFIED · ZERO SECRETS',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: <Widget>[
              if (widget.allowMarkdown)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    DebugFilterPill(
                      label: '纯文本 / 源码',
                      selected: !_renderMarkdown,
                      tone: DebugTone.ai,
                      onTap: () => setState(() => _renderMarkdown = false),
                    ),
                    DebugFilterPill(
                      label: 'Markdown 渲染',
                      selected: _renderMarkdown,
                      tone: DebugTone.ai,
                      onTap: () => setState(() => _renderMarkdown = true),
                    ),
                  ],
                ),
              if (!_renderMarkdown && _search.trim().isNotEmpty)
                DebugBadge(
                  label: '命中 $matches 处',
                  tone: matches > 0 ? DebugTone.ai : DebugTone.warn,
                ),
            ],
          ),
          if (!_renderMarkdown) ...<Widget>[
            const SizedBox(height: 8),
            DebugInputField(
              label: '全文检索',
              hint: '输入关键词高亮定位…',
              icon: FLucideIcons.search,
              ai: true,
              onChanged: (v) => setState(() => _search = v),
            ),
          ],
          const SizedBox(height: 10),
          if (_renderMarkdown)
            Container(
              constraints: BoxConstraints(maxHeight: maxCodeH),
              decoration: BoxDecoration(
                color: tokens.bgCanvas,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                border: Border.all(color: tokens.accentAiBorder),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(14),
                child: AiEditorialMarkdownView(
                  markdown: safe,
                  enableHoverPopover: false,
                ),
              ),
            )
          else
            Container(
              constraints: BoxConstraints(maxHeight: maxCodeH),
              decoration: BoxDecoration(
                color: tokens.bgCanvas,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                border: Border.all(color: tokens.accentAiBorder),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: SelectableText.rich(
                  _buildSearchHighlightedSpan(
                    safe,
                    _search,
                    baseStyle: type.metaMono.copyWith(
                      fontSize: 11.5,
                      height: 1.54,
                      color: tokens.inkPrimary,
                    ),
                    tokens: tokens,
                  ),
                ),
              ),
            ),
          if (_savedStatus != null) ...<Widget>[
            const SizedBox(height: 10),
            DebugNoticeStrip(
              message: _savedStatus!,
              tone: _saveFailed ? DebugTone.danger : DebugTone.trade,
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            children: <Widget>[
              DebugCopyButton(value: safe, label: '复制原文'),
              if (widget.secondaryCopyLabel != null &&
                  widget.secondaryCopyValue != null)
                DebugCopyButton(
                  value: widget.secondaryCopyValue!,
                  label: widget.secondaryCopyLabel!,
                ),
              if (widget.save != null)
                EditorialButton(
                  label: _saving ? '保存中…' : '保存 JSON 文件',
                  icon: FLucideIcons.download,
                  compact: true,
                  variant: EditorialButtonVariant.ai,
                  onPressed: _saving ? null : _saveFile,
                ),
              EditorialButton(
                label: '关闭',
                compact: true,
                variant: EditorialButtonVariant.subtle,
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class DebugResult<T> extends StatelessWidget {
  const DebugResult(this.future, this.render, {super.key});
  final Future<T> future;
  final Widget Function(T) render;

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: future,
    builder: (c, s) {
      if (s.hasError) {
        return DebugNoticeStrip(
          message: s.error.toString(),
          tone: DebugTone.danger,
        );
      }
      if (s.connectionState != ConnectionState.done) {
        final tokens = DejavuThemeTokens.of(c);
        final type = DejavuTypography.of(c);
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(FLucideIcons.loader, size: 13, color: tokens.inkMuted),
              const SizedBox(width: 7),
              Text(
                '读取中…',
                style: type.metaMono.copyWith(color: tokens.inkMuted),
              ),
            ],
          ),
        );
      }
      return render(s.requireData);
    },
  );
}

/// Build potentially large HTML, JSON or stack text only while a trace is open.
class DebugDisclosure extends StatefulWidget {
  const DebugDisclosure({
    required super.key,
    required this.title,
    required this.subtitle,
    required this.details,
    this.leading,
    this.trailing,
    this.accentTone = DebugTone.neutral,
  });

  final Widget title;
  final Widget subtitle;
  final Widget? leading;
  final Widget? trailing;
  final DebugTone accentTone;
  final List<Widget> Function() details;

  @override
  State<DebugDisclosure> createState() => _Disclosure();
}

class _Disclosure extends State<DebugDisclosure> {
  bool expanded = false;
  bool hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final palette = debugTonePalette(context, widget.accentTone);
    final borderColor = expanded
        ? (widget.accentTone == DebugTone.neutral
              ? tokens.borderStrong
              : palette.border)
        : (hovered ? tokens.borderStrong : tokens.borderSubtle);

    return Padding(
      padding: const EdgeInsets.only(top: 7),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => hovered = true),
        onExit: (_) => setState(() => hovered = false),
        child: AnimatedContainer(
          duration: DejavuMotion.micro(context),
          curve: DejavuMotion.microCurve,
          decoration: BoxDecoration(
            color: expanded
                ? tokens.bgCanvas
                : (hovered ? tokens.bgSubtle : tokens.bgSurface),
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            border: Border.all(color: borderColor),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            child: DecoratedBox(
              decoration: widget.accentTone == DebugTone.neutral
                  ? const BoxDecoration()
                  : BoxDecoration(
                      border: Border(
                        left: BorderSide(
                          color: expanded || hovered
                              ? palette.fg
                              : palette.fg.withValues(alpha: 0.45),
                          width: 2.5,
                        ),
                      ),
                    ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Semantics(
                    button: true,
                    expanded: expanded,
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () {
                          unawaited(HapticFeedback.selectionClick());
                          setState(() => expanded = !expanded);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 9,
                          ),
                          child: LayoutBuilder(
                            builder: (ctx, box) {
                              final narrowHeader =
                                  box.maxWidth < 300 && widget.leading != null;
                              if (narrowHeader) {
                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: <Widget>[
                                    Row(
                                      children: <Widget>[
                                        Flexible(child: widget.leading!),
                                        const Spacer(),
                                        if (widget.trailing !=
                                            null) ...<Widget>[
                                          widget.trailing!,
                                          const SizedBox(width: 6),
                                        ],
                                        AnimatedRotation(
                                          turns: expanded ? 0.5 : 0.0,
                                          duration: DejavuMotion.micro(context),
                                          curve: DejavuMotion.microCurve,
                                          child: Icon(
                                            FLucideIcons.chevronDown,
                                            size: 15,
                                            color: expanded || hovered
                                                ? tokens.inkPrimary
                                                : tokens.inkSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    widget.title,
                                    const SizedBox(height: 3),
                                    widget.subtitle,
                                  ],
                                );
                              }
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  if (widget.leading != null) ...<Widget>[
                                    Padding(
                                      padding: const EdgeInsets.only(top: 1),
                                      child: widget.leading!,
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        widget.title,
                                        const SizedBox(height: 3),
                                        widget.subtitle,
                                      ],
                                    ),
                                  ),
                                  if (widget.trailing != null) ...<Widget>[
                                    const SizedBox(width: 8),
                                    widget.trailing!,
                                  ],
                                  const SizedBox(width: 6),
                                  AnimatedRotation(
                                    turns: expanded ? 0.5 : 0.0,
                                    duration: DejavuMotion.micro(context),
                                    curve: DejavuMotion.microCurve,
                                    child: Icon(
                                      FLucideIcons.chevronDown,
                                      size: 15,
                                      color: expanded || hovered
                                          ? tokens.inkPrimary
                                          : tokens.inkSecondary,
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (expanded) ...<Widget>[
                    Divider(height: 1, color: tokens.borderSubtle),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(11, 10, 11, 11),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: widget.details(),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
