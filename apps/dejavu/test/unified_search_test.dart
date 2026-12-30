import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/ai_task_orchestrator.dart';
import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/forum_image_store.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/ai_studio/intelligence_hub_widgets.dart';
import 'package:dejavu/features/feed/feed_row.dart';
import 'package:dejavu/features/search/ai_search_track_view.dart';
import 'package:dejavu/features/search/unified_search_sheet.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final class _FakeUnifiedSearchAdapter implements SearchForumAdapter {
  ForumSearchQuery? lastQuery;
  bool throwCooldown = false;
  bool failLocate = false;
  int resolveCalls = 0;
  ThreadPage? secondPage;

  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{
    ForumCapability.search,
  };
  @override
  Stream<SessionState> get sessionChanges => const Stream<SessionState>.empty();
  @override
  Future<Session> login(LoginRequest request) => throw UnimplementedError();
  @override
  Future<Session?> restoreSession() async => Session(
    siteId: '4d4y',
    userId: '1',
    username: 'testuser',
    restoredAt: DateTime.utc(2026, 12, 10),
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
  }) async => ThreadListPage(
    boardId: boardId,
    page: page,
    totalPages: 1,
    threads: <ThreadSummary>[
      ThreadSummary(
        id: '3479812',
        boardId: '2',
        title: '家里换了半自动意式咖啡机三个月真实体验',
        authorName: 'roast_lab',
        authorId: '101',
        createdDate: DateTime.utc(2026, 12, 9),
        replyCount: 128,
        viewCount: 4100,
        lastPostAt: DateTime.utc(2026, 12, 9, 23, 18),
        lastPosterName: 'bean_hunter',
      ),
    ],
  );
  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    if (at == const PageNumber(2) && secondPage != null) return secondPage!;
    return ThreadPage(
      threadId: threadId,
      title: '家里换了半自动意式咖啡机三个月真实体验',
      boardId: '2',
      page: 1,
      totalPages: 3,
      posts: <Post>[
        Post(
          id: '75010001',
          sortKey: 1,
          floor: 1,
          authorName: 'roast_lab',
          authorId: '101',
          postedAt: DateTime.utc(2026, 12, 9, 19, 20),
          content: Content(<Block>[
            TextBlock(<Inline>[
              const TextRun('半自动意式咖啡机配平刀磨豆机，定时预热 HomeKit 插座真香。'),
            ]),
          ]),
          rawHtml: '<p>raw1</p>',
          contentHash: 'h1',
        ),
      ],
    );
  }

  @override
  Future<ForumSearchPage> searchThreads(
    ForumSearchQuery query, {
    ForumCancellation? cancellation,
  }) async {
    lastQuery = query;
    if (throwCooldown) {
      throw const RateLimitedException(
        '论坛搜索冷却中（18 秒内只能搜索一次），请稍后重试',
        Duration(seconds: 18),
      );
    }
    if (query.searchType == ForumSearchType.fulltext) {
      return ForumSearchPage(
        items: const <ThreadSummary>[],
        searchType: ForumSearchType.fulltext,
        totalCount: 8936,
        nextPagePath: query.pagePath == null ? 'page=2' : null,
        postHits: <ForumSearchPostHit>[
          ForumSearchPostHit(
            postId: '75011209',
            title: '装修厨房水电预留清单',
            snippet: '餐边柜留独立回路摆意式咖啡机非常方便',
            boardId: '2',
            boardName: 'Discovery',
            authorName: 'arch_lin',
            authorId: '555',
            replyCount: 76,
            viewCount: 3290,
            lastPostAt: DateTime.utc(2026, 12, 10, 9, 14),
          ),
        ],
      );
    }
    return ForumSearchPage(
      items: <ThreadSummary>[
        ThreadSummary(
          id: '3478904',
          boardId: '6',
          title: '出九五新家用双锅炉意式咖啡机',
          authorName: 'barista_wu',
          authorId: '303',
          createdDate: DateTime.utc(2026, 12, 6),
          replyCount: 24,
          viewCount: 1380,
          lastPostAt: DateTime.utc(2026, 12, 6, 14, 22),
          lastPosterName: 'barista_wu',
        ),
      ],
      totalCount: 359,
      searchType: ForumSearchType.title,
    );
  }

  @override
  Future<({String threadId, int? page})?> resolvePostLocation(
    String postId, {
    ForumCancellation? cancellation,
  }) async {
    if (failLocate) throw const NetworkException('网络连接中断');
    resolveCalls++;
    return (threadId: '3480011', page: 2);
  }

  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

void main() {
  Future<
    ({
      AppDependencies deps,
      _FakeUnifiedSearchAdapter adapter,
      SharedPreferences prefs,
    })
  >
  createHarness() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'enabledRootBoardsBySite': '{"4d4y":["2","6"]}',
      'session_user_id': '1',
      'session_username': 'testuser',
      'session_site_id': '4d4y',
    });
    final prefs = await SharedPreferences.getInstance();
    final db = DejavuDatabase(NativeDatabase.memory());
    final adapter = _FakeUnifiedSearchAdapter();
    final scheduler = RequestScheduler(
      minSpacing: Duration.zero,
      maxSpacing: Duration.zero,
      maxRateLimitRetries: 0,
    );
    final repo = ForumRepository(
      adapter: adapter,
      db: db,
      scheduler: scheduler,
      tradeEnabled: () => true,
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
      avatarCache: AvatarDiskCache(null),
      imageStore: ForumImageStore(
        null,
        forumBase: Uri.parse('https://www.4d4y.com/forum/'),
      ),
      networkPolicy: NetworkPolicyMonitor(
        check: () async => const [],
        changes: const Stream.empty(),
      ),
      prefs: prefs,
      secretStore: MemorySecretStore(),
    );

    // Seed local assets across posts, threads, notes, favorites, footprint, and AI.
    final now = DateTime.utc(2026, 12, 10, 8).millisecondsSinceEpoch;
    final content = Content(<Block>[
      TextBlock(<Inline>[const TextRun('半自动意式咖啡机配平刀磨豆机，定时预热 HomeKit 插座真香。')]),
    ]);
    await db
        .into(db.threadMetaTable)
        .insert(
          ThreadMetaTableCompanion.insert(
            siteId: '4d4y',
            threadId: '3479812',
            boardId: '2',
            title: '家里换了半自动意式咖啡机三个月真实体验',
            authorName: 'roast_lab',
            authorId: '101',
            createdDateMs: now - 86400000,
            replyCount: const Value<int>(128),
            viewCount: const Value<int>(4100),
            lastPostAtMs: now - 1000,
            lastPosterName: 'bean_hunter',
            totalPages: const Value<int?>(3),
            fetchedAtMs: now,
          ),
        );
    await db
        .into(db.postCacheTable)
        .insert(
          PostCacheTableCompanion.insert(
            siteId: '4d4y',
            postId: '75010001',
            threadId: '3479812',
            sortKey: 1,
            floor: const Value<int?>(1),
            authorName: 'roast_lab',
            authorId: '101',
            postedAtMs: now - 86400000,
            rawHtml: '<p>raw1</p>',
            contentJson: ContentCodec.encode(content),
            plainText: Value<String>(content.plainText()),
            parserVersion: 3,
            contentHash: 'h1',
            fetchedAtMs: now,
          ),
        );
    await db
        .into(db.threadPageTable)
        .insert(
          ThreadPageTableCompanion.insert(
            siteId: '4d4y',
            threadId: '3479812',
            page: 1,
            firstSortKey: 1,
            lastSortKey: 50,
            postCount: 1,
            fetchedAtMs: now,
          ),
        );
    await db
        .into(db.localPostNoteTable)
        .insert(
          LocalPostNoteTableCompanion.insert(
            siteId: '4d4y',
            threadId: '3479812',
            postId: '75010001',
            floor: const Value<int?>(1),
            page: const Value<int?>(1),
            boardId: '2',
            boardName: 'Discovery',
            threadTitle: '家里换了半自动意式咖啡机三个月真实体验',
            authorId: '101',
            authorName: 'roast_lab',
            postedAtMs: now - 86400000,
            savedAtMs: now - 5000,
            updatedAtMs: now - 5000,
            contentJson: ContentCodec.encode(content),
            contentHash: 'h1',
            plainText: content.plainText(),
            noteText: const Value<String>('顺手配一个 HomeKit 插座'),
          ),
        );
    await db
        .into(db.forumFavoriteThreadTable)
        .insert(
          ForumFavoriteThreadTableCompanion.insert(
            siteId: '4d4y',
            threadId: '3479812',
            title: '家里换了半自动意式咖啡机三个月真实体验',
            boardId: '2',
            boardName: 'Discovery',
            replyCount: const Value<int>(128),
            syncedAtMs: now,
          ),
        );
    await db
        .into(db.readStateTable)
        .insert(
          ReadStateTableCompanion.insert(
            siteId: '4d4y',
            threadId: '3479812',
            lastReadPostId: const Value<String?>('75010001'),
            lastReadSortKey: const Value<int?>(1),
            lastOpenedAtMs: now - 2000,
          ),
        );
    await db
        .into(db.aiSummaryTable)
        .insert(
          AiSummaryTableCompanion.insert(
            siteId: '4d4y',
            threadId: '3479812',
            coveredUntilSortKey: 1,
            coveredPostCount: 1,
            summaryMd: '单帖总结：咖啡机配合定时插座体验最佳。',
            postIdsBySequenceJson: '["75010001"]',
            model: 'gpt-4o-mini',
            promptVersion: 1,
            createdAtMs: now - 1000,
          ),
        );

    return (deps: deps, adapter: adapter, prefs: prefs);
  }

  testWidgets(
    'Composer handoff keeps forum scope local to the opened QA session',
    (tester) async {
      final h = await createHarness();
      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(h.deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: h.prefs,
              initialSecretStore: h.deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(h.deps.database.close);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        container.dispose();
        await tester.pump(const Duration(milliseconds: 50));
      });
      const id = '${PrePostDuplicateCheckResult.artifactIdPrefix}42';
      final now = DateTime.now().millisecondsSinceEpoch;
      await DriftLivingArtifactStore(h.deps.database).save(
        LivingArtifact(
          siteId: '4d4y',
          id: id,
          kind: LivingArtifactKind.adHocQa,
          title: '判重',
          brief: '夜拍问题',
          watermarkMs: now,
          payload: const LivingArtifactPayload(summaryMd: '已有解法'),
          createdAtMs: now,
          updatedAtMs: now,
        ),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: UnifiedSearchSurface(
                launchArgs: const UnifiedSearchLaunchArgs(
                  initialTrack: UnifiedSearchTrack.ai,
                  initialAiArtifactId: id,
                  initialIncludeRemote: true,
                ),
                providerBuilder: (_) =>
                    _StubSearchLlmProvider(onRespond: () => '仅查了本地缓存。'),
                onOpenThread: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      AiSearchTrackView track() =>
          tester.widget<AiSearchTrackView>(find.byType(AiSearchTrackView));
      expect(track().draftFocus.hasFocus, isFalse);
      expect(
        track().scopedBoardIds,
        container.read(visibleRootBoardIdsProvider),
      );
      expect(track().includeRemote, isTrue);
      expect(
        container.read(appSettingsProvider).aiSearchIncludeRemote,
        isFalse,
      );
      await tester.tap(find.byKey(const Key('ai_search_header_new_btn')));
      await tester.pumpAndSettle();
      expect(track().includeRemote, isFalse);
      expect(track().draftFocus.hasFocus, isTrue);
      expect(h.prefs.getBool('aiSearchIncludeRemote'), isNot(isTrue));
      await tester.enterText(
        find.byKey(const Key('ai_search_composer_input')),
        '查一下缓存',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('ai_search_send_btn')));
      await tester.pumpAndSettle();
      expect(track().draftFocus.hasFocus, isFalse);
      expect(
        track().activeSession?.qaTurns.single.answerMd,
        contains('仅查了本地缓存'),
      );
    },
  );

  testWidgets(
    'Plan A1 UnifiedSearchSurface: local 6-source FTS5 -> remote title/fulltext -> cooldown fallback -> gotopost pid resolution',
    (tester) async {
      final h = await createHarness();
      ThreadSelection? opened;
      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(h.deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: h.prefs,
              initialSecretStore: MemorySecretStore(),
            ),
          ),
        ],
      );
      addTearDown(h.deps.database.close);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        container.dispose();
        await tester.pump(const Duration(milliseconds: 50));
      });

      // Compact 320px width + 1.5x textScale zero-overflow check.
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: UnifiedSearchSurface(onOpenThread: (sel) => opened = sel),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();

      // A completed background image read lights up the current local query.
      await tester.enterText(
        find.byKey(const Key('unified_search_input')),
        'AX9000',
      );
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pumpAndSettle();
      const url = 'https://example.org/coffee.jpg';
      final key = forumImageKey(url);
      final result = find.byKey(Key('search_hit_img_$key'));
      expect(result, findsNothing);
      final readings = DriftImageReadingStore(h.deps.database);
      await readings.upsert(
        StoredImageReading(
          siteId: '4d4y',
          imageKey: key,
          imageUrl: url,
          threadId: '3479812',
          postId: '75010001',
          floor: 1,
          imageIndex: 2,
          shortLabel: '设备铭牌',
          summaryText: '背面编号',
          ocrText: 'AX9000',
          detailLevel: 'standard',
          source: 'auto_tool',
          model: 'main',
          createdAtMs: 1,
          updatedAtMs: 1,
        ),
      );
      await tester.pumpAndSettle();
      expect(result, findsOneWidget);
      expect(find.textContaining('✦ 图证 · #1 楼图 2'), findsOneWidget);
      await tester.ensureVisible(result);
      await tester.tap(result);
      expect(opened?.spotlightOnEnter, isTrue);
      expect(opened?.spotlightIsAi, isTrue);
      expect((opened?.locator as ContainingPost).postId, '75010001');
      opened = null;
      await readings.deleteByKey('4d4y', key);
      await tester.pumpAndSettle();
      expect(result, findsNothing);
      final local = LocalImageTextStore(h.deps.database, '4d4y');
      Future<bool> writeText(String text) => local.save(
        LocalImageTextRow(
          siteId: '4d4y',
          imageHash: 'hash',
          model: 'tiny',
          revision: text,
          originalText: text,
          ocrText: text,
          metadataJson: '{}',
          updatedAtMs: 1,
        ),
        [
          (
            url: url,
            postId: '75010001',
            threadId: '3479812',
            floor: 1,
            imageIndex: 2,
          ),
        ],
      );
      await writeText('AX9000');
      await tester.pumpAndSettle();
      final localHit = find.byKey(Key('search_hit_ocr_75010001_$key'));
      expect(localHit, findsOneWidget);
      expect(find.textContaining('图片文字 · #1 楼图 2'), findsOneWidget);
      await tester.ensureVisible(localHit);
      await tester.tap(localHit);
      expect(opened?.spotlightOnEnter, isTrue);
      expect(opened?.spotlightIsAi, isFalse);
      expect((opened?.locator as ContainingPost).postId, '75010001');
      opened = null;
      await writeText('AX9001');
      await tester.pumpAndSettle();
      expect(localHit, findsNothing);
      expect(h.adapter.lastQuery, isNull);

      // 1. Typing searches local 6 sources instantly without firing remote search.php.
      await tester.enterText(
        find.byKey(const Key('unified_search_input')),
        '咖啡机',
      );
      await tester.pump(const Duration(milliseconds: 120));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();

      expect(h.adapter.lastQuery, isNull);
      expect(find.byKey(const Key('search_hit_post_75010001')), findsOneWidget);
      expect(find.byKey(const Key('search_hit_note_75010001')), findsOneWidget);

      // 2. Expand to all subscribed boards (since default inherits active board '2' while the remote stub returns a fid=6 Buy & Sell thread), then hand off to 4D4Y remote search (`search.php`) title track.
      await tester.tap(find.byKey(const Key('search_scope_board_all')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      final handoffFinder = find.byKey(
        const Key('unified_search_handoff_remote_btn'),
      );
      await tester.scrollUntilVisible(
        handoffFinder,
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(handoffFinder);
      await tester.pump();
      expect(handoffFinder, findsOneWidget);
      await tester.tap(handoffFinder);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();

      expect(h.adapter.lastQuery?.keyword, '咖啡机');
      expect(h.adapter.lastQuery?.searchType, ForumSearchType.title);
      final remoteRowFinder = find.byKey(const Key('remote_thread_3478904'));
      expect(remoteRowFinder, findsOneWidget);
      expect(tester.widget(remoteRowFinder), isA<EditorialFeedRow>());
      // 3. Switch to 4D4Y fulltext (`srchtype=fulltext`) and verify `gotopost.php?pid` jump.
      await tester.tap(find.byKey(const Key('remote_mode_fulltext')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();

      expect(h.adapter.lastQuery?.searchType, ForumSearchType.fulltext);
      expect(find.byKey(const Key('remote_post_75011209')), findsOneWidget);

      // New replies can push a row onto the next page. Show it once.
      final more = find.byKey(const Key('unified_search_remote_load_more'));
      final notice = find.byKey(const Key('unified_search_remote_notice'));
      final hitCard = find.byKey(const Key('remote_post_75011209'));
      Future<void> tapAndSettle(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pump();
        await tester.tap(target);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump();
      }

      // A failed jump or next page must not take the loaded results away.
      h.adapter.failLocate = true;
      await tapAndSettle(hitCard);
      expect(hitCard, findsOneWidget);
      await tapAndSettle(
        find.descendant(of: notice, matching: find.text('知道了')),
      );
      expect(notice, findsNothing);
      h.adapter.failLocate = false;

      h.adapter.throwCooldown = true;
      final list = find.byKey(
        const ValueKey<String>('unified_remote_results_list'),
      );
      final element = tester.element(list);
      await tapAndSettle(more);
      // A rebuilt list would lose the reader's scroll offset.
      expect(tester.element(list), same(element));
      expect(hitCard, findsOneWidget);
      expect(more, findsOneWidget);
      expect(notice, findsOneWidget);
      h.adapter.throwCooldown = false;

      // An edit that was not searched must not change what is paged.
      final input = tester
          .widget<EditableText>(find.byType(EditableText).first)
          .controller;
      final searched = input.text;
      input.text = '$searched 手冲';
      await tester.pump(const Duration(milliseconds: 400));

      // Retrying asks for the page that failed, not for the first one.
      await tapAndSettle(
        find.descendant(of: notice, matching: find.text('重试')),
      );
      expect(notice, findsNothing);
      expect(h.adapter.lastQuery?.pagePath, 'page=2');
      expect(h.adapter.lastQuery?.keyword, searched);
      input.text = searched;
      await tester.pump(const Duration(milliseconds: 400));
      expect(more, findsNothing);
      expect(find.byKey(const Key('remote_post_75011209')), findsOneWidget);

      // 4. Cooldown triggers transparent fallback banner + local hits.
      h.adapter.throwCooldown = true;
      await tester.tap(
        find.byKey(const Key('unified_search_remote_submit_btn')),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();
      expect(find.textContaining('冷却'), findsOneWidget);
      expect(find.textContaining('已透明回退至本地缓存命中'), findsOneWidget);

      // 5. Recover and tap fulltext pid hit -> resolves via gotopost.php and opens thread at ContainingPost.
      h.adapter.throwCooldown = false;
      await tester.tap(
        find.byKey(const Key('unified_search_remote_submit_btn')),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('remote_post_75011209')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();
      expect(h.adapter.resolveCalls, 1);
      expect(opened?.threadId, '3480011');
      expect(opened?.locator, isA<ContainingPost>());
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Desktop dual titlebar pills + Ctrl+Shift+F / / open Unified Search + Reader Ctrl+F in-thread find bar with uncached notice',
    (tester) async {
      final h = await createHarness();
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(h.deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: h.prefs,
              initialSecretStore: MemorySecretStore(),
            ),
          ),
        ],
      );
      addTearDown(h.deps.database.close);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        container.dispose();
        await tester.pump(const Duration(milliseconds: 50));
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const DejavuApp(
            initialLocation: '/',
            enableWindowControls: false,
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 200));

      // Desktop title bar exposes dual pills: unified search + Ctrl+K command palette.
      expect(
        find.byKey(const Key('desktop_titlebar_search_pill')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('desktop_titlebar_command_pill')),
        findsOneWidget,
      );

      // Single-key `/` opens Unified Search dialog.
      await tester.sendKeyEvent(LogicalKeyboardKey.slash);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byKey(const Key('unified_search_input')), findsOneWidget);

      // Esc closes Unified Search dialog.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('unified_search_input')), findsNothing);
      // Select thread -> reader contextual find bar is collapsed by default.
      container
          .read(selectedThreadProvider.notifier)
          .select(
            const ThreadSelection(
              threadId: '3479812',
              locator: PageNumber(1),
              initialTitle: '家里换了半自动意式咖啡机三个月真实体验',
            ),
          );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byKey(const Key('reader_find_toggle_btn')), findsOneWidget);
      expect(find.byKey(const Key('reader_find_input')), findsNothing);

      // Ctrl+F opens in-thread find bar on demand.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const Key('reader_find_input')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('reader_find_input')), '咖啡机');
      await tester.pump(const Duration(milliseconds: 120));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();

      // Shows honest cached-page boundary notice (1/3 cached) without auto-crawling.
      expect(find.textContaining('仅检索本帖已缓存 1/3 页'), findsOneWidget);
      // Promote to global unified search carrying the same keyword.
      await tester.tap(find.byKey(const Key('reader_find_promote_global_btn')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const Key('unified_search_input')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // Advance past reader spotlight/scroll animation timers cleanly before teardown.
      await tester.pump(const Duration(milliseconds: 800));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    '320dp + 1.5x textScale zero-overflow across UnifiedSearchSurface (local/remote/expanded filters) & in-thread find highlight + Arrow/Enter navigation',
    (tester) async {
      final h = await createHarness();
      ThreadSelection? opened;
      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(h.deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: h.prefs,
              initialSecretStore: MemorySecretStore(),
            ),
          ),
        ],
      );
      addTearDown(h.deps.database.close);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        container.dispose();
        await tester.pump(const Duration(milliseconds: 50));
      });

      // Extreme narrow mobile: 320dp + 1.5x text scaling.
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.songYan),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 720),
                textScaler: TextScaler.linear(1.5),
              ),
              child: Scaffold(
                body: UnifiedSearchSurface(
                  isDialog: false,
                  onOpenThread: (sel) => opened = sel,
                ),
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

      // Enter query, switch to remote, verify advanced filters start collapsed then expand cleanly.
      await tester.enterText(
        find.byKey(const Key('unified_search_input')),
        '咖啡机',
      );
      await tester.pump(const Duration(milliseconds: 120));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('unified_track_remote')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();
      // Remote toolbar: Left `[全部筛选 ▾]`, Center `标题 / 全文`, Right `[按末回 ▾]` sort dropdown.
      expect(find.byKey(const Key('remote_filters_toggle')), findsOneWidget);
      expect(find.byKey(const Key('remote_mode_toggle')), findsOneWidget);
      expect(find.byKey(const Key('remote_sort_toggle')), findsOneWidget);
      expect(find.byKey(const Key('remote_filter_board_all')), findsNothing);

      await tester.tap(find.byKey(const Key('remote_filters_toggle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('remote_filter_board_all')), findsOneWidget);
      expect(find.byKey(const Key('remote_filter_days_30')), findsOneWidget);
      // Sort options live in the dedicated right-side sort dropdown, not inside filter menu.
      expect(find.byKey(const Key('remote_sort_replies')), findsNothing);
      await tester.tap(find.byKey(const Key('remote_filter_days_30')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();
      Navigator.of(
        tester.element(find.byKey(const Key('remote_filter_days_30'))),
      ).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(h.adapter.lastQuery?.days, 30);

      // Open right-side sort dropdown and pick "按回复".
      await tester.tap(find.byKey(const Key('remote_sort_toggle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('remote_sort_replies')), findsOneWidget);
      await tester.tap(find.byKey(const Key('remote_sort_replies')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(h.adapter.lastQuery?.sort, ThreadListSort.replies);
      expect(tester.takeException(), isNull);
      // Verify local scope order & 2-char short labels: 正文 / 主题 / 笔记 / 收藏 / 足迹 / AI.
      await tester.tap(find.byKey(const Key('unified_track_local')));
      await tester.pump();
      // The mode switch stays in view; the chips scroll beneath it.
      expect(find.byKey(const Key('local_search_mode')), findsOneWidget);
      final postX = tester
          .getTopLeft(
            find.byKey(const Key('local_scope_post'), skipOffstage: false),
          )
          .dx;
      final threadX = tester
          .getTopLeft(
            find.byKey(const Key('local_scope_thread'), skipOffstage: false),
          )
          .dx;
      final noteX = tester
          .getTopLeft(
            find.byKey(const Key('local_scope_note'), skipOffstage: false),
          )
          .dx;
      expect(postX, lessThan(threadX));
      expect(threadX, lessThan(noteX));
      expect(find.text('正文', skipOffstage: false), findsWidgets);
      expect(find.text('主题', skipOffstage: false), findsWidgets);
      expect(find.text('笔记', skipOffstage: false), findsWidgets);

      // Enter in local search box runs local search & unfocuses without jumping to a hit.
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();
      expect(opened, isNull);
      // Explicit tap on a local hit opens the thread.
      await tester.tap(find.byKey(const Key('search_hit_post_75010001')));
      await tester.pump();
      expect(opened?.threadId, '3479812');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'desktop image evidence enters QA once without leaking into floor questions',
    (tester) async {
      final h = await createHarness();
      await h.prefs.setString('llmModel', 'studio');
      await h.prefs.setString('llmBaseUrl', 'https://example.invalid/v1');
      await h.deps.secretStore.writeApiKey('fixture');
      tester.view.physicalSize = const Size(1360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(h.deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: h.prefs,
              initialSecretStore: h.deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        container.dispose();
        await tester.pump(const Duration(milliseconds: 50));
        await h.deps.database.close();
      });
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const DejavuApp(enableWindowControls: false),
        ),
      );
      await tester.pumpAndSettle();
      const target = AiImageTarget(
        threadId: '3479812',
        postId: '75010001',
        floor: 1,
        imageIndex: 2,
        image: ImageBlock(url: 'https://example.org/coffee.jpg'),
        ref: '#1·2',
      );
      final intent = container.read(aiStudioLaunchIntentProvider.notifier);
      intent.set(AiStudioLaunchIntent.forImage(target));
      container
          .read(selectedThreadProvider.notifier)
          .select(
            const ThreadSelection(
              threadId: '3479812',
              locator: ContainingPost('75010001'),
              openAiOnEnter: true,
            ),
          );
      await tester.pumpAndSettle();
      expect(find.text('✦ 聚焦 #1 楼 · 图 2'), findsOneWidget);
      expect(container.read(aiStudioLaunchIntentProvider), isNull);
      intent.set(
        const AiStudioLaunchIntent(
          threadId: '3479812',
          startInQa: true,
          focusedPostId: '75010001',
          focusedFloor: 1,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('✦ 聚焦 #1 楼 · 图 2'), findsNothing);
      expect(find.text('聚焦 #1 楼'), findsWidgets);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'Reader in-thread find highlights matching spans in PostContentView and 800px desktop titlebar adapts without overflow',
    (tester) async {
      final h = await createHarness();
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(h.deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: h.prefs,
              initialSecretStore: MemorySecretStore(),
            ),
          ),
        ],
      );
      addTearDown(h.deps.database.close);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        container.dispose();
        await tester.pump(const Duration(milliseconds: 50));
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const DejavuApp(
            initialLocation: '/',
            enableWindowControls: false,
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        find.byKey(const Key('desktop_titlebar_search_pill')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('desktop_titlebar_command_pill')),
        findsOneWidget,
      );

      // Select thread and run Ctrl+F in-thread search; verify highlighted TextSpan is rendered.
      container
          .read(selectedThreadProvider.notifier)
          .select(
            const ThreadSelection(
              threadId: '3479812',
              locator: PageNumber(1),
              initialTitle: '家里换了半自动意式咖啡机三个月真实体验',
            ),
          );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 250));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.enterText(
        find.byKey(const Key('reader_find_input')),
        'HomeKit',
      );
      await tester.pump(const Duration(milliseconds: 120));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();

      // Verify PostContentView renders a highlighted TextSpan for 'HomeKit' with accentPrimary fill.
      final richTexts = tester
          .widgetList<Text>(find.byType(Text))
          .where((t) => t.textSpan != null);
      var foundHighlightedSpan = false;
      for (final rt in richTexts) {
        rt.textSpan!.visitChildren((span) {
          if (span is RuledTextSpan &&
              span.text == 'HomeKit' &&
              span.rule.wash != null) {
            foundHighlightedSpan = true;
          }
          return true;
        });
      }
      expect(foundHighlightedSpan, isTrue);
      await tester.pump(const Duration(milliseconds: 800));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'AI search cites T1 by floor alone and opens the cached fourth post',
    (tester) async {
      final h = await createHarness();
      final db = h.deps.database;
      addTearDown(db.close);
      // Sparse cache: floor 4 is the second row, not position 4 or PID 4.
      final op = await db.select(db.postCacheTable).getSingle();
      await db
          .into(db.postCacheTable)
          .insert(
            op.copyWith(
              postId: '95000342',
              plainText: '第四楼的独立证据',
              floor: const Value(4),
              sortKey: 400,
            ),
          );
      const session = LivingArtifact(
        siteId: '4d4y',
        id: 'qa:floor',
        kind: LivingArtifactKind.adHocQa,
        title: '磨豆机',
        createdAtMs: 1,
        updatedAtMs: 1,
        payload: LivingArtifactPayload(
          sources: [
            ArtifactSourceEntry(
              key: 'T1',
              title: '磨豆机讨论',
              excerpt: '首楼的主题摘录不能代替回复',
              origin: ArtifactSourceOrigin.agentDiscovered,
              threadId: '3479812',
              boardId: '2',
              postId: '75010001',
            ),
            ArtifactSourceEntry(
              key: 'T2',
              title: '其他主题',
              origin: ArtifactSourceOrigin.agentDiscovered,
              threadId: '999',
              boardId: '2',
            ),
          ],
        ),
        qaTurns: [
          ArtifactQaTurn(
            id: 'a',
            question: '怎么选？',
            answerMd: '实测见 [T1#4]，补充见 [T1#54楼]。',
            isGlobalAsk: true,
          ),
        ],
      );
      final controller = TextEditingController();
      final focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      ThreadSelection? opened;
      EditorialCitationData? docked;
      var drawer = false;
      var dismissed = false;
      await tester.binding.setSurfaceSize(const Size(1024, 768));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(h.deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: h.prefs,
                initialSecretStore: h.deps.secretStore,
              ),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, update) => AiSearchTrackView(
                  draftController: controller,
                  draftFocus: focus,
                  activeSession: session,
                  history: const [session],
                  includeRemote: false,
                  isDialog: true,
                  onToggleIncludeRemote: (_) {},
                  onSelectHistorySession: (_) {},
                  onDeleteHistorySession: (_) {},
                  onClearHistory: () {},
                  onNewSession: () {},
                  onOpenThread: (s) => opened = s,
                  onDismissSurface: () => dismissed = true,
                  dockedCitation: docked,
                  onUpdateDockedCitation: (c) => update(() => docked = c),
                  sourcesDrawerOpen: drawer,
                  onToggleSourcesDrawer: (show) => update(() => drawer = show),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('¶ T1#4'));
      await tester.pumpAndSettle();
      expect(opened, isNull);
      expect(docked?.key, 'T1#4');
      expect(find.text('第四楼的独立证据'), findsOneWidget);
      expect(find.text('首楼的主题摘录不能代替回复'), findsNothing);
      expect(docked?.title, '磨豆机讨论');
      await tester.tap(find.byKey(const Key('ai_search_sources_btn')));
      await tester.pumpAndSettle();
      final sources = tester.widget<IntelligenceSourcesDrawer>(
        find.byType(IntelligenceSourcesDrawer),
      );
      expect(sources.citedKeys, {'T1'});
      expect(sources.focusedSourceKey, 'T1');
      expect(find.byKey(const Key('source_card_T1')), findsOneWidget);
      expect(find.byKey(const Key('source_card_T2')), findsNothing);
      await tester.tap(find.byKey(const Key('ai_search_sources_btn')));
      await tester.pumpAndSettle();
      await tester.binding.setSurfaceSize(const Size(320, 760));
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      await tester.tap(find.text('前往 #4 楼 →'));
      await tester.pumpAndSettle();
      expect(dismissed, isTrue);
      expect(opened?.threadId, '3479812');
      expect(opened?.locator, const ContainingPost('95000342'));
      expect(opened?.spotlightOnEnter, isTrue);
      expect(opened?.spotlightIsAi, isTrue);

      // The second page was evicted. A floor hint must beat the saved OP cursor.
      opened = null;
      h.adapter.secondPage = ThreadPage(
        threadId: '3479812',
        title: '磨豆机讨论',
        boardId: '2',
        page: 2,
        totalPages: 3,
        posts: [
          Post(
            id: '95000999',
            sortKey: 5400,
            floor: 54,
            authorId: '101',
            authorName: 'test',
            postedAt: DateTime.utc(2026, 12, 10),
            content: Content([
              TextBlock([const TextRun('补充')]),
            ]),
            rawHtml: '<p>补充</p>',
            contentHash: 'h54',
          ),
        ],
      );
      await tester.tap(find.text('¶ T1#54'));
      await tester.pumpAndSettle();
      expect(find.text('第四楼的独立证据'), findsNothing);
      expect(find.text('首楼的主题摘录不能代替回复'), findsNothing);
      await tester.tap(find.text('前往 #54 楼 →'));
      await tester.pumpAndSettle();
      expect(find.text('定位楼层'), findsOneWidget);
      await tester.tap(find.byKey(const Key('thread_peek_enter_full_btn')));
      await tester.pumpAndSettle();
      expect(opened?.threadId, '3479812');
      expect(opened?.locator, const ContainingPost('95000999'));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  for (final type in ForumSearchType.values) {
    for (final days in [0, 7]) {
      testWidgets(
        '${type.name} handoff preserves the keyword, mode and window ($days days)',
        (tester) async {
          final compact = type == ForumSearchType.title;
          if (compact) {
            await tester.binding.setSurfaceSize(const Size(360, 720));
            addTearDown(() => tester.binding.setSurfaceSize(null));
          }
          final h = await createHarness();
          addTearDown(h.deps.database.close);
          final container = ProviderContainer(
            overrides: [
              appDependenciesProvider.overrideWithValue(h.deps),
              appSettingsProvider.overrideWith(
                () => AppSettingsController(
                  prefs: h.prefs,
                  initialSecretStore: h.deps.secretStore,
                ),
              ),
            ],
          );
          addTearDown(() async {
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump(const Duration(milliseconds: 50));
            container.dispose();
            await tester.pump(const Duration(milliseconds: 50));
          });
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: DejavuThemeFactory.materialTheme(
                  DejavuThemeTokens.xuanPaper,
                ),
                home: Scaffold(
                  body: UnifiedSearchSurface(
                    onOpenThread: (_) {},
                    isDialog: !compact,
                    launchArgs: UnifiedSearchLaunchArgs(
                      initialQuery: '咖啡机',
                      initialTrack: UnifiedSearchTrack.remote,
                      initialRemoteType: type,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          if (days > 0) {
            await tester.tap(find.byKey(const Key('remote_filters_toggle')));
            await tester.pumpAndSettle();
            final choice = find.byKey(Key('remote_filter_days_$days'));
            await tester.tap(choice);
            await tester.pumpAndSettle();
            Navigator.of(tester.element(choice)).pop();
            await tester.pumpAndSettle();
            expect(h.adapter.lastQuery?.days, days);
          }
          // The fixture's title hit is outside the selected board. Exercise
          // both the empty-state action and the fulltext result footer.
          final handoff = find.byKey(
            type == ForumSearchType.title
                ? const Key('unified_remote_empty_to_ai_btn')
                : const Key('unified_remote_tail_to_ai_btn'),
          );
          if (type == ForumSearchType.title && days > 0) {
            expect(find.text('近 $days 天内未找到含「咖啡机」的标题'), findsOneWidget);
          }
          await tester.ensureVisible(handoff);
          await tester.tap(handoff);
          await tester.pumpAndSettle();
          // Without a configured model the exact request stays in the composer.
          final track = tester.widget<AiSearchTrackView>(
            find.byType(AiSearchTrackView),
          );
          expect(track.includeRemote, isTrue);
          expect(
            track.draftController.text,
            contains(type == ForumSearchType.title ? '按标题' : '全文'),
          );
          expect(
            track.draftController.text,
            days == 0 ? isNot(contains('只查近')) : contains('只查近 $days 天'),
          );
          expect(track.draftController.text, contains('「咖啡机」'));
          expect(track.draftController.text, contains('原楼'));
        },
      );
    }
  }

  testWidgets(
    'Micro-plan A3 AI Search middle track: 3-track order, Tab cycle, zero double-input, default local-only persisted checkbox, one-tap remote upgrade, source rail + DockedEvidenceBar, adHocQa history, bridges, 320dp+1.5x & 3 themes',
    (tester) async {
      final h = await createHarness();
      await h.prefs.setString('llmModel', 'gpt-test');
      await h.prefs.setString('llmBaseUrl', 'https://example.invalid/v1');
      await h.deps.secretStore.writeApiKey('sk-test');

      // Seed an existing adHocQa history session with citations & followups.
      final livingStore = DriftLivingArtifactStore(h.deps.database);
      final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      await livingStore.save(
        LivingArtifact(
          siteId: '4d4y',
          id: 'qa:hist_1',
          kind: LivingArtifactKind.adHocQa,
          title: '历史搜索 · 磨豆机对比',
          brief: '磨豆机对比',
          watermarkMs: nowMs - 2000,
          payload: LivingArtifactPayload(
            summaryMd: '本地缓存显示磨豆机优先选 64mm 平刀 [T1]。',
            sources: <ArtifactSourceEntry>[
              const ArtifactSourceEntry(
                key: 'T1',
                origin: ArtifactSourceOrigin.agentDiscovered,
                title: '家里换了半自动意式咖啡机三个月真实体验',
                excerpt: '预算大头一定要给磨豆机。',
                threadId: '3479812',
                boardId: '2',
              ),
              for (var i = 2; i <= 15; i++)
                ArtifactSourceEntry(
                  key: 'T$i',
                  origin: ArtifactSourceOrigin.agentDiscovered,
                  title: '检索扫描帖子 #$i',
                  excerpt: '自动扫描上下文 #$i',
                  threadId: '4000$i',
                  boardId: '2',
                ),
            ],
            suggestedFollowups: <String>['64mm 和 83mm 差距大吗？'],
          ),
          qaTurns: <ArtifactQaTurn>[
            ArtifactQaTurn(
              id: 'turn_hist_1',
              question: '磨豆机怎么选？',
              answerMd: '本地缓存显示磨豆机优先选 64mm 平刀 [T1]。',
              elapsedMs: 420,
              createdAtMs: nowMs - 2000,
              isGlobalAsk: false,
            ),
          ],
          createdAtMs: nowMs - 2000,
          updatedAtMs: nowMs - 2000,
        ),
      );

      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(h.deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: h.prefs,
              initialSecretStore: h.deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(h.deps.database.close);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        container.dispose();
        await tester.pump(const Duration(milliseconds: 50));
      });

      var llmCalls = 0;
      LlmProvider buildStubProvider(AppSettings _) => _StubSearchLlmProvider(
        onRespond: () {
          llmCalls++;
          return 'AI 搜索核验回答 #$llmCalls：预算优先给磨豆机 [T1]\n$followupMarker\n- 有无静音型号？';
        },
      );

      await tester.binding.setSurfaceSize(const Size(1280, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: UnifiedSearchSurface(
                isDialog: true,
                onOpenThread: (_) {},
                providerBuilder: buildStubProvider,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Strict track order: 本地即时 (left) | AI 搜索 (center) | 4D4Y 论坛 (right)
      final localDx = tester
          .getCenter(find.byKey(const Key('unified_track_local')))
          .dx;
      final aiDx = tester
          .getCenter(find.byKey(const Key('unified_track_ai')))
          .dx;
      final remoteDx = tester
          .getCenter(find.byKey(const Key('unified_track_remote')))
          .dx;
      expect(localDx, lessThan(aiDx));
      expect(aiDx, lessThan(remoteDx));
      expect(find.byKey(const Key('unified_search_input')), findsOneWidget);
      expect(find.byKey(const Key('ai_search_composer_input')), findsNothing);

      // Enter query in Local -> Tab switches local -> ai, carries query into bottom dock,
      // and eliminates top search box (zero double-input).
      await tester.enterText(
        find.byKey(const Key('unified_search_input')),
        '咖啡机',
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('unified_search_ai_header')), findsOneWidget);
      expect(find.byKey(const Key('unified_search_input')), findsNothing);
      expect(find.byKey(const Key('ai_search_composer_input')), findsOneWidget);
      expect(
        tester
            .widget<TextField>(
              find.byKey(const Key('ai_search_composer_input')),
            )
            .controller!
            .text,
        '咖啡机',
      );
      // No independent web-search toggle anywhere on AI Search surface.
      expect(find.text('联网开关'), findsNothing);
      // Checkbox defaults to unchecked (false) and persists when toggled.
      expect(
        container.read(appSettingsProvider).aiSearchIncludeRemote,
        isFalse,
      );
      await tester.tap(find.byKey(const Key('ai_search_remote_checkbox')));
      await tester.pumpAndSettle();
      expect(container.read(appSettingsProvider).aiSearchIncludeRemote, isTrue);
      expect(h.prefs.getBool('aiSearchIncludeRemote'), isTrue);
      // Toggle back to local-only before testing local-only answer upgrade.
      await tester.tap(find.byKey(const Key('ai_search_remote_checkbox')));
      await tester.pumpAndSettle();
      expect(
        container.read(appSettingsProvider).aiSearchIncludeRemote,
        isFalse,
      );

      // Tab cycles ai -> remote -> local cleanly.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('unified_search_input')), findsOneWidget);
      expect(find.byKey(const Key('remote_mode_toggle')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('local_scope_all')), findsOneWidget);

      // 2. Local handoff dual-action card has both [搜论坛] and [✦ AI 查证].
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pumpAndSettle();
      final aiBridgeBtn = find.byKey(
        const Key('unified_search_handoff_ai_btn'),
      );
      await tester.scrollUntilVisible(
        aiBridgeBtn,
        250,
        scrollable: find.byType(Scrollable).last,
      );
      expect(aiBridgeBtn, findsOneWidget);
      expect(
        find.byKey(const Key('unified_search_handoff_remote_btn')),
        findsOneWidget,
      );

      // Switch to AI tab and open History popover -> load seeded adHocQa session.
      await tester.tap(find.byKey(const Key('unified_track_ai')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai_search_history_btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('ai_search_history_popover')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const Key('ai_search_history_item_qa:hist_1')),
      );
      await tester.pumpAndSettle();
      // Horizontal source rail is replaced by Sources (N) drawer button!
      expect(find.byKey(const Key('ai_search_source_rail')), findsNothing);
      expect(find.byKey(const Key('ai_search_sources_btn')), findsOneWidget);
      expect(find.text('来源 (15)'), findsOneWidget);
      expect(
        find.byKey(const Key('ai_search_local_upgrade_banner')),
        findsOneWidget,
      );

      // Tap Sources (15) -> opens right-side Sources Drawer splitting cited (T1) vs uncited (14) + filter!
      await tester.tap(find.byKey(const Key('ai_search_sources_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai_search_sources_drawer')), findsOneWidget);
      expect(find.textContaining('正文已引用'), findsOneWidget);
      expect(
        find.byKey(const Key('sources_drawer_toggle_uncited_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('sources_drawer_filter_input')),
        findsOneWidget,
      );

      // Tap T1 card in drawer -> opens DockedEvidenceBar; Esc peels Sources Drawer FIRST, then DockedEvidenceBar!
      await tester.tap(find.byKey(const Key('source_card_T1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('docked_evidence_bar')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai_search_sources_drawer')), findsNothing);
      expect(find.byKey(const Key('docked_evidence_bar')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('docked_evidence_bar')), findsNothing);
      // One-tap "勾选全站补充查证 →" upgrades checkbox to true and re-runs!
      final upgradeBtn = find.byKey(const Key('ai_search_upgrade_remote_btn'));
      await tester.ensureVisible(upgradeBtn);
      await tester.tap(upgradeBtn);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 140)),
      );
      await tester.pumpAndSettle();
      expect(container.read(appSettingsProvider).aiSearchIncludeRemote, isTrue);
      expect(llmCalls, greaterThanOrEqualTo(1));
      expect(
        container
            .read(aiTaskOrchestratorProvider)
            .taskById(AiTaskOrchestrator.globalQaKey)
            ?.isCompleted,
        isTrue,
      );

      // 3. Dual-platform layout verification:
      //    - Desktop dialog (740px) has History button aligned right and single New Search button in header (no duplicate in subbar).
      expect(find.byKey(const Key('ai_search_subbar_new_btn')), findsNothing);
      expect(find.byKey(const Key('ai_search_header_new_btn')), findsOneWidget);
      final histBtnRect = tester.getRect(
        find.byKey(const Key('ai_search_history_btn')),
      );
      final subbarRect = tester.getRect(
        find.byKey(const Key('ai_search_subbar')),
      );
      expect(histBtnRect.right, greaterThan(subbarRect.right - 24));

      //    - Esc inside full DejavuKeyboardShortcutsLayer peels Sources Drawer -> DockedEvidenceBar BEFORE dismissing UnifiedSearchSurface modal!
      await tester.tap(find.byKey(const Key('ai_search_sources_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai_search_sources_drawer')), findsOneWidget);
      await tester.tap(find.byKey(const Key('source_card_T1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('docked_evidence_bar')), findsOneWidget);
      expect(
        container
            .read(unifiedSearchKeyboardHandleProvider)
            .handleEscape
            ?.call(),
        isTrue,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai_search_sources_drawer')), findsNothing);
      expect(find.byKey(const Key('docked_evidence_bar')), findsOneWidget);
      expect(
        container
            .read(unifiedSearchKeyboardHandleProvider)
            .handleEscape
            ?.call(),
        isTrue,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('docked_evidence_bar')), findsNothing);
      expect(
        container
            .read(unifiedSearchKeyboardHandleProvider)
            .handleEscape
            ?.call(),
        isFalse,
      );
      //    - 320dp + 1.5x text scale (Mobile) & 900dp (Medium) zero-overflow across all 3 traditional themes on AI Search track.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      for (final viewport in const <({Size size, double scale, bool dialog})>[
        (size: Size(320, 640), scale: 1.5, dialog: false),
        (size: Size(900, 760), scale: 1.0, dialog: true),
      ]) {
        await tester.binding.setSurfaceSize(viewport.size);
        for (final themeTokens in DejavuThemeTokens.builtInThemes) {
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: DejavuThemeFactory.materialTheme(themeTokens),
                home: MediaQuery(
                  data: MediaQueryData(
                    size: viewport.size,
                    textScaler: TextScaler.linear(viewport.scale),
                  ),
                  child: Scaffold(
                    body: UnifiedSearchSurface(
                      isDialog: viewport.dialog,
                      launchArgs: const UnifiedSearchLaunchArgs(
                        initialTrack: UnifiedSearchTrack.ai,
                        initialAiArtifactId: 'qa:hist_1',
                      ),
                      onOpenThread: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    },
  );

  testWidgets(
    'Mobile full-screen search keeps search route on stack so Back from opened thread returns to search with query & results preserved',
    (tester) async {
      final h = await createHarness();
      tester.view.physicalSize = const Size(412, 840);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(h.deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: h.prefs,
              initialSecretStore: MemorySecretStore(),
            ),
          ),
        ],
      );
      addTearDown(h.deps.database.close);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        container.dispose();
        await tester.pump(const Duration(milliseconds: 50));
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const DejavuApp(
            initialLocation: '/',
            enableWindowControls: false,
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 200));

      // Open mobile full-screen search via top-bar search button.
      container.read(globalSearchLauncherProvider).openSearch?.call();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('unified_search_input')), findsOneWidget);

      // Search locally and verify Enter does NOT jump directly to a thread.
      await tester.enterText(
        find.byKey(const Key('unified_search_input')),
        '咖啡机',
      );
      await tester.pump(const Duration(milliseconds: 120));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();
      expect(find.byKey(const Key('search_hit_post_75010001')), findsOneWidget);

      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump(const Duration(milliseconds: 200));
      // Still on search page, not navigated to thread.
      expect(find.byKey(const Key('unified_search_input')), findsOneWidget);
      expect(find.byKey(const Key('search_hit_post_75010001')), findsOneWidget);

      // Tap a local hit -> opens ThreadReaderPane.
      await tester.tap(find.byKey(const Key('search_hit_post_75010001')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const Key('unified_search_input')), findsNothing);
      expect(find.byTooltip('返回'), findsOneWidget);

      // Tap Back in reader -> returns to search page with query & hits intact.
      await tester.tap(find.byTooltip('返回'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const Key('unified_search_input')), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('unified_search_input')))
            .controller!
            .text,
        '咖啡机',
      );
      expect(find.byKey(const Key('search_hit_post_75010001')), findsOneWidget);

      // Also verify remote search -> tap thread -> Back returns to remote search results.
      await tester.tap(find.byKey(const Key('search_scope_board_all')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('unified_track_remote')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();
      expect(find.byKey(const Key('remote_thread_3478904')), findsOneWidget);
      await tester.tap(find.byKey(const Key('remote_thread_3478904')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const Key('remote_thread_3478904')), findsNothing);
      await tester.tap(find.byTooltip('返回'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const Key('remote_thread_3478904')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
    },
  );

  testWidgets(
    'Desktop search modal: Enter in search box does not jump, ArrowDown selects hit then Enter opens and dismisses modal',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final h = await createHarness();
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(h.deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: h.prefs,
              initialSecretStore: MemorySecretStore(),
            ),
          ),
        ],
      );
      addTearDown(h.deps.database.close);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        container.dispose();
        await tester.pump(const Duration(milliseconds: 50));
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const DejavuApp(
            initialLocation: '/',
            enableWindowControls: false,
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 200));

      // Open desktop Unified Search modal via `/`.
      await tester.sendKeyEvent(LogicalKeyboardKey.slash);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const Key('unified_search_input')), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('unified_search_input')),
        '咖啡机',
      );
      await tester.pump(const Duration(milliseconds: 120));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();
      expect(find.byKey(const Key('search_hit_post_75010001')), findsOneWidget);

      // Enter in the search box does NOT jump directly; modal stays open.
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();
      expect(find.byKey(const Key('unified_search_input')), findsOneWidget);
      expect(container.read(selectedThreadProvider), isNull);
      expect(find.text('立即检索'), findsOneWidget);

      // ArrowDown explicitly selects first hit and updates hint to 打开选中; Enter then opens it and closes modal.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(find.text('打开选中'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('unified_search_input')), findsNothing);
      expect(container.read(selectedThreadProvider)?.threadId, '3479812');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
    },
  );
}

final class _StubSearchLlmProvider implements LlmProvider {
  _StubSearchLlmProvider({required this.onRespond});

  final String Function() onRespond;

  @override
  String get id => 'stub-search-llm';

  @override
  Future<LlmResponse> chat(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async => LlmResponse(
    text: onRespond(),
    usage: const LlmUsage(promptTokens: 30, completionTokens: 20),
  );

  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async* {
    yield LlmChunk(
      text: onRespond(),
      usage: const LlmUsage(promptTokens: 30, completionTokens: 20),
      finishReason: 'stop',
    );
  }

  @override
  Future<List<String>> listModels({LlmCancelToken? cancelToken}) async =>
      const <String>['gpt-test'];

  @override
  Future<Duration> testConnection({LlmCancelToken? cancelToken}) async =>
      Duration.zero;

  @override
  void close() {}
}
