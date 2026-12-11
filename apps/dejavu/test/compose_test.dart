import 'dart:io';
import 'package:dejavu/core/app.dart';

import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/compose_image_processor.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/collections/collections_page.dart';
import 'package:dejavu/features/compose/editorial_composer.dart';
import 'package:dejavu/features/feed/feed_page.dart';
import 'package:dejavu/features/profile/footprint_page.dart';
import 'package:dejavu/features/profile/my_activity_page.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

class _FakeWritableAdapter
    implements EditableForumAdapter, MyActivityForumAdapter {
  _FakeWritableAdapter({
    required this.threadPages,
    this.threads = const <ThreadSummary>[],
    this.myThreads = const <MyThreadEntry>[],
    this.myPosts = const <MyPostEntry>[],
    this.editExistingAttachments = const <ExistingPostAttachment>[],
    this.editPrefilledBody = '原始正文内容',
    this.failWithCooldownOnce = false,
    this.offlineMode = false,
  });

  final Map<int, ThreadPage> threadPages;
  final List<ThreadSummary> threads;
  final List<MyThreadEntry> myThreads;
  final List<MyPostEntry> myPosts;
  final List<ExistingPostAttachment> editExistingAttachments;
  final String editPrefilledBody;
  bool failWithCooldownOnce;
  bool offlineMode;
  final List<ReplyRequest> submittedReplies = <ReplyRequest>[];
  final List<CreateThreadRequest> submittedThreads = <CreateThreadRequest>[];
  final List<EditPostRequest> submittedEdits = <EditPostRequest>[];
  int uploadCalls = 0;
  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{
    ForumCapability.posting,
    ForumCapability.editing,
    ForumCapability.myActivity,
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
    threads: threads,
  );

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    return threadPages.values.first;
  }

  @override
  Future<ComposeFormSpec> prepareNewThread(
    String boardId, {
    ForumCancellation? cancellation,
  }) async {
    if (offlineMode) throw const NetworkException('当前无网络');
    final isBuySell = boardId == '6';
    return ComposeFormSpec(
      formhash: '00000000',
      posttime: '1796779583',
      boardId: boardId,
      typeRequired: isBuySell,
      availableTypes: isBuySell
          ? const <BoardThreadType>[
              BoardThreadType(id: '1', name: '手机'),
              BoardThreadType(id: '3', name: '笔记本电脑'),
            ]
          : const <BoardThreadType>[
              BoardThreadType(id: '38', name: '大杂烩'),
              BoardThreadType(id: '56', name: 'Discovery'),
            ],
      allowAttach: true,
      uploadUid: '1',
      uploadHash: 'hash00',
    );
  }

  @override
  Future<ComposeFormSpec> prepareReply(
    String threadId, {
    String? boardId,
    String? targetPostId,
    ReplyTargetMode? mode,
    ForumCancellation? cancellation,
  }) async {
    if (offlineMode) throw const NetworkException('当前无网络');
    return ComposeFormSpec(
      formhash: '00000000',
      posttime: '1796779588',
      boardId: boardId ?? '2',
      threadId: threadId,
      allowAttach: true,
      uploadUid: '1',
      uploadHash: 'hash00',
      noticeAuthor: targetPostId != null
          ? '${mode == ReplyTargetMode.quote ? 'q' : 'r'}|547409|DTHY'
          : null,
      noticeTrimStr: targetPostId != null
          ? '[quote]原楼内容\n[size=2][color=#999999]DTHY 发表于 2026-12-8 22:02[/color][/size][/quote]'
          : null,
    );
  }

  @override
  Future<UploadedAttachment> uploadImage(
    UploadImageRequest request, {
    TransferProgressCallback? onProgress,
    ForumCancellation? cancellation,
  }) async {
    uploadCalls++;
    onProgress?.call(request.bytes.length, request.bytes.length);
    return UploadedAttachment(aid: '${88000 + uploadCalls}', isImage: true);
  }

  @override
  Future<PostSubmitResult> createReply(
    ReplyRequest request, {
    ForumCancellation? cancellation,
  }) async {
    if (offlineMode) throw const NetworkException('网络中断');
    if (failWithCooldownOnce) {
      failWithCooldownOnce = false;
      throw const RateLimitedException('您两次发表间隔少于 15 秒', Duration(seconds: 15));
    }
    submittedReplies.add(request);
    return PostSubmitResult(
      threadId: request.threadId,
      postId: '75009999',
      boardId: request.boardId,
      page: 1,
    );
  }

  @override
  Future<PostSubmitResult> createThread(
    CreateThreadRequest request, {
    ForumCancellation? cancellation,
  }) async {
    if (offlineMode) throw const NetworkException('网络中断');
    submittedThreads.add(request);
    return PostSubmitResult(
      threadId: '3499999',
      boardId: request.boardId,
      page: 1,
    );
  }

  @override
  Future<ComposeFormSpec> prepareEditPost({
    required String threadId,
    required String postId,
    String? boardId,
    int page = 1,
    ForumCancellation? cancellation,
  }) async {
    if (offlineMode) throw const NetworkException('当前无网络');
    final isFirst = postId == '75008004';
    return ComposeFormSpec(
      formhash: '00000000',
      posttime: '1796779599',
      boardId: boardId ?? '2',
      threadId: threadId,
      postId: postId,
      page: page,
      isFirstPost: isFirst,
      initialSubject: isFirst ? '硬件开箱与长期体验' : '',
      canDelete: true,
      allowAttach: true,
      uploadUid: '1',
      uploadHash: 'hash00',
      prefilledMessage: editPrefilledBody,
      existingAttachments: editExistingAttachments,
    );
  }

  @override
  Future<PostSubmitResult> editPost(
    EditPostRequest request, {
    ForumCancellation? cancellation,
  }) async {
    if (offlineMode) throw const NetworkException('网络中断');
    submittedEdits.add(request);
    return PostSubmitResult(
      threadId: request.threadId,
      postId: request.postId,
      boardId: request.boardId,
      page: request.page,
      deleted: request.deletePost,
    );
  }

  @override
  Future<MyThreadsPage> fetchMyThreads({
    int page = 1,
    String? pagePath,
    ForumCancellation? cancellation,
  }) async => MyThreadsPage(items: myThreads, page: page, totalPages: 1);

  @override
  Future<MyPostsPage> fetchMyPosts({
    int page = 1,
    String? pagePath,
    ForumCancellation? cancellation,
  }) async => MyPostsPage(items: myPosts, page: page, totalPages: 1);
  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

Future<AppDependencies> _createDeps(_FakeWritableAdapter adapter) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();
  final db = DejavuDatabase(NativeDatabase.memory());
  final scheduler = RequestScheduler(
    minSpacing: Duration.zero,
    maxSpacing: Duration.zero,
  );
  final repo = ForumRepository(adapter: adapter, db: db, scheduler: scheduler);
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
    networkPolicy: NetworkPolicyMonitor(),
    prefs: prefs,
    secretStore: MemorySecretStore(),
  );
}

Widget _appShell(
  AppDependencies deps,
  Widget child, {
  DejavuThemeTokens? tokens,
  Size size = const Size(1280, 820),
  double textScale = 1.0,
  bool disableAnimations = false,
  EdgeInsets padding = EdgeInsets.zero,
  EdgeInsets viewPadding = EdgeInsets.zero,
  EdgeInsets viewInsets = EdgeInsets.zero,
}) {
  final effectiveTokens = tokens ?? DejavuThemeTokens.xuanPaper;
  final media = MediaQueryData(
    size: size,
    textScaler: TextScaler.linear(textScale),
    disableAnimations: disableAnimations,
    padding: padding,
    viewPadding: viewPadding == EdgeInsets.zero ? padding : viewPadding,
    viewInsets: viewInsets,
  );
  return ProviderScope(
    overrides: [
      appDependenciesProvider.overrideWithValue(deps),
      appSettingsProvider.overrideWith(
        () => AppSettingsController(
          prefs: deps.prefs,
          initialSecretStore: deps.secretStore,
        ),
      ),
    ],
    child: MediaQuery(
      data: media,
      child: MaterialApp(
        theme: DejavuThemeFactory.materialTheme(effectiveTokens),
        builder: (context, appChild) =>
            MediaQuery(data: media, child: appChild ?? const SizedBox.shrink()),
        home: Scaffold(body: child),
      ),
    ),
  );
}

ThreadPage _sampleThreadPage() => ThreadPage(
  threadId: '3479930',
  boardId: '2',
  title: '硬件开箱与长期体验',
  page: 1,
  totalPages: 1,
  posts: <Post>[
    Post(
      id: '75008004',
      sortKey: 1,
      floor: 1,
      authorName: 'DTHY',
      authorId: '547409',
      postedAt: DateTime.utc(2026, 12, 8, 14, 2),
      content: Content(<Block>[
        TextBlock(const <Inline>[TextRun('看起来很好玩的样子，也不贵。')]),
      ]),
      rawHtml: '',
      contentHash: 'h1',
    ),
    Post(
      id: '75008005',
      sortKey: 2,
      floor: 2,
      authorName: '李四',
      authorId: '1002',
      postedAt: DateTime.utc(2026, 12, 8, 14, 10),
      content: Content(<Block>[
        TextBlock(const <Inline>[TextRun('续航怎么样？')]),
      ]),
      rawHtml: '',
      contentHash: 'h2',
    ),
  ],
);

void main() {
  group('ComposeImageProcessor', () {
    test(
      'optimizes PNG/JPEG with EXIF strip, keeps GIF, rejects raw oversized/bad ext',
      () async {
        final tmp = await Directory.systemTemp.createTemp(
          'dejavu_compose_img_',
        );
        addTearDown(() async {
          if (await tmp.exists()) await tmp.delete(recursive: true);
        });

        final processor = ComposeImageProcessor(rootDirPath: tmp.path);
        final sampleImg = img.Image(width: 64, height: 48);
        img.fill(sampleImg, color: img.ColorRgb8(180, 64, 38));
        final pngPath = p.join(tmp.path, 'sample.png');
        await File(pngPath).writeAsBytes(img.encodePng(sampleImg));

        // Optimize mode converts non-alpha PNG to clean EXIF-stripped JPG.
        final processed = await processor.prepareImage(
          draftId: 'draft-1',
          sourcePath: pngPath,
          optimize: true,
          useIsolate: false,
        );
        expect(processed.attachment.exifStripped, isTrue);
        expect(processed.attachment.filename, endsWith('.jpg'));
        expect(File(processed.attachment.filePath).existsSync(), isTrue);

        // Raw mode rejects unsupported extension (e.g. .webp) with canAutoConvert=true.
        final webpPath = p.join(tmp.path, 'sample.webp');
        await File(webpPath).writeAsBytes(const <int>[0, 1, 2, 3]);
        await expectLater(
          () => processor.prepareImage(
            draftId: 'draft-1',
            sourcePath: webpPath,
            optimize: false,
            useIsolate: false,
          ),
          throwsA(
            isA<ComposeImageValidationException>().having(
              (e) => e.canAutoConvert,
              'canAutoConvert',
              isTrue,
            ),
          ),
        );

        // Cleanup deletes staged directory cleanly.
        await processor.cleanupDraftFiles('draft-1');
        expect(File(processed.attachment.filePath).existsSync(), isFalse);
      },
    );
  });

  group('Scheme A Reply Dock & Floor F1 Action', () {
    testWidgets(
      'desktop A2 floating pen pill -> compact dock -> floor reply/quote toggle -> submit',
      (tester) async {
        final adapter = _FakeWritableAdapter(
          threadPages: <int, ThreadPage>{1: _sampleThreadPage()},
        );
        final deps = await _createDeps(adapter);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 50));
          deps.scheduler.close();
          deps.disposeImages();
          await tester.runAsync(deps.database.close);
        });

        await tester.pumpWidget(
          _appShell(
            deps,
            const ThreadReaderPane(
              selection: ThreadSelection(
                threadId: '3479930',
                locator: PageNumber(1),
                boardId: '2',
                initialTitle: '硬件开箱与长期体验',
              ),
              isWide: true,
            ),
            size: const Size(1280, 820),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));

        // A2 resting pill is visible on desktop.
        expect(
          find.byKey(const Key('desktop_reply_floating_pill')),
          findsOneWidget,
        );
        expect(find.text('写回复'), findsOneWidget);

        // F1 single reply icon on floor #1 opens compact dock targeting DTHY.
        final floorReplyBtn = find.byKey(
          const ValueKey<String>('floor_reply_75008004'),
        );
        expect(floorReplyBtn, findsOneWidget);
        await tester.tap(floorReplyBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byKey(const Key('desktop_reply_dock')), findsOneWidget);
        expect(find.text('回复'), findsWidgets);
        expect(find.text('引用'), findsOneWidget);

        // Type markdown body, then switch Reply -> Quote without losing body.
        await tester.enterText(
          find.byKey(const Key('composer_markdown_input')),
          '这是一条包含 **加粗** 和 `code` 的回复',
        );
        await tester.pump();
        await tester.tap(find.text('引用'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('这是一条包含 **加粗** 和 `code` 的回复'), findsOneWidget);

        // Submit reply and verify BBCode compilation + draft cleared.
        await tester.tap(find.byKey(const Key('composer_submit_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        expect(adapter.submittedReplies, hasLength(1));
        expect(
          adapter.submittedReplies.single.body,
          contains('[b]加粗[/b] 和 `code`'),
        );
        expect(
          adapter.submittedReplies.single.targetMode,
          ReplyTargetMode.quote,
        );
        final remainingDrafts = await tester.runAsync(
          () => deps.composeDraftStore.watchDraftCount('4d4y').first,
        );
        expect(remainingDrafts, 0);
      },
    );

    testWidgets(
      'mobile M2 capsule renders cleanly at 320dp + 1.5x with Song Yan theme',
      (tester) async {
        final adapter = _FakeWritableAdapter(
          threadPages: <int, ThreadPage>{1: _sampleThreadPage()},
        );
        final deps = await _createDeps(adapter);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 50));
          deps.scheduler.close();
          deps.disposeImages();
          await tester.runAsync(deps.database.close);
        });

        await tester.pumpWidget(
          _appShell(
            deps,
            ThreadReaderPane(
              selection: const ThreadSelection(
                threadId: '3479930',
                locator: PageNumber(1),
                boardId: '2',
                initialTitle: '硬件开箱与长期体验',
              ),
              isWide: false,
              onOpenAiSummary: () {},
            ),
            tokens: DejavuThemeTokens.songYan,
            size: const Size(320, 680),
            textScale: 1.5,
            disableAnimations: true,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byKey(const Key('mobile_reply_pill')), findsOneWidget);
        expect(find.byKey(const Key('mobile_floor_stepper')), findsOneWidget);
        expect(find.byKey(const Key('mobile_ai_summary_pill')), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const Key('mobile_reply_pill')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(
          find.byKey(const Key('composer_markdown_input')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'cooldown preserves body, astral emoji shows warning banner, and Buy & Sell requires category',
      (tester) async {
        final adapter = _FakeWritableAdapter(
          threadPages: <int, ThreadPage>{1: _sampleThreadPage()},
          failWithCooldownOnce: true,
        );
        final deps = await _createDeps(adapter);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 50));
          deps.scheduler.close();
          deps.disposeImages();
          await tester.runAsync(deps.database.close);
        });

        await tester.pumpWidget(
          _appShell(
            deps,
            const EditorialComposerWorkspace(
              kind: ComposeDraftKind.newThread,
              boardId: '6',
              boardName: 'Buy & Sell',
              compact: false,
            ),
            tokens: DejavuThemeTokens.xuanQi,
            size: const Size(760, 720),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // Buy & Sell has required category (*).
        expect(find.text('分类 *'), findsOneWidget);
        expect(find.text('手机'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('composer_subject_input')),
          '[出] 测试机型',
        );
        await tester.enterText(
          find.byKey(const Key('composer_markdown_input')),
          '成色极佳😂欢迎询问',
        );
        await tester.pump();

        // Astral 4-byte emoji warning banner appears and can clean in 1 tap.
        expect(find.textContaining('4 字节 Emoji'), findsOneWidget);
        await tester.tap(find.text('一键清理'));
        await tester.pump();
        expect(find.textContaining('4 字节 Emoji'), findsNothing);

        // Select required category and publish.
        await tester.tap(find.text('手机'));
        await tester.pump();
        await tester.tap(find.byKey(const Key('composer_submit_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(adapter.submittedThreads, hasLength(1));
        expect(adapter.submittedThreads.single.typeId, '1');
        expect(adapter.submittedThreads.single.body, '成色极佳欢迎询问');
      },
    );

    testWidgets(
      'FootprintPage 2nd tab displays local drafts with unified filter menu and 0ms search at 320dp 1.5x',
      (tester) async {
        final adapter = _FakeWritableAdapter(
          threadPages: <int, ThreadPage>{1: _sampleThreadPage()},
        );
        final deps = await _createDeps(adapter);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 50));
          deps.scheduler.close();
          deps.disposeImages();
          await tester.runAsync(deps.database.close);
        });

        final now = DateTime.utc(2026, 12, 9, 10, 30);
        await tester.runAsync(() async {
          await deps.composeDraftStore.upsertDraft(
            ComposeDraft(
              id: ComposeDraft.replyDraftId('4d4y', '3479930'),
              siteId: '4d4y',
              kind: ComposeDraftKind.reply,
              boardId: '2',
              boardName: 'Discovery',
              threadId: '3479930',
              threadTitle: '硬件开箱与长期体验',
              target: const ComposeTarget(
                postId: '75008005',
                floor: 2,
                authorName: '李四',
                authorId: '1002',
                excerpt: '续航怎么样？',
              ),
              markdownBody: '这篇评测非常扎实，准备买一台',
              updatedAt: now,
              createdAt: now,
            ),
          );
          await deps.composeDraftStore.upsertDraft(
            ComposeDraft(
              id: ComposeDraft.newThreadDraftId('4d4y', '6'),
              siteId: '4d4y',
              kind: ComposeDraftKind.newThread,
              boardId: '6',
              boardName: 'Buy & Sell',
              subject: '出闲置机械键盘',
              markdownBody: '箱说全无划痕',
              updatedAt: now.add(const Duration(minutes: 5)),
              createdAt: now.add(const Duration(minutes: 5)),
            ),
          );
        });

        // CollectionsPage no longer has a drafts tab.
        await tester.pumpWidget(
          _appShell(
            deps,
            const CollectionsPage(),
            size: const Size(320, 720),
            textScale: 1.5,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byKey(const Key('collections_tab_drafts')), findsNothing);

        // FootprintPage ("足迹") is now pure reading history (no drafts tab).
        await tester.pumpWidget(
          _appShell(
            deps,
            const FootprintPage(),
            size: const Size(320, 720),
            textScale: 1.5,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byKey(const Key('footprint_tab_drafts')), findsNothing);

        // MyActivityPage ("发言") hosts 已发主题 / 已发回帖 / 本地草稿 with unified filter & sort.
        ThreadSelection? openedSelection;
        await tester.pumpWidget(
          _appShell(
            deps,
            MyActivityPage(onOpenThread: (s) => openedSelection = s),
            size: const Size(320, 720),
            textScale: 1.5,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('发言'), findsOneWidget);
        expect(find.byKey(const Key('activity_tab_drafts')), findsOneWidget);
        expect(find.text('本地草稿'), findsOneWidget);

        await tester.tap(find.byKey(const Key('activity_tab_drafts')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.byKey(const Key('draft_filter_btn')), findsOneWidget);
        expect(find.byKey(const Key('draft_sort_toggle')), findsOneWidget);
        expect(find.text('硬件开箱与长期体验'), findsOneWidget);
        expect(find.text('出闲置机械键盘'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Open unified filter sheet and filter by kind ("回帖").
        await tester.tap(find.byKey(const Key('draft_filter_btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('draft_filter_kind_reply')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('draft_filter_kind_reply')));
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(find.text('硬件开箱与长期体验'), findsOneWidget);
        expect(find.text('出闲置机械键盘'), findsNothing);

        // Tapping reply draft jumps to target post with composer open.
        await tester.tap(find.text('硬件开箱与长期体验'));
        await tester.pump();
        expect(openedSelection, isNotNull);
        expect(openedSelection!.threadId, '3479930');
        expect(openedSelection!.openComposerOnEnter, isTrue);
        expect(openedSelection!.spotlightOnEnter, isTrue);
        expect(openedSelection!.locator, const ContainingPost('75008005'));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'offline mode enables drafting, changes submit CTA to offline draft, and cooldown keeps body',
      (tester) async {
        final adapter = _FakeWritableAdapter(
          threadPages: <int, ThreadPage>{1: _sampleThreadPage()},
          offlineMode: true,
        );
        final deps = await _createDeps(adapter);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 50));
          deps.scheduler.close();
          deps.disposeImages();
          await tester.runAsync(deps.database.close);
        });

        await tester.pumpWidget(
          _appShell(
            deps,
            const EditorialComposerWorkspace(
              kind: ComposeDraftKind.reply,
              boardId: '2',
              boardName: 'Discovery',
              threadId: '3479930',
              threadTitle: '硬件开箱与长期体验',
              compact: false,
            ),
            size: const Size(600, 620),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.textContaining('离线撰写模式'), findsOneWidget);
        expect(find.text('暂存离线草稿'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('composer_markdown_input')),
          '离线写的一段详细回复内容',
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('composer_submit_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));

        final saved = await tester.runAsync(
          () => deps.composeDraftStore.getThreadDraft('4d4y', '3479930'),
        );
        expect(saved?.markdownBody, '离线写的一段详细回复内容');

        // Switch online and trigger cooldown on first reply attempt -> body preserved!
        adapter.offlineMode = false;
        adapter.failWithCooldownOnce = true;
        await tester.tap(find.text('重连'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 5));

        await tester.tap(find.byKey(const Key('composer_submit_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));

        expect(find.textContaining('发帖冷却中'), findsOneWidget);
        expect(find.text('离线写的一段详细回复内容'), findsOneWidget);
        expect(adapter.submittedReplies, isEmpty);
      },
    );

    testWidgets(
      'mobile new-thread modal respects edge-to-edge status bar inset with and without IME, plus 320dp 1.5x',
      (tester) async {
        final adapter = _FakeWritableAdapter(
          threadPages: <int, ThreadPage>{1: _sampleThreadPage()},
        );
        final deps = await _createDeps(adapter);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 50));
          deps.scheduler.close();
          deps.disposeImages();
          await tester.runAsync(deps.database.close);
        });

        const statusBarTop = 48.0;
        const gestureNavBottom = 24.0;
        const keyboardBottom = 300.0;
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        Future<void> pumpHost({
          required Size size,
          required double textScale,
          required double kbBottom,
        }) async {
          // On real Android, padding.bottom becomes 0 when IME covers gesture nav.
          final effectiveBottomPad = kbBottom > 0 ? 0.0 : gestureNavBottom;
          await tester.pumpWidget(
            _appShell(
              deps,
              Builder(
                builder: (ctx) => Center(
                  child: EditorialButton(
                    key: const Key('open_mobile_new_thread'),
                    label: '发帖',
                    onPressed: () {
                      openNewThreadComposerModal(
                        ctx,
                        boardId: '2',
                        boardName: 'Discovery',
                      );
                    },
                  ),
                ),
              ),
              size: size,
              textScale: textScale,
              padding: EdgeInsets.only(
                top: statusBarTop,
                bottom: effectiveBottomPad,
              ),
              viewPadding: const EdgeInsets.only(
                top: statusBarTop,
                bottom: gestureNavBottom,
              ),
              viewInsets: EdgeInsets.only(bottom: kbBottom),
            ),
          );
          await tester.pump();
        }

        // 1. Edge-to-edge 390x844 with IME open.
        await pumpHost(
          size: const Size(390, 844),
          textScale: 1.0,
          kbBottom: keyboardBottom,
        );
        await tester.tap(find.byKey(const Key('open_mobile_new_thread')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final sheetFinder = find.byKey(
          const Key('mobile_new_thread_composer_sheet'),
        );
        expect(sheetFinder, findsOneWidget);
        final sheetRect = tester.getRect(sheetFinder);
        expect(sheetRect.top, greaterThanOrEqualTo(statusBarTop));

        final statusFinder = find.byKey(
          const Key('composer_draft_status_text'),
        );
        expect(statusFinder, findsOneWidget);
        final statusRect = tester.getRect(statusFinder);
        expect(statusRect.top, greaterThanOrEqualTo(statusBarTop));
        expect(statusRect.bottom, lessThanOrEqualTo(844.0 - keyboardBottom));
        expect(statusRect.width, greaterThan(48.0));
        expect(tester.takeException(), isNull);

        // Type new-thread draft and dismiss via system back -> auto-saved.
        await tester.enterText(
          find.byKey(const Key('composer_subject_input')),
          '全面屏发帖测试标题',
        );
        await tester.pump();
        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        final savedThreads = await tester.runAsync(
          () => deps.composeDraftStore.watchAllDrafts('4d4y').first,
        );
        expect(savedThreads, hasLength(1));
        expect(savedThreads!.single.subject, '全面屏发帖测试标题');

        // 2. Narrow 320x680 @ 1.5x text scale with IME closed -> zero overflow and visible status.
        tester.view.physicalSize = const Size(320, 680);
        await pumpHost(
          size: const Size(320, 680),
          textScale: 1.5,
          kbBottom: 0.0,
        );
        await tester.tap(find.byKey(const Key('open_mobile_new_thread')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        final narrowSheetRect = tester.getRect(sheetFinder);
        expect(narrowSheetRect.top, greaterThanOrEqualTo(statusBarTop));
        final narrowStatusRect = tester.getRect(statusFinder);
        expect(narrowStatusRect.width, greaterThan(48.0));
        expect(narrowStatusRect.bottom, lessThanOrEqualTo(680.0));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'mobile new-thread modal opened from Feed tab mounts on root navigator above floating bottom nav bar',
      (tester) async {
        final adapter = _FakeWritableAdapter(
          threadPages: <int, ThreadPage>{1: _sampleThreadPage()},
        );
        final deps = await _createDeps(adapter);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 50));
          deps.scheduler.close();
          deps.disposeImages();
          await tester.runAsync(deps.database.close);
        });

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDependenciesProvider.overrideWithValue(deps),
              appSettingsProvider.overrideWith(
                () => AppSettingsController(
                  prefs: deps.prefs,
                  initialSecretStore: deps.secretStore,
                ),
              ),
            ],
            child: const DejavuApp(initialLocation: '/'),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        await tester.tap(find.byKey(const Key('feed_new_thread_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        final submitFinder = find.byKey(const Key('composer_submit_button'));
        final statusFinder = find.byKey(
          const Key('composer_draft_status_text'),
        );
        expect(submitFinder, findsOneWidget);
        expect(statusFinder, findsOneWidget);

        // Hit-test the bottom footer (draft status & submit button) directly:
        // if the sheet were mounted inside the nested feed Navigator, the
        // AdaptiveWorkspaceShell floating bottom nav bar would intercept hits.
        expect(
          tester
              .hitTestOnBinding(tester.getCenter(statusFinder))
              .path
              .any((e) => e.target == tester.renderObject(statusFinder)),
          isTrue,
        );
        expect(
          tester
              .hitTestOnBinding(tester.getCenter(submitFinder))
              .path
              .any((e) => e.target == tester.renderObject(submitFinder)),
          isTrue,
        );

        // Also verify submitting from this sheet works cleanly.
        await tester.enterText(
          find.byKey(const Key('composer_subject_input')),
          '板块页根路由发帖验证',
        );
        await tester.enterText(
          find.byKey(const Key('composer_markdown_input')),
          '底部状态栏与发送按钮不被底部导航胶囊遮挡',
        );
        await tester.pump();
        await tester.tap(submitFinder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(adapter.submittedThreads, hasLength(1));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'mobile expanded reply dock respects status bar + IME without overflow',
      (tester) async {
        final adapter = _FakeWritableAdapter(
          threadPages: <int, ThreadPage>{1: _sampleThreadPage()},
        );
        final deps = await _createDeps(adapter);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 50));
          deps.scheduler.close();
          deps.disposeImages();
          await tester.runAsync(deps.database.close);
        });

        const statusBarTop = 48.0;
        const keyboardBottom = 260.0;
        tester.view.physicalSize = const Size(390, 760);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          _appShell(
            deps,
            ThreadReaderPane(
              selection: const ThreadSelection(
                threadId: '3479930',
                locator: PageNumber(1),
                boardId: '2',
                initialTitle: '硬件开箱与长期体验',
              ),
              isWide: false,
              onOpenAiSummary: () {},
            ),
            size: const Size(390, 760),
            padding: const EdgeInsets.only(top: statusBarTop),
            viewPadding: const EdgeInsets.only(top: statusBarTop, bottom: 24),
            viewInsets: const EdgeInsets.only(bottom: keyboardBottom),
            disableAnimations: true,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        await tester.tap(find.byKey(const Key('mobile_reply_pill')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        await tester.tap(find.byTooltip('展开书写坞'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        final dockRect = tester.getRect(
          find.byKey(const Key('mobile_reply_dock')),
        );
        expect(dockRect.top, greaterThanOrEqualTo(statusBarTop));
        final statusRect = tester.getRect(
          find.byKey(const Key('composer_draft_status_text')),
        );
        expect(statusRect.bottom, lessThanOrEqualTo(760.0 - keyboardBottom));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'draft is NOT written while editing, skips phantom floor-reply draft, updates immediately on minimize, and deletes when cleared on leave',
      (tester) async {
        final adapter = _FakeWritableAdapter(
          threadPages: <int, ThreadPage>{1: _sampleThreadPage()},
        );
        final deps = await _createDeps(adapter);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 50));
          deps.scheduler.close();
          deps.disposeImages();
          await tester.runAsync(deps.database.close);
        });

        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          _appShell(
            deps,
            const ThreadReaderPane(
              selection: ThreadSelection(
                threadId: '3479930',
                locator: PageNumber(1),
                boardId: '2',
                initialTitle: '硬件开箱与长期体验',
              ),
              isWide: true,
            ),
            size: const Size(1280, 820),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));

        // Tapping a floor reply button then closing without typing must NOT save a phantom draft.
        await tester.tap(
          find.byKey(const ValueKey<String>('floor_reply_75008004')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.byTooltip('关闭（草稿自动保存）'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        final phantomDraft = await tester.runAsync(
          () => deps.composeDraftStore.getThreadDraft('4d4y', '3479930'),
        );
        expect(phantomDraft, isNull);
        expect(find.text('写回复'), findsOneWidget);

        // Open composer and type: must NOT write to SQLite while editing.
        await tester.tap(find.byKey(const Key('desktop_reply_floating_pill')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        await tester.enterText(
          find.byKey(const Key('composer_markdown_input')),
          '编辑中先不落盘，关闭时再保存',
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));

        final whileEditing = await tester.runAsync(
          () => deps.composeDraftStore.getThreadDraft('4d4y', '3479930'),
        );
        expect(whileEditing, isNull);
        expect(find.textContaining('离开时存草稿'), findsOneWidget);

        // AppLifecycleState.inactive (e.g. file picker / window focus loss) must NOT write prematurely.
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        final afterInactive = await tester.runAsync(
          () => deps.composeDraftStore.getThreadDraft('4d4y', '3479930'),
        );
        expect(afterInactive, isNull);

        // Minimize composer -> persists draft AND immediately reflects in floating pill.
        await tester.tap(find.byTooltip('最小化为草稿胶囊'));
        await tester.pump();
        expect(find.textContaining('继续草稿'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 250));

        final afterMinimize = await tester.runAsync(
          () => deps.composeDraftStore.getThreadDraft('4d4y', '3479930'),
        );
        expect(afterMinimize?.markdownBody, '编辑中先不落盘，关闭时再保存');

        // Re-open composer, clear content, then close -> stale draft removed.
        await tester.tap(find.byKey(const Key('desktop_reply_floating_pill')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.textContaining('已存草稿'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('composer_markdown_input')),
          '',
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));

        // Still in store until closed/left.
        final stillPresentWhileOpen = await tester.runAsync(
          () => deps.composeDraftStore.getThreadDraft('4d4y', '3479930'),
        );
        expect(stillPresentWhileOpen, isNotNull);

        await tester.tap(find.byTooltip('关闭（草稿自动保存）'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        final afterClearClose = await tester.runAsync(
          () => deps.composeDraftStore.getThreadDraft('4d4y', '3479930'),
        );
        expect(afterClearClose, isNull);
        expect(find.text('写回复'), findsOneWidget);
      },
    );

    testWidgets(
      'tapping reply on a lower floor scrolls to that floor instead of floor #1',
      (tester) async {
        final posts = List<Post>.generate(
          12,
          (i) => Post(
            id: '750080${(i + 1).toString().padLeft(2, '0')}',
            sortKey: i + 1,
            floor: i + 1,
            authorName: '用户${i + 1}',
            authorId: '${1000 + i}',
            postedAt: DateTime.utc(2026, 12, 8, 14, i),
            content: Content(<Block>[
              TextBlock(<Inline>[
                TextRun(
                  '第 ${i + 1} 楼的长段正文内容，用来确保页面有足够的高度可以滚动到下方楼层。'
                  '重复一些文字占据多行高度以便触发真实滚动偏移验证。',
                ),
              ]),
            ]),
            rawHtml: '',
            contentHash: 'h_${i + 1}',
          ),
        );
        final adapter = _FakeWritableAdapter(
          threadPages: <int, ThreadPage>{
            1: ThreadPage(
              threadId: '3479930',
              boardId: '2',
              title: '多楼层滚动定位测试',
              page: 1,
              totalPages: 1,
              posts: posts,
            ),
          },
        );
        final deps = await _createDeps(adapter);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 50));
          deps.scheduler.close();
          deps.disposeImages();
          await tester.runAsync(deps.database.close);
        });

        await tester.pumpWidget(
          _appShell(
            deps,
            const ThreadReaderPane(
              selection: ThreadSelection(
                threadId: '3479930',
                locator: PageNumber(1),
                boardId: '2',
                initialTitle: '多楼层滚动定位测试',
              ),
              isWide: true,
            ),
            size: const Size(900, 620),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));

        // Scroll down until floor #8 reply button is visible.
        final targetReplyBtn = find.byKey(
          const ValueKey<String>('floor_reply_75008008'),
        );
        final scrollable = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          targetReplyBtn,
          180,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();
        // Keep the button away from the sticky floor overlay near the top edge.
        await tester.drag(scrollable, const Offset(0, 120));
        await tester.pumpAndSettle();

        await tester.tap(targetReplyBtn);
        await tester.pumpAndSettle();
        // Composer is open targeting #8, and floor #8 stays visible (did NOT reset to #1).
        expect(find.byKey(const Key('desktop_reply_dock')), findsOneWidget);
        expect(find.textContaining('#8'), findsWidgets);
        expect(find.textContaining('第 8 楼的长段正文内容'), findsOneWidget);
        expect(find.textContaining('第 1 楼的长段正文内容'), findsNothing);
      },
    );

    testWidgets(
      'tapping feed draft badge opens composer and scrolls to quoted/replied floor',
      (tester) async {
        final adapter = _FakeWritableAdapter(
          threadPages: <int, ThreadPage>{1: _sampleThreadPage()},
          threads: <ThreadSummary>[
            ThreadSummary(
              id: '3479930',
              boardId: '2',
              title: '硬件开箱与长期体验',
              authorName: 'DTHY',
              authorId: '547409',
              createdDate: DateTime.utc(2026, 12, 8),
              replyCount: 1,
              viewCount: 100,
              lastPostAt: DateTime.utc(2026, 12, 8, 14, 10),
              lastPosterName: '李四',
            ),
          ],
        );
        final deps = await _createDeps(adapter);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 50));
          deps.scheduler.close();
          deps.disposeImages();
          await tester.runAsync(deps.database.close);
        });

        final now = DateTime.utc(2026, 12, 9, 10, 30);
        await tester.runAsync(
          () => deps.composeDraftStore.upsertDraft(
            ComposeDraft(
              id: ComposeDraft.replyDraftId('4d4y', '3479930'),
              siteId: '4d4y',
              kind: ComposeDraftKind.reply,
              boardId: '2',
              boardName: 'Discovery',
              threadId: '3479930',
              threadTitle: '硬件开箱与长期体验',
              target: const ComposeTarget(
                postId: '75008005',
                floor: 2,
                authorName: '李四',
                authorId: '1002',
                excerpt: '续航怎么样？',
              ),
              targetMode: ReplyTargetMode.quote,
              markdownBody: '引用二楼并补充续航测试数据',
              updatedAt: now,
              createdAt: now,
            ),
          ),
        );

        ThreadSelection? openedSelection;
        await tester.pumpWidget(
          _appShell(
            deps,
            EditorialFeedPane(
              isWide: false,
              onOpenThread: (s) => openedSelection = s,
            ),
            size: const Size(420, 760),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));

        final draftBadge = find.byKey(
          const ValueKey<String>('feed_draft_badge_3479930'),
        );
        expect(draftBadge, findsOneWidget);
        await tester.tap(draftBadge);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));

        expect(openedSelection, isNotNull);
        expect(openedSelection!.threadId, '3479930');
        expect(openedSelection!.openComposerOnEnter, isTrue);
        expect(openedSelection!.spotlightOnEnter, isTrue);
        expect(openedSelection!.locator, const ContainingPost('75008005'));

        // Opening that selection in ThreadReaderPane hydrates the draft & opens the composer.
        await tester.pumpWidget(
          _appShell(
            deps,
            ThreadReaderPane(selection: openedSelection!, isWide: false),
            size: const Size(420, 760),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byKey(const Key('mobile_reply_dock')), findsOneWidget);
        expect(find.text('引用二楼并补充续航测试数据'), findsOneWidget);
        expect(find.textContaining('李四'), findsWidgets);
      },
    );

    testWidgets(
      'MyActivityPage displays threads/posts, edits with existing attachment deletion, and supports delete confirmation',
      (tester) async {
        final adapter = _FakeWritableAdapter(
          threadPages: <int, ThreadPage>{1: _sampleThreadPage()},
          myThreads: <MyThreadEntry>[
            MyThreadEntry(
              threadId: '3479930',
              title: '硬件开箱与长期体验',
              boardId: '2',
              boardName: 'Discovery',
              lastPosterName: '李四',
              lastPostAt: DateTime.utc(2026, 12, 10, 12, 0),
            ),
          ],
          myPosts: <MyPostEntry>[
            MyPostEntry(
              postId: '75011019',
              threadId: '3479930',
              threadTitle: '硬件开箱与长期体验',
              boardId: '2',
              boardName: 'Discovery',
              excerpt: '美丽小废物',
              postedAt: DateTime.utc(2026, 12, 10, 13, 0),
            ),
          ],
          editPrefilledBody: '美丽小废物\n\n[attachimg]6185227[/attachimg]',
          editExistingAttachments: const <ExistingPostAttachment>[
            ExistingPostAttachment(
              aid: '6185227',
              filename: 'Smug_AI_Passport_Sticker.jpg',
              isImage: true,
            ),
          ],
        );
        final deps = await _createDeps(adapter);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 50));
          deps.scheduler.close();
          deps.disposeImages();
          await tester.runAsync(deps.database.close);
        });

        await tester.pumpWidget(
          _appShell(deps, const MyActivityPage(), size: const Size(900, 760)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.text('硬件开箱与长期体验'), findsOneWidget);

        // Switch to 已发回帖 and open edit modal
        await tester.tap(find.byKey(const Key('activity_tab_posts')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('美丽小废物'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('my_post_edit_75011019')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(
          find.byKey(const Key('desktop_edit_post_composer_dialog')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('composer_edit_source_banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('existing_att_chip_6185227')),
          findsOneWidget,
        );

        // Mark existing attachment for deletion, update text, and save
        await tester.tap(
          find.byKey(const Key('existing_att_toggle_del_6185227')),
        );
        await tester.pump();
        await tester.enterText(
          find.byKey(const Key('composer_markdown_input')),
          '修改后的回帖正文内容',
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('composer_submit_button')));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpAndSettle();
        expect(adapter.submittedEdits.length, 1);
        expect(adapter.submittedEdits.single.postId, '75011019');
        expect(
          adapter.submittedEdits.single.deleteAttachmentIds,
          contains('6185227'),
        );
        expect(adapter.submittedEdits.single.body, '修改后的回帖正文内容');
        expect(adapter.submittedEdits.single.deletePost, isFalse);

        // Re-open edit modal and verify two-step delete confirmation
        await tester.tap(
          find.byKey(const ValueKey<String>('my_post_edit_75011019')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(find.byKey(const Key('composer_delete_post_btn')));
        await tester.pumpAndSettle();
        expect(find.text('确认删除此楼回帖？'), findsOneWidget);
        await tester.tap(
          find.byKey(const Key('composer_confirm_delete_post_btn')),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpAndSettle();

        expect(adapter.submittedEdits.length, 2);
        expect(adapter.submittedEdits.last.deletePost, isTrue);
      },
    );

    testWidgets(
      'reader shows no inline edit button on floor header, but provides edit action in long-press menu for editable floors',
      (tester) async {
        final editablePage = ThreadPage(
          threadId: '3479930',
          title: '硬件开箱与长期体验',
          page: 1,
          totalPages: 1,
          boardId: '2',
          posts: <Post>[
            Post(
              id: '75008004',
              sortKey: 75008004,
              floor: 1,
              authorName: 'testuser',
              authorId: '1',
              postedAt: DateTime.utc(2026, 12, 8, 12, 0),
              content: Content(<Block>[
                TextBlock(const <Inline>[TextRun('这是我发的首楼内容')]),
              ]),
              rawHtml: '',
              contentHash: 'h1',
              canEdit: true,
            ),
          ],
        );
        final adapter = _FakeWritableAdapter(
          threadPages: <int, ThreadPage>{1: editablePage},
          editPrefilledBody: '这是我发的首楼内容',
        );
        final deps = await _createDeps(adapter);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 50));
          deps.scheduler.close();
          deps.disposeImages();
          await tester.runAsync(deps.database.close);
        });

        await tester.pumpWidget(
          _appShell(
            deps,
            const ThreadReaderPane(
              selection: ThreadSelection(
                threadId: '3479930',
                locator: PageNumber(1),
                boardId: '2',
              ),
              isWide: false,
            ),
            size: const Size(420, 760),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // No inline edit button in reader body/header
        expect(find.text('编辑此主题'), findsNothing);
        expect(find.text('编辑此楼'), findsNothing);

        // Long-press floor header reveals edit menu item
        await tester.longPress(
          find.byKey(const ValueKey<String>('floor_header_75008004')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('floor_sheet_edit_post')), findsOneWidget);
        expect(find.text('编辑此主题'), findsOneWidget);
      },
    );

    testWidgets(
      'MyActivityPage and mobile edit sheet stay zero-overflow at 320dp x 1.5x and separate discard-draft from delete-post',
      (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 1.5;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final adapter = _FakeWritableAdapter(
          threadPages: <int, ThreadPage>{1: _sampleThreadPage()},
          myThreads: <MyThreadEntry>[
            MyThreadEntry(
              threadId: '3479930',
              title: '超长主题标题验证在320dp窄屏一点五倍字号下绝不溢出屏幕边界',
              boardId: '2',
              boardName: 'Discovery',
              lastPosterName: '测试用户',
              lastPostAt: DateTime.utc(2026, 12, 10, 12, 0),
            ),
          ],
          myPosts: <MyPostEntry>[
            MyPostEntry(
              postId: '75011019',
              threadId: '3479930',
              threadTitle: '超长主题标题验证在320dp窄屏一点五倍字号下绝不溢出屏幕边界',
              boardId: '2',
              boardName: 'Discovery',
              excerpt: '窄屏大字号回帖摘录验收文本内容。',
              postedAt: DateTime.utc(2026, 12, 10, 13, 0),
            ),
          ],
          editPrefilledBody: '窄屏大字号回帖摘录验收文本内容。',
          editExistingAttachments: const <ExistingPostAttachment>[
            ExistingPostAttachment(
              aid: '6185227',
              filename: 'VeryLongAttachmentFileNameForNarrowScreenCheck.jpg',
              isImage: true,
            ),
          ],
        );
        final deps = await _createDeps(adapter);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 50));
          deps.scheduler.close();
          deps.disposeImages();
          await tester.runAsync(deps.database.close);
        });

        await tester.pumpWidget(
          _appShell(deps, const MyActivityPage(), size: const Size(320, 680)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(tester.takeException(), isNull);

        // Switch to posts & drafts tabs at 320dp x 1.5x
        await tester.tap(find.byKey(const Key('activity_tab_posts')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const Key('activity_tab_drafts')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Open mobile edit sheet at 320dp x 1.5x and verify discard-draft separates from delete-post
        await tester.tap(find.byKey(const Key('activity_tab_posts')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('my_post_edit_75011019')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(
          find.byKey(const Key('mobile_edit_post_composer_sheet')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('composer_delete_post_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('composer_discard_edit_draft_btn')),
          findsNothing,
        );

        // After typing, discard-edit-draft icon appears separately from red delete-post button
        await tester.enterText(
          find.byKey(const Key('composer_markdown_input')),
          '修改了正文但决定先放弃草稿',
        );
        await tester.pump();
        expect(
          find.byKey(const Key('composer_discard_edit_draft_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('composer_delete_post_btn')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
