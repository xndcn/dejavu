import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/feed/feed_row.dart';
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

const _titles = [
  '客厅投影偶尔黑屏，换线有用吗？',
  '周末去山里，带哪支定焦镜头？',
  '求助，显示器从休眠唤醒后断电',
  '二手相机快门数怎么看',
  '机械键盘换轴记录',
  '折叠车上下班通勤体验',
  '小书房的音箱摆位',
  '旧笔记本升级内存',
  '新装的窗帘漏光',
  '手磨咖啡的粗细怎么调',
];
const _answer = '楼主换回原装适配器后连续三天没有断电，前排建议再检查插头接触情况，暂时不用更换主板。';

class _Forum implements ForumAdapter {
  final now = DateTime.now().toUtc();
  int listCalls = 0;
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
    listCalls++;
    return ThreadListPage(
      boardId: boardId,
      page: page,
      totalPages: 1,
      mode: mode,
      threads: [
        for (final (i, title) in _titles.indexed)
          ThreadSummary(
            id: '${100 + i}',
            boardId: boardId,
            title: title,
            authorName: ['山川', '南窗', '墨痕', '风铃'][i % 4],
            authorId: '${i + 2}',
            createdDate: now.subtract(Duration(days: i + 1)),
            replyCount: 34,
            viewCount: 200,
            lastPostAt: now.subtract(Duration(minutes: i * 12)),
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
    final first = at == const PageNumber(1);
    pages.add('$threadId/${first ? 1 : 2}');
    return ThreadPage(
      threadId: threadId,
      title: _titles[int.parse(threadId) - 100],
      page: first ? 1 : 2,
      totalPages: 2,
      boardId: '2',
      posts: [
        for (var i = first ? 1 : 21; i <= (first ? 20 : 35); i++)
          Post(
            id: '${threadId}_$i',
            sortKey: i,
            floor: i,
            authorName: '墨痕',
            authorId: i == 1 || i == 35 ? '4' : '5',
            postedAt: now,
            rawHtml: '',
            contentHash: 'p$i',
            content: Content([
              TextBlock([
                TextRun(
                  i == 1
                      ? '显示器从休眠状态唤醒会偶发断电，是否要换主板？'
                      : i == 35
                      ? '换回原装适配器已经连续三天正常。'
                      : '请再检查插头接触情况，暂时不用换主板。',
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
  testWidgets(
    'Feed gists, archived peek, explicit generation, batch cancellation and frozen list',
    (tester) async {
      final forum = _Forum();
      final db = DejavuDatabase(NativeDatabase.memory());
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      final repo = ForumRepository(
        adapter: forum,
        db: db,
        scheduler: scheduler,
      );
      final dir = await Directory.systemTemp.createTemp('gist-walk');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final calls = <Map<String, dynamic>>[];
      final gate = Completer<void>();
      server.listen((req) async {
        calls.add(
          jsonDecode(await utf8.decodeStream(req)) as Map<String, dynamic>,
        );
        final input = calls.last['messages'].toString();
        final refresh = input.contains(_titles.first);
        if (!refresh && !input.contains(_titles[2])) await gate.future;
        final res = req.response;
        res.headers.contentType = ContentType.json;
        res.write(
          jsonEncode({
            'id': 'cmpl-1',
            'model': 'studio',
            'created': 1700000000,
            'object': 'chat.completion',
            'choices': [
              {
                'index': 0,
                'message': {
                  'role': 'assistant',
                  'content': refresh
                      ? '楼主换回原装适配器后连续三天未再黑屏，回帖建议检查插头接触情况，目前还不需要更换主板。'
                      : _answer,
                },
                'finish_reason': 'stop',
              },
            ],
            'usage': {
              'prompt_tokens': 100,
              'completion_tokens': 50,
              'total_tokens': 150,
            },
          }),
        );
        await res.close();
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
      final store = DriftThreadGistStore(db);
      for (final i in [0, 1]) {
        await summaries.save(
          StoredSummary(
            siteId: forum.siteId,
            threadId: '${100 + i}',
            coveredUntilSortKey: i == 0 ? 20 : 35,
            coveredPostCount: i == 0 ? 20 : 35,
            summaryMd: i == 0
                ? '## 概要\n换短线后仍会黑屏，楼主已排除信号源，准备对比两台设备的供电情况。'
                : '山路狭窄，同行者更推荐轻便的 35 毫米，拍远处山脊再换长焦。',
            postIdsBySequence: {},
            mode: SummaryMode.standard,
            model: 'archive',
            promptVersion: 1,
            createdAt: forum.now.subtract(const Duration(hours: 1)),
          ),
        );
      }
      await db.delete(db.aiThreadGistTable).go();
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
        if (!gate.isCompleted) gate.complete();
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
        debugPrint('GIST $name · calls ${calls.length} · pages ${forum.pages}');
        if (!const bool.fromEnvironment('GIST_CAPTURE')) return;
        final out = Directory(
          Platform.isAndroid
              ? '/sdcard/Download/dejavu_gist_walk_$captureId'
              : const String.fromEnvironment(
                  'GIST_OUT',
                  defaultValue: '/tmp/dejavu_gist_walk',
                ),
        );
        await out.create(recursive: true);
        if (name == '01-off') debugPrint('GIST_CAPTURE_DIR=${out.path}');
        final boundary =
            capture.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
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
      await waitFor(
        () => key('feed_gist_badge_100').evaluate().isNotEmpty,
        'feed',
      );
      await snap('01-off');
      final frozen = await db.select(db.boardListPageTable).get();
      expect(frozen, isNotEmpty);
      final lists = forum.listCalls;
      expect(key('feed_gist_strip'), findsNothing);
      await tap('feed_gist_badge_100');
      expect(key('feed_gist_peek_100'), findsOneWidget);
      await snap('02-peek');
      if (Platform.isLinux) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      } else {
        await tap('feed_gist_badge_100');
        await tap('feed_gist_toggle');
      }
      await snap('03-inline');
      expect(key('feed_gist_peek_100'), findsNothing);
      expect(key('feed_gist_refresh_100'), findsOneWidget);
      expect(tester.getSize(key('feed_gist_strip')).height, 28);
      expect(calls, isEmpty);
      final before = forum.pages.length;
      await tap('feed_gist_batch');
      expect(find.textContaining('请在 AI 设置'), findsOneWidget);
      expect(calls, isEmpty);
      expect(forum.pages, hasLength(before));
      await snap('03b-no-key');
      ScaffoldMessenger.of(
        tester.element(key('feed_gist_strip')),
      ).hideCurrentSnackBar();
      await secrets.writeApiKey('fixture');
      await settings.loadSecret();
      await settle();
      final row = key('feed_102');
      if (Platform.isAndroid) {
        await tester.longPress(row);
      } else {
        await tester.tapAt(
          tester.getCenter(row),
          kind: ui.PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
      }
      await snap('04-menu');
      await tester.tap(find.textContaining('一句话省流'));
      await waitFor(
        () => key('feed_gist_inline_102').evaluate().isNotEmpty,
        'generated',
      );
      await snap('05-generated');
      expect(forum.pages.where((p) => p.startsWith('102/')), [
        '102/1',
        '102/2',
      ]);
      expect(calls.single['reasoning_effort'], 'none');
      expect(calls.single['max_tokens'], 200);
      expect(calls.single['messages'].toString(), contains('#35'));
      expect((await store.load(forum.siteId, '102'))?.gist, _answer);
      expect(
        (await deps.usageLedger.exportRecords()).single.feature,
        AiFeature.threadGist,
      );
      await tap('feed_gist_batch');
      await waitFor(() => calls.length >= 4, 'batch');
      await snap('06-batch');
      await tap('feed_gist_stop');
      await waitFor(
        () => !container.read(feedGistControllerProvider).batchRunning,
        'stop',
      );
      gate.complete();
      await snap('07-stopped');
      expect(calls, hasLength(4));
      expect(
        (await store.load(forum.siteId, '100'))?.source,
        ThreadGistSource.dedicated,
      );
      expect(await store.load(forum.siteId, '103'), isNull);
      expect(forum.listCalls, lists);
      expect(await db.select(db.boardListPageTable).get(), frozen);
      expect(await db.select(db.readStateTable).get(), isEmpty);
      for (final theme in [
        DejavuThemePreference.songYan,
        DejavuThemePreference.xuanQi,
      ]) {
        await settings.updateAppearance(themePreference: theme);
        await settle();
        await snap('08-${theme.name}');
      }
      await tester.tap(find.text('增速'));
      await waitFor(
        () =>
            key('feed_velocity_control_strip').evaluate().isNotEmpty &&
            find.byType(EditorialFeedRow).evaluate().isNotEmpty,
        'velocity',
      );
      await snap('09-velocity');
      expect(key('feed_gist_strip'), findsNothing);
      expect(key('feed_gist_inline_100'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle();
    },
  );
}
