import 'package:ai_core/ai_core.dart';
import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

void main() {
  group('VFS benchmark suite & evaluator', () {
    test('defines 16 tasks across all 4 categories with valid assertions', () {
      final tasks = buildVfsBenchmarkTasks();
      expect(tasks, hasLength(16));
      for (final cat in VfsBenchmarkCategory.values) {
        expect(tasks.where((t) => t.category == cat), isNotEmpty);
      }
      expect(tasks.map((t) => t.id).toSet(), hasLength(16));
    });

    test('evaluates answer expectations and citation validity accurately', () {
      final task = buildVfsBenchmarkTasks().first;
      final citations = AiCitationCollector()
        ..registerThread(threadId: '900101', title: 'NAS');

      final ok = evaluateBenchmarkAnswer(
        task: task,
        answer: '反对意见由 SilentFan 提出，认为功耗超 45W [T1]。',
        citations: citations,
      );
      expect(ok.passed, isTrue);
      expect(ok.citationValid, isTrue);

      final missingCite = evaluateBenchmarkAnswer(
        task: task,
        answer: '反对意见由 SilentFan 提出，认为功耗超 45W。',
        citations: citations,
      );
      expect(missingCite.passed, isFalse);
      expect(missingCite.citationValid, isFalse);

      final hallucinatedCite = evaluateBenchmarkAnswer(
        task: task,
        answer: 'SilentFan 指出 45W [T99]。',
        citations: citations,
      );
      expect(hallucinatedCite.passed, isFalse);
      expect(hallucinatedCite.citationValid, isFalse);

      // Thread-ID expectation satisfied via registered [T#] citation chip (no raw tid needed)
      final favTask = buildVfsBenchmarkTasks().firstWhere(
        (t) => t.id == 'pk_02_favorites_updates',
      );
      final byChip = evaluateBenchmarkAnswer(
        task: favTask,
        answer: '收藏夹中《家用 NAS》新增 12 条回复 [T1]。',
        citations: citations,
      );
      expect(byChip.passed, isTrue);
      expect(byChip.matched, 2);
      expect(byChip.total, 2);

      // Floor chip syntax [#2] counts as valid citation
      final floorChip = evaluateBenchmarkAnswer(
        task: task,
        answer: 'SilentFan 认为功耗超 45W [#2]。',
        citations: citations,
      );
      expect(floorChip.passed, isTrue);
      expect(floorChip.citationValid, isTrue);
    });

    test('formats Markdown benchmark comparison report', () {
      final schemaTax = measureSchemaTax();
      final report = formatBenchmarkMarkdownReport(
        modelLabel: 'test-model',
        schemaTax: schemaTax,
        results: const <VfsBenchmarkRunResult>[
          VfsBenchmarkRunResult(
            taskId: 'ct_01_m4_price_range',
            category: VfsBenchmarkCategory.crossThreadSynthesis,
            arm: VfsBenchmarkArm.legacy17,
            passed: false,
            matchedExpectations: 1,
            totalExpectations: 3,
            citationValid: true,
            promptTokens: 8000,
            completionTokens: 500,
            cachedTokens: 0,
            toolCalls: 6,
            toolErrors: 1,
            elapsedMs: 4200,
            outputPreview: 'legacy',
          ),
          VfsBenchmarkRunResult(
            taskId: 'ct_01_m4_price_range',
            category: VfsBenchmarkCategory.crossThreadSynthesis,
            arm: VfsBenchmarkArm.vfs5,
            passed: true,
            matchedExpectations: 3,
            totalExpectations: 3,
            citationValid: true,
            promptTokens: 3200,
            completionTokens: 420,
            cachedTokens: 1000,
            toolCalls: 2,
            toolErrors: 0,
            elapsedMs: 1800,
            outputPreview: 'vfs',
          ),
        ],
      );
      expect(report, contains('test-model'));
      expect(report, contains('Arm 0'));
      expect(report, contains('Arm 1'));
      expect(report, contains('ct_01_m4_price_range'));
    });

    test(
      'runLiveBenchmarkTask executes both Arm 0 and Arm 1 end-to-end against stub provider',
      () async {
        final task = buildVfsBenchmarkTasks().first;
        final provider = _StubBenchProvider(
          reply: 'SilentFan 提出功耗 45W 风险 [T1]。',
        );
        final forum = _MinimalBenchForum();

        for (final arm in VfsBenchmarkArm.values) {
          final res = await runLiveBenchmarkTask(
            task: task,
            arm: arm,
            provider: provider,
            model: 'stub-model',
            forum: forum,
          );
          expect(res.arm, arm);
          expect(res.totalTokens, greaterThan(0));
          expect(res.toJson()['taskId'], task.id);
        }
      },
    );
  });
}

final class _StubBenchProvider implements LlmProvider {
  _StubBenchProvider({required this.reply});
  final String reply;

  @override
  String get id => 'stub';

  @override
  Future<LlmResponse> chat(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async => LlmResponse(
    text: reply,
    usage: const LlmUsage(promptTokens: 120, completionTokens: 30),
    finishReason: 'stop',
  );

  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async* {
    yield LlmChunk(text: reply);
    yield const LlmChunk(
      text: '',
      usage: LlmUsage(promptTokens: 120, completionTokens: 30),
      finishReason: 'stop',
    );
  }

  @override
  Future<List<String>> listModels({LlmCancelToken? cancelToken}) async =>
      const <String>['stub-model'];

  @override
  Future<Duration> testConnection({LlmCancelToken? cancelToken}) async =>
      const Duration(milliseconds: 10);

  @override
  void close() {}
}

final class _MinimalBenchForum extends AgentForumContext {
  @override
  String get siteId => '4d4y';
  @override
  BoardCatalog get catalog => siteBoardCatalog('4d4y');
  @override
  String? get currentThreadId => null;
  @override
  List<Post> get currentThreadPosts => const <Post>[];
  @override
  Map<int, String> get currentPostIdsBySequence => const <int, String>{};
  @override
  Future<({ThreadSummary? meta, List<Post> posts, bool fromCache})> peekThread(
    String threadId, {
    bool includeTail = false,
    LlmCancelToken? cancelToken,
  }) async => (meta: null, posts: const <Post>[], fromCache: true);
  @override
  Future<List<Post>> readThreadPage(
    String threadId,
    int page, {
    LlmCancelToken? cancelToken,
  }) async => const <Post>[];
  @override
  Future<List<ThreadSummary>> listBoardThreads({
    required String boardId,
    required ThreadListSort sort,
    required int hours,
    bool unreadOnly = false,
    LlmCancelToken? cancelToken,
  }) async => const <ThreadSummary>[];
  @override
  Future<List<ThreadSummary>> searchForumCache({
    required String query,
    String? boardId,
    bool soldOnly = false,
    int limit = 15,
  }) async => const <ThreadSummary>[];
  @override
  Future<
    ({
      List<DailyFootprint> reads,
      int activeSeconds,
      List<({ThreadSummary thread, int delta})> alerts,
    })
  >
  readingFootprint(String dateKey, {int minReplyDelta = 5}) async => (
    reads: const <DailyFootprint>[],
    activeSeconds: 0,
    alerts: const <({ThreadSummary thread, int delta})>[],
  );
}
