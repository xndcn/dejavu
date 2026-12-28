import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;
import 'package:ai_core/ai_core.dart';
import 'package:dejavu/features/compose/composer_duplicate_strip.dart';
import 'package:flutter/services.dart';
import 'package:dejavu/core/app.dart';

import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/compose_image_processor.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/collections/collections_page.dart';
import 'package:dejavu/features/compose/editorial_composer.dart';
import 'package:dejavu/features/compose/private_media.dart';
import 'package:dejavu/features/compose/smiley_image.dart';
import 'package:dejavu/features/compose/smiley_panel.dart';
import 'package:dejavu/features/reader/content_view.dart';
import 'package:dejavu/features/reader/post_image.dart';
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

  int myThreadCalls = 0;
  int myPostCalls = 0;

  @override
  Future<MyThreadsPage> fetchMyThreads({
    int page = 1,
    String? pagePath,
    ForumCancellation? cancellation,
  }) async {
    myThreadCalls++;
    return MyThreadsPage(items: myThreads, page: page, totalPages: 1);
  }

  @override
  Future<MyPostsPage> fetchMyPosts({
    int page = 1,
    String? pagePath,
    ForumCancellation? cancellation,
  }) async {
    myPostCalls++;
    return MyPostsPage(items: myPosts, page: page, totalPages: 1);
  }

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

class _WritingModel implements LlmProvider {
  String output = '再';
  String? lastInput;
  LlmOptions? options;
  bool wait = false;
  int calls = 0;
  LlmCancelToken? token;
  @override
  String get id => 'composer-fixture';
  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async* {
    calls++;
    lastInput = messages.last.content;
    options = opts;
    token = cancelToken;
    if (wait) {
      final done = Completer<void>();
      token!.addListener(done.complete);
      await done.future;
      token!.check();
    }
    yield LlmChunk(text: output);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SearchAgent implements ForumResearchAgent {
  int calls = 0;
  LlmCancelToken? token;
  var done = Completer<void>();
  @override
  Future<PrePostDuplicateCheckResult> checkDuplicateBeforePost({
    required String boardId,
    required String subject,
    String body = '',
    String? typeName,
    bool includeRemoteForum = true,
    LlmCancelToken? cancelToken,
    StepLedgerCallback? onLedger,
    ProgressCallback? onProgress,
    bool Function(String toolName)? onToolSkipRequested,
  }) async {
    calls++;
    token = cancelToken;
    done = Completer<void>();
    cancelToken!.addListener(() {
      if (!done.isCompleted) done.complete();
    });
    onLedger!(
      const AiStepLedgerSnapshot(
        phase: AiRunPhase.tooling,
        elapsedMs: 900,
        headline: '检索相关讨论',
        steps: [
          AiStepEntry(
            id: '1',
            phase: AiRunPhase.tooling,
            toolName: 'forum_sync',
            title: '预窥原帖',
            status: AiStepStatus.running,
            canSkip: true,
          ),
        ],
      ),
    );
    await done.future;
    cancelToken.check();
    return PrePostDuplicateCheckResult(
      searchedRemote: true,
      verdict: '已有实测',
      artifact: const LivingArtifact(
        siteId: '4d4y',
        id: 'qa:test',
        kind: LivingArtifactKind.adHocQa,
        title: '判重测试',
        createdAtMs: 123,
        updatedAtMs: 123,
        payload: LivingArtifactPayload(
          summaryMd: '实测 [T1#2]',
          sources: [
            ArtifactSourceEntry(
              key: 'T1',
              threadId: '3479930',
              title: '旧讨论',
              origin: ArtifactSourceOrigin.agentDiscovered,
            ),
          ],
        ),
      ),
      matches: [
        PrePostDuplicateMatch(
          ref: 'T1',
          reason: '原帖有实测',
          jumpFloor: 2,
          thread: ThreadSummary(
            id: '3479930',
            boardId: '2',
            title: '旧讨论',
            authorName: '甲',
            authorId: '1',
            createdDate: DateTime.utc(2026, 12, 1),
            replyCount: 1,
            viewCount: 22,
            lastPostAt: DateTime.utc(2026, 12, 2),
            lastPosterName: '乙',
          ),
        ),
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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
  _WritingModel? writingModel,
  _WritingModel? privateModel,
  _SearchAgent? agent,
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
      if (privateModel != null)
        privateComposerRequestProvider.overrideWithValue(
          EditorialRequest(
            provider: privateModel,
            usageLedger: deps.usageLedger,
            model: 'private-fixture',
          ),
        ),
      if (writingModel != null)
        quickEditorialRequestProvider(
          AiFeature.composerAssist,
        ).overrideWithValue(
          EditorialRequest(
            provider: writingModel,
            usageLedger: deps.usageLedger,
            model: 'fixture',
          ),
        ),
      if (agent != null)
        composerDuplicateAgentProvider.overrideWithValue(agent),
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
  testWidgets(
    'Private messages use post layout, isolate external images and retain the reader image settings',
    (tester) async {
      final deps = await _createDeps(_FakeWritableAdapter(threadPages: {}));
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        deps.scheduler.close();
        deps.disposeImages();
        await tester.runAsync(deps.database.close);
      });
      const cdn = 'https://img02.4d4y.com/forum/attachments/album.png';
      const remote = 'https://img02.4d4y.com.example.org/tracker.gif';
      await tester.binding.setSurfaceSize(const Size(320, 680));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        _appShell(
          deps,
          SingleChildScrollView(
            child: PrivateContent(
              id: 'private',
              content: Content([
                TextBlock(const [TextRun('你好')]),
                const ImageBlock(url: cdn, thumbUrl: remote),
                QuoteBlock(const [ImageBlock(url: remote)]),
                const ImageBlock(url: 'file:///private.jpg'),
              ]),
            ),
          ),
          size: const Size(320, 680),
          textScale: 1.5,
          tokens: DejavuThemeTokens.xuanQi,
        ),
      );
      await tester.pump();
      final body = tester.widget<PostContentView>(
        find.byType(PostContentView).first,
      );
      expect(body.imageWidgetBuilder, isNull);
      expect(body.imageEnvironment?.store, same(deps.imageStore));
      expect(body.imageEnvironment?.referer, isNull);
      expect(body.content.collectImages(), const [ImageBlock(url: cdn)]);
      expect(find.byType(PostImage), findsOneWidget);
      expect(find.textContaining('加载外部图片', findRichText: true), findsOneWidget);
      expect(
        find.textContaining('不支持的图片地址', findRichText: true),
        findsOneWidget,
      );
      body.onOpenUrl!(remote);
      await tester.pump();
      expect(find.byType(PostImage), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Private reply dock keeps the shared toolbar and send action above the IME at 320dp',
    (tester) async {
      final deps = await _createDeps(_FakeWritableAdapter(threadPages: {}));
      const size = Size(320, 620);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.binding.setSurfaceSize(null);
        deps.scheduler.close();
        deps.disposeImages();
        await tester.runAsync(deps.database.close);
      });
      final now = DateTime.utc(2026);
      final draft = ComposeDraft(
        id: 'pm:4d4y:1:2',
        siteId: 'pm:4d4y:1',
        kind: ComposeDraftKind.reply,
        boardId: 'private',
        createdAt: now,
        updatedAt: now,
      );
      for (final tokens in [
        DejavuThemeTokens.xuanPaper,
        DejavuThemeTokens.songYan,
        DejavuThemeTokens.xuanQi,
      ]) {
        await tester.pumpWidget(
          _appShell(
            deps,
            LayoutBuilder(
              builder: (_, bounds) => MobileReplyDock(
                isWide: false,
                isExpanded: true,
                availableBodyHeight: bounds.maxHeight,
                onCollapse: () {},
                child: EditorialComposerWorkspace(
                  kind: ComposeDraftKind.reply,
                  boardId: 'private',
                  boardName: '私信',
                  isExpanded: true,
                  isMobile: true,
                  allowSplit: false,
                  onToggleExpand: () {},
                  onClose: () {},
                  initialDraft: draft,
                  privateTarget: (
                    name: '松间客',
                    initial: TextEditingValue.empty,
                    offline: false,
                    changed: (_) {},
                    submit: () {},
                  ),
                ),
              ),
            ),
            size: size,
            viewInsets: const EdgeInsets.only(bottom: 260),
            tokens: tokens,
            textScale: 1.5,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(EditorialComposerToolbar), findsOneWidget);
        expect(
          find.byKey(const Key('composer_toolbar_ai_btn')).hitTestable(),
          findsOneWidget,
        );
        expect(find.byTooltip('还原高度').hitTestable(), findsOneWidget);
        expect(find.byTooltip('添加配图').hitTestable(), findsOneWidget);
        expect(find.byTooltip('发帖选项（签名/关注回复等）'), findsNothing);
        expect(find.byTooltip('删除线'), findsNothing);
        expect(find.byTooltip('小节标题'), findsNothing);
        expect(
          tester
              .getBottomRight(find.byKey(const Key('composer_submit_button')))
              .dy,
          lessThanOrEqualTo(360),
        );
        await tester.tap(find.byKey(const Key('composer_toolbar_ai_btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('composer_ai_instruction')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('composer_ai_effort')), findsOneWidget);
        expect(find.byKey(const Key('composer_ai_send')), findsOneWidget);
        expect(find.text('纠错'), findsOneWidget);
        expect(find.text('帮拟标题'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const Key('composer_toolbar_ai_btn')));
        await tester.pumpAndSettle();
      }
    },
  );

  group('Smiley panel', () {
    final button = find.byKey(const Key('composer_toolbar_smilies_btn'));
    final body = find.byKey(const Key('composer_markdown_input'));
    final panel = find.byKey(const Key('composer_smiley_panel'));
    TextEditingController text(WidgetTester tester) =>
        tester.widget<TextField>(body).controller!;
    FocusNode focus(WidgetTester tester) =>
        tester.widget<TextField>(body).focusNode!;
    Finder cell(String item) => find.byKey(ValueKey('smiley_$item'));

    Future<(_FakeWritableAdapter, AppDependencies)> open(
      WidgetTester tester, {
      required Size size,
      bool phone = false,
      bool expanded = false,
      bool private = false,
      double textScale = 1,
      DejavuThemeTokens tokens = DejavuThemeTokens.xuanQi,
    }) async {
      final adapter = _FakeWritableAdapter(
        threadPages: <int, ThreadPage>{1: _sampleThreadPage()},
      );
      final deps = await _createDeps(adapter);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        await tester.binding.setSurfaceSize(null);
        deps.scheduler.close();
        deps.disposeImages();
        await tester.runAsync(deps.database.close);
      });
      final now = DateTime.utc(2026);
      final workspace = EditorialComposerWorkspace(
        kind: private ? ComposeDraftKind.reply : ComposeDraftKind.newThread,
        boardId: private ? 'private' : '2',
        boardName: 'Discovery',
        compact: !expanded,
        isExpanded: expanded,
        isMobile: phone,
        allowSplit: false,
        onToggleExpand: () {},
        onClose: () {},
        initialDraft: private
            ? ComposeDraft(
                id: 'pm:4d4y:1:2',
                siteId: 'pm:4d4y:1',
                kind: ComposeDraftKind.reply,
                boardId: 'private',
                createdAt: now,
                updatedAt: now,
              )
            : null,
        privateTarget: private
            ? (
                name: '松间客',
                initial: TextEditingValue.empty,
                offline: false,
                changed: (_) {},
                submit: () {},
              )
            : null,
      );
      await tester.pumpWidget(
        _appShell(
          deps,
          phone
              ? LayoutBuilder(
                  builder: (_, bounds) => Align(
                    alignment: Alignment.bottomCenter,
                    child: MobileReplyDock(
                      isWide: false,
                      isExpanded: expanded,
                      availableBodyHeight: bounds.maxHeight,
                      onCollapse: () {},
                      child: workspace,
                    ),
                  ),
                )
              : workspace,
          size: size,
          tokens: tokens,
          textScale: textScale,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      return (adapter, deps);
    }

    testWidgets('fills in one after another and keeps the desktop caret', (
      tester,
    ) async {
      final (_, deps) = await open(tester, size: const Size(760, 620));
      await tester.enterText(body, '前后');
      text(tester).selection = const TextSelection.collapsed(offset: 1);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(panel, findsOneWidget);
      await tester.tap(cell(':lol:'));
      await tester.pump();
      await tester.tap(find.text('酷猴'));
      await tester.pump();
      await tester.tap(cell('{:2_43:}'));
      await tester.pump();
      expect(text(tester).text, '前:lol:{:2_43:}后');
      expect(focus(tester).hasFocus, isTrue);
      expect(
        find.descendant(of: body, matching: find.byType(SmileyImage)),
        findsNWidgets(2),
      );
      await tester.tap(find.byKey(const Key('smiley_backspace')));
      await tester.pump();
      expect(text(tester).text, '前:lol:后');
      expect(deps.prefs.getStringList(SmileyPanel.recentKey), [
        '{:2_43:}',
        ':lol:',
      ]);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      expect(text(tester).text, '前:lol:后');
      // Or the next letters would be shortcuts.
      expect(focus(tester).hasFocus, isTrue);

      // Recent ones lead the next time.
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(cell('{:2_43:}')).dx,
        lessThan(tester.getTopLeft(cell(':lol:')).dx),
      );

      // Beside an address it would become a part of it.
      await tester.enterText(body, '见 https://a.com/x');
      await tester.tap(cell(':lol:'));
      await tester.pump();
      expect(text(tester).text, '见 https://a.com/x :lol:');
      expect(tester.takeException(), isNull);
    });

    for (final (size, expanded, scale, tokens) in [
      (const Size(320, 620), false, 1.5, DejavuThemeTokens.xuanPaper),
      (const Size(390, 780), true, 1.0, DejavuThemeTokens.songYan),
      (const Size(780, 330), true, 1.0, DejavuThemeTokens.xuanQi),
    ]) {
      testWidgets('takes the keyboard space on a phone at $size', (
        tester,
      ) async {
        await open(
          tester,
          size: size,
          phone: true,
          expanded: expanded,
          textScale: scale,
          tokens: tokens,
        );
        await tester.tap(body);
        await tester.pump();
        expect(focus(tester).hasFocus, isTrue);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(focus(tester).hasFocus, isFalse);
        expect(cell(':)').hitTestable(), findsOneWidget);
        expect(
          find.byKey(const Key('composer_submit_button')).hitTestable(),
          findsOneWidget,
        );
        await tester.tap(cell(':)'));
        await tester.pump();
        expect(text(tester).text, ':)');
        expect(focus(tester).hasFocus, isFalse);

        // The hint about emoji never pushes the draft out of sight.
        await tester.tap(cell('😂'));
        await tester.pump();
        final line = tester.getRect(find.byType(SmileyImage).first);
        expect(
          line.bottom,
          lessThanOrEqualTo(tester.getTopLeft(panel).dy),
          reason: '$line',
        );

        focus(tester).requestFocus();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        expect(panel, findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('keyboard and panel trade places without a jump', (
      tester,
    ) async {
      await open(tester, size: const Size(390, 780), phone: true);
      addTearDown(tester.view.resetViewInsets);
      // The upper edge on screen: the test view keeps its size.
      double top() =>
          780 -
          tester.view.viewInsets.bottom / tester.view.devicePixelRatio -
          tester.getSize(find.byType(EditorialComposerWorkspace)).height;
      Future<void> keyboard(double height) async {
        tester.view.viewInsets = FakeViewPadding(
          bottom: height * tester.view.devicePixelRatio,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
      }

      await tester.tap(body);
      await keyboard(320);
      await tester.pump(const Duration(milliseconds: 300));
      final typing = top();
      await tester.tap(button);
      await tester.pump();
      // Nothing is added until the keyboard makes room.
      expect(top(), moreOrLessEquals(typing, epsilon: 1));
      var last = typing;
      for (var height = 300.0; height >= 0; height -= 20) {
        await keyboard(height);
        expect(top(), inInclusiveRange(last - 1, last + 21), reason: '$height');
        last = top();
      }
      await tester.pump(const Duration(milliseconds: 300));
      expect(cell(':)').hitTestable(), findsOneWidget);
      last = top();

      // The title brings the keyboard back as well.
      await tester.tap(find.byKey(const Key('composer_subject_input')));
      await tester.pump();
      expect(cell(':)').hitTestable(), findsNothing);
      for (var height = 0.0; height <= 320; height += 20) {
        await keyboard(height);
        expect(top(), inInclusiveRange(last - 21, last + 1), reason: '$height');
        last = top();
      }
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(panel, findsNothing);
      expect(top(), moreOrLessEquals(typing, epsilon: 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('emoji are sent as typed and a sixth copy is flagged', (
      tester,
    ) async {
      final (adapter, _) = await open(tester, size: const Size(760, 620));
      await tester.enterText(
        find.byKey(const Key('composer_subject_input')),
        '表情测试',
      );
      await tester.enterText(body, '辛苦了👍${':lol:' * 6}');
      await tester.pump();
      final limit = find.byKey(const Key('composer_smiley_limit_banner'));
      expect(find.byKey(const Key('composer_emoji_banner')), findsOneWidget);
      // Nothing on the forum stands for a thumb.
      expect(find.text('换成论坛表情'), findsNothing);
      expect(limit, findsOneWidget);
      await tester.tap(find.text('删掉多余的'));
      await tester.pump();
      expect(limit, findsNothing);
      expect(focus(tester).hasFocus, isTrue);
      await tester.tap(find.byKey(const Key('composer_submit_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(adapter.submittedThreads.single.body, '辛苦了👍${':lol:' * 5}');
    });

    testWidgets('private messages offer smilies but not emoji', (tester) async {
      await open(
        tester,
        size: const Size(320, 620),
        phone: true,
        private: true,
      );
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('Emoji'), findsNothing);
      expect(cell('👍'), findsNothing);
      expect(cell(':lol:'), findsOneWidget);
      focus(tester).requestFocus();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.enterText(body, '好👍');
      await tester.pump();
      await tester.tap(find.text('一键清理'));
      await tester.pump();
      expect(text(tester).text, '好');
    });
  });

  group('Composer AI', () {
    final ai = find.byKey(const Key('composer_toolbar_ai_btn'));
    final body = find.byKey(const Key('composer_markdown_input'));
    final title = find.byKey(const Key('composer_subject_input'));
    final strip = find.byKey(const Key('composer_duplicate_strip'));
    final instruction = find.byKey(const Key('composer_ai_instruction'));
    final submit = find.byKey(const Key('composer_submit_button'));
    late _WritingModel model;
    late _SearchAgent agent;
    late _FakeWritableAdapter adapter;
    late AppDependencies deps;

    Future<void> setup(
      WidgetTester tester, {
      bool compact = false,
      ValueNotifier<double>? dockHeight,
      bool narrow = false,
      bool configured = true,
      String? editPostId,
      String board = '2',
      bool offline = false,
      DejavuThemeTokens? tokens,
    }) async {
      model = _WritingModel();
      agent = _SearchAgent();
      adapter = _FakeWritableAdapter(
        threadPages: {1: _sampleThreadPage()},
        offlineMode: offline,
      );
      deps = await _createDeps(adapter);
      if (board == '6') {
        await deps.prefs.setString(
          'enabledRootBoardsBySite',
          '{"4d4y":["2","6"]}',
        );
      }
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 100));
        deps.scheduler.close();
        deps.disposeImages();
        await tester.runAsync(deps.database.close);
      });
      final size = narrow ? const Size(320, 620) : const Size(960, 780);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final editor = EditorialComposerWorkspace(
        kind: editPostId != null
            ? ComposeDraftKind.editPost
            : compact
            ? ComposeDraftKind.reply
            : ComposeDraftKind.newThread,
        postId: editPostId,
        boardId: board,
        boardName: board == '6' ? 'Buy & Sell' : 'Discovery',
        threadId: compact || editPostId != null ? '3479930' : null,
        threadTitle: '讨论标题',
        isMobile: narrow,
        compact: compact,
        isFullModal: !compact,
        allowSplit: !narrow && !compact,
        onClose: () {},
      );
      await tester.pumpWidget(
        _appShell(
          deps,
          compact
              ? Align(
                  alignment: Alignment.bottomCenter,
                  child: dockHeight == null
                      ? SizedBox(height: 255, child: editor)
                      : ValueListenableBuilder<double>(
                          valueListenable: dockHeight,
                          child: editor,
                          builder: (_, height, child) =>
                              SizedBox(height: height, child: child),
                        ),
                )
              : editor,
          tokens: tokens,
          size: size,
          textScale: narrow ? 1.5 : 1,
          disableAnimations: narrow,
          writingModel: configured ? model : null,
          agent: configured ? agent : null,
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    testWidgets(
      'keyboard resize keeps the reply input connection and selection',
      (tester) async {
        final height = ValueNotifier(390.0);
        addTearDown(height.dispose);
        await setup(tester, compact: true, narrow: true, dockHeight: height);
        await tester.enterText(body, '老哥，我在试试。');
        final input = find.descendant(
          of: body,
          matching: find.byType(EditableText),
        );
        final original = tester.state<EditableTextState>(input);
        original.widget.controller.selection = const TextSelection(
          baseOffset: 4,
          extentOffset: 6,
        );
        for (final next in [250.0, 390.0]) {
          height.value = next;
          await tester.pumpAndSettle();
          expect(tester.state<EditableTextState>(input), same(original));
          expect(original.widget.focusNode.hasFocus, isTrue);
          expect(
            original.widget.controller.selection.textInside(
              original.widget.controller.text,
            ),
            '在试',
          );
        }
      },
    );

    Future<void> ctrlJ(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    String value(WidgetTester tester, Finder finder) =>
        tester.widget<TextField>(finder).controller!.text;

    testWidgets(
      'Private and forum replies share the AI dock, focus, selection and effort',
      (tester) async {
        final deps = await _createDeps(
          _FakeWritableAdapter(threadPages: {1: _sampleThreadPage()}),
        );
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          deps.scheduler.close();
          deps.disposeImages();
          await tester.runAsync(deps.database.close);
        });
        final publicModel = _WritingModel();
        final privateModel = _WritingModel()..output = '明天';
        const text = '保密前文，今天见';
        final now = DateTime.utc(2026);
        final effort = find.byKey(const Key('composer_ai_effort'));
        final send = find.byKey(const Key('composer_ai_send'));
        final controls = [
          find.byKey(const Key('composer_ai_drawer')),
          instruction,
          find.text('纠错'),
          effort,
          send,
        ];
        Future<List<Rect>> open(bool private) async {
          final draft = ComposeDraft(
            id: private ? 'pm:4d4y:1:2' : 'reply:4d4y:3479930',
            siteId: private ? 'pm:4d4y:1' : '4d4y',
            kind: ComposeDraftKind.reply,
            boardId: private ? 'private' : '2',
            createdAt: now,
            updatedAt: now,
            markdownBody: text,
          );
          await tester.pumpWidget(
            _appShell(
              deps,
              EditorialComposerWorkspace(
                key: ValueKey(private),
                kind: ComposeDraftKind.reply,
                boardId: draft.boardId,
                boardName: '不应外传的版块',
                threadTitle: '不应外传的标题',
                threadId: private ? null : '3479930',
                isFullModal: true,
                initialDraft: draft,
                privateTarget: private
                    ? (
                        name: '收件人',
                        initial: const TextEditingValue(text: text),
                        changed: (_) {},
                        submit: () => fail('AI must not send mail'),
                        offline: false,
                      )
                    : null,
              ),
              writingModel: publicModel,
              privateModel: privateModel,
            ),
          );
          await tester.pumpAndSettle();
          expect(find.textContaining('已存草稿'), findsOneWidget);
          tester.widget<TextField>(body).controller!.selection =
              const TextSelection(baseOffset: 5, extentOffset: 7);
          await ctrlJ(tester);
          expect(
            tester.widget<TextField>(instruction).focusNode!.hasFocus,
            isTrue,
          );
          expect(find.text('帮拟标题'), findsNothing);
          expect(find.text('局部选区 · 2 字'), findsOneWidget);
          return controls.map(tester.getRect).toList();
        }

        final replyLayout = await open(false);
        expect(await open(true), replyLayout);
        await tap(tester, effort);
        await tap(tester, find.text('深度'));
        await tester.enterText(instruction, '改成明天');
        expect(privateModel.calls, 0);
        await tap(tester, send);
        expect(publicModel.calls, 0);
        expect(privateModel.options!.reasoningEffort, LlmReasoningEffort.high);
        expect(jsonDecode(privateModel.lastInput!), {
          'board': '私信',
          'thread_title': '',
          'instruction': '改成明天',
          'selection': [5, 7],
          'text': '今天',
        });
        await tap(tester, find.text('净稿'));
        expect(
          tester.widget<TextField>(instruction).focusNode!.hasFocus,
          isTrue,
        );
        await tap(tester, find.text('采纳替换'));
        expect(value(tester, body), '保密前文，明天见');
        await tap(tester, find.text('撤回原文'));
        expect(value(tester, body), text);
        await ctrlJ(tester);
        expect(find.text('深度'), findsOneWidget);
        privateModel.wait = true;
        await tester.tap(find.text('纠错'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(find.byKey(const Key('composer_ai_stop')));
        await tester.pumpAndSettle();
        expect(privateModel.token!.isCancelled, isTrue);
        expect(value(tester, body), text);
      },
    );

    testWidgets(
      'Ctrl+J, local selection, diff, clean copy, Enter adoption, undo and no errors',
      (tester) async {
        await setup(tester);
        await tester.enterText(body, '老哥我在试试');
        tester.widget<TextField>(body).controller!.selection =
            const TextSelection(baseOffset: 4, extentOffset: 3);
        await ctrlJ(tester);
        expect(
          tester.widget<TextField>(instruction).focusNode!.hasFocus,
          isTrue,
        );
        expect(find.text('局部选区 · 1 字'), findsOneWidget);
        expect(find.text('帮拟标题'), findsOneWidget);
        expect(
          tester.getSize(find.byKey(const Key('composer_ai_drawer'))).width,
          680,
        );
        await tap(tester, find.text('纠错'));
        expect(find.byKey(const Key('composer_ai_diff')), findsOneWidget);
        await tester.tap(find.text('净稿'), kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(instruction).focusNode!.hasFocus,
          isTrue,
        );
        expect(find.byKey(const Key('composer_ai_clean')), findsOneWidget);
        await tap(tester, find.text('校样'));
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(value(tester, body), '老哥我再试试');
        await tap(tester, find.text('撤回原文'));
        expect(value(tester, body), '老哥我在试试');
        model.output = '在';
        await tap(tester, ai);
        await tap(tester, find.text('纠错'));
        expect(find.textContaining('通读完毕'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(instruction, findsNothing);
        expect(body, findsOneWidget);
      },
    );

    testWidgets(
      'titles, custom instruction, append, stale revisions and cancellation',
      (tester) async {
        await setup(tester);
        await tester.enterText(body, '原文保留测试');
        await tap(tester, ai);
        model.output =
            '{"titles":[{"style":"直述","title":"标题甲一"},{"style":"提问","title":"标题乙二"},{"style":"求助","title":"标题丙三"}]}';
        await tap(tester, find.text('帮拟标题'));
        expect(find.text('4/80'), findsNWidgets(3));
        await tap(tester, find.text('标题乙二'));
        expect(value(tester, title), '标题乙二');
        await tap(tester, ai);
        model.output = '补充内容';
        await tester.enterText(instruction, '补充一段');
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await tester.pumpAndSettle();
        await tap(tester, find.text('插在末尾'));
        expect(value(tester, body), '原文保留测试\n补充内容');
        model.output = '原文保留测试\n补充资料';
        await tap(tester, ai);
        await tap(tester, find.text('纠错'));
        tester.widget<TextField>(body).controller!.text = '采纳前我自己改了';
        await tester.pumpAndSettle();
        expect(find.text('采纳纠错'), findsNothing);
        expect(find.byKey(const Key('composer_ai_diff')), findsNothing);
        expect(value(tester, body), '采纳前我自己改了');
        expect(find.textContaining('已变化'), findsOneWidget);
        model.wait = true;
        await tester.tap(find.text('纠错'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 260));
        expect(find.byType(EditorialAiHairline), findsOneWidget);
        await ctrlJ(tester);
        expect(model.token!.isCancelled, isTrue);
        expect(instruction, findsNothing);
      },
    );

    testWidgets(
      'title selection rejects a stale draft and retries without overriding edits',
      (tester) async {
        await setup(tester);
        await tester.enterText(title, '原来的标题');
        await tester.enterText(body, '原文保留测试');
        await tap(tester, ai);
        model.output =
            '{"titles":[{"style":"直述","title":"标题甲一"},{"style":"提问","title":"标题乙二"},{"style":"求助","title":"标题丙三"}]}';
        await tap(tester, find.text('帮拟标题'));
        await tester.enterText(title, '我刚写好的新标题');
        await tap(tester, find.text('标题甲一'));
        expect(value(tester, title), '我刚写好的新标题');
        expect(find.textContaining('草稿已变化'), findsOneWidget);
        await tap(tester, find.text('重试'));
        await tap(tester, find.text('标题乙二'));
        expect(value(tester, title), '标题乙二');
        await tap(tester, find.text('撤回原文'));
        expect(value(tester, title), '我刚写好的新标题');
      },
    );

    testWidgets(
      'compact reply has no title action or strip even at 320 and 1.5x',
      (tester) async {
        await setup(
          tester,
          compact: true,
          narrow: true,
          tokens: DejavuThemeTokens.songYan,
        );
        await tester.enterText(body, '回复内容测试');
        await tap(tester, ai);
        expect(strip, findsNothing);
        expect(find.text('帮拟标题'), findsNothing);
        expect(instruction, findsOneWidget);
        await tap(tester, find.text('纠错'));
        expect(find.text('采纳纠错').hitTestable(), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('采纳纠错')).dy,
          lessThan(tester.getTopLeft(submit).dy),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'trade strip threshold, no background requests, dismiss and narrow drawer',
      (tester) async {
        await setup(
          tester,
          narrow: true,
          board: '6',
          tokens: DejavuThemeTokens.xuanQi,
        );
        await tester.enterText(title, '  三个字 ');
        await tester.pump();
        expect(strip, findsNothing);
        await tester.enterText(title, '挂盘四字');
        await tester.pump();
        expect(tester.getSize(strip).height, 28);
        expect(find.textContaining('同款近期行情'), findsOneWidget);
        await tester.enterText(title, '');
        await tester.pump();
        expect(strip, findsNothing);
        await tester.enterText(title, '二手设备');
        await tester.enterText(body, '这是一段正文');
        await tester.pump();
        await tap(tester, ai);
        expect(find.text('帮拟标题'), findsOneWidget);
        expect(tester.widget<TextField>(body).focusNode!.hasFocus, isFalse);
        expect(agent.calls, 0);
        expect(model.calls, 0);
        await tap(tester, find.byTooltip('本次草稿忽略判重'));
        await tester.enterText(title, '二手设备更新');
        await tester.pump();
        expect(strip, findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('duplicate search can stop, peek and hand off only on demand', (
      tester,
    ) async {
      await setup(tester);
      await tester.enterText(title, '设备选购');
      await tester.enterText(body, '保留我的正文');
      await tester.pump();
      final container = ProviderScope.containerOf(
        tester.element(body),
        listen: false,
      );
      String? opened;
      container.read(globalSearchLauncherProvider).openSearch =
          ({
            String initialQuery = '',
            bool startInRemote = false,
            bool startInAi = false,
            bool? initialIncludeRemote,
            String? initialAiArtifactId,
            LocalSearchCategory initialCategory = LocalSearchCategory.all,
            String? boardId,
          }) {
            if (startInAi) opened = initialAiArtifactId;
          };
      final store = container.read(livingArtifactStoreProvider);
      await tester.tap(find.text('搜论坛判重'));
      await tester.pump();
      expect(find.byType(EditorialLiveStepLedger), findsOneWidget);
      expect(tester.widget<EditorialButton>(submit).onPressed, isNotNull);
      await tester.tap(find.byKey(const Key('editorial_step_ledger_stop')));
      await tester.pumpAndSettle();
      expect(agent.token!.isCancelled, isTrue);
      await tester.tap(find.text('搜论坛判重'));
      await tester.pump();
      agent.done.complete();
      await tester.pumpAndSettle();
      expect(find.text('原帖有实测'), findsOneWidget);
      expect(tester.widget<EditorialButton>(submit).onPressed, isNotNull);
      await tap(tester, find.text('收起'));
      expect(tester.getSize(strip).height, 28);
      await tap(tester, find.text('展开'));
      await tap(tester, find.text('旧讨论'));
      expect(find.text('保存草稿并跳转原帖'), findsOneWidget);
      await tap(tester, find.byKey(const Key('thread_peek_close_btn')));
      expect(value(tester, body), '保留我的正文');
      expect(await store.load('4d4y', 'qa:test'), isNull);
      await tap(tester, find.text('在 AI 搜索中继续追问 →'));
      expect(opened, 'qa:test');
      expect(
        (await store.load('4d4y', 'qa:test'))!.payload.sources.single.key,
        'T1',
      );
      expect(
        (await deps.database.select(deps.database.composeDraftTable).get())
            .single
            .markdownBody,
        '保留我的正文',
      );
    });
    testWidgets(
      'narrow running and expanded results keep publishing available',
      (tester) async {
        await setup(tester, narrow: true, tokens: DejavuThemeTokens.songYan);
        await tester.enterText(title, '四字主题');
        await tester.enterText(body, '保留我的正文');
        await tester.pump();
        await tester.tap(find.text('搜论坛判重'));
        await tester.pump();
        expect(find.byType(EditorialLiveStepLedger), findsOneWidget);
        expect(tester.takeException(), isNull);
        agent.done.complete();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tap(tester, find.byTooltip('收起'));
        expect(tester.getSize(strip).height, 28);
        await tester.tap(find.byTooltip('重查'));
        await tester.pump();
        await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(agent.token!.isCancelled, isTrue);
        expect(adapter.submittedThreads, hasLength(1));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'two-row dock, envelope protection, in-body preview and local effort',
      (tester) async {
        await setup(tester);
        const original = '我给大家接受一个新客户端';
        const fixed = '我给大家介绍一个新客户端';
        final effort = find.byKey(const Key('composer_ai_effort'));
        final send = find.byKey(const Key('composer_ai_send'));
        final diff = find.byKey(const Key('composer_ai_diff'));
        final clean = find.byKey(const Key('composer_ai_clean'));
        final container = ProviderScope.containerOf(
          tester.element(body),
          listen: false,
        );
        final global = container.read(appSettingsProvider).llmReasoningEffort;
        await tester.enterText(body, original);
        await tap(tester, ai);
        expect(
          tester.getBottomLeft(instruction).dy,
          lessThan(tester.getTopLeft(effort).dy),
        );
        expect(
          tester.getCenter(find.text('纠错')).dx,
          lessThan(tester.getCenter(effort).dx),
        );
        expect(
          tester.getCenter(find.text('帮拟标题')).dy,
          closeTo(tester.getCenter(effort).dy, 2),
        );
        expect(tester.widget<TextField>(instruction).maxLines, 4);
        expect(find.text('极速'), findsOneWidget);
        await tap(tester, effort);
        await tap(tester, find.text('深度'));
        await tap(tester, send);
        expect(model.calls, 0);
        expect(container.read(appSettingsProvider).llmReasoningEffort, global);
        model.output = '{"board":"Discovery","text":"我给大家介绍一个新客户端"}';
        await tap(tester, find.text('纠错'));
        expect(model.options!.reasoningEffort, LlmReasoningEffort.high);
        expect(diff, findsOneWidget);
        expect(tester.getTopLeft(diff), tester.getTopLeft(body));
        expect(
          find.descendant(
            of: find.byKey(const Key('composer_ai_drawer')),
            matching: diff,
          ),
          findsNothing,
        );
        expect(find.textContaining('board', findRichText: true), findsNothing);
        expect(value(tester, body), original);
        expect(find.text('1 处修改'), findsOneWidget);
        await tap(tester, find.text('净稿'));
        expect(
          find.descendant(
            of: clean,
            matching: find.text(fixed, findRichText: true),
          ),
          findsOneWidget,
        );
        expect(value(tester, body), original);
        await tap(tester, find.text('放弃'));
        expect(clean, findsNothing);
        expect(value(tester, body), original);
        model.output = '{"board":"Discovery","bad":"broken"}';
        await tap(tester, find.text('纠错'));
        expect(find.textContaining('返回格式异常'), findsOneWidget);
        expect(find.text('采纳纠错'), findsNothing);
        expect(value(tester, body), original);
        model.output = '{"text":"我给大家介绍一个新客户端"}';
        await tap(tester, find.text('重试'));
        await tap(tester, find.text('采纳纠错'));
        expect(value(tester, body), fixed);
        expect(tester.widget<TextField>(body).focusNode!.hasFocus, isTrue);
        await tap(tester, find.text('撤回原文'));
        expect(value(tester, body), original);
        expect(tester.widget<TextField>(body).focusNode!.hasFocus, isTrue);
        await tap(tester, ai);
        expect(find.text('深度'), findsOneWidget);
        model.output = '翻译后的草稿';
        await tester.enterText(instruction, '翻译成英文');
        await tester.pumpAndSettle();
        await tap(tester, send);
        expect(model.options!.reasoningEffort, LlmReasoningEffort.high);
        expect(diff, findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(diff, findsNothing);
        expect(value(tester, body), original);
      },
    );

    testWidgets(
      'long selection stays in context and original survives submission before adoption',
      (tester) async {
        await setup(tester);
        final prefix = '老哥我又来了。\n' * 40;
        final source = '$prefix我给大家接受一个新客户端。\n后面这行保留。';
        await tester.enterText(title, '测试原稿');
        await tester.enterText(body, source);
        final start = source.indexOf('接受');
        final controller = tester.widget<TextField>(body).controller!;
        controller.selection = TextSelection(
          baseOffset: start,
          extentOffset: start + 2,
        );
        final before = controller.value;
        model.output = '介绍';
        await tap(tester, ai);
        await tap(tester, find.text('纠错'));
        final preview = find.byKey(const Key('composer_ai_proof_viewport'));
        final scroll = find.descendant(
          of: preview,
          matching: find.byType(Scrollable),
        );
        final offset = tester.state<ScrollableState>(scroll).position.pixels;
        expect(offset, greaterThan(0));
        expect(controller.value, before);
        await tap(tester, find.text('净稿'));
        expect(
          tester.state<ScrollableState>(scroll).position.pixels,
          closeTo(offset, 1),
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('composer_ai_clean')),
            matching: find.text(
              source.replaceFirst('接受', '介绍'),
              findRichText: true,
            ),
          ),
          findsOneWidget,
        );
        expect(controller.value, before);
        await tap(tester, submit);
        expect(adapter.submittedThreads.single.body, contains('接受'));
        expect(adapter.submittedThreads.single.body, isNot(contains('介绍')));
      },
    );

    testWidgets('Esc cancels in-flight calls before the composer closes', (
      tester,
    ) async {
      await setup(tester);
      await tester.enterText(title, '四字主题');
      await tester.enterText(body, '正文测试无误');
      await tester.pump();
      await tap(tester, ai);
      model.wait = true;
      await tester.tap(find.text('纠错'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.text('搜论坛判重'));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(model.token!.isCancelled, isTrue);
      expect(agent.token!.isCancelled, isTrue);
      expect(value(tester, body), '正文测试无误');
      expect(instruction, findsNothing);
    });

    testWidgets('offline writing keeps draft and does not invoke models', (
      tester,
    ) async {
      await setup(tester, offline: true);
      await tester.enterText(title, '四字主题');
      await tester.enterText(body, '暂存我的正文');
      await tester.pump();
      await tap(tester, find.text('搜论坛判重'));
      await tap(tester, ai);
      await tap(tester, find.text('纠错'));
      expect(find.textContaining('当前离线'), findsNWidgets(2));
      expect(agent.calls, 0);
      expect(model.calls, 0);
      expect(value(tester, body), '暂存我的正文');
    });

    for (final first in [true, false]) {
      testWidgets(
        'editing first=$first offers appropriate title tools and never searches',
        (tester) async {
          await setup(tester, editPostId: first ? '75008004' : '75008005');
          await tap(tester, ai);
          expect(find.text('帮拟标题'), first ? findsOneWidget : findsNothing);
          expect(strip, findsNothing);
        },
      );
    }

    testWidgets(
      'enter from peek saves only the draft and navigates to the cited thread',
      (tester) async {
        await setup(tester);
        final container = ProviderScope.containerOf(
          tester.element(body),
          listen: false,
        );
        ThreadSelection? opened;
        container
            .read(forumLinkNavigationHandleProvider)
            .openThread = (selection, {pushOrigin}) {
          opened = selection;
        };
        await tester.enterText(title, '保存我的主题');
        await tester.enterText(body, '我的原始正文');
        await tester.pump();
        await tester.tap(find.text('搜论坛判重'));
        await tester.pump();
        agent.done.complete();
        await tester.pumpAndSettle();
        await tap(tester, find.byType(AiCitationChip));
        await tap(tester, find.text('保存草稿并跳转原帖'));
        expect(opened?.threadId, '3479930');
        expect(
          (await deps.database.select(deps.database.composeDraftTable).get())
              .single
              .markdownBody,
          '我的原始正文',
        );
        expect(
          await container
              .read(livingArtifactStoreProvider)
              .load('4d4y', 'qa:test'),
          isNull,
        );
      },
    );

    testWidgets('missing key does not silently fail', (tester) async {
      await setup(tester, configured: false);
      await tester.enterText(title, '测试讨论');
      await tester.enterText(body, '有正文的主题');
      await tester.pump();
      await tap(tester, find.text('搜论坛判重'));
      expect(find.textContaining('API Key'), findsOneWidget);
      await tap(tester, ai);
      await tap(tester, find.text('纠错'));
      expect(find.textContaining('API Key'), findsNWidgets(2));
      expect(tester.widget<EditorialButton>(submit).onPressed, isNotNull);
    });
  });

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

        // Emoji go out as typed; the banner offers forum smilies instead.
        final banner = find.byKey(const Key('composer_emoji_banner'));
        expect(banner, findsOneWidget);
        expect(find.textContaining('在论坛网页上会显示成代码'), findsOneWidget);
        await tester.tap(find.text('换成论坛表情'));
        await tester.pump();
        expect(banner, findsNothing);
        expect(find.byType(SmileyImage), findsOneWidget);

        // Select required category and publish.
        await tester.tap(find.text('手机'));
        await tester.pump();
        await tester.tap(find.byKey(const Key('composer_submit_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(adapter.submittedThreads, hasLength(1));
        expect(adapter.submittedThreads.single.typeId, '1');
        expect(adapter.submittedThreads.single.body, '成色极佳:lol:欢迎询问');
      },
    );

    testWidgets(
      'reopening My Activity within the mirror TTL reuses the local mirror',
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
        Future<void> settle() async {
          await tester.pump();
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump(const Duration(milliseconds: 200));
        }

        await tester.pumpWidget(_appShell(deps, const MyActivityPage()));
        await settle();
        expect((adapter.myThreadCalls, adapter.myPostCalls), (1, 1));

        // Same session, same provider scope: leaving and coming back is free.
        await tester.pumpWidget(_appShell(deps, const SizedBox()));
        await tester.pumpWidget(_appShell(deps, const MyActivityPage()));
        await settle();
        expect((adapter.myThreadCalls, adapter.myPostCalls), (1, 1));

        // The explicit sync button always asks the forum.
        await tester.tap(find.byKey(const Key('activity_sync_btn')));
        await settle();
        expect(adapter.myThreadCalls, 2);
        expect(tester.takeException(), isNull);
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

    testWidgets('mobile dock never exceeds the viewport during IME animation', (
      tester,
    ) async {
      final adapter = _FakeWritableAdapter(
        threadPages: {1: _sampleThreadPage()},
      );
      final deps = await _createDeps(adapter);
      final height = ValueNotifier(700.0);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        height.dispose();
        deps.scheduler.close();
        deps.disposeImages();
        await tester.runAsync(deps.database.close);
      });
      const size = Size(320, 711);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        _appShell(
          deps,
          ValueListenableBuilder<double>(
            valueListenable: height,
            child: const ThreadReaderPane(
              selection: ThreadSelection(
                threadId: '3479930',
                locator: PageNumber(1),
                boardId: '2',
                initialTitle: '硬件开箱与长期体验',
                openComposerOnEnter: true,
              ),
              isWide: false,
            ),
            builder: (_, h, pane) => Align(
              alignment: Alignment.topCenter,
              child: SizedBox(height: h, child: pane),
            ),
          ),
          size: size,
          textScale: 1.5,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('展开书写坞'));
      await tester.pumpAndSettle();
      // The keyboard can shrink the viewport faster than the dock animates.
      for (final next in [540.0, 430.0, 470.0, 700.0]) {
        height.value = next;
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.takeException(), isNull);
        expect(
          tester.getBottomLeft(find.byKey(const Key('mobile_reply_dock'))).dy,
          lessThanOrEqualTo(next + .5),
        );
      }
      await tester.pumpAndSettle();
    });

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
