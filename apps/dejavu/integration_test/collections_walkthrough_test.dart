import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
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

class _CollectionsWalkthroughAdapter implements FavoriteForumAdapter {
  _CollectionsWalkthroughAdapter() {
    final now = DateTime.utc(2026, 12, 8, 9, 30);
    _threads = <ThreadSummary>[
      ThreadSummary(
        id: 'col_101',
        boardId: '2',
        title: '数字精装报刊与精密阅读工作台：长帖排印、字体与微图实测笔记',
        authorName: '排版编辑部',
        authorId: '10',
        createdDate: DateTime.utc(2026, 12, 6),
        replyCount: 86,
        viewCount: 2450,
        lastPostAt: now,
        lastPosterName: '读者丙',
        hasImage: true,
      ),
      ThreadSummary(
        id: 'col_102',
        boardId: '6',
        title: '[出] 富士 GFX50S II + 55mm F1.7 箱说全 ¥16800 包邮',
        authorName: '胶片老法师',
        authorId: '20',
        createdDate: DateTime.utc(2026, 12, 7),
        replyCount: 24,
        viewCount: 980,
        lastPostAt: now.subtract(const Duration(minutes: 40)),
        lastPosterName: '买家丁',
      ),
    ];

    _pages = <int, ThreadPage>{
      1: ThreadPage(
        threadId: 'col_101',
        boardId: '2',
        title: '数字精装报刊与精密阅读工作台：长帖排印、字体与微图实测笔记',
        page: 1,
        totalPages: 2,
        posts: <Post>[
          Post(
            id: 'cp_1',
            sortKey: 1,
            floor: 1,
            authorName: '排版编辑部',
            authorId: '10',
            postedAt: now.subtract(const Duration(hours: 6)),
            rawHtml: '<p>首楼长文</p>',
            contentHash: 'h_cp1',
            content: Content(<Block>[
              TextBlock(const <Inline>[
                TextRun(
                  '好的阅读客户端不应该像一个堆满彩色贴片和阴影卡片的后台表格，而应当像一本装帧考究、行距舒展、纸面克制的数字精装报刊。正文严格锁定 680px 测度，让视线在每一行起落之间自然呼吸。',
                ),
              ]),
              TextBlock(const <Inline>[
                TextRun(
                  '双声道色彩体系让用户扫一眼即可区分社区原声（朱砂 / 琥珀 / 银朱）与 AI 情报（花青 / 天水碧 / 星蓝），绝不混色。',
                ),
              ]),
            ]),
          ),
          Post(
            id: 'cp_2',
            sortKey: 2,
            floor: 2,
            authorName: '读者乙',
            authorId: '11',
            postedAt: now.subtract(const Duration(hours: 4)),
            rawHtml: '<p>二楼深读评测</p>',
            contentHash: 'h_cp2',
            content: Content(<Block>[
              TextBlock(const <Inline>[
                TextRun(
                  '实测单楼收楼在读长帖时非常顺手：轻点楼号右侧书签图标不到一秒即落盘为本机永久快照，不打断心流；如果想写两句批注，点一下底部的「+ 写批注」即可完成。',
                ),
              ]),
            ]),
          ),
          Post(
            id: 'cp_3',
            sortKey: 3,
            floor: 3,
            authorName: '读者丙',
            authorId: '12',
            postedAt: now.subtract(const Duration(hours: 2)),
            rawHtml: '<p>三楼补充</p>',
            contentHash: 'h_cp3',
            content: Content(<Block>[
              TextBlock(const <Inline>[
                TextRun(
                  '加上 Minimap 联动后，哪怕原帖有十几页、部分页尚未缓存，右侧微图上的燕尾书签也能直接穿透预览本机快照，离线回看毫无压力。',
                ),
              ]),
            ]),
          ),
        ],
      ),
    };
  }

  late final List<ThreadSummary> _threads;
  late final Map<int, ThreadPage> _pages;
  final Set<String> remoteFavorites = <String>{'col_102', 'col_legacy_999'};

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
  Future<Session> login(LoginRequest request) async => Session(
    siteId: '4d4y',
    userId: '1',
    username: request.username,
    restoredAt: DateTime.utc(2026, 12, 8),
  );
  @override
  Future<Session?> restoreSession() async => Session(
    siteId: '4d4y',
    userId: '1',
    username: 'testuser',
    restoredAt: DateTime.utc(2026, 12, 8),
  );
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
    threads: _threads,
  );

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async => _pages[1]!;

  @override
  Future<FavoriteThreadsPage> fetchFavoriteThreads({
    int page = 1,
    String? pagePath,
    ForumCancellation? cancellation,
  }) async {
    final now = DateTime.utc(2026, 12, 8, 9, 30);
    return FavoriteThreadsPage(
      page: 1,
      totalPages: 1,
      items: <FavoriteThreadEntry>[
        if (remoteFavorites.contains('col_101'))
          FavoriteThreadEntry(
            threadId: 'col_101',
            favId: 'col_101',
            title: '数字精装报刊与精密阅读工作台：长帖排印、字体与微图实测笔记',
            boardId: '2',
            boardName: 'Discovery',
            replyCount: 86,
            lastPostAt: now,
            lastPoster: '读者丙',
          ),
        if (remoteFavorites.contains('col_102'))
          FavoriteThreadEntry(
            threadId: 'col_102',
            favId: 'col_102',
            title: '[出] 富士 GFX50S II + 55mm F1.7 箱说全 ¥16800 包邮',
            boardId: '6',
            boardName: 'Buy & Sell',
            replyCount: 24,
            lastPostAt: now.subtract(const Duration(minutes: 40)),
            lastPoster: '买家丁',
          ),
        if (remoteFavorites.contains('col_legacy_999'))
          const FavoriteThreadEntry(
            threadId: 'col_legacy_999',
            favId: 'col_legacy_999',
            title: '你的知识需要管理（远端历史老收藏未缓存降级样本）',
            boardId: '2',
            boardName: 'Discovery',
            replyCount: 525,
            lastPostAt: null,
            lastPoster: null,
          ),
      ],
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

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('B1 L1 Collections + Icon-only Bookmarks + Minimap Walkthrough', (
    tester,
  ) async {
    final captureKey = GlobalKey();
    final isAndroid = Platform.isAndroid;
    final outDir = isAndroid
        ? Directory('/data/local/tmp/dejavu_col_walkthrough')
        : Directory(
            '/home/xiong/.gemini/antigravity-cli/brain/93271611-95b0-42f5-9234-2abaef38c1b9/scratch/walkthrough_linux',
          );
    try {
      if (!outDir.existsSync()) outDir.createSync(recursive: true);
    } catch (_) {}

    Future<void> snap(String name) async {
      await tester.pump(const Duration(milliseconds: 200));
      if (isAndroid) {
        debugPrint('COL_WALKTHROUGH_CHECKPOINT:$name');
        await Future<void>.delayed(const Duration(milliseconds: 2000));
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
            debugPrint('COL_WALKTHROUGH_SAVED:${f.path}');
            return;
          }
        }
      } catch (e) {
        debugPrint('COL_WALKTHROUGH_SNAP_ERR:$name:$e');
      }
    }

    SharedPreferences.setMockInitialValues(<String, Object>{
      'themePreference': 'xuanPaper',
      'readerMinimapEnabled': true,
      'readerMinimapDesktopMode': 'always',
    });
    final prefs = await SharedPreferences.getInstance();
    final tmp = Directory.systemTemp.createTempSync('dejavu_col_wt_');
    final db = DejavuDatabase(NativeDatabase.memory());
    final adapter = _CollectionsWalkthroughAdapter();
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
      networkPolicy: network,
      prefs: prefs,
      secretStore: MemorySecretStore(),
      supportDirPath: tmp.path,
    );

    // Pre-seed one cached favorite meta + an uncached page-2 snapshot so Minimap shows uncached pin + directory!
    await deps.collectionsStore.syncRemoteFavorites();
    await deps.collectionsStore.savePostNote(
      threadId: 'col_101',
      threadTitle: '数字精装报刊与精密阅读工作台：长帖排印、字体与微图实测笔记',
      boardId: '2',
      boardName: 'Discovery',
      post: Post(
        id: 'cp_75',
        sortKey: 75,
        floor: 75,
        authorName: '老读者七五',
        authorId: '75',
        postedAt: DateTime.utc(2026, 12, 8, 8, 0),
        rawHtml: '<p>第2页未缓存楼层永久快照正文：离线仍可直接打开 B1 抽屉精读。</p>',
        contentHash: 'h_cp75',
        content: Content(<Block>[
          TextBlock(const <Inline>[
            TextRun(
              '第 2 页未缓存楼层永久快照正文：哪怕第 2 页从未缓存过，也可以通过 Minimap 右缘燕尾书签或书签目录零网络穿透精读。',
            ),
          ]),
        ]),
      ),
      page: 2,
      noteText: '第二页 75 楼核心总结，离线也能随时查阅',
    );
    await deps.collectionsStore.savePostNote(
      threadId: 'col_102',
      threadTitle: '[出] 富士 GFX50S II + 55mm F1.7 箱说全 ¥16800 包邮',
      boardId: '6',
      boardName: 'Buy & Sell',
      post: Post(
        id: 'cp_201',
        sortKey: 1,
        floor: 1,
        authorName: '胶片老法师',
        authorId: '20',
        postedAt: DateTime.utc(2026, 12, 7, 14, 0),
        rawHtml: '<p>机身快门 3200 次，成色 98 新。</p>',
        contentHash: 'h_cp201',
        content: Content(<Block>[
          TextBlock(const <Inline>[
            TextRun('机身快门 3200 次，成色 98 新，原装双电与包装齐全，顺丰保价包邮。'),
          ]),
        ]),
      ),
      page: 1,
      isOp: true,
      noteText: '价格不错，留意 55mm F1.7 单独出价',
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
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      container.dispose();
      network.dispose();
      scheduler.close();
      await db.close();
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: RepaintBoundary(
          key: captureKey,
          child: const DejavuApp(
            initialLocation: '/',
            enableWindowControls: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 0. Capture Feed list first (#7 favorite corner ribbon + note count badge)
    await snap('00_feed_favorite_ribbon_and_notes_xuanPaper');

    // 1. Open col_101 thread -> verify #1 tight floor-bookmark gap & #2 unified left-spine Minimap
    final firstThread = find.textContaining('数字精装报刊与精密阅读工作台');
    expect(firstThread, findsWidgets);
    await tester.tap(firstThread.first);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await snap('01_reader_initial_xuanPaper');

    // Toggle thread favorite (icon-only in reader top bar)
    await tester.tap(find.byKey(const Key('reader_thread_favorite_btn')));
    await tester.pumpAndSettle(const Duration(milliseconds: 250));

    // Bookmark a visible floor (#2 on desktop; #1 on Android mobile)
    final targetPostId = isAndroid ? 'cp_1' : 'cp_2';
    final floorBookmark = find.byKey(
      ValueKey<String>('floor_bookmark_$targetPostId'),
    );
    await tester.tap(floorBookmark);
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    await snap('02_reader_floor_bookmarked_toast');

    // #5 Verify secondary click on bookmarked floor WITHOUT note opens anchored popover / adaptive sheet
    await tester.tap(floorBookmark);
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    await snap('03_reader_note_popover_no_note');
    await tester.enterText(
      find.byKey(const Key('post_note_editor_field')),
      '一键收楼不弹窗，二次点按锚定编辑批注',
    );
    final saveBtn = find.byKey(const Key('post_note_editor_save'));
    await tester.ensureVisible(saveBtn);
    await tester.pumpAndSettle(const Duration(milliseconds: 150));
    await tester.tap(saveBtn);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await snap('04_reader_warm_note_strip_and_minimap');

    // #6 Open unified reader view filter dropdown -> switch to "仅看收藏楼层" (shows live + uncached offline snapshot)
    await tester.tap(find.byKey(const Key('reader_view_filter_button')));
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    await snap('05_reader_view_filter_menu');
    await tester.tap(find.byKey(const Key('reader_view_filter_option_saved')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await snap('06_reader_saved_only_with_offline_snapshot');
    await tester.tap(find.byKey(const Key('reader_view_filter_clear_btn')));
    await tester.pumpAndSettle(const Duration(milliseconds: 250));

    // Open Minimap bookmark directory on wide desktop (verify left spine + quick saved-only toggle)
    if (!isAndroid &&
        find
            .byKey(const Key('minimap_bookmark_dir_btn'))
            .evaluate()
            .isNotEmpty) {
      await tester.tap(find.byKey(const Key('minimap_bookmark_dir_btn')));
      await tester.pumpAndSettle(const Duration(milliseconds: 250));
      await snap('07_reader_minimap_bookmark_directory');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
    }

    // If on mobile pushed /thread/:id route, pop back to workspace via back button
    if (isAndroid) {
      final backBtn = find.byTooltip('返回');
      if (backBtn.evaluate().isNotEmpty) {
        await tester.tap(backBtn.first);
      } else {
        await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle(const Duration(milliseconds: 350));
    }

    // 2. Navigate to "我的" Tab -> verify single Footprint entry (no duplicate bottom list)
    container.read(activeNavTabProvider.notifier).set(2);
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    expect(find.byKey(const Key('me_open_all_footprint')), findsNothing);
    expect(find.text('近期阅读足迹'), findsNothing);
    await snap('08a_me_overview_xuanPaper');

    // Enter Reading Footprint ("阅读足迹") -> verify Collections-aligned toolbar, filter & no delete buttons
    final footprintEntry = isAndroid
        ? find.byKey(const Key('me_asset_card_footprint'))
        : find.byKey(const Key('me_menu_footprint'));
    await tester.ensureVisible(footprintEntry);
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    await tester.tap(footprintEntry);
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    expect(find.byKey(const Key('footprint_filter_btn')), findsOneWidget);
    expect(find.byKey(const Key('footprint_sort_toggle')), findsOneWidget);
    expect(find.byTooltip('移除该足迹'), findsNothing);
    await snap('08b_footprint_xuanPaper');

    // Open Footprint filter popover/sheet -> inspect populated boards & status options
    await tester.tap(find.byKey(const Key('footprint_filter_btn')));
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    await snap('08c_footprint_filter_menu');
    if (isAndroid) {
      await tester.binding.handlePopRoute();
    } else {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    }
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    // Toggle Footprint sort to 末回序
    await tester.tap(find.byKey(const Key('footprint_sort_reply')));
    await tester.pumpAndSettle(const Duration(milliseconds: 250));

    // On mobile, return to "我的" overview before entering Collections
    if (isAndroid) {
      final backBtn = find.byKey(const Key('footprint_back_btn'));
      if (backBtn.evaluate().isNotEmpty) {
        await tester.tap(backBtn);
      } else {
        await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
    }

    // Enter Collections ("收藏")
    if (isAndroid) {
      await tester.tap(find.byKey(const Key('me_asset_card_collections')));
    } else {
      await tester.tap(find.byKey(const Key('me_menu_collections')));
    }
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    expect(
      find.byKey(const Key('collections_fav_sort_toggle')),
      findsOneWidget,
    );
    await snap('08_collections_tab0_toolbar_xuanPaper');

    // #3 Open Tab 0 symmetrical filter dropdown (only populated boards + counts)
    await tester.tap(find.byKey(const Key('collections_fav_filter_btn')));
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    await snap('09_collections_tab0_filter_menu');
    if (isAndroid) {
      await tester.binding.handlePopRoute();
    } else {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    }
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    // Switch to Tab 1 (楼层笔记) -> verify #4 Folio book cards in Xuan Paper
    await tester.tap(find.byKey(const Key('collections_tab_notes')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await snap('10_collections_tab1_folio_xuanPaper');

    // Switch to Song Yan (松烟) dark theme -> verify #4 Folio card elevation + top 1px highlight
    await container
        .read(appSettingsProvider.notifier)
        .updateAppearance(themePreference: DejavuThemePreference.songYan);
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    await snap('11_collections_tab1_folio_songYan');

    // Switch to Xuan Qi (玄漆) dark theme -> verify #4 OLED Folio cards & #3 Tab 0 toolbar
    await container
        .read(appSettingsProvider.notifier)
        .updateAppearance(themePreference: DejavuThemePreference.xuanQi);
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    await snap('12_collections_tab1_folio_xuanQi');

    await tester.tap(find.byKey(const Key('collections_tab_favorites')));
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    await snap('13_collections_tab0_xuanQi');

    // Also inspect Feed in Song Yan dark theme (#7 dark-mode ribbon & note badge)
    if (isAndroid) {
      final backBtn = find.byTooltip('返回');
      if (backBtn.evaluate().isNotEmpty) {
        await tester.tap(backBtn.first);
      } else {
        await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
    }
    container.read(activeNavTabProvider.notifier).set(0);
    await container
        .read(appSettingsProvider.notifier)
        .updateAppearance(themePreference: DejavuThemePreference.songYan);
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    await snap('14_feed_and_reader_songYan');

    expect(tester.takeException(), isNull);
  });
}
