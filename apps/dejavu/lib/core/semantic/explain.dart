import 'package:forum_store/forum_store.dart';

import 'diagnostics.dart';
import 'engine.dart';

/// Why a floor can or cannot be found by meaning.
enum SemanticPresence {
  ranked('在相似列表里'),
  beyond('没有排进相似列表'),
  tooShort('正文太短，按规则不收录'),
  pending('主库有正文，索引里还没有'),
  absent('主库里没有这一楼');

  const SemanticPresence(this.label);
  final String label;
}

/// The place of one wanted floor. [rank] counts from 1 among all documents,
/// before threads are folded. [verdict] is null outside the list, unless the
/// floor could not be shown anywhere.
typedef SemanticPlacement = ({
  String postId,
  SemanticPresence presence,
  int? rank,
  SemanticVerdict? verdict,
});

/// A search taken apart. It holds forum text, so it is shown, never recorded.
typedef SemanticExplanation = ({
  SemanticTokens tokens,
  SemanticCost cost,

  /// Scores of every document, best first.
  List<double> scores,

  /// Matches in ranked order, folded ones included, until the list is full.
  List<SemanticVerdict> verdicts,
  SemanticPlacement? wanted,
});

/// Repeats a search in the order the reader gets, without the literal hits
/// that similar mode lists first.
Future<SemanticExplanation> explainSemanticSearch(
  SemanticEngine engine,
  SemanticCorpus corpus,
  String query, {
  Set<String>? boardIds,
  String? postId,
  int limit = 20,
}) async {
  final text = query.trim();
  var cost = const SemanticCost();
  final tokens = (await engine.tokenize([text])).single;
  final matches = await engine.search(
    text,
    limit: 1 << 30,
    onCost: (more) => cost += more,
  );
  // What the reader gets: later matches have no place in the list, whatever
  // folding would say about them.
  final verdicts = <SemanticVerdict>[];
  var shown = 0;
  await for (final verdict in semanticVerdicts(
    corpus,
    matches,
    boardIds: boardIds,
  )) {
    verdicts.add(verdict);
    if (verdict.fate == SemanticFate.shown && ++shown == limit) break;
  }
  return (
    tokens: tokens,
    cost: cost,
    scores: [for (final match in matches) match.score],
    verdicts: verdicts,
    wanted: postId == null
        ? null
        : await _place(corpus, matches, verdicts, postId, boardIds),
  );
}

Future<SemanticPlacement> _place(
  SemanticCorpus corpus,
  List<SemanticMatch> matches,
  List<SemanticVerdict> verdicts,
  String postId,
  Set<String>? boardIds,
) async {
  final key = (kind: SemanticKind.post, ref: postId);
  final at = matches.indexWhere((match) => match.key == key);
  if (at >= 0) {
    if (at < verdicts.length) {
      return (
        postId: postId,
        presence: SemanticPresence.ranked,
        rank: at + 1,
        verdict: verdicts[at],
      );
    }
    final match = matches[at];
    final [card] = await corpus.hydrateEach([match], boardIds: boardIds);
    return (
      postId: postId,
      presence: SemanticPresence.beyond,
      rank: at + 1,
      verdict: card == null
          ? (match: match, card: null, fate: SemanticFate.unavailable)
          : null,
    );
  }
  final documents = await corpus.documents([(key: key, stamp: '')]);
  return (
    postId: postId,
    presence: switch (documents.firstOrNull) {
      null => SemanticPresence.absent,
      (:final passages, key: _, stamp: _) when passages.isEmpty =>
        SemanticPresence.tooShort,
      _ => SemanticPresence.pending,
    },
    rank: null,
    verdict: null,
  );
}
