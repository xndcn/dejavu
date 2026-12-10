import 'dart:math';
import 'agent_tools.dart';
import 'citations.dart';
import 'editorial_request.dart';
import 'intelligence_source.dart';
import 'llm_provider.dart';
import 'openai_compatible_provider.dart';
import 'progress.dart';
import 'prompt_registry.dart';
import 'step_ledger.dart';
import 'stores.dart';
import 'vfs/forum_vfs.dart';
import 'vfs/vfs_toolset.dart';
import 'web_search_policy.dart';

class TopicBroadsheetService {
  const TopicBroadsheetService(this.source, this.request, this.store);
  final IntelligenceSource source;
  final EditorialRequest request;
  final TopicBroadsheetStore store;
  static List<TopicClusterCard> parse(
    String text,
    int count, {
    Set<String> sectionTitles = const {},
  }) {
    final headings = RegExp(
      r'^##\s+(.+?)\s*$',
      multiLine: true,
    ).allMatches(text).toList();
    return [
      for (final (i, h) in headings.indexed)
        if (!sectionTitles.contains(h[1]!.trim()))
          _card(
            h[1]!,
            text
                .substring(
                  h.end,
                  i + 1 < headings.length ? headings[i + 1].start : text.length,
                )
                .trim(),
            count,
          ),
    ].take(5).toList();
  }

  static TopicClusterCard _card(String title, String body, int count) =>
      TopicClusterCard(
        title,
        body,
        RegExp(r'\[T(\d+)\]')
            .allMatches('$title $body')
            .map((m) => int.tryParse(m[1]!) ?? 0)
            .where((n) => n > 0 && n <= count)
            .toSet()
            .toList(),
      );
  Future<IntelligenceEdition> generate(
    String dateKey, {
    List<WatchlistTopic> topics = const [],
    required LlmCancelToken cancelToken,
    ProgressCallback? onProgress,
    StepLedgerCallback? onStepLedger,
    bool webSearchEnabled = false,
    AgentForumContext? agentForum,
    void Function(String)? onTextDelta,
  }) async {
    final ledger = AiStepLedgerController(onSnapshot: onStepLedger);
    final now = request.clock().toLocal();
    final historical = dateKey != localDateKey(now),
        day = DateTime.parse(dateKey);
    final end = historical ? DateTime(day.year, day.month, day.day + 1) : now;
    final since = end.subtract(const Duration(hours: 24));
    final syncStep = ledger.startStep(
      phase: AiRunPhase.preparing,
      title: historical ? '读取历史活跃帖' : '同步过去 24h 活跃帖',
      detail: '整理 $dateKey 帖子',
    );
    onProgress?.call(
      twoStage(1, historical ? '读取历史活跃帖' : '同步过去 24h 活跃帖', '整理 $dateKey 帖子', 0),
    );
    final pool = await syncCandidates(
      source,
      cancelToken,
      seconds: 86400,
      historical: historical,
      includeNew: false,
      report: (b, i, n) => onProgress?.call(
        twoStage(
          1,
          '同步过去 24h 活跃帖',
          '${source.intelligence.catalog.label(b)} $i/$n',
          .5 * (i - 1) / n,
        ),
      ),
    );
    pool.removeWhere(
      (t) => t.lastPostAt.isBefore(since) || t.lastPostAt.isAfter(end),
    );
    final velocity = await source.velocities(pool);
    double score(int replies, double speed) => log(1 + replies) + speed;
    pool.sort(
      (a, b) => score(
        b.replyCount,
        velocity[b.id] ?? 0,
      ).compareTo(score(a.replyCount, velocity[a.id] ?? 0)),
    );
    final sources = <EditionSource>[];
    for (final t in pool.take(100)) {
      cancelToken.check();
      sources.add(await excerptSource(t, source));
    }
    if (sources.isEmpty) throw StateError('该刊期暂无活跃帖子');
    ledger.updateStep(
      syncStep,
      status: AiStepStatus.done,
      detail: '已整理 ${sources.length} 篇活跃讨论',
    );
    final prompt = await request.prompts.resolve(
      AiPromptKey.topicBroadsheet,
      variables: await resolveEditionVariables(
        dateKey,
        topics,
        extension: source.intelligence,
        key: AiPromptKey.topicBroadsheet,
        sources: sources,
        prompts: request.prompts,
      ),
    );
    onProgress?.call(
      twoStage(2, 'AI 话题聚类与专题撰写', '已整理 ${sources.length} 篇', .5),
    );
    final streamProgress = EditionStreamProgress(
      title: '撰写社区专题',
      step: 2,
      start: .5,
      onProgress: onProgress,
      onText: onTextDelta,
    );
    final material = numberedSources(source.intelligence.catalog, sources);
    String finalText;
    List<AiCitationSource> webCitations = const <AiCitationSource>[];
    String auditSummary;
    List<AiStepEntry> ledgerSteps;
    int ledgerElapsedMs;

    if (request.provider is GenkitCapableProvider &&
        (agentForum != null || webSearchEnabled)) {
      final collector = AiCitationCollector();
      final threadAliases = registerEditionSources(
        source.intelligence.catalog,
        collector,
        sources,
      );
      final genkitProvider = request.provider as GenkitCapableProvider;
      final useNativeSearch = genkitProvider.supportsNativeWebSearchFor(
        config: request.webSearchConfig,
        modelName: request.model,
        webSearchEnabled: webSearchEnabled,
      );
      final toolOverrides = agentForum != null
          ? await request.prompts.loadOverrideMap()
          : const <AiPromptKey, PromptOverride>{};
      final vfsToolset = agentForum != null
          ? DejavuVfsToolset(
              forum: agentForum,
              citations: collector,
              cancelToken: cancelToken,
              focus: const ForumVfsFocus(taskTitle: '社区专题'),
              webSearchConfig: request.webSearchConfig,
              threadAliases: threadAliases,
              prompts: request.prompts,
              promptOverrides: toolOverrides,
            )
          : null;
      final tools = vfsToolset != null
          ? vfsToolset.buildTools(webEnabled: webSearchEnabled)
          : const <Never>[];
      final agentSystemPrompt = await resolveAgentToolSystemPrompt(
        prompts: request.prompts,
        basePrompt: prompt.text,
        webSearchEnabled: webSearchEnabled,
        useNativeWebSearch: useNativeSearch,
        isThreadScope: false,
        vfsGuideManifest: vfsToolset?.vfs.renderVfsGuide(),
      );
      final agentRes = await request.runAgent(
        source.siteId,
        AiFeature.topicBroadsheet,
        systemPrompt: agentSystemPrompt,
        messages: <LlmMessage>[LlmMessage.user(material)],
        tools: tools,
        maxTurns: 5,
        webSearchEnabled: webSearchEnabled,
        citationCollector: collector,
        ledgerController: ledger,
        cancelToken: cancelToken,
        onDelta: streamProgress.add,
      );
      finalText = agentRes.text;
      webCitations = agentRes.citations
          .where((c) => c.kind == AiCitationKind.web)
          .toList();
      auditSummary = agentRes.ledger.buildReceiptSummary();
      ledgerSteps = agentRes.ledger.steps;
      ledgerElapsedMs = agentRes.ledger.elapsedMs;
    } else {
      final writeStep = ledger.startStep(
        phase: AiRunPhase.streaming,
        title: '撰写社区专题',
      );
      final result = await request.stream(
        source.siteId,
        AiFeature.topicBroadsheet,
        [LlmMessage.system(prompt.text), LlmMessage.user(material)],
        cancelToken: cancelToken,
        onDelta: streamProgress.add,
      );
      ledger.updateStep(writeStep, status: AiStepStatus.done);
      ledger.complete();
      finalText = result.text;
      auditSummary = ledger.snapshot.buildReceiptSummary();
      ledgerSteps = ledger.snapshot.steps;
      ledgerElapsedMs = ledger.snapshot.elapsedMs;
    }

    final edition = IntelligenceEdition(
      siteId: source.siteId,
      dateKey: dateKey,
      markdown: finalText,
      model: request.model,
      promptHash: prompt.promptHash,
      createdAt: now,
      sources: sources,
      cards: parse(
        finalText,
        sources.length,
        sectionTitles: source.intelligence.sectionTitles,
      ),
      webCitations: webCitations,
      auditSummary: auditSummary,
      steps: ledgerSteps,
      elapsedMs: ledgerElapsedMs,
    );
    await store.save(edition);
    onProgress?.call(twoStage(2, '专题已归档', '已完成 1/1 份', 1));
    return edition;
  }
}
