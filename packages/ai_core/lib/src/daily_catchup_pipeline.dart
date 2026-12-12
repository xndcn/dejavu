import 'dart:async';
import 'dart:math' as math;

import 'package:forum_core/forum_core.dart';

import 'agent_tools.dart';
import 'daily_catchup.dart';
import 'daily_catchup_validator.dart';
import 'editorial_request.dart';
import 'intelligence_source.dart' show localDateKey;
import 'living_artifact.dart';
import 'llm_provider.dart';
import 'llm_trace.dart';
import 'openai_compatible_provider.dart';
import 'progress.dart';
import 'prompt_registry.dart';
import 'stores.dart';

/// Internal execution engine for `ForumResearchAgent.runDailyCatchup`,
/// `regenerateCatchupCard`, `discardCatchupEdition`, and `runDayRecap`.
final class DailyCatchupPipeline {
  const DailyCatchupPipeline({
    required this.request,
    required this.store,
    required this.forum,
    required this.prompts,
    required this.clock,
  });

  final EditorialRequest request;
  final LivingArtifactStore store;
  final AgentForumContext forum;
  final PromptRegistry prompts;
  final DateTime Function() clock;

  AiRunTraceController _newRunTrace({
    required AiFeature feature,
    required String title,
  }) {
    final genkitProvider = request.provider is GenkitCapableProvider
        ? request.provider as GenkitCapableProvider
        : null;
    final scrub = request.provider is OpenAiCompatibleProvider
        ? (request.provider as OpenAiCompatibleProvider).redactSecrets
        : null;
    return AiRunTraceController(
      observer: genkitProvider?.traceObserver,
      runId: generateAiRunId(prefix: feature.name),
      feature: feature.name,
      title: title,
      model: request.model,
      scrub: scrub,
    );
  }

  /// Today's manual "追平" pipeline (§4.1).
  Future<LivingArtifact> runDailyCatchup({
    String? dateKey,
    List<String>? boardIds,
    LlmCancelToken? cancelToken,
    ProgressCallback? onProgress,
    void Function(CatchupEdition partialEdition)? onEditionUpdate,
  }) async {
    final token = cancelToken ?? LlmCancelToken();
    token.check();

    final nowLocal = clock().toLocal();
    final targetDate = dateKey ?? localDateKey(nowLocal);
    final boards = (boardIds != null && boardIds.isNotEmpty)
        ? boardIds
        : forum.catalog.intelligenceBoardIds;
    final scopedBoardId = (boardIds != null && boardIds.length == 1)
        ? boardIds.first
        : null;
    final artifactId = LivingArtifact.dailyId(
      targetDate,
      boardId: scopedBoardId,
    );
    final existing = await store.load(forum.siteId, artifactId);
    final prevCatchup =
        existing?.payload.catchup ?? const DailyCatchupPayload();
    final window = computeCatchupWindow(
      nowLocal: nowLocal,
      lastEditionToMs: prevCatchup.lastEditionToMs,
    );
    var effectiveToMs = window.toMs;
    CatchupWindow activeWindow() => CatchupWindow(
      dateKey: window.dateKey,
      fromMs: window.fromMs,
      toMs: effectiveToMs,
      todayStartMs: window.todayStartMs,
    );
    final fromLocal = DateTime.fromMillisecondsSinceEpoch(
      window.fromMs,
      isUtc: true,
    ).toLocal();

    final boardTitleSuffix = scopedBoardId != null
        ? ' · ${forum.catalog.label(scopedBoardId)}'
        : '';
    final runTrace = _newRunTrace(
      feature: AiFeature.dailyChronicle,
      title: '今日追平$boardTitleSuffix · ${_hm(nowLocal)}',
    );
    final editionId = 'catchup_${targetDate}_${window.toMs}';
    var totalPromptTokens = 0;
    var totalCompletionTokens = 0;
    var cacheHits = 0;
    var totalDroppedClaims = 0;

    try {
      // ── Stage 0 · Sync & Filter (Zero Token) ────────────────────────────
      final stage0Watch = Stopwatch()..start();
      final stage0Started = DateTime.now().toUtc();
      final syncedBoards = <String>[];
      var boardsDone = 0;
      final sinceUtc = DateTime.fromMillisecondsSinceEpoch(
        window.fromMs,
        isUtc: true,
      );
      final singleBoardLabel = boards.length == 1
          ? forum.catalog.label(boards.first)
          : null;

      onProgress?.call(
        AiStageProgress(
          stepIndex: 1,
          totalSteps: 3,
          fraction: 0.05,
          title: singleBoardLabel != null ? '同步 $singleBoardLabel' : '同步版块',
          detail: singleBoardLabel != null
              ? '同步 $singleBoardLabel 0/1'
              : '同步版块 0/${boards.length}',
        ),
      );

      await _runPool<String>(boards, concurrency: 2, cancelToken: token, (
        boardId,
      ) async {
        token.check();
        try {
          final ok = await forum.syncBoardWindow(
            boardId,
            since: sinceUtc,
            cancelToken: token,
          );
          if (ok) syncedBoards.add(boardId);
        } catch (e) {
          if (e is LlmCancelledException || token.isCancelled) {
            throw const LlmCancelledException();
          }
          // Single-board failure degrades gracefully to local cache.
        } finally {
          boardsDone++;
          onProgress?.call(
            AiStageProgress(
              stepIndex: 1,
              totalSteps: 3,
              fraction: boards.isEmpty
                  ? 0.25
                  : 0.05 + 0.20 * (boardsDone / boards.length),
              title: singleBoardLabel != null ? '同步 $singleBoardLabel' : '同步版块',
              detail: singleBoardLabel != null
                  ? '同步 $singleBoardLabel $boardsDone/${boards.length}'
                  : '同步版块 $boardsDone/${boards.length}',
            ),
          );
        }
      });

      token.check();
      // Advance window upper bound when wall clock progressed during Stage 0
      // sync (guarding against mocked past clocks in tests by capping delta),
      // and allow up to +90s forum-server clock/minute-rounding skew so threads
      // synced at the exact same minute don't leak past `toMs` immediately after
      // catchup finishes.
      final wallNowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      if (wallNowMs > effectiveToMs && wallNowMs - effectiveToMs < 600000) {
        effectiveToMs = wallNowMs;
      }
      const kClockSkewGraceMs = 90000;
      final queryUpperMs = effectiveToMs + kClockSkewGraceMs;
      final syncedWindow = CatchupWindow(
        dateKey: window.dateKey,
        fromMs: window.fromMs,
        toMs: queryUpperMs,
        todayStartMs: window.todayStartMs,
      );
      final allowedRootSet = <String>{
        for (final b in boards) forum.catalog.rootOf(b),
      };
      final queryBoardIds = <String>{
        for (final b in boards) ...<String>[
          b,
          for (final child in forum.catalog.children(b)) child.id,
        ],
      }.toList();
      final activeThreads =
          (await forum.loadThreadsActiveInWindow(
                boardIds: queryBoardIds,
                fromMs: syncedWindow.fromMs,
                toMs: syncedWindow.toMs,
              ))
              .where(
                (t) =>
                    isActiveInWindow(t, syncedWindow) &&
                    (allowedRootSet.isEmpty ||
                        allowedRootSet.contains(
                          forum.catalog.rootOf(t.boardId),
                        )) &&
                    !_isStaffAnnouncementThread(t, forum.catalog),
              )
              .toList();
      for (final t in activeThreads) {
        final ms = t.lastPostAt.toUtc().millisecondsSinceEpoch;
        if (ms > effectiveToMs) effectiveToMs = ms;
      }
      final finalWindow = activeWindow();
      final ids = activeThreads.map((t) => t.id).toList();
      final snapshotsByTid = ids.isEmpty
          ? const <String, List<ThreadReplySnapshot>>{}
          : await forum.loadThreadReplySnapshots(
              ids,
              beforeOrAtMs: window.fromMs,
            );
      final readCursorsByTid = ids.isEmpty
          ? const <String, ThreadReadCursor>{}
          : await forum.loadThreadReadCursors(ids);

      final candidates = <_CatchupCandidate>[];
      for (final thread in activeThreads) {
        final cursor = readCursorsByTid[thread.id];
        final snaps =
            snapshotsByTid[thread.id] ?? const <ThreadReplySnapshot>[];
        var cachedPosts = const <Post>[];
        var est = estimateWindowReplies(
          thread: thread,
          window: finalWindow,
          snapshots: snaps,
        );
        if (est == null || cursor != null) {
          cachedPosts = await forum.loadCachedThreadPosts(thread.id);
          est ??= estimateWindowReplies(
            thread: thread,
            window: finalWindow,
            snapshots: snaps,
            cachedPosts: cachedPosts,
          );
        }
        final following = isFollowingCandidate(
          thread: thread,
          window: finalWindow,
          readCursor: cursor,
          cachedPosts: cachedPosts,
        );
        final readCursorFloor = _resolveReadCursorFloor(cursor, cachedPosts);
        candidates.add(
          _CatchupCandidate(
            thread: thread,
            windowReplies: est,
            following: following,
            readCursor: cursor,
            readCursorFloor: readCursorFloor,
          ),
        );
      }

      candidates.sort((a, b) {
        if (a.following != b.following) return a.following ? -1 : 1;
        final ra = a.windowReplies ?? -1;
        final rb = b.windowReplies ?? -1;
        final rCmp = rb.compareTo(ra);
        if (rCmp != 0) return rCmp;
        return b.thread.lastPostAt.compareTo(a.thread.lastPostAt);
      });

      final hasFollowing = candidates.any((c) => c.following);
      final hasHighActivity = candidates.any(
        (c) => (c.windowReplies ?? 0) >= kHighActivityRepliesThreshold,
      );

      stage0Watch.stop();
      runTrace.recordStage(
        name: 'Stage 0 · 同步与筛选',
        durationMs: stage0Watch.elapsedMilliseconds,
        startedAt: stage0Started,
        summary:
            '候选 ${candidates.length} 帖（追更 ${candidates.where((c) => c.following).length}）',
        metrics: <String, Object?>{
          'candidateCount': candidates.length,
          'followingCount': candidates.where((c) => c.following).length,
          'syncedBoards': syncedBoards.length,
        },
      );

      // Quiet threshold gate (§4.1 step 1)
      if (candidates.isEmpty ||
          (!hasFollowing &&
              candidates.length < kMinCandidates &&
              !hasHighActivity)) {
        final toLocal = DateTime.fromMillisecondsSinceEpoch(
          effectiveToMs,
          isUtc: true,
        ).toLocal();
        final boardScopeLabel = singleBoardLabel ?? '情报版块';
        final statusLine = candidates.isEmpty
            ? '${_hm(fromLocal)}–${_hm(toLocal)} · $boardScopeLabel无新回复'
            : '${_hm(fromLocal)}–${_hm(toLocal)} · $boardScopeLabel仅 ${candidates.length} 帖有少量新回复，未达追平门槛';
        final quietEdition = CatchupEdition(
          id: editionId,
          fromMs: finalWindow.fromMs,
          toMs: effectiveToMs,
          createdAtMs: effectiveToMs,
          kind: 'quiet',
          statusLine: statusLine,
          rest: <CatchupRestRow>[for (final c in candidates) c.toRestRow()],
          runId: runTrace.runId,
          model: request.model,
          syncedBoardIds: syncedBoards.isEmpty ? boards : syncedBoards,
          candidateCount: candidates.length,
        );
        final saved = await _saveEdition(
          existing: existing,
          prevCatchup: prevCatchup,
          targetDate: targetDate,
          scopedBoardId: scopedBoardId,
          edition: quietEdition,
        );
        onProgress?.call(
          AiStageProgress(
            stepIndex: 3,
            totalSteps: 3,
            fraction: 1.0,
            title: '追平完成',
            detail: statusLine,
          ),
        );
        runTrace.finish(status: 'completed', finalOutputPreview: statusLine);
        return saved;
      }

      // ── Stage 1 · Triage & Topics (1 call; skipped when ≤ 3 candidates) ──
      final tagByTid = <String, String>{};
      final tidByTag = <String, String>{};
      final followingTags = <String>{};
      for (var i = 0; i < candidates.length; i++) {
        final tag = 'T${i + 1}';
        final c = candidates[i];
        tagByTid[c.thread.id] = tag;
        tidByTag[tag] = c.thread.id;
        if (c.following) followingTags.add(tag);
      }

      List<String> modelPickedIds;
      List<CatchupTopic> topics;
      var triageFellBack = false;

      if (candidates.length <= kMinCandidates) {
        modelPickedIds = candidates
            .where((c) => !c.following)
            .map((c) => c.thread.id)
            .toList();
        topics = const <CatchupTopic>[];
      } else {
        onProgress?.call(
          AiStageProgress(
            stepIndex: 2,
            totalSteps: 3,
            fraction: 0.30,
            title: '粗筛高价值讨论与议题',
            detail: '候选 ${candidates.length} 帖',
          ),
        );
        final triageWatch = Stopwatch()..start();
        final triageStarted = DateTime.now().toUtc();
        final triageOutcome = await _runTriage(
          targetDate: targetDate,
          window: window,
          fromLocal: fromLocal,
          nowLocal: nowLocal,
          boards: boards,
          candidates: candidates,
          tagByTid: tagByTid,
          tidByTag: tidByTag,
          followingTags: followingTags,
          runTrace: runTrace,
          cancelToken: token,
        );
        totalPromptTokens += triageOutcome.promptTokens;
        totalCompletionTokens += triageOutcome.completionTokens;
        totalDroppedClaims += triageOutcome.droppedClaims;
        modelPickedIds = triageOutcome.cardThreadIds;
        topics = triageOutcome.topics;
        triageFellBack = triageOutcome.fellBack;

        triageWatch.stop();
        runTrace.recordStage(
          name: 'Stage 1 · 粗筛与议题',
          durationMs: triageWatch.elapsedMilliseconds,
          startedAt: triageStarted,
          status: triageFellBack ? 'fallback' : 'ok',
          summary: triageFellBack
              ? 'JSON 异常，已降级本地规则选出 ${modelPickedIds.length} 帖'
              : '入选 ${modelPickedIds.length} 帖 · ${topics.length} 个议题',
          metrics: <String, Object?>{
            'triageFellBack': triageFellBack,
            'pickedCount': modelPickedIds.length,
            'topicCount': topics.length,
            'droppedClaims': triageOutcome.droppedClaims,
            if (triageOutcome.lengthWarnings.isNotEmpty)
              'lengthWarnings': triageOutcome.lengthWarnings,
          },
        );
      }

      // ── Stage 2 · Per-Thread Catchup Cards (concurrency 2) ───────────────
      final candById = <String, _CatchupCandidate>{
        for (final c in candidates) c.thread.id: c,
      };
      final followingAll = candidates.where((c) => c.following).toList();
      final followingSelected = followingAll.take(kMaxFollowCards).toList();
      final selectedSet = <String>{
        for (final c in followingSelected) c.thread.id,
      };
      final cardTargets = <_CatchupCandidate>[...followingSelected];
      for (final tid in modelPickedIds) {
        if (selectedSet.add(tid)) {
          final cand = candById[tid];
          if (cand != null) cardTargets.add(cand);
        }
      }

      final cardPrompt = await prompts.resolve(AiPromptKey.dailyCatchupCard);
      final stage2Watch = Stopwatch()..start();
      final stage2Started = DateTime.now().toUtc();

      final completedByIndex = <int, CatchupCard>{};
      var cardsDone = 0;
      var cancelledDuringStage2 = false;
      Object? fatalStage2Error;

      onProgress?.call(
        AiStageProgress(
          stepIndex: 3,
          totalSteps: 3,
          fraction: 0.45,
          title: '生成追平卡',
          detail: '追平卡 0/${cardTargets.length}',
        ),
      );

      List<CatchupCard> orderedCompletedCards() => <CatchupCard>[
        for (var i = 0; i < cardTargets.length; i++)
          if (completedByIndex.containsKey(i)) completedByIndex[i]!,
      ];

      CatchupEdition snapshotEdition({required bool partial}) {
        final cards = orderedCompletedCards();
        final cardTids = cards.map((c) => c.threadId).toSet();
        final rest = <CatchupRestRow>[
          for (final c in candidates)
            if (!cardTids.contains(c.thread.id)) c.toRestRow(),
        ];
        final validTids = <String>{...cardTids, ...rest.map((r) => r.threadId)};
        final validTopics = <CatchupTopic>[
          for (final tp in topics)
            if (tp.threadIds.where(validTids.contains).length >= 2)
              tp.copyWith(
                threadIds: tp.threadIds.where(validTids.contains).toList(),
              ),
        ];
        return CatchupEdition(
          id: editionId,
          fromMs: finalWindow.fromMs,
          toMs: effectiveToMs,
          createdAtMs: effectiveToMs,
          kind: 'cards',
          partial: partial,
          topics: validTopics,
          cards: cards,
          rest: rest,
          triageFellBack: triageFellBack,
          runId: runTrace.runId,
          model: request.model,
          syncedBoardIds: syncedBoards.isEmpty ? boards : syncedBoards,
          candidateCount: candidates.length,
          cacheHits: cacheHits,
          promptTokens: totalPromptTokens,
          completionTokens: totalCompletionTokens,
        );
      }

      try {
        await _runPool<int>(
          List<int>.generate(cardTargets.length, (i) => i),
          concurrency: 2,
          cancelToken: token,
          (index) async {
            if (token.isCancelled || fatalStage2Error != null) return;
            final cand = cardTargets[index];
            try {
              final outcome = await _buildSingleCard(
                candidate: cand,
                window: finalWindow,
                prevCatchup: prevCatchup,
                cardPrompt: cardPrompt,
                bypassCache: false,
                runTrace: runTrace,
                cancelToken: token,
              );
              if (outcome.cacheHit) cacheHits++;
              totalPromptTokens += outcome.promptTokens;
              totalCompletionTokens += outcome.completionTokens;
              totalDroppedClaims += outcome.card.droppedClaims;
              completedByIndex[index] = outcome.card;
              cardsDone++;
              onEditionUpdate?.call(snapshotEdition(partial: true));
              onProgress?.call(
                AiStageProgress(
                  stepIndex: 3,
                  totalSteps: 3,
                  fraction: cardTargets.isEmpty
                      ? 0.95
                      : 0.45 + 0.50 * (cardsDone / cardTargets.length),
                  title: '生成追平卡',
                  detail: '追平卡 $cardsDone/${cardTargets.length}',
                ),
              );
            } on LlmCancelledException {
              cancelledDuringStage2 = true;
            } on LlmBudgetExceededException catch (e) {
              fatalStage2Error ??= e;
              token.cancel();
            } on LlmOutputLimitException catch (e) {
              fatalStage2Error ??= e;
              token.cancel();
            } catch (e) {
              // Single-card failure does not abort the edition (§4.1 step 4).
              completedByIndex[index] = CatchupCard(
                id: CatchupCard.cardId(cand.thread.id, 1, 1),
                threadId: cand.thread.id,
                boardId: cand.thread.boardId,
                title: cand.thread.title,
                fromFloor: 1,
                toFloor: 1,
                windowReplies: cand.windowReplies ?? 0,
                following: cand.following,
                readCursorFloor: cand.readCursorFloor,
                status: 'failed',
                errorMessage: DiagnosticText.redact(e.toString()),
              );
              cardsDone++;
              onEditionUpdate?.call(snapshotEdition(partial: true));
            }
          },
        );
      } on LlmCancelledException {
        cancelledDuringStage2 = true;
      }

      if (fatalStage2Error != null) {
        Error.throwWithStackTrace(fatalStage2Error!, StackTrace.current);
      }

      if (cancelledDuringStage2 || token.isCancelled) {
        if (completedByIndex.isEmpty) {
          throw const LlmCancelledException();
        }
        // §4.1 step 5: preserve completed cards as partial edition; unfinished go to rest.
        final partialEdition = snapshotEdition(partial: true);
        stage2Watch.stop();
        runTrace.recordStage(
          name: 'Stage 2 · 逐帖追平卡',
          durationMs: stage2Watch.elapsedMilliseconds,
          startedAt: stage2Started,
          status: 'cancelled',
          summary: '已保留 ${partialEdition.cards.length} 张已完成卡片（部分追平）',
          metrics: <String, Object?>{
            'candidateCount': candidates.length,
            'cardCount': partialEdition.cards.length,
            'cacheHits': cacheHits,
            'droppedClaims': totalDroppedClaims,
            'partial': true,
          },
        );
        final saved = await _saveEdition(
          existing: existing,
          prevCatchup: prevCatchup,
          targetDate: targetDate,
          scopedBoardId: scopedBoardId,
          edition: partialEdition,
        );
        runTrace.finish(
          status: 'cancelled',
          finalOutputPreview: '部分追平 · 已保留 ${partialEdition.cards.length} 张卡',
        );
        return saved;
      }

      final finalEdition = snapshotEdition(partial: false);
      stage2Watch.stop();
      runTrace.recordStage(
        name: 'Stage 2 · 逐帖追平卡',
        durationMs: stage2Watch.elapsedMilliseconds,
        startedAt: stage2Started,
        summary:
            '生成 ${finalEdition.cards.length} 张卡（缓存命中 $cacheHits，丢弃论断 $totalDroppedClaims）',
        metrics: <String, Object?>{
          'candidateCount': candidates.length,
          'cardCount': finalEdition.cards.length,
          'cacheHits': cacheHits,
          'droppedClaims': totalDroppedClaims,
          'triageFellBack': triageFellBack,
        },
      );

      final saved = await _saveEdition(
        existing: existing,
        prevCatchup: prevCatchup,
        targetDate: targetDate,
        scopedBoardId: scopedBoardId,
        edition: finalEdition,
      );
      onProgress?.call(
        AiStageProgress(
          stepIndex: 3,
          totalSteps: 3,
          fraction: 1.0,
          title: '追平完成',
          detail: '精读 ${finalEdition.cards.length} 帖',
        ),
      );
      runTrace.finish(
        status: 'completed',
        finalOutputPreview:
            '候选 ${candidates.length} 帖 · 精读 ${finalEdition.cards.length} 帖 · 缓存命中 $cacheHits',
      );
      return saved;
    } catch (e) {
      runTrace.finish(
        status: e is LlmCancelledException ? 'cancelled' : 'error',
        error: e,
      );
      rethrow;
    }
  }

  /// Regenerates a single catchup card in-place (for retry / invalidated / manual regenerate).
  /// Leaves the previous card intact on error, cancellation, budget limit, or output truncation.
  Future<LivingArtifact> regenerateCatchupCard({
    required String dateKey,
    required String editionId,
    required String cardId,
    String? boardId,
    LlmCancelToken? cancelToken,
  }) async {
    final token = cancelToken ?? LlmCancelToken();
    token.check();
    final artifactId = LivingArtifact.dailyId(dateKey, boardId: boardId);
    final existing = await store.load(forum.siteId, artifactId);
    final catchup = existing?.payload.catchup;
    if (existing == null || catchup == null) {
      throw StateError('未找到该日期的追平记录');
    }
    final edIdx = catchup.editions.indexWhere((e) => e.id == editionId);
    if (edIdx < 0) throw StateError('未找到该期追平');
    final edition = catchup.editions[edIdx];
    final cardIdx = edition.cards.indexWhere((c) => c.id == cardId);
    if (cardIdx < 0) throw StateError('未找到目标追平卡');
    final oldCard = edition.cards[cardIdx];

    final meta =
        await forum.loadCachedThreadMeta(oldCard.threadId) ??
        ThreadSummary(
          id: oldCard.threadId,
          boardId: oldCard.boardId,
          title: oldCard.title,
          authorName: '',
          authorId: '',
          createdDate: DateTime.fromMillisecondsSinceEpoch(
            edition.fromMs,
            isUtc: true,
          ),
          replyCount: oldCard.toFloor,
          viewCount: 0,
          lastPostAt: DateTime.fromMillisecondsSinceEpoch(
            edition.toMs,
            isUtc: true,
          ),
          lastPosterName: '',
        );

    final runTrace = _newRunTrace(
      feature: AiFeature.dailyChronicle,
      title: '重生成追平卡 · ${oldCard.title}',
    );
    try {
      final cardPrompt = await prompts.resolve(AiPromptKey.dailyCatchupCard);
      final day = dayWindowMsForDateKey(dateKey);
      final window = CatchupWindow(
        dateKey: dateKey,
        fromMs: edition.fromMs,
        toMs: edition.toMs,
        todayStartMs: day.startMs,
      );
      final priorEditions = catchup.editions.sublist(0, edIdx);
      final prevPayloadForContext = catchup.copyWith(editions: priorEditions);

      final outcome = await _buildSingleCard(
        candidate: _CatchupCandidate(
          thread: meta,
          windowReplies: oldCard.windowReplies,
          following: oldCard.following,
          readCursor: null,
          readCursorFloor: oldCard.readCursorFloor,
        ),
        window: window,
        prevCatchup: prevPayloadForContext,
        cardPrompt: cardPrompt,
        bypassCache: true,
        runTrace: runTrace,
        cancelToken: token,
      );

      // Spec §4.3 / §9: regenerating an ok card must leave the previous card intact on failure.
      if (outcome.card.status == 'failed' && oldCard.status == 'ok') {
        throw StateError(outcome.card.errorMessage ?? '重生成校验失败，已保留原卡片');
      }

      final updatedCards = List<CatchupCard>.of(edition.cards);
      updatedCards[cardIdx] = outcome.card;
      final updatedEditions = List<CatchupEdition>.of(catchup.editions);
      updatedEditions[edIdx] = edition.copyWith(
        cards: updatedCards,
        promptTokens: edition.promptTokens + outcome.promptTokens,
        completionTokens: edition.completionTokens + outcome.completionTokens,
      );
      final updatedArtifact = existing.copyWith(
        payload: existing.payload.copyWith(
          catchup: catchup.copyWith(editions: updatedEditions),
        ),
        updatedAtMs: clock().toUtc().millisecondsSinceEpoch,
      );
      await store.save(updatedArtifact);
      runTrace.finish(
        status: 'completed',
        finalOutputPreview: '已重生成 ${outcome.card.id}',
      );
      return updatedArtifact;
    } catch (e) {
      runTrace.finish(
        status: e is LlmCancelledException ? 'cancelled' : 'error',
        error: e,
      );
      rethrow;
    }
  }

  /// Discards an edition (e.g., user chooses "丢弃" on a partial edition) so
  /// `lastEditionToMs` and `watermarkMs` roll back cleanly (§4.1 step 5).
  Future<LivingArtifact?> discardCatchupEdition({
    required String dateKey,
    required String editionId,
    String? boardId,
  }) async {
    final artifactId = LivingArtifact.dailyId(dateKey, boardId: boardId);
    final existing = await store.load(forum.siteId, artifactId);
    final catchup = existing?.payload.catchup;
    if (existing == null || catchup == null) return existing;
    final remaining = catchup.editions.where((e) => e.id != editionId).toList();
    final newWatermark = remaining.isEmpty ? 0 : remaining.last.toMs;
    final updated = existing.copyWith(
      watermarkMs: newWatermark,
      payload: existing.payload.copyWith(
        catchup: catchup.copyWith(editions: remaining),
      ),
      updatedAtMs: clock().toUtc().millisecondsSinceEpoch,
    );
    await store.save(updated);
    return updated;
  }

  /// Past-day frozen "日终回顾" pipeline (§4.2, §3.6, D4, D6).
  Future<LivingArtifact> runDayRecap({
    required String dateKey,
    List<String>? boardIds,
    LlmCancelToken? cancelToken,
    ProgressCallback? onProgress,
  }) async {
    final token = cancelToken ?? LlmCancelToken();
    token.check();

    final nowLocal = clock().toLocal();
    final todayKey = localDateKey(nowLocal);
    if (dateKey.compareTo(todayKey) >= 0) {
      throw StateError('日终回顾仅支持今天之前的日期（$dateKey）');
    }

    final dayWin = dayWindowMsForDateKey(dateKey);
    final dayStartLocal = DateTime.fromMillisecondsSinceEpoch(
      dayWin.startMs,
      isUtc: true,
    ).toLocal();
    final daysAgo = nowLocal.difference(dayStartLocal).inDays;
    final allowNetwork = daysAgo <= kRecapNetworkLookbackDays;

    final scopedBoardId = (boardIds != null && boardIds.length == 1)
        ? boardIds.first
        : null;
    final allowedRoots = (boardIds != null && boardIds.isNotEmpty)
        ? <String>{for (final b in boardIds) forum.catalog.rootOf(b)}
        : null;
    final artifactId = LivingArtifact.dailyId(dateKey, boardId: scopedBoardId);
    final existing = await store.load(forum.siteId, artifactId);
    final prevCatchup =
        existing?.payload.catchup ?? const DailyCatchupPayload();
    final cardSeenIds = prevCatchup.cardSeenThreadIds;

    final boardTitleSuffix = scopedBoardId != null
        ? ' · ${forum.catalog.label(scopedBoardId)}'
        : '';
    final runTrace = _newRunTrace(
      feature: AiFeature.dailyRecap,
      title: '$dateKey$boardTitleSuffix 日终回顾',
    );
    try {
      // ── Stage 0 · Zero-Token Collection ─────────────────────────────────
      final stage0Watch = Stopwatch()..start();
      final stage0Started = DateTime.now().toUtc();
      onProgress?.call(
        const AiStageProgress(
          stepIndex: 1,
          totalSteps: 2,
          fraction: 0.10,
          title: '整理当日阅读足迹',
          detail: '读取本地足迹与同版块讨论',
        ),
      );

      final rawFootprints = await forum.loadDailyFootprintDetails(dateKey);
      final footprints = List<AgentDailyFootprintDetail>.of(
        allowedRoots == null
            ? rawFootprints
            : rawFootprints.where(
                (f) =>
                    f.boardId.isNotEmpty &&
                    allowedRoots.contains(forum.catalog.rootOf(f.boardId)),
              ),
      )..sort((a, b) => a.firstOpenedAtMs.compareTo(b.firstOpenedAtMs));
      if (footprints.isEmpty) {
        throw StateError('$dateKey 没有阅读足迹，无法生成日终回顾');
      }

      final fpMeta = await forum.readingFootprint(dateKey, minReplyDelta: 0);
      final readThreadIds = footprints.map((f) => f.threadId).toSet();
      final footprintBoardIds = allowedRoots != null
          ? <String>{
              for (final b in boardIds!) ...<String>[
                b,
                for (final child in forum.catalog.children(b)) child.id,
              ],
              for (final f in footprints)
                if (f.boardId.isNotEmpty) f.boardId,
            }.toList()
          : footprints
                .map((f) => f.boardId)
                .where((b) => b.isNotEmpty)
                .toSet()
                .toList();

      // 24h read rhythm histogram
      final hourly = List<int>.filled(24, 0);
      var minHour = 23;
      var maxHour = 0;
      for (final f in footprints) {
        final h = DateTime.fromMillisecondsSinceEpoch(
          f.firstOpenedAtMs,
          isUtc: true,
        ).toLocal().hour;
        hourly[h]++;
        if (h < minHour) minHour = h;
        if (h > maxHour) maxHour = h;
      }

      // Inspect each footprint thread for "after you left" posts on day D
      final readRefs = <String, RecapReadRefInput>{};
      final activeReadExcerptBlocks = <String>[];
      final footprintSummaryLines = <String>[];
      final quietReads = <RecapQuietRead>[];

      // Fetch posts for footprint threads needing sync (concurrency 2)
      final postsByReadTid = <String, List<Post>>{};
      await _runPool<AgentDailyFootprintDetail>(
        footprints,
        concurrency: 2,
        cancelToken: token,
        (fp) async {
          token.check();
          var posts = await forum.loadCachedThreadPosts(fp.threadId);
          final cachedHighest = posts.isEmpty
              ? 0
              : resolvePostFloors(posts).last.floor;
          final needsSync =
              allowNetwork &&
              (posts.isEmpty ||
                  (fp.currentReplyCount != null &&
                      cachedHighest < fp.currentReplyCount! + 1));
          if (needsSync) {
            try {
              posts = await forum.ensureThreadPostsForRange(
                fp.threadId,
                allowNetwork: true,
                cancelToken: token,
              );
            } catch (e) {
              if (e is LlmCancelledException || token.isCancelled) {
                throw const LlmCancelledException();
              }
            }
          }
          postsByReadTid[fp.threadId] = posts;
        },
      );

      for (var i = 0; i < footprints.length; i++) {
        final fp = footprints[i];
        final ref = 'R${i + 1}';
        final resolved = resolvePostFloors(
          postsByReadTid[fp.threadId] ?? const <Post>[],
        );
        final floorByPostId = <String, int>{
          for (final e in resolved) e.post.id: e.floor,
        };
        final postIdByFloor = <int, String>{
          for (final e in resolved) e.floor: e.post.id,
        };
        final opAuthorId = resolved.isNotEmpty
            ? resolved.first.post.authorId
            : null;

        // Resolve last floor read on day D
        int? readCursorFloor;
        if (fp.lastReadPostId != null &&
            floorByPostId.containsKey(fp.lastReadPostId)) {
          readCursorFloor = floorByPostId[fp.lastReadPostId];
        } else if (fp.lastReplyCountSeen != null) {
          readCursorFloor = fp.lastReplyCountSeen! + 1;
        }

        // Day-D posts after user left
        final afterDayPosts = resolved.where((e) {
          final ms = e.post.postedAt.toUtc().millisecondsSinceEpoch;
          if (ms <= dayWin.startMs || ms > dayWin.endMs) return false;
          if (readCursorFloor != null) return e.floor > readCursorFloor;
          return ms > fp.lastOpenedAtMs;
        }).toList();

        final dayEndPosts = resolved.where((e) {
          final ms = e.post.postedAt.toUtc().millisecondsSinceEpoch;
          return ms <= dayWin.endMs;
        }).toList();
        final dayEndReplies = dayEndPosts.isNotEmpty
            ? math.max(0, dayEndPosts.last.floor - 1)
            : (fp.currentReplyCount ?? fp.lastReplyCountSeen ?? 0);

        final openHm = _hm(
          DateTime.fromMillisecondsSinceEpoch(
            fp.firstOpenedAtMs,
            isUtc: true,
          ).toLocal(),
        );
        final readDesc = readCursorFloor != null
            ? '读到第${math.max(0, readCursorFloor - 1)}回'
            : '已读';
        footprintSummaryLines.add(
          '[$ref] $openHm tid=${fp.threadId} $readDesc → 当日收尾$dayEndReplies回（读后 +${afterDayPosts.length}） ${fp.title}',
        );

        final validFloors = <int>{for (final e in afterDayPosts) e.floor};
        readRefs[ref] = RecapReadRefInput(
          ref: ref,
          threadId: fp.threadId,
          boardId: fp.boardId,
          title: fp.title,
          afterReplies: afterDayPosts.length,
          readCursorFloor: readCursorFloor,
          validFloors: validFloors,
          fallbackJumpFloor: afterDayPosts.isNotEmpty
              ? afterDayPosts.first.floor
              : null,
          postIdByFloor: postIdByFloor,
        );

        if (afterDayPosts.length < kMinCardFloors) {
          // §4.2 step 2: quiet footprint threads handled by code, NOT sent to model's after-excerpts.
          quietReads.add(
            RecapQuietRead(
              threadId: fp.threadId,
              boardId: fp.boardId,
              title: fp.title,
              afterReplies: afterDayPosts.length,
              readCursorFloor: readCursorFloor,
              firstOpenedAtMs: fp.firstOpenedAtMs,
              lastReadPostId: fp.lastReadPostId,
            ),
          );
        } else {
          final sampled = selectCardFloors(
            afterDayPosts,
            maxFloors: 15,
            headCount: 4,
            tailCount: 6,
          );
          final buf = StringBuffer()..writeln('=== [$ref] ${fp.title} ===');
          for (final e in sampled) {
            buf.writeln(
              formatCatchupFloorLine(
                floor: e.floor,
                post: e.post,
                opAuthorId: opAuthorId,
                floorByPostId: floorByPostId,
              ),
            );
          }
          activeReadExcerptBlocks.add(buf.toString().trimRight());
        }
      }

      // ── Missed candidates M# (strictly within footprintBoardIds, D4 & D6) ──
      token.check();
      final dayCatchupWin = CatchupWindow(
        dateKey: dateKey,
        fromMs: dayWin.startMs,
        toMs: dayWin.endMs,
        todayStartMs: dayWin.startMs,
      );
      final boardThreads = footprintBoardIds.isEmpty
          ? const <ThreadSummary>[]
          : (await forum.loadThreadsActiveInWindow(
                  boardIds: footprintBoardIds,
                  fromMs: dayWin.startMs,
                  toMs: dayWin.endMs,
                  allowLaterActivity: true,
                  limit: 200,
                ))
                .where(
                  (t) =>
                      !t.isSticky &&
                      !readThreadIds.contains(t.id) &&
                      footprintBoardIds.contains(t.boardId) &&
                      !_isStaffAnnouncementThread(t, forum.catalog),
                )
                .toList();

      final missedSnaps = boardThreads.isEmpty
          ? const <String, List<ThreadReplySnapshot>>{}
          : await forum.loadThreadReplySnapshots(
              boardThreads.map((t) => t.id).toList(),
              beforeOrAtMs: dayWin.startMs,
            );
      final missedScored =
          <({ThreadSummary thread, int? dayReplies})>[
            for (final t in boardThreads)
              (
                thread: t,
                dayReplies: _estimatePastDayReplies(
                  thread: t,
                  dayWin: dayWin,
                  dayCatchupWin: dayCatchupWin,
                  snapshots: missedSnaps[t.id] ?? const <ThreadReplySnapshot>[],
                ),
              ),
          ]..sort((a, b) {
            final da = a.dayReplies ?? a.thread.replyCount;
            final db = b.dayReplies ?? b.thread.replyCount;
            final cmp = db.compareTo(da);
            if (cmp != 0) return cmp;
            return b.thread.lastPostAt.compareTo(a.thread.lastPostAt);
          });

      final topMissed = missedScored.take(kRecapMaxMissedToModel).toList();
      final topMissedExcerptTargets = topMissed
          .take(kRecapMaxMissedExcerpts)
          .toList();

      // Polite sync for top 6 missed threads (only when within 7 days)
      final missedPostsByTid = <String, List<Post>>{};
      await _runPool<({ThreadSummary thread, int? dayReplies})>(
        topMissedExcerptTargets,
        concurrency: 2,
        cancelToken: token,
        (entry) async {
          token.check();
          try {
            final posts = await forum.ensureThreadPostsForRange(
              entry.thread.id,
              allowNetwork: allowNetwork,
              cancelToken: token,
            );
            missedPostsByTid[entry.thread.id] = posts;
          } catch (e) {
            if (e is LlmCancelledException || token.isCancelled) {
              throw const LlmCancelledException();
            }
          }
        },
      );

      final missedRefs = <String, RecapMissedRefInput>{};
      final missedListLines = <String>[];
      final missedExcerptBlocks = <String>[];

      for (var i = 0; i < topMissed.length; i++) {
        final item = topMissed[i];
        final ref = 'M${i + 1}';
        final seen = cardSeenIds.contains(item.thread.id);
        final seenTag = seen ? ' [看过AI卡片]' : '';
        final dayDeltaStr = item.dayReplies != null
            ? ' 当日+${item.dayReplies}'
            : '';

        final rawPosts = i < kRecapMaxMissedExcerpts
            ? (missedPostsByTid[item.thread.id] ?? const <Post>[])
            : const <Post>[];
        final resolved = resolvePostFloors(rawPosts);
        final dayPosts = resolved.where((e) {
          final ms = e.post.postedAt.toUtc().millisecondsSinceEpoch;
          return ms > dayWin.startMs && ms <= dayWin.endMs;
        }).toList();
        final opEntry = resolved.isNotEmpty && resolved.first.floor == 1
            ? resolved.first
            : null;
        final excerptPosts = <({int floor, Post post})>[
          ?opEntry,
          for (final e in dayPosts)
            if (opEntry == null || e.floor != opEntry.floor) e,
        ].take(kRecapMaxMissedExcerptFloors).toList();

        final hasExcerpts = excerptPosts.isNotEmpty;
        final titleOnlyTag = !hasExcerpts ? ' [title_only]' : '';
        missedListLines.add(
          '[$ref] tid=${item.thread.id} ${item.thread.replyCount}回$dayDeltaStr$seenTag$titleOnlyTag ${item.thread.title}',
        );

        final validFloors = <int>{for (final e in excerptPosts) e.floor};
        final postIdByFloor = <int, String>{
          for (final e in excerptPosts) e.floor: e.post.id,
        };
        missedRefs[ref] = RecapMissedRefInput(
          ref: ref,
          threadId: item.thread.id,
          boardId: item.thread.boardId,
          title: item.thread.title,
          replyCount: item.thread.replyCount,
          dayReplies: item.dayReplies,
          hasExcerpts: hasExcerpts,
          validFloors: validFloors,
          cardSeen: seen,
          postIdByFloor: postIdByFloor,
        );

        if (hasExcerpts) {
          final floorByPostId = <String, int>{
            for (final e in resolved) e.post.id: e.floor,
          };
          final opAuthorId = opEntry?.post.authorId;
          final buf = StringBuffer()
            ..writeln('=== [$ref] ${item.thread.title} ===');
          for (final e in excerptPosts) {
            if (e.floor == 1) {
              buf.writeln(
                '#1 主楼：${formatCatchupPostBody(e.post, floorByPostId: floorByPostId)}',
              );
            } else {
              buf.writeln(
                formatCatchupFloorLine(
                  floor: e.floor,
                  post: e.post,
                  opAuthorId: opAuthorId,
                  floorByPostId: floorByPostId,
                ),
              );
            }
          }
          missedExcerptBlocks.add(buf.toString().trimRight());
        }
      }

      stage0Watch.stop();
      runTrace.recordStage(
        name: 'Stage 0 · 收集足迹与同版块讨论',
        durationMs: stage0Watch.elapsedMilliseconds,
        startedAt: stage0Started,
        summary:
            '足迹 ${footprints.length} 帖（活跃 ${activeReadExcerptBlocks.length}，安静 ${quietReads.length}）· 错过候选 ${topMissed.length} 帖',
        metrics: <String, Object?>{
          'footprintCount': footprints.length,
          'quietReadCount': quietReads.length,
          'missedCandidateCount': topMissed.length,
          'allowNetwork': allowNetwork,
        },
      );

      // ── Stage 1 · Single LLM Call (`dailyDayRecap`) ─────────────────────
      token.check();
      onProgress?.call(
        const AiStageProgress(
          stepIndex: 2,
          totalSteps: 2,
          fraction: 0.55,
          title: '生成日终回顾',
          detail: '正在整理阅读轨迹、你走后进展与错过讨论',
        ),
      );
      final stage1Watch = Stopwatch()..start();
      final stage1Started = DateTime.now().toUtc();

      final resolvedPrompt = await prompts.resolve(
        AiPromptKey.dailyDayRecap,
        variables: <String, String>{'date': dateKey},
      );
      final boardDesc = footprintBoardIds
          .map((id) => '${forum.catalog.label(id)}(fid=$id)')
          .join('、');
      final activeRange =
          '${minHour.toString().padLeft(2, '0')}–${maxHour.toString().padLeft(2, '0')} 点';

      final userMsg = <String>[
        '日期：$dateKey　当天阅读 ${footprints.length} 帖　活跃时段 $activeRange　足迹版块：$boardDesc',
        '',
        '## 足迹',
        ...footprintSummaryLines,
        '',
        '## 你走后（仅读后有 ≥$kMinCardFloors 个当天新楼的足迹帖）',
        if (activeReadExcerptBlocks.isEmpty)
          '（当天所有足迹帖在你离开后均无较多新楼）'
        else
          activeReadExcerptBlocks.join('\n\n'),
        '',
        '## 同版块你错过的（当日新增回复排序，前 ${topMissed.length}）',
        if (missedListLines.isEmpty) '（同版块当天无其他活跃未读帖）' else ...missedListLines,
        if (missedExcerptBlocks.isNotEmpty) ...[
          '',
          '## 错过帖摘录（前 ${missedExcerptBlocks.length}）',
          missedExcerptBlocks.join('\n\n'),
        ],
      ].join('\n');

      final res = await request.stream(
        forum.siteId,
        AiFeature.dailyRecap,
        <LlmMessage>[
          LlmMessage.system(resolvedPrompt.text),
          LlmMessage.user(userMsg),
        ],
        cancelToken: token,
        streaming: false,
        temperature: 0.2,
        runTraceController: runTrace,
        stageLabel: 'Stage 1 · 日终回顾',
      );

      final validated = validateDayRecapOutput(
        rawText: res.text,
        readRefs: readRefs,
        missedRefs: missedRefs,
      );
      if (!validated.ok) {
        throw StateError('日终回顾输出校验失败：${validated.error}');
      }

      stage1Watch.stop();
      runTrace.recordStage(
        name: 'Stage 1 · 日终回顾成稿',
        durationMs: stage1Watch.elapsedMilliseconds,
        startedAt: stage1Started,
        summary:
            '续报 ${validated.readUpdates.length} · 错过 ${validated.missed.length} · 悬念 ${validated.tomorrow.length} · 丢弃 ${validated.droppedClaims}',
        metrics: <String, Object?>{
          'droppedClaims': validated.droppedClaims,
          if (validated.lengthWarnings.isNotEmpty)
            'lengthWarnings': validated.lengthWarnings,
        },
      );

      final nowMs = clock().toUtc().millisecondsSinceEpoch;
      final recap = DayRecap(
        dayLine: validated.dayLine,
        readUpdates: validated.readUpdates,
        quietReads: quietReads,
        missed: validated.missed,
        tomorrow: validated.tomorrow,
        generatedAtMs: nowMs,
        runId: runTrace.runId,
        model: request.model,
        totalReadCount: footprints.length,
        activeSeconds: fpMeta.activeSeconds,
        hourlyReadCounts: hourly,
        footprintBoardIds: footprintBoardIds,
        droppedClaims: validated.droppedClaims,
        droppedReasons: validated.droppedReasons,
      );

      final updatedCatchup = prevCatchup.copyWith(recap: recap);
      final updatedArtifact = LivingArtifact(
        siteId: forum.siteId,
        id: artifactId,
        kind: LivingArtifactKind.daily,
        dateKey: dateKey,
        title: scopedBoardId != null
            ? '$dateKey · ${forum.catalog.label(scopedBoardId)} 日报'
            : '$dateKey 日报',
        brief: recap.dayLine,
        boardScope: scopedBoardId != null
            ? BoardScope.only(<String>[scopedBoardId])
            : (existing?.boardScope ?? const BoardScope.all()),
        watermarkMs: existing?.watermarkMs ?? 0,
        unreadDeltaCount: existing?.unreadDeltaCount ?? 0,
        payload: (existing?.payload ?? const LivingArtifactPayload()).copyWith(
          catchup: updatedCatchup,
          model: request.model,
        ),
        qaTurns: existing?.qaTurns ?? const <ArtifactQaTurn>[],
        promptHash: resolvedPrompt.promptHash,
        createdAtMs: existing?.createdAtMs ?? nowMs,
        updatedAtMs: nowMs,
      );
      await store.save(updatedArtifact);

      onProgress?.call(
        const AiStageProgress(
          stepIndex: 2,
          totalSteps: 2,
          fraction: 1.0,
          title: '日终回顾已冻结',
        ),
      );
      runTrace.finish(
        status: 'completed',
        finalOutputPreview: '日终回顾已冻结 · 丢弃论断 ${validated.droppedClaims}',
      );
      return updatedArtifact;
    } catch (e) {
      runTrace.finish(
        status: e is LlmCancelledException ? 'cancelled' : 'error',
        error: e,
      );
      rethrow;
    }
  }

  // ── Internal Stage Helpers ────────────────────────────────────────────────

  Future<
    ({
      List<String> cardThreadIds,
      List<CatchupTopic> topics,
      bool fellBack,
      int droppedClaims,
      List<String> lengthWarnings,
      int promptTokens,
      int completionTokens,
    })
  >
  _runTriage({
    required String targetDate,
    required CatchupWindow window,
    required DateTime fromLocal,
    required DateTime nowLocal,
    required List<String> boards,
    required List<_CatchupCandidate> candidates,
    required Map<String, String> tagByTid,
    required Map<String, String> tidByTag,
    required Set<String> followingTags,
    required AiRunTraceController runTrace,
    required LlmCancelToken cancelToken,
  }) async {
    cancelToken.check();
    final resolved = await prompts.resolve(
      AiPromptKey.dailyCatchupTriage,
      variables: <String, String>{
        'date': targetDate,
        'max_cards': '$kMaxModelPickedCards',
      },
    );

    const maxShardSize = 150;
    final shards = <List<_CatchupCandidate>>[];
    if (candidates.length <= maxShardSize) {
      shards.add(candidates);
    } else {
      final byBoard = <String, List<_CatchupCandidate>>{};
      for (final c in candidates) {
        byBoard
            .putIfAbsent(c.thread.boardId, () => <_CatchupCandidate>[])
            .add(c);
      }
      for (final group in byBoard.values) {
        for (var i = 0; i < group.length; i += maxShardSize) {
          shards.add(group.skip(i).take(maxShardSize).toList());
        }
      }
    }

    var promptTokens = 0;
    var completionTokens = 0;
    var droppedClaims = 0;
    final lengthWarnings = <String>[];
    final validShards = <ValidatedTriageResult>[];

    final boardHeader = boards
        .map((id) => '${forum.catalog.label(id)}(fid=$id)')
        .join('、');

    await _runPool<int>(
      List<int>.generate(shards.length, (i) => i),
      concurrency: 3,
      cancelToken: cancelToken,
      (shardIdx) async {
        final shard = shards[shardIdx];
        final followingInShard = shard.where((c) => c.following).length;
        final lines = <String>[
          for (final c in shard)
            formatCompactDeltaLine(
              tag: tagByTid[c.thread.id] ?? 'T?',
              thread: c.thread,
              bucketLabel: _bucketLabelFor(c, window),
              deltaReplies: c.windowReplies,
            ),
        ];
        final userMsg = <String>[
          '刊期：$targetDate　时间窗：${_hm(fromLocal)} → ${_hm(nowLocal)}（since_ts=${window.fromMs ~/ 1000}）',
          '版块：$boardHeader　候选 ${shard.length} 帖　其中追更 $followingInShard 帖',
          'max_cards：$kMaxModelPickedCards',
          '',
          ...lines,
        ].join('\n');

        try {
          final res = await request.stream(
            forum.siteId,
            AiFeature.dailyChronicle,
            <LlmMessage>[
              LlmMessage.system(resolved.text),
              LlmMessage.user(userMsg),
            ],
            cancelToken: cancelToken,
            streaming: false,
            temperature: 0.2,
            runTraceController: runTrace,
            stageLabel: shards.length > 1
                ? 'Stage 1 · 追平粗筛 #${shardIdx + 1}'
                : 'Stage 1 · 追平粗筛',
          );
          promptTokens += res.usage.promptTokens;
          completionTokens += res.usage.completionTokens;
          final validated = validateDailyTriageOutput(
            rawText: res.text,
            threadIdByTag: tidByTag,
            followingTags: followingTags,
            maxCards: kMaxModelPickedCards,
          );
          if (validated.ok) {
            validShards.add(validated);
            droppedClaims += validated.droppedClaims;
            lengthWarnings.addAll(validated.lengthWarnings);
          }
        } on LlmCancelledException {
          rethrow;
        } on LlmBudgetExceededException {
          rethrow;
        } on LlmOutputLimitException {
          rethrow;
        } catch (_) {
          // Shard failure triggers fallback if all shards fail.
        }
      },
    );

    if (validShards.isEmpty) {
      // Deterministic local fallback (§4.1 step 2)
      final fallbackIds = candidates
          .where((c) => !c.following)
          .take(kMaxModelPickedCards)
          .map((c) => c.thread.id)
          .toList();
      return (
        cardThreadIds: fallbackIds,
        topics: const <CatchupTopic>[],
        fellBack: true,
        droppedClaims: droppedClaims,
        lengthWarnings: lengthWarnings,
        promptTokens: promptTokens,
        completionTokens: completionTokens,
      );
    }

    // Merge shards round-robin for cards and deduplicate topic thread assignments.
    final mergedCards = <String>[];
    final seenCards = <String>{};
    var cursor = 0;
    while (mergedCards.length < kMaxModelPickedCards) {
      var progressed = false;
      for (final s in validShards) {
        if (cursor < s.cardThreadIds.length) {
          progressed = true;
          final tid = s.cardThreadIds[cursor];
          if (seenCards.add(tid) && mergedCards.length < kMaxModelPickedCards) {
            mergedCards.add(tid);
          }
        }
      }
      if (!progressed) break;
      cursor++;
    }

    final mergedTopics = <CatchupTopic>[];
    final assignedTopicTids = <String>{};
    var topicNo = 1;
    for (final s in validShards) {
      for (final tp in s.topics) {
        final fresh = tp.threadIds
            .where((id) => !assignedTopicTids.contains(id))
            .toList();
        if (fresh.length >= 2) {
          assignedTopicTids.addAll(fresh);
          mergedTopics.add(tp.copyWith(id: 'topic_$topicNo', threadIds: fresh));
          topicNo++;
        }
      }
    }

    return (
      cardThreadIds: mergedCards,
      topics: mergedTopics,
      fellBack: false,
      droppedClaims: droppedClaims,
      lengthWarnings: lengthWarnings,
      promptTokens: promptTokens,
      completionTokens: completionTokens,
    );
  }

  Future<
    ({CatchupCard card, bool cacheHit, int promptTokens, int completionTokens})
  >
  _buildSingleCard({
    required _CatchupCandidate candidate,
    required CatchupWindow window,
    required DailyCatchupPayload prevCatchup,
    required ({String text, String promptHash}) cardPrompt,
    required bool bypassCache,
    required AiRunTraceController runTrace,
    required LlmCancelToken cancelToken,
  }) async {
    cancelToken.check();
    final tid = candidate.thread.id;
    final posts = await forum.ensureThreadPostsForRange(
      tid,
      sinceFloor: candidate.readCursorFloor,
      allowNetwork: true,
      cancelToken: cancelToken,
    );
    final resolved = resolvePostFloors(posts);
    final floorByPostId = <String, int>{
      for (final e in resolved) e.post.id: e.floor,
    };
    final opEntry = resolved.isNotEmpty && resolved.first.floor == 1
        ? resolved.first
        : null;
    final opAuthorId = opEntry?.post.authorId ?? candidate.thread.authorId;

    final readCursorFloor =
        candidate.readCursorFloor ??
        _resolveReadCursorFloor(candidate.readCursor, posts);
    final prevCard = prevCatchup.latestCardForThread(tid);

    final windowResolved = resolved.where((e) {
      final ms = e.post.postedAt.toUtc().millisecondsSinceEpoch;
      return ms > window.fromMs && ms <= window.toMs;
    }).toList();

    final firstWindowFloor = windowResolved.isNotEmpty
        ? windowResolved.first.floor
        : (resolved.isNotEmpty ? resolved.last.floor : 1);
    final highestFloor = resolved.isNotEmpty
        ? resolved.last.floor
        : math.max(1, candidate.thread.replyCount + 1);

    final range = computeCardFloorRange(
      readCursorFloor: readCursorFloor,
      prevCardToFloor: prevCard?.toFloor,
      firstWindowFloor: firstWindowFloor,
      highestKnownFloor: highestFloor,
    );

    final inRangePosts = range == null
        ? const <({int floor, Post post})>[]
        : windowResolved
              .where(
                (e) => e.floor >= range.fromFloor && e.floor <= range.toFloor,
              )
              .toList();

    final fromFloor = range?.fromFloor ?? firstWindowFloor;
    final toFloor = range?.toFloor ?? highestFloor;
    final effectiveReplies = inRangePosts.isNotEmpty
        ? inRangePosts.length
        : (candidate.windowReplies ?? 0);
    final postIdByFloor = <int, String>{
      if (opEntry != null) 1: opEntry.post.id,
      for (final e in inRangePosts) e.floor: e.post.id,
    };

    // §4.1 step 3: < kMinCardFloors (3) -> zero-token card
    if (inRangePosts.length < kMinCardFloors) {
      return (
        card: CatchupCard(
          id: CatchupCard.cardId(tid, fromFloor, toFloor),
          threadId: tid,
          boardId: candidate.thread.boardId,
          title: candidate.thread.title,
          fromFloor: fromFloor,
          toFloor: toFloor,
          windowReplies: effectiveReplies,
          following: candidate.following,
          readCursorFloor: readCursorFloor,
          status: 'zeroToken',
          jumpToFloor: inRangePosts.isNotEmpty
              ? inRangePosts.first.floor
              : fromFloor,
          postIdByFloor: postIdByFloor,
        ),
        cacheHit: false,
        promptTokens: 0,
        completionTokens: 0,
      );
    }

    final selectedFloors = selectCardFloors(inRangePosts);
    final floorHashes = <({int floor, String contentHash})>[
      if (opEntry != null && !selectedFloors.any((e) => e.floor == 1))
        (floor: 1, contentHash: opEntry.post.contentHash),
      for (final e in selectedFloors)
        (floor: e.floor, contentHash: e.post.contentHash),
    ];
    final cacheKey = computeCardCacheKey(
      siteId: forum.siteId,
      threadId: tid,
      fromFloor: fromFloor,
      toFloor: toFloor,
      floorHashes: floorHashes,
      promptHash: cardPrompt.promptHash,
    );

    if (!bypassCache) {
      final cached = prevCatchup.findCardByCacheKey(cacheKey);
      if (cached != null) {
        return (
          card: cached.copyWith(
            id: CatchupCard.cardId(tid, fromFloor, toFloor),
            following: candidate.following,
            readCursorFloor: readCursorFloor,
            windowReplies: effectiveReplies,
            postIdByFloor: postIdByFloor,
          ),
          cacheHit: true,
          promptTokens: 0,
          completionTokens: 0,
        );
      }
    }

    final boardName = forum.catalog.label(candidate.thread.boardId);
    final cursorLabel = readCursorFloor != null
        ? '你读到第 ${math.max(0, readCursorFloor - 1)} 回（#$readCursorFloor）'
        : '首次看这个帖子';
    final opInSelected = selectedFloors.any((e) => e.floor == 1);
    final opExcerpt = opEntry != null && !opInSelected
        ? '#1 ${formatCatchupPostBody(opEntry.post, floorByPostId: floorByPostId)}'
        : (opEntry != null ? '#1（包含在下方新楼层中）' : '（主楼暂未缓存）');
    final prevGistLine = prevCard?.gist != null && prevCard!.gist!.isNotEmpty
        ? prevCard.gist!
        : '（无）';

    final floorLines = <String>[
      for (final e in selectedFloors)
        formatCatchupFloorLine(
          floor: e.floor,
          post: e.post,
          opAuthorId: opAuthorId,
          floorByPostId: floorByPostId,
        ),
    ];

    final userMsg = <String>[
      '标题：${candidate.thread.title}',
      '版块：$boardName　本窗新增：+$effectiveReplies 回　读者游标：$cursorLabel',
      '主楼摘录：$opExcerpt',
      '上一张卡：$prevGistLine',
      '新楼层（#${selectedFloors.first.floor}–#${selectedFloors.last.floor}，按楼层序；〔引 #n〕表示该楼引用了第 n 楼）：',
      ...floorLines,
    ].join('\n');

    final validFloors = <int>{
      for (final e in selectedFloors) e.floor,
      if (opEntry != null) 1,
    };
    final ownTextByFloor = <int, String>{
      if (opEntry != null)
        1: extractOwnPlainText(opEntry.post, preserveQuoteBoundary: true),
      for (final e in selectedFloors)
        e.floor: extractOwnPlainText(e.post, preserveQuoteBoundary: true),
    };
    final recordedHashes = <int, String>{
      if (opEntry != null) 1: opEntry.post.contentHash,
      for (final e in selectedFloors) e.floor: e.post.contentHash,
    };

    final res = await request.stream(
      forum.siteId,
      AiFeature.dailyChronicle,
      <LlmMessage>[
        LlmMessage.system(cardPrompt.text),
        LlmMessage.user(userMsg),
      ],
      cancelToken: cancelToken,
      streaming: false,
      temperature: 0.2,
      runTraceController: runTrace,
      stageLabel: 'Stage 2 · 追平卡 #$tid',
    );

    final validated = validateCatchupCardOutput(
      rawText: res.text,
      validFloors: validFloors,
      ownTextByFloor: ownTextByFloor,
      fallbackJumpFloor: selectedFloors.first.floor,
    );

    if (!validated.ok) {
      return (
        card: CatchupCard(
          id: CatchupCard.cardId(tid, fromFloor, toFloor),
          threadId: tid,
          boardId: candidate.thread.boardId,
          title: candidate.thread.title,
          fromFloor: fromFloor,
          toFloor: toFloor,
          windowReplies: effectiveReplies,
          following: candidate.following,
          readCursorFloor: readCursorFloor,
          cacheKey: cacheKey,
          status: 'failed',
          errorMessage: DiagnosticText.redact(validated.error ?? '校验失败'),
          postIdByFloor: postIdByFloor,
          debugInputPreview: DiagnosticText.preview(userMsg, maxBytes: 4096),
          debugRawOutput: DiagnosticText.preview(res.text, maxBytes: 4096),
        ),
        cacheHit: false,
        promptTokens: res.usage.promptTokens,
        completionTokens: res.usage.completionTokens,
      );
    }

    return (
      card: CatchupCard(
        id: CatchupCard.cardId(tid, fromFloor, toFloor),
        threadId: tid,
        boardId: candidate.thread.boardId,
        title: candidate.thread.title,
        fromFloor: fromFloor,
        toFloor: toFloor,
        windowReplies: effectiveReplies,
        following: candidate.following,
        readCursorFloor: readCursorFloor,
        cacheKey: cacheKey,
        status: 'ok',
        verdict: validated.verdict,
        gist: validated.gist,
        turn: validated.turn,
        points: validated.points,
        positions: validated.positions,
        jumpToFloor: validated.jumpToFloor,
        postIdByFloor: postIdByFloor,
        droppedClaims: validated.droppedClaims,
        droppedReasons: validated.droppedReasons,
        floorContentHashes: recordedHashes,
        debugInputPreview: DiagnosticText.preview(userMsg, maxBytes: 4096),
        debugRawOutput: DiagnosticText.preview(res.text, maxBytes: 4096),
      ),
      cacheHit: false,
      promptTokens: res.usage.promptTokens,
      completionTokens: res.usage.completionTokens,
    );
  }

  Future<LivingArtifact> _saveEdition({
    required LivingArtifact? existing,
    required DailyCatchupPayload prevCatchup,
    required String targetDate,
    required String? scopedBoardId,
    required CatchupEdition edition,
  }) async {
    final nextEditions = <CatchupEdition>[...prevCatchup.editions, edition]
      ..sort((a, b) => a.toMs.compareTo(b.toMs));
    final nextCatchup = prevCatchup.copyWith(editions: nextEditions);
    final brief = edition.isQuiet
        ? (edition.statusLine ?? '')
        : '精读 ${edition.cards.length} 帖 · 候选 ${edition.candidateCount} 帖';
    final artifact = LivingArtifact(
      siteId: forum.siteId,
      id: LivingArtifact.dailyId(targetDate, boardId: scopedBoardId),
      kind: LivingArtifactKind.daily,
      dateKey: targetDate,
      title: scopedBoardId != null
          ? '$targetDate · ${forum.catalog.label(scopedBoardId)} 日报'
          : '$targetDate 日报',
      brief: brief,
      boardScope: scopedBoardId != null
          ? BoardScope.only(<String>[scopedBoardId])
          : (existing?.boardScope ?? const BoardScope.all()),
      watermarkMs: edition.toMs,
      unreadDeltaCount: nextEditions
          .where((e) => e.toMs > nextCatchup.seenUpToMs)
          .length,
      payload: (existing?.payload ?? const LivingArtifactPayload()).copyWith(
        catchup: nextCatchup,
        model: request.model,
      ),
      qaTurns: existing?.qaTurns ?? const <ArtifactQaTurn>[],
      createdAtMs: existing?.createdAtMs ?? edition.createdAtMs,
      updatedAtMs: edition.createdAtMs,
    );
    await store.save(artifact);
    return artifact;
  }

  static int? _resolveReadCursorFloor(
    ThreadReadCursor? cursor,
    List<Post> cachedPosts,
  ) {
    if (cursor == null) return null;
    if (cursor.lastReadFloor != null) return cursor.lastReadFloor;
    if (cursor.lastReadPostId != null && cachedPosts.isNotEmpty) {
      final resolved = resolvePostFloors(cachedPosts);
      for (final e in resolved) {
        if (e.post.id == cursor.lastReadPostId) return e.floor;
      }
    }
    if (cursor.lastReadReplyCount != null) {
      return cursor.lastReadReplyCount! + 1;
    }
    return null;
  }

  static String _bucketLabelFor(_CatchupCandidate c, CatchupWindow window) {
    if (c.following) {
      final readReplies = c.readCursor?.lastReadReplyCount;
      if (readReplies != null) return '追更·读到第$readReplies回';
      if (c.readCursorFloor != null) {
        return '追更·读到第${math.max(0, c.readCursorFloor! - 1)}回';
      }
      return '追更';
    }
    final createdUtc = c.thread.createdDate.toUtc();
    final createdMs = createdUtc.millisecondsSinceEpoch;
    final createdKey =
        '${createdUtc.year.toString().padLeft(4, '0')}-'
        '${createdUtc.month.toString().padLeft(2, '0')}-'
        '${createdUtc.day.toString().padLeft(2, '0')}';
    final isNew =
        (createdMs > window.fromMs && createdMs <= window.toMs) ||
        (window.startsAtMidnight && createdKey == window.dateKey);
    return isNew ? '新帖' : '既有帖';
  }

  static String _hm(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  /// Spec §6.4 / §3.1: exclude site-affairs / staff announcement boards or
  /// explicit announcement threads in Stage 0 rather than relying on the model.
  static bool _isStaffAnnouncementThread(
    ThreadSummary t,
    BoardCatalog catalog,
  ) {
    final boardName = catalog.label(t.boardId);
    if (boardName.contains('站务') ||
        boardName.contains('公告') ||
        boardName.contains('版务')) {
      return true;
    }
    final title = t.title.trim();
    return title.startsWith('【站务') ||
        title.startsWith('[站务') ||
        title.startsWith('【公告') ||
        title.startsWith('[公告');
  }

  /// Estimates reply delta for a past day [dayWin] without letting post-day
  /// replies inflate the count when later snapshots exist.
  static int? _estimatePastDayReplies({
    required ThreadSummary thread,
    required ({int startMs, int endMs}) dayWin,
    required CatchupWindow dayCatchupWin,
    required List<ThreadReplySnapshot> snapshots,
  }) {
    final lastMs = thread.lastPostAt.toUtc().millisecondsSinceEpoch;
    if (lastMs <= dayWin.endMs) {
      return estimateWindowReplies(
        thread: thread,
        window: dayCatchupWin,
        snapshots: snapshots,
      );
    }
    // Thread continued receiving replies after dayWin.endMs: only report a count
    // if we have both a start-of-day baseline and an end-of-day snapshot.
    ThreadReplySnapshot? startSnap;
    ThreadReplySnapshot? endSnap;
    for (final s in snapshots) {
      if (s.tsMs <= dayWin.startMs &&
          (startSnap == null || s.tsMs > startSnap.tsMs)) {
        startSnap = s;
      }
      if (s.tsMs > dayWin.startMs &&
          s.tsMs <= dayWin.endMs &&
          (endSnap == null || s.tsMs > endSnap.tsMs)) {
        endSnap = s;
      }
    }
    if (startSnap != null && endSnap != null) {
      return math.max(0, endSnap.replyCount - startSnap.replyCount);
    }
    final createdMs = thread.createdDate.toUtc().millisecondsSinceEpoch;
    if (createdMs >= dayWin.startMs &&
        createdMs <= dayWin.endMs &&
        endSnap != null) {
      return endSnap.replyCount;
    }
    return null;
  }

  static Future<void> _runPool<T>(
    List<T> items,
    Future<void> Function(T item) worker, {
    required int concurrency,
    LlmCancelToken? cancelToken,
  }) async {
    if (items.isEmpty) return;
    final limit = math.max(1, math.min(concurrency, items.length));
    var nextIndex = 0;
    Future<void> runWorker() async {
      while (true) {
        cancelToken?.check();
        final idx = nextIndex;
        if (idx >= items.length) return;
        nextIndex++;
        await worker(items[idx]);
      }
    }

    await Future.wait<void>(
      List<Future<void>>.generate(limit, (_) => runWorker()),
    );
  }
}

final class _CatchupCandidate {
  const _CatchupCandidate({
    required this.thread,
    required this.windowReplies,
    required this.following,
    required this.readCursor,
    required this.readCursorFloor,
  });

  final ThreadSummary thread;
  final int? windowReplies;
  final bool following;
  final ThreadReadCursor? readCursor;
  final int? readCursorFloor;

  CatchupRestRow toRestRow() => CatchupRestRow(
    threadId: thread.id,
    title: thread.title,
    boardId: thread.boardId,
    windowReplies: windowReplies,
    lastPostAtMs: thread.lastPostAt.toUtc().millisecondsSinceEpoch,
    following: following,
    readCursorFloor: readCursorFloor,
  );
}
