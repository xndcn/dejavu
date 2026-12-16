import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:dejavu/features/reader/minimap_outline_loader.dart';
import 'package:dejavu/features/reader/thread_minimap_model.dart';

Post _post(int floor) => Post(
  id: 'p$floor',
  sortKey: floor,
  floor: floor,
  authorName: 'user$floor',
  authorId: '${floor % 5}',
  postedAt: DateTime.utc(2026, 1, 1).add(Duration(minutes: floor)),
  content: Content(<Block>[
    if (floor.isEven)
      QuoteBlock(<Block>[
        TextBlock(<Inline>[TextRun('quoted $floor')]),
      ], authorName: 'q'),
    TextBlock(<Inline>[TextRun('正文 $floor ' * (floor % 9 + 1))]),
    if (floor % 3 == 0) const ImageBlock(url: 'https://example.com/a.jpg'),
  ]),
  rawHtml: '',
  contentHash: 'h$floor',
);

Map<int, List<Post>> _pages(int count, {int perPage = 20}) => <int, List<Post>>{
  for (var p = 1; p <= count; p++)
    p: <Post>[for (var i = 1; i <= perPage; i++) _post((p - 1) * perPage + i)],
};

void main() {
  group('MinimapAnalysisCache', () {
    test('cached builds match uncached builds and reuse floor analysis', () {
      final pages = _pages(3);
      final highlight = LocalPostHighlight(
        id: 'h1',
        siteId: '4d4y',
        postId: 'p2',
        threadId: 't',
        blockIndex: 1,
        startOffset: 0,
        endOffset: 2,
        exactText: '正文',
        color: HighlightColor.values.first,
        createdAt: DateTime.utc(2026, 1, 2),
        updatedAt: DateTime.utc(2026, 1, 2),
      );
      ThreadMinimapSnapshot build({MinimapAnalysisCache? cache}) =>
          ThreadMinimapSnapshot.build(
            totalPages: 4,
            cachedPages: pages,
            opAuthorId: '1',
            highlights: <LocalPostHighlight>[highlight],
            analysisCache: cache,
          );

      final cache = MinimapAnalysisCache();
      final plain = build();
      final first = build(cache: cache);
      final second = build(cache: cache);

      expect(first.totalVisualWeight, plain.totalVisualWeight);
      for (var i = 0; i < plain.allCachedEntries.length; i++) {
        final a = plain.allCachedEntries[i];
        final b = first.allCachedEntries[i];
        expect(b.post.id, a.post.id);
        expect(b.plainText, a.plainText);
        expect(b.heightWeight, a.heightWeight);
        expect(b.startProgress, a.startProgress);
        expect(b.segments.length, a.segments.length);
      }
      final p1First = first.allCachedEntries.first;
      final p1Second = second.allCachedEntries.first;
      expect(identical(p1First.segments, p1Second.segments), isTrue);
      expect(identical(p1First.videoBadges, p1Second.videoBadges), isTrue);
      // A highlighted floor is extracted fresh on every build.
      final p2First = first.allCachedEntries[1];
      final p2Second = second.allCachedEntries[1];
      expect(identical(p2First.segments, p2Second.segments), isFalse);

      cache.invalidate();
      final third = build(cache: cache);
      expect(
        identical(third.allCachedEntries.first.segments, p1Second.segments),
        isFalse,
      );
    });

    test('warm walks the floors in bounded slices', () {
      final posts = <Post>[for (final p in _pages(5).values) ...p];
      final cache = MinimapAnalysisCache();
      final firstStop = cache.warm(posts, null, budget: Duration.zero);
      expect(firstStop, 1, reason: 'a zero budget still analyzes one floor');
      var next = firstStop;
      var slices = 1;
      while (next < posts.length) {
        next = cache.warm(posts, null, start: next);
        slices++;
      }
      expect(next, posts.length);
      expect(slices, greaterThan(1));
    });
  });

  group('MinimapOutlineLoader', () {
    late List<String> reads;
    late Completer<Map<int, List<Post>>> pending;
    late List<Map<int, List<Post>>> delivered;
    late MinimapOutlineLoader loader;

    setUp(() {
      reads = <String>[];
      delivered = <Map<int, List<Post>>>[];
      loader = MinimapOutlineLoader(
        source: (threadId) {
          reads.add(threadId);
          return pending.future;
        },
        analysis: MinimapAnalysisCache(),
        peekResolvedVideo: () => null,
        onReady: (_, pages) => delivered.add(pages),
      );
    });

    tearDown(() => loader.dispose());

    testWidgets('reads only after the frame, then warms and delivers once', (
      tester,
    ) async {
      await tester.pumpWidget(const SizedBox());
      // Completers must belong to the test's fake-async zone.
      pending = Completer<Map<int, List<Post>>>();
      // Mimic the reader: the first page's setState has scheduled a frame.
      tester.binding.scheduleFrame();
      loader.schedule('t');
      loader.schedule('t');
      expect(reads, isEmpty);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(reads, <String>['t']);
      expect(loader.isBusy, isTrue);

      pending.complete(_pages(6));
      await tester.pump();
      for (var i = 0; i < 400 && delivered.isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(delivered, hasLength(1));
      expect(delivered.single.keys, <int>[1, 2, 3, 4, 5, 6]);
      expect(loader.isBusy, isFalse);
      loader.schedule('t');
      await tester.pump(const Duration(seconds: 2));
      expect(reads, <String>['t'], reason: 'one read per thread');
    });

    testWidgets('urgent skips the idle wait', (tester) async {
      await tester.pumpWidget(const SizedBox());
      pending = Completer<Map<int, List<Post>>>();
      tester.binding.scheduleFrame();
      loader.urgent('t');
      expect(reads, <String>['t']);
      pending.complete(const <int, List<Post>>{});
      await tester.pump(const Duration(seconds: 2));
      expect(delivered, isEmpty, reason: 'an empty outline changes nothing');
    });

    testWidgets('switching threads drops the previous result', (tester) async {
      await tester.pumpWidget(const SizedBox());
      pending = Completer<Map<int, List<Post>>>();
      loader.urgent('a');
      loader.reset();
      pending.complete(_pages(2));
      await tester.pump(const Duration(seconds: 2));
      expect(delivered, isEmpty);
      expect(loader.threadId, isNull);
    });
  });
}
