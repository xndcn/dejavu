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
const semanticTextVersion = 1;

/// Replies shorter than this carry too little meaning to rank. Literal search
/// still finds them.
const semanticMinimumRunes = 8;
const _passageRunes = 220;
const _maximumPassages = 8;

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

/// What the model reads. The title roughly doubled the share of directly
/// useful results in the labelled set (docs/specs/semantic-search.md).
String semanticModelText(String title, String passage) =>
    passage.isEmpty ? title : '$title\n$passage';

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
