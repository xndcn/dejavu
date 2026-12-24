/// The BERT WordPiece tokenizer used by bge-small-zh.
///
/// Text is lowercased first. The exported configuration disables that, but the
/// vocabulary has no uppercase entries, so names such as iPhone would all
/// become the unknown token.
class WordPieceTokenizer {
  WordPieceTokenizer(List<String> vocabulary, {this.maxLength = 256})
    : _ids = {for (final (id, piece) in vocabulary.indexed) piece: id} {
    _unknown = _special('[UNK]');
    _start = _special('[CLS]');
    _end = _special('[SEP]');
  }

  /// Parses a `vocab.txt` with one piece per line. Lines are kept verbatim
  /// because the line number is the token id.
  factory WordPieceTokenizer.parse(String vocabulary, {int maxLength = 256}) =>
      WordPieceTokenizer(vocabulary.split('\n'), maxLength: maxLength);

  static const _longestWord = 100;
  static final _dropped = RegExp(r'[\p{C}\ufffd]', unicode: true);
  static final _space = RegExp(r'\s', unicode: true);
  static final _punctuation = RegExp(r'\p{P}', unicode: true);

  final int maxLength;
  final Map<String, int> _ids;
  late final int _unknown, _start, _end;

  int _special(String piece) =>
      _ids[piece] ?? (throw FormatException('词表缺少 $piece'));

  /// Token ids with the start and end markers, at most [maxLength] long.
  List<int> encode(String text) {
    final ids = [_start];
    final room = maxLength - 1;
    for (final word in _words(text.toLowerCase())) {
      _split(word, ids);
      if (ids.length >= room) break;
    }
    return [...ids.take(room), _end];
  }

  int get unknown => _unknown;

  late final _pieces = {
    for (final entry in _ids.entries) entry.value: entry.key,
  };

  /// The vocabulary entries behind [ids], to look at a split.
  List<String> pieces(Iterable<int> ids) => [
    for (final id in ids) _pieces[id] ?? '?',
  ];

  static bool _ideograph(int c) =>
      (c >= 0x4e00 && c <= 0x9fff) ||
      (c >= 0x3400 && c <= 0x4dbf) ||
      (c >= 0x20000 && c <= 0x2a6df) ||
      (c >= 0x2a700 && c <= 0x2b73f) ||
      (c >= 0x2b740 && c <= 0x2b81f) ||
      (c >= 0x2b820 && c <= 0x2ceaf) ||
      (c >= 0xf900 && c <= 0xfaff) ||
      (c >= 0x2f800 && c <= 0x2fa1f);

  static bool _asciiPunctuation(int c) =>
      (c >= 33 && c <= 47) ||
      (c >= 58 && c <= 64) ||
      (c >= 91 && c <= 96) ||
      (c >= 123 && c <= 126);

  /// Words split at spaces. Ideographs and punctuation stand alone.
  static Iterable<List<int>> _words(String text) sync* {
    var word = <int>[];
    for (final c in text.runes) {
      if (_ideograph(c) || _asciiPunctuation(c)) {
        if (word.isNotEmpty) yield word;
        yield [c];
        word = [];
        continue;
      }
      if (c > 32 && c < 127) {
        word.add(c);
        continue;
      }
      final character = String.fromCharCode(c);
      final space = _space.hasMatch(character);
      if (!space && _dropped.hasMatch(character)) continue;
      final alone = !space && _punctuation.hasMatch(character);
      if (!space && !alone) {
        word.add(c);
        continue;
      }
      if (word.isNotEmpty) yield word;
      if (alone) yield [c];
      word = [];
    }
    if (word.isNotEmpty) yield word;
  }

  /// Greedy longest match from the left. A word with any unmatched part is
  /// unknown as a whole.
  void _split(List<int> word, List<int> out) {
    if (word.length > _longestWord) {
      out.add(_unknown);
      return;
    }
    final pieces = <int>[];
    var start = 0;
    while (start < word.length) {
      int? id;
      var end = word.length;
      while (end > start) {
        final piece = String.fromCharCodes(word, start, end);
        id = _ids[start == 0 ? piece : '##$piece'];
        if (id != null) break;
        end--;
      }
      if (id == null) {
        out.add(_unknown);
        return;
      }
      pieces.add(id);
      start = end;
    }
    out.addAll(pieces);
  }
}
