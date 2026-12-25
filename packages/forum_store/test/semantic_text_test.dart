import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:test/test.dart';

void main() {
  test('the body keeps only what the author wrote', () {
    final content = Content([
      TextBlock([
        const PostRefInline(postId: '9', label: '12#', authorName: 'someone'),
      ]),
      QuoteBlock([
        TextBlock([const TextRun('被引用的话')]),
      ]),
      TextBlock([
        const TextRun('我觉得  这台\u3000'),
        const TextRun('更安静 https://example.com/a?b=1。'),
      ]),
      const NoticeBlock(kind: NoticeKind.blocked, text: '作者被禁止'),
      const CodeBlock(code: 'x = 1'),
    ]);
    expect(semanticContentBody(content), '我觉得 这台 更安静 。\nx = 1');
    expect(semanticBody(' https://example.com/very/long/path '), isEmpty);
    expect(semanticMarkdownBody('## 结论\n> **安静** 最重要'), '结论\n安静 最重要');
  });

  test('long text splits at sentence ends and has a passage limit', () {
    expect(semanticPassages(''), isEmpty);
    expect(semanticPassages('一句话。'), ['一句话。']);
    final sentence = '${'字' * 99}。';
    final passages = semanticPassages(sentence * 5);
    expect(passages.map((p) => p.length), [200, 200, 100]);
    expect(passages.every((p) => p.endsWith('。')), isTrue);
    // Far beyond any ordinary post; only pasted books reach the limit.
    expect(semanticPassages('长' * 24000).join(), '长' * 24000);
    expect(semanticPassages('长' * 50000), hasLength(128));
    // No split may cut a surrogate pair.
    expect(semanticPassages('😀' * 230).join(), '😀' * 230);
  });

  test('long text is embedded with and without its title', () {
    expect(semanticModelTexts('标题', ['一段']), ['标题\n一段']);
    expect(semanticModelTexts('标题', ['']), ['标题']);
    expect(semanticModelTexts('标题', ['甲', '乙']), ['标题\n甲', '甲', '标题\n乙', '乙']);
    expect(semanticModelTexts(' ', ['甲', '乙']), ['甲', '乙']);

    for (final (title, passages) in [
      ('标题', ['甲']),
      ('标题', ['甲', '乙', '丙']),
      ('', ['甲', '乙']),
    ]) {
      final texts = semanticModelTexts(title, passages);
      for (final (vector, text) in texts.indexed) {
        final passage = semanticPassageOf(title, passages, vector);
        expect(text, endsWith(passage!));
      }
      expect(semanticPassageOf(title, passages, texts.length), isNull);
    }
  });

  test('sentences cover the passage in order', () {
    expect(semanticSentences('先说结论。不值！\n再等等 吧'), ['先说结论。', '不值！', '再等等 吧']);
    expect(semanticSentences('没有标点'), ['没有标点']);
    expect(semanticSentences('  '), isEmpty);
  });

  test('fingerprints separate fields and are fixed across releases', () {
    expect(
      semanticFingerprint(['ab', 'c']),
      isNot(semanticFingerprint(['a', 'bc'])),
    );
    expect(semanticFingerprint(['a']), semanticFingerprint(['a']));
    // FNV-1a of a single zero unit, computed independently.
    expect(semanticFingerprint(['']), 'af63bd4c8601b7df');
  });

  test('a thread without content is told from a short but clear one', () {
    Content opening(String text) => Content([
      TextBlock([TextRun(text)]),
    ]);
    expect(semanticSaysLittle('暂出~~', opening('有变动再更新')), isTrue);
    expect(semanticSaysLittle('求助', opening('如图')), isTrue);
    expect(
      semanticSaysLittle('求助', opening('家里路由器放弱电箱，卧室隔两堵墙就没有信号了，怎么办？')),
      isFalse,
    );
    expect(semanticSaysLittle('早上起床突然天旋地转', opening('如题')), isFalse);
    expect(semanticSaysLittle('求助', null), isFalse, reason: '首楼未知时不妄断');
  });
}
