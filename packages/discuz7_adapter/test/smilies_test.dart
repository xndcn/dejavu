import 'dart:io';

import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

String _show(Content content) => content.blocks
    .map(
      (block) => block is TextBlock
          ? block.inlines
                .map(
                  (inline) => switch (inline) {
                    TextRun(:final text) => text,
                    EmojiInline(:final code) => '<$code>',
                    _ => '?',
                  },
                )
                .join()
          : '${block.runtimeType}',
    )
    .join('¶');

void main() {
  final fixtures = Directory('test/fixtures').uri;

  test('the catalogue matches the forum picker', () {
    final js = gbkCodec.decode(
      File.fromUri(fixtures.resolve('d-smilies-var.js')).readAsBytesSync(),
    );
    final sets = {
      for (final m in RegExp(
        r"smilies_type\[(\d)\] = \['[^']+', '([^']+)'\]",
      ).allMatches(js))
        m[1]!: m[2]!,
    };
    final forum = [
      for (final group in RegExp(
        r'smilies_array\[(\d)\]\[1\] = \[(.*?)\];',
      ).allMatches(js))
        for (final m in RegExp(
          r"\['(\d+)', '([^']+)','([^']+)'",
        ).allMatches(group[2]!))
          '${sets[group[1]]} ${m[1]} ${m[2]} ${m[3]}',
    ];
    expect(forum, hasLength(61));
    expect([
      for (final s in DiscuzSmilies.all)
        '${s.set.directory} ${s.id} ${s.code} ${s.file}',
    ], forum);
    expect(DiscuzSmilies.frequent.toSet(), hasLength(20));
  });

  test('posts regain the emoji the forum escaped twice', () {
    final html = decodeForumHtml(
      File.fromUri(fixtures.resolve('d-emoji-posts.html')).readAsBytesSync(),
    );
    final raw = gbkCodec.decode(
      File.fromUri(fixtures.resolve('d-emoji-posts.html')).readAsBytesSync(),
    );
    List<String> read(String page) => [
      for (final m in RegExp(
        r'id="postmessage_\d+">(.*?)</td>',
      ).allMatches(page))
        _show(DiscuzContentParser.parseRawHtml(m[1]!).content),
    ];
    expect(read(html), [
      '好的👌',
      '😂😂😂',
      '天气☀️不错😁',
      '示例👩🏻?⚕?，结束。',
      '示例 <9> <43> <68>',
      '<9><9><9><9><9>:lol::lol:',
      '[s:50] [s:😄50] <1>',
    ]);
    // Cached HTML from older versions reads the same, so nothing looks edited.
    expect(read(raw), read(html));
  });

  test('only entities the forum could not keep are restored', () {
    expect(restoreEscapedEmoji('&amp;#x1F602; &amp;#X1f602;'), '😂 😂');
    for (final text in [
      '&amp;#11014;',
      '&amp;#9999999;',
      '&amp;amp;#128514;',
      '&amp;lt;',
      '&#128514;',
    ]) {
      expect(restoreEscapedEmoji(text), text);
    }
  });

  test('emoji reach the form as entities and return unchanged', () {
    const text = '好😂👍🏻👨‍👩‍👧🇨🇳❤️1️⃣';
    final sent = Uri.decodeQueryComponent(
      encodeGbkFormComponentPreservingBmpEntities(text.substring(1)),
    );
    final served = sent.replaceAllMapped(
      RegExp(r'&#(\d{6,});'),
      (m) => '&amp;#${m[1]};',
    );
    expect(
      _show(DiscuzContentParser.parseRawHtml(served).content),
      text.substring(1),
    );
  });

  test('emoji swap for smilies, joined sequences stay', () {
    expect(
      DiscuzSmilies.replaceEmoji('笑😂 汗😅👍 😍'),
      '笑:lol: 汗:sweat:👍 {:3_62:}',
    );
    expect(DiscuzSmilies.replaceEmoji('😵‍💫 😮‍💨'), '😵‍💫 😮‍💨');
    expect(DiscuzSmilies.hasReplaceableEmoji('👍🙏'), isFalse);
    for (final s in DiscuzSmilies.all) {
      expect(DiscuzSmilies.pattern.stringMatch('x${s.code}y'), s.code);
    }
  });

  test('copies beyond the forum limit are found and removed', () {
    final five = ':lol:' * 5;
    expect(DiscuzSmilies.exceedsLimit('$five :)'), isFalse);
    expect(DiscuzSmilies.exceedsLimit('$five a :lol:'), isTrue);
    expect(DiscuzSmilies.removeSurplus('$five a :lol: :)'), '$five a  :)');
    expect(DiscuzSmilies.exceedsLimit('$five\n```\n:lol:\n```'), isFalse);
  });

  test('code, addresses and links are neither read nor rewritten', () {
    const untouched = [
      '```\n:lol: 😂\n```',
      '~~~dart\nstd::out 😂 :D\n~~~',
      '```\n还没写完 :lol: 😂',
      '    std::ostream 😂',
      '段落\n\n    std::ostream 😂\n\n    :D',
      '`:lol: 😂`',
      '``a ` :lol: 😂``',
      '[code]\nstd::optional 😂\n[/code]',
      'https://a.com/Talk:DartN/😂',
      '[a:)😂](https://b.com/:D)',
      '![😂](attach:Dabc)',
      '[url=https://a.com/Special:Pref😂]',
      '[img]https://a.com/:D😂.png[/img]',
    ];
    for (final text in untouched) {
      expect(DiscuzSmilies.codesIn(text), isEmpty, reason: text);
      expect(DiscuzSmilies.replaceEmoji(text), text);
      expect(DiscuzSmilies.hasReplaceableEmoji(text), isFalse, reason: text);
      expect(
        DiscuzSmilies.removeSurplus('${':D' * 5}\n\n$text'),
        endsWith(text),
      );
    }
    for (final (text, count) in [
      ('```\nx\n```\n:lol:', 1),
      ('~~~ 哈哈 :lol:', 0),
      ('好~~~ :lol:', 1),
      ('  :lol: 两个空格', 1),
      ('段落\n    :lol: 续行', 1),
      ('见 https://a.com/x :lol: `a` :)', 2),
      ('> 引 :lol:\n- 项 :)\n[b]:D[/b] [x] :o', 4),
    ]) {
      expect(DiscuzSmilies.codesIn(text), hasLength(count), reason: text);
    }
    expect(
      DiscuzSmilies.replaceEmoji('😂 `😂` https://a.com/😂 😂'),
      ':lol: `😂` https://a.com/😂 :lol:',
    );
  });

  test('a quoted excerpt counts towards the limit', () {
    final four = ':lol:' * 4;
    expect(DiscuzSmilies.exceedsLimit(':lol: :lol:', quoted: four), isTrue);
    expect(
      DiscuzSmilies.removeSurplus(':lol: 好 :lol:', quoted: four),
      ':lol: 好 ',
    );
  });

  group('preview', () {
    String preview(String markdown, {bool smilies = true}) => _show(
      MarkdownComposeCompiler.compileToContent(
        markdown,
        smilies: smilies,
      ).content,
    );

    test('shows smilies the way the forum will', () {
      expect(preview('好 :lol: **{:2_43:}**'), '好 <9> <43>');
      expect(preview(':)' * 6), '<1><1><1><1><1>:)');
      expect(preview('见 https://a.com/:D 吧:D'), '见 https://a.com/:D 吧<3>');
      expect(preview('`:lol:`'), ':lol:');
      expect(preview('好 :lol:', smilies: false), '好 :lol:');
      expect(preview('| :lol: |\n|---|\n| 甲:) |'), '<9>¶甲<1>');
      expect(preview('正文\n\n    std::out'), isNot(contains('<')));
    });

    test('codes survive compilation to BBCode', () {
      final joined = [for (final s in DiscuzSmilies.all) s.code].join();
      expect(MarkdownComposeCompiler.compileToBbcode(joined).bbcode, joined);
      for (final s in DiscuzSmilies.all) {
        expect(
          MarkdownComposeCompiler.compileToBbcode('甲${s.code}乙').bbcode,
          '甲${s.code}乙',
        );
      }
    });
  });
}
