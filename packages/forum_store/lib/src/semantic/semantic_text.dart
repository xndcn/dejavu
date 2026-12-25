import 'package:forum_core/forum_core.dart';

/// Content classes kept in the semantic index. The database stores [name],
/// so renaming a value orphans its rows.
enum SemanticKind { post, note, favorite, ai, image }

/// Identifies one indexed document. The meaning of [ref] depends on [kind]:
/// a post id, a favorite thread id, `postId|imageKey` for recognised image
/// text, and `sum:threadId|mode` or `art:id` for AI documents.
typedef SemanticKey = ({SemanticKind kind, String ref});

/// A document's [key] with a fingerprint of everything that was embedded.
typedef SemanticStamp = ({SemanticKey key, String stamp});

/// The passages to embed. An empty list records that the document was
/// considered and has nothing worth indexing.
typedef SemanticDocument = ({
  SemanticKey key,
  String stamp,
  List<String> passages,
});

/// Bump when cleaning, splitting or the title prefix changes. Existing
/// indexes are then rebuilt.
const semanticTextVersion = 2;

/// Replies shorter than this carry too little meaning to rank. Literal search
/// still finds them.
const semanticMinimumRunes = 8;
const _passageRunes = 220;

/// About 28,000 characters. Only pasted books are longer.
const _maximumPassages = 128;

/// Whether a thread such as 「已解决」 says too little to have similar ones.
/// Such threads would be compared by how vague they are. [opening] is null
/// when the opening post is not known.
bool semanticSaysLittle(String title, Content? opening) =>
    opening != null &&
    title.replaceAll(_notWord, '').runes.length < semanticMinimumRunes &&
    semanticContentBody(opening).runes.length < _tellingOpening;
const _tellingOpening = 25;
final _notWord = RegExp(r'[^\p{L}\p{N}]', unicode: true);

final _link = RegExp(r'https?://[^\s\u3000-\u9fff]+');
final _spaces = RegExp(r'[ \t\u00a0\u3000]+');
final _markdown = RegExp(r'[#*`>\[\]|]+');
final _lineBreaks = RegExp(r'\s*\n\s*');
final _boundary = RegExp(r'[。！？!?；;\n]');

/// The author's own words. Quoted floors, reply references, moderation
/// notices, attachments and bare links would all match queries on behalf of
/// someone else, or pull a floor up by its thread title alone.
String semanticContentBody(Content content) => semanticBody(
  [
    for (final block in content.blocks)
      switch (block) {
        TextBlock(:final inlines) => [
          for (final inline in inlines)
            switch (inline) {
              TextRun(:final text) || FallbackInline(:final text) => text,
              EmojiInline() || PostRefInline() || MentionInline() => ' ',
            },
        ].join(),
        CodeBlock(:final code) => code,
        EmbedBlock(:final title) => title ?? '',
        FallbackBlock(:final text) => text,
        QuoteBlock() || ImageBlock() || FileBlock() || NoticeBlock() => '',
      },
  ].join('\n'),
);

/// Normalises spaces and drops links from plain text.
String semanticBody(String text) => text
    .replaceAll(_link, ' ')
    .replaceAll(_spaces, ' ')
    .replaceAll(_lineBreaks, '\n')
    .trim();

/// Markdown markers are noise for the model and for a result excerpt.
String semanticMarkdownBody(String markdown) =>
    semanticBody(markdown.replaceAll(_markdown, ' '));

/// Splits [body] at sentence ends into passages the model can read whole.
/// Very long documents keep their opening passages only.
List<String> semanticPassages(String body) {
  final runes = body.runes.toList(growable: false);
  if (runes.length <= _passageRunes) return body.isEmpty ? const [] : [body];
  final passages = <String>[];
  var start = 0;
  while (start < runes.length && passages.length < _maximumPassages) {
    var end = start + _passageRunes;
    if (end >= runes.length) {
      end = runes.length;
    } else {
      // Prefer a sentence end in the second half of the window.
      for (var i = end; i > start + _passageRunes ~/ 2; i--) {
        if (_boundary.hasMatch(String.fromCharCode(runes[i - 1]))) {
          end = i;
          break;
        }
      }
    }
    final text = String.fromCharCodes(runes, start, end).trim();
    if (text.isNotEmpty) passages.add(text);
    start = end;
  }
  return passages;
}

/// Splits a passage into the sentences offered as "closest" to a query.
List<String> semanticSentences(String passage) {
  final sentences = <String>[];
  var start = 0;
  void take(int end) {
    final text = passage.substring(start, end).trim();
    if (text.isNotEmpty) sentences.add(text);
    start = end;
  }

  for (final match in _boundary.allMatches(passage)) {
    take(match.end);
  }
  take(passage.length);
  return sentences;
}

/// Text of several passages is embedded twice, with and without the title. The
/// title settles what a short reply is about, but hides the details deep in a
/// long post (docs/specs/semantic-search.md).
bool _paired(String title, List<String> passages) =>
    passages.length > 1 && title.trim().isNotEmpty;

/// What the model reads for [passages], in the order the vectors are stored.
List<String> semanticModelTexts(String title, List<String> passages) => [
  for (final passage in passages) ...[
    if (passage.isEmpty)
      title
    else if (title.trim().isEmpty)
      passage
    else
      '$title\n$passage',
    if (_paired(title, passages)) passage,
  ],
];

/// The passage behind the vector at position [vector], or null when the text
/// became shorter after it was indexed.
String? semanticPassageOf(String title, List<String> passages, int vector) =>
    passages.elementAtOrNull(_paired(title, passages) ? vector ~/ 2 : vector);

/// 64-bit FNV-1a over UTF-16 units. `String.hashCode` may differ between
/// releases, which would silently rebuild every index.
String semanticFingerprint(Iterable<String> parts) {
  var hash = 0xcbf29ce484222325;
  void add(int unit) {
    hash = (hash ^ unit) * 0x100000001b3;
  }

  for (final part in parts) {
    part.codeUnits.forEach(add);
    add(0);
  }
  String half(int bits) =>
      (bits & 0xffffffff).toRadixString(16).padLeft(8, '0');
  return half(hash >>> 32) + half(hash);
}
