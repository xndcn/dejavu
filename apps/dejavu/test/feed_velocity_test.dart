import 'package:dejavu/features/feed/feed_velocity.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';

ThreadSummary _thread({
  required String id,
  required int replyCount,
  required DateTime createdDate,
  required DateTime lastPostAt,
  bool isSticky = false,
}) {
  return ThreadSummary(
    id: id,
    boardId: '2',
    title: '主题 $id',
    authorName: '作者$id',
    authorId: 'u_$id',
    createdDate: createdDate,
    replyCount: replyCount,
    viewCount: replyCount * 10,
    lastPostAt: lastPostAt,
    lastPosterName: '回帖$id',
    isSticky: isSticky,
  );
}

void main() {
  group('FeedVelocityCalculator', () {
    test(
      'computes measured two-snapshot differential, cold-start fallback, sticky filter, dedup, and stable tie-breaking',
      () {
        final now = DateTime.utc(2026, 12, 2, 18, 0);
        final candidates = <ThreadSummary>[
          _thread(
            id: 'sticky',
            replyCount: 999,
            createdDate: now.subtract(const Duration(hours: 2)),
            lastPostAt: now,
            isSticky: true,
          ),
          // Measured: +30 replies over 1.5h => +20.0/h
          _thread(
            id: 'fast',
            replyCount: 80,
            createdDate: now.subtract(const Duration(days: 2)),
            lastPostAt: now.subtract(const Duration(minutes: 5)),
          ),
          // Duplicate of fast should be ignored
          _thread(
            id: 'fast',
            replyCount: 10,
            createdDate: now.subtract(const Duration(days: 2)),
            lastPostAt: now.subtract(const Duration(minutes: 5)),
          ),
          // Measured with short interval (10 min => clamped to 0.5h): +10 / 0.5h => +20.0/h, newer lastPostAt => ranks above fast!
          _thread(
            id: 'tie_newer',
            replyCount: 40,
            createdDate: now.subtract(const Duration(days: 1)),
            lastPostAt: now.subtract(const Duration(minutes: 1)),
          ),
          // Cold start (< 2 snapshots): 26 replies / 2.0h => ≈13.0/h
          _thread(
            id: 'cold',
            replyCount: 26,
            createdDate: now.subtract(const Duration(hours: 2)),
            lastPostAt: now.subtract(const Duration(minutes: 10)),
          ),
          // Very young cold start (< 1h life clamped to 1.0h): 5 / 1.0h => ≈5.0/h
          _thread(
            id: 'brand_new',
            replyCount: 5,
            createdDate: now.subtract(const Duration(minutes: 20)),
            lastPostAt: now.subtract(const Duration(minutes: 2)),
          ),
        ];

        final snapshots = <String, List<ThreadStatPoint>>{
          'fast': <ThreadStatPoint>[
            ThreadStatPoint(
              threadId: 'fast',
              timestamp: now.subtract(const Duration(minutes: 90)),
              replyCount: 50,
              viewCount: 500,
            ),
            ThreadStatPoint(
              threadId: 'fast',
              timestamp: now.subtract(const Duration(minutes: 30)),
              replyCount: 62,
              viewCount: 620,
            ),
            ThreadStatPoint(
              threadId: 'fast',
              timestamp: now,
              replyCount: 80,
              viewCount: 800,
            ),
          ],
          'tie_newer': <ThreadStatPoint>[
            // Deliberately unsorted input to verify ascending normalization
            ThreadStatPoint(
              threadId: 'tie_newer',
              timestamp: now,
              replyCount: 40,
              viewCount: 400,
            ),
            ThreadStatPoint(
              threadId: 'tie_newer',
              timestamp: now.subtract(const Duration(minutes: 10)),
              replyCount: 30,
              viewCount: 300,
            ),
          ],
          'cold': <ThreadStatPoint>[
            ThreadStatPoint(
              threadId: 'cold',
              timestamp: now,
              replyCount: 26,
              viewCount: 260,
            ),
          ],
        };

        final ranking = FeedVelocityCalculator.compute(
          candidates: candidates,
          snapshotsByThread: snapshots,
          window: FeedVelocityWindow.active24h,
          now: now,
        );

        expect(ranking.window, FeedVelocityWindow.active24h);
        expect(ranking.measuredCount, 2);
        expect(ranking.entries.map((e) => e.thread.id).toList(), <String>[
          'tie_newer',
          'fast',
          'cold',
          'brand_new',
        ]);

        // #1: tie_newer (2 snapshots => honest 2-point slope)
        final first = ranking.entries[0].metric;
        expect(first.rank, 1);
        expect(first.rankLabel, '01');
        expect(first.measured, isTrue);
        expect(first.repliesPerHour, 20.0);
        expect(first.rateLabel, '+20.0/h');
        expect(first.deltaReplies, 10);
        expect(first.deltaHours, 0.5);
        expect(first.deltaSummaryLabel, '+10 / 0.5h');
        expect(first.isSurging, isTrue);
        expect(first.sparkPoints, <double>[0.0, 10.0]);

        // #2: fast (3 snapshots => 2 interval rates: 12/1h=12, 18/0.5h=36)
        final second = ranking.entries[1].metric;
        expect(second.rank, 2);
        expect(second.rankLabel, '02');
        expect(second.measured, isTrue);
        expect(second.repliesPerHour, 20.0);
        expect(second.deltaReplies, 30);
        expect(second.deltaHours, 1.5);
        expect(second.deltaSummaryLabel, '+30 / 1.5h');
        expect(second.sparkPoints, <double>[12.0, 36.0]);

        // #3: cold (single snapshot => cold start fallback)
        final third = ranking.entries[2].metric;
        expect(third.rank, 3);
        expect(third.measured, isFalse);
        expect(third.repliesPerHour, 13.0);
        expect(third.rateLabel, '≈13.0/h');
        expect(third.deltaSummaryLabel, '待下次采样');
        expect(third.sparkPoints, isEmpty);

        // #4: brand_new (life clamped >= 1h)
        final fourth = ranking.entries[3].metric;
        expect(fourth.rank, 4);
        expect(fourth.measured, isFalse);
        expect(fourth.repliesPerHour, 5.0);
        expect(fourth.isSurging, isFalse);

        // Filtered re-ranking produces contiguous ranks 1..N
        final filtered = ranking.rankFiltered((t) => t.id != 'tie_newer');
        expect(filtered.map((e) => e.thread.id).toList(), <String>[
          'fast',
          'cold',
          'brand_new',
        ]);
        expect(filtered.map((e) => e.metric.rank).toList(), <int>[1, 2, 3]);
      },
    );

    test(
      'downsamples long snapshot series to at most 6 sparkPoints preserving endpoints',
      () {
        final base = DateTime.utc(2026, 12, 2, 10, 0);
        final points = <ThreadStatPoint>[
          for (var i = 0; i < 10; i++)
            ThreadStatPoint(
              threadId: 't1',
              timestamp: base.add(Duration(hours: i)),
              replyCount: i * i * 2,
              viewCount: 100 + i * 20,
            ),
        ];
        final spark = FeedVelocityCalculator.buildSparkPoints(points);
        expect(spark.length, 6);
        // First interval: (2 - 0) / 1h = 2.0
        expect(spark.first, closeTo(2.0, 1e-6));
        // Last interval: (162 - 128) / 1h = 34.0
        expect(spark.last, closeTo(34.0, 1e-6));
      },
    );

    test(
      'supports burst2h window metadata and handles negative reply drift gracefully',
      () {
        final now = DateTime.utc(2026, 12, 2, 18, 0);
        final thread = _thread(
          id: 'deleted_reply',
          replyCount: 10,
          createdDate: now.subtract(const Duration(hours: 5)),
          lastPostAt: now,
        );
        final ranking = FeedVelocityCalculator.compute(
          candidates: <ThreadSummary>[thread],
          snapshotsByThread: <String, List<ThreadStatPoint>>{
            'deleted_reply': <ThreadStatPoint>[
              ThreadStatPoint(
                threadId: 'deleted_reply',
                timestamp: now.subtract(const Duration(hours: 1)),
                replyCount: 15,
                viewCount: 100,
              ),
              ThreadStatPoint(
                threadId: 'deleted_reply',
                timestamp: now,
                replyCount: 10,
                viewCount: 110,
              ),
            ],
          },
          window: FeedVelocityWindow.burst2h,
          now: now,
        );

        expect(ranking.window, FeedVelocityWindow.burst2h);
        expect(ranking.window.label, '近2h');
        expect(ranking.window.duration, const Duration(hours: 2));
        expect(ranking.entries.single.metric.deltaReplies, 0);
        expect(ranking.entries.single.metric.repliesPerHour, 0.0);
        expect(ranking.entries.single.metric.rateLabel, '+0.0/h');
      },
    );
  });
}
