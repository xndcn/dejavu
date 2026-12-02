import 'dart:math';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import 'feed_velocity.dart';

/// Frameless Tufte-style miniature sparkline used inside C1 velocity rows and
/// enlarged inside the snapshot inspection sheet.
///
/// - Measured (`points.length >= 2`): crisp hairline polyline with round caps
///   and a solid terminal dot.
/// - Cold-start / unmeasured: honest horizontal dashed baseline with a hollow
///   terminal ring (filled with [hollowCenterColor]) so trend curves are never
///   fabricated.
class FeedVelocitySparkline extends StatelessWidget {
  const FeedVelocitySparkline({
    required this.measured,
    required this.points,
    required this.color,
    required this.hollowCenterColor,
    super.key,
    this.width = 34,
    this.height = 12,
    this.strokeWidth = 1.4,
    this.dotRadius = 1.9,
  });

  final bool measured;
  final List<double> points;
  final Color color;
  final Color hollowCenterColor;
  final double width;
  final double height;
  final double strokeWidth;
  final double dotRadius;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: width,
        height: height,
        child: CustomPaint(
          painter: _FeedVelocitySparklinePainter(
            measured: measured,
            points: points,
            color: color,
            hollowCenterColor: hollowCenterColor,
            strokeWidth: strokeWidth,
            dotRadius: dotRadius,
          ),
        ),
      ),
    );
  }
}

class _FeedVelocitySparklinePainter extends CustomPainter {
  const _FeedVelocitySparklinePainter({
    required this.measured,
    required this.points,
    required this.color,
    required this.hollowCenterColor,
    required this.strokeWidth,
    required this.dotRadius,
  });

  final bool measured;
  final List<double> points;
  final Color color;
  final Color hollowCenterColor;
  final double strokeWidth;
  final double dotRadius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final padX = dotRadius + strokeWidth * 0.5;
    final padY = dotRadius + strokeWidth * 0.5;
    final left = padX;
    final right = max(left, size.width - padX);
    final top = padY;
    final bottom = max(top, size.height - padY);
    final midY = (top + bottom) * 0.5;

    if (!measured || points.length < 2) {
      // Honest dashed horizontal baseline + hollow terminal ring.
      final dashPaint = Paint()
        ..color = color.withValues(alpha: color.a * 0.72)
        ..strokeWidth = strokeWidth * 0.85
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      const dashLen = 2.6;
      const gapLen = 2.4;
      var x = left;
      final lineEnd = max(left, right - dotRadius - 1.0);
      while (x < lineEnd) {
        final next = min(x + dashLen, lineEnd);
        canvas.drawLine(Offset(x, midY), Offset(next, midY), dashPaint);
        x += dashLen + gapLen;
      }

      final fillPaint = Paint()
        ..color = hollowCenterColor
        ..style = PaintingStyle.fill;
      final ringPaint = Paint()
        ..color = color
        ..strokeWidth = strokeWidth * 0.9
        ..style = PaintingStyle.stroke;
      final center = Offset(right, midY);
      canvas.drawCircle(center, dotRadius, fillPaint);
      canvas.drawCircle(center, dotRadius, ringPaint);
      return;
    }

    var minVal = points.first;
    var maxVal = points.first;
    for (final v in points) {
      if (v < minVal) minVal = v;
      if (v > maxVal) maxVal = v;
    }
    final span = maxVal - minVal;
    final usableW = right - left;
    final usableH = bottom - top;
    final stepX = points.length > 1 ? usableW / (points.length - 1) : 0.0;

    final path = Path();
    var lastOffset = Offset(left, midY);
    for (var i = 0; i < points.length; i++) {
      final x = left + stepX * i;
      final double y;
      if (span <= 1e-6) {
        y = midY;
      } else {
        final norm = (points[i] - minVal) / span;
        y = bottom - norm * usableH;
      }
      final pt = Offset(x, y);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
      lastOffset = pt;
    }

    final linePaint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, linePaint);

    final dotPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    canvas.drawCircle(lastOffset, dotRadius, dotPaint);
  }

  @override
  bool shouldRepaint(covariant _FeedVelocitySparklinePainter oldDelegate) {
    if (oldDelegate.measured != measured ||
        oldDelegate.color != color ||
        oldDelegate.hollowCenterColor != hollowCenterColor ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.dotRadius != dotRadius ||
        oldDelegate.points.length != points.length) {
      return true;
    }
    for (var i = 0; i < points.length; i++) {
      if (oldDelegate.points[i] != points[i]) return true;
    }
    return false;
  }
}

/// Presents the adaptive snapshot telemetry sheet (centered desktop popover /
/// mobile bottom drawer) when tapping a velocity sparkline or rate in the feed.
Future<void> showFeedVelocityInspectSheet({
  required BuildContext context,
  required ThreadSummary thread,
  required FeedVelocityMetric metric,
  required String replyActionLabel,
  required VoidCallback onOpenThread,
  required VoidCallback onOpenReplies,
}) {
  return showEditorialAdaptiveSheet<void>(
    context: Navigator.of(context, rootNavigator: true).context,
    desktopMaxWidth: 420,
    builder: (ctx, isDialog) => _FeedVelocityInspectSheet(
      thread: thread,
      metric: metric,
      replyActionLabel: replyActionLabel,
      isDialog: isDialog,
      onOpenThread: () {
        Navigator.pop(ctx);
        onOpenThread();
      },
      onOpenReplies: () {
        Navigator.pop(ctx);
        onOpenReplies();
      },
    ),
  );
}

class _FeedVelocityInspectSheet extends StatelessWidget {
  const _FeedVelocityInspectSheet({
    required this.thread,
    required this.metric,
    required this.replyActionLabel,
    required this.isDialog,
    required this.onOpenThread,
    required this.onOpenReplies,
  });

  final ThreadSummary thread;
  final FeedVelocityMetric metric;
  final String replyActionLabel;
  final bool isDialog;
  final VoidCallback onOpenThread;
  final VoidCallback onOpenReplies;

  String _formatClock(DateTime utc) {
    final local = utc.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  /// Concise horizontal title shown in the adaptive sheet header so 2-line
  /// clamp keeps the sheet scannable without losing context.
  Widget _buildSheetHeader(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    BuildContext context,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                thread.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: type.sectionHeading.copyWith(fontSize: 16),
              ),
              const SizedBox(height: 3),
              Text(
                '#${metric.rankLabel} · ${thread.authorName} · ${metric.window.label} 窗口',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.metaMono.copyWith(
                  color: tokens.inkMuted,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ),
        if (isDialog) ...<Widget>[
          const SizedBox(width: 4),
          IconButton(
            tooltip: '关闭 (Esc)',
            visualDensity: VisualDensity.compact,
            onPressed: () => Navigator.of(context).maybePop(),
            icon: Icon(FLucideIcons.x, size: 17, color: tokens.inkSecondary),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final statusColor = metric.measured
        ? tokens.semanticPositive
        : tokens.semanticWarning;
    final statusBg = metric.measured
        ? tokens.semanticPositiveSoft
        : tokens.semanticWarningSoft;
    final statusBorder = metric.measured
        ? tokens.semanticPositiveBorder
        : tokens.semanticWarningBorder;
    final sparkColor = metric.isSurging
        ? tokens.accentPrimary
        : tokens.inkSecondary;

    final allSnapshots = metric.snapshots;
    final visibleStart = max(0, allSnapshots.length - 5);
    final visibleSnapshots = allSnapshots.sublist(visibleStart);

    return SingleChildScrollView(
      child: EditorialSheetContainer(
        isDialog: isDialog,
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _buildSheetHeader(tokens, type, context),
              const SizedBox(height: 14),
              // 1. Source status badge + enlarged Tufte sparkline
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: statusBg,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rPill,
                          ),
                          border: Border.all(color: statusBorder),
                        ),
                        child: Text(
                          metric.measured ? '● 双快照差分实测' : '◌ 单点采样 · 存活均值估算',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.uiLabel.copyWith(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: statusColor,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FeedVelocitySparkline(
                    key: const Key('velocity_sheet_sparkline'),
                    measured: metric.measured,
                    points: metric.sparkPoints,
                    color: sparkColor,
                    hollowCenterColor: tokens.bgSurface,
                    width: 72,
                    height: 22,
                    strokeWidth: 1.7,
                    dotRadius: 2.5,
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // 2. Three equal-width monospaced KPI cells on bgCanvas paper
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(
                      child: _KpiPaperCell(
                        label: '当前增速',
                        value: metric.rateLabel,
                        valueColor: tokens.accentPrimary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _KpiPaperCell(
                        label: '观测增量',
                        value: metric.deltaSummaryLabel,
                        valueColor: tokens.inkPrimary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _KpiPaperCell(
                        label: '累计回复',
                        value: '${thread.replyCount} 楼',
                        valueColor: tokens.inkPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 3. Snapshot sampling timeline (up to latest 5 samples)
              Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(
                  color: tokens.bgCanvas,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  border: Border.all(color: tokens.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Icon(
                          FLucideIcons.activity,
                          size: 12.5,
                          color: tokens.inkSecondary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            metric.measured
                                ? '快照采样时间轴（最近 ${visibleSnapshots.length} 次）'
                                : '采样说明',
                            style: type.uiLabel.copyWith(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.inkSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (metric.measured) ...<Widget>[
                      for (var i = 0; i < visibleSnapshots.length; i++) ...[
                        _SnapshotTimelineRow(
                          timeText: _formatClock(visibleSnapshots[i].timestamp),
                          replyText: '${visibleSnapshots[i].replyCount} 回',
                          deltaText: _formatStepDelta(
                            previous: visibleStart + i > 0
                                ? allSnapshots[visibleStart + i - 1]
                                : null,
                            current: visibleSnapshots[i],
                          ),
                          isLatest: i == visibleSnapshots.length - 1,
                        ),
                        if (i < visibleSnapshots.length - 1)
                          Divider(height: 10, color: tokens.borderSubtle),
                      ],
                    ] else ...<Widget>[
                      Text(
                        '当前仅有 ${allSnapshots.length} 条本地快照，按发帖以来的存活时长均值估算回复速度；再次刷新版块后即可获得实测差分。',
                        style: type.quoteBody.copyWith(
                          fontSize: 12,
                          color: tokens.inkSecondary,
                          height: 1.5,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Divider(height: 1, color: tokens.borderSubtle),
                    const SizedBox(height: 7),
                    Text(
                      '零 LLM Token · 本地采样计算',
                      style: type.metaMono.copyWith(
                        fontSize: 10.5,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 4. Dual action buttons
              Row(
                children: <Widget>[
                  Expanded(
                    child: EditorialButton(
                      key: const Key('velocity_sheet_open_thread'),
                      label: '打开主题',
                      icon: FLucideIcons.bookOpen,
                      variant: EditorialButtonVariant.primary,
                      onPressed: onOpenThread,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: EditorialButton(
                      key: const Key('velocity_sheet_open_replies'),
                      label: replyActionLabel,
                      icon: FLucideIcons.arrowDownToLine,
                      variant: EditorialButtonVariant.subtle,
                      onPressed: onOpenReplies,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatStepDelta({
    required ThreadStatPoint? previous,
    required ThreadStatPoint current,
  }) {
    if (previous == null) return '基线采样';
    final dReplies = max(0, current.replyCount - previous.replyCount);
    final dMinutes = current.timestamp.difference(previous.timestamp).inMinutes;
    if (dMinutes <= 0) return '+$dReplies';
    final rate = dReplies / max(1 / 60.0, dMinutes / 60.0);
    return '+$dReplies (+${rate.toStringAsFixed(1)}/h)';
  }
}

class _KpiPaperCell extends StatelessWidget {
  const _KpiPaperCell({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: tokens.bgCanvas,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: type.uiLabel.copyWith(
              fontSize: 10.5,
              color: tokens.inkMuted,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              softWrap: false,
              style: type.metaMono.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: valueColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SnapshotTimelineRow extends StatelessWidget {
  const _SnapshotTimelineRow({
    required this.timeText,
    required this.replyText,
    required this.deltaText,
    required this.isLatest,
  });

  final String timeText;
  final String replyText;
  final String deltaText;
  final bool isLatest;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Row(
      children: <Widget>[
        Text(
          timeText,
          style: type.metaMono.copyWith(
            fontSize: 11.5,
            fontWeight: isLatest ? FontWeight.w600 : FontWeight.w400,
            color: isLatest ? tokens.inkPrimary : tokens.inkSecondary,
          ),
        ),
        const SizedBox(width: 10),
        Text(
          replyText,
          style: type.metaMono.copyWith(
            fontSize: 11.5,
            color: tokens.inkSecondary,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            deltaText,
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: type.metaMono.copyWith(
              fontSize: 11,
              fontWeight: isLatest ? FontWeight.w600 : FontWeight.w400,
              color: isLatest ? tokens.accentPrimary : tokens.inkMuted,
            ),
          ),
        ),
      ],
    );
  }
}
