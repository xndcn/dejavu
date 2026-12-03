import 'dart:async';

import 'package:forum_core/forum_core.dart';

import 'agent_tools.dart';
import 'citations.dart';
import 'editorial_request.dart';
import 'followup_stream_filter.dart';
import 'intelligence_source.dart';
import 'living_artifact.dart';
import 'llm_provider.dart';
import 'openai_compatible_provider.dart';
import 'prompt_registry.dart';
import 'step_ledger.dart';
import 'stores.dart';
import 'web_search_policy.dart';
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

  /// Runs an incremental update for today's Daily Chronicle (`daily:<today>`).
  /// Prepends a brand-new [TimelineDeltaEntry] with its own independent agent
  /// trajectory (`steps`, `elapsedMs`, `auditSummary`) while preserving all
  /// earlier entries on that date untouched.
  Future<LivingArtifact> runDailyDelta({
    String? dateKey,
    bool webSearchEnabled = false,
    LlmCancelToken? cancelToken,
    StepLedgerCallback? onLedger,
    void Function(String delta)? onDelta,
    bool Function(String toolName)? onToolSkipRequested,
  }) async {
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

    final resolvedPrompt = await prompts.resolve(
      AiPromptKey.dailyDelta,
      variables: <String, String>{
        'date': targetDate,
        'watchlist_topics': pinnedList,
      },
    );

    final run = await _executeAgent(
      feature: AiFeature.dailyChronicle,
      basePrompt: resolvedPrompt.text,
      userMessage:
          '目标刊期：$targetDate\n'
          '增量时间窗：$windowLabel（since_ts=${prevWatermarkMs ~/ 1000}）\n'
          '持续追踪专题清单：\n$pinnedList\n\n'
          '请先调用 get_board_delta 获取自上次水位以来的新增热帖、飙升帖与已读异动帖，'
          '对最值得展开的帖子调用 read_thread_delta / read_thread_floors 核实关键内容，'
          '并用精炼报刊语风产出本次增量条目。',
      webSearchEnabled: webSearchEnabled,
      cancelToken: cancelToken,
      onLedger: onLedger,
      onDelta: onDelta,
      onToolSkipRequested: onToolSkipRequested,
    );

    final parsedItems = parseTimelineItems(run.body);
    final newEntry = TimelineDeltaEntry(
      id: 'delta_$nowMs',
      windowLabel: windowLabel,
      createdAtMs: nowMs,
      watermarkFromMs: prevWatermarkMs,
      watermarkToMs: nowMs,
      markdown: run.body,
      items: parsedItems,
      citations: run.citations
          .where((c) => c.kind != AiCitationKind.web)
          .toList(),
      webCitations: run.citations
          .where((c) => c.kind == AiCitationKind.web)
          .toList(),
      steps: run.ledger.steps,
      elapsedMs: run.ledger.elapsedMs,
      auditSummary: run.ledger.buildReceiptSummary(),
      model: request.model,
    );

    final mergedSources = _mergeArtifactSources(
      existing?.payload.sources ?? const <ArtifactSourceEntry>[],
      run.citations,
      userReadThreadIds: const <String>{},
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
      ),
      qaTurns: existing?.qaTurns ?? const <ArtifactQaTurn>[],
      promptHash: resolvedPrompt.promptHash,
      createdAtMs: existing?.createdAtMs ?? nowMs,
      updatedAtMs: nowMs,
    );
    await store.save(updated);

    // Lightly cross-link any pinned dossiers whose title/keywords appear in the new delta.
    await _updatePinnedDossiersFromDelta(pinnedDossiers, parsedItems, nowMs);
    return updated;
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
          '请整理 $dateKey 社区最具代表性的讨论与热点进展（可调用 list_board_threads / search_forum_cache / peek_thread 查证），'
          '每条使用 `### [标签] 标题` 并附带 [T#] 引用。',
      webSearchEnabled: webSearchEnabled,
      cancelToken: cancelToken,
      onLedger: onLedger,
      onDelta: onDelta,
      onToolSkipRequested: onToolSkipRequested,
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
            '请对有新回复的已读帖按需调用 read_thread_delta 提炼看完后的剧情续报，并结合当日活跃讨论推荐 2–3 篇未读遗珠。',
        webSearchEnabled: webSearchEnabled,
        cancelToken: cancelToken,
        onLedger: onLedger,
        onToolSkipRequested: onToolSkipRequested,
        initialCollector: preCitations,
        threadAliases: threadAliases,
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
          '请自主拆解关键词调用 search_forum_remote / search_forum_cache，'
          '挑选高价值长帖用 read_thread_floors / search_thread_floors 核实一手亲历与正反方分歧，'
          '按「## 核心研判」「## 主流共识」「## 少数派与反方亲历」三节输出深度研报。',
      webSearchEnabled: webSearchEnabled,
      cancelToken: cancelToken,
      onLedger: onLedger,
      onDelta: onDelta,
      onToolSkipRequested: onToolSkipRequested,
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
  );

  Future<
    ({
      String body,
      List<String> followups,
      List<AiCitationSource> citations,
      AiStepLedgerSnapshot ledger,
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
  }) async {
    final token = cancelToken ?? LlmCancelToken();
    final collector = initialCollector ?? AiCitationCollector();
    final ledger = AiStepLedgerController(onSnapshot: onLedger);
    final overrides = await prompts.loadOverrideMap();
    final toolset = DejavuAgentToolset(
      forum: forum,
      citations: collector,
      cancelToken: token,
      webSearchConfig: request.webSearchConfig,
      webSearchEngine: webSearchEngine,
      urlFetcher: urlFetcher,
      threadAliases: threadAliases,
      prompts: prompts,
      promptOverrides: overrides,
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
    );

    final filter = FollowupStreamFilter();
    final result = await request.runAgent(
      forum.siteId,
      feature,
      systemPrompt: systemPrompt,
      messages: messages,
      tools: toolset.forIntelligence(webEnabled: webSearchEnabled),
      maxTurns: 6,
      webSearchEnabled: webSearchEnabled,
      citationCollector: collector,
      ledgerController: ledger,
      cancelToken: token,
      onToolSkipRequested: onToolSkipRequested,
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
    );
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
          r'\[(T\d+|W\d+|\d+)\]',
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
        for (final m in RegExp(r'\[(T\d+|W\d+|\d+)\]').allMatches(markdown))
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
  }) {
    final byKey = <String, ArtifactSourceEntry>{
      for (final s in existing) s.key: s,
    };
    for (final c in incoming) {
      if (c.key.isEmpty) continue;
      final origin = c.kind == AiCitationKind.web
          ? ArtifactSourceOrigin.web
          : (c.threadId != null && userReadThreadIds.contains(c.threadId)
                ? ArtifactSourceOrigin.userRead
                : ArtifactSourceOrigin.agentDiscovered);
      byKey[c.key] = ArtifactSourceEntry(
        key: c.key,
        origin: origin,
        title: c.title.isNotEmpty ? c.title : c.label,
        excerpt: c.excerpt,
        meta: c.meta,
        threadId: c.threadId,
        postId: c.postId,
        url: c.url,
      );
    }
    return byKey.values.toList();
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
