import 'dart:async';
import 'dart:io';

import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/compose/composer_send_status.dart';
import 'package:dejavu/features/compose/editorial_composer.dart';
import 'package:dejavu/features/compose/post_delivery.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _text = '薄荷和韭菜都活下来了，放几张图给你参考。';

class _Upload {
  _Upload(this.onProgress);
  final TransferProgressCallback? onProgress;
  final done = Completer<UploadedAttachment>();
}

/// Every forum call waits until the test answers it.
class _Forum implements EditableForumAdapter, MyActivityForumAdapter {
  final uploads = <_Upload>[];
  final posts = <Completer<PostSubmitResult>>[];
  final sentBodies = <String>[];
  List<MyPostEntry> mine = [_mine('以前的回帖', thread: '1')];
  Object? checkError;
  int checks = 0;

  static MyPostEntry _mine(String excerpt, {String thread = '100'}) =>
      MyPostEntry(
        postId: '7501',
        threadId: thread,
        threadTitle: '阳台',
        boardId: '2',
        boardName: 'Discovery',
        excerpt: excerpt,
        postedAt: DateTime.utc(2026, 12, 25, 7),
      );

  @override
  String get siteId => '4d4y';

  ComposeFormSpec get _spec => ComposeFormSpec(
    formhash: '00000000',
    posttime: '${DateTime.utc(2026, 12, 25, 6).millisecondsSinceEpoch ~/ 1000}',
    boardId: '2',
    threadId: '100',
    allowAttach: true,
    uploadUid: '1',
    uploadHash: 'hash',
    prefilledMessage: _text,
  );

  @override
  Future<ComposeFormSpec> prepareReply(
    String threadId, {
    String? boardId,
    String? targetPostId,
    ReplyTargetMode? mode,
    ForumCancellation? cancellation,
  }) async => _spec;

  @override
  Future<ComposeFormSpec> prepareEditPost({
    required String threadId,
    required String postId,
    String? boardId,
    int page = 1,
    ForumCancellation? cancellation,
  }) async => _spec;

  @override
  Future<UploadedAttachment> uploadImage(
    UploadImageRequest request, {
    TransferProgressCallback? onProgress,
    ForumCancellation? cancellation,
  }) {
    final upload = _Upload(onProgress);
    uploads.add(upload);
    cancellation?.addListener(
      () => upload.done.completeError(const NetworkException('网络请求失败')),
    );
    return upload.done.future;
  }

  Future<PostSubmitResult> _send(String body, ForumCancellation? cancel) {
    final answer = Completer<PostSubmitResult>();
    posts.add(answer);
    sentBodies.add(body);
    cancel?.addListener(
      () => answer.completeError(const NetworkException.unconfirmed('网络请求失败')),
    );
    return answer.future;
  }

  @override
  Future<PostSubmitResult> createReply(
    ReplyRequest request, {
    ForumCancellation? cancellation,
  }) => _send(request.body, cancellation);

  @override
  Future<PostSubmitResult> editPost(
    EditPostRequest request, {
    ForumCancellation? cancellation,
  }) => _send(request.body, cancellation);

  @override
  Future<MyPostsPage> fetchMyPosts({
    int page = 1,
    String? pagePath,
    ForumCancellation? cancellation,
  }) async {
    checks++;
    if (checkError case final error?) throw error;
    return MyPostsPage(items: mine, page: 1, totalPages: 1);
  }

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _timeout = NetworkException.unconfirmed('等待服务器响应超时，请稍后重试');

void main() {
  late _Forum forum;
  late AppDependencies deps;
  late List<PostSubmitResult> submitted;

  final body = find.byKey(const Key('composer_markdown_input'));
  final send = find.byKey(const Key('composer_submit_button'));
  final stop = find.byKey(const Key('composer_cancel_send'));
  final status = find.byKey(const Key('composer_send_status_text'));

  String statusText(WidgetTester tester) =>
      tester.widget<Text>(status).data ?? '';

  Future<void> settle(WidgetTester tester) async {
    // Database and file work needs real time; the spinner never settles.
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> finishCheck(WidgetTester tester) async {
    for (final pause in [0, 4, 9]) {
      await tester.pump(Duration(seconds: pause));
      await settle(tester);
    }
  }

  Future<void> show(
    WidgetTester tester, {
    ComposeDraft? draft,
    String thread = '100',
    bool edit = false,
    double textScale = 1,
    DejavuThemeTokens tokens = DejavuThemeTokens.xuanPaper,
  }) async {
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
        child: MaterialApp(
          theme: DejavuThemeFactory.materialTheme(tokens),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: EditorialComposerWorkspace(
              kind: edit ? ComposeDraftKind.editPost : ComposeDraftKind.reply,
              boardId: '2',
              boardName: 'Discovery',
              threadId: thread,
              threadTitle: '阳台',
              postId: edit ? '7500' : null,
              isMobile: true,
              initialDraft: edit ? null : draft,
              onSubmitted: submitted.add,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> open(
    WidgetTester tester, {
    List<int> images = const [],
    bool edit = false,
    Size size = const Size(420, 700),
    double textScale = 1,
    DejavuThemeTokens tokens = DejavuThemeTokens.xuanPaper,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    forum = _Forum();
    submitted = [];
    final db = DejavuDatabase(NativeDatabase.memory());
    final scheduler = RequestScheduler(
      minSpacing: Duration.zero,
      maxSpacing: Duration.zero,
    );
    final repo = ForumRepository(adapter: forum, db: db, scheduler: scheduler);
    deps = AppDependencies(
      adapter: forum,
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
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 40));
      scheduler.close();
      deps.disposeImages();
      await tester.runAsync(db.close);
    });
    final attachments = <ComposeAttachment>[];
    if (images.isNotEmpty) {
      final dir = Directory.systemTemp.createTempSync('compose_send');
      addTearDown(() => dir.deleteSync(recursive: true));
      for (final (i, size) in images.indexed) {
        final file = File('${dir.path}/$i.png')
          ..writeAsBytesSync(img.encodePng(img.Image(width: 4, height: 4)));
        attachments.add(
          ComposeAttachment(
            localId: 'p$i',
            filePath: file.path,
            filename: '$i.png',
            sizeBytes: size,
          ),
        );
      }
    }
    final now = DateTime.utc(2026, 12, 25);
    final draft = ComposeDraft(
      id: ComposeDraft.replyDraftId('4d4y', '100'),
      siteId: '4d4y',
      kind: ComposeDraftKind.reply,
      boardId: '2',
      boardName: 'Discovery',
      threadId: '100',
      threadTitle: '阳台',
      subject: '',
      markdownBody: _text,
      attachments: attachments,
      updatedAt: now,
      createdAt: now,
    );
    if (!edit) {
      await tester.runAsync(() => ComposeDraftStore(db).upsertDraft(draft));
    }
    await show(
      tester,
      draft: draft,
      edit: edit,
      textScale: textScale,
      tokens: tokens,
    );
    await settle(tester);
  }

  Future<ComposeDraft?> savedDraft(WidgetTester tester) => tester
      .runAsync(
        () => ComposeDraftStore(
          deps.database,
        ).getDraft(ComposeDraft.replyDraftId('4d4y', '100')),
      )
      .then((draft) => draft);

  testWidgets('images report real progress, then the post its own stages', (
    tester,
  ) async {
    await open(tester, images: [1 << 20, 3 << 20]);
    final footer = tester.getRect(send).bottom;
    await tester.tap(send);
    await settle(tester);
    expect(statusText(tester), '上传图片 1/2 · 0%');
    expect(find.text('上传中 0%'), findsOneWidget);
    expect(find.text('排队中'), findsOneWidget);

    forum.uploads[0].onProgress!(50, 100);
    await tester.pump();
    expect(find.text('上传中 50%'), findsOneWidget);
    expect(statusText(tester), '上传图片 1/2 · 12%', reason: 'weighted by size');
    final line = tester.widget<EditorialAiHairline>(
      find.byKey(const Key('composer_send_progress')),
    );
    expect(line.determinateProgress, closeTo(.125, .001));
    expect(line.color, DejavuThemeTokens.xuanPaper.accentPrimary);

    await tester.pump(const Duration(seconds: 6));
    expect(statusText(tester), '图片 1/2 · 没有进展，已等 6 秒');
    forum.uploads[0].onProgress!(100, 100);
    await tester.pump();
    expect(find.text('等论坛处理'), findsOneWidget);
    expect(statusText(tester), '图片 1/2 已传完，等论坛处理');
    expect(tester.getRect(stop).bottom, footer, reason: 'nothing moves');

    forum.uploads[0].done.complete(
      const UploadedAttachment(aid: '1', isImage: true),
    );
    await settle(tester);
    expect(find.text('已上传'), findsOneWidget);
    expect(statusText(tester), '上传图片 2/2 · 25%');
    forum.uploads[1].done.complete(
      const UploadedAttachment(aid: '2', isImage: true),
    );
    await settle(tester);
    expect(statusText(tester), '正在提交正文…');
    expect(find.text('停止等待'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(statusText(tester), startsWith('等待论坛确认'));
    await tester.pump(const Duration(seconds: 7));
    expect(statusText(tester), startsWith('论坛响应慢，仍在等'));

    forum.posts.single.complete(
      const PostSubmitResult(threadId: '100', postId: '7501'),
    );
    await settle(tester);
    expect(submitted.single.postId, '7501');
    expect(forum.checks, 0, reason: 'a confirmed reply needs no check');
    expect(await savedDraft(tester), isNull);
  });

  testWidgets('text is locked while it is being sent', (tester) async {
    await open(tester);
    await tester.tap(send);
    await settle(tester);
    await tester.enterText(body, '发送途中改的字');
    expect(tester.widget<TextField>(body).controller!.text, _text);
    forum.posts.single.complete(const PostSubmitResult(threadId: '100'));
    await settle(tester);
  });

  testWidgets('a lost answer is looked up instead of sent twice', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(send);
    await settle(tester);
    forum.mine = [_Forum._mine(_text), ...forum.mine];
    forum.posts.single.completeError(_timeout);
    await settle(tester);
    expect(submitted.single.postId, '7501');
    expect(forum.checks, 1);
    expect(forum.posts, hasLength(1));
    expect(await savedDraft(tester), isNull);
  });

  testWidgets('a reply that never arrived is looked up before resending', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(send);
    await settle(tester);
    forum.posts.single.completeError(_timeout);
    await settle(tester);
    expect(statusText(tester), '正在核对是否已经发出…');
    await finishCheck(tester);
    expect(find.textContaining('论坛里也没有查到这条回复'), findsOneWidget);
    expect(find.textContaining('离线撰写模式'), findsNothing);
    expect(forum.checks, 3);
    expect((await savedDraft(tester))?.markdownBody, _text);

    await tester.tap(find.text('重新发送'));
    await settle(tester);
    expect(forum.checks, 4);
    forum.posts.last.complete(const PostSubmitResult(threadId: '100'));
    await settle(tester);
    expect(forum.posts, hasLength(2));
    expect(submitted, hasLength(1));
  });

  testWidgets('a late arrival is not sent twice', (tester) async {
    await open(tester);
    await tester.tap(send);
    await settle(tester);
    forum.posts.single.completeError(_timeout);
    await finishCheck(tester);
    forum.mine = [_Forum._mine(_text)];
    await tester.tap(find.text('重新发送'));
    await settle(tester);
    expect(forum.posts, hasLength(1));
    expect(submitted.single.postId, '7501');
    expect(await savedDraft(tester), isNull);
  });

  testWidgets('a failed resend still remembers the first attempt', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(send);
    await settle(tester);
    forum.checkError = const NetworkException();
    forum.posts.single.completeError(_timeout);
    await finishCheck(tester);
    expect(find.text('再核对一次'), findsOneWidget);
    await tester.tap(find.text('重新发送'));
    await settle(tester);
    expect(forum.posts, hasLength(2), reason: 'the user was warned');
    forum.posts.last.completeError(
      const RateLimitedException('两次发表间隔', Duration(seconds: 2)),
    );
    await settle(tester);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    forum
      ..checkError = null
      ..mine = [_Forum._mine(_text)];
    await tester.tap(send);
    await settle(tester);
    expect(forum.posts, hasLength(2), reason: 'the first one had arrived');
    expect(submitted.single.postId, '7501');
  });

  testWidgets('a resend stops when its check fails for the first time', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(send);
    await settle(tester);
    forum.posts.single.completeError(_timeout);
    await finishCheck(tester);
    forum.checkError = const NetworkException();
    await tester.tap(find.text('重新发送'));
    await settle(tester);
    expect(forum.posts, hasLength(1));
    expect(find.textContaining('可能已经发出'), findsOneWidget);
  });

  testWidgets('reopening while waiting continues instead of sending again', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(send);
    await settle(tester);
    final draft = await savedDraft(tester);
    await show(tester, thread: '200');
    await settle(tester);
    await show(tester, draft: draft);
    await settle(tester);
    expect(statusText(tester), startsWith('正在提交正文'));
    expect(send, findsNothing);
    await tester.enterText(body, '改写');
    expect(tester.widget<TextField>(body).controller!.text, _text);

    forum.posts.single.completeError(_timeout);
    await finishCheck(tester);
    expect(find.textContaining('论坛里也没有查到这条回复'), findsOneWidget);

    // The warning is still there next time, for the same text.
    await show(tester, thread: '200');
    await settle(tester);
    await show(tester, draft: draft);
    await settle(tester);
    expect(find.textContaining('论坛里也没有查到这条回复'), findsOneWidget);
    forum.mine = [_Forum._mine(_text)];
    await tester.tap(find.text('重新发送'));
    await settle(tester);
    expect(forum.posts, hasLength(1));
    expect(submitted, hasLength(1));
  });

  testWidgets('an inconclusive check warns and can be repeated', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(send);
    await settle(tester);
    forum.checkError = const NetworkException();
    forum.posts.single.completeError(_timeout);
    await finishCheck(tester);
    expect(find.textContaining('可能已经发出'), findsOneWidget);
    forum
      ..checkError = null
      ..mine = [_Forum._mine(_text)];
    await tester.tap(find.text('再核对一次'));
    await settle(tester);
    expect(submitted.single.postId, '7501');
    expect(forum.posts, hasLength(1));
  });

  testWidgets('stopping the wait still checks the forum', (tester) async {
    await open(tester);
    await tester.tap(send);
    await settle(tester);
    await tester.tap(stop);
    await settle(tester);
    expect(statusText(tester), '正在核对是否已经发出…');
    await finishCheck(tester);
    expect(find.textContaining('已停止等待'), findsOneWidget);
    expect(submitted, isEmpty);
  });

  testWidgets('an interrupted upload keeps finished images', (tester) async {
    await open(tester, images: [1 << 20, 1 << 20]);
    await tester.tap(send);
    await settle(tester);
    forum.uploads[0].done.complete(
      const UploadedAttachment(aid: '1', isImage: true),
    );
    await settle(tester);
    forum.uploads[1].done.completeError(
      const NetworkException.unconfirmed('网络没有响应，发送中断了'),
    );
    await settle(tester);
    expect(find.textContaining('图片 2/2 没传完'), findsOneWidget);
    expect(find.textContaining('离线撰写模式'), findsNothing);
    expect(forum.checks, 0, reason: 'an upload is not a post');
    await tester.tap(find.text('继续发送'));
    await settle(tester);
    expect(forum.uploads, hasLength(3), reason: 'only the second image again');

    await tester.tap(stop);
    await settle(tester);
    expect(find.textContaining('已取消发送'), findsOneWidget);
    expect(find.text('点击重试'), findsNothing, reason: 'cancelled, not failed');
    expect(find.text('发送回复'), findsOneWidget);
  });

  testWidgets('closing while waiting still clears a published draft', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(send);
    await settle(tester);
    expect((await savedDraft(tester))?.markdownBody, _text);
    await tester.pumpWidget(const SizedBox.shrink());
    forum.posts.single.complete(
      const PostSubmitResult(threadId: '100', postId: '7501'),
    );
    await settle(tester);
    expect(await savedDraft(tester), isNull);
    expect(submitted, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an outcome is announced only when no composer shows it', (
    tester,
  ) async {
    await open(tester);
    final container = ProviderScope.containerOf(tester.element(send));
    final deliveries = container.read(postDeliveriesProvider);
    final told = <PostOutcome>[];
    final sub = deliveries.unattended.listen((e) => told.add(e.outcome));
    addTearDown(sub.cancel);
    await tester.tap(send);
    await settle(tester);
    final draft = await savedDraft(tester);
    forum.posts.single.completeError(_timeout);
    await finishCheck(tester);
    expect(told, isEmpty);

    await tester.tap(find.text('重新发送'));
    await settle(tester);
    expect(forum.posts, hasLength(2));
    await show(tester, thread: '200');
    await settle(tester);
    forum.posts.last.completeError(const NetworkException('连接失败'));
    await settle(tester);
    expect(told.single, isA<PostFailed>());

    // The attempt before it is still unconfirmed.
    await show(tester, draft: draft);
    await settle(tester);
    expect(find.textContaining('连接失败'), findsOneWidget);
    forum.mine = [_Forum._mine(_text)];
    await tester.tap(send);
    await settle(tester);
    expect(forum.posts, hasLength(2));
    expect(submitted.single.postId, '7501');
    expect(told, hasLength(1));
  });

  for (final posting in [false, true]) {
    testWidgets('another thread is not locked by a send in progress '
        '(${posting ? 'posting' : 'uploading'})', (tester) async {
      await open(tester, images: posting ? [] : [1 << 20]);
      await tester.tap(send);
      await settle(tester);
      await show(tester, thread: '200');
      await settle(tester);
      expect(status, findsNothing);
      await tester.enterText(body, '写给另一个帖子的话');
      if (posting) {
        forum.posts.single.complete(
          const PostSubmitResult(threadId: '100', postId: '7501'),
        );
      }
      await settle(tester);
      expect(tester.widget<TextField>(body).controller!.text, '写给另一个帖子的话');
      expect(find.text('发送回复'), findsOneWidget);
      expect(find.textContaining('取消发送'), findsNothing);
      expect(submitted, isEmpty);
      expect(await savedDraft(tester), posting ? isNull : isNotNull);
    });
  }

  testWidgets('an unconfirmed edit is simply saved again', (tester) async {
    await open(tester, edit: true);
    await tester.tap(send);
    await settle(tester);
    expect(statusText(tester), '正在保存修改…');
    forum.posts.single.completeError(_timeout);
    await settle(tester);
    expect(find.textContaining('再保存一次也不会重复'), findsOneWidget);
    expect(find.text('保存修改'), findsOneWidget);
    expect(forum.checks, 0);
  });

  testWidgets('an edit keeps its source mode while images upload', (
    tester,
  ) async {
    await open(tester, edit: true);
    await tester.tap(send);
    await settle(tester);
    final toggle = find.byKey(const Key('composer_toggle_source_mode_btn'));
    final label = tester
        .widget<Text>(find.descendant(of: toggle, matching: find.byType(Text)))
        .data!;
    await tester.tap(toggle);
    await tester.pump();
    expect(find.text(label), findsOneWidget);
    forum.posts.single.complete(const PostSubmitResult(threadId: '100'));
    await settle(tester);
  });

  testWidgets('every stage fits 320dp at 1.5x text', (tester) async {
    await open(
      tester,
      images: [1 << 20, 1 << 20],
      size: const Size(320, 640),
      textScale: 1.5,
      tokens: DejavuThemeTokens.xuanQi,
    );
    await tester.tap(send);
    await settle(tester);
    await tester.pump(const Duration(seconds: 12));
    expect(statusText(tester), '图片 1/2 · 已等 12 秒');
    for (final upload in [0, 1]) {
      forum.uploads[upload].done.complete(
        UploadedAttachment(aid: '$upload', isImage: true),
      );
      await settle(tester);
    }
    await tester.pump(const Duration(seconds: 12));
    expect(statusText(tester), startsWith('等待确认'));
    forum.checkError = const NetworkException();
    forum.posts.single.completeError(_timeout);
    await finishCheck(tester);
    expect(find.text('再核对一次'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('labels stay within one stage per state', () {
    const single = ComposerSendState(ComposerSendStage.uploading, progress: .4);
    expect(single.label(0), '上传图片 · 40%');
    expect(
      const ComposerSendState(ComposerSendStage.deleting).label(9),
      '正在删除…',
    );
  });
}
