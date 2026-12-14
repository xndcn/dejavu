import 'package:ai_core/ai_core.dart';
import 'package:test/test.dart';

class _Model implements LlmProvider, UsageLedger {
  @override
  String get id => 'local-test';
  final records = <UsageRecord>[];
  final calls = <List<LlmMessage>>[];
  bool disconnected = false;
  @override
  Future<void> record(UsageRecord entry) async => records.add(entry);
  @override
  Future<double> calibrationFactor(String provider, String model) async => 1;
  @override
  Future<UsageTotals> sumRange(DateTime start, DateTime end) async =>
      UsageTotals(promptTokens: records.length * 120, completionTokens: 0);
  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async* {
    calls.add(messages);
    expect(opts?.reasoningEffort, LlmReasoningEffort.none);
    expect(opts?.maxTokens, 320);
    final detach = cancelToken!.addListener(() => disconnected = true);
    try {
      yield const LlmChunk(text: '模型');
      cancelToken.check();
      yield const LlmChunk(
        text: '解释',
        usage: LlmUsage(promptTokens: 120, completionTokens: 2),
      );
    } finally {
      detach();
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  SelectionExplainService service([
    AiBudgetConfig budget = const AiBudgetConfig(),
  ]) => SelectionExplainService(
    request: EditorialRequest(
      provider: this,
      usageLedger: this,
      model: 'test',
      budget: budget,
    ),
  );
}

SelectionExplainRequest input(SelectionExplainMode mode) =>
    SelectionExplainRequest(
      siteId: 's',
      threadId: 't',
      threadTitle: '相机选购',
      boardName: '摄影',
      postId: 'b',
      floor: 2,
      authorName: '乙',
      exactText: 'IBIS',
      prefix: '机身',
      suffix: '防抖',
      containingPostText: '实测夜景',
      opExcerpt: '楼主预算${'甲' * 600}未截断',
      mode: mode,
    );

void main() {
  test(
    'local context, modes, streamed deltas, budget and non-agent preview',
    () async {
      final model = _Model();
      for (final mode in SelectionExplainMode.values) {
        final deltas = <String>[], stages = <AiStageProgress>[];
        final text = await model.service().explain(
          input(mode),
          cancelToken: LlmCancelToken(),
          onDelta: deltas.add,
          onProgress: stages.add,
        );
        expect(text, '模型解释');
        expect(stages.map((s) => s.stepIndex), [1, 2]);
        expect(deltas, ['模型', '解释']);
        final messages = model.calls.last;
        expect(messages.first.content, contains(mode.label));
        expect(
          messages.first.content,
          contains(['80–180', '90 字', '全帖核查'][mode.index]),
        );
        for (final token in [
          '摄影',
          '相机选购',
          '楼主预算',
          '#2',
          '乙',
          '实测夜景',
          '机身',
          'IBIS',
          '防抖',
        ]) {
          expect(messages.last.content, contains(token));
        }
        expect(messages.last.content, isNot(contains('未截断')));
        expect(
          const TokenEstimator().estimateMessages(messages),
          lessThanOrEqualTo(1200),
        );
        expect(model.records.last.feature, AiFeature.selectionExplain);
        expect(model.records.last.completionTokens, 2);
      }
      for (final budget in [
        const AiBudgetConfig(dailyTokenLimit: 1),
        const AiBudgetConfig(monthlyTokenLimit: 1),
      ]) {
        await expectLater(
          model
              .service(budget)
              .explain(
                input(SelectionExplainMode.check),
                cancelToken: LlmCancelToken(),
              ),
          throwsA(isA<LlmBudgetExceededException>()),
        );
      }
      expect(model.calls, hasLength(3));
      expect(model.records, hasLength(3));
      final preview = composeFullSystemPromptPreview(
        registry: const PromptRegistry(),
        scenarioKey: AiPromptKey.selectionExplain,
      );
      expect(preview.tools, isEmpty);
      expect(preview.includedPromptKeys, [AiPromptKey.selectionExplain]);
      expect(preview.systemPrompt, isNot(contains('web_search')));
    },
  );
  test(
    'cancellation reaches the transport immediately and still accounts for usage',
    () async {
      final model = _Model(), token = LlmCancelToken();
      await expectLater(
        model.service().explain(
          input(SelectionExplainMode.explain),
          cancelToken: token,
          onDelta: (_) {
            token.cancel();
            expect(model.disconnected, isTrue);
          },
        ),
        throwsA(isA<LlmCancelledException>()),
      );
      expect(model.records.single.feature, AiFeature.selectionExplain);
    },
  );
}
