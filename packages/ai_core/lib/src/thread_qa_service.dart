import 'package:forum_core/forum_core.dart';

import 'agent_tools.dart';
import 'image_reading_service.dart';
import 'citations.dart';
import 'editorial_request.dart';
import 'followup_stream_filter.dart';
import 'living_artifact.dart';
import 'llm_provider.dart';
import 'llm_trace.dart';
import 'openai_compatible_provider.dart';
import 'post_compressor.dart';
import 'prompt_registry.dart';
import 'reader_memory.dart';
import 'step_ledger.dart';
import 'stores.dart';
import 'token_estimator.dart';
import 'vfs/forum_vfs.dart';
import 'vfs/vfs_toolset.dart';
import 'web_search_policy.dart';
import 'web_tools.dart';

/// Output of a single grounded Q&A request with persistent `[n] -> postId` mapping
/// plus any `[T#]` / `[W#]` citations gathered by agent tools.
final class ThreadQaResult {
  ThreadQaResult({
    required this.answer,
    required Map<int, String> postIdsBySequence,
    required this.usage,
    List<AiCitationSource> citations = const <AiCitationSource>[],
    this.ledger,
    this.session,
    this.truncatedContext = false,
  }) : postIdsBySequence = Map<int, String>.unmodifiable(postIdsBySequence),
       citations = List<AiCitationSource>.unmodifiable(citations);

  final StoredThreadQaSession? session;
  final String answer;
  final Map<int, String> postIdsBySequence;
  final List<AiCitationSource> citations;
  final AiStepLedgerSnapshot? ledger;
  final LlmUsage usage;
  final bool truncatedContext;
}

/// Interactive grounded Q&A service ("追问本帖") over a forum thread's posts.
/// - Anchors every factual claim with clickable `[n]` / `[T#]` / `[W#]` citations
/// - Supports Genkit multi-turn Agent Tool Calling when [agentForum] is supplied
/// - Enforces daily/monthly token budgets and logs usage under [AiFeature.threadQa]
/// - Safely trims ultra-long threads to OP + most recent dense floors within budget
class ThreadQaService {
  ThreadQaService({
    required this.provider,
    this.imageService,
    required this.usageLedger,
    required this.model,
    this.store,
    this.memoryStore,
    this.prompts = const PromptRegistry(),
    this.budget = const AiBudgetConfig(),
    this.webSearchConfig = const AiWebSearchConfig(),
    this.agentForum,
    this.webSearchEngine,
    this.urlFetcher,
    DateTime Function()? clock,
  }) : _clock = clock ?? _defaultClock;

  static DateTime _defaultClock() => DateTime.now().toUtc();

  final ImageReadingService? imageService;
  final LlmProvider provider;
  final UsageLedger usageLedger;
  final ThreadQaStore? store;
  final LivingArtifactStore? memoryStore;
  final PromptRegistry prompts;
  final String model;
  final AiBudgetConfig budget;
  final AiWebSearchConfig webSearchConfig;
  final AgentForumContext? agentForum;
  final ClientWebSearchEngine? webSearchEngine;
  final ExternalUrlFetcher? urlFetcher;
  final DateTime Function() _clock;

  Future<ReaderMemoryProfile?> _loadReaderMemory(String siteId) async {
    if (memoryStore == null) return null;
    final art = await memoryStore!.load(siteId, ReaderMemoryProfile.artifactId);
    final raw = art?.payload.readerMemory;
    if (raw == null || raw.isEmpty) return null;
    return raw.pruneExpired(_clock().toUtc().millisecondsSinceEpoch);
  }

  static List<String> suggestedQuestions({
    List<String> contributed = const [],
  }) {
    if (contributed.isNotEmpty) return contributed;
    return const <String>[
      '谁提出了最有价值的反对意见或反例？',
      '楼里具体推荐了哪些型号、方案或工具？',
      '楼主后续有补充进展或最终结论吗？',
    ];
  }

  Future<ThreadQaResult> ask({
    required String siteId,
    required String threadTitle,
    required List<Post> posts,
    required String question,
    List<ThreadQaTurn> history = const <ThreadQaTurn>[],
    String? focusedPostId,
    String boardName = '',
    String threadId = '',
    int? turnIndex,
    int? focusedFloor,
    String? focusedImageKey,
    String? focusedImageRef,
    bool webSearchEnabled = false,
    StepLedgerCallback? onStepLedger,
    bool Function(String toolName)? onToolSkipRequested,
    void Function(String delta)? onTextDelta,
    LlmCancelToken? cancelToken,
  }) async {
    final trimmedQ = question.trim();
    if (trimmedQ.isEmpty) {
      throw ArgumentError.value(question, 'question', 'must not be empty');
    }
    if (posts.isEmpty) {
      throw ArgumentError.value(posts, 'posts', 'must not be empty');
    }

    if (store != null && threadId.isEmpty) throw ArgumentError('缺少帖子 ID');
    final previous = await loadSession(siteId, threadId);
    final prior = previous?.turns ?? history;
    if (turnIndex != null && (turnIndex < 0 || turnIndex >= prior.length)) {
      throw RangeError.index(turnIndex, prior);
    }
    final kept = prior.take(turnIndex ?? prior.length).toList();
    final prompt = await prompts.resolve(
      AiPromptKey.threadQa,
      variables: {'board_name': boardName},
    );

    final compressed = PostCompressor.compress(
      posts,
      imageReadingsByKey:
          await imageService?.forPosts(siteId, posts) ?? const {},
      existingSeqByPostId: {
        for (final e
            in (previous?.postIdsBySequence ?? <int, String>{}).entries)
          e.value: e.key,
      },
      reuseSequences: true,
    );
    final calibration = await usageLedger.calibrationFactor(provider.id, model);
    final estimator = TokenEstimator(calibrationFactor: calibration);
    final inputBudget = TokenEstimator.availableInputBudget(
      contextWindow: budget.contextWindow,
      maxOutputTokens: budget.maxOutputTokens,
    );

    final focusedSeq = focusedPostId == null
        ? null
        : compressed.postIdsBySequence.entries
              .where((e) => e.value == focusedPostId)
              .map((e) => e.key)
              .firstOrNull;

    String? ref = focusedImageKey == null ? focusedImageRef : null;
    if (focusedImageKey != null) {
      for (final (index, unit) in compressed.units.indexed) {
        final p = posts[index];
        if (focusedPostId != null && focusedPostId != p.id) continue;
        final i = p.content.collectImages().indexWhere(
          (b) => forumImageKey(b.url) == focusedImageKey,
        );
        if (i >= 0) {
          ref = '#${unit.sequence}·${i + 1}';
          break;
        }
      }
    }
    final query = LlmMessage.user(
      "${ref == null ? '' : '聚焦配图 $ref，必要时调用 view_image 使用 detail: high 核查。'}${focusedSeq != null ? '（重点参考 [$focusedSeq] 楼）' : ''}$trimmedQ",
    );
    final nowMs = _clock().toUtc().millisecondsSinceEpoch;
    final readerMemory = await _loadReaderMemory(siteId);
    final memoryEnvelope =
        readerMemory?.toSystemMemoryEnvelope(
          slice: ReaderMemorySlice.core,
          nowMs: nowMs,
        ) ??
        '';
    final directSystemPrompt = appendReaderMemoryEnvelope(
      prompt.text,
      profile: readerMemory,
      slice: ReaderMemorySlice.core,
      nowMs: nowMs,
    );
    final header = '帖子标题：$threadTitle';
    const shortened = '（注：原帖较长，已保留首楼及关键近期楼层）';
    final base = estimator.estimateMessages([
      LlmMessage.system(directSystemPrompt),
      LlmMessage.user('$header\n$shortened\n'),
      query,
    ]);
    if (base >= inputBudget) throw const LlmContextOverflow('提示词和问题超出上下文预算');
    final historyMessages = <LlmMessage>[];
    var historyCost = 0;
    for (final turn in kept.reversed.take(6)) {
      final pair = [
        LlmMessage.user(turn.question),
        LlmMessage.assistant(turn.answer),
      ];
      final cost = estimator.estimateMessages(pair);
      if (historyCost + cost > (inputBudget - base) ~/ 3) break;
      historyCost += cost;
      historyMessages.insertAll(0, pair);
    }
    final (:body, :truncated) = _fitUnitsToBudget(
      units: compressed.units,
      focusedPostId: focusedPostId,
      estimator: estimator,
      maxThreadTokens: inputBudget - base - historyCost,
    );
    final messages = [
      LlmMessage.system(directSystemPrompt),
      LlmMessage.user('$header\n${truncated ? shortened : ""}\n$body'),
      ...historyMessages,
      query,
    ];

    final filter = FollowupStreamFilter();
    var postIdsBySeq = Map<int, String>.of(compressed.postIdsBySequence);
    final collector = AiCitationCollector();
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

    String responseText;
    LlmUsage responseUsage;
    List<AiCitationSource> collectedCitations = const <AiCitationSource>[];
    AiStepLedgerSnapshot? finalLedger;

    final useAgent =
        provider is GenkitCapableProvider &&
        (agentForum != null || webSearchEnabled);

    if (useAgent) {
      final token = cancelToken ?? LlmCancelToken();
      final genkitProvider = provider as GenkitCapableProvider;
      final useNativeSearch = genkitProvider.supportsNativeWebSearchFor(
        config: webSearchConfig,
        modelName: model,
        webSearchEnabled: webSearchEnabled,
      );
      final toolOverrides = agentForum != null
          ? await prompts.loadOverrideMap()
          : const <AiPromptKey, PromptOverride>{};
      final vfsToolset = agentForum != null
          ? DejavuVfsToolset(
              imageService: imageService,
              forum: agentForum!,
              citations: collector,
              cancelToken: token,
              focus: ForumVfsFocus(
                taskTitle: '追问本帖 #$threadId',
                currentThreadId: threadId,
              ),
              webSearchConfig: webSearchConfig,
              webSearchEngine: webSearchEngine,
              urlFetcher: urlFetcher,
              prompts: prompts,
              promptOverrides: toolOverrides,
              onFloorSequencesUpdated: (updated) {
                postIdsBySeq = <int, String>{...postIdsBySeq, ...updated};
              },
              clock: _clock,
            )
          : null;
      if (imageService != null) {
        await vfsToolset?.vfs.indexImages(
          threadId,
          posts,
          sequences: compressed.postIdsBySequence,
        );
      }
      final tools = vfsToolset != null
          ? vfsToolset.buildTools(webEnabled: webSearchEnabled)
          : const <Never>[];
      final agentPrompt = await resolveAgentToolSystemPrompt(
        prompts: prompts,
        basePrompt: prompt.text,
        webSearchEnabled: webSearchEnabled,
        useNativeWebSearch: useNativeSearch,
        isThreadScope: true,
        vfsGuideManifest: vfsToolset?.vfs.renderVfsGuide(),
        readerMemoryEnvelope: memoryEnvelope,
      );
      final agentRes = await _request.runAgent(
        siteId,
        AiFeature.threadQa,
        systemPrompt: agentPrompt,
        messages: messages.skip(1).toList(),
        tools: tools,
        maxTurns: 6,
        webSearchEnabled: webSearchEnabled,
        citationCollector: collector,
        ledgerController: ledgerController,
        cancelToken: token,
        onToolSkipRequested: onToolSkipRequested,
        runTitle: '追问本帖 #$threadId',
        onDelta: (s) {
          final text = filter.add(s);
          if (text.isNotEmpty) onTextDelta?.call(text);
        },
      );
      responseText = agentRes.text;
      responseUsage = agentRes.usage;
      collectedCitations = agentRes.citations;
      finalLedger = agentRes.ledger;
    } else {
      final traceObserver = provider is GenkitCapableProvider
          ? (provider as GenkitCapableProvider).traceObserver
          : null;
      final runTrace = AiRunTraceController(
        observer: traceObserver,
        runId: generateAiRunId(prefix: 'qa'),
        feature: AiFeature.threadQa.name,
        title: '追问本帖 #$threadId',
        model: model,
      );
      final stepId = ledgerController.startStep(
        phase: AiRunPhase.streaming,
        title: '正在撰写追问回答',
      );
      try {
        final response = await _request.stream(
          siteId,
          AiFeature.threadQa,
          messages,
          cancelToken: cancelToken,
          runTraceController: runTrace,
          stageLabel: '追问直答',
          onDelta: (s) {
            final text = filter.add(s);
            if (text.isNotEmpty) onTextDelta?.call(text);
          },
        );
        ledgerController.updateStep(stepId, status: AiStepStatus.done);
        ledgerController.complete();
        responseText = response.text;
        responseUsage = response.usage;
        finalLedger = ledgerController.snapshot;
        runTrace.finish(status: 'completed', finalOutputPreview: responseText);
      } catch (e) {
        runTrace.finish(
          status: e is LlmCancelledException ? 'cancelled' : 'error',
          error: e,
        );
        rethrow;
      }
    }

    final parsed = parseAnswerAndFollowups(responseText);
    if (parsed.answer.isEmpty) throw const LlmOtherException('回答正文为空');
    final now = _clock();
    final auditSummary = finalLedger.buildReceiptSummary();
    final session = StoredThreadQaSession(
      siteId: siteId,
      threadId: threadId,
      turns: [
        ...kept,
        ThreadQaTurn(
          id: now.microsecondsSinceEpoch.toString(),
          createdAt: now,
          model: model,
          question: trimmedQ,
          answer: parsed.answer,
          usage: responseUsage,
          focusedFloor: focusedFloor,
          citations: collectedCitations,
          auditSummary: auditSummary,
          steps: finalLedger.steps,
          elapsedMs: finalLedger.elapsedMs,
        ),
      ],
      postIdsBySequence: postIdsBySeq,
      suggestedFollowups: parsed.followups,
      coveredUntilSortKey: posts.last.sortKey,
      model: model,
      promptHash: prompt.promptHash,
      updatedAt: now,
    );
    await store?.save(session, previousUpdate: previous?.updatedAt);
    return ThreadQaResult(
      answer: parsed.answer,
      postIdsBySequence: postIdsBySeq,
      citations: collectedCitations,
      ledger: finalLedger,
      usage: responseUsage,
      truncatedContext: truncated,
      session: session,
    );
  }

  EditorialRequest get _request => EditorialRequest(
    provider: provider,
    usageLedger: usageLedger,
    model: model,
    budget: budget,
    clock: _clock,
    prompts: prompts,
    webSearchConfig: webSearchConfig,
  );
  Future<StoredThreadQaSession?> loadSession(
    String siteId,
    String threadId,
  ) async => store?.load(siteId, threadId);
  Future<void> clearSession(String siteId, String threadId) async =>
      store?.clear(siteId, threadId);
  Future<ThreadQaResult> regenerateTurn(
    int turnIndex, {
    required String threadId,
    required String siteId,
    required String threadTitle,
    required List<Post> posts,
    LlmCancelToken? cancelToken,
    void Function(String)? onTextDelta,
  }) async {
    final session = await loadSession(siteId, threadId);
    return ask(
      threadId: threadId,
      siteId: siteId,
      threadTitle: threadTitle,
      posts: posts,
      question: session!.turns[turnIndex].question,
      turnIndex: turnIndex,
      cancelToken: cancelToken,
      onTextDelta: onTextDelta,
    );
  }

  Future<ThreadQaResult> editAndReaskFrom(
    int turnIndex,
    String newQuestion, {
    required String threadId,
    required String siteId,
    required String threadTitle,
    required List<Post> posts,
    LlmCancelToken? cancelToken,
    void Function(String)? onTextDelta,
  }) => ask(
    threadId: threadId,
    siteId: siteId,
    threadTitle: threadTitle,
    posts: posts,
    question: newQuestion,
    turnIndex: turnIndex,
    cancelToken: cancelToken,
    onTextDelta: onTextDelta,
  );

  Future<StoredThreadQaSession> refreshFollowups(
    String siteId,
    String threadId, {
    required String title,
    String summary = '',
    String boardName = '',
    LlmCancelToken? cancelToken,
  }) async {
    final old = await loadSession(siteId, threadId);
    if (old == null) throw StateError('尚无追问会话');
    final recent = old.turns.reversed.take(2).toList().reversed;
    String clip(String s) => String.fromCharCodes(s.runes.take(800));
    final followupPrompt = await prompts.resolve(
      AiPromptKey.threadQaFollowups,
      variables: {'board_name': boardName},
    );
    final readerMemory = await _loadReaderMemory(siteId);
    final followupSystem = appendReaderMemoryEnvelope(
      followupPrompt.text,
      profile: readerMemory,
      slice: ReaderMemorySlice.core,
      nowMs: _clock().toUtc().millisecondsSinceEpoch,
    );
    final ({String text, LlmUsage usage}) response;
    try {
      response = await _request.stream(
        siteId,
        AiFeature.threadQa,
        [
          LlmMessage.system(followupSystem),
          LlmMessage.user(
            [
              title,
              clip(summary),
              for (final t in recent) '${clip(t.question)}\n${clip(t.answer)}',
              '已有问题，请避免重复：${old.suggestedFollowups.join("、")}',
            ].join('\n'),
          ),
        ],
        outputLimit: 150,
        cancelToken: cancelToken,
      );
    } on LlmOutputLimitException catch (error) {
      throw LlmOutputLimitException.followups(error.limit);
    }
    final questions = parseFollowups(response.text.split(followupMarker).last);
    if (questions.isEmpty) throw const LlmOtherException('未收到有效追问');
    final next = StoredThreadQaSession(
      siteId: siteId,
      threadId: threadId,
      turns: old.turns,
      postIdsBySequence: old.postIdsBySequence,
      suggestedFollowups: questions,
      coveredUntilSortKey: old.coveredUntilSortKey,
      model: old.model,
      promptHash: old.promptHash,
      updatedAt: _clock(),
    );
    await store?.save(next, previousUpdate: old.updatedAt);
    return next;
  }

  ({String body, bool truncated}) _fitUnitsToBudget({
    required List<CompressedPostUnit> units,
    required String? focusedPostId,
    required TokenEstimator estimator,
    required int maxThreadTokens,
  }) {
    final full = units.map((u) => u.text).join('\n\n');
    if (estimator.estimateText(full) <= maxThreadTokens) {
      return (body: full, truncated: false);
    }

    // Keep OP (index 0) + focused post (if any) + as many recent floors as fit.
    final selectedIndices = <int>{0};
    var op = units.first.text;
    final opBudget = units.length > 1
        ? (maxThreadTokens ~/ 2).clamp(1, maxThreadTokens)
        : maxThreadTokens;
    if (estimator.estimateText(op) > opBudget) {
      final runes = op.runes.toList();
      var lo = 0, hi = runes.length;
      while (lo < hi) {
        final mid = (lo + hi + 1) ~/ 2;
        if (estimator.estimateText(String.fromCharCodes(runes.take(mid))) <=
            opBudget) {
          lo = mid;
        } else {
          hi = mid - 1;
        }
      }
      op = String.fromCharCodes(runes.take(lo));
    }
    var usedTokens = estimator.estimateText(op);

    if (focusedPostId != null) {
      final focusIdx = units.indexWhere((u) => u.postId == focusedPostId);
      if (focusIdx > 0) {
        final cost = estimator.estimateText(units[focusIdx].text);
        if (usedTokens + cost <= maxThreadTokens) {
          selectedIndices.add(focusIdx);
          usedTokens += cost;
        }
      }
    }

    for (var i = units.length - 1; i > 0; i--) {
      if (selectedIndices.contains(i)) continue;
      final cost = estimator.estimateText(units[i].text);
      if (usedTokens + cost > maxThreadTokens) break;
      selectedIndices.add(i);
      usedTokens += cost;
    }

    final sorted = selectedIndices.toList()..sort();
    final body = sorted.map((i) => i == 0 ? op : units[i].text).join('\n\n');
    return (
      body: body,
      truncated: sorted.length < units.length || op != units.first.text,
    );
  }
}
