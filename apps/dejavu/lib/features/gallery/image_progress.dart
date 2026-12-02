import 'dart:math' as math;

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

const imageUpgradeDuration = Duration(milliseconds: 180);

Duration imageTransitionDuration(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : imageUpgradeDuration;

String? imagePercent(double? fraction) =>
    fraction == null ? null : '${(fraction * 100).floor()}%';

class PhotoBadge extends StatelessWidget {
  const PhotoBadge(this.label, {super.key, this.icon, this.onTap});

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: tokens.photoOverlayBackground,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
        border: Border.all(
          color: tokens.photoOverlayInk.withValues(alpha: .22),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: tokens.photoOverlayInk),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.metaMono.copyWith(
                color: tokens.photoOverlayInk,
                fontSize: 10,
              ),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return content;
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: MouseRegion(cursor: SystemMouseCursors.click, child: content),
      ),
    );
  }
}

/// Shared byte indicator. The only indeterminate animation is a small moving
/// segment, disabled when the platform requests reduced motion.
class ImageProgress extends StatefulWidget {
  const ImageProgress({
    super.key,
    this.fraction,
    this.ring = false,
    this.complete = false,
    this.animating = true,
  });

  final double? fraction;
  final bool ring, complete, animating;

  @override
  State<ImageProgress> createState() => _ImageProgressState();
}

class _ImageProgressState extends State<ImageProgress>
    with SingleTickerProviderStateMixin {
  late final _phase = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  void _sync() {
    if (widget.animating &&
        widget.fraction == null &&
        !widget.complete &&
        !MediaQuery.disableAnimationsOf(context)) {
      if (!_phase.isAnimating) _phase.repeat();
    } else {
      _phase.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(ImageProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    return TweenAnimationBuilder<double>(
      duration: imageTransitionDuration(context),
      tween: Tween(end: widget.fraction ?? 0),
      builder: (_, fraction, child) => CustomPaint(
        painter: _ProgressPainter(
          fraction: widget.fraction == null ? null : fraction,
          phase: _phase,
          ring: widget.ring,
          complete: widget.complete,
          accent: widget.complete
              ? tokens.semanticPositive
              : tokens.accentPrimary,
          track: widget.ring
              ? tokens.inkPrimary.withValues(alpha: .20)
              : tokens.photoProgressTrack,
        ),
        child: child,
      ),
      child: widget.ring
          ? SizedBox.square(
              dimension: 18,
              child: widget.complete
                  ? Icon(
                      FLucideIcons.check,
                      size: 10,
                      color: tokens.semanticPositive,
                    )
                  : null,
            )
          : const SizedBox(width: double.infinity, height: 2),
    );
  }
}

class _ProgressPainter extends CustomPainter {
  _ProgressPainter({
    required this.fraction,
    required this.phase,
    required this.ring,
    required this.complete,
    required this.accent,
    required this.track,
  }) : super(repaint: phase);

  final double? fraction;
  final Animation<double> phase;
  final bool ring, complete;
  final Color accent, track;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = track;
    if (ring) {
      final center = size.center(Offset.zero);
      final radius = size.shortestSide / 2 - 1;
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round;
      canvas.drawCircle(center, radius, paint);
      paint.color = accent;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        math.pi *
            (fraction == null && !complete ? -0.5 + 2 * phase.value : -0.5),
        2 * math.pi * (complete ? 1 : fraction ?? .26),
        false,
        paint,
      );
      return;
    }
    canvas.drawRect(Offset.zero & size, paint);
    paint.color = accent;
    if (fraction != null) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width * fraction!, size.height),
        paint,
      );
    } else {
      final width = size.width * .18;
      final left = (size.width - width) * phase.value;
      final area = Rect.fromLTWH(left, 0, width, size.height);
      paint.shader = LinearGradient(
        colors: [
          accent.withValues(alpha: 0),
          accent,
          accent.withValues(alpha: 0),
        ],
      ).createShader(area);
      canvas.drawRect(area, paint);
    }
  }

  @override
  bool shouldRepaint(_ProgressPainter oldDelegate) =>
      fraction != oldDelegate.fraction ||
      ring != oldDelegate.ring ||
      complete != oldDelegate.complete ||
      accent != oldDelegate.accent ||
      track != oldDelegate.track;
}
