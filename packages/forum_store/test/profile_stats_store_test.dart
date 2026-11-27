import 'package:drift/native.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:test/test.dart';

class _StubProfileAdapter implements UserProfileAdapter {
  _StubProfileAdapter(this.profile);

  UserProfile profile;
  int fetchCount = 0;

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
    TransferProgressCallback? onProgress,
  }) => throw UnimplementedError();
  @override
  Future<ThreadPage> fetchThreadPage(String threadId, PageLocator at) =>
      throw UnimplementedError();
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
  Future<UserThreadsPage> fetchUserThreads(String userId, {String? pagePath}) =>
      throw UnimplementedError();
  @override
  Uri userProfileWebUri(String userId) =>
      Uri.parse('https://www.4d4y.com/forum/space.php?uid=$userId');
  @override
  Future<void> close() async {}
}

void main() {
  group('ProfileStatsStore', () {
    late DejavuDatabase db;
    late ProfileStatsStore store;
    late DateTime now;

    setUp(() {
      now = DateTime(2026, 11, 27, 22, 30);
      db = DejavuDatabase(NativeDatabase.memory());
      store = ProfileStatsStore(db, clock: () => now);
    });

    tearDown(() async {
      await db.close();
    });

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
        expect(insights.dailyHeatmap.length, 56);
        expect(insights.dailyHeatmap.last.activeSeconds, 600);

        // Footprint filtering & deletion
        final allFootprint = await store.loadFootprint('4d4y');
        expect(allFootprint.length, 2);
        final tradeFootprint = await store.loadFootprint(
          '4d4y',
          boardGroupFilter: '6',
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
        expect(intersection.tradeThreadCount, 1);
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
}
