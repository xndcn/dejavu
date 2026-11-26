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
  }) => handler(boardId, page, mode);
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

      // Sticky excluded from main list, accessible via 置顶 1 pill.
      expect(find.text('版块置顶公告'), findsNothing);
      expect(find.text('置顶 1'), findsOneWidget);
      expect(find.text('一条极佳的 Discovery 深度技术讨论帖'), findsOneWidget);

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
}
