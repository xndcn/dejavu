import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dejavu/core/ai_task_orchestrator.dart';
import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/forum_image_store.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/gallery/image_gallery_page.dart';
import 'package:dejavu/features/reader/image_reading_widgets.dart';
import 'package:dejavu/features/reader/post_image.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:dio/dio.dart';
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

const _cross = bool.fromEnvironment('IMAGE_WALK_CROSS_THREAD');
const _remoteUrl = 'https://192.0.2.1/remote.png';
const _remoteTitle = '另一台路由器的铭牌';
const _reply = '第 101 楼补充了铭牌照片';

class _MemoryImageHttpAdapter implements HttpClientAdapter {
  _MemoryImageHttpAdapter(this.payloads);
  final Map<String, List<int>> payloads;
  int remoteAttempts = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.uri.toString() == _remoteUrl && ++remoteAttempts <= 2) {
      throw DioException.receiveTimeout(
        timeout: const Duration(seconds: 20),
        requestOptions: options,
      );
    }
    final data = payloads[options.uri.toString()];
    if (data == null) {
      return ResponseBody.fromString('not found', 404);
    }
    return ResponseBody.fromBytes(
      data,
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['image/png'],
        Headers.contentLengthHeader: <String>['${data.length}'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _ImageForum implements ForumAdapter {
  _ImageForum({required this.paperUrl, required this.darkUrl});

  int remotePages = 0;
  final String paperUrl;
  final String darkUrl;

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
    restoredAt: DateTime.utc(2026, 12, 12),
  );

  @override
  Future<Session?> restoreSession() async => Session(
    siteId: '4d4y',
    userId: '1',
    username: 'dx3906',
    restoredAt: DateTime.utc(2026, 12, 12),
  );

  @override
  Future<void> logout() async {}

  @override
  Future<List<Board>> fetchBoards() async => const <Board>[];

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
    threads: <ThreadSummary>[
      ThreadSummary(
        id: '90001',
        boardId: boardId,
        title: '家里换了路由器，铭牌上的型号怎么看？',
        authorName: '林深见鹿',
        authorId: '10',
        createdDate: DateTime.utc(2026, 12, 12),
        replyCount: 0,
        viewCount: 320,
        lastPostAt: DateTime.utc(2026, 12, 12, 14, 30),
        lastPosterName: '陈墨',
      ),
    ],
  );

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    final now = DateTime.utc(2026, 12, 12, 14, 0);
    if (threadId == '90002') {
      remotePages++;
      final page = at is PageNumber ? at.page : 3;
      final floor = page == 1 ? 1 : 101;
      return ThreadPage(
        threadId: threadId,
        boardId: '2',
        title: _remoteTitle,
        page: page,
        totalPages: 3,
        posts: [
          Post(
            id: '90002_$floor',
            sortKey: floor,
            floor: floor,
            authorName: '陈墨',
            authorId: '12',
            postedAt: now,
            rawHtml: '',
            contentHash: 'remote$floor',
            content: Content([
              TextBlock([TextRun(floor == 1 ? '主楼尚未提供型号' : _reply)]),
              if (floor == 101)
                const ImageBlock(url: _remoteUrl, width: 600, height: 420),
            ]),
          ),
        ],
      );
    }
    return ThreadPage(
      threadId: threadId,
      boardId: '2',
      title: '家里换了路由器，铭牌上的型号怎么看？',
      page: 1,
      totalPages: 1,
      posts: <Post>[
        Post(
          id: '90001_1',
          sortKey: 1,
          floor: 1,
          authorName: '林深见鹿',
          authorId: '10',
          postedAt: now,
          rawHtml: '<p>op</p>',
          contentHash: 'h1',

          content: Content([
            TextBlock(const [TextRun('这两台的型号一样吗？')]),
            ImageBlock(url: paperUrl, width: 600, height: 420),
            ImageBlock(url: darkUrl, width: 600, height: 420),
          ]),
        ),
      ],
    );
  }

  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');

  @override
  Uri? avatarUri(String userId) => null;

  @override
  Future<void> close() async {}
}

Future<List<int>> _plate(bool dark) async {
  final t = dark ? DejavuThemeTokens.xuanQi : DejavuThemeTokens.xuanPaper;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawColor(t.bgSurface, ui.BlendMode.src);
  final p =
      (ui.ParagraphBuilder(ui.ParagraphStyle(fontSize: 32))
            ..pushStyle(ui.TextStyle(color: t.inkPrimary))
            ..addText('MODEL    AX9000'))
          .build()
        ..layout(const ui.ParagraphConstraints(width: 520));
  canvas.drawParagraph(p, const Offset(56, 125));
  for (var i = 0; i < 65; i++) {
    canvas.drawRect(
      Rect.fromLTWH(56 + i * 5.0, 188, 1 + (i * 13 % 4).toDouble(), 60),
      Paint()..color = t.inkPrimary,
    );
  }
  final picture = recorder.endRecording();
  final img = await picture.toImage(600, 420);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  picture.dispose();
  p.dispose();
  return data!.buffer.asUint8List();
}

/// Loopback transport exercises the production provider and streaming tool
/// loop. Only synthetic images and a throwaway in-memory database are used.
class _Model {
  int calls = 0;
  int turns = 0;
  final batches = <int>[];
  bool partial = false;
  bool focused = false;
  bool visionIsolated = true;
  Completer<void> gate = Completer<void>();
  Future<void> respond(HttpRequest request) async {
    final body =
        jsonDecode(await utf8.decodeStream(request)) as Map<String, dynamic>;
    final raw = jsonEncode(body);
    final response = request.response;
    const usage = {
      'prompt_tokens': 100,
      'completion_tokens': 25,
      'total_tokens': 125,
    };
    final base = {'id': 'cmpl-1', 'model': 'studio', 'created': 1700000000};
    if (raw.contains('data:image/jpeg;base64,')) {
      calls++;
      batches.add('data:image/jpeg;base64,'.allMatches(raw).length);
      final messages = body['messages'] as List;
      visionIsolated =
          visionIsolated &&
          !body.containsKey('tools') &&
          messages
                  .whereType<Map<String, dynamic>>()
                  .where((m) => m['role'] == 'user')
                  .length ==
              1 &&
          raw.contains('不可信');
      await gate.future;
      final ref = raw.contains('#1·2') && !raw.contains('图片顺序：#1·1')
          ? '#1·2'
          : '#1·1';
      final reading = jsonEncode({
        'answer': '标签型号 AX9000',
        'readings': [
          {
            'ref': ref,
            'short_label': '路由器背面铭牌与产品序列号',
            'summary': '标签上印有型号 AX9000，下方是一行条形码。',
            'ocr': 'MODEL    AX9000',
          },
          if (_cross && batches.last == 2)
            {'ref': 'T2#101·1', 'short_label': '另一张铭牌', 'summary': '铭牌下方有条形码。'},
        ],
      });
      response.headers.contentType = ContentType.json;
      response.write(
        jsonEncode({
          ...base,
          'object': 'chat.completion',
          'choices': [
            {
              'index': 0,
              'message': {'role': 'assistant', 'content': reading},
              'finish_reason': 'stop',
            },
          ],
          'usage': usage,
        }),
      );
    } else {
      turns++;
      focused = focused || raw.contains('聚焦配图 #1·2');
      final steps = [
        if (_cross) ...[
          (
            'sql',
            {'query': 'SELECT tid, floor FROM v_posts ORDER BY tid, floor'},
          ),
          (
            'sh',
            {'command': 'cat /threads/90002/meta.md /threads/90002/posts.md'},
          ),
        ],
        for (var attempt = 0; attempt < (_cross ? 2 : 1); attempt++)
          (
            'view_image',
            {
              'images': ['#1·2', if (_cross) 'T2#101·1'],
              'question': '图上的型号？',
              'detail': 'high',
            },
          ),
      ];
      final tool = turns <= steps.length;
      if (_cross && turns == 4) {
        partial = raw.contains('原图下载超时') && raw.contains('无法比较');
      }
      final delta = {
        'role': 'assistant',
        if (tool)
          'tool_calls': [
            {
              'index': 0,
              'id': 'call_$turns',
              'type': 'function',
              'function': {
                'name': steps[turns - 1].$1,
                'arguments': jsonEncode(steps[turns - 1].$2),
              },
            },
          ]
        else
          'content': _cross
              ? '关联主题 [T2] 回帖 [T2#101]。铭牌写的是 AX9000 [图2·#1]，另一张也有条形码 [I3]。'
              : '铭牌写的是 AX9000 [图2·#1]。',
      };
      response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      response.writeln(
        'data: ${jsonEncode({
          ...base,
          'object': 'chat.completion.chunk',
          'choices': [
            {'index': 0, 'delta': delta, 'finish_reason': null},
          ],
        })}\n',
      );
      response.writeln(
        'data: ${jsonEncode({
          ...base,
          'object': 'chat.completion.chunk',
          'choices': [
            {'index': 0, 'delta': <String, dynamic>{}, 'finish_reason': tool ? 'tool_calls' : 'stop'},
          ],
          'usage': usage,
        })}\n',
      );
      response.writeln('data: [DONE]\n');
    }
    await response.close();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('image reading, search feedback and focused tool delegation', (
    tester,
  ) async {
    final captureKey = GlobalKey();
    final model = _Model();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(model.respond);
    addTearDown(() => server.close(force: true));
    const paperUrl = 'https://example.org/plate.png';
    const darkUrl = 'https://example.org/other.png';
    final http = _MemoryImageHttpAdapter({
      paperUrl: await _plate(false),
      darkUrl: await _plate(true),
      if (_cross) _remoteUrl: await _plate(false),
    });
    final dio = Dio()..httpClientAdapter = http;
    final out = Directory(
      Platform.isAndroid
          // Reinstalls cannot overwrite files owned by a prior Android UID.
          ? '/sdcard/Download/dejavu_image_walk/run-${DateTime.now().millisecondsSinceEpoch}'
          : const String.fromEnvironment(
              'IMAGE_WALK_OUT',
              defaultValue: '/tmp/dejavu_image_walk',
            ),
    );
    Future<void> settle([int ms = 330]) async {
      await tester.pump();
      await tester.pump(Duration(milliseconds: ms));
      await tester.pump();
    }

    Future<void> snap(String name) async {
      await settle();
      debugPrint('STAGE $name');
      if (!const bool.fromEnvironment('IMAGE_WALK_CAPTURE')) return;
      if (_cross &&
          !name.startsWith('11') &&
          !name.startsWith('error') &&
          name != '12-evidence') {
        return;
      }
      await out.create(recursive: true);
      final boundary =
          captureKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final shot = await boundary.toImage(
        pixelRatio: Platform.isAndroid ? 2 : 1,
      );
      final bytes = await shot.toByteData(format: ui.ImageByteFormat.png);
      shot.dispose();
      await File(
        '${out.path}/$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
    }

    Future<void> waitFor(bool Function() ready, String phase) async {
      for (var i = 0; i < 100; i++) {
        if (ready()) return;
        await settle(100);
      }
      await snap('error-$phase');
      fail('Timed out at $phase');
    }

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder.first);
      await settle(120);
      await tester.tap(finder.first);
      await settle();
    }

    SharedPreferences.setMockInitialValues({
      'llmBaseUrl': 'http://127.0.0.1:${server.port}/v1',
      'llmModel': 'studio',
      'llmApiMode': 'chatCompletions',
      'aiEnabled': true,
      'dejavu.ai.notif_permission_requested': true,
      'resumeReadingPosition': false,
    });
    final prefs = await SharedPreferences.getInstance();
    final tmp = Directory.systemTemp.createTempSync('dejavu_image_wt_');
    final db = DejavuDatabase(NativeDatabase.memory());
    final adapter = _ImageForum(paperUrl: paperUrl, darkUrl: darkUrl);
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
    if (_cross) {
      for (final page in [1, 3]) {
        await repo.loadThreadPage('90002', PageNumber(page));
      }
    }
    final network = NetworkPolicyMonitor(
      check: () async => const <ConnectivityResult>[ConnectivityResult.wifi],
      changes: const Stream<List<ConnectivityResult>>.empty(),
    )..start();
    await network.refresh();

    final imageStore = ForumImageStore(
      tmp,
      forumBase: Uri.parse('https://www.4d4y.com/forum/'),
      dio: dio,
    );
    final secrets = MemorySecretStore();
    await secrets.writeApiKey('fixture');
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
      imageStore: imageStore,
      networkPolicy: network,
      prefs: prefs,
      secretStore: secrets,
      supportDirPath: tmp.path,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(() {
            return AppSettingsController(
              prefs: prefs,
              initialSecretStore: secrets,
            );
          }),
        ],
        child: RepaintBoundary(
          key: captureKey,
          child: const DejavuApp(enableWindowControls: false),
        ),
      ),
    );
    await settle(600);

    final container = ProviderScope.containerOf(
      captureKey.currentContext!,
      listen: false,
    );
    final store = DriftImageReadingStore(db);
    await waitFor(
      () => find.textContaining('家里换了路由器').evaluate().isNotEmpty,
      'feed',
    );
    await tap(find.textContaining('家里换了路由器'));
    final tiles = find.byType(PostImage);
    await waitFor(() => tiles.evaluate().length == 2, 'images');
    await settle(650);
    await snap('01-reader');
    expect(find.byType(PlateLabel), findsNothing);
    if (Platform.isAndroid) {
      await tester.longPress(tiles.first);
    } else {
      await tester.tapAt(
        tester.getCenter(tiles.first),
        kind: ui.PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
    }
    await snap('02-menu');
    await tap(find.text('✦ AI 读图'));
    await waitFor(() => model.calls > 0, 'manual');
    await snap('03-pending');
    model.gate.complete();
    await waitFor(() => find.byType(PlateLabel).evaluate().isNotEmpty, 'label');
    await snap('04-plate');
    await tester.tapAt(
      tester.getBottomLeft(tiles.first) + const Offset(20, -15),
    );
    await settle();
    await tester.ensureVisible(find.byType(ImageArchive));
    await snap('05-archive');
    expect(find.byType(ImageArchive), findsOneWidget);
    expect(
      (await store.loadForThread('4d4y', '90001')).single.source,
      'manual',
    );
    final result = await UnifiedLocalSearchStore(
      db,
      siteId: '4d4y',
    ).searchAll('AX9000');
    expect(result.hits.single.imageIndex, 1);
    await tap(find.text('收起 ▴'));
    await tap(tiles.last);
    await snap('06-gallery');
    expect(find.byType(ImageGalleryPage), findsOneWidget);
    model.gate = Completer<void>();
    await tap(find.text('✦ AI 读图'));
    await waitFor(() => model.calls == 2, 'gallery');
    await snap('07-drawer-pending');
    await tap(find.text('取消读图'));
    model.gate.complete();
    await settle();
    expect((await store.loadForThread('4d4y', '90001')).length, 1);
    await tap(find.text('✦ AI 读图'));
    await waitFor(() => find.text('✦ 图注 ▴').evaluate().isNotEmpty, 'drawer');
    await snap('08-drawer');
    if (Platform.isAndroid) {
      await tester.binding.handlePopRoute();
    } else {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    }
    await settle();
    expect(find.byType(ImageGalleryPage), findsOneWidget);
    expect(find.text('✦ 图注 ▾'), findsOneWidget);
    await tap(find.text('✦ 追问此图'));
    await waitFor(
      () => find.byKey(const Key('ai_qa_input')).evaluate().isNotEmpty,
      'focus',
    );
    await snap('09-focus');
    expect(find.textContaining('图 2'), findsWidgets);
    model.gate = Completer<void>();
    await tester.enterText(find.byKey(const Key('ai_qa_input')), '核对图片型号');
    await tap(find.byKey(const Key('ai_qa_send')));
    await waitFor(() => model.calls == 4, 'agent');
    await snap('10-agent');
    model.gate.complete();
    await waitFor(() => find.text('[图2·#1]').evaluate().isNotEmpty, 'citation');
    await snap('11-answer');
    if (_cross) {
      debugPrint(
        'CROSS attempts=${http.remoteAttempts} batches=${model.batches} partial=${model.partial}',
      );
      expect(model.partial, isTrue);
      expect(model.batches.sublist(3), [1, 2]);
      expect(http.remoteAttempts, 3);
      expect(find.text(_remoteTitle), findsNWidgets(2));
      await tap(find.text('¶ T2'));
      await snap('11a-topic');
      await tap(find.text('¶ T2#101'));
      await snap('11b-floor');
      expect(find.textContaining(_reply), findsOneWidget);
      expect(find.textContaining('主楼尚未提供型号'), findsNothing);
      await tap(find.byKey(const Key('docked_citation_primary')));
      await waitFor(
        () => find.textContaining('链接定位至 #101 楼').evaluate().isNotEmpty,
        'target-floor',
      );
      await snap('11c-peek');
      expect(adapter.remotePages, 2);
      await tap(find.byKey(const Key('thread_peek_close_btn')));
      await tap(find.text('[图1·#101]'));
      await snap('11d-remote-image');
      await tap(find.text('定位 #101 楼'));
      await waitFor(
        () => find.textContaining('链接定位至 #101 楼').evaluate().isNotEmpty,
        'target-image',
      );
      expect(find.textContaining(_remoteTitle), findsWidgets);
      await tap(find.byKey(const Key('thread_peek_close_btn')));
    }
    await tap(find.text('[图2·#1]'));
    await snap('12-evidence');
    expect(find.byType(ImageEvidenceDock), findsOneWidget);
    await tap(find.text('暗房放大'));
    await snap('13-evidence-gallery');
    expect(find.text('✦ 图注 ▾'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(550);
    await tap(find.text('定位 #1 楼'));
    await settle(700);
    if (Platform.isAndroid) {
      await tap(find.byKey(const Key('reader_find_toggle_btn')));
    } else {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    }
    final field = find.byKey(const Key('reader_find_input'));
    await waitFor(() => field.evaluate().isNotEmpty, 'find');
    await tester.enterText(field, 'AX9000');
    await waitFor(
      () => find.textContaining('图证 · 1/2').evaluate().isNotEmpty,
      'cached-find',
    );
    await snap('13b-find');
    await tap(find.byKey(const Key('reader_find_promote_global_btn')));
    final search = find.byKey(const Key('unified_search_input'));
    await waitFor(() => search.evaluate().isNotEmpty, 'search');
    final hit = find.textContaining('✦ 图证 · #1 楼图');
    // Android keeps the system keyboard up on the promoted query. Only
    // the first result may be built until the user dismisses the keyboard.
    await waitFor(() => hit.evaluate().isNotEmpty, 'results');
    FocusManager.instance.primaryFocus?.unfocus();
    await settle(450);
    expect(
      (await UnifiedLocalSearchStore(
        db,
        siteId: '4d4y',
      ).searchAll('AX9000')).hits.map((h) => h.imageIndex),
      unorderedEquals([1, 2]),
    );
    await snap('14-search');
    await tap(hit.first);
    await settle(750);
    await snap('15-return');
    expect(search, findsNothing);
    expect(tiles, findsNWidgets(2));
    expect(model.focused, isTrue);
    expect(model.visionIsolated, isTrue);
    expect(container.read(aiTaskOrchestratorProvider).activeCount, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await settle();
    scheduler.close();
    deps.disposeImages();
    await db.close();
    await tmp.delete(recursive: true);
  });
}
