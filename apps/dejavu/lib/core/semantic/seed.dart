import 'package:forum_store/forum_store.dart';

/// Something the reader wants more of. Results never come from [threadId].
sealed class SemanticSeed {
  const SemanticSeed({required this.threadId, required this.title});
  final String threadId, title;
}

/// A whole thread, compared with other whole threads.
class ThreadSeed extends SemanticSeed {
  const ThreadSeed({required super.threadId, required super.title});
}

/// One floor. When it is too short, its thread is used instead.
class FloorSeed extends SemanticSeed {
  const FloorSeed({
    required super.threadId,
    required super.title,
    required this.postId,
    this.floor,
  });
  final String postId;
  final int? floor;
}

/// Words selected in a thread.
class TextSeed extends SemanticSeed {
  const TextSeed({
    required super.threadId,
    required super.title,
    required this.text,
  });
  final String text;
}

/// The words to look for when [selected] starts at [offset] of [paragraph]. A
/// long press in Chinese selects one character, which means nothing alone, so
/// its sentence is used.
String selectedWords(String selected, String paragraph, int offset) {
  if (selected.trim().runes.length != 1) return selected;
  var end = 0;
  for (final sentence in semanticSentences(paragraph)) {
    end = paragraph.indexOf(sentence, end) + sentence.length;
    if (offset < end) return sentence;
  }
  return selected;
}

typedef SemanticRelated = ({
  List<SemanticHit> cards,

  /// The text that stands for the seed when sentences are compared with it.
  String text,

  /// Whether a floor was too short and its thread was used.
  bool wholeThread,
});
