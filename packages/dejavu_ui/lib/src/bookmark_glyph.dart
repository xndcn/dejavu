import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Optical precision bookmark glyph matching Lucide `bookmark` geometry
/// (`1.5px` stroke weight in a 24×24 viewBox) with crisp filled & annotated
/// states derived strictly from [DejavuThemeTokens].
///
/// States:
/// - `saved == false`: 1.5px hollow stroke (`inkMuted @ 0.62`, hovered `inkPrimary`)
/// - `saved == true`: solid `accentPrimary` fill (matching Lucide outline)
/// - `saved == true && hasNote == true`: solid `accentPrimary` fill + a 5px
///   `inkPrimary` ink-dot badge with a 1.2px surface cutout at bottom-right.
class EditorialBookmarkGlyph extends StatefulWidget {
  const EditorialBookmarkGlyph({
    super.key,
    required this.saved,
    this.hasNote = false,
    this.hovered = false,
    this.busy = false,
    this.size = 16,
    this.color,
    this.cutoutColor,
  });

  final bool saved;
  final bool hasNote;
  final bool hovered;
  final bool busy;
  final double size;
  final Color? color;
  final Color? cutoutColor;

  @override
  State<EditorialBookmarkGlyph> createState() => _EditorialBookmarkGlyphState();
}

class _EditorialBookmarkGlyphState extends State<EditorialBookmarkGlyph>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.busy) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant EditorialBookmarkGlyph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.busy && !oldWidget.busy) {
      _pulse.repeat(reverse: true);
    } else if (!widget.busy && oldWidget.busy) {
      _pulse
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final effectiveColor =
        widget.color ??
        (widget.saved
            ? tokens.accentPrimary
            : (widget.hovered
                  ? tokens.inkPrimary
                  : tokens.inkMuted.withValues(alpha: 0.62)));
    final effectiveCutout = widget.cutoutColor ?? tokens.bgSurface;

    Widget glyph = SizedBox(
      width: widget.size,
      height: widget.size,
      child: CustomPaint(
        painter: _BookmarkGlyphPainter(
          saved: widget.saved,
          hasNote: widget.saved && widget.hasNote,
          color: effectiveColor,
          dotColor: tokens.inkPrimary,
          cutoutColor: effectiveCutout,
        ),
      ),
    );

    if (!reduce) {
      glyph = AnimatedScale(
        scale: widget.saved ? 1.0 : 0.96,
        duration: DejavuMotion.micro(context),
        curve: DejavuMotion.standardCurve,
        child: glyph,
      );
    }

    if (widget.busy && !reduce) {
      return FadeTransition(
        opacity: Tween<double>(
          begin: 0.48,
          end: 1.0,
        ).animate(CurvedAnimation(parent: _pulse, curve: Curves.easeInOutSine)),
        child: glyph,
      );
    }

    return glyph;
  }
}

class _BookmarkGlyphPainter extends CustomPainter {
  const _BookmarkGlyphPainter({
    required this.saved,
    required this.hasNote,
    required this.color,
    required this.dotColor,
    required this.cutoutColor,
  });

  final bool saved;
  final bool hasNote;
  final Color color;
  final Color dotColor;
  final Color cutoutColor;

  @override
  void paint(Canvas canvas, Size size) {
    // Map Lucide 24x24 viewBox (`M19 21l-7-4-7 4V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v16z`)
    // proportionally into [size].
    final sx = size.width / 24.0;
    final sy = size.height / 24.0;
    double x(double v) => v * sx;
    double y(double v) => v * sy;

    final path = Path()
      ..moveTo(x(19), y(21))
      ..lineTo(x(12), y(17))
      ..lineTo(x(5), y(21))
      ..lineTo(x(5), y(5))
      ..arcToPoint(
        Offset(x(7), y(3)),
        radius: Radius.elliptical(x(2), y(2)),
        clockwise: true,
      )
      ..lineTo(x(17), y(3))
      ..arcToPoint(
        Offset(x(19), y(5)),
        radius: Radius.elliptical(x(2), y(2)),
        clockwise: true,
      )
      ..close();

    final strokeWidth = (1.5 * (size.width / 16.0)).clamp(1.25, 2.0);
    if (saved) {
      final fillPaint = Paint()
        ..color = color
        ..style = PaintingStyle.fill
        ..isAntiAlias = true;
      canvas.drawPath(path, fillPaint);
      // Thin matching stroke keeps silhouette crisp at sub-pixel DPRs.
      final edgePaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth * 0.65
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true;
      canvas.drawPath(path, edgePaint);
    } else {
      final strokePaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true;
      canvas.drawPath(path, strokePaint);
    }

    if (hasNote) {
      // Bottom-right 5px inkPrimary dot with 1.2px surface cutout ring.
      final dotRadius = (2.5 * (size.width / 16.0)).clamp(2.1, 3.0);
      final cutoutRadius = dotRadius + 1.2;
      final center = Offset(
        size.width - dotRadius * 0.85,
        size.height - dotRadius * 0.85,
      );
      canvas.drawCircle(
        center,
        cutoutRadius,
        Paint()
          ..color = cutoutColor
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
      canvas.drawCircle(
        center,
        dotRadius,
        Paint()
          ..color = dotColor
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BookmarkGlyphPainter oldDelegate) {
    return oldDelegate.saved != saved ||
        oldDelegate.hasNote != hasNote ||
        oldDelegate.color != color ||
        oldDelegate.dotColor != dotColor ||
        oldDelegate.cutoutColor != cutoutColor;
  }
}

/// Icon-only bookmark trigger button with expanded touch target, crisp hover
/// surface, Tooltip, and Semantics — strictly zero visible text label.
///
/// When [visualSize] is supplied, the button's layout footprint is tightly
/// clamped to `visualSize × visualSize` (so adjacent `#floor` labels sit within
/// `4–6px` of the glyph) while its hit-test box still expands outwards to at
/// least [minTargetSize] (`>= 38–40dp`).
class EditorialBookmarkIconButton extends StatefulWidget {
  const EditorialBookmarkIconButton({
    super.key,
    required this.saved,
    required this.tooltip,
    required this.semanticsLabel,
    required this.onPressed,
    this.hasNote = false,
    this.busy = false,
    this.iconSize = 16,
    this.minTargetSize = 36,
    this.visualSize,
    this.cutoutColor,
  });

  final bool saved;
  final bool hasNote;
  final bool busy;
  final String tooltip;
  final String semanticsLabel;
  final VoidCallback? onPressed;
  final double iconSize;
  final double minTargetSize;
  final double? visualSize;
  final Color? cutoutColor;

  @override
  State<EditorialBookmarkIconButton> createState() =>
      _EditorialBookmarkIconButtonState();
}

class _EditorialBookmarkIconButtonState
    extends State<EditorialBookmarkIconButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final enabled = widget.onPressed != null && !widget.busy;
    final compactVisual = widget.visualSize;

    final glyphPill = Container(
      width: compactVisual,
      height: compactVisual,
      padding: compactVisual == null ? const EdgeInsets.all(6) : null,
      alignment: compactVisual == null ? null : Alignment.center,
      decoration: BoxDecoration(
        color: _hovered && enabled ? tokens.bgSubtle : Colors.transparent,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
      ),
      child: Opacity(
        opacity: widget.onPressed == null && !widget.busy ? 0.45 : 1.0,
        child: EditorialBookmarkGlyph(
          saved: widget.saved,
          hasNote: widget.hasNote,
          hovered: _hovered && enabled,
          busy: widget.busy,
          size: widget.iconSize,
          cutoutColor: widget.cutoutColor,
        ),
      ),
    );

    final Widget hitTarget = compactVisual != null
        ? _ExpandedHitTestBox(
            minHitSize: widget.minTargetSize,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: enabled ? widget.onPressed : null,
              child: glyphPill,
            ),
          )
        : GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: enabled ? widget.onPressed : null,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: widget.minTargetSize,
                minHeight: widget.minTargetSize,
              ),
              child: Center(child: glyphPill),
            ),
          );

    return Semantics(
      button: true,
      toggled: widget.saved,
      enabled: enabled,
      label: widget.semanticsLabel,
      child: Tooltip(
        message: widget.tooltip,
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: hitTarget,
        ),
      ),
    );
  }
}

class _ExpandedHitTestBox extends SingleChildRenderObjectWidget {
  const _ExpandedHitTestBox({required this.minHitSize, required super.child});

  final double minHitSize;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderExpandedHitTestBox(minHitSize: minHitSize);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderExpandedHitTestBox renderObject,
  ) {
    renderObject.minHitSize = minHitSize;
  }
}

class _RenderExpandedHitTestBox extends RenderProxyBox {
  _RenderExpandedHitTestBox({required double minHitSize})
    : _minHitSize = minHitSize;

  double _minHitSize;
  double get minHitSize => _minHitSize;
  set minHitSize(double value) {
    if (_minHitSize == value) return;
    _minHitSize = value;
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final padX = math.max(0.0, (_minHitSize - size.width) / 2);
    final padY = math.max(0.0, (_minHitSize - size.height) / 2);
    final expanded = Rect.fromLTRB(
      -padX,
      -padY,
      size.width + padX,
      size.height + padY,
    );
    if (!expanded.contains(position)) return false;
    final clamped = Offset(
      position.dx.clamp(0.0, math.max(0.0, size.width - 0.01)),
      position.dy.clamp(0.0, math.max(0.0, size.height - 0.01)),
    );
    if (hitTestChildren(result, position: clamped) || hitTestSelf(position)) {
      result.add(BoxHitTestEntry(this, position));
      return true;
    }
    return false;
  }
}
