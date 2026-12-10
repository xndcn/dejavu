import 'dart:math';
import 'package:forum_core/forum_core.dart';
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

typedef WatchlistHit = ({
  ThreadSummary thread,
  List<String> topics,
  double score,
  double velocity,
  bool isUnread,
});

class WatchlistRadarService {
  const WatchlistRadarService(this.source);
  final IntelligenceSource source;
  static List<String> keywords(String input) => input
      .toLowerCase()
      .split(RegExp(r'[\s,，、]+'))
      .where((s) => s.isNotEmpty)
      .toSet()
      .toList();
  Future<List<WatchlistHit>> match(
    List<WatchlistTopic> topics,
    List<ThreadSummary> pool, {
    DateTime? now,
  }) async {
    final velocities = await source.velocities(pool),
        unread = await source.unread(pool);
    final hits = <WatchlistHit>[];
    for (final t in pool.where((t) => !t.isSticky)) {
      final haystack = '${t.typeLabel ?? ''} ${t.title}'.toLowerCase();
      final matches = <String>[];
      var weight = 0;
      for (final topic in topics.where(
        (s) => s.enabled && s.scope.includes(t.boardId),
      )) {
        final count = keywords(
          topic.keywords.join(' '),
        ).where(haystack.contains).length;
        if (count > 0) {
          matches.add(topic.title);
          weight += count;
        }
      }
      if (matches.isEmpty) continue;
      final v = velocities[t.id] ?? 0;
      final age =
          max(0, (now ?? DateTime.now()).difference(t.lastPostAt).inMinutes) /
          60;
      hits.add((
        thread: t,
        topics: matches,
        score: (weight * 3 + v) * exp(-age / 48),
        velocity: v,
        isUnread: unread.contains(t.id),
      ));
    }
    return hits..sort((a, b) => b.score.compareTo(a.score));
  }

  List<String> candidateBoardIds(
    List<WatchlistTopic> topics,
    BoardScope filter,
  ) {
    final known = source.intelligence.catalog.boards.map((b) => b.id);
    return {
      for (final topic in topics.where((t) => t.enabled))
        for (final id in topic.scope.ids ?? known)
          if (filter.includes(id)) id,
    }.toList();
  }

  Future<List<ThreadSummary>> sync(
    LlmCancelToken token, {
    required List<WatchlistTopic> topics,
    BoardScope filter = const BoardScope.all(),
    ProgressCallback? onProgress,
  }) => syncCandidates(
    source,
    token,
    seconds: 86400,
    boardIds: candidateBoardIds(topics, filter),
    historical: false,
    includeNew: false,
    report: (b, i, n) => onProgress?.call(
      twoStage(
        1,
        '同步最新帖子',
        '${source.intelligence.catalog.label(b)} $i/$n',
        .5 * (i - 1) / n,
      ),
    ),
  );

  Future<IntelligenceEdition> generate(
    EditorialRequest request,
    WatchlistBriefingStore store,
    List<WatchlistTopic> topics, {
    BoardScope filter = const BoardScope.all(),
    required LlmCancelToken cancelToken,
    ProgressCallback? onProgress,
    StepLedgerCallback? onStepLedger,
    bool webSearchEnabled = false,
    AgentForumContext? agentForum,
    void Function(String)? onTextDelta,
  }) async {
    final ledger = AiStepLedgerController(onSnapshot: onStepLedger);
    final syncStep = ledger.startStep(
      phase: AiRunPhase.preparing,
      title: '同步关注主题候选帖',
      detail: '整理过去 24h 活跃帖子',
    );
    final pool = await sync(
      cancelToken,
      topics: topics,
      filter: filter,
      onProgress: onProgress,
    );
    final cutoff = request.clock().subtract(const Duration(hours: 24));
    pool.removeWhere((t) => t.lastPostAt.isBefore(cutoff));
    final hits = await match(topics, pool, now: request.clock());
    if (hits.isEmpty) throw StateError('当前没有命中关注主题的帖子');
    ledger.updateStep(
      syncStep,
      status: AiStepStatus.done,
      detail: '命中 ${hits.length} 篇关注帖',
    );
    final sources = <EditionSource>[], lines = <String>[];
    for (final hit in hits.take(100)) {
      cancelToken.check();
      final s = await excerptSource(hit.thread, source);
      sources.add(s);
      lines.add(
        '${hit.topics.join("、")} ${numberedSources(source.intelligence.catalog, [s], start: sources.length)}',
      );
    }
    final date = localDateKey(request.clock().toLocal());
    final prompt = await request.prompts.resolve(
      AiPromptKey.watchlistRadar,
      variables: await resolveEditionVariables(
        date,
        topics,
        extension: source.intelligence,
        key: AiPromptKey.watchlistRadar,
        sources: sources,
        prompts: request.prompts,
      ),
    );
    onProgress?.call(twoStage(2, 'AI 提炼关注主题简报', '已匹配 ${sources.length} 篇', .5));
    final streamProgress = EditionStreamProgress(
      title: '提炼定向简报',
      step: 2,
      start: .5,
      onProgress: onProgress,
      onText: onTextDelta,
    );
    final nl = String.fromCharCode(10);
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
              focus: const ForumVfsFocus(taskTitle: '关注雷达'),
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
        AiFeature.watchlistRadar,
        systemPrompt: agentSystemPrompt,
        messages: <LlmMessage>[LlmMessage.user(lines.join(nl))],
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
        title: '提炼关注主题简报',
      );
      final result = await request.stream(
        source.siteId,
        AiFeature.watchlistRadar,
        [LlmMessage.system(prompt.text), LlmMessage.user(lines.join(nl))],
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
      dateKey: date,
      markdown: finalText,
      model: request.model,
      promptHash: prompt.promptHash,
      createdAt: request.clock(),
      sources: sources,
      webCitations: webCitations,
      auditSummary: auditSummary,
      steps: ledgerSteps,
      elapsedMs: ledgerElapsedMs,
    );
    await store.save(edition);
    onProgress?.call(twoStage(2, '定向简报已保存', '已完成 1/1 份', 1));
    return edition;
  }
}
