import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/reader/highlight_widgets.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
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

const _title = '夜拍时打开机身防抖，为什么行人还是模糊？';
const _body = '相机开启了 IBIS 手持夜拍，街边的招牌很清晰，但走动的人还是糊的。';
const _explanation = '**机身防抖**通过移动感光元件来抵消握持时的晃动。它能让静止的招牌更清楚，却无法消除曝光期间行人的移动。';
const _plain = '它能抵消手抖，却不能让人停下来。';
const _answer = '楼主说招牌清晰，回帖建议提高快门速度。';

class _Forum implements ForumAdapter {
  final now = DateTime.now().toUtc();

  final pages = <String>[];
  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => {};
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
          replyCount: 2,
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
    pages.add(threadId);
    return ThreadPage(
      threadId: threadId,
      title: _title,
      page: 1,
      totalPages: 1,
      boardId: '2',
      posts: [
        for (var i = 1; i <= 3; i++)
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
                      : i == 2
                      ? '试试把快门提高到 1/250 秒，再适当调高感光度。'
                      : '夜景人像可以考虑补光。',
                ),
              ]),
            ]),
          ),
      ],
    );
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Selection to inline annotation to persistent Studio QA', (
    tester,
  ) async {
    final forum = _Forum();
    final db = DejavuDatabase(NativeDatabase.memory());
    final scheduler = RequestScheduler(
      minSpacing: Duration.zero,
      maxSpacing: Duration.zero,
    );
    final repo = ForumRepository(adapter: forum, db: db, scheduler: scheduler);
    final dir = await Directory.systemTemp.createTemp('selection-walk');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final calls = <Map<String, dynamic>>[];

    final finish = Completer<void>();
    final cancelled = <int>{};
    server.listen((req) async {
      final call =
          jsonDecode(await utf8.decodeStream(req)) as Map<String, dynamic>;
      calls.add(call);
      final n = calls.length;
      // HttpResponse.done observes the response sink, not the peer closing
      // an unfinished SSE stream. Listen to the socket for FIN/reset.
      final socket = await req.response.detachSocket(writeHeaders: false);
      socket.encoding = utf8;
      socket.write(
        'HTTP/1.1 200 OK\r\nContent-Type: text/event-stream; charset=utf-8\r\nConnection: close\r\n\r\n',
      );

      void send(String text, {bool done = false}) {
        final chunk = {
          'object': 'chat.completion.chunk',
          'id': 'chat-$n',
          'model': 'studio',
          'created': 1700000000,
          'choices': [
            {
              'index': 0,
              'delta': done
                  ? <String, dynamic>{}
                  : {'role': 'assistant', 'content': text},
              'finish_reason': done ? 'stop' : null,
            },
          ],
          if (done)
            'usage': {
              'prompt_tokens': 180,
              'completion_tokens': 38,
              'total_tokens': 218,
            },
        };
        socket.writeln('data: ${jsonEncode(chunk)}\n');
      }

      try {
        socket.writeln(': stream\n');
        if (n != 1) {
          send(switch (n) {
            2 => _explanation,
            3 => _plain,
            _ => _answer,
          });
        }
        await socket.flush();
        if (n == 1 || n == 3) {
          await socket.drain<void>().timeout(const Duration(seconds: 12));
          cancelled.add(n);
          return;
        }
        if (n == 2) await finish.future;
        send('', done: true);
        socket.writeln('data: [DONE]\n');
        await socket.flush();
      } on IOException {
        if (n != 1 && n != 3) rethrow;
        cancelled.add(n);
      } finally {
        socket.destroy();
      }
    });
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
      if (!finish.isCompleted) finish.complete();
      await server.close(force: true);
      scheduler.close();
      deps.disposeImages();
      await db.close();
      await dir.delete(recursive: true);
    });

    Finder key(String name) => find.byKey(Key(name));
    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 430));
      await tester.pump();
    }

    // Android scoped storage keeps captures from the previous installation.
    // Never attempt to overwrite files belonging to that earlier app UID.
    final captureId = DateTime.now().microsecondsSinceEpoch;
    Future<void> snap(String name) async {
      await settle();
      debugPrint(
        'SELECTION $name · calls ${calls.length} · pages ${forum.pages}',
      );
      if (!const bool.fromEnvironment('SELECTION_CAPTURE')) return;
      final out = Directory(
        Platform.isAndroid
            ? '/sdcard/Download/dejavu_selection_walk_$captureId'
            : const String.fromEnvironment(
                'SELECTION_OUT',
                defaultValue: '/tmp/dejavu_selection_walk',
              ),
      );
      await out.create(recursive: true);
      if (name == '01-reader') debugPrint('SELECTION_CAPTURE_DIR=${out.path}');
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

    final store = deps.collectionsStore;
    const postId = '100_1';
    Future<List<LocalPostHighlight>> rows() =>
        store.loadHighlightsForPost(postId);
    Future<void> waitKey(String id) =>
        waitFor(() => key(id).evaluate().isNotEmpty, id);
    await waitKey('feed_100');
    await tap('feed_100');
    await waitFor(
      () => find.textContaining('相机开启了').evaluate().isNotEmpty,
      'post',
    );
    await snap('01-reader');
    final pagesBefore = forum.pages.length;
    Rect word() {
      final paragraph = tester
          .renderObjectList<RenderParagraph>(find.byType(RichText))
          .firstWhere((p) => p.text.toPlainText().contains(_body));
      final offset = paragraph.text.toPlainText().indexOf('IBIS');
      final box = paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: offset, extentOffset: offset + 4),
          )
          .first
          .toRect();
      return box.shift(paragraph.localToGlobal(Offset.zero));
    }

    Future<void> select() async {
      final box = word();
      if (Platform.isAndroid) {
        await tester.longPressAt(box.center);
      } else {
        final drag = await tester.startGesture(
          box.centerLeft + const Offset(1, 0),
          kind: ui.PointerDeviceKind.mouse,
        );
        await tester.pump();
        await drag.moveTo(box.centerRight - const Offset(1, 0));
        await tester.pump();
        await drag.up();
        await settle();
        await tester.tapAt(
          box.center,
          kind: ui.PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
      }
      await waitKey('highlight_toolbar_ai_explain_btn');
      await settle();
    }

    final drawer = find.byType(HighlightInlineAnnotationDrawer);
    String id() =>
        tester.widget<HighlightInlineAnnotationDrawer>(drawer).highlight.id;
    await select();
    await snap('02-toolbar');
    await tap('highlight_toolbar_ai_explain_btn');
    expect(calls, isEmpty);
    expect(await rows(), isEmpty);
    expect(find.textContaining('请先在 AI 引擎'), findsOneWidget);
    await secrets.writeApiKey('fixture');
    await settings.loadSecret();
    await settle();
    await select();
    await tap('highlight_toolbar_ai_explain_btn');
    await waitFor(() => calls.length == 1, 'first-call');
    await snap('03-pending');
    expect(
      tester
          .widget<HighlightInlineAnnotationDrawer>(drawer)
          .highlight
          .exactText,
      'IBIS',
    );
    expect(
      find.descendant(of: drawer, matching: find.byType(EditorialAiHairline)),
      findsOneWidget,
    );
    await tap('highlight_stop_${id()}');
    expect(cancelled, contains(1));
    expect(drawer, findsNothing);
    expect(await rows(), isEmpty);
    expect(await store.loadPostNote(postId), isNull);
    await select();
    await tap('highlight_toolbar_ai_explain_btn');
    await waitFor(
      () => find
          .text(_explanation.replaceAll('**', ''), findRichText: true)
          .evaluate()
          .isNotEmpty,
      'delta',
    );
    final savedId = id();
    await snap('04-stream');
    expect(await rows(), isEmpty);
    finish.complete();
    await waitKey('highlight_studio_$savedId');
    await snap('05-saved');
    expect((await rows()).single.id, savedId);
    expect((await rows()).single.noteText, _explanation);
    expect((await rows()).single.isAi, isTrue);
    expect((await rows()).single.color, HighlightColor.c4);
    expect(container.read(appSettingsProvider).lastHighlightColorKey, 'c2');
    await tap('highlight_mode_simplify_$savedId');
    await waitFor(
      () => find.text(_plain, findRichText: true).evaluate().isNotEmpty,
      'switch',
    );
    await tap('highlight_stop_$savedId');
    expect(cancelled, contains(3));
    await waitKey('highlight_studio_$savedId');
    expect((await rows()).single.aiMode, 'simplify');
    expect((await rows()).single.noteText, _plain);
    expect(forum.pages.length, pagesBefore);
    for (final call in calls) {
      expect(call['tools'], isNull);
      expect(call['reasoning_effort'], 'none');
      expect(call['max_tokens'], 320);
      expect(call['stream'], isTrue);
    }
    expect(
      (await deps.usageLedger.exportRecords()).where(
        (r) => r.feature == AiFeature.selectionExplain,
      ),
      hasLength(3),
    );
    await settings.updateBudgetAndPricing(
      dailyTokenLimit: 1,
      monthlyTokenLimit: 0,
    );
    await settle();
    await tap('highlight_mode_check_$savedId');
    await waitFor(
      () => find.textContaining('用量已达上限').evaluate().isNotEmpty,
      'budget',
    );
    expect(calls, hasLength(3));
    expect((await rows()).single.noteText, _plain);
    await snap('05b-budget');
    await settings.updateBudgetAndPricing(
      dailyTokenLimit: 0,
      monthlyTokenLimit: 0,
    );
    await settle();
    if (Platform.isLinux) {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle();
    } else {
      await tap('highlight_drawer_collapse_$savedId');
    }
    expect(drawer, findsNothing);
    await tester.tapAt(word().center);
    await waitKey('highlight_studio_$savedId');
    expect(calls, hasLength(3));
    await tap('highlight_drawer_edit_$savedId');
    await snap('06-editor');
    if (Platform.isLinux) {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle();
      expect(key('highlight_drawer_input_$savedId'), findsNothing);
      expect(drawer, findsOneWidget);
      await tap('highlight_drawer_edit_$savedId');
    }
    const edited = '$_plain 试试提高快门速度。';
    await tester.enterText(key('highlight_drawer_input_$savedId'), edited);
    if (Platform.isLinux) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    } else {
      await tap('highlight_drawer_save_$savedId');
    }
    await settle();
    expect((await rows()).single.noteText, edited);
    await tap('highlight_drawer_copy_$savedId');
    await waitFor(
      () => find.text('已复制划线原句与批注').evaluate().isNotEmpty,
      'copy-confirmation',
    );
    expect(
      (await Clipboard.getData(Clipboard.kTextPlain))?.text,
      'IBIS\n\n$edited',
    );
    await tap('highlight_drawer_delete_$savedId');
    expect(await rows(), isEmpty);
    await tap('reader_bookmark_toast_secondary');
    expect((await rows()).single.noteText, edited);
    await tester.tapAt(word().center);
    await waitKey('highlight_studio_$savedId');
    await tap('highlight_studio_$savedId');
    await waitKey('ai_qa_input');
    await snap('07-studio');
    final question = tester
        .widget<TextField>(key('ai_qa_input'))
        .controller!
        .text;
    expect(question, contains('IBIS'));
    expect(question, contains(edited));
    expect(key('ai_qa_focused_floor_pill'), findsOneWidget);
    expect(calls, hasLength(3));
    await tap('ai_qa_send');
    await waitFor(
      () => find
          .textContaining(_answer, findRichText: true)
          .evaluate()
          .isNotEmpty,
      'qa',
    );
    await snap('08-qa');
    final qa = await DriftThreadQaStore(db).load('4d4y', '100');
    expect(qa!.turns.single.question, question);
    expect(qa.turns.single.answer, contains(_answer));
    expect(qa.turns.single.focusedFloor, 1);
    debugPrint('SELECTION server saw disconnects $cancelled');
    expect(cancelled, containsAll([1, 3]));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await settle();
  });
}
