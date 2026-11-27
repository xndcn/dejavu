import 'dart:async';
import 'dart:io';

import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/feed/feed_page.dart';
import 'package:dejavu/features/feed/feed_row.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FeedStubAdapter implements ForumAdapter {
  _FeedStubAdapter(this.handler);

  TransferProgressCallback? progress;

  final Future<ThreadListPage> Function(
    String boardId,
    int page,
    ThreadListMode mode,
  )
  handler;

  @override
  String get siteId => '4d4y';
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
    TransferProgressCallback? onProgress,
  }) {
    progress = onProgress;
    return handler(boardId, page, mode);
  }

  @override
  Future<ThreadPage> fetchThreadPage(String threadId, PageLocator at) =>
      throw UnimplementedError();
  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

void main() {
  test(
    'formatCreatedDate never shows 00:00 and formatLastPostTime formats local dates',
    () {
      final now = DateTime(2026, 11, 26, 15, 30);
      expect(formatCreatedDate(DateTime.utc(2026, 11, 26), now: now), '11-26');
      expect(
        formatCreatedDate(DateTime.utc(2024, 3, 5), now: now),
        '2024-03-05',
      );
      expect(
        formatLastPostTime(DateTime(2026, 11, 26, 9, 5).toUtc(), now: now),
        '09:05',
      );
    },
  );

  testWidgets(
    'Android feed rows prefetch a resting press and cancel intent on drag or release',
    (tester) async {
      var intents = 0;
      final time = DateTime.utc(2026, 11, 27);
      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.paper),
          home: Scaffold(
            body: EditorialFeedRow(
              thread: ThreadSummary(
                id: '201',
                boardId: '2',
                title: '移动手势',
                authorName: 'alice',
                authorId: '1',
                createdDate: time,
                replyCount: 1,
                viewCount: 1,
                lastPostAt: time,
                lastPosterName: 'alice',
              ),
              readState: ThreadReadVisualState.neverRead,
              selected: false,
              hasAiSummary: false,
              avatarCache: AvatarDiskCache(Directory.systemTemp),
              avatarUri: null,
              onOpenThread: () {},
              onOpenLastPage: () {},
              onPrefetchIntent: () => intents++,
              enableSwipeActions: true,
            ),
          ),
        ),
      );
      final start = tester.getCenter(find.text('移动手势'));
      for (final delta in [const Offset(0, 32), const Offset(32, 0)]) {
        final drag = await tester.startGesture(start);
        await drag.moveBy(delta);
        await tester.pump(const Duration(milliseconds: 200));
        await drag.up();
        await tester.pumpAndSettle();
      }
      await tester.tapAt(start);
      await tester.pump(const Duration(milliseconds: 200));
      expect(intents, 0);

      final press = await tester.startGesture(start);
      await press.moveBy(const Offset(1, 1));
      await tester.pump(const Duration(milliseconds: 149));
      expect(intents, 0);
      await tester.pump(const Duration(milliseconds: 1));
      expect(intents, 1);
      await press.up();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'EditorialFeedPane renders Discovery & Buy&Sell, filters stickies, handles 320px/1.5x text scale without overflow',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('dejavu_feed_test_');
      final now = DateTime.utc(2026, 11, 26, 12, 0);

      final adapter = _FeedStubAdapter((boardId, page, mode) async {
        if (boardId == '6') {
          return ThreadListPage(
            boardId: '6',
            page: page,
            totalPages: 2,
            mode: mode,
            threads: <ThreadSummary>[
              ThreadSummary(
                id: '601',
                boardId: '6',
                title: '[出] ThinkPad X1 Carbon ¥4800 包邮',
                authorName: 'SuperLongSellerUsernameExceedingBounds',
                authorId: '10',
                createdDate: DateTime.utc(2025, 1, 2),
                replyCount: 14,
                viewCount: 320,
                lastPostAt: now,
                lastPosterName: 'AnotherSuperLongBuyerName',
                tradeSignal: const TradeSignal(
                  kind: TradeKind.sell,
                  priceText: '¥4800',
                  isFreeShipping: true,
                ),
              ),
            ],
          );
        }
        return ThreadListPage(
          boardId: boardId,
          page: page,
          totalPages: 2,
          mode: mode,
          subforums: const <Board>[
            Board(id: '64', name: '只讨论2.0', isSubforum: true, parentId: '2'),
          ],
          threads: <ThreadSummary>[
            ThreadSummary(
              id: '1',
              boardId: '2',
              title: '版块置顶公告',
              authorName: 'admin',
              authorId: '1',
              createdDate: now,
              replyCount: 99,
              viewCount: 9999,
              lastPostAt: now,
              lastPosterName: 'admin',
              isSticky: true,
            ),
            ThreadSummary(
              id: '201',
              boardId: '2',
              title: '一条极佳的 Discovery 深度技术讨论帖',
              typeLabel: '数码',
              authorName: 'alice',
              authorId: '2',
              createdDate: now,
              replyCount: 42,
              viewCount: 800,
              lastPostAt: now,
              lastPosterName: 'bob',
              hasImage: true,
            ),
            for (var index = 0; index < 12; index++)
              ThreadSummary(
                id: 'scroll_$index',
                boardId: boardId,
                title: '列表第 $index 项',
                authorName: 'alice',
                authorId: '2',
                createdDate: now,
                replyCount: 1,
                viewCount: 1,
                lastPostAt: now,
                lastPosterName: 'alice',
              ),
          ],
        );
      });

      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      final repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
        reparser: const DiscuzIsolateReparser(useIsolate: false),
      );
      final deps = AppDependencies(
        adapter: adapter,
        database: db,
        scheduler: scheduler,
        repository: repo,
        prefetcher: Prefetcher(repo),
        summaryStore: DriftSummaryStore(db),
        hotRadarStore: DriftHotRadarStore(db),
        dailyDigestStore: DriftDailyDigestStore(db),
        usageLedger: DriftUsageLedger(db),
        cacheEvictor: CacheEvictor(db),
        historyPruner: HistoryPruner(db),
        avatarCache: AvatarDiskCache(tmp),
        prefs: prefs,
        secretStore: MemorySecretStore(),
      );

      addTearDown(() {
        scheduler.close();
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      ThreadSelection? opened;
      await tester.binding.setSurfaceSize(const Size(320, 740));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: prefs,
                initialSecretStore: deps.secretStore,
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.paper),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 740),
                textScaler: TextScaler.linear(1.5),
              ),
              child: Scaffold(
                body: EditorialFeedPane(
                  isWide: false,
                  onOpenThread: (sel) => opened = sel,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Sticky excluded from main list, accessible via inline expandable 置顶 1 drawer.
      expect(find.text('版块置顶公告'), findsNothing);
      expect(find.text('置顶 1'), findsOneWidget);
      expect(find.text('一条极佳的 Discovery 深度技术讨论帖'), findsOneWidget);

      final firstRow = find.byKey(const ValueKey('feed_201'));
      final original = tester.widget<EditorialFeedRow>(firstRow);
      final scroll = tester.widget<ListView>(find.byType(ListView)).controller!;
      scroll.jumpTo(75);
      await tester.pumpAndSettle();
      expect(find.text('热门'), findsNothing);
      expect(tester.widget<EditorialFeedRow>(firstRow), same(original));
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      expect(find.text('热门'), findsOneWidget);
      expect(tester.widget<EditorialFeedRow>(firstRow), same(original));

      // Expand inline pinned drawer smoothly without a modal sheet!
      await tester.tap(find.byKey(const Key('feed_pinned_toggle')));
      await tester.pumpAndSettle();
      expect(find.text('版块置顶公告'), findsOneWidget);

      await tester.tap(find.text('一条极佳的 Discovery 深度技术讨论帖'));
      await tester.pump();
      expect(opened?.threadId, '201');
      expect(opened?.locator, const PageNumber(1));

      // Switch to Buy & Sell and verify price + free-shipping badges render cleanly at 320px/1.5x!
      await tester.tap(find.text('Buy & Sell'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('¥4800'), findsOneWidget);
      expect(find.text('包邮'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() async {
        await db.close();
      });
      await tester.pump(const Duration(milliseconds: 50));
      await tester.binding.setSurfaceSize(null);
    },
  );

  testWidgets(
    'Non-disruptive SWR buffers fresh threads behind top pill instead of yanking cached list',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('dejavu_feed_swr_');
      final base = DateTime.utc(2026, 11, 26, 10, 0);
      var callCount = 0;
      final finishRefresh = Completer<void>();

      final adapter = _FeedStubAdapter((boardId, page, mode) async {
        callCount++;
        if (callCount == 1) {
          return ThreadListPage(
            boardId: boardId,
            page: page,
            totalPages: 1,
            mode: mode,
            threads: <ThreadSummary>[
              ThreadSummary(
                id: 'old_1',
                boardId: boardId,
                title: '缓存中的旧帖子',
                authorName: 'alice',
                authorId: '2',
                createdDate: base,
                replyCount: 5,
                viewCount: 100,
                lastPostAt: base,
                lastPosterName: 'alice',
              ),
            ],
          );
        }
        await finishRefresh.future;
        return ThreadListPage(
          boardId: boardId,
          page: page,
          totalPages: 1,
          mode: mode,
          threads: <ThreadSummary>[
            ThreadSummary(
              id: 'fresh_2',
              boardId: boardId,
              title: '刚刚发布的新热帖',
              authorName: 'bob',
              authorId: '3',
              createdDate: base.add(const Duration(hours: 2)),
              replyCount: 1,
              viewCount: 12,
              lastPostAt: base.add(const Duration(hours: 2)),
              lastPosterName: 'bob',
            ),
            ThreadSummary(
              id: 'old_1',
              boardId: boardId,
              title: '缓存中的旧帖子',
              authorName: 'alice',
              authorId: '2',
              createdDate: base,
              replyCount: 5,
              viewCount: 100,
              lastPostAt: base,
              lastPosterName: 'alice',
            ),
          ],
        );
      });

      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      var fakeClock = DateTime.utc(2026, 11, 26, 12, 0);
      final repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
        reparser: const DiscuzIsolateReparser(useIsolate: false),
        policy: const RevalidationPolicy(listFirstPageTtl: Duration.zero),
        clock: () => fakeClock,
      );
      // Seed cache with call #1, then advance clock past TTL so SWR revalidates
      await repo.refreshThreadList('2', page: 1);
      fakeClock = fakeClock.add(const Duration(seconds: 5));

      final deps = AppDependencies(
        adapter: adapter,
        database: db,
        scheduler: scheduler,
        repository: repo,
        prefetcher: Prefetcher(repo),
        summaryStore: DriftSummaryStore(db),
        hotRadarStore: DriftHotRadarStore(db),
        dailyDigestStore: DriftDailyDigestStore(db),
        usageLedger: DriftUsageLedger(db),
        cacheEvictor: CacheEvictor(db),
        historyPruner: HistoryPruner(db),
        avatarCache: AvatarDiskCache(tmp),
        prefs: prefs,
        secretStore: MemorySecretStore(),
      );
      addTearDown(() {
        scheduler.close();
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: prefs,
                initialSecretStore: deps.secretStore,
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.paper),
            home: Scaffold(
              body: EditorialFeedPane(isWide: false, onOpenThread: (_) {}),
            ),
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
      }
      await tester.pump();

      final cachedRow = find.byType(EditorialFeedRow);
      var rowChanges = 0;
      for (var chunk = 1; chunk <= 20; chunk++) {
        final previous = tester.widget<EditorialFeedRow>(cachedRow);
        adapter.progress!(chunk, 20);
        await tester.pump();
        if (!identical(tester.widget<EditorialFeedRow>(cachedRow), previous)) {
          rowChanges++;
        }
      }
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        1.0,
      );
      finishRefresh.complete();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      expect(rowChanges, 0, reason: 'Download progress rebuilt the cached row');

      // Cached content stays rock-solid; non-disruptive top pill announces 1 new thread!
      expect(find.text('缓存中的旧帖子'), findsOneWidget);
      expect(find.text('刚刚发布的新热帖'), findsNothing);
      expect(find.byKey(const Key('feed_new_posts_pill')), findsOneWidget);
      expect(find.textContaining('有 1 条新动态'), findsOneWidget);

      // Wait for the inline strip to expand into its hit target.
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('feed_new_posts_pill')));
      await tester.pumpAndSettle();
      expect(find.text('刚刚发布的新热帖'), findsOneWidget);
      expect(find.byKey(const Key('feed_new_posts_pill')), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => db.close());
    },
  );
}
