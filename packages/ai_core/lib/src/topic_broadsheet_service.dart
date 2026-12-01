import 'dart:math';
import 'editorial_request.dart';
import 'intelligence_source.dart';
import 'llm_provider.dart';
import 'progress.dart';
import 'prompt_registry.dart';
import 'stores.dart';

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
    void Function(String)? onTextDelta,
  }) async {
    final now = request.clock().toLocal();
    final historical = dateKey != localDateKey(now),
        day = DateTime.parse(dateKey);
    final end = historical ? DateTime(day.year, day.month, day.day + 1) : now;
    final since = end.subtract(const Duration(hours: 24));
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
    final prompt = await request.prompts.resolve(
      AiPromptKey.topicBroadsheet,
      variables: editionVariables(
        dateKey,
        topics,
        extension: source.intelligence,
        key: AiPromptKey.topicBroadsheet,
        sources: sources,
      ),
    );
    onProgress?.call(
      twoStage(2, 'AI 话题聚类与专题撰写', '已整理 ${sources.length} 篇', .5),
    );
    final result = await request.stream(
      source.siteId,
      AiFeature.topicBroadsheet,
      [
        LlmMessage.system(prompt.text),
        LlmMessage.user(numberedSources(source.intelligence.catalog, sources)),
      ],
      cancelToken: cancelToken,
      onDelta: EditionStreamProgress(
        title: '撰写社区专题',
        step: 2,
        start: .5,
        onProgress: onProgress,
        onText: onTextDelta,
      ).add,
    );
    final edition = IntelligenceEdition(
      siteId: source.siteId,
      dateKey: dateKey,
      markdown: result.text,
      model: request.model,
      promptHash: prompt.promptHash,
      createdAt: now,
      sources: sources,
      cards: parse(
        result.text,
        sources.length,
        sectionTitles: source.intelligence.sectionTitles,
      ),
    );
    await store.save(edition);
    onProgress?.call(twoStage(2, '专题已归档', '已完成 1/1 份', 1));
    return edition;
  }
}
