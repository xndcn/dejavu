import 'dart:math';

import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';

/// Time window for local zero-token velocity ranking in the board feed.
enum FeedVelocityWindow {
  burst2h('近2h', Duration(hours: 2)),
  active24h('24h', Duration(hours: 24));

  const FeedVelocityWindow(this.label, this.duration);

  final String label;
  final Duration duration;
}

/// Threshold (replies/hour) above which an unread/active thread is highlighted
/// with `accentPrimary` in C1 "净界标尺" telemetry.
const double kFeedVelocitySurgeThreshold = 12.0;

/// Computed velocity telemetry for a single thread row.
final class FeedVelocityMetric {
  const FeedVelocityMetric({
    required this.rank,
    required this.repliesPerHour,
    required this.measured,
    required this.deltaReplies,
    required this.deltaHours,
    required this.sparkPoints,
    required this.snapshots,
    required this.window,
  });

  /// 1-based rank within the currently visible velocity ranking.
  final int rank;

  /// Replies per hour rounded to 1 decimal place for stable display & sorting.
  final double repliesPerHour;

  /// Whether computed from >= 2 snapshots inside the lookback window.
  /// When `false`, falls back honestly to lifetime average (`replyCount / lifeHours`).
  final bool measured;

  /// Reply count difference between first and last snapshot in window (0 if unmeasured).
  final int deltaReplies;

  /// Elapsed hours between first and last snapshot (clamped >= 0.5h; 0 if unmeasured).
  final double deltaHours;

  /// Normalized/raw trend points (length 2–6) for the Tufte sparkline; empty when unmeasured.
  final List<double> sparkPoints;

  /// Ascending stat snapshots within the active lookback window.
  final List<ThreadStatPoint> snapshots;

  /// Window under which this metric was calculated.
  final FeedVelocityWindow window;

  /// Whether this thread qualifies as rapidly surging.
  bool get isSurging => repliesPerHour >= kFeedVelocitySurgeThreshold;

  /// Two-digit zero-padded rank string (`01`, `02`, ..., `10`, ...).
  String get rankLabel => rank.toString().padLeft(2, '0');

  /// Compact monospaced rate string: `+28.4/h` when measured, `≈13.0/h` when estimated.
  String get rateLabel => measured
      ? '+${repliesPerHour.toStringAsFixed(1)}/h'
      : '≈${repliesPerHour.toStringAsFixed(1)}/h';

  /// Compact observed delta string for KPI display.
  String get deltaSummaryLabel {
    if (!measured) return '待下次采样';
    final hoursText = deltaHours >= 10
        ? deltaHours.toStringAsFixed(0)
        : deltaHours.toStringAsFixed(1);
    return '+$deltaReplies / ${hoursText}h';
  }

  FeedVelocityMetric withRank(int nextRank) => FeedVelocityMetric(
    rank: nextRank,
    repliesPerHour: repliesPerHour,
    measured: measured,
    deltaReplies: deltaReplies,
    deltaHours: deltaHours,
    sparkPoints: sparkPoints,
    snapshots: snapshots,
    window: window,
  );
}

/// Pair of a thread and its computed local velocity metric.
final class FeedVelocityEntry {
  const FeedVelocityEntry({required this.thread, required this.metric});

  final ThreadSummary thread;
  final FeedVelocityMetric metric;
}

/// Result of local velocity ranking computation.
final class FeedVelocityRanking {
  const FeedVelocityRanking({
    required this.window,
    required this.entries,
    required this.measuredCount,
    required this.computedAt,
  });

  final FeedVelocityWindow window;
  final List<FeedVelocityEntry> entries;
  final int measuredCount;
  final DateTime computedAt;

  /// Ranks a filtered subset (e.g., after applying unread-only) with contiguous 1..N ranks.
  List<FeedVelocityEntry> rankFiltered(bool Function(ThreadSummary) predicate) {
    final out = <FeedVelocityEntry>[];
    for (final entry in entries) {
      if (!predicate(entry.thread)) continue;
      out.add(
        FeedVelocityEntry(
          thread: entry.thread,
          metric: entry.metric.withRank(out.length + 1),
        ),
      );
    }
    return out;
  }
}

/// Pure local zero-token velocity calculator for the board feed.
abstract final class FeedVelocityCalculator {
  /// Computes sorted velocity entries from cached board candidates and their
  /// ascending stat snapshots.
  ///
  /// - Filters out `isSticky` threads and deduplicates by `thread.id`.
  /// - Measured (`snapshots.length >= 2`): first-to-last reply differential
  ///   over `max(0.5, elapsedHours)`.
  /// - Cold start (`snapshots.length < 2`): `thread.replyCount / max(1.0, lifeHours)`.
  /// - Stable descending sort by `repliesPerHour`, then `lastPostAt`, then `replyCount`, then `id`.
  static FeedVelocityRanking compute({
    required List<ThreadSummary> candidates,
    required Map<String, List<ThreadStatPoint>> snapshotsByThread,
    required FeedVelocityWindow window,
    DateTime? now,
  }) {
    final referenceNow = (now ?? DateTime.now()).toUtc();
    final seen = <String>{};
    final raw = <_SortableVelocityItem>[];

    for (final thread in candidates) {
      if (thread.isSticky || !seen.add(thread.id)) continue;

      final rawPoints =
          snapshotsByThread[thread.id] ?? const <ThreadStatPoint>[];
      final points = _sortedSnapshots(rawPoints);

      final bool measured;
      final int deltaReplies;
      final double deltaHours;
      final double rawRate;
      final List<double> sparkPoints;

      if (points.length >= 2) {
        measured = true;
        final first = points.first;
        final last = points.last;
        deltaReplies = max(0, last.replyCount - first.replyCount);
        deltaHours = max(
          0.5,
          last.timestamp.difference(first.timestamp).inMinutes / 60.0,
        );
        rawRate = deltaReplies / deltaHours;
        sparkPoints = buildSparkPoints(points);
      } else {
        measured = false;
        deltaReplies = 0;
        deltaHours = 0;
        final lifeHours = max(
          1.0,
          referenceNow.difference(thread.createdDate.toUtc()).inMinutes / 60.0,
        );
        rawRate = max(0, thread.replyCount) / lifeHours;
        sparkPoints = const <double>[];
      }

      final roundedRate = double.parse(rawRate.toStringAsFixed(1));
      raw.add(
        _SortableVelocityItem(
          thread: thread,
          measured: measured,
          repliesPerHour: roundedRate,
          rawRate: rawRate,
          deltaReplies: deltaReplies,
          deltaHours: deltaHours,
          sparkPoints: sparkPoints,
          snapshots: points,
        ),
      );
    }

    raw.sort((a, b) {
      final byRate = b.repliesPerHour.compareTo(a.repliesPerHour);
      if (byRate != 0) return byRate;
      final byRaw = b.rawRate.compareTo(a.rawRate);
      if (byRaw != 0) return byRaw;
      final byLastPost = b.thread.lastPostAt.compareTo(a.thread.lastPostAt);
      if (byLastPost != 0) return byLastPost;
      final byReplies = b.thread.replyCount.compareTo(a.thread.replyCount);
      if (byReplies != 0) return byReplies;
      return a.thread.id.compareTo(b.thread.id);
    });

    var measuredCount = 0;
    final entries = <FeedVelocityEntry>[];
    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      if (item.measured) measuredCount++;
      entries.add(
        FeedVelocityEntry(
          thread: item.thread,
          metric: FeedVelocityMetric(
            rank: i + 1,
            repliesPerHour: item.repliesPerHour,
            measured: item.measured,
            deltaReplies: item.deltaReplies,
            deltaHours: item.deltaHours,
            sparkPoints: item.sparkPoints,
            snapshots: item.snapshots,
            window: window,
          ),
        ),
      );
    }

    return FeedVelocityRanking(
      window: window,
      entries: List<FeedVelocityEntry>.unmodifiable(entries),
      measuredCount: measuredCount,
      computedAt: referenceNow,
    );
  }

  /// Builds 2–6 trend points for the Tufte sparkline from ascending snapshots.
  ///
  /// - If only 2 snapshots exist, returns 2 points reflecting the honest
  ///   reply-growth slope (`[0.0, deltaReplies.toDouble()]`) without fabricating
  ///   intermediate wobble.
  /// - If >= 3 snapshots exist, computes adjacent-interval instantaneous rates
  ///   (replies/hour) and downsamples to at most 6 points while preserving the
  ///   first and last interval rates.
  static List<double> buildSparkPoints(List<ThreadStatPoint> points) {
    if (points.length < 2) return const <double>[];
    if (points.length == 2) {
      final delta = max(0, points[1].replyCount - points[0].replyCount);
      return List<double>.unmodifiable(<double>[0.0, delta.toDouble()]);
    }

    final intervalRates = <double>[];
    for (var i = 1; i < points.length; i++) {
      final prev = points[i - 1];
      final curr = points[i];
      final dReplies = max(0, curr.replyCount - prev.replyCount);
      final dMinutes = curr.timestamp.difference(prev.timestamp).inMinutes;
      final dHours = max(1 / 60.0, dMinutes / 60.0);
      intervalRates.add(dReplies / dHours);
    }

    if (intervalRates.length <= 6) {
      return List<double>.unmodifiable(intervalRates);
    }

    // Evenly sample 6 points preserving first and last intervals.
    const target = 6;
    final sampled = <double>[];
    final lastIndex = intervalRates.length - 1;
    for (var i = 0; i < target; i++) {
      final pos = (i * lastIndex / (target - 1)).round().clamp(0, lastIndex);
      sampled.add(intervalRates[pos]);
    }
    return List<double>.unmodifiable(sampled);
  }

  static List<ThreadStatPoint> _sortedSnapshots(List<ThreadStatPoint> points) {
    if (points.length <= 1) return List<ThreadStatPoint>.unmodifiable(points);
    var alreadySorted = true;
    for (var i = 1; i < points.length; i++) {
      if (points[i].timestamp.isBefore(points[i - 1].timestamp)) {
        alreadySorted = false;
        break;
      }
    }
    if (alreadySorted) return List<ThreadStatPoint>.unmodifiable(points);
    final copy = List<ThreadStatPoint>.of(points)
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return List<ThreadStatPoint>.unmodifiable(copy);
  }
}

final class _SortableVelocityItem {
  const _SortableVelocityItem({
    required this.thread,
    required this.measured,
    required this.repliesPerHour,
    required this.rawRate,
    required this.deltaReplies,
    required this.deltaHours,
    required this.sparkPoints,
    required this.snapshots,
  });

  final ThreadSummary thread;
  final bool measured;
  final double repliesPerHour;
  final double rawRate;
  final int deltaReplies;
  final double deltaHours;
  final List<double> sparkPoints;
  final List<ThreadStatPoint> snapshots;
}
