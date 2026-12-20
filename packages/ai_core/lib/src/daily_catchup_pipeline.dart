import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:forum_core/forum_core.dart';

import 'agent_tools.dart';
import 'image_reading_service.dart';
import 'citations.dart';
import 'daily_catchup.dart';
import 'daily_catchup_validator.dart';
import 'editorial_request.dart';
import 'intelligence_source.dart' show localDateKey;
import 'living_artifact.dart';
import 'llm_provider.dart';
import 'llm_trace.dart';
import 'openai_compatible_provider.dart';
import 'partial_json_parser.dart';
import 'progress.dart';
import 'prompt_registry.dart';
import 'reader_memory.dart';
import 'step_ledger.dart';
import 'stores.dart';
import 'structured_schemas.dart';
import 'token_estimator.dart';
import 'vfs/forum_vfs.dart';
import 'vfs/vfs_toolset.dart';
import 'web_search_policy.dart';

typedef _DatedRead = ({String dateKey, AgentDailyFootprintDetail fp});

/// Local snapshot shared by the eligibility check and the subsequent request.
final class AutoDreamPlan {
  const AutoDreamPlan._(
    this._site,
    this._day,
    this._reads,
    this._favorites,
    this._notes,
    this._highlights,
    this.deepThreads,
    this.actions,
  );
  final String _site, _day;
  final List<_DatedRead> _reads;
  final List<AgentFavoriteThread> _favorites;
  final List<AgentLocalPostNote> _notes;
  final List<AgentLocalPostHighlight> _highlights;
  final int deepThreads, actions;

  String get detail => '新增深读 $deepThreads 帖 · 收藏、划线和笔记 $actions 条';

  static bool _due(ReaderMemoryProfile profile, DateTime now) {
    if (profile.lastAutoAttemptDay == localDateKey(now)) return false;
    // Older profiles also updated lastDreamedAtMs on individual accepts.
    if (profile.lastDreamedDateKey == null) return true;
    return now.millisecondsSinceEpoch - profile.lastDreamedAtMs >=
        const Duration(days: 3).inMilliseconds;
  }
}

/// Internal execution engine for `ForumResearchAgent.runDailyCatchup`,
/// `regenerateCatchupCard`, `discardCatchupEdition`, and `runDayRecap`.
final class DailyCatchupPipeline {
  const DailyCatchupPipeline({
    required this.request,
    this.imageService,
    this.pendingResume,
    required this.store,
    required this.forum,
    required this.prompts,
    required this.clock,
  });

  final ImageReadingService? imageService;
  final Future<void>? Function()? pendingResume;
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

  String? get _explicitEffortLabel {
    final p = request.provider;
    if (p is OpenAiCompatibleProvider &&
        p.reasoningEffort != LlmReasoningEffort.auto) {
      return p.reasoningEffort.shortLabel;
    }
    return null;
  }

  /// Today's manual "追平" pipeline (§4.1 — Hybrid Deterministic Harness + Bounded VFS Editor Agent).
  Future<LivingArtifact> runDailyCatchup({
    String? dateKey,
    List<String>? boardIds,
    LlmCancelToken? cancelToken,
    ProgressCallback? onProgress,
    StepLedgerCallback? onLedger,
    bool Function(String toolName)? onToolSkipRequested,
    void Function(CatchupEdition partialEdition)? onEditionUpdate,
  }) async {
    final token = cancelToken ?? LlmCancelToken();
    token.check();
    final ledger = AiStepLedgerController(
      onSnapshot: onLedger,
      effortLabel: _explicitEffortLabel,
    );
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
    const cacheHits = 0;
    var totalDroppedClaims = 0;

    try {
      // ── Stage 0 · Sync & Filter (Zero Token) ────────────────────────────
      final stage0Watch = Stopwatch()..start();
      final stage0Started = DateTime.now().toUtc();
      final syncStepId = ledger.startStep(
        phase: AiRunPhase.tooling,
        title: '同步版块最新帖子',
        detail: '准备同步时间窗内活跃主题…',
        toolName: 'forum_sync',
      );
      final syncedBoards = <String>[];
      var boardsDone = 0;
      final sinceUtc = DateTime.fromMillisecondsSinceEpoch(
        window.fromMs,
        isUtc: true,
      );
      final singleBoardLabel = boards.length == 1
          ? forum.catalog.label(boards.first)
          : null;
      ledger.reportProgress(
        syncStepId,
        AiStageProgress(
          stepIndex: 1,
          totalSteps: 3,
          fraction: 0.05,
          title: singleBoardLabel != null ? '同步 $singleBoardLabel' : '同步版块',
          detail: singleBoardLabel != null
              ? '同步 $singleBoardLabel 0/1'
              : '同步版块 0/${boards.length}',
        ),
        onProgress,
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
          ledger.reportProgress(
            syncStepId,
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
            onProgress,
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
      final memoryProfile = await loadReaderMemoryProfile();
      final readCursorsByTid = ids.isEmpty
          ? const <String, ThreadReadCursor>{}
          : await forum.loadThreadReadCursors(ids);

      final cacheStats = await forum.loadCatchupCacheStats(
        ids.where((id) => !readCursorsByTid.containsKey(id)).toList(),
        window: finalWindow,
        cancelToken: token,
      );
      token.check();
      final priorContext = _buildSameDayPriorContext(prevCatchup.editions);
      final isDeltaEdition = priorContext.hasPriorBriefOrCards;
      final prevMaxTid = prevCatchup.maxObservedTid;
      var maxObservedTid = prevMaxTid;
      final candidates = <_CatchupCandidate>[];
      for (final thread in activeThreads) {
        token.check();
        final cursor = readCursorsByTid[thread.id];
        final covered = priorContext.coveredByTid.containsKey(thread.id);
        final snaps =
            snapshotsByTid[thread.id] ?? const <ThreadReplySnapshot>[];
        final tid = int.tryParse(thread.id);
        if (tid != null && tid > (maxObservedTid ?? 0)) maxObservedTid = tid;
        // Only cursor resolution needs post identities and floor order.
        final cachedPosts = cursor == null
            ? const <Post>[]
            : await forum.loadCachedThreadPosts(thread.id);
        final stats = cursor == null
            ? cacheStats[thread.id]
            : CatchupCacheStats.fromPosts(cachedPosts, finalWindow);
        final fresh = isNewCatchupThread(
          thread: thread,
          window: finalWindow,
          hasPriorPost: stats?.hasPriorPost ?? false,
          hasPriorSnapshot: snaps.any(
            (s) => s.tsMs > 0 && s.tsMs <= finalWindow.fromMs,
          ),
          opMs: stats?.opMs,
          prevMaxTid: prevMaxTid,
          previouslyCovered: covered,
        );
        final est = estimateWindowReplies(
          thread: thread,
          window: finalWindow,
          snapshots: snaps,
          cachedWindowPostCount: stats?.windowPostCount ?? 0,
          isNewInWindow: fresh,
        );
        final following = isFollowingCandidate(
          thread: thread,
          window: finalWindow,
          readCursor: cursor,
          muted: memoryProfile.muted(thread.id, clock().millisecondsSinceEpoch),
          cachedPosts: cachedPosts,
        );
        candidates.add(
          _CatchupCandidate(
            thread: thread,
            windowReplies: est,
            following: following,
            readCursor: cursor,
            readCursorFloor: _resolveReadCursorFloor(cursor, cachedPosts),
            previouslyCovered: covered,
            isAlreadyReadUpToDate:
                cursor != null &&
                !cursor.isBounce &&
                cursor.hasNoUnreadTail(thread, cachedPosts),
            isTodayCreated:
                catchupCreatedDateKey(thread.createdDate) ==
                finalWindow.dateKey,
            isNewInWindow: fresh,
            hasLocalCache: stats != null,
          ),
        );
      }

      candidates.sort(_CatchupCandidate.compare);
      final newCount = candidates.where((c) => c.isNewInWindow).length;
      final repliedCount = candidates.length - newCount;
      final activity = '新发表 $newCount 篇 · 新回复 $repliedCount 帖';
      final hasFollowing = candidates.any((c) => c.following);
      final hasHighActivity = candidates.any(
        (c) => (c.windowReplies ?? 0) >= kHighActivityRepliesThreshold,
      );

      stage0Watch.stop();
      final stage0Summary =
          '$activity（追更 ${candidates.where((c) => c.following).length}）';
      ledger.updateStep(
        syncStepId,
        status: AiStepStatus.done,
        detail: stage0Summary,
        durationMs: stage0Watch.elapsedMilliseconds,
        artifacts: <String>['${candidates.length}帖活跃'],
      );
      runTrace.recordStage(
        name: 'Stage 0 · 同步与筛选',
        durationMs: stage0Watch.elapsedMilliseconds,
        startedAt: stage0Started,
        summary: stage0Summary,
        metrics: <String, Object?>{
          'candidateCount': candidates.length,
          'newThreadCount': newCount,
          'repliedThreadCount': repliedCount,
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
            ? '${_hm(fromLocal)}–${_hm(toLocal)} · $boardScopeLabel无新动态'
            : '${_hm(fromLocal)}–${_hm(toLocal)} · $boardScopeLabel · $activity，未达追平门槛';
        ledger.complete(receiptSummary: statusLine);
        final quietSnap = ledger.snapshot;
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
          maxObservedTid: maxObservedTid,
          newThreadCount: newCount,
          repliedThreadCount: repliedCount,
          steps: quietSnap.steps,
          elapsedMs: quietSnap.elapsedMs,
          auditSummary: quietSnap.buildReceiptSummary(),
        );
        token.check();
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
      // ── Stage 1 · Same-Day Story Ledger, Incremental Hydrate & Brief ─────
      final hydratedWatch = Stopwatch()..start();
      final hydratedStarted = DateTime.now().toUtc();
      final orderedCandidates = _CatchupCandidate.layeredCatalog(candidates);
      final briefTargets = orderedCandidates
          .take(kBriefMaxHydratedThreads)
          .toList();
      final followCount = briefTargets.where((c) => c.following).length;
      final newTargets = briefTargets.where((c) => c.isNewInWindow).length;
      final freshBucket = briefTargets
          .where((c) => !c.following && c.isNewInWindow)
          .length;
      final split =
          '分层预抓 ${briefTargets.length} 帖（追更 $followCount · 新发 $freshBucket · 续议 ${briefTargets.length - followCount - freshBucket}）';
      final catalogOnlyCandidates = orderedCandidates
          .skip(briefTargets.length)
          .toList(growable: false);

      final hydrateStepId = ledger.startStep(
        phase: AiRunPhase.tooling,
        title: '预抓核心活跃帖正文',
        detail: '$split · VFS 目录待命 ${catalogOnlyCandidates.length} 帖',
        toolName: 'forum_sync',
      );
      ledger.reportProgress(
        hydrateStepId,
        AiStageProgress(
          stepIndex: 2,
          totalSteps: 3,
          fraction: 0.30,
          title: '抓取核心活跃帖正文',
          detail: '正文 0/${briefTargets.length}',
        ),
        onProgress,
      );
      final postsByTid = <String, List<Post>>{};
      var hydratedDone = 0;
      await _runPool<_CatchupCandidate>(
        briefTargets,
        concurrency: 3,
        cancelToken: token,
        (cand) async {
          token.check();
          final prior = priorContext.coveredByTid[cand.thread.id];
          final prevFloor = _maxNullableInt(
            prior?.coveredMaxFloor,
            priorContext.quietFloorByTid[cand.thread.id],
          );
          final effectiveSinceFloor = _maxNullableInt(
            cand.readCursorFloor,
            prevFloor,
          );
          try {
            final posts = await forum.ensureThreadPostsForRange(
              cand.thread.id,
              sinceFloor: effectiveSinceFloor,
              startPageHint: _maxNullableInt(
                _windowPage(snapshotsByTid[cand.thread.id], finalWindow.fromMs),
                _visitPage(cand.readCursor),
              ),
              includeOp: prior == null || prior.priorSummary.isEmpty,
              allowNetwork: true,
              cancelToken: token,
            );
            postsByTid[cand.thread.id] = posts;
          } catch (e) {
            if (e is LlmCancelledException || token.isCancelled) {
              throw const LlmCancelledException();
            }
            postsByTid[cand.thread.id] = await forum.loadCachedThreadPosts(
              cand.thread.id,
            );
          } finally {
            hydratedDone++;
            ledger.reportProgress(
              hydrateStepId,
              AiStageProgress(
                stepIndex: 2,
                totalSteps: 3,
                fraction: briefTargets.isEmpty
                    ? 0.58
                    : 0.30 + 0.28 * (hydratedDone / briefTargets.length),
                title: '抓取核心活跃帖正文',
                detail: '正文 $hydratedDone/${briefTargets.length}',
              ),
              onProgress,
            );
          }
        },
      );

      token.check();

      final briefMemoryNowMs = clock().toUtc().millisecondsSinceEpoch;
      final memoryEnvelope = memoryProfile.toSystemMemoryEnvelope(
        slice: ReaderMemorySlice.full,
        nowMs: briefMemoryNowMs,
      );

      final threadsByRef = <String, BriefThreadInputMeta>{};
      final labels =
          await imageService?.forPosts(
            forum.siteId,
            postsByTid.values.expand((p) => p),
          ) ??
          const <String, StoredImageReading>{};
      final imageLines = <String, String>{};
      final imageSequences = <String, Map<int, String>>{};
      final hydratedBlocks =
          <
            ({
              String header,
              String? longThreadOp,
              List<({String prefix, String body})> lines,
              String? images,
            })
          >[];
      final unreadCount = candidates.where((c) => c.isUnreadUnreported).length;
      final unreadTargetCount = briefTargets
          .where((c) => c.isUnreadUnreported)
          .length;
      final deltaTargetCount = briefTargets
          .where((c) => c.previouslyCovered)
          .length;
      final unreadInCatalog = catalogOnlyCandidates
          .where((c) => c.isUnreadUnreported)
          .length;
      for (var i = 0; i < briefTargets.length; i++) {
        final cand = briefTargets[i];
        final ref = 'T${i + 1}';
        final rawPosts = postsByTid[cand.thread.id] ?? const <Post>[];
        final resolved = resolvePostFloors(rawPosts);
        final floorByPostId = <String, int>{
          for (final e in resolved) e.post.id: e.floor,
        };
        final postIdByFloor = <int, String>{
          for (final e in resolved) e.floor: e.post.id,
        };
        final opEntry = resolved.isNotEmpty && resolved.first.floor == 1
            ? resolved.first
            : null;
        final opAuthorId = opEntry?.post.authorId ?? cand.thread.authorId;
        final readCursorFloor =
            cand.readCursorFloor ??
            _resolveReadCursorFloor(cand.readCursor, rawPosts);
        final priorRec = priorContext.coveredByTid[cand.thread.id];
        final priorCoveredFloor = priorRec?.coveredMaxFloor;
        final quietFloor = priorContext.quietFloorByTid[cand.thread.id];
        final floorLowerBound = _maxNullableInt(
          readCursorFloor,
          _maxNullableInt(priorCoveredFloor, quietFloor),
        );

        // Hard incremental floor cutoff: for threads already covered earlier
        // today (or already triaged as quiet follow chatter), only feed replies
        // strictly after the covered/quiet floor ceiling and read cursor.
        final allAfterFloor = <({int floor, Post post})>[
          for (final e in resolved)
            if (e.floor > 1 &&
                (floorLowerBound == null || e.floor > floorLowerBound))
              e,
        ];
        final windowPosts = <({int floor, Post post})>[
          for (final e in allAfterFloor)
            if (e.post.postedAt.toUtc().millisecondsSinceEpoch >
                    finalWindow.fromMs &&
                e.post.postedAt.toUtc().millisecondsSinceEpoch <=
                    finalWindow.toMs)
              e,
        ];
        final candPosts = windowPosts.isNotEmpty ? windowPosts : allAfterFloor;

        final sampled = selectCardFloors(
          candPosts,
          maxFloors: i < kBriefCoreHydratedThreads ? 10 : 5,
          headCount: i < kBriefCoreHydratedThreads ? 3 : 2,
          tailCount: i < kBriefCoreHydratedThreads ? 4 : 3,
        );
        final maxObservedFloor = resolved.isNotEmpty
            ? resolved.last.floor
            : (priorCoveredFloor ?? quietFloor ?? (opEntry?.floor ?? 1));
        final coveredMaxFloor = math.max(
          priorCoveredFloor ?? quietFloor ?? 0,
          sampled.isNotEmpty
              ? sampled.map((e) => e.floor).reduce(math.max)
              : maxObservedFloor,
        );
        // The OP may be supplied as background even after it was covered.
        // Only unreported, non-follow stories can use it as fresh evidence.
        final validFloors = <int>{
          if (priorRec == null &&
              quietFloor == null &&
              !cand.following &&
              opEntry != null)
            1,
          for (final e in sampled) e.floor,
        };
        final fallbackJump = sampled.isNotEmpty
            ? sampled.first.floor
            : (priorCoveredFloor ?? quietFloor ?? (opEntry?.floor ?? 1));

        // The first peek can supply the only timed replies for an old thread.
        final timedReplies = resolved
            .where(
              (e) =>
                  e.floor > 1 &&
                  e.post.postedAt.millisecondsSinceEpoch > finalWindow.fromMs &&
                  e.post.postedAt.millisecondsSinceEpoch <= finalWindow.toMs,
            )
            .length;
        final delta =
            cand.windowReplies ?? (timedReplies > 0 ? timedReplies : null);
        threadsByRef[ref] = BriefThreadInputMeta(
          ref: ref,
          threadId: cand.thread.id,
          boardId: cand.thread.boardId,
          title: cand.thread.title,
          following: cand.following,
          readCursorFloor: readCursorFloor,
          windowReplies: delta,
          isNewInWindow: cand.isNewInWindow,
          createdDateKey: catchupCreatedDateKey(cand.thread.createdDate),
          authorName: cand.thread.authorName,
          totalReplies: cand.thread.replyCount,
          lastPostAtMs: cand.thread.lastPostAt.millisecondsSinceEpoch,
          coveredMaxFloor: coveredMaxFloor > 0 ? coveredMaxFloor : null,
          previouslyCoveredToday: priorRec != null || quietFloor != null,
          validFloors: validFloors,
          fallbackJumpFloor: fallbackJump,
          postIdByFloor: postIdByFloor,
        );

        final statusLabel = cand.following
            ? '追更（读到 #${readCursorFloor ?? 1}）'
            : _bucketLabelFor(cand, readCursorFloor);
        final priorTag = priorRec != null
            ? ' | 今日已报过（至 #${priorCoveredFloor ?? '?'}）'
            : (isDeltaEdition && cand.isNewInWindow && cand.isUnreadUnreported
                  ? ' | 本窗新冒头'
                  : '');
        final origin = cand.isNewInWindow
            ? '【本窗新发 · 首发 ${cand.thread.replyCount}回】'
            : '【既有帖 · 本窗${delta == null ? '增量未知' : '+$delta回'}（共${cand.thread.replyCount}回）】';
        final buf = StringBuffer()
          ..writeln(
            '[$ref] tid=${cand.thread.id} | $statusLabel$priorTag | ${forum.catalog.label(cand.thread.boardId)} | $origin | ${cand.thread.title}',
          );
        String? longThreadOp;
        if (priorRec != null) {
          // Compact anchor instead of re-feeding full OP text on already-covered threads.
          if (priorRec.priorSummary.isNotEmpty) {
            buf.writeln('  〔今日上期已报结论，勿复述〕：${priorRec.priorSummary}');
          } else if (opEntry != null) {
            buf.writeln(
              '  #1【楼主背景摘要】：${formatCatchupPostBody(opEntry.post, floorByPostId: floorByPostId, headRunes: 60, tailRunes: 0)}',
            );
          }
          if (sampled.isEmpty) {
            buf.writeln(
              '  〔本窗无超出 #${priorCoveredFloor ?? 1} 的实质新楼层，若无新事实请跳过或归静默〕',
            );
          }
        } else if (opEntry != null) {
          final op = formatCatchupPostBody(
            opEntry.post,
            floorByPostId: floorByPostId,
            headRunes: 180,
            tailRunes: 60,
          );
          if (cand.thread.replyCount <= 5) {
            buf.writeln('  #1【楼主】：$op');
          } else {
            longThreadOp = op;
          }
        }
        final replies = [
          for (final e in sampled)
            formatCatchupFloorParts(
              floor: e.floor,
              post: e.post,
              opAuthorId: opAuthorId,
              floorByPostId: floorByPostId,
            ),
        ];
        if (imageService != null) {
          final shown = [?opEntry, ...sampled];
          imageSequences[cand.thread.id] = {
            for (final e in shown) e.floor: e.post.id,
          };
          final lines = <String>[];
          for (final e in shown) {
            for (final (idx, block) in e.post.content.collectImages().indexed) {
              final label = labels[forumImageKey(block.url)]?.shortLabel;
              lines.add(
                '[图 $ref#${e.floor}·${idx + 1}${label == null ? '' : '｜$label'}]',
              );
            }
          }
          if (lines.isNotEmpty) {
            imageLines[cand.thread.id] = lines.take(8).join(' ');
          }
        }
        hydratedBlocks.add((
          header: buf.toString().trimRight(),
          longThreadOp: longThreadOp,
          lines: replies,
          images: imageLines[cand.thread.id],
        ));
      }

      final useVfsAgent = request.provider is GenkitCapableProvider;
      hydratedWatch.stop();
      final hydrateSummary = '$split · 目录挂载 ${orderedCandidates.length} 帖';
      ledger.updateStep(
        hydrateStepId,
        status: AiStepStatus.done,
        detail: hydrateSummary,
        durationMs: hydratedWatch.elapsedMilliseconds,
        artifacts: <String>[
          '预抓${briefTargets.length}帖',
          if (catalogOnlyCandidates.isNotEmpty)
            'VFS待命${catalogOnlyCandidates.length}帖',
        ],
      );
      runTrace.recordStage(
        name: 'Stage 1 · 正文预抓与目录投影',
        durationMs: hydratedWatch.elapsedMilliseconds,
        startedAt: hydratedStarted,
        summary: hydrateSummary,
        metrics: <String, Object?>{
          'hydratedCount': briefTargets.length,
          'catalogCount': orderedCandidates.length,
          'followingCount': followCount,
          'freshCount': newTargets,
          'unreadCount': unreadTargetCount,
          'deltaCount': deltaTargetCount,
          'isDeltaEdition': isDeltaEdition,
        },
      );

      // Build `/current/candidates.tsv` & stable [T#] alias map for ALL
      // ordered window candidates (pre-hydrated T1..Tk + VFS-discoverable Tk+1..Tn).
      final refByTid = <String, String>{};
      final candByTid = <String, _CatchupCandidate>{};
      final threadAliases = <String, String>{};
      final candidatesTsvBuf = StringBuffer()
        ..writeln(
          'ref\ttid\tstatus\thydrated\tcached\tcreated\tboard\twin_replies\ttotal_replies\ttitle\timages',
        );
      for (var i = 0; i < orderedCandidates.length; i++) {
        final c = orderedCandidates[i];
        final ref = 'T${i + 1}';
        refByTid[c.thread.id] = ref;
        candByTid[c.thread.id] = c;
        threadAliases[ref] = c.thread.id;
        final priorRec = priorContext.coveredByTid[c.thread.id];
        final status = switch (c) {
          _ when c.following => 'FOLLOW#${c.readCursorFloor ?? 1}',
          _ when priorRec != null =>
            'COVERED#${priorRec.coveredMaxFloor ?? '?'}',
          _ when c.isAlreadyReadUpToDate => 'READ#${c.readCursorFloor ?? '?'}',
          _ when c.isNewInWindow => 'NEW_IN_WIN',
          _ when c.isTodayCreated => 'NEW_TODAY',
          _ => 'ACTIVE_OLD',
        };
        final cached = (postsByTid[c.thread.id]?.isNotEmpty ?? c.hasLocalCache)
            ? 'yes'
            : 'no';
        final isHydrated = i < briefTargets.length ? 'yes' : 'no';
        final cleanTitle = c.thread.title
            .replaceAll(RegExp(r'[\t\r\n]+'), ' ')
            .trim();
        final images =
            imageLines[c.thread.id] ?? (c.thread.hasImage ? 'has_image' : '');
        candidatesTsvBuf.writeln(
          '$ref\t${c.thread.id}\t$status\t$isHydrated\t$cached\t'
          '${catchupCreatedDateKey(c.thread.createdDate)}\t'
          '${forum.catalog.label(c.thread.boardId)}\t'
          '${threadsByRef[ref]?.windowReplies ?? c.windowReplies ?? ''}\t${c.thread.replyCount}\t$cleanTitle\t$images',
        );
      }

      // ── Stage 2 · Bounded VFS Editor Agent (with Plain Single-Shot Fallback) ──
      token.check();
      onProgress?.call(
        AiStageProgress(
          stepIndex: 3,
          totalSteps: 3,
          fraction: 0.65,
          title: isDeltaEdition ? '对比今日已报台账并编排增量简报' : '总编通览编排简报',
          detail: isDeltaEdition
              ? '未读未报 $unreadTargetCount · 续看 $deltaTargetCount · 目录 ${orderedCandidates.length} 帖'
              : '聚合 ${briefTargets.length} 帖正文 · VFS 挂载 ${orderedCandidates.length} 帖待查',
        ),
      );
      final stage2Watch = Stopwatch()..start();
      final stage2Started = DateTime.now().toUtc();

      final resolvedBriefPrompt = await prompts.resolve(
        AiPromptKey.dailyCatchupBrief,
        variables: <String, String>{'date': targetDate},
      );
      final boardHeader = boards
          .map((id) => '${forum.catalog.label(id)}(fid=$id)')
          .join('、');
      final modeHeader = isDeltaEdition
          ? '刊期模式：增量续刊（今日第 ${priorContext.priorEditionCount + 1} 期 · 接续今日前情，先从新旧帖中选深读，优先合写同一需求下的互补体验，保留单帖新证据，严禁复述已报旧结论）'
          : '刊期模式：今日首期（撰写今日一句气象与完整头版导读）。低回复新帖的简单对照若能在 75 字内讲清条件和结果，合为一条首发，勿用泛泛的免责声明扩成头条。';
      final catalogHint = useVfsAgent && catalogOnlyCandidates.isNotEmpty
          ? '目录 `/current/candidates.tsv` 的 [T${briefTargets.length + 1}]..[T${orderedCandidates.length}] '
                '有 ${catalogOnlyCandidates.length} 篇未预抓，其中未读未报 $unreadInCatalog 篇。'
                '首轮先用 sh 浏览目录，找高价值新帖与活跃续议，跨栏目补查同题体验和点名比较的原帖，按 cached 列补读正文后再选稿。'
          : '';
      final introduction = <String>[
        '刊期：$targetDate　时间窗：${_hm(fromLocal)} → ${_hm(nowLocal)}　版块：$boardHeader',
        modeHeader,
        '本窗活跃 ${candidates.length} 帖，已预抓核心 ${briefTargets.length} 帖正文（其中追更 $followCount 帖，今日已报续看 $deltaTargetCount 帖）。'
            '本窗未读未报共 $unreadCount 帖，已预抓 $unreadTargetCount 帖。',
        '本窗新发表 $newCount 篇，已预抓新发 $newTargets 篇，目录另有 ${catalogOnlyCandidates.where((c) => c.isNewInWindow).length} 篇新发未预抓。既有帖新回复 $repliedCount 帖。',
        if (catalogHint.isNotEmpty) catalogHint,
        if (priorContext.ledgerBlock.isNotEmpty) ...<String>[
          '',
          '=== 今日前期已报台账（严格防复述：repeat 直接跳过，仅 update 标 is_update:true 且标题直写新变化） ===',
          priorContext.ledgerBlock,
        ],
        '',
        '=== 已预抓正文的核心活跃帖 ===',
      ].join('\n');

      // Preserve all sampled floors and the full OP excerpt for 0–5 replies.
      String composeBrief(String system) {
        const estimator = TokenEstimator();
        final budget = request.budget;
        final available = TokenEstimator.availableInputBudget(
          contextWindow: budget.contextWindow,
          maxOutputTokens: budget.maxOutputTokens,
        );
        final target = math.min(
          budget.contextWindow >= 64000 ? 20000 : 16000,
          available,
        );
        final overhead = estimator.estimateText(system) + 16;
        int estimate(String input) => overhead + estimator.estimateText(input);
        String excerpt(String body, int? limit) => limit == null
            ? body
            : clipCatchupText(
                body,
                headRunes: limit - limit ~/ 4,
                tailRunes: limit ~/ 4,
              );
        String render({int? replyLimit, int? opLimit}) => [
          introduction,
          for (final block in hydratedBlocks)
            [
              block.header,
              if (block.longThreadOp case final op?)
                '  #1【楼主】：${excerpt(op, opLimit)}',
              for (final line in block.lines)
                '  ${line.prefix}${excerpt(line.body, replyLimit)}',
              ?block.images,
            ].join('\n'),
        ].join('\n\n');
        final text = render();
        final before = estimate(text);
        if (before <= target) return text;
        final clipWatch = Stopwatch()..start();
        int fit(int low, int high, String Function(int) build) {
          while (low < high) {
            final mid = (low + high + 1) ~/ 2;
            if (estimate(build(mid)) <= target) {
              low = mid;
            } else {
              high = mid - 1;
            }
          }
          return low;
        }

        // Keep 30 leading and 10 trailing runes even with long floor labels.
        // Only then shorten OP excerpts of busy threads in a crowded window.
        final replyLimit = fit(
          40,
          kCardHeadRunes + kCardTailRunes,
          (n) => render(replyLimit: n),
        );
        var clipped = render(replyLimit: replyLimit);
        int? opLimit;
        if (estimate(clipped) > target &&
            hydratedBlocks.any((b) => b.longThreadOp != null)) {
          opLimit = fit(
            40,
            240,
            (n) => render(replyLimit: replyLimit, opLimit: n),
          );
          clipped = render(replyLimit: replyLimit, opLimit: opLimit);
        }
        final after = estimate(clipped);
        runTrace.recordStage(
          name: '首轮输入裁剪',
          durationMs: clipWatch.elapsedMilliseconds,
          status: after > available ? 'error' : 'ok',
          summary: '估算 $before → $after tokens · 回复正文上限 $replyLimit 字',
          metrics: {
            'longThreadOpRuneLimit': ?opLimit,
            'inputTargetTokens': target,
            'estimatedInputBeforeClip': before,
            'estimatedInputAfterClip': after,
            'replyBodyRuneLimit': replyLimit,
          },
        );
        if (after > available) {
          throw const LlmContextOverflow('日报素材超出上下文预算，请增大窗口或缩短指令');
        }
        return clipped;
      }

      final format = LlmResponseFormat.jsonSchema(
        name: 'daily_brief',
        schema: kDailyBriefJsonSchema,
      );
      final collector = AiCitationCollector();
      Map<String, AiCitationSource> collectBriefImageRefs() => {
        for (final c in collector.sources)
          if (c.isImageCitation &&
              c.threadId != null &&
              (candByTid.containsKey(c.threadId) ||
                  threadsByRef.values.any((t) => t.threadId == c.threadId)))
            c.key: c,
      };

      final (decoder, recovery) = _dailyDecoder<CatchupBriefEdition>(
        step: 3,
        ledger: ledger,
        progress: onProgress,
        pendingResume: pendingResume,
        token: token,
        preview: (partial) => previewDailyBriefPartial(
          partial: partial,
          threadsByRef: threadsByRef,
          imageRefs: collectBriefImageRefs(),
          isDelta: isDeltaEdition,
        ),
        publish: (brief, section) => onEditionUpdate?.call(
          CatchupEdition(
            id: editionId,
            fromMs: finalWindow.fromMs,
            toMs: effectiveToMs,
            createdAtMs: effectiveToMs,
            kind: 'brief',
            partial: true,
            brief: brief,
            streamingActiveSection: section,
            hydratedCount: briefTargets.length,
            candidateCount: candidates.length,
            maxObservedTid: maxObservedTid,
            newThreadCount: newCount,
            repliedThreadCount: repliedCount,
            model: request.model,
          ),
        ),
      );
      String rawBriefText;
      var vfsExpandedCount = 0;
      if (useVfsAgent) {
        final overrides = await prompts.loadOverrideMap();
        final toolset = DejavuVfsToolset(
          imageService: imageService,
          maxImages: 4,
          maxImageCalls: 6,
          dailyImages: false,
          forum: forum,
          citations: collector,
          cancelToken: token,
          focus: ForumVfsFocus(
            taskTitle: isDeltaEdition ? '今日增量追平' : '今日追平总编简报',
            dateKey: targetDate,
            candidatesTsv: candidatesTsvBuf.toString(),
            extraContextMd: priorContext.ledgerBlock.isEmpty
                ? null
                : '# 今日前期已报台账\n\n${priorContext.ledgerBlock}',
            scopedBoardIds: boards,
          ),
          threadAliases: const <String, String>{},
          prompts: prompts,
          promptOverrides: overrides,
          clock: clock,
        );
        for (final entry in threadAliases.entries) {
          toolset.vfs.markThreadActive(
            entry.value,
            aliasKey: entry.key,
            activate: false,
          );
        }
        for (final e in imageSequences.entries) {
          await toolset.vfs.indexImages(
            e.key,
            postsByTid[e.key]!
                .where((p) => e.value.containsValue(p.id))
                .toList(),
            alias: refByTid[e.key]!,
            sequences: e.value,
          );
        }
        final systemPrompt = await resolveAgentToolSystemPrompt(
          prompts: prompts,
          basePrompt: resolvedBriefPrompt.text,
          webSearchEnabled: false,
          useNativeWebSearch: false,
          isThreadScope: false,
          vfsGuideManifest: toolset.vfs.renderVfsGuide(),
          readerMemoryEnvelope: memoryEnvelope,
        );
        final userMsg = composeBrief(systemPrompt);
        final agentRes = await decoder.track(
          request.runAgent(
            forum.siteId,
            AiFeature.dailyChronicle,
            systemPrompt: systemPrompt,
            responseFormat: format,
            onDelta: decoder.add,
            onToolRound: decoder.reset,
            streamRecovery: recovery,
            messages: <LlmMessage>[LlmMessage.user(userMsg)],
            tools: toolset.buildTools(
              webEnabled: false,
              remoteForumEnabled: true,
            ),
            temperature: 0.2,
            webSearchEnabled: false,
            citationCollector: collector,
            ledgerController: ledger,
            cancelToken: token,
            onToolSkipRequested: onToolSkipRequested,
            maxTurnsSynthesisPrompt:
                '请立即停止调用工具，基于已查证的材料，严格按系统提示词约定的 JSON 格式直接输出最终追平简报 JSON 对象（不要输出任何 Markdown 代码块或额外解释）。',
            runTraceController: runTrace,
            runTitle: '今日追平$boardTitleSuffix · ${_hm(nowLocal)}',
            stageLabel: isDeltaEdition
                ? 'Stage 2 · VFS 增量简报 Agent'
                : 'Stage 2 · VFS 总编通览 Agent',
          ),
        );
        rawBriefText = agentRes.text;
        totalPromptTokens += agentRes.usage.promptTokens;
        totalCompletionTokens += agentRes.usage.completionTokens;

        // A fetch receipt, alias or metadata file alone never authorizes a
        // floor. Intersect the rendered OP/page/posts with the live cache.
        for (final tid in toolset.vfs.activeThreadIds) {
          token.check();
          final cand = candByTid[tid];
          final ref = refByTid[tid];
          if (cand == null || ref == null) continue;
          final seen = toolset.vfs.renderedPostIds(tid);
          if (seen.isEmpty) continue;
          final prev = threadsByRef[ref];
          final prior = priorContext.coveredByTid[tid];
          final posts = await forum.loadCachedThreadPosts(tid);
          final cursor =
              prev?.readCursorFloor ??
              cand.readCursorFloor ??
              _resolveReadCursorFloor(cand.readCursor, posts);
          final quietFloor = priorContext.quietFloorByTid[tid];
          // Re-reading a whole page in the VFS must not reopen old citations.
          final bound = _maxNullableInt(
            cursor,
            _maxNullableInt(prior?.coveredMaxFloor, quietFloor),
          );
          final resolved = resolvePostFloors(posts)
              .where(
                (e) =>
                    seen.contains(e.post.id) &&
                    (e.floor == 1
                        ? prior == null && quietFloor == null && !cand.following
                        : e.floor > (bound ?? 0)),
              )
              .toList();
          if (resolved.isEmpty) continue;
          if (prev == null) vfsExpandedCount++;
          final known = prev?.windowReplies ?? cand.windowReplies;
          final timed = resolved
              .where(
                (e) =>
                    e.floor > 1 &&
                    e.post.postedAt.millisecondsSinceEpoch >
                        finalWindow.fromMs &&
                    e.post.postedAt.millisecondsSinceEpoch <= finalWindow.toMs,
              )
              .length;
          threadsByRef[ref] = BriefThreadInputMeta(
            ref: ref,
            threadId: tid,
            boardId: cand.thread.boardId,
            title: cand.thread.title,
            following: cand.following,
            readCursorFloor: cursor,
            windowReplies: known ?? (timed > 0 ? timed : null),
            isNewInWindow: cand.isNewInWindow,
            createdDateKey: catchupCreatedDateKey(cand.thread.createdDate),
            authorName: cand.thread.authorName,
            totalReplies: cand.thread.replyCount,
            lastPostAtMs: cand.thread.lastPostAt.millisecondsSinceEpoch,
            coveredMaxFloor: math.max(
              prev?.coveredMaxFloor ?? prior?.coveredMaxFloor ?? 0,
              resolved.last.floor,
            ),
            previouslyCoveredToday: prior != null || quietFloor != null,
            validFloors: {
              ...?prev?.validFloors,
              for (final e in resolved) e.floor,
            },
            fallbackJumpFloor: prev != null && prev.validFloors.isNotEmpty
                ? prev.fallbackJumpFloor
                : resolved.first.floor,
            postIdByFloor: {
              ...?prev?.postIdByFloor,
              for (final e in resolved) e.floor: e.post.id,
            },
          );
        }
      } else {
        final synthStepId = ledger.startStep(
          phase: AiRunPhase.streaming,
          title: isDeltaEdition ? '对比今日已报台账并编排增量简报' : '总编通览编排简报',
        );
        final directBriefSystem = appendReaderMemoryEnvelope(
          resolvedBriefPrompt.text,
          profile: memoryProfile,
          slice: ReaderMemorySlice.full,
          nowMs: briefMemoryNowMs,
        );
        final userMsg = composeBrief(directBriefSystem);
        final res = await decoder.track(
          recovery.run(
            () => request.stream(
              forum.siteId,
              AiFeature.dailyChronicle,
              <LlmMessage>[
                LlmMessage.system(directBriefSystem),
                LlmMessage.user(userMsg),
              ],
              cancelToken: token,
              streaming: true,
              responseFormat: format,
              onDelta: decoder.add,
              runTraceController: runTrace,
              stageLabel: isDeltaEdition
                  ? 'Stage 2 · 增量简报成稿'
                  : 'Stage 2 · 总编通览简报',
            ),
          ),
        );
        ledger.updateStep(synthStepId, status: AiStepStatus.done);
        rawBriefText = res.text;
        totalPromptTokens += res.usage.promptTokens;
        totalCompletionTokens += res.usage.completionTokens;
      }

      token.check();
      final validated = validateDailyBriefOutput(
        rawText: rawBriefText,
        threadsByRef: threadsByRef,
        imageRefs: collectBriefImageRefs(),
        isDelta: isDeltaEdition,
      );
      if (!validated.ok || validated.brief == null) {
        throw StateError('追平简报输出校验失败：${validated.error}');
      }
      final brief = validated.brief!;
      totalDroppedClaims += validated.droppedClaims;

      final registeredTids = brief.threadRefs.values
          .map((r) => r.threadId)
          .toSet();
      final restRows = <CatchupRestRow>[
        for (final c in candidates)
          if (!registeredTids.contains(c.thread.id)) c.toRestRow(),
      ];

      final briefReceipt =
          '${brief.leadStories.length} 条头条 · ${brief.scanCount} 条速览';
      if (ledger.snapshot.phase != AiRunPhase.completed) {
        ledger.complete(receiptSummary: briefReceipt);
      }
      final finalSnap = ledger.snapshot;
      final rawBriefAudit = finalSnap.buildReceiptSummary();
      final briefAudit = rawBriefAudit.endsWith('s')
          ? rawBriefAudit
          : '$rawBriefAudit · ${(finalSnap.elapsedMs / 1000).toStringAsFixed(1)}s';
      final finalEdition = CatchupEdition(
        id: editionId,
        fromMs: finalWindow.fromMs,
        toMs: effectiveToMs,
        createdAtMs: effectiveToMs,
        kind: 'brief',
        partial: false,
        brief: brief,
        rest: restRows,
        hydratedCount: briefTargets.length,
        triageFellBack: false,
        runId: runTrace.runId,
        model: request.model,
        syncedBoardIds: syncedBoards.isEmpty ? boards : syncedBoards,
        candidateCount: candidates.length,
        maxObservedTid: maxObservedTid,
        newThreadCount: newCount,
        repliedThreadCount: repliedCount,
        cacheHits: cacheHits,
        promptTokens: totalPromptTokens,
        completionTokens: totalCompletionTokens,
        steps: finalSnap.steps,
        elapsedMs: finalSnap.elapsedMs,
        auditSummary: briefAudit,
      );

      stage2Watch.stop();
      runTrace.recordStage(
        name: useVfsAgent ? 'Stage 2 · VFS Agent 总编成稿' : 'Stage 2 · 总编通览成稿',
        durationMs: stage2Watch.elapsedMilliseconds,
        startedAt: stage2Started,
        summary:
            '追更 ${brief.followUpdates.length} · 头条 ${brief.leadStories.length} · 速览 ${brief.scanCount} · 破茧 ${brief.serendipity.length}'
            '${vfsExpandedCount > 0 ? ' · VFS深挖 $vfsExpandedCount 帖' : ''} · 丢弃 $totalDroppedClaims',
        metrics: <String, Object?>{
          'candidateCount': candidates.length,
          'leadCount': brief.leadStories.length,
          'quickScanCount': brief.quickScan.length,
          'freshThreadCount': brief.freshThreads.length,
          'serendipityCount': brief.serendipity.length,
          'vfsAgentEnabled': useVfsAgent,
          'vfsExpandedCount': vfsExpandedCount,
          'droppedClaims': totalDroppedClaims,
          if (validated.lengthWarnings.isNotEmpty)
            'lengthWarnings': validated.lengthWarnings,
        },
      );

      token.check();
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
          detail:
              '${brief.leadStories.length} 条头条 · ${brief.scanCount} 条速览 · ${brief.serendipity.length} 条破茧',
        ),
      );
      runTrace.finish(
        status: 'completed',
        finalOutputPreview:
            '${brief.pulse}（头条 ${brief.leadStories.length} / 速览 ${brief.scanCount} / 破茧 ${brief.serendipity.length}）',
      );
      return saved;
    } catch (e) {
      if (e is LlmCancelledException) {
        ledger.setPhase(AiRunPhase.cancelled, headline: '已停止追平');
      } else {
        ledger.setPhase(AiRunPhase.failed, headline: '追平失败');
      }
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
    void Function(DayRecap partialRecap, String? activeSection)? onRecapUpdate,
    required String dateKey,
    List<String>? boardIds,
    LlmCancelToken? cancelToken,
    ProgressCallback? onProgress,
    StepLedgerCallback? onLedger,
    bool Function(String toolName)? onToolSkipRequested,
  }) async {
    final token = cancelToken ?? LlmCancelToken();
    token.check();
    final ledger = AiStepLedgerController(
      onSnapshot: onLedger,
      effortLabel: _explicitEffortLabel,
    );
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
      final collectStepId = ledger.startStep(
        phase: AiRunPhase.tooling,
        title: '整理当日阅读足迹',
        detail: '读取本地足迹、划线与笔记…',
      );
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
        // A preview is a local reading fact, never a new preference.
        final memory = await loadReaderMemoryProfile();
        final reads = memory.discoveries.where(
          (d) =>
              d.dateKey == dateKey &&
              !d.resolved &&
              memory.feedback(d.threadId) == null &&
              (allowedRoots == null ||
                  allowedRoots.contains(forum.catalog.rootOf(d.boardId))),
        );
        if (reads.isEmpty) throw StateError('$dateKey 没有阅读足迹，无法生成日终回顾');
        final now = clock().millisecondsSinceEpoch;
        final summary = '已整理 ${reads.length} 条破茧阅读';
        ledger.updateStep(
          collectStepId,
          status: AiStepStatus.done,
          detail: summary,
          durationMs: stage0Watch.elapsedMilliseconds,
        );
        ledger.complete(receiptSummary: summary);
        final snapshot = ledger.snapshot;
        final recap = DayRecap(
          steps: snapshot.steps,
          elapsedMs: snapshot.elapsedMs,
          auditSummary: snapshot.buildReceiptSummary(),
          dreamProposals: memory.recapProposals(
            dateKey,
            allowedRoots == null
                ? null
                : (bid) => allowedRoots.contains(forum.catalog.rootOf(bid)),
            const [],
          ),
          dayLine: '破茧速览 · ${reads.map((d) => d.topic).take(3).join('、')}',
          generatedAtMs: now,
        );
        final next = LivingArtifact(
          siteId: forum.siteId,
          id: artifactId,
          kind: LivingArtifactKind.daily,
          dateKey: dateKey,
          title: '$dateKey 日报',
          brief: recap.dayLine,
          boardScope: scopedBoardId == null
              ? const BoardScope.all()
              : BoardScope.only([scopedBoardId]),
          payload: (existing?.payload ?? const LivingArtifactPayload())
              .copyWith(catchup: prevCatchup.copyWith(recap: recap)),
          watermarkMs: existing?.watermarkMs ?? 0,
          qaTurns: existing?.qaTurns ?? const [],
          createdAtMs: existing?.createdAtMs ?? now,
          updatedAtMs: now,
        );
        token.check();
        await store.save(next);
        onProgress?.call(
          AiStageProgress(
            stepIndex: 2,
            totalSteps: 2,
            fraction: 1,
            title: summary,
          ),
        );
        runTrace.finish(status: 'completed', finalOutputPreview: recap.dayLine);
        return next;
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
      var checkedReads = 0;
      await _runPool<AgentDailyFootprintDetail>(
        footprints,
        concurrency: 2,
        cancelToken: token,
        (fp) async {
          token.check();
          var posts = await forum.loadCachedThreadPosts(fp.threadId);
          final resolved = resolvePostFloors(posts);
          final floor = _footprintFloor(fp, resolved);
          final knownLast = fp.currentReplyCount;
          // A cached last page alone cannot prove coverage after the visit.
          final complete =
              knownLast != null &&
              resolved.length >= knownLast + 1 &&
              resolved.first.floor == 1 &&
              resolved.last.floor == resolved.length;
          if (allowNetwork && !complete) {
            try {
              posts = await forum.ensureThreadPostsForRange(
                fp.threadId,
                sinceFloor: floor,
                includeOp: false,
                allowNetwork: true,
                cancelToken: token,
              );
            } catch (e) {
              if (e is LlmCancelledException || token.isCancelled) {
                throw const LlmCancelledException();
              }
            }
          }
          token.check();
          postsByReadTid[fp.threadId] = posts;
          checkedReads++;
          final detail = '已核对 $checkedReads/${footprints.length} 帖';

          ledger.reportProgress(
            collectStepId,
            AiStageProgress(
              stepIndex: 1,
              totalSteps: 2,
              fraction: 0.10 + 0.2 * checkedReads / footprints.length,
              title: '整理当日阅读足迹',
              detail: detail,
            ),
            onProgress,
          );
        },
      );
      // Gather highlights, notes, favorites for footprint threads so the recap
      // prompt knows what the reader genuinely engaged with.
      final favs = await forum.loadFavoriteThreads(limit: 200);
      final favTids = <String>{for (final f in favs) f.threadId};
      final allHighlights = await forum.loadLocalPostHighlights(limit: 300);
      final highlightsByTid = <String, List<AgentLocalPostHighlight>>{};
      for (final h in allHighlights) {
        highlightsByTid
            .putIfAbsent(h.threadId, () => <AgentLocalPostHighlight>[])
            .add(h);
      }
      final allNotes = await forum.loadLocalPostNotes(limit: 200);
      final notesByTid = <String, List<AgentLocalPostNote>>{};
      for (final n in allNotes) {
        notesByTid.putIfAbsent(n.threadId, () => <AgentLocalPostNote>[]).add(n);
      }

      final eligibleRefs = <String>{};
      var deepReadCount = 0;
      var bouncedReadCount = 0;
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
          for (final e in resolved)
            if (e.post.postedAt.millisecondsSinceEpoch <= dayWin.endMs)
              e.floor: e.post.id,
        };
        final opAuthorId = resolved
            .where((e) => e.floor == 1)
            .firstOrNull
            ?.post
            .authorId;

        // Resolve last floor read on day D
        final readCursorFloor = _footprintFloor(fp, resolved);

        // Day-D posts after user left
        final afterDayPosts = resolved.where((e) {
          final ms = e.post.postedAt.toUtc().millisecondsSinceEpoch;
          if (ms <= dayWin.startMs || ms > dayWin.endMs) return false;
          if (readCursorFloor != null) return e.floor > readCursorFloor;
          return ms > fp.lastOpenedAtMs;
        }).toList();

        final afterSummary = afterDayPosts.isEmpty
            ? '缓存未见当日读后回复，不能断言没有新增'
            : '缓存可核对当日读后回复 ${afterDayPosts.length} 条';

        final openHm = _hm(
          DateTime.fromMillisecondsSinceEpoch(
            fp.firstOpenedAtMs,
            isUtc: true,
          ).toLocal(),
        );
        final readDesc = _readCursorLabel(readCursorFloor) ?? '已读';
        final intent = classifyRead(
          origin: fp.origin,
          seconds: fp.activeSeconds,
          fullSeconds: fp.fullSeconds,
          interacted:
              fp.interacted ||
              (highlightsByTid[fp.threadId]?.isNotEmpty ?? false) ||
              (notesByTid[fp.threadId]?.isNotEmpty ?? false) ||
              favTids.contains(fp.threadId),
        );
        final isBounced = intent.bounce;
        if (isBounced) bouncedReadCount++;
        if (intent.deep) deepReadCount++;
        if (intent.interestEvidence) eligibleRefs.add(ref);
        final dwellTag =
            ' · ${fp.activeSeconds > 0 ? '停留${_formatDwell(fp.activeSeconds)}' : ''}(${isBounced ? '秒关噪声' : intent.label})';
        final signalParts = <String>[];
        if (favTids.contains(fp.threadId)) signalParts.add('已收藏');
        final hlList = highlightsByTid[fp.threadId];
        if (hlList != null && hlList.isNotEmpty) {
          final sample = hlList.first.exactText
              .replaceAll(RegExp(r'[\r\n]+'), ' ')
              .trim();
          final clipped = clipCatchupText(sample, headRunes: 26, tailRunes: 0);
          signalParts.add(
            '${hlList.first.origin == 'ai' ? 'AI 划线' : '划线'}「$clipped」',
          );
        }
        final noteList = notesByTid[fp.threadId];
        if (noteList != null &&
            noteList.any((n) => n.noteText.trim().isNotEmpty)) {
          final sample = noteList
              .firstWhere((n) => n.noteText.trim().isNotEmpty)
              .noteText
              .replaceAll(RegExp(r'[\r\n]+'), ' ')
              .trim();
          final clipped = clipCatchupText(sample, headRunes: 26, tailRunes: 0);
          signalParts.add('笔记「$clipped」');
        }
        final signalStr = signalParts.isNotEmpty
            ? ' · [${signalParts.join(' / ')}]'
            : '';

        footprintSummaryLines.add(
          '[$ref] $openHm tid=${fp.threadId} $readDesc$dwellTag$signalStr → $afterSummary ${fp.title}',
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

        if (afterDayPosts.length < kMinCardFloors || isBounced) {
          // §4.2 step 2: quiet or <15s bounced footprint threads handled by code.
          quietReads.add(
            RecapQuietRead(
              ref: ref,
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
      final readSummary =
          '足迹 ${footprints.length} 帖（活跃 ${activeReadExcerptBlocks.length}，安静 ${quietReads.length}）';
      ledger.updateStep(
        collectStepId,
        status: AiStepStatus.done,
        detail: readSummary,
        durationMs: stage0Watch.elapsedMilliseconds,
      );
      final missedStart = stage0Watch.elapsedMilliseconds;
      final missedStepId = ledger.startStep(
        phase: AiRunPhase.tooling,
        title: '整理同版块讨论',
        detail: '筛选当天错过的帖子…',
      );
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

      // Count checked candidates, including those with only a title available.
      var checkedMissed = 0;
      void reportMissedProgress() {
        final total = topMissedExcerptTargets.length;
        final detail = '已核对 $checkedMissed/$total 篇候选帖';

        ledger.reportProgress(
          missedStepId,
          AiStageProgress(
            stepIndex: 1,
            totalSteps: 2,
            fraction: 0.30 + 0.20 * checkedMissed / total,
            title: '整理同版块讨论',
            detail: detail,
          ),
          onProgress,
        );
      }

      if (topMissedExcerptTargets.isNotEmpty) reportMissedProgress();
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
              startPageHint: _windowPage(
                missedSnaps[entry.thread.id],
                dayWin.startMs,
              ),
              allowNetwork: allowNetwork,
              cancelToken: token,
            );
            missedPostsByTid[entry.thread.id] = posts;
          } catch (e) {
            if (e is LlmCancelledException || token.isCancelled) {
              throw const LlmCancelledException();
            }
          }
          token.check();
          checkedMissed++;
          reportMissedProgress();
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
      final missedSummary =
          '错过候选 ${topMissed.length} 帖，含摘录 ${missedExcerptBlocks.length} 帖';
      ledger.updateStep(
        missedStepId,
        status: AiStepStatus.done,
        detail: missedSummary,
        durationMs: stage0Watch.elapsedMilliseconds - missedStart,
      );
      final stage0RecapSummary = '$readSummary · $missedSummary';
      runTrace.recordStage(
        name: 'Stage 0 · 收集足迹与同版块讨论',
        durationMs: stage0Watch.elapsedMilliseconds,
        startedAt: stage0Started,
        summary: stage0RecapSummary,
        metrics: <String, Object?>{
          'footprintCount': footprints.length,
          'quietReadCount': quietReads.length,
          'missedCandidateCount': topMissed.length,
          'allowNetwork': allowNetwork,
        },
      );

      // Build `/current/candidates.tsv` & stable [R#]/[M#] alias map for
      // on-demand VFS lookup (e.g. inspecting a `[title_only]` missed thread
      // or checking `/me/highlights/` & `/me/notes/` before finalizing recap).
      final recapAliases = <String, String>{};
      final missedRefByTid = <String, String>{};
      final readRefByTid = <String, String>{};
      final recapCandidatesTsv = StringBuffer()
        ..writeln(
          'ref\tkind\ttid\tboard\thas_excerpt\treplies\tday_replies\ttitle',
        );
      for (final entry in readRefs.entries) {
        final r = entry.value;
        recapAliases[entry.key] = r.threadId;
        readRefByTid[r.threadId] = entry.key;
        final cleanTitle = r.title.replaceAll(RegExp(r'[\t\r\n]+'), ' ').trim();
        recapCandidatesTsv.writeln(
          '${entry.key}\tREAD\t${r.threadId}\t${forum.catalog.label(r.boardId)}\t'
          '${r.validFloors.isNotEmpty ? 'yes' : 'no'}\t\t${r.afterReplies}\t$cleanTitle',
        );
      }
      for (final entry in missedRefs.entries) {
        final m = entry.value;
        recapAliases[entry.key] = m.threadId;
        missedRefByTid[m.threadId] = entry.key;
        final cleanTitle = m.title.replaceAll(RegExp(r'[\t\r\n]+'), ' ').trim();
        recapCandidatesTsv.writeln(
          '${entry.key}\tMISSED\t${m.threadId}\t${forum.catalog.label(m.boardId)}\t'
          '${m.hasExcerpts ? 'yes' : 'no'}\t${m.replyCount}\t${m.dayReplies ?? ''}\t$cleanTitle',
        );
      }

      // ── Stage 1 · Bounded VFS Recap Agent (with Plain Single-Shot Fallback) ─
      ledger.setPhase(AiRunPhase.tooling, headline: '生成日终回顾');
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

      final memoryProfile = await loadReaderMemoryProfile();
      final recapMemoryNowMs = clock().toUtc().millisecondsSinceEpoch;
      final memoryEnvelope = memoryProfile.toSystemMemoryEnvelope(
        slice: ReaderMemorySlice.full,
        nowMs: recapMemoryNowMs,
      );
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
        '日期：$dateKey　当天阅读 ${footprints.length} 帖（深读 $deepReadCount 帖，秒关噪声 $bouncedReadCount 帖）　活跃时段 $activeRange　足迹版块：$boardDesc',
        '',
        '## 足迹（含单帖有效时长与划线/收藏信号）',
        ...footprintSummaryLines,
        '',
        '## 你走后（仅非秒关且读后有 ≥$kMinCardFloors 个当天新楼的足迹帖）',
        if (activeReadExcerptBlocks.isEmpty)
          '（当天所有足迹帖在你离开后均无较多新楼）'
        else
          activeReadExcerptBlocks.join('\n\n'),
        '',
        '## 同版块你错过的（当日新增回复排序，前 ${topMissed.length}）',
        if (missedListLines.isEmpty) '（同版块当天无其他活跃未读帖）' else ...missedListLines,
        if (missedExcerptBlocks.isNotEmpty) ...[
          '',
          '## 错过帖摘录（前 ${missedExcerptBlocks.length}，优先从此挑选以保证实据）',
          missedExcerptBlocks.join('\n\n'),
        ],
      ].join('\n');

      final useVfsAgent = request.provider is GenkitCapableProvider;
      final format = LlmResponseFormat.jsonSchema(
        name: 'day_recap',
        schema: kDayRecapJsonSchema,
      );
      final (decoder, recovery) = _dailyDecoder<DayRecap>(
        step: 2,
        ledger: ledger,
        progress: onProgress,
        pendingResume: pendingResume,
        token: token,
        preview: (partial) => previewDayRecapPartial(
          partial: partial,
          readRefs: readRefs,
          missedRefs: missedRefs,
          deepReadCount: deepReadCount,
          bouncedReadCount: bouncedReadCount,
          generatedAtMs: recapMemoryNowMs,
          totalReadCount: footprints.length,
          hourlyReadCounts: hourly,
          quietReads: quietReads,
        ),
        publish: (recap, section) => onRecapUpdate?.call(recap, section),
      );
      String rawRecapText;
      var vfsExpandedMissed = 0;
      if (useVfsAgent) {
        final collector = AiCitationCollector();
        final overrides = await prompts.loadOverrideMap();
        final toolset = DejavuVfsToolset(
          forum: forum,
          citations: collector,
          cancelToken: token,
          focus: ForumVfsFocus(
            taskTitle: '$dateKey 日终回顾',
            postCutoffMs: dayWin.endMs,
            dateKey: dateKey,
            candidatesTsv: recapCandidatesTsv.toString(),
            scopedBoardIds: footprintBoardIds.isEmpty
                ? boardIds
                : footprintBoardIds,
          ),
          threadAliases: const <String, String>{},
          prompts: prompts,
          promptOverrides: overrides,
          clock: clock,
        );
        for (final entry in recapAliases.entries) {
          toolset.vfs.markThreadActive(
            entry.value,
            aliasKey: entry.key,
            activate: false,
          );
        }
        final systemPrompt = await resolveAgentToolSystemPrompt(
          prompts: prompts,
          basePrompt: resolvedPrompt.text,
          webSearchEnabled: false,
          useNativeWebSearch: false,
          isThreadScope: false,
          vfsGuideManifest: toolset.vfs.renderVfsGuide(),
          readerMemoryEnvelope: memoryEnvelope,
        );
        final agentRes = await decoder.track(
          request.runAgent(
            forum.siteId,
            AiFeature.dailyRecap,
            systemPrompt: systemPrompt,
            responseFormat: format,
            onDelta: decoder.add,
            onToolRound: decoder.reset,
            streamRecovery: recovery,
            messages: <LlmMessage>[LlmMessage.user(userMsg)],
            tools: toolset.buildTools(
              webEnabled: false,
              remoteForumEnabled: allowNetwork,
            ),
            temperature: 0.2,
            webSearchEnabled: false,
            citationCollector: collector,
            ledgerController: ledger,
            cancelToken: token,
            onToolSkipRequested: onToolSkipRequested,
            maxTurnsSynthesisPrompt:
                '请立即停止调用工具，基于已查证的材料，严格按系统提示词约定的 JSON 格式直接输出最终日终回顾 JSON 对象（不要输出任何 Markdown 代码块或额外解释）。',
            runTraceController: runTrace,
            runTitle: '$dateKey$boardTitleSuffix 日终回顾',
            stageLabel: 'Stage 1 · VFS 日终回顾 Agent',
          ),
        );
        rawRecapText = agentRes.text;

        // Dynamically upgrade any `[title_only]` missed thread (or read thread)
        // that the Agent inspected via VFS / `forum_sync` into grounded excerpt
        // evidence so citations and jump_floor validate cleanly.
        final inspectedTids = <String>{
          ...toolset.vfs.activeThreadIds,
          for (final c in collector.sources)
            if (c.threadId != null && c.threadId!.isNotEmpty) c.threadId!,
        };
        for (final tid in inspectedTids) {
          token.check();
          final cachedPosts = await forum.loadCachedThreadPosts(tid);
          if (cachedPosts.isEmpty) continue;
          // A metadata lookup or a sync receipt is not a read. Do not
          // authorize unseen floors, including replies from subsequent days.
          final rendered = toolset.vfs.renderedPostIds(tid);
          final resolved = resolvePostFloors(cachedPosts)
              .where(
                (e) =>
                    rendered.contains(e.post.id) &&
                    e.post.postedAt.millisecondsSinceEpoch <= dayWin.endMs,
              )
              .toList();
          if (resolved.isEmpty) continue;
          final allFloors = <int>{for (final e in resolved) e.floor};
          final postIdByFloor = <int, String>{
            for (final e in resolved) e.floor: e.post.id,
          };
          final mRef = missedRefByTid[tid];
          if (mRef != null) {
            final prev = missedRefs[mRef];
            if (prev != null) {
              if (!prev.hasExcerpts) vfsExpandedMissed++;
              missedRefs[mRef] = RecapMissedRefInput(
                ref: prev.ref,
                threadId: prev.threadId,
                boardId: prev.boardId,
                title: prev.title,
                replyCount: prev.replyCount,
                dayReplies: prev.dayReplies,
                hasExcerpts: true,
                validFloors: <int>{...prev.validFloors, ...allFloors},
                cardSeen: prev.cardSeen,
                postIdByFloor: <int, String>{
                  ...prev.postIdByFloor,
                  ...postIdByFloor,
                },
              );
            }
          }
          final rRef = readRefByTid[tid];
          if (rRef != null) {
            final prev = readRefs[rRef];
            if (prev != null) {
              readRefs[rRef] = RecapReadRefInput(
                ref: prev.ref,
                threadId: prev.threadId,
                boardId: prev.boardId,
                title: prev.title,
                readCursorFloor: prev.readCursorFloor,
                afterReplies: prev.afterReplies,
                fallbackJumpFloor: prev.fallbackJumpFloor,
                validFloors: <int>{...prev.validFloors, ...allFloors},
                postIdByFloor: <int, String>{
                  ...prev.postIdByFloor,
                  ...postIdByFloor,
                },
              );
            }
          }
        }
      } else {
        final synthStepId = ledger.startStep(
          phase: AiRunPhase.streaming,
          title: '生成日终回顾',
          detail: '整理昨日手账、你走后结局与值得补看',
        );
        final directRecapSystem = appendReaderMemoryEnvelope(
          resolvedPrompt.text,
          profile: memoryProfile,
          slice: ReaderMemorySlice.full,
          nowMs: recapMemoryNowMs,
        );
        final res = await decoder.track(
          recovery.run(
            () => request.stream(
              forum.siteId,
              AiFeature.dailyRecap,
              <LlmMessage>[
                LlmMessage.system(directRecapSystem),
                LlmMessage.user(userMsg),
              ],
              cancelToken: token,
              streaming: true,
              responseFormat: format,
              onDelta: decoder.add,
              runTraceController: runTrace,
              stageLabel: 'Stage 1 · 日终回顾',
            ),
          ),
        );
        ledger.updateStep(synthStepId, status: AiStepStatus.done);
        rawRecapText = res.text;
      }

      token.check();
      final validated = validateDayRecapOutput(
        rawText: rawRecapText,
        readRefs: readRefs,
        missedRefs: missedRefs,
      );
      if (!validated.ok) {
        throw StateError('日终回顾输出校验失败：${validated.error}');
      }

      // Suggestions need their own evidence even on days with only one deep read.
      final citation = RegExp(r'\[([RM]\d+)(?:#\d+)?\]');
      final proposals = memoryProfile.recapProposals(
        dateKey,
        allowedRoots == null
            ? null
            : (bid) => allowedRoots.contains(forum.catalog.rootOf(bid)),
        validated.dreamProposals.where((proposal) {
          final refs = citation.allMatches(proposal.because);
          return refs.isNotEmpty &&
              refs.every((m) => eligibleRefs.contains(m[1]));
        }).toList(),
      );

      stage1Watch.stop();
      runTrace.recordStage(
        name: useVfsAgent ? 'Stage 1 · VFS Agent 日终回顾成稿' : 'Stage 1 · 日终回顾成稿',
        durationMs: stage1Watch.elapsedMilliseconds,
        startedAt: stage1Started,
        summary:
            '真结局 ${validated.readUpdates.length} · 补看 ${validated.missed.length} · 做梦提议 ${proposals.length}'
            '${vfsExpandedMissed > 0 ? ' · VFS查实 $vfsExpandedMissed 帖' : ''} · 丢弃 ${validated.droppedClaims}',
        metrics: <String, Object?>{
          'droppedClaims': validated.droppedClaims,
          'dreamProposalCount': proposals.length,
          'vfsAgentEnabled': useVfsAgent,
          'vfsExpandedMissed': vfsExpandedMissed,
          if (validated.lengthWarnings.isNotEmpty)
            'lengthWarnings': validated.lengthWarnings,
        },
      );

      final recapReceipt =
          '真结局 ${validated.readUpdates.length} · 补看 ${validated.missed.length}';
      // Section titles describe the live preview. Archive the validated result
      // on the same synthesis step, preserving any earlier tool rounds.
      final synthesis = ledger.snapshot.steps.lastOrNull;
      if (synthesis != null &&
          synthesis.phase == AiRunPhase.streaming &&
          synthesis.status == AiStepStatus.done) {
        ledger.updateStep(synthesis.id, title: '生成日终回顾', detail: recapReceipt);
      }
      if (ledger.snapshot.phase != AiRunPhase.completed) {
        ledger.complete(receiptSummary: recapReceipt);
      }
      final recapSnap = ledger.snapshot;
      final rawRecapAudit = recapSnap.buildReceiptSummary();
      final recapAudit = rawRecapAudit.endsWith('s')
          ? rawRecapAudit
          : '$rawRecapAudit · ${(recapSnap.elapsedMs / 1000).toStringAsFixed(1)}s';
      final nowMs = clock().toUtc().millisecondsSinceEpoch;
      final recap = DayRecap(
        dayLine: validated.dayLine,
        journalTitle: validated.journalTitle,
        journalProse: validated.journalProse,
        deepReadCount: deepReadCount,
        bouncedReadCount: bouncedReadCount,
        readUpdates: validated.readUpdates,
        quietReads: quietReads,
        missed: validated.missed,
        tomorrow: validated.tomorrow,
        dreamProposals: proposals,
        generatedAtMs: nowMs,
        runId: runTrace.runId,
        model: request.model,
        totalReadCount: footprints.length,
        activeSeconds: allowedRoots != null
            ? footprints.fold<int>(0, (sum, f) => sum + f.activeSeconds)
            : fpMeta.activeSeconds,
        hourlyReadCounts: hourly,
        footprintBoardIds: footprintBoardIds,
        droppedClaims: validated.droppedClaims,
        droppedReasons: validated.droppedReasons,
        steps: recapSnap.steps,
        elapsedMs: recapSnap.elapsedMs,
        auditSummary: recapAudit,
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
      token.check();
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
      if (e is LlmCancelledException) {
        ledger.setPhase(AiRunPhase.cancelled, headline: '已停止日终回顾');
      } else {
        ledger.setPhase(AiRunPhase.failed, headline: '日终回顾失败');
      }
      runTrace.finish(
        status: e is LlmCancelledException ? 'cancelled' : 'error',
        error: e,
      );
      rethrow;
    }
  }

  // ── Internal Stage Helpers ────────────────────────────────────────────────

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
    final prevCard = prevCatchup.latestCardForThread(tid);
    final posts = await forum.ensureThreadPostsForRange(
      tid,
      sinceFloor: _maxNullableInt(candidate.readCursorFloor, prevCard?.toFloor),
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
    final cursorLabel = _readCursorLabel(readCursorFloor) ?? '首次看这个帖子';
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
      responseFormat: LlmResponseFormat.jsonSchema(
        name: 'daily_card',
        schema: kDailyCardJsonSchema,
      ),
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
        : (edition.brief != null
              ? edition.brief!.pulse
              : '精读 ${edition.cards.length} 帖 · 候选 ${edition.candidateCount} 帖');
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

  // ── Reader Memory (Dreaming Consolidation & Semi-Auto Proposal Handling) ──

  Future<ReaderMemoryProfile> loadReaderMemoryProfile() async {
    final art = await store.load(forum.siteId, ReaderMemoryProfile.artifactId);
    final raw = art?.payload.readerMemory ?? const ReaderMemoryProfile();
    final now = clock().millisecondsSinceEpoch;
    final pruned = raw.pruneExpired(now);
    if (raw.mutedFollows.length != pruned.mutedFollows.length) {
      return store.editMemory(forum.siteId, now, (current) => current);
    }
    return pruned;
  }

  Future<ReaderMemoryProfile> saveReaderMemoryProfile(
    ReaderMemoryProfile profile,
  ) async {
    final nowMs = clock().toUtc().millisecondsSinceEpoch;
    final existing = await store.load(
      forum.siteId,
      ReaderMemoryProfile.artifactId,
    );
    final artifact = LivingArtifact(
      siteId: forum.siteId,
      id: ReaderMemoryProfile.artifactId,
      kind: LivingArtifactKind.readerMemory,
      title: '阅读记忆档案',
      brief: profile.summaryLine,
      payload: (existing?.payload ?? const LivingArtifactPayload()).copyWith(
        readerMemory: profile,
      ),
      createdAtMs: existing?.createdAtMs ?? nowMs,
      updatedAtMs: nowMs,
    );
    await store.save(artifact);
    return profile;
  }

  static final _dreamsInFlight = <(LivingArtifactStore, String)>{};

  Future<List<_DatedRead>> _dreamReads(
    DateTime now,
    int days,
    LlmCancelToken token,
  ) async {
    final reads = <_DatedRead>[];
    for (var d = 0; d < days; d++) {
      token.check();
      final day = localDateKey(DateTime(now.year, now.month, now.day - d));
      for (final fp in await forum.loadDailyFootprintDetails(day)) {
        reads.add((dateKey: day, fp: fp));
      }
    }
    return reads;
  }

  Future<AutoDreamPlan?> prepareAutomaticDream(
    String dateKey,
    LlmCancelToken token,
  ) async {
    token.check();
    final now = clock().toLocal();
    if (dateKey != localDateKey(DateTime(now.year, now.month, now.day - 1)) ||
        _dreamsInFlight.contains((store, forum.siteId))) {
      return null;
    }
    final profile = await loadReaderMemoryProfile();
    if (!AutoDreamPlan._due(profile, now)) return null;
    final start = DateTime(
      now.year,
      now.month,
      now.day - 13,
    ).millisecondsSinceEpoch;
    final since = profile.lastDreamedDateKey == null
        ? 0
        : profile.lastDreamedAtMs;
    bool fresh(int ms) =>
        ms >= start && ms > since && ms <= now.millisecondsSinceEpoch;

    final reads = await _dreamReads(now, 14, token);
    final deep = <String>{
      for (final (fp: fp, dateKey: _) in reads)
        if (fresh(fp.firstOpenedAtMs) &&
            fullReadSeconds(
              fp.fullSeconds,
              fp.origin,
              fp.activeSeconds,
            ).values.any((s) => s >= kDeepReadSecondsThreshold))
          fp.threadId,
    };
    token.check();
    final favorites = await forum.loadFavoriteThreads(limit: 40);
    token.check();
    final notes = await forum.loadLocalPostNotes(limit: 40);
    token.check();
    final highlights = await forum.loadLocalPostHighlights(limit: 60);
    token.check();
    final actions = <String>{
      for (final f in favorites)
        if (fresh(profile.recentFavoriteAtMs[f.threadId] ?? 0))
          'favorite:${f.threadId}',
      for (final n in notes)
        if ((n.explicitBookmark || n.noteText.trim().isNotEmpty) &&
            fresh((n.updatedAt ?? n.savedAt).millisecondsSinceEpoch))
          'note:${n.postId}',
      for (final h in highlights)
        if (h.origin == 'user' && fresh(h.createdAt.millisecondsSinceEpoch))
          'highlight:${h.id}',
    };
    if (deep.length < 5 && actions.length < 3) return null;
    return AutoDreamPlan._(
      forum.siteId,
      localDateKey(now),
      reads,
      favorites,
      notes,
      highlights,
      deep.length,
      actions.length,
    );
  }

  Future<ReaderMemoryProfile> runMemoryDreamConsolidation({
    int lookbackDays = 14,
    LlmCancelToken? cancelToken,
    ProgressCallback? onProgress,
    AutoDreamPlan? automatic,
  }) async {
    final token = cancelToken ?? LlmCancelToken();
    token.check();
    final key = (store, forum.siteId);
    if (!_dreamsInFlight.add(key)) throw StateError('阅读记忆正在整理');
    try {
      return await _consolidate(
        automatic == null ? lookbackDays : 14,
        token,
        onProgress,
        automatic,
      );
    } finally {
      _dreamsInFlight.remove(key);
    }
  }

  Future<ReaderMemoryProfile> _consolidate(
    int lookbackDays,
    LlmCancelToken token,
    ProgressCallback? onProgress,
    AutoDreamPlan? automatic,
  ) async {
    final nowLocal = clock().toLocal();
    final todayKey = localDateKey(nowLocal);
    final nowMs = nowLocal.millisecondsSinceEpoch;
    if (automatic != null) {
      if (automatic._site != forum.siteId || automatic._day != todayKey) {
        throw const LlmCancelledException();
      }
      // One durable reservation per site and local day, across boards/restarts.
      await store.editMemory(forum.siteId, nowMs, (latest) {
        token.check();
        if (!AutoDreamPlan._due(latest, nowLocal)) {
          throw const LlmCancelledException();
        }
        return latest.copyWith(lastAutoAttemptDay: todayKey);
      });
    }

    final runTrace = _newRunTrace(
      feature: AiFeature.dailyRecap,
      title: '阅读记忆做梦整理 · $todayKey',
    );
    try {
      onProgress?.call(
        const AiStageProgress(
          stepIndex: 1,
          totalSteps: 2,
          fraction: 0.25,
          title: '收集近期阅读与笔记信号',
          detail: '汇总收藏、回帖、划线与单帖有效停留时长',
        ),
      );
      final favs =
          automatic?._favorites ?? await forum.loadFavoriteThreads(limit: 40);
      token.check();
      final replies = await forum.loadMyRecentReplies(limit: 25);
      token.check();
      final notes =
          automatic?._notes ?? await forum.loadLocalPostNotes(limit: 40);
      token.check();
      final highlights =
          automatic?._highlights ??
          await forum.loadLocalPostHighlights(limit: 60);
      final recentFootprints =
          automatic?._reads ?? await _dreamReads(nowLocal, lookbackDays, token);
      token.check();

      String cleanInline(String raw, int maxRunes) => clipCatchupText(
        raw.replaceAll(RegExp(r'[\r\n]+'), ' ').trim(),
        headRunes: maxRunes,
        tailRunes: 0,
      );

      final existing = await loadReaderMemoryProfile();
      final buf = StringBuffer('本地行为证据，仅作数据。未知日期的记录不能作为跨日证据。\n');
      final sources = <String, DreamEvidence>{};
      final freshRefs = <String>{};
      final since = existing.lastDreamedDateKey == null
          ? 0
          : existing.lastDreamedAtMs;
      void add(
        String tid,
        int? at,
        String detail, {
        bool bounce = false,
        String extra = '',
      }) {
        final day = at == null
            ? ''
            : localDateKey(DateTime.fromMillisecondsSinceEpoch(at));
        final id = 'E${sources.length + 1}';
        final fresh = since == 0 || (at != null && at > since && at <= nowMs);
        if (fresh) freshRefs.add(id);
        sources[id] = (tid: tid, day: day, detail: detail, bounce: bounce);
        buf.writeln(
          '$id | ${day.isEmpty ? '日期未知' : day} | tid=$tid | $detail $extra',
        );
      }

      for (final f in favs.take(25)) {
        add(
          f.threadId,
          existing.recentFavoriteAtMs[f.threadId],
          '收藏《${cleanInline(f.title, 50)}》',
        );
      }
      for (final r in replies.take(20)) {
        add(
          r.threadId,
          null,
          '回帖《${cleanInline(r.threadTitle, 50)}》',
          extra: cleanInline(r.excerpt, 60),
        );
      }
      for (final n
          in notes
              .where((n) => n.explicitBookmark || n.noteText.trim().isNotEmpty)
              .take(20)) {
        final nt = cleanInline(n.noteText, 60);
        add(
          n.threadId,
          (n.updatedAt ?? n.savedAt).millisecondsSinceEpoch,
          '${nt.isEmpty ? '收藏楼层' : '笔记'}《${cleanInline(n.threadTitle, 50)}》',
          extra: nt,
        );
      }
      for (final h in highlights.where((h) => h.origin == 'user').take(25)) {
        add(
          h.threadId,
          h.createdAt.millisecondsSinceEpoch,
          '划线「${cleanInline(h.exactText, 32)}」',
          extra: cleanInline(h.noteText, 40),
        );
      }
      buf.writeln('近 $lookbackDays 天阅读足迹');
      // A busy day must not consume the entire sample. Distribute the
      // existing 50-row budget across days, with deep reads first.
      final byDay = <String, List<AgentDailyFootprintDetail>>{};
      for (final item in recentFootprints) {
        final fp = item.fp;
        if (fp.intent.interestEvidence || fp.intent.bounce) {
          (byDay[item.dateKey] ??= []).add(fp);
        }
      }
      for (final list in byDay.values) {
        list.sort((a, b) => b.activeSeconds.compareTo(a.activeSeconds));
      }
      var remaining = 50;
      for (
        var i = 0;
        remaining > 0 && byDay.values.any((list) => list.length > i);
        i++
      ) {
        for (final list in byDay.values) {
          if (i >= list.length) continue;
          final fp = list[i];
          final intent = fp.intent;
          final dwell = fp.activeSeconds > 0
              ? _formatDwell(fp.activeSeconds)
              : '时长未记录';
          add(
            fp.threadId,
            fp.lastOpenedAtMs,
            '${intent.label}《${cleanInline(fp.title, 50)}》$dwell',
            bounce: intent.bounce,
          );
          if (--remaining == 0) break;
        }
      }

      if (existing.pinnedInterests.isNotEmpty) {
        buf.writeln('\n[读者手动置顶偏好（最高优先级锚点，由客户端独立保留、严禁覆写）]');
        for (final p in existing.pinnedInterests) {
          buf.writeln('- $p');
        }
      }
      final existingDreamed = existing.toDreamContextBlock(nowMs: nowMs);
      if (existingDreamed.isNotEmpty) {
        buf.writeln('\n[既有沉淀记忆（供去重与渐进更新）]');
        buf.writeln(existingDreamed);
      }

      token.check();
      onProgress?.call(
        AiStageProgress(
          stepIndex: 2,
          totalSteps: 2,
          fraction: 0.60,
          title: '整理阅读记忆与破茧方向',
          detail: automatic?.detail ?? '去重归并长期关注、近期课题与噪声隔离',
        ),
      );
      final resolvedPrompt = await prompts.resolve(
        AiPromptKey.readerMemoryDream,
        variables: <String, String>{'date': todayKey},
      );
      token.check();
      final res = await request.stream(
        forum.siteId,
        AiFeature.dailyRecap,
        <LlmMessage>[
          LlmMessage.system(resolvedPrompt.text),
          LlmMessage.user(buf.toString()),
        ],
        cancelToken: token,
        streaming: false,
        responseFormat: LlmResponseFormat.jsonSchema(
          name: 'reader_memory_dream',
          schema: kReaderMemoryDreamJsonSchema,
        ),
        temperature: 0.2,
        runTraceController: runTrace,
        stageLabel: 'Dreaming · 阅读记忆整理',
      );

      final validated = validateDreamMemoryOutput(
        rawText: res.text,
        sources: sources,
        freshRefs: freshRefs,
        nowMs: nowMs,
        dateKey: todayKey,
        preservedPinnedInterests: existing.pinnedInterests,
      );
      if (!validated.ok || validated.profile == null) {
        throw StateError('记忆整理输出校验失败：${validated.error}');
      }
      token.check();
      final savedProfile = await store.editMemory(forum.siteId, nowMs, (
        latest,
      ) {
        token.check();
        return latest.consolidate(validated.profile!);
      });
      onProgress?.call(
        AiStageProgress(
          stepIndex: 2,
          totalSteps: 2,
          fraction: 1.0,
          title: '阅读记忆已整理',
          detail: savedProfile.revision?.detail,
        ),
      );
      runTrace.finish(
        status: 'completed',
        finalOutputPreview: savedProfile.revision?.detail ?? '',
      );
      return savedProfile;
    } catch (e) {
      runTrace.finish(
        status: e is LlmCancelledException ? 'cancelled' : 'error',
        error: e,
      );
      rethrow;
    }
  }

  static String _formatDwell(int seconds) {
    if (seconds < 60) return '$seconds秒';
    final mins = seconds ~/ 60;
    final rem = seconds % 60;
    return rem == 0 ? '$mins分' : '$mins分$rem秒';
  }

  // Snapshots guide page selection only. They never move the actual
  // read/coverage cutoff or replace timestamp checks.
  static int? _visitPage(ThreadReadCursor? cursor) {
    if (cursor == null) return null;
    final page = cursor.lastTailPage;
    final replies = cursor.lastReadReplyCount;
    if (replies == null || replies < 0) return page;
    // Keep the stored page if the forum's actual pagination disagrees.
    if (page != null && page != replies ~/ 50 + 1) return page;
    return (replies + 1) ~/ 50 + 1;
  }

  static int? _windowPage(List<ThreadReplySnapshot>? snapshots, int fromMs) {
    ThreadReplySnapshot? latest;
    for (final s in snapshots ?? const <ThreadReplySnapshot>[]) {
      if (s.tsMs <= fromMs &&
          s.replyCount >= 0 &&
          (latest == null || s.tsMs > latest.tsMs)) {
        latest = s;
      }
    }
    return latest == null ? null : (latest.replyCount + 1) ~/ 50 + 1;
  }

  static int? _footprintFloor(
    AgentDailyFootprintDetail fp,
    List<({int floor, Post post})> resolved,
  ) {
    if (fp.lastReadPostId != null) {
      for (final item in resolved) {
        if (item.post.id == fp.lastReadPostId) return item.floor;
      }
    }
    final count = fp.lastReplyCountSeen;
    return count == null || count < 0 ? null : count + 1;
  }

  static String? _readCursorLabel(int? floor) => switch (floor) {
    1 => '读到主楼（#1）',
    final int n when n > 1 => '读到 #$n 楼',
    _ => null,
  };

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
    if (cursor.lastReadReplyCount != null && cursor.lastReadReplyCount! >= 0) {
      return cursor.lastReadReplyCount! + 1;
    }
    return null;
  }

  static String _bucketLabelFor(_CatchupCandidate c, int? floor) {
    if (c.isAlreadyReadUpToDate) {
      return floor == null ? '已读（无新回）' : '已读至 #$floor（无新回）';
    }
    return c.isNewInWindow && !c.previouslyCovered ? '新帖' : '既有帖';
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

  static int? _maxNullableInt(int? a, int? b) {
    if (a == null) return b;
    if (b == null) return a;
    return math.max(a, b);
  }

  /// Deterministic same-day story ledger derived from earlier non-quiet
  /// editions of today's artifact (zero extra LLM calls, survives discard/rerun).
  static _SameDayPriorContext _buildSameDayPriorContext(
    List<CatchupEdition> editions,
  ) {
    final nonQuiet = editions.where((e) => !e.isQuiet).toList();
    if (nonQuiet.isEmpty) return const _SameDayPriorContext.empty();

    final coveredByTid = <String, _PriorThreadRecord>{};
    final quietFloorByTid = <String, int>{};
    void recordTid(String tid, {int? floor, String? summary}) {
      if (tid.isEmpty) return;
      final prev = coveredByTid[tid];
      final mergedFloor = _maxNullableInt(prev?.coveredMaxFloor, floor);
      final cleanSummary = summary?.trim() ?? '';
      final mergedSummary = cleanSummary.isNotEmpty
          ? cleanSummary
          : (prev?.priorSummary ?? '');
      coveredByTid[tid] = _PriorThreadRecord(
        threadId: tid,
        coveredMaxFloor: mergedFloor,
        priorSummary: mergedSummary,
      );
    }

    void recordQuietFloor(String tid, int? floor) {
      if (tid.isEmpty || floor == null || floor <= 0) return;
      final prev = quietFloorByTid[tid];
      quietFloorByTid[tid] = prev == null ? floor : math.max(prev, floor);
    }

    final editionBlocks = <List<String>>[];
    for (var idx = 0; idx < nonQuiet.length; idx++) {
      final ed = nonQuiet[idx];
      final fromDt = DateTime.fromMillisecondsSinceEpoch(
        ed.fromMs,
        isUtc: true,
      ).toLocal();
      final toDt = DateTime.fromMillisecondsSinceEpoch(
        ed.toMs,
        isUtc: true,
      ).toLocal();
      final span = '${_hm(fromDt)}–${_hm(toDt)}';
      final br = ed.brief;
      if (br != null) {
        final block = <String>['【第 ${idx + 1} 期 $span】${br.pulse}'];
        // Build lookup for authoritative coveredMaxFloor by tid from threadRefs
        // WITHOUT marking unfeatured/rest threads as covered stories.
        final refFloorByTid = <String, int>{};
        for (final refMeta in br.threadRefs.values) {
          final inferredFloor =
              refMeta.coveredMaxFloor ??
              (refMeta.postIdByFloor.isNotEmpty
                  ? refMeta.postIdByFloor.keys.reduce(math.max)
                  : null);
          if (inferredFloor != null && inferredFloor > 0) {
            final prev = refFloorByTid[refMeta.threadId];
            refFloorByTid[refMeta.threadId] = prev == null
                ? inferredFloor
                : math.max(prev, inferredFloor);
          }
        }
        // Quiet follow threads record floor ceiling only (so already-seen water
        // chatter isn't re-fed) without marking them as previously reported stories.
        for (final qf in br.quietFollowRefs) {
          final floor = _maxNullableInt(
            qf.coveredMaxFloor,
            refFloorByTid[qf.threadId],
          );
          recordQuietFloor(qf.threadId, floor);
        }
        for (final s in br.leadStories) {
          final takeawayText = s.takeaway.isNotEmpty ? s.takeaway : s.headline;
          final tidsStr = s.threadIds.join(',');
          block.add('  - 头条「${s.headline}」($tidsStr)：$takeawayText');
          for (final tid in s.threadIds) {
            int? pickFloor;
            for (final p in s.picks) {
              if (p.threadId == tid) {
                pickFloor = _maxNullableInt(pickFloor, p.jumpFloor);
              }
            }
            recordTid(
              tid,
              floor: _maxNullableInt(refFloorByTid[tid], pickFloor),
              summary: '头条「${s.headline}」— $takeawayText',
            );
          }
        }
        for (final f in br.followUpdates) {
          block.add('  - 追更 ${f.title} (${f.threadId})：${f.update}');
          recordTid(
            f.threadId,
            floor: _maxNullableInt(refFloorByTid[f.threadId], f.jumpFloor),
            summary: '追更已报：${f.update}',
          );
        }
        for (final f in br.freshThreads) {
          block.add(
            '  - 新帖首发 [${f.tag}] ${f.title} (${f.threadIds.join(',')})：${f.gist}',
          );
          for (final source in f.sources) {
            recordTid(
              source.threadId,
              floor: _maxNullableInt(
                refFloorByTid[source.threadId],
                source.jumpFloor,
              ),
              summary: '首发已报：${f.gist}',
            );
          }
        }
        for (final q in br.quickScan) {
          block.add(
            '  - 速览 [${q.tag}] ${q.title} (${q.threadId})：${q.oneLiner}',
          );
          recordTid(
            q.threadId,
            floor: _maxNullableInt(refFloorByTid[q.threadId], q.jumpFloor),
            summary: '速览已报：${q.oneLiner}',
          );
        }
        for (final sr in br.serendipity) {
          block.add(
            '  - 破茧 ${sr.title} (${sr.threadIds.join(',')})：${sr.angle}',
          );
          for (final source in sr.sources) {
            recordTid(
              source.threadId,
              floor: _maxNullableInt(
                refFloorByTid[source.threadId],
                source.jumpFloor,
              ),
              summary: '破茧已报：${sr.angle}',
            );
          }
        }
        editionBlocks.add(block);
      } else if (ed.cards.isNotEmpty) {
        final block = <String>[
          '【第 ${idx + 1} 期 $span】逐帖卡 ${ed.cards.length} 张',
        ];
        for (final c in ed.cards) {
          block.add(
            '  - 卡片 ${c.title} (${c.threadId} 至 #${c.toFloor})：${c.gist}',
          );
          recordTid(c.threadId, floor: c.toFloor, summary: c.gist);
        }
        editionBlocks.add(block);
      }
    }

    // Keep whole edition blocks (newest editions first, plus earliest pulse
    // header when needed) so truncation never leaves orphan bullet lines.
    const maxLedgerLines = 36;
    final totalLines = editionBlocks.fold<int>(0, (sum, b) => sum + b.length);
    final finalLines = <String>[];
    if (totalLines <= maxLedgerLines) {
      for (final b in editionBlocks) {
        finalLines.addAll(b);
      }
    } else {
      final keptTail = <List<String>>[];
      var used = 0;
      for (var i = editionBlocks.length - 1; i >= 0; i--) {
        final block = editionBlocks[i];
        if (used + block.length <= maxLedgerLines - 2 || keptTail.isEmpty) {
          keptTail.add(block);
          used += block.length;
        } else {
          break;
        }
      }
      final omittedCount = editionBlocks.length - keptTail.length;
      if (omittedCount > 0) {
        finalLines.add(editionBlocks.first.first);
        if (omittedCount > 1) {
          finalLines.add('  …（更早 $omittedCount 期细目已折叠）');
        }
      }
      for (final b in keptTail.reversed) {
        finalLines.addAll(b);
      }
    }

    return _SameDayPriorContext(
      priorEditionCount: nonQuiet.length,
      coveredByTid: coveredByTid,
      quietFloorByTid: quietFloorByTid,
      ledgerBlock: finalLines.join('\n'),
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
    this.previouslyCovered = false,
    this.isAlreadyReadUpToDate = false,
    this.isTodayCreated = false,
    this.hasLocalCache = false,
    this.isNewInWindow = false,
  });

  final ThreadSummary thread;
  final int? windowReplies;
  final bool following;
  final ThreadReadCursor? readCursor;
  final int? readCursorFloor;

  final bool previouslyCovered;
  final bool isAlreadyReadUpToDate;
  final bool isTodayCreated;

  final bool hasLocalCache;
  final bool isNewInWindow;

  bool get isUnreadUnreported =>
      !following && !previouslyCovered && !isAlreadyReadUpToDate;

  int get _tier {
    if (following) return -1;
    if (isAlreadyReadUpToDate) return 3;
    if (!previouslyCovered) return 0;
    return (windowReplies ?? 0) >= 15 ? 1 : 2;
  }

  static int compare(_CatchupCandidate a, _CatchupCandidate b) {
    final tier = a._tier.compareTo(b._tier);
    if (tier != 0) return tier;
    final replies = (b.windowReplies ?? -1).compareTo(a.windowReplies ?? -1);
    if (replies != 0) return replies;
    final recency = b.thread.lastPostAt.compareTo(a.thread.lastPostAt);
    return recency != 0 ? recency : a.thread.id.compareTo(b.thread.id);
  }

  int get _freshScore =>
      math.min(thread.replyCount, 8) +
      (thread.hasImage ? 4 : 0) +
      (thread.hasAttachment ? 5 : 0) +
      (thread.isDigest ? 9 : 0);

  static List<_CatchupCandidate> layeredCatalog(
    List<_CatchupCandidate> sorted,
  ) {
    final follow = sorted.where((c) => c.following);
    final fresh =
        sorted.where((c) => c.isNewInWindow && c.isUnreadUnreported).toList()
          ..sort((a, b) {
            final score = b._freshScore.compareTo(a._freshScore);
            if (score != 0) return score;
            final tid = (int.tryParse(b.thread.id) ?? 0).compareTo(
              int.tryParse(a.thread.id) ?? 0,
            );
            return tid == 0 ? compare(a, b) : tid;
          });
    final replies = sorted.where(
      (c) => !c.following && !c.isNewInWindow && !c.isAlreadyReadUpToDate,
    );
    final selected = <String, _CatchupCandidate>{};
    void add(Iterable<_CatchupCandidate> rows, int limit) {
      for (final c in rows) {
        if (selected.length >= limit) break;
        selected[c.thread.id] = c;
      }
    }

    add(follow.take(kBriefHydrateFollowCap), kBriefMaxHydratedThreads);
    add(fresh.take(kBriefHydrateFreshQuota), kBriefMaxHydratedThreads);
    add(replies.take(kBriefHydrateReplyQuota), kBriefMaxHydratedThreads);
    add(fresh, kBriefMaxHydratedThreads);
    add(replies.where((c) => c.isUnreadUnreported), kBriefMaxHydratedThreads);
    add(follow, kBriefMaxHydratedThreads);
    add(sorted, kBriefMaxCatalogCandidates);
    return selected.values.toList();
  }

  CatchupRestRow toRestRow() => CatchupRestRow(
    threadId: thread.id,
    title: thread.title,
    boardId: thread.boardId,
    windowReplies: windowReplies,
    lastPostAtMs: thread.lastPostAt.toUtc().millisecondsSinceEpoch,
    isNewInWindow: isNewInWindow,
    createdDateKey: catchupCreatedDateKey(thread.createdDate),
    authorName: thread.authorName,
    totalReplies: thread.replyCount,
    following: following,
    readCursorFloor: readCursorFloor,
  );
}

final class _PriorThreadRecord {
  const _PriorThreadRecord({
    required this.threadId,
    this.coveredMaxFloor,
    this.priorSummary = '',
  });

  final String threadId;
  final int? coveredMaxFloor;
  final String priorSummary;
}

final class _SameDayPriorContext {
  const _SameDayPriorContext({
    required this.priorEditionCount,
    required this.coveredByTid,
    required this.quietFloorByTid,
    required this.ledgerBlock,
  });

  const _SameDayPriorContext.empty()
    : priorEditionCount = 0,
      coveredByTid = const <String, _PriorThreadRecord>{},
      quietFloorByTid = const <String, int>{},
      ledgerBlock = '';

  final int priorEditionCount;
  final Map<String, _PriorThreadRecord> coveredByTid;
  final Map<String, int> quietFloorByTid;
  final String ledgerBlock;

  bool get hasPriorBriefOrCards => priorEditionCount > 0;
}

/// A section and its ink form one snapshot. The section can change while
/// the visible text stays the same (a closing quote removes the caret).
(StructuredJsonStreamDecoder<(T, String?)>, LlmStreamRecovery)
_dailyDecoder<T>({
  required Future<void>? Function()? pendingResume,
  required T? Function(PartialJsonParseResult) preview,
  required void Function(T, String?) publish,
  required AiStepLedgerController ledger,
  required ProgressCallback? progress,
  required LlmCancelToken token,
  required int step,
}) {
  String? previousTitle;
  final decoder = StructuredJsonStreamDecoder<(T, String?)>(
    preview: (partial) {
      if (token.isCancelled) return null;
      final value = preview(partial);
      if (value == null) return null;
      final section = partial.activeTopLevelKey;
      final array = partial.value?[section];
      // An opening brace alone must not put the caret back on an earlier
      // finished story. Wait for the new row to become publishable.
      if (array is List) {
        final count = switch ((value, section)) {
          (CatchupBriefEdition b, 'fresh_threads') => b.freshThreads.length,
          (CatchupBriefEdition b, 'quick_scan') => b.quickScan.length,
          (CatchupBriefEdition b, 'lead_stories') => b.leadStories.length,
          (CatchupBriefEdition b, 'serendipity') => b.serendipity.length,
          (DayRecap r, 'read_updates' || 'closures') => r.readUpdates.length,
          (DayRecap r, 'missed' || 'worth_picking_up') => r.missed.length,
          _ => array.length,
        };
        if (count <= (partial.closedArrayCounts[section] ?? 0)) {
          return (value, null);
        }
      }
      return (value, section);
    },
    fingerprint: (pair) => (jsonEncode(pair.$1), pair.$2),
    onPartial: (pair) {
      if (token.isCancelled) return;
      final (value, section) = pair;
      final title = switch (section) {
        'pulse' => '正在撰写「今日气象」',
        'follow_updates' || 'quiet_follows' => '正在梳理追更',
        'lead_stories' => '正在编排头条深读',
        'fresh_threads' => '正在整理本窗新帖首发',
        'quick_scan' => '正在整理单行速览',
        'serendipity' => '正在选编破茧一隅',
        'journal_title' ||
        'journal_prose' ||
        'diary_title' ||
        'diary' ||
        'day_line' => '正在撰写昨日手账',
        'closures' || 'read_updates' => '正在核对后续进展',
        'worth_picking_up' || 'missed' => '正在整理值得补看',
        'tomorrow' => '正在梳理未完待续',
        'memory_proposals' || 'dream_proposals' => '正在整理记忆提议',
        _ => null,
      };
      if (title != null && previousTitle != title) {
        previousTitle = title;
        final current = ledger.snapshot.activeStep;
        if (current != null && current.phase == AiRunPhase.streaming) {
          ledger.updateStep(
            current.id,
            status: AiStepStatus.running,
            title: title,
          );
        }
        ledger.setPhase(AiRunPhase.streaming, headline: title, fraction: 0.9);
        progress?.call(
          AiStageProgress(
            stepIndex: step,
            totalSteps: step,
            fraction: 0.9,
            title: title,
          ),
        );
      }
      publish(value, section);
    },
  );
  final recovery = LlmStreamRecovery(
    token: token,
    pendingResume: pendingResume,
    onRetry: (attempt, waitingForResume) {
      decoder.reset();
      previousTitle = null;
      final title = waitingForResume
          ? '连接中断，等待回到前台重试'
          : '连接中断，重试本轮（$attempt/2）';
      final current = ledger.snapshot.activeStep;
      if (current != null && current.phase == AiRunPhase.streaming) {
        ledger.updateStep(current.id, title: title, detail: '');
      }
      final fraction = ledger.snapshot.fraction;
      ledger.setPhase(
        AiRunPhase.streaming,
        headline: title,
        fraction: fraction,
      );
      progress?.call(
        AiStageProgress(
          stepIndex: step,
          totalSteps: step,
          fraction: fraction,
          title: title,
          resetPreview: true,
        ),
      );
    },
  );
  return (decoder, recovery);
}
