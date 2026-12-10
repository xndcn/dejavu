import 'dart:async';

import 'package:genkit/genkit.dart'
    as gk_core
    show ActionFnArg, GenerateMiddleware, GenerateTurnState;
import 'package:genkit/lite.dart' as gk;

import 'citations.dart';
import 'llm_provider.dart';
import 'llm_trace.dart';
import 'openai_compatible_provider.dart';
import 'prompt_registry.dart';
import 'step_ledger.dart';
import 'stores.dart';
import 'token_estimator.dart';
import 'web_search_policy.dart';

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
  });

  final UsageLedger usageLedger;
  final AiBudgetConfig budget;
  final String providerId;
  final String modelName;
  final AiFeature feature;
  final String siteId;
  final DateTime Function() clock;
  final double calibrationFactor;

  LlmUsage _accumulated = const LlmUsage(promptTokens: 0, completionTokens: 0);
  int _estimatedPromptTotal = 0;
  int _turns = 0;
  bool _recorded = false;

  LlmUsage get accumulatedUsage => _accumulated;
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
    await checkBudgets();
    _turns++;
    final estimator = TokenEstimator(calibrationFactor: calibrationFactor);
    final estPrompt = _estimateRequestPrompt(request, estimator);
    _estimatedPromptTotal += estPrompt;

    final taggedConfig = <String, dynamic>{
      ...?request.config,
      'turnIndex': _turns,
    };
    final nextReq = gk.ModelRequest(
      messages: request.messages,
      config: taggedConfig,
      tools: request.tools,
      toolChoice: request.toolChoice,
      output: request.output,
      docs: request.docs,
    );

    final response = await next(nextReq, ctx);
    final u = response.usage;
    final turnUsage =
        u != null && ((u.inputTokens ?? 0) > 0 || (u.outputTokens ?? 0) > 0)
        ? LlmUsage(
            promptTokens: u.inputTokens ?? estPrompt,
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

  int _estimateRequestPrompt(
    gk.ModelRequest request,
    TokenEstimator estimator,
  ) {
    final buf = StringBuffer();
    for (final m in request.messages) {
      buf.write(m.text);
      for (final p in m.content) {
        if (p.isToolResponse && p.toolResponse?.output != null) {
          buf.write(p.toolResponse!.output.toString());
        }
      }
    }
    return estimator.estimateText(buf.toString());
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
    this.runTrace,
  });

  final AiStepLedgerController ledger;
  final ToolStepPresenter? presentStart;
  final ToolStepResultPresenter? presentDone;
  final bool Function(String toolName)? onToolSkipRequested;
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
      final result = await next(request, ctx);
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
    'get_board_delta' => (
      runningTitle: '正在获取版块增量动态',
      runningDetail: '比对新帖、飙升速率与已读追更',
      canSkip: false,
    ),
    'search_forum_remote' => (
      runningTitle: '正在全站远端检索「${map['query'] ?? ''}」',
      runningDetail: 'search.php 远端检索并合并本地缓存',
      canSkip: true,
    ),
    'read_thread_delta' => (
      runningTitle: '正在读取帖子 #${map['thread_id'] ?? ''} 新增回复',
      runningDetail: '定位上次读后新增楼层',
      canSkip: true,
    ),
    'search_local_memory' => (
      runningTitle: '正在检索本地历史记忆「${map['query'] ?? ''}」',
      runningDetail: '纯本地检索摘要、档案与足迹',
      canSkip: false,
    ),
    'get_author_threads' => (
      runningTitle: '正在查阅作者 #${map['user_id'] ?? ''} 历史发帖',
      runningDetail: '核验历史发帖与交易信誉',
      canSkip: true,
    ),
    'peek_thread' => (
      runningTitle: '正在预窥关联帖子 #${map['thread_id'] ?? ''}',
      runningDetail: '优先读取本地缓存',
      canSkip: true,
    ),
    'read_thread_floors' => (
      runningTitle: '正在翻阅第 ${map['page'] ?? 1} 页楼层',
      runningDetail: map['author_only'] == true
          ? '仅看楼主模式'
          : '读取 Content IR 压缩正文',
      canSkip: false,
    ),
    'search_thread_floors' => (
      runningTitle: '正在本帖缓存中检索「${map['query'] ?? ''}」',
      runningDetail: '本地零网络定位相关楼层',
      canSkip: false,
    ),
    'get_thread_links' => (
      runningTitle: '正在提取本帖外链与视频清单',
      runningDetail: '扫描 Content IR 链接节点',
      canSkip: false,
    ),
    'list_board_threads' => (
      runningTitle: '正在浏览版块近期帖子目录',
      runningDetail: '按时间窗与排序整理候选',
      canSkip: false,
    ),
    'search_forum_cache' => (
      runningTitle: '正在检索本地历史帖「${map['query'] ?? ''}」',
      runningDetail: map['sold_only'] == true ? '仅匹配已出成交帖' : '纯本地 Drift 缓存检索',
      canSkip: false,
    ),
    'get_reading_footprint' => (
      runningTitle: '正在读取 ${map['date'] ?? ''} 阅读足迹',
      runningDetail: '核对停留时长与追更增量',
      canSkip: false,
    ),
    'get_user_activity_stats' => (
      runningTitle: '正在统计本地行为基线',
      runningDetail: 'UID ${map['user_id'] ?? ''} · 纯本地零网络统计',
      canSkip: false,
    ),
    'get_user_cached_posts' => (
      runningTitle:
          '正在抽样跨帖发言（${map['sort'] ?? 'diverse'} · ${map['role'] ?? 'all'}）',
      runningDetail: 'UID ${map['user_id'] ?? ''} · 读取本地缓存原文',
      canSkip: false,
    ),
    'search_user_cached_posts' => (
      runningTitle: '正在检索该用户发言「${map['query'] ?? ''}」',
      runningDetail: '跨帖双重印证关键词',
      canSkip: false,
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
    this.runId,
  }) : citations = List<AiCitationSource>.unmodifiable(citations);

  final String text;
  final LlmUsage usage;
  final List<AiCitationSource> citations;
  final AiStepLedgerSnapshot ledger;
  final bool fellBackWithoutTools;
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
    int maxTurns = 5,
    int? outputLimit,
    double? temperature,
    bool webSearchEnabled = false,
    AiCitationCollector? citationCollector,
    AiStepLedgerController? ledgerController,
    LlmCancelToken? cancelToken,
    bool Function(String toolName)? onToolSkipRequested,
    void Function(String delta)? onTextDelta,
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
        use: <gk_core.GenerateMiddleware>[budgetMw, stepMw],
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

    var fellBack = false;
    gk.GenerateResult<dynamic> result;
    try {
      result = await invoke(
        runTools: effectiveTools,
        enableNativeSearch: useNativeSearch,
      );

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
      }
      if (cancelToken?.isCancelled == true ||
          result.cause is LlmCancelledException ||
          result.finishReason == gk.FinishReason.aborted) {
        if (cancelToken?.isCancelled == true ||
            result.cause is LlmCancelledException ||
            result.finishMessage?.contains('cancelled') == true) {
          ledger.setPhase(AiRunPhase.cancelled, headline: '已取消生成');
          if (ownsRunTrace) runTrace.finish(status: 'cancelled');
          throw const LlmCancelledException();
        }
        // Reached maxTurns without producing final text: do one final no-tool synthesis turn.
        if (result.text.trim().isEmpty) {
          final synthStep = ledger.startStep(
            phase: AiRunPhase.streaming,
            title: '达到查阅步数上限，正在汇总最终回答',
          );
          final finalModel = genkitProvider.createGenkitModel(
            modelOverride: modelName,
            citationCollector: collector,
            enableNativeWebSearch: false,
            cancelToken: cancelToken,
            featureTag: feature.name,
            runId: runTrace.runId,
            stageLabel: stageLabel ?? '上限收尾汇总',
            onTraceEvent: runTrace.recordLlmTurn,
          );
          final synthesisInstruction = await prompts.resolveInstruction(
            AiPromptKey.agentMaxTurnsSynthesis,
          );
          final synthRes = await gk.generate<dynamic, Map<String, dynamic>>(
            model: finalModel,
            messages: <gk.Message>[
              ...result.messages,
              gk.Message(
                role: gk.Role.user,
                content: <gk.Part>[
                  gk.TextPart(
                    text: synthesisInstruction.isNotEmpty
                        ? synthesisInstruction
                        : '请不再调用工具，立即基于已收集的所有证据给出完整中文回答。',
                  ),
                ],
              ),
            ],
            maxTurns: 1,
            config: <String, dynamic>{
              'model': modelName,
              'maxOutputTokens': maxOut,
              'temperature': ?temperature,
              'runId': runTrace.runId,
              'stageLabel': stageLabel ?? '上限收尾汇总',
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
          ledger.updateStep(synthStep, status: AiStepStatus.done);
          result = synthRes;
        }
      }
    } catch (e) {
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
        partialSummary: result.text.trim(),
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
        partialSummary: buffer.toString().trim(),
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
