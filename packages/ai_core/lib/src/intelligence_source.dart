import 'package:forum_core/forum_core.dart';
import 'editorial_request.dart';
import 'llm_provider.dart';
import 'stores.dart';
import 'progress.dart';
import 'post_excerpt_builder.dart';

typedef DailyFootprint = ({EditionSource source, int? repliesSeen});

abstract interface class IntelligenceSource {
  String get siteId;
  Future<List<DailyFootprint>> reads(String date);
  Future<int> activeSeconds(String date);
  Future<List<ThreadSummary>> cachedCandidates();
  Future<ThreadSummary?> metadata(String id);
  Future<List<ThreadSummary>> fetch(
    String board,
    int seconds,
    ThreadListSort sort,
    LlmCancelToken token,
  );
  Future<List<Post>> firstPage(String id, {LlmCancelToken? peek});
  Future<Map<String, double>> velocities(List<ThreadSummary> candidates);
  Future<Set<String>> unread(List<ThreadSummary> candidates);
}

String localDateKey(DateTime date) => date.toIso8601String().substring(0, 10);
String boardLabel(String id) => id == '2'
    ? 'Discovery'
    : id == '6'
    ? 'Buy & Sell'
    : id;
Map<String, String> editionVariables(
  String date,
  List<WatchlistTopic> topics,
) => {
  'date': date,
  'watchlist_topics': topics
      .where((t) => t.enabled)
      .map((t) => t.title)
      .join('、'),
};

Future<List<ThreadSummary>> syncCandidates(
  IntelligenceSource source,
  LlmCancelToken token, {
  required int seconds,
  required bool historical,
  required bool includeNew,
  required void Function(String, int, int) report,
}) async {
  final pool = {for (final t in await source.cachedCandidates()) t.id: t};
  final sorts = [
    ThreadListSort.replies,
    if (includeNew) ThreadListSort.dateline,
  ];
  var i = 0;
  if (!historical) {
    for (final board in ['2', '6']) {
      for (final sort in sorts) {
        token.check();
        report(board, ++i, sorts.length * 2);
        for (final t in await source.fetch(board, seconds, sort, token)) {
          pool[t.id] = t;
        }
      }
    }
  }
  token.check();
  return pool.values.where((t) => !t.isSticky).toList();
}

Future<EditionSource> excerptSource(
  ThreadSummary t,
  IntelligenceSource source, {
  LlmCancelToken? peek,
}) async {
  final posts = await source.firstPage(t.id, peek: peek);
  final signal = t.tradeSignal;
  final excerpt = [
    if (signal?.kind != null) signal!.kind!.name,
    if (signal?.priceText != null) signal!.priceText!,
    PostExcerptBuilder.build(posts),
  ].where((s) => s.isNotEmpty).join(' ');
  return EditionSource(
    t.id,
    t.boardId,
    t.title,
    excerpt: excerpt,
    cached: posts.isNotEmpty,
  );
}

String numberedSources(List<EditionSource> sources, {int start = 1}) => [
  for (final (i, s) in sources.indexed)
    '[T${i + start}] ${boardLabel(s.boardId)} · ${s.title}\n${s.excerpt}',
].join('\n');
AiStageProgress twoStage(
  int step,
  String title,
  String detail,
  double fraction,
) => AiStageProgress(
  stepIndex: step,
  totalSteps: 2,
  fraction: fraction,
  title: title,
  detail: detail,
);
