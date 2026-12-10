import 'dart:async';
import 'dart:convert';

import 'package:forum_core/forum_core.dart';

import 'agent_tools.dart';
import 'citations.dart';
import 'editorial_request.dart';
import 'followup_stream_filter.dart';
import 'intelligence_source.dart';
import 'living_artifact.dart';
import 'llm_provider.dart';
import 'llm_trace.dart';
import 'openai_compatible_provider.dart';
import 'prompt_registry.dart';
import 'step_ledger.dart';
import 'stores.dart';
import 'web_search_policy.dart';
import 'vfs/forum_vfs.dart';
import 'vfs/vfs_toolset.dart';
import 'web_tools.dart';

/// Unified AI-Native Forum Research Agent powering:
/// - Today's Live Chronicle incremental updates (`runDailyDelta`)
/// - Historical Daily Chronicle & conditional Personal Recap (`runHistoricalDaily`)
/// - Deep Living Dossier research & pinned continuous refresh (`runDossierResearch` / `refreshLivingDossier`)
/// - Grounded Artifact Follow-up Q&A & Global Forum Ask (`askArtifact` / `askForumGlobal`)
/// - Obsidian-compatible Markdown export (`exportArtifactToMarkdown`)
class ForumResearchAgent {
  ForumResearchAgent({
    required this.request,
    required this.store,
    required this.forum,
    this.prompts = const PromptRegistry(),
    this.clock = DateTime.now,
    this.webSearchEngine,
    this.urlFetcher,
  });

  final EditorialRequest request;
  final LivingArtifactStore store;
  final AgentForumContext forum;
  final PromptRegistry prompts;
  final DateTime Function() clock;
  final ClientWebSearchEngine? webSearchEngine;
  final ExternalUrlFetcher? urlFetcher;

  String? get _explicitEffortLabel {
    final p = request.provider;
    if (p is OpenAiCompatibleProvider &&
        p.reasoningEffort != LlmReasoningEffort.auto) {
      return p.reasoningEffort.shortLabel;
    }
    return null;
  }

  /// Runs an incremental update for today's Daily Chronicle (`daily:<today>`)
  /// using the 2-stage Triage-to-Editorial Funnel (Plan B):
  /// - Stage 0 (zero-token): syncs all intelligence boards, runs `getBoardDelta`
  ///   with `prevMaxTid` & cross-edition reply-count dedup, and builds the full
  ///   deduplicated candidate catalog.
  /// - Stage 1 (semantic triage, 100% title coverage): compacts all candidates
  ///   (sharded by board when > 150) and asks `dailyTriage` for JSON selection +
  ///   deep-read targets + clusters, with deterministic local fallback on parse
  ///   errors.
  /// - Stage 2 (deep read & editorial prose): hands the shortlisted candidates
  ///   and clusters to the chief-editor agent (`dailyDelta`) under the same
  ///   parent `AiRunTrace` (`runId`) and persists both the edition and the
  ///   zero-token `scannedCatalog`.
  Future<LivingArtifact> runDailyDelta({
    String? dateKey,
    bool webSearchEnabled = false,
    LlmCancelToken? cancelToken,
    StepLedgerCallback? onLedger,
    void Function(String delta)? onDelta,
    bool Function(String toolName)? onToolSkipRequested,
  }) async {
    final token = cancelToken ?? LlmCancelToken();
    token.check();

    final nowLocal = clock().toLocal();
    final targetDate = dateKey ?? localDateKey(nowLocal);
    final artifactId = LivingArtifact.dailyId(targetDate);
    final existing = await store.load(forum.siteId, artifactId);
    final nowMs = nowLocal.toUtc().millisecondsSinceEpoch;

    final prevWatermarkMs = existing != null && existing.watermarkMs > 0
        ? existing.watermarkMs
        : nowLocal
              .subtract(const Duration(hours: 12))
              .toUtc()
              .millisecondsSinceEpoch;
    final fromLocal = DateTime.fromMillisecondsSinceEpoch(
      prevWatermarkMs,
      isUtc: true,
    ).toLocal();
    final windowLabel =
        '${_hm(fromLocal)} → ${_hm(nowLocal)} · ${_periodLabel(nowLocal.hour)}增量';

    final pinnedDossiers = await store.listPinnedDossiers(forum.siteId);
    final pinnedList = pinnedDossiers.isEmpty
        ? '（暂无持续追踪专题）'
        : pinnedDossiers.map((d) => '- ${d.title}：${d.brief}').join('\n');

    final prevMaxTid = existing?.watermarkMaxTid;
    final prevReportedReplies = _extractPreviouslyReportedReplyCounts(existing);

    final effortLabel = _explicitEffortLabel;
    final ledger = AiStepLedgerController(
      onSnapshot: onLedger,
      effortLabel: effortLabel,
    );
    final genkitProvider = request.provider is GenkitCapableProvider
        ? request.provider as GenkitCapableProvider
        : null;
    final runTrace = AiRunTraceController(
      observer: genkitProvider?.traceObserver,
      runId: generateAiRunId(prefix: AiFeature.dailyChronicle.name),
      feature: AiFeature.dailyChronicle.name,
      title: '今日活版增量 · ${_hm(nowLocal)}',
      model: request.model,
      scrub: request.provider is OpenAiCompatibleProvider
          ? (request.provider as OpenAiCompatibleProvider).redactSecrets
          : null,
    );

    try {
      // ---- Stage 0: Zero-Token High-Recall Board Delta Scan ----
      final scanWatch = Stopwatch()..start();
      final scanStartedAt = DateTime.now().toUtc();
      final scanStepId = ledger.startStep(
        phase: AiRunPhase.tooling,
        title: '正在同步并扫描版块增量',
        detail: '拉取各版块时间窗发帖与热帖目录…',
        toolName: 'forum_sync',
      );
      final delta = await forum.getBoardDelta(
        since: DateTime.fromMillisecondsSinceEpoch(
          prevWatermarkMs,
          isUtc: true,
        ),
        minVelocity: 1.5,
        prevMaxTid: prevMaxTid,
        previouslyReportedReplyCounts: prevReportedReplies,
        limit: 250,
        cancelToken: token,
      );
      scanWatch.stop();

      final candidates = _buildDeltaCandidates(delta);
      final scanSummary =
          '扫入 ${delta.totalScanned} 帖 · 真新 ${delta.totalNew} · 飙升 ${delta.totalSurging} · 追更 ${delta.totalUpdatedRead}${delta.offlineDegraded ? '（离线快照）' : ''}';
      ledger.updateStep(
        scanStepId,
        status: AiStepStatus.done,
        detail: scanSummary,
        durationMs: scanWatch.elapsedMilliseconds,
        artifacts: <String>[
          '扫入 ${delta.totalScanned}',
          '真新 ${delta.totalNew}',
          '飙升 ${delta.totalSurging}',
          '追更 ${delta.totalUpdatedRead}',
        ],
      );
      runTrace.recordStage(
        name: 'Stage 0 · 本地增量扫描',
        durationMs: scanWatch.elapsedMilliseconds,
        status: 'ok',
        summary: scanSummary,
        startedAt: scanStartedAt,
        metrics: <String, Object?>{
          'totalScanned': delta.totalScanned,
          'totalNew': delta.totalNew,
          'totalSurging': delta.totalSurging,
          'totalUpdatedRead': delta.totalUpdatedRead,
          'candidatesCount': candidates.length,
          'offlineDegraded': delta.offlineDegraded,
          'prevMaxTid': prevMaxTid,
          'maxObservedTid': delta.maxObservedTid,
        },
      );

      final latestMaxTid = _maxTidOf(prevMaxTid, delta.maxObservedTid);

      // Short-circuit cleanly when zero new/surging/updated threads exist.
      if (candidates.isEmpty) {
        final quietMd =
            '### [平稳观察] 本时段暂无显著新增或异动\n'
            '截至 ${_hm(nowLocal)}，各关注版块自 ${_hm(fromLocal)} 起未监测到新的发帖、显著飙升讨论或已读帖新动态。';
        onDelta?.call(quietMd);
        ledger.complete(receiptSummary: '零异动直出 · $scanSummary');
        runTrace.finish(status: 'completed', finalOutputPreview: quietMd);

        final quietEntry = TimelineDeltaEntry(
          id: 'delta_$nowMs',
          windowLabel: windowLabel,
          createdAtMs: nowMs,
          watermarkFromMs: prevWatermarkMs,
          watermarkToMs: nowMs,
          markdown: quietMd,
          items: parseTimelineItems(quietMd),
          steps: ledger.snapshot.steps,
          elapsedMs: ledger.snapshot.elapsedMs,
          auditSummary: ledger.snapshot.buildReceiptSummary(),
          model: request.model,
          scannedCatalog: const <DeltaCatalogEntry>[],
          runId: runTrace.runId,
        );
        final updatedQuiet = LivingArtifact(
          siteId: forum.siteId,
          id: artifactId,
          kind: LivingArtifactKind.daily,
          dateKey: targetDate,
          title: existing?.title ?? '今日活版时间轴',
          brief: existing?.brief ?? '',
          boardScope: existing?.boardScope ?? const BoardScope.all(),
          pinned: false,
          watermarkMs: nowMs,
          unreadDeltaCount: 0,
          payload: (existing?.payload ?? const LivingArtifactPayload())
              .copyWith(
                timelineEntries: <TimelineDeltaEntry>[
                  quietEntry,
                  ...(existing?.payload.timelineEntries ??
                      const <TimelineDeltaEntry>[]),
                ],
                model: request.model,
                watermarkMaxTid: latestMaxTid,
              ),
          qaTurns: existing?.qaTurns ?? const <ArtifactQaTurn>[],
          promptHash: existing?.promptHash ?? '',
          createdAtMs: existing?.createdAtMs ?? nowMs,
          updatedAtMs: nowMs,
        );
        await store.save(updatedQuiet);
        return updatedQuiet;
      }

      // Pre-register every candidate in the citation collector so [T#] tags stay
      // 100% consistent across Stage 1, Stage 2, and tool calls.
      final preCollector = AiCitationCollector();
      final threadAliases = <String, String>{};
      final tagByThreadId = <String, String>{};
      final candidateById = <String, _DeltaCandidate>{};
      for (final c in candidates) {
        final cite = preCollector.registerThread(
          threadId: c.thread.id,
          title: c.thread.title,
          meta: forum.catalog.label(c.thread.boardId),
        );
        threadAliases[cite.key] = c.thread.id;
        tagByThreadId[c.thread.id] = cite.key;
        candidateById[c.thread.id] = c;
      }

      // ---- Stage 1: Semantic Triage (100% Title Coverage) ----
      token.check();
      final triageWatch = Stopwatch()..start();
      final triageStartedAt = DateTime.now().toUtc();
      final newCountForLabel = delta.totalNew > 0
          ? delta.totalNew
          : candidates.length;
      final triageStepTitle = delta.totalNew > 0
          ? '正在对全部 $newCountForLabel 篇新帖进行语义初筛'
          : '正在对全部 ${candidates.length} 篇候选帖进行语义初筛';
      final triageStepId = ledger.startStep(
        phase: AiRunPhase.tooling,
        title: triageStepTitle,
        detail: '共 ${candidates.length} 篇候选进入初筛漏斗…',
      );

      final triage = await _runDailyTriage(
        targetDate: targetDate,
        windowLabel: windowLabel,
        pinnedList: pinnedList,
        candidates: candidates,
        tagByThreadId: tagByThreadId,
        runTrace: runTrace,
        cancelToken: token,
      );
      triageWatch.stop();

      final triageDetail =
          '已从 ${candidates.length} 篇候选中精选 ${triage.selectedIds.length} 篇，锁定 ${triage.deepReadIds.length} 篇深读${triage.fellBackToHeuristic ? '（本地启发式兜底）' : ''}';
      ledger.updateStep(
        triageStepId,
        status: AiStepStatus.done,
        detail: triageDetail,
        durationMs: triageWatch.elapsedMilliseconds,
        artifacts: <String>[
          '候选 ${candidates.length}',
          '精选 ${triage.selectedIds.length}',
          '深读 ${triage.deepReadIds.length}',
        ],
      );
      runTrace.recordStage(
        name: 'Stage 1 · 全量语义粗筛',
        durationMs: triageWatch.elapsedMilliseconds,
        status: triage.fellBackToHeuristic ? 'fallback' : 'ok',
        summary: triageDetail,
        startedAt: triageStartedAt,
        metrics: <String, Object?>{
          'candidateCount': candidates.length,
          'shardCount': triage.shardCount,
          'selectedCount': triage.selectedIds.length,
          'deepReadCount': triage.deepReadIds.length,
          'clusterCount': triage.clusters.length,
          'fallback': triage.fellBackToHeuristic,
        },
      );

      // ---- Stage 2: Deep Read & Chief Editor Synthesis ----
      token.check();
      final resolvedPrompt = await prompts.resolve(
        AiPromptKey.dailyDelta,
        variables: <String, String>{
          'date': targetDate,
          'watchlist_topics': pinnedList,
        },
      );

      final shortlisted = <String>[
        for (final id in triage.selectedIds)
          if (candidateById.containsKey(id)) id,
      ];
      final deepReadSet = triage.deepReadIds.toSet();
      final shortlistLines = <String>[
        for (final id in shortlisted)
          () {
            final c = candidateById[id]!;
            final line = formatCompactDeltaLine(
              tag: tagByThreadId[id]!,
              thread: c.thread,
              bucketLabel: c.bucketLabel,
              repliesPerHour: c.repliesPerHour,
              deltaReplies: c.deltaReplies,
              alreadyReported: c.alreadyReported,
            );
            return deepReadSet.contains(id) ? '$line ★建议深读' : line;
          }(),
      ].join('\n');

      final clusterLines = triage.clusters.isEmpty
          ? '（无额外聚类建议，请按信息密度自行编排）'
          : triage.clusters
                .map((cl) {
                  final tags = cl.ids
                      .map((id) => tagByThreadId[id] ?? id)
                      .map((t) => '[$t]')
                      .join(' ');
                  return '- **${cl.topic}** $tags：${cl.reason}';
                })
                .join('\n');

      final deepReadTags = triage.deepReadIds
          .where(candidateById.containsKey)
          .map((id) => '[${tagByThreadId[id]}] (thread_id=$id)')
          .join('、');

      final stage2Watch = Stopwatch()..start();
      final stage2StartedAt = DateTime.now().toUtc();
      final run = await _executeAgent(
        feature: AiFeature.dailyChronicle,
        basePrompt: resolvedPrompt.text,
        userMessage:
            '目标刊期：$targetDate\n'
            '增量时间窗：$windowLabel（since_ts=${prevWatermarkMs ~/ 1000}）\n'
            '本轮全量扫描统计：$scanSummary\n'
            '持续追踪专题清单：\n$pinnedList\n\n'
            '【Stage 1 语义粗筛精选清单（共 ${shortlisted.length} 篇）】\n'
            '$shortlistLines\n\n'
            '【优先深读建议】\n'
            '${deepReadTags.isEmpty ? '按需挑选最有反转/行情争议的帖子深读' : deepReadTags}\n\n'
            '【粗聚类参考】\n'
            '$clusterLines\n\n'
            '请重点针对上述标记「★建议深读」或存在悬念/价格/争议的帖子，先通过 sh 读取 /threads/<tid>/{op,posts}.md 或 sql 查询 v_posts，缓存缺失时调用 forum_sync(action="fetch_thread", mode="delta"|"peek") 核实正文与最新回复，'
            '必要时查阅 /memory/ 或 v_artifacts 联动持续追踪专题，最后以精炼报刊语风流式输出本期增量条目（务必保留精确 [T#] 引用）。',
        webSearchEnabled: webSearchEnabled,
        cancelToken: token,
        onLedger: onLedger,
        onDelta: onDelta,
        onToolSkipRequested: onToolSkipRequested,
        initialCollector: preCollector,
        threadAliases: threadAliases,
        ledgerController: ledger,
        runTraceController: runTrace,
        stageLabel: 'Stage 2 · 深读成稿',
        focus: ForumVfsFocus(
          taskTitle: '今日增量日报 · $targetDate',
          dateKey: targetDate,
          candidatesTsv: _buildCandidatesTsv(
            shortlisted,
            candidateById,
            tagByThreadId,
            deepReadSet,
          ),
        ),
      );
      stage2Watch.stop();
      runTrace.recordStage(
        name: 'Stage 2 · 精准深读与成稿',
        durationMs: stage2Watch.elapsedMilliseconds,
        status: 'ok',
        summary: '产出 ${parseTimelineItems(run.body).length} 条简报',
        startedAt: stage2StartedAt,
      );

      final parsedItems = parseTimelineItems(run.body);
      final referencedKeys = <String>{
        for (final m in RegExp(
          r'\[(?:¶\s*)?(T\d+)(?:[·•#][^\]\s]*)?\]',
        ).allMatches(run.body))
          m.group(1)!,
        for (final item in parsedItems) ...item.citationKeys,
      };
      final keyToThreadId = <String, String>{
        ...threadAliases,
        for (final c in run.citations)
          if (c.threadId != null && c.threadId!.isNotEmpty) c.key: c.threadId!,
      };
      final featuredThreadIds = <String>{
        for (final k in referencedKeys)
          if (keyToThreadId[k] != null) keyToThreadId[k]!,
      };
      if (featuredThreadIds.isEmpty) {
        for (final id in shortlisted) {
          final t = candidateById[id]?.thread;
          if (t != null &&
              t.title.length >= 4 &&
              run.body.contains(
                t.title.substring(0, t.title.length.clamp(0, 8)),
              )) {
            featuredThreadIds.add(id);
          }
        }
      }

      final scannedCatalog = <DeltaCatalogEntry>[
        for (final c in candidates)
          DeltaCatalogEntry(
            threadId: c.thread.id,
            boardId: c.thread.boardId,
            title: c.thread.title,
            replyCount: c.thread.replyCount,
            viewCount: c.thread.viewCount,
            authorName: c.thread.authorName,
            createdDateMs: c.thread.createdDate.toUtc().millisecondsSinceEpoch,
            bucket: c.catalogBucket,
            featured: featuredThreadIds.contains(c.thread.id),
            priceText: c.thread.tradeSignal?.priceText,
            repliesPerHour: c.repliesPerHour,
            deltaReplies: c.deltaReplies,
          ),
      ];

      final replyCountByThreadId = <String, int>{
        for (final c in candidates) c.thread.id: c.thread.replyCount,
      };
      final boardIdByThreadId = <String, String>{
        for (final c in candidates) c.thread.id: c.thread.boardId,
      };

      final relevantCitations = run.citations
          .where(
            (c) =>
                c.kind == AiCitationKind.web ||
                referencedKeys.contains(c.key) ||
                (c.threadId != null && featuredThreadIds.contains(c.threadId)),
          )
          .toList();

      final newEntry = TimelineDeltaEntry(
        id: 'delta_$nowMs',
        windowLabel: windowLabel,
        createdAtMs: nowMs,
        watermarkFromMs: prevWatermarkMs,
        watermarkToMs: nowMs,
        markdown: run.body,
        items: parsedItems,
        citations: relevantCitations
            .where((c) => c.kind != AiCitationKind.web)
            .toList(),
        webCitations: relevantCitations
            .where((c) => c.kind == AiCitationKind.web)
            .toList(),
        steps: run.ledger.steps,
        elapsedMs: run.ledger.elapsedMs,
        auditSummary: run.ledger.buildReceiptSummary(),
        model: request.model,
        scannedCatalog: scannedCatalog,
        runId: runTrace.runId,
      );

      final mergedSources = _mergeArtifactSources(
        existing?.payload.sources ?? const <ArtifactSourceEntry>[],
        relevantCitations,
        userReadThreadIds: const <String>{},
        replyCountByThreadId: replyCountByThreadId,
        boardIdByThreadId: boardIdByThreadId,
      );

      final updated = LivingArtifact(
        siteId: forum.siteId,
        id: artifactId,
        kind: LivingArtifactKind.daily,
        dateKey: targetDate,
        title: existing?.title ?? '今日活版时间轴',
        brief: existing?.brief ?? '',
        boardScope: existing?.boardScope ?? const BoardScope.all(),
        pinned: false,
        watermarkMs: nowMs,
        unreadDeltaCount: 0,
        payload: (existing?.payload ?? const LivingArtifactPayload()).copyWith(
          timelineEntries: <TimelineDeltaEntry>[
            newEntry,
            ...(existing?.payload.timelineEntries ??
                const <TimelineDeltaEntry>[]),
          ],
          sources: mergedSources,
          suggestedFollowups: run.followups.isNotEmpty
              ? run.followups
              : (existing?.payload.suggestedFollowups ?? const <String>[]),
          model: request.model,
          watermarkMaxTid: latestMaxTid,
        ),
        qaTurns: existing?.qaTurns ?? const <ArtifactQaTurn>[],
        promptHash: resolvedPrompt.promptHash,
        createdAtMs: existing?.createdAtMs ?? nowMs,
        updatedAtMs: nowMs,
      );
      await store.save(updated);

      runTrace.finish(status: 'completed', finalOutputPreview: run.body);

      // Lightly cross-link any pinned dossiers whose title/keywords appear in the new delta.
      await _updatePinnedDossiersFromDelta(pinnedDossiers, parsedItems, nowMs);
      return updated;
    } catch (e) {
      runTrace.finish(
        status: e is LlmCancelledException ? 'cancelled' : 'error',
        error: e,
      );
      rethrow;
    }
  }

  /// Generates or refreshes a historical day's Daily Chronicle (`daily:<dateKey>`).
  /// Always produces a timeline entry with its independent trajectory; when
  /// local reading footprint for [dateKey] is non-empty, also builds & persists
  /// the structured [PersonalRecapPayload] (stats, AI summary, followup cards,
  /// missed gems, and raw footprint ledger).
  Future<LivingArtifact> runHistoricalDaily({
    required String dateKey,
    bool webSearchEnabled = false,
    LlmCancelToken? cancelToken,
    StepLedgerCallback? onLedger,
    void Function(String delta)? onDelta,
    bool Function(String toolName)? onToolSkipRequested,
  }) async {
    final nowMs = clock().toUtc().millisecondsSinceEpoch;
    final artifactId = LivingArtifact.dailyId(dateKey);
    final existing = await store.load(forum.siteId, artifactId);

    final fp = await forum.readingFootprint(dateKey, minReplyDelta: 5);
    final hasFootprint = fp.reads.isNotEmpty;
    final readThreadIds = fp.reads.map((r) => r.source.threadId).toSet();

    final dayStart = DateTime.parse(dateKey);
    final fromMs = dayStart.toUtc().millisecondsSinceEpoch;
    final toMs = dayStart
        .add(const Duration(hours: 23, minutes: 59))
        .toUtc()
        .millisecondsSinceEpoch;

    final resolvedTimelinePrompt = await prompts.resolve(
      AiPromptKey.dailyDelta,
      variables: <String, String>{'date': dateKey, 'watchlist_topics': ''},
    );

    final timelineRun = await _executeAgent(
      feature: AiFeature.dailyChronicle,
      basePrompt: resolvedTimelinePrompt.text,
      userMessage:
          '目标历史日期：$dateKey（补课归档版）\n'
          '请整理 $dateKey 社区最具代表性的讨论与热点进展（可用 sql 查询 v_threads / v_posts，并用 sh 读取 /threads/<tid>/{op,posts}.md，缓存缺失时调用 forum_sync 补齐），'
          '每条使用 `### [标签] 标题` 并附带 [T#] 引用。',
      webSearchEnabled: webSearchEnabled,
      cancelToken: cancelToken,
      onLedger: onLedger,
      onDelta: onDelta,
      onToolSkipRequested: onToolSkipRequested,
      runTitle: '$dateKey 历史日报',
      focus: ForumVfsFocus(taskTitle: '$dateKey 历史日报', dateKey: dateKey),
    );

    final timelineEntry = TimelineDeltaEntry(
      id: 'hist_${dateKey}_$nowMs',
      windowLabel: '$dateKey · 全日精编',
      createdAtMs: nowMs,
      watermarkFromMs: fromMs,
      watermarkToMs: toMs,
      markdown: timelineRun.body,
      items: parseTimelineItems(timelineRun.body),
      citations: timelineRun.citations
          .where((c) => c.kind != AiCitationKind.web)
          .toList(),
      webCitations: timelineRun.citations
          .where((c) => c.kind == AiCitationKind.web)
          .toList(),
      steps: timelineRun.ledger.steps,
      elapsedMs: timelineRun.ledger.elapsedMs,
      auditSummary: timelineRun.ledger.buildReceiptSummary(),
      model: request.model,
      runId: timelineRun.runId,
    );

    PersonalRecapPayload? recapPayload;
    final allCitations = <AiCitationSource>[...timelineRun.citations];

    if (hasFootprint) {
      final boardDist = <String, int>{};
      final rawFootprints = <RecapFootprintEntry>[];
      final alertDeltaById = <String, int>{
        for (final a in fp.alerts) a.thread.id: a.delta,
      };
      final threadAliases = <String, String>{};
      final preCitations = AiCitationCollector();

      for (var i = 0; i < fp.reads.length; i++) {
        final r = fp.reads[i];
        final boardKey = r.source.boardId.isEmpty
            ? 'unknown'
            : r.source.boardId;
        boardDist[boardKey] = (boardDist[boardKey] ?? 0) + 1;
        final cite = preCitations.registerThread(
          threadId: r.source.threadId,
          title: r.source.title,
          excerpt: r.source.excerpt,
          meta: forum.catalog.label(r.source.boardId),
        );
        threadAliases[cite.key] = r.source.threadId;
        rawFootprints.add(
          RecapFootprintEntry(
            threadId: r.source.threadId,
            boardId: r.source.boardId,
            title: r.source.title,
            lastReadPostId: r.source.lastReadPostId,
            replyDelta: alertDeltaById[r.source.threadId] ?? 0,
            citationKey: cite.key,
          ),
        );
      }

      final readLines = [
        for (var i = 0; i < fp.reads.length; i++)
          '- [T${i + 1}] (thread_id=${fp.reads[i].source.threadId}) ${fp.reads[i].source.title}'
              '${alertDeltaById[fp.reads[i].source.threadId] != null ? '（+ ${alertDeltaById[fp.reads[i].source.threadId]} 条新回）' : ''}',
      ].join('\n');

      final resolvedRecapPrompt = await prompts.resolve(
        AiPromptKey.dailyPersonalRecap,
        variables: <String, String>{'date': dateKey, 'watchlist_topics': ''},
      );

      final recapRun = await _executeAgent(
        feature: AiFeature.dailyRecap,
        basePrompt: resolvedRecapPrompt.text,
        userMessage:
            '回顾目标日期：$dateKey\n'
            '当日阅读统计：共读 ${fp.reads.length} 篇，有效阅读 ${fp.activeSeconds ~/ 60} 分钟。\n'
            '已读足迹清单：\n$readLines\n\n'
            '请对有新回复的已读帖按需用 sh 查阅 /threads/<tid>/posts.md（缓存缺失时调用 forum_sync(action="fetch_thread", mode="delta")）提炼看完后的剧情续报，并结合当日活跃讨论推荐 2–3 篇未读遗珠。',
        webSearchEnabled: webSearchEnabled,
        cancelToken: cancelToken,
        onLedger: onLedger,
        onToolSkipRequested: onToolSkipRequested,
        initialCollector: preCitations,
        threadAliases: threadAliases,
        focus: ForumVfsFocus(taskTitle: '$dateKey 个人回顾', dateKey: dateKey),
      );
      allCitations.addAll(recapRun.citations);

      final followups = <RecapFollowupCard>[
        for (final a in fp.alerts.take(6))
          RecapFollowupCard(
            threadId: a.thread.id,
            boardId: a.thread.boardId,
            title: a.thread.title,
            deltaReplies: a.delta,
            summary: _extractSectionExcerptForThread(
              recapRun.body,
              a.thread.title,
              fallback: '你上次看完后新增 ${a.delta} 条讨论，点击续读最新进展。',
            ),
            lastReadPostId: fp.reads
                .where((r) => r.source.threadId == a.thread.id)
                .firstOrNull
                ?.source
                .lastReadPostId,
            citationKey: preCitations.sources
                .where((c) => c.threadId == a.thread.id)
                .firstOrNull
                ?.key,
          ),
      ];

      final missedGems = <RecapMissedGemCard>[];
      for (final c in recapRun.citations) {
        if (c.kind != AiCitationKind.thread || c.threadId == null) continue;
        if (readThreadIds.contains(c.threadId)) continue;
        if (missedGems.any((m) => m.threadId == c.threadId)) continue;
        missedGems.add(
          RecapMissedGemCard(
            threadId: c.threadId!,
            boardId: '',
            title: c.title,
            reason: c.excerpt.isNotEmpty ? c.excerpt : '当日高信噪比未读讨论',
            citationKey: c.key,
          ),
        );
        if (missedGems.length >= 3) break;
      }

      recapPayload = PersonalRecapPayload(
        readCount: fp.reads.length,
        activeSeconds: fp.activeSeconds,
        boardDistribution: boardDist,
        summaryMd: recapRun.body,
        followups: followups,
        missedGems: missedGems,
        rawFootprints: rawFootprints,
        steps: recapRun.ledger.steps,
        elapsedMs: recapRun.ledger.elapsedMs,
        auditSummary: recapRun.ledger.buildReceiptSummary(),
      );
    }

    final mergedSources = _mergeArtifactSources(
      existing?.payload.sources ?? const <ArtifactSourceEntry>[],
      allCitations,
      userReadThreadIds: readThreadIds,
    );

    final updated = LivingArtifact(
      siteId: forum.siteId,
      id: artifactId,
      kind: LivingArtifactKind.daily,
      dateKey: dateKey,
      title: '$dateKey 活版时间轴',
      boardScope: existing?.boardScope ?? const BoardScope.all(),
      watermarkMs: toMs,
      payload: (existing?.payload ?? const LivingArtifactPayload()).copyWith(
        timelineEntries: <TimelineDeltaEntry>[
          timelineEntry,
          ...(existing?.payload.timelineEntries ??
              const <TimelineDeltaEntry>[]),
        ],
        recap: recapPayload,
        clearRecap: !hasFootprint,
        sources: mergedSources,
        suggestedFollowups: timelineRun.followups,
        model: request.model,
      ),
      qaTurns: existing?.qaTurns ?? const <ArtifactQaTurn>[],
      promptHash: resolvedTimelinePrompt.promptHash,
      createdAtMs: existing?.createdAtMs ?? nowMs,
      updatedAtMs: nowMs,
    );
    await store.save(updated);
    return updated;
  }

  /// Creates and runs a brand-new Living Dossier research mission from a natural
  /// language [brief]. Enforces structured "核心研判 / 主流共识 / 少数派与反方亲历".
  Future<LivingArtifact> runDossierResearch({
    required String title,
    required String brief,
    bool pinned = false,
    BoardScope boardScope = const BoardScope.all(),
    bool webSearchEnabled = false,
    String? existingId,
    LlmCancelToken? cancelToken,
    StepLedgerCallback? onLedger,
    void Function(String delta)? onDelta,
    bool Function(String toolName)? onToolSkipRequested,
  }) async {
    final nowLocal = clock().toLocal();
    final nowMs = nowLocal.toUtc().millisecondsSinceEpoch;
    final id = existingId ?? 'dossier:$nowMs';
    final existing = existingId == null
        ? null
        : await store.load(forum.siteId, existingId);
    final resolvedPrompt = await prompts.resolve(
      AiPromptKey.dossierResearch,
      variables: <String, String>{
        'date': localDateKey(nowLocal),
        'watchlist_topics': title,
      },
    );

    final scopeDesc = boardScope.isAll
        ? '全站版块'
        : (boardScope.ids ?? const <String>{})
              .map(forum.catalog.label)
              .join('、');

    final run = await _executeAgent(
      feature: AiFeature.livingDossier,
      basePrompt: resolvedPrompt.text,
      userMessage:
          '专题标题：$title\n'
          '研究简报：$brief\n'
          '限定范围：$scopeDesc\n\n'
          '请先用 sql 查询 v_threads / v_posts / post_cache_fts / v_notes / v_highlights / v_artifacts 定位高价值长帖与历史记录，'
          '缓存不足时调用 forum_sync(action="search_remote"|"fetch_thread") 补齐，再用 sh 精读 /threads/<tid>/{op,posts}.md 与 /members/<uid>/ 核实一手亲历与正反方分歧，'
          '按「## 核心研判」「## 主流共识」「## 少数派与反方亲历」三节输出深度研报。',
      webSearchEnabled: webSearchEnabled,
      cancelToken: cancelToken,
      onLedger: onLedger,
      onDelta: onDelta,
      onToolSkipRequested: onToolSkipRequested,
      runTitle: '专题研究 · $title',
      focus: ForumVfsFocus(
        taskTitle: '专题研究 · $title',
        dateKey: localDateKey(nowLocal),
      ),
    );

    final sections = parseDossierSections(run.body);
    final sources = _mergeArtifactSources(
      existing?.payload.sources ?? const <ArtifactSourceEntry>[],
      run.citations,
      userReadThreadIds: const <String>{},
    );

    final artifact = LivingArtifact(
      siteId: forum.siteId,
      id: id,
      kind: LivingArtifactKind.dossier,
      title: title.trim().isEmpty ? '专题研究' : title.trim(),
      brief: brief.trim(),
      boardScope: boardScope,
      pinned: pinned,
      watermarkMs: nowMs,
      unreadDeltaCount: 0,
      payload: LivingArtifactPayload(
        summaryMd: sections.core,
        consensusMd: sections.consensus,
        minorityMd: sections.minority,
        sources: sources,
        suggestedFollowups: run.followups,
        steps: run.ledger.steps,
        elapsedMs: run.ledger.elapsedMs,
        auditSummary: run.ledger.buildReceiptSummary(),
        model: request.model,
      ),
      qaTurns: existing?.qaTurns ?? const <ArtifactQaTurn>[],
      promptHash: resolvedPrompt.promptHash,
      createdAtMs: existing?.createdAtMs ?? nowMs,
      updatedAtMs: nowMs,
    );
    await store.save(artifact);
    return artifact;
  }

  /// Incrementally refreshes an existing Living Dossier since its last `watermarkMs`.
  Future<LivingArtifact> refreshLivingDossier(
    LivingArtifact dossier, {
    bool webSearchEnabled = false,
    LlmCancelToken? cancelToken,
    StepLedgerCallback? onLedger,
    void Function(String delta)? onDelta,
    bool Function(String toolName)? onToolSkipRequested,
  }) async {
    final nowLocal = clock().toLocal();
    final nowMs = nowLocal.toUtc().millisecondsSinceEpoch;
    final sinceMs = dossier.watermarkMs > 0
        ? dossier.watermarkMs
        : nowLocal
              .subtract(const Duration(hours: 24))
              .toUtc()
              .millisecondsSinceEpoch;

    final resolvedPrompt = await prompts.resolve(
      AiPromptKey.dossierRefresh,
      variables: <String, String>{
        'date': localDateKey(nowLocal),
        'watchlist_topics': dossier.title,
      },
    );

    final run = await _executeAgent(
      feature: AiFeature.livingDossier,
      basePrompt: resolvedPrompt.text,
      userMessage:
          '追踪专题：${dossier.title}\n'
          '研究简报：${dossier.brief}\n'
          '上次水位线 Unix 秒：${sinceMs ~/ 1000}\n'
          '上次核心研判摘要：${_clip(dossier.payload.summaryMd, 600)}\n\n'
          '请检查水位线之后社区的新帖与跟帖变化，更新核心研判、主流共识与少数派亲历。',
      webSearchEnabled: webSearchEnabled,
      cancelToken: cancelToken,
      onLedger: onLedger,
      onDelta: onDelta,
      onToolSkipRequested: onToolSkipRequested,
      runTitle: '持续追踪 · ${dossier.title}',
      focus: ForumVfsFocus(
        taskTitle: '持续追踪 · ${dossier.title}',
        dateKey: localDateKey(nowLocal),
      ),
    );

    final sections = parseDossierSections(run.body);
    final deltaNote = _extractDeltaNote(run.body);
    final mergedSources = _mergeArtifactSources(
      dossier.payload.sources,
      run.citations,
      userReadThreadIds: const <String>{},
    );

    final updated = dossier.copyWith(
      watermarkMs: nowMs,
      unreadDeltaCount: 0,
      payload: dossier.payload.copyWith(
        summaryMd: sections.core,
        consensusMd: sections.consensus,
        minorityMd: sections.minority,
        deltaNote: deltaNote,
        sources: mergedSources,
        suggestedFollowups: run.followups.isNotEmpty
            ? run.followups
            : dossier.payload.suggestedFollowups,
        steps: run.ledger.steps,
        elapsedMs: run.ledger.elapsedMs,
        auditSummary: run.ledger.buildReceiptSummary(),
        model: request.model,
      ),
      promptHash: resolvedPrompt.promptHash,
      updatedAtMs: nowMs,
    );
    await store.save(updated);
    return updated;
  }

  /// Appends a grounded follow-up Q&A turn to an existing [LivingArtifact].
  Future<LivingArtifact> askArtifact({
    required LivingArtifact artifact,
    required String question,
    bool webSearchEnabled = false,
    LlmCancelToken? cancelToken,
    StepLedgerCallback? onLedger,
    void Function(String delta)? onDelta,
    bool Function(String toolName)? onToolSkipRequested,
  }) async {
    final trimmed = question.trim();
    if (trimmed.isEmpty) return artifact;
    final nowLocal = clock().toLocal();
    final nowMs = nowLocal.toUtc().millisecondsSinceEpoch;

    final resolvedPrompt = await prompts.resolve(
      AiPromptKey.forumGlobalQa,
      variables: <String, String>{'date': localDateKey(nowLocal)},
    );

    final preCollector = AiCitationCollector();
    final aliases = <String, String>{};
    for (final src in artifact.payload.sources) {
      if (src.threadId != null && src.threadId!.isNotEmpty) {
        preCollector.registerThread(
          threadId: src.threadId!,
          title: src.title,
          excerpt: src.excerpt,
          meta: src.meta,
          forcedKey: src.key.startsWith('T') ? src.key : null,
        );
        aliases[src.key] = src.threadId!;
      } else if (src.url != null && src.url!.isNotEmpty) {
        preCollector.registerWeb(
          url: src.url!,
          title: src.title,
          excerpt: src.excerpt,
          meta: src.meta,
        );
      }
    }

    final contextSummary = artifact.kind == LivingArtifactKind.daily
        ? artifact.payload.timelineEntries
              .take(3)
              .map((e) => '【${e.windowLabel}】\n${_clip(e.markdown, 600)}')
              .join('\n\n')
        : '${_clip(artifact.payload.summaryMd, 900)}\n${_clip(artifact.payload.consensusMd, 400)}\n${_clip(artifact.payload.minorityMd, 400)}';

    final historyMessages = <LlmMessage>[
      LlmMessage.user(
        '当前阅读档案：《${artifact.title}》\n'
        '档案摘要：\n$contextSummary\n'
        '已有引用来源：\n'
        '${artifact.payload.sources.take(15).map((s) => '- [${s.key}] ${s.title}${s.threadId != null ? ' (thread_id=${s.threadId})' : ''}').join('\n')}',
      ),
      for (final turn
          in artifact.qaTurns.reversed.take(4).toList().reversed) ...[
        LlmMessage.user(turn.question),
        LlmMessage.assistant(_clip(turn.answerMd, 500)),
      ],
      LlmMessage.user(trimmed),
    ];

    final run = await _executeAgentMessages(
      feature: AiFeature.forumGlobalQa,
      basePrompt: resolvedPrompt.text,
      messages: historyMessages,
      webSearchEnabled: webSearchEnabled,
      cancelToken: cancelToken,
      onLedger: onLedger,
      onDelta: onDelta,
      onToolSkipRequested: onToolSkipRequested,
      initialCollector: preCollector,
      threadAliases: aliases,
      focus: ForumVfsFocus(
        taskTitle: '追问档案 · ${artifact.title}',
        dateKey: localDateKey(nowLocal),
      ),
    );

    final turn = ArtifactQaTurn(
      id: 'qa_$nowMs',
      question: trimmed,
      answerMd: run.body,
      citations: run.citations,
      steps: run.ledger.steps,
      elapsedMs: run.ledger.elapsedMs,
      auditSummary: run.ledger.buildReceiptSummary(),
      model: request.model,
      createdAtMs: nowMs,
      isGlobalAsk: false,
    );

    final mergedSources = _mergeArtifactSources(
      artifact.payload.sources,
      run.citations,
      userReadThreadIds: const <String>{},
    );

    final updated = artifact.copyWith(
      payload: artifact.payload.copyWith(
        sources: mergedSources,
        suggestedFollowups: run.followups.isNotEmpty
            ? run.followups
            : artifact.payload.suggestedFollowups,
      ),
      qaTurns: <ArtifactQaTurn>[...artifact.qaTurns, turn],
      updatedAtMs: nowMs,
    );
    await store.save(updated);
    return updated;
  }

  /// Runs a global cross-forum ad-hoc question and returns an [LivingArtifact]
  /// (`kind == adHocQa`) that can be promoted directly into a permanent Dossier
  /// with zero data loss.
  Future<LivingArtifact> askForumGlobal({
    required String question,
    LivingArtifact? attachToArtifact,
    bool webSearchEnabled = false,
    LlmCancelToken? cancelToken,
    StepLedgerCallback? onLedger,
    void Function(String delta)? onDelta,
    bool Function(String toolName)? onToolSkipRequested,
  }) async {
    final trimmed = question.trim();
    final nowLocal = clock().toLocal();
    final nowMs = nowLocal.toUtc().millisecondsSinceEpoch;
    final resolvedPrompt = await prompts.resolve(
      AiPromptKey.forumGlobalQa,
      variables: <String, String>{'date': localDateKey(nowLocal)},
    );

    final run = await _executeAgent(
      feature: AiFeature.forumGlobalQa,
      basePrompt: resolvedPrompt.text,
      userMessage: trimmed,
      webSearchEnabled: webSearchEnabled,
      cancelToken: cancelToken,
      onLedger: onLedger,
      onDelta: onDelta,
      onToolSkipRequested: onToolSkipRequested,
      focus: ForumVfsFocus(taskTitle: '全站随手问', dateKey: localDateKey(nowLocal)),
    );

    final turn = ArtifactQaTurn(
      id: 'gqa_$nowMs',
      question: trimmed,
      answerMd: run.body,
      citations: run.citations,
      steps: run.ledger.steps,
      elapsedMs: run.ledger.elapsedMs,
      auditSummary: run.ledger.buildReceiptSummary(),
      model: request.model,
      createdAtMs: nowMs,
      isGlobalAsk: true,
    );

    if (attachToArtifact != null) {
      final updated = attachToArtifact.copyWith(
        payload: attachToArtifact.payload.copyWith(
          sources: _mergeArtifactSources(
            attachToArtifact.payload.sources,
            run.citations,
            userReadThreadIds: const <String>{},
          ),
          suggestedFollowups: run.followups.isNotEmpty
              ? run.followups
              : attachToArtifact.payload.suggestedFollowups,
        ),
        qaTurns: <ArtifactQaTurn>[...attachToArtifact.qaTurns, turn],
        updatedAtMs: nowMs,
      );
      await store.save(updated);
      return updated;
    }

    final qaArtifact = LivingArtifact(
      siteId: forum.siteId,
      id: 'qa:$nowMs',
      kind: LivingArtifactKind.adHocQa,
      title: _clip(trimmed, 24),
      brief: trimmed,
      watermarkMs: nowMs,
      payload: LivingArtifactPayload(
        summaryMd: run.body,
        sources: _mergeArtifactSources(
          const <ArtifactSourceEntry>[],
          run.citations,
          userReadThreadIds: const <String>{},
        ),
        suggestedFollowups: run.followups,
        steps: run.ledger.steps,
        elapsedMs: run.ledger.elapsedMs,
        auditSummary: run.ledger.buildReceiptSummary(),
        model: request.model,
      ),
      qaTurns: <ArtifactQaTurn>[turn],
      promptHash: resolvedPrompt.promptHash,
      createdAtMs: nowMs,
      updatedAtMs: nowMs,
    );
    await store.save(qaArtifact);
    return qaArtifact;
  }

  /// Generates or refreshes a Member Dossier AI Profile (`member:<userId>`)
  /// with zero-token Stage 0 pre-injection (profile cache + activity stats +
  /// top 15 `diverse` cross-thread representative posts pre-registered as
  /// `[P1]..[P15]`).
  ///
  /// - Short-circuits at zero tokens when local cached posts == 0 AND remote
  ///   authored threads == 0 (or unavailable).
  /// - Preserves any existing `qaTurns` and falls back cleanly on cancellation.
  Future<LivingArtifact> runMemberProfile({
    required String userId,
    required String username,
    bool webSearchEnabled = false,
    LlmCancelToken? cancelToken,
    StepLedgerCallback? onLedger,
    void Function(String delta)? onDelta,
    bool Function(String toolName)? onToolSkipRequested,
  }) async {
    final token = cancelToken ?? LlmCancelToken();
    token.check();

    final nowLocal = clock().toLocal();
    final nowMs = nowLocal.toUtc().millisecondsSinceEpoch;
    final artifactId = LivingArtifact.memberProfileId(userId);
    final existing = await store.load(forum.siteId, artifactId);
    final displayName = username.trim().isEmpty
        ? 'UID $userId'
        : username.trim();

    final ledger = AiStepLedgerController(
      onSnapshot: onLedger,
      effortLabel: _explicitEffortLabel,
    );
    final genkitProvider = request.provider is GenkitCapableProvider
        ? request.provider as GenkitCapableProvider
        : null;
    final runTrace = AiRunTraceController(
      observer: genkitProvider?.traceObserver,
      runId: generateAiRunId(prefix: AiFeature.memberProfile.name),
      feature: AiFeature.memberProfile.name,
      title: '人物画像 · $displayName',
      model: request.model,
      scrub: request.provider is OpenAiCompatibleProvider
          ? (request.provider as OpenAiCompatibleProvider).redactSecrets
          : null,
    );

    try {
      // ---- Stage 0: Zero-Token Local Stats + 15 Diverse Cross-Thread Samples ----
      final stageWatch = Stopwatch()..start();
      final stageStartedAt = DateTime.now().toUtc();
      final statsStepId = ledger.startStep(
        phase: AiRunPhase.tooling,
        title: '统计本地行为与抽样跨帖发言',
        detail: '读取 $displayName 的本地缓存发帖与回帖样本…',
        toolName: 'sql',
      );

      final stats = await forum.getUserActivityStats(userId);
      final preSamples = stats.cachedTotalPosts > 0
          ? await forum.getUserCachedPosts(
              userId,
              role: 'all',
              sort: 'diverse',
              limit: 15,
            )
          : const <AgentMemberCachedPost>[];

      var remoteAuthorThreads = const <UserThreadItem>[];
      if (stats.cachedTotalPosts == 0) {
        try {
          remoteAuthorThreads = await forum.getAuthorThreads(
            userId,
            limit: 10,
            cancelToken: token,
          );
        } catch (e) {
          if (e is LlmCancelledException) rethrow;
          remoteAuthorThreads = const <UserThreadItem>[];
        }
      }
      stageWatch.stop();

      final stageSummary = stats.cachedTotalPosts > 0
          ? '本地 ${stats.cachedTotalPosts} 条发言（${stats.starterOpCount} 主题 + ${stats.totalReplyCount} 回帖，跨 ${stats.distinctThreadCount} 帖）· 预抽样 ${preSamples.length} 条'
          : remoteAuthorThreads.isNotEmpty
          ? '本地 0 条缓存发言 · 远端检出 ${remoteAuthorThreads.length} 篇主题'
          : '本地 0 条缓存发言 · 远端无可用公开主题';
      ledger.updateStep(
        statsStepId,
        status: AiStepStatus.done,
        detail: stageSummary,
        durationMs: stageWatch.elapsedMilliseconds,
        artifacts: <String>[
          '${stats.cachedTotalPosts}条发言',
          '跨${stats.distinctThreadCount}帖',
          if (preSamples.isNotEmpty) '预抽样${preSamples.length}条',
        ],
      );
      runTrace.recordStage(
        name: 'Stage 0 · 本地零 Token 预注入',
        durationMs: stageWatch.elapsedMilliseconds,
        status: 'ok',
        summary: stageSummary,
        startedAt: stageStartedAt,
        metrics: <String, Object?>{
          'cachedTotalPosts': stats.cachedTotalPosts,
          'starterOpCount': stats.starterOpCount,
          'opReplyCount': stats.opReplyCount,
          'otherReplyCount': stats.otherReplyCount,
          'distinctThreadCount': stats.distinctThreadCount,
          'preInjectedCount': preSamples.length,
          'remoteThreadsFallbackCount': remoteAuthorThreads.length,
        },
      );

      // Edge degradation: 0 cached posts and no remote threads -> zero-token honest message
      if (stats.cachedTotalPosts == 0 && remoteAuthorThreads.isEmpty) {
        const emptyOneLiner = '暂无足够公开记录生成人物画像';
        final emptyMd =
            '> **一句话侧写**：$emptyOneLiner\n\n'
            '## 样本边界说明\n'
            '本地尚未缓存 $displayName（UID $userId）的发言记录，且当前未获取到远端公开主题列表，暂无足够公开记录生成画像。浏览包含该成员的帖子后再试即可自动收录样本。';
        onDelta?.call(emptyMd);
        ledger.complete(receiptSummary: '零样本短路 · 暂无足够公开记录');
        runTrace.finish(status: 'completed', finalOutputPreview: emptyMd);
        final emptyArtifact = LivingArtifact(
          siteId: forum.siteId,
          id: artifactId,
          kind: LivingArtifactKind.memberProfile,
          title: '$displayName · 人物画像',
          brief: userId,
          watermarkMs: 0,
          payload: LivingArtifactPayload(
            summaryMd: emptyMd,
            portraitOneLiner: emptyOneLiner,
            steps: ledger.snapshot.steps,
            elapsedMs: ledger.snapshot.elapsedMs,
            auditSummary: ledger.snapshot.buildReceiptSummary(),
            model: request.model,
          ),
          qaTurns: existing?.qaTurns ?? const <ArtifactQaTurn>[],
          promptHash: existing?.promptHash ?? '',
          createdAtMs: existing?.createdAtMs ?? nowMs,
          updatedAtMs: nowMs,
        );
        await store.save(emptyArtifact);
        return emptyArtifact;
      }

      // Pre-register [P1]..[P15] (and [T#] for threads) into AiCitationCollector
      final preCollector = AiCitationCollector();
      final aliases = <String, String>{};
      final sampleLines = StringBuffer();
      for (final p in preSamples) {
        final dateStr = _ymd(p.postedAt.toLocal());
        final roleTag = switch (p.role) {
          'starterOp' => '主题首楼',
          'opReply' => '楼主自回',
          _ => '他帖回帖',
        };
        final quoteLine =
            (p.quotedExcerpt != null && p.quotedExcerpt!.isNotEmpty)
            ? '↪ ${p.quotedAuthor != null ? '@${p.quotedAuthor}：' : ''}${p.quotedExcerpt}'
            : '';
        final citeExcerpt = quoteLine.isNotEmpty
            ? '$quoteLine\n${_clip(p.plainText, 220)}'
            : _clip(p.plainText, 240);
        final postCite = preCollector.registerMemberPost(
          postId: p.postId,
          threadId: p.threadId,
          threadTitle: p.threadTitle,
          floor: p.floor,
          excerpt: citeExcerpt,
          meta: '${p.boardName} · $roleTag · $dateStr',
        );
        final threadCite = preCollector.registerThread(
          threadId: p.threadId,
          title: p.threadTitle,
          excerpt: _clip(p.plainText, 140),
          meta: p.boardName,
        );
        aliases[threadCite.key] = p.threadId;
        sampleLines.writeln(
          '- [${postCite.key}] ([${threadCite.key}] thread_id=${p.threadId} · #${p.floor ?? '?'}楼 · $roleTag · ${p.boardName} · $dateStr · ${p.charCount}字) '
          '原帖《${p.threadTitle}》'
          '${quoteLine.isNotEmpty ? ' | $quoteLine' : ''}\n'
          '  正文：${_clip(p.plainText, 380)}',
        );
      }
      if (remoteAuthorThreads.isNotEmpty) {
        for (final t in remoteAuthorThreads) {
          final threadCite = preCollector.registerThread(
            threadId: t.threadId,
            title: t.title,
            excerpt: '${t.boardName} · ${t.replyCount} 回复',
            meta: '作者 $displayName 远端主题',
          );
          aliases[threadCite.key] = t.threadId;
          sampleLines.writeln(
            '- [${threadCite.key}] (thread_id=${t.threadId} · ${t.boardName} · ${t.replyCount}回/${t.viewCount}阅) 《${t.title}》',
          );
        }
      }

      final resolvedPrompt = await prompts.resolve(
        AiPromptKey.memberProfile,
        variables: <String, String>{'date': localDateKey(nowLocal)},
      );
      final sparseHint = stats.cachedTotalPosts < 5
          ? '\n注意：本地缓存样本偏少（仅 ${stats.cachedTotalPosts} 条）。请主动调用 forum_sync(action="fetch_author", user_id="$userId") 并批量 forum_sync(action="fetch_thread", thread_ids=[...]) 预窥 2–3 篇历史主题补充观察，并在「## 样本边界说明」中明确标注“样本偏少”。'
          : '\n提示：当前成员已挂载至 /current/member/（profile.md、posts.tsv、threads.tsv）；如发现明显专长或长文/争议线索，可用 sql 查询 v_posts（按 length(plain_text) DESC 或 post_cache_fts）并用 sh 查阅 /threads/<tid>/posts.md 核实上下文。';

      final userMessage = StringBuffer()
        ..writeln('目标坛友：$displayName（UID $userId）')
        ..writeln(_formatMemberStatsSummary(stats))
        ..writeln()
        ..writeln(
          preSamples.isNotEmpty
              ? '=== Stage 0 跨帖代表发言预注入（共 ${preSamples.length} 条，已登记 [P#]）==='
              : '=== Stage 0 远端主题目录（本地无缓存发言，已登记 [T#]）===',
        )
        ..write(sampleLines.toString())
        ..writeln(sparseHint);

      final run = await _executeAgentMessages(
        feature: AiFeature.memberProfile,
        basePrompt: resolvedPrompt.text,
        messages: <LlmMessage>[LlmMessage.user(userMessage.toString())],
        webSearchEnabled: webSearchEnabled,
        cancelToken: token,
        onLedger: onLedger,
        onDelta: onDelta,
        onToolSkipRequested: onToolSkipRequested,
        initialCollector: preCollector,
        threadAliases: aliases,
        ledgerController: ledger,
        runTraceController: runTrace,
        runTitle: '人物画像 · $displayName',
        stageLabel: 'Stage 1 · 人物志成稿',
        focus: ForumVfsFocus(
          taskTitle: '人物画像 · $displayName',
          dateKey: localDateKey(nowLocal),
          currentMemberId: userId,
        ),
      );
      runTrace.finish(status: 'completed', finalOutputPreview: run.body);

      final oneLiner = extractPortraitOneLiner(run.body);
      final sources = _mergeMemberProfileSources(
        const <ArtifactSourceEntry>[],
        run.citations,
      );

      final artifact = LivingArtifact(
        siteId: forum.siteId,
        id: artifactId,
        kind: LivingArtifactKind.memberProfile,
        title: '$displayName · 人物画像',
        brief: userId,
        watermarkMs: stats.latestCachedPostAtMs,
        unreadDeltaCount: 0,
        payload: LivingArtifactPayload(
          summaryMd: run.body,
          portraitOneLiner: oneLiner,
          sources: sources,
          suggestedFollowups: run.followups,
          steps: run.ledger.steps,
          elapsedMs: run.ledger.elapsedMs,
          auditSummary: run.ledger.buildReceiptSummary(),
          model: request.model,
        ),
        qaTurns: existing?.qaTurns ?? const <ArtifactQaTurn>[],
        promptHash: resolvedPrompt.promptHash,
        createdAtMs: existing?.createdAtMs ?? nowMs,
        updatedAtMs: nowMs,
      );
      await store.save(artifact);
      return artifact;
    } catch (e) {
      if (e is LlmCancelledException) {
        ledger.setPhase(AiRunPhase.cancelled, headline: '已停止画像生成');
        runTrace.finish(status: 'cancelled', error: e);
      } else {
        ledger.setPhase(AiRunPhase.failed, headline: '人物画像生成失败');
        runTrace.finish(status: 'error', error: e);
      }
      rethrow;
    }
  }

  /// Appends a grounded multi-turn Q&A exchange to a member's AI Profile
  /// (`member:<userId>`), preserving the main profile and prior Q&A turns on
  /// failure or cancellation.
  Future<LivingArtifact> runMemberProfileQa({
    required String userId,
    required String username,
    required String question,
    LivingArtifact? existingProfile,
    bool webSearchEnabled = false,
    LlmCancelToken? cancelToken,
    StepLedgerCallback? onLedger,
    void Function(String delta)? onDelta,
    bool Function(String toolName)? onToolSkipRequested,
  }) async {
    final trimmed = question.trim();
    final artifactId = LivingArtifact.memberProfileId(userId);
    final baseArtifact =
        existingProfile ?? await store.load(forum.siteId, artifactId);
    if (trimmed.isEmpty && baseArtifact != null) return baseArtifact;

    final nowLocal = clock().toLocal();
    final nowMs = nowLocal.toUtc().millisecondsSinceEpoch;
    final displayName = username.trim().isEmpty
        ? 'UID $userId'
        : username.trim();

    final resolvedPrompt = await prompts.resolve(
      AiPromptKey.memberProfileQa,
      variables: <String, String>{'date': localDateKey(nowLocal)},
    );

    final preCollector = AiCitationCollector();
    final aliases = <String, String>{};
    if (baseArtifact != null) {
      for (final src in baseArtifact.payload.sources) {
        if (src.key.startsWith('P') &&
            src.postId != null &&
            src.postId!.isNotEmpty) {
          final floorMatch = RegExp(r'^#(\d+)').firstMatch(src.title);
          final floorNum = floorMatch != null
              ? int.tryParse(floorMatch.group(1)!)
              : null;
          final threadTitle = src.title.replaceFirst(
            RegExp(r'^#(?:\d+|\?)\s*·\s*'),
            '',
          );
          preCollector.registerMemberPost(
            postId: src.postId!,
            threadId: src.threadId ?? '',
            threadTitle: threadTitle,
            floor: floorNum,
            excerpt: src.excerpt,
            meta: src.meta,
            forcedKey: src.key,
          );
        } else if (src.threadId != null && src.threadId!.isNotEmpty) {
          preCollector.registerThread(
            threadId: src.threadId!,
            title: src.title,
            excerpt: src.excerpt,
            meta: src.meta,
            forcedKey: src.key.startsWith('T') ? src.key : null,
          );
          aliases[src.key] = src.threadId!;
        } else if (src.url != null && src.url!.isNotEmpty) {
          preCollector.registerWeb(
            url: src.url!,
            title: src.title,
            excerpt: src.excerpt,
            meta: src.meta,
          );
        }
      }
    }

    final contextBuf = StringBuffer()
      ..writeln('目标坛友：$displayName（UID $userId）');
    if (baseArtifact != null && baseArtifact.payload.summaryMd.isNotEmpty) {
      contextBuf
        ..writeln('当前已生成的人物画像：')
        ..writeln(_clip(baseArtifact.payload.summaryMd, 1400));
    }
    if (baseArtifact != null && baseArtifact.payload.sources.isNotEmpty) {
      contextBuf.writeln('\n已有证据来源：');
      for (final s in baseArtifact.payload.sources.take(20)) {
        contextBuf.writeln(
          '- [${s.key}] ${s.title}${s.threadId != null ? ' (thread_id=${s.threadId})' : ''}',
        );
      }
    }

    final recentTurns = baseArtifact == null
        ? const <ArtifactQaTurn>[]
        : baseArtifact.qaTurns.reversed.take(2).toList().reversed.toList();

    final messages = <LlmMessage>[
      LlmMessage.user(contextBuf.toString()),
      for (final t in recentTurns) ...[
        LlmMessage.user(t.question),
        LlmMessage.assistant(_clip(t.answerMd, 500)),
      ],
      LlmMessage.user(trimmed),
    ];

    final run = await _executeAgentMessages(
      feature: AiFeature.memberProfile,
      basePrompt: resolvedPrompt.text,
      messages: messages,
      webSearchEnabled: webSearchEnabled,
      cancelToken: cancelToken,
      onLedger: onLedger,
      onDelta: onDelta,
      onToolSkipRequested: onToolSkipRequested,
      initialCollector: preCollector,
      threadAliases: aliases,
      runTitle: '画像追问 · $displayName',
      focus: ForumVfsFocus(
        taskTitle: '画像追问 · $displayName',
        dateKey: localDateKey(nowLocal),
        currentMemberId: userId,
      ),
    );

    final turn = ArtifactQaTurn(
      id: 'mpqa_$nowMs',
      question: trimmed,
      answerMd: run.body,
      citations: run.citations,
      steps: run.ledger.steps,
      elapsedMs: run.ledger.elapsedMs,
      auditSummary: run.ledger.buildReceiptSummary(),
      model: request.model,
      createdAtMs: nowMs,
      isGlobalAsk: false,
    );

    final mergedSources = _mergeMemberProfileSources(
      baseArtifact?.payload.sources ?? const <ArtifactSourceEntry>[],
      run.citations,
    );
    final updated = LivingArtifact(
      siteId: forum.siteId,
      id: artifactId,
      kind: LivingArtifactKind.memberProfile,
      title: baseArtifact?.title ?? '$displayName · 人物画像',
      brief: userId,
      watermarkMs: baseArtifact?.watermarkMs ?? 0,
      payload: (baseArtifact?.payload ?? const LivingArtifactPayload())
          .copyWith(
            sources: mergedSources,
            suggestedFollowups: run.followups.isNotEmpty
                ? run.followups
                : (baseArtifact?.payload.suggestedFollowups ??
                      const <String>[]),
          ),
      qaTurns: <ArtifactQaTurn>[
        ...(baseArtifact?.qaTurns ?? const <ArtifactQaTurn>[]),
        turn,
      ],
      promptHash: baseArtifact?.promptHash ?? resolvedPrompt.promptHash,
      createdAtMs: baseArtifact?.createdAtMs ?? nowMs,
      updatedAtMs: nowMs,
    );
    await store.save(updated);
    return updated;
  }

  /// Extracts the `> **一句话侧写**：...` lead sentence from a member profile.
  static String extractPortraitOneLiner(String markdown) {
    final m = RegExp(
      r'^>\s*(?:\*\*)?一句话侧写(?:\*\*)?[：:]\s*(.+)$',
      multiLine: true,
    ).firstMatch(markdown);
    if (m != null) {
      return m.group(1)!.replaceAll('**', '').trim();
    }
    for (final line in markdown.split('\n')) {
      final t = line.trim();
      if (t.isNotEmpty && !t.startsWith('#')) {
        return _clip(
          t.replaceFirst(RegExp(r'^>\s*'), '').replaceAll('**', ''),
          48,
        );
      }
    }
    return '';
  }

  static String _formatMemberStatsSummary(AgentMemberActivityStats stats) {
    final buf = StringBuffer();
    if (stats.profile != null) {
      final p = stats.profile!;
      final parts = <String>[
        if (p.displayTitle != null) '头衔：${p.displayTitle}',
        if (p.userGroup != null) '用户组：${p.userGroup}',
        if (p.registeredAt != null) '注册：${_ymd(p.registeredAt!)}',
        if (p.postCount > 0) '全站总发帖：${p.postCount}',
        if (p.digestCount > 0) '精华：${p.digestCount}',
      ];
      if (parts.isNotEmpty) {
        buf.writeln('空间资料：${parts.join(' · ')}');
      }
    }
    final cov = stats.coverageRatio != null
        ? '（约占全站发帖 ${(stats.coverageRatio! * 100).toStringAsFixed(1)}%）'
        : '';
    buf.writeln(
      '本地缓存样本：共 ${stats.cachedTotalPosts} 条发言（主题首楼 ${stats.starterOpCount} + 楼主自回 ${stats.opReplyCount} + 他帖回帖 ${stats.otherReplyCount}），跨 ${stats.distinctThreadCount} 篇主题$cov',
    );
    if (stats.earliestPostAt != null && stats.latestPostAt != null) {
      buf.writeln(
        '样本时间跨度：${_ymd(stats.earliestPostAt!.toLocal())} 至 ${_ymd(stats.latestPostAt!.toLocal())}',
      );
    }
    if (stats.cachedTotalPosts > 0) {
      buf.writeln(
        '表达基线：均值 ${stats.avgChars.round()} 字 · 中位数 ${stats.medianChars} 字 · 引用互动率 ${(stats.quoteReplyRatio * 100).round()}% · 带图率 ${(stats.imagePostRatio * 100).round()}% · 编辑率 ${(stats.editRatio * 100).round()}%',
      );
    }
    if (stats.boardBreakdown.isNotEmpty) {
      final boards = stats.boardBreakdown
          .take(6)
          .map(
            (b) =>
                '${b.boardName}(${b.totalPosts}条:${b.starterOpCount}主/${b.replyCount}回)',
          )
          .join('、');
      buf.writeln('活跃版块：$boards');
    }
    if (stats.topClients.isNotEmpty) {
      final clients = stats.topClients
          .take(3)
          .map((c) => '${c.client}(${c.count})')
          .join('、');
      buf.writeln('常见终端：$clients');
    }
    return buf.toString().trim();
  }

  static List<ArtifactSourceEntry> _mergeMemberProfileSources(
    List<ArtifactSourceEntry> existing,
    List<AiCitationSource> incoming,
  ) {
    String identityOf({
      required String key,
      String? postId,
      String? threadId,
      String? url,
    }) {
      if (key.startsWith('P') && postId != null && postId.isNotEmpty) {
        return 'post:$postId';
      }
      if (threadId != null && threadId.isNotEmpty && !key.startsWith('P')) {
        return 'thread:$threadId';
      }
      if (url != null && url.isNotEmpty) return 'url:$url';
      return 'key:$key';
    }

    final byId = <String, ArtifactSourceEntry>{
      for (final s in existing)
        identityOf(
          key: s.key,
          postId: s.postId,
          threadId: s.threadId,
          url: s.url,
        ): s,
    };
    for (final c in incoming) {
      if (c.key.isEmpty) continue;
      final id = identityOf(
        key: c.key,
        postId: c.postId,
        threadId: c.threadId,
        url: c.url,
      );
      final prev = byId[id];
      byId[id] = ArtifactSourceEntry(
        key: prev?.key ?? c.key,
        origin: c.kind == AiCitationKind.web
            ? ArtifactSourceOrigin.web
            : ArtifactSourceOrigin.agentDiscovered,
        title: c.title.isNotEmpty ? c.title : (prev?.title ?? c.label),
        excerpt: c.excerpt.isNotEmpty ? c.excerpt : (prev?.excerpt ?? ''),
        meta: c.meta.isNotEmpty ? c.meta : (prev?.meta ?? ''),
        threadId: c.threadId ?? prev?.threadId,
        boardId: prev?.boardId,
        postId: c.postId ?? prev?.postId,
        url: c.url ?? prev?.url,
      );
    }
    return byId.values.toList();
  }

  static String _ymd(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  /// Promotes an ad-hoc Q&A answer (or single global turn) into a persistent
  /// Living Dossier with zero loss of prose, sources, trajectory, or Q&A turns.
  Future<LivingArtifact> promoteToDossier({
    required String title,
    required String brief,
    required String bodyMd,
    List<ArtifactSourceEntry> sources = const <ArtifactSourceEntry>[],
    List<AiStepEntry> steps = const <AiStepEntry>[],
    int elapsedMs = 0,
    String auditSummary = '',
    List<ArtifactQaTurn> qaTurns = const <ArtifactQaTurn>[],
    bool pinned = false,
  }) async {
    final nowMs = clock().toUtc().millisecondsSinceEpoch;
    final sections = parseDossierSections(bodyMd);
    final dossier = LivingArtifact(
      siteId: forum.siteId,
      id: 'dossier:$nowMs',
      kind: LivingArtifactKind.dossier,
      title: title.trim().isEmpty ? '专题研究' : title.trim(),
      brief: brief.trim(),
      pinned: pinned,
      watermarkMs: nowMs,
      payload: LivingArtifactPayload(
        summaryMd: sections.core,
        consensusMd: sections.consensus,
        minorityMd: sections.minority,
        sources: sources,
        steps: steps,
        elapsedMs: elapsedMs,
        auditSummary: auditSummary,
        model: request.model,
      ),
      qaTurns: qaTurns,
      createdAtMs: nowMs,
      updatedAtMs: nowMs,
    );
    await store.save(dossier);
    return dossier;
  }

  Future<
    ({
      String body,
      List<String> followups,
      List<AiCitationSource> citations,
      AiStepLedgerSnapshot ledger,
      String? runId,
    })
  >
  _executeAgent({
    required AiFeature feature,
    required String basePrompt,
    required String userMessage,
    required bool webSearchEnabled,
    LlmCancelToken? cancelToken,
    StepLedgerCallback? onLedger,
    void Function(String delta)? onDelta,
    bool Function(String toolName)? onToolSkipRequested,
    AiCitationCollector? initialCollector,
    Map<String, String> threadAliases = const <String, String>{},
    AiStepLedgerController? ledgerController,
    AiRunTraceController? runTraceController,
    String? runTitle,
    String? stageLabel,
    ForumVfsFocus focus = const ForumVfsFocus(),
  }) => _executeAgentMessages(
    feature: feature,
    basePrompt: basePrompt,
    messages: <LlmMessage>[LlmMessage.user(userMessage)],
    webSearchEnabled: webSearchEnabled,
    cancelToken: cancelToken,
    onLedger: onLedger,
    onDelta: onDelta,
    onToolSkipRequested: onToolSkipRequested,
    initialCollector: initialCollector,
    threadAliases: threadAliases,
    ledgerController: ledgerController,
    runTraceController: runTraceController,
    runTitle: runTitle,
    stageLabel: stageLabel,
    focus: focus,
  );

  Future<
    ({
      String body,
      List<String> followups,
      List<AiCitationSource> citations,
      AiStepLedgerSnapshot ledger,
      String? runId,
    })
  >
  _executeAgentMessages({
    required AiFeature feature,
    required String basePrompt,
    required List<LlmMessage> messages,
    required bool webSearchEnabled,
    LlmCancelToken? cancelToken,
    StepLedgerCallback? onLedger,
    void Function(String delta)? onDelta,
    bool Function(String toolName)? onToolSkipRequested,
    AiCitationCollector? initialCollector,
    Map<String, String> threadAliases = const <String, String>{},
    AiStepLedgerController? ledgerController,
    AiRunTraceController? runTraceController,
    String? runTitle,
    String? stageLabel,
    ForumVfsFocus focus = const ForumVfsFocus(),
  }) async {
    final token = cancelToken ?? LlmCancelToken();
    final collector = initialCollector ?? AiCitationCollector();
    final ledger =
        ledgerController ??
        AiStepLedgerController(
          onSnapshot: onLedger,
          effortLabel: _explicitEffortLabel,
        );
    final overrides = await prompts.loadOverrideMap();
    final toolset = DejavuVfsToolset(
      forum: forum,
      citations: collector,
      cancelToken: token,
      focus: focus,
      webSearchConfig: request.webSearchConfig,
      webSearchEngine: webSearchEngine,
      urlFetcher: urlFetcher,
      threadAliases: threadAliases,
      prompts: prompts,
      promptOverrides: overrides,
      clock: clock,
    );

    final useNativeWeb =
        request.provider is GenkitCapableProvider &&
        (request.provider as GenkitCapableProvider).supportsNativeWebSearchFor(
          config: request.webSearchConfig,
          modelName: request.model,
          webSearchEnabled: webSearchEnabled,
        );

    final systemPrompt = await resolveAgentToolSystemPrompt(
      prompts: prompts,
      basePrompt: basePrompt,
      webSearchEnabled: webSearchEnabled,
      useNativeWebSearch: useNativeWeb,
      isThreadScope: false,
      vfsGuideManifest: toolset.vfs.renderVfsGuide(),
    );

    final filter = FollowupStreamFilter();
    final result = await request.runAgent(
      forum.siteId,
      feature,
      systemPrompt: systemPrompt,
      messages: messages,
      tools: toolset.buildTools(webEnabled: webSearchEnabled),
      maxTurns: 8,
      webSearchEnabled: webSearchEnabled,
      citationCollector: collector,
      ledgerController: ledger,
      cancelToken: token,
      onToolSkipRequested: onToolSkipRequested,
      runTraceController: runTraceController,
      runTitle: runTitle,
      stageLabel: stageLabel,
      onDelta: onDelta == null
          ? null
          : (delta) {
              final clean = filter.add(delta);
              if (clean.isNotEmpty) onDelta(clean);
            },
    );
    filter.finish();

    final split = parseAnswerAndFollowups(result.text);
    return (
      body: split.answer.trim(),
      followups: split.followups,
      citations: result.citations,
      ledger: result.ledger,
      runId: result.runId,
    );
  }

  /// Stage 1 Semantic Triage: evaluates 100% of candidate titles in compact
  /// format (sharding by board when > 150 threads) and returns shortlisted IDs,
  /// deep-read targets, and rough clusters. Gracefully falls back to local
  /// deterministic scoring if JSON parsing fails.
  Future<_DailyTriageResult> _runDailyTriage({
    required String targetDate,
    required String windowLabel,
    required String pinnedList,
    required List<_DeltaCandidate> candidates,
    required Map<String, String> tagByThreadId,
    required AiRunTraceController runTrace,
    required LlmCancelToken cancelToken,
  }) async {
    cancelToken.check();
    final resolvedTriage = await prompts.resolve(
      AiPromptKey.dailyTriage,
      variables: <String, String>{
        'date': targetDate,
        'watchlist_topics': pinnedList,
      },
    );

    // Split into shards by board when candidates exceed comfortable batch size.
    const maxBatchSize = 150;
    final shards = <List<_DeltaCandidate>>[];
    if (candidates.length <= maxBatchSize) {
      shards.add(candidates);
    } else {
      final byBoard = <String, List<_DeltaCandidate>>{};
      for (final c in candidates) {
        byBoard.putIfAbsent(c.thread.boardId, () => <_DeltaCandidate>[]).add(c);
      }
      for (final group in byBoard.values) {
        for (var i = 0; i < group.length; i += maxBatchSize) {
          shards.add(group.skip(i).take(maxBatchSize).toList());
        }
      }
    }

    final validIds = <String>{for (final c in candidates) c.thread.id};
    final tagToId = <String, String>{
      for (final e in tagByThreadId.entries) e.value: e.key,
    };

    Future<_DailyTriageResult?> runShard(
      int shardIndex,
      List<_DeltaCandidate> shard,
    ) async {
      cancelToken.check();
      final catalogText = <String>[
        for (final c in shard)
          formatCompactDeltaLine(
            tag: tagByThreadId[c.thread.id] ?? 'T?',
            thread: c.thread,
            bucketLabel: c.bucketLabel,
            repliesPerHour: c.repliesPerHour,
            deltaReplies: c.deltaReplies,
            alreadyReported: c.alreadyReported,
          ),
      ].join(String.fromCharCode(10));

      final shardHeader = shards.length > 1
          ? '（分片 ${shardIndex + 1}/${shards.length}，共 ${shard.length} 篇）'
          : '（全量 ${shard.length} 篇）';

      final userMsg = <String>[
        '刊期：$targetDate · $windowLabel $shardHeader',
        '持续追踪专题：',
        pinnedList,
        '',
        '候选目录（每行含 [T#]、fid、tid、发帖日、回复/浏览、增速/增量、分桶与标题）：',
        catalogText,
        '',
        '请输出严格 JSON：selected 选 15–25 篇（若候选不足则选高价值全部），deep_read_ids 选 5–8 篇，clusters 归并主题。',
      ].join(String.fromCharCode(10));

      try {
        final res = await request.runAgent(
          forum.siteId,
          AiFeature.dailyChronicle,
          systemPrompt: resolvedTriage.text,
          messages: <LlmMessage>[LlmMessage.user(userMsg)],
          tools: const [],
          maxTurns: 1,
          temperature: 0.2,
          cancelToken: cancelToken,
          runTraceController: runTrace,
          stageLabel: shards.length > 1
              ? 'Stage 1 · 语义粗筛 #${shardIndex + 1}'
              : 'Stage 1 · 语义粗筛',
        );
        return _parseTriageJson(res.text, validIds: validIds, tagToId: tagToId);
      } catch (e) {
        if (e is LlmCancelledException ||
            e is LlmBudgetExceededException ||
            e is LlmOutputLimitException) {
          rethrow;
        }
        return null;
      }
    }

    // Run shards concurrently with polite parallelism (up to 3).
    final parsedShards = <_DailyTriageResult>[];
    const shardConcurrency = 3;
    for (var i = 0; i < shards.length; i += shardConcurrency) {
      cancelToken.check();
      final batch = <Future<_DailyTriageResult?>>[
        for (var j = i; j < i + shardConcurrency && j < shards.length; j++)
          runShard(j, shards[j]),
      ];
      final results = await Future.wait(batch);
      for (final r in results) {
        if (r != null && r.selectedIds.isNotEmpty) {
          parsedShards.add(r);
        }
      }
    }

    if (parsedShards.isEmpty) {
      return _heuristicTriageFallback(candidates, shardCount: shards.length);
    }

    // Round-robin interleave across shards so no single board shard starves
    // later shards when capping final shortlist to 25 & deep-read to 8.
    final selected = <String>[];
    final selectedSet = <String>{};
    final maxSelLen = parsedShards.fold<int>(
      0,
      (prev, s) => s.selectedIds.length > prev ? s.selectedIds.length : prev,
    );
    for (var i = 0; i < maxSelLen && selected.length < 25; i++) {
      for (final s in parsedShards) {
        if (i < s.selectedIds.length) {
          final id = s.selectedIds[i];
          if (selectedSet.add(id)) {
            selected.add(id);
            if (selected.length >= 25) break;
          }
        }
      }
    }

    final deepRead = <String>[];
    final deepReadSet = <String>{};
    final maxDeepLen = parsedShards.fold<int>(
      0,
      (prev, s) => s.deepReadIds.length > prev ? s.deepReadIds.length : prev,
    );
    for (var i = 0; i < maxDeepLen && deepRead.length < 8; i++) {
      for (final s in parsedShards) {
        if (i < s.deepReadIds.length) {
          final id = s.deepReadIds[i];
          if (selectedSet.contains(id) && deepReadSet.add(id)) {
            deepRead.add(id);
            if (deepRead.length >= 8) break;
          }
        }
      }
    }

    final clusters = <_TriageCluster>[];
    final maxClusterLen = parsedShards.fold<int>(
      0,
      (prev, s) => s.clusters.length > prev ? s.clusters.length : prev,
    );
    for (var i = 0; i < maxClusterLen && clusters.length < 10; i++) {
      for (final s in parsedShards) {
        if (i < s.clusters.length) {
          clusters.add(s.clusters[i]);
          if (clusters.length >= 10) break;
        }
      }
    }

    return _DailyTriageResult(
      selectedIds: selected,
      deepReadIds: deepRead,
      clusters: clusters,
      shardCount: shards.length,
      fellBackToHeuristic: false,
    );
  }

  static _DailyTriageResult? _parseTriageJson(
    String rawText, {
    required Set<String> validIds,
    required Map<String, String> tagToId,
  }) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) return null;

    // Extract JSON object even if wrapped in ```json ... ``` fences.
    String candidateJson = trimmed;
    final fenceMatch = RegExp(
      r'```(?:json)?\s*(\{[\s\S]*?\})\s*```',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (fenceMatch != null) {
      candidateJson = fenceMatch.group(1)!;
    } else {
      final start = trimmed.indexOf('{');
      final end = trimmed.lastIndexOf('}');
      if (start >= 0 && end > start) {
        candidateJson = trimmed.substring(start, end + 1);
      }
    }

    try {
      final decoded = jsonDecode(candidateJson);
      if (decoded is! Map) return null;
      final map = decoded.cast<String, dynamic>();

      String? normalizeId(Object? raw) {
        if (raw == null) return null;
        var s = raw.toString().trim();
        if (s.startsWith('[') && s.endsWith(']')) {
          s = s.substring(1, s.length - 1).trim();
        }
        if (s.startsWith('tid=')) s = s.substring(4).trim();
        if (validIds.contains(s)) return s;
        if (tagToId.containsKey(s)) return tagToId[s];
        return null;
      }

      List<String> parseIdList(Object? raw) {
        if (raw is! List) return const <String>[];
        final out = <String>[];
        final seen = <String>{};
        for (final item in raw) {
          final id = normalizeId(item);
          if (id != null && seen.add(id)) out.add(id);
        }
        return out;
      }

      final selected = parseIdList(map['selected']);
      final deepRead = parseIdList(map['deep_read_ids']);
      final clusters = <_TriageCluster>[];
      if (map['clusters'] is List) {
        for (final item in (map['clusters'] as List)) {
          if (item is! Map) continue;
          final cm = item.cast<String, dynamic>();
          final topic = cm['topic']?.toString().trim() ?? '';
          final reason = cm['reason']?.toString().trim() ?? '';
          final ids = parseIdList(cm['ids']);
          if (topic.isNotEmpty && ids.isNotEmpty) {
            clusters.add(
              _TriageCluster(topic: topic, ids: ids, reason: reason),
            );
          }
        }
      }
      if (selected.isEmpty) return null;
      return _DailyTriageResult(
        selectedIds: selected,
        deepReadIds: deepRead.isNotEmpty ? deepRead : selected.take(6).toList(),
        clusters: clusters,
        shardCount: 1,
        fellBackToHeuristic: false,
      );
    } catch (_) {
      return null;
    }
  }

  static _DailyTriageResult _heuristicTriageFallback(
    List<_DeltaCandidate> candidates, {
    required int shardCount,
  }) {
    final scored = <({_DeltaCandidate item, double score})>[
      for (final c in candidates) (item: c, score: _scoreCandidate(c)),
    ]..sort((a, b) => b.score.compareTo(a.score));

    final selected = scored.take(25).map((e) => e.item.thread.id).toList();
    final deepRead = scored
        .where(
          (e) =>
              e.item.catalogBucket == 'updatedRead' ||
              e.item.catalogBucket == 'surging' ||
              e.item.thread.replyCount >= 10,
        )
        .take(6)
        .map((e) => e.item.thread.id)
        .toList();
    if (deepRead.isEmpty) {
      deepRead.addAll(selected.take(5));
    }
    return _DailyTriageResult(
      selectedIds: selected,
      deepReadIds: deepRead,
      clusters: const <_TriageCluster>[],
      shardCount: shardCount,
      fellBackToHeuristic: true,
    );
  }

  static double _scoreCandidate(_DeltaCandidate c) {
    var score = 0.0;
    if (c.catalogBucket == 'updatedRead') {
      score += 40.0 + (c.deltaReplies ?? 0) * 1.5;
    }
    if (c.catalogBucket == 'surging') {
      score += 35.0 + (c.repliesPerHour ?? 0) * 2.5;
    }
    if (c.catalogBucket == 'newThread') score += 20.0;
    score += c.thread.replyCount.clamp(0, 60) * 0.6;
    if (c.thread.tradeSignal != null) score += 8.0;
    if (c.alreadyReported) score -= 25.0;
    return score;
  }

  static List<_DeltaCandidate> _buildDeltaCandidates(
    AgentBoardDeltaResult delta,
  ) {
    final byId = <String, _DeltaCandidate>{};

    void upsert(_DeltaCandidate next) {
      final existing = byId[next.thread.id];
      if (existing == null) {
        byId[next.thread.id] = next;
        return;
      }
      // Keep highest-priority bucket (updatedRead > surging > newThread) while preserving signals.
      final priority = <String, int>{
        'updatedRead': 3,
        'surging': 2,
        'newThread': 1,
      };
      final winner =
          (priority[next.catalogBucket] ?? 0) >
              (priority[existing.catalogBucket] ?? 0)
          ? next
          : existing;
      byId[next.thread.id] = _DeltaCandidate(
        thread: winner.thread,
        catalogBucket: winner.catalogBucket,
        bucketLabel: winner.bucketLabel,
        repliesPerHour: next.repliesPerHour ?? existing.repliesPerHour,
        deltaReplies: next.deltaReplies ?? existing.deltaReplies,
        alreadyReported: next.alreadyReported || existing.alreadyReported,
      );
    }

    for (final u in delta.updatedReadThreads) {
      upsert(
        _DeltaCandidate(
          thread: u.thread,
          catalogBucket: 'updatedRead',
          bucketLabel: '追更',
          deltaReplies: u.deltaReplies,
          alreadyReported: delta.alreadyReportedThreadIds.contains(u.thread.id),
        ),
      );
    }
    for (final s in delta.surgingThreads) {
      upsert(
        _DeltaCandidate(
          thread: s.thread,
          catalogBucket: 'surging',
          bucketLabel: '飙升',
          repliesPerHour: s.repliesPerHour,
          alreadyReported: delta.alreadyReportedThreadIds.contains(s.thread.id),
        ),
      );
    }
    for (final t in delta.newThreads) {
      upsert(
        _DeltaCandidate(
          thread: t,
          catalogBucket: 'newThread',
          bucketLabel: '新',
          alreadyReported: delta.alreadyReportedThreadIds.contains(t.id),
        ),
      );
    }
    return byId.values.toList();
  }

  static Map<String, int> _extractPreviouslyReportedReplyCounts(
    LivingArtifact? existing,
  ) {
    if (existing == null) return const <String, int>{};
    final map = <String, int>{};
    for (final s in existing.payload.sources) {
      if (s.threadId != null &&
          s.threadId!.isNotEmpty &&
          s.replyCount != null) {
        final prev = map[s.threadId!];
        if (prev == null || s.replyCount! > prev) {
          map[s.threadId!] = s.replyCount!;
        }
      }
    }
    for (final entry in existing.payload.timelineEntries) {
      for (final item in entry.scannedCatalog) {
        if (!item.featured) continue;
        final prev = map[item.threadId];
        if (prev == null || item.replyCount > prev) {
          map[item.threadId] = item.replyCount;
        }
      }
    }
    return map;
  }

  static int? _maxTidOf(int? a, int? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a > b ? a : b;
  }

  Future<void> _updatePinnedDossiersFromDelta(
    List<LivingArtifact> pinnedDossiers,
    List<TimelineDeltaItem> items,
    int nowMs,
  ) async {
    if (pinnedDossiers.isEmpty || items.isEmpty) return;
    for (final dossier in pinnedDossiers) {
      final tokens = '${dossier.title} ${dossier.brief}'
          .toLowerCase()
          .split(RegExp(r'[\s、,，。；;:：/]+'))
          .where((s) => s.length >= 2)
          .take(8)
          .toList();
      if (tokens.isEmpty) continue;
      final matched = <TimelineDeltaItem>[];
      for (final item in items) {
        final hay = '${item.headline} ${item.body}'.toLowerCase();
        if (tokens.any(hay.contains)) {
          matched.add(item);
        }
      }
      if (matched.isEmpty) continue;
      final note = matched.map((m) => m.headline).take(2).join('；');
      await store.save(
        dossier.copyWith(
          unreadDeltaCount: dossier.unreadDeltaCount + matched.length,
          payload: dossier.payload.copyWith(deltaNote: note),
          updatedAtMs: nowMs,
        ),
      );
    }
  }

  /// Parses `### [标签] 标题` blocks from daily delta Markdown into structured items.
  static List<TimelineDeltaItem> parseTimelineItems(String markdown) {
    final lines = markdown.split('\n');
    final items = <TimelineDeltaItem>[];
    String? curHeadline;
    var curTag = '';
    final curBody = StringBuffer();

    void flush() {
      if (curHeadline == null) return;
      final bodyText = curBody.toString().trim();
      final refs = <String>{
        for (final m in RegExp(
          r'\[(?:¶\s*)?(T\d+|W\d+|\d+)(?:[·•#][^\]\s]*)?\]',
        ).allMatches('$curHeadline $bodyText'))
          m.group(1)!,
      }.toList();
      items.add(
        TimelineDeltaItem(
          headline: curHeadline!,
          body: bodyText,
          tag: curTag,
          citationKeys: refs,
          promoteTopicHint: curHeadline,
        ),
      );
      curHeadline = null;
      curTag = '';
      curBody.clear();
    }

    final headingRegex = RegExp(r'^#{2,3}\s+(?:\[([^\]]+)\]\s*)?(.+)$');
    for (final line in lines) {
      final trimmed = line.trim();
      final m = headingRegex.firstMatch(trimmed);
      if (m != null) {
        flush();
        curTag = (m.group(1) ?? '').trim();
        curHeadline = (m.group(2) ?? '').trim();
      } else if (curHeadline != null) {
        if (trimmed.isNotEmpty || curBody.isNotEmpty) {
          curBody.writeln(line);
        }
      }
    }
    flush();

    if (items.isEmpty && markdown.trim().isNotEmpty) {
      final refs = <String>{
        for (final m in RegExp(
          r'\[(?:¶\s*)?(T\d+|W\d+|\d+)(?:[·•#][^\]\s]*)?\]',
        ).allMatches(markdown))
          m.group(1)!,
      }.toList();
      items.add(
        TimelineDeltaItem(
          headline: '本期社区增量速览',
          body: markdown.trim(),
          tag: '新爆热帖',
          citationKeys: refs,
        ),
      );
    }
    return items;
  }

  /// Splits structured dossier Markdown into Core / Consensus / Minority sections.
  static ({String core, String consensus, String minority})
  parseDossierSections(String markdown) {
    final coreBuf = StringBuffer();
    final consensusBuf = StringBuffer();
    final minorityBuf = StringBuffer();
    var bucket = 0; // 0=core, 1=consensus, 2=minority
    for (final line in markdown.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.startsWith('## ')) {
        final heading = trimmed.substring(3).trim();
        if (heading.contains('主流共识') || heading.contains('正方')) {
          bucket = 1;
          continue;
        }
        if (heading.contains('少数派') || heading.contains('反方')) {
          bucket = 2;
          continue;
        }
        if (heading.contains('核心研判') || heading.contains('概要')) {
          bucket = 0;
          continue;
        }
      }
      if (bucket == 1) {
        consensusBuf.writeln(line);
      } else if (bucket == 2) {
        minorityBuf.writeln(line);
      } else {
        coreBuf.writeln(line);
      }
    }
    final core = coreBuf.toString().trim();
    return (
      core: core.isEmpty ? markdown.trim() : core,
      consensus: consensusBuf.toString().trim(),
      minority: minorityBuf.toString().trim(),
    );
  }

  static String _extractDeltaNote(String markdown) {
    final m = RegExp(
      r'^>\s*(?:增量速报|新进展)[：:]\s*(.+)$',
      multiLine: true,
    ).firstMatch(markdown);
    if (m != null) return m.group(1)!.trim();
    final firstLine = markdown
        .split('\n')
        .map((l) => l.trim())
        .firstWhere(
          (l) => l.isNotEmpty && !l.startsWith('#'),
          orElse: () => '',
        );
    return _clip(firstLine, 80);
  }

  static String _extractSectionExcerptForThread(
    String markdown,
    String title, {
    required String fallback,
  }) {
    final key = title.length >= 4 ? title.substring(0, 4) : title;
    for (final line in markdown.split('\n')) {
      final t = line.trim();
      if (t.isNotEmpty && t.contains(key)) {
        return _clip(t.replaceFirst(RegExp(r'^[-*#>\s]+'), ''), 140);
      }
    }
    return fallback;
  }

  static List<ArtifactSourceEntry> _mergeArtifactSources(
    List<ArtifactSourceEntry> existing,
    List<AiCitationSource> incoming, {
    required Set<String> userReadThreadIds,
    Map<String, int> replyCountByThreadId = const <String, int>{},
    Map<String, String> boardIdByThreadId = const <String, String>{},
  }) {
    String identityOf({required String key, String? threadId, String? url}) {
      if (threadId != null && threadId.isNotEmpty) return 'thread:$threadId';
      if (url != null && url.isNotEmpty) return 'url:$url';
      return 'key:$key';
    }

    final byIdentity = <String, ArtifactSourceEntry>{
      for (final s in existing)
        identityOf(key: s.key, threadId: s.threadId, url: s.url): s,
    };
    for (final c in incoming) {
      if (c.key.isEmpty) continue;
      final id = identityOf(key: c.key, threadId: c.threadId, url: c.url);
      final origin = c.kind == AiCitationKind.web
          ? ArtifactSourceOrigin.web
          : (c.threadId != null && userReadThreadIds.contains(c.threadId)
                ? ArtifactSourceOrigin.userRead
                : ArtifactSourceOrigin.agentDiscovered);
      final prev = byIdentity[id];
      final tid = c.threadId;
      final incomingReplyCount = tid != null ? replyCountByThreadId[tid] : null;
      final prevReplyCount = prev?.replyCount;
      final mergedReplyCount = incomingReplyCount != null
          ? (prevReplyCount != null && prevReplyCount > incomingReplyCount
                ? prevReplyCount
                : incomingReplyCount)
          : prevReplyCount;
      byIdentity[id] = ArtifactSourceEntry(
        key: prev?.key ?? c.key,
        origin: origin,
        title: c.title.isNotEmpty ? c.title : (prev?.title ?? c.label),
        excerpt: c.excerpt.isNotEmpty ? c.excerpt : (prev?.excerpt ?? ''),
        meta: c.meta.isNotEmpty ? c.meta : (prev?.meta ?? ''),
        threadId: tid,
        boardId: (tid != null ? boardIdByThreadId[tid] : null) ?? prev?.boardId,
        postId: c.postId ?? prev?.postId,
        url: c.url ?? prev?.url,
        replyCount: mergedReplyCount,
      );
    }
    return byIdentity.values.toList();
  }

  static String _hm(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  static String _periodLabel(int hour) {
    if (hour < 11) return '早间';
    if (hour < 14) return '午间';
    if (hour < 18) return '午后';
    return '晚间';
  }

  static String _clip(String text, int maxRunes) {
    final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    final runes = clean.runes.toList();
    if (runes.length <= maxRunes) return clean;
    return '${String.fromCharCodes(runes.take(maxRunes))}…';
  }

  static String _buildCandidatesTsv(
    List<String> shortlisted,
    Map<String, _DeltaCandidate> candidateById,
    Map<String, String> tagByThreadId,
    Set<String> deepReadSet,
  ) {
    final buf = StringBuffer()
      ..writeln('cite\ttid\tfid\tbucket\treplies\tdeep_read\ttitle');
    for (final id in shortlisted) {
      final c = candidateById[id];
      if (c == null) continue;
      final tag = tagByThreadId[id] ?? '';
      final title = c.thread.title.replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim();
      buf.writeln(
        '[$tag]\t$id\t${c.thread.boardId}\t${c.bucketLabel}\t${c.thread.replyCount}\t${deepReadSet.contains(id) ? '1' : '0'}\t$title',
      );
    }
    return buf.toString();
  }
}

final class _DeltaCandidate {
  const _DeltaCandidate({
    required this.thread,
    required this.catalogBucket,
    required this.bucketLabel,
    this.repliesPerHour,
    this.deltaReplies,
    this.alreadyReported = false,
  });

  final ThreadSummary thread;

  /// One of `'newThread'`, `'surging'`, `'updatedRead'`.
  final String catalogBucket;

  /// Compact Chinese label (`'新'`, `'飙升'`, `'追更'`).
  final String bucketLabel;
  final double? repliesPerHour;
  final int? deltaReplies;
  final bool alreadyReported;
}

final class _TriageCluster {
  const _TriageCluster({
    required this.topic,
    required this.ids,
    required this.reason,
  });

  final String topic;
  final List<String> ids;
  final String reason;
}

final class _DailyTriageResult {
  const _DailyTriageResult({
    required this.selectedIds,
    required this.deepReadIds,
    required this.clusters,
    required this.shardCount,
    required this.fellBackToHeuristic,
  });

  final List<String> selectedIds;
  final List<String> deepReadIds;
  final List<_TriageCluster> clusters;
  final int shardCount;
  final bool fellBackToHeuristic;
}

/// Pure-Dart Obsidian-compatible Markdown exporter for any [LivingArtifact].
/// Generates YAML frontmatter (`title`, `date`, `type`, `tags`, `model`),
/// full body prose, Q&A turns, and canonical 4D4Y source links resolved via
/// [ForumAdapter.threadWebUri].
String exportArtifactToMarkdown(LivingArtifact artifact, ForumAdapter adapter) {
  final dateStr =
      artifact.dateKey ??
      DateTime.fromMillisecondsSinceEpoch(
        artifact.updatedAtMs > 0 ? artifact.updatedAtMs : artifact.createdAtMs,
        isUtc: true,
      ).toLocal().toIso8601String().substring(0, 10);
  final typeStr = switch (artifact.kind) {
    LivingArtifactKind.daily => 'daily-chronicle',
    LivingArtifactKind.dossier =>
      artifact.pinned ? 'living-dossier-pinned' : 'living-dossier',
    LivingArtifactKind.adHocQa => 'forum-qa',
    LivingArtifactKind.memberProfile => 'member-profile',
  };
  final tags = <String>[
    'dejavu',
    artifact.siteId,
    typeStr,
    if (artifact.pinned) 'tracking',
  ];
  final model = artifact.payload.model.isNotEmpty
      ? artifact.payload.model
      : (artifact.payload.timelineEntries.firstOrNull?.model ?? '');

  String yamlEscape(String s) {
    final escaped = s.replaceAll('\\', '\\\\').replaceAll('"', r'\"');
    return '"$escaped"';
  }

  final buf = StringBuffer()
    ..writeln('---')
    ..writeln('title: ${yamlEscape(artifact.title)}')
    ..writeln('date: $dateStr')
    ..writeln('type: $typeStr')
    ..writeln('tags: [${tags.join(', ')}]')
    ..writeln('model: ${yamlEscape(model)}')
    ..writeln('---')
    ..writeln()
    ..writeln('# ${artifact.title}')
    ..writeln();

  if (artifact.brief.isNotEmpty) {
    buf
      ..writeln('> 研究简报：${artifact.brief}')
      ..writeln();
  }

  if (artifact.kind == LivingArtifactKind.daily) {
    for (final entry in artifact.payload.timelineEntries) {
      buf
        ..writeln('## ${entry.windowLabel}')
        ..writeln()
        ..writeln(entry.markdown.trim())
        ..writeln();
    }
    final recap = artifact.payload.recap;
    if (recap != null) {
      buf
        ..writeln(
          '## 个人回顾（共读 ${recap.readCount} 篇 · ${recap.activeSeconds ~/ 60} 分钟）',
        )
        ..writeln();
      if (recap.summaryMd.isNotEmpty) {
        buf
          ..writeln(recap.summaryMd.trim())
          ..writeln();
      }
      if (recap.rawFootprints.isNotEmpty) {
        buf.writeln('### 当日原始足迹');
        for (final fp in recap.rawFootprints) {
          final uri = adapter.threadWebUri(
            fp.threadId,
            postId: fp.lastReadPostId,
          );
          buf.writeln('- [${fp.title}]($uri)');
        }
        buf.writeln();
      }
    }
  } else {
    if (artifact.payload.deltaNote.isNotEmpty) {
      buf
        ..writeln('> 最新进展：${artifact.payload.deltaNote}')
        ..writeln();
    }
    if (artifact.payload.summaryMd.isNotEmpty) {
      buf
        ..writeln('## 核心研判')
        ..writeln()
        ..writeln(artifact.payload.summaryMd.trim())
        ..writeln();
    }
    if (artifact.payload.consensusMd.isNotEmpty) {
      buf
        ..writeln('## 主流共识')
        ..writeln()
        ..writeln(artifact.payload.consensusMd.trim())
        ..writeln();
    }
    if (artifact.payload.minorityMd.isNotEmpty) {
      buf
        ..writeln('## 少数派与反方亲历')
        ..writeln()
        ..writeln(artifact.payload.minorityMd.trim())
        ..writeln();
    }
  }

  if (artifact.qaTurns.isNotEmpty) {
    buf
      ..writeln('## 溯源追问记录')
      ..writeln();
    for (final turn in artifact.qaTurns) {
      buf
        ..writeln('### Q: ${turn.question}')
        ..writeln()
        ..writeln(turn.answerMd.trim())
        ..writeln();
    }
  }

  if (artifact.payload.sources.isNotEmpty) {
    buf
      ..writeln('## 来源索引')
      ..writeln();
    for (final src in artifact.payload.sources) {
      final link = src.url != null && src.url!.isNotEmpty
          ? src.url!
          : (src.threadId != null && src.threadId!.isNotEmpty
                ? adapter
                      .threadWebUri(src.threadId!, postId: src.postId)
                      .toString()
                : '');
      if (link.isNotEmpty) {
        buf.writeln('- **[${src.key}]** [${src.title}]($link)');
      } else {
        buf.writeln('- **[${src.key}]** ${src.title}');
      }
    }
  }

  return buf.toString();
}
