import 'dart:async';
import 'dart:convert';
import 'dart:io' show IOException;
import 'dart:math' as math;

import 'package:forum_core/forum_core.dart'
    show NetworkException, RateLimitedException;
import 'package:genkit/genkit.dart'
    as gk_core
    show ActionFnArg, GenerateMiddleware, GenerateTurnState;
import 'package:genkit/lite.dart' as gk;
import 'package:http/http.dart' as http show ClientException;

import 'citations.dart';
import 'image_reading_service.dart';
import 'llm_provider.dart';
import 'llm_trace.dart';
import 'openai_compatible_provider.dart';
import 'prompt_registry.dart';
import 'step_ledger.dart';
import 'stores.dart';
import 'token_estimator.dart';
import 'web_search_policy.dart';

/// Physical fuse for runaway recursion or slow drift, never a business quota.
/// Pass it explicitly: Genkit 1.0.3 falls back to _defaultMaxTurns = 5 on null.
const int kAgentSafetyMaxTurns = 30;

enum AgentGuardrailStopReason { contextWatermark, doomLoop, safetyMaxTurns }

/// Accumulates token usage across every turn of a multi-turn Genkit tool loop
/// and enforces daily/monthly token budgets before each model invocation.
///
/// Genkit's `GenerateResult.usage` only reflects the final turn; this middleware
/// intercepts every `model()` call to sum all turns accurately and record usage.
class BudgetAndUsageMiddleware extends gk_core.GenerateMiddleware {
  BudgetAndUsageMiddleware({
    required this.usageLedger,
    required this.budget,
    required this.providerId,
    required this.modelName,
    required this.feature,
    required this.siteId,
    required this.clock,
    this.calibrationFactor = 1.0,
    this.responseFormat,
    this.onToolRound,
    this.streamRecovery,
  });

  final UsageLedger usageLedger;
  final AiBudgetConfig budget;
  final String providerId;
  final String modelName;
  final AiFeature feature;
  final String siteId;
  final DateTime Function() clock;
  final double calibrationFactor;
  final LlmResponseFormat? responseFormat;
  final void Function()? onToolRound;
  final LlmStreamRecovery? streamRecovery;

  LlmUsage _accumulated = const LlmUsage(promptTokens: 0, completionTokens: 0);
  int _estimatedPromptTotal = 0;
  int _lastPromptTokens = 0;
  int _lastEstimatedPrompt = 0;
  int _turns = 0;
  bool _recorded = false;

  LlmUsage get accumulatedUsage => _accumulated;

  /// Input usage of the last individual turn, estimated if unreported.
  int get lastPromptTokens => _lastPromptTokens;
  int get turnCount => _turns;

  Future<void> checkBudgets() async {
    final now = clock().toUtc();
    final dayStart = DateTime.utc(now.year, now.month, now.day);
    final dayEnd = DateTime.utc(now.year, now.month, now.day + 1);
    if (budget.dailyTokenLimit > 0) {
      final used =
          (await usageLedger.sumRange(dayStart, dayEnd)).totalTokens +
          _accumulated.totalTokens;
      if (used >= budget.dailyTokenLimit) {
        throw LlmBudgetExceededException(
          '今日 Token 用量已达上限（$used / ${budget.dailyTokenLimit}）',
        );
      }
    }
    if (budget.monthlyTokenLimit > 0) {
      final monthStart = DateTime.utc(now.year, now.month);
      final nextMonth = DateTime.utc(now.year, now.month + 1);
      final used =
          (await usageLedger.sumRange(monthStart, nextMonth)).totalTokens +
          _accumulated.totalTokens;
      if (used >= budget.monthlyTokenLimit) {
        throw LlmBudgetExceededException(
          '本月 Token 用量已达上限（$used / ${budget.monthlyTokenLimit}）',
        );
      }
    }
  }

  Future<void> flushToLedger() async {
    if (_recorded || (_turns == 0 && _accumulated.totalTokens == 0)) return;
    _recorded = true;
    await usageLedger.record(
      UsageRecord(
        timestamp: clock().toUtc(),
        siteId: siteId,
        provider: providerId,
        model: modelName,
        feature: feature,
        estimatedPromptTokens: _estimatedPromptTotal,
        promptTokens: _accumulated.promptTokens,
        completionTokens: _accumulated.completionTokens,
        cachedTokens: _accumulated.cachedTokens,
        estimatedCost: budget.estimateCost(_accumulated),
      ),
    );
  }

  @override
  Future<gk.ModelResponse> model(
    gk.ModelRequest request,
    gk_core.ActionFnArg<gk.ModelResponseChunk, gk.ModelRequest, void> ctx,
    Future<gk.ModelResponse> Function(
      gk.ModelRequest request,
      gk_core.ActionFnArg<gk.ModelResponseChunk, gk.ModelRequest, void> ctx,
    )
    next,
  ) async {
    final turn = _turns + 1;
    final estimator = TokenEstimator(calibrationFactor: calibrationFactor);
    final estPrompt = _estimatePrompt(request.messages);

    final taggedConfig = <String, dynamic>{
      ...?request.config,
      'turnIndex': turn,
      if (streamRecovery != null) 'requireStreamEnd': true,
      'schemaName': ?responseFormat?.name,
    };
    final nextReq = gk.ModelRequest(
      messages: request.messages,
      config: taggedConfig,
      tools: request.tools,
      toolChoice: request.toolChoice,
      // Set the model contract here so Genkit does not repair or parse the
      // final response before the application validates the original text.
      output:
          responseFormat == null ||
              responseFormat!.support == LlmStructuredOutputSupport.promptOnly
          ? request.output
          : gk.OutputConfig(
              format: 'json',
              schema: responseFormat!.schema,
              constrained: responseFormat!.strict,
            ),
      docs: request.docs,
    );

    // Replay only this model call. Genkit owns the completed tool results
    // in nextReq.messages and must not run the tool loop a second time.
    final recovery = streamRecovery;
    Future<gk.ModelResponse> attempt() async {
      await checkBudgets();
      ctx.cancel?.throwIfCancelled();
      _turns = turn;
      _estimatedPromptTotal += estPrompt;
      if (recovery == null) return next(nextReq, ctx);

      final partial = StringBuffer();
      final tracked = ctx.copyWith(
        sendChunk: (chunk) {
          partial.write(chunk.text);
          ctx.sendChunk(chunk);
        },
      );
      try {
        return await next(nextReq, tracked);
      } on LlmNetworkException {
        _accumulated += LlmUsage(
          promptTokens: estPrompt,
          completionTokens: estimator.estimateText(partial.toString()),
        );
        rethrow;
      }
    }

    final response = await (recovery?.run(attempt) ?? attempt());
    if (response.toolRequests.isNotEmpty) onToolRound?.call();
    final u = response.usage;
    _lastEstimatedPrompt = estPrompt;
    final reported = u?.inputTokens ?? 0;
    _lastPromptTokens = reported > 0 ? reported : estPrompt;
    final turnUsage =
        u != null && ((u.inputTokens ?? 0) > 0 || (u.outputTokens ?? 0) > 0)
        ? LlmUsage(
            promptTokens: lastPromptTokens,
            completionTokens:
                u.outputTokens ?? estimator.estimateText(response.text),
            cachedTokens: u.cachedContentTokens,
          )
        : LlmUsage(
            promptTokens: estPrompt,
            completionTokens: estimator.estimateText(response.text),
          );
    _accumulated = _accumulated + turnUsage;
    return response;
  }

  int _estimatePrompt(List<gk.Message> messages) {
    final estimator = TokenEstimator(calibrationFactor: calibrationFactor);
    var total = 3;
    for (final message in messages) {
      total += 4;
      for (final part in message.content) {
        total += estimator.estimateText(part.text ?? jsonEncode(part.toJson()));
      }
    }
    return total;
  }

  int _estimateToolOutput(Object? output) {
    if (output == null) return 0;
    final estimator = TokenEstimator(calibrationFactor: calibrationFactor);
    String encoded;
    if (output is String) {
      encoded = output;
    } else {
      try {
        encoded = jsonEncode(output);
      } catch (_) {
        encoded = output.toString();
      }
    }
    return estimator.estimateText(encoded);
  }
}

String _canonicalToolSignature(String toolName, Object? input) {
  Object? normalize(Object? value) => switch (value) {
    Map<Object?, Object?> map => {
      for (final entry
          in map.entries.toList()
            ..sort((a, b) => a.key.toString().compareTo(b.key.toString())))
        entry.key.toString(): normalize(entry.value),
    },
    List<Object?> list => list.map(normalize).toList(),
    String text => text.trim().replaceAll(RegExp(r'\s+'), ' '),
    _ => value,
  };
  return jsonEncode([toolName, normalize(input)]);
}

/// Per-run state. Genkit re-enters generate after the entire batch of tools
/// has settled. Wrap StepLedgerMiddleware so even user skips count as attempts.
class AgentGuardrailMiddleware extends gk_core.GenerateMiddleware {
  AgentGuardrailMiddleware({
    required this.budgetMw,
    required int maxOutputTokens,
    required this.ledger,
    this.runTrace,
    this.softContextRatio = 0.75,
    this.hardContextRatio = 0.88,
    this.windowSize = 8,
  }) : assert(windowSize >= 2),
       _availableInput = math.max(
         1,
         TokenEstimator.availableInputBudget(
           contextWindow: budgetMw.budget.contextWindow,
           maxOutputTokens: maxOutputTokens,
         ),
       );

  final BudgetAndUsageMiddleware budgetMw;
  final AiStepLedgerController ledger;
  final AiRunTraceController? runTrace;
  final double softContextRatio, hardContextRatio;
  final int windowSize;
  final int _availableInput;
  final _recent = <({String signature, bool succeeded})>[];
  int _loopStrikes = 0;
  int _consecutiveNoProgressTurns = 0;
  bool _hadTools = false;
  bool _madeProgress = false;
  int _providerOverhead = 0;
  int _turnEstimatedPrompt = 0;
  int _turnToolTokens = 0;
  AgentGuardrailStopReason? _pendingStopReason;
  AgentGuardrailStopReason? _stopReason;
  AgentGuardrailStopReason? get stopReason => _stopReason;

  @override
  Future<gk.GenerateResult<dynamic>> generate(
    gk_core.GenerateTurnState envelope,
    gk_core.ActionFnArg<gk.ModelResponseChunk, gk.GenerateActionOptions, void>
    ctx,
    Future<gk.GenerateResult<dynamic>> Function(
      gk_core.GenerateTurnState envelope,
      gk_core.ActionFnArg<gk.ModelResponseChunk, gk.GenerateActionOptions, void>
      ctx,
    )
    next,
  ) async {
    ctx.cancel?.throwIfCancelled();
    final request = envelope.request;
    if (envelope.currentTurn > 0 && _hadTools) {
      _consecutiveNoProgressTurns = _madeProgress
          ? 0
          : _consecutiveNoProgressTurns + 1;
      if (_consecutiveNoProgressTurns >= 3) {
        _pendingStopReason = AgentGuardrailStopReason.doomLoop;
      }
    }
    _hadTools = false;
    _madeProgress = false;
    _turnToolTokens = 0;
    if (envelope.currentTurn > 0 && _pendingStopReason != null) {
      return _abort(request, _pendingStopReason!);
    }

    // Preserve provider-reported overhead (e.g. tool schemas) while adding
    // the newly appended assistant calls and tool results to the estimate.
    final estimate = budgetMw._estimatePrompt(request.messages);
    _providerOverhead = math.max(
      _providerOverhead,
      budgetMw.lastPromptTokens - budgetMw._lastEstimatedPrompt,
    );
    final estimatedPrompt = estimate + _providerOverhead;
    if (envelope.currentTurn > 0 &&
        estimatedPrompt >= (_availableInput * hardContextRatio).floor()) {
      return _abort(request, AgentGuardrailStopReason.contextWatermark);
    }
    _turnEstimatedPrompt = estimatedPrompt;
    return next(envelope, ctx);
  }

  gk.GenerateResult<dynamic> _abort(
    gk.GenerateActionOptions request,
    AgentGuardrailStopReason reason,
  ) {
    _stopReason = reason;
    return gk.GenerateResult<dynamic>(
      gk.ModelResponse(
        finishReason: gk.FinishReason.aborted,
        finishMessage: 'guardrail:${reason.name}',
        request: gk.GenerateRequest(
          messages: request.messages,
          config: request.config,
        ),
      ),
      request: gk.ModelRequest(
        messages: request.messages,
        config: request.config,
      ),
      output: null,
    );
  }

  @override
  Future<gk.ToolResult<dynamic>> tool(
    gk.ToolRequestPart request,
    gk_core.ActionFnArg<void, dynamic, void> ctx,
    Future<gk.ToolResult<dynamic>> Function(
      gk.ToolRequestPart request,
      gk_core.ActionFnArg<void, dynamic, void> ctx,
    )
    next,
  ) async {
    ctx.cancel?.throwIfCancelled();
    _hadTools = true;
    final call = request.toolRequest;
    final signature = _canonicalToolSignature(call.name, call.input);
    final matches = _recent.where((entry) => entry.signature == signature);
    final alreadySucceeded = matches.any((entry) => entry.succeeded);
    gk.ToolResult<dynamic> result;
    if (alreadySucceeded || matches.length >= 2) {
      if (++_loopStrikes >= 2) {
        _pendingStopReason = AgentGuardrailStopReason.doomLoop;
      }
      final error = alreadySucceeded
          ? '刚才已成功执行过完全相同的调用，结果已在当前上下文中，请直接使用已有证据、换用其他参数/工具，或直接汇总回答。'
          : '相同调用已连续失败两次，请换用其他参数或工具，或基于已有证据回答。';
      final output = <String, dynamic>{
        'ok': false,
        'loop_detected': true,
        'error': error,
      };
      final id = ledger.startStep(
        phase: AiRunPhase.tooling,
        toolName: call.name,
        title: '已跳过重复查阅',
      );
      ledger.updateStep(id, status: AiStepStatus.skipped, detail: error);
      runTrace?.recordToolCall(
        toolName: call.name,
        input: call.input,
        output: output,
        durationMs: 0,
        status: 'skipped',
        summary: error,
      );
      result = gk.ToolResult.response(output);
    } else {
      try {
        result = await next(request, ctx);
      } on Exception catch (e) {
        // Unhandled tool throws terminate Genkit's loop. Convert transient
        // network/rate-limit failures to recoverable tool responses, never
        // auth/challenge/cancellation/budget/programming faults.
        if (e is! IOException &&
            e is! TimeoutException &&
            e is! LlmNetworkException &&
            e is! NetworkException &&
            e is! RateLimitedException &&
            e is! http.ClientException) {
          rethrow;
        }
        ctx.cancel?.throwIfCancelled();
        final message = e is RateLimitedException
            ? '站点请求过于频繁，请稍后重试或改用已有本地缓存。'
            : '网络请求失败，可重试一次或使用已有证据。';
        result = gk.ToolResult.response(<String, dynamic>{
          'ok': false,
          'error': message,
        });
      }
    }
    if (result is! gk.ToolResponseResult<dynamic>) return result;
    final output = result.output;
    final succeeded =
        output is! Map ||
        (output['ok'] != false &&
            output['skipped'] != true &&
            output['loop_detected'] != true);
    if (succeeded) _madeProgress = true;
    _recent.add((signature: signature, succeeded: succeeded));
    if (_recent.length > windowSize) _recent.removeAt(0);
    _turnToolTokens += budgetMw._estimateToolOutput(output);
    final projectedPrompt =
        math.max(_turnEstimatedPrompt, budgetMw.lastPromptTokens) +
        _turnToolTokens;
    if (output is Map &&
        projectedPrompt >= (_availableInput * softContextRatio).floor()) {
      final pct = (projectedPrompt * 100 / _availableInput).round();
      return gk.ToolResult.response(
        <String, dynamic>{
          ...output.cast<String, dynamic>(),
          '_guardrail_hint': '上下文窗口已使用约 $pct%，请勿继续大范围探索，完成必要核验后立即基于已有证据收口回答。',
        },
        parts: result.parts,
        metadata: result.metadata,
      );
    }
    return result;
  }
}

/// Callback that translates a tool call & its structured output into
/// human-readable step titles, detail summaries, artifact tags, and skip support.
typedef ToolStepPresenter =
    ({String runningTitle, String? runningDetail, bool canSkip}) Function(
      String toolName,
      Object? input,
    );

typedef ToolStepResultPresenter =
    ({String doneDetail, List<String> artifacts, bool skipped, bool failed})
    Function(String toolName, Object? input, Object? output);

/// Genkit [gk_core.GenerateMiddleware] that drives the Live Step Ledger across
/// `generate`, `model`, and `tool` lifecycle hooks.
class StepLedgerMiddleware extends gk_core.GenerateMiddleware {
  StepLedgerMiddleware({
    required this.ledger,
    this.presentStart,
    this.presentDone,
    this.onToolSkipRequested,
    this.checkImageBudget,
    this.runTrace,
  });

  final AiStepLedgerController ledger;
  final ToolStepPresenter? presentStart;
  final ToolStepResultPresenter? presentDone;
  final bool Function(String toolName)? onToolSkipRequested;
  final Future<void> Function()? checkImageBudget;
  final AiRunTraceController? runTrace;

  bool _announcedStreaming = false;
  String? _streamingStepId;

  @override
  Future<gk.GenerateResult<dynamic>> generate(
    gk_core.GenerateTurnState envelope,
    gk_core.ActionFnArg<gk.ModelResponseChunk, gk.GenerateActionOptions, void>
    ctx,
    Future<gk.GenerateResult<dynamic>> Function(
      gk_core.GenerateTurnState envelope,
      gk_core.ActionFnArg<gk.ModelResponseChunk, gk.GenerateActionOptions, void>
      ctx,
    )
    next,
  ) {
    return next(envelope, ctx);
  }

  @override
  Future<gk.ModelResponse> model(
    gk.ModelRequest request,
    gk_core.ActionFnArg<gk.ModelResponseChunk, gk.ModelRequest, void> ctx,
    Future<gk.ModelResponse> Function(
      gk.ModelRequest request,
      gk_core.ActionFnArg<gk.ModelResponseChunk, gk.ModelRequest, void> ctx,
    )
    next,
  ) async {
    final wrappedCtx = ctx.copyWith(
      sendChunk: (chunk) {
        if (chunk.text.isNotEmpty && !_announcedStreaming) {
          _announcedStreaming = true;
          _streamingStepId = ledger.startStep(
            phase: AiRunPhase.streaming,
            title: '正在撰写回答',
            detail: '流式输出中',
          );
          ledger.setPhase(
            AiRunPhase.streaming,
            headline: '正在撰写回答',
            fraction: 0.9,
          );
        }
        ctx.sendChunk(chunk);
      },
    );
    final resp = await next(request, wrappedCtx);
    if (_streamingStepId != null && resp.toolRequests.isNotEmpty) {
      ledger.updateStep(
        _streamingStepId!,
        status: AiStepStatus.done,
        title: '准备查证',
        detail: '转入工具查阅',
      );
      _streamingStepId = null;
      _announcedStreaming = false;
    }
    if (_streamingStepId != null && resp.toolRequests.isEmpty) {
      ledger.updateStep(
        _streamingStepId!,
        status: AiStepStatus.done,
        detail: '正文输出完成',
      );
    }
    return resp;
  }

  @override
  Future<gk.ToolResult<dynamic>> tool(
    gk.ToolRequestPart request,
    gk_core.ActionFnArg<void, dynamic, void> ctx,
    Future<gk.ToolResult<dynamic>> Function(
      gk.ToolRequestPart request,
      gk_core.ActionFnArg<void, dynamic, void> ctx,
    )
    next,
  ) async {
    final name = request.toolRequest.name;
    final input = request.toolRequest.input;
    final meta =
        presentStart?.call(name, input) ?? defaultToolStartMeta(name, input);
    final stepId = ledger.startStep(
      phase: AiRunPhase.tooling,
      toolName: name,
      title: meta.runningTitle,
      detail: meta.runningDetail,
      canSkip: meta.canSkip,
    );

    if (onToolSkipRequested?.call(name) == true) {
      ledger.updateStep(
        stepId,
        status: AiStepStatus.skipped,
        detail: '已跳过该步骤，使用已有上下文继续',
        canSkip: false,
      );
      final skippedOut = <String, Object?>{
        'skipped': true,
        'reason': '用户已跳过此步，请仅基于已有信息继续完成回答。',
      };
      runTrace?.recordToolCall(
        toolName: name,
        input: input,
        output: skippedOut,
        durationMs: 0,
        status: 'skipped',
        summary: '已跳过该步骤',
      );
      return gk.ToolResult.response(skippedOut);
    }

    final startedAt = DateTime.now().toUtc();
    final watch = Stopwatch()..start();
    try {
      if (name == 'view_image') await checkImageBudget?.call();
      final result = name == 'view_image'
          ? await runZoned(
              () => next(request, ctx),
              zoneValues: {
                ImageToolStep: ImageToolStep(
                  runTrace,
                  (artifacts) =>
                      ledger.updateStep(stepId, artifacts: artifacts),
                ),
              },
            )
          : await next(request, ctx);
      watch.stop();
      if (result is gk.ToolResponseResult) {
        final summary =
            presentDone?.call(name, input, result.output) ??
            defaultToolDoneMeta(name, input, result.output);
        ledger.updateStep(
          stepId,
          status: summary.skipped
              ? AiStepStatus.skipped
              : summary.failed
              ? AiStepStatus.failed
              : AiStepStatus.done,
          detail: summary.doneDetail,
          durationMs: watch.elapsedMilliseconds,
          artifacts: summary.artifacts,
          canSkip: false,
        );
        runTrace?.recordToolCall(
          toolName: name,
          input: input,
          output: result.output,
          durationMs: watch.elapsedMilliseconds,
          status: summary.skipped
              ? 'skipped'
              : summary.failed
              ? 'failed'
              : 'ok',
          summary: summary.doneDetail,
          startedAt: startedAt,
        );
      }
      return result;
    } catch (e) {
      watch.stop();
      ledger.updateStep(
        stepId,
        status: AiStepStatus.failed,
        detail: '执行受限，已继续后续推理',
        durationMs: watch.elapsedMilliseconds,
        canSkip: false,
      );
      runTrace?.recordToolCall(
        toolName: name,
        input: input,
        output: <String, Object?>{'error': e.toString()},
        durationMs: watch.elapsedMilliseconds,
        status: 'failed',
        summary: '执行异常：$e',
        startedAt: startedAt,
      );
      rethrow;
    }
  }
}

({String runningTitle, String? runningDetail, bool canSkip})
defaultToolStartMeta(String toolName, Object? input) {
  final map = input is Map ? input : const <Object?, Object?>{};
  return switch (toolName) {
    'view_image' => (
      runningTitle: '查验配图',
      runningDetail: '主模型视觉子调用',
      canSkip: true,
    ),
    'sql' => (
      runningTitle: '正在执行本地只读 SQL 语义检索',
      runningDetail: _previewInline(map['query']?.toString(), 68),
      canSkip: false,
    ),
    'sh' => (
      runningTitle: '正在 VFS 虚拟工作区执行命令',
      runningDetail: _previewInline(map['command']?.toString(), 68),
      canSkip: false,
    ),
    'forum_sync' => (
      runningTitle: switch (map['action']?.toString()) {
        'search_remote' => '正在远端检索「${map['query'] ?? ''}」',
        'fetch_author' => '正在同步作者 #${map['user_id'] ?? ''} 主题列表',
        'board_delta' => '正在同步版块最新增量目录',
        _ => '正在拉取 4D4Y 帖子内容并物化至 VFS',
      },
      runningDetail: '4D4Y 礼貌限流远端同步',
      canSkip: true,
    ),
    'web_search' => (
      runningTitle: '正在联网查证「${map['query'] ?? ''}」',
      runningDetail: '端侧免 Key 检索瀑布流',
      canSkip: true,
    ),
    'fetch_url' => (
      runningTitle: '正在直读外链 ${extractWebDomain(map['url']?.toString() ?? '')}',
      runningDetail: '本地正文提取与核验',
      canSkip: true,
    ),
    _ => (runningTitle: '正在执行辅助查阅', runningDetail: null, canSkip: false),
  };
}

String? _previewInline(String? raw, int maxChars) {
  if (raw == null) return null;
  final clean = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.isEmpty) return null;
  if (clean.length <= maxChars) return clean;
  return '${clean.substring(0, maxChars)}…';
}

({String doneDetail, List<String> artifacts, bool skipped, bool failed})
defaultToolDoneMeta(String toolName, Object? input, Object? output) {
  if (output is Map) {
    if (output['skipped'] == true) {
      return (
        doneDetail: output['reason']?.toString() ?? '已跳过此步',
        artifacts: const <String>[],
        skipped: true,
        failed: false,
      );
    }
    final isFailed =
        output['ok'] == false ||
        (output['error']?.toString().trim().isNotEmpty == true);
    final summary =
        output['summary']?.toString() ?? output['error']?.toString();
    final rawArtifacts = output['artifacts'];
    final artifacts = rawArtifacts is List
        ? rawArtifacts
              .map((e) => e.toString())
              .where((s) => s.isNotEmpty)
              .toList()
        : const <String>[];
    if (summary != null && summary.isNotEmpty) {
      return (
        doneDetail: summary,
        artifacts: artifacts,
        skipped: false,
        failed: isFailed,
      );
    }
    if (isFailed) {
      return (
        doneDetail: '查阅失败',
        artifacts: artifacts,
        skipped: false,
        failed: true,
      );
    }
  }
  return (
    doneDetail: '查阅完成',
    artifacts: const <String>[],
    skipped: false,
    failed: false,
  );
}

/// Output returned by [GenkitAgentRunner.run].
final class AgentRunResult {
  AgentRunResult({
    required this.text,
    required this.usage,
    required List<AiCitationSource> citations,
    required this.ledger,
    this.fellBackWithoutTools = false,
    this.guardrailStopReason,
    this.runId,
  }) : citations = List<AiCitationSource>.unmodifiable(citations);

  final String text;
  final LlmUsage usage;
  final List<AiCitationSource> citations;
  final AiStepLedgerSnapshot ledger;
  final bool fellBackWithoutTools;
  final AgentGuardrailStopReason? guardrailStopReason;
  final String? runId;
}

/// Unified Genkit orchestration runner shared by Thread QA, Thread Summary, and
/// Intelligence editions. Handles:
/// - Multi-turn tool calling via `genkit/lite.dart`
/// - Per-turn usage aggregation & budget enforcement via [BudgetAndUsageMiddleware]
/// - Live step telemetry via [StepLedgerMiddleware]
/// - Bidirectional cancellation bridging between [LlmCancelToken] and Genkit [gk.CancellationController]
/// - Automatic graceful fallback when a model/endpoint rejects `tools` (HTTP 400)
/// - `finish_reason == length` truncation detection returning [LlmOutputLimitException]
class GenkitAgentRunner {
  const GenkitAgentRunner({
    required this.provider,
    required this.usageLedger,
    required this.modelName,
    this.budget = const AiBudgetConfig(),
    this.clock = DateTime.now,
    this.webSearchConfig = const AiWebSearchConfig(),
    this.prompts = const PromptRegistry(),
  });

  final LlmProvider provider;
  final UsageLedger usageLedger;
  final String modelName;
  final AiBudgetConfig budget;
  final DateTime Function() clock;
  final AiWebSearchConfig webSearchConfig;
  final PromptRegistry prompts;

  Future<AgentRunResult> run({
    required String siteId,
    required AiFeature feature,
    required String systemPrompt,
    required List<LlmMessage> messages,
    List<gk.Tool<dynamic, dynamic>> tools = const <gk.Tool<dynamic, dynamic>>[],
    int maxTurns = kAgentSafetyMaxTurns,
    int? outputLimit,
    double? temperature,
    bool webSearchEnabled = false,
    AiCitationCollector? citationCollector,
    AiStepLedgerController? ledgerController,
    LlmCancelToken? cancelToken,
    bool Function(String toolName)? onToolSkipRequested,
    void Function(String delta)? onTextDelta,
    LlmResponseFormat? responseFormat,
    void Function()? onToolRound,
    LlmStreamRecovery? streamRecovery,
    String? maxTurnsSynthesisPrompt,
    AiRunTraceController? runTraceController,
    String? runTitle,
    String? stageLabel,
  }) async {
    final collector = citationCollector ?? AiCitationCollector();
    final ledger = ledgerController ?? AiStepLedgerController();
    final genkitProvider = provider is GenkitCapableProvider
        ? provider as GenkitCapableProvider
        : null;
    final ownsRunTrace = runTraceController == null;
    final runTrace =
        runTraceController ??
        AiRunTraceController(
          observer: genkitProvider?.traceObserver,
          runId: generateAiRunId(prefix: feature.name),
          feature: feature.name,
          title: runTitle ?? feature.name,
          model: modelName,
          scrub: provider is OpenAiCompatibleProvider
              ? (provider as OpenAiCompatibleProvider).redactSecrets
              : null,
        );

    if (cancelToken?.isCancelled == true) {
      ledger.setPhase(AiRunPhase.cancelled, headline: '已取消生成');
      if (ownsRunTrace) runTrace.finish(status: 'cancelled');
      throw const LlmCancelledException();
    }

    final maxOut = (outputLimit ?? budget.maxOutputTokens).clamp(
      1,
      budget.maxOutputTokens,
    );
    final calibration = await usageLedger.calibrationFactor(
      provider.id,
      modelName,
    );

    final budgetMw = BudgetAndUsageMiddleware(
      usageLedger: usageLedger,
      budget: budget,
      providerId: provider.id,
      modelName: modelName,
      feature: feature,
      siteId: siteId,
      clock: clock,
      calibrationFactor: calibration,
      responseFormat: responseFormat,
      onToolRound: onToolRound,
      streamRecovery: streamRecovery,
    );
    try {
      await budgetMw.checkBudgets();
    } catch (e) {
      if (ownsRunTrace) runTrace.finish(status: 'error', error: e);
      rethrow;
    }

    if (genkitProvider == null) {
      // Fallback for test stubs or simple non-Genkit LlmProvider implementations.
      try {
        final plainRes = await _runPlainProvider(
          siteId: siteId,
          feature: feature,
          systemPrompt: systemPrompt,
          messages: messages,
          maxOut: maxOut,
          temperature: temperature,
          calibration: calibration,
          responseFormat: responseFormat,
          collector: collector,
          ledger: ledger,
          cancelToken: cancelToken,
          onTextDelta: onTextDelta,
          runId: runTrace.runId,
        );
        if (ownsRunTrace) {
          runTrace.finish(
            status: 'completed',
            finalOutputPreview: plainRes.text,
          );
        }
        return plainRes;
      } catch (e) {
        if (ownsRunTrace) {
          runTrace.finish(
            status: e is LlmCancelledException ? 'cancelled' : 'error',
            error: e,
          );
        }
        rethrow;
      }
    }

    final useNativeSearch = genkitProvider.supportsNativeWebSearchFor(
      config: webSearchConfig,
      modelName: modelName,
      webSearchEnabled: webSearchEnabled,
    );

    final effectiveTools = useNativeSearch
        ? tools.where((t) => t.name != 'web_search').toList()
        : tools;

    final gkMessages = <gk.Message>[
      for (final m in messages)
        gk.Message(
          role: switch (m.role) {
            LlmRole.system => gk.Role.system,
            LlmRole.user => gk.Role.user,
            LlmRole.assistant => gk.Role.model,
          },
          content: <gk.Part>[gk.TextPart(text: m.content)],
        ),
    ];

    final cancelController = gk.CancellationController();
    final detachCancel = cancelToken?.addListener(() {
      cancelController.cancel('已取消生成');
    });

    final guardrailMw = AgentGuardrailMiddleware(
      budgetMw: budgetMw,
      maxOutputTokens: maxOut,
      ledger: ledger,
      runTrace: runTrace,
    );
    Future<gk.GenerateResult<dynamic>> invoke({
      required List<gk.Tool<dynamic, dynamic>> runTools,
      required bool enableNativeSearch,
    }) async {
      final gkModel = genkitProvider.createGenkitModel(
        modelOverride: modelName,
        citationCollector: collector,
        ledgerController: ledger,
        enableNativeWebSearch: enableNativeSearch,
        cancelToken: cancelToken,
        featureTag: feature.name,
        runId: runTrace.runId,
        stageLabel: stageLabel,
        onTraceEvent: runTrace.recordLlmTurn,
      );
      final stepMw = StepLedgerMiddleware(
        checkImageBudget: budgetMw.checkBudgets,
        ledger: ledger,
        onToolSkipRequested: onToolSkipRequested,
        runTrace: runTrace,
      );
      return gk.generate<dynamic, Map<String, dynamic>>(
        model: gkModel,
        system: systemPrompt,
        messages: gkMessages,
        tools: runTools.isEmpty ? null : runTools,
        maxTurns: runTools.isEmpty ? 1 : maxTurns,
        config: <String, dynamic>{
          'model': modelName,
          'maxOutputTokens': maxOut,
          'temperature': ?temperature,
          'runId': runTrace.runId,
          if (stageLabel != null && stageLabel.isNotEmpty)
            'stageLabel': stageLabel,
        },
        use: <gk_core.GenerateMiddleware>[
          budgetMw,
          if (runTools.isNotEmpty) guardrailMw,
          stepMw,
        ],
        cancel: cancelController.token,
        onChunk: onTextDelta == null
            ? null
            : (chunk) {
                if (cancelToken?.isCancelled == true) return;
                if (chunk.role == gk.Role.model && chunk.text.isNotEmpty) {
                  onTextDelta(chunk.text);
                }
              },
      );
    }

    void checkCancellation(gk.GenerateResult<dynamic> result) {
      if (cancelToken?.isCancelled == true ||
          result.cause is LlmCancelledException ||
          result.finishMessage?.contains('cancelled') == true) {
        throw const LlmCancelledException();
      }
    }

    AgentGuardrailStopReason? stopReason;
    var fellBack = false;
    gk.GenerateResult<dynamic> result;
    try {
      result = await invoke(
        runTools: effectiveTools,
        enableNativeSearch: useNativeSearch,
      );

      checkCancellation(result);
      if (result.finishReason == gk.FinishReason.failed &&
          effectiveTools.isNotEmpty &&
          result.cause != null &&
          OpenAiCompatibleProvider.isToolsUnsupportedError(result.cause!)) {
        fellBack = true;
        final fallbackStep = ledger.startStep(
          phase: AiRunPhase.preparing,
          title: '当前模型不支持工具调用，已切换为标准上下文生成',
        );
        ledger.updateStep(fallbackStep, status: AiStepStatus.skipped);
        result = await invoke(
          runTools: const <gk.Tool<dynamic, dynamic>>[],
          enableNativeSearch: useNativeSearch,
        );
        checkCancellation(result);
      }
      if (result.finishReason == gk.FinishReason.aborted &&
          result.text.trim().isEmpty) {
        stopReason =
            guardrailMw.stopReason ?? AgentGuardrailStopReason.safetyMaxTurns;
        final (title, defaultLabel) = switch (stopReason) {
          AgentGuardrailStopReason.contextWatermark => (
            '上下文接近上限，正在汇总最终回答',
            '上下文上限收尾汇总',
          ),
          AgentGuardrailStopReason.doomLoop => ('检测到重复查阅，正在汇总最终回答', '防循环收尾汇总'),
          AgentGuardrailStopReason.safetyMaxTurns => (
            '达到查阅步数上限，正在汇总最终回答',
            '上限收尾汇总',
          ),
        };
        final synthesisLabel = stageLabel ?? defaultLabel;
        final synthStep = ledger.startStep(
          phase: AiRunPhase.streaming,
          title: title,
        );
        final finalModel = genkitProvider.createGenkitModel(
          modelOverride: modelName,
          citationCollector: collector,
          enableNativeWebSearch: false,
          cancelToken: cancelToken,
          featureTag: feature.name,
          runId: runTrace.runId,
          stageLabel: synthesisLabel,
          onTraceEvent: runTrace.recordLlmTurn,
        );
        var synthPromptText = maxTurnsSynthesisPrompt?.trim() ?? '';
        if (synthPromptText.isEmpty) {
          synthPromptText = await prompts.resolveInstruction(
            AiPromptKey.agentMaxTurnsSynthesis,
          );
          if (synthPromptText.isEmpty) {
            synthPromptText = '请不再调用工具，立即基于已收集的所有证据给出完整中文回答。';
          }
        }
        checkCancellation(result);
        final synthRes = await gk.generate<dynamic, Map<String, dynamic>>(
          model: finalModel,
          // The aborted history already includes the original system prompt.
          messages: <gk.Message>[
            ...result.messages,
            gk.Message(
              role: gk.Role.user,
              content: <gk.Part>[gk.TextPart(text: synthPromptText)],
            ),
          ],
          maxTurns: 1,
          config: <String, dynamic>{
            'model': modelName,
            'maxOutputTokens': maxOut,
            'temperature': ?temperature,
            'runId': runTrace.runId,
            'stageLabel': synthesisLabel,
          },
          use: <gk_core.GenerateMiddleware>[budgetMw],
          cancel: cancelController.token,
          onChunk: onTextDelta == null
              ? null
              : (chunk) {
                  if (cancelToken?.isCancelled == true) return;
                  if (chunk.role == gk.Role.model && chunk.text.isNotEmpty) {
                    onTextDelta(chunk.text);
                  }
                },
        );
        checkCancellation(synthRes);
        ledger.updateStep(
          synthStep,
          // Streaming previews may temporarily replace the active title.
          title: title,
          status: synthRes.finishReason == gk.FinishReason.stop
              ? AiStepStatus.done
              : AiStepStatus.failed,
        );
        result = synthRes;
      }
    } catch (e) {
      if (e is LlmCancelledException) {
        ledger.setPhase(AiRunPhase.cancelled, headline: '已取消生成');
      }
      if (ownsRunTrace) {
        runTrace.finish(
          status: e is LlmCancelledException ? 'cancelled' : 'error',
          error: e,
        );
      }
      rethrow;
    } finally {
      detachCancel?.call();
      await budgetMw.flushToLedger();
    }

    if (result.finishReason == gk.FinishReason.failed) {
      ledger.setPhase(AiRunPhase.failed, headline: '生成失败');
      final cause = result.cause;
      final err = cause is LlmException
          ? cause
          : LlmOtherException(
              result.error?.message ?? cause?.toString() ?? '生成失败，请重试',
            );
      if (ownsRunTrace) runTrace.finish(status: 'error', error: err);
      throw err;
    }

    final rawFinish = result.custom?['rawFinishReason'] as String?;
    if (result.finishReason == gk.FinishReason.length ||
        rawFinish == 'length') {
      ledger.setPhase(AiRunPhase.failed, headline: '输出达到上限');
      final err = LlmOutputLimitException(
        maxOut,
        partialSummary: responseFormat == null ? result.text.trim() : '',
      );
      if (ownsRunTrace) {
        runTrace.finish(
          status: 'error',
          finalOutputPreview: result.text.trim(),
          error: err,
        );
      }
      throw err;
    }

    final text = result.text.trim();
    if (text.isEmpty) {
      ledger.setPhase(AiRunPhase.failed, headline: '模型返回空正文');
      const err = LlmOtherException('模型返回空正文，请重试');
      if (ownsRunTrace) runTrace.finish(status: 'error', error: err);
      throw err;
    }

    ledger.complete();
    if (ownsRunTrace) {
      runTrace.finish(status: 'completed', finalOutputPreview: text);
    }
    return AgentRunResult(
      text: text,
      usage: budgetMw.accumulatedUsage,
      citations: collector.sources,
      ledger: ledger.snapshot,
      fellBackWithoutTools: fellBack,
      guardrailStopReason: stopReason,
      runId: runTrace.runId,
    );
  }

  Future<AgentRunResult> _runPlainProvider({
    required String siteId,
    required AiFeature feature,
    required String systemPrompt,
    required List<LlmMessage> messages,
    required int maxOut,
    required double? temperature,
    required double calibration,
    LlmResponseFormat? responseFormat,
    required AiCitationCollector collector,
    required AiStepLedgerController ledger,
    required LlmCancelToken? cancelToken,
    required void Function(String delta)? onTextDelta,
    String? runId,
  }) async {
    final fullMessages = <LlmMessage>[
      LlmMessage.system(systemPrompt),
      ...messages,
    ];
    final estimator = TokenEstimator(calibrationFactor: calibration);
    final estimate = estimator.estimateMessages(fullMessages);
    final stepId = ledger.startStep(
      phase: AiRunPhase.streaming,
      title: '正在撰写回答',
    );
    final buffer = StringBuffer();
    LlmUsage? usage;
    String? finishReason;
    try {
      await for (final chunk in provider.stream(
        fullMessages,
        opts: LlmOptions(
          model: modelName,
          maxTokens: maxOut,
          responseFormat: responseFormat,
          temperature: temperature,
        ),
        cancelToken: cancelToken,
      )) {
        if (cancelToken?.isCancelled == true) {
          throw const LlmCancelledException();
        }
        if (chunk.text.isNotEmpty) {
          buffer.write(chunk.text);
          onTextDelta?.call(chunk.text);
        }
        usage = chunk.usage ?? usage;
        finishReason = chunk.finishReason ?? finishReason;
      }
    } finally {
      final finalUsage =
          usage ??
          LlmUsage(
            promptTokens: estimate,
            completionTokens: estimator.estimateText(buffer.toString()),
          );
      await usageLedger.record(
        UsageRecord(
          timestamp: clock().toUtc(),
          siteId: siteId,
          provider: provider.id,
          model: modelName,
          feature: feature,
          estimatedPromptTokens: estimate,
          promptTokens: finalUsage.promptTokens,
          completionTokens: finalUsage.completionTokens,
          cachedTokens: finalUsage.cachedTokens,
          estimatedCost: budget.estimateCost(finalUsage),
        ),
      );
      usage = finalUsage;
    }
    if (finishReason == 'length') {
      ledger.updateStep(stepId, status: AiStepStatus.failed);
      ledger.setPhase(AiRunPhase.failed, headline: '输出达到上限');
      throw LlmOutputLimitException(
        maxOut,
        partialSummary: responseFormat == null ? buffer.toString().trim() : '',
      );
    }
    final text = buffer.toString().trim();
    if (text.isEmpty) {
      ledger.updateStep(stepId, status: AiStepStatus.failed);
      throw const LlmOtherException('模型返回空正文，请重试');
    }
    ledger.updateStep(stepId, status: AiStepStatus.done);
    ledger.complete();
    return AgentRunResult(
      text: text,
      usage: usage,
      citations: collector.sources,
      ledger: ledger.snapshot,
      runId: runId,
    );
  }
}
