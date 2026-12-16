import 'package:ai_core/ai_core.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';

class ForumIntelligenceSource implements IntelligenceSource {
  const ForumIntelligenceSource(
    this.repo,
    this.summaries,
    this.radar,
    this.extension,
  );
  final BoardIntelligence Function() extension;
  @override
  BoardIntelligence get intelligence => extension();
  final ForumRepository repo;
  final SummaryStore summaries;
  final HotRadarStore radar;
  @override
  String get siteId => repo.siteId;
  @override
  Future<int> activeSeconds(String date) => repo.dailyActiveSeconds(date);
  @override
  Future<List<ThreadSummary>> cachedCandidates({List<String>? boardIds}) =>
      repo.loadRecentCachedThreads(
        boardIds: boardIds ?? repo.catalog.intelligenceBoardIds,
        since: const Duration(days: 16),
        limit: 4000,
      );
  @override
  Future<ThreadSummary?> metadata(String id) => repo.cachedThread(id);
  @override
  Future<List<DailyFootprint>> reads(String date) async {
    final result = <DailyFootprint>[];
    final rows = await repo.loadDailyReads(date);
    final interacted = await repo.interactedThreads(
      rows.map((e) => e.threadId),
    );
    final labels = await repo.footprintMetadata(rows.map((r) => r.threadId));
    for (final row in rows) {
      final id = row.threadId,
          meta = labels[id],
          summary = await summaries.load(siteId, id);
      final seen = row.lastReplyCountSeen;
      final excerpt = summary == null
          ? PostExcerptBuilder.build(await firstPage(id))
          : ThreadSummaryService.extractLeadBrief(
              summary.summaryMd,
              maxChars: 700,
            );
      result.add((
        source: EditionSource(
          id,
          meta?.boardId ?? '',
          meta?.title ?? '帖子 #$id',
          excerpt: excerpt,
          lastReadPostId: row.lastReadPostId,
          origin: ReadOrigin.fromWire(row.origin),
          activeSeconds: row.activeSeconds,
          fullSeconds: row.fullSeconds,
          interacted: interacted.contains(row.threadId),
          // Match v_reading_log.reply_delta, including absent and shrinking totals.
          deltaReplies: seen != null && meta != null && meta.replyCount > seen
              ? meta.replyCount - seen
              : 0,
        ),
        repliesSeen: seen,
      ));
    }
    return result;
  }

  @override
  Future<List<ThreadSummary>> fetch(
    String board,
    int seconds,
    ThreadListSort sort,
    LlmCancelToken token,
  ) async {
    token.check();
    final page = await repo.fetchThreadsInTimeWindow(
      board,
      filterSeconds: seconds,
      sort: sort,
      cancellation: token,
    );
    return page.threads;
  }

  @override
  Future<List<Post>> firstPage(String id, {LlmCancelToken? peek}) async {
    final page = await repo.cachedFirstPage(id);
    if (page != null) return page.posts.where((p) => !p.isDeleted).toList();
    if (peek == null) return [];
    peek.check();
    return (await repo.refreshThreadPage(
      id,
      const PageNumber(1),
      cancellation: peek,
    )).posts.where((p) => !p.isDeleted).toList();
  }

  @override
  Future<Map<String, double>> velocities(List<ThreadSummary> candidates) async {
    final snapshots = await repo.loadStatSnapshots(
      candidates.map((t) => t.id).toList(),
    );
    final items = HotRadarService(store: radar).rankLocally(
      candidates: candidates,
      limit: candidates.length,
      snapshots: {
        for (final e in snapshots.entries)
          e.key: [
            for (final v in e.value)
              VelocitySnapshot(
                timestamp: v.timestamp,
                replyCount: v.replyCount,
                viewCount: v.viewCount,
              ),
          ],
      },
    );
    return {for (final i in items) i.threadId: i.repliesPerHour};
  }

  @override
  Future<Set<String>> unread(List<ThreadSummary> candidates) async {
    final states = await repo
        .watchReadStates(candidates.map((t) => t.id).toList())
        .first;
    return {
      for (final t in candidates)
        if (!states.containsKey(t.id) ||
            (states[t.id]!.lastReadReplyCount ?? t.replyCount) < t.replyCount)
          t.id,
    };
  }
}
