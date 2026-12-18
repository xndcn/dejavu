import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:ai_core/ai_core.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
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

const _title = '夜拍时打开机身防抖，为什么行人还是模糊？';
const _body = '相机开启了 IBIS 手持夜拍，街边的招牌很清晰，但走动的人还是糊的。';

class _Forum implements WritableForumAdapter, SearchForumAdapter {
  final now = DateTime.now().toUtc();

  final pages = <String>[];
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
      Uri.parse('https://example.org/$threadId');
  @override
  Future<ThreadListPage> fetchThreadList(
    String boardId, {
    int page = 1,
    ThreadListMode mode = ThreadListMode.latest,
    ThreadListTimeQuery? timeQuery,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) async {
    return ThreadListPage(
      boardId: boardId,
      page: page,
      totalPages: 1,
      mode: mode,
      threads: [
        ThreadSummary(
          id: '100',
          boardId: boardId,
          title: _title,
          authorName: '山川',
          authorId: '4',
          createdDate: now.subtract(const Duration(days: 1)),
          replyCount: 51,
          viewCount: 200,
          lastPostAt: now.subtract(const Duration(minutes: 12)),
          lastPosterName: '云深',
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
    final tail =
        at is LastPage ||
        (at is PageNumber && at.page > 1) ||
        (at is ContainingPost && at.postId.endsWith('_51'));
    pages.add('$threadId/${tail ? 2 : 1}');
    return ThreadPage(
      threadId: threadId,
      title: _title,
      page: tail ? 2 : 1,
      totalPages: 2,
      boardId: '2',
      posts: [
        for (var i = tail ? 51 : 1; i <= (tail ? 52 : 5); i++)
          Post(
            id: '${threadId}_$i',
            sortKey: i,
            floor: i,
            authorName: i == 1 ? '山川' : '南窗',
            authorId: i == 1 ? '4' : '5',
            postedAt: now,
            rawHtml: '',
            contentHash: 'p$i',
            content: Content([
              TextBlock([
                TextRun(
                  i == 1
                      ? _body
                      : i == 51
                      ? '试试把快门提高到 1/250 秒，再适当调高感光度。'
                      : '夜景人像可以考虑补光。',
                ),
              ]),
            ]),
          ),
      ],
    );
  }

  final searches = <String>[];
  int cancelledSearches = 0;
  bool holdSearch = false;
  final submitted = <CreateThreadRequest>[];

  @override
  Future<ForumSearchPage> searchThreads(
    ForumSearchQuery query, {
    ForumCancellation? cancellation,
  }) async {
    searches.add(query.keyword);
    if (holdSearch) {
      final stop = Completer<void>();
      final detach = cancellation!.addListener(stop.complete);
      try {
        await stop.future.timeout(const Duration(seconds: 25));
        cancelledSearches++;
        throw const NetworkException('已停止');
      } finally {
        detach();
      }
    }
    return ForumSearchPage(
      items: (await fetchThreadList('2')).threads.take(1).toList(),
      totalCount: 1,
    );
  }

  @override
  Future<({String threadId, int? page})?> resolvePostLocation(
    String postId, {
    ForumCancellation? cancellation,
  }) async => null;
  @override
  Future<ComposeFormSpec> prepareNewThread(
    String boardId, {
    ForumCancellation? cancellation,
  }) async => ComposeFormSpec(
    formhash: 'fixture',
    posttime: '1780000000',
    boardId: boardId,
    allowAttach: true,
    availableTypes: const [BoardThreadType(id: '3', name: '摄影')],
  );
  @override
  Future<ComposeFormSpec> prepareReply(
    String threadId, {
    String? boardId,
    String? targetPostId,
    ReplyTargetMode? mode,
    ForumCancellation? cancellation,
  }) async => ComposeFormSpec(
    formhash: 'fixture',
    posttime: '1780000000',
    boardId: boardId ?? '2',
    threadId: threadId,
    allowAttach: true,
  );
  @override
  Future<UploadedAttachment> uploadImage(
    UploadImageRequest request, {
    TransferProgressCallback? onProgress,
    ForumCancellation? cancellation,
  }) => throw UnimplementedError();
  @override
  Future<PostSubmitResult> createReply(
    ReplyRequest request, {
    ForumCancellation? cancellation,
  }) => throw UnimplementedError();
  @override
  Future<PostSubmitResult> createThread(
    CreateThreadRequest request, {
    ForumCancellation? cancellation,
  }) async {
    submitted.add(request);
    return const PostSubmitResult(threadId: '100', boardId: '2');
  }
}

const _reportedDraft = '我给大家接受一个新客户端';
const _reportedFix = '我给大家介绍一个新客户端';
const _draft = '老哥，手贱换了台相机。\n夜拍时我在试试防抖，行人还是糊的，看不懂。';
const _correct = '老哥，手贱换了台相机。\n夜拍时我再试试防抖，行人还是糊的，看不懂。';
const _suggested = '夜拍行人模糊，开防抖也没用？';

/// Loopback gateway. Production request, cancellation, VFS, storage, and
/// navigation run unchanged. Never send draft text to a real endpoint.
class _Gateway {
  final calls = <Map<String, dynamic>>[];
  bool holdStream = false;
  bool malformed = true;
  int disconnects = 0;
  int checks = 0;
  bool hasHandoff = false;
  String? replyContext;
  Future<void> handle(HttpRequest req) async {
    final body =
        jsonDecode(await utf8.decodeStream(req)) as Map<String, dynamic>;
    calls.add(body);
    final messages = (body['messages'] as List).cast<Map<String, dynamic>>();
    final schema = body['response_format']?['json_schema']?['name'];
    if (schema == 'composer_duplicate_check') {
      final round = messages.where((m) => m['role'] == 'tool').length;
      // The next draft needs fresh queries to exercise cancellation instead of cached results.
      final actions = [
        (
          'sql',
          {'query': 'SELECT tid, title FROM v_threads WHERE tid = \'100\''},
        ),
        (
          'forum_sync',
          {'action': 'search_remote', 'query': checks == 0 ? '夜拍 防抖' : '街拍 防抖'},
        ),
        (
          'forum_sync',
          {'action': 'search_remote', 'query': checks == 0 ? '行人 快门' : '夜景 快门'},
        ),
        (
          'forum_sync',
          {'action': 'fetch_thread', 'thread_id': 'T1', 'mode': 'peek'},
        ),
      ];
      final done = round >= actions.length;
      if (done) checks++;
      final answer = jsonEncode({
        'has_duplicates': true,
        'verdict': '同样是夜拍行人模糊，已有实测。',
        'matches': [
          {
            'ref': 'T1',
            'thread_id': '100',
            'title': _title,
            'reason': '把快门提高到 1/250 秒，走动的人就清楚了。',
            'jump_floor': 51,
          },
          {
            'ref': 'T1',
            'thread_id': '404',
            'title': '虚构来源',
            'reason': '无效',
            'jump_floor': 2,
          },
        ],
      });
      req.response.headers.contentType = ContentType.json;
      req.response.write(
        jsonEncode({
          'id': 'chat-$round',
          'object': 'chat.completion',
          'model': 'studio',
          'choices': [
            {
              'index': 0,
              'message': {
                'role': 'assistant',
                'content': done ? answer : null,
                if (!done)
                  'tool_calls': [
                    {
                      'id': 'tool-$round',
                      'type': 'function',
                      'function': {
                        'name': actions[round].$1,
                        'arguments': jsonEncode(actions[round].$2),
                      },
                    },
                  ],
              },
              'finish_reason': done ? 'stop' : 'tool_calls',
            },
          ],
          'usage': {
            'prompt_tokens': 80,
            'completion_tokens': 30,
            'total_tokens': 110,
          },
        }),
      );
      await req.response.close();
      return;
    }

    final last = messages.last['content'] as String;
    String output;
    if (schema == 'composer_titles') {
      output = jsonEncode({
        'titles': [
          {'style': '提问', 'title': _suggested},
          {'style': '求助', 'title': '晚上拍行人怎么设置快门？'},
          {'style': '直述', 'title': '手持夜拍，背景清楚人却糊了'},
        ],
      });
    } else if (last == _reportedDraft) {
      // Real endpoints sometimes echo the entire envelope, or truncate it.
      output = malformed
          ? '{"board":"Discovery","text":"截断的返回'
          : jsonEncode({'board': 'Discovery', 'text': _reportedFix});
    } else if (last == _draft || last == _correct || last == '在试试') {
      output = last.replaceFirst('在试试', '再试试');
    } else if (last.startsWith('{')) {
      final data = jsonDecode(last) as Map<String, dynamic>;
      replyContext = data['reply_target'] as String?;
      output = '我再试试把快门调到 1/250 秒。';
    } else {
      hasHandoff = jsonEncode(messages).contains('T1#51');
      output = '原帖提到夜拍行人时要提高快门速度。[T1#51]';
    }
    final socket = await req.response.detachSocket(writeHeaders: false);
    socket.encoding = utf8;
    socket.write(
      'HTTP/1.1 200 OK\r\nContent-Type: text/event-stream; charset=utf-8\r\nConnection: close\r\n\r\n',
    );
    void send(String text, {bool done = false}) {
      final chunk = {
        'object': 'chat.completion.chunk',
        'id': 'chat-${calls.length}',
        'created': 1700000000,
        'model': 'studio',
        'choices': [
          {
            'index': 0,
            'delta': done ? <String, dynamic>{} : {'content': text},
            'finish_reason': done ? 'stop' : null,
          },
        ],
        if (done)
          'usage': {
            'prompt_tokens': 90,
            'completion_tokens': 30,
            'total_tokens': 120,
          },
      };
      socket.writeln('data: ${jsonEncode(chunk)}\n');
    }

    try {
      if (last == _reportedDraft) {
        send(output.substring(0, 1));
        await socket.flush();
        send(output.substring(1));
      } else {
        send(output);
      }
      await socket.flush();
      if (holdStream) {
        try {
          await socket.drain<void>().timeout(const Duration(seconds: 25));
        } on IOException {
          // A peer reset also confirms that Stop closed the transport.
        }
        disconnects++;
        return;
      }
      send('', done: true);
      socket.writeln('data: [DONE]\n');
      await socket.flush();
    } finally {
      socket.destroy();
    }
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Composer proof, duplicate research, search handoff and reply', (
    tester,
  ) async {
    final forum = _Forum();
    final db = DejavuDatabase(NativeDatabase.memory());
    final scheduler = RequestScheduler(
      minSpacing: Duration.zero,
      maxSpacing: Duration.zero,
    );
    final repo = ForumRepository(adapter: forum, db: db, scheduler: scheduler);
    final dir = await Directory.systemTemp.createTemp('composer-walk');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final gateway = _Gateway();
    server.listen(gateway.handle);
    SharedPreferences.setMockInitialValues({
      'themePreference': 'xuanPaper',
      'llmBaseUrl': 'http://127.0.0.1:${server.port}/v1',
      'llmModel': 'studio',
      'llmApiMode': 'chatCompletions',
      'llmReasoningEffort': 'high',
      'aiEnabled': true,
      'dejavu.ai.notif_permission_requested': true,
    });
    final prefs = await SharedPreferences.getInstance();
    final secrets = MemorySecretStore();
    final summaries = DriftSummaryStore(db);
    final deps = AppDependencies(
      // The gateway is local. Desktop test hosts can lack a system D-Bus.
      networkPolicy: NetworkPolicyMonitor(
        check: () async => const [ConnectivityResult.wifi],
        changes: const Stream.empty(),
      ),
      adapter: forum,
      database: db,
      scheduler: scheduler,
      repository: repo,
      prefetcher: Prefetcher(repo),
      summaryStore: summaries,
      hotRadarStore: DriftHotRadarStore(db),
      dailyDigestStore: DriftDailyDigestStore(db),
      usageLedger: DriftUsageLedger(db),
      cacheEvictor: CacheEvictor(db),
      historyPruner: HistoryPruner(db),
      avatarCache: AvatarDiskCache(dir),
      prefs: prefs,
      secretStore: secrets,
      supportDirPath: dir.path,
    );
    final capture = GlobalKey();
    addTearDown(() async {
      await server.close(force: true);
      scheduler.close();
      deps.disposeImages();
      await db.close();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    Finder key(String name) => find.byKey(Key(name));
    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pump();
    }

    // Android scoped storage keeps captures from the previous installation.
    // Never attempt to overwrite files belonging to that earlier app UID.
    final captureId = DateTime.now().microsecondsSinceEpoch;
    Future<void> snap(String name) async {
      await settle();
      debugPrint(
        'COMPOSER $name · calls ${gateway.calls.length} · pages ${forum.pages}',
      );
      if (!const bool.fromEnvironment('COMPOSER_CAPTURE')) return;
      final out = Directory(
        Platform.isAndroid
            ? '/sdcard/Download/dejavu_composer_walk_$captureId'
            : const String.fromEnvironment(
                'COMPOSER_OUT',
                defaultValue: '/tmp/dejavu_composer_walk',
              ),
      );
      await out.create(recursive: true);
      debugPrint('COMPOSER_CAPTURE_DIR=${out.path}');
      final boundary =
          capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(
        pixelRatio: Platform.isAndroid ? 2 : 1,
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      await File(
        '${out.path}/$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
    }

    Future<void> waitFor(bool Function() ready, String name) async {
      for (var i = 0; i < 100; i++) {
        if (ready()) return;
        await tester.pump(const Duration(milliseconds: 100));
      }
      await snap('error-$name');
      fail('Timeout $name');
    }

    Future<void> tap(String id) async {
      await waitFor(
        () => key(id).hitTestable().evaluate().isNotEmpty,
        'tap-$id',
      );
      await tester.tap(key(id));
      await settle();
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: secrets,
            ),
          ),
        ],
        child: RepaintBoundary(
          key: capture,
          child: const DejavuApp(enableWindowControls: false),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      capture.currentContext!,
      listen: false,
    );
    final settings = container.read(appSettingsProvider.notifier);

    final store = container.read(livingArtifactStoreProvider);
    final isPhone = Platform.isAndroid;
    final editor = key('composer_markdown_input');
    final subject = key('composer_subject_input');
    final drawer = key('composer_ai_drawer');
    final strip = key('composer_duplicate_strip');
    final instruction = key('composer_ai_instruction');
    final button = key('composer_submit_button');
    TextEditingController controller(Finder f) =>
        tester.widget<TextField>(f).controller!;
    Future<void> hit(Finder target, String name) async {
      await waitFor(() => target.evaluate().isNotEmpty, name);
      if (target.hitTestable().evaluate().isEmpty) {
        await tester.ensureVisible(target.first);
        await settle();
      }
      await waitFor(
        () => target.hitTestable().evaluate().isNotEmpty,
        'visible-$name',
      );
      await tester.tap(target.hitTestable().first);
      await settle();
    }

    Future<void> action(String label) => hit(find.text(label), label);
    Future<void> shortcut(LogicalKeyboardKey key, {bool ctrl = false}) async {
      if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await settle();
    }

    Future<void> openCheck({bool skipFirstSearch = false}) async {
      forum.holdSearch = skipFirstSearch;
      await action('搜论坛判重');
      if (skipFirstSearch) {
        await waitFor(() => forum.searches.length == 4, 'skip-search-start');
        forum.holdSearch = false;
        await hit(key('editorial_step_skip_forum_sync'), 'skip');
        await waitFor(() => forum.cancelledSearches == 2, 'skip-cancelled');
      }
      await waitFor(
        () => key('composer_match_100').evaluate().isNotEmpty,
        'result',
      );
      expect(find.text('虚构来源'), findsNothing);
      expect(tester.widget<EditorialButton>(button).onPressed, isNotNull);
      await settle();
    }

    try {
      await waitFor(() => key('feed_100').evaluate().isNotEmpty, 'feed');
      await settle();
      debugPrint(
        'COMPOSER viewport ${tester.view.physicalSize}/${tester.view.devicePixelRatio} · ${MediaQuery.textScalerOf(tester.element(key("feed_100"))).scale(14)}',
      );
      await settings.updateAppearance(
        themePreference: DejavuThemePreference.xuanQi,
      );
      await settle();
      await tap('feed_new_thread_button');
      await tester.enterText(subject, '夜拍');
      await settle();
      expect(strip, findsNothing);
      await tester.enterText(subject, '新的 4D4Y 客户端');
      await tester.enterText(editor, _reportedDraft);
      await settle();
      expect(tester.getSize(strip).height, 28);
      expect(gateway.calls, isEmpty);
      expect(forum.searches, isEmpty);
      await snap('01-new');
      if (isPhone) {
        await tap('composer_toolbar_ai_btn');
      } else {
        await shortcut(LogicalKeyboardKey.keyJ, ctrl: true);
        expect(
          tester.widget<TextField>(instruction).focusNode!.hasFocus,
          isTrue,
        );
      }
      await action('纠错');
      expect(find.textContaining('API Key'), findsOneWidget);
      expect(gateway.calls, isEmpty);
      await secrets.writeApiKey('local-walkthrough');
      await settings.loadSecret();
      await settle();
      await tap('composer_ai_effort');
      await snap('01-effort');
      await action('均衡');
      expect(gateway.calls, isEmpty);
      await action('纠错');
      await waitFor(
        () => find.textContaining('返回格式异常').evaluate().isNotEmpty,
        'invalid-envelope',
      );
      expect(gateway.calls.single['reasoning_effort'], 'medium');
      expect(controller(editor).text, _reportedDraft);
      expect(find.text('采纳纠错'), findsNothing);
      await snap('01-invalid');
      gateway.malformed = false;
      await action('重试');
      await waitFor(
        () => key('composer_ai_diff').evaluate().isNotEmpty,
        'echoed-envelope',
      );
      expect(controller(editor).text, _reportedDraft);
      expect(find.textContaining('board', findRichText: true), findsNothing);
      await snap('01-proof');
      await action('净稿');
      await snap('01-clean');
      await action('采纳纠错');
      expect(controller(editor).text, _reportedFix);
      await action('撤回原文');
      expect(controller(editor).text, _reportedDraft);
      expect(tester.widget<TextField>(editor).focusNode!.hasFocus, isTrue);
      await tester.enterText(editor, _draft);
      expect(controller(editor).text, _draft, reason: 'first edit after undo');
      await settings.updateAppearance(
        themePreference: DejavuThemePreference.xuanPaper,
      );
      await settle();
      await tester.enterText(subject, '夜拍行人怎么拍清楚');
      await settle();
      await tap('composer_toolbar_ai_btn');
      expect(find.text('均衡'), findsOneWidget);
      await action('纠错');
      await waitFor(
        () => key('composer_ai_diff').evaluate().isNotEmpty,
        'proof',
      );
      expect(controller(editor).text, _draft);
      await snap('02-diff');
      await action('净稿');
      expect(key('composer_ai_clean'), findsOneWidget);
      if (isPhone) {
        await action('采纳纠错');
      } else {
        expect(
          tester.widget<TextField>(instruction).focusNode!.hasFocus,
          isTrue,
        );
        await shortcut(LogicalKeyboardKey.enter);
      }
      expect(controller(editor).text, _correct);
      await action('撤回原文');
      expect(controller(editor).text, _draft);
      await tester.tap(editor);
      final from = _draft.indexOf('在试试');
      controller(editor).selection = TextSelection(
        baseOffset: from,
        extentOffset: from + 3,
      );
      await settle();
      await tap('composer_toolbar_ai_btn');
      await action('纠错');
      expect(find.text('局部选区 · 3 字'), findsOneWidget);
      expect(jsonEncode(gateway.calls.last), isNot(contains('手贱换了')));
      await snap('03-selection');
      await action('采纳纠错');
      expect(controller(editor).text, _correct);
      await tap('composer_toolbar_ai_btn');
      await action('纠错');
      await waitFor(
        () => find.textContaining('通读完毕').evaluate().isNotEmpty,
        'unchanged',
      );
      await snap('04-clean');
      await action('帮拟标题');
      await waitFor(
        () => find.text(_suggested).evaluate().isNotEmpty,
        'titles',
      );
      await snap('05-titles');
      for (final title in [_suggested, '晚上拍行人怎么设置快门？', '手持夜拍，背景清楚人却糊了']) {
        expect(find.text(title).hitTestable(), findsOneWidget);
      }
      await action(_suggested);
      expect(controller(subject).text, _suggested);
      await tap('composer_toolbar_ai_btn');
      gateway.holdStream = true;
      await action('纠错');
      await snap('06-stream');
      if (isPhone) {
        await action('停止');
        await hit(find.byTooltip('关闭校样'), 'close-drawer');
      } else {
        await shortcut(LogicalKeyboardKey.escape);
      }
      await waitFor(() => gateway.disconnects == 1, 'disconnect');
      gateway.holdStream = false;
      expect(controller(editor).text, _correct);
      expect(drawer, findsNothing);
      await settings.updateAppearance(
        themePreference: DejavuThemePreference.songYan,
      );
      await settle();
      forum.holdSearch = true;
      await action('搜论坛判重');
      await waitFor(() => forum.searches.isNotEmpty, 'search');
      expect(find.byType(EditorialLiveStepLedger), findsWidgets);
      expect(tester.widget<EditorialButton>(button).onPressed, isNotNull);
      await snap('07-ledger');
      await tap('editorial_step_ledger_stop');
      await waitFor(() => forum.cancelledSearches == 1, 'cancel-search');
      forum.holdSearch = false;
      await openCheck();
      expect(forum.searches.length, 3);
      for (final call in gateway.calls.where(
        (m) =>
            m['response_format']?['json_schema']?['name'] ==
            'composer_duplicate_check',
      )) {
        expect(
          (call['tools'] as List).map((tool) => tool['function']['name']),
          unorderedEquals(['sql', 'sh', 'forum_sync']),
        );
      }
      expect(forum.pages, contains('100/2'));
      await snap('08-match');
      await hit(find.byType(AiCitationChip).first, 'floor-chip');
      await waitFor(
        () => find.text('保存草稿并跳转原帖').evaluate().isNotEmpty,
        'peek-open',
      );
      await snap('09-peek');
      await tap('thread_peek_close_btn');
      expect(controller(editor).text, _correct);
      expect(
        await store.listByKind('4d4y', LivingArtifactKind.adHocQa),
        isEmpty,
      );
      final savedRemote = container
          .read(appSettingsProvider)
          .aiSearchIncludeRemote;
      await action('在 AI 搜索中继续追问 →');
      await waitFor(
        () => key('ai_search_composer_input').evaluate().isNotEmpty,
        'handoff',
      );
      await settle();
      final saved = (await store.listByKind(
        '4d4y',
        LivingArtifactKind.adHocQa,
      )).single;
      expect(saved.payload.summaryMd, contains('[T1#51]'));
      expect(key('ai_search_turn_${saved.qaTurns.single.id}'), findsOneWidget);
      expect(
        (await db.select(db.composeDraftTable).get()).single.markdownBody,
        _correct,
      );
      expect(
        container.read(appSettingsProvider).aiSearchIncludeRemote,
        savedRemote,
      );
      final searchFocus = tester
          .widget<TextField>(key('ai_search_composer_input'))
          .focusNode!;
      if (isPhone) expect(searchFocus.hasFocus, isFalse);
      await snap('10-handoff');
      final receipt = key('ai_search_trace_toggle_${saved.qaTurns.single.id}');
      final header = find.descendant(
        of: receipt,
        matching: key('editorial_step_ledger_header'),
      );
      final steps = find.descendant(
        of: receipt,
        matching: key('editorial_step_ledger_timeline'),
      );
      expect(header, findsOneWidget);
      expect(steps, findsNothing);
      await hit(header, 'expand-search-steps');
      expect(steps, findsOneWidget);
      expect(
        tester.widget<EditorialLiveStepLedger>(receipt).steps.length,
        saved.qaTurns.single.steps.length,
      );
      await snap('10a-search-steps');
      await hit(header, 'collapse-search-steps');
      expect(steps, findsNothing);
      await tester.enterText(key('ai_search_composer_input'), '具体快门速度是多少？');
      await settle();
      await tap('ai_search_send_btn');
      await waitFor(
        () =>
            find.byKey(const Key('ai_search_running_turn')).evaluate().isEmpty,
        'followup',
      );
      await settle();
      expect((await store.load('4d4y', saved.id))!.qaTurns, hasLength(2));
      expect(gateway.hasHandoff, isTrue);
      if (isPhone) expect(searchFocus.hasFocus, isFalse);
      expect(find.byType(EditorialLiveStepLedger), findsNWidgets(2));
      await snap('11-followup');
      await tap(
        isPhone ? 'unified_search_back_btn' : 'unified_search_close_btn',
      );
      await settings.updateAppearance(
        themePreference: DejavuThemePreference.xuanQi,
      );
      await settle();
      await tap('feed_new_thread_button');
      await tester.enterText(subject, '另一个夜拍问题');
      await tester.enterText(editor, '我打算接着原帖讨论。');
      await settle();
      await openCheck(skipFirstSearch: true);
      expect(forum.searches.length, 5);
      await hit(key('composer_match_100'), 'reopen');
      await tap('thread_peek_enter_full_btn');
      await waitFor(
        () => key('floor_header_100_51').evaluate().isNotEmpty,
        'landing',
      );
      expect(
        await store.listByKind('4d4y', LivingArtifactKind.adHocQa),
        hasLength(1),
      );
      expect(await db.select(db.composeDraftTable).get(), hasLength(2));
      await snap('12-original');
      await hit(key('floor_reply_100_51'), 'reply');
      // Wait for the reply dock and its input connection before injecting text.
      await hit(editor, 'focus-reply');
      final nativeInput =
          isPhone && const bool.fromEnvironment('COMPOSER_NATIVE_INPUT');
      final reply = nativeInput ? 'camera-51' : '老哥，我在试试。';
      if (nativeInput) {
        debugPrint('COMPOSER_IME_READY');
        await waitFor(() => controller(editor).text == reply, 'native-input');
      } else {
        await tester.enterText(editor, reply);
      }
      expect(controller(editor).text, reply, reason: 'reply input');
      await settle();
      expect(controller(editor).text, reply, reason: 'keyboard layout');
      await snap('13-draft');
      await tap('composer_toolbar_ai_btn');
      expect(strip, findsNothing);
      expect(find.text('帮拟标题'), findsNothing);
      expect(controller(editor).text, reply, reason: 'open assistant');
      await hit(instruction, 'focus-command');
      await tester.enterText(instruction, '按楼上提到的快门速度回复');
      expect(controller(editor).text, reply, reason: 'command focus');
      // Allow the split button to rebuild from the newly entered text.
      await settle();
      await hit(key('composer_ai_send'), 'send-instruction');
      await waitFor(
        () => key('composer_ai_diff').evaluate().isNotEmpty,
        'reply-result',
      );
      expect(gateway.replyContext, contains('1/250'));
      expect(controller(editor).text, reply, reason: 'preview preserves draft');
      await snap('14-reply');
      expect(
        key('composer_ai_diff').hitTestable(),
        findsOneWidget,
        reason: 'Diff must be visible before accepting the revision',
      );
      await action('插在末尾');
      expect(controller(editor).text, startsWith('$reply\n'));
      expect(controller(editor).text, contains('1/250'));
      await action('撤回原文');
      expect(controller(editor).text, reply);
      await snap('15-restored');
      final records = await deps.usageLedger.exportRecords();
      expect(
        records.map((e) => e.feature),
        containsAll([
          AiFeature.composerAssist,
          AiFeature.prePostDuplicateCheck,
          AiFeature.forumGlobalQa,
        ]),
      );
      expect(forum.submitted, isEmpty);
      debugPrint(
        'COMPOSER_OK requests=${gateway.calls.length} checks=${gateway.checks} remote=${forum.searches.length} disconnected=${gateway.disconnects} cancelledSearches=${forum.cancelledSearches} ledger=${records.length}',
      );
    } catch (_) {
      await snap('error-final');
      rethrow;
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await settle();
    }
  });
}
