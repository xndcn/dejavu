/// Smilies offered by the 4D4Y editor, in the order of `smilies_var.js`.
library;

/// A group in the forum's smiley picker.
enum SmileySet {
  classic('默认', 'default', 20),
  coolMonkey('酷猴', 'coolmonkey', 48),
  grapeMan('呆呆男', 'grapeman', 48);

  const SmileySet(this.label, this.directory, this.pixels);

  final String label;
  final String directory;

  /// Side of the source image.
  final int pixels;
}

final class DiscuzSmiley {
  const DiscuzSmiley(this.id, this.code, this.set, this.file, this.label);

  /// The `smilieid` in post HTML.
  final String id;

  /// What the forum replaces with the image, wherever it appears in a post.
  final String code;
  final SmileySet set;
  final String file;
  final String label;

  String get url =>
      'https://img02.4d4y.com/forum/images/smilies/${set.directory}/$file';
}

abstract final class DiscuzSmilies {
  /// The forum leaves further copies of the same smiley as their code.
  static const maxPerSmiley = 5;

  static const all = <DiscuzSmiley>[
    DiscuzSmiley('1', ':)', SmileySet.classic, 'smile.gif', '微笑'),
    DiscuzSmiley('35', ':huffy:', SmileySet.classic, 'huffy.gif', '生气'),
    DiscuzSmiley('36', ':sweat:', SmileySet.classic, 'sweat.gif', '冒汗'),
    DiscuzSmiley('37', ':titter:', SmileySet.classic, 'titter.gif', '偷笑'),
    DiscuzSmiley('38', ':handshake:', SmileySet.classic, 'handshake.gif', '握手'),
    DiscuzSmiley('39', ':victory:', SmileySet.classic, 'victory.gif', '胜利'),
    DiscuzSmiley('40', ':shy:', SmileySet.classic, 'shy.gif', '害羞'),
    DiscuzSmiley('81', ':curse:', SmileySet.classic, 'curse.gif', '咒骂'),
    DiscuzSmiley('82', ':dizzy:', SmileySet.classic, 'dizzy.gif', '晕'),
    DiscuzSmiley('83', ':shutup:', SmileySet.classic, 'shutup.gif', '闭嘴'),
    DiscuzSmiley('34', ':cry:', SmileySet.classic, 'cry.gif', '大哭'),
    DiscuzSmiley('27', ':funk:', SmileySet.classic, 'funk.gif', '害怕'),
    DiscuzSmiley('2', ':(', SmileySet.classic, 'sad.gif', '难过'),
    DiscuzSmiley('3', ':D', SmileySet.classic, 'biggrin.gif', '开心'),
    DiscuzSmiley('5', ':cool:', SmileySet.classic, 'cool.gif', '酷'),
    DiscuzSmiley('6', ':mad:', SmileySet.classic, 'mad.gif', '发怒'),
    DiscuzSmiley('7', ':o', SmileySet.classic, 'shocked.gif', '惊讶'),
    DiscuzSmiley('8', ':P', SmileySet.classic, 'tongue.gif', '吐舌'),
    DiscuzSmiley('9', ':lol:', SmileySet.classic, 'lol.gif', '大笑'),
    DiscuzSmiley(
      '26',
      ':loveliness:',
      SmileySet.classic,
      'loveliness.gif',
      '可爱',
    ),
    DiscuzSmiley('84', ':sleepy:', SmileySet.classic, 'sleepy.gif', '困'),
    DiscuzSmiley('41', '{:2_41:}', SmileySet.coolMonkey, '01.gif', '冒汗'),
    DiscuzSmiley('42', '{:2_42:}', SmileySet.coolMonkey, '02.gif', '无语'),
    DiscuzSmiley('43', '{:2_43:}', SmileySet.coolMonkey, '03.gif', '坏笑'),
    DiscuzSmiley('44', '{:2_44:}', SmileySet.coolMonkey, '04.gif', '累'),
    DiscuzSmiley('45', '{:2_45:}', SmileySet.coolMonkey, '05.gif', '咬牙'),
    DiscuzSmiley('46', '{:2_46:}', SmileySet.coolMonkey, '06.gif', '竖拇指'),
    DiscuzSmiley('47', '{:2_47:}', SmileySet.coolMonkey, '07.gif', '大笑'),
    DiscuzSmiley('48', '{:2_48:}', SmileySet.coolMonkey, '08.gif', '掉眼珠'),
    DiscuzSmiley('49', '{:2_49:}', SmileySet.coolMonkey, '09.gif', '抽烟'),
    DiscuzSmiley('50', '{:2_50:}', SmileySet.coolMonkey, '10.gif', '难过'),
    DiscuzSmiley('51', '{:2_51:}', SmileySet.coolMonkey, '11.gif', '白眼'),
    DiscuzSmiley('52', '{:2_52:}', SmileySet.coolMonkey, '12.gif', '晕'),
    DiscuzSmiley('53', '{:2_53:}', SmileySet.coolMonkey, '13.gif', '花痴'),
    DiscuzSmiley('54', '{:2_54:}', SmileySet.coolMonkey, '14.gif', '抓狂'),
    DiscuzSmiley('55', '{:2_55:}', SmileySet.coolMonkey, '15.gif', '困'),
    DiscuzSmiley('56', '{:2_56:}', SmileySet.coolMonkey, '16.gif', '独眼'),
    DiscuzSmiley('57', '{:3_57:}', SmileySet.grapeMan, '01.gif', '惊讶'),
    DiscuzSmiley('58', '{:3_58:}', SmileySet.grapeMan, '02.gif', '鄙视'),
    DiscuzSmiley('59', '{:3_59:}', SmileySet.grapeMan, '03.gif', '僵住'),
    DiscuzSmiley('60', '{:3_60:}', SmileySet.grapeMan, '04.gif', '流泪'),
    DiscuzSmiley('61', '{:3_61:}', SmileySet.grapeMan, '05.gif', '流鼻血'),
    DiscuzSmiley('62', '{:3_62:}', SmileySet.grapeMan, '06.gif', '花痴'),
    DiscuzSmiley('63', '{:3_63:}', SmileySet.grapeMan, '07.gif', '冒汗'),
    DiscuzSmiley('64', '{:3_64:}', SmileySet.grapeMan, '08.gif', '尴尬笑'),
    DiscuzSmiley('65', '{:3_65:}', SmileySet.grapeMan, '09.gif', '猪头'),
    DiscuzSmiley('66', '{:3_66:}', SmileySet.grapeMan, '10.gif', '惊恐'),
    DiscuzSmiley('67', '{:3_67:}', SmileySet.grapeMan, '11.gif', '猥琐'),
    DiscuzSmiley('68', '{:3_68:}', SmileySet.grapeMan, '12.gif', '微笑'),
    DiscuzSmiley('69', '{:3_69:}', SmileySet.grapeMan, '13.gif', '闭嘴'),
    DiscuzSmiley('70', '{:3_70:}', SmileySet.grapeMan, '14.gif', '墨镜'),
    DiscuzSmiley('71', '{:3_71:}', SmileySet.grapeMan, '15.gif', '委屈'),
    DiscuzSmiley('72', '{:3_72:}', SmileySet.grapeMan, '16.gif', '呕吐'),
    DiscuzSmiley('73', '{:3_73:}', SmileySet.grapeMan, '17.gif', '晕'),
    DiscuzSmiley('74', '{:3_74:}', SmileySet.grapeMan, '18.gif', '困'),
    DiscuzSmiley('75', '{:3_75:}', SmileySet.grapeMan, '19.gif', '期待'),
    DiscuzSmiley('76', '{:3_76:}', SmileySet.grapeMan, '20.gif', '可怜'),
    DiscuzSmiley('77', '{:3_77:}', SmileySet.grapeMan, '21.gif', '惊叹'),
    DiscuzSmiley('78', '{:3_78:}', SmileySet.grapeMan, '22.gif', '大笑'),
    DiscuzSmiley('79', '{:3_79:}', SmileySet.grapeMan, '23.gif', '流汗笑'),
    DiscuzSmiley('80', '{:3_80:}', SmileySet.grapeMan, '24.gif', '震惊'),
  ];

  /// Most used first, from a sample of 4,708 floors (2026-12-28).
  static const _frequentIds = [
    '9', '1', '3', '26', '38', '36', '37', '43', '27', '39', '6', '41', //
    '8', '42', '44', '34', '68', '2', '7', '61',
  ];

  static final Map<String, DiscuzSmiley> _byId = {for (final s in all) s.id: s};
  static final Map<String, DiscuzSmiley> _byCode = {
    for (final s in all) s.code: s,
  };

  static DiscuzSmiley? byId(String id) => _byId[id];
  static DiscuzSmiley? byCode(String code) => _byCode[code];

  static final List<DiscuzSmiley> frequent = List.unmodifiable([
    for (final id in _frequentIds) _byId[id]!,
  ]);

  static final RegExp pattern = RegExp(
    ([for (final s in all) s.code]
          ..sort((a, b) => b.length.compareTo(a.length)))
        .map(RegExp.escape)
        .join('|'),
  );

  static const _emojiCodes = <String, String>{
    '😂': ':lol:',
    '🤣': ':lol:',
    '😆': ':lol:',
    '😀': ':D',
    '😃': ':D',
    '😄': ':D',
    '😁': ':D',
    '😊': ':)',
    '🙂': ':)',
    '😅': ':sweat:',
    '😓': ':sweat:',
    '🥰': ':loveliness:',
    '😍': '{:3_62:}',
    '😎': ':cool:',
    '😭': ':cry:',
    '😢': ':cry:',
    '🙁': ':(',
    '😞': ':(',
    '😡': ':mad:',
    '😠': ':huffy:',
    '🤬': ':curse:',
    '😱': ':funk:',
    '😨': ':funk:',
    '😲': ':o',
    '😮': ':o',
    '😴': ':sleepy:',
    '😵': ':dizzy:',
    '😛': ':P',
    '😜': ':P',
    '😝': ':P',
    '🤭': ':titter:',
    '😳': ':shy:',
    '🤐': ':shutup:',
    '🤫': ':shutup:',
    '🤮': '{:3_72:}',
    '🤢': '{:3_72:}',
    '🤝': ':handshake:',
  };

  // Leaves joined sequences and skin tones alone: half of one is not an
  // emoji with an equivalent.
  static final RegExp _replaceable = RegExp(
    '(?<!\\u200D)(?:${_emojiCodes.keys.join('|')})'
    '(?![\\u200D\\u{1F3FB}-\\u{1F3FF}])\\uFE0F?',
    unicode: true,
  );

  /// Text that is not prose: code, link addresses, whole Markdown links and
  /// BBCode attributes. Rewriting or drawing codes there would break it.
  static final RegExp _literal = RegExp(
    [
      r'^ {0,3}(`{3,})[^`\n]*'
          r'(?:\n(?:[^\n]*\n)*? {0,3}\1`*[ \t]*$|\n[\s\S]*|$)',
      r'^ {0,3}(~{3,})[^\n]*'
          r'(?:\n(?:[^\n]*\n)*? {0,3}\2~*[ \t]*$|\n[\s\S]*|$)',
      r'(?:(?<![\s\S])|(?<=\n[ \t]*\n))(?: {4}|\t)[^\n]*'
          r'(?:\n(?:(?: {4}|\t)[^\n]*|[ \t]*(?=\n)))*',
      r'(?<!`)(`+)(?!`)[^\n]*?[^`\n]\3(?!`)',
      r'\[code\][\s\S]*?\[/code\]',
      r'!?\[[^\]\n]*\]\([^)\n]*\)',
      r'\[(?:url|img|attach|attachimg|media|flash|audio)\][^\[\n]*',
      r'\[\w+=[^\]\n]*\]',
      r'https?://[^\s<>\[\]()]+',
    ].join('|'),
    multiLine: true,
    caseSensitive: false,
  );

  /// The [matches] in [text] that lie outside [_literal] text.
  static List<RegExpMatch> _inProse(String text, RegExp matches) {
    final found = matches.allMatches(text).toList();
    if (found.isEmpty) return found;
    final literal = _literal.allMatches(text).iterator;
    var more = literal.moveNext();
    return [
      for (final match in found)
        if (() {
          while (more && literal.current.end <= match.start) {
            more = literal.moveNext();
          }
          return !more || literal.current.start >= match.end;
        }())
          match,
    ];
  }

  /// The codes in a Markdown or BBCode draft that stand for a smiley.
  static List<RegExpMatch> codesIn(String text) => _inProse(text, pattern);

  static bool hasReplaceableEmoji(String text) =>
      _inProse(text, _replaceable).isNotEmpty;

  /// Swaps emoji for the matching smiley code. Others stay as they are.
  static String replaceEmoji(String text) => _rewrite(
    text,
    _inProse(text, _replaceable),
    (match) => _emojiCodes[match[0]!.replaceAll('\uFE0F', '')]!,
  );

  static String _rewrite(
    String text,
    List<RegExpMatch> matches,
    String Function(RegExpMatch match) replacement,
  ) {
    final out = StringBuffer();
    var cursor = 0;
    for (final match in matches) {
      out
        ..write(text.substring(cursor, match.start))
        ..write(replacement(match));
      cursor = match.end;
    }
    return (out..write(text.substring(cursor))).toString();
  }

  static List<RegExpMatch> _surplus(String text, String quoted) {
    final seen = <String, int>{};
    int count(RegExpMatch match) =>
        seen.update(match[0]!, (n) => n + 1, ifAbsent: () => 1);
    pattern.allMatches(quoted).forEach(count);
    return [
      for (final match in codesIn(text))
        if (count(match) > maxPerSmiley) match,
    ];
  }

  /// Whether some smilies in [text] would show as their code. The [quoted]
  /// excerpt above it is part of the same post.
  static bool exceedsLimit(String text, {String quoted = ''}) =>
      _surplus(text, quoted).isNotEmpty;

  static String removeSurplus(String text, {String quoted = ''}) =>
      _rewrite(text, _surplus(text, quoted), (_) => '');
}
