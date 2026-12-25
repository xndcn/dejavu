import 'dart:math' as math;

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

/// Why a ranked match is or is not on screen.
enum SemanticFate {
  shown,

  /// The same floor or thread is already listed under another kind.
  repeated,

  /// The thread already fills its [semanticHitsPerThread] places.
  threadFull,

  /// The row is gone, became shorter or belongs to a hidden board.
  unavailable,
}

typedef SemanticVerdict = ({
  SemanticMatch match,
  SemanticHit? card,
  SemanticFate fate,
});

/// Decides about ranked [matches] one by one, loading text only as far as the
/// listener goes.
///
/// A floor and the reader's note on it are one result, as are a favorite and
/// its opening post; the better match wins. [literal] hits are already on
/// screen and are skipped, as is everything from [excludeThread].
Stream<SemanticVerdict> semanticVerdicts(
  SemanticCorpus corpus,
  List<SemanticMatch> matches, {
  Set<String>? boardIds,
  Iterable<UnifiedLocalHit> literal = const [],
  String? excludeThread,
}) async* {
  final seen = {for (final hit in literal) _identity(hit)};
  final perThread = <String, int>{};

  SemanticFate judge(UnifiedLocalHit hit) {
    if (seen.contains(_identity(hit)) ||
        excludeThread != null && hit.threadId == excludeThread) {
      return SemanticFate.repeated;
    }
    if (hit.category == LocalSearchCategory.post) {
      final count = perThread[hit.threadId!] ?? 0;
      if (count >= semanticHitsPerThread) return SemanticFate.threadFull;
      perThread[hit.threadId!] = count + 1;
    }
    seen.add(_identity(hit));
    return SemanticFate.shown;
  }

  for (var at = 0; at < matches.length; at += _slice) {
    final slice = matches.sublist(at, math.min(at + _slice, matches.length));
    final cards = await corpus.hydrateEach(slice, boardIds: boardIds);
    for (final (i, card) in cards.indexed) {
      yield (
        match: slice[i],
        card: card,
        fate: card == null ? SemanticFate.unavailable : judge(card.hit),
      );
    }
  }
}

/// Picks up to [limit] cards from ranked [matches]; see [semanticVerdicts].
Future<List<SemanticHit>> semanticCards(
  SemanticCorpus corpus,
  List<SemanticMatch> matches, {
  required int limit,
  Set<String>? boardIds,
  Iterable<UnifiedLocalHit> literal = const [],
  String? excludeThread,
}) async {
  final cards = <SemanticHit>[];
  await for (final verdict in semanticVerdicts(
    corpus,
    matches,
    boardIds: boardIds,
    literal: literal,
    excludeThread: excludeThread,
  )) {
    if (verdict.fate == SemanticFate.shown) cards.add(verdict.card!);
    if (cards.length >= limit) break;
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
