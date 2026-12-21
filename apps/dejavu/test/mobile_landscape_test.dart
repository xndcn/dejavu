import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/app_update/app_update.dart';
import 'package:dejavu/features/profile/inbox_controller.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/core/window_chrome.dart';
import 'package:dejavu/features/ai_studio/intelligence_hub_page.dart';
import 'package:dejavu/features/auth/login_page.dart';
import 'package:dejavu/features/compose/editorial_composer.dart';
import 'package:dejavu/features/reader/post_image.dart';
import 'package:dejavu/features/reader/reader_sheets.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:dejavu/features/search/unified_search_sheet.dart';
import 'package:dejavu/features/settings/typography_studio_panel.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/update_fixture.dart';

class _LandscapeFixtureAdapter implements EditableForumAdapter {
  @override
  String get siteId => '4d4y';

  @override
  String get displayName => '4D4Y';

  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{
    ForumCapability.posting,
    ForumCapability.editing,
  };

  @override
  Stream<SessionState> get sessionChanges => const Stream<SessionState>.empty();

  @override
  Future<Session> login(LoginRequest request) async => Session(
    siteId: siteId,
    userId: '1',
    username: request.username,
    restoredAt: DateTime.utc(2026, 12, 14),
  );

  @override
  Future<Session?> restoreSession() async => Session(
    siteId: siteId,
    userId: '1',
    username: 'tester',
    restoredAt: DateTime.utc(2026, 12, 14),
  );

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
  }) async {
    return ThreadListPage(
      boardId: boardId,
      page: page,
      totalPages: 1,
      threads: <ThreadSummary>[
        ThreadSummary(
          id: '100',
          boardId: boardId,
          title: '移动端横屏双栏出版级排版深度讨论',
          authorId: 'u1',
          authorName: 'alice',
          createdDate: DateTime.utc(2026, 12, 14),
          lastPostAt: DateTime.utc(2026, 12, 14, 11, 30),
          lastPosterName: 'bob',
          replyCount: 12,
          viewCount: 340,
        ),
        ThreadSummary(
          id: '101',
          boardId: boardId,
          title: '另一篇待阅读的长文讨论',
          authorId: 'u2',
          authorName: 'bob',
          createdDate: DateTime.utc(2026, 12, 14),
          lastPostAt: DateTime.utc(2026, 12, 14, 10),
          lastPosterName: 'alice',
          replyCount: 3,
          viewCount: 90,
        ),
      ],
    );
  }

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    return ThreadPage(
      threadId: threadId,
      boardId: '2',
      title: '移动端横屏双栏出版级排版深度讨论',
      page: 1,
      totalPages: 4,
      posts: <Post>[
        Post(
          id: 'p1',
          sortKey: 1,
          floor: 1,
          authorId: 'u1',
          authorName: 'alice',
          postedAt: DateTime.utc(2026, 12, 14, 9),
          content: Content(<Block>[
            TextBlock(<Inline>[
              const TextRun('首楼正文：在手机横屏下保持 680px 黄金测度与左侧安全区微轨。'),
            ]),
          ]),
          rawHtml: '<p>首楼正文</p>',
          contentHash: 'h1',
        ),
        Post(
          id: 'p2',
          sortKey: 2,
          floor: 2,
          authorId: 'u2',
          authorName: 'bob',
          postedAt: DateTime.utc(2026, 12, 14, 9, 30),
          content: Content(<Block>[
            TextBlock(<Inline>[
              const TextRun('二楼核心观点：右侧 AI 抽屉点击引用芯片时直接高亮左栏原楼。'),
            ]),
          ]),
          rawHtml: '<p>二楼核心观点</p>',
          contentHash: 'h2',
        ),
      ],
    );
  }

  @override
  Future<ComposeFormSpec> prepareNewThread(
    String boardId, {
    ForumCancellation? cancellation,
  }) async => ComposeFormSpec(
    formhash: 'fh1',
    posttime: '1700000000',
    boardId: boardId,
    allowAttach: true,
  );

  @override
  Future<ComposeFormSpec> prepareReply(
    String threadId, {
    String? boardId,
    String? targetPostId,
    ReplyTargetMode? mode,
    ForumCancellation? cancellation,
  }) async => ComposeFormSpec(
    formhash: 'fh1',
    posttime: '1700000000',
    boardId: boardId ?? '2',
    threadId: threadId,
    allowAttach: true,
  );

  @override
  Future<ComposeFormSpec> prepareEditPost({
    required String threadId,
    required String postId,
    String? boardId,
    int page = 1,
    ForumCancellation? cancellation,
  }) async => ComposeFormSpec(
    formhash: 'fh1',
    posttime: '1700000000',
    boardId: boardId ?? '2',
    threadId: threadId,
    postId: postId,
    page: page,
    isFirstPost: false,
    allowAttach: true,
  );

  @override
  Future<UploadedAttachment> uploadImage(
    UploadImageRequest request, {
    TransferProgressCallback? onProgress,
    ForumCancellation? cancellation,
  }) async => const UploadedAttachment(aid: '9001', isImage: true);

  @override
  Future<PostSubmitResult> createThread(
    CreateThreadRequest request, {
    ForumCancellation? cancellation,
  }) async => PostSubmitResult(
    threadId: '200',
    postId: 'p200',
    boardId: request.boardId,
    page: 1,
  );

  @override
  Future<PostSubmitResult> createReply(
    ReplyRequest request, {
    ForumCancellation? cancellation,
  }) async => PostSubmitResult(
    threadId: request.threadId,
    postId: 'p201',
    boardId: request.boardId,
    page: 1,
  );

  @override
  Future<PostSubmitResult> editPost(
    EditPostRequest request, {
    ForumCancellation? cancellation,
  }) async => PostSubmitResult(
    threadId: request.threadId,
    postId: request.postId,
    boardId: request.boardId,
    page: request.page,
    deleted: request.deletePost,
  );

  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');

  @override
  Uri? avatarUri(String userId) => null;

  @override
  Future<void> close() async {}
}

Future<({AppDependencies deps, Directory tmp, ProviderContainer container})>
_createHarness(
  WidgetTester tester, {
  DejavuThemePreference themePreference = DejavuThemePreference.xuanPaper,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'theme_preference': themePreference.name,
  });
  final prefs = await SharedPreferences.getInstance();
  final tmp = Directory.systemTemp.createTempSync('dejavu_landscape_test_');
  final db = DejavuDatabase(NativeDatabase.memory());
  final adapter = _LandscapeFixtureAdapter();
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
    supportDirPath: tmp.path,
  );
  final container = ProviderContainer(
    overrides: [
      appDependenciesProvider.overrideWithValue(deps),
      appSettingsProvider.overrideWith(
        () => AppSettingsController(
          prefs: prefs,
          initialSecretStore: deps.secretStore,
          supportDirPath: tmp.path,
        ),
      ),
    ],
  );
  await container
      .read(appSettingsProvider.notifier)
      .updateAppearance(themePreference: themePreference);
  return (deps: deps, tmp: tmp, container: container);
}

void _disposeHarness(
  ({AppDependencies deps, Directory tmp, ProviderContainer container}) h,
) {
  h.container.dispose();
  h.deps.scheduler.close();
  unawaited(h.deps.database.close());
  unawaited(h.deps.adapter.close());
  if (h.tmp.existsSync()) {
    h.tmp.deleteSync(recursive: true);
  }
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  await tester.pumpAndSettle();
}

/// Unmounts the active widget tree and drains Drift's 0ms StreamQueryStore
/// cleanup timers and reader debounce timers before test teardown.
Future<void> _drainAndUnmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 2));
}

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  testWidgets(
    'Android phone landscape shell hides DesktopTitleBar/keycaps, respects cutouts, and toggles full-width focus mode',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      final h = await _createHarness(tester);
      addTearDown(() => _disposeHarness(h));

      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(851, 393);
      tester.view.padding = const FakeViewPadding(
        left: 36,
        top: 22,
        right: 24,
        bottom: 14,
      );
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetPadding();
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: h.container,
          child: const DejavuApp(
            initialLocation: '/',
            enableWindowControls: false,
          ),
        ),
      );
      await _settle(tester);

      // Zero desktop chrome or keyboard hints on touch phone landscape.
      expect(find.byType(DejavuDesktopTitleBar), findsNothing);
      expect(find.byType(KeyCapBadge), findsNothing);
      expect(find.byKey(const Key('touch_side_rail')), findsOneWidget);

      final update = h.container.read(appUpdateProvider);
      await update.prefs.setString(
        'appUpdateCachedReleaseJson',
        jsonEncode(updateJson(tag: newerTag)),
      );
      await update.initialize();
      final inbox = h.container.read(inboxProvider);
      inbox.unread.add('1');
      inbox.touch();
      await _settle(tester);
      final badge = find.byKey(const Key('touch_rail_update_badge'));
      final dot = find.byKey(const Key('touch_rail_me_dot'));
      expect(tester.getRect(dot).right, lessThan(tester.getRect(badge).left));
      await update.skip();
      await _settle(tester);
      expect(badge, findsNothing);
      expect(dot, findsOneWidget);

      // Touch side rail buttons clear the 36dp left camera cutout.
      final railSearchRect = tester.getRect(
        find.byKey(const Key('touch_rail_search_button')),
      );
      expect(railSearchRect.left, greaterThanOrEqualTo(36.0));

      // Open thread in dual-pane and toggle Plan B one-tap full-width focus mode.
      await tester.tap(find.byKey(const ValueKey('feed_100')));
      await _settle(tester);
      expect(find.textContaining('首楼正文'), findsOneWidget);
      final focusBtn = find.byKey(const Key('reader_focus_expand_btn'));
      expect(focusBtn, findsOneWidget);
      expect(find.text('全幅'), findsOneWidget);

      final splitReaderWidth = tester
          .getSize(find.byType(ThreadReaderPane))
          .width;
      await tester.tap(focusBtn);
      await _settle(tester);
      expect(h.container.read(readerFocusExpandedProvider), isTrue);
      expect(find.text('分栏'), findsOneWidget);

      final expandedReaderWidth = tester
          .getSize(find.byType(ThreadReaderPane))
          .width;
      expect(expandedReaderWidth, greaterThan(splitReaderWidth + 200));
      expect(tester.takeException(), isNull);

      // Toggle back to dual-pane split.
      await tester.tap(focusBtn);
      await _settle(tester);
      expect(h.container.read(readerFocusExpandedProvider), isFalse);
      expect(tester.takeException(), isNull);
      await _drainAndUnmount(tester);
    },
  );

  testWidgets(
    'Portrait <-> Landscape round-trip rotation preserves active thread route and reading state',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      final h = await _createHarness(tester);
      addTearDown(() => _disposeHarness(h));

      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(393, 851);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: h.container,
          child: const DejavuApp(
            initialLocation: '/',
            enableWindowControls: false,
          ),
        ),
      );
      await _settle(tester);

      // Portrait: tap thread 100 -> enters mobile /thread/100 route.
      await tester.tap(find.byKey(const ValueKey('feed_100')));
      await _settle(tester);
      expect(find.textContaining('首楼正文'), findsOneWidget);

      // Rotate to Landscape 851x393 -> migrates to dual-pane with thread 100 selected.
      tester.view.physicalSize = const Size(851, 393);
      await _settle(tester);
      expect(h.container.read(selectedThreadProvider)?.threadId, '100');
      expect(find.byKey(const Key('touch_side_rail')), findsOneWidget);
      expect(find.textContaining('首楼正文'), findsOneWidget);
      expect(find.byKey(const ValueKey('feed_101')), findsOneWidget);

      // Open landscape AI drawer + focus mode, then rotate back to Portrait.
      h.container.read(aiSidePaneOpenProvider.notifier).set(true);
      h.container.read(readerFocusExpandedProvider.notifier).set(true);
      await _settle(tester);

      tester.view.physicalSize = const Size(393, 851);
      await _settle(tester);

      // Still reading thread 100 on mobile route (NOT kicked back to feed list!).
      expect(find.textContaining('首楼正文'), findsOneWidget);
      expect(h.container.read(readerFocusExpandedProvider), isFalse);
      expect(h.container.read(aiSidePaneOpenProvider), isFalse);
      expect(tester.takeException(), isNull);
      await _drainAndUnmount(tester);
    },
  );

  testWidgets(
    'Landscape right-side reference drawers: AI [#n] citation jumps left prose without closing AI drawer, and Aa opens on right edge',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      final h = await _createHarness(tester);
      addTearDown(() => _disposeHarness(h));

      // Seed a cached summary for thread 100 with a [2] citation mapped to p2.
      await tester.runAsync(
        () => h.deps.summaryStore.save(
          StoredSummary(
            siteId: '4d4y',
            threadId: '100',
            mode: SummaryMode.general.first,
            summaryMd: '核心脉络：二楼给出了关键交互方案 [2]。',
            coveredUntilSortKey: 2,
            coveredPostCount: 2,
            postIdsBySequence: const <int, String>{1: 'p1', 2: 'p2'},
            model: 'stub-model',
            promptVersion: 1,
            createdAt: DateTime.utc(2026, 12, 14, 12),
          ),
        ),
      );

      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(851, 393);
      tester.view.padding = const FakeViewPadding(
        left: 36,
        top: 22,
        right: 24,
        bottom: 14,
      );
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetPadding();
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: h.container,
          child: const DejavuApp(
            initialLocation: '/',
            enableWindowControls: false,
          ),
        ),
      );
      await _settle(tester);

      await tester.tap(find.byKey(const ValueKey('feed_100')));
      await _settle(tester);

      // Open right-side AI reference drawer.
      await tester.tap(find.byKey(const Key('reader_ai_button')));
      await _settle(tester);
      expect(find.byKey(const Key('ai_side_overlay_drawer')), findsOneWidget);

      // Tap #2 citation chip -> jumps left reader AND keeps AI drawer open!
      final chip = find.text('#2');
      expect(chip, findsOneWidget);
      await tester.tap(chip);
      await _settle(tester);
      expect(find.byKey(const Key('ai_side_overlay_drawer')), findsOneWidget);
      expect(h.container.read(aiSidePaneOpenProvider), isTrue);
      expect(tester.takeException(), isNull);

      // Close AI drawer and open Aa right-side typography drawer.
      h.container.read(aiSidePaneOpenProvider.notifier).set(false);
      await _settle(tester);
      await tester.tap(find.text('Aa'));
      await _settle(tester);
      final aaDrawer = find.byKey(const Key('aa_landscape_side_drawer'));
      expect(aaDrawer, findsOneWidget);
      expect(tester.getRect(aaDrawer).right, closeTo(851.0, 1.0));
      expect(tester.takeException(), isNull);
      await _drainAndUnmount(tester);
    },
  );

  testWidgets(
    'Short viewport 800x360 + IME 170dp: new-thread composer, quick reply, unified search, and page scrubber have zero overflow',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      final h = await _createHarness(tester);
      addTearDown(() => _disposeHarness(h));

      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 360);
      tester.view.viewInsets = const FakeViewPadding(bottom: 170);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetViewInsets();
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: h.container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ).copyWith(platform: TargetPlatform.android),
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Row(
                  children: <Widget>[
                    TextButton(
                      key: const Key('open_new_thread'),
                      onPressed: () => unawaited(
                        openNewThreadComposerModal(
                          ctx,
                          boardId: '2',
                          boardName: 'Discovery',
                        ),
                      ),
                      child: const Text('New'),
                    ),
                    TextButton(
                      key: const Key('open_search'),
                      onPressed: () => unawaited(
                        UnifiedSearchSurface.open(ctx, onOpenThread: (_) {}),
                      ),
                      child: const Text('Search'),
                    ),
                    TextButton(
                      key: const Key('open_scrubber'),
                      onPressed: () => unawaited(
                        showHapticPageScrubberSheet(
                          ctx,
                          currentPage: 1,
                          totalPages: 12,
                          floorRange: (p) => '#${(p - 1) * 50 + 1}–#${p * 50}',
                          onJumpToPage: (_) {},
                          onJumpToLastPage: () {},
                        ),
                      ),
                      child: const Text('Scrubber'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);

      // 1. New-thread full-screen compact composer
      await tester.tap(find.byKey(const Key('open_new_thread')));
      await _settle(tester);
      expect(
        find.byKey(const Key('landscape_new_thread_composer_page')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('composer_subject_input')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('landscape_composer_cancel_btn')));
      await _settle(tester);

      // 2. Unified search full-screen compact route
      await tester.tap(find.byKey(const Key('open_search')));
      await _settle(tester);
      expect(find.byKey(const Key('unified_search_input')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('unified_search_back_btn')));
      await _settle(tester);

      // 3. Quick page scrubber sheet
      await tester.tap(find.byKey(const Key('open_scrubber')));
      await _settle(tester);
      expect(find.text('跳至第 1 页'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('跳至第 1 页'));
      await tester.tap(find.text('跳至第 1 页'));
      await _settle(tester);

      // 4. Quick reply dock inside ThreadReaderPane at 800x360 + IME 170dp
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: h.container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ).copyWith(platform: TargetPlatform.android),
            home: const Scaffold(
              body: ThreadReaderPane(
                selection: ThreadSelection(
                  threadId: '100',
                  locator: PageNumber(1),
                  initialTitle: '短屏回复测试',
                  boardId: '2',
                  openComposerOnEnter: true,
                ),
                isWide: true,
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      expect(find.byKey(const Key('mobile_reply_dock')), findsOneWidget);
      expect(find.byKey(const Key('desktop_reply_dock')), findsNothing);
      expect(tester.takeException(), isNull);
      await _drainAndUnmount(tester);
    },
  );

  testWidgets(
    'Subpages in phone landscape: AI Daily fused 42px masthead, side-by-side Typography studio (>=200px preview), symmetric LoginPage, and adaptive PostImage height',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      // Adaptive tall-image collapse height contract
      expect(PostImage.effectiveMaxInlineHeight(393), lessThan(320.0));
      expect(PostImage.effectiveMaxInlineHeight(360), closeTo(259.2, 0.5));
      expect(
        PostImage.effectiveMaxInlineHeight(851),
        PostImage.maxInlineHeight,
      );
      expect(
        PostImage.effectiveMaxInlineHeight(800),
        PostImage.maxInlineHeight,
      );

      final h = await _createHarness(tester);
      addTearDown(() => _disposeHarness(h));

      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(851, 393);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      // 1. IntelligenceHubPage single-row fused 42px masthead
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: h.container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ).copyWith(platform: TargetPlatform.android),
            home: Scaffold(
              body: IntelligenceHubPage(
                onOpenThread: (_) {},
                onOpenSettings: () {},
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      final fusedMasthead = find.byKey(
        const Key('hub_landscape_fused_masthead'),
      );
      expect(fusedMasthead, findsOneWidget);
      expect(tester.getSize(fusedMasthead).height, lessThanOrEqualTo(44.0));
      expect(find.byKey(const Key('daily_date_nav_strip')), findsNothing);
      expect(tester.takeException(), isNull);

      // 2. TypographyAndBehaviorPanel side-by-side preview >= 200px tall
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: h.container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ).copyWith(platform: TargetPlatform.android),
            home: const Scaffold(
              body: TypographyAndBehaviorPanel(fillViewport: true),
            ),
          ),
        ),
      );
      await _settle(tester);
      expect(
        find.byKey(const Key('typography_side_by_side_studio')),
        findsOneWidget,
      );
      final previewHeight = tester
          .getSize(find.byKey(const Key('typography_preview_pane')))
          .height;
      expect(previewHeight, greaterThanOrEqualTo(200.0));
      expect(tester.takeException(), isNull);

      // 3. LoginPage symmetric two-column split with submit button visible in 393dp
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: h.container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ).copyWith(platform: TargetPlatform.android),
            home: LoginPage(onAuthenticated: () {}),
          ),
        ),
      );
      await _settle(tester);
      expect(find.byKey(const Key('login_landscape_split')), findsOneWidget);
      final submitRect = tester.getRect(find.byKey(const Key('login_submit')));
      expect(submitRect.bottom, lessThanOrEqualTo(393.0));
      expect(tester.takeException(), isNull);
      await _drainAndUnmount(tester);
    },
  );

  testWidgets(
    'Three-theme coverage (xuanPaper, songYan, xuanQi) renders phone landscape workspace and login cleanly',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(851, 393);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      for (final pref in const <DejavuThemePreference>[
        DejavuThemePreference.xuanPaper,
        DejavuThemePreference.songYan,
        DejavuThemePreference.xuanQi,
      ]) {
        final h = await _createHarness(tester, themePreference: pref);
        try {
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: h.container,
              child: const DejavuApp(
                initialLocation: '/',
                enableWindowControls: false,
              ),
            ),
          );
          await _settle(tester);
          expect(find.byKey(const Key('touch_side_rail')), findsOneWidget);
          expect(tester.takeException(), isNull);
          await _drainAndUnmount(tester);
        } finally {
          _disposeHarness(h);
        }
      }
    },
  );

  testWidgets(
    'Review regressions: AI overlay with IME open has no double-inset overflow and login theme toggle is tappable',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 360);
      tester.view.padding = const FakeViewPadding(
        left: 36,
        top: 22,
        right: 24,
        bottom: 14,
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 170);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetPadding();
        tester.view.resetViewInsets();
      });

      final h = await _createHarness(tester);
      addTearDown(() => _disposeHarness(h));
      h.container
          .read(selectedThreadProvider.notifier)
          .select(
            const ThreadSelection(
              threadId: '101',
              locator: PageNumber(1),
              initialTitle: '2026 家用软路由低功耗实测对比（含闲置功耗表）',
            ),
          );
      h.container.read(aiSidePaneOpenProvider.notifier).set(true);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: h.container,
          child: const DejavuApp(
            initialLocation: '/',
            enableWindowControls: false,
          ),
        ),
      );
      await _settle(tester);

      expect(find.byKey(const Key('ai_side_overlay_drawer')), findsOneWidget);
      expect(tester.takeException(), isNull);
      // Verify LoginPage theme toggle sits above LayoutBuilder and is genuinely tappable
      tester.view.resetViewInsets();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: h.container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ).copyWith(platform: TargetPlatform.android),
            home: LoginPage(onAuthenticated: () {}),
          ),
        ),
      );
      await _settle(tester);
      final toggle = find.byKey(const Key('login_theme_toggle'));
      expect(toggle, findsOneWidget);
      final beforePref = h.container.read(appSettingsProvider).themePreference;
      await tester.tap(toggle);
      await _settle(tester);
      expect(
        h.container.read(appSettingsProvider).themePreference,
        isNot(beforePref),
      );
      expect(tester.takeException(), isNull);
      await _drainAndUnmount(tester);
    },
  );
}
