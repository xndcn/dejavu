import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:test/test.dart';

const _perPage = 50;

Post _post(int floor, {bool deleted = false}) => Post(
  id: 'p$floor',
  sortKey: floor,
  floor: floor,
  authorName: 'user$floor',
  authorId: '${floor % 7}',
  postedAt: DateTime.utc(2026, 1, 1).add(Duration(minutes: floor)),
  content: Content(<Block>[
    TextBlock(<Inline>[TextRun('floor $floor')]),
  ]),
  rawHtml: '<p>floor $floor</p>',
  contentHash: 'h$floor',
  isDeleted: deleted,
);

class _PagedAdapter implements ForumAdapter {
  _PagedAdapter({required this.totalPages});

  final int totalPages;
  final List<PageLocator> calls = <PageLocator>[];
  Completer<void>? gate;

  @override
  String get siteId => '4d4y';

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator locator, {
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) async {
    calls.add(locator);
    await gate?.future;
    final page = switch (locator) {
      PageNumber(:final page) => page,
      LastPage() => totalPages,
      ContainingPost() => 1,
    };
    return ThreadPage(
      threadId: threadId,
      title: 'paged',
      page: page,
      totalPages: totalPages,
      posts: <Post>[
        for (var i = 1; i <= _perPage; i++) _post((page - 1) * _perPage + i),
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CountingReparser implements BatchRawHtmlReparser {
  _CountingReparser(this.currentParserVersion);

  @override
  final int currentParserVersion;
  int singleCalls = 0;
  final List<int> batchSizes = <int>[];

  ReparsedPost _parse(String rawHtml) => ReparsedPost(
    content: Content(<Block>[
      TextBlock(<Inline>[TextRun('v$currentParserVersion:$rawHtml')]),
    ]),
    contentHash: 'v$currentParserVersion:$rawHtml',
  );

  @override
  Future<ReparsedPost> reparse(String rawHtml) async {
    singleCalls++;
    return _parse(rawHtml);
  }

  @override
  Future<List<ReparsedPost>> reparseAll(List<String> rawHtml) async {
    batchSizes.add(rawHtml.length);
    return <ReparsedPost>[for (final html in rawHtml) _parse(html)];
  }
}

void main() {
  late DejavuDatabase db;
  late RequestScheduler scheduler;
  late _PagedAdapter adapter;
  late DateTime now;

  ForumRepository repo({
    RawHtmlReparser? reparser,
    int backgroundDecodeThreshold = 300,
  }) => ForumRepository(
    adapter: adapter,
    db: db,
    scheduler: scheduler,
    reparser: reparser,
    backgroundDecodeThreshold: backgroundDecodeThreshold,
    clock: () => now,
  );

  Future<void> seed(ForumRepository r, int pages) async {
    for (var p = 1; p <= pages; p++) {
      await r.refreshThreadPage('t', PageNumber(p));
    }
  }

  setUp(() {
    db = DejavuDatabase(NativeDatabase.memory());
    scheduler = RequestScheduler(
      minSpacing: Duration.zero,
      maxSpacing: Duration.zero,
    );
    adapter = _PagedAdapter(totalPages: 10);
    now = DateTime.utc(2026, 2, 1, 12);
  });

  tearDown(() async {
    scheduler.close();
    await db.close();
  });

  group('loadCachedThreadOutline', () {
    test(
      'returns every live floor across keyset chunks without raw HTML',
      () async {
        final r = repo();
        // 9 pages x 50 floors = 450, more than one outline chunk.
        await seed(r, 9);
        await (db.update(db.postCacheTable)
              ..where((t) => t.postId.equals('p7')))
            .write(const PostCacheTableCompanion(isDeleted: Value<bool>(true)));

        final outline = await r.loadCachedThreadOutline('t');

        expect(outline.keys, <int>[1, 2, 3, 4, 5, 6, 7, 8, 9]);
        final posts = <Post>[for (final page in outline.values) ...page];
        expect(posts, hasLength(9 * _perPage - 1));
        expect(posts.any((p) => p.id == 'p7'), isFalse);
        expect(posts.every((p) => p.rawHtml.isEmpty), isTrue);
        expect(posts.last.content.plainText(), 'floor 450');
        expect(
          posts.map((p) => p.sortKey).toList(),
          orderedEquals(<int>[...posts.map((p) => p.sortKey)]..sort()),
        );
        expect(await r.loadCachedThreadOutline('missing'), isEmpty);
      },
    );

    test('floors sharing a sort key survive a chunk boundary', () async {
      final r = repo();
      await seed(r, 9);
      // p400 ends the first 400-row chunk; p401 shares its sort key.
      await (db.update(db.postCacheTable)
            ..where((t) => t.postId.equals('p401')))
          .write(const PostCacheTableCompanion(sortKey: Value<int>(400)));
      final outline = await r.loadCachedThreadOutline('t');
      final ids = <String>{
        for (final page in outline.values)
          for (final post in page) post.id,
      };
      expect(ids, contains('p401'));
      expect(ids, hasLength(9 * _perPage));
    });

    test('the flat read keeps floors no thread_page row covers', () async {
      final r = repo();
      await seed(r, 2);
      await db.delete(db.threadPageTable).go();
      expect(await r.loadCachedThreadOutline('t'), isEmpty);
      final flat = await r.loadCachedThreadOutlinePosts('t');
      expect(flat, hasLength(2 * _perPage));
      expect(flat.first.id, 'p1');
    });

    test('background decode matches inline decode', () async {
      await seed(repo(), 2);
      final inline = await repo().loadCachedThreadOutline('t');
      final isolate = await repo(
        backgroundDecodeThreshold: 1,
      ).loadCachedThreadOutline('t');
      expect(
        isolate[2]!.map((p) => p.content).toList(),
        inline[2]!.map((p) => p.content).toList(),
      );
    });

    test('a malformed row becomes an empty floor', () async {
      final r = repo();
      await seed(r, 1);
      await (db.update(db.postCacheTable)..where((t) => t.postId.equals('p3')))
          .write(const PostCacheTableCompanion(contentJson: Value('{"v":0}')));
      final outline = await r.loadCachedThreadOutline('t');
      final broken = outline[1]!.firstWhere((p) => p.id == 'p3');
      expect(broken.content.blocks, isEmpty);
      expect(outline[1], hasLength(_perPage));
    });

    test('never reparses or writes outdated floors', () async {
      await seed(repo(), 1);
      final reparser = _CountingReparser(2);
      final outline = await repo(
        reparser: reparser,
      ).loadCachedThreadOutline('t');
      expect(outline[1], hasLength(_perPage));
      expect(reparser.batchSizes, isEmpty);
      expect(reparser.singleCalls, 0);
      final versions = await db.select(db.postCacheTable).get();
      expect(versions.every((row) => row.parserVersion == 1), isTrue);
    });
  });

  test('outdated floors of a page are reparsed in one batch', () async {
    await seed(repo(), 1);
    final reparser = _CountingReparser(2);
    final upgraded = repo(reparser: reparser);

    final page = await upgraded.watchThreadPage('t', const PageNumber(1)).first;

    expect(reparser.batchSizes, <int>[_perPage]);
    expect(reparser.singleCalls, 0);
    expect(page.posts.first.content.plainText(), 'v2:<p>floor 1</p>');
    expect(page.posts.first.contentHash, 'v2:<p>floor 1</p>');
    // Written back: the next read decodes stored content.
    await upgraded.watchThreadPage('t', const PageNumber(1)).first;
    expect(reparser.batchSizes, <int>[_perPage]);
  });

  group('warmThreadPage', () {
    test('a fresh cached page costs no request', () async {
      final r = repo();
      await seed(r, 2);
      adapter.calls.clear();
      await r.warmThreadPage('t', const PageNumber(1));
      expect(adapter.calls, isEmpty);
    });

    test('stale and missing pages are fetched once', () async {
      final r = repo();
      await seed(r, 1);
      adapter.calls.clear();
      now = now.add(const Duration(days: 2));
      await r.warmThreadPage('t', const PageNumber(1));
      await r.warmThreadPage('t', const PageNumber(3));
      expect(adapter.calls, <PageLocator>[
        const PageNumber(1),
        const PageNumber(3),
      ]);
    });

    test('the last page follows the last-page policy', () async {
      final r = repo();
      await seed(r, 10);
      adapter.calls.clear();
      now = now.add(const Duration(minutes: 11));
      await r.warmThreadPage('t', const PageNumber(9));
      await r.warmThreadPage('t', const PageNumber(10));
      expect(adapter.calls, <PageLocator>[const PageNumber(10)]);
    });

    test(
      'a reader joins the warm-up request instead of fetching again',
      () async {
        final r = repo();
        adapter.gate = Completer<void>();
        final warm = r.warmThreadPage('t', const PageNumber(4));
        await pumpEventQueue();
        final read = r.loadThreadPage('t', const PageNumber(4));
        await pumpEventQueue();
        adapter.gate!.complete();
        await warm;
        expect((await read).page, 4);
        expect(adapter.calls, <PageLocator>[const PageNumber(4)]);
      },
    );

    test('Prefetcher warms through the cheap path', () async {
      final r = repo();
      await seed(r, 1);
      adapter.calls.clear();
      final prefetcher = Prefetcher(r);
      await prefetcher.prefetchThreadPage('t', const PageNumber(1));
      await prefetcher.prefetchThreadPage('t', const PageNumber(2));
      expect(adapter.calls, <PageLocator>[const PageNumber(2)]);
    });
  });

  group('CacheEvictor upper bound', () {
    test(
      'never undercounts and lets an under-cap cache skip the scan',
      () async {
        await seed(repo(), 3);
        final exact = await CacheEvictor(db).computeLogicalCacheBytes();
        final bound = await CacheEvictor(db).estimateCacheBytesUpperBound();
        expect(exact, greaterThan(0));
        expect(bound, greaterThanOrEqualTo(exact));

        // Under the cap: nothing is evicted.
        expect(await CacheEvictor(db, maxBytes: bound).evictIfNeeded(), 0);
        expect(await db.select(db.postCacheTable).get(), isNotEmpty);
        // Over the cap: the exact accounting still evicts whole threads.
        expect(await CacheEvictor(db, maxBytes: 1).evictIfNeeded(), 1);
        expect(await db.select(db.postCacheTable).get(), isEmpty);
      },
    );
  });

  test(
    'floor excerpt excludes missing, deleted and ambiguous rows without fetching',
    () async {
      final r = repo();
      await seed(r, 1);

      expect(await r.cachedFloorExcerpt('t', 12), 'floor 12');
      expect(await r.cachedFloorExcerpt('another', 12), isEmpty);
      expect(await r.cachedFloorExcerpt('t', 51), isEmpty);
      await (db.update(db.postCacheTable)..where((t) => t.postId.equals('p13')))
          .write(const PostCacheTableCompanion(floor: Value(12)));
      expect(await r.cachedFloorExcerpt('t', 12), isEmpty);
      await (db.update(db.postCacheTable)..where((t) => t.floor.equals(12)))
          .write(const PostCacheTableCompanion(isDeleted: Value(true)));
      expect(await r.cachedFloorExcerpt('t', 12), isEmpty);
      expect(adapter.calls, hasLength(1));
    },
  );

  test('cachedPostFloor reads one column', () async {
    await seed(repo(), 1);
    expect(await repo().cachedPostFloor('t', 'p12'), 12);
    expect(await repo().cachedPostFloor('t', 'missing'), isNull);
  });
}
