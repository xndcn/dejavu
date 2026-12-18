import 'dart:convert';

import 'package:genkit/lite.dart' as gk;

import 'citations.dart';
import 'genkit_agent.dart';
import 'llm_provider.dart';
import 'llm_trace.dart';
import 'prompt_registry.dart';
import 'step_ledger.dart';
import 'stores.dart';
import 'token_estimator.dart';
import 'web_search_policy.dart';

class EditorialRequest {
  const EditorialRequest({
    required this.provider,
    required this.usageLedger,
    required this.model,
    this.prompts = const PromptRegistry(),
    this.budget = const AiBudgetConfig(),
    this.clock = DateTime.now,
    this.webSearchConfig = const AiWebSearchConfig(),
  });
  final LlmProvider provider;
  final UsageLedger usageLedger;
  final String model;
  final PromptRegistry prompts;
  final AiBudgetConfig budget;
  final DateTime Function() clock;
  final AiWebSearchConfig webSearchConfig;

  Future<AgentRunResult> runAgent(
    String siteId,
    AiFeature feature, {
    required String systemPrompt,
    required List<LlmMessage> messages,
    List<gk.Tool<dynamic, dynamic>> tools = const <gk.Tool<dynamic, dynamic>>[],
    int maxTurns = kAgentSafetyMaxTurns,
    bool webSearchEnabled = false,
    AiCitationCollector? citationCollector,
    AiStepLedgerController? ledgerController,
    LlmCancelToken? cancelToken,
    bool Function(String toolName)? onToolSkipRequested,
    void Function(String)? onDelta,
    LlmResponseFormat? responseFormat,
    void Function()? onToolRound,
    LlmStreamRecovery? streamRecovery,
    String? maxTurnsSynthesisPrompt,
    int? outputLimit,
    double? temperature,
    AiRunTraceController? runTraceController,
    String? runTitle,
    String? stageLabel,
  }) {
    return GenkitAgentRunner(
      provider: provider,
      usageLedger: usageLedger,
      modelName: model,
      budget: budget,
      clock: clock,
      webSearchConfig: webSearchConfig,
      prompts: prompts,
    ).run(
      siteId: siteId,
      feature: feature,
      systemPrompt: systemPrompt,
      messages: messages,
      tools: tools,
      maxTurns: maxTurns,
      outputLimit: outputLimit,
      temperature: temperature,
      webSearchEnabled: webSearchEnabled,
      citationCollector: citationCollector,
      ledgerController: ledgerController,
      cancelToken: cancelToken,
      onToolSkipRequested: onToolSkipRequested,
      onTextDelta: onDelta,
      responseFormat: responseFormat,
      onToolRound: onToolRound,
      streamRecovery: streamRecovery,
      maxTurnsSynthesisPrompt: maxTurnsSynthesisPrompt,
      runTraceController: runTraceController,
      runTitle: runTitle,
      stageLabel: stageLabel,
    );
  }

  Future<void> checkBudget(DateTime now) =>
      AiBudgetGuardrailChecker(usageLedger, budget).check(now);

  Future<({String text, LlmUsage usage})> stream(
    String siteId,
    AiFeature feature,
    List<LlmMessage> messages, {
    LlmCancelToken? cancelToken,
    void Function(String)? onDelta,
    void Function()? beforeDispatch,
    LlmResponseFormat? responseFormat,
    int? outputLimit,
    bool streaming = true,
    LlmReasoningEffort? reasoningEffort,
    List<LlmImageAttachment> images = const [],
    VisionTool? visionTool,
    List<VisionExchange> visionHistory = const [],
    void Function(List<VisionCall>)? onVisionCalls,
    double? temperature,
    AiRunTraceController? runTraceController,
    String? stageLabel,
  }) async {
    cancelToken?.check();
    final now = clock().toUtc();
    await checkBudget(now);
    final estimator = TokenEstimator(
      calibrationFactor: await usageLedger.calibrationFactor(
        budget.ledgerProvider ?? provider.id,
        model,
      ),
    );
    final estimate =
        estimator.estimateMessages(messages) +
        (visionTool == null
            ? 0
            : estimator.estimateText(
                visionTool.name +
                    visionTool.description +
                    jsonEncode(visionTool.schema),
              )) +
        visionHistory.fold<int>(
          0,
          (total, e) =>
              total +
              e.regions.fold<int>(
                0,
                (n, r) => n + estimator.estimateText(r.label),
              ) +
              estimator.estimateText(
                e.call.name +
                    e.call.id +
                    e.call.arguments +
                    e.output +
                    (e.call.reasoningContent ?? '') +
                    jsonEncode(e.call.reasoningItems),
              ),
        ) +
        images
            .followedBy(
              visionHistory.expand((e) => e.regions.map((r) => r.image)),
            )
            .fold<int>(
              0,
              (n, i) =>
                  n +
                  85 +
                  170 * ((i.width + 511) ~/ 512) * ((i.height + 511) ~/ 512),
            );
    final maxOut = (outputLimit ?? budget.maxOutputTokens).clamp(
      1,
      budget.maxOutputTokens,
    );
    if (estimate >
        TokenEstimator.availableInputBudget(
          contextWindow: budget.contextWindow,
          maxOutputTokens: maxOut,
        )) {
      throw const LlmContextOverflow('素材超出上下文预算，请增大窗口或缩短指令');
    }
    cancelToken?.check();
    // Budget and calibration are asynchronous. Revalidate optional evidence
    // after both and before the provider or the usage ledger sees a request.
    beforeDispatch?.call();
    final buffer = StringBuffer();
    LlmUsage? usage;
    String? finishReason;
    List<VisionCall> calls = const [];
    try {
      final opts = LlmOptions(
        model: model,
        visionTool: visionTool,
        visionHistory: visionHistory,
        maxTokens: maxOut,
        responseFormat: responseFormat,
        reasoningEffort: reasoningEffort,
        temperature: temperature,
        runId: runTraceController?.runId,
        stageLabel: stageLabel,
        onTraceEvent: runTraceController == null
            ? null
            : (ev) {
                if (ev is LlmTraceEvent) runTraceController.recordLlmTurn(ev);
              },
      );
      final chunks = images.isNotEmpty
          ? Stream.fromFuture(
              (provider as LlmVisionProvider)
                  .inspectImages(
                    system: messages.first.content,
                    question: messages.last.content,
                    images: images,
                    opts: opts,
                    cancelToken: cancelToken,
                  )
                  .then((r) {
                    calls = r.visionCalls;
                    return LlmChunk(
                      text: r.text,
                      usage: r.usage,
                      finishReason: r.finishReason,
                    );
                  }),
            )
          : streaming
          ? provider.stream(messages, opts: opts, cancelToken: cancelToken)
          : Stream.fromFuture(
              provider
                  .chat(messages, opts: opts, cancelToken: cancelToken)
                  .then(
                    (r) => LlmChunk(
                      text: r.text,
                      usage: r.usage,
                      finishReason: r.finishReason,
                    ),
                  ),
            );
      await for (final chunk in chunks) {
        cancelToken?.check();
        if (chunk.text.isNotEmpty) {
          buffer.write(chunk.text);
          onDelta?.call(chunk.text);
        }
        usage = chunk.usage ?? usage;
        finishReason = chunk.finishReason ?? finishReason;
      }
    } finally {
      usage ??= LlmUsage(
        promptTokens: estimate,
        completionTokens: estimator.estimateText(
          buffer.toString() + calls.map((c) => c.name + c.arguments).join(),
        ),
      );
      await usageLedger.record(
        UsageRecord(
          timestamp: now,
          siteId: siteId,
          provider: budget.ledgerProvider ?? provider.id,
          model: model,
          feature: feature,
          estimatedPromptTokens: estimate,
          promptTokens: usage.promptTokens,
          completionTokens: usage.completionTokens,
          cachedTokens: usage.cachedTokens,
          estimatedCost: budget.ledgerEstimate(usage),
        ),
      );
    }
    cancelToken?.check();
    if (finishReason == 'length') {
      throw LlmOutputLimitException(maxOut);
    }
    if (calls.isNotEmpty && onVisionCalls != null) {
      onVisionCalls(calls);
    } else if (buffer.toString().trim().isEmpty) {
      throw const LlmOtherException('模型返回空正文，请重试');
    }
    return (text: buffer.toString(), usage: usage);
  }
}

extension CheckCancellation on LlmCancelToken {
  void check() {
    if (isCancelled) throw const LlmCancelledException();
  }
}
