import 'dart:io';

import 'package:ai_core/ai_core.dart' show LlmCancelToken;
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:test/test.dart';

class _StubProfileAdapter implements UserProfileAdapter {
  _StubProfileAdapter(this.profile);

  UserProfile profile;
  int fetchCount = 0;
  ForumCancellation? authorCancellation;
  Future<UserThreadsPage> Function(String, String?)? search;

  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{
    ForumCapability.userProfile,
  };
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
  }) => throw UnimplementedError();
  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) => throw UnimplementedError();
  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<UserProfile> fetchUserProfile(String userId) async {
    fetchCount++;
    return profile;
  }

  @override
  Future<UserThreadsPage> fetchUserThreads(
    String userId, {
    String? pagePath,
    ForumCancellation? cancellation,
  }) {
    authorCancellation = cancellation;
    return search!(userId, pagePath);
  }

  @override
  Uri userProfileWebUri(String userId) =>
      Uri.parse('https://www.4d4y.com/forum/space.php?uid=$userId');
  @override
  Future<void> close() async {}
}

void main() {
  test(
    'v3 migration, atomic mark-read and durable paged author results',
    () async {
      final dir = await Directory.systemTemp.createTemp('dejavu_member_pages_');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/archive.sqlite');
      final old = DejavuDatabase(NativeDatabase(file));
      // v3 could leave an explicit mark without the metadata needed by a join.
      await old
          .into(old.readStateTable)
          .insert(
            ReadStateTableCompanion.insert(
              siteId: '4d4y',
              threadId: 'old',
              lastOpenedAtMs: 42,
            ),
          );
      await _removeV5Schema(old);
      await old.customStatement('DROP TABLE member_topic_page');
      await old.customStatement('PRAGMA user_version = 3');
      await old.close();

      final now = DateTime.utc(2026, 11, 27);
      final adapter = _StubProfileAdapter(
        UserProfile(userId: '9', username: 'member', fetchedAt: now),
      );
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      addTearDown(scheduler.close);
      var firstId = '100';
      adapter.search = (id, path) async => UserThreadsPage(
        userId: id,
        page: path == null ? 1 : 2,
        totalPages: 2,
        totalCount: 2,
        nextPagePath: path == null ? 'searchid=42&page=2' : null,
        items: [
          UserThreadItem(
            threadId: path == null ? firstId : '101',
            title: '相机',
            boardId: '6',
            boardName: 'Buy & Sell',
            authorId: id,
            authorName: 'member',
            createdDate: now,
            replyCount: 2,
            viewCount: 4,
            lastPostAt: now,
            lastPosterName: 'bob',
            tradeSignal: const TradeSignal(
              kind: TradeKind.sell,
              priceText: '¥100',
              isFreeShipping: true,
            ),
          ),
        ],
      );
      final db = DejavuDatabase(NativeDatabase(file));
      final repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
        clock: () => now,
      );
      final cancel = LlmCancelToken();
      final first = await repo.refreshMemberTopics(
        '9',
        page: 1,
        cancellation: cancel,
      );
      // The adapter gets the shared flight's cancellation, which fires once
      // every caller has cancelled (see request_coalescing_test.dart).
      expect(adapter.authorCancellation, isNotNull);
      expect(adapter.authorCancellation!.isCancelled, isFalse);
      await repo.refreshMemberTopics('9', page: 2, path: first.nextPagePath);
      await repo.refreshMemberTopics('9', page: 1);
      await repo.markThreadRead(
        ThreadSummary(
          id: '100',
          boardId: '6',
          title: '相机',
          authorName: 'member',
          authorId: '9',
          createdDate: now,
          replyCount: 2,
          viewCount: 4,
          lastPostAt: now,
          lastPosterName: 'bob',
        ),
      );
      expect(await repo.hasCachedThreadList('6'), isFalse);
      await db.close();

      final reopened = DejavuDatabase(NativeDatabase(file));
      addTearDown(reopened.close);
      final later = ForumRepository(
        adapter: adapter,
        db: reopened,
        scheduler: scheduler,
        clock: () => now.add(const Duration(days: 1)),
      );
      final cached = await later.cachedMemberTopics('9');
      expect(cached.fresh, isFalse);
      expect(cached.pages.map((p) => p.items.single.threadId), ['100', '101']);
      expect(
        cached.pages.first.items.single.tradeSignal,
        first.items.single.tradeSignal,
      );
      expect((await later.cachedMemberTopics('99')).pages, isEmpty);
      final stats = ProfileStatsStore(reopened);
      final history = await stats.loadFootprint('4d4y');
      expect(history.map((item) => item.title), ['相机', '帖子 #old']);
      expect(
        (await stats.loadReadingInsights('4d4y')).totalThreadsRead,
        history.length,
      );
      expect(
        (await stats.loadLocalUserIntersection('4d4y', '9')).readThreadCount,
        1,
      );
      firstId = '200';
      await later.refreshMemberTopics('9', page: 1);
      expect(
        (await later.cachedMemberTopics(
          '9',
        )).pages.single.items.single.threadId,
        '200',
      );
      adapter.search = (id, path) async =>
          throw const NetworkException('offline');
      await expectLater(
        later.refreshMemberTopics('9', page: 1),
        throwsA(isA<NetworkException>()),
      );
      expect(
        (await later.cachedMemberTopics(
          '9',
        )).pages.single.items.single.threadId,
        '200',
      );
    },
  );

  test(
    'v4 upgrades existing member pages and seeds the latest historical footprint',
    () async {
      final dir = await Directory.systemTemp.createTemp('dejavu_v4');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/old.sqlite'),
          old = DejavuDatabase(NativeDatabase(File('${dir.path}/old.sqlite')));
      await old.customStatement(
        "INSERT INTO member_topic_page VALUES('site','9',1,'{}',1)",
      );
      await old.customStatement(
        "INSERT INTO read_state(site_id,thread_id,last_read_post_id,last_opened_at_ms,last_read_reply_count) VALUES('site','topic','floor',100000,8)",
      );
      await _removeV5Schema(old);
      await old.customStatement('PRAGMA user_version=4');
      await old.close();
      final upgraded = DejavuDatabase(NativeDatabase(file));
      addTearDown(upgraded.close);
      expect(
        (await upgraded.select(upgraded.memberTopicPageTable).get())
            .single
            .userId,
        '9',
      );
      final footprint =
          (await upgraded.select(upgraded.dailyReadLogTable).get()).single;
      expect(footprint.lastReadPostId, 'floor');
      expect(footprint.lastReplyCountSeen, 8);
    },
  );

  test(
    'schema v5 gains an independent attachment flag and preserves existing rows',
    () async {
      final directory = await Directory.systemTemp.createTemp('dejavu_v5_');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/dejavu.sqlite');
      final old = DejavuDatabase(NativeDatabase(file));
      await old.customStatement(
        "INSERT INTO thread_meta(site_id,thread_id,board_id,title,author_name,author_id,created_date_ms,last_post_at_ms,last_poster_name,fetched_at_ms,has_image) VALUES('site','42','2','topic','member','9',0,0,'member',0,1)",
      );
      await old.customStatement(
        'ALTER TABLE thread_meta DROP COLUMN has_attachment',
      );
      await old.customStatement('PRAGMA user_version=5');
      await old.close();
      final db = DejavuDatabase(NativeDatabase(file));
      final migrated = (await db.select(db.threadMetaTable).get()).single;
      expect(migrated.hasImage, isTrue);
      expect(migrated.hasAttachment, isFalse);
      await db
          .update(db.threadMetaTable)
          .write(const ThreadMetaTableCompanion(hasAttachment: Value(true)));
      await db.close();
      final reopened = DejavuDatabase(NativeDatabase(file));
      addTearDown(reopened.close);
      final summary = (await ProfileStatsStore(
        reopened,
      ).loadLocalUserIntersection('site', '9')).cachedThreads.single;
      expect(summary.hasImage, isTrue);
      expect(summary.hasAttachment, isTrue);
    },
  );

  for (final version in [1, 2]) {
    test(
      'schema v$version migrates historical hours exactly once and retains active time',
      () async {
        final dir = await Directory.systemTemp.createTemp('dejavu_migration_');
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/archive.sqlite');
        final old = DejavuDatabase(NativeDatabase(file));
        final at = DateTime(2026, 11, 27, 9);
        for (var i = 0; i < 8; i++) {
          await old
              .into(old.readStateTable)
              .insert(
                ReadStateTableCompanion.insert(
                  siteId: 'site',
                  threadId: '$i',
                  lastOpenedAtMs: at.millisecondsSinceEpoch,
                ),
              );
        }
        await old.customStatement(
          'ALTER TABLE post_cache DROP COLUMN author_preview_json',
        );
        if (version == 1) {
          await old.customStatement('DROP TABLE reading_activity');
          await old.customStatement('DROP TABLE user_profile_cache');
        } else {
          await ProfileStatsStore(old).recordReadingActivity(
            siteId: 'site',
            at: at,
            openedDelta: 2,
            activeSecondsDelta: 90,
          );
        }
        await _removeV5Schema(old);
        await old.customStatement('DROP TABLE member_topic_page');
        await old.customStatement('PRAGMA user_version = $version');
        await old.close();
        final upgraded = DejavuDatabase(NativeDatabase(file));
        expect(upgraded.schemaVersion, 32);
        expect(
          (await upgraded.select(upgraded.dailyReadLogTable).get()).length,
          8,
        );
        expect(
          (await upgraded
                  .customSelect(
                    "SELECT name FROM sqlite_master WHERE type='index' AND name='daily_read_log_date_idx'",
                  )
                  .get())
              .length,
          1,
        );
        final store = ProfileStatsStore(upgraded);
        await store.recordReadingActivity(
          siteId: 'site',
          at: at.add(const Duration(hours: 1)),
          openedDelta: 1,
        );
        await upgraded.close();
        final reopened = DejavuDatabase(NativeDatabase(file));
        addTearDown(reopened.close);
        final insights = await ProfileStatsStore(
          reopened,
        ).loadReadingInsights('site', now: at.add(const Duration(hours: 2)));
        expect(insights.weekThreadsOpened, 9);
        expect(insights.hourlyOpens[9], 8);
        expect(insights.totalActiveSeconds, version == 1 ? 0 : 90);
      },
    );
  }

  group('ProfileStatsStore', () {
    late DejavuDatabase db;
    late ProfileStatsStore store;
    late DateTime now;

    setUp(() {
      now = DateTime(2026, 11, 27, 22, 30);
      db = DejavuDatabase(NativeDatabase.memory());
      store = ProfileStatsStore(
        db,
        clock: () => now,
        catalog: BoardCatalog(
          'site',
          const [Board(id: '6', name: '交易')],
          bindings: const {
            TradeExtension.id: {'6'},
          },
        ),
      );
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'all calendar days including a DST boundary have exactly one heatmap cell',
      () async {
        final day = DateTime(2026, 3, 8, 13);
        await store.recordReadingActivity(
          siteId: 'site',
          at: day,
          openedDelta: 1,
          activeSecondsDelta: 60,
        );
        final insights = await store.loadReadingInsights(
          'site',
          now: DateTime(2026, 3, 10),
          heatmapDays: 56,
        );
        expect(
          insights.dailyHeatmap.map((d) => d.dateKey).toSet(),
          hasLength(56),
        );
        expect(
          insights.dailyHeatmap
              .singleWhere((d) => d.dateKey == '2026-03-08')
              .activeSeconds,
          60,
        );
      },
    );

    test(
      'Monday-aligned heatmap weeks compute currentStreakDays and activeDaysInWindow accurately',
      () async {
        // 2026-12-03 is Thursday (weekday == 4)
        final thursday = DateTime(2026, 12, 3, 21, 0);
        // Active on Tue, Wed, Thu -> 3-day streak ending today; plus an older day -> 4 active days
        for (final day in [
          DateTime(2026, 11, 25, 10, 0),
          DateTime(2026, 12, 1, 9, 0),
          DateTime(2026, 12, 2, 18, 0),
          DateTime(2026, 12, 3, 20, 0),
        ]) {
          await store.recordReadingActivity(
            siteId: 'site',
            at: day,
            openedDelta: 1,
            activeSecondsDelta: 120,
          );
        }

        final w12 = await store.loadReadingInsights(
          'site',
          now: thursday,
          heatmapWeeks: 12,
        );
        // 11 full weeks (77 days) + Mon..Thu (4 days) = 81 days
        expect(w12.dailyHeatmap.length, 81);
        final firstDate = DateTime.parse(w12.dailyHeatmap.first.dateKey);
        expect(firstDate.weekday, DateTime.monday);
        expect(w12.dailyHeatmap.last.dateKey, '2026-12-03');
        expect(w12.currentStreakDays, 3);
        expect(w12.activeDaysInWindow, 4);

        // 16 weeks on desktop: 15 full weeks (105) + 4 = 109 days
        final w16 = await store.loadReadingInsights(
          'site',
          now: thursday,
          heatmapWeeks: 16,
        );
        expect(w16.dailyHeatmap.length, 109);
        expect(
          DateTime.parse(w16.dailyHeatmap.first.dateKey).weekday,
          DateTime.monday,
        );

        // Streak also counts if user read yesterday (Dec 3) when checking on Friday (Dec 4) with no activity today yet
        final friday = DateTime(2026, 12, 4, 9, 0);
        final onFriday = await store.loadReadingInsights('site', now: friday);
        expect(onFriday.currentStreakDays, 3);

        // Streak resets to 0 on Saturday (Dec 5) when neither Fri nor Sat had activity
        final saturday = DateTime(2026, 12, 5, 9, 0);
        final onSaturday = await store.loadReadingInsights(
          'site',
          now: saturday,
        );
        expect(onSaturday.currentStreakDays, 0);
      },
    );
    test(
      'member totals include older threads outside the preview and footprints page beyond 200',
      () async {
        await db.batch((batch) {
          for (var i = 1; i <= 206; i++) {
            batch.insert(
              db.threadMetaTable,
              ThreadMetaTableCompanion.insert(
                siteId: 'site',
                threadId: '$i',
                boardId: '6',
                title: 'topic $i',
                authorId: 'member',
                authorName: 'member',
                createdDateMs: i,
                lastPostAtMs: i,
                lastPosterName: 'member',
                fetchedAtMs: i,
              ),
            );
            batch.insert(
              db.readStateTable,
              ReadStateTableCompanion.insert(
                siteId: 'site',
                threadId: '$i',
                lastOpenedAtMs: i,
              ),
            );
          }
        });
        final local = await store.loadLocalUserIntersection('site', 'member');
        expect(local.readThreadCount, 206);
        expect(local.tradeThreadsByBoard, {'6': 206});
        expect(local.readThreads.length, 30);
        final lastPage = await store.loadFootprint('site', offset: 200);
        expect(lastPage.map((t) => t.threadId), ['6', '5', '4', '3', '2', '1']);
      },
    );
    test(
      'records reading_activity, computes heatmap/24h/board shares, and survives cache clear',
      () async {
        // Seed thread_meta + read_state + ai_summary + post_cache
        await db
            .into(db.threadMetaTable)
            .insert(
              ThreadMetaTableCompanion.insert(
                siteId: '4d4y',
                threadId: 't1',
                boardId: '2',
                title: 'Linux 桌面讨论',
                authorName: 'alice',
                authorId: '100',
                createdDateMs: now.millisecondsSinceEpoch,
                lastPostAtMs: now.millisecondsSinceEpoch,
                lastPosterName: 'bob',
                fetchedAtMs: now.millisecondsSinceEpoch,
              ),
            );
        await db
            .into(db.threadMetaTable)
            .insert(
              ThreadMetaTableCompanion.insert(
                siteId: '4d4y',
                threadId: 't2',
                boardId: '6',
                title: '[出] Mac Mini M4 ¥3800 包邮',
                authorName: 'alice',
                authorId: '100',
                createdDateMs: now.millisecondsSinceEpoch,
                lastPostAtMs: now.millisecondsSinceEpoch,
                lastPosterName: 'alice',
                fetchedAtMs: now.millisecondsSinceEpoch,
              ),
            );
        await db
            .into(db.readStateTable)
            .insert(
              ReadStateTableCompanion.insert(
                siteId: '4d4y',
                threadId: 't1',
                lastOpenedAtMs: now.toUtc().millisecondsSinceEpoch,
              ),
            );
        await db
            .into(db.readStateTable)
            .insert(
              ReadStateTableCompanion.insert(
                siteId: '4d4y',
                threadId: 't2',
                lastOpenedAtMs: now
                    .subtract(const Duration(hours: 2))
                    .toUtc()
                    .millisecondsSinceEpoch,
              ),
            );
        await db
            .into(db.postCacheTable)
            .insert(
              PostCacheTableCompanion.insert(
                siteId: '4d4y',
                postId: 'p1',
                threadId: 't1',
                sortKey: 1,
                authorName: 'alice',
                authorId: '100',
                postedAtMs: now.millisecondsSinceEpoch,
                rawHtml: '<p>hi</p>',
                contentJson: '{"v":1,"b":[]}',
                parserVersion: 1,
                contentHash: 'h1',
                fetchedAtMs: now.millisecondsSinceEpoch,
              ),
            );

        // First test backfill when reading_activity is empty
        final backfilled = await store.loadReadingInsights('4d4y', now: now);
        expect(backfilled.totalThreadsRead, 2);
        expect(backfilled.weekThreadsOpened, 2);
        expect(backfilled.boardShares.length, 2);

        // Now record explicit reading_activity across hours & days
        await store.recordReadingActivity(
          siteId: '4d4y',
          at: DateTime(2026, 11, 27, 22, 10),
          openedDelta: 2,
          activeSecondsDelta: 420,
        );
        await store.recordReadingActivity(
          siteId: '4d4y',
          at: DateTime(2026, 11, 27, 22, 40),
          openedDelta: 1,
          activeSecondsDelta: 180,
        );
        await store.recordReadingActivity(
          siteId: '4d4y',
          at: DateTime(2026, 11, 20, 8, 15),
          openedDelta: 1,
          activeSecondsDelta: 120,
        );

        final insights = await store.loadReadingInsights('4d4y', now: now);
        expect(insights.totalActiveSeconds, 720);
        expect(insights.weekActiveSeconds, 600);
        expect(insights.weekThreadsOpened, 3);
        expect(insights.hourlySeconds[22], 600);
        expect(insights.hourlyOpens[22], 3);
        expect(insights.peakHour, 22);
        expect(insights.rhythmPersona, '深夜读者');
        // 2026-11-27 is Friday -> 11 full weeks (77) + Mon..Fri (5) = 82 days
        expect(insights.dailyHeatmap.length, 82);
        expect(
          DateTime.parse(insights.dailyHeatmap.first.dateKey).weekday,
          DateTime.monday,
        );
        expect(insights.dailyHeatmap.last.activeSeconds, 600);
        expect(insights.currentStreakDays, 1);
        expect(insights.activeDaysInWindow, 2);

        // Footprint filtering, board counts, sorting & deletion
        final allFootprint = await store.loadFootprint('4d4y');
        expect(allFootprint.length, 2);
        expect(allFootprint.first.hasLocalMeta, isTrue);
        expect(allFootprint.first.toThreadSummary().title, isNotEmpty);

        final boardCounts = await store.loadFootprintBoardCounts('4d4y');
        expect(boardCounts.length, 2);
        expect(boardCounts.map((b) => b.boardId).toSet(), {'2', '6'});
        expect(boardCounts.every((b) => b.count == 1), isTrue);

        final byLastReply = await store.loadFootprint(
          '4d4y',
          sort: FootprintSort.lastReply,
        );
        expect(byLastReply.length, 2);
        final onlyNewReplies = await store.loadFootprint(
          '4d4y',
          hasNewRepliesOnly: true,
        );
        expect(onlyNewReplies.every((item) => item.hasNewReplies), isTrue);

        final tradeFootprint = await store.loadFootprint(
          '4d4y',
          scope: BoardScope.only(['6']),
        );
        expect(tradeFootprint.length, 1);
        expect(tradeFootprint.single.tradeSignal?.priceText, '¥3800');
        final searchFootprint = await store.loadFootprint(
          '4d4y',
          searchQuery: 'Linux',
        );
        expect(searchFootprint.length, 1);

        // Local user intersection
        final intersection = await store.loadLocalUserIntersection(
          '4d4y',
          '100',
        );
        expect(intersection.readThreads.length, 2);
        expect(intersection.cachedThreads.length, 2);
        expect(intersection.tradeThreadsByBoard, {'6': 1});
        expect(intersection.cachedPostCount, 1);

        // CacheEvictor.clearPostCache must NEVER evict reading_activity or read_state
        await CacheEvictor(db).clearPostCache();
        final afterClear = await store.loadReadingInsights('4d4y', now: now);
        expect(afterClear.totalActiveSeconds, 720);
        expect(afterClear.totalThreadsRead, 2);

        await store.deleteFootprintEntry('4d4y', 't1');
        expect((await store.loadFootprint('4d4y')).length, 1);
      },
    );

    test('watches user profile with SWR cache & revalidation', () async {
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      addTearDown(scheduler.close);

      final v1 = UserProfile(
        userId: '141634',
        username: 'hummer1114',
        fetchedAt: now.toUtc(),
        postCount: 36500,
      );
      final adapter = _StubProfileAdapter(v1);

      final first = await store
          .watchUserProfile(
            '4d4y',
            '141634',
            adapter: adapter,
            scheduler: scheduler,
          )
          .toList();
      expect(first.length, 1);
      expect(first.single.postCount, 36500);
      expect(adapter.fetchCount, 1);

      // Fresh cache within TTL -> no network fetch!
      final cachedOnly = await store
          .watchUserProfile(
            '4d4y',
            '141634',
            adapter: adapter,
            scheduler: scheduler,
          )
          .toList();
      expect(cachedOnly.length, 1);
      expect(adapter.fetchCount, 1);

      // Force refresh -> yields cached then fresh!
      adapter.profile = UserProfile(
        userId: '141634',
        username: 'hummer1114',
        fetchedAt: now.toUtc(),
        postCount: 36534,
      );
      final forced = await store
          .watchUserProfile(
            '4d4y',
            '141634',
            adapter: adapter,
            scheduler: scheduler,
            force: true,
          )
          .toList();
      expect(forced.length, 2);
      expect(forced.first.postCount, 36500);
      expect(forced.last.postCount, 36534);
      expect(adapter.fetchCount, 2);
    });
  });

  group('ProfileStatsStore independent migration and member fixtures', () {
    test(
      'v14->v15 migration creates post_cache_author_idx idempotently',
      () async {
        final dir = await Directory.systemTemp.createTemp('dejavu_v14_v15_');
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/v14.sqlite');
        final old = DejavuDatabase(NativeDatabase(file));
        await old.customStatement('DROP INDEX IF EXISTS post_cache_author_idx');
        await old.customStatement('PRAGMA user_version = 14');
        await old.close();

        final upgraded = DejavuDatabase(NativeDatabase(file));
        addTearDown(upgraded.close);
        final idxRows = await upgraded
            .customSelect(
              "SELECT name FROM sqlite_master WHERE type = 'index' AND name = 'post_cache_author_idx'",
            )
            .get();
        expect(idxRows.length, 1);
        expect(idxRows.single.read<String>('name'), 'post_cache_author_idx');
      },
    );

    test(
      'loadMemberActivityStats classifies starterOp/opReply/otherReply and computes ratios',
      () async {
        final db = DejavuDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final store = ProfileStatsStore(db);
        final baseTime = DateTime.utc(2026, 12, 1, 10, 0);

        // Empty user stats
        final empty = await store.loadMemberActivityStats('4d4y', '999');
        expect(empty.cachedTotalPosts, 0);
        expect(empty.distinctThreadCount, 0);
        expect(empty.coverageRatio, isNull);
        expect(empty.hourlyCounts.length, 24);

        // Save user profile cache with postCount = 10 -> coverageRatio testable
        await store.saveCachedProfile(
          '4d4y',
          UserProfile(
            userId: 'u1',
            username: 'alice',
            fetchedAt: baseTime,
            postCount: 10,
          ),
        );

        // Thread 1 authored by u1 in board 2 (Discovery)
        await db
            .into(db.threadMetaTable)
            .insert(
              ThreadMetaTableCompanion.insert(
                siteId: '4d4y',
                threadId: 't1',
                boardId: '2',
                title: '如何选购机械键盘',
                authorName: 'alice',
                authorId: 'u1',
                createdDateMs: baseTime.millisecondsSinceEpoch,
                lastPostAtMs: baseTime.millisecondsSinceEpoch,
                lastPosterName: 'alice',
                fetchedAtMs: baseTime.millisecondsSinceEpoch,
              ),
            );
        // Thread 2 authored by u2 in board 6 (Buy & Sell)
        await db
            .into(db.threadMetaTable)
            .insert(
              ThreadMetaTableCompanion.insert(
                siteId: '4d4y',
                threadId: 't2',
                boardId: '6',
                title: '出一部成色极佳的徕卡 Q3',
                authorName: 'bob',
                authorId: 'u2',
                createdDateMs: baseTime.millisecondsSinceEpoch,
                lastPostAtMs: baseTime.millisecondsSinceEpoch,
                lastPosterName: 'alice',
                fetchedAtMs: baseTime.millisecondsSinceEpoch,
              ),
            );

        Future<void> insertPost({
          required String postId,
          required String threadId,
          required int floor,
          required DateTime postedAt,
          required Content content,
          DateTime? editedAt,
          String? clientTag,
          bool isDeleted = false,
        }) {
          return db
              .into(db.postCacheTable)
              .insert(
                PostCacheTableCompanion.insert(
                  siteId: '4d4y',
                  postId: postId,
                  threadId: threadId,
                  sortKey: floor,
                  floor: Value(floor),
                  authorName: 'alice',
                  authorId: 'u1',
                  postedAtMs: postedAt.millisecondsSinceEpoch,
                  editedAtMs: Value(editedAt?.millisecondsSinceEpoch),
                  clientTag: Value(clientTag),
                  rawHtml: '',
                  contentJson: ContentCodec.encode(content),
                  parserVersion: 3,
                  contentHash: 'h_$postId',
                  isDeleted: Value(isDeleted),
                  fetchedAtMs: postedAt.millisecondsSinceEpoch,
                ),
              );
        }

        // 1. starterOp (floor == 1, with image + edit)
        await insertPost(
          postId: 'p1',
          threadId: 't1',
          floor: 1,
          postedAt: baseTime,
          editedAt: baseTime.add(const Duration(minutes: 5)),
          clientTag: 'iPhone',
          content: Content([
            TextBlock([const TextRun('机械键盘手感对比评测长文内容如下')]),
            const ImageBlock(url: 'https://example.com/1.jpg'),
          ]),
        );
        // 2. opReply (floor == 3 in own thread t1, WITH QuoteBlock)
        await insertPost(
          postId: 'p2',
          threadId: 't1',
          floor: 3,
          postedAt: baseTime.add(const Duration(hours: 1)),
          clientTag: 'iPhone',
          content: Content([
            QuoteBlock([
              TextBlock([TextRun('红轴和茶轴哪个更适合码字？' * 5)]),
            ], authorName: 'charlie'),
            TextBlock([const TextRun('茶轴段落感更清晰，长时间打字也不累。')]),
          ]),
        );
        // 3. otherReply (floor == 5 in bob's thread t2, NO QuoteBlock)
        await insertPost(
          postId: 'p3',
          threadId: 't2',
          floor: 5,
          postedAt: baseTime.add(const Duration(hours: 2)),
          clientTag: 'Android',
          content: Content([
            TextBlock([const TextRun('有意收，成色不错，请问带发票吗？')]),
          ]),
        );
        // 4. otherReply (floor == 8 in bob's thread t2, WITH QuoteBlock)
        await insertPost(
          postId: 'p4',
          threadId: 't2',
          floor: 8,
          postedAt: baseTime.add(const Duration(hours: 3)),
          content: Content([
            QuoteBlock([
              TextBlock([const TextRun('国行箱说全')]),
            ], authorName: 'bob'),
            TextBlock([const TextRun('已私信，顺丰保价到付可以。')]),
          ]),
        );
        // 5. deleted post -> MUST be excluded from all stats and queries
        await insertPost(
          postId: 'p_del',
          threadId: 't2',
          floor: 9,
          postedAt: baseTime.add(const Duration(hours: 4)),
          isDeleted: true,
          content: Content([
            TextBlock([const TextRun('已删除内容')]),
          ]),
        );

        final stats = await store.loadMemberActivityStats('4d4y', 'u1');
        expect(stats.cachedTotalPosts, 4);
        expect(stats.starterOpCount, 1);
        expect(stats.opReplyCount, 1);
        expect(stats.otherReplyCount, 2);
        expect(stats.totalReplyCount, 3);
        expect(stats.distinctThreadCount, 2);
        expect(stats.coverageRatio, closeTo(0.4, 1e-6));
        // quoteReplyRatio denominator = all floor > 1 (opReply + otherReply = 3),
        // numerator = p2 + p4 = 2 => 2/3.
        expect(stats.quoteReplyRatio, closeTo(2 / 3, 1e-6));
        expect(stats.imagePostRatio, closeTo(1 / 4, 1e-6));
        expect(stats.editRatio, closeTo(1 / 4, 1e-6));
        expect(stats.topClients.first.client, 'iPhone');
        expect(stats.topClients.first.count, 2);
        expect(stats.boardBreakdown.length, 2);
        expect(stats.topParticipatedThreads.length, 2);
        expect(
          stats.latestCachedPostAtMs,
          baseTime.add(const Duration(hours: 3)).millisecondsSinceEpoch,
        );

        // countNewMemberPostsSince excludes deleted posts
        final delta = await store.countNewMemberPostsSince(
          '4d4y',
          'u1',
          baseTime.add(const Duration(hours: 1)).millisecondsSinceEpoch,
        );
        expect(delta, 2); // p3 and p4 only

        // Quoted excerpt clipped to <= 70 runes (+ ellipsis)
        final replies = await store.loadMemberCachedPosts(
          '4d4y',
          'u1',
          role: MemberPostRoleFilter.reply,
        );
        expect(replies.length, 3);
        final p2 = replies.firstWhere((p) => p.postId == 'p2');
        expect(p2.role, MemberPostRole.opReply);
        expect(p2.quotedAuthor, 'charlie');
        expect(p2.quotedExcerpt, isNotNull);
        expect(p2.quotedExcerpt!.runes.length, lessThanOrEqualTo(71));

        // Multi-term keyword search matches thread title + plainText + quotedExcerpt
        final matched = await store.loadMemberCachedPosts(
          '4d4y',
          'u1',
          query: '徕卡 顺丰',
        );
        expect(matched.map((e) => e.postId).toList(), <String>['p4']);

        // Role filter OP
        final ops = await store.loadMemberCachedPosts(
          '4d4y',
          'u1',
          role: MemberPostRoleFilter.op,
        );
        expect(ops.map((e) => e.postId).toList(), <String>['p1']);
      },
    );

    test(
      'loadMemberCachedPosts diverse round-robin prevents single heated thread flooding',
      () async {
        final db = DejavuDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final store = ProfileStatsStore(db);
        final t0 = DateTime.utc(2026, 12, 1, 12, 0);

        for (final tid in <String>['hot', 't2', 't3']) {
          await db
              .into(db.threadMetaTable)
              .insert(
                ThreadMetaTableCompanion.insert(
                  siteId: '4d4y',
                  threadId: tid,
                  boardId: '2',
                  title: '主题 $tid',
                  authorName: 'other',
                  authorId: 'u_other',
                  createdDateMs: t0.millisecondsSinceEpoch,
                  lastPostAtMs: t0.millisecondsSinceEpoch,
                  lastPosterName: 'alice',
                  fetchedAtMs: t0.millisecondsSinceEpoch,
                ),
              );
        }

        Future<void> addPost(
          String postId,
          String tid,
          int floor,
          DateTime at,
          String text,
        ) {
          return db
              .into(db.postCacheTable)
              .insert(
                PostCacheTableCompanion.insert(
                  siteId: '4d4y',
                  postId: postId,
                  threadId: tid,
                  sortKey: floor,
                  floor: Value(floor),
                  authorName: 'alice',
                  authorId: 'u1',
                  postedAtMs: at.millisecondsSinceEpoch,
                  rawHtml: '',
                  contentJson: ContentCodec.encode(
                    Content([
                      TextBlock([TextRun(text)]),
                    ]),
                  ),
                  parserVersion: 3,
                  contentHash: 'h_$postId',
                  fetchedAtMs: at.millisecondsSinceEpoch,
                ),
              );
        }

        // 20 replies in one heated thread ("hot"), newest
        for (var i = 0; i < 20; i++) {
          await addPost(
            'hot_$i',
            'hot',
            i + 2,
            t0.add(Duration(minutes: 100 + i)),
            i == 5
                ? '这是一条非常有内容的长回复讨论技术细节与亲身经历'
                : (i == 0 ? '顶' : '吵架短评第$i条内容补充'),
          );
        }
        // 2 posts in t2, 1 post in t3 (older than hot)
        await addPost(
          't2_short',
          't2',
          2,
          t0.add(const Duration(minutes: 60)),
          '嗯',
        );
        await addPost(
          't2_long',
          't2',
          3,
          t0.add(const Duration(minutes: 50)),
          '关于摄影镜头对比的完整心得与实拍感受分享',
        );
        await addPost(
          't3_1',
          't3',
          1,
          t0.add(const Duration(minutes: 30)),
          '周末骑行路线推荐与沿途补给点整理',
        );

        // Diverse limit=3 MUST hit all 3 distinct threads (not 3 posts from 'hot')
        final diverse3 = await store.loadMemberCachedPosts(
          '4d4y',
          'u1',
          sort: MemberPostSort.diverse,
          limit: 3,
        );
        expect(diverse3.map((e) => e.threadId).toSet(), {'hot', 't2', 't3'});
        // Within t2, substantial (>=10 chars) 't2_long' beats 1-char noise 't2_short'
        expect(
          diverse3.firstWhere((e) => e.threadId == 't2').postId,
          't2_long',
        );
        // Within hot, longest substantial post 'hot_5' is selected first
        expect(diverse3.firstWhere((e) => e.threadId == 'hot').postId, 'hot_5');

        // Longest sort puts longest post first
        final longest = await store.loadMemberCachedPosts(
          '4d4y',
          'u1',
          sort: MemberPostSort.longest,
          limit: 2,
        );
        expect(longest.first.postId, 'hot_5');
      },
    );
  });
}

Future<void> _removeV5Schema(DejavuDatabase old) async {
  await old.customStatement(
    'ALTER TABLE thread_meta DROP COLUMN has_attachment',
  );
  for (final table in [
    'daily_read_log',
    'ai_thread_qa_session',
    'ai_prompt_override',
    'ai_watchlist_topic',
    'ai_daily_recap',
    'ai_topic_broadsheet',
    'ai_watchlist_briefing',
  ]) {
    await old.customStatement('DROP TABLE $table');
  }
  await old.customStatement('ALTER TABLE ai_summary DROP COLUMN prompt_hash');
}
