import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/debug/debug_hub.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/ai_studio/intelligence_hub_page.dart';
import 'package:dejavu/features/debug/debug_workbench_page.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _WalkthroughAdapter implements ForumAdapter {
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
    username: 'reviewer',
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
    threads: const <ThreadSummary>[],
  );
  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async => ThreadPage(
    threadId: threadId,
    boardId: '2',
    title: 'Walkthrough Thread #$threadId',
    page: 1,
    totalPages: 1,
    posts: const <Post>[],
  );
  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Dual-platform walkthrough: Plan B Daily Catalog + Contextual Trace + Debug AI Run Timeline',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'dejavu.debug_unlocked': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final adapter = _WalkthroughAdapter();
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      final dir = await Directory.systemTemp.createTemp('dejavu_walk_');
      final hub = DebugHub();
      final repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
        reparser: const DiscuzIsolateReparser(useIsolate: false),
      );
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
        avatarCache: AvatarDiskCache(dir),
        prefs: prefs,
        secretStore: MemorySecretStore(),
        debugHub: hub,
      );

      final nowLocal = DateTime.now();
      final now = nowLocal.toUtc();
      final today =
          '${nowLocal.year.toString().padLeft(4, '0')}-${nowLocal.month.toString().padLeft(2, '0')}-${nowLocal.day.toString().padLeft(2, '0')}';

      final llmEvent = LlmTraceEvent(
        id: 'walk_ev_1',
        timestamp: now,
        providerId: 'openai',
        model: 'deepseek-reasoner',
        operation: 'genkitStream',
        feature: 'dailyChronicle',
        status: 'completed',
        ttftMs: 160,
        totalDurationMs: 1120,
        chunkCount: 24,
        toolCallsCount: 1,
        toolCalls: <LlmTraceToolCall>[
          LlmTraceToolCall(
            id: 'call_1',
            name: 'read_thread_delta',
            arguments: '{"thread_id":"3478150","since_ts":1796342400}',
          ),
        ],
        turnIndex: 1,
        runId: 'run_walk_1',
        stageLabel: 'Stage 2',
        protocol: 'responses',
        reasoningPreview: '先核验 0 回复新帖正文，再确认交易版报价。',
        tokensPerSecond: 62.5,
        estimatedPromptTokens: 420,
        actualUsage: const LlmUsage(
          promptTokens: 420,
          completionTokens: 160,
          cachedTokens: 210,
        ),
        finishReason: 'stop',
        parameterNegotiation: 'responses',
        structuredMessages: <LlmTraceMessage>[
          LlmTraceMessage(
            role: 'system',
            content: '你是 4D4Y 资深主编，负责输出精装报刊增量简报。',
          ),
          LlmTraceMessage(role: 'user', content: 'Stage 1 精选 18 篇候选，请深度撰写。'),
        ],
        redactedMessages: '[]',
        outputPreview: '### [新爆热帖] Mac Mini M4 深度拆机\n核心结论 [T1]。',
      );

      final runTrace = AiRunTrace(
        runId: 'run_walk_1',
        feature: 'dailyChronicle',
        title: '今日活版增量 · 16:00',
        startedAt: now,
        durationMs: 1450,
        status: 'completed',
        model: 'deepseek-reasoner',
        protocol: 'responses',
        totalPromptTokens: 420,
        totalCompletionTokens: 160,
        totalCachedTokens: 210,
        llmTurnCount: 1,
        toolCallCount: 1,
        spans: <AiTraceSpan>[
          AiTraceSpan(
            id: 'sp_0',
            kind: AiTraceSpanKind.stage,
            name: 'Stage 0 · 本地增量扫描',
            startedAt: now,
            durationMs: 75,
            status: 'ok',
            summary: '扫入 142 帖 · 真新 71 · 飙升 19 · 追更 8',
            metrics: const {'totalScanned': 142, 'totalNew': 71},
          ),
          AiTraceSpan(
            id: 'sp_1',
            kind: AiTraceSpanKind.toolCall,
            name: 'read_thread_delta',
            startedAt: now,
            durationMs: 220,
            status: 'ok',
            summary: '读取 12 条新回',
            inputJson: '{"thread_id":"3478150","since_ts":1796342400}',
            outputJson: '{"ok":true,"returned_count":12}',
          ),
          AiTraceSpan(
            id: 'sp_2',
            kind: AiTraceSpanKind.llmTurn,
            name: 'Stage 2 · Turn 1',
            startedAt: now,
            durationMs: 1120,
            status: 'completed',
            summary: 'TTFT 160ms · 1120ms',
            llmEvent: llmEvent,
          ),
        ],
        finalOutputPreview: llmEvent.outputPreview,
      );
      hub.onRunStart(runTrace);
      hub.onTrace(llmEvent);
      hub.onRunFinish(runTrace);

      await DriftLivingArtifactStore(db).save(
        LivingArtifact(
          siteId: '4d4y',
          id: LivingArtifact.dailyId(today),
          kind: LivingArtifactKind.daily,
          dateKey: today,
          title: '今日活版时间轴',
          watermarkMs: now.millisecondsSinceEpoch,
          payload: LivingArtifactPayload(
            watermarkMaxTid: 3478155,
            timelineEntries: <TimelineDeltaEntry>[
              TimelineDeltaEntry(
                id: 'delta_walk_1',
                windowLabel: '12:00 → 16:00 · 午后增量',
                createdAtMs: now.millisecondsSinceEpoch,
                watermarkFromMs: now
                    .subtract(const Duration(hours: 4))
                    .millisecondsSinceEpoch,
                watermarkToMs: now.millisecondsSinceEpoch,
                markdown: '### [新爆热帖] Mac Mini M4 深度拆机\n核心结论 [T1]。',
                items: const <TimelineDeltaItem>[
                  TimelineDeltaItem(
                    headline: 'Mac Mini M4 深度拆机',
                    body: '核心结论 [T1]。',
                    tag: '新爆热帖',
                    citationKeys: <String>['T1'],
                  ),
                ],
                citations: const <AiCitationSource>[
                  AiCitationSource(
                    key: 'T1',
                    kind: AiCitationKind.thread,
                    label: 'T1',
                    title: 'Mac Mini M4 深度拆机',
                    threadId: '3478150',
                  ),
                ],
                scannedCatalog: <DeltaCatalogEntry>[
                  DeltaCatalogEntry(
                    threadId: '3478150',
                    boardId: '2',
                    title: 'Mac Mini M4 深度拆机（0回复干货）',
                    replyCount: 0,
                    viewCount: 188,
                    authorName: 'alice',
                    createdDateMs: now.millisecondsSinceEpoch,
                    bucket: 'newThread',
                    featured: true,
                  ),
                  DeltaCatalogEntry(
                    threadId: '3478160',
                    boardId: '6',
                    title: '出 4070Ti Super 5600 包顺丰',
                    replyCount: 14,
                    viewCount: 620,
                    authorName: 'bob',
                    createdDateMs: now.millisecondsSinceEpoch,
                    bucket: 'surging',
                    featured: false,
                    priceText: '¥5600',
                    repliesPerHour: 7.2,
                  ),
                ],
                runId: 'run_walk_1',
              ),
            ],
          ),
          createdAtMs: now.millisecondsSinceEpoch,
          updatedAtMs: now.millisecondsSinceEpoch,
        ),
      );

      final container = ProviderContainer(
        overrides: [
          debugBuildProvider.overrideWithValue(true),
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(() async {
        container.dispose();
        scheduler.close();
        await adapter.close();
        await db.close();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      final openedThreads = <String>[];
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.songYan),
            home: Scaffold(
              body: IntelligenceHubPage(
                onOpenThread: (sel) => openedThreads.add(sel.threadId),
                onOpenSettings: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Verify Zero-Token Scanned Catalog collapsed -> expand -> filter -> tap thread
      final catalogHeader = find.byKey(
        const Key('delta_catalog_toggle_delta_walk_1'),
      );
      expect(catalogHeader, findsOneWidget);
      await tester.ensureVisible(catalogHeader);
      await tester.tap(catalogHeader);
      await tester.pumpAndSettle();
      expect(find.textContaining('Mac Mini M4 深度拆机'), findsWidgets);
      expect(find.textContaining('4070Ti Super'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('catalog_row_3478160')));
      await tester.tap(find.byKey(const Key('catalog_row_3478160')));
      await tester.pumpAndSettle();
      expect(openedThreads, contains('3478160'));

      // 2. Verify contextual Debug Trace shortcut opens exact AiRunTrace sheet
      final traceBtn = find.byKey(
        const Key('node_debug_trace_btn_delta_walk_1'),
      );
      expect(traceBtn, findsOneWidget);
      await tester.ensureVisible(traceBtn);
      await tester.tap(traceBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('今日活版增量 · 16:00'), findsWidgets);
      expect(find.text('Stage 0 · 本地增量扫描'), findsOneWidget);

      // Dismiss sheet (Desktop shows close button; Mobile uses modal route back)
      final closeBtn = find.byTooltip('关闭 (Esc)');
      if (closeBtn.evaluate().isNotEmpty) {
        await tester.tap(closeBtn.first);
      } else {
        Navigator.of(tester.element(find.text('Stage 0 · 本地增量扫描'))).pop();
      }
      await tester.pumpAndSettle();

      // 3. Verify Debug Workbench AI Run Timeline & collapsible messages across real platform surface
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
            home: const Scaffold(
              body: SingleChildScrollView(child: DebugWorkbenchPage()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('AI 追踪与沙盒'));
      await tester.tap(find.text('AI 追踪与沙盒'));
      await tester.pumpAndSettle();
      expect(find.text('今日活版增量 · 16:00'), findsOneWidget);

      await tester.ensureVisible(find.text('今日活版增量 · 16:00'));
      await tester.tap(find.text('今日活版增量 · 16:00'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Stage 2 · Turn 1'));
      await tester.tap(find.text('Stage 2 · Turn 1'));
      await tester.pumpAndSettle();

      // Switch to Messages tab, then expand & re-collapse System Prompt card
      await tester.ensureVisible(find.text('对话消息'));
      await tester.tap(find.text('对话消息'));
      await tester.pumpAndSettle();
      expect(find.textContaining('点击展开查看 System Prompt'), findsOneWidget);
      await tester.ensureVisible(find.textContaining('点击展开查看 System Prompt'));
      await tester.tap(find.textContaining('点击展开查看 System Prompt'));
      await tester.pumpAndSettle();
      expect(find.text('收起'), findsWidgets);
      await tester.ensureVisible(find.text('收起').first);
      await tester.tap(find.text('收起').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('点击展开查看 System Prompt'), findsOneWidget);

      // Verify Reasoning & Output Markdown toggle tabs too
      await tester.ensureVisible(find.text('思考链 Reasoning'));
      await tester.tap(find.text('思考链 Reasoning'));
      await tester.pumpAndSettle();
      expect(find.text('MODEL REASONING CHAIN'), findsOneWidget);

      await tester.ensureVisible(find.text('输出预览'));
      await tester.tap(find.text('输出预览'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Markdown 渲染'));
      await tester.tap(find.text('Markdown 渲染'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Mac Mini M4 深度拆机'), findsWidgets);

      expect(tester.takeException(), isNull);
    },
  );
}
