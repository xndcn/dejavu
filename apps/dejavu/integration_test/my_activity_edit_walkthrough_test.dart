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
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ActivityEditWalkthroughAdapter
    implements EditableForumAdapter, MyActivityForumAdapter {
  _ActivityEditWalkthroughAdapter() {
    final now = DateTime.utc(2026, 12, 11, 10, 0);
    _threads = <ThreadSummary>[
      ThreadSummary(
        id: '3479930',
        boardId: '2',
        title: '双端验收：我的主题与编辑回帖全流程验证',
        typeLabel: '分享',
        authorName: 'dx3906',
        authorId: '699960',
        createdDate: DateTime.utc(2026, 12, 9),
        replyCount: 3,
        viewCount: 128,
        lastPostAt: now.subtract(const Duration(minutes: 12)),
        lastPosterName: '路人乙',
        hasImage: true,
      ),
      ThreadSummary(
        id: '3479931',
        boardId: '2',
        title: '他人发布的帖子（不应出现编辑菜单项）',
        authorName: 'other_member',
        authorId: '999999',
        createdDate: DateTime.utc(2026, 12, 10),
        replyCount: 5,
        viewCount: 80,
        lastPostAt: now.subtract(const Duration(hours: 2)),
        lastPosterName: 'other_member',
      ),
    ];

    _myThreads = <MyThreadEntry>[
      MyThreadEntry(
        threadId: '3479930',
        title: '双端验收：我的主题与编辑回帖全流程验证',
        boardId: '2',
        boardName: 'Discovery',
        status: MyActivityStatus.common,
        statusLabel: '正常',
        lastPosterName: '路人乙',
        lastPostAt: now.subtract(const Duration(minutes: 12)),
      ),
      MyThreadEntry(
        threadId: '3479800',
        title: '已关闭的历史出物主题（锁定不可编辑）',
        boardId: '6',
        boardName: 'Buy & Sell',
        status: MyActivityStatus.closed,
        statusLabel: '已关闭',
        lastPosterName: '买家甲',
        lastPostAt: now.subtract(const Duration(days: 5)),
        isLocked: true,
      ),
    ];

    _myPosts = <MyPostEntry>[
      MyPostEntry(
        postId: '75011019',
        threadId: '3479930',
        threadTitle: '双端验收：我的主题与编辑回帖全流程验证',
        boardId: '2',
        boardName: 'Discovery',
        excerpt: '美丽小废物 · 附带实拍图，支持增删附件与删楼确认。',
        status: MyActivityStatus.common,
        statusLabel: '正常',
        postedAt: now.subtract(const Duration(minutes: 35)),
      ),
      MyPostEntry(
        postId: '75011050',
        threadId: '3479931',
        threadTitle: '他人发布的帖子（不应出现编辑菜单项）',
        boardId: '2',
        boardName: 'Discovery',
        excerpt: '这条回帖来自本机撰写，命中 Markdown 源码可直接无损编辑。',
        status: MyActivityStatus.common,
        statusLabel: '正常',
        postedAt: now.subtract(const Duration(hours: 1)),
      ),
    ];

    _postsByThread = <String, List<Post>>{
      '3479930': <Post>[
        Post(
          id: '75008004',
          sortKey: 1,
          floor: 1,
          authorName: 'dx3906',
          authorId: '699960',
          postedAt: now.subtract(const Duration(days: 2)),
          rawHtml: '<p>这是首楼正文，可通过长按或右键菜单进入编辑。</p>',
          contentHash: 'h_75008004',
          canEdit: true,
          content: Content(<Block>[
            TextBlock(const <Inline>[
              TextRun('这是首楼正文，正文与楼层头中不显示内联编辑按钮，长按/右键楼层头可调出编辑入口。'),
            ]),
          ]),
        ),
        Post(
          id: '75011019',
          sortKey: 2,
          floor: 2,
          authorName: 'dx3906',
          authorId: '699960',
          postedAt: now.subtract(const Duration(minutes: 35)),
          rawHtml: '<p>美丽小废物</p>',
          contentHash: 'h_75011019',
          canEdit: true,
          content: Content(<Block>[
            TextBlock(const <Inline>[TextRun('美丽小废物 · 附带实拍图，支持增删附件与删楼确认。')]),
          ]),
        ),
        Post(
          id: '75011020',
          sortKey: 3,
          floor: 3,
          authorName: '路人乙',
          authorId: '888888',
          postedAt: now.subtract(const Duration(minutes: 12)),
          rawHtml: '<p>他人回帖楼层，不可编辑。</p>',
          contentHash: 'h_75011020',
          canEdit: false,
          content: Content(<Block>[
            TextBlock(const <Inline>[TextRun('他人回帖楼层，长按或右键不应出现编辑入口。')]),
          ]),
        ),
      ],
      '3479931': <Post>[
        Post(
          id: '75011049',
          sortKey: 1,
          floor: 1,
          authorName: 'other_member',
          authorId: '999999',
          postedAt: now.subtract(const Duration(hours: 3)),
          rawHtml: '<p>他人的首楼</p>',
          contentHash: 'h_75011049',
          canEdit: false,
          content: Content(<Block>[
            TextBlock(const <Inline>[TextRun('他人的首楼内容。')]),
          ]),
        ),
        Post(
          id: '75011050',
          sortKey: 2,
          floor: 2,
          authorName: 'dx3906',
          authorId: '699960',
          postedAt: now.subtract(const Duration(hours: 1)),
          rawHtml: '<p>我的回帖</p>',
          contentHash: 'h_75011050',
          canEdit: true,
          content: Content(<Block>[
            TextBlock(const <Inline>[
              TextRun('这条回帖来自本机撰写，命中 Markdown 源码可直接无损编辑。'),
            ]),
          ]),
        ),
      ],
    };
  }

  late final List<ThreadSummary> _threads;
  late List<MyThreadEntry> _myThreads;
  late List<MyPostEntry> _myPosts;
  late final Map<String, List<Post>> _postsByThread;
  final List<EditPostRequest> submittedEdits = <EditPostRequest>[];

  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{
    ForumCapability.posting,
    ForumCapability.myActivity,
    ForumCapability.editing,
  };
  @override
  Stream<SessionState> get sessionChanges => const Stream<SessionState>.empty();
  @override
  Future<Session> login(LoginRequest request) async => Session(
    siteId: '4d4y',
    userId: '699960',
    username: request.username,
    restoredAt: DateTime.utc(2026, 12, 11),
  );
  @override
  Future<Session?> restoreSession() async => Session(
    siteId: '4d4y',
    userId: '699960',
    username: 'dx3906',
    restoredAt: DateTime.utc(2026, 12, 11),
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
    final posts = _postsByThread[threadId] ?? _postsByThread['3479930']!;
    final title = _threads
        .where((t) => t.id == threadId)
        .map((t) => t.title)
        .firstOrNull;
    return ThreadPage(
      threadId: threadId,
      boardId: '2',
      title: title ?? '双端验收主题',
      page: 1,
      totalPages: 1,
      posts: posts,
    );
  }

  @override
  Future<MyThreadsPage> fetchMyThreads({
    int page = 1,
    String? pagePath,
    ForumCancellation? cancellation,
  }) async => MyThreadsPage(items: _myThreads, page: page, totalPages: 1);

  @override
  Future<MyPostsPage> fetchMyPosts({
    int page = 1,
    String? pagePath,
    ForumCancellation? cancellation,
  }) async => MyPostsPage(items: _myPosts, page: page, totalPages: 1);

  @override
  Future<ComposeFormSpec> prepareNewThread(
    String boardId, {
    ForumCancellation? cancellation,
  }) async => ComposeFormSpec(
    formhash: '00000000',
    posttime: '1765400000',
    boardId: boardId,
    uploadUid: '699960',
    uploadHash: 'deadbeef',
  );

  @override
  Future<ComposeFormSpec> prepareReply(
    String threadId, {
    String? boardId,
    String? targetPostId,
    ReplyTargetMode? mode,
    ForumCancellation? cancellation,
  }) async => ComposeFormSpec(
    formhash: '00000000',
    posttime: '1765400000',
    boardId: boardId ?? '2',
    threadId: threadId,
    uploadUid: '699960',
    uploadHash: 'deadbeef',
  );

  @override
  Future<ComposeFormSpec> prepareEditPost({
    required String threadId,
    required String postId,
    String? boardId,
    int page = 1,
    ForumCancellation? cancellation,
  }) async {
    final isFirst = postId == '75008004';
    if (postId == '75011050') {
      return ComposeFormSpec(
        formhash: '00000000',
        posttime: '1765400000',
        boardId: boardId ?? '2',
        threadId: threadId,
        postId: postId,
        page: page,
        isFirstPost: false,
        canDelete: true,
        prefilledMessage: '这条回帖来自本机撰写，支持 [b]Markdown[/b] 无损编辑。',
        uploadUid: '699960',
        uploadHash: 'deadbeef',
      );
    }
    return ComposeFormSpec(
      formhash: '00000000',
      posttime: '1765400000',
      boardId: boardId ?? '2',
      threadId: threadId,
      postId: postId,
      page: page,
      isFirstPost: isFirst,
      initialSubject: isFirst ? '双端验收：我的主题与编辑回帖全流程验证' : '',
      initialTypeId: isFirst ? '12' : null,
      availableTypes: isFirst
          ? const <BoardThreadType>[
              BoardThreadType(id: '12', name: '分享'),
              BoardThreadType(id: '15', name: '讨论'),
            ]
          : const <BoardThreadType>[],
      canDelete: true,
      prefilledMessage: isFirst
          ? '这是首楼正文，可通过长按或右键菜单进入编辑。'
          : '美丽小废物\n\n[attachimg]6185227[/attachimg]',
      existingAttachments: isFirst
          ? const <ExistingPostAttachment>[]
          : const <ExistingPostAttachment>[
              ExistingPostAttachment(
                aid: '6185227',
                filename: 'Smug_AI_Passport_Sticker.jpg',
                isImage: true,
              ),
              ExistingPostAttachment(
                aid: '6185228',
                filename: 'manual_spec_v2.pdf',
                isImage: false,
              ),
            ],
      uploadUid: '699960',
      uploadHash: 'deadbeef',
    );
  }

  @override
  Future<UploadedAttachment> uploadImage(
    UploadImageRequest request, {
    TransferProgressCallback? onProgress,
    ForumCancellation? cancellation,
  }) async => const UploadedAttachment(aid: '6185999', isImage: true);

  @override
  Future<PostSubmitResult> createReply(
    ReplyRequest request, {
    ForumCancellation? cancellation,
  }) async => PostSubmitResult(threadId: request.threadId, postId: '75099999');

  @override
  Future<PostSubmitResult> createThread(
    CreateThreadRequest request, {
    ForumCancellation? cancellation,
  }) async => const PostSubmitResult(threadId: '3499999', postId: '75099998');

  @override
  Future<PostSubmitResult> editPost(
    EditPostRequest request, {
    ForumCancellation? cancellation,
  }) async {
    submittedEdits.add(request);
    if (request.deletePost) {
      _myPosts = _myPosts.where((p) => p.postId != request.postId).toList();
      return PostSubmitResult(
        threadId: request.threadId,
        postId: request.postId,
        boardId: request.boardId,
        deleted: true,
        message: '回帖已删除',
      );
    }
    _myPosts = _myPosts
        .map(
          (p) => p.postId == request.postId
              ? MyPostEntry(
                  postId: p.postId,
                  threadId: p.threadId,
                  threadTitle: p.threadTitle,
                  boardId: p.boardId,
                  boardName: p.boardName,
                  excerpt: request.body,
                  status: p.status,
                  statusLabel: p.statusLabel,
                  postedAt: p.postedAt,
                  isLocked: p.isLocked,
                )
              : p,
        )
        .toList();
    return PostSubmitResult(
      threadId: request.threadId,
      postId: request.postId,
      boardId: request.boardId,
      page: request.page,
      message: '帖子编辑成功',
    );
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

  testWidgets('Plan C My Activity + Post Edit Dual-Platform Walkthrough', (
    tester,
  ) async {
    final captureKey = GlobalKey();
    final isAndroid = Platform.isAndroid;
    final outDir = isAndroid
        ? Directory('${Directory.systemTemp.path}/dejavu_act_snaps')
        : Directory('/tmp/dejavu_activity_walkthrough_linux');
    try {
      if (outDir.existsSync()) outDir.deleteSync(recursive: true);
      outDir.createSync(recursive: true);
    } catch (_) {}

    Future<void> snap(String name) async {
      await tester.pump(const Duration(milliseconds: 220));
      if (isAndroid) {
        debugPrint('ACTIVITY_WALKTHROUGH_SAVED:/android/$name.png');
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
            debugPrint('ACTIVITY_WALKTHROUGH_SAVED:${f.path}');
          }
        }
      } catch (e) {
        debugPrint('ACTIVITY_WALKTHROUGH_SNAP_ERR:$name:$e');
      }
    }

    SharedPreferences.setMockInitialValues(<String, Object>{
      'themePreference': 'xuanPaper',
      'ocr.guidePromptSeen': true,
      'semantic.guidePromptSeen': true,
    });
    final prefs = await SharedPreferences.getInstance();
    final tmp = Directory.systemTemp.createTempSync('dejavu_act_wt_');
    final db = DejavuDatabase(NativeDatabase.memory());
    final adapter = _ActivityEditWalkthroughAdapter();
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

    // Seed local Markdown source for post 75011050 + an edit draft so all 3 tabs have rich real state.
    await deps.myActivityStore.saveAuthoredSource(
      siteId: '4d4y',
      postId: '75011050',
      threadId: '3479931',
      markdownBody: '这条回帖来自本机撰写，支持 **Markdown** 无损编辑。',
      bbcodeHash: MyActivityStore.normalizeAndHashBbcode(
        '这条回帖来自本机撰写，支持 [b]Markdown[/b] 无损编辑。',
      ),
    );
    await deps.composeDraftStore.upsertDraft(
      ComposeDraft(
        id: ComposeDraft.editPostDraftId('4d4y', '75008004'),
        siteId: '4d4y',
        kind: ComposeDraftKind.editPost,
        boardId: '2',
        boardName: 'Discovery',
        threadId: '3479930',
        threadTitle: '双端验收：我的主题与编辑回帖全流程验证',
        subject: '双端验收：我的主题与编辑回帖全流程验证（草稿修订）',
        markdownBody: '首楼草稿修改未提交正文。',
        target: const ComposeTarget(
          postId: '75008004',
          authorName: 'dx3906',
          floor: 1,
        ),
        updatedAt: DateTime.utc(2026, 12, 11, 9, 55),
        createdAt: DateTime.utc(2026, 12, 11, 9, 50),
      ),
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
      try {
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      } catch (_) {}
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
    await tester.pumpAndSettle(const Duration(milliseconds: 500));

    // 1. Feed check: verify NO inline edit button on feed rows, but context/long-press menu shows "编辑主题" only for own thread.
    final ownFeedRow = find.textContaining('双端验收：我的主题与编辑回帖全流程验证');
    expect(ownFeedRow, findsWidgets);
    expect(find.text('编辑主题'), findsNothing);
    expect(find.text('编辑此楼'), findsNothing);
    await snap('01_feed_no_inline_edit');

    if (isAndroid) {
      await tester.longPress(ownFeedRow.first);
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('feed_sheet_edit_thread')), findsOneWidget);
      await snap('02_feed_longpress_menu_with_edit');
      await tester.tap(find.text('打开帖子'));
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
    } else {
      final pos = tester.getCenter(ownFeedRow.first);
      final gesture = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.addPointer(location: pos);
      await gesture.down(pos);
      await gesture.up();
      await gesture.removePointer();
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      expect(find.text('编辑主题'), findsOneWidget);
      await snap('02_feed_context_menu_with_edit');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle(const Duration(milliseconds: 250));
      await tester.tap(ownFeedRow.first);
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
    }

    // 2. Own thread in Reader: verify NO inline edit button, and long-press/right-click on own floor header shows edit action.
    final opHeader = find.byKey(
      const ValueKey<String>('floor_header_75008004'),
    );
    for (var i = 0; i < 20 && opHeader.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('编辑此主题'), findsNothing);
    expect(find.text('编辑此楼'), findsNothing);
    expect(opHeader, findsOneWidget);
    if (isAndroid) {
      await tester.longPress(opHeader);
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('floor_sheet_edit_post')), findsOneWidget);
      expect(find.text('编辑此主题'), findsOneWidget);
      await snap('03_reader_longpress_menu_with_edit');
      Navigator.of(
        tester.element(find.byKey(const Key('floor_sheet_edit_post'))),
      ).pop();
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      // Verify other user's floor does NOT show edit action
      final otherHeader = find.byKey(
        const ValueKey<String>('floor_header_75011020'),
      );
      if (otherHeader.evaluate().isNotEmpty) {
        await tester.ensureVisible(otherHeader);
        await tester.pumpAndSettle(const Duration(milliseconds: 200));
        await tester.longPress(otherHeader);
        await tester.pumpAndSettle(const Duration(milliseconds: 300));
        expect(find.byKey(const Key('floor_sheet_edit_post')), findsNothing);
        Navigator.of(tester.element(find.text('复制本楼纯文本'))).pop();
        await tester.pumpAndSettle(const Duration(milliseconds: 300));
      }
      // Return from reader on mobile
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle(const Duration(milliseconds: 350));
    } else {
      final pos = tester.getCenter(opHeader);
      final gesture = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.addPointer(location: pos);
      await gesture.down(pos);
      await gesture.up();
      await gesture.removePointer();
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      expect(find.text('编辑此主题'), findsOneWidget);
      await snap('03_reader_context_menu_with_edit');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle(const Duration(milliseconds: 250));
    }

    // 3. Switch to "我的" Tab -> inspect 3 asset cards (收藏 / 发言 / 足迹) & enter "发言"
    container.read(activeNavTabProvider.notifier).set(2);
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    await snap('04_me_dossier_three_cards_xuanPaper');

    if (isAndroid) {
      expect(find.byKey(const Key('me_asset_card_activity')), findsOneWidget);
      await tester.tap(find.byKey(const Key('me_asset_card_activity')));
    } else {
      expect(find.byKey(const Key('me_menu_activity')), findsOneWidget);
      await tester.tap(find.byKey(const Key('me_menu_activity')));
    }
    await tester.pumpAndSettle(const Duration(milliseconds: 450));

    // Verify 3 tabs in "发言"
    expect(find.byKey(const Key('activity_tab_threads')), findsOneWidget);
    expect(find.byKey(const Key('activity_tab_posts')), findsOneWidget);
    expect(find.byKey(const Key('activity_tab_drafts')), findsOneWidget);
    expect(find.text('已关闭的历史出物主题（锁定不可编辑）'), findsOneWidget);
    await snap('05_activity_threads_xuanPaper');

    // Switch to Tab 1 ("已发回帖")
    await tester.tap(find.byKey(const Key('activity_tab_posts')));
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    expect(find.textContaining('美丽小废物'), findsOneWidget);
    expect(find.text('MD 源码'), findsOneWidget);
    await snap('06_activity_posts_xuanPaper');

    // Open in-page find bar & test Escape / Back peeling
    await tester.tap(find.byKey(const Key('activity_find_toggle_btn')));
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    expect(find.byKey(const Key('activity_search_field')), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('activity_search_field')),
      'Markdown',
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    expect(find.textContaining('美丽小废物'), findsNothing);
    expect(find.textContaining('本机撰写'), findsOneWidget);
    await tester.tap(find.byKey(const Key('activity_search_clear')));
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    await tester.tap(find.byKey(const Key('activity_search_close')));
    await tester.pumpAndSettle(const Duration(milliseconds: 250));

    // Switch to Tab 2 ("本地草稿")
    await tester.tap(find.byKey(const Key('activity_tab_drafts')));
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    expect(find.text('编辑草稿'), findsOneWidget);
    await snap('07_activity_drafts_xuanPaper');

    // Back to Tab 1 -> open Edit Post modal on 75011019 (BBCode mode + existing attachments)
    await tester.tap(find.byKey(const Key('activity_tab_posts')));
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    await tester.tap(
      find.byKey(const ValueKey<String>('my_post_edit_75011019')),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 450));

    expect(
      find.byKey(const Key('composer_edit_source_banner')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('composer_existing_attachments_bar')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('existing_att_chip_6185227')), findsOneWidget);
    expect(find.byKey(const Key('existing_att_chip_6185228')), findsOneWidget);
    await snap('08_edit_composer_existing_attachments_xuanPaper');

    // Mark image 6185227 for deletion, modify text, save
    await tester.tap(find.byKey(const Key('existing_att_toggle_del_6185227')));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.textContaining('保存时将删除 1 项'), findsOneWidget);
    await snap('09_edit_composer_marked_delete_att');

    await tester.enterText(
      find.byKey(const Key('composer_markdown_input')),
      '验收修改后的回帖正文（已删 1 个旧图）',
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const Key('composer_submit_button')));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));

    expect(adapter.submittedEdits.length, 1);
    expect(
      adapter.submittedEdits.single.deleteAttachmentIds,
      contains('6185227'),
    );
    expect(adapter.submittedEdits.single.deletePost, isFalse);

    // Re-open edit modal in Song Yan (松烟) dark theme -> verify delete two-step confirmation
    await container
        .read(appSettingsProvider.notifier)
        .updateAppearance(themePreference: DejavuThemePreference.songYan);
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    await snap('10_activity_posts_songYan');

    await tester.tap(
      find.byKey(const ValueKey<String>('my_post_edit_75011019')),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 450));
    await snap('11_edit_composer_songYan');

    await tester.tap(find.byKey(const Key('composer_delete_post_btn')));
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    expect(find.text('确认删除此楼回帖？'), findsOneWidget);
    await snap('12_delete_post_confirm_songYan');

    await tester.tap(find.byKey(const Key('composer_confirm_delete_post_btn')));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    expect(adapter.submittedEdits.length, 2);
    expect(adapter.submittedEdits.last.deletePost, isTrue);

    // Switch to Xuan Qi (玄漆) dark theme -> verify remaining posts & Me dossier count sync
    await container
        .read(appSettingsProvider.notifier)
        .updateAppearance(themePreference: DejavuThemePreference.xuanQi);
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    await snap('13_activity_posts_xuanQi');

    // Open Markdown-source post 75011050 to verify lossless Markdown mode banner in Xuan Qi
    await tester.tap(
      find.byKey(const ValueKey<String>('my_post_edit_75011050')),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 450));
    expect(find.textContaining('已命中本机 Markdown 源码'), findsOneWidget);
    await snap('14_edit_composer_markdown_lossless_xuanQi');

    // Close edit modal cleanly
    if (isAndroid) {
      Navigator.of(
        tester.element(
          find.byKey(const Key('mobile_edit_post_composer_sheet')),
        ),
      ).pop();
    } else {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    }
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(tester.takeException(), isNull);
  });
}
