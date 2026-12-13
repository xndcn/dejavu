import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/forum_image_store.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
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

class _ForumLinkWalkthroughAdapter implements ForumAdapter, ForumLinkResolver {
  _ForumLinkWalkthroughAdapter() {
    final now = DateTime.utc(2026, 12, 10, 9, 30);
    _threads = <ThreadSummary>[
      ThreadSummary(
        id: '3480137',
        boardId: '2',
        title: '今天看了追觅的新闻，说实话吸尘器质量还是很好的',
        authorName: 'yasool',
        authorId: '10',
        createdDate: DateTime.utc(2026, 12, 10),
        replyCount: 18,
        viewCount: 920,
        lastPostAt: now,
        lastPosterName: 'alice',
      ),
      ThreadSummary(
        id: '3475706',
        boardId: '2',
        title: '有哪些让你好感度差的品牌(必须是用过的)？',
        authorName: 'op_user',
        authorId: '20',
        createdDate: DateTime.utc(2026, 12, 3),
        replyCount: 47,
        viewCount: 3120,
        lastPostAt: now.subtract(const Duration(hours: 2)),
        lastPosterName: 'bob',
      ),
    ];

    _pages = <String, ThreadPage>{
      '3480137': ThreadPage(
        threadId: '3480137',
        boardId: '2',
        title: '今天看了追觅的新闻，说实话吸尘器质量还是很好的',
        page: 1,
        totalPages: 1,
        posts: <Post>[
          Post(
            id: '75013165',
            sortKey: 1,
            floor: 1,
            authorName: 'yasool',
            authorId: '10',
            postedAt: now.subtract(const Duration(hours: 3)),
            rawHtml: '<p>OP</p>',
            contentHash: 'h1',
            content: Content(<Block>[
              TextBlock(const <Inline>[
                TextRun('翻了下订单，2020 年的 V10 吸尘器至今服役中，没有任何问题，质感做工都在线。'),
              ]),
            ]),
          ),
          Post(
            id: '75013197',
            sortKey: 2,
            floor: 2,
            authorName: 'alice',
            authorId: '11',
            postedAt: now.subtract(const Duration(hours: 2)),
            clientTag: '每日地板',
            clientTagUrl:
                'https://www.4d4y.com/forum/viewthread.php?tid=2849673',
            rawHtml: '<p>ref</p>',
            contentHash: 'h2',
            content: Content(<Block>[
              TextBlock(const <Inline>[
                TextRun('幸存者偏差。我家的两个追觅都坏了，关键是这个帖子里不止我一个人，说明追觅是真的不太行：'),
              ]),
              TextBlock(const <Inline>[
                TextRun(
                  'https://www.4d4y.com/forum/viewthread.php?tid=3475706',
                  href: 'https://www.4d4y.com/forum/viewthread.php?tid=3475706',
                ),
              ]),
              TextBlock(const <Inline>[TextRun('另外这个未缓存老帖也可以直接点开速览：')]),
              TextBlock(const <Inline>[
                TextRun(
                  'https://www.hi-pda.com/forum/viewthread.php?tid=2849673',
                  href:
                      'https://www.hi-pda.com/forum/viewthread.php?tid=2849673',
                ),
              ]),
              // Plan B: inline bare forum links (cached + uncached) mixed with prose
              TextBlock(const <Inline>[
                TextRun('论坛里之前的帖子是这个'),
                TextRun(
                  'https://www.4d4y.com/forum/viewthread.php?tid=3475706',
                  href: 'https://www.4d4y.com/forum/viewthread.php?tid=3475706',
                ),
                TextRun('，未缓存参考：'),
                TextRun(
                  'https://www.4d4y.com/forum/viewthread.php?tid=2849673&page=2',
                  href:
                      'https://www.4d4y.com/forum/viewthread.php?tid=2849673&page=2',
                ),
              ]),
              QuoteBlock(<Block>[
                TextBlock(const <Inline>[
                  TextRun('引用里的行内链：'),
                  TextRun(
                    'https://www.4d4y.com/forum/viewthread.php?tid=3475706',
                    href:
                        'https://www.4d4y.com/forum/viewthread.php?tid=3475706',
                  ),
                ]),
              ], authorName: 'quoted_op'),
            ]),
          ),
        ],
      ),
      '3475706': ThreadPage(
        threadId: '3475706',
        boardId: '2',
        title: '有哪些让你好感度差的品牌(必须是用过的)？',
        page: 1,
        totalPages: 3,
        posts: <Post>[
          Post(
            id: '74921001',
            sortKey: 1,
            floor: 1,
            authorName: 'op_user',
            authorId: '20',
            postedAt: now.subtract(const Duration(days: 6)),
            rawHtml: '<p>op</p>',
            contentHash: 'h_3475706_1',
            content: Content(<Block>[
              TextBlock(const <Inline>[
                TextRun('之前有人发帖聊好感度高的品牌，那好感度差的品牌也聊聊吧。我先抛砖引玉：小天鹅质量太差。'),
              ]),
            ]),
          ),
          Post(
            id: '74923819',
            sortKey: 14,
            floor: 14,
            authorName: 'bob',
            authorId: '21',
            postedAt: now.subtract(const Duration(days: 5)),
            clientTag: 'Re:Source',
            clientTagUrl:
                'https://www.4d4y.com/forum/viewthread.php?tid=3419373',
            rawHtml: '<p>f14</p>',
            contentHash: 'h_3475706_14',
            content: Content(<Block>[
              TextBlock(const <Inline>[
                TextRun('追觅洗地机过保不到两周电机烧了，售后报价几乎等于买新的，参见 '),
                TextRun(
                  '每日地板客户端讨论帖',
                  href: 'https://www.4d4y.com/forum/viewthread.php?tid=2849673',
                ),
                TextRun('。'),
              ]),
            ]),
          ),
        ],
      ),
      '2849673': ThreadPage(
        threadId: '2849673',
        boardId: '2',
        title: '每日地板 — 4D4Y 第三方客户端发布与反馈专帖',
        page: 1,
        totalPages: 2,
        posts: <Post>[
          Post(
            id: '71200410',
            sortKey: 1,
            floor: 1,
            authorName: 'floor_dev',
            authorId: '30',
            postedAt: now.subtract(const Duration(days: 120)),
            rawHtml: '<p>dev</p>',
            contentHash: 'h_2849673_1',
            content: Content(<Block>[
              TextBlock(const <Inline>[TextRun('每日地板更新日志与已知问题收集楼，欢迎反馈建议。')]),
            ]),
          ),
        ],
      ),
    };
  }

  late final List<ThreadSummary> _threads;
  late final Map<String, ThreadPage> _pages;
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
  Future<Session> login(LoginRequest request) async => Session(
    siteId: '4d4y',
    userId: '1',
    username: request.username,
    restoredAt: DateTime.utc(2026, 12, 10),
  );
  @override
  Future<Session?> restoreSession() async => Session(
    siteId: '4d4y',
    userId: '1',
    username: 'dx3906',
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
    threads: _threads,
  );
  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    fetchedThreadIds.add(threadId);
    final page = _pages[threadId];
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

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Dual-platform Plan C1 Forum Link Routing Walkthrough', (
    tester,
  ) async {
    final captureKey = GlobalKey();
    final isAndroid = Platform.isAndroid;
    final outDir = Directory(
      isAndroid
          ? '/sdcard/Download/dejavu_link_walkthrough'
          : '/tmp/dejavu_link_walkthrough_linux',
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
        debugPrint('LINK_WALKTHROUGH_CHECKPOINT:$name');
        await Future<void>.delayed(const Duration(milliseconds: 1200));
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
            debugPrint('LINK_WALKTHROUGH_SAVED:${f.path}');
          }
        }
      } catch (e) {
        debugPrint('LINK_WALKTHROUGH_SNAP_ERR:$name:$e');
      }
    }

    SharedPreferences.setMockInitialValues(<String, Object>{
      'themePreference': 'xuanPaper',
      'resumeReadingPosition': true,
    });
    final prefs = await SharedPreferences.getInstance();
    final tmp = Directory.systemTemp.createTempSync('dejavu_link_wt_');
    final db = DejavuDatabase(NativeDatabase.memory());
    final adapter = _ForumLinkWalkthroughAdapter();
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

    // Pre-seed cached meta & reading breakpoint for 3475706 (floor #14)
    await repo.refreshThreadPage('3475706', const PageNumber(1));
    await repo.saveReadProgress(
      threadId: '3475706',
      lastReadPostId: '74923819',
      lastReadSortKey: 14,
      lastReadReplyCount: 47,
    );
    adapter.fetchedThreadIds.clear();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: MemorySecretStore(),
            ),
          ),
        ],
        child: RepaintBoundary(
          key: captureKey,
          child: const DejavuApp(enableWindowControls: false),
        ),
      ),
    );
    await settle(600);

    // 1. Open source thread 3480137 from Feed
    await tester.tap(find.textContaining('今天看了追觅的新闻').first);
    await settle(600);

    // Verify zero extra network requests for referenced threads during render!
    expect(adapter.fetchedThreadIds, <String>['3480137']);
    expect(find.text('站内主题'), findsAtLeastNWidgets(2));
    expect(find.text('有哪些让你好感度差的品牌(必须是用过的)？'), findsAtLeastNWidgets(1));
    // Verify Plan B inline bare forum links (cached + uncached + inside quote)
    expect(
      find.textContaining('¶ 有哪些让你好感度差的品牌(必须是用过的)？'),
      findsAtLeastNWidgets(1),
    );
    expect(find.textContaining('¶ 站内主题 #2849673 · 第2页'), findsOneWidget);
    expect(
      find.textContaining(
        'https://www.4d4y.com/forum/viewthread.php?tid=3475706',
      ),
      findsNothing,
    );
    await snap('01_reader_citation_cards');
    await tester.tap(
      find.byKey(const ValueKey<String>('floor_client_tag_75013197')),
    );
    await settle(500);
    expect(find.textContaining('每日地板 — 4D4Y 第三方客户端'), findsOneWidget);
    await snap('02_client_tag_peek');

    // Close client tag peek
    await tester.tap(find.byKey(const Key('thread_peek_close_btn')));
    await settle(400);

    // 3. Tap cached standalone reference card -> opens C1 peek with resume banner + CTA
    await tester.tap(find.text('有哪些让你好感度差的品牌(必须是用过的)？').last);
    await settle(500);
    expect(find.textContaining('继续 #14 楼'), findsOneWidget);
    await snap('03_cached_thread_peek_resume');

    // 4. Promote from C1 peek to full thread reading
    await tester.tap(find.byKey(const Key('thread_peek_enter_full_btn')));
    await settle(600);
    expect(find.textContaining('追觅洗地机过保不到两周电机烧了'), findsOneWidget);
    await snap('04_promoted_full_reader');

    if (!isAndroid) {
      // Desktop: verify topbar `← 返回原帖` history button & click it back to 3480137
      expect(find.byKey(const Key('reader_history_back_btn')), findsOneWidget);
      await tester.tap(find.byKey(const Key('reader_history_back_btn')));
      await settle(500);
      expect(find.textContaining('幸存者偏差'), findsOneWidget);

      // Desktop: test Ctrl+Shift+F unified search URL paste with share text -> direct open
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await settle(400);
      await tester.enterText(
        find.byKey(const Key('unified_search_input')),
        '分享好帖 https://www.4d4y.com/forum/viewthread.php?tid=2849673。',
      );
      await settle(300);
      expect(
        find.byKey(const Key('unified_search_forum_link_card')),
        findsOneWidget,
      );
      await snap('05_search_url_paste_banner');
      await tester.tap(
        find.byKey(const Key('unified_search_forum_link_open_btn')),
      );
      await settle(500);
      expect(find.textContaining('每日地板更新日志'), findsOneWidget);
    }

    expect(tester.takeException(), isNull);
    await db.close();
    scheduler.close();
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });
}
