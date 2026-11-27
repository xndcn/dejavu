import 'dart:math';
import 'package:forum_core/forum_core.dart';
import 'editorial_request.dart';
import 'intelligence_source.dart';
import 'llm_provider.dart';
import 'progress.dart';
import 'prompt_registry.dart';
import 'stores.dart';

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
        (s) =>
            s.enabled && (s.boardScope == 'all' || s.boardScope == t.boardId),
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

  Future<List<ThreadSummary>> sync(
    LlmCancelToken token, {
    ProgressCallback? onProgress,
  }) => syncCandidates(
    source,
    token,
    seconds: 86400,
    historical: false,
    includeNew: false,
    report: (b, i, n) => onProgress?.call(
      twoStage(1, '同步最新帖子', '${boardLabel(b)} $i/$n', .5 * (i - 1) / n),
    ),
  );
  Future<IntelligenceEdition> generate(
    EditorialRequest request,
    WatchlistBriefingStore store,
    List<WatchlistTopic> topics, {
    required LlmCancelToken cancelToken,
    ProgressCallback? onProgress,
    void Function(String)? onTextDelta,
  }) async {
    final pool = await sync(cancelToken, onProgress: onProgress);
    final cutoff = request.clock().subtract(const Duration(hours: 24));
    pool.removeWhere((t) => t.lastPostAt.isBefore(cutoff));
    final hits = await match(topics, pool, now: request.clock());
    if (hits.isEmpty) throw StateError('当前没有命中关注主题的帖子');
    final sources = <EditionSource>[], lines = <String>[];
    for (final hit in hits.take(100)) {
      cancelToken.check();
      final s = await excerptSource(hit.thread, source);
      sources.add(s);
      lines.add(
        '${hit.topics.join("、")} ${numberedSources([s], start: sources.length)}',
      );
    }
    final date = localDateKey(request.clock().toLocal());
    final prompt = await request.prompts.resolve(
      AiPromptKey.watchlistRadar,
      variables: editionVariables(date, topics),
    );
    onProgress?.call(twoStage(2, 'AI 提炼关注主题简报', '已匹配 ${sources.length} 篇', .5));
    final result = await request.stream(
      source.siteId,
      AiFeature.watchlistRadar,
      [LlmMessage.system(prompt.text), LlmMessage.user(lines.join('\n'))],
      cancelToken: cancelToken,
      onDelta: EditionStreamProgress(
        title: '提炼定向简报',
        step: 2,
        start: .5,
        onProgress: onProgress,
        onText: onTextDelta,
      ).add,
    );
    final edition = IntelligenceEdition(
      siteId: source.siteId,
      dateKey: date,
      markdown: result.text,
      model: request.model,
      promptHash: prompt.promptHash,
      createdAt: request.clock(),
      sources: sources,
    );
    await store.save(edition);
    onProgress?.call(twoStage(2, '定向简报已保存', '已完成 1/1 份', 1));
    return edition;
  }
}
