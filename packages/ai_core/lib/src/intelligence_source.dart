import 'package:forum_core/forum_core.dart';
import 'citations.dart';
import 'editorial_request.dart';
import 'llm_provider.dart';
import 'stores.dart';
import 'board_intelligence.dart';
import 'prompt_registry.dart';
import 'progress.dart';
import 'post_excerpt_builder.dart';

typedef DailyFootprint = ({EditionSource source, int? repliesSeen});

abstract interface class IntelligenceSource {
  String get siteId;
  BoardIntelligence get intelligence;
  Future<List<DailyFootprint>> reads(String date);
  Future<int> activeSeconds(String date);
  Future<List<ThreadSummary>> cachedCandidates({List<String>? boardIds});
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
Map<String, String> editionVariables(
  String date,
  List<WatchlistTopic> topics, {
  BoardIntelligence? extension,
  AiPromptKey? key,
  Iterable<EditionSource> sources = const [],
}) => {
  if (extension != null && key != null)
    'extension_instruction': extension.editionInstruction(key, sources),
  'date': date,
  'watchlist_topics': topics
      .where((t) => t.enabled)
      .map((t) => t.title)
      .join('、'),
};

Future<Map<String, String>> resolveEditionVariables(
  String date,
  List<WatchlistTopic> topics, {
  BoardIntelligence? extension,
  AiPromptKey? key,
  Iterable<EditionSource> sources = const [],
  PromptRegistry? prompts,
}) async => {
  if (extension != null && key != null)
    'extension_instruction': prompts != null
        ? await extension.resolveEditionInstruction(key, sources, prompts)
        : extension.editionInstruction(key, sources),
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
  List<String>? boardIds,
  required bool historical,
  required bool includeNew,
  required void Function(String, int, int) report,
}) async {
  final boards = (boardIds ?? source.intelligence.catalog.intelligenceBoardIds)
      .toSet();
  token.check();
  final cached = await source.cachedCandidates(boardIds: boards.toList());
  final pool = {
    for (final t in cached)
      if (boards.contains(t.boardId)) t.id: t,
  };
  final sorts = [
    ThreadListSort.replies,
    if (includeNew) ThreadListSort.dateline,
  ];
  var i = 0;
  if (!historical) {
    for (final board in boards) {
      for (final sort in sorts) {
        token.check();
        report(board, ++i, sorts.length * boards.length);
        for (final t in await source.fetch(board, seconds, sort, token)) {
          if (t.boardId == board) pool[t.id] = t;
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
  final excerpt = [
    source.intelligence.evidence(t),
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

String numberedSources(
  BoardCatalog catalog,
  List<EditionSource> sources, {
  int start = 1,
}) => [
  for (final (i, s) in sources.indexed)
    '[T${i + start}] (thread_id=${s.threadId}${s.boardId.isNotEmpty ? ', board_id=${s.boardId}' : ''}) ${catalog.label(s.boardId)} · ${s.title}${s.excerpt.trim().isNotEmpty ? '\n${s.excerpt}' : ''}',
].join('\n');

/// Builds a stable `T# -> thread_id` lookup map and pre-registers all edition
/// materials on [collector] so agent tools (`peek_thread` / `search_forum_cache`)
/// reuse existing `[T#]` keys and accept either `[T#]` aliases or real IDs.
Map<String, String> registerEditionSources(
  BoardCatalog catalog,
  AiCitationCollector collector,
  List<EditionSource> sources, {
  int start = 1,
}) {
  final aliases = <String, String>{};
  for (final (i, s) in sources.indexed) {
    final key = 'T${i + start}';
    if (s.threadId.isEmpty) continue;
    aliases[key] = s.threadId;
    final cleanExcerpt = s.excerpt.replaceAll(RegExp(r'\s+'), ' ').trim();
    final runes = cleanExcerpt.runes.toList();
    final clipped = runes.length <= 180
        ? cleanExcerpt
        : '${String.fromCharCodes(runes.take(180))}…';
    collector.registerThread(
      threadId: s.threadId,
      title: s.title,
      excerpt: clipped,
      meta: catalog.label(s.boardId),
      forcedKey: key,
    );
  }
  return aliases;
}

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
