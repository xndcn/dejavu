import '../unified_search_store.dart';
import 'semantic_corpus.dart';
import 'semantic_index_store.dart';
import 'semantic_text.dart';

/// Floors shown from one thread, so a long discussion cannot fill the list.
const semanticHitsPerThread = 2;

/// Matches to request first. Hidden boards and repeated threads are removed
/// afterwards, so this is far larger than any visible list. A search inside a
/// small board may still need more; see `SemanticService.search`.
const semanticMatchWindow = 1200;

/// Matches turned into cards at once, each decoding a post on the caller's
/// isolate. One slice usually fills a page.
const _slice = 40;

/// The index content behind a result filter. Threads and reading footprints
/// have no text of their own and fall back to everything.
Set<SemanticKind>? semanticKindsFor(LocalSearchCategory category) =>
    switch (category) {
      LocalSearchCategory.post => const {SemanticKind.post, SemanticKind.image},
      LocalSearchCategory.note => const {SemanticKind.note},
      LocalSearchCategory.favorite => const {SemanticKind.favorite},
      LocalSearchCategory.ai => const {SemanticKind.ai},
      LocalSearchCategory.all ||
      LocalSearchCategory.thread ||
      LocalSearchCategory.footprint => null,
    };

/// Picks up to [limit] cards from ranked [matches].
///
/// A floor and the reader's note on it are one result, as are a favorite and
/// its opening post; the better match wins. [literal] hits are already on
/// screen and are skipped.
Future<List<SemanticHit>> semanticCards(
  SemanticCorpus corpus,
  List<SemanticMatch> matches, {
  required int limit,
  Set<String>? boardIds,
  Iterable<UnifiedLocalHit> literal = const [],
}) async {
  final seen = {for (final hit in literal) _identity(hit)};
  final perThread = <String, int>{};
  final cards = <SemanticHit>[];
  for (var at = 0; at < matches.length; at += _slice) {
    final end = at + _slice < matches.length ? at + _slice : matches.length;
    final slice = await corpus.hydrate(
      matches.sublist(at, end),
      boardIds: boardIds,
    );
    for (final card in slice) {
      final hit = card.hit;
      if (seen.contains(_identity(hit))) continue;
      if (hit.category == LocalSearchCategory.post) {
        final count = perThread[hit.threadId!] ?? 0;
        if (count >= semanticHitsPerThread) continue;
        perThread[hit.threadId!] = count + 1;
      }
      seen.add(_identity(hit));
      cards.add(card);
      if (cards.length >= limit) return cards;
    }
  }
  return cards;
}

String _identity(UnifiedLocalHit hit) => switch (hit) {
  UnifiedLocalHit(isAiChannel: true) => hit.id,
  UnifiedLocalHit(category: LocalSearchCategory.favorite) =>
    'thread:${hit.threadId}',
  UnifiedLocalHit(floor: 1, imageKey: null) => 'thread:${hit.threadId}',
  UnifiedLocalHit(:final postId?) => 'post:$postId',
  _ => hit.id,
};
