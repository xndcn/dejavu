import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/adaptive_shell.dart';
import 'package:dejavu/core/ai_background_service.dart';
import 'package:dejavu/core/ai_task_orchestrator.dart';
import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/keyboard_shortcuts.dart';
import 'package:dejavu/core/forum_image_store.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/ai_studio/ai_task_companion_widgets.dart';
import 'package:dejavu/features/ai_studio/intelligence_hub_page.dart';
import 'package:dejavu/features/ai_studio/thread_summary_panel.dart';
import 'package:dejavu/features/feed/feed_row.dart';
import 'package:dejavu/features/feed/feed_velocity.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/image_fixtures.dart';

class _RecordingAiBackgroundBridge implements AiBackgroundBridge {
  @override
  bool get isSupported => true;

  final List<String> events = <String>[];
  final List<AiBackgroundProgressPayload> progressPayloads =
      <AiBackgroundProgressPayload>[];
  final List<AiBackgroundCompletionPayload> completionPayloads =
      <AiBackgroundCompletionPayload>[];

  void Function(String taskId)? _onStop;
  void Function(String taskId)? _onTap;
  void Function()? _onTimeout;

  @override
  void setCallbacks({
    void Function(String taskId)? onStopRequested,
    void Function(String taskId)? onNotificationTapped,
    void Function()? onServiceTimedOut,
  }) {
    _onStop = onStopRequested;
    _onTap = onNotificationTapped;
    _onTimeout = onServiceTimedOut;
  }

  void simulateStopAction(String taskId) => _onStop?.call(taskId);
  void simulateNotificationTap(String taskId) => _onTap?.call(taskId);
  void simulateServiceTimeout() => _onTimeout?.call();

  @override
  Future<bool> requestNotificationPermission() async {
    events.add('requestPermission');
    return true;
  }

  @override
  Future<void> enterBackgroundKeepAlive(
    AiBackgroundProgressPayload payload,
  ) async {
    events.add('enterBackground:${payload.taskId}:${payload.activeCount}');
    progressPayloads.add(payload);
  }

  @override
  Future<void> updateProgress(AiBackgroundProgressPayload payload) async {
    events.add('updateProgress:${payload.taskId}:${payload.activeCount}');
    progressPayloads.add(payload);
  }

  @override
  Future<void> leaveBackgroundKeepAlive() async {
    events.add('leaveBackground');
  }

  @override
  Future<void> notifyCompleted(AiBackgroundCompletionPayload payload) async {
    events.add('notifyCompleted:${payload.taskId}');
    completionPayloads.add(payload);
  }

  @override
  void dispose() {}
}

class _StubAdapter implements ForumAdapter {
  _StubAdapter({
    this.threads = const <ThreadSummary>[],
    this.failFirstFetchCount = 0,
    this.customPosts,
  });

  final List<ThreadSummary> threads;
  int failFirstFetchCount;
  final List<Post>? customPosts;
  int fetchThreadPageCalls = 0;
  ThreadPage Function(String, PageLocator)? pageBuilder;
  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{};
  @override
  Stream<SessionState> get sessionChanges => const Stream<SessionState>.empty();
  @override
  Future<Session> login(LoginRequest request) => throw UnimplementedError();
  @override
  Future<Session?> restoreSession() async => null;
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
    threads: threads,
  );
  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    fetchThreadPageCalls++;
    if (failFirstFetchCount > 0) {
      failFirstFetchCount--;
      throw const SocketException('Connection reset by peer');
    }
    if (pageBuilder != null) return pageBuilder!(threadId, at);
    final posts =
        customPosts ??
        <Post>[
          Post(
            id: 'p_${threadId}_1',
            sortKey: 1,
            floor: 1,
            authorName: 'alice',
            authorId: '1',
            postedAt: DateTime.utc(2026, 12, 7, 10, 0),
            rawHtml: '<p>正文</p>',
            contentHash: 'h1',
            content: Content(<Block>[
              TextBlock(<Inline>[TextRun('帖子 $threadId 首楼核心内容')]),
            ]),
          ),
        ];
    return ThreadPage(
      threadId: threadId,
      title: '测试帖 $threadId',
      boardId: '2',
      page: 1,
      totalPages: 1,
      posts: posts,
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

class _ControlledLlmProvider implements LlmProvider {
  _ControlledLlmProvider({
    this.gate,
    this.chunks = const <String>['## 核心研判\n- 已完成深入分析 [1]。'],
  });

  final Completer<void>? gate;
  final List<String> chunks;
  bool closed = false;

  @override
  String get id => 'stub';

  @override
  Future<LlmResponse> chat(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async {
    cancelToken?.check();
    if (gate != null && !gate!.isCompleted) {
      final cancelled = Completer<void>();
      if (cancelToken?.isCancelled == true) {
        cancelled.complete();
      } else {
        cancelToken?.addListener(() {
          if (!cancelled.isCompleted) cancelled.complete();
        });
      }
      await Future.any<void>(<Future<void>>[gate!.future, cancelled.future]);
      if (cancelToken?.isCancelled == true) {
        throw const LlmCancelledException();
      }
    }
    return LlmResponse(
      text: chunks.isNotEmpty
          ? chunks.join()
          : '{"day_line":"昨日回顾","read_updates":[],"missed":[],"tomorrow":[]}',
      usage: const LlmUsage(promptTokens: 30, completionTokens: 24),
      finishReason: 'stop',
    );
  }

  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async* {
    if (chunks.isNotEmpty) {
      yield LlmChunk(text: chunks.first);
    }
    if (gate != null && !gate!.isCompleted) {
      final cancelled = Completer<void>();
      if (cancelToken?.isCancelled == true) {
        cancelled.complete();
      } else {
        cancelToken?.addListener(() {
          if (!cancelled.isCompleted) cancelled.complete();
        });
      }
      await Future.any<void>(<Future<void>>[gate!.future, cancelled.future]);
      if (cancelToken?.isCancelled == true) {
        throw const LlmCancelledException();
      }
    }
    for (final c in chunks.skip(1)) {
      cancelToken?.check();
      yield LlmChunk(text: c);
    }
    yield const LlmChunk(
      text: '',
      usage: LlmUsage(promptTokens: 30, completionTokens: 24),
      finishReason: 'stop',
    );
  }

  @override
  Future<Duration> testConnection({LlmCancelToken? cancelToken}) async =>
      const Duration(milliseconds: 5);

  @override
  Future<List<String>> listModels({LlmCancelToken? cancelToken}) async =>
      const <String>['gpt-6.1-terra'];

  @override
  void close() {
    closed = true;
  }
}

Future<({AppDependencies deps, SharedPreferences prefs, Directory tmp})>
_createDeps({
  ForumImageStore? images,
  ForumAdapter? adapter,
  Map<String, Object> initialPrefs = const <String, Object>{},
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'llm_base_url': 'https://api.example.com/v1',
    'llm_model': 'gpt-6.1-terra',
    'ai_enabled': true,
    ...initialPrefs,
  });
  final prefs = await SharedPreferences.getInstance();
  final tmp = Directory.systemTemp.createTempSync('dejavu_orch_test_');
  final db = DejavuDatabase(NativeDatabase.memory());
  final effectiveAdapter = adapter ?? _StubAdapter();
  final scheduler = RequestScheduler(
    minSpacing: Duration.zero,
    maxSpacing: Duration.zero,
  );
  final repo = ForumRepository(
    adapter: effectiveAdapter,
    db: db,
    scheduler: scheduler,
    reparser: const DiscuzIsolateReparser(useIsolate: false),
  );
  final secrets = MemorySecretStore();
  await secrets.writeApiKey('sk-test-key');
  final deps = AppDependencies(
    adapter: effectiveAdapter,
    imageStore: images,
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
  return (deps: deps, prefs: prefs, tmp: tmp);
}

Future<ProviderContainer> _createContainer(
  AppDependencies deps,
  SharedPreferences prefs, {
  AiBackgroundBridge? bridge,
  bool waitForSettings = true,
}) async {
  final container = ProviderContainer(
    overrides: [
      appDependenciesProvider.overrideWithValue(deps),
      aiBackgroundBridgeProvider.overrideWithValue(
        bridge ?? NoopAiBackgroundBridge(),
      ),
      appSettingsProvider.overrideWith(
        () => AppSettingsController(
          prefs: prefs,
          initialSecretStore: deps.secretStore,
        ),
      ),
    ],
  );
  // Trigger initial build so AppSettingsController loads API key.
  container.read(appSettingsProvider);
  if (waitForSettings) {
    await Future<void>.delayed(const Duration(milliseconds: 30));
  }
  return container;
}

class _GatedVision extends _ControlledLlmProvider implements LlmVisionProvider {
  _GatedVision() : super(gate: Completer<void>(), chunks: const ['型号 X28']);
  final called = Completer<void>();
  @override
  bool get visionSupported => true;
  @override
  Future<LlmResponse> inspectImages({
    required String system,
    required String question,
    required List<LlmImageAttachment> images,
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) {
    expect(opts?.runId, isNotEmpty);
    expect(opts?.model, 'gpt-6.1-terra');
    expect(images.single.detail, LlmImageDetail.high);
    expect(images.single.width, 32);
    called.complete();
    return chat([], opts: opts, cancelToken: cancelToken);
  }
}

Future<String> _seedRecap(DejavuDatabase db, {String tid = '90'}) async {
  final yesterday = DateTime.now().subtract(const Duration(days: 1));
  final ms = yesterday.millisecondsSinceEpoch;
  final day = localDateKey(yesterday);
  await db
      .into(db.threadMetaTable)
      .insert(
        ThreadMetaTableCompanion.insert(
          siteId: '4d4y',
          threadId: tid,
          boardId: '2',
          title: '测试',
          authorName: '甲',
          authorId: '4',
          createdDateMs: ms,
          replyCount: const Value(6),
          lastPostAtMs: ms,
          lastPosterName: '乙',
          fetchedAtMs: ms,
        ),
      );
  await db
      .into(db.dailyReadLogTable)
      .insert(
        DailyReadLogTableCompanion.insert(
          siteId: '4d4y',
          dateKey: day,
          threadId: tid,
          firstOpenedAtMs: ms,
          lastOpenedAtMs: ms,
          activeSeconds: const Value(120),
          lastReplyCountSeen: const Value(1),
        ),
      );
  return day;
}

/// Stands in for a tool call that is still waiting for the forum.
class _ForumCallProvider extends _ControlledLlmProvider {
  _ForumCallProvider() : super(gate: Completer<void>());
  final call = Completer<LlmCancelToken>();
  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) {
    final child = LlmCancelToken();
    cancelToken!.attachForumCall(child);
    if (!call.isCompleted) call.complete(child);
    return super.stream(messages, opts: opts, cancelToken: cancelToken);
  }
}

class _DisconnectingProvider extends _ControlledLlmProvider {
  int attempts = 0;
  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async* {
    if (++attempts <= 2) {
      yield const LlmChunk(text: '{"day_line":"废稿');
      throw const LlmNetworkException('Connection closed while receiving data');
    }
    yield const LlmChunk(text: '{"day_line":"新稿"}', finishReason: 'stop');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('stage progress preserves planned steps across repeated recovery', () {
    const task = AiManagedTask(
      id: 'image',
      kind: AiTaskKind.imageReading,
      title: '图片',
      shortTitle: '图片',
      targetRoute: AiTaskTargetRoute(),
      status: AiTaskStatus.running,
      startedAtMs: 0,
      updatedAtMs: 1,
      stageProgress: AiStageProgress(
        stepIndex: 2,
        totalSteps: 12,
        title: '读图',
        fraction: .12,
      ),
      ledger: AiStepLedgerSnapshot(
        phase: AiRunPhase.tooling,
        elapsedMs: 1,
        steps: [
          AiStepEntry(
            id: 'stage_1',
            phase: AiRunPhase.preparing,
            title: '准备',
            status: AiStepStatus.done,
          ),
          AiStepEntry(
            id: 'stage_2',
            phase: AiRunPhase.tooling,
            title: '读图',
            status: AiStepStatus.running,
          ),
        ],
      ),
    );
    expect(task.stepRatioLabel, '2/12');
    final json = task.toInterruptedDraftJson();
    final restored = AiManagedTask.fromInterruptedDraftJson(json);
    expect(restored.stepRatioLabel, '1/12');
    expect(restored.toInterruptedDraftJson(), json);
    json['completedSteps'] = 0;
    json['totalSteps'] = 0;
    final empty = AiManagedTask.fromInterruptedDraftJson(json);
    expect(empty.toInterruptedDraftJson()['headline'], '读图');
    expect(empty.currentStepHeadline, '上次研究意外中断 · 读图');
    json['completedSteps'] = 999999999;
    json['totalSteps'] = 1;
    expect(
      () => AiManagedTask.fromInterruptedDraftJson(json),
      throwsFormatException,
    );
  });
  for (final outcome in [
    AiTaskStatus.completed,
    AiTaskStatus.cancelled,
    AiTaskStatus.failed,
  ]) {
    test('yesterday persists before automatic dream: $outcome', () async {
      final env = await _createDeps();
      final container = await _createContainer(env.deps, env.prefs);
      final db = env.deps.database;
      addTearDown(() async {
        container.dispose();
        await db.close();
        env.deps.scheduler.close();
        await env.tmp.delete(recursive: true);
      });
      final day = await _seedRecap(db);
      for (var i = 1; i < 5; i++) {
        await _seedRecap(db, tid: '9$i');
      }
      final store = container.read(livingArtifactStoreProvider);
      final orch = container.read(aiTaskOrchestratorProvider.notifier);
      final id = AiTaskOrchestrator.dailyKey(day, boardId: '2');
      const dream = AiTaskOrchestrator.memoryDreamKey;
      final gate = Completer<void>();
      final started = Completer<void>();
      final finished = Completer<AiTaskStatus>();
      var builds = 0;
      container.listen(aiTaskOrchestratorProvider, (_, state) {
        final task = state.tasks[dream];
        if (task == null) return;
        if (task.stageProgress?.stepIndex == 2 && !started.isCompleted) {
          started.complete();
        }
        if (task.status.isTerminal && !finished.isCompleted) {
          finished.complete(task.status);
        }
      });
      orch.startDailyRun(
        dateKey: day,
        isToday: false,
        boardId: '2',
        providerBuilder: (_) {
          builds++;
          return builds == 1
              ? _ControlledLlmProvider(chunks: ['{"day_line":"已封卷"}'])
              : _ControlledLlmProvider(
                  gate: gate,
                  chunks: [
                    outcome == AiTaskStatus.failed
                        ? '{}'
                        : '{"stable_interests":[{"topic":"摄影","evidence":["E1","E2"]}],"active_quests":[{"quest":"夜拍","evidence":["E1"]}]}',
                  ],
                );
        },
      );
      await started.future.timeout(const Duration(seconds: 8));
      AiManagedTask task(String key) =>
          container.read(aiTaskOrchestratorProvider).tasks[key]!;
      expect(task(id).status, AiTaskStatus.completed);
      expect(task(dream).currentStepDetail, contains('深读 5 帖'));
      final saved = await store.loadDaily('4d4y', day, boardId: '2');
      expect(saved!.payload.catchup!.recap!.dayLine, '已封卷');
      if (outcome == AiTaskStatus.cancelled) orch.cancel(dream);
      gate.complete();
      expect(
        await finished.future.timeout(const Duration(seconds: 5)),
        outcome,
      );
      await env.deps.aiRuntimeStore.flushed;
      expect(builds, 2);
      expect(task(id).status, AiTaskStatus.completed);
      expect(
        (await store.loadDaily('4d4y', day, boardId: '2'))!.payload.toJson(),
        saved.payload.toJson(),
      );
      final profile = (await store.load(
        '4d4y',
        ReaderMemoryProfile.artifactId,
      ))!.payload.readerMemory!;
      expect(profile.stableInterests, isEmpty);
      if (outcome == AiTaskStatus.completed) {
        expect(profile.activeQuests.single.quest, '夜拍');
        expect(profile.revision!.detail, '新增 1 条 · 更新 0 条');
        expect(task(dream).stageProgress!.detail, profile.revision!.detail);
      } else {
        expect(profile.revision, isNull);
        expect(profile.activeQuests, isEmpty);
        expect(profile.lastDreamedDateKey, isNull);
      }
    });
  }
  for (final stop in [false, true]) {
    test(
      'daily stream waits in background then ${stop ? "stops" : "resumes"}',
      () async {
        final env = await _createDeps();
        final bridge = _RecordingAiBackgroundBridge();
        final container = await _createContainer(
          env.deps,
          env.prefs,
          bridge: bridge,
        );
        addTearDown(() async {
          container.dispose();
          await env.deps.database.close();
          env.deps.scheduler.close();
          await env.tmp.delete(recursive: true);
        });
        final day = await _seedRecap(env.deps.database);
        final orch = container.read(aiTaskOrchestratorProvider.notifier);
        final id = AiTaskOrchestrator.dailyKey(day, boardId: '2');
        final provider = _DisconnectingProvider();
        final waiting = Completer<void>();
        final done = Completer<AiManagedTask>();
        container.listen(aiTaskOrchestratorProvider, (_, state) {
          final task = state.tasks[id];
          if (task == null) return;
          if (task.stageProgress?.title.contains('等待回到前台') == true &&
              !waiting.isCompleted) {
            waiting.complete();
          }
          if (task.status.isTerminal && !done.isCompleted) done.complete(task);
        });
        orch.startDailyRun(
          dateKey: day,
          boardId: '2',
          isToday: false,
          providerBuilder: (_) => provider,
        );
        await orch.onAppBackgrounded();
        await orch.onAppBackgrounded();
        expect(
          (await env.deps.database
                  .select(env.deps.database.aiTaskDraftTable)
                  .getSingle())
              .taskId,
          id,
        );
        expect(env.prefs.containsKey('dejavu.ai.active_task_drafts'), isFalse);
        await waiting.future.timeout(const Duration(seconds: 5));
        final task = container.read(aiTaskOrchestratorProvider).tasks[id]!;
        expect(task.currentStepHeadline, contains('等待回到前台'));
        expect(task.streamingRecap, isNull);
        expect(provider.attempts, 2);
        if (stop) bridge.simulateStopAction(id);
        await orch.onAppResumed();
        final result = await done.future.timeout(const Duration(seconds: 3));
        expect(
          result.status,
          stop ? AiTaskStatus.cancelled : AiTaskStatus.completed,
        );
        expect(provider.attempts, stop ? 2 : 3);
        await env.deps.aiRuntimeStore.flushed;
        expect(
          await env.deps.database
              .select(env.deps.database.aiTaskDraftTable)
              .get(),
          isEmpty,
        );
        final saved = await container
            .read(livingArtifactStoreProvider)
            .loadDaily('4d4y', day, boardId: '2');
        expect(saved?.payload.catchup?.recap?.dayLine, stop ? null : '新稿');
      },
    );
  }
  test(
    'cancel followed immediately by a new daily run keeps its own preview and result',
    () async {
      final env = await _createDeps();
      final container = await _createContainer(env.deps, env.prefs);
      final db = env.deps.database;
      addTearDown(() async {
        container.dispose();
        await db.close();
        env.deps.scheduler.close();
        await env.tmp.delete(recursive: true);
      });
      final day = await _seedRecap(db);
      final orch = container.read(aiTaskOrchestratorProvider.notifier);
      final id = AiTaskOrchestrator.dailyKey(day, boardId: '2');
      final first = Completer<void>();
      final second = Completer<void>();
      final previews = <String>[];
      final done = Completer<AiTaskStatus>();
      var restarted = false;
      container.listen(aiTaskOrchestratorProvider, (_, state) {
        final task = state.tasks[id];
        if (task == null) return;
        if (task.streamingRecap case final r?) {
          previews.add(r.dayLine);
          if (r.dayLine == '第一稿' && !first.isCompleted) first.complete();
          if (r.dayLine == '第二稿' && !second.isCompleted) second.complete();
        }
        if (restarted && task.status.isTerminal && !done.isCompleted) {
          done.complete(task.status);
        }
      });
      final oldGate = Completer<void>(), newGate = Completer<void>();
      void start(String title, Completer<void> gate) {
        final res = orch.startDailyRun(
          dateKey: day,
          isToday: false,
          boardId: '2',
          providerBuilder: (_) => _ControlledLlmProvider(
            gate: gate,
            chunks: ['{"day_line":"$title', '"}'],
          ),
        );
        expect(res.status, AiTaskStartStatus.started);
      }

      start('第一稿', oldGate);
      await first.future.timeout(const Duration(seconds: 5));
      orch.cancel(id);
      restarted = true;
      start('第二稿', newGate);
      await Future.any<void>([
        second.future,
        done.future.then((_) {}),
      ]).timeout(const Duration(seconds: 5));
      newGate.complete();
      expect(
        await done.future.timeout(const Duration(seconds: 5)),
        AiTaskStatus.completed,
      );
      expect(previews, containsAllInOrder(['第一稿', '第二稿']));
      expect(
        container
            .read(aiTaskOrchestratorProvider)
            .tasks[id]!
            .resultArtifact!
            .payload
            .catchup!
            .recap!
            .dayLine,
        '第二稿',
      );
    },
  );

  test(
    'manual image task uses the fallback model and owns downloads and cancellation',
    () async {
      final fixture = await ImageStoreFixture.create();
      addTearDown(fixture.dispose);
      final env = await _createDeps(
        images: fixture.store,
        initialPrefs: const {'llmModel': ''},
      );
      final container = await _createContainer(env.deps, env.prefs);
      expect(container.read(appSettingsProvider).llmModel, isEmpty);
      addTearDown(() async {
        container.dispose();
        await env.deps.database.close();
        env.deps.scheduler.close();
        await env.tmp.delete(recursive: true);
      });
      const url = 'https://8.8.8.8/photo.jpg';
      fixture.http.reply(url, await photoBytes(32, 16));
      const target = AiImageTarget(
        threadId: '101',
        postId: 'p1',
        floor: 1,
        imageIndex: 1,
        image: ImageBlock(url: url),
        ref: '#1·1',
      );
      final orch = container.read(aiTaskOrchestratorProvider.notifier);
      final db = DriftImageReadingStore(env.deps.database);
      final id = AiTaskOrchestrator.imageId(target.key);
      for (final cancel in [true, false]) {
        final provider = _GatedVision();
        final done = Completer<AiTaskStatus>();
        final sub = container.listen(aiTaskOrchestratorProvider, (old, s) {
          final t = s.tasks[id];
          if (t != null && t.status.isTerminal && !done.isCompleted) {
            done.complete(t.status);
          }
        });
        final result = orch.startImageReading(
          target,
          providerBuilder: (_) => provider,
        );
        expect(result.accepted, isTrue);
        expect(
          orch.startImageReading(target).status,
          AiTaskStartStatus.deduplicated,
        );
        await provider.called.future.timeout(const Duration(seconds: 10));
        expect(
          container
              .read(aiTaskOrchestratorProvider)
              .tasks[id]!
              .stageProgress
              ?.stepIndex,
          2,
        );
        if (cancel) {
          orch.cancel(id);
        } else {
          provider.gate!.complete();
        }
        expect(
          await done.future,
          cancel ? AiTaskStatus.cancelled : AiTaskStatus.completed,
        );
        sub.close();
        if (cancel) expect(await db.loadByKey('4d4y', target.key), isNull);
      }
      expect(fixture.http.requests, hasLength(1));
      final saved = await db.loadByKey(env.deps.adapter.siteId, target.key);
      expect(saved?.summaryText, '型号 X28');
      expect(saved?.model, 'gpt-6.1-terra');
    },
  );

  test('skipping forum sync ends the request but not the task', () async {
    final env = await _createDeps();
    final container = await _createContainer(env.deps, env.prefs);
    addTearDown(() async {
      container.dispose();
      await env.deps.database.close();
      env.deps.scheduler.close();
      await env.tmp.delete(recursive: true);
    });
    final provider = _ForumCallProvider();
    final orch = container.read(aiTaskOrchestratorProvider.notifier);
    final day = await _seedRecap(env.deps.database);
    orch.startDailyRun(
      dateKey: day,
      isToday: false,
      boardId: '2',
      providerBuilder: (_) => provider,
    );
    final call = await provider.call.future.timeout(const Duration(seconds: 5));
    final id = AiTaskOrchestrator.dailyKey(day, boardId: '2');
    orch.requestSkipTool(id, 'forum_sync');
    expect(call.isCancelled, isTrue);
    expect(
      container.read(aiTaskOrchestratorProvider).tasks[id]!.isRunning,
      isTrue,
    );
    orch.cancel(id);
  });

  group('AiTaskOrchestrator unit tests', () {
    test(
      'enforces 3-slot concurrency cap, deduplicates by target key, cancels cleanly, and supports all 9 task kinds',
      () async {
        final env = await _createDeps();
        final bridge = _RecordingAiBackgroundBridge();
        final container = await _createContainer(
          env.deps,
          env.prefs,
          bridge: bridge,
        );
        addTearDown(() async {
          container.dispose();
          await env.deps.database.close();
          if (env.tmp.existsSync()) env.tmp.deleteSync(recursive: true);
        });

        final orch = container.read(aiTaskOrchestratorProvider.notifier);
        final gates = <Completer<void>>[
          Completer<void>(),
          Completer<void>(),
          Completer<void>(),
        ];

        // 1) Global AI Search task
        final r1 = orch.startAiSearch(
          question: 'PICO 4 Ultra 实测续航与清晰度',
          includeRemoteForum: false,
          providerBuilder: (_) => _ControlledLlmProvider(
            gate: gates[0],
            chunks: const <String>[
              '## 核心研判\n首段流式内容超过二十四个字符以确保流式过滤器立即吐出正文',
              '\n第二段结论。',
            ],
          ),
        );
        expect(r1.status, AiTaskStartStatus.started);
        expect(r1.taskId, AiTaskOrchestrator.globalQaKey);

        // Deduplication on same AI Search key
        final dup = orch.startAiSearch(
          question: '重复发起',
          includeRemoteForum: false,
          providerBuilder: (_) => _ControlledLlmProvider(gate: gates[0]),
        );
        expect(dup.status, AiTaskStartStatus.deduplicated);
        // 2) Thread summary
        final r2 = orch.startThreadSummary(
          threadId: '1001',
          threadTitle: 'NAS 硬盘选择',
          boardId: '2',
          providerBuilder: (_) => _ControlledLlmProvider(
            gate: gates[1],
            chunks: const <String>[
              '## 核心研判\n首段流式内容超过二十四个字符以确保流式过滤器立即吐出正文',
              '\n第二段结论。',
            ],
          ),
        );
        expect(r2.status, AiTaskStartStatus.started);

        // 3) Thread Q&A
        final r3 = orch.startThreadQa(
          threadId: '1002',
          threadTitle: '路由器对比',
          boardId: '2',
          question: '哪款发热更低？',
          providerBuilder: (_) => _ControlledLlmProvider(gate: gates[2]),
        );
        expect(r3.status, AiTaskStartStatus.started);
        expect(container.read(aiTaskOrchestratorProvider).activeCount, 3);

        // 4) 4th distinct task blocked cleanly!
        final r4 = orch.startThreadSummary(
          threadId: '1003',
          threadTitle: '第四个任务',
          boardId: '2',
          providerBuilder: (_) => _ControlledLlmProvider(),
        );
        expect(r4.status, AiTaskStartStatus.concurrencyFull);
        expect(r4.message, contains('3/3'));

        // Stream buffer retains accumulated text while task runs
        await Future<void>.delayed(const Duration(milliseconds: 120));
        expect(orch.currentStreamedTextFor(r2.taskId!), contains('首段流式内容'));
        // Cancel slot 3 -> frees slot immediately so a new task can start!
        orch.cancel(r3.taskId!);
        expect(container.read(aiTaskOrchestratorProvider).activeCount, 2);

        // Complete remaining tasks & verify other kinds (dailyDelta, dailyHistorical,
        // dossierRefresh, artifactQa, globalQa, threadFollowups)
        gates[0].complete();
        gates[1].complete();
        await Future<void>.delayed(const Duration(milliseconds: 120));
        expect(container.read(aiTaskOrchestratorProvider).activeCount, 0);

        final searchArt = container
            .read(aiTaskOrchestratorProvider)
            .taskById(AiTaskOrchestrator.globalQaKey)!
            .resultArtifact!;
        expect(searchArt.kind, LivingArtifactKind.adHocQa);

        // Run remaining kinds to confirm full coverage
        expect(
          orch
              .startDailyRun(
                dateKey: '2026-12-07',
                isToday: true,
                providerBuilder: (_) => _ControlledLlmProvider(),
              )
              .status,
          AiTaskStartStatus.started,
        );
        expect(
          orch
              .startDailyRun(
                dateKey: '2026-12-06',
                isToday: false,
                providerBuilder: (_) => _ControlledLlmProvider(),
              )
              .status,
          AiTaskStartStatus.started,
        );
        await Future<void>.delayed(const Duration(milliseconds: 120));

        final dailyArt = container
            .read(aiTaskOrchestratorProvider)
            .taskById(AiTaskOrchestrator.dailyKey('2026-12-07'))!
            .resultArtifact!;
        expect(
          orch
              .startHubQuestion(
                question: '反方怎么说？',
                targetArtifact: dailyArt,
                providerBuilder: (_) => _ControlledLlmProvider(),
              )
              .status,
          AiTaskStartStatus.started,
        );
        expect(
          orch
              .startAiSearch(
                question: '全站怎么看 M4？',
                includeRemoteForum: true,
                providerBuilder: (_) => _ControlledLlmProvider(),
              )
              .status,
          AiTaskStartStatus.started,
        );
        expect(
          orch
              .startThreadFollowupsRefresh(
                threadId: '1001',
                threadTitle: 'NAS 硬盘选择',
                boardId: '2',
                providerBuilder: (_) => _ControlledLlmProvider(
                  chunks: const <String>['问题一\n问题二\n问题三'],
                ),
              )
              .status,
          AiTaskStartStatus.started,
        );
        await Future<void>.delayed(const Duration(milliseconds: 120));
        expect(container.read(aiTaskOrchestratorProvider).activeCount, 0);
      },
    );

    test(
      'standalone summary fills holes, then resumes from the covered post after eviction',
      () async {
        final requested = <int>[];
        var total = 3;
        final adapter = _StubAdapter()
          ..pageBuilder = (id, loc) {
            final n = loc is PageNumber ? loc.page : 3;
            requested.add(n);
            return ThreadPage(
              threadId: id,
              title: '三页主题',
              boardId: '2',
              page: n,
              totalPages: total,
              posts: [
                Post(
                  id: 'p$n',
                  sortKey: n,
                  floor: n,
                  authorName: '作者',
                  authorId: 'u',
                  postedAt: DateTime.utc(2026, 12, 1),
                  rawHtml: '<p>$n</p>',
                  contentHash: 'h$n',
                  content: Content([
                    TextBlock([TextRun('正文第$n楼')]),
                  ]),
                ),
              ],
            );
          };
        final env = await _createDeps(adapter: adapter);
        final container = await _createContainer(env.deps, env.prefs);
        addTearDown(() async {
          container.dispose();
          await env.deps.database.close();
          if (env.tmp.existsSync()) env.tmp.deleteSync(recursive: true);
        });
        await env.deps.repository.refreshThreadPage('2001', const LastPage());
        Future<StoredSummary?> summarize({bool force = false}) async {
          final started = container
              .read(aiTaskOrchestratorProvider.notifier)
              .startThreadSummary(
                threadId: '2001',
                threadTitle: '三页主题',
                forceRegenerate: force,
                boardId: '2',
                providerBuilder: (_) => _ControlledLlmProvider(),
              );
          expect(started.status, AiTaskStartStatus.started);
          for (var i = 0; i < 100; i++) {
            if (container
                    .read(aiTaskOrchestratorProvider)
                    .taskById(started.taskId!)
                    ?.isCompleted ==
                true) {
              break;
            }
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
          expect(
            container
                .read(aiTaskOrchestratorProvider)
                .taskById(started.taskId!)
                ?.isCompleted,
            isTrue,
          );
          return env.deps.summaryStore.load('4d4y', '2001');
        }

        final first = await summarize();
        expect(requested, [3, 1, 2]);
        expect(first?.coveredPostCount, 3);

        total = 5;
        await env.deps.cacheEvictor.clearPostCache();
        requested.clear();
        final updated = await summarize();
        expect(requested, [3, 4, 5]);
        expect(updated?.coveredPostCount, 5);
        expect(updated?.postIdsBySequence, {
          for (var i = 1; i <= 5; i++) i: 'p$i',
        });

        requested.clear();
        final full = await summarize(force: true);
        expect(requested, [1, 2]);
        expect(full?.coveredPostCount, 5);
      },
    );

    test(
      'retries transient SocketException during standalone thread post fetch and restores interrupted drafts on cold restart',
      () async {
        Future<void> expectCompleted(ProviderContainer scope, String id) async {
          final finished = Completer<AiManagedTask>();
          final subscription = scope.listen(aiTaskOrchestratorProvider, (
            _,
            state,
          ) {
            final task = state.taskById(id);
            if (task != null &&
                task.status.isTerminal &&
                !finished.isCompleted) {
              finished.complete(task);
            }
          }, fireImmediately: true);
          try {
            final task = await finished.future.timeout(
              const Duration(seconds: 8),
            );
            expect(task.status, AiTaskStatus.completed, reason: task.errorText);
          } finally {
            subscription.close();
          }
          // The runner queues draft removal in its finally block.
          await Future<void>.delayed(Duration.zero);
          final deps = scope.read(appDependenciesProvider);
          await deps.aiRuntimeStore.flushed;
          final db = deps.database;
          expect(await db.select(db.aiTaskDraftTable).get(), isEmpty);
        }

        final adapter = _StubAdapter(failFirstFetchCount: 1);
        final env = await _createDeps(adapter: adapter);
        final container = await _createContainer(env.deps, env.prefs);

        try {
          final orch = container.read(aiTaskOrchestratorProvider.notifier);
          final res = orch.startThreadSummary(
            threadId: '2001',
            threadTitle: '网络抖动重试测试',
            boardId: '2',
            providerBuilder: (_) => _ControlledLlmProvider(),
          );
          expect(res.status, AiTaskStartStatus.started);
          await expectCompleted(container, res.taskId!);
          expect(adapter.fetchThreadPageCalls, greaterThanOrEqualTo(2));
        } finally {
          container.dispose();
          await env.deps.database.close();
          env.deps.scheduler.close();
          if (env.tmp.existsSync()) env.tmp.deleteSync(recursive: true);
        }

        // Cold restart with persisted active-task draft -> hydrated as interrupted
        final draftPayload = jsonEncode(<String, Object?>{
          'id': 'global_qa',
          'kind': 'globalQa',
          'title': '被强杀的 AI 搜索',
          'shortTitle': 'AI 搜索',
          'targetRoute': <String, Object?>{'searchArtifactId': 'qa:killed_1'},
          'startedAtMs': 1000,
          'updatedAtMs': 2000,
          'elapsedMs': 12500,
          'completedSteps': 5,
          'totalSteps': 12,
          'headline': '正在翻阅第 2 页楼层',
          'replay': <String, Object?>{
            'searchArtifactId': 'qa:killed_1',
            'includeRemoteForum': false,
            'question': '重新跑一遍静音盘查询',
            'effort': 'auto',
          },
        });
        final env2 = await _createDeps();
        await env2.deps.database
            .into(env2.deps.database.aiTaskDraftTable)
            .insert(
              AiTaskDraftRow(
                siteId: '4d4y',
                taskId: 'global_qa',
                draftJson: draftPayload,
              ),
            );
        await env2.deps.aiRuntimeStore.initialize();
        final container2 = await _createContainer(env2.deps, env2.prefs);
        addTearDown(() async {
          container2.dispose();
          await env2.deps.database.close();
          env2.deps.scheduler.close();
          if (env2.tmp.existsSync()) env2.tmp.deleteSync(recursive: true);
        });
        final restored = container2
            .read(aiTaskOrchestratorProvider)
            .taskById('global_qa');
        expect(restored, isNotNull);
        expect(restored!.isInterrupted, isTrue);
        expect(restored.currentStepHeadline, contains('已执行 5/12 步'));
        final restoredOrch = container2.read(
          aiTaskOrchestratorProvider.notifier,
        );
        await restoredOrch.onAppBackgrounded();
        await restoredOrch.onAppResumed();
        await env2.deps.aiRuntimeStore.flushed;
        final db = env2.deps.database;
        final saved = await db.select(db.aiTaskDraftTable).getSingle();
        final data = jsonDecode(saved.draftJson) as Map<String, dynamic>;
        expect(data['totalSteps'], 12);
        expect(data['completedSteps'], 5);
        expect(data['headline'], '正在翻阅第 2 页楼层');
        expect(restored.stepRatioLabel, '5/12');

        // One-tap replay transitions cleanly back to running/completed
        final replayed = await container2
            .read(aiTaskOrchestratorProvider.notifier)
            .replayInterruptedTask(
              'global_qa',
              providerBuilder: (_) => _ControlledLlmProvider(),
            );
        expect(replayed.status, AiTaskStartStatus.started);
        await expectCompleted(container2, 'global_qa');
      },
    );

    test(
      'preserves globalQa / artifactQa replay semantics and keeps navTab intact when ThreadSummaryPanel closes',
      () async {
        final env = await _createDeps();
        final store = DriftLivingArtifactStore(env.deps.database);
        final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
        const dateKey = '2026-12-07';
        final existingDaily = LivingArtifact(
          siteId: '4d4y',
          id: LivingArtifact.dailyId(dateKey),
          kind: LivingArtifactKind.daily,
          dateKey: dateKey,
          title: '今日活版时间轴',
          watermarkMs: nowMs,
          payload: const LivingArtifactPayload(summaryMd: '旧日报正文'),
          createdAtMs: nowMs,
          updatedAtMs: nowMs,
        );
        await store.save(existingDaily);
        final drafts = <Map<String, Object?>>[
          <String, Object?>{
            'id': 'global_qa',
            'kind': 'globalQa',
            'title': 'AI 搜索：M4 静音表现',
            'shortTitle': 'AI 搜索',
            'targetRoute': <String, Object?>{
              'searchArtifactId': 'qa:existing_1',
            },
            'startedAtMs': nowMs - 5000,
            'updatedAtMs': nowMs - 1000,
            'elapsedMs': 4000,
            'completedSteps': 2,
            'totalSteps': 5,
            'headline': '检索本地知识库',
            'replay': <String, Object?>{
              'searchArtifactId': 'qa:existing_1',
              'includeRemoteForum': true,
              'question': 'M4 静音表现如何？',
              'effort': 'auto',
            },
          },
          <String, Object?>{
            'id': 'artifact_qa:daily:$dateKey',
            'kind': 'artifactQa',
            'title': '追问日报：还有反例吗？',
            'shortTitle': '今日活版时间轴',
            'targetRoute': <String, Object?>{'dateKey': dateKey},
            'startedAtMs': nowMs - 4000,
            'updatedAtMs': nowMs - 500,
            'elapsedMs': 3500,
            'completedSteps': 1,
            'totalSteps': 3,
            'headline': '核验回答',
            'replay': <String, Object?>{
              'dateKey': dateKey,
              'question': '还有反例吗？',
              'effort': 'auto',
            },
          },
        ];
        await env.deps.aiRuntimeStore.saveDrafts({
          for (final draft in drafts) draft['id']! as String: jsonEncode(draft),
        });

        final container = await _createContainer(env.deps, env.prefs);
        addTearDown(() async {
          container.dispose();
          await env.deps.database.close();
          if (env.tmp.existsSync()) env.tmp.deleteSync(recursive: true);
        });

        final orch = container.read(aiTaskOrchestratorProvider.notifier);
        // Simulate switching to Intelligence Hub while a thread studio unmounts:
        // notifyThreadStudioClosed must NOT clobber navTab=1 back to 0.
        orch.updateActiveViewContext(
          const AiActiveViewContext(
            navTab: 1,
            activeThreadId: 't_1',
            threadStudioOpen: true,
            hubDateKey: dateKey,
          ),
        );
        orch.notifyThreadStudioClosed('t_1');

        final replaySearch = await orch.replayInterruptedTask(
          'global_qa',
          providerBuilder: (_) => _ControlledLlmProvider(),
        );
        expect(replaySearch.status, AiTaskStartStatus.started);
        expect(
          container
              .read(aiTaskOrchestratorProvider)
              .taskById('global_qa')
              ?.kind,
          AiTaskKind.globalQa,
        );

        final replayQa = await orch.replayInterruptedTask(
          'artifact_qa:daily:$dateKey',
          providerBuilder: (_) => _ControlledLlmProvider(),
        );
        expect(replayQa.status, AiTaskStartStatus.started);
        expect(
          container
              .read(aiTaskOrchestratorProvider)
              .taskById('artifact_qa:daily:$dateKey')
              ?.kind,
          AiTaskKind.artifactQa,
        );

        await Future<void>.delayed(const Duration(milliseconds: 160));
        // Because navTab stayed 1 on daily:$dateKey, daily QA completion is read.
        expect(
          container
              .read(aiTaskOrchestratorProvider)
              .taskById('artifact_qa:daily:$dateKey')
              ?.unreadCompleted,
          isFalse,
        );
        // AI Search sheet is closed so AI Search completion stays unread for Companion Pill.
        expect(
          container
              .read(aiTaskOrchestratorProvider)
              .taskById('global_qa')
              ?.unreadCompleted,
          isTrue,
        );
      },
    );
  });

  group('AiBackgroundBridge lifecycle state machine', () {
    test(
      'never starts FGS in foreground, starts on pause with active tasks, stops on resume, notifies on background completion, and skips FGS when idle',
      () async {
        final env = await _createDeps();
        final bridge = _RecordingAiBackgroundBridge();
        final container = await _createContainer(
          env.deps,
          env.prefs,
          bridge: bridge,
        );
        addTearDown(() async {
          container.dispose();
          await env.deps.database.close();
          if (env.tmp.existsSync()) env.tmp.deleteSync(recursive: true);
        });

        final orch = container.read(aiTaskOrchestratorProvider.notifier);

        // 1) Background while idle -> NO FGS!
        await orch.onAppBackgrounded();
        expect(
          bridge.events.where((e) => e.startsWith('enterBackground')),
          isEmpty,
        );
        await orch.onAppResumed();
        bridge.events.clear();

        // 2) Start task while in foreground -> NO FGS started while foregrounded!
        final gate = Completer<void>();
        final res = orch.startAiSearch(
          question: '测试后台保活 AI 搜索',
          includeRemoteForum: false,
          providerBuilder: (_) => _ControlledLlmProvider(gate: gate),
        );
        expect(res.status, AiTaskStartStatus.started);
        expect(
          bridge.events.where((e) => e.startsWith('enterBackground')),
          isEmpty,
        );

        // 3) App enters background with active task -> FGS starts!
        await orch.onAppBackgrounded();
        expect(
          bridge.events.any((e) => e.startsWith('enterBackground:global_qa:1')),
          isTrue,
        );

        // 4) User resumes foreground -> FGS immediately stops!
        await orch.onAppResumed();
        expect(bridge.events.contains('leaveBackground'), isTrue);

        // 5) User backgrounds again, task finishes in background -> completion notification + stop FGS!
        bridge.events.clear();
        await orch.onAppBackgrounded();
        expect(
          bridge.events.any((e) => e.startsWith('enterBackground:global_qa:1')),
          isTrue,
        );
        gate.complete();
        await Future<void>.delayed(const Duration(milliseconds: 120));
        expect(bridge.events.contains('notifyCompleted:global_qa'), isTrue);
        expect(bridge.events.contains('leaveBackground'), isTrue);

        // 6) Multi-task stop from notification cancels only target task & updates FGS progress instead of tearing down FGS while another task remains active!
        bridge.events.clear();
        final gateA = Completer<void>();
        final gateB = Completer<void>();
        orch.startDailyRun(
          dateKey: '2026-12-07',
          isToday: true,
          providerBuilder: (_) => _ControlledLlmProvider(gate: gateA),
        );
        orch.startDailyRun(
          dateKey: '2026-12-06',
          isToday: false,
          providerBuilder: (_) => _ControlledLlmProvider(gate: gateB),
        );
        await orch.onAppBackgrounded();
        bridge.events.clear();
        bridge.simulateStopAction('daily:2026-12-07');
        expect(container.read(aiTaskOrchestratorProvider).activeCount, 1);
        expect(
          bridge.events.any(
            (e) => e.startsWith('updateProgress:daily:2026-12-06:1'),
          ),
          isTrue,
        );
        expect(bridge.events.contains('leaveBackground'), isFalse);

        // Stopping the final remaining task leaves background FGS cleanly
        bridge.events.clear();
        bridge.simulateStopAction('daily:2026-12-06');
        expect(container.read(aiTaskOrchestratorProvider).activeCount, 0);
        expect(bridge.events.contains('leaveBackground'), isTrue);

        // 7) Native timeout safely marks running tasks interrupted
        final gate2 = Completer<void>();
        orch.startAiSearch(
          question: '测试 onTimeout',
          includeRemoteForum: false,
          providerBuilder: (_) => _ControlledLlmProvider(gate: gate2),
        );
        await orch.onAppBackgrounded();
        bridge.simulateServiceTimeout();
        expect(
          container
              .read(aiTaskOrchestratorProvider)
              .taskById('global_qa')
              ?.isInterrupted,
          isTrue,
        );
      },
    );
  });

  group('Cross-page UX & widget regressions', () {
    testWidgets(
      'IntelligenceHub live daily survives tab switch, shows Companion Pill that hides with mobileChromeHidden, and restores live node on return without empty state',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        final env = await _createDeps();
        final container = ProviderContainer(
          overrides: [
            appDependenciesProvider.overrideWithValue(env.deps),
            aiBackgroundBridgeProvider.overrideWithValue(
              NoopAiBackgroundBridge(),
            ),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: env.prefs,
                initialSecretStore: env.deps.secretStore,
              ),
            ),
          ],
        );
        container.read(appSettingsProvider);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        final gate = Completer<void>();
        final histDay = DateTime.now().subtract(const Duration(days: 1));
        final histKey = localDateKey(histDay);
        await tester.runAsync(() async {
          await env.deps.database
              .into(env.deps.database.threadMetaTable)
              .insertOnConflictUpdate(
                ThreadMetaTableCompanion.insert(
                  siteId: '4d4y',
                  threadId: 'hist_t1',
                  boardId: '2',
                  title: '昨日实测帖',
                  authorName: 'alice',
                  authorId: 'u1',
                  createdDateMs: histDay.toUtc().millisecondsSinceEpoch,
                  replyCount: const Value<int>(10),
                  viewCount: const Value<int>(100),
                  lastPostAtMs: histDay.toUtc().millisecondsSinceEpoch,
                  lastPosterName: 'bob',
                  fetchedAtMs: histDay.toUtc().millisecondsSinceEpoch,
                ),
              );
          await env.deps.database
              .into(env.deps.database.dailyReadLogTable)
              .insertOnConflictUpdate(
                DailyReadLogTableCompanion.insert(
                  siteId: '4d4y',
                  dateKey: histKey,
                  threadId: 'hist_t1',
                  firstOpenedAtMs: histDay.toUtc().millisecondsSinceEpoch,
                  lastOpenedAtMs: histDay.toUtc().millisecondsSinceEpoch,
                  lastReplyCountSeen: const Value<int>(2),
                ),
              );
        });
        container.read(activeNavTabProvider.notifier).set(1);
        container.read(selectedHubDateProvider.notifier).set(histKey);
        container
            .read(aiTaskOrchestratorProvider.notifier)
            .startDailyRun(
              dateKey: histKey,
              isToday: false,
              providerBuilder: (_) => _ControlledLlmProvider(
                gate: gate,
                chunks: const <String>[
                  '{"day_line":"昨日关注硬件实测","read_updates":[],"missed":[],"tomorrow":[]}',
                ],
              ),
            );
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: DejavuThemeFactory.materialTheme(
                DejavuThemeTokens.xuanPaper,
              ),
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(390, 844),
                  disableAnimations: true,
                ),
                child: AdaptiveWorkspaceShell(
                  enableWindowControls: false,
                  onOpenCommandPalette: () {},
                  onMobileOpenThread: (_) {},
                  feedBuilder: (_, _) => const Center(child: Text('版块内容')),
                  readerBuilder: (_, _) => const SizedBox.shrink(),
                  aiSidePaneBuilder: (_, _) => const SizedBox.shrink(),
                  intelligenceHubBuilder: (_) => IntelligenceHubPage(
                    onOpenThread: (_) {},
                    onOpenSettings: () {},
                  ),
                  settingsBuilder: (_) => const Center(child: Text('我的内容')),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // Stage progress card is shown on IntelligenceHub and empty state is NOT shown!
        expect(
          find.byKey(const Key('daily_recap_progress_card')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('past_day_empty_state')), findsNothing);
        expect(find.byKey(const Key('ai_companion_pill')), findsNothing);
        // Switch to Feed tab -> Companion Pill appears & task keeps running!
        await tester.tap(find.text('版块'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const Key('ai_companion_pill')), findsOneWidget);
        expect(find.byKey(const Key('mobile_nav_ai_dot')), findsOneWidget);
        expect(
          container
              .read(aiTaskOrchestratorProvider)
              .taskById(AiTaskOrchestrator.dailyKey(histKey))
              ?.isRunning,
          isTrue,
        );

        // Hide mobile chrome (scroll down) -> Companion Pill slides out in lockstep
        container.read(mobileChromeHiddenProvider.notifier).set(true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        final slide = tester.widget<AnimatedSlide>(
          find.ancestor(
            of: find.byKey(const Key('ai_companion_pill')),
            matching: find.byType(AnimatedSlide),
          ),
        );
        expect(slide.offset, const Offset(0, 1));
        container.read(mobileChromeHiddenProvider.notifier).set(false);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Switch back to Intelligence -> stage progress card still mounted!
        await tester.tap(find.text('情报'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(
          find.byKey(const Key('daily_recap_progress_card')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('past_day_empty_state')), findsNothing);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(() async {
          container.read(aiTaskOrchestratorProvider.notifier).cancelAll();
          if (!gate.isCompleted) gate.complete();
          await Future<void>.delayed(const Duration(milliseconds: 120));
          container.dispose();
        });
        await tester.runAsync(() => env.deps.database.close());
        if (env.tmp.existsSync()) env.tmp.deleteSync(recursive: true);
      },
    );

    testWidgets(
      'Feed long-press exposes background & studio AI actions; running row shows right-rail badge + hairline with zero overflow in velocity mode at 320dp 1.5x across 3 themes',
      (tester) async {
        final now = DateTime(2026, 12, 7, 15, 30);
        final thread = ThreadSummary(
          id: 't_feed_ai',
          boardId: '2',
          title: '这是一篇用来测试后台脉络总结与增速模式排版的超长标题主题帖',
          authorName: 'alice_long_author',
          authorId: '1',
          createdDate: DateTime.utc(2026, 12, 6),
          replyCount: 128,
          viewCount: 2400,
          lastPostAt: DateTime.utc(2026, 12, 7, 7, 10),
          lastPosterName: 'bob_responder',
          hasImage: true,
          hasAttachment: true,
        );
        final env = (await tester.runAsync(
          () => _createDeps(
            adapter: _StubAdapter(threads: <ThreadSummary>[thread]),
          ),
        ))!;
        final container = (await tester.runAsync(
          () => _createContainer(env.deps, env.prefs),
        ))!;
        addTearDown(() async {
          container.dispose();
          await env.deps.database.close();
          if (env.tmp.existsSync()) env.tmp.deleteSync(recursive: true);
        });

        var bgCalled = false;
        var studioCalled = false;

        for (final tokens in DejavuThemeTokens.builtInThemes) {
          await tester.binding.setSurfaceSize(const Size(320, 640));
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: DejavuThemeFactory.materialTheme(tokens),
                home: MediaQuery(
                  data: const MediaQueryData(
                    size: Size(320, 640),
                    textScaler: TextScaler.linear(1.5),
                    disableAnimations: true,
                  ),
                  child: Scaffold(
                    body: EditorialFeedRow(
                      thread: thread,
                      readState: ThreadReadVisualState.neverRead,
                      selected: false,
                      hasAiSummary: false,
                      aiRunning: true,
                      aiStepRatio: '2/3',
                      aiHairlinePhase: EditorialAiProgressPhase.tooling,
                      avatarCache: env.deps.avatarCache,
                      avatarUri: null,
                      now: now,
                      velocity: const FeedVelocityMetric(
                        rank: 1,
                        repliesPerHour: 18.5,
                        measured: true,
                        window: FeedVelocityWindow.active24h,
                        deltaReplies: 37,
                        deltaHours: 2.0,
                        sparkPoints: <double>[4, 9, 14, 18.5],
                        snapshots: <ThreadStatPoint>[],
                      ),
                      onOpenThread: () {},
                      onOpenReplies: () {},
                      onPrefetchIntent: () {},
                      onBackgroundAiSummary: () => bgCalled = true,
                      onQuickAiSummary: () => studioCalled = true,
                      onStopAiSummary: () {},
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const Key('feed_row_ai_running_t_feed_ai')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('feed_row_ai_hairline_t_feed_ai')),
            findsOneWidget,
          );
        }

        // Verify mobile long-press menu exposes both idle actions cleanly
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: DejavuThemeFactory.materialTheme(
                DejavuThemeTokens.xuanPaper,
              ),
              home: Scaffold(
                body: EditorialFeedRow(
                  thread: thread,
                  readState: ThreadReadVisualState.neverRead,
                  selected: false,
                  hasAiSummary: false,
                  aiRunning: false,
                  avatarCache: env.deps.avatarCache,
                  avatarUri: null,
                  now: now,
                  onOpenThread: () {},
                  onOpenReplies: () {},
                  onPrefetchIntent: () {},
                  onBackgroundAiSummary: () => bgCalled = true,
                  onQuickAiSummary: () => studioCalled = true,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.longPress(find.byType(EditorialFeedRow));
        await tester.pumpAndSettle();
        expect(find.text('后台生成脉络总结'), findsOneWidget);
        expect(find.text('打开帖子并展开 AI 工作室'), findsOneWidget);
        await tester.tap(find.text('后台生成脉络总结'));
        await tester.pumpAndSettle();
        expect(bgCalled, isTrue);

        await tester.longPress(find.byType(EditorialFeedRow));
        await tester.pumpAndSettle();
        await tester.tap(find.text('打开帖子并展开 AI 工作室'));
        await tester.pumpAndSettle();
        expect(studioCalled, isTrue);
      },
    );

    testWidgets(
      'Mobile Reader morphs bottom-right capsule & OP inline card for current thread while placing other background tasks on bottom-left with zero overlap',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        final env = await _createDeps();
        final container = ProviderContainer(
          overrides: [
            appDependenciesProvider.overrideWithValue(env.deps),
            aiBackgroundBridgeProvider.overrideWithValue(
              NoopAiBackgroundBridge(),
            ),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: env.prefs,
                initialSecretStore: env.deps.secretStore,
              ),
            ),
          ],
        );
        container.read(appSettingsProvider);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        final gate1 = Completer<void>();
        final gate2 = Completer<void>();
        addTearDown(() async {
          if (!gate1.isCompleted) gate1.complete();
          if (!gate2.isCompleted) gate2.complete();
          await tester.runAsync(() async {
            container.dispose();
            await env.deps.database.close();
          });
          if (env.tmp.existsSync()) env.tmp.deleteSync(recursive: true);
        });

        final orch = container.read(aiTaskOrchestratorProvider.notifier);

        // Start a summary for THIS thread ('t_read_1') AND a separate dossier task
        orch.startThreadSummary(
          threadId: 't_read_1',
          threadTitle: '当前阅读帖',
          boardId: '2',
          providerBuilder: (_) => _ControlledLlmProvider(gate: gate1),
        );
        orch.startAiSearch(
          question: '后台 AI 搜索任务',
          includeRemoteForum: false,
          providerBuilder: (_) => _ControlledLlmProvider(gate: gate2),
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: DejavuThemeFactory.materialTheme(
                DejavuThemeTokens.xuanPaper,
              ),
              home: Scaffold(
                body: ThreadReaderPane(
                  selection: const ThreadSelection(
                    threadId: 't_read_1',
                    locator: PageNumber(1),
                    initialTitle: '当前阅读帖',
                    boardId: '2',
                  ),
                  isWide: false,
                  onOpenAiSummary: () {},
                  onOpenAiQa: () {},
                ),
              ),
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump(const Duration(milliseconds: 100));

        // 1) OP inline card morphed into running card
        expect(
          find.byKey(const Key('reader_inline_ai_running')),
          findsOneWidget,
        );
        // 2) Bottom-right capsule morphed into running status
        expect(find.byKey(const Key('mobile_ai_running_dot')), findsOneWidget);
        expect(find.textContaining('总结中'), findsOneWidget);
        // 3) Bottom-left Companion Pill shows the OTHER background task without overlapping right capsule
        expect(find.byKey(const Key('ai_companion_pill')), findsOneWidget);
        final leftPillRect = tester.getRect(
          find.byKey(const Key('ai_companion_pill')),
        );
        final rightCapsuleRect = tester.getRect(
          find.byKey(const Key('mobile_ai_summary_pill')),
        );
        expect(leftPillRect.overlaps(rightCapsuleRect), isFalse);

        gate1.complete();
        gate2.complete();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        // Flush any debounce timers inside ThreadReaderPane before test exits.
        await tester.pump(const Duration(seconds: 2));
      },
    );

    testWidgets(
      'Desktop title-bar 26px AI pill opens 360px queue popover, Esc closes popover before AI side pane, and closing AI side pane or switching threads keeps tasks running',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1360, 860));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final env = await _createDeps();
        final container = ProviderContainer(
          overrides: [
            appDependenciesProvider.overrideWithValue(env.deps),
            aiBackgroundBridgeProvider.overrideWithValue(
              NoopAiBackgroundBridge(),
            ),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: env.prefs,
                initialSecretStore: env.deps.secretStore,
              ),
            ),
          ],
        );
        container.read(appSettingsProvider);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        final gate = Completer<void>();
        addTearDown(() async {
          if (!gate.isCompleted) gate.complete();
          await tester.runAsync(() async {
            container.dispose();
            await env.deps.database.close();
          });
          if (env.tmp.existsSync()) env.tmp.deleteSync(recursive: true);
        });

        container
            .read(selectedThreadProvider.notifier)
            .select(
              const ThreadSelection(
                threadId: 't_desk_1',
                locator: PageNumber(1),
                initialTitle: '桌面帖子 1',
                boardId: '2',
              ),
            );
        container.read(aiSidePaneOpenProvider.notifier).set(true);
        container
            .read(aiTaskOrchestratorProvider.notifier)
            .startThreadSummary(
              threadId: 't_desk_1',
              threadTitle: '桌面帖子 1',
              boardId: '2',
              providerBuilder: (_) => _ControlledLlmProvider(gate: gate),
            );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
              home: FTheme(
                data: DejavuThemeFactory.foruiTheme(
                  DejavuThemeTokens.xuanQi,
                  isTouch: false,
                ),
                child: DejavuKeyboardShortcutsLayer(
                  onOpenCommandPalette: () {},
                  isOnWorkspace: () => true,
                  child: AdaptiveWorkspaceShell(
                    enableWindowControls: false,
                    onOpenCommandPalette: () {},
                    onMobileOpenThread: (_) {},
                    feedBuilder: (_, _) => const Center(child: Text('列表')),
                    readerBuilder: (_, sel) =>
                        Center(child: Text('阅读 ${sel.threadId}')),
                    aiSidePaneBuilder: (_, sel) => ThreadSummaryPanel(
                      key: ValueKey<String>('ai_${sel.threadId}'),
                      selection: sel,
                      onLocatePost: (_) {},
                      onOpenSettings: () {},
                      onClose: () => container
                          .read(aiSidePaneOpenProvider.notifier)
                          .set(false),
                    ),
                    intelligenceHubBuilder: (_) => const SizedBox.shrink(),
                    settingsBuilder: (_) => const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        // 1) Title-bar 26px pill & rail dot visible
        expect(
          find.byKey(const Key('desktop_titlebar_ai_pill')),
          findsOneWidget,
        );
        expect(
          tester
              .getSize(find.byKey(const Key('desktop_titlebar_ai_pill')))
              .height,
          26.0,
        );
        expect(find.byKey(const Key('desktop_rail_ai_dot')), findsOneWidget);

        // 2) Tap title-bar pill -> opens 360px queue popover
        await tester.tap(find.byKey(const Key('desktop_titlebar_ai_pill')));
        await tester.pump(const Duration(milliseconds: 60));
        expect(
          find.byKey(const Key('desktop_ai_queue_popover')),
          findsOneWidget,
        );
        expect(DesktopTitleBarAiPill.hasActivePopover, isTrue);

        // 3) First Esc dismisses ONLY the queue popover, leaving AI side pane open!
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump(const Duration(milliseconds: 60));
        expect(find.byKey(const Key('desktop_ai_queue_popover')), findsNothing);
        expect(container.read(aiSidePaneOpenProvider), isTrue);

        // 4) Second Esc closes AI side pane -> task MUST STILL be running!
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump(const Duration(milliseconds: 60));
        expect(container.read(aiSidePaneOpenProvider), isFalse);
        expect(
          container
              .read(aiTaskOrchestratorProvider)
              .runningTaskForThread('t_desk_1')
              ?.isRunning,
          isTrue,
        );

        // 5) Switch to another thread -> original task STILL running!
        container
            .read(selectedThreadProvider.notifier)
            .select(
              const ThreadSelection(
                threadId: 't_desk_2',
                locator: PageNumber(1),
                initialTitle: '桌面帖子 2',
                boardId: '2',
              ),
            );
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          container
              .read(aiTaskOrchestratorProvider)
              .runningTaskForThread('t_desk_1')
              ?.isRunning,
          isTrue,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        if (!gate.isCompleted) gate.complete();
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          container.read(aiTaskOrchestratorProvider.notifier).cancelAll();
          container.dispose();
          await env.deps.database.close();
        });
        if (env.tmp.existsSync()) env.tmp.deleteSync(recursive: true);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets(
      'Mobile GoRouter: tapping running/completed Daily companion pill from pushed /thread/:id pops thread and lands on Daily tab; cold notification tap navigates even without in-memory task',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        final nowLocal = DateTime.now();
        final nowUtc = nowLocal.toUtc();
        final env = await _createDeps(
          adapter: _StubAdapter(
            threads: <ThreadSummary>[
              ThreadSummary(
                id: 't_1',
                boardId: '2',
                title: '标题 t_1',
                authorName: 'alice',
                authorId: '10',
                createdDate: DateTime.utc(
                  nowLocal.year,
                  nowLocal.month,
                  nowLocal.day,
                ),
                replyCount: 36,
                viewCount: 400,
                lastPostAt: nowUtc.subtract(const Duration(minutes: 5)),
                lastPosterName: 'bob',
              ),
            ],
            customPosts: <Post>[
              for (var i = 1; i <= 5; i++)
                Post(
                  id: 'p_t1_$i',
                  sortKey: i,
                  floor: i,
                  authorName: i == 1 ? 'alice' : 'u$i',
                  authorId: '$i',
                  postedAt: nowUtc.subtract(Duration(minutes: 30 - i)),
                  rawHtml: '<p>正文 $i</p>',
                  contentHash: 'h_t1_$i',
                  content: Content(<Block>[
                    TextBlock(<Inline>[TextRun('第 $i 楼实测非常稳定')]),
                  ]),
                ),
            ],
          ),
        );
        final bridge = _RecordingAiBackgroundBridge();
        final container = ProviderContainer(
          overrides: [
            appDependenciesProvider.overrideWithValue(env.deps),
            aiBackgroundBridgeProvider.overrideWithValue(bridge),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: env.prefs,
                initialSecretStore: env.deps.secretStore,
              ),
            ),
          ],
        );
        container.read(appSettingsProvider);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        final dailyGate = Completer<void>();
        addTearDown(() async {
          if (!dailyGate.isCompleted) dailyGate.complete();
          await tester.runAsync(() async {
            container.read(aiTaskOrchestratorProvider.notifier).cancelAll();
            container.dispose();
            await env.deps.database.close();
          });
          if (env.tmp.existsSync()) env.tmp.deleteSync(recursive: true);
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const DejavuApp(
              initialLocation: '/',
              enableWindowControls: false,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));

        // 1) Start today's Daily run while on Intelligence Hub -> Daily
        final todayKey = localDateKey(DateTime.now());
        container.read(activeNavTabProvider.notifier).set(1);
        container.read(selectedHubDateProvider.notifier).set(todayKey);
        await tester.pump(const Duration(milliseconds: 80));

        final res = container
            .read(aiTaskOrchestratorProvider.notifier)
            .startDailyRun(
              dateKey: todayKey,
              isToday: true,
              providerBuilder: (_) => _ControlledLlmProvider(
                gate: dailyGate,
                chunks: const <String>[
                  '{"pulse":"社区聚焦 t_1 实测稳定","follow_updates":[],"quiet_follows":[],"lead_stories":[{"headline":"t_1 实测稳定","kicker":"实测","tag":"技术","threads":["T1"],"prose":"多楼实测非常稳定 [T1#2]","takeaway":"实测表现可靠","sides":[],"picks":[{"ref":"T1","label":"直达实测","jump_floor":2}]}],"quick_scan":[],"serendipity":[]}',
                ],
              ),
            );
        expect(res.status, AiTaskStartStatus.started);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump(const Duration(milliseconds: 80));
        // 2) Switch to Feed and open a thread (pushes /thread/t_1 onto GoRouter!)
        container.read(activeNavTabProvider.notifier).set(0);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.byType(EditorialFeedRow), findsOneWidget);
        await tester.tap(find.byType(EditorialFeedRow));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pump(const Duration(milliseconds: 350));

        // Verify we are actually on the pushed ThreadReaderPane route.
        expect(find.byType(ThreadReaderPane), findsOneWidget);
        expect(find.byKey(const Key('ai_companion_pill_body')), findsOneWidget);

        // 3) Tap the running Daily companion pill from /thread/t_1 -> MUST pop
        // /thread/t_1 and navigate straight to Intelligence Hub Daily tab!
        await tester.tap(find.byKey(const Key('ai_companion_pill_body')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 900));
        await tester.pump();

        expect(container.read(activeNavTabProvider), 1);
        expect(find.byType(ThreadReaderPane), findsNothing);
        expect(find.byType(IntelligenceHubPage), findsOneWidget);

        // 4) Push /thread/t_1 again and let Daily finish while on /thread/t_1:
        // onThreadRoute must keep dailyTask.unreadCompleted == true so pill stays visible!
        container.read(activeNavTabProvider.notifier).set(0);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.byType(EditorialFeedRow), findsOneWidget);
        await tester.tap(find.byType(EditorialFeedRow));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 900));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byType(ThreadReaderPane), findsOneWidget);

        dailyGate.complete();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 150)),
        );
        await tester.pump(const Duration(milliseconds: 120));

        final dailyTask = container
            .read(aiTaskOrchestratorProvider)
            .taskById(AiTaskOrchestrator.dailyKey(todayKey));
        expect(dailyTask?.isCompleted, isTrue);
        expect(dailyTask?.unreadCompleted, isTrue);
        expect(find.byKey(const Key('ai_companion_pill_body')), findsOneWidget);

        // Tapping completed pill pops /thread/t_1 and marks daily read.
        await tester.tap(find.byKey(const Key('ai_companion_pill_body')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 900));
        await tester.pump();
        expect(container.read(activeNavTabProvider), 1);
        expect(find.byType(ThreadReaderPane), findsNothing);
        expect(
          container
              .read(aiTaskOrchestratorProvider)
              .taskById(AiTaskOrchestrator.dailyKey(todayKey))
              ?.unreadCompleted,
          isFalse,
        );

        // 5) Cold-launch notification tap fallback: dismiss task from memory,
        // switch to Feed, then simulate native notification tap for AI Search ->
        // opens UnifiedSearchSurface directly on AI Search tab!
        container
            .read(aiTaskOrchestratorProvider.notifier)
            .dismissTask(AiTaskOrchestrator.dailyKey(todayKey));
        container.read(activeNavTabProvider.notifier).set(0);
        await tester.pump(const Duration(milliseconds: 80));

        bridge.simulateNotificationTap('global_qa');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(
          find.byKey(const Key('unified_search_ai_header')),
          findsOneWidget,
        );
        Navigator.of(
          tester.element(find.byKey(const Key('unified_search_ai_header'))),
        ).pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 2));
      },
    );

    testWidgets(
      'Mobile Reader bottom Row keeps Companion Pill & Reader Capsule zero-overlap at 320dp + 1.5x text scale',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final env = await _createDeps();
        final container = ProviderContainer(
          overrides: [
            appDependenciesProvider.overrideWithValue(env.deps),
            aiBackgroundBridgeProvider.overrideWithValue(
              NoopAiBackgroundBridge(),
            ),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: env.prefs,
                initialSecretStore: env.deps.secretStore,
              ),
            ),
          ],
        );
        container.read(appSettingsProvider);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        final gate1 = Completer<void>();
        final gate2 = Completer<void>();
        addTearDown(() async {
          if (!gate1.isCompleted) gate1.complete();
          if (!gate2.isCompleted) gate2.complete();
          await tester.runAsync(() async {
            container.read(aiTaskOrchestratorProvider.notifier).cancelAll();
            container.dispose();
            await env.deps.database.close();
          });
          if (env.tmp.existsSync()) env.tmp.deleteSync(recursive: true);
        });

        final orch = container.read(aiTaskOrchestratorProvider.notifier);
        orch.startThreadSummary(
          threadId: 't_1',
          threadTitle: '超长测试帖子标题',
          boardId: '2',
          providerBuilder: (_) => _ControlledLlmProvider(gate: gate1),
        );
        orch.startAiSearch(
          question: 'PICO 4 Ultra 口碑核实',
          includeRemoteForum: false,
          providerBuilder: (_) => _ControlledLlmProvider(gate: gate2),
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: DejavuThemeFactory.materialTheme(
                DejavuThemeTokens.xuanPaper,
              ),
              builder: (ctx, child) => MediaQuery(
                data: MediaQuery.of(
                  ctx,
                ).copyWith(textScaler: const TextScaler.linear(1.5)),
                child: child!,
              ),
              home: FTheme(
                data: DejavuThemeFactory.foruiTheme(
                  DejavuThemeTokens.xuanPaper,
                  isTouch: true,
                ),
                child: Scaffold(
                  body: ThreadReaderPane(
                    selection: const ThreadSelection(
                      threadId: 't_1',
                      locator: PageNumber(1),
                      initialTitle: '超长测试帖子标题',
                      boardId: '2',
                    ),
                    isWide: false,
                    onOpenAiSummary: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));

        expect(tester.takeException(), isNull);
        final pillFinder = find.byKey(const Key('ai_companion_pill'));
        final capsuleFinder = find.byKey(const Key('mobile_ai_summary_pill'));
        expect(capsuleFinder, findsOneWidget);
        if (pillFinder.evaluate().isNotEmpty) {
          expect(
            tester.getRect(pillFinder).overlaps(tester.getRect(capsuleFinder)),
            isFalse,
          );
        }

        gate1.complete();
        gate2.complete();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 2));
      },
    );
  });
}
