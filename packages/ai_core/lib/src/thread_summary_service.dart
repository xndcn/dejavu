import 'package:forum_core/forum_core.dart';

import 'agent_tools.dart';
import 'image_reading_service.dart';
import 'citations.dart';
import 'editorial_request.dart';
import 'followup_stream_filter.dart';
import 'genkit_agent.dart';
import 'llm_provider.dart';
import 'llm_trace.dart';
import 'openai_compatible_provider.dart';
import 'post_compressor.dart';
import 'progress.dart';
import 'prompt_registry.dart';
import 'step_ledger.dart';
import 'stores.dart';
import 'token_estimator.dart';
import 'vfs/forum_vfs.dart';
import 'vfs/vfs_toolset.dart';
import 'web_search_policy.dart';
import 'web_tools.dart';

typedef SummaryDryRunPreview = ({
  List<LlmMessage> messages,
  String compressedText,
  int estimatedPromptTokens,
  int availableInputBudget,
  bool willChunk,
  int postCount,
});

enum SummaryNotice { usageEstimated, suggestSmallerContext, largeInputWarning }

final class ThreadSummaryResult {
  ThreadSummaryResult({
    required this.summary,
    required this.usage,
    required this.fromCache,
    Set<SummaryNotice> notices = const <SummaryNotice>{},
  }) : notices = Set<SummaryNotice>.unmodifiable(notices);

  final StoredSummary summary;
  final LlmUsage usage;
  final bool fromCache;
  final Set<SummaryNotice> notices;
}

/// Orchestrates single-pass, chunked hierarchical Map-Reduce, and incremental
/// thread summaries with budget enforcement and persistent `[n]` floor maps.
class ThreadSummaryService {
  ThreadSummaryService({
    required this.provider,
    this.imageService,
    required this.summaryStore,
    required this.usageLedger,
    required this.model,
    this.prompts = const PromptRegistry(),
    this.budget = const AiBudgetConfig(),
    this.webSearchConfig = const AiWebSearchConfig(),
    this.agentForum,
    this.webSearchEngine,
    this.urlFetcher,
    DateTime Function()? clock,
  }) : _clock = clock ?? _defaultClock;

  static const int currentPromptVersion = 2;
  static const int maxMergeDepth = 32;
  static DateTime _defaultClock() => DateTime.now().toUtc();

  final PromptRegistry prompts;
  final ImageReadingService? imageService;
  final LlmProvider provider;
  final SummaryStore summaryStore;
  final UsageLedger usageLedger;
  final String model;
  final AiBudgetConfig budget;
  final AiWebSearchConfig webSearchConfig;
  final AgentForumContext? agentForum;
  final ClientWebSearchEngine? webSearchEngine;
  final ExternalUrlFetcher? urlFetcher;
  final DateTime Function() _clock;

  static Future<SummaryDryRunPreview> previewSummaryPrompt({
    required String threadTitle,
    required List<Post> posts,
    required SummaryMode mode,
    int contextWindow = 128000,
    int maxOutputTokens = AiBudgetConfig.defaultMaxOutputTokens,
    double calibrationFactor = 1.0,
    PromptRegistry prompts = const PromptRegistry(),
    String boardName = '',
  }) async {
    final prompt = await prompts.resolveMode(
      mode,
      variables: {'board_name': boardName},
    );
    final compressed = PostCompressor.compress(posts).joinUnits();
    final messages = _buildSingleMessages(
      title: threadTitle,
      body: compressed,
      system: prompt.text,
    );
    final estimate = TokenEstimator(
      calibrationFactor: calibrationFactor,
    ).estimateMessages(messages);
    final available = TokenEstimator.availableInputBudget(
      contextWindow: contextWindow,
      maxOutputTokens: maxOutputTokens,
    );
    return (
      messages: List<LlmMessage>.unmodifiable(messages),
      compressedText: compressed,
      estimatedPromptTokens: estimate,
      availableInputBudget: available,
      willChunk: estimate > available,
      postCount: posts.length,
    );
  }

  Future<StoredSummary?> loadCached(
    String siteId,
    String threadId, {
    SummaryMode? mode,
  }) => summaryStore.load(siteId, threadId, mode: mode);

  static bool matchesArchive(
    StoredSummary summary, {
    required SummaryMode mode,
    required String model,
    required String promptHash,
  }) =>
      summary.model == model &&
      summary.promptVersion == currentPromptVersion &&
      summary.mode == mode &&
      summary.promptHash == promptHash &&
      summary.postIdsBySequence.isNotEmpty;

  Future<ThreadSummaryResult> summarize({
    required String siteId,
    required String threadId,
    required String threadTitle,
    required List<Post> posts,
    SummaryMode mode = SummaryMode.standard,
    bool forceRegenerate = false,
    StoredSummary? requiredBase,
    void Function(String delta)? onTextDelta,
    void Function(String stage)? onStageChange,
    ProgressCallback? onProgress,
    StepLedgerCallback? onStepLedger,
    bool Function(String toolName)? onToolSkipRequested,
    bool webSearchEnabled = false,
    String boardName = '',
    LlmCancelToken? cancelToken,
  }) async {
    if (posts.isEmpty) {
      throw ArgumentError.value(posts, 'posts', 'must not be empty');
    }

    final prompt = await prompts.resolveMode(
      mode,
      variables: {'board_name': boardName},
    );
    final existing = await summaryStore.load(siteId, threadId, mode: mode);
    final highestSortKey = posts.last.sortKey;

    final compatible =
        !forceRegenerate &&
        existing != null &&
        matchesArchive(
          existing,
          mode: mode,
          model: model,
          promptHash: prompt.promptHash,
        );
    // An incremental fetch cannot be treated as a complete thread if the
    // archive or prompt changed while its remaining pages were loading.
    if (requiredBase != null &&
        (!compatible ||
            existing.coveredUntilSortKey != requiredBase.coveredUntilSortKey ||
            existing.coveredPostCount != requiredBase.coveredPostCount ||
            existing.createdAt != requiredBase.createdAt)) {
      throw StateError('摘要或提示词已变化，请重新加载帖子后再试');
    }
    if (compatible && highestSortKey <= existing.coveredUntilSortKey) {
      return ThreadSummaryResult(
        summary: existing,
        usage: const LlmUsage(promptTokens: 0, completionTokens: 0),
        fromCache: true,
      );
    }
    final canIncremental =
        compatible && highestSortKey > existing.coveredUntilSortKey;

    final calibration = await usageLedger.calibrationFactor(provider.id, model);
    final estimator = TokenEstimator(calibrationFactor: calibration);
    final inputBudget = TokenEstimator.availableInputBudget(
      contextWindow: budget.contextWindow,
      maxOutputTokens: budget.maxOutputTokens,
    );

    final notices = <SummaryNotice>{};
    var aggregatedUsage = const LlmUsage(promptTokens: 0, completionTokens: 0);

    final labels =
        await imageService?.forPosts(siteId, posts) ??
        const <String, StoredImageReading>{};
    final CompressedThread compressed;
    final String? previousSummaryMd;
    final int coveredPostCount;

    if (canIncremental) {
      final newPosts = posts
          .where((p) => p.sortKey > existing.coveredUntilSortKey)
          .toList();
      final existingSeqByPostId = <String, int>{
        for (final entry in existing.postIdsBySequence.entries)
          entry.value: entry.key,
      };
      compressed = PostCompressor.compress(
        newPosts,
        imageReadingsByKey: labels,
        startingSequence: existing.coveredPostCount + 1,
        existingSeqByPostId: existingSeqByPostId,
      );
      previousSummaryMd = existing.summaryMd;
      coveredPostCount = existing.coveredPostCount + newPosts.length;
    } else {
      compressed = PostCompressor.compress(posts, imageReadingsByKey: labels);
      previousSummaryMd = null;
      coveredPostCount = posts.length;
    }

    final incrementalInstruction = previousSummaryMd != null
        ? await prompts.resolveInstruction(
            AiPromptKey.summaryIncrementalInstruction,
            variables: <String, String>{
              'title': threadTitle,
              'previous_count': '${existing?.coveredPostCount ?? 0}',
            },
          )
        : null;
    final singleMessages = _buildSingleMessages(
      title: threadTitle,
      body: compressed.joinUnits(),
      system: prompt.text,
      previousSummary: previousSummaryMd,
      previousCount: existing?.coveredPostCount ?? 0,
      incrementalInstruction: incrementalInstruction,
    );
    final estimatedSingle = estimator.estimateMessages(singleMessages);
    if (estimatedSingle > 20000) {
      notices.add(SummaryNotice.largeInputWarning);
    }

    late final String rawFinalOutput;
    List<AiCitationSource> collectedCitations = const <AiCitationSource>[];
    String auditSummary = '';
    List<AiStepEntry> ledgerSteps = const <AiStepEntry>[];
    int ledgerElapsedMs = 0;
    final effortLabel =
        provider is OpenAiCompatibleProvider &&
            (provider as OpenAiCompatibleProvider).reasoningEffort !=
                LlmReasoningEffort.auto
        ? (provider as OpenAiCompatibleProvider).reasoningEffort.shortLabel
        : null;
    final ledgerController = AiStepLedgerController(
      onSnapshot: onStepLedger,
      effortLabel: effortLabel,
    );
    final genkitProvider = provider is GenkitCapableProvider
        ? provider as GenkitCapableProvider
        : null;
    final runTrace = AiRunTraceController(
      observer: genkitProvider?.traceObserver,
      runId: generateAiRunId(prefix: AiFeature.threadSummary.name),
      feature: AiFeature.threadSummary.name,
      title: '单帖总结 #$threadId',
      model: model,
      scrub: provider is OpenAiCompatibleProvider
          ? (provider as OpenAiCompatibleProvider).redactSecrets
          : null,
    );
    var followupFilter = FollowupStreamFilter();
    void emitFilteredDelta(String delta) {
      final clean = followupFilter.add(delta);
      if (clean.isNotEmpty) onTextDelta?.call(clean);
    }

    final hasLinks = extractThreadLinks(posts).isNotEmpty;
    final hasImages =
        imageService != null &&
        posts.any((p) => p.content.collectImages().isNotEmpty);
    final useSummaryTools =
        genkitProvider != null &&
        agentForum != null &&
        (hasImages ||
            webSearchEnabled ||
            mode == SummaryMode.trade ||
            (posts.length >= 25 && hasLinks));

    // Oversized threads keep the existing map/reduce budget. Only the
    // final editor sees the toolset, so quotas apply to the entire summary.
    Future<({String text, LlmUsage usage})> runEditor(
      List<LlmMessage> messages,
    ) async {
      final collector = AiCitationCollector();
      final token = cancelToken ?? LlmCancelToken();
      final useNativeSearch = genkitProvider!.supportsNativeWebSearchFor(
        config: webSearchConfig,
        modelName: model,
        webSearchEnabled: webSearchEnabled,
      );
      final toolOverrides = await prompts.loadOverrideMap();
      final vfsToolset = DejavuVfsToolset(
        imageService: imageService,
        forum: agentForum!,
        citations: collector,
        cancelToken: token,
        focus: ForumVfsFocus(
          taskTitle: '单帖总结 #$threadId',
          currentThreadId: threadId,
        ),
        webSearchConfig: webSearchConfig,
        webSearchEngine: webSearchEngine,
        urlFetcher: urlFetcher,
        prompts: prompts,
        promptOverrides: toolOverrides,
        clock: _clock,
      );
      if (imageService != null) {
        await vfsToolset.vfs.indexImages(
          threadId,
          posts,
          sequences: compressed.postIdsBySequence,
        );
      }
      final tools = vfsToolset.buildTools(
        webEnabled: webSearchEnabled,
        remoteForumEnabled: false,
      );
      onProgress?.call(
        AiStageProgress(
          stepIndex: 2,
          totalSteps: 2,
          fraction: estimatedSingle > inputBudget ? .9 : .5,
          title: '正在生成总结',
          detail: '按需核验图文证据',
        ),
      );
      onStageChange?.call(canIncremental ? '正在增量更新总结…' : '正在生成总结…');
      final agentSystemPrompt = await resolveAgentToolSystemPrompt(
        prompts: prompts,
        basePrompt: messages.first.content,
        webSearchEnabled: webSearchEnabled,
        useNativeWebSearch: useNativeSearch,
        isThreadScope: true,
        vfsGuideManifest: vfsToolset.vfs.renderVfsGuide(),
      );
      final agentResult =
          await GenkitAgentRunner(
            provider: provider,
            usageLedger: usageLedger,
            modelName: model,
            budget: budget,
            clock: _clock,
            webSearchConfig: webSearchConfig,
            prompts: prompts,
          ).run(
            siteId: siteId,
            feature: AiFeature.threadSummary,
            systemPrompt: agentSystemPrompt,
            messages: messages.skip(1).toList(),
            tools: tools,
            webSearchEnabled: webSearchEnabled,
            citationCollector: collector,
            ledgerController: ledgerController,
            cancelToken: token,
            onToolSkipRequested: onToolSkipRequested,
            onTextDelta: emitFilteredDelta,
            runTraceController: runTrace,
            runTitle: '单帖总结 #$threadId',
          );
      collectedCitations = agentResult.citations;
      return (text: agentResult.text, usage: agentResult.usage);
    }

    try {
      if (useSummaryTools && estimatedSingle <= inputBudget) {
        final agentResult = await runEditor(singleMessages);
        aggregatedUsage = aggregatedUsage + agentResult.usage;
        rawFinalOutput = agentResult.text;
        auditSummary = ledgerController.snapshot.buildReceiptSummary();
        ledgerSteps = ledgerController.snapshot.steps;
        ledgerElapsedMs = ledgerController.snapshot.elapsedMs;
      } else if (estimatedSingle <= inputBudget) {
        final stepId = ledgerController.startStep(
          phase: AiRunPhase.streaming,
          title: canIncremental ? '正在增量更新总结' : '正在撰写单帖总结',
          detail: '单次高速流式总结 (${posts.length} 楼)',
        );
        try {
          onProgress?.call(
            const AiStageProgress(
              stepIndex: 2,
              totalSteps: 2,
              fraction: .5,
              title: '正在生成总结',
              detail: '正在处理第 1/1 段',
            ),
          );
          onStageChange?.call(canIncremental ? '正在增量更新总结…' : '正在生成总结…');
          final res = await _runStreamed(
            singleMessages,
            estimatedPrompt: estimatedSingle,
            onDelta: emitFilteredDelta,
            cancelToken: cancelToken,
            notices: notices,
            runTrace: runTrace,
            stageLabel: canIncremental ? '增量单次流式总结' : '单次流式总结',
          );
          aggregatedUsage = aggregatedUsage + res.usage;
          rawFinalOutput = res.text;
          ledgerController.updateStep(stepId, status: AiStepStatus.done);
          ledgerController.complete();
          auditSummary = ledgerController.snapshot.buildReceiptSummary();
          ledgerSteps = ledgerController.snapshot.steps;
          ledgerElapsedMs = ledgerController.snapshot.elapsedMs;
          runTrace.recordStage(
            name: canIncremental ? '增量单次流式总结' : '单次流式总结',
            durationMs: ledgerElapsedMs,
            status: 'ok',
            summary: '${posts.length} 楼 · ${res.usage.totalTokens} tok',
          );
        } on LlmContextOverflow {
          notices.add(SummaryNotice.suggestSmallerContext);
          followupFilter = FollowupStreamFilter();
          ledgerController.updateStep(
            stepId,
            status: AiStepStatus.skipped,
            detail: '超出单次上下文，自动切换分段归纳',
          );
          final chunked = await _runChunked(
            title: threadTitle,
            units: compressed.units,
            system: prompt.text,
            previousSummary: previousSummaryMd,
            estimator: estimator,
            inputBudget: (inputBudget * 0.75).floor(),
            onDelta: emitFilteredDelta,
            onStageChange: onStageChange,
            onProgress: onProgress,
            ledgerController: ledgerController,
            cancelToken: cancelToken,
            notices: notices,
            runTrace: runTrace,
          );
          ledgerController.complete();
          aggregatedUsage = aggregatedUsage + chunked.usage;
          rawFinalOutput = chunked.text;
          auditSummary = ledgerController.snapshot.buildReceiptSummary();
          ledgerSteps = ledgerController.snapshot.steps;
          ledgerElapsedMs = ledgerController.snapshot.elapsedMs;
          runTrace.recordStage(
            name: '超长帖分段归纳与合并',
            durationMs: ledgerElapsedMs,
            status: 'ok',
            summary: '${posts.length} 楼 · ${chunked.usage.totalTokens} tok',
          );
        }
      } else {
        final chunked = await _runChunked(
          title: threadTitle,
          units: compressed.units,
          system: prompt.text,
          previousSummary: previousSummaryMd,
          estimator: estimator,
          inputBudget: inputBudget,
          finalEditor: hasImages && useSummaryTools ? runEditor : null,
          onDelta: emitFilteredDelta,
          onStageChange: onStageChange,
          onProgress: onProgress,
          ledgerController: ledgerController,
          cancelToken: cancelToken,
          notices: notices,
          runTrace: runTrace,
        );
        ledgerController.complete();
        aggregatedUsage = aggregatedUsage + chunked.usage;
        rawFinalOutput = chunked.text;
        auditSummary = ledgerController.snapshot.buildReceiptSummary();
        ledgerSteps = ledgerController.snapshot.steps;
        ledgerElapsedMs = ledgerController.snapshot.elapsedMs;
        runTrace.recordStage(
          name: '超长帖分段归纳与合并',
          durationMs: ledgerElapsedMs,
          status: 'ok',
          summary: '${posts.length} 楼 · ${chunked.usage.totalTokens} tok',
        );
      }
      runTrace.finish(status: 'completed', finalOutputPreview: rawFinalOutput);
    } catch (e) {
      runTrace.finish(
        status: e is LlmCancelledException ? 'cancelled' : 'error',
        error: e,
      );
      rethrow;
    }

    followupFilter.finish();
    final parsedFinal = parseAnswerAndFollowups(rawFinalOutput);
    final finalMarkdown = parsedFinal.answer;
    if (finalMarkdown.isEmpty) throw const LlmOtherException('模型返回空正文，请重试');
    final stored = StoredSummary(
      siteId: siteId,
      threadId: threadId,
      coveredUntilSortKey: highestSortKey,
      coveredPostCount: coveredPostCount,
      summaryMd: finalMarkdown,
      postIdsBySequence: compressed.postIdsBySequence,
      citations: collectedCitations,
      suggestedFollowups: parsedFinal.followups,
      auditSummary: auditSummary,
      steps: ledgerSteps,
      elapsedMs: ledgerElapsedMs,
      mode: mode,
      model: model,
      promptVersion: currentPromptVersion,
      promptHash: prompt.promptHash,
      createdAt: _clock(),
    );
    cancelToken?.check();
    await summaryStore.save(stored);
    onProgress?.call(
      const AiStageProgress(
        stepIndex: 2,
        totalSteps: 2,
        fraction: 1,
        title: '总结已保存',
        detail: '已完成 1/1 份总结',
      ),
    );

    return ThreadSummaryResult(
      summary: stored,
      usage: aggregatedUsage,
      fromCache: false,
      notices: notices,
    );
  }

  Future<({String text, LlmUsage usage})> _runChunked({
    required String title,
    required List<CompressedPostUnit> units,
    Future<({String text, LlmUsage usage})> Function(List<LlmMessage>)?
    finalEditor,
    required String system,
    required String? previousSummary,
    required TokenEstimator estimator,
    required int inputBudget,
    required void Function(String delta)? onDelta,
    required void Function(String stage)? onStageChange,
    required ProgressCallback? onProgress,
    AiStepLedgerController? ledgerController,
    required LlmCancelToken? cancelToken,
    required Set<SummaryNotice> notices,
    AiRunTraceController? runTrace,
  }) async {
    final chunks = _partitionUnits(
      title: title,
      units: units,
      estimator: estimator,
      inputBudget: inputBudget,
      system: system,
    );

    var totalUsage = const LlmUsage(promptTokens: 0, completionTokens: 0);
    final partials = <String>[];
    if (previousSummary != null && previousSummary.isNotEmpty) {
      partials.add('【已有前期总结】\n$previousSummary');
    }

    for (var i = 0; i < chunks.length; i++) {
      final chunkWatch = Stopwatch()..start();
      final chunkStepId = ledgerController?.startStep(
        phase: AiRunPhase.tooling,
        title: '正在分段归纳（第 ${i + 1}/${chunks.length} 段）',
        detail: '共 ${units.length} 楼 · 拆分为 ${chunks.length} 段',
      );
      onProgress?.call(
        AiStageProgress(
          stepIndex: 2,
          totalSteps: 2,
          fraction: .5 + .4 * i / chunks.length,
          title: '分段分析',
          detail: '正在分析第 ${i + 1}/${chunks.length} 段',
        ),
      );
      onStageChange?.call('正在分析第 ${i + 1}/${chunks.length} 段…');
      final messages = _buildChunkMessages(
        title: title,
        chunkBody: chunks[i],
        chunkIndex: i + 1,
        chunkCount: chunks.length,
        system: system,
      );
      final est = estimator.estimateMessages(messages);
      final res = await _runStreamed(
        messages,
        estimatedPrompt: est,
        intermediate: true,
        onDelta: null,
        cancelToken: cancelToken,
        notices: notices,
        runTrace: runTrace,
        stageLabel: '分段分析 ${i + 1}/${chunks.length}',
      );
      chunkWatch.stop();
      if (chunkStepId != null) {
        ledgerController?.updateStep(
          chunkStepId,
          status: AiStepStatus.done,
          title: '已完成第 ${i + 1}/${chunks.length} 段归纳',
          detail: '${res.usage.completionTokens} tok',
          durationMs: chunkWatch.elapsedMilliseconds,
        );
      }
      totalUsage = totalUsage + res.usage;
      partials.add(res.text.trim());
    }

    final finalMergeHeader = await prompts.resolveInstruction(
      AiPromptKey.summaryChunkMergeInstruction,
      variables: <String, String>{'title': title, 'merge_stage': '合并最终总结'},
    );
    final midMergeHeader = await prompts.resolveInstruction(
      AiPromptKey.summaryChunkMergeInstruction,
      variables: <String, String>{'title': title, 'merge_stage': '压缩中间摘要'},
    );

    // Hierarchical merge up to maxMergeDepth.
    var level = partials;
    var depth = 0;
    while (level.length > 1) {
      depth++;
      onProgress?.call(
        AiStageProgress(
          stepIndex: 2,
          totalSteps: 2,
          fraction: .9,
          title: '合并分段摘要',
          detail: '第 $depth 层 · ${level.length} 段',
        ),
      );
      if (depth > maxMergeDepth) {
        throw const LlmOtherException('合并层级超过上限');
      }
      final combined = level.join('\n\n---\n\n');
      final finalMessages = _buildMergeMessages(
        title: title,
        partialsBody: combined,
        system: system,
        isFinal: true,
        mergeHeader: finalMergeHeader,
      );
      final est = estimator.estimateMessages(finalMessages);
      if (est <= inputBudget) {
        final mergeWatch = Stopwatch()..start();
        final mergeStepId = ledgerController?.startStep(
          phase: AiRunPhase.streaming,
          title: '正在合并最终总结',
          detail: '归并 ${level.length} 段中间摘要',
        );
        onStageChange?.call('正在合并最终总结…');
        final res = finalEditor != null
            ? await finalEditor(finalMessages)
            : await _runStreamed(
                finalMessages,
                estimatedPrompt: est,
                onDelta: onDelta,
                cancelToken: cancelToken,
                notices: notices,
                runTrace: runTrace,
                stageLabel: '合并最终总结',
              );
        mergeWatch.stop();
        if (mergeStepId != null) {
          ledgerController?.updateStep(
            mergeStepId,
            status: AiStepStatus.done,
            detail: '归并 ${level.length} 段摘要成稿',
            durationMs: mergeWatch.elapsedMilliseconds,
          );
        }
        totalUsage = totalUsage + res.usage;
        return (text: res.text, usage: totalUsage);
      }

      // Greedy intermediate grouping.
      final nextLevel = <String>[];
      var currentGroup = <String>[];
      for (final (index, part) in level.indexed) {
        final candidate = <String>[...currentGroup, part];
        final testMsg = _buildMergeMessages(
          title: title,
          partialsBody: candidate.join('\n\n---\n\n'),
          system: system,
          isFinal: false,
          mergeHeader: midMergeHeader,
        );
        if (currentGroup.isNotEmpty &&
            estimator.estimateMessages(testMsg) > inputBudget) {
          final midWatch = Stopwatch()..start();
          final midStepId = ledgerController?.startStep(
            phase: AiRunPhase.tooling,
            title: '正在压缩中间摘要（第 $depth 层）',
            detail: '已处理 $index/${level.length} 段',
          );
          onProgress?.call(
            AiStageProgress(
              stepIndex: 2,
              totalSteps: 2,
              fraction: .9,
              title: '压缩中间摘要',
              detail: '第 $depth 层 · 已处理 $index/${level.length} 段',
            ),
          );
          onStageChange?.call('正在压缩中间摘要（第 $depth 层）…');
          final groupMsg = _buildMergeMessages(
            title: title,
            partialsBody: currentGroup.join('\n\n---\n\n'),
            system: system,
            isFinal: false,
            mergeHeader: midMergeHeader,
          );
          final res = await _runStreamed(
            groupMsg,
            estimatedPrompt: estimator.estimateMessages(groupMsg),
            intermediate: true,
            onDelta: null,
            cancelToken: cancelToken,
            notices: notices,
            runTrace: runTrace,
            stageLabel: '中间合并 L$depth',
          );
          midWatch.stop();
          if (midStepId != null) {
            ledgerController?.updateStep(
              midStepId,
              status: AiStepStatus.done,
              durationMs: midWatch.elapsedMilliseconds,
            );
          }
          totalUsage = totalUsage + res.usage;
          nextLevel.add(res.text.trim());
          currentGroup = <String>[part];
        } else {
          currentGroup.add(part);
        }
      }
      if (currentGroup.isNotEmpty) {
        final groupMsg = _buildMergeMessages(
          title: title,
          partialsBody: currentGroup.join('\n\n---\n\n'),
          system: system,
          isFinal: false,
          mergeHeader: midMergeHeader,
        );
        final res = await _runStreamed(
          groupMsg,
          estimatedPrompt: estimator.estimateMessages(groupMsg),
          intermediate: true,
          onDelta: null,
          cancelToken: cancelToken,
          notices: notices,
          runTrace: runTrace,
          stageLabel: '中间合并 L$depth',
        );
        totalUsage = totalUsage + res.usage;
        nextLevel.add(res.text.trim());
      }
      level = nextLevel;
    }

    // Single chunk case reached after fallback.
    onStageChange?.call('正在整理最终总结…');
    onProgress?.call(
      const AiStageProgress(
        stepIndex: 2,
        totalSteps: 2,
        fraction: .9,
        title: '合并最终总结',
        detail: '正在合并 1/1 段',
      ),
    );
    final finalMsg = _buildMergeMessages(
      title: title,
      partialsBody: level.single,
      system: system,
      isFinal: true,
      mergeHeader: finalMergeHeader,
    );
    final res = finalEditor != null
        ? await finalEditor(finalMsg)
        : await _runStreamed(
            finalMsg,
            estimatedPrompt: estimator.estimateMessages(finalMsg),
            onDelta: onDelta,
            cancelToken: cancelToken,
            notices: notices,
            runTrace: runTrace,
            stageLabel: '合并最终总结',
          );
    totalUsage = totalUsage + res.usage;
    return (text: res.text, usage: totalUsage);
  }

  List<String> _partitionUnits({
    required String title,
    required String system,
    required List<CompressedPostUnit> units,
    required TokenEstimator estimator,
    required int inputBudget,
  }) {
    final chunks = <String>[];
    final current = <String>[];

    for (final unit in units) {
      final singleTest = _buildChunkMessages(
        title: title,
        chunkBody: unit.text,
        chunkIndex: 1,
        chunkCount: 2,
        system: system,
      );
      if (estimator.estimateMessages(singleTest) > inputBudget) {
        throw ArgumentError('单楼内容超出当前模型上下文窗口预算');
      }
      final candidate = <String>[...current, unit.text].join('\n\n');
      final testMsg = _buildChunkMessages(
        title: title,
        chunkBody: candidate,
        chunkIndex: 1,
        chunkCount: 2,
        system: system,
      );
      if (current.isNotEmpty &&
          estimator.estimateMessages(testMsg) > inputBudget) {
        chunks.add(current.join('\n\n'));
        current
          ..clear()
          ..add(unit.text);
      } else {
        current.add(unit.text);
      }
    }
    if (current.isNotEmpty) {
      chunks.add(current.join('\n\n'));
    }
    return chunks;
  }

  Future<({String text, LlmUsage usage})> _runStreamed(
    List<LlmMessage> messages, {
    bool intermediate = false,
    required int estimatedPrompt,
    required void Function(String delta)? onDelta,
    required LlmCancelToken? cancelToken,
    required Set<SummaryNotice> notices,
    AiRunTraceController? runTrace,
    String? stageLabel,
  }) async {
    cancelToken?.check();
    await _checkBudgets();
    cancelToken?.check();
    final buffer = StringBuffer();
    LlmUsage? reportedUsage;
    String? finishReason;

    try {
      await for (final chunk in provider.stream(
        messages,
        opts: LlmOptions(
          model: model,
          maxTokens: budget.maxOutputTokens,
          runId: runTrace?.runId,
          stageLabel: stageLabel,
          onTraceEvent: runTrace == null
              ? null
              : (ev) {
                  if (ev is LlmTraceEvent) runTrace.recordLlmTurn(ev);
                },
        ),
        cancelToken: cancelToken,
      )) {
        cancelToken?.check();
        if (chunk.text.isNotEmpty) {
          buffer.write(chunk.text);
          onDelta?.call(chunk.text);
        }
        if (chunk.usage != null) reportedUsage = chunk.usage;
        if (chunk.finishReason != null) finishReason = chunk.finishReason;
      }
    } finally {
      final textSoFar = buffer.toString();
      final actualUsage =
          reportedUsage ??
          LlmUsage(
            promptTokens: estimatedPrompt,
            completionTokens: const TokenEstimator().estimateText(textSoFar),
          );
      if (reportedUsage == null) {
        notices.add(SummaryNotice.usageEstimated);
      }
      await usageLedger.record(
        UsageRecord(
          timestamp: _clock(),
          provider: provider.id,
          model: model,
          feature: AiFeature.threadSummary,
          estimatedPromptTokens: estimatedPrompt,
          promptTokens: actualUsage.promptTokens,
          completionTokens: actualUsage.completionTokens,
          cachedTokens: actualUsage.cachedTokens,
          estimatedCost: budget.estimateCost(actualUsage),
        ),
      );
    }

    cancelToken?.check();
    if (finishReason == 'length') {
      throw LlmOutputLimitException(
        budget.maxOutputTokens,
        partialSummary: intermediate
            ? ''
            : parseAnswerAndFollowups(buffer.toString()).answer,
      );
    }
    final finalUsage =
        reportedUsage ??
        LlmUsage(
          promptTokens: estimatedPrompt,
          completionTokens: const TokenEstimator().estimateText(
            buffer.toString(),
          ),
        );
    return (text: buffer.toString(), usage: finalUsage);
  }

  Future<void> _checkBudgets() async {
    final now = _clock();
    if (budget.dailyTokenLimit > 0) {
      final dayStart = DateTime.utc(now.year, now.month, now.day);
      final dayUsage = await usageLedger.sumRange(
        dayStart,
        dayStart.add(const Duration(days: 1)),
      );
      if (dayUsage.totalTokens >= budget.dailyTokenLimit) {
        throw LlmBudgetExceededException(
          '今日 Token 用量已达上限（${dayUsage.totalTokens} / ${budget.dailyTokenLimit}）',
        );
      }
    }
    if (budget.monthlyTokenLimit > 0) {
      final monthStart = DateTime.utc(now.year, now.month, 1);
      final nextMonth = DateTime.utc(now.year, now.month + 1, 1);
      final monthUsage = await usageLedger.sumRange(monthStart, nextMonth);
      if (monthUsage.totalTokens >= budget.monthlyTokenLimit) {
        throw LlmBudgetExceededException(
          '本月 Token 用量已达上限（${monthUsage.totalTokens} / ${budget.monthlyTokenLimit}）',
        );
      }
    }
  }

  static List<LlmMessage> _buildSingleMessages({
    required String title,
    required String body,
    required String system,
    String? previousSummary,
    int previousCount = 0,
    String? incrementalInstruction,
  }) {
    if (previousSummary != null && previousSummary.isNotEmpty) {
      final tail =
          (incrementalInstruction != null &&
              incrementalInstruction.trim().isNotEmpty)
          ? incrementalInstruction.trim()
          : '请在已有总结基础上融合新增楼层，严格按既定小节输出完整的新总结，并保留准确的 [n] 来源编号。';
      return <LlmMessage>[
        LlmMessage.system(system),
        LlmMessage.user(
          '帖子标题：$title\n\n'
          '已有总结（已覆盖前 $previousCount 楼）：\n$previousSummary\n\n'
          '新增楼层：\n$body\n\n'
          '$tail',
        ),
      ];
    }
    return <LlmMessage>[
      LlmMessage.system(system),
      LlmMessage.user('帖子标题：$title\n\n$body'),
    ];
  }

  static String _stripFollowupInstruction(String system) {
    final idx = system.indexOf(followupProtocolSuffix);
    if (idx < 0) return system;
    return system.replaceFirst(followupProtocolSuffix, '').trim();
  }

  List<LlmMessage> _buildChunkMessages({
    required String title,
    required String chunkBody,
    required int chunkIndex,
    required int chunkCount,
    required String system,
  }) {
    return <LlmMessage>[
      LlmMessage.system(_stripFollowupInstruction(system)),
      LlmMessage.user('帖子标题：$title（第 $chunkIndex/$chunkCount 段）\n\n$chunkBody'),
    ];
  }

  List<LlmMessage> _buildMergeMessages({
    required String title,
    required String partialsBody,
    required String system,
    required bool isFinal,
    String? mergeHeader,
  }) {
    final header = (mergeHeader != null && mergeHeader.trim().isNotEmpty)
        ? mergeHeader.trim()
        : '${isFinal ? "合并最终总结" : "压缩中间摘要"}\n以下是各段要点：';
    return <LlmMessage>[
      LlmMessage.system(isFinal ? system : _stripFollowupInstruction(system)),
      LlmMessage.user('帖子标题：$title\n$header\n\n$partialsBody'),
    ];
  }

  /// Extracts a clean 1–2 sentence lead preview from structured Markdown for
  /// progressive-disclosure inline brief cards in the reading canvas.
  static String extractLeadBrief(String summaryMd, {int maxChars = 150}) {
    final lines = summaryMd.split('\n');
    final buf = StringBuffer();
    for (final raw in lines) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final cleaned = line
          .replaceFirst(RegExp(r'^[-*]\s+'), '')
          .replaceAll('**', '')
          .replaceAll('`', '')
          .trim();
      if (cleaned.isEmpty) continue;
      if (buf.isNotEmpty) buf.write(' ');
      buf.write(cleaned);
      if (buf.length >= maxChars) break;
    }
    final text = buf.toString().trim();
    if (text.length <= maxChars) return text;
    return '${text.substring(0, maxChars - 1).trimRight()}…';
  }
}
