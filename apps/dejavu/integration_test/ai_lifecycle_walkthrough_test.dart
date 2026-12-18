import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/ai_task_orchestrator.dart';
import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/ai_studio/intelligence_hub_page.dart';
import 'package:dejavu/features/ai_studio/thread_summary_panel.dart';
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

class _WalkthroughAdapter implements ForumAdapter {
  final now = DateTime.now().toUtc();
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
    restoredAt: DateTime.utc(2026, 12, 7),
  );
  @override
  Future<Session?> restoreSession() async => Session(
    siteId: '4d4y',
    userId: '1',
    username: 'dx3906',
    restoredAt: DateTime.utc(2026, 12, 7),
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
        id: 'wt_101',
        boardId: boardId,
        title: 'PICO 4 Ultra 实测一周：清晰度、续航与串流延迟全面拆解',
        authorName: 'alice_vr',
        authorId: '10',
        createdDate: now,
        replyCount: 128,
        viewCount: 3820,
        lastPostAt: now,
        lastPosterName: 'bob_dev',
        hasImage: true,
        hasAttachment: true,
      ),
      ThreadSummary(
        id: 'wt_102',
        boardId: boardId,
        title: '静音 NAS 硬盘横评：西数红盘 Plus vs 希捷酷狼夜间分贝对比',
        authorName: 'carol_nas',
        authorId: '20',
        createdDate: now,
        replyCount: 46,
        viewCount: 1120,
        lastPostAt: now,
        lastPosterName: 'dave_ops',
      ),
      ThreadSummary(
        id: 'wt_103',
        boardId: boardId,
        title: '出闲置 ThinkPad X1 Carbon Gen12 32G+1T 箱说全 7200 包邮',
        authorName: 'erin_tp',
        authorId: '30',
        createdDate: now,
        replyCount: 18,
        viewCount: 640,
        lastPostAt: now,
        lastPosterName: 'frank',
      ),
    ],
  );

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async => ThreadPage(
    threadId: threadId,
    boardId: '2',
    title: threadId == 'wt_101'
        ? 'PICO 4 Ultra 实测一周：清晰度、续航与串流延迟全面拆解'
        : '静音 NAS 硬盘横评：西数红盘 Plus vs 希捷酷狼夜间分贝对比',
    page: 1,
    totalPages: 1,
    posts: <Post>[
      for (var f = 1; f <= 8; f++)
        Post(
          id: '${threadId}_p$f',
          sortKey: f,
          floor: f,
          authorName: f == 1 ? 'alice_vr' : 'member_$f',
          authorId: '$f',
          postedAt: now,
          rawHtml: '<p>第 $f 楼讨论</p>',
          contentHash: 'h_${threadId}_$f',
          content: Content(<Block>[
            TextBlock(<Inline>[
              TextRun(
                f == 1
                    ? '实测 PICO 4 Ultra 串流延迟稳定在 35ms 以内，Wi-Fi 7 带宽表现极佳，双目 4K+ 清晰度相比前代提升明显，但佩戴 90 分钟后额头仍有轻微压迫感。'
                    : '第 $f 楼补充实测：换用轻量化面罩后佩戴舒适度提升很大，续航约 2.1 小时，建议外接磁吸充电宝。',
              ),
            ]),
          ]),
        ),
    ],
  );

  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

class _SlowWalkthroughLlm implements LlmProvider {
  _SlowWalkthroughLlm({required this.gate, this.daily = false});
  final bool daily;

  static const String _streamPrefix =
      '## 核心研判\n正在流式整合社区多帖亲历与正反方证据，已完成初步归纳 [1]。';
  static const String _streamSuffix =
      '\n\n## 主流共识\n- 清晰度与串流延迟表现超出预期 [1]。\n\n## 少数派与反方亲历\n- 长时间佩戴仍有额部压迫感 [2]。';

  final Completer<void> gate;

  @override
  String get id => 'walkthrough';

  @override
  Future<LlmResponse> chat(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async {
    cancelToken?.check();
    return const LlmResponse(
      text: '{"featured_ids":["wt_101"],"deep_read_ids":[],"clusters":[]}',
      usage: LlmUsage(promptTokens: 20, completionTokens: 15),
    );
  }

  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async* {
    yield LlmChunk(text: daily ? '{"pulse":"今日讨论' : _streamPrefix);
    if (!gate.isCompleted) {
      final cancelled = Completer<void>();
      cancelToken?.addListener(() {
        if (!cancelled.isCompleted) cancelled.complete();
      });
      await Future.any<void>(<Future<void>>[gate.future, cancelled.future]);
      if (cancelToken?.isCancelled == true) {
        throw const LlmCancelledException();
      }
    }
    yield LlmChunk(
      text: daily
          ? '聚焦头显使用体验","follow_updates":[],"quiet_follows":[],"lead_stories":[{"headline":"头显实测","kicker":"实测","tag":"技术","threads":["T1"],"prose":"多楼实测 [T1#2]","takeaway":"实测结果","sides":[],"picks":[{"ref":"T1","label":"直达实测","jump_floor":2}]}],"quick_scan":[],"serendipity":[]}'
          : _streamSuffix,
      usage: const LlmUsage(promptTokens: 88, completionTokens: 64),
      finishReason: 'stop',
    );
  }

  @override
  Future<Duration> testConnection({LlmCancelToken? cancelToken}) async =>
      const Duration(milliseconds: 8);

  @override
  Future<List<String>> listModels({LlmCancelToken? cancelToken}) async =>
      const <String>['gpt-6.1-terra'];

  @override
  void close() {}
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Cross-platform AI task lifecycle walkthrough (Linux Desktop & Android)',
    (tester) async {
      final isAndroid = Platform.isAndroid;
      final captureKey = GlobalKey();
      final envOutDir = Platform.environment['DEJAVU_WALKTHROUGH_OUT'];
      final outDir = isAndroid
          ? Directory('/data/local/tmp/dejavu_walkthrough')
          : Directory(
              (envOutDir != null && envOutDir.isNotEmpty)
                  ? envOutDir
                  : '${Directory.systemTemp.path}/dejavu_walkthrough_linux',
            );
      try {
        if (!outDir.existsSync()) {
          outDir.createSync(recursive: true);
        }
      } catch (_) {}

      Future<void> snap(String name) async {
        await tester.pump(const Duration(milliseconds: 160));
        if (isAndroid) {
          // Pause briefly at each checkpoint so host `adb exec-out screencap`
          // can capture crisp native frames directly from SurfaceFlinger.
          debugPrint('WALKTHROUGH_CHECKPOINT:$name');
          await Future<void>.delayed(const Duration(milliseconds: 2200));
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
              debugPrint(
                'WALKTHROUGH_SAVED:${f.path} (${data.lengthInBytes} bytes)',
              );
              return;
            }
          }
          debugPrint('WALKTHROUGH_SNAP_SKIP:$name');
        } catch (e) {
          debugPrint('WALKTHROUGH_SNAP_FALLBACK:$name:$e');
        }
      }

      SharedPreferences.setMockInitialValues(<String, Object>{
        'llmBaseUrl': 'https://api.example.com/v1',
        'llmModel': 'gpt-6.1-terra',
        'aiEnabled': true,
        'themePreference': 'xuanPaper',
      });
      final prefs = await SharedPreferences.getInstance();
      final tmp = Directory.systemTemp.createTempSync('dejavu_wt_');
      final db = DejavuDatabase(NativeDatabase.memory());
      final adapter = _WalkthroughAdapter();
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
      final secrets = MemorySecretStore();
      await secrets.writeApiKey('sk-walkthrough-key');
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
        prefs: prefs,
        secretStore: secrets,
        supportDirPath: tmp.path,
      );

      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: secrets,
            ),
          ),
        ],
      );
      container.read(appSettingsProvider);
      await Future<void>.delayed(const Duration(milliseconds: 60));

      final dossierGate = Completer<void>();
      final summaryGate = Completer<void>();

      await tester.pumpWidget(
        RepaintBoundary(
          key: captureKey,
          child: UncontrolledProviderScope(
            container: container,
            child: DejavuApp(
              initialLocation: '/',
              enableWindowControls: false,
              intelligenceHubBuilder: (_) => IntelligenceHubPage(
                onOpenThread: (sel) {
                  container.read(selectedThreadProvider.notifier).select(sel);
                  container.read(activeNavTabProvider.notifier).set(0);
                },
                onOpenSettings: () =>
                    container.read(activeNavTabProvider.notifier).set(2),
                providerBuilder: (_) =>
                    _SlowWalkthroughLlm(gate: dossierGate, daily: true),
              ),
              aiSidePaneBuilder: (ctx, sel) => ThreadSummaryPanel(
                key: ValueKey<String>('ai_${sel.threadId}'),
                selection: sel,
                onLocatePost: (_) {},
                onOpenSettings: () {},
                onClose: () =>
                    container.read(aiSidePaneOpenProvider.notifier).set(false),
                providerBuilder: (_) => _SlowWalkthroughLlm(gate: summaryGate),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      // 1) Start a live Daily Chronicle task (simulating Intelligence Hub run)
      final orch = container.read(aiTaskOrchestratorProvider.notifier);
      final todayKey = localDateKey(DateTime.now());
      container.read(selectedHubBoardIdProvider.notifier).set('2');
      final dRes = orch.startDailyRun(
        boardId: '2',
        dateKey: todayKey,
        isToday: true,
        providerBuilder: (_) =>
            _SlowWalkthroughLlm(gate: dossierGate, daily: true),
      );
      expect(dRes.status, AiTaskStartStatus.started);
      container.read(selectedHubDateProvider.notifier).set(todayKey);
      container.read(activeNavTabProvider.notifier).set(1);
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        find.byKey(const Key('daily_catchup_progress_card')),
        findsOneWidget,
      );
      expect(find.byType(EditorialLiveStepLedger), findsOneWidget);
      await snap('01_hub_live_daily_xuanpaper');

      // 2) Switch back to Feed tab -> Companion Pill (mobile) / TitleBar 26px Pill (desktop)
      container.read(activeNavTabProvider.notifier).set(0);
      await tester.pump(const Duration(milliseconds: 250));
      // Start a background thread summary on wt_101 while staying on Feed!
      final sRes = orch.startThreadSummary(
        threadId: 'wt_101',
        threadTitle: 'PICO 4 Ultra 实测一周：清晰度、续航与串流延迟全面拆解',
        boardId: '2',
        providerBuilder: (_) => _SlowWalkthroughLlm(gate: summaryGate),
      );
      expect(sRes.status, AiTaskStartStatus.started);
      await tester.pump(const Duration(milliseconds: 250));

      // Verify Feed row shows running right-rail badge & bottom hairline
      expect(
        find.byKey(const Key('feed_row_ai_running_wt_101')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('feed_row_ai_hairline_wt_101')),
        findsOneWidget,
      );
      await snap('02_feed_running_two_tasks_xuanpaper');

      if (!isAndroid) {
        // Desktop: open 360px TitleBar Queue Popover and verify Esc peel-back
        expect(
          find.byKey(const Key('desktop_titlebar_ai_pill')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('desktop_titlebar_ai_pill')));
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          find.byKey(const Key('desktop_ai_queue_popover')),
          findsOneWidget,
        );
        await snap('03_desktop_queue_popover_xuanpaper');

        // Esc closes popover cleanly without stopping tasks
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.byKey(const Key('desktop_ai_queue_popover')), findsNothing);
        expect(container.read(aiTaskOrchestratorProvider).activeCount, 2);

        // Open thread wt_101 on desktop -> OP inline running card visible!
        await tester.tap(
          find.textContaining('PICO 4 Ultra 实测一周'),
          warnIfMissed: false,
        );
        await tester.pump(const Duration(milliseconds: 150));
        await Future<void>.delayed(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.byKey(const Key('reader_inline_ai_running')),
          findsOneWidget,
        );
        await snap('04_desktop_reader_inline_running_xuanpaper');

        // Switch to SongYan (松烟) & XuanQi (玄漆) dark themes and capture!
        await container
            .read(appSettingsProvider.notifier)
            .updateAppearance(themePreference: DejavuThemePreference.songYan);
        await tester.pump(const Duration(milliseconds: 250));
        await snap('05_desktop_reader_songyan');

        await container
            .read(appSettingsProvider.notifier)
            .updateAppearance(themePreference: DejavuThemePreference.xuanQi);
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(find.byKey(const Key('desktop_titlebar_ai_pill')));
        await tester.pump(const Duration(milliseconds: 200));
        await snap('06_desktop_queue_popover_xuanqi');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump(const Duration(milliseconds: 120));
      } else {
        // Android mobile: verify Companion Pill on Feed & open Queue Sheet!
        expect(find.byKey(const Key('ai_companion_pill')), findsOneWidget);
        expect(find.byKey(const Key('mobile_nav_ai_dot')), findsOneWidget);

        // Open Queue Sheet via Companion Pill body (2 concurrent tasks -> opens Queue)
        await tester.tap(find.byKey(const Key('ai_companion_pill_body')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const Key('ai_task_queue_panel')), findsOneWidget);
        await snap('03_android_queue_sheet_xuanpaper');
        await tester.tapAt(const Offset(20, 40));
        await tester.pump(const Duration(milliseconds: 250));

        // Open wt_101 Reader -> verify OP inline running card, bottom-right morphed
        // capsule, and bottom-left Companion Pill for other task (zero overlap)
        await tester.tap(
          find.textContaining('PICO 4 Ultra 实测一周'),
          warnIfMissed: false,
        );
        await tester.pump(const Duration(milliseconds: 150));
        await Future<void>.delayed(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.byKey(const Key('reader_inline_ai_running')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('mobile_ai_running_dot')), findsOneWidget);
        expect(find.byKey(const Key('ai_companion_pill')), findsOneWidget);
        final leftRect = tester.getRect(
          find.byKey(const Key('ai_companion_pill')),
        );
        final rightRect = tester.getRect(
          find.byKey(const Key('mobile_ai_summary_pill')),
        );
        expect(leftRect.overlaps(rightRect), isFalse);
        await snap('04_android_reader_dual_pills_xuanpaper');

        // Also verify dark theme (玄漆) on Android reader with dual pills
        await container
            .read(appSettingsProvider.notifier)
            .updateAppearance(themePreference: DejavuThemePreference.xuanQi);
        await tester.pump(const Duration(milliseconds: 250));
        await snap('05_android_reader_dual_pills_xuanqi');

        // Trigger Android real background FGS via orchestrator lifecycle hook!
        await orch.onAppBackgrounded();
        await Future<void>.delayed(const Duration(milliseconds: 600));
        // Resume foreground -> FGS must stop immediately!
        await orch.onAppResumed();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }

      // 3) Complete both tasks and verify unread completed state + clean finish
      dossierGate.complete();
      summaryGate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 250));
      expect(container.read(aiTaskOrchestratorProvider).activeCount, 0);
      for (final id in [dRes.taskId, sRes.taskId]) {
        final result = container.read(aiTaskOrchestratorProvider).tasks[id]!;
        expect(result.status, AiTaskStatus.completed, reason: result.errorText);
        expect(result.ledger?.steps, isNotEmpty);
      }
      await snap('07_completed_state');

      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      container.dispose();
      await db.close();
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    },
  );
}
