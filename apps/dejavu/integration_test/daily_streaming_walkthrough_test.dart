import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/app.dart';
import 'package:dejavu/features/ai_studio/daily_streaming.dart';
import 'package:dejavu/features/ai_studio/daily_reading.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/core/ai_task_orchestrator.dart';
import 'package:drift/drift.dart' show Value;
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _history = bool.fromEnvironment('DAILY_HISTORY');
const _reply = '试试把快门提高到 1/250 秒，再适当调高感光度。';
const _oldTitle = '夜间街拍怎么给人物补光，才能保留背景的灯光和氛围？';
const _title = '夜拍时打开机身防抖，为什么行人还是模糊？';
const _body = '相机开启了 IBIS 手持夜拍，街边的招牌很清晰，但走动的人还是糊的。';

class _Forum implements ForumAdapter {
  final now = DateTime.now().toUtc();
  late final yesterday = now
      .toLocal()
      .copyWith(hour: 14)
      .subtract(const Duration(days: 1));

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
        if (boardId == '2')
          for (var i = 0; i < 4; i++)
            ThreadSummary(
              id: '${100 + i}',
              boardId: boardId,
              title: [_title, _oldTitle, '夜间街头摄影的构图', '零回复的测光笔记'][i],
              authorName: '山川',
              authorId: '4',
              createdDate: i == 1 && !_history
                  ? now.subtract(const Duration(days: 1))
                  : now,
              replyCount: i == 3 ? 0 : 6 - i,
              viewCount: 200,
              lastPostAt: now.subtract(Duration(seconds: i)),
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
      title: switch (threadId) {
        '101' => _oldTitle,
        '102' => '夜间街头摄影的构图',
        '103' => '零回复的测光笔记',
        _ => _title,
      },
      page: 1,
      totalPages: 1,
      boardId: '2',
      posts: [
        for (
          var i = 1;
          i <=
              (threadId == '103'
                  ? 1
                  : threadId == '102'
                  ? 5
                  : threadId == '101'
                  ? 6
                  : 7);
          i++
        )
          Post(
            id: '${threadId}_$i',
            sortKey: i,
            floor: i,
            authorName: i == 1 ? '山川' : '南窗',
            authorId: i == 1 ? '4' : '5',
            postedAt: _history && threadId == '101' && i <= 2
                ? now.subtract(Duration(minutes: i == 1 ? 15 : 10))
                : threadId == '101' && i == 1
                ? now.subtract(const Duration(days: 1))
                : threadId == '90'
                ? yesterday.add(Duration(minutes: i)).toUtc()
                : now,
            rawHtml: '',
            contentHash: 'p$i',
            content: Content([
              TextBlock([
                TextRun(
                  i == 1
                      ? switch (threadId) {
                          '102' => '夜间街拍构图时，可以借路灯把人物轮廓从暗背景中分离出来。',
                          '103' => '用点测光保留招牌高光，人物则留作剪影。',
                          _ => _body,
                        }
                      : i == 2
                      ? _reply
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
  testWidgets('Daily SSE through VFS, tab restore, sealing, cancellation and length', (
    tester,
  ) async {
    final forum = _Forum();
    final db = DejavuDatabase(NativeDatabase.memory());
    final scheduler = RequestScheduler(
      minSpacing: Duration.zero,
      maxSpacing: Duration.zero,
    );
    final repo = ForumRepository(adapter: forum, db: db, scheduler: scheduler);
    final dir = await Directory.systemTemp.createTemp('daily-walk');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final calls = <Map<String, dynamic>>[];

    final startPreview = Completer<void>(), stopped = Completer<void>();
    final titles = Completer<void>(), finishBrief = Completer<void>();
    final finishJournal = Completer<void>(), disconnected = Completer<void>();
    var recaps = 0, briefs = 0;
    server.listen((req) async {
      final call =
          jsonDecode(await utf8.decodeStream(req)) as Map<String, dynamic>;
      calls.add(call);
      final format = call['response_format'] as Map<String, dynamic>;
      final name = (format['json_schema'] as Map<String, dynamic>)['name'];
      debugPrint('SSE ${calls.length} $name');
      final socket = await req.response.detachSocket(writeHeaders: false);
      socket.encoding = utf8;
      socket.write(
        'HTTP/1.1 200 OK\r\nContent-Type: text/event-stream; charset=utf-8\r\nConnection: close\r\n\r\n',
      );
      Future<void> send(
        String text, {
        String? finish,
        bool tool = false,
      }) async {
        final chunk = {
          'object': 'chat.completion.chunk',
          'id': 'chat-${calls.length}',
          'created': 1700000000,
          'model': 'studio',
          'choices': [
            {
              'index': 0,
              'delta': {
                if (text.isNotEmpty) 'content': text,
                if (tool)
                  'tool_calls': [
                    {
                      'index': 0,
                      'id': 'sh1',
                      'type': 'function',
                      'function': {
                        'name': 'sh',
                        'arguments':
                            '{"command":"head /current/candidates.tsv"}',
                      },
                    },
                  ],
              },
              'finish_reason': finish,
            },
          ],
          if (finish != null)
            'usage': {
              'prompt_tokens': 180,
              'completion_tokens': 38,
              'total_tokens': 218,
            },
        };
        socket.writeln('data: ${jsonEncode(chunk)}\n');
        if (finish != null) socket.writeln('data: [DONE]\n');
        await socket.flush();
      }

      try {
        if (name == 'daily_brief') {
          if (_history && calls.length == 1) {
            await startPreview.future;
            await send('{"pulse":"夜景拍摄讨论仍在更新');
            try {
              await socket.drain<void>().timeout(const Duration(seconds: 30));
            } on IOException {
              // Cancellation can reset the connection.
            }
            stopped.complete();
            return;
          }
          if (++briefs == 1) {
            await send(
              '查证资料 {"command":"head"}',
              tool: true,
              finish: 'tool_calls',
            );
            return;
          }
          await send('{"pulse":"夜拍实测有了新结论，快门速度比防抖更关键。[T1#');
          await titles.future;
          await send(
            '2]","follow_updates":[],"quiet_follows":[],"lead_stories":[{"kicker":"社区实测","headline":"夜拍行人，快门要多快？","tag":"深度实测","is_update":false,"threads":["T1"],"prose":"招牌清晰，行人却模糊。机身防抖能抵消手抖，却无法让路人停下。回帖建议先试试 1/250 秒[T1#',
          );
          await finishBrief.future;
          await send(
            '2]。","takeaway":"先固定快门速度，再调整感光度。","sides":[],"picks":[{"ref":"T1","label":"快门实测","jump_floor":2}]}],"fresh_threads":[{"ref":"T2","tag":"分享","gist":"借路灯勾出行人轮廓，让人物从暗背景中分离。[T2#1]","jump_floor":1}],"quick_scan":[{"ref":"T4","tag":"讨论","one_liner":"夜景人像可以考虑补光。[T4#3] [T4#4]","jump_floor":3}],"serendipity":[]}',
          );
        } else {
          recaps++;
          if (recaps == 1) {
            await send(
              '{"journal_title":"昨夜的街头","journal_prose":"昨晚你停在一场关于夜拍的讨论里。先看快门速度，再看手持防抖。[R1#',
            );
            await finishJournal.future;
            await send(
              '4]","day_line":"从夜色里找回清晰的行人","closures":[{"ref":"R1","badge":"关键方案","verdict":"substantive","conclusion":"快门提至 1/250 秒后，行人更清晰。[R1#4]","jump_floor":4}],"worth_picking_up":[],"tomorrow":[],"dream_proposals":[{"action":"add_quest","label":"夜间街拍","because":"深读了夜拍实测 [R1]","ttl_days":7}]}',
            );
          } else {
            await send('{"journal_title":"尚未封卷","journal_prose":"只在内存中预览');
            if (recaps == 2) {
              try {
                await socket.drain<void>().timeout(const Duration(seconds: 30));
              } on IOException {
                /* connection reset */
              }
              disconnected.complete();
              return;
            }
            await send('', finish: 'length');
            return;
          }
        }
        await send('', finish: 'stop');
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
    await secrets.writeApiKey('walkthrough');
    final ms = forum.yesterday.toUtc().millisecondsSinceEpoch;
    await db
        .into(db.threadMetaTable)
        .insert(
          ThreadMetaTableCompanion.insert(
            siteId: '4d4y',
            threadId: '90',
            boardId: '2',
            title: _title,
            authorName: '山川',
            authorId: '4',
            createdDateMs: ms,
            replyCount: const Value(6),
            lastPostAtMs: ms + 420000,
            lastPosterName: '南窗',
            fetchedAtMs: ms,
          ),
        );
    await db
        .into(db.dailyReadLogTable)
        .insert(
          DailyReadLogTableCompanion.insert(
            siteId: '4d4y',
            dateKey: localDateKey(forum.yesterday),
            threadId: '90',
            firstOpenedAtMs: ms,
            lastOpenedAtMs: ms + 120000,
            activeSeconds: const Value(120),
            lastReplyCountSeen: const Value(1),
          ),
        );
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
      for (final gate in [startPreview, titles, finishBrief, finishJournal]) {
        if (!gate.isCompleted) gate.complete();
      }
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
      debugPrint('DAILY $name · calls ${calls.length} · pages ${forum.pages}');
      if (!name.startsWith('error-')) {
        for (final text in tester.widgetList<RichText>(find.byType(RichText))) {
          expect(
            text.text.toPlainText(),
            isNot(matches(RegExp(r'\[(T|R|M)\d+#|\{"|```json'))),
          );
        }
      }
      if (!const bool.fromEnvironment('DAILY_CAPTURE')) return;
      final out = Directory(
        Platform.isAndroid
            ? '/sdcard/Download/dejavu_daily_walk_$captureId'
            : const String.fromEnvironment(
                'DAILY_OUT',
                defaultValue: '/tmp/dejavu_daily_walk',
              ),
      );
      await out.create(recursive: true);
      debugPrint('DAILY_CAPTURE_DIR=${out.path}');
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
    // A failed assertion can leave an SSE response waiting on a gate.
    // Cancel it before teardown releases the gates and closes Drift.
    addTearDown(() {
      if (capture.currentContext?.mounted == true) {
        container.read(aiTaskOrchestratorProvider.notifier).cancelAll();
      }
    });
    final settings = container.read(appSettingsProvider.notifier);
    await settle();
    container.read(selectedHubBoardIdProvider.notifier).set('2');
    final today = localDateKey(DateTime.now());
    final yesterday = localDateKey(forum.yesterday);
    final board = container.read(selectedHubBoardIdProvider);
    debugPrint(
      'DISPLAY ${tester.view.physicalSize} / ${tester.view.devicePixelRatio} · board $board',
    );
    final store = container.read(livingArtifactStoreProvider);
    final lastMs = forum.now
        .subtract(const Duration(minutes: 10))
        .millisecondsSinceEpoch;
    if (_history) {
      const interval = 600000;
      // Only #2 is cached. The topic has a larger ID than the previous
      // edition's maximum, but already existed at the exact lower bound.
      await db
          .into(db.postCacheTable)
          .insert(
            PostCacheTableCompanion.insert(
              siteId: forum.siteId,
              threadId: '101',
              postId: '101_2',
              sortKey: 2,
              floor: const Value(2),
              authorName: '南窗',
              authorId: '5',
              postedAtMs: lastMs,
              contentJson: ContentCodec.encode(
                Content([
                  TextBlock([const TextRun(_reply)]),
                ]),
              ),
              rawHtml: '',
              contentHash: 'p2',
              parserVersion: 1,
              fetchedAtMs: lastMs,
            ),
          );
      await store.save(
        LivingArtifact(
          siteId: forum.siteId,
          id: LivingArtifact.dailyId(today, boardId: '2'),
          kind: LivingArtifactKind.daily,
          dateKey: today,
          title: '摄影日报',
          createdAtMs: lastMs - interval,
          updatedAtMs: lastMs,
          watermarkMs: lastMs,
          payload: LivingArtifactPayload(
            catchup: DailyCatchupPayload(
              seenUpToMs: lastMs - interval,
              editions: [
                CatchupEdition(
                  id: 'earlier',
                  fromMs: lastMs - 2 * interval,
                  toMs: lastMs - interval,
                  createdAtMs: lastMs - interval,
                  kind: 'brief',
                  brief: const CatchupBriefEdition(pulse: '晨光里拍剪影，先从轮廓入手。'),
                ),
                CatchupEdition(
                  id: 'saved',
                  maxObservedTid: 99,
                  fromMs: lastMs - interval,
                  toMs: lastMs,
                  createdAtMs: lastMs,
                  kind: 'brief',
                  brief: const CatchupBriefEdition(
                    pulse: '阴天也适合街拍，重点是找光的方向。',
                    leadStories: [
                      BriefLeadStory(
                        headline: '在屋檐下等一束光',
                        tag: '拍摄笔记',
                        threadRefs: [],
                        threadIds: [],
                        prose: '阴天的街道上，屋檐和橱窗仍有明暗交界。站在屋檐下向外拍，等行人走进亮处，脸上的光会更柔和。',
                      ),
                      BriefLeadStory(
                        headline: '雨后街角的倒影',
                        tag: '拍摄笔记',
                        threadRefs: [],
                        threadIds: [],
                        prose: '把镜头降低，看看路面积水里有没有完整的建筑轮廓。等一辆车驶过，让车灯给水面添一点色彩。',
                      ),
                      BriefLeadStory(
                        headline: '让背景安静下来',
                        tag: '拍摄笔记',
                        threadRefs: [],
                        threadIds: [],
                        prose: '先确定人物经过的位置，再左右移动机位，让路牌与树枝避开人物头部。',
                      ),
                      BriefLeadStory(
                        headline: '逆光时观察高光',
                        tag: '拍摄笔记',
                        threadRefs: [],
                        threadIds: [],
                        prose: '留意画面边缘的玻璃反光。调整角度，保留头发和衣服边缘的一点光。',
                      ),
                      BriefLeadStory(
                        headline: '一张照片的取舍',
                        tag: '拍摄笔记',
                        threadRefs: [],
                        threadIds: [],
                        prose: '把同一场景拍成远景和近景各一张，比较环境和人物在画面中的关系。',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final nav = container.read(activeNavTabProvider.notifier);
    nav.set(1);
    await settle();
    AiManagedTask? task(String day) => container
        .read(aiTaskOrchestratorProvider)
        .tasks[AiTaskOrchestrator.dailyKey(day, boardId: '2')];
    Future<LivingArtifact?> load(String day) =>
        store.loadDaily('4d4y', day, boardId: '2');
    final savedIssue = key('catchup_edition_saved');
    final expand = key('catchup_edition_expand_earlier');
    if (_history) {
      await waitFor(() => savedIssue.evaluate().isNotEmpty, 'history');
      await snap('00-before');
      const counts = '3 篇新发表 · 1 帖有新回复';
      final activity = find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText().contains(counts),
      );
      expect(activity, findsWidgets);
      for (final label in tester.renderObjectList<RenderParagraph>(activity)) {
        final value = label.text.toPlainText();
        final start = value.indexOf(counts);
        final boxes = label.getBoxesForSelection(
          TextSelection(baseOffset: start, extentOffset: start + counts.length),
        );
        expect(boxes.last.top, lessThan(boxes.first.bottom));
      }
      expect(forum.pages, isEmpty);
      expect(calls, isEmpty);
      expect(expand, findsOneWidget);
      await tap('daily_catchup_trigger_btn');
      await waitFor(() => calls.isNotEmpty, 'verify');
      await snap('00-checking');
      expect(savedIssue, findsOneWidget);
      expect(expand, findsOneWidget);
      expect((await load(today))!.payload.catchup!.seenUpToMs, lastMs);
      startPreview.complete();
      await waitFor(
        () => task(today)?.streamingCatchupEdition != null,
        'preview',
      );
      await tester.ensureVisible(expand);
      await settle();
      await tap('catchup_edition_expand_earlier');
      final earlierText = find.text('晨光里拍剪影，先从轮廓入手。');
      await tester.ensureVisible(earlierText);
      await snap('00-expanded');
      expect(earlierText.hitTestable(), findsOneWidget);
      final stop = find.text('停止');
      await tester.ensureVisible(stop);
      await settle();
      await tester.tap(stop);
      await waitFor(
        () => stopped.isCompleted && task(today)?.isCancelled == true,
        'stop',
      );
      await snap('00-stopped');
      expect(key('catchup_edition_earlier'), findsOneWidget);
      expect((await load(today))!.payload.catchup!.editions, hasLength(2));
      // The phone hides the date ruler and trigger when scrolled down.
      // Return to the top of the saved issue to reveal them before retrying.
      if (Platform.isAndroid) {
        await tester.ensureVisible(savedIssue);
        await settle();
        await tester.dragFrom(
          tester.getCenter(find.byType(Scaffold).first),
          const Offset(0, 200),
        );
      } else {
        await tester.ensureVisible(key('daily_catchup_trigger_btn'));
      }
      await settle();
    }
    await tap('daily_catchup_trigger_btn');
    Finder live(String id) =>
        find.descendant(of: find.byType(DailyLiveCanvas), matching: key(id));
    await waitFor(
      () => live('daily_brief_pulse').evaluate().isNotEmpty,
      'pulse',
    );
    await snap('01-pulse');
    if (Platform.isLinux) expect(key('daily_live_provenance'), findsOneWidget);
    expect(briefs, 2);
    expect(task(today)?.streamingCatchupEdition?.partial, isTrue);
    final anchor = find.text('雨后街角的倒影');
    double? before;
    if (_history) {
      final payload = (await load(today))!.payload.catchup!;
      expect(payload.editions, hasLength(2));
      expect(payload.seenUpToMs, lastMs);
      await tester.ensureVisible(anchor);
      await snap('01a-reading');
      before = tester.getTopLeft(anchor).dy;
    } else {
      expect(await load(today), isNull);
    }
    titles.complete();
    await waitFor(() => live('brief_lead_0').evaluate().isNotEmpty, 'lead');
    if (_history) {
      await snap('01b-reading');
      final after = tester.getTopLeft(anchor).dy;
      debugPrint(
        'READING before=$before after=$after drift=${after - before!}',
      );
      expect(after, closeTo(before, 0.5));
    }
    await tester.ensureVisible(find.text('夜拍行人，快门要多快？'));
    await snap('02-lead');
    expect(find.byType(EditorialStreamingCaret), findsOneWidget);
    nav.set(0);
    await settle();
    nav.set(1);
    await waitFor(() => live('brief_lead_0').evaluate().isNotEmpty, 'return');
    await snap('03-return');
    expect(briefs, 2);
    finishBrief.complete();
    await waitFor(() => task(today)?.isCompleted == true, 'save-brief');
    expect(
      (await load(today))!.payload.catchup!.editions.last.partial,
      isFalse,
    );
    expect(task(today)!.streamingCatchupEdition, isNull);
    await snap('04-cover');
    if (_history) {
      expect(key('catchup_edition_collapsed_saved'), findsOneWidget);
      expect((await load(today))!.payload.catchup!.editions, hasLength(3));
    }
    await tester.ensureVisible(key('daily_brief_quick_scan'));
    await snap('04-finished');
    final pagesBefore = forum.pages.length;
    Future<String> readingState() async => [
      ...await db.select(db.readStateTable).get(),
      ...await db.select(db.dailyReadLogTable).get(),
    ].join();
    final readsBefore = await readingState();
    final edition = (await load(today))!.payload.catchup!.editions.last;
    expect(edition.newThreadCount, 3);
    expect(edition.repliedThreadCount, 1);
    final old = edition.brief!.threadRefs['T4']!;
    expect(old.threadId, '101');
    expect(old.isNewInWindow, isFalse);
    expect(old.windowReplies, _history ? 4 : 5);
    expect(edition.brief!.freshThreads.single.threadId, '102');
    final quick = key('brief_quick_101');
    Finder inQuick(Finder child) => find.descendant(of: quick, matching: child);
    final title = inQuick(find.textContaining(_oldTitle));
    final summary = inQuick(find.textContaining('夜景人像可以考虑补光'));
    expect(title, findsOneWidget);
    expect(
      tester.getBottomLeft(title).dy,
      lessThan(tester.getTopLeft(summary).dy),
    );
    expect(inQuick(find.text(_history ? '+4 回' : '+5 回')), findsOneWidget);

    Future<void> openQuick(Finder target, int floor) async {
      await tester.ensureVisible(quick);
      await settle();
      await tester.tap(target.hitTestable());
      final location = find.descendant(
        of: key('daily_peek_location'),
        matching: find.textContaining('定位 #$floor', findRichText: true),
      );
      await waitFor(() => location.evaluate().isNotEmpty, 'quick-floor-$floor');
      await snap('04-quick-floor-$floor');
    }

    await openQuick(title, 3);
    final check = inQuick(find.byType(ReadCheck));
    await tap('daily_peek_read');
    await waitFor(() => check.evaluate().isNotEmpty, 'quick-marked');
    expect((await repo.loadReadProgress('101'))?.origin, ReadOrigin.peek);
    await snap('04-quick-marked');
    await tap('daily_peek_read');
    await waitFor(() => check.evaluate().isEmpty, 'quick-unread');
    await tap('thread_peek_close_btn');
    await openQuick(
      inQuick(
        find.byWidgetPredicate((w) => w is AiCitationChip && w.code == '#4'),
      ),
      4,
    );
    await tap('thread_peek_close_btn');
    await snap('04-quick-restored');

    final go = find.text('切至「窗内全貌」查看 →');
    await tester.ensureVisible(go);
    await settle();
    await tester.tap(go);
    await snap('04a-fresh');
    expect(key('window_thread_103'), findsOneWidget);
    expect(key('window_thread_101'), findsNothing);
    await tester.tap(key('daily_hide_featured'));
    await snap('04b-hidden');
    expect(key('window_thread_102'), findsNothing);
    await tester.tap(key('daily_filter_all'));
    await tester.tap(key('daily_hide_featured'));
    await snap('04c-all');
    await settings.updateAppearance(
      themePreference: DejavuThemePreference.xuanQi,
    );
    await snap('04c-lacquer');
    expect(key('window_thread_101'), findsOneWidget);
    // Promoting an unfeatured zero-reply source to read must be reversible
    // without changing the issue, reading durations or the forum request count.
    await tester.ensureVisible(key('window_thread_103'));
    await settle();
    await tap('window_thread_103');
    await waitFor(
      () => find
          .textContaining('全帖仅主楼', findRichText: true)
          .evaluate()
          .isNotEmpty,
      'preview-ready',
    );
    await snap('04c-preview');
    final stripHeight = tester.getSize(key('daily_peek_strip')).height;
    final action = tester.getRect(key('daily_peek_read'));
    expect(
      action.center.dy,
      closeTo(tester.getCenter(key('daily_peek_location')).dy, 1),
    );
    await tester.tap(find.text('标已读').last);
    await waitFor(
      () => find.text('撤销').hitTestable().evaluate().isNotEmpty,
      'read-receipt',
    );
    await snap('04c-marked');
    expect(tester.getSize(key('daily_peek_strip')).height, stripHeight);
    expect(tester.getRect(key('daily_peek_read')).right, action.right);
    final row = key('window_thread_103');
    final tick = find.descendant(of: row, matching: find.byType(ReadCheck));
    final replies = find.descendant(of: row, matching: find.text('0 回'));
    expect(tester.getCenter(tick).dx, lessThan(tester.getCenter(replies).dx));
    expect(tester.getCenter(tick).dy, closeTo(tester.getCenter(replies).dy, 1));
    final marked = await repo.loadReadProgress('103');
    expect(marked?.origin, ReadOrigin.dailyCatalog);
    expect(marked?.lastReadPostId, '103_1');
    expect(
      find.descendant(
        of: key('window_thread_103'),
        matching: find.byType(ReadCheck),
      ),
      findsWidgets,
    );
    await tester.tap(key('daily_peek_read'));
    await settle();
    expect(tester.getSize(key('daily_peek_strip')).height, stripHeight);
    expect(tester.getRect(key('daily_peek_read')).right, action.right);
    expect(await readingState(), readsBefore);
    await tap('thread_peek_close_btn');
    await tester.ensureVisible(key('daily_editor_${edition.id}'));
    await settle();
    await tap('daily_editor_${edition.id}');
    if (Platform.isLinux) {
      await tester.tap(find.text('展开全貌 →'));
      await snap('04d-rail');
      expect(key('window_thread_101'), findsNothing);
      await tap('daily_editor_${edition.id}');
    }
    expect(forum.pages, hasLength(pagesBefore));
    expect(await readingState(), readsBefore);
    expect(briefs, 2);
    if (Platform.isAndroid) {
      // The compact date ruler folds on downward scroll.
      await tester.dragFrom(
        tester.getCenter(find.byType(Scaffold).first),
        const Offset(0, 400),
      );
      await settle();
    }
    await settings.updateAppearance(
      themePreference: DejavuThemePreference.songYan,
    );
    await snap('04e-ink');
    await tester.ensureVisible(key('daily_yesterday_slip_generate_btn'));
    await settle();
    await tap('daily_yesterday_slip_generate_btn');
    expect(container.read(selectedHubDateProvider), yesterday);
    expect(key('daily_recap_progress_card'), findsOneWidget);
    expect(key('daily_catchup_progress_card'), findsNothing);
    await waitFor(() => find.text('昨夜的街头').evaluate().isNotEmpty, 'journal');
    await snap('05-journal');
    final progressHeader = find.descendant(
      of: key('daily_recap_progress_card'),
      matching: key('editorial_step_ledger_header'),
    );
    await tester.tap(progressHeader);
    await snap('05a-steps');
    expect(find.text('整理当日阅读足迹'), findsOneWidget);
    expect(find.text('整理同版块讨论'), findsOneWidget);
    expect(await load(yesterday), isNull);
    expect(key('daily_recap_dream_proposals'), findsNothing);
    await tap('date_ruler_$today');
    expect(key('daily_recap_progress_card'), findsNothing);
    expect(key('daily_yesterday_slip_generate_btn'), findsNothing);
    expect(find.text('整理当日阅读足迹'), findsNothing);
    await snap('05b-today');
    await tap('date_ruler_$yesterday');
    await waitFor(() => find.text('昨夜的街头').evaluate().isNotEmpty, 'resume');
    expect(recaps, 1);
    finishJournal.complete();
    await waitFor(
      () => key('daily_recap_dream_proposals').evaluate().isNotEmpty,
      'proposal',
    );
    final receiptHeader = find.descendant(
      of: key('daily_recap_ledger_$yesterday'),
      matching: key('editorial_step_ledger_header'),
    );
    await tester.tap(receiptHeader);
    await snap('05c-receipt');
    expect(find.text('整理当日阅读足迹'), findsOneWidget);
    expect(find.text('整理同版块讨论'), findsOneWidget);
    await tester.tap(receiptHeader);
    await settle();
    await tester.ensureVisible(key('daily_recap_dream_proposals'));
    await snap('06-sealed');
    final saved = (await load(yesterday))!.payload.catchup!.recap!;
    expect(saved.dreamProposals.single.label, '夜间街拍');
    await settings.updateAppearance(
      themePreference: DejavuThemePreference.xuanQi,
    );
    Future<void> regenerate() async {
      final menu = key('daily_recap_overflow_menu');
      await tester.ensureVisible(menu);
      await settle();
      // The date ruler changes the available height as it folds. Finish
      // scrolling past the floating bottom bar before tapping the footer.
      if (menu.hitTestable().evaluate().isEmpty) {
        await tester.dragFrom(
          tester.getCenter(find.byType(Scaffold).first),
          const Offset(0, -260),
        );
        await settle();
      }
      await tap('daily_recap_overflow_menu');
      await tap('daily_recap_menu_regen');
      await tap('confirm_regen_recap_btn');
    }

    await regenerate();
    await waitFor(() => find.text('尚未封卷').evaluate().isNotEmpty, 'regen');
    await snap('07-replacing');
    expect(key('daily_recap_dream_proposals'), findsNothing);
    expect(key('daily_recap_menu_regen'), findsNothing);
    if (Platform.isLinux) expect(key('daily_live_provenance'), findsOneWidget);
    await waitFor(
      () => find.text('停止').hitTestable().evaluate().isNotEmpty,
      'stop-button',
    );
    await tester.tap(find.text('停止').hitTestable().first);
    await waitFor(
      () =>
          disconnected.isCompleted && find.text('昨夜的街头').evaluate().isNotEmpty,
      'stopped',
    );
    expect(task(yesterday)?.streamingRecap, isNull);
    await snap('08-restored');
    await regenerate();
    await waitFor(() => task(yesterday)?.isFailed == true, 'limit');
    await snap('09-truncated');
    expect(find.text('尚未封卷'), findsNothing);
    expect(find.text('昨夜的街头'), findsOneWidget);
    expect(task(yesterday)?.outputLimitError, isNotNull);
    expect(
      (await load(yesterday))!.payload.catchup!.recap!.toJson(),
      saved.toJson(),
    );
    expect(calls, hasLength(_history ? 6 : 5));
    for (final call in calls) {
      final format = call['response_format'] as Map<String, dynamic>;
      expect(format['type'], 'json_schema');
      expect(call['stream'], true);
      expect(call['tools'], isNotEmpty);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await settle();
  });
}
