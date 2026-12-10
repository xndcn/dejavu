import 'dart:async';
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

class DailyRecapService {
  const DailyRecapService(this.source, this.request, this.store);
  final IntelligenceSource source;
  final EditorialRequest request;
  final DailyRecapStore store;

  static Future<List<EditionSource>> followupAlerts(
    IntelligenceSource source,
    List<DailyFootprint> footprint,
  ) async {
    final alerts = <EditionSource>[];
    for (final row in footprint) {
      if (row.repliesSeen == null) continue;
      final s = row.source;
      final t = await source.metadata(s.threadId);
      final delta = (t?.replyCount ?? 0) - row.repliesSeen!;
      if (delta >= 5) {
        alerts.add(
          EditionSource(
            s.threadId,
            s.boardId,
            s.title,
            deltaReplies: delta,
            lastReadPostId: s.lastReadPostId,
          ),
        );
      }
    }
    alerts.sort((a, b) => b.deltaReplies.compareTo(a.deltaReplies));
    return alerts;
  }

  static Map<String, int> readingStats(List<EditionSource> read, int seconds) {
    final stats = {'seconds': seconds, 'count': read.length};
    for (final s in read) {
      stats.update('board:${s.boardId}', (n) => n + 1, ifAbsent: () => 1);
    }
    return stats;
  }

  Future<IntelligenceEdition> generate({
    required String dateKey,
    required LlmCancelToken cancelToken,
    required LlmCancelToken skipPeek,
    List<WatchlistTopic> topics = const [],
    ProgressCallback? onProgress,
    StepLedgerCallback? onStepLedger,
    bool webSearchEnabled = false,
    AgentForumContext? agentForum,
    void Function(String)? onTextDelta,
  }) async {
    final ledger = AiStepLedgerController(onSnapshot: onStepLedger);
    void report(int step, double fraction, String title, String detail) =>
        onProgress?.call(
          AiStageProgress(
            stepIndex: step,
            totalSteps: 4,
            fraction: fraction,
            title: title,
            detail: detail,
            canSkip: step == 3,
          ),
        );
    cancelToken.check();
    final fpStep = ledger.startStep(
      phase: AiRunPhase.preparing,
      title: '整理昨日阅读足迹',
      detail: '读取 $dateKey 的阅读记录',
    );
    report(1, 0, '整理昨日足迹', '读取 $dateKey 的阅读记录');
    final footprint = await source.reads(dateKey);
    final seconds = await source.activeSeconds(dateKey);
    final read = [for (final row in footprint) row.source];
    final ids = read.map((s) => s.threadId).toSet();
    ledger.updateStep(
      fpStep,
      status: AiStepStatus.done,
      detail: '已读 ${read.length} 篇',
    );
    report(1, .15, '整理昨日足迹', '已读 ${read.length} 篇');
    final now = request.clock().toLocal();
    final days = DateTime.utc(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime.parse('${dateKey}T00:00:00Z')).inDays;
    final syncStep = ledger.startStep(
      phase: AiRunPhase.preparing,
      title: days > 7 ? '读取历史活跃帖子' : '同步活跃讨论版块',
      detail: days > 7 ? '读取本地历史记录' : '同步关注版块目录',
    );
    report(2, .15, '计算追更新楼', days > 7 ? '读取本地历史记录' : '同步两个版块');
    final pool = await syncCandidates(
      source,
      cancelToken,
      seconds: days <= 2 ? 172800 : 604800,
      historical: days > 7,
      includeNew: true,
      report: (b, i, n) => report(
        2,
        .15 + .25 * (i - 1) / n,
        '拉取活跃帖子',
        '${source.intelligence.catalog.label(b)} $i/$n',
      ),
    );
    ledger.updateStep(
      syncStep,
      status: AiStepStatus.done,
      detail: '整理 ${pool.length} 篇候选讨论',
    );
    final alerts = await followupAlerts(source, footprint);
    final candidates = pool
        .where(
          (t) =>
              !ids.contains(t.id) &&
              (localDateKey(t.createdDate) == dateKey ||
                  localDateKey(t.lastPostAt.toLocal()) == dateKey),
        )
        .toList();
    final keywords = [
      for (final t in topics.where((t) => t.enabled)) ...t.keywords,
    ];
    double score(ThreadSummary t) =>
        log(1 + t.replyCount) * 2 +
        log(1 + t.viewCount) * .3 +
        read.where((r) => r.boardId == t.boardId).length / max(1, read.length) +
        keywords
                .where((k) => t.title.toLowerCase().contains(k.toLowerCase()))
                .length *
            3;
    candidates.sort((a, b) => score(b).compareTo(score(a)));
    final targets = candidates.take(30).toList();
    final sources = [
      for (final t in targets) EditionSource(t.id, t.boardId, t.title),
    ];
    final count = min(6, targets.length);
    var next = 0, done = 0, failed = 0;
    final stop = LlmCancelToken();
    final detach = cancelToken.addListener(stop.cancel);
    final detachSkip = skipPeek.addListener(stop.cancel);
    final interrupted = Completer<void>();
    final detachStop = stop.addListener(() => interrupted.complete());
    final peekStep = ledger.startStep(
      phase: AiRunPhase.tooling,
      toolName: 'forum_sync',
      title: '预窥遗珠第 1 页',
      detail: '准备预窥 $count 篇高价值帖',
      canSkip: true,
    );
    Future<void> worker() async {
      while (next < count && !stop.isCancelled) {
        final i = next++, t = targets[i];
        try {
          final result = await excerptSource(t, source, peek: stop);
          if (!stop.isCancelled) sources[i] = result;
        } catch (_) {
          if (!stop.isCancelled) failed++;
        }
        if (!stop.isCancelled) {
          done++;
          final detail =
              '${source.intelligence.catalog.label(t.boardId)} · 已处理 $done/$count 篇${failed > 0 ? ' · $failed 篇仅用标题' : ''}';
          ledger.updateStep(peekStep, detail: detail);
          report(3, .40 + .25 * done / max(1, count), '预窥遗珠第 1 页', detail);
        }
      }
    }

    try {
      report(3, .4, '预窥遗珠第 1 页', '已处理 0/$count 篇');
      await Future.any<void>([
        Future.wait([worker(), worker()]).then((_) {}),
        interrupted.future,
      ]);
    } finally {
      detach();
      detachSkip();
      detachStop();
    }
    ledger.updateStep(
      peekStep,
      status: skipPeek.isCancelled ? AiStepStatus.skipped : AiStepStatus.done,
      detail: skipPeek.isCancelled
          ? '已跳过剩余预窥（保留已取得 $done 篇摘录）'
          : '已取得 ${sources.where((s) => s.cached).length}/$count 篇摘录',
      canSkip: false,
    );
    cancelToken.check();
    if (read.isEmpty && sources.isEmpty) throw StateError('该日期缺少帖子和阅读记录');
    final prompt = await request.prompts.resolve(
      AiPromptKey.dailyRecap,
      variables: editionVariables(dateKey, topics),
    );
    final title = read.isEmpty ? '昨日未上线 · 社区精华补课' : '流式撰写昨日回顾';
    report(
      4,
      .65,
      title,
      '已整理 ${read.length} 篇已读、${sources.length} 篇候选 · 已取得 ${sources.where((s) => s.cached).length}/$count 篇摘录',
    );
    final nl = String.fromCharCode(10);
    final userMaterial = [
      title,
      '回顾目标日期：$dateKey（以下已完整提供该日期的阅读足迹、追更提醒与候选遗珠，切勿将此日期再减一天，也无需重复查询 $dateKey 的阅读足迹）',
      '已读材料（$dateKey · 共 ${read.length} 篇）',
      if (read.isEmpty)
        '（该日期无阅读足迹）'
      else
        numberedSources(source.intelligence.catalog, read),
      '追更：${alerts.isEmpty ? "无" : alerts.map((s) => "${s.title} +${s.deltaReplies}").join("、")}',
      '候选遗珠（共 ${sources.length} 篇，前 $count 篇已附首楼摘录，其余可通过 sh 查阅 /threads/<tid>/op.md 或 forum_sync 补看正文）',
      numberedSources(
        source.intelligence.catalog,
        sources,
        start: read.length + 1,
      ),
    ].join(nl);
    final streamProgress = EditionStreamProgress(
      title: '流式撰写昨日回顾',
      step: 4,
      start: .65,
      onProgress: onProgress,
      onText: onTextDelta,
    );

    String finalText;
    List<AiCitationSource> webCitations = const <AiCitationSource>[];
    String auditSummary;
    List<AiStepEntry> ledgerSteps;
    int ledgerElapsedMs;

    if (request.provider is GenkitCapableProvider &&
        (agentForum != null || webSearchEnabled)) {
      final collector = AiCitationCollector();
      final threadAliases = <String, String>{
        ...registerEditionSources(
          source.intelligence.catalog,
          collector,
          read,
          start: 1,
        ),
        ...registerEditionSources(
          source.intelligence.catalog,
          collector,
          sources,
          start: read.length + 1,
        ),
      };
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
              focus: ForumVfsFocus(taskTitle: title, dateKey: dateKey),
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
        AiFeature.dailyRecap,
        systemPrompt: agentSystemPrompt,
        messages: <LlmMessage>[LlmMessage.user(userMaterial)],
        tools: tools,
        maxTurns: 5,
        webSearchEnabled: webSearchEnabled,
        citationCollector: collector,
        ledgerController: ledger,
        cancelToken: cancelToken,
        onToolSkipRequested: (_) => skipPeek.isCancelled,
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
        title: title,
      );
      final result = await request.stream(
        source.siteId,
        AiFeature.dailyRecap,
        [LlmMessage.system(prompt.text), LlmMessage.user(userMaterial)],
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
      read: read,
      sources: sources,
      alerts: alerts,
      stats: readingStats(read, seconds),
      webCitations: webCitations,
      auditSummary: auditSummary,
      steps: ledgerSteps,
      elapsedMs: ledgerElapsedMs,
    );
    cancelToken.check();
    await store.save(edition);
    report(4, 1, '回顾已归档', '已完成 1/1 份回顾');
    return edition;
  }
}
