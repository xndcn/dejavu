import 'dart:async';
import 'dart:io';

import 'package:ai_core/ai_core.dart' show CatchupWindow, LlmCancelToken;
import 'package:drift/native.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:test/test.dart';

class _ChallengeAdapter extends _FakeAdapter
    implements ChallengeBrowserAdapter {
  final Map<String, String> imported = <String, String>{};

  @override
  Uri get challengeWebUri => Uri.parse('https://www.4d4y.com/forum/');

  @override
  Future<void> importChallengeCookies(Map<String, String> cookies) async {
    imported.addAll(cookies);
  }
}

class _LoginFormAdapter extends _FakeAdapter implements LoginFormAdapter {
  @override
  Future<LoginForm> fetchLoginForm() async => const LoginForm(
    formhash: '00000000',
    questions: <SecurityQuestion>[
      SecurityQuestion(id: 7, label: '驾驶执照的最后四位数字'),
    ],
  );
}

class _FakeAdapter implements ForumAdapter {
  _FakeAdapter({this.siteId = '4d4y'});

  int listCalls = 0;
  int pageCalls = 0;
  Future<ThreadListPage> Function(
    String boardId,
    int page,
    ThreadListMode mode,
  )?
  onList;
  Future<ThreadPage> Function(String threadId, PageLocator at)? onPage;

  @override
  final String siteId;

  @override
  String get displayName => '4D4Y';

  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{};

  @override
  Stream<SessionState> get sessionChanges => const Stream<SessionState>.empty();

  @override
  Future<Session> login(LoginRequest request) => throw UnimplementedError();

  @override
  Future<Session?> restoreSession() async => null;

  @override
  Future<void> logout() async {}

  @override
  Future<List<Board>> fetchBoards() async => const <Board>[];

  @override
  Future<ThreadListPage> fetchThreadList(
    String boardId, {
    int page = 1,
    ThreadListMode mode = ThreadListMode.latest,
    ThreadListTimeQuery? timeQuery,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) async {
    listCalls++;
    return onList!(boardId, page, mode);
  }

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    pageCalls++;
    return onPage!(threadId, at);
  }

  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');

  @override
  Uri? avatarUri(String userId) => null;

  @override
  Future<void> close() async {}
}

class _UpgradingReparser implements RawHtmlReparser {
  _UpgradingReparser(this.currentParserVersion);

  @override
  final int currentParserVersion;
  int calls = 0;

  @override
  Future<ReparsedPost> reparse(String rawHtml) async {
    calls++;
    return ReparsedPost(
      content: Content(<Block>[
        TextBlock(<Inline>[TextRun('reparsed:$rawHtml')]),
      ]),
      contentHash: 'hash_v$currentParserVersion',
      clientTag: 'upgraded',
    );
  }
}

Post _makePost(
  int pid,
  String text, {
  int? floor,
  String? hash,
  DateTime? postedAt,
}) {
  final content = Content(<Block>[
    TextBlock(<Inline>[TextRun(text)]),
  ]);
  return Post(
    id: '$pid',
    sortKey: pid,
    floor: floor ?? pid,
    authorName: 'author_$pid',
    authorId: '$pid',
    postedAt: postedAt ?? DateTime.utc(2026, 11, 26, 10, 0),
    content: content,
    rawHtml: '<p>$text</p>',
    contentHash: hash ?? 'h_${pid}_$text',
  );
}

ThreadSummary _makeSummary(
  String tid, {
  String boardId = '2',
  int replies = 5,
  DateTime? lastPostAt,
  bool isSticky = false,
}) {
  final ts = lastPostAt ?? DateTime.utc(2026, 11, 26, 12, 0);
  return ThreadSummary(
    id: tid,
    boardId: boardId,
    title: 'Thread $tid',
    authorName: 'alice',
    authorId: '1',
    createdDate: DateTime.utc(2026, 11, 26),
    replyCount: replies,
    viewCount: 100,
    lastPostAt: ts,
    lastPosterName: 'bob',
    isSticky: isSticky,
  );
}

void main() {
  group('PageReconciler & RevalidationPolicy', () {
    test(
      'detects edits and strictly-interior deletions without touching boundary posts',
      () {
        final now = DateTime.utc(2026, 11, 26, 12, 0);
        final existing = <CachedPostSnapshot>[
          const CachedPostSnapshot(
            postId: '5',
            sortKey: 5,
            contentHash: 'h5',
            changedAt: null,
            isDeleted: false,
          ),
          const CachedPostSnapshot(
            postId: '10',
            sortKey: 10,
            contentHash: 'h10',
            changedAt: null,
            isDeleted: false,
          ),
          const CachedPostSnapshot(
            postId: '15',
            sortKey: 15,
            contentHash: 'h15',
            changedAt: null,
            isDeleted: false,
          ),
          const CachedPostSnapshot(
            postId: '20',
            sortKey: 20,
            contentHash: 'h20_old',
            changedAt: null,
            isDeleted: false,
          ),
          const CachedPostSnapshot(
            postId: '30',
            sortKey: 30,
            contentHash: 'h30',
            changedAt: null,
            isDeleted: false,
          ),
        ];

        final fresh = <Post>[
          _makePost(10, 'same', hash: 'h10'),
          _makePost(20, 'edited!', hash: 'h20_new'),
        ];

        final rec = PageReconciler.reconcile(
          freshPosts: fresh,
          existingInThread: existing,
          now: now,
        );

        expect(rec.firstSortKey, 10);
        expect(rec.lastSortKey, 20);
        // 15 is strictly inside (10, 20) -> deleted. 5 and 30 are outside -> untouched!
        expect(rec.deletedPostIds, <String>['15']);
        expect(rec.postsToUpsert[0].changedAt, isNull);
        expect(rec.postsToUpsert[1].changedAt, now);
        expect(
          () => PageReconciler.reconcile(
            freshPosts: const <Post>[],
            existingInThread: existing,
            now: now,
          ),
          throwsArgumentError,
        );
      },
    );

    test('enforces strict > TTL and reply-count change signals', () {
      const policy = RevalidationPolicy();
      final base = DateTime.utc(2026, 11, 26, 12, 0);

      expect(
        policy.shouldRevalidateListPage(
          page: 1,
          cachedAt: base,
          now: base.add(const Duration(seconds: 60)),
          force: false,
          missingSubforumNavigation: false,
        ),
        isFalse,
      );
      expect(
        policy.shouldRevalidateListPage(
          page: 1,
          cachedAt: base,
          now: base.add(const Duration(seconds: 61)),
          force: false,
          missingSubforumNavigation: false,
        ),
        isTrue,
      );
      expect(
        policy.shouldRevalidateListPage(
          page: 2,
          cachedAt: base,
          now: base.add(const Duration(hours: 5)),
          force: false,
          missingSubforumNavigation: false,
        ),
        isFalse,
      );

      expect(
        policy.shouldRevalidateThreadPage(
          isLastPage: true,
          cachedAt: base,
          now: base.add(const Duration(minutes: 1)),
          force: false,
          listReplyCount: 12,
          cachedLastFloor: 10,
        ),
        isTrue,
      );
      expect(
        policy.shouldRevalidateThreadPage(
          isLastPage: false,
          cachedAt: base,
          now: base.add(const Duration(hours: 24)),
          force: false,
        ),
        isFalse,
      );
      expect(
        policy.shouldRevalidateThreadPage(
          isLastPage: false,
          cachedAt: base,
          now: base.add(const Duration(hours: 24, seconds: 1)),
          force: false,
        ),
        isTrue,
      );
    });
  });

  group('RequestScheduler & Prefetcher', () {
    test(
      'prioritizes user over prefetch, cancels scopes, and retries 429',
      () async {
        final scheduler = RequestScheduler(
          maxConcurrent: 1,
          minSpacing: Duration.zero,
          maxSpacing: Duration.zero,
          baseBackoff: const Duration(milliseconds: 5),
        );
        final order = <String>[];
        final gate = Completer<void>();

        final f1 = scheduler.schedule<String>(() async {
          await gate.future;
          order.add('first');
          return 'first';
        });
        final fPrefetch = scheduler.schedule<String>(
          () async {
            order.add('prefetch');
            return 'prefetch';
          },
          priority: RequestPriority.prefetch,
          scope: 'feed',
        );
        final fCancelled = scheduler.schedule<String>(
          () async => 'never',
          priority: RequestPriority.prefetch,
          scope: 'drop_me',
        );
        final fUser = scheduler.schedule<String>(() async {
          order.add('user');
          return 'user';
        }, priority: RequestPriority.user);

        scheduler.cancelScope('drop_me');
        gate.complete();

        await expectLater(
          fCancelled,
          throwsA(isA<RequestCancelledException>()),
        );
        expect(await f1, 'first');
        expect(await fUser, 'user');
        expect(await fPrefetch, 'prefetch');
        expect(order, <String>['first', 'user', 'prefetch']);

        var attempts = 0;
        final retried = await scheduler.schedule<String>(() async {
          attempts++;
          if (attempts < 3) {
            throw const RateLimitedException(
              'slow down',
              Duration(milliseconds: 2),
            );
          }
          return 'ok';
        });
        expect(retried, 'ok');
        expect(attempts, 3);

        scheduler.close();
        await expectLater(
          scheduler.schedule<int>(() async => 1),
          throwsA(isA<RequestCancelledException>()),
        );
      },
    );
  });

  test('a rate-limit wait is announced and ends on cancellation', () async {
    final scheduler = RequestScheduler(
      maxConcurrent: 1,
      minSpacing: Duration.zero,
      maxSpacing: Duration.zero,
    );
    addTearDown(scheduler.close);
    final waits = <Duration>[];
    final cancel = _Cancel();
    final limited = ForumRequestContext.run(
      () => scheduler.schedule<int>(
        () async =>
            throw const RateLimitedException('slow', Duration(seconds: 30)),
        cancellation: cancel,
      ),
      onRateLimited: (wait) {
        waits.add(wait);
        cancel.cancel();
      },
    );
    final next = scheduler.schedule<int>(() async => 7);
    await expectLater(limited, throwsA(isA<RequestCancelledException>()));
    // The only slot must not stay occupied for the remaining 30 seconds.
    expect(await next.timeout(const Duration(seconds: 2)), 7);
    expect(waits, [const Duration(seconds: 30)]);
  });

  group(
    'ForumRepository, Drift reactive streams, Reparser, CacheEvictor, HistoryPruner',
    () {
      late DejavuDatabase db;
      late _FakeAdapter adapter;
      late RequestScheduler scheduler;
      late DateTime now;
      late ForumRepository repo;

      setUp(() {
        db = DejavuDatabase(NativeDatabase.memory());
        adapter = _FakeAdapter();
        scheduler = RequestScheduler(
          minSpacing: Duration.zero,
          maxSpacing: Duration.zero,
        );
        now = DateTime.utc(2026, 11, 26, 12, 0);
        repo = ForumRepository(
          adapter: adapter,
          db: db,
          scheduler: scheduler,
          clock: () => now,
        );
      });

      tearDown(() async {
        scheduler.close();
        await db.close();
      });

      test(
        'fetchLoginForm delegates only when the adapter supports it',
        () async {
          expect((await repo.fetchLoginForm()).questions, isEmpty);
          final supporting = ForumRepository(
            adapter: _LoginFormAdapter(),
            db: db,
            scheduler: scheduler,
            clock: () => now,
          );
          final form = await supporting.fetchLoginForm();
          expect(form.formhash, '00000000');
          expect(form.selectableQuestions.single.id, 7);
        },
      );

      test(
        'challenge browser metadata and cookie import delegate safely',
        () async {
          expect(
            repo.challengeWebUri,
            Uri.parse('https://www.4d4y.com/forum/'),
          );
          await repo.importChallengeCookies(<String, String>{
            'cf_clearance': 'x',
          });
          final adapter = _ChallengeAdapter();
          final supporting = ForumRepository(
            adapter: adapter,
            db: db,
            scheduler: scheduler,
            clock: () => now,
          );
          expect(supporting.challengeWebUri, adapter.challengeWebUri);
          await supporting.importChallengeCookies(<String, String>{
            'cf_clearance': 'token',
          });
          expect(adapter.imported, <String, String>{'cf_clearance': 'token'});
        },
      );

      test('cached lists keep ratings and moderator title styles', () async {
        final thread = ThreadSummary.fromJson(<String, Object?>{
          ..._makeSummary('101').toJson(),
          'isRated': true,
          'titleStyle': const ThreadTitleStyle(
            color: 0x3C9D40,
            bold: true,
          ).toJson(),
        });
        adapter.onList = (b, p, m) async => ThreadListPage(
          boardId: b,
          page: p,
          totalPages: 1,
          threads: [thread],
        );
        await repo.refreshThreadList('2');
        expect((await repo.watchThreadList('2').first).threads, [thread]);

        // The velocity ranking and the pinned drawer read the global metadata.
        Future<ThreadSummary> cached(String id) async =>
            (await repo.loadRecentCachedThreads(
              boardIds: ['2'],
            )).singleWhere((t) => t.id == id);
        expect(await cached('101'), thread);
        adapter.onPage = (id, at) async => ThreadPage(
          threadId: id,
          title: thread.title,
          page: 1,
          totalPages: 1,
          posts: [_makePost(1, '楼主', floor: 1)],
        );
        await repo.refreshThreadPage('101', const PageNumber(1));
        expect((await cached('101')).isRated, isTrue);
        expect((await cached('101')).titleStyle, thread.titleStyle);

        // A topic first seen in search or hot lists is saved when it is read.
        final opened = ThreadSummary.fromJson(<String, Object?>{
          ...thread.toJson(),
          'id': '102',
        });
        await repo.markThreadRead(opened);
        expect(await cached('102'), opened);

        // A moderator can take both back.
        final plain = _makeSummary('101');
        adapter.onList = (b, p, m) async => ThreadListPage(
          boardId: b,
          page: p,
          totalPages: 1,
          threads: [plain],
        );
        await repo.refreshThreadList('2', updateListCache: false);
        expect((await cached('101')).isRated, isFalse);
        expect((await cached('101')).titleStyle, isNull);
        // The frozen latest list still shows what the reader last accepted.
        expect((await repo.watchThreadList('2').first).threads, [thread]);
      });

      test(
        'v34 upgrade adds rating and title style to cached topics',
        () async {
          final dir = await Directory.systemTemp.createTemp('dejavu-v35-');
          addTearDown(() => dir.delete(recursive: true));
          final file = File('${dir.path}/db');
          var old = DejavuDatabase(NativeDatabase(file));
          ForumRepository open() => ForumRepository(
            adapter: adapter,
            db: old,
            scheduler: scheduler,
            clock: () => now,
          );
          await open().markThreadRead(_makeSummary('101'));
          await old.customStatement('ALTER TABLE thread_meta DROP is_rated');
          await old.customStatement(
            'ALTER TABLE thread_meta DROP title_style_json',
          );
          await old.customStatement('PRAGMA user_version=34');
          await old.close();

          old = DejavuDatabase(NativeDatabase(file));
          addTearDown(() => old.close());
          final kept = await open().loadRecentCachedThreads(boardIds: ['2']);
          expect(kept, [_makeSummary('101')]);
        },
      );

      test(
        'daily delta respects sparse replies and earlier snapshots above the previous tid',
        () async {
          final from = now.subtract(const Duration(hours: 1));
          adapter.onList = (b, p, m) async => ThreadListPage(
            boardId: b,
            page: p,
            totalPages: 1,
            threads: [_makeSummary('101')],
          );
          adapter.onPage = (id, at) async => ThreadPage(
            threadId: id,
            title: id,
            page: 2,
            totalPages: 2,
            posts: [_makePost(51, 'older reply', postedAt: from)],
          );
          await repo.refreshThreadList('2');
          Future<({int newCount, int repliedCount})> counts() =>
              repo.countLocalWindowActivityBreakdown(
                boardIds: ['2'],
                fromMs: from.millisecondsSinceEpoch,
                toMs: now.millisecondsSinceEpoch,
                todayDateKey: '2026-11-26',
                prevMaxTid: 100,
              );
          // The list fetch itself wrote a snapshot AFTER the lower bound.
          expect(await counts(), (newCount: 1, repliedCount: 0));
          await repo.refreshThreadPage('101', const PageNumber(2));
          expect(await counts(), (newCount: 0, repliedCount: 1));
          await db.customStatement('UPDATE post_cache SET posted_at_ms = 0');
          expect(await counts(), (newCount: 1, repliedCount: 0));
          for (final site in ['other', '4d4y']) {
            await db
                .into(db.threadStatSnapshotTable)
                .insert(
                  ThreadStatSnapshotTableCompanion.insert(
                    siteId: site,
                    threadId: '101',
                    tsMs: from.millisecondsSinceEpoch,
                    replyCount: 0,
                    viewCount: 1,
                  ),
                );
            expect(
              await counts(),
              site == 'other'
                  ? (newCount: 1, repliedCount: 0)
                  : (newCount: 0, repliedCount: 1),
            );
          }
          expect((adapter.listCalls, adapter.pageCalls), (1, 1));
        },
      );

      test(
        'local counts use exclusive lower bound, OP time and tid watermark without requests',
        () async {
          final from = now.subtract(const Duration(hours: 1));
          adapter.onList = (b, p, m) async => ThreadListPage(
            boardId: b,
            page: p,
            totalPages: 1,
            threads: [
              for (final id in ['99', '100', '101', '102']) _makeSummary(id),
              _makeSummary('103', isSticky: true),
              _makeSummary('104', lastPostAt: from),
            ],
          );
          adapter.onPage = (id, at) async => ThreadPage(
            threadId: id,
            title: id,
            page: 1,
            totalPages: 1,
            posts: [
              _makePost(
                int.parse(id),
                '楼主',
                floor: 1,
                postedAt: id == '99' ? now : from,
              ),
              _makePost(int.parse(id) + 1000, '回复', floor: 2, postedAt: now),
            ],
          );
          for (final id in ['99', '102']) {
            await repo.refreshThreadPage(id, const PageNumber(1));
          }
          await repo.refreshThreadList('2', page: 1);
          final before = (adapter.listCalls, adapter.pageCalls);
          final counts = await repo.countLocalWindowActivityBreakdown(
            boardIds: ['2'],
            fromMs: from.millisecondsSinceEpoch,
            toMs: now.millisecondsSinceEpoch,
            todayDateKey: '2026-11-26',
            prevMaxTid: 100,
          );
          expect(counts, (newCount: 2, repliedCount: 2));
          for (final limit in [-1, 0, 2]) {
            final active = await repo.loadThreadsActiveInWindow(
              boardIds: ['2'],
              fromMs: from.millisecondsSinceEpoch,
              toMs: now.millisecondsSinceEpoch,
              limit: limit,
            );
            expect(active, hasLength(limit > 0 ? limit : 4));
          }
          expect((adapter.listCalls, adapter.pageCalls), before);
        },
      );

      test(
        'catchup metadata batches exclude deleted, other sites and out-of-window floors',
        () async {
          final from = now.subtract(const Duration(hours: 1));
          final window = CatchupWindow(
            dateKey: '2026-11-26',
            fromMs: from.millisecondsSinceEpoch,
            toMs: now.millisecondsSinceEpoch,
            todayStartMs: DateTime(2026, 11, 26).millisecondsSinceEpoch,
          );
          adapter.onPage = (id, at) async => ThreadPage(
            threadId: id,
            title: id,
            page: 1,
            totalPages: 1,
            posts: [
              _makePost(1, 'OP', postedAt: from),
              _makePost(2, 'last', postedAt: now),
              _makePost(
                3,
                'future',
                postedAt: now.add(const Duration(milliseconds: 1)),
              ),
              _makePost(4, 'other', postedAt: now),
            ],
          );
          await repo.refreshThreadPage('t', const PageNumber(1));
          await db.customStatement(
            "UPDATE post_cache SET site_id = 'other' WHERE floor = 4",
          );
          final ids = [for (var i = 0; i < 400; i++) 'missing$i', 't'];
          var batches = 0;
          final stats = await repo.loadCatchupCacheStats(
            ids,
            window: window,
            checkCancelled: () {
              batches++;
            },
          );
          expect(batches, 2);
          expect(stats.keys, ['t']);
          expect(stats['t']!.opMs, window.fromMs);
          expect(stats['t']!.hasPriorPost, isTrue);
          expect(stats['t']!.windowPostCount, 1);
          await db.customStatement(
            'UPDATE post_cache SET is_deleted = 1 WHERE floor IN (1, 2)',
          );
          final after = await repo.loadCatchupCacheStats(['t'], window: window);
          expect(after['t']!.opMs, isNull);
          expect(after['t']!.hasPriorPost, isFalse);
          expect(after['t']!.windowPostCount, 0);
          expect(adapter.pageCalls, 1);
        },
      );

      test(
        'gist reads only first and last page, reuses fresh cache and never changes frozen board',
        () async {
          adapter.onList = (b, p, m) async => ThreadListPage(
            boardId: b,
            page: p,
            totalPages: 1,
            threads: [_makeSummary('B'), _makeSummary('A', replies: 45)],
          );
          await repo.refreshThreadList('2', page: 1);
          final before = await db.select(db.boardListPageTable).get();
          expect(before, isNotEmpty);
          final requested = <PageLocator>[];
          adapter.onPage = (id, locator) async {
            requested.add(locator);
            final first = locator is PageNumber;
            return ThreadPage(
              threadId: id,
              title: 'title',
              page: first ? 1 : 3,
              totalPages: 3,
              posts: [
                for (var n = first ? 1 : 41; n <= (first ? 20 : 46); n++)
                  _makePost(n, 'body', postedAt: now),
              ],
            );
          };
          final result = await repo.loadThreadPostsForGist('A');
          expect(result.opPost.floor, 1);
          expect(result.headPosts, hasLength(3));
          expect(result.tailPosts.last.floor, 46);
          expect(result.totalReplyCount, 45);
          await repo.loadThreadPostsForGist('A');
          final prefetcher = Prefetcher(repo);
          await prefetcher.prefetchThreadPage('A', const PageNumber(1));
          await prefetcher.prefetchThreadPage('A', const LastPage());
          expect(requested, [const PageNumber(1), const LastPage()]);
          await repo.loadThreadPostsForGist('A', forceRefreshTail: true);
          expect(requested, [
            const PageNumber(1),
            const LastPage(),
            const LastPage(),
          ]);
          expect(adapter.listCalls, 1);
          expect(await db.select(db.boardListPageTable).get(), before);
          expect(await db.select(db.readStateTable).get(), isEmpty);
        },
      );

      test(
        'reply landing without page or count crosses pages using the frozen open time',
        () async {
          final entry = ReadProgress(
            siteId: repo.siteId,
            threadId: 'thread',
            lastOpenedAt: now,
            lastReadPostId: '8',
            lastReadSortKey: 8,
          );
          final later = now.add(const Duration(minutes: 1));
          final requested = <PageLocator>[];
          adapter.onPage = (id, locator) async {
            requested.add(locator);
            return switch (locator) {
              LastPage() => ThreadPage(
                threadId: id,
                title: id,
                page: 3,
                totalPages: 3,
                posts: [_makePost(8, 'latest', postedAt: later)],
              ),
              PageNumber(page: 2) => ThreadPage(
                threadId: id,
                title: id,
                page: 2,
                totalPages: 3,
                posts: [
                  _makePost(4, 'same instant', postedAt: now),
                  _makePost(6, 'first new', postedAt: later),
                  _makePost(7, 'later new', postedAt: later),
                ],
              ),
              _ => throw StateError('Unexpected locator $locator'),
            };
          };

          final landing = await repo.resolveReplyLanding(
            'thread',
            entry: entry,
          );
          expect(landing.page.page, 2);
          expect(landing.postId, '6');
          expect(landing.refreshError, isNull);
          expect(requested, [const LastPage(), const PageNumber(2)]);

          for (final snapshot in [
            null,
            ReadProgress(
              siteId: repo.siteId,
              threadId: 'thread',
              lastOpenedAt: later,
            ),
          ]) {
            final latest = await repo.resolveReplyLanding(
              'thread',
              entry: snapshot,
            );
            expect(latest.page.page, 3);
            expect(latest.postId, '8');
          }
          expect(requested, [const LastPage(), const PageNumber(2)]);
        },
      );

      test(
        'reply estimate counts the OP, respects exact pages and ignores invalid counts',
        () async {
          final requested = <PageLocator>[];
          final later = now.add(const Duration(minutes: 1));
          for (final (count, savedPage, expected) in <(int?, int?, int?)>[
            (0, null, 1),
            (49, null, 1),
            (50, null, 2),
            (287, null, 6),
            (299, null, 6),
            (300, null, 7),
            (29999, null, 600),
            (29999, 412, 412),
            (-1, null, null),
            (null, null, null),
          ]) {
            final tid = 'count-$count-page-$savedPage';
            final page = expected ?? 1000;
            requested.clear();
            adapter.onPage = (id, loc) async {
              requested.add(loc);
              return ThreadPage(
                threadId: id,
                title: id,
                page: page,
                totalPages: 1000,
                posts: [
                  _makePost(page * 50 - 1, 'old', postedAt: now),
                  _makePost(page * 50, 'first', postedAt: later),
                ],
              );
            };
            final entry = ReadProgress(
              siteId: repo.siteId,
              threadId: tid,
              lastOpenedAt: now,
              lastTailPage: savedPage,
              lastReadReplyCount: count,
            );
            final result = await repo.resolveReplyLanding(
              tid,
              entry: entry,
              refreshTail: true,
            );
            expect(requested, [
              if (expected == null) const LastPage() else PageNumber(expected),
            ], reason: tid);
            expect(result.postId, '${page * 50}');
            expect(result.refreshError, isNull);
          }
        },
      );

      test(
        'reply estimate rechecks the boundary even when newer metadata and a fresh cached page exist',
        () async {
          final requested = <PageLocator>[];
          final later = now.add(const Duration(minutes: 1));
          adapter.onPage = (id, loc) async {
            requested.add(loc);
            final page = (loc as PageNumber).page;
            return ThreadPage(
              threadId: id,
              title: id,
              page: page,
              totalPages: 1000,
              posts: [
                if (page == 599) _makePost(29949, 'old', postedAt: now),
                if (page == 599 && requested.length > 1)
                  _makePost(29950, 'first', postedAt: later),
                if (page == 600) _makePost(29951, 'new', postedAt: later),
              ],
            );
          };
          await repo.refreshThreadPage('thread', const PageNumber(599));
          final result = await repo.resolveReplyLanding(
            'thread',
            entry: ReadProgress(
              siteId: repo.siteId,
              threadId: 'thread',
              lastOpenedAt: now,
              lastReadReplyCount: 29999,
            ),
          );
          expect(result.postId, '29950');
          expect(requested, [
            const PageNumber(599),
            const PageNumber(600),
            const PageNumber(599),
          ]);
        },
      );

      for (final mode in ['mixed', 'full', 'deleted', 'shrunk']) {
        test(
          'reply checkpoint survives cache eviction and later metadata ($mode)',
          () async {
            final requests = <PageLocator>[];
            final later = now.add(const Duration(minutes: 1));
            final old = _makePost(30000, 'last old', postedAt: now);
            final first = _makePost(30001, 'first new', postedAt: later);
            final newest = _makePost(50000, 'latest', postedAt: later);
            ThreadPage page(int n, int total, List<Post> posts) => ThreadPage(
              threadId: 'thread',
              title: 'thread',
              page: n,
              totalPages: total,
              posts: posts,
            );
            adapter.onPage = (_, _) async => page(600, 600, [old]);
            await repo.refreshThreadPage('thread', const PageNumber(600));
            await repo.saveReadProgress(
              threadId: 'thread',
              lastReadPostId: '15000',
              lastReadSortKey: 15000,
              lastReadReplyCount: 29999,
            );
            await CacheEvictor(db).clearPostCache();
            adapter.onPage = (_, _) async => page(1000, 1000, [newest]);
            await repo.refreshThreadPage('thread', const LastPage());
            final entry = await repo.loadReadProgress('thread');
            expect(entry?.lastReadPostId, '15000');
            expect(entry?.lastTailPage, 600);
            expect(entry?.lastTailPostId, '30000');
            final watched = (await repo.watchReadStates([
              'thread',
            ]).first)['thread'];
            expect(watched?.lastTailPage, 600);
            expect(watched?.lastTailPostId, '30000');
            adapter.onPage = (_, loc) async {
              requests.add(loc);
              return switch ((mode, loc)) {
                ('mixed', PageNumber(page: 600)) => page(600, 1000, [
                  old,
                  first,
                ]),
                ('full', PageNumber(page: 600)) => page(600, 1000, [old]),
                ('full', PageNumber(page: 601)) => page(601, 1000, [first]),
                ('deleted', PageNumber(page: 600)) => page(600, 1000, [newest]),
                ('deleted', PageNumber(page: 599)) => page(599, 1000, [
                  _makePost(30002, 'new', postedAt: later),
                ]),
                ('deleted', PageNumber(page: 598)) => page(598, 1000, [
                  _makePost(29998, 'older', postedAt: now),
                  first,
                ]),
                ('shrunk', PageNumber(page: 600)) => page(1, 598, [
                  _makePost(1, 'op', postedAt: now),
                ]),
                ('shrunk', PageNumber(page: 598)) => page(598, 598, [
                  old,
                  first,
                ]),
                _ => throw StateError('Unexpected page $loc: $requests'),
              };
            };
            final landing = await repo.resolveReplyLanding(
              'thread',
              entry: entry,
              refreshTail: true,
            );
            expect(landing.postId, '30001');
            expect(landing.refreshError, isNull);
            expect(requests, [
              const PageNumber(600),
              if (mode == 'full') const PageNumber(601),
              if (mode == 'deleted') const PageNumber(599),
              if (mode == 'deleted' || mode == 'shrunk') const PageNumber(598),
            ]);
          },
        );
      }

      test(
        'reply checkpoint recognizes an undated old tail and refreshes the next page',
        () async {
          final requests = <PageLocator>[];
          final old = _makePost(200, 'old', postedAt: DateTime.utc(1970));
          adapter.onPage = (id, loc) async {
            final n = (loc as PageNumber).page;
            requests.add(loc);
            return ThreadPage(
              threadId: id,
              title: id,
              page: n,
              totalPages: requests.length == 1 ? 4 : 900,
              posts: [
                if (n == 4)
                  old
                else
                  _makePost(
                    201,
                    'new',
                    postedAt: now.add(const Duration(minutes: 1)),
                  ),
              ],
            );
          };
          await repo.refreshThreadPage('thread', const PageNumber(4));
          await repo.saveReadProgress(threadId: 'thread', lastReadPostId: '3');
          final result = await repo.resolveReplyLanding(
            'thread',
            entry: await repo.loadReadProgress('thread'),
          );
          expect(result.postId, '201');
          expect(requests, [
            const PageNumber(4),
            const PageNumber(4),
            const PageNumber(5),
          ]);
        },
      );

      test(
        'same day merge, day reset and reversible preview preserve both images and versions',
        () async {
          const id = '501';
          now = DateTime(2026, 11, 26, 23, 58);
          await repo.saveReadProgress(
            threadId: id,
            lastReadPostId: '50',
            lastReadSortKey: 50,
            lastReadReplyCount: 49,
            activeSecondsDelta: 38,
            origin: ReadOrigin.dailyBrief,
          );
          await db.customStatement(
            "UPDATE read_state SET last_tail_page=2,last_tail_post_id='51'",
          );
          final old = await db.select(db.readStateTable).getSingle();
          final day = await db.select(db.dailyReadLogTable).getSingle();
          final checkpoint = await repo.loadReadProgress(id);
          now = now.add(const Duration(minutes: 1));
          final receipt = (await repo.markPeekRead(
            threadId: id,
            expected: checkpoint,
            replyCount: 50,
            origin: ReadOrigin.dailyCatalog,
          ))!;
          expect(
            await repo.markPeekRead(
              threadId: id,
              expected: checkpoint,
              replyCount: 50,
            ),
            isNull,
          );
          final seen = (await repo.loadReadProgress(id))!;
          expect(
            [
              seen.lastTailPage,
              seen.lastTailPostId,
              seen.lastReadPostId,
              seen.lastReadSortKey,
              seen.origin,
            ],
            [2, '51', '50', 50, ReadOrigin.dailyCatalog],
          );
          final result = await AgentSqlExecutor(
            db,
            siteId: repo.siteId,
            catalog: repo.catalog,
          ).execute('SELECT tid,origin,active_seconds FROM v_reading_log');
          expect(result.rows.single, [id, 'daily_catalog', 38]);
          now = now.add(const Duration(minutes: 2));
          expect(await repo.restoreReadSnapshot(receipt), isTrue);
          expect(await repo.restoreReadSnapshot(receipt), isTrue);
          expect(await db.select(db.readStateTable).getSingle(), old);
          expect(await db.select(db.dailyReadLogTable).getSingle(), day);
          final next = (await repo.markPeekRead(
            threadId: id,
            expected: checkpoint,
            replyCount: 50,
          ))!;
          expect(next.after.origin, 'peek');
          expect(next.dayAfter.activeSeconds, 0);
          await repo.saveReadProgress(
            threadId: id,
            origin: ReadOrigin.dailyCatalog,
            activeSecondsDelta: 9,
          );
          await repo.saveReadProgress(
            threadId: id,
            origin: ReadOrigin.dailyBrief,
            activeSecondsDelta: 38,
          );
          expect(await repo.restoreReadSnapshot(next), isFalse);
          final rows = await repo.loadReadStatesForThreads([
            id,
            for (var i = 0; i < 2100; i++) 'x$i',
          ]);
          final row = rows[id]!;
          expect(row.activeSeconds, 85);
          expect(row.origin, 'daily_catalog');
          expect(
            classifyRead(
              origin: ReadOrigin.dailyCatalog,
              seconds: row.activeSeconds,
              fullSeconds: row.fullSeconds,
            ).canFollow,
            isFalse,
          );
          expect(
            (await repo.watchReadStates([
              id,
              for (var i = 0; i < 2100; i++) 'x$i',
            ]).first)[id]!.origin,
            ReadOrigin.dailyCatalog,
          );
          final other = ForumRepository(
            adapter: _FakeAdapter(siteId: 'elsewhere'),
            db: db,
            scheduler: scheduler,
          );
          expect(await other.restoreReadSnapshot(next), isFalse);
          expect(await other.loadReadProgress(id), isNull);
          expect(adapter.pageCalls, 0);
        },
      );
      test(
        'historical unread keeps the checkpoint and signals and invalidates stale undo',
        () async {
          const id = 'long';
          await repo.saveReadProgress(
            threadId: id,
            lastReadPostId: '86',
            lastReadSortKey: 86,
            lastReadReplyCount: 95,
            activeSecondsDelta: 38,
            origin: ReadOrigin.dailyCatalog,
          );
          await db.customStatement(
            "UPDATE read_state SET last_tail_page=2,last_tail_post_id='96'",
          );
          final receipt = (await repo.markPeekRead(
            threadId: id,
            expected: await repo.loadReadProgress(id),
            replyCount: 96,
          ))!;
          final old = (await repo.loadReadProgress(id))!;
          expect(await repo.markThreadUnread(old), isTrue);
          expect(await repo.restoreReadSnapshot(receipt), isFalse);
          final after = await db.select(db.readStateTable).getSingle();
          expect(
            after,
            receipt.after.copyWith(
              markedUnread: true,
              readVersion: old.readVersion + 1,
            ),
          );
          expect(
            await db.select(db.dailyReadLogTable).getSingle(),
            receipt.dayAfter,
          );
          final unread = (await repo.watchReadStates([id]).first)[id]!;
          expect(unread.markedUnread, isTrue);
          expect(await repo.markThreadUnread(unread), isTrue);
          expect(await repo.markThreadUnread(old), isFalse);
          final redo = (await repo.markPeekRead(
            threadId: id,
            expected: unread,
            replyCount: 96,
            lastActivityMs: old.lastOpenedAt.millisecondsSinceEpoch,
          ))!;
          expect(redo.after.markedUnread, isFalse);
          expect(await repo.restoreReadSnapshot(redo), isTrue);
          expect(await db.select(db.readStateTable).getSingle(), after);
          await repo.saveReadProgress(threadId: id, lastReadPostId: '87');
          expect(await repo.markThreadUnread(unread), isFalse);
          final actual = (await repo.loadReadProgress(id))!;
          expect(actual.markedUnread, isFalse);
          expect(actual.lastReadPostId, '87');
          expect(adapter.pageCalls, 0);
        },
      );
      test(
        'preview insert undo deletes both rows and never records active seconds',
        () async {
          final receipt = (await repo.markPeekRead(
            threadId: 'a',
            expected: null,
            replyCount: 0,
          ))!;
          expect(receipt.dayAfter.fullSeconds, '{}');
          expect(
            (await repo.loadDailyReads(receipt.dayAfter.dateKey)).single.origin,
            'peek',
          );
          expect(await repo.restoreReadSnapshot(receipt), isTrue);
          expect(await repo.loadReadProgress('a'), isNull);
          expect(await repo.loadDailyReads(receipt.dayAfter.dateKey), isEmpty);
        },
      );
      test(
        'reply landing bounds long chronological searches and finds an interior boundary',
        () async {
          final requested = <int>[];
          adapter.onPage = (id, locator) async {
            final number = locator is PageNumber ? locator.page : 128;
            requested.add(number);
            if (requested.length > 16) {
              throw const NetworkException('too many requests');
            }
            return ThreadPage(
              threadId: id,
              title: id,
              page: number,
              totalPages: 128,
              posts: [
                for (final floor in [number * 2 - 1, number * 2])
                  _makePost(
                    floor,
                    'floor',
                    postedAt: floor < 76
                        ? now
                        : now.add(const Duration(minutes: 1)),
                  ),
              ],
            );
          };
          final landing = await repo.resolveReplyLanding(
            'thread',
            entry: ReadProgress(
              siteId: repo.siteId,
              threadId: 'thread',
              lastOpenedAt: now,
            ),
          );
          expect(landing.refreshError, isNull);
          expect(landing.postId, '76');
          expect(requested.length, lessThanOrEqualTo(16));
          expect(requested.toSet(), hasLength(requested.length));
        },
      );

      test(
        'reply landing checks a growing numbered tail and reuses it at the page boundary',
        () async {
          var grown = false;
          final requested = <PageLocator>[];
          adapter.onPage = (id, locator) async {
            requested.add(locator);
            if (locator is! PageNumber) {
              throw const NetworkException('lastpost failed');
            }
            final number = locator.page;
            return ThreadPage(
              threadId: id,
              title: id,
              page: number,
              totalPages: grown ? 7 : 6,
              posts: [
                if (number == 6) _makePost(288, 'known', postedAt: now),
                if (grown)
                  _makePost(
                    number == 6 ? 289 : 301,
                    'new',
                    postedAt: now.add(const Duration(minutes: 1)),
                  ),
              ],
            );
          };
          await repo.refreshThreadPage('thread', const PageNumber(6));
          requested.clear();
          grown = true;
          final result = await repo.resolveReplyLanding(
            'thread',
            entry: ReadProgress(
              siteId: repo.siteId,
              threadId: 'thread',
              lastOpenedAt: now,
            ),
            force: true,
          );
          expect(result.refreshError, isNull);
          expect(result.postId, '289');
          expect(requested, [const PageNumber(6), const PageNumber(7)]);
        },
      );

      test(
        'reply landing recovers a failed cold lastpost via the actual page count',
        () async {
          final requested = <PageLocator>[];
          adapter.onPage = (id, locator) async {
            requested.add(locator);
            if (locator is! PageNumber) throw const NetworkException('timeout');
            return ThreadPage(
              threadId: id,
              title: id,
              page: locator.page,
              totalPages: 6,
              posts: [_makePost(locator.page == 6 ? 294 : 1, 'post')],
            );
          };
          final result = await repo.resolveReplyLanding(
            'thread',
            entry: null,
            refreshTail: true,
          );
          expect(result.refreshError, isNull);
          expect(result.postId, '294');
          expect(requested, [
            const LastPage(),
            const PageNumber(1),
            const PageNumber(6),
          ]);
          adapter.onPage = (_, _) async => throw const AuthRequiredException();
          await expectLater(
            repo.resolveReplyLanding('another', entry: null, refreshTail: true),
            throwsA(isA<AuthRequiredException>()),
          );
          expect(adapter.pageCalls, 4);
        },
      );

      test(
        'reply landing cannot skip a new reply next to an undated probe',
        () async {
          adapter.onPage = (id, locator) async {
            final number = locator is PageNumber ? locator.page : 9;
            final date = number == 6
                ? DateTime.utc(1970)
                : number >= 7
                ? now.add(const Duration(minutes: 1))
                : now;
            return ThreadPage(
              threadId: id,
              title: id,
              page: number,
              totalPages: 9,
              posts: [_makePost(number, 'post', postedAt: date)],
            );
          };
          final result = await repo.resolveReplyLanding(
            'thread',
            entry: ReadProgress(
              siteId: repo.siteId,
              threadId: 'thread',
              lastOpenedAt: now,
            ),
          );
          expect(result.postId, '7');
          expect(result.refreshError, isNull);
        },
      );

      test('reply landing falls back to a cached page while offline', () async {
        final later = now.add(const Duration(minutes: 1));
        var beforeDeletion = true;
        adapter.onPage = (id, locator) async => ThreadPage(
          threadId: id,
          title: id,
          page: 1,
          totalPages: 2,
          posts: [
            _makePost(1, 'op', postedAt: now),
            if (beforeDeletion) _makePost(2, 'deleted', postedAt: later),
            _makePost(3, 'new', postedAt: later),
          ],
        );
        await repo.refreshThreadPage('thread', const PageNumber(1));
        beforeDeletion = false;
        await repo.refreshThreadPage('thread', const PageNumber(1));
        final entry = ReadProgress(
          siteId: repo.siteId,
          threadId: 'thread',
          lastOpenedAt: now,
        );
        adapter.onPage = (_, _) async =>
            throw const NetworkException('offline');
        final cached = await repo.resolveReplyLanding('thread', entry: entry);
        expect(cached.page.page, 1);
        expect(cached.postId, '3');
        expect(cached.refreshError?.message, 'offline');
        await expectLater(
          repo.resolveReplyLanding('uncached', entry: null),
          throwsA(isA<NetworkException>()),
        );
      });

      test(
        'reply landing keeps its cached target after revalidation fails',
        () async {
          adapter.onPage = (id, _) async => ThreadPage(
            threadId: id,
            title: id,
            page: 1,
            totalPages: 1,
            posts: [_makePost(1, 'op'), _makePost(2, 'last reply')],
          );
          await repo.refreshThreadPage('thread', const LastPage());
          adapter.onPage = (_, _) async => throw const ParseException('页面解析失败');

          final landing = await repo.resolveReplyLanding(
            'thread',
            entry: null,
            force: true,
          );
          expect(landing.postId, '2');
          expect(landing.refreshError, isA<ParseException>());
        },
      );

      test(
        'reply landing opens the original post when there are no replies',
        () async {
          adapter.onPage = (id, locator) async => ThreadPage(
            threadId: id,
            title: id,
            page: 1,
            totalPages: 1,
            posts: [_makePost(1, 'op', postedAt: now)],
          );
          final landing = await repo.resolveReplyLanding('thread', entry: null);
          expect(landing.page.page, 1);
          expect(landing.postId, '1');
        },
      );

      test('reply landing cancels an in-flight earlier-page search', () async {
        final earlierStarted = Completer<void>();
        final earlier = Completer<ThreadPage>();
        final later = now.add(const Duration(minutes: 1));
        adapter.onPage = (id, locator) async {
          if (locator == const PageNumber(1)) {
            earlierStarted.complete();
            return earlier.future;
          }
          return ThreadPage(
            threadId: id,
            title: id,
            page: 2,
            totalPages: 2,
            posts: [_makePost(2, 'new', postedAt: later)],
          );
        };
        final cancel = LlmCancelToken();
        final result = repo.resolveReplyLanding(
          'thread',
          entry: ReadProgress(
            siteId: repo.siteId,
            threadId: 'thread',
            lastOpenedAt: now,
          ),
          cancellation: cancel,
        );
        final expectation = expectLater(
          result,
          throwsA(isA<RequestCancelledException>()),
        );
        await earlierStarted.future;
        cancel.cancel();
        earlier.completeError(const NetworkException('closed'));
        await expectation;
        expect(adapter.pageCalls, 2);
      });

      test(
        'a sparse page cannot establish the original poster; page one repairs provisional metadata',
        () async {
          adapter.onPage = (id, locator) async {
            final n = locator is LastPage ? 2 : 1;
            return ThreadPage(
              threadId: id,
              title: id,
              page: n,
              totalPages: 2,
              posts: [_makePost(n == 1 ? 1 : 21, 'body')],
            );
          };
          await repo.refreshThreadPage('thread', const LastPage());
          expect((await repo.cachedThread('thread'))!.authorId, isEmpty);
          expect(await repo.cachedOriginalPosterId('thread'), isNull);
          // Simulate data persisted by a version that inferred OP from page two.
          await db.customStatement(
            "UPDATE thread_meta SET author_id = '21' WHERE thread_id = 'thread'",
          );
          expect(await repo.cachedOriginalPosterId('thread'), isNull);
          await repo.refreshThreadPage('thread', const PageNumber(1));
          expect((await repo.cachedThread('thread'))!.authorId, '1');
          expect(await repo.cachedOriginalPosterId('thread'), '1');
          await repo.refreshThreadPage('thread', const LastPage());
          expect((await repo.cachedThread('thread'))!.authorId, '1');
        },
      );

      test(
        'retiring a reader during a network request completes subscription cancellation cleanly',
        () async {
          final start = Completer<void>(), network = Completer<ThreadPage>();
          adapter.onPage = (_, _) async {
            start.complete();
            return network.future;
          };
          final token = LlmCancelToken();
          final errors = <Object>[];
          final subscription = repo
              .watchThreadPage(
                'thread',
                const PageNumber(1),
                cancellation: token,
              )
              .listen((_) {}, onError: errors.add);
          await start.future;
          token.cancel();
          final retired = subscription.cancel();
          network.completeError(
            const NetworkException('late transport failure'),
          );
          await retired;
          expect(errors, isEmpty);
          adapter.onPage = (_, _) async =>
              throw const NetworkException('active failure');
          await expectLater(
            repo.watchThreadPage('thread', const PageNumber(1)).first,
            throwsA(isA<NetworkException>()),
          );
        },
      );

      test(
        'filtered metadata preserves SWR slots, page peek stays unread, and daily progress survives reopening',
        () async {
          adapter.onList = (b, p, m) async => ThreadListPage(
            boardId: b,
            page: p,
            totalPages: 4,
            threads: [_makeSummary('A', replies: 10)],
          );
          await repo.refreshThreadList('2', page: 2);
          adapter.onList = (b, p, m) async => ThreadListPage(
            boardId: b,
            page: p,
            totalPages: 1,
            threads: [_makeSummary('A', replies: 25), _makeSummary('B')],
          );
          now = now.add(const Duration(seconds: 1));
          await repo.fetchThreadsInTimeWindow('2', filterSeconds: 172800);
          final meta = await db.select(db.threadMetaTable).get();
          expect(meta.firstWhere((r) => r.threadId == 'A').listPage, 2);
          expect(meta.firstWhere((r) => r.threadId == 'A').replyCount, 25);
          expect(meta.firstWhere((r) => r.threadId == 'B').listPage, isNull);
          expect((await repo.loadStatSnapshots(['A']))['A']!.length, 2);
          adapter.onPage = (id, _) async => ThreadPage(
            threadId: id,
            title: id,
            page: 1,
            totalPages: 1,
            posts: [_makePost(1, 'hello')],
          );
          await repo.refreshThreadPage('A', const PageNumber(1));
          expect((await repo.cachedFirstPage('A'))!.posts.single.id, '1');
          expect(await db.select(db.readStateTable).get(), isEmpty);
          expect(await db.select(db.dailyReadLogTable).get(), isEmpty);
          final yesterday = now.toLocal().toIso8601String().substring(0, 10),
              at = now.millisecondsSinceEpoch;
          await repo.saveReadProgress(
            threadId: 'A',
            lastReadReplyCount: 10,
            lastReadPostId: '1',
          );
          now = now.add(const Duration(minutes: 10));
          await repo.saveReadProgress(
            threadId: 'A',
            lastReadPostId: '2',
            lastReadReplyCount: 10,
          );
          now = now.add(const Duration(days: 1));
          await repo.saveReadProgress(threadId: 'A', lastReadReplyCount: 25);
          final log = (await repo.loadDailyReads(yesterday)).single;
          expect(log.firstOpenedAtMs, at);
          expect(log.lastReadPostId, '2');
          expect(log.lastReplyCountSeen, 10);
          expect((await repo.loadReadProgress('A'))!.lastReadReplyCount, 25);
        },
      );

      test(
        'cache hit preserves author preview and history uses the known reply count for a direct open',
        () async {
          final preview = AuthorPreview(
            userId: '11',
            username: 'member',
            userGroup: 'member group',
            rankLevel: 3,
            isOnline: true,
            postCount: 57,
            credits: 22,
            digestCount: 2,
            onlineHours: 14.5,
            readAccess: 10,
            registeredAt: DateTime.utc(2012, 7, 23),
            lastVisitAt: now,
          );
          adapter.onPage = (id, locator) async => ThreadPage(
            threadId: id,
            title: 'member topic',
            boardId: '6',
            page: 1,
            totalPages: 1,
            posts: [
              _makePost(11, 'text', floor: 1).copyWith(authorPreview: preview),
            ],
          );
          await repo.refreshThreadPage('remote', const PageNumber(1));
          expect(
            (await repo.watchThreadPage('remote', const PageNumber(1)).first)
                .posts
                .single
                .authorPreview,
            preview,
          );
          await repo.saveReadProgress(
            threadId: 'remote',
            lastReadPostId: '11',
            lastReadReplyCount: 99,
          );
          final stats = ProfileStatsStore(db);
          expect((await stats.loadFootprint('4d4y')).single.replyCount, 99);
          expect(
            (await stats.loadLocalUserIntersection(
              '4d4y',
              '11',
            )).readThreads.single.replyCount,
            99,
          );
        },
      );

      test(
        'caches latest list, isolates hot/digest, records snapshots, and handles SWR',
        () async {
          adapter.onList = (boardId, page, mode) async {
            return ThreadListPage(
              boardId: boardId,
              page: page,
              totalPages: 5,
              mode: mode,
              threads: <ThreadSummary>[
                _makeSummary(
                  '100',
                  boardId: boardId,
                  replies: 10,
                  isSticky: true,
                ),
                _makeSummary('200', boardId: boardId, replies: 25),
              ],
            );
          };

          expect(await repo.hasCachedThreadList('2'), isFalse);
          final firstEmit = await repo.watchThreadList('2').toList();
          expect(firstEmit.length, 1);
          expect(await repo.hasCachedThreadList('2'), isTrue);

          // Hot mode does not overwrite default cache.
          final hotEmit = await repo
              .watchThreadList('2', mode: ThreadListMode.hot)
              .toList();
          expect(hotEmit.single.mode, ThreadListMode.hot);

          // Advance clock and refresh again to produce 2 stat snapshots for velocity calculation.
          now = now.add(const Duration(minutes: 10));
          adapter.onList = (boardId, page, mode) async {
            return ThreadListPage(
              boardId: boardId,
              page: page,
              totalPages: 5,
              mode: mode,
              threads: <ThreadSummary>[
                _makeSummary('200', boardId: boardId, replies: 38),
              ],
            );
          };
          final swrEmits = await repo.watchThreadList('2').toList();
          expect(swrEmits.length, 2); // 1 cached + 1 fresh
          expect(swrEmits.last.threads.single.id, '200');

          final snapshots = await repo.loadStatSnapshots(<String>['200']);
          expect(snapshots['200']?.length, 2);
          expect(snapshots['200']!.last.replyCount, 38);

          final recent = await repo.loadRecentCachedThreads(
            boardIds: <String>['2'],
          );
          expect(recent.any((t) => t.id == '200'), isTrue);
        },
      );

      test(
        'refreshThreadList with updateListCache=false records stat snapshots without overwriting latest list page slots',
        () async {
          adapter.onList = (boardId, page, mode) async => ThreadListPage(
            boardId: boardId,
            page: page,
            totalPages: 5,
            mode: mode,
            threads: <ThreadSummary>[
              _makeSummary('old_1', boardId: boardId, replies: 10),
              _makeSummary('old_2', boardId: boardId, replies: 20),
            ],
          );
          await repo.refreshThreadList('2', page: 1);
          final initialMeta = await db.select(db.threadMetaTable).get();
          final initialFetchedAt = initialMeta
              .firstWhere((r) => r.threadId == 'old_1')
              .listFetchedAtMs;

          // Velocity sampling or background daily delta sync fetches fresh page 1
          // with updateListCache=false: snapshots & thread_meta update, but
          // listPage / listTotalPages / listFetchedAtMs remain untouched.
          now = now.add(const Duration(minutes: 30));
          adapter.onList = (boardId, page, mode) async => ThreadListPage(
            boardId: boardId,
            page: page,
            totalPages: 6,
            mode: mode,
            threads: <ThreadSummary>[
              _makeSummary('brand_new', boardId: boardId, replies: 5),
              _makeSummary('old_1', boardId: boardId, replies: 42),
            ],
          );
          await repo.refreshThreadList('2', page: 1, updateListCache: false);

          final cached = await repo.watchThreadList('2').first;
          expect(
            cached.threads.map((t) => t.id).toList(),
            unorderedEquals(<String>['old_1', 'old_2']),
          );
          expect(cached.totalPages, 5);

          final metaAfter = await db.select(db.threadMetaTable).get();
          final old1 = metaAfter.firstWhere((r) => r.threadId == 'old_1');
          final old2 = metaAfter.firstWhere((r) => r.threadId == 'old_2');
          final brandNew = metaAfter.firstWhere(
            (r) => r.threadId == 'brand_new',
          );
          expect(old1.listPage, 1);
          expect(old1.listFetchedAtMs, initialFetchedAt);
          expect(old1.replyCount, 42);
          expect(old2.listPage, 1);
          expect(brandNew.listPage, isNull);
          expect(brandNew.listFetchedAtMs, isNull);

          final snaps = await repo.loadStatSnapshots(<String>[
            'old_1',
            'brand_new',
          ]);
          expect(snaps['old_1']?.length, 2);
          expect(snaps['old_1']!.last.replyCount, 42);
          expect(snaps['brand_new']?.length, 1);
        },
      );

      test(
        'reconciles edits/deletions, suppresses overlapping pages, and upgrades via reparser',
        () async {
          adapter.onPage = (tid, at) async {
            return ThreadPage(
              threadId: tid,
              title: 'Test Thread',
              page: 1,
              totalPages: 2,
              boardId: '2',
              posts: <Post>[
                _makePost(10, 'p10'),
                _makePost(15, 'p15'),
                _makePost(20, 'p20'),
              ],
            );
          };

          await repo.refreshThreadPage('500', const PageNumber(1));

          // Second fetch: post 15 deleted, post 20 edited.
          now = now.add(const Duration(minutes: 2));
          adapter.onPage = (tid, at) async {
            return ThreadPage(
              threadId: tid,
              title: 'Test Thread',
              page: 1,
              totalPages: 2,
              boardId: '2',
              posts: <Post>[
                _makePost(10, 'p10'),
                _makePost(20, 'p20_edited', hash: 'h_20_v2'),
              ],
            );
          };
          final updated = await repo.refreshThreadPage(
            '500',
            const PageNumber(1),
          );
          expect(updated.posts[1].changedAt, now);

          final allCached = await repo.loadCachedThreadPosts(
            '500',
            includeDeleted: true,
          );
          expect(allCached.firstWhere((p) => p.id == '15').isDeleted, isTrue);

          // ContainingPost locates cached page directly.
          final locatedStream = await repo
              .watchThreadPage('500', const ContainingPost('20'))
              .toList();
          expect(locatedStream.first.posts.any((p) => p.id == '20'), isTrue);

          // Upgrade parser version -> triggers reparse without network call.
          final reparser = _UpgradingReparser(2);
          final upgradedRepo = ForumRepository(
            adapter: adapter,
            db: db,
            scheduler: scheduler,
            reparser: reparser,
            clock: () => now,
          );
          final otherSite = _FakeAdapter(siteId: 'other')
            ..onPage = (tid, _) async => ThreadPage(
              threadId: tid,
              title: 'Other site',
              page: 1,
              totalPages: 1,
              posts: [_makePost(25, 'other site only')],
            );
          await ForumRepository(
            adapter: otherSite,
            db: db,
            scheduler: scheduler,
          ).refreshThreadPage('500', const PageNumber(1));
          final pageCalls = adapter.pageCalls;
          expect(await upgradedRepo.loadCachedPostsByIds('500', []), isEmpty);
          expect(
            await upgradedRepo.loadCachedPostsByIds('other', ['10']),
            isEmpty,
          );
          final targeted = await upgradedRepo.loadCachedPostsByIds('500', [
            '20',
            '15',
            '15',
            '25',
            '999',
          ]);
          expect(targeted.keys, unorderedEquals(['15', '20']));
          expect(targeted['15']!.isDeleted, isTrue);
          expect(
            targeted['20']!.content.plainText(),
            'reparsed:<p>p20_edited</p>',
          );
          expect(reparser.calls, 2);
          expect(
            (await upgradedRepo.loadCachedPostsByIds('500', [
              '20',
            ]))['20']!.clientTag,
            'upgraded',
          );
          expect(reparser.calls, 2);
          expect(adapter.pageCalls, pageCalls);

          final reparsedPosts = await upgradedRepo.loadCachedThreadPosts('500');
          expect(reparser.calls, 3);
          expect(
            reparsedPosts.first.content.plainText(),
            startsWith('reparsed:'),
          );
          expect(reparsedPosts.first.clientTag, 'upgraded');
        },
      );

      test(
        'refresh compares old and fresh post hashes at the same parser version',
        () async {
          ThreadPage page(List<Post> posts) => ThreadPage(
            threadId: '501',
            title: 'Versioned edits',
            page: 1,
            totalPages: 1,
            posts: posts,
          );

          adapter.onPage = (_, _) async => page([
            _makePost(10, 'same', hash: 'v1_10'),
            _makePost(11, 'old', hash: 'v1_11'),
          ]);
          await repo.refreshThreadPage('501', const PageNumber(1));

          now = now.add(const Duration(minutes: 1));
          final reparser = _UpgradingReparser(2);
          final upgraded = ForumRepository(
            adapter: adapter,
            db: db,
            scheduler: scheduler,
            reparser: reparser,
            clock: () => now,
          );
          adapter.onPage = (_, _) async => page([
            _makePost(10, 'same', hash: 'v2_10'),
            _makePost(11, 'new', hash: 'v2_11'),
          ]);
          final fresh = await upgraded.refreshThreadPage(
            '501',
            const PageNumber(1),
          );
          expect(fresh.posts.first.changedAt, isNull);
          expect(fresh.posts.last.changedAt, now);
          expect(reparser.calls, 1);
        },
      );

      test(
        'reactive read progress, recent reads, Prefetcher dedupe, eviction, and history pruning',
        () async {
          adapter.onList = (b, p, m) async => ThreadListPage(
            boardId: b,
            page: p,
            totalPages: 2,
            threads: <ThreadSummary>[_makeSummary('777', boardId: b)],
          );
          adapter.onPage = (tid, at) async => ThreadPage(
            threadId: tid,
            title: 'Thread $tid',
            page: 1,
            totalPages: 1,
            boardId: '2',
            posts: <Post>[_makePost(1, 'hello ' * 40)],
          );

          await repo.refreshThreadList('2');

          final readUpdates = <Map<String, ReadProgress>>[];
          final sub = repo
              .watchReadStates(<String>['777'])
              .listen(readUpdates.add);
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await repo.saveReadProgress(
            threadId: '777',
            lastReadPostId: '1',
            lastReadSortKey: 1,
            lastReadReplyCount: 5,
          );
          await Future<void>.delayed(const Duration(milliseconds: 20));
          expect(readUpdates.last['777']?.lastReadPostId, '1');
          await sub.cancel();

          final recentReads = await repo.loadRecentReadEntries();
          expect(recentReads.single.threadId, '777');

          final prefetcher = Prefetcher(repo);
          await Future.wait(<Future<void>>[
            prefetcher.prefetchThreadIntent('777', scope: 's1'),
            prefetcher.prefetchThreadIntent('777', scope: 's1'),
          ]);
          expect(adapter.pageCalls, 1); // deduplicated!

          // CacheEvictor evicts post cache while preserving read_state.
          final evictor = CacheEvictor(db, maxBytes: 10);
          expect(await evictor.computeLogicalCacheBytes(), greaterThan(10));
          final evicted = await evictor.evictIfNeeded();
          expect(evicted, 1);
          expect(await repo.loadReadProgress('777'), isNotNull);

          await evictor.clearPostCache();
          expect(await evictor.computeLogicalCacheBytes(), 0);

          // HistoryPruner prunes old snapshots safely.
          final pruner = HistoryPruner(db);
          await pruner.prune(now.add(const Duration(days: 30)));
          final afterPrune = await repo.loadStatSnapshots(<String>['777']);
          expect(afterPrune, isEmpty);

          // LastPage lookup, overlapping page suppression, and watchSummarizedThreadIds.
          adapter.onPage = (tid, at) async => ThreadPage(
            threadId: tid,
            title: 'Overlap Thread',
            page: at is PageNumber ? at.page : 2,
            totalPages: 2,
            boardId: '2',
            posts: at is PageNumber && at.page == 1
                ? <Post>[
                    _makePost(1, 'a'),
                    _makePost(2, 'b'),
                    _makePost(3, 'c'),
                  ]
                : <Post>[_makePost(3, 'c_fresh'), _makePost(4, 'd')],
          );
          await repo.refreshThreadPage('888', const PageNumber(1));
          await repo.refreshThreadPage('888', const PageNumber(2));

          final p1Watch = await repo
              .watchThreadPage('888', const PageNumber(1))
              .toList();
          expect(p1Watch.first.posts.map((p) => p.id), <String>['1', '2']);

          final lastWatch = await repo
              .watchThreadPage('888', const LastPage())
              .toList();
          expect(lastWatch.first.page, 2);

          final sumIds = await repo.watchSummarizedThreadIds(<String>[
            '888',
          ]).first;
          expect(sumIds, isEmpty);
          expect(
            await repo.watchSummarizedThreadIds(const <String>[]).first,
            isEmpty,
          );
          expect(await repo.watchReadStates(const <String>[]).first, isEmpty);
          expect(await repo.loadStatSnapshots(const <String>[]), isEmpty);

          prefetcher.cancelScope('s1');
          await prefetcher.prefetchThreadPage(
            '888',
            const LastPage(),
            scope: 's2',
          );
        },
      );

      test(
        'searchCachedThreads filters by multi-term AND, author, boardId, soldOnly, siteId, recency, and limit',
        () async {
          final base = DateTime.utc(2026, 11, 26, 12, 0);
          ThreadSummary buildTrade({
            required String id,
            required String boardId,
            required String title,
            required String author,
            required DateTime lastPostAt,
            TradeSignal? tradeSignal,
          }) => ThreadSummary(
            id: id,
            boardId: boardId,
            title: title,
            authorName: author,
            authorId: 'u_$id',
            createdDate: DateTime.utc(2026, 11, 25),
            replyCount: 10,
            viewCount: 120,
            lastPostAt: lastPostAt,
            lastPosterName: author,
            tradeSignal: tradeSignal,
          );

          final board6Threads = <ThreadSummary>[
            buildTrade(
              id: 't_old_sold',
              boardId: '6',
              title: '出 Sony A7C2 黑色单机 已出 ¥11500',
              author: 'OldSeller',
              lastPostAt: base.subtract(const Duration(hours: 6)),
            ),
            buildTrade(
              id: 't_new_sold',
              boardId: '6',
              title: '【已出】索尼 a7c2 银色 11800元',
              author: 'AliceCam',
              lastPostAt: base.subtract(const Duration(hours: 1)),
            ),
            buildTrade(
              id: 't_selling',
              boardId: '6',
              title: '出 Sony A7C2 全套带镜头 ¥13500',
              author: 'BobGear',
              lastPostAt: base,
            ),
            buildTrade(
              id: 't_other_item',
              boardId: '6',
              title: '出富士 X100VI 银色 ¥11900',
              author: 'AliceCam',
              lastPostAt: base.subtract(const Duration(hours: 2)),
            ),
          ];
          final board2Threads = <ThreadSummary>[
            buildTrade(
              id: 't_disc',
              boardId: '2',
              title: 'Sony A7C2 冬季续航实测讨论',
              author: 'PhotoGeek',
              lastPostAt: base.subtract(const Duration(minutes: 30)),
            ),
          ];

          adapter.onList = (b, p, m) async => ThreadListPage(
            boardId: b,
            page: p,
            totalPages: 1,
            threads: b == '6' ? board6Threads : board2Threads,
          );
          await repo.refreshThreadList('6');
          await repo.refreshThreadList('2');

          // Seed another site to guarantee siteId isolation.
          final otherAdapter = _FakeAdapter(siteId: 'other_site')
            ..onList = (b, p, m) async => ThreadListPage(
              boardId: b,
              page: p,
              totalPages: 1,
              threads: <ThreadSummary>[
                buildTrade(
                  id: 't_other_site',
                  boardId: '6',
                  title: 'Sony A7C2 已出 9999',
                  author: 'CrossSite',
                  lastPostAt: base.add(const Duration(hours: 1)),
                  tradeSignal: const TradeSignal(
                    kind: TradeKind.sold,
                    priceText: '¥9999',
                  ),
                ),
              ],
            );
          final otherRepo = ForumRepository(
            adapter: otherAdapter,
            db: db,
            scheduler: scheduler,
            clock: () => now,
          );
          await otherRepo.refreshThreadList('6');

          // 1. Blank query returns empty immediately.
          expect(await repo.searchCachedThreads(query: '   '), isEmpty);

          // 2. Case-insensitive + recency ordering + siteId isolation.
          final allA7c2 = await repo.searchCachedThreads(query: 'a7c2');
          expect(allA7c2.map((t) => t.id), <String>[
            't_selling',
            't_disc',
            't_new_sold',
            't_old_sold',
          ]);

          // 3. Multi-term AND matching across title + authorName.
          final byTitleAndAuthor = await repo.searchCachedThreads(
            query: 'a7c2 alicecam',
          );
          expect(byTitleAndAuthor.map((t) => t.id), <String>['t_new_sold']);

          // 4. boardId filter excludes Discovery thread.
          final board6Only = await repo.searchCachedThreads(
            query: 'a7c2',
            boardId: '6',
          );
          expect(board6Only.map((t) => t.id), <String>[
            't_selling',
            't_new_sold',
            't_old_sold',
          ]);

          // 5. soldOnly filters strictly to TradeKind.sold, preserving recency order.
          final soldOnly = await repo.searchCachedThreads(
            query: 'a7c2',
            boardId: '6',
            soldOnly: true,
          );
          expect(soldOnly.map((t) => t.id), <String>[
            't_new_sold',
            't_old_sold',
          ]);
          expect(soldOnly.first.tradeSignal?.priceText, '¥11800');

          // 6. limit truncates results cleanly.
          final limited = await repo.searchCachedThreads(
            query: 'a7c2',
            limit: 2,
          );
          expect(limited.map((t) => t.id), <String>['t_selling', 't_disc']);

          // 7. Older matching thread beyond 300 newer unrelated rows is still found via SQL filtering,
          //    and literal `%` / `_` characters in query do not act as LIKE wildcards.
          final oldNeedle = buildTrade(
            id: 't_ancient_sold',
            boardId: '6',
            title: '【已出】莱卡 Q3 100%_成色 ¥35000',
            author: 'VintagePro',
            lastPostAt: base.subtract(const Duration(days: 40)),
          );
          final filler = List<ThreadSummary>.generate(
            350,
            (i) => buildTrade(
              id: 't_filler_$i',
              boardId: '6',
              title: '日常闲置杂物 #$i',
              author: 'filler_$i',
              lastPostAt: base.subtract(Duration(minutes: i + 1)),
            ),
          );
          adapter.onList = (b, p, m) async => ThreadListPage(
            boardId: b,
            page: p,
            totalPages: 1,
            threads: <ThreadSummary>[...filler, oldNeedle],
          );
          await repo.refreshThreadList('6');

          final ancientSold = await repo.searchCachedThreads(
            query: '莱卡 q3',
            boardId: '6',
            soldOnly: true,
          );
          expect(ancientSold.map((t) => t.id), <String>['t_ancient_sold']);
          expect(ancientSold.single.tradeSignal?.priceText, '¥35000');

          // Literal `%` and `_` must only match titles containing those characters.
          final literalWildcard = await repo.searchCachedThreads(
            query: '100%_',
            boardId: '6',
          );
          expect(literalWildcard.map((t) => t.id), <String>['t_ancient_sold']);
        },
      );

      test(
        'loadCachedThreadPages returns sparse cached pages, excludes deleted by default, and resolves overlaps by fresher page',
        () async {
          expect(await repo.loadCachedThreadPages('t_missing'), isEmpty);

          adapter.onPage = (tid, at) async {
            final p = (at as PageNumber).page;
            if (p == 1) {
              return ThreadPage(
                threadId: tid,
                title: 'Sparse Long Thread',
                page: 1,
                totalPages: 6,
                posts: <Post>[
                  _makePost(10, 'floor 1', floor: 1),
                  _makePost(20, 'floor 2', floor: 2),
                  _makePost(30, 'floor 3', floor: 3),
                ],
              );
            }
            if (p == 4) {
              return ThreadPage(
                threadId: tid,
                title: 'Sparse Long Thread',
                page: 4,
                totalPages: 6,
                posts: <Post>[
                  _makePost(40, 'floor 40', floor: 40),
                  _makePost(50, 'floor 41', floor: 41),
                  _makePost(60, 'floor 42', floor: 42),
                ],
              );
            }
            throw StateError('Unexpected page $p');
          };

          await repo.refreshThreadPage('t_sparse', const PageNumber(1));
          await repo.refreshThreadPage('t_sparse', const PageNumber(4));

          // Re-fetch page 4 with middle floor 50 deleted -> reconciled as deleted.
          adapter.onPage = (tid, at) async => ThreadPage(
            threadId: tid,
            title: 'Sparse Long Thread',
            page: 4,
            totalPages: 6,
            posts: <Post>[
              _makePost(40, 'floor 40', floor: 40),
              _makePost(60, 'floor 42', floor: 42),
            ],
          );
          await repo.refreshThreadPage('t_sparse', const PageNumber(4));

          // Fetch page 2 overlapping post 30 from page 1 -> fresher page 2 owns post 30.
          adapter.onPage = (tid, at) async => ThreadPage(
            threadId: tid,
            title: 'Sparse Long Thread',
            page: 2,
            totalPages: 6,
            posts: <Post>[
              _makePost(30, 'floor 3 shifted', floor: 3),
              _makePost(35, 'floor 4', floor: 4),
            ],
          );
          await repo.refreshThreadPage('t_sparse', const PageNumber(2));

          final callsBefore = adapter.pageCalls;
          final cached = await repo.loadCachedThreadPages('t_sparse');
          expect(adapter.pageCalls, callsBefore);
          expect(cached.keys.toList(), <int>[1, 2, 4]);
          expect(cached[1]!.map((p) => p.id), <String>['10', '20']);
          expect(cached[2]!.map((p) => p.id), <String>['30', '35']);
          expect(cached[4]!.map((p) => p.id), <String>['40', '60']);

          final withDeleted = await repo.loadCachedThreadPages(
            't_sparse',
            includeDeleted: true,
          );
          expect(withDeleted[4]!.map((p) => p.id), <String>['40', '50', '60']);
          expect(withDeleted[4]![1].isDeleted, isTrue);
        },
      );

      test(
        'loadCachedThreadLinkMetas returns local meta, OP excerpt, and reading breakpoint with zero network calls',
        () async {
          adapter.onList = (boardId, page, mode) async => ThreadListPage(
            boardId: boardId,
            page: page,
            totalPages: 1,
            threads: <ThreadSummary>[
              ThreadSummary(
                id: '3475706',
                boardId: '2',
                title: '有哪些让你好感度差的品牌？',
                authorName: 'alice',
                authorId: '1',
                createdDate: DateTime.utc(2026, 12, 3),
                replyCount: 47,
                viewCount: 900,
                lastPostAt: DateTime.utc(2026, 12, 4),
                lastPosterName: 'bob',
              ),
            ],
          );
          await repo.refreshThreadList('2');
          adapter.onPage = (tid, at) async => ThreadPage(
            threadId: tid,
            title: '有哪些让你好感度差的品牌？',
            boardId: '2',
            page: 1,
            totalPages: 1,
            posts: <Post>[
              _makePost(1, '我抛砖引玉：小天鹅洗烘套装旋钮坏了。', floor: 1).copyWith(
                clientTag: 'Re:Source',
                clientTagUrl:
                    'https://www.4d4y.com/forum/viewthread.php?tid=3419373',
              ),
              _makePost(14, '追觅主电机过保就坏。', floor: 14),
            ],
          );
          await repo.refreshThreadPage('3475706', const PageNumber(1));
          await repo.saveReadProgress(
            threadId: '3475706',
            lastReadPostId: '14',
            lastReadSortKey: 14,
            lastReadReplyCount: 47,
          );

          final callsBefore = adapter.pageCalls + adapter.listCalls;
          final metas = await repo.loadCachedThreadLinkMetas(<String>[
            '3475706',
            '9999999',
          ]);
          expect(adapter.pageCalls + adapter.listCalls, callsBefore);
          expect(metas.keys, <String>['3475706']);
          final meta = metas['3475706']!;
          expect(meta.title, '有哪些让你好感度差的品牌？');
          expect(meta.boardId, '2');
          expect(meta.replyCount, 47);
          expect(meta.opExcerpt, contains('小天鹅'));
          expect(meta.lastReadPostId, '14');
          expect(meta.lastReadFloor, 14);

          // Verify clientTagUrl round-tripped through post_cache.
          final cachedPages = await repo.loadCachedThreadPages('3475706');
          expect(
            cachedPages[1]!.first.clientTagUrl,
            'https://www.4d4y.com/forum/viewthread.php?tid=3419373',
          );
        },
      );

      test(
        'saveReadProgress accumulates per-thread activeSeconds in read_state and daily_read_log',
        () async {
          await repo.saveReadProgress(
            threadId: 't_dwell',
            lastReadPostId: 'p1',
            lastReadSortKey: 1,
            lastReadReplyCount: 10,
            activeSecondsDelta: 12,
          );
          await repo.saveReadProgress(
            threadId: 't_dwell',
            lastReadPostId: 'p5',
            lastReadSortKey: 5,
            lastReadReplyCount: 10,
            activeSecondsDelta: 138,
          );
          final states = await repo.loadReadStatesForThreads(const <String>[
            't_dwell',
          ]);
          expect(states['t_dwell']?.activeSeconds, 150);
          final dateKey = now.toLocal().toIso8601String().substring(0, 10);
          final daily = await repo.loadDailyReads(dateKey);
          final row = daily.firstWhere((r) => r.threadId == 't_dwell');
          expect(row.activeSeconds, 150);
        },
      );

      test(
        'deferred SWR revalidation and filtered syncs preserve persisted latest page snapshot across restart until committed',
        () async {
          final t1 = DateTime.utc(2026, 12, 14, 10, 0);
          final t2 = DateTime.utc(2026, 12, 14, 9, 0);
          final tFresh = DateTime.utc(2026, 12, 14, 10, 30);
          final tBumped = DateTime.utc(2026, 12, 14, 10, 28);
          final tAiLater = DateTime.utc(2026, 12, 14, 10, 45);

          adapter.onList = (boardId, page, mode) async => ThreadListPage(
            boardId: boardId,
            page: page,
            totalPages: 4,
            mode: mode,
            threads: <ThreadSummary>[
              _makeSummary(
                'old_1',
                boardId: boardId,
                replies: 10,
                lastPostAt: t1,
              ),
              _makeSummary(
                'old_2',
                boardId: boardId,
                replies: 20,
                lastPostAt: t2,
              ),
            ],
          );
          await repo.refreshThreadList('2', page: 1);

          // Background SWR revalidation with deferRevalidationCommit=true yields
          // cached first, then fresh, without overwriting persisted latest page.
          now = now.add(const Duration(minutes: 30));
          adapter.onList = (boardId, page, mode) async => ThreadListPage(
            boardId: boardId,
            page: page,
            totalPages: 5,
            mode: mode,
            threads: <ThreadSummary>[
              _makeSummary(
                'brand_new',
                boardId: boardId,
                replies: 5,
                lastPostAt: tFresh,
              ),
              _makeSummary(
                'old_2',
                boardId: boardId,
                replies: 42,
                lastPostAt: tBumped,
              ),
              _makeSummary(
                'old_1',
                boardId: boardId,
                replies: 10,
                lastPostAt: t1,
              ),
            ],
          );
          final emits = await repo
              .watchThreadList('2', deferRevalidationCommit: true)
              .toList();
          expect(emits, hasLength(2));
          expect(emits.first.threads.map((t) => t.id).toList(), <String>[
            'old_1',
            'old_2',
          ]);
          expect(emits.last.threads.map((t) => t.id).toList(), <String>[
            'brand_new',
            'old_2',
            'old_1',
          ]);

          // Simulate AI Intelligence daily sync updating thread_meta & snapshots
          // with even newer activity on old_2.
          now = now.add(const Duration(minutes: 15));
          adapter.onList = (boardId, page, mode) async => ThreadListPage(
            boardId: boardId,
            page: page,
            totalPages: 5,
            mode: mode,
            threads: <ThreadSummary>[
              _makeSummary(
                'ai_only_new',
                boardId: boardId,
                replies: 9,
                lastPostAt: tAiLater,
              ),
              _makeSummary(
                'old_2',
                boardId: boardId,
                replies: 60,
                lastPostAt: tAiLater,
              ),
            ],
          );
          await repo.fetchThreadsInTimeWindow('2', filterSeconds: 86400);
          await repo.refreshThreadList('2', page: 1, updateListCache: false);

          // Global thread_meta reflects fresher AI sync for AI/velocity queries.
          final liveOld2 = await repo.cachedThread('old_2');
          expect(liveOld2?.replyCount, 60);
          expect(liveOld2?.lastPostAt, tAiLater);

          // Simulate process restart with a brand new ForumRepository on same DB:
          // cached latest page 1 MUST remain exact frozen [old_1, old_2] order & stats.
          final reopened = ForumRepository(
            adapter: adapter,
            db: db,
            scheduler: scheduler,
            policy: const RevalidationPolicy(
              listFirstPageTtl: Duration(seconds: 60),
            ),
            clock: () => now,
          );
          final restored = await reopened
              .watchThreadList('2', deferRevalidationCommit: true)
              .first;
          expect(restored.threads.map((t) => t.id).toList(), <String>[
            'old_1',
            'old_2',
          ]);
          expect(restored.threads[1].replyCount, 20);
          expect(restored.threads[1].lastPostAt, t2);
          expect(restored.totalPages, 4);

          // Explicit commit of the buffered SWR page persists it without regressing
          // fresher thread_meta stats or appending duplicate stat snapshots.
          final snapsBeforeCommit = (await reopened.loadStatSnapshots(<String>[
            'old_2',
          ]))['old_2']!.length;
          await reopened.commitThreadListPage(emits.last);
          final afterCommit = await reopened
              .watchThreadList('2', deferRevalidationCommit: true)
              .first;
          expect(afterCommit.threads.map((t) => t.id).toList(), <String>[
            'brand_new',
            'old_2',
            'old_1',
          ]);
          expect((await reopened.cachedThread('old_2'))?.replyCount, 60);
          final snapsAfterCommit = (await reopened.loadStatSnapshots(<String>[
            'old_2',
          ]))['old_2']!.length;
          expect(snapsAfterCommit, snapsBeforeCommit);

          // Clearing thread_meta via StorageInspector also clears board_list_page_cache.
          await StorageInspector(db).clearCacheTable('thread_meta');
          expect(await db.select(db.boardListPageTable).get(), isEmpty);
        },
      );
    },
  );
  test(
    'v24 read_state migration keeps the bookmark without guessing a historical tail',
    () async {
      final adapter = _FakeAdapter();
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      addTearDown(scheduler.close);
      final now = DateTime.utc(2026, 11, 26, 12);
      final dir = await Directory.systemTemp.createTemp(
        'dejavu-reply-migration',
      );
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/db');
      final seed = DejavuDatabase(NativeDatabase(file));
      await seed.customStatement(
        'ALTER TABLE read_state DROP COLUMN last_tail_post_id',
      );
      await seed.customStatement(
        'ALTER TABLE read_state DROP COLUMN last_tail_page',
      );
      await seed.customStatement(
        "INSERT INTO read_state(site_id,thread_id,last_read_post_id,last_opened_at_ms,last_read_reply_count) VALUES ('4d4y','thread','42',123,29999)",
      );
      await seed.customStatement('PRAGMA user_version=24');
      await seed.close();

      ForumRepository open() => ForumRepository(
        adapter: adapter,
        db: DejavuDatabase(NativeDatabase(file)),
        scheduler: scheduler,
        clock: () => now,
      );
      final migrated = open();
      final entry = await migrated.loadReadProgress('thread');
      expect(entry?.lastReadPostId, '42');
      expect(entry?.lastOpenedAt.millisecondsSinceEpoch, 123);
      expect(entry?.lastReadReplyCount, 29999);
      expect(entry?.lastTailPage, isNull);
      expect(entry?.lastTailPostId, isNull);
      final requested = <PageLocator>[];
      adapter.onPage = (id, loc) async {
        requested.add(loc);
        final page = (loc as PageNumber).page;
        return ThreadPage(
          threadId: id,
          title: id,
          page: page,
          totalPages: 601,
          posts: [
            if (page == 600)
              _makePost(30000, 'last', postedAt: entry!.lastOpenedAt)
            else
              _makePost(30001, 'first new', postedAt: now),
          ],
        );
      };
      final result = await migrated.resolveReplyLanding(
        'thread',
        entry: entry,
        refreshTail: true,
      );
      expect(result.postId, '30001');
      expect(requested, [const PageNumber(600), const PageNumber(601)]);
      expect((await migrated.loadReadProgress('thread'))?.lastTailPage, isNull);
      await migrated.saveReadProgress(threadId: 'thread', lastReadPostId: '43');
      await migrated.db.close();
      final reopened = open();
      addTearDown(reopened.db.close);
      final after = await reopened.loadReadProgress('thread');
      expect(after?.lastReadPostId, '43');
      expect(after?.lastTailPage, 601);
      expect(after?.lastTailPostId, '30001');
    },
  );

  test(
    'v26 upgrade and partial v27 repair preserve the original checkpoint',
    () async {
      final dir = await Directory.systemTemp.createTemp('unread27');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/db');
      DejavuDatabase open() => DejavuDatabase(NativeDatabase(file));
      final seed = open();
      await seed.customStatement(
        "INSERT INTO read_state(site_id,thread_id,last_opened_at_ms,last_tail_page,active_seconds,origin,read_version) VALUES ('4d4y','a',12,2,38,'daily_catalog',5)",
      );
      final original = await seed.select(seed.readStateTable).getSingle();
      await seed.customStatement(
        'ALTER TABLE read_state DROP COLUMN marked_unread',
      );
      await seed.customStatement('PRAGMA user_version=26');
      await seed.close();
      for (var i = 0; i < 2; i++) {
        final db = open();
        expect(await db.select(db.readStateTable).getSingle(), original);
        await db.customStatement(
          i == 0
              ? 'ALTER TABLE read_state DROP COLUMN marked_unread'
              : 'UPDATE read_state SET marked_unread=1',
        );
        await db.close();
      }
      final restart = open();
      expect(
        await restart.select(restart.readStateTable).getSingle(),
        original.copyWith(markedUnread: true),
      );
      await restart.close();
    },
  );

  test('v25 read migration and v26 missing column repair are idempotent', () async {
    final dir = await Directory.systemTemp.createTemp('daily26');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/db');
    final seed = DejavuDatabase(NativeDatabase(file));
    for (final table in ['read_state', 'daily_read_log']) {
      for (final col in ['origin', 'full_seconds', 'read_version']) {
        await seed.customStatement('ALTER TABLE $table DROP COLUMN $col');
      }
    }
    await seed.customStatement(
      "INSERT INTO read_state(site_id,thread_id,last_opened_at_ms,last_tail_page,last_tail_post_id,active_seconds) VALUES('4d4y','a',1,2,'51',100)",
    );
    await seed.customStatement(
      "INSERT INTO daily_read_log(site_id,thread_id,date_key,first_opened_at_ms,last_opened_at_ms,active_seconds) VALUES('4d4y','a','2026-11-26',1,2,88)",
    );
    await seed.customStatement('PRAGMA user_version=25');
    await seed.close();
    for (var i = 0; i < 3; i++) {
      final fresh = DejavuDatabase(NativeDatabase(file));
      final state = await fresh.select(fresh.readStateTable).getSingle();
      final log = await fresh.select(fresh.dailyReadLogTable).getSingle();
      expect(
        [
          state.origin,
          state.lastTailPage,
          state.lastTailPostId,
          state.activeSeconds,
          state.lastReadPostId,
        ],
        ['feed', 2, '51', 100, null],
      );
      expect(
        [log.origin, log.activeSeconds, log.fullSeconds],
        ['feed', 88, ''],
      );
      if (i == 0) {
        await fresh.customStatement(
          'ALTER TABLE daily_read_log DROP COLUMN origin',
        );
        await fresh.customStatement(
          'ALTER TABLE read_state DROP COLUMN full_seconds',
        );
      }
      await fresh.close();
    }
  });

  group('Board list snapshot migrations', () {
    test(
      'v20 to v21 migration backfills board_list_page_cache so immediate AI sync never scrambles migrated latest cache',
      () async {
        final adapter = _FakeAdapter();
        final scheduler = RequestScheduler(
          minSpacing: Duration.zero,
          maxSpacing: Duration.zero,
        );
        addTearDown(scheduler.close);
        var now = DateTime.utc(2026, 11, 26, 12);
        final dir = Directory.systemTemp.createTempSync('dejavu_v20_v21_');
        addTearDown(() {
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        });
        final file = File('${dir.path}/v20.sqlite');

        final tA = DateTime.utc(2026, 12, 14, 9, 0);
        final tB = DateTime.utc(2026, 12, 14, 8, 0);
        final tBumped = DateTime.utc(2026, 12, 14, 11, 0);

        final seedDb = DejavuDatabase(NativeDatabase(file));
        final seedRepo = ForumRepository(
          adapter: adapter,
          db: seedDb,
          scheduler: scheduler,
          clock: () => now,
        );
        adapter.onList = (boardId, page, mode) async => ThreadListPage(
          boardId: boardId,
          page: page,
          totalPages: 3,
          mode: mode,
          threads: <ThreadSummary>[
            _makeSummary(
              'legacy_a',
              boardId: boardId,
              replies: 10,
              lastPostAt: tA,
            ),
            _makeSummary(
              'legacy_b',
              boardId: boardId,
              replies: 12,
              lastPostAt: tB,
            ),
          ],
        );
        await seedRepo.refreshThreadList('2', page: 1);
        await seedDb.customStatement('DROP TABLE board_list_page_cache');
        await seedDb.customStatement('PRAGMA user_version = 20');
        await seedDb.close();

        final upgraded = DejavuDatabase(NativeDatabase(file));
        addTearDown(upgraded.close);
        expect(upgraded.schemaVersion, 35);
        final upgradedRepo = ForumRepository(
          adapter: adapter,
          db: upgraded,
          scheduler: scheduler,
          clock: () => now,
        );
        // Migration immediately froze v20 thread_meta into board_list_page_cache.
        expect(
          await upgraded.select(upgraded.boardListPageTable).get(),
          hasLength(1),
        );

        // Even if AI Intelligence sync runs BEFORE the user opens board '2',
        // the migrated latest page 1 order & stats stay completely frozen.
        now = now.add(const Duration(hours: 2));
        adapter.onList = (boardId, page, mode) async => ThreadListPage(
          boardId: boardId,
          page: page,
          totalPages: 4,
          mode: mode,
          threads: <ThreadSummary>[
            _makeSummary(
              'ai_new',
              boardId: boardId,
              replies: 3,
              lastPostAt: tBumped,
            ),
            _makeSummary(
              'legacy_b',
              boardId: boardId,
              replies: 88,
              lastPostAt: tBumped,
            ),
          ],
        );
        await upgradedRepo.fetchThreadsInTimeWindow('2', filterSeconds: 86400);
        await upgradedRepo.refreshThreadList(
          '2',
          page: 1,
          updateListCache: false,
        );

        final legacyCached = await upgradedRepo
            .watchThreadList('2', deferRevalidationCommit: true)
            .first;
        expect(legacyCached.threads.map((t) => t.id).toList(), <String>[
          'legacy_a',
          'legacy_b',
        ]);
        expect(legacyCached.threads[1].replyCount, 12);
        expect(legacyCached.threads[1].lastPostAt, tB);
        expect(legacyCached.totalPages, 3);

        // Pagination moving threads onto page 2 never breaks hasCachedThreadList
        // or cachedEntryBoard for page 1.
        adapter.onList = (boardId, page, mode) async => ThreadListPage(
          boardId: boardId,
          page: page,
          totalPages: 3,
          mode: mode,
          threads: <ThreadSummary>[
            _makeSummary(
              'legacy_a',
              boardId: boardId,
              replies: 10,
              lastPostAt: tA,
            ),
            _makeSummary(
              'legacy_b',
              boardId: boardId,
              replies: 12,
              lastPostAt: tB,
            ),
          ],
        );
        await upgradedRepo.refreshThreadList('2', page: 2);
        expect(await upgradedRepo.hasCachedThreadList('2'), isTrue);
        expect(await upgradedRepo.cachedEntryBoard('2'), '2');
      },
    );
  });
}

final class _Cancel implements ForumCancellation {
  final _listeners = <void Function()>[];
  @override
  bool isCancelled = false;
  void cancel() {
    isCancelled = true;
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }

  @override
  void Function() addListener(void Function() listener) {
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }
}
