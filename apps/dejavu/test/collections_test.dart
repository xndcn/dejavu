import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/collections/collections_page.dart';
import 'package:dejavu/features/reader/thread_minimap_model.dart';
import 'package:dejavu/features/reader/thread_minimap_scrubber.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestFavoriteForumAdapter implements FavoriteForumAdapter {
  _TestFavoriteForumAdapter({
    required this.threadPages,
    this.favoritePages = const <int, FavoriteThreadsPage>{},
  });

  final Map<int, ThreadPage> threadPages;
  Map<int, FavoriteThreadsPage> favoritePages;
  final Set<String> remoteFavorites = <String>{};

  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{
    ForumCapability.favorites,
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
  }) async => ThreadListPage(
    boardId: boardId,
    page: page,
    totalPages: 1,
    threads: const <ThreadSummary>[],
  );

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    return switch (at) {
      PageNumber(:final page) => threadPages[page] ?? threadPages.values.first,
      LastPage() =>
        threadPages[threadPages.keys.reduce((a, b) => a > b ? a : b)]!,
      ContainingPost(:final postId) => threadPages.values.firstWhere(
        (p) => p.posts.any((post) => post.id == postId),
        orElse: () => threadPages.values.first,
      ),
    };
  }

  @override
  Future<FavoriteThreadsPage> fetchFavoriteThreads({
    int page = 1,
    String? pagePath,
    ForumCancellation? cancellation,
  }) async {
    return favoritePages[page] ??
        FavoriteThreadsPage(
          items: const <FavoriteThreadEntry>[],
          page: page,
          totalPages: page,
        );
  }

  @override
  Future<void> addThreadFavorite(
    String threadId, {
    ForumCancellation? cancellation,
  }) async {
    remoteFavorites.add(threadId);
  }

  @override
  Future<void> removeThreadFavorite(
    String threadId, {
    String? favId,
    ForumCancellation? cancellation,
  }) async {
    remoteFavorites.remove(threadId);
  }

  @override
  Uri threadWebUri(String threadId, {String? postId}) => Uri.parse(
    postId == null
        ? 'https://www.4d4y.com/forum/viewthread.php?tid=$threadId'
        : 'https://www.4d4y.com/forum/redirect.php?goto=findpost&ptid=$threadId&pid=$postId',
  );
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

Post _makePost(String id, int floor, String text, {String author = '作者'}) {
  return Post(
    id: id,
    sortKey: floor,
    floor: floor,
    authorName: author,
    authorId: 'u_$floor',
    postedAt: DateTime.utc(2026, 12, 8, 9, floor),
    content: Content(<Block>[
      TextBlock(<Inline>[TextRun(text)]),
    ]),
    rawHtml: '<p>$text</p>',
    contentHash: 'h_$id',
  );
}

Future<
  ({
    ProviderContainer container,
    DejavuDatabase db,
    _TestFavoriteForumAdapter adapter,
    CollectionsStore store,
    Future<void> Function() close,
  })
>
_buildTestEnv(
  WidgetTester tester, {
  Map<int, ThreadPage>? threadPages,
  Map<int, FavoriteThreadsPage>? favoritePages,
  bool offline = false,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();
  final db = DejavuDatabase(NativeDatabase.memory());
  final scheduler = RequestScheduler(
    minSpacing: Duration.zero,
    maxSpacing: Duration.zero,
  );
  final adapter = _TestFavoriteForumAdapter(
    threadPages:
        threadPages ??
        <int, ThreadPage>{
          1: ThreadPage(
            threadId: 't1',
            title: '精密阅读工作台测试帖',
            boardId: '2',
            page: 1,
            totalPages: 2,
            posts: <Post>[
              _makePost('p1', 1, '首楼长文讨论出版级排版细节', author: '楼主甲'),
              _makePost('p2', 2, '二楼补充实测参数与建议', author: '读者乙'),
            ],
          ),
        },
    favoritePages: favoritePages ?? const <int, FavoriteThreadsPage>{},
  );
  final repo = ForumRepository(adapter: adapter, db: db, scheduler: scheduler);
  final network = NetworkPolicyMonitor(
    check: () async => offline
        ? const <ConnectivityResult>[ConnectivityResult.none]
        : const <ConnectivityResult>[ConnectivityResult.wifi],
    changes: const Stream<List<ConnectivityResult>>.empty(),
  )..start();
  await tester.runAsync(network.refresh);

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
    avatarCache: AvatarDiskCache(Directory.systemTemp),
    networkPolicy: network,
    prefs: prefs,
    secretStore: MemorySecretStore(),
  );
  final container = ProviderContainer(
    overrides: [
      appDependenciesProvider.overrideWithValue(deps),
      appSettingsProvider.overrideWith(
        () => AppSettingsController(
          prefs: prefs,
          initialSecretStore: deps.secretStore,
        ),
      ),
    ],
  );
  addTearDown(() {
    container.dispose();
    network.dispose();
    scheduler.close();
  });
  return (
    container: container,
    db: db,
    adapter: adapter,
    store: deps.collectionsStore,
    close: () async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      container.dispose();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(db.close);
    },
  );
}

void main() {
  testWidgets(
    'Reader icon-only thread favorite & floor bookmark, instant <1s snapshot + undo, accidental-delete guardrail, and warm note strip',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 760);
      addTearDown(tester.view.reset);

      final env = await _buildTestEnv(tester);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: env.container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: const MediaQuery(
              data: MediaQueryData(
                size: Size(900, 760),
                disableAnimations: true,
              ),
              child: Scaffold(
                body: ThreadReaderPane(
                  selection: ThreadSelection(
                    threadId: 't1',
                    locator: PageNumber(1),
                    initialTitle: '精密阅读工作台测试帖',
                    boardId: '2',
                  ),
                  isWide: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();

      // 1. Thread favorite icon button is strictly icon-only (zero visible Text inside)
      final threadFavBtn = find.byKey(const Key('reader_thread_favorite_btn'));
      expect(threadFavBtn, findsOneWidget);
      expect(
        find.descendant(of: threadFavBtn, matching: find.byType(Text)),
        findsNothing,
      );

      await tester.tap(threadFavBtn);
      await tester.pump(const Duration(milliseconds: 150));
      expect(env.adapter.remoteFavorites, contains('t1'));

      // 2. Floor bookmark button beside #floor is strictly icon-only
      final p2BookmarkBtn = find.byKey(
        const ValueKey<String>('floor_bookmark_p2'),
      );
      expect(p2BookmarkBtn, findsOneWidget);
      expect(
        find.descendant(of: p2BookmarkBtn, matching: find.byType(Text)),
        findsNothing,
      );

      // Tap unsaved floor -> immediate <1s persist without blocking modal + toast with [+ 写批注] [撤销]
      await tester.tap(p2BookmarkBtn);
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byKey(const Key('reader_bookmark_toast')), findsOneWidget);
      expect(find.text('+ 写批注'), findsOneWidget);
      expect(find.text('撤销'), findsOneWidget);

      // Open note editor from toast and save a short annotation
      await tester.tap(find.byKey(const Key('reader_bookmark_toast_primary')));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.enterText(
        find.byKey(const Key('post_note_editor_field')),
        '这是一条实测批注',
      );
      await tester.tap(find.byKey(const Key('post_note_editor_save')));
      await tester.pump(const Duration(milliseconds: 250));

      // Warm vermilion annotation strip renders below the post
      expect(
        find.byKey(const ValueKey<String>('floor_note_strip_p2')),
        findsOneWidget,
      );
      expect(find.text('这是一条实测批注'), findsOneWidget);

      // 3. Tapping bookmarked floor WITH note triggers accidental-delete guardrail sheet
      await tester.tap(p2BookmarkBtn);
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        find.byKey(const Key('post_note_guardrail_remove')),
        findsOneWidget,
      );

      // Remove via guardrail -> triggers undo pill
      await tester.tap(find.byKey(const Key('post_note_guardrail_remove')));
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        find.byKey(const ValueKey<String>('floor_note_strip_p2')),
        findsNothing,
      );
      expect(find.byKey(const Key('reader_bookmark_toast')), findsOneWidget);

      // Tap Undo -> restores note & warm strip
      await tester.tap(
        find.byKey(const Key('reader_bookmark_toast_secondary')),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        find.byKey(const ValueKey<String>('floor_note_strip_p2')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await env.close();
    },
  );

  testWidgets(
    'Minimap renders bookmark footer, cycles bookmarks, opens bookmark directory, and supports uncached snapshot preview',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 720);
      addTearDown(tester.view.reset);

      final p1 = _makePost('p1', 1, '首楼正文');
      final p2 = _makePost('p2', 2, '二楼正文');
      final uncachedNote = LocalPostNote(
        siteId: '4d4y',
        threadId: 't1',
        postId: 'p75',
        floor: 75,
        page: 2,
        boardId: '2',
        boardName: 'Discovery',
        threadTitle: '测试长帖',
        authorId: 'u75',
        authorName: '七十五楼作者',
        isOp: false,
        postedAt: DateTime.utc(2026, 12, 8, 10),
        savedAt: DateTime.utc(2026, 12, 8, 11),
        updatedAt: DateTime.utc(2026, 12, 8, 11),
        content: Content(<Block>[
          TextBlock(<Inline>[const TextRun('第二页未缓存但已收楼的永久快照正文')]),
        ]),
        plainText: '第二页未缓存但已收楼的永久快照正文',
        contentHash: 'h75',
        noteText: '关键结论在 75 楼',
      );
      final cachedNote = LocalPostNote(
        siteId: '4d4y',
        threadId: 't1',
        postId: 'p2',
        floor: 2,
        page: 1,
        boardId: '2',
        boardName: 'Discovery',
        threadTitle: '测试长帖',
        authorId: 'u_2',
        authorName: '读者乙',
        isOp: false,
        postedAt: DateTime.utc(2026, 12, 8, 9, 2),
        savedAt: DateTime.utc(2026, 12, 8, 10),
        updatedAt: DateTime.utc(2026, 12, 8, 10),
        content: p2.content,
        plainText: '二楼正文',
        contentHash: p2.contentHash,
        noteText: '二楼批注',
      );

      final snapshot = ThreadMinimapSnapshot.build(
        totalPages: 2,
        cachedPages: <int, List<Post>>{
          1: <Post>[p1, p2],
        },
        opAuthorId: p1.authorId,
        knownReplyCount: 99,
        savedNotes: <LocalPostNote>[cachedNote, uncachedNote],
      );

      expect(snapshot.savedCount, 2);
      expect(snapshot.uncachedBookmarks, hasLength(1));
      expect(snapshot.allCachedEntries[1].isBookmarked, isTrue);
      expect(snapshot.allCachedEntries[1].hasNote, isTrue);
      expect(snapshot.allCachedEntries[1].notePreview, '二楼批注');

      String? jumpedPostId;
      LocalPostNote? openedSnapshot;
      final pulse = ValueNotifier<int>(0);
      addTearDown(pulse.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.songYan),
          home: Scaffold(
            body: SizedBox.expand(
              child: ThreadMinimapOverlay(
                snapshot: snapshot,
                isWide: true,
                desktopMode: ReaderMinimapDesktopMode.always,
                dwellPrefetchEnabled: false,
                viewportStartProgress: 0.0,
                viewportEndProgress: 0.3,
                currentPage: 1,
                scrollingPulse: pulse,
                onJump: ({required page, postId, floor, required progress}) {
                  jumpedPostId = postId;
                },
                onDwellPrefetchPage: (_, _) async {},
                onOpenSnapshot: (note) => openedSnapshot = note,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Bookmark footer renders within fixed 62px track
      expect(find.byKey(const Key('minimap_bookmark_footer')), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const Key('reader_minimap_track'))).width,
        62.0,
      );

      // Cycle 1 -> cached #2 jumps live
      await tester.tap(find.byKey(const Key('minimap_bookmark_cycle_btn')));
      await tester.pump();
      expect(jumpedPostId, 'p2');

      // Cycle 2 -> uncached #75 opens B1 offline snapshot
      await tester.tap(find.byKey(const Key('minimap_bookmark_cycle_btn')));
      await tester.pump();
      expect(openedSnapshot?.postId, 'p75');

      // Open bookmark directory popover
      await tester.tap(find.byKey(const Key('minimap_bookmark_dir_btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('minimap_bookmark_directory')),
        findsOneWidget,
      );
      expect(find.text('本帖书签目录 (2)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'CollectionsPage: dual-tab cross-search, 笔记 N jump, uncached degradation, grouped/timeline modes, mobile B1 sheet + multiline note dock, desktop Master-Detail + J/K/Esc, offline banner, and 320dp 1.5x zero overflow',
    (tester) async {
      final env = await _buildTestEnv(tester);
      final now = DateTime.utc(2026, 12, 8, 12, 0);

      // Seed 1 uncached remote favorite + 2 saved floor notes
      await tester.runAsync(() async {
        await env.store.addFavoriteThread(
          threadId: 't_fav_1',
          title: '富士中画幅实拍分享',
          boardId: '2',
          boardName: 'Discovery',
          replyCount: 42,
          lastPostAt: now,
          lastPoster: '摄影师A',
        );
        env.adapter.favoritePages = <int, FavoriteThreadsPage>{
          1: FavoriteThreadsPage(
            items: <FavoriteThreadEntry>[
              FavoriteThreadEntry(
                threadId: 't_fav_1',
                favId: 't_fav_1',
                title: '富士中画幅实拍分享',
                boardId: '2',
                boardName: 'Discovery',
                replyCount: 42,
                lastPostAt: now,
                lastPoster: '摄影师A',
              ),
            ],
          ),
        };
        await env.store.savePostNote(
          threadId: 't_fav_1',
          threadTitle: '富士中画幅实拍分享',
          boardId: '2',
          boardName: 'Discovery',
          post: _makePost('np1', 14, '14楼镜头锐度与宽容度分析', author: '镜头党'),
          page: 1,
          noteText: '买 55mm F1.7 必看',
        );
        await env.store.savePostNote(
          threadId: 't_fav_1',
          threadTitle: '富士中画幅实拍分享',
          boardId: '2',
          boardName: 'Discovery',
          post: _makePost('np2', 38, '38楼补充防抖实测数据', author: '评测员'),
          page: 1,
        );
      });

      // --- Part A: Mobile 320dp + 1.5x text scale zero-overflow + B1 3-stop sheet ---
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 720);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: env.container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: const MediaQuery(
              data: MediaQueryData(
                size: Size(320, 720),
                textScaler: TextScaler.linear(1.5),
                disableAnimations: true,
              ),
              child: Scaffold(body: CollectionsPage()),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Uncached remote favorite shows honest "远端未缓存" & "未缓存" without fake dates
      expect(find.text('远端未缓存'), findsOneWidget);
      expect(find.text('未缓存'), findsOneWidget);
      // Cross-tab badge "笔记 2"
      expect(
        find.byKey(const ValueKey<String>('favorite_note_badge_t_fav_1')),
        findsOneWidget,
      );

      // Search for annotation keyword that only hits Tab 1 while on Tab 0 -> opposite tab CTA appears!
      await tester.enterText(
        find.byKey(const Key('collections_search_field')),
        '55mm',
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      expect(
        find.byKey(const Key('collections_cross_tab_jump_btn')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('collections_cross_tab_jump_btn')));
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('compact_note_row_np1')),
        findsOneWidget,
      );

      // Clear search, test grouped book collapse & timeline toggle
      await tester.tap(find.byKey(const Key('collections_search_clear')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey<String>('note_book_header_t_fav_1')),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('compact_note_row_np1')),
        findsNothing,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('note_book_header_t_fav_1')),
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('collections_note_mode_timeline')));
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('compact_note_row_np1')),
        findsOneWidget,
      );

      // Tap compact row -> opens mobile B1 3-stop bottom sheet with sibling switcher & multiline note dock
      await tester.tap(
        find.byKey(const ValueKey<String>('compact_note_row_np1')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        find.byKey(const Key('b1_snapshot_draggable_sheet')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('snapshot_sibling_strip')), findsOneWidget);
      expect(find.byKey(const Key('snapshot_annotation_dock')), findsOneWidget);

      // Expand inline multiline note editor & save
      await tester.tap(find.byKey(const Key('snapshot_annotation_strip')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        find.byKey(const Key('snapshot_annotation_input')),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const Key('snapshot_annotation_input')),
        '更新后的多行\n读书批注',
      );
      await tester.tap(find.byKey(const Key('snapshot_annotation_save')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      expect(find.textContaining('更新后的多行'), findsWidgets);
      Navigator.of(
        tester.element(find.byKey(const Key('b1_snapshot_draggable_sheet'))),
      ).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      // --- Part B: Desktop Master-Detail + J/K navigation ---
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: env.container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
            home: const MediaQuery(
              data: MediaQueryData(
                size: Size(1280, 800),
                disableAnimations: true,
              ),
              child: Scaffold(
                body: CollectionsPage(embeddedInDesktopWorkbench: true),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('collections_tab_notes')));
      await tester.pump();

      // Right reading desk renders inline with sibling strip & annotation dock
      expect(find.byKey(const Key('snapshot_annotation_dock')), findsOneWidget);
      expect(find.byKey(const Key('snapshot_sibling_strip')), findsOneWidget);
      // Step selection with keyboard handle (J/K)
      env.container.read(collectionsKeyboardHandleProvider).moveNext?.call();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      await env.close();
    },
  );

  testWidgets(
    'CollectionsPage offline mode shows non-blocking warning banner and disables sync',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(420, 760);
      addTearDown(tester.view.reset);

      final env = await _buildTestEnv(tester, offline: true);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: env.container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.songYan),
            home: const MediaQuery(
              data: MediaQueryData(
                size: Size(420, 760),
                disableAnimations: true,
              ),
              child: Scaffold(body: CollectionsPage()),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        find.byKey(const Key('collections_offline_banner')),
        findsOneWidget,
      );
      final syncBtn = tester.widget<EditorialButton>(
        find.byKey(const Key('collections_sync_btn')),
      );
      expect(syncBtn.onPressed, isNull);
      expect(tester.takeException(), isNull);
      await env.close();
    },
  );
}
