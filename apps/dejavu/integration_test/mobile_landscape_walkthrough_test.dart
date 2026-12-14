import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/core/window_chrome.dart';
import 'package:dejavu/features/auth/login_page.dart';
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

class _WalkthroughAdapter implements EditableForumAdapter, UserProfileAdapter {
  @override
  String get siteId => '4d4y';

  @override
  String get displayName => '4D4Y';

  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{
    ForumCapability.posting,
    ForumCapability.editing,
    ForumCapability.userProfile,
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
    username: 'dx3906',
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
    final now = DateTime.now().toUtc();
    return ThreadListPage(
      boardId: boardId,
      page: page,
      totalPages: 1,
      threads: <ThreadSummary>[
        ThreadSummary(
          id: '100',
          boardId: boardId,
          title: '静音 NAS 机箱与手机横屏出版级双栏阅读体验实测',
          authorId: 'u1',
          authorName: 'alice_lab',
          createdDate: DateTime.utc(now.year, now.month, now.day),
          lastPostAt: now.subtract(const Duration(minutes: 8)),
          lastPosterName: 'bob_hw',
          replyCount: 28,
          viewCount: 1420,
          hasImage: true,
        ),
        ThreadSummary(
          id: '101',
          boardId: boardId,
          title: '2026 家用软路由低功耗实测对比（含闲置功耗表）',
          authorId: 'u2',
          authorName: 'bob_hw',
          createdDate: DateTime.utc(now.year, now.month, now.day),
          lastPostAt: now.subtract(const Duration(minutes: 35)),
          lastPosterName: 'carol',
          replyCount: 14,
          viewCount: 680,
        ),
        ThreadSummary(
          id: '102',
          boardId: boardId,
          title: '长文排版字距、行高与东方传统三色主题实测记录',
          authorId: 'u3',
          authorName: 'carol',
          createdDate: DateTime.utc(now.year, now.month, now.day),
          lastPostAt: now.subtract(const Duration(hours: 2)),
          lastPosterName: 'alice_lab',
          replyCount: 7,
          viewCount: 310,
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
    final now = DateTime.now().toUtc();
    return ThreadPage(
      threadId: threadId,
      boardId: '2',
      title: '静音 NAS 机箱与手机横屏出版级双栏阅读体验实测',
      page: 1,
      totalPages: 3,
      posts: <Post>[
        Post(
          id: 'p1',
          sortKey: 1,
          floor: 1,
          authorId: 'u1',
          authorName: 'alice_lab',
          postedAt: now.subtract(const Duration(hours: 3)),
          content: Content(<Block>[
            TextBlock(<Inline>[
              const TextRun(
                '首楼正文：在手机横屏下保持 680px 黄金测度、左侧安全区触控微轨与一键全幅专注态，彻底告别桌面标题栏侵入。',
              ),
            ]),
            TextBlock(<Inline>[
              const TextRun(
                '测试中对比了素宣、松烟、玄漆三套中国传统色主题，在异形屏挖孔与矮屏软键盘下都保持清晰的视觉呼吸感。',
              ),
            ]),
          ]),
          rawHtml: '<p>首楼正文</p>',
          contentHash: 'h1',
          authorPreview: const AuthorPreview(
            userId: 'u1',
            username: 'alice_lab',
            userGroup: '高级会员',
            postCount: 618,
            credits: 1240,
          ),
        ),
        Post(
          id: 'p2',
          sortKey: 2,
          floor: 2,
          authorId: 'u2',
          authorName: 'bob_hw',
          postedAt: now.subtract(const Duration(hours: 2)),
          content: Content(<Block>[
            TextBlock(<Inline>[
              const TextRun(
                '二楼实测补充：右侧滑出 AI 对照抽屉点击 [#2] 芯片时，直接高亮左栏原楼而不收起 AI 抽屉，左看原文右看脉络非常顺手。',
              ),
            ]),
          ]),
          rawHtml: '<p>二楼实测补充</p>',
          contentHash: 'h2',
          authorPreview: const AuthorPreview(
            userId: 'u2',
            username: 'bob_hw',
            userGroup: '资深玩家',
            postCount: 412,
            credits: 980,
          ),
        ),
        Post(
          id: 'p3',
          sortKey: 3,
          floor: 3,
          authorId: 'u3',
          authorName: 'carol',
          postedAt: now.subtract(const Duration(hours: 1)),
          content: Content(<Block>[
            TextBlock(<Inline>[
              const TextRun('三楼跟进：竖屏看到一半横过来自动进入双栏续读，再转回竖屏也停留在当前楼层，没有丢帖。'),
            ]),
          ]),
          rawHtml: '<p>三楼跟进</p>',
          contentHash: 'h3',
        ),
      ],
    );
  }

  @override
  Future<UserProfile> fetchUserProfile(
    String userId, {
    ForumCancellation? cancellation,
  }) async => UserProfile(
    userId: userId,
    username: userId == 'u2' ? 'bob_hw' : 'alice_lab',
    userGroup: '资深玩家',
    postCount: 412,
    credits: 980,
    registeredAt: DateTime.utc(2016, 5, 12),
    fetchedAt: DateTime.now().toUtc(),
  );

  @override
  Future<UserThreadsPage> fetchUserThreads(
    String userId, {
    int page = 1,
    String? pagePath,
    ForumCancellation? cancellation,
  }) async => UserThreadsPage(
    userId: userId,
    page: page,
    totalPages: 1,
    totalCount: 1,
    items: const <UserThreadItem>[],
  );
  @override
  Uri userProfileWebUri(String userId) =>
      Uri.parse('https://www.4d4y.com/forum/space.php?uid=$userId');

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

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Dual-Platform Mobile Landscape Plan B & Linux Desktop Walkthrough', (
    tester,
  ) async {
    final captureKey = GlobalKey();
    final isAndroid = Platform.isAndroid;
    final outDir = Directory(
      isAndroid
          ? '/data/local/tmp/dejavu_landscape_wt'
          : '/tmp/dejavu_landscape_wt_linux',
    );
    try {
      if (!outDir.existsSync()) outDir.createSync(recursive: true);
    } catch (_) {}

    Future<void> settle([int ms = 450]) async {
      await tester.pump();
      await Future<void>.delayed(Duration(milliseconds: ms));
      await tester.pumpAndSettle();
    }

    Future<void> snap(String name) async {
      await settle(300);
      try {
        final ro = captureKey.currentContext?.findRenderObject();
        if (ro is RenderRepaintBoundary) {
          final img = await ro.toImage(pixelRatio: 1.0);
          final data = await img.toByteData(format: ui.ImageByteFormat.png);
          img.dispose();
          if (data != null) {
            final dir = isAndroid
                ? Directory('/sdcard/Download/dejavu_landscape_wt')
                : outDir;
            if (!dir.existsSync()) dir.createSync(recursive: true);
            final f = File('${dir.path}/$name.png');
            await f.writeAsBytes(data.buffer.asUint8List());
            debugPrint('LANDSCAPE_WT_SAVED:${f.path}');
          }
        }
      } catch (e) {
        debugPrint('LANDSCAPE_WT_SNAP_ERR:$name:$e');
      }
    }

    SharedPreferences.setMockInitialValues(<String, Object>{
      'themePreference': 'xuanPaper',
      'resumeReadingPosition': true,
    });
    final prefs = await SharedPreferences.getInstance();
    final tmp = Directory.systemTemp.createTempSync('dejavu_landscape_wt_');
    final db = DejavuDatabase(NativeDatabase.memory());
    final adapter = _WalkthroughAdapter();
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
    await deps.summaryStore.save(
      StoredSummary(
        siteId: '4d4y',
        threadId: '100',
        mode: SummaryMode.general.first,
        summaryMd:
            '### 核心脉络\n\n- 首楼验证手机横屏 `680px` 黄金测度与左侧安全区微轨 [1]。\n- 二楼指出右侧 AI 对照抽屉点击引用直接高亮左栏原楼 [2]。\n- 三楼补充竖横双向旋转保留阅读楼层不丢帖 [3]。',
        coveredUntilSortKey: 3,
        coveredPostCount: 3,
        postIdsBySequence: const <int, String>{1: 'p1', 2: 'p2', 3: 'p3'},
        model: 'gpt-walkthrough',
        promptVersion: 1,
        createdAt: DateTime.now().toUtc(),
      ),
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
    addTearDown(() async {
      if (isAndroid) {
        await SystemChrome.setPreferredOrientations(<DeviceOrientation>[]);
      }
      container.dispose();
      scheduler.close();
      await db.close();
      await adapter.close();
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    if (isAndroid) {
      // 1. Android Landscape Login Page
      await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
        DeviceOrientation.landscapeLeft,
      ]);
      await tester.pumpWidget(
        RepaintBoundary(
          key: captureKey,
          child: UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: DejavuThemeFactory.materialTheme(
                DejavuThemeTokens.xuanPaper,
              ),
              home: LoginPage(onAuthenticated: () {}),
            ),
          ),
        ),
      );
      await settle(600);
      expect(find.byKey(const Key('login_landscape_split')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await snap('01_android_login_landscape');

      // 2. Portrait -> open thread 100 -> rotate to Landscape dual-pane!
      await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
        DeviceOrientation.portraitUp,
      ]);
      await tester.pumpWidget(
        RepaintBoundary(
          key: captureKey,
          child: UncontrolledProviderScope(
            container: container,
            child: const DejavuApp(
              initialLocation: '/',
              enableWindowControls: false,
            ),
          ),
        ),
      );
      await settle(700);
      await tester.tap(find.byKey(const ValueKey('feed_100')));
      await settle(600);
      expect(find.textContaining('首楼正文'), findsOneWidget);
      await snap('02_android_portrait_reader');

      // Rotate to Landscape -> verify auto migration into dual-pane!
      await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
        DeviceOrientation.landscapeLeft,
      ]);
      await settle(900);
      expect(find.byType(DejavuDesktopTitleBar), findsNothing);
      expect(find.byKey(const Key('touch_side_rail')), findsOneWidget);
      expect(container.read(selectedThreadProvider)?.threadId, '100');
      expect(find.textContaining('首楼正文'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await snap('03_android_landscape_dual_pane');

      // 3. One-tap Full-Width 680px Focus Mode
      await tester.tap(find.byKey(const Key('reader_focus_expand_btn')));
      await settle(500);
      expect(container.read(readerFocusExpandedProvider), isTrue);
      expect(tester.takeException(), isNull);
      await snap('04_android_landscape_focus_680px');
      await tester.tap(find.byKey(const Key('reader_focus_expand_btn')));
      await settle(500);

      // 4. Right-Side AI Reference Drawer + [#2] live citation jump keeping drawer open
      await tester.tap(find.byKey(const Key('reader_ai_button')));
      await settle(500);
      expect(find.byKey(const Key('ai_side_overlay_drawer')), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('ai_side_overlay_drawer')),
          matching: find.text('#1'),
        ),
      );
      await settle(400);
      expect(find.byKey(const Key('ai_side_overlay_drawer')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await snap('05_android_landscape_ai_drawer');
      container.read(aiSidePaneOpenProvider.notifier).set(false);
      await settle(400);

      // 5. Right-Side Aa Typography Drawer
      await tester.tap(find.text('Aa'));
      await settle(500);
      expect(find.byKey(const Key('aa_landscape_side_drawer')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await snap('06_android_landscape_aa_drawer');
      await tester.tapAt(const Offset(120, 200));
      await settle(400);

      // 6. Member Dossier Right-Side Drawer
      await tester.tap(find.byKey(const ValueKey('floor_avatar_p1')));
      await settle(600);
      expect(
        find.byKey(const Key('member_dossier_desktop_drawer')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await snap('07_android_landscape_member_dossier');
      await tester.tapAt(const Offset(100, 200));
      await settle(400);

      // 7. Full-Screen Compact New-Thread Composer
      await tester.tap(find.byKey(const Key('feed_new_thread_button')));
      await settle(500);
      expect(
        find.byKey(const Key('landscape_new_thread_composer_page')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await snap('08_android_landscape_composer');
      await tester.tap(find.byKey(const Key('landscape_composer_cancel_btn')));
      await settle(400);

      // 8. Full-Screen Compact Unified Search
      await tester.tap(find.byKey(const Key('touch_rail_search_button')));
      await settle(500);
      expect(find.byKey(const Key('unified_search_input')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await snap('09_android_landscape_search');
      await tester.tap(find.byKey(const Key('unified_search_back_btn')));
      await settle(400);

      // 9. AI Daily Hub single-row 42px fused masthead
      container.read(activeNavTabProvider.notifier).set(1);
      await settle(500);
      final fused = find.byKey(const Key('hub_landscape_fused_masthead'));
      expect(fused, findsOneWidget);
      expect(tester.getSize(fused).height, lessThanOrEqualTo(44.0));
      expect(tester.takeException(), isNull);
      await snap('10_android_landscape_daily_hub');

      // 10. Settings & Side-by-Side Typography Studio
      container.read(activeNavTabProvider.notifier).set(2);
      container
          .read(meWorkspaceSectionProvider.notifier)
          .set(MeWorkspaceSection.appearance);
      await settle(600);
      expect(
        find.byKey(const Key('typography_side_by_side_studio')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await snap('11_android_landscape_typography_studio');

      // 11. Dark Themes (SongYan & XuanQi) in Landscape Dual-Pane + AI Drawer
      container.read(activeNavTabProvider.notifier).set(0);
      await container
          .read(appSettingsProvider.notifier)
          .updateAppearance(themePreference: DejavuThemePreference.songYan);
      container.read(aiSidePaneOpenProvider.notifier).set(true);
      await settle(500);
      expect(tester.takeException(), isNull);
      await snap('12_android_landscape_songyan');

      await container
          .read(appSettingsProvider.notifier)
          .updateAppearance(themePreference: DejavuThemePreference.xuanQi);
      await settle(500);
      expect(tester.takeException(), isNull);
      await snap('13_android_landscape_xuanqi');

      // 12. Landscape -> Portrait Back-Rotation (stays on /thread/100!)
      await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
        DeviceOrientation.portraitUp,
      ]);
      await settle(900);
      expect(find.textContaining('首楼正文'), findsOneWidget);
      expect(container.read(aiSidePaneOpenProvider), isFalse);
      expect(container.read(readerFocusExpandedProvider), isFalse);
      expect(tester.takeException(), isNull);
      await snap('14_android_back_to_portrait_reader');
    } else {
      // Linux Desktop Zero-Regression Walkthrough
      await tester.pumpWidget(
        RepaintBoundary(
          key: captureKey,
          child: UncontrolledProviderScope(
            container: container,
            child: const DejavuApp(
              initialLocation: '/',
              enableWindowControls: false,
            ),
          ),
        ),
      );
      await settle(700);
      expect(find.byType(DejavuDesktopTitleBar), findsOneWidget);
      expect(find.byType(KeyCapBadge), findsWidgets);
      expect(find.byKey(const Key('touch_side_rail')), findsNothing);
      expect(tester.takeException(), isNull);
      await snap('01_linux_desktop_idle_cover');

      await tester.tap(find.byKey(const ValueKey('feed_100')));
      await settle(500);
      expect(find.byKey(const Key('reader_focus_expand_btn')), findsNothing);
      await tester.tap(find.byKey(const Key('reader_ai_button')));
      await settle(500);
      expect(tester.takeException(), isNull);
      await snap('02_linux_desktop_3pane_xuanpaper');

      await tester.tap(find.text('Aa'));
      await settle(400);
      expect(find.byKey(const Key('aa_desktop_popover_card')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await snap('03_linux_desktop_aa_popover');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(300);

      // AI Daily Hub Desktop (NOT phone-landscape fused bar)
      container.read(activeNavTabProvider.notifier).set(1);
      await settle(500);
      expect(
        find.byKey(const Key('hub_landscape_fused_masthead')),
        findsNothing,
      );
      expect(find.byKey(const Key('daily_date_nav_strip')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await snap('04_linux_desktop_daily_hub');

      // Settings & Typography Studio Desktop
      container.read(activeNavTabProvider.notifier).set(2);
      container
          .read(meWorkspaceSectionProvider.notifier)
          .set(MeWorkspaceSection.appearance);
      await settle(500);
      expect(tester.takeException(), isNull);
      await snap('05_linux_desktop_settings_appearance');

      // Dark Theme XuanQi on Desktop
      container.read(activeNavTabProvider.notifier).set(0);
      await container
          .read(appSettingsProvider.notifier)
          .updateAppearance(themePreference: DejavuThemePreference.xuanQi);
      await settle(500);
      expect(tester.takeException(), isNull);
      await snap('06_linux_desktop_3pane_xuanqi');
    }
  });
}
