import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:ai_core/ai_core.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/board_visibility_sheet.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/forum_image_store.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _DecouplingWalkthroughAdapter
    implements ForumAdapter, ForumLinkResolver, SearchForumAdapter {
  _DecouplingWalkthroughAdapter() {
    final now = DateTime.now().toUtc();
    _threadsByBoard = <String, List<ThreadSummary>>{
      '2': <ThreadSummary>[
        ThreadSummary(
          id: '3481001',
          boardId: '2',
          title: '静音 NAS 机箱实测：风道优化与硬盘共振排查笔记',
          authorName: 'alice_lab',
          authorId: '10',
          createdDate: DateTime.utc(now.year, now.month, now.day),
          replyCount: 34,
          viewCount: 1840,
          lastPostAt: now.subtract(const Duration(minutes: 12)),
          lastPosterName: 'bob_hw',
        ),
        ThreadSummary(
          id: '3481002',
          boardId: '2',
          title: '2026 年家用软路由低功耗实测对比（含闲置功耗表）',
          authorName: 'net_geek',
          authorId: '11',
          createdDate: DateTime.utc(now.year, now.month, now.day),
          replyCount: 19,
          viewCount: 920,
          lastPostAt: now.subtract(const Duration(hours: 1)),
          lastPosterName: 'carol',
        ),
      ],
      '6': <ThreadSummary>[
        ThreadSummary(
          id: '3486001',
          boardId: '6',
          title: '[出] 索尼 A7C2 银黑机身 99 新箱说全 11800 包邮',
          authorName: 'lens_trader',
          authorId: '20',
          createdDate: DateTime.utc(now.year, now.month, now.day),
          replyCount: 12,
          viewCount: 640,
          lastPostAt: now.subtract(const Duration(minutes: 25)),
          lastPosterName: 'buyer_k',
        ),
        ThreadSummary(
          id: '3486002',
          boardId: '6',
          title: '[出] 静音 NAS 铝制机箱 4 盘位 380 包顺丰',
          authorName: 'box_seller',
          authorId: '21',
          createdDate: DateTime.utc(now.year, now.month, now.day),
          replyCount: 6,
          viewCount: 310,
          lastPostAt: now.subtract(const Duration(hours: 2)),
          lastPosterName: 'buyer_m',
        ),
      ],
    };

    _pages = <String, ThreadPage>{
      '3481001': ThreadPage(
        threadId: '3481001',
        boardId: '2',
        title: '静音 NAS 机箱实测：风道优化与硬盘共振排查笔记',
        page: 1,
        totalPages: 1,
        posts: <Post>[
          Post(
            id: '7601001',
            sortKey: 1,
            floor: 1,
            authorName: 'alice_lab',
            authorId: '10',
            postedAt: now.subtract(const Duration(hours: 3)),
            rawHtml: '<p>OP</p>',
            contentHash: 'h_d1',
            content: Content(<Block>[
              TextBlock(const <Inline>[
                TextRun('换了硅胶防震垫和低速猫头鹰风扇后，4 块企业盘待机噪音从 39dB 降到 31dB。'),
              ]),
              TextBlock(const <Inline>[TextRun('顺便看到交易区有人出同款静音机箱可以参考成色：')]),
              TextBlock(const <Inline>[
                TextRun(
                  'https://www.4d4y.com/forum/viewthread.php?tid=3486002',
                  href: 'https://www.4d4y.com/forum/viewthread.php?tid=3486002',
                ),
              ]),
            ]),
          ),
        ],
      ),
      '3486002': ThreadPage(
        threadId: '3486002',
        boardId: '6',
        title: '[出] 静音 NAS 铝制机箱 4 盘位 380 包顺丰',
        page: 1,
        totalPages: 1,
        posts: <Post>[
          Post(
            id: '7606002',
            sortKey: 1,
            floor: 1,
            authorName: 'box_seller',
            authorId: '21',
            postedAt: now.subtract(const Duration(hours: 2)),
            rawHtml: '<p>sell</p>',
            contentHash: 'h_bs2',
            content: Content(<Block>[
              TextBlock(const <Inline>[
                TextRun('全铝 4 盘位热插拔机箱，成色 95 新，附原装电源线与螺丝，380 元包邮顺丰。'),
              ]),
            ]),
          ),
        ],
      ),
    };
  }

  late final Map<String, List<ThreadSummary>> _threadsByBoard;
  late final Map<String, ThreadPage> _pages;
  final List<String> fetchedBoards = <String>[];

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
  Future<Session?> restoreSession() async => Session(
    siteId: '4d4y',
    userId: '10',
    username: 'alice_lab',
    restoredAt: DateTime.now().toUtc(),
  );
  @override
  Future<Session> login(LoginRequest request) async =>
      (await restoreSession())!;
  @override
  Future<void> logout() async {}
  @override
  Future<List<Board>> fetchBoards() async => const <Board>[
    Board(id: '2', name: 'Discovery'),
    Board(id: '59', name: 'Geek Talks', parentId: '2'),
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
    fetchedBoards.add(boardId);
    final items = _threadsByBoard[boardId] ?? const <ThreadSummary>[];
    return ThreadListPage(
      boardId: boardId,
      page: page,
      totalPages: 1,
      threads: items,
      subforums: boardId == '2'
          ? const <Board>[Board(id: '59', name: 'Geek Talks', parentId: '2')]
          : const <Board>[],
    );
  }

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    return _pages[threadId] ??
        ThreadPage(
          threadId: threadId,
          boardId: '2',
          title: '主题 #$threadId',
          page: 1,
          totalPages: 1,
          posts: const <Post>[],
        );
  }

  @override
  Future<ForumSearchPage> searchThreads(
    ForumSearchQuery query, {
    ForumCancellation? cancellation,
  }) async {
    final all = <ThreadSummary>[
      ...(_threadsByBoard['2'] ?? const <ThreadSummary>[]),
      ...(_threadsByBoard['6'] ?? const <ThreadSummary>[]),
    ];
    final items = all.where((t) {
      if (query.boardId != null && query.boardId!.isNotEmpty) {
        if (t.boardId != query.boardId) return false;
      }
      return t.title.contains(query.keyword);
    }).toList();
    return ForumSearchPage(
      items: items,
      searchType: query.searchType,
      totalCount: items.length,
    );
  }

  @override
  Future<({String threadId, int? page})?> resolvePostLocation(
    String postId, {
    ForumCancellation? cancellation,
  }) async => null;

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

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Dual-platform Plan C Board Decoupling Full Walkthrough', (
    tester,
  ) async {
    final captureKey = GlobalKey();
    final isAndroid = Platform.isAndroid;
    final outDir = Directory(
      isAndroid
          ? '/sdcard/Download/dejavu_board_decoupling_wt'
          : '/tmp/dejavu_board_decoupling_linux',
    );
    try {
      if (!outDir.existsSync()) outDir.createSync(recursive: true);
    } catch (_) {}

    Future<void> settle([int ms = 350]) async {
      await tester.pump();
      await tester.pump(Duration(milliseconds: ms));
      await tester.pump();
    }

    Future<void> snap(String name) async {
      await settle(250);
      if (isAndroid) {
        debugPrint('DECOUPLING_WT_CHECKPOINT:$name');
        await Future<void>.delayed(const Duration(milliseconds: 900));
        return;
      }
      try {
        final ro = captureKey.currentContext?.findRenderObject();
        if (ro is RenderRepaintBoundary) {
          final img = await ro.toImage(pixelRatio: 1.0);
          final data = await img.toByteData(format: ui.ImageByteFormat.png);
          img.dispose();
          if (data != null) {
            final f = File('${outDir.path}/$name.png');
            await f.writeAsBytes(data.buffer.asUint8List());
            debugPrint('DECOUPLING_WT_SAVED:${f.path}');
          }
        }
      } catch (e) {
        debugPrint('DECOUPLING_WT_SNAP_ERR:$name:$e');
      }
    }

    SharedPreferences.setMockInitialValues(<String, Object>{
      'themePreference': 'xuanPaper',
      'resumeReadingPosition': true,
      'tradeExtensionEnabled': true,
    });
    final prefs = await SharedPreferences.getInstance();
    final tmp = Directory.systemTemp.createTempSync('dejavu_decouple_wt_');
    final db = DejavuDatabase(NativeDatabase.memory());
    final adapter = _DecouplingWalkthroughAdapter();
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
    final network = NetworkPolicyMonitor(
      check: () async => const <ConnectivityResult>[ConnectivityResult.wifi],
      changes: const Stream<List<ConnectivityResult>>.empty(),
    )..start();
    await network.refresh();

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
      imageStore: ForumImageStore(
        tmp,
        forumBase: Uri.parse('https://www.4d4y.com/forum/'),
      ),
      networkPolicy: network,
      prefs: prefs,
      secretStore: MemorySecretStore(),
      supportDirPath: tmp.path,
    );

    // Seed local thread_meta for both boards & per-board daily catchup artifacts
    final now = DateTime.now();
    final todayKey = localDateKey(now);
    final nowMs = now.toUtc().millisecondsSinceEpoch;
    final edMs = nowMs - 1800000;
    await db
        .into(db.threadMetaTable)
        .insertOnConflictUpdate(
          ThreadMetaTableCompanion.insert(
            siteId: '4d4y',
            threadId: '3481001',
            boardId: '2',
            title: '静音 NAS 机箱实测：风道优化与硬盘共振排查笔记',
            authorName: 'alice_lab',
            authorId: '10',
            createdDateMs: nowMs - 7200000,
            replyCount: const Value<int>(34),
            viewCount: const Value<int>(1840),
            lastPostAtMs: nowMs - 600000,
            lastPosterName: 'bob_hw',
            fetchedAtMs: nowMs,
          ),
        );
    await db
        .into(db.threadMetaTable)
        .insertOnConflictUpdate(
          ThreadMetaTableCompanion.insert(
            siteId: '4d4y',
            threadId: '3486002',
            boardId: '6',
            title: '[出] 静音 NAS 铝制机箱 4 盘位 380 包顺丰',
            authorName: 'box_seller',
            authorId: '21',
            createdDateMs: nowMs - 7200000,
            replyCount: const Value<int>(6),
            viewCount: const Value<int>(310),
            lastPostAtMs: nowMs - 1200000,
            lastPosterName: 'buyer_m',
            fetchedAtMs: nowMs,
          ),
        );
    await repo.refreshThreadPage('3481001', const PageNumber(1));
    await repo.refreshThreadPage('3486002', const PageNumber(1));

    final livingStore = DriftLivingArtifactStore(db);
    await livingStore.save(
      LivingArtifact(
        siteId: '4d4y',
        id: LivingArtifact.dailyId(todayKey, boardId: '2'),
        kind: LivingArtifactKind.daily,
        dateKey: todayKey,
        title: '$todayKey Discovery 日报',
        boardScope: BoardScope.only(const <String>['2']),
        watermarkMs: edMs,
        payload: LivingArtifactPayload(
          catchup: DailyCatchupPayload(
            seenUpToMs: edMs,
            editions: <CatchupEdition>[
              CatchupEdition(
                id: 'ed_d_1',
                fromMs: edMs - 3600000,
                toMs: edMs,
                createdAtMs: edMs,
                kind: 'cards',
                candidateCount: 5,
                syncedBoardIds: const <String>['2'],
                cards: const <CatchupCard>[
                  CatchupCard(
                    id: '3481001:1-10',
                    threadId: '3481001',
                    boardId: '2',
                    title: '静音 NAS 机箱实测：风道优化与硬盘共振排查笔记',
                    fromFloor: 1,
                    toFloor: 10,
                    windowReplies: 9,
                    status: 'ok',
                    verdict: 'substantive',
                    gist: 'Discovery 专属追平：硅胶防震垫与低速猫扇实测降低 8dB 噪音。',
                    jumpToFloor: 1,
                  ),
                ],
              ),
            ],
          ),
        ),
        createdAtMs: edMs,
        updatedAtMs: edMs,
      ),
    );
    await livingStore.save(
      LivingArtifact(
        siteId: '4d4y',
        id: LivingArtifact.dailyId(todayKey, boardId: '6'),
        kind: LivingArtifactKind.daily,
        dateKey: todayKey,
        title: '$todayKey Buy & Sell 日报',
        boardScope: BoardScope.only(const <String>['6']),
        watermarkMs: edMs,
        payload: LivingArtifactPayload(
          catchup: DailyCatchupPayload(
            seenUpToMs: 0, // unseen dot on Buy & Sell tab!
            editions: <CatchupEdition>[
              CatchupEdition(
                id: 'ed_bs_1',
                fromMs: edMs - 3600000,
                toMs: edMs,
                createdAtMs: edMs,
                kind: 'cards',
                candidateCount: 3,
                syncedBoardIds: const <String>['6'],
                cards: const <CatchupCard>[
                  CatchupCard(
                    id: '3486001:1-6',
                    threadId: '3486001',
                    boardId: '6',
                    title: '[出] 索尼 A7C2 银黑机身 99 新箱说全 11800 包邮',
                    fromFloor: 1,
                    toFloor: 6,
                    windowReplies: 5,
                    status: 'ok',
                    verdict: 'substantive',
                    gist: 'Buy & Sell 专属行情：99 新 A7C2 实价 11800 包邮，成色透明。',
                    jumpToFloor: 1,
                  ),
                ],
              ),
            ],
          ),
        ),
        createdAtMs: edMs,
        updatedAtMs: edMs,
      ),
    );

    final container = ProviderContainer(
      overrides: [
        appDependenciesProvider.overrideWithValue(deps),
        appSettingsProvider.overrideWith(
          () => AppSettingsController(
            prefs: prefs,
            initialSecretStore: MemorySecretStore(),
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: RepaintBoundary(
          key: captureKey,
          child: const DejavuApp(enableWindowControls: false),
        ),
      ),
    );
    await settle(700);
    expect(tester.takeException(), isNull);

    // ── Step 1: Dual-board Feed masthead (BC-1 frameless direct tabs) ───────
    expect(find.text('Discovery'), findsWidgets);
    expect(find.text('Buy & Sell'), findsWidgets);
    await snap('01_feed_dual_board');

    // ── Step 2: Long-press active board title to open Board Visibility Popover/Sheet
    await tester.longPress(
      find.byKey(const ValueKey<String>('feed_board_tab_2')),
    );
    await settle(400);
    expect(find.text('版块显示与顺序'), findsWidgets);
    expect(find.byKey(const Key('board_primary_badge_2')), findsOneWidget);
    await snap('02_board_manage_open');

    // Desktop Esc safety check: popover traps single keys and Esc closes popover first
    if (!isAndroid) {
      expect(BoardVisibilityManager.hasActivePopover, isTrue);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.digit2);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.digit2);
      await settle(150);
      expect(container.read(activeParentBoardProvider), '2');

      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      await settle(300);
      expect(BoardVisibilityManager.hasActivePopover, isFalse);

      // Re-open to toggle Buy & Sell off
      await tester.longPress(
        find.byKey(const ValueKey<String>('feed_board_tab_2')),
      );
      await settle(350);
    }

    // ── Step 3: Navigate to AI Daily first in dual-board mode to verify per-board tabs!
    if (!isAndroid) {
      BoardVisibilityManager.dismissActivePopover();
    } else {
      await tester.tapAt(const Offset(20, 40));
    }
    await settle(350);

    // Switch to AI Intelligence tab (tab 1)
    container.read(activeNavTabProvider.notifier).set(1);
    await settle(500);
    expect(find.byKey(const Key('hub_board_eyebrow_tabs')), findsOneWidget);
    expect(find.byKey(const Key('hub_board_tab_2')), findsOneWidget);
    expect(find.byKey(const Key('hub_board_tab_6')), findsOneWidget);
    expect(find.textContaining('Discovery 专属追平'), findsOneWidget);
    expect(find.textContaining('Buy & Sell 专属行情'), findsNothing);
    await snap('03_daily_dual_tabs_discovery');

    // Tap Buy & Sell tab in AI Daily
    await tester.tap(find.byKey(const Key('hub_board_tab_6')));
    await settle(500);
    expect(find.textContaining('Buy & Sell 专属行情'), findsOneWidget);
    expect(find.textContaining('Discovery 专属追平'), findsNothing);
    await snap('04_daily_dual_tabs_buysell');

    // ── Step 4: Return to Feed, open Unified Search -> default inherits active board '2'
    container.read(activeNavTabProvider.notifier).set(0);
    await settle(400);
    container.read(globalSearchLauncherProvider).openSearch?.call();
    await settle(400);
    await tester.enterText(find.byKey(const Key('unified_search_input')), '机箱');
    await settle(400);
    expect(find.byKey(const Key('search_board_scope_bar')), findsOneWidget);
    expect(
      find.textContaining('静音 NAS 机箱实测', findRichText: true),
      findsWidgets,
    );
    expect(find.textContaining('铝制机箱', findRichText: true), findsNothing);
    await snap('05_search_scoped_discovery');

    // Expand to all subscribed boards
    await tester.tap(find.byKey(const Key('search_scope_board_all')));
    await settle(400);
    expect(find.textContaining('铝制机箱', findRichText: true), findsWidgets);
    // Switch to AI Search track -> verify scope strip is also shown in AI track!
    await tester.tap(find.byKey(const Key('unified_track_ai')));
    await settle(350);
    expect(find.byKey(const Key('search_board_scope_bar')), findsOneWidget);
    await snap('06_search_ai_track_scope');

    // Close Unified Search
    if (find
        .byKey(const Key('unified_search_close_btn'))
        .evaluate()
        .isNotEmpty) {
      await tester.tap(find.byKey(const Key('unified_search_close_btn')));
    } else if (find
        .byKey(const Key('unified_search_back_btn'))
        .evaluate()
        .isNotEmpty) {
      await tester.tap(find.byKey(const Key('unified_search_back_btn')));
    }
    await settle(400);

    // ── Step 5: Hide Buy & Sell -> Single-board pure Discovery mode! ────────
    await tester.longPress(
      find.byKey(const ValueKey<String>('feed_board_tab_2')),
    );
    await settle(350);
    await tester.tap(find.byKey(const Key('board_visibility_switch_6')));
    await settle(400);
    // Attempt to disable the last remaining board -> blocked with warning notice!
    await tester.tap(find.byKey(const Key('board_visibility_switch_2')));
    await settle(300);
    expect(
      find.byKey(const Key('board_visibility_min_one_notice')),
      findsOneWidget,
    );
    await snap('07_board_manage_single_locked');

    if (!isAndroid) {
      BoardVisibilityManager.dismissActivePopover();
    } else {
      await tester.tapAt(const Offset(20, 40));
    }
    await settle(400);

    // Feed masthead degraded cleanly to single-board title!
    expect(find.byKey(const Key('feed_single_board_title')), findsOneWidget);
    expect(container.read(tradeExtensionEffectiveProvider), isFalse);
    await snap('08_feed_single_board_discovery');

    // AI Daily in single-board mode hides redundant board eyebrow tabs!
    container.read(activeNavTabProvider.notifier).set(1);
    await settle(400);
    expect(find.byKey(const Key('hub_board_eyebrow_tabs')), findsNothing);
    expect(find.textContaining('Discovery 专属追平'), findsOneWidget);
    await snap('09_daily_single_board_no_tabs');

    // ── Step 6: Open Settings → Behavior & Extensions (SongYan dark theme) ─
    await container
        .read(appSettingsProvider.notifier)
        .updateAppearance(themePreference: DejavuThemePreference.songYan);
    container
        .read(appearanceSettingsTabProvider.notifier)
        .set(AppearanceSettingsTab.behaviorAndExtensions);
    container
        .read(meWorkspaceSectionProvider.notifier)
        .set(MeWorkspaceSection.appearance);
    container.read(activeNavTabProvider.notifier).set(2);
    await settle(500);
    // On mobile, Me overview needs navigating into Appearance subpage; check if card visible or tap entry
    if (find
        .byKey(const Key('settings_board_visibility_card'))
        .evaluate()
        .isEmpty) {
      final appearanceEntry = find.text('外观与阅读排印');
      if (appearanceEntry.evaluate().isNotEmpty) {
        await tester.tap(appearanceEntry.first);
        await settle(500);
        final behaviorTab = find.text('行为、微图与扩展');
        if (behaviorTab.evaluate().isNotEmpty) {
          await tester.tap(behaviorTab.first);
          await settle(400);
        }
      }
    }
    final tradeHint = find.byKey(const Key('trade_extension_dormant_hint'));
    if (tradeHint.evaluate().isNotEmpty) {
      await tester.ensureVisible(tradeHint);
      await settle(300);
    }
    expect(
      find.byKey(const Key('settings_board_visibility_card')),
      findsOneWidget,
    );
    expect(tradeHint, findsOneWidget);
    await snap('10_settings_songyan_dormant_trade');

    // Return from mobile settings subpage if pushed
    if (isAndroid) {
      final backBtn = find.byTooltip('Back');
      if (backBtn.evaluate().isNotEmpty) {
        await tester.tap(backBtn.first);
        await settle(350);
      } else {
        await tester.pageBack();
        await settle(350);
      }
    }

    // ── Step 7: Hidden-board C1 peek safety net + one-tap re-enable (XuanQi) ─
    await container
        .read(appSettingsProvider.notifier)
        .updateAppearance(themePreference: DejavuThemePreference.xuanQi);
    container.read(activeNavTabProvider.notifier).set(0);
    await settle(450);

    // Open Discovery thread 3481001, then tap standalone citation strip to hidden Buy & Sell thread 3486002
    await tester.tap(find.textContaining('静音 NAS 机箱实测').first);
    await settle(600);
    final hiddenLinkCard = find.textContaining('静音 NAS 铝制机箱 4 盘位');
    expect(hiddenLinkCard, findsOneWidget);
    await tester.tap(hiddenLinkCard);
    await settle(600);
    expect(
      find.byKey(const Key('thread_peek_hidden_board_banner')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('thread_peek_reenable_board_btn')),
      findsOneWidget,
    );
    await snap('11_hidden_board_c1_peek_xuanqi');

    // One-tap re-enable restores Buy & Sell and dismisses warning banner
    await tester.tap(find.byKey(const Key('thread_peek_reenable_board_btn')));
    await settle(400);
    expect(container.read(visibleRootBoardIdsProvider), contains('6'));
    expect(container.read(tradeExtensionEffectiveProvider), isTrue);
    expect(
      find.byKey(const Key('thread_peek_hidden_board_banner')),
      findsNothing,
    );
    await snap('12_reenabled_after_peek');

    // Clean up
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(150);
    scheduler.close();
    container.dispose();
    await db.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });
}
