import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/forum_image_store.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/command_palette/command_palette_dialog.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:dejavu/features/search/unified_search_sheet.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final class _LinkTestAdapter implements ForumAdapter, ForumLinkResolver {
  _LinkTestAdapter(this.pagesByThread);

  final Map<String, ThreadPage> pagesByThread;
  final List<String> fetchedThreadIds = <String>[];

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
  Future<List<Board>> fetchBoards() async => const <Board>[
    Board(id: '2', name: 'Discovery'),
    Board(id: '6', name: 'Buy & Sell'),
  ];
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
    fetchedThreadIds.add(threadId);
    final page = pagesByThread[threadId];
    if (page == null) throw const ParseException('帖子不存在');
    return page;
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

  @override
  ForumLinkTarget? resolveForumLink(String rawUrl) =>
      DiscuzForumLinkParser.parse(rawUrl);
}

Future<AppDependencies> _createDeps(_LinkTestAdapter adapter) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();
  final db = DejavuDatabase(NativeDatabase.memory());
  final scheduler = RequestScheduler(
    minSpacing: Duration.zero,
    maxSpacing: Duration.zero,
    maxRateLimitRetries: 0,
  );
  final repo = ForumRepository(
    adapter: adapter,
    db: db,
    scheduler: scheduler,
    policy: const RevalidationPolicy(
      threadLastPageTtl: Duration(hours: 24),
      threadOtherPageTtl: Duration(hours: 24),
    ),
  );
  return AppDependencies(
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
    avatarCache: AvatarDiskCache(null),
    prefs: prefs,
    secretStore: MemorySecretStore(),
    imageStore: ForumImageStore(
      null,
      forumBase: Uri.parse('https://www.4d4y.com/forum/'),
    ),
    networkPolicy: NetworkPolicyMonitor(
      check: () async => const [],
      changes: const Stream.empty(),
    ),
  );
}

void main() {
  testWidgets(
    'Plan C1: standalone forum link renders zero-network citation strip, taps into C1 peek drawer, promotes to full thread with resume setting, and pops desktop reader history stack',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final sourcePage = ThreadPage(
        threadId: '3480137',
        title: '今天看了追觅的新闻，说实话吸尘器质量还是很好的',
        boardId: '2',
        page: 1,
        totalPages: 1,
        posts: <Post>[
          Post(
            id: '75013197',
            sortKey: 3,
            floor: 3,
            authorName: 'alice',
            authorId: '10',
            postedAt: DateTime.utc(2026, 12, 10, 4, 34),
            clientTag: '每日地板',
            clientTagUrl:
                'https://www.4d4y.com/forum/viewthread.php?tid=2849673',
            content: Content(<Block>[
              TextBlock(const <Inline>[TextRun('幸存者偏差，追觅不太行')]),
              TextBlock(const <Inline>[
                TextRun(
                  'https://www.4d4y.com/forum/viewthread.php?tid=3475706',
                  href: 'https://www.4d4y.com/forum/viewthread.php?tid=3475706',
                ),
              ]),
            ]),
            rawHtml: '<p>raw</p>',
            contentHash: 'h_src',
          ),
        ],
      );

      final targetPage = ThreadPage(
        threadId: '3475706',
        title: '有哪些让你好感度差的品牌(必须是用过的)？',
        boardId: '2',
        page: 1,
        totalPages: 1,
        posts: <Post>[
          Post(
            id: '74921001',
            sortKey: 1,
            floor: 1,
            authorName: 'op_user',
            authorId: '20',
            postedAt: DateTime.utc(2026, 12, 3, 10, 0),
            content: Content(<Block>[
              TextBlock(const <Inline>[TextRun('我抛砖引玉：小天鹅质量不行。')]),
            ]),
            rawHtml: '<p>op</p>',
            contentHash: 'h_op',
          ),
          Post(
            id: '74923819',
            sortKey: 14,
            floor: 14,
            authorName: 'bob',
            authorId: '21',
            postedAt: DateTime.utc(2026, 12, 3, 13, 5),
            content: Content(<Block>[
              TextBlock(const <Inline>[TextRun('追觅主电机过保就坏。')]),
            ]),
            rawHtml: '<p>f14</p>',
            contentHash: 'h_f14',
          ),
        ],
      );

      final clientPage = ThreadPage(
        threadId: '2849673',
        title: '每日地板 — 4D4Y 第三方客户端',
        boardId: '2',
        page: 1,
        totalPages: 1,
        posts: <Post>[
          Post(
            id: '71200410',
            sortKey: 1,
            floor: 1,
            authorName: 'dev',
            authorId: '30',
            postedAt: DateTime.utc(2026, 3, 1, 10, 0),
            content: Content(<Block>[
              TextBlock(const <Inline>[TextRun('每日地板更新日志。')]),
            ]),
            rawHtml: '<p>client</p>',
            contentHash: 'h_cli',
          ),
        ],
      );

      final adapter = _LinkTestAdapter(<String, ThreadPage>{
        '3480137': sourcePage,
        '3475706': targetPage,
        '2849673': clientPage,
      });
      final deps = await _createDeps(adapter);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(deps.database.close);
        deps.scheduler.close();
      });

      // Pre-seed cached meta & reading breakpoint for 3475706 (floor #14).
      await deps.repository.refreshThreadPage('3475706', const PageNumber(1));
      await deps.repository.saveReadProgress(
        threadId: '3475706',
        lastReadPostId: '74923819',
        lastReadSortKey: 14,
        lastReadReplyCount: 47,
      );
      adapter.fetchedThreadIds.clear();
      ThreadSelection? openedFull;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: deps.prefs,
                initialSecretStore: MemorySecretStore(),
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: Consumer(
                builder: (ctx, ref, _) {
                  final sel =
                      ref.watch(selectedThreadProvider) ??
                      const ThreadSelection(
                        threadId: '3480137',
                        locator: PageNumber(1),
                        initialTitle: '今天看了追觅的新闻，说实话吸尘器质量还是很好的',
                        boardId: '2',
                      );
                  return ThreadReaderPane(
                    key: ValueKey<String>('reader_${sel.threadId}'),
                    selection: sel,
                    isWide: true,
                    onOpenThread: (next) {
                      openedFull = next;
                      ref.read(selectedThreadProvider.notifier).select(next);
                    },
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();

      // Zero extra remote requests for referenced threads during render!
      expect(adapter.fetchedThreadIds, <String>['3480137']);
      expect(find.text('站内主题'), findsOneWidget);
      expect(find.text('有哪些让你好感度差的品牌(必须是用过的)？'), findsOneWidget);

      // 1. Tap client tag next to timestamp -> opens C1 peek drawer for client thread 2849673.
      await tester.tap(
        find.byKey(const ValueKey<String>('floor_client_tag_75013197')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(
        find.byKey(const Key('thread_peek_desktop_drawer')),
        findsOneWidget,
      );
      expect(find.text('每日地板 — 4D4Y 第三方客户端'), findsOneWidget);
      await tester.tap(find.byKey(const Key('thread_peek_close_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.byKey(const Key('thread_peek_desktop_drawer')), findsNothing);

      // 2. Tap standalone reference card -> opens C1 peek drawer with resume CTA (`继续上次 #14 楼 →`).
      await tester.tap(find.text('有哪些让你好感度差的品牌(必须是用过的)？'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(
        find.byKey(const Key('thread_peek_desktop_drawer')),
        findsOneWidget,
      );
      expect(find.text('继续 #14 楼 →'), findsOneWidget);

      // 3. Promote to full thread -> respects resumeReadingPosition (ContainingPost('74923819'))
      await tester.tap(find.byKey(const Key('thread_peek_enter_full_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(openedFull?.threadId, '3475706');
      expect(openedFull?.locator, const ContainingPost('74923819'));
      expect(find.byKey(const Key('reader_history_back_btn')), findsOneWidget);

      // 4. Tap `← 返回原帖` -> pops history stack back to 3480137.
      await tester.tap(find.byKey(const Key('reader_history_back_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.text('幸存者偏差，追觅不太行'), findsOneWidget);
      expect(find.byKey(const Key('reader_history_back_btn')), findsNothing);
    },
  );

  testWidgets(
    'UnifiedSearchSurface & CommandPalette detect pasted 4D4Y URL and Enter opens directly',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final adapter = _LinkTestAdapter(<String, ThreadPage>{
        '3475706': ThreadPage(
          threadId: '3475706',
          title: '有哪些让你好感度差的品牌？',
          boardId: '2',
          page: 1,
          totalPages: 1,
          posts: const <Post>[],
        ),
      });
      final deps = await _createDeps(adapter);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(deps.database.close);
        deps.scheduler.close();
      });

      // Test UnifiedSearchSurface paste + Enter -> direct open.
      ThreadSelection? searchOpened;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: deps.prefs,
                initialSecretStore: MemorySecretStore(),
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () {
                      UnifiedSearchSurface.open(
                        ctx,
                        onOpenThread: (sel) => searchOpened = sel,
                      );
                    },
                    child: const Text('open_search'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open_search'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.enterText(
        find.byKey(const Key('unified_search_input')),
        'https://www.4d4y.com/forum/viewthread.php?tid=3475706&page=2',
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));

      expect(
        find.byKey(const Key('unified_search_forum_link_card')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('unified_search_forum_link_peek_btn')),
        findsOneWidget,
      );

      // Submit (Enter) in search box does NOT jump directly; user taps explicit button.
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(searchOpened, isNull);
      await tester.tap(
        find.byKey(const Key('unified_search_forum_link_open_btn')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(searchOpened?.threadId, '3475706');
      expect(searchOpened?.locator, const PageNumber(2));

      // Test CommandPalette paste + Enter -> direct open via selectedThreadProvider.
      ThreadSelection? paletteOpened;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: deps.prefs,
                initialSecretStore: MemorySecretStore(),
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Consumer(
              builder: (ctx, ref, _) {
                paletteOpened = ref.watch(selectedThreadProvider);
                return Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed: () => CommandPaletteDialog.open(ctx),
                      child: const Text('open_palette'),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('open_palette'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.enterText(
        find.byKey(const Key('command_palette_input')),
        'https://www.hi-pda.com/forum/viewthread.php?tid=3475706',
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(
        find.byKey(const Key('command_palette_forum_link_card')),
        findsOneWidget,
      );

      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(paletteOpened?.threadId, '3475706');
      expect(paletteOpened?.locator, const PageNumber(1));
    },
  );

  testWidgets(
    'Mobile 320dp × 1.5x zero overflow across ThreadPeekSheet, duplicate same-thread reference cards, in-place nested peek stack, and share-text paste',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final sourcePage = ThreadPage(
        threadId: '3480137',
        title: '窄屏双链接与套娃速览验证帖',
        boardId: '2',
        page: 1,
        totalPages: 1,
        posts: <Post>[
          Post(
            id: '75013197',
            sortKey: 1,
            floor: 1,
            authorName: 'alice_long_author_name',
            authorId: '10',
            postedAt: DateTime.utc(2025, 11, 28, 4, 34),
            editedAt: DateTime.utc(2025, 11, 29, 5, 0),
            clientTag: '每日地板极速版客户端',
            clientTagUrl:
                'https://www.4d4y.com/forum/viewthread.php?tid=2849673',
            content: Content(<Block>[
              // Two standalone links to the same threadId (regression for Duplicate Key)
              TextBlock(const <Inline>[
                TextRun(
                  'https://www.4d4y.com/forum/viewthread.php?tid=3475706&page=1',
                  href:
                      'https://www.4d4y.com/forum/viewthread.php?tid=3475706&page=1',
                ),
              ]),
              TextBlock(const <Inline>[
                TextRun(
                  'https://www.4d4y.com/forum/viewthread.php?tid=3475706&page=2',
                  href:
                      'https://www.4d4y.com/forum/viewthread.php?tid=3475706&page=2',
                ),
              ]),
            ]),
            rawHtml: '<p>raw</p>',
            contentHash: 'h_m1',
          ),
        ],
      );
      final targetPage = ThreadPage(
        threadId: '3475706',
        title: '超长目标帖子标题测试在三百二十宽度一点五倍缩放下绝对不会发生横向溢出',
        boardId: '2',
        page: 1,
        totalPages: 12,
        posts: <Post>[
          Post(
            id: '74921001',
            sortKey: 1,
            floor: 1,
            authorName: 'op_user',
            authorId: '20',
            postedAt: DateTime.utc(2026, 12, 3, 10, 0),
            content: Content(<Block>[
              TextBlock(const <Inline>[
                TextRun(
                  '点击看客户端帖',
                  href: 'https://www.4d4y.com/forum/viewthread.php?tid=2849673',
                ),
              ]),
            ]),
            rawHtml: '<p>op</p>',
            contentHash: 'h_m2',
          ),
        ],
      );
      final nestedClientPage = ThreadPage(
        threadId: '2849673',
        title: '每日地板客户端发布帖',
        boardId: '2',
        page: 1,
        totalPages: 1,
        posts: <Post>[
          Post(
            id: '71200410',
            sortKey: 1,
            floor: 1,
            authorName: 'dev',
            authorId: '30',
            postedAt: DateTime.utc(2026, 3, 1, 10, 0),
            content: Content(<Block>[
              TextBlock(const <Inline>[TextRun('客户端更新内容')]),
            ]),
            rawHtml: '<p>c</p>',
            contentHash: 'h_m3',
          ),
        ],
      );

      final adapter = _LinkTestAdapter(<String, ThreadPage>{
        '3480137': sourcePage,
        '3475706': targetPage,
        '2849673': nestedClientPage,
      });
      final deps = await _createDeps(adapter);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(deps.database.close);
        deps.scheduler.close();
      });

      await deps.repository.refreshThreadPage('3475706', const PageNumber(1));
      await deps.repository.saveReadProgress(
        threadId: '3475706',
        lastReadPostId: '74921001',
        lastReadSortKey: 1,
        lastReadReplyCount: 120,
      );

      ThreadSelection? promoted;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: deps.prefs,
                initialSecretStore: MemorySecretStore(),
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.songYan),
            builder: (ctx, child) => MediaQuery(
              data: MediaQuery.of(
                ctx,
              ).copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: Scaffold(
              body: ThreadReaderPane(
                selection: const ThreadSelection(
                  threadId: '3480137',
                  locator: PageNumber(1),
                  boardId: '2',
                ),
                isWide: false,
                onOpenThread: (sel) => promoted = sel,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(tester.takeException(), isNull);

      // Tap first standalone reference card -> opens mobile C1 peek sheet at 320dp × 1.5x.
      await tester.tap(find.text('站内主题').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(tester.takeException(), isNull);
      // Resume setting applies even when link carried `&page=1`!
      expect(find.text('继续 #1 楼 →'), findsOneWidget);

      // Tap nested link inside peek -> replaces in-place with back button (no stacked modals).
      final nestedLinkFinder = find.text('点击看客户端帖').last;
      await tester.tap(nestedLinkFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('thread_peek_back_btn')), findsOneWidget);
      expect(find.text('每日地板客户端发布帖'), findsOneWidget);
      // Tap back inside peek -> returns to 3475706 cleanly.
      await tester.tap(find.byKey(const Key('thread_peek_back_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.byKey(const Key('thread_peek_back_btn')), findsNothing);

      // Promote to full thread -> dismisses single sheet cleanly and invokes callback.
      await tester.tap(find.byKey(const Key('thread_peek_enter_full_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(promoted?.threadId, '3475706');
      expect(promoted?.locator, const ContainingPost('74921001'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Plan B: inline bare forum links render cached title or compact ¶ #tid label with click cursor, open C1 peek, and preserve custom anchor prose',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final sourcePage = ThreadPage(
        threadId: '3480087',
        title: '行内站内链接验证帖',
        boardId: '2',
        page: 1,
        totalPages: 1,
        posts: <Post>[
          Post(
            id: '75011782',
            sortKey: 4,
            floor: 4,
            authorName: 'alice',
            authorId: '10',
            postedAt: DateTime.utc(2026, 12, 10, 4, 34),
            content: Content(<Block>[
              // Inline bare cached thread link (mirrors real post 3480087#75011782)
              TextBlock(const <Inline>[
                TextRun('论坛里之前的帖子是这个'),
                TextRun(
                  'https://www.4d4y.com/forum/viewthread.php?tid=3465431',
                  href: 'https://www.4d4y.com/forum/viewthread.php?tid=3465431',
                ),
              ]),
              // Inline bare uncached thread link with page + leading/trailing space + custom anchor text
              TextBlock(const <Inline>[
                TextRun('另见'),
                TextRun(
                  ' https://www.4d4y.com/forum/viewthread.php?tid=3499999&page=2 ',
                  href:
                      'https://www.4d4y.com/forum/viewthread.php?tid=3499999&page=2',
                ),
                TextRun('以及'),
                TextRun(
                  '自定义锚文本',
                  href: 'https://www.4d4y.com/forum/viewthread.php?tid=3465431',
                ),
                TextRun('和'),
                TextRun(
                  'https://www.4d4y.com/forum/viewthread.php?tid=3465431 附带说明',
                  href: 'https://www.4d4y.com/forum/viewthread.php?tid=3465431',
                ),
              ]),
              // Quoted inline bare cached thread link
              QuoteBlock(<Block>[
                TextBlock(const <Inline>[
                  TextRun('引文里的老帖：'),
                  TextRun(
                    'https://www.4d4y.com/forum/viewthread.php?tid=3465431',
                    href:
                        'https://www.4d4y.com/forum/viewthread.php?tid=3465431',
                  ),
                ]),
              ], authorName: 'quoted_user'),
            ]),
            rawHtml: '<p>raw</p>',
            contentHash: 'h_inline',
          ),
        ],
      );
      final cachedTargetPage = ThreadPage(
        threadId: '3465431',
        title: '之前的老帖标题',
        boardId: '2',
        page: 1,
        totalPages: 1,
        posts: <Post>[
          Post(
            id: '74800001',
            sortKey: 1,
            floor: 1,
            authorName: 'op_user',
            authorId: '20',
            postedAt: DateTime.utc(2026, 11, 1, 10, 0),
            content: Content(<Block>[
              TextBlock(const <Inline>[TextRun('老帖正文内容')]),
            ]),
            rawHtml: '<p>old</p>',
            contentHash: 'h_old',
          ),
        ],
      );

      final adapter = _LinkTestAdapter(<String, ThreadPage>{
        '3480087': sourcePage,
        '3465431': cachedTargetPage,
      });
      final deps = await _createDeps(adapter);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(deps.database.close);
        deps.scheduler.close();
      });

      // Seed local cache only for 3465431; leave 3499999 uncached.
      await deps.repository.refreshThreadPage('3465431', const PageNumber(1));
      adapter.fetchedThreadIds.clear();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: deps.prefs,
                initialSecretStore: MemorySecretStore(),
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: const Scaffold(
              body: ThreadReaderPane(
                selection: ThreadSelection(
                  threadId: '3480087',
                  locator: PageNumber(1),
                  boardId: '2',
                ),
                isWide: true,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();

      // Zero extra network requests for referenced threads during render.
      expect(adapter.fetchedThreadIds, <String>['3480087']);

      // Locate rendered RichText spans for the two paragraphs.
      final richTexts = tester.widgetList<RichText>(find.byType(RichText));
      final cachedLinkSpans = <TextSpan>[];
      TextSpan? uncachedLinkSpan;
      TextSpan? customAnchorSpan;
      TextSpan? proseWithUrlPrefixSpan;
      void walk(InlineSpan span) {
        if (span is TextSpan) {
          if (span.text == '¶ 之前的老帖标题') cachedLinkSpans.add(span);
          if (span.text == '¶ 站内主题 #3499999 · 第2页') {
            uncachedLinkSpan = span;
          }
          if (span.text == '自定义锚文本') customAnchorSpan = span;
          if (span.text ==
              'https://www.4d4y.com/forum/viewthread.php?tid=3465431 附带说明') {
            proseWithUrlPrefixSpan = span;
          }
          span.children?.forEach(walk);
        }
      }

      for (final rt in richTexts) {
        walk(rt.text);
      }

      // One in prose + one inside QuoteBlock; unstyled breathing space sits in
      // a separate un-underlined TextSpan before `¶` when glued to prose.
      expect(cachedLinkSpans.length, 2);
      final cachedLinkSpan = cachedLinkSpans.first;
      expect(cachedLinkSpan.mouseCursor, SystemMouseCursors.click);
      expect(cachedLinkSpan.recognizer, isNotNull);
      expect(find.textContaining('论坛里之前的帖子是这个 ¶ 之前的老帖标题'), findsOneWidget);
      expect(
        find.textContaining('另见 ¶ 站内主题 #3499999 · 第2页 以及'),
        findsOneWidget,
      );
      expect(uncachedLinkSpan, isNotNull);
      expect(uncachedLinkSpan!.mouseCursor, SystemMouseCursors.click);
      expect(customAnchorSpan, isNotNull);
      expect(customAnchorSpan!.mouseCursor, SystemMouseCursors.click);
      // Anchor whose visible text has extra prose after URL must NOT be rewritten.
      expect(proseWithUrlPrefixSpan, isNotNull);
      expect(proseWithUrlPrefixSpan!.mouseCursor, SystemMouseCursors.click);
      // Invoking the inline link recognizer opens the C1 peek drawer.
      (cachedLinkSpan.recognizer! as TapGestureRecognizer).onTap!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(
        find.byKey(const Key('thread_peek_desktop_drawer')),
        findsOneWidget,
      );
      expect(find.text('之前的老帖标题'), findsOneWidget);
      expect(find.text('老帖正文内容'), findsOneWidget);
    },
  );

  testWidgets(
    'post containing single-quote trailing text run renders without throwing RangeError',
    (WidgetTester tester) async {
      final page = ThreadPage(
        threadId: '3480353',
        title: '引号包裹外链回归',
        boardId: '2',
        page: 1,
        totalPages: 1,
        posts: <Post>[
          Post(
            id: '75019320',
            sortKey: 75019320,
            floor: 1,
            authorName: 'hello_srf',
            authorId: '880954',
            postedAt: DateTime.utc(2026, 12, 12, 2, 53),
            rawHtml: '',
            contentHash: 'quote-run-regression',
            content: Content(<Block>[
              TextBlock(const <Inline>[
                TextRun('" 吐槽 '),
                TextRun(
                  'https://meta.appinn.net/t/topic/97413',
                  href: 'https://meta.appinn.net/t/topic/97413',
                ),
                TextRun(' "'),
              ]),
            ]),
          ),
        ],
      );
      final adapter = _LinkTestAdapter(<String, ThreadPage>{'3480353': page});
      final deps = await _createDeps(adapter);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(deps.database.close);
        deps.scheduler.close();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: deps.prefs,
                initialSecretStore: MemorySecretStore(),
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: const Scaffold(
              body: ThreadReaderPane(
                selection: ThreadSelection(
                  threadId: '3480353',
                  locator: PageNumber(1),
                  boardId: '2',
                ),
                isWide: false,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.textContaining('吐槽'), findsOneWidget);
      expect(
        find.textContaining('https://meta.appinn.net/t/topic/97413'),
        findsOneWidget,
      );
    },
  );
}
