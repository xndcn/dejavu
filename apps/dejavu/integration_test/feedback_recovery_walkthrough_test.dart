import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/debug/debug_hub.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/forum_image_store.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/feedback/editorial_error_recovery.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FeedbackWalkthroughAdapter implements ForumAdapter, ForumLinkResolver {
  _FeedbackWalkthroughAdapter() {
    final now = DateTime.utc(2026, 12, 13, 8, 30);
    _threads = <ThreadSummary>[
      ThreadSummary(
        id: '3480353',
        boardId: '2',
        title: '怎么这段时间大爆发似的出来很多常用软件',
        authorName: 'theguynewman',
        authorId: '756215',
        createdDate: DateTime.utc(2026, 12, 11),
        replyCount: 25,
        viewCount: 1840,
        lastPostAt: now,
        lastPosterName: 'yxmr',
      ),
      ThreadSummary(
        id: '3480137',
        boardId: '2',
        title: '4K 32寸护眼显示器 2026 年底还有什么新选择',
        authorName: 'linlance',
        authorId: '14422',
        createdDate: DateTime.utc(2026, 12, 12),
        replyCount: 48,
        viewCount: 3120,
        lastPostAt: now.subtract(const Duration(hours: 1)),
        lastPosterName: 'fastrun',
      ),
    ];

    _pages = <String, ThreadPage>{
      '3480353': ThreadPage(
        threadId: '3480353',
        boardId: '2',
        title: '怎么这段时间大爆发似的出来很多常用软件',
        page: 1,
        totalPages: 1,
        posts: <Post>[
          Post(
            id: '75018468',
            sortKey: 1,
            floor: 1,
            authorName: 'theguynewman',
            authorId: '756215',
            postedAt: now.subtract(const Duration(hours: 6)),
            rawHtml: '<p>OP</p>',
            contentHash: 'h1',
            content: Content(<Block>[
              TextBlock(const <Inline>[
                TextRun(
                  '用了好多年 Q-Dir，Listary，Everything，这段时间 github 突然发现好多替代品，有些一个就集成了很多好软件的功能和特点。这是 AI 的功劳吗？',
                ),
              ]),
            ]),
          ),
          Post(
            id: '75019320',
            sortKey: 19,
            floor: 19,
            authorName: 'hello_srf',
            authorId: '880954',
            postedAt: now.subtract(const Duration(hours: 2)),
            rawHtml: '<p>19</p>',
            contentHash: 'h19',
            content: Content(<Block>[
              TextBlock(const <Inline>[TextRun('前段时间，小众软件论坛的审核员就因为这事暴走了。')]),
              TextBlock(const <Inline>[
                TextRun('" 今年干的最多的事，果然还是吐槽垃圾软件 '),
                TextRun(
                  'https://meta.appinn.net/t/topic/97413',
                  href: 'https://meta.appinn.net/t/topic/97413',
                ),
                TextRun(' "'),
              ]),
            ]),
          ),
          Post(
            id: '75019398',
            sortKey: 20,
            floor: 20,
            authorName: 'fastrun',
            authorId: '662498',
            postedAt: now.subtract(const Duration(hours: 1)),
            clientTag: 'iOS fly ~',
            rawHtml: '<p>20</p>',
            contentHash: 'h20',
            content: Content(<Block>[
              TextBlock(const <Inline>[
                TextRun('许愿式编程没有门槛，另外也说明 AI 确实吸取了人类编程经验的精华。'),
              ]),
            ]),
          ),
        ],
      ),
    };
  }

  late final List<ThreadSummary> _threads;
  late final Map<String, ThreadPage> _pages;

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
  Future<Session?> restoreSession() async => Session(
    siteId: '4d4y',
    userId: '100',
    username: 'walkthrough_user',
    restoredAt: DateTime.utc(2026, 12, 13),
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
  }) async => _pages[threadId] ?? _pages.values.first;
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

  testWidgets('Dual-platform Crash Recovery & Variant B Feedback Walkthrough', (
    tester,
  ) async {
    final captureKey = GlobalKey();
    final isAndroid = Platform.isAndroid;
    final outDir = Directory(
      isAndroid
          ? '/sdcard/Download/dejavu_feedback_walkthrough'
          : '/tmp/dejavu_feedback_walkthrough_linux',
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
      await settle(450);
      if (isAndroid) {
        await tester.pump(const Duration(milliseconds: 250));
        debugPrint('FEEDBACK_WALKTHROUGH_CHECKPOINT:$name');
        await Future<void>.delayed(const Duration(milliseconds: 1400));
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
            debugPrint('FEEDBACK_WALKTHROUGH_SAVED:${f.path}');
          }
        }
      } catch (e) {
        debugPrint('FEEDBACK_WALKTHROUGH_SNAP_ERR:$name:$e');
      }
    }

    SharedPreferences.setMockInitialValues(<String, Object>{
      'themePreference': 'xuanPaper',
    });
    final prefs = await SharedPreferences.getInstance();
    final tmp = Directory.systemTemp.createTempSync('dejavu_fb_wt_');
    final ringFile = File('${tmp.path}/crash_ring.jsonl');

    // Seed a realistic prior-session crash into crash_ring.jsonl before cold start.
    final seedHub = DebugHub(crashRingFile: ringFile)
      ..updateActiveContext(
        const DiagnosticViewContext(
          route: '/thread/3480353',
          threadId: '3480353',
          page: 1,
          totalPages: 1,
          postId: '75019320',
          floor: 19,
        ),
      );
    seedHub.recordError(
      'RangeError (end): Invalid value: Only valid value is 1: 0',
      StackTrace.fromString(
        '#0 DiscuzForumLinkParser._sanitizeRawInput (forum_link_parser.dart:270)\n'
        '#1 _ReaderPageIndex.cachedLinkMetas (thread_reader_pane.dart:210)',
      ),
      source: 'flutter',
    );

    final hub = DebugHub(crashRingFile: ringFile);
    await hub.loadPersistedCrashes();

    final db = DejavuDatabase(NativeDatabase.memory());
    final adapter = _FeedbackWalkthroughAdapter();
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
      debugHub: hub,
    );

    final settingsController = AppSettingsController(
      prefs: prefs,
      initialSecretStore: MemorySecretStore(),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(() => settingsController),
        ],
        child: RepaintBoundary(
          key: captureKey,
          child: const DejavuApp(
            initialLocation: '/',
            enableWindowControls: false,
          ),
        ),
      ),
    );
    await settle(600);

    // 1. Cold-start crash recovery banner visible at top of feed (Xuan Paper)
    expect(
      find.byKey(const Key('cold_start_crash_recovery_banner')),
      findsOneWidget,
    );
    await snap('01_cold_start_banner_xuanPaper');

    // 2. Tap banner "快捷反馈" -> opens Variant B popover (desktop) / sheet (mobile)
    await tester.tap(find.byKey(const Key('cold_start_crash_feedback_btn')));
    await settle(400);
    if (isAndroid) {
      expect(find.byKey(const Key('feedback_mobile_sheet')), findsOneWidget);
    } else {
      expect(find.byKey(const Key('feedback_desktop_popover')), findsOneWidget);
    }
    await tester.tap(find.byKey(const Key('quick_feedback_preview_toggle')));
    await settle(300);
    expect(find.byKey(const Key('quick_feedback_preview_box')), findsOneWidget);
    await snap('02_cold_start_quick_feedback_preview');

    // Copy report (also acknowledges prior-session crash banner)
    await tester.tap(find.byKey(const Key('quick_feedback_copy_btn')));
    await settle(300);
    expect(find.textContaining('已复制脱敏反馈摘要'), findsOneWidget);

    // Dismiss popover/sheet via Esc on desktop or close icon on mobile
    if (!isAndroid) {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(300);
      expect(find.byKey(const Key('feedback_desktop_popover')), findsNothing);
    } else {
      await tester.tap(find.byTooltip('关闭'));
      await settle(300);
      expect(find.byKey(const Key('feedback_mobile_sheet')), findsNothing);
    }
    expect(
      find.byKey(const Key('cold_start_crash_recovery_banner')),
      findsNothing,
    );

    // 3. Open thread #3480353 (real regression thread with single-quote ` "` run)
    await tester.tap(find.textContaining('怎么这段时间大爆发似的出来很多常用软件').first);
    await settle(600);
    expect(find.textContaining('小众软件论坛的审核员'), findsOneWidget);
    expect(find.byTooltip('反馈此页问题'), findsNothing); // Top bar stays clean
    await snap('03_thread_3480353_clean_reader');

    // 4. Open floor #19 menu -> "反馈本楼问题" -> Variant B with IR skeleton
    final f19Header = find.byKey(
      const ValueKey<String>('floor_header_75019320'),
    );
    await tester.ensureVisible(f19Header);
    await settle(250);
    if (!isAndroid) {
      await tester.tap(f19Header, buttons: kSecondaryMouseButton);
      await settle(300);
      expect(find.text('反馈本楼问题'), findsOneWidget);
      await tester.tap(find.text('反馈本楼问题'));
      await settle(400);
      expect(find.byKey(const Key('feedback_desktop_popover')), findsOneWidget);
    } else {
      await tester.longPress(f19Header);
      await settle(400);
      expect(find.byKey(const Key('floor_sheet_report_issue')), findsOneWidget);
      await tester.tap(find.byKey(const Key('floor_sheet_report_issue')));
      await settle(400);
      expect(find.byKey(const Key('feedback_mobile_sheet')), findsOneWidget);
    }
    await tester.tap(find.byKey(const Key('quick_feedback_preview_toggle')));
    await settle(300);
    expect(find.textContaining('single_punct(")'), findsOneWidget);
    await snap('04_floor19_ir_skeleton_feedback');

    // Close feedback overlay
    if (!isAndroid) {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(300);
    } else {
      await tester.tap(find.byTooltip('关闭'));
      await settle(300);
    }
    // 5. Inspect EditorialErrorRecoveryCard in 玄漆 dark theme (unmount previous tree cleanly first)
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(150);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
        home: RepaintBoundary(
          key: captureKey,
          child: EditorialErrorRecoveryCard(
            details: FlutterErrorDetails(
              exception: RangeError.range(0, 1, 1, 'end'),
              stack: StackTrace.fromString(
                '#0 DiscuzForumLinkParser._sanitizeRawInput (forum_link_parser.dart:270)',
              ),
            ),
            debugHub: hub,
            onOpenFeedback: (_, _) {},
          ),
        ),
      ),
    );
    await settle(350);
    expect(
      find.byKey(const Key('editorial_error_recovery_card')),
      findsOneWidget,
    );
    await snap('05_error_recovery_card_xuanQi');

    // 6. Inspect FloorRenderFaultSlip in Song Yan dark theme
    final badPost = Post(
      id: '75019320',
      sortKey: 19,
      floor: 19,
      authorName: 'hello_srf',
      authorId: '880954',
      postedAt: DateTime.utc(2026, 12, 12, 2, 53),
      content: Content(const <Block>[]),
      rawHtml: '',
      contentHash: 'h',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(150);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.songYan),
        home: RepaintBoundary(
          key: captureKey,
          child: Scaffold(
            backgroundColor: DejavuThemeTokens.songYan.bgCanvas,
            body: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      '#18 · kavenshi：哈哈哈，群测群测，',
                      style: DejavuTypography.fromTokens(
                        DejavuThemeTokens.songYan,
                      ).readingBody,
                    ),
                    const SizedBox(height: 16),
                    SafeFloorBodyBoundary(
                      post: badPost,
                      buildBody: (_) => throw RangeError.range(0, 1, 1, 'end'),
                      onError: (_, _) {},
                      onCopyDiagnostic: () {},
                      onOpenFeedback: (_) {},
                      onOpenInBrowser: () {},
                    ),
                    const SizedBox(height: 16),
                    Text(
                      '#20 · fastrun：许愿式编程没有门槛，另外也说明 AI 确实吸取了人类编程经验的精华。',
                      style: DejavuTypography.fromTokens(
                        DejavuThemeTokens.songYan,
                      ).readingBody,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await settle(350);
    expect(
      find.byKey(const ValueKey<String>('floor_render_fault_75019320')),
      findsOneWidget,
    );
    await snap('06_floor_fault_slip_songYan');

    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(100);
    await db.close();
    scheduler.close();
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });
}
