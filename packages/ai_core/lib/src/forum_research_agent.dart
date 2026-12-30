import 'dart:async';
import 'dart:convert';

import 'package:forum_core/forum_core.dart';

import 'agent_tools.dart';
import 'genkit_agent.dart' show kAgentSafetyMaxTurns;
import 'image_reading_service.dart';
import 'citations.dart';
import 'daily_catchup.dart';
import 'daily_catchup_pipeline.dart';
import 'editorial_request.dart';
import 'followup_stream_filter.dart';
import 'intelligence_source.dart';
import 'living_artifact.dart';
import 'reader_memory.dart';
import 'llm_provider.dart';
import 'llm_trace.dart';
import 'openai_compatible_provider.dart';
import 'progress.dart';
import 'prompt_registry.dart';
import 'step_ledger.dart';
import 'stores.dart';
import 'structured_schemas.dart';
import 'web_search_policy.dart';
import 'vfs/forum_vfs.dart';
import 'vfs/vfs_toolset.dart';
import 'web_tools.dart';

final class PrePostDuplicateMatch {
  const PrePostDuplicateMatch({
    required this.ref,
    required this.thread,
    required this.jumpFloor,
    required this.reason,
  });
  final String ref, reason;
  final ThreadSummary thread;
  final int jumpFloor;
  String get threadId => thread.id;
  String get title => thread.title;
}

final class PrePostDuplicateCheckResult {
  static const artifactIdPrefix = 'qa:duplicate:';
  static String matchCountText(int count) => '发现 $count 篇高重合讨论';

  const PrePostDuplicateCheckResult({
    required this.matches,
    required this.verdict,
    required this.searchedRemote,
    required this.artifact,
  });
  final List<PrePostDuplicateMatch> matches;
  final String verdict;
  final bool searchedRemote;
  final LivingArtifact artifact;
  bool get hasDuplicates => matches.isNotEmpty;
  List<ArtifactSourceEntry> get sources => artifact.payload.sources;
  String get summaryMd => artifact.payload.summaryMd;
}

/// Unified AI-Native Forum Research Agent powering:
/// - Today's Catchup Cards + Topic Folding (`runDailyCatchup` / `regenerateCatchupCard` / `discardCatchupEdition`)
/// - Past-Day Frozen Recap (`runDayRecap`)
/// - Grounded Daily Artifact Follow-up Q&A & AI Search (`askArtifact` / `askForumGlobal`)
/// - Member Dossier AI Profile & Q&A (`runMemberProfile` / `runMemberProfileQa`)
/// - Obsidian-compatible Markdown export (`exportArtifactToMarkdown`)
class ForumResearchAgent {
  ForumResearchAgent({
    required this.request,
    this.imageService,
    this.pendingResume,
    required this.store,
    required this.forum,
    this.prompts = const PromptRegistry(),
    this.clock = DateTime.now,
    this.webSearchEngine,
    this.urlFetcher,
  });

  final ImageReadingService? imageService;
  final Future<void>? Function()? pendingResume;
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

  DailyCatchupPipeline get _catchupPipeline => DailyCatchupPipeline(
    pendingResume: pendingResume,
    imageService: imageService,
    request: request,
    store: store,
    forum: forum,
    prompts: prompts,
    clock: clock,
  );

  /// Runs today's manual "追平" pipeline (§4.1):
  /// Stage 0 sync/filter (zero token) -> Stage 1 triage & topics ->
  /// Stage 2 per-thread catchup cards (concurrency 2, cached, validated).
  Future<LivingArtifact> runDailyCatchup({
    String? dateKey,
    List<String>? boardIds,
    LlmCancelToken? cancelToken,
    ProgressCallback? onProgress,
    StepLedgerCallback? onLedger,
    bool Function(String toolName)? onToolSkipRequested,
    void Function(CatchupEdition partialEdition)? onEditionUpdate,
  }) => _catchupPipeline.runDailyCatchup(
    dateKey: dateKey,
    boardIds: boardIds,
    cancelToken: cancelToken,
    onProgress: onProgress,
    onLedger: onLedger,
    onToolSkipRequested: onToolSkipRequested,
    onEditionUpdate: onEditionUpdate,
  );

  /// Regenerates a single catchup card inside [editionId] (retry / invalidated / manual).
  Future<LivingArtifact> regenerateCatchupCard({
    required String dateKey,
    required String editionId,
    required String cardId,
    String? boardId,
    LlmCancelToken? cancelToken,
  }) => _catchupPipeline.regenerateCatchupCard(
    dateKey: dateKey,
    editionId: editionId,
    cardId: cardId,
    boardId: boardId,
    cancelToken: cancelToken,
  );

  /// Discards an edition (e.g. user discards a cancelled partial edition) so
  /// `lastEditionToMs` does not advance.
  Future<LivingArtifact?> discardCatchupEdition({
    required String dateKey,
    required String editionId,
    String? boardId,
  }) => _catchupPipeline.discardCatchupEdition(
    dateKey: dateKey,
    editionId: editionId,
    boardId: boardId,
  );

  /// Runs the frozen past-day "日终回顾" pipeline (§4.2, D4, D6).
  Future<LivingArtifact> runDayRecap({
    void Function(DayRecap partialRecap, String? activeSection)? onRecapUpdate,
    required String dateKey,
    List<String>? boardIds,
    LlmCancelToken? cancelToken,
    ProgressCallback? onProgress,
    StepLedgerCallback? onLedger,
    bool Function(String toolName)? onToolSkipRequested,
  }) => _catchupPipeline.runDayRecap(
    onRecapUpdate: onRecapUpdate,
    dateKey: dateKey,
    boardIds: boardIds,
    cancelToken: cancelToken,
    onProgress: onProgress,
    onLedger: onLedger,
    onToolSkipRequested: onToolSkipRequested,
  );

  /// Loads the local consolidated [ReaderMemoryProfile] (expired quests pruned).
  Future<ReaderMemoryProfile> loadReaderMemoryProfile() =>
      _catchupPipeline.loadReaderMemoryProfile();

  /// Persists edits to the local [ReaderMemoryProfile].
  Future<ReaderMemoryProfile> saveReaderMemoryProfile(
    ReaderMemoryProfile profile,
  ) => _catchupPipeline.saveReaderMemoryProfile(profile);

  /// Accept or ignore an optional proposal in a frozen journal.
  Future<({LivingArtifact? dailyArtifact, ReaderMemoryProfile profile})>
  resolveDreamProposal({
    required String dateKey,
    String? boardId,
    required String proposalId,
    required bool accept,
  }) => store.resolveRecapProposal(
    siteId: forum.siteId,
    artifactId: LivingArtifact.dailyId(dateKey, boardId: boardId),
    nowMs: clock().millisecondsSinceEpoch,
    proposalId: proposalId,
    accept: accept,
  );

  /// Checks the completed recap date and local evidence without calling a model.
  Future<AutoDreamPlan?> prepareAutomaticDream(
    String dateKey,
    LlmCancelToken cancelToken,
  ) => _catchupPipeline.prepareAutomaticDream(dateKey, cancelToken);

  /// Manual and automatic runs both apply validated memory changes directly.
  Future<ReaderMemoryProfile> runMemoryDreamConsolidation({
    AutoDreamPlan? automatic,
    int lookbackDays = 14,
    LlmCancelToken? cancelToken,
    ProgressCallback? onProgress,
  }) => _catchupPipeline.runMemoryDreamConsolidation(
    automatic: automatic,
    lookbackDays: lookbackDays,
    cancelToken: cancelToken,
    onProgress: onProgress,
  );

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
        ? _buildDailyContextSummary(artifact.payload)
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
      readerMemorySlice: ReaderMemorySlice.core,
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

  static String _buildDailyContextSummary(LivingArtifactPayload payload) {
    final catchup = payload.catchup;
    if (catchup != null) {
      final parts = <String>[];
      if (catchup.recap != null) {
        final r = catchup.recap!;
        if (r.hasJournal) {
          parts.add('【昨日手账】${r.journalTitle}：${r.journalProse}');
        } else if (r.dayLine.isNotEmpty) {
          parts.add('【日终回顾】${r.dayLine}');
        }
        for (final u in r.readUpdates.take(6)) {
          parts.add('- ${u.title}：${u.after}');
        }
        for (final m in r.missed.take(5)) {
          parts.add('- 错过：${m.title}（${m.angle}）');
        }
      }
      if (catchup.editions.isNotEmpty) {
        final ed = catchup.editions.last;
        if (ed.brief != null) {
          final b = ed.brief!;
          parts.add('【最新追平简报】${b.pulse}');
          for (final f in b.followUpdates.take(4)) {
            parts.add('- 追更 ${f.title}：${f.update}');
          }
          for (final s in b.leadStories.take(4)) {
            parts.add('- 头条 ${s.headline}：${s.prose}');
          }
          for (final f in b.freshThreads) {
            parts.add(
              '- 新帖首发 ${f.sources.map((p) => p.title).join(" · ")}：${f.gist}',
            );
          }
          for (final q in b.quickScan.take(6)) {
            parts.add('- 速览 ${q.title}：${q.oneLiner}');
          }
          for (final sr in b.serendipity.take(2)) {
            parts.add(
              '- 破茧 ${sr.sources.map((p) => p.title).join(" · ")}：${sr.angle}',
            );
          }
        } else {
          parts.add('【最新追平】共 ${ed.cards.length} 张卡片');
          for (final c in ed.cards.take(10)) {
            parts.add('- ${c.title}：${c.gist ?? ''}');
          }
        }
      }
      if (parts.isNotEmpty) return _clip(parts.join('\n'), 1800);
    }
    return payload.timelineEntries
        .take(3)
        .map((e) => '【${e.windowLabel}】\n${_clip(e.markdown, 600)}')
        .join('\n\n');
  }

  /// Runs an AI Search / cross-forum Q&A turn and persists it as a
  /// [LivingArtifact] (`kind == LivingArtifactKind.adHocQa`).
  ///
  /// - When [includeRemoteForum] is `false` (default pure-local mode),
  ///   `forum_sync` is physically removed from [DejavuVfsToolset]. Authorized images may still
  ///   be downloaded. The agent searches only local cache,
  ///   personal `/me/` notes/highlights/favorites/footprints, and local AI
  ///   memory (`/memory/`).
  /// - When [existingSession] is provided, appends a multi-turn follow-up to
  ///   that `adHocQa` artifact while carrying forward recent turns and
  ///   pre-registered `[T#]`/`[P#]`/`[W#]` citation keys.
  Future<LivingArtifact> askForumGlobal({
    required String question,
    LivingArtifact? existingSession,
    LivingArtifact? attachToArtifact,
    bool includeRemoteForum = false,
    bool webSearchEnabled = false,
    List<String>? scopedBoardIds,
    String? sessionIdOverride,
    LlmCancelToken? cancelToken,
    StepLedgerCallback? onLedger,
    void Function(String delta)? onDelta,
    bool Function(String toolName)? onToolSkipRequested,
  }) async {
    final trimmed = question.trim();
    final baseSession = existingSession ?? attachToArtifact;
    if (trimmed.isEmpty && baseSession != null) return baseSession;
    final nowLocal = clock().toLocal();
    final nowMs = nowLocal.toUtc().millisecondsSinceEpoch;
    final resolvedPrompt = await prompts.resolve(
      AiPromptKey.forumGlobalQa,
      variables: <String, String>{'date': localDateKey(nowLocal)},
    );

    final preCollector = AiCitationCollector();
    final aliases = <String, String>{};
    if (baseSession != null) {
      for (final src in baseSession.payload.sources) {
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

    final effectiveScopedBoards = scopedBoardIds ?? forum.visibleBoardIds;
    final boardScopeHint =
        (effectiveScopedBoards != null && effectiveScopedBoards.isNotEmpty)
        ? '\n\n【当前限定版块范围】\n'
              'Scoped boards: ${effectiveScopedBoards.map((id) => '$id (${forum.catalog.label(id)})').join(', ')}。'
              '查询 `v_threads` / `v_posts` / `forum_sync` 时请优先限定在上述版块（含其子版）范围内，避免混入未订阅或非目标版块的帖子。'
        : '';
    final scopeGuard = includeRemoteForum
        ? '\n\n【当前检索范围：本地知识库 + 4D4Y 全站远端】\n'
              '本地不足或用户要求站内查证时用 forum_sync。找主题用 search_remote 默认标题搜索。'
              '找正文原话、回帖、故障码或标题可能不含的细节，直接用 forum_sync(action="search_remote", search_type="fulltext", query="关键短语")，避免先搜标题触发冷却。'
              '两种搜索默认不限时间。未限定时间或找旧帖时省略 days。只在用户限定近期时传 days（如近一周传 7），日期不拼入关键词。'
              '指定起止日期或无精确档位时，用能覆盖该时段的范围召回，逐楼核对时间，区分发帖与末回。标题搜索首页还会合并本地缓存。'
              '搜索结果分页，回执的 has_more 表示后面还有结果。归纳一段时间、统计全貌或比较多方观点时，首次就传 pages（3 到 5），再按 next_page 续取，直到 has_more=false 或额度用完。只找某个答案时，证据足够即停。'
              '作答时按回执说明覆盖范围：取完就不必声明只看了首页。没取完要写明已取多少条、站内共多少条（回执没给总数就写总数未知）、为何停下，且不得据此断定讨论的起止时间或总量。'
              '归纳讨论前先读完 saved_to 里的全部命中，分清各类内容各占多少。只有少数几条谈到的事，写明是其中几条，不说成「集中在」「主要在谈」。'
              '全文摘要仅供筛选。用 forum_sync(action="fetch_thread", post_id="命中的pid") 定位，再用 sh 读返回路径，按原楼标 [T1#4] 等。失败或未命中不能推断全站没有。$boardScopeHint'
        : '\n\n【当前检索范围：仅本地缓存与个人笔记（不远端同步帖子）】\n'
              '本轮未开放 `forum_sync` 工具，请使用 `sql` 与 `sh` 检索本地缓存正文/主题、`/me/` 朱批划线/笔记/收藏/足迹、历史日报与单帖摘要。严禁编造未检索到的远端帖子；若本地资料不足以完整回答，请在结尾如实说明本地覆盖范围，并提示用户可勾选「含 4D4Y 全站搜索」补充查证。$boardScopeHint';
    final messages = <LlmMessage>[];
    if (baseSession != null &&
        (baseSession.qaTurns.isNotEmpty ||
            baseSession.payload.sources.isNotEmpty)) {
      final srcBuf = StringBuffer()
        ..writeln('当前 AI 搜索会话：《${baseSession.title}》');
      if (baseSession.payload.sources.isNotEmpty) {
        srcBuf.writeln('已登记来源编号（请沿用已有编号，勿重复重编）：');
        for (final s in baseSession.payload.sources.take(20)) {
          srcBuf.writeln(
            '- [${s.key}] ${s.title}${s.threadId != null ? ' (thread_id=${s.threadId})' : ''}',
          );
        }
      }
      messages.add(LlmMessage.user(srcBuf.toString().trim()));
      for (final t in baseSession.qaTurns.reversed.take(4).toList().reversed) {
        messages.add(LlmMessage.user(t.question));
        messages.add(LlmMessage.assistant(_clip(t.answerMd, 600)));
      }
    }
    messages.add(LlmMessage.user(trimmed));

    final run = await _executeAgentMessages(
      feature: AiFeature.forumGlobalQa,
      basePrompt:
          '${resolvedPrompt.text}$scopeGuard 先查 v_image_readings，仅按需使用 view_image 查验已授权帖子的配图。',
      messages: messages,
      webSearchEnabled: webSearchEnabled,
      enableImages: true,
      remoteForumEnabled: includeRemoteForum,
      readerMemorySlice: ReaderMemorySlice.core,
      cancelToken: cancelToken,
      onLedger: onLedger,
      onDelta: onDelta,
      onToolSkipRequested: onToolSkipRequested,
      initialCollector: preCollector,
      threadAliases: aliases,
      runTitle: 'AI 搜索 · ${_clip(trimmed, 24)}',
      focus: ForumVfsFocus(
        taskTitle: includeRemoteForum ? 'AI 搜索（含 4D4Y 全站）' : 'AI 搜索（本地知识库）',
        dateKey: localDateKey(nowLocal),
        scopedBoardIds: effectiveScopedBoards,
      ),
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
      isGlobalAsk: includeRemoteForum,
    );

    if (baseSession != null) {
      final mergedSources = _mergeMemberProfileSources(
        baseSession.payload.sources,
        run.citations,
      );
      final updated = baseSession.copyWith(
        watermarkMs: nowMs,
        payload: baseSession.payload.copyWith(
          summaryMd: baseSession.kind == LivingArtifactKind.adHocQa
              ? run.body
              : baseSession.payload.summaryMd,
          sources: mergedSources,
          suggestedFollowups: run.followups.isNotEmpty
              ? run.followups
              : baseSession.payload.suggestedFollowups,
          steps: run.ledger.steps,
          elapsedMs: run.ledger.elapsedMs,
          auditSummary: run.ledger.buildReceiptSummary(),
          model: request.model,
        ),
        qaTurns: <ArtifactQaTurn>[...baseSession.qaTurns, turn],
        updatedAtMs: nowMs,
      );
      await store.save(updated);
      return updated;
    }

    final qaArtifact = LivingArtifact(
      siteId: forum.siteId,
      id: sessionIdOverride ?? 'qa:$nowMs',
      kind: LivingArtifactKind.adHocQa,
      title: _clip(trimmed, 24),
      brief: trimmed,
      watermarkMs: nowMs,
      payload: LivingArtifactPayload(
        summaryMd: run.body,
        sources: _mergeMemberProfileSources(
          const <ArtifactSourceEntry>[],
          run.citations,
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

  /// Ephemeral until the reader explicitly hands the result to AI Search.
  Future<PrePostDuplicateCheckResult> checkDuplicateBeforePost({
    required String boardId,
    required String subject,
    String body = '',
    String? typeName,
    bool includeRemoteForum = true,
    LlmCancelToken? cancelToken,
    StepLedgerCallback? onLedger,
    ProgressCallback? onProgress,
    bool Function(String toolName)? onToolSkipRequested,
  }) async {
    cancelToken?.check();
    if (subject.trim().runes.length < 4) {
      throw const LlmOtherException('请先输入至少四个字的标题');
    }
    onProgress?.call(
      const AiStageProgress(
        stepIndex: 1,
        totalSteps: 3,
        fraction: 0,
        title: '整理发帖线索',
      ),
    );
    final now = clock();
    final date = localDateKey(now.toLocal());
    final resolved = await prompts.resolve(
      AiPromptKey.composerDuplicateCheck,
      variables: {'date': date},
    );
    final collector = AiCitationCollector();
    cancelToken?.check();
    final scope = includeRemoteForum
        ? '本轮开放 4D4Y 站内搜索。'
        : '本轮仅查本地缓存，未开放 forum_sync。';
    onProgress?.call(
      const AiStageProgress(
        stepIndex: 2,
        totalSteps: 3,
        fraction: 1 / 3,
        title: '检索相关讨论',
      ),
    );
    final run = await _executeAgentMessages(
      feature: AiFeature.prePostDuplicateCheck,
      basePrompt: '${resolved.text}\n$scope',
      messages: [
        LlmMessage.user(
          jsonEncode({
            'board_id': boardId,
            'board': forum.catalog.label(boardId),
            'type': ?typeName,
            'subject': subject.trim(),
            'body': body,
            'date': date,
          }),
        ),
      ],
      initialCollector: collector,
      webSearchEnabled: false,
      remoteForumEnabled: includeRemoteForum,
      maxTurns: 5,
      responseFormat: LlmResponseFormat.jsonSchema(
        name: 'composer_duplicate_check',
        schema: kComposerDuplicateJsonSchema,
      ),
      cancelToken: cancelToken,
      onLedger: onLedger,
      onToolSkipRequested: onToolSkipRequested,
      runTitle: '发帖前搜论坛判重',
      focus: ForumVfsFocus(
        taskTitle: '发帖前搜论坛判重',
        dateKey: date,
        scopedBoardIds: forum.visibleBoardIds,
      ),
    );
    cancelToken?.check();
    onProgress?.call(
      const AiStageProgress(
        stepIndex: 3,
        totalSteps: 3,
        fraction: 2 / 3,
        title: '核对原帖与楼层',
      ),
    );
    cancelToken?.check();
    if (!run.ledger.steps.any(
      (e) =>
          e.status == AiStepStatus.done &&
          const {'forum_sync', 'sql', 'sh'}.contains(e.toolName),
    )) {
      throw const LlmOtherException('未完成有效检索，请检查网络和模型工具支持后重试');
    }
    const invalid = LlmOtherException('判重结果无法核实，请重查');
    final Object? decoded;
    try {
      decoded = jsonDecode(run.body);
    } on FormatException {
      throw invalid;
    }
    if (decoded case {
      'has_duplicates': final bool hasDuplicates,
      'verdict': final String verdict,
      'matches': final List<Object?> rows,
    }) {
      if (verdict.trim().isEmpty || hasDuplicates != rows.isNotEmpty) {
        throw invalid;
      }
      final byKey = collector.byKey;
      final matches = <PrePostDuplicateMatch>[];
      final verified = <String, ThreadSummary>{};
      for (final row in rows) {
        if (row case {
          'ref': final String ref,
          'thread_id': final String tid,
          'title': String(),
          'reason': final String reason,
          'jump_floor': final int floor,
        }) {
          final src = byKey[ref];
          if (src == null ||
              src.kind != AiCitationKind.thread ||
              src.threadId != tid ||
              verified.containsKey(tid) ||
              reason.trim().isEmpty) {
            continue;
          }
          // SQL aliases alone are insufficient evidence. Require an actual
          // forum result or a matching cached thread, and use its real title.
          final thread =
              run.tools.retrievedThread(tid) ??
              await forum.loadCachedThreadMeta(tid);
          cancelToken?.check();
          if (thread == null ||
              thread.id != tid ||
              run.tools.vfs.allowedBoardIds?.contains(thread.boardId) ==
                  false) {
            continue;
          }
          var jumpFloor = 1;
          if (floor > 1) {
            final posts = await forum.loadCachedThreadPosts(tid);
            cancelToken?.check();
            if (posts.any((p) => !p.isDeleted && p.floor == floor)) {
              jumpFloor = floor;
            }
          }
          verified[tid] = thread;
          matches.add(
            PrePostDuplicateMatch(
              ref: ref,
              thread: thread,
              jumpFloor: jumpFloor,
              reason: _plainLine(reason, 55),
            ),
          );
        }
      }
      if (hasDuplicates && matches.isEmpty) throw invalid;
      final remote = run.tools.searchedRemote;
      final summary = matches.length != rows.length
          ? PrePostDuplicateCheckResult.matchCountText(matches.length)
          : _plainLine(verdict, 40);
      final conclusion = remote
          ? summary
          : '仅查本地缓存 · ${matches.isEmpty ? "未发现明显重复讨论" : summary}';
      final markdown = [
        conclusion,
        for (final m in matches)
          '- ${_plainLine(m.title, 100)} [${m.ref}#${m.jumpFloor}] · ${m.reason}',
      ].join('\n\n');
      final sources = _mergeArtifactSources(
        const [],
        collector.sources,
        userReadThreadIds: const {},
        replyCountByThreadId: verified.map((k, v) => MapEntry(k, v.replyCount)),
        boardIdByThreadId: verified.map((k, v) => MapEntry(k, v.boardId)),
      );
      final ms = now.millisecondsSinceEpoch;
      final question = '发帖前查重 · ${subject.trim()}';
      final ledger = run.ledger;
      final artifact = LivingArtifact(
        siteId: forum.siteId,
        id: '${PrePostDuplicateCheckResult.artifactIdPrefix}${now.microsecondsSinceEpoch}',
        kind: LivingArtifactKind.adHocQa,
        title: _clip(question, 28),
        brief: question,
        watermarkMs: ms,
        payload: LivingArtifactPayload(
          summaryMd: markdown,
          sources: sources,
          steps: ledger.steps,
          elapsedMs: ledger.elapsedMs,
          auditSummary: ledger.buildReceiptSummary(),
          model: request.model,
        ),
        qaTurns: [
          ArtifactQaTurn(
            id: 'gqa_$ms',
            question: question,
            answerMd: markdown,
            citations: collector.sources,
            steps: ledger.steps,
            elapsedMs: ledger.elapsedMs,
            auditSummary: ledger.buildReceiptSummary(),
            model: request.model,
            createdAtMs: ms,
            isGlobalAsk: remote,
          ),
        ],
        promptHash: resolved.promptHash,
        createdAtMs: ms,
        updatedAtMs: ms,
      );
      return PrePostDuplicateCheckResult(
        matches: List.unmodifiable(matches),
        verdict: conclusion,
        searchedRemote: remote,
        artifact: artifact,
      );
    }
    throw invalid;
  }

  static String _plainLine(String text, int limit) {
    final plain = text
        .replaceAll(RegExp(r'[\[\]<>]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return String.fromCharCodes(plain.runes.take(limit));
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
      if (c.key.isEmpty || c.imageKey != null) continue;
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

  Future<
    ({
      String body,
      List<String> followups,
      List<AiCitationSource> citations,
      AiStepLedgerSnapshot ledger,
      String? runId,
      DejavuVfsToolset tools,
    })
  >
  _executeAgentMessages({
    required AiFeature feature,
    required String basePrompt,
    required List<LlmMessage> messages,
    required bool webSearchEnabled,
    int maxTurns = kAgentSafetyMaxTurns,
    LlmResponseFormat? responseFormat,
    bool enableImages = false,
    bool remoteForumEnabled = true,
    ReaderMemorySlice readerMemorySlice = ReaderMemorySlice.none,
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
      imageService: enableImages ? imageService : null,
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

    String memoryEnvelope = '';
    if (readerMemorySlice != ReaderMemorySlice.none) {
      final profile = await loadReaderMemoryProfile();
      memoryEnvelope = profile.toSystemMemoryEnvelope(
        slice: readerMemorySlice,
        nowMs: clock().toUtc().millisecondsSinceEpoch,
      );
    }

    final systemPrompt = await resolveAgentToolSystemPrompt(
      prompts: prompts,
      basePrompt: basePrompt,
      webSearchEnabled: webSearchEnabled,
      useNativeWebSearch: useNativeWeb,
      isThreadScope: false,
      vfsGuideManifest: toolset.vfs.renderVfsGuide(),
      readerMemoryEnvelope: memoryEnvelope,
    );

    final filter = FollowupStreamFilter();
    final result = await request.runAgent(
      forum.siteId,
      feature,
      maxTurns: maxTurns,
      responseFormat: responseFormat,
      maxTurnsSynthesisPrompt: responseFormat == null
          ? null
          : '停止调用工具。只根据已返回的材料，严格按约定 JSON 格式输出判重结果，注明检索范围。',
      systemPrompt: systemPrompt,
      messages: messages,
      tools: toolset.buildTools(
        webEnabled: webSearchEnabled,
        remoteForumEnabled: remoteForumEnabled,
      ),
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
      tools: toolset,
      body: responseFormat == null ? split.answer.trim() : result.text,
      followups: split.followups,
      citations: result.citations,
      ledger: result.ledger,
      runId: result.runId,
    );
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
      if (c.key.isEmpty || c.imageKey != null) continue;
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
    LivingArtifactKind.adHocQa => 'ai-search-qa',
    LivingArtifactKind.memberProfile => 'member-profile',
    LivingArtifactKind.readerMemory => 'reader-memory',
  };
  final tags = <String>['dejavu', artifact.siteId, typeStr];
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
    final catchup = artifact.payload.catchup;
    if (catchup != null) {
      for (final ed in catchup.editions.reversed) {
        if (ed.isQuiet) {
          buf
            ..writeln('## ${ed.statusLine ?? '无新回复'}')
            ..writeln();
          continue;
        }
        if (ed.brief != null) {
          final br = ed.brief!;
          final mdHeader = br.isDelta
              ? (br.leadStories.isEmpty && br.scanCount == 0
                    ? '## 增量续刊简报'
                    : '## 增量续刊简报 · ${br.leadStories.length} 条头条 · ${br.scanCount} 条速览')
              : '## 总编追平简报 · ${br.leadStories.length} 条头条 · ${br.scanCount} 条速览';
          buf
            ..writeln(mdHeader)
            ..writeln();
          if (br.pulse.isNotEmpty) {
            final pulseTitle = br.isDelta ? '✦ 本窗变化' : '✦ 今日气象';
            buf
              ..writeln('> $pulseTitle：${br.pulse}')
              ..writeln();
          }
          if (br.followUpdates.isNotEmpty) {
            buf.writeln('### 你在追的');
            for (final f in br.followUpdates) {
              final uri = adapter.threadWebUri(f.threadId);
              buf.writeln(
                '- **[${f.title}]($uri)**：${f.update} (#${f.jumpFloor})',
              );
            }
            buf.writeln();
          }
          if (br.leadStories.isNotEmpty) {
            buf.writeln('### 头条深读');
            for (final s in br.leadStories) {
              final prefix = s.isUpdate ? '[续报] ' : '';
              buf
                ..writeln('#### $prefix${s.headline}')
                ..writeln(s.prose);
              if (s.takeaway.isNotEmpty) buf.writeln('\n> 要点：${s.takeaway}');
              for (final side in s.sides) {
                buf.writeln('- **${side.label}**：${side.view}');
              }
              buf.writeln();
            }
          }
          if (br.freshThreads.isNotEmpty) {
            buf.writeln('### 本窗新帖首发');
            for (final f in br.freshThreads) {
              final links = f.sources
                  .map(
                    (p) => '[${p.title}](${adapter.threadWebUri(p.threadId)})',
                  )
                  .join(' · ');
              buf.writeln('- $links · ${f.gist}');
            }
            buf.writeln();
          }
          if (br.quickScan.isNotEmpty) {
            buf.writeln('### 速览电报');
            for (final q in br.quickScan) {
              final uri = adapter.threadWebUri(q.threadId);
              buf.writeln('- [${q.tag}] ${q.oneLiner} ([原帖]($uri))');
            }
            buf.writeln();
          }
          if (br.serendipity.isNotEmpty) {
            buf.writeln('### 破茧一隅');
            for (final sr in br.serendipity) {
              final links = sr.sources
                  .map(
                    (p) => '[${p.title}](${adapter.threadWebUri(p.threadId)})',
                  )
                  .join(' · ');
              buf.writeln('- $links · ${sr.angle}');
            }
            buf.writeln();
          }
        } else {
          buf
            ..writeln('## 追平 · ${ed.cards.length} 张卡')
            ..writeln();
          for (final card in ed.cards) {
            final uri = adapter.threadWebUri(card.threadId);
            buf.writeln('### [${card.title}]($uri) (+${card.windowReplies} 回)');
            if (card.gist != null && card.gist!.isNotEmpty) {
              buf.writeln(card.gist);
            }
            for (final pt in card.points) {
              buf.writeln(
                '- ${pt.text} (${pt.floors.map((f) => '#$f').join(', ')})',
              );
            }
            buf.writeln();
          }
        }
      }
      final dayRecap = catchup.recap;
      if (dayRecap != null) {
        buf
          ..writeln('## 日终回顾')
          ..writeln();
        if (dayRecap.hasJournal) {
          if (dayRecap.journalTitle.isNotEmpty) {
            buf.writeln('### ${dayRecap.journalTitle}');
          }
          buf
            ..writeln(dayRecap.journalProse)
            ..writeln();
        } else {
          buf
            ..writeln(dayRecap.dayLine)
            ..writeln();
        }
        for (final u in dayRecap.readUpdates) {
          buf.writeln('- **${u.title}**：${u.after}');
        }
        for (final m in dayRecap.missed) {
          buf.writeln('- 值得补看：**${m.title}** — ${m.why}（${m.angle}）');
        }
        buf.writeln();
      }
    }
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
  } else if (artifact.kind == LivingArtifactKind.readerMemory) {
    final mem = artifact.payload.readerMemory;
    if (mem != null) {
      if (mem.summaryLine.isNotEmpty) {
        buf
          ..writeln('> ${mem.summaryLine}')
          ..writeln();
      }
      if (mem.stableInterests.isNotEmpty) {
        buf.writeln('## 长期稳定关注');
        for (final s in mem.stableInterests) {
          buf.writeln('- **${s.topic}**（${s.why}）');
        }
        buf.writeln();
      }
      if (mem.activeQuests.isNotEmpty) {
        buf.writeln('## 近期课题');
        for (final q in mem.activeQuests) {
          buf.writeln('- ${q.quest}');
        }
        buf.writeln();
      }
      if (mem.explorationEdges.isNotEmpty) {
        buf.writeln('## 破茧邻接地带');
        for (final e in mem.explorationEdges) {
          buf.writeln('- **${e.direction}**：${e.bridge}');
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
