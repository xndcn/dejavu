import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:image/image.dart' as img;
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _out = String.fromEnvironment('COMPOSE_APP_OUT');
const _title = '阳台上种什么能活过冬天？';

/// Every write waits until the walkthrough answers it.
class _Forum implements WritableForumAdapter, MyActivityForumAdapter {
  final now = DateTime.now().toUtc();
  final posts = <String>['薄荷去年冻死了，韭菜倒是活得好好的。'];
  final threads = <({String id, String title})>[];
  final requests = <({String text, Completer<PostSubmitResult> done})>[];
  final uploads =
      <
        ({
          TransferProgressCallback? progress,
          Completer<UploadedAttachment> done,
          ForumCancellation? cancel,
        })
      >[];
  int checks = 0;

  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => {ForumCapability.posting};
  @override
  Stream<SessionState> get sessionChanges => const Stream.empty();
  @override
  Future<Session> restoreSession() async =>
      Session(siteId: siteId, userId: '1', username: '读者', restoredAt: now);
  @override
  Future<Session> login(LoginRequest request) => restoreSession();
  @override
  Future<void> logout() async {}
  @override
  Future<void> close() async {}
  @override
  Future<List<Board>> fetchBoards() async => [];
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://example.invalid/$threadId');

  ThreadSummary _summary(String id, String title, String boardId) =>
      ThreadSummary(
        id: id,
        boardId: boardId,
        title: title,
        authorName: '山川',
        authorId: '4',
        createdDate: now.subtract(const Duration(days: 1)),
        replyCount: posts.length - 1,
        viewCount: 200,
        lastPostAt: now.subtract(const Duration(minutes: 12)),
        lastPosterName: '云深',
      );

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
    mode: mode,
    threads: [
      for (final t in threads.reversed) _summary(t.id, t.title, boardId),
      _summary('100', _title, boardId),
    ],
  );

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    final own = threads.where((t) => t.id == threadId).firstOrNull;
    final texts = own == null ? posts : ['新主题的正文'];
    return ThreadPage(
      threadId: threadId,
      title: own?.title ?? _title,
      boardId: '2',
      page: 1,
      totalPages: 1,
      posts: [
        for (final (i, text) in texts.indexed)
          Post(
            id: '$threadId${i + 1}',
            sortKey: i + 1,
            floor: i + 1,
            authorName: i == 0 ? '山川' : '读者',
            authorId: i == 0 ? '4' : '1',
            postedAt: now,
            rawHtml: '',
            contentHash: '$threadId-$i-$text',
            content: Content([
              TextBlock([TextRun(text)]),
            ]),
          ),
      ],
    );
  }

  ComposeFormSpec _form(String boardId, [String? threadId]) => ComposeFormSpec(
    formhash: 'fixture',
    posttime: '${DateTime.now().millisecondsSinceEpoch ~/ 1000}',
    boardId: boardId,
    threadId: threadId,
    allowAttach: true,
    uploadUid: '1',
    uploadHash: 'fixture',
  );
  @override
  Future<ComposeFormSpec> prepareNewThread(
    String boardId, {
    ForumCancellation? cancellation,
  }) async => _form(boardId);
  @override
  Future<ComposeFormSpec> prepareReply(
    String threadId, {
    String? boardId,
    String? targetPostId,
    ReplyTargetMode? mode,
    ForumCancellation? cancellation,
  }) async => _form(boardId ?? '2', threadId);

  @override
  Future<UploadedAttachment> uploadImage(
    UploadImageRequest request, {
    TransferProgressCallback? onProgress,
    ForumCancellation? cancellation,
  }) {
    final done = Completer<UploadedAttachment>();
    uploads.add((progress: onProgress, done: done, cancel: cancellation));
    cancellation?.addListener(() {
      if (!done.isCompleted) {
        done.completeError(const NetworkException('网络请求失败'));
      }
    });
    return done.future;
  }

  Future<PostSubmitResult> _write(String text, ForumCancellation? cancel) {
    final done = Completer<PostSubmitResult>();
    requests.add((text: text, done: done));
    cancel?.addListener(() {
      if (!done.isCompleted) {
        done.completeError(const NetworkException.unconfirmed('网络请求失败'));
      }
    });
    return done.future;
  }

  @override
  Future<PostSubmitResult> createReply(
    ReplyRequest request, {
    ForumCancellation? cancellation,
  }) => _write(request.body, cancellation);
  @override
  Future<PostSubmitResult> createThread(
    CreateThreadRequest request, {
    ForumCancellation? cancellation,
  }) => _write(request.title, cancellation);

  /// Stores the latest reply like the forum would.
  PostSubmitResult storeReply() {
    posts.add(requests.last.text);
    return PostSubmitResult(threadId: '100', postId: '100${posts.length}');
  }

  void lose() => requests.last.done.completeError(
    const NetworkException.unconfirmed('等待服务器响应超时，请稍后重试'),
  );

  @override
  Future<MyPostsPage> fetchMyPosts({
    int page = 1,
    String? pagePath,
    ForumCancellation? cancellation,
  }) async {
    checks++;
    return MyPostsPage(
      page: 1,
      totalPages: 1,
      items: [
        for (var i = posts.length; i > 1; i--)
          MyPostEntry(
            postId: '100$i',
            threadId: '100',
            threadTitle: _title,
            boardId: '2',
            boardName: 'Discovery',
            excerpt: posts[i - 1],
            postedAt: DateTime.now().toUtc(),
          ),
        MyPostEntry(
          postId: '1',
          threadId: '1',
          threadTitle: '旧帖',
          boardId: '2',
          boardName: 'Discovery',
          excerpt: '以前的回帖',
          postedAt: now.subtract(const Duration(days: 9)),
        ),
      ],
    );
  }

  @override
  Future<MyThreadsPage> fetchMyThreads({
    int page = 1,
    String? pagePath,
    ForumCancellation? cancellation,
  }) async {
    checks++;
    return MyThreadsPage(
      page: 1,
      totalPages: 1,
      items: [
        for (final t in threads.reversed)
          MyThreadEntry(
            threadId: t.id,
            title: t.title,
            boardId: '2',
            boardName: 'Discovery',
            lastPosterName: '读者',
            lastPostAt: DateTime.now().toUtc(),
          ),
        MyThreadEntry(
          threadId: '7',
          title: '很久以前的主题',
          boardId: '2',
          boardName: 'Discovery',
          lastPosterName: '云深',
          lastPostAt: now.subtract(const Duration(days: 9)),
        ),
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('App shell: sending, leaving, returning and resending', (
    tester,
  ) async {
    final forum = _Forum();
    final db = DejavuDatabase(NativeDatabase.memory());
    final scheduler = RequestScheduler(
      minSpacing: Duration.zero,
      maxSpacing: Duration.zero,
    );
    final repo = ForumRepository(adapter: forum, db: db, scheduler: scheduler);
    final dir = await Directory.systemTemp.createTemp('compose-app-walk');
    SharedPreferences.setMockInitialValues({
      'themePreference': 'xuanPaper',
      'session_user_id': '1',
      'session_username': '读者',
      'session_site_id': '4d4y',
      'dejavu.ai.notif_permission_requested': true,
      'ocr.guidePromptSeen': true,
      'semantic.guidePromptSeen': true,
    });
    final prefs = await SharedPreferences.getInstance();
    final deps = AppDependencies(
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
      avatarCache: AvatarDiskCache(dir),
      networkPolicy: NetworkPolicyMonitor(
        check: () async => const [ConnectivityResult.wifi],
        changes: const Stream.empty(),
      ),
      prefs: prefs,
      secretStore: MemorySecretStore(),
      supportDirPath: dir.path,
    );
    addTearDown(() async {
      scheduler.close();
      deps.disposeImages();
      await db.close();
      if (dir.existsSync()) await dir.delete(recursive: true);
    });
    final photo = File('${dir.path}/balcony.png')
      ..writeAsBytesSync(img.encodePng(img.Image(width: 320, height: 240)));

    final capture = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
        child: RepaintBoundary(
          key: capture,
          child: const DejavuApp(enableWindowControls: false),
        ),
      ),
    );

    final phone = Platform.isAndroid;
    final drafts = ComposeDraftStore(db);
    final editor = find.byKey(const Key('composer_markdown_input'));
    final send = find.byKey(const Key('composer_submit_button'));
    final stop = find.byKey(const Key('composer_cancel_send'));
    final status = find.byKey(const Key('composer_send_status_text'));
    final pill = find.byKey(
      Key(phone ? 'mobile_reply_pill' : 'desktop_reply_floating_pill'),
    );

    bool shows(Finder f) => f.evaluate().isNotEmpty;
    String statusText() =>
        shows(status) ? tester.widget<Text>(status.first).data ?? '' : '-';

    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    Future<void> snap(String name) async {
      await settle();
      debugPrint(
        'COMPOSE APP $name · ${statusText()} · writes '
        '${forum.requests.length} checks ${forum.checks}',
      );
      expect(tester.takeException(), isNull, reason: name);
      if (_out.isEmpty) return;
      final boundary =
          capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: phone ? 1.5 : 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      await Directory(_out).create(recursive: true);
      await File('$_out/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    }

    Future<void> waitFor(String name, bool Function() ready) async {
      for (var i = 0; i < 250; i++) {
        if (ready()) return;
        await tester.pump(const Duration(milliseconds: 80));
      }
      await snap('timeout-$name');
      fail('Timed out: $name');
    }

    Future<void> hit(Finder f, String name) async {
      await waitFor(name, () => shows(f.hitTestable()));
      await tester.tap(f.hitTestable().first);
      await settle();
    }

    Future<void> closeComposer() async {
      if (phone) {
        await hit(find.byTooltip('关闭（草稿自动保存）'), 'close');
      } else {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle();
      }
      await waitFor('closed', () => !shows(editor));
    }

    Future<ComposeDraft?> saved() =>
        drafts.getDraft(ComposeDraft.replyDraftId('4d4y', '100'));

    try {
      await hit(find.byKey(const Key('feed_100')), 'thread');

      // 1. Close while waiting, come back, and get the answer.
      const first = '韭菜和小葱都行，盆要深一点。';
      await hit(pill, 'reply');
      await hit(editor, 'focus');
      await tester.enterText(editor, first);
      await settle();
      await hit(send, 'send');
      await waitFor('posting', () => forum.requests.length == 1);
      await snap('01-waiting');
      await closeComposer();
      await snap('02-closed');
      await hit(pill, 'reopen');
      await waitFor('continued', () => shows(status));
      expect(shows(send), isFalse, reason: 'cannot be sent twice');
      expect(tester.widget<TextField>(editor).controller!.text, first);
      await snap('03-continued');
      forum.requests.last.done.complete(forum.storeReply());
      await waitFor('dock closed', () => !shows(editor));
      await waitFor(
        'own reply',
        () => shows(find.textContaining(first, findRichText: true)),
      );
      await snap('04-sent');
      expect(await saved(), isNull);

      // 2. The answer arrives while the composer is closed.
      const second = '补充一句，北阳台基本没戏。';
      await hit(pill, 'reply 2');
      await hit(editor, 'focus 2');
      await tester.enterText(editor, second);
      await settle();
      await hit(send, 'send 2');
      await waitFor('posting 2', () => forum.requests.length == 2);
      await closeComposer();
      forum.storeReply();
      forum.lose();
      await waitFor('told', () => shows(find.textContaining('回复已发送')));
      await snap('05-sent-while-closed');
      expect(await saved(), isNull);
      expect(forum.requests, hasLength(2));

      // 3. Never stored: told while closed, then resent from the dock.
      const third = '小番茄也可以，就是要记得搭架子。';
      await hit(pill, 'reply 3');
      await hit(editor, 'focus 3');
      await tester.enterText(editor, third);
      await settle();
      await hit(send, 'send 3');
      await waitFor('posting 3', () => forum.requests.length == 3);
      await closeComposer();
      forum.lose();
      await waitFor('told 3', () => shows(find.textContaining('没有确认发出')));
      await snap('06-unconfirmed-while-closed');
      await hit(find.text('查看'), 'open from notice');
      await waitFor('warning', () => shows(find.text('重新发送')));
      await snap('07-unconfirmed');
      await hit(send, 'resend');
      await waitFor('resent', () => forum.requests.length == 4);
      forum.requests.last.done.complete(forum.storeReply());
      await waitFor('dock closed 3', () => !shows(editor));
      expect(await saved(), isNull);

      // 4. A long upload survives changing the size of the dock.
      final now = DateTime.now().toUtc();
      await drafts.upsertDraft(
        ComposeDraft(
          id: ComposeDraft.replyDraftId('4d4y', '100'),
          siteId: '4d4y',
          kind: ComposeDraftKind.reply,
          boardId: '2',
          boardName: 'Discovery',
          threadId: '100',
          threadTitle: _title,
          subject: '',
          markdownBody: '放一张我家阳台的图。',
          attachments: [
            ComposeAttachment(
              localId: 'p1',
              filePath: photo.path,
              filename: 'balcony.png',
              sizeBytes: photo.lengthSync(),
            ),
          ],
          updatedAt: now,
          createdAt: now,
        ),
      );
      await settle();
      await hit(pill, 'reply 4');
      await hit(send, 'send 4');
      await waitFor('uploading', () => forum.uploads.isNotEmpty);
      forum.uploads.single.progress!(40, 100);
      await snap('08-uploading');
      for (final round in ['expand', 'again']) {
        final expand = find.byTooltip('展开书写坞').hitTestable();
        final shrink = find.byTooltip('还原高度').hitTestable();
        final target = shows(expand) ? expand : shrink;
        if (shows(target)) await hit(target, round);
        expect(
          forum.uploads.single.cancel!.isCancelled,
          isFalse,
          reason: round,
        );
        expect(statusText(), contains('40%'), reason: round);
      }
      await snap('09-uploading-resized');
      forum.uploads.single.done.complete(
        const UploadedAttachment(aid: '9', isImage: true),
      );
      await waitFor('posting 5', () => forum.requests.length == 5);
      await hit(stop, 'stop waiting');
      forum.storeReply();
      await waitFor('found after stop', () => !shows(editor));
      expect(forum.requests, hasLength(5));

      // 5. A new thread whose answer is lost.
      if (phone) {
        await tester.binding.handlePopRoute();
        await settle();
      }
      await hit(find.byKey(const Key('feed_new_thread_button')), 'new thread');
      await hit(find.byKey(const Key('composer_subject_input')), 'subject');
      await tester.enterText(
        find.byKey(const Key('composer_subject_input')),
        '过冬的菜能不能直接种在泡沫箱里？',
      );
      await tester.enterText(editor, '打算下周动手，求经验。');
      await settle();
      await hit(send, 'publish');
      await waitFor('posting 6', () => forum.requests.length == 6);
      await snap('10-publishing');
      forum.lose();
      await waitFor('not found', () => shows(find.text('重新发布')));
      await snap('11-not-found');
      // Leaving and starting over brings the warning back.
      if (phone) {
        await tester.binding.handlePopRoute();
      } else {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      }
      await waitFor('modal closed', () => !shows(editor));
      await settle();
      await hit(find.byKey(const Key('feed_new_thread_button')), 'reopen new');
      await waitFor('warned again', () => shows(find.text('重新发布')));
      // It was only slow: stored before the user tries again.
      forum.threads.add((id: '900', title: forum.requests.last.text));
      await hit(send, 'publish again');
      await waitFor('opened', () => !shows(editor));
      await waitFor(
        'new thread',
        () => shows(find.textContaining('新主题的正文', findRichText: true)),
      );
      await snap('12-new-thread');
      expect(forum.requests, hasLength(6), reason: 'not published twice');
      expect(await db.select(db.composeDraftTable).get(), isEmpty);
    } catch (_) {
      await snap('error');
      rethrow;
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await settle();
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}
