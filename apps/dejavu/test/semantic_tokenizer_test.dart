import 'package:dejavu/core/semantic/tokenizer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const vocabulary = [
    '[PAD]', '[UNK]', '[CLS]', '[SEP]', // 0-3
    '空', '调', '。', 'iphone', 'think', '##pad', '16', '-', '”', // 4-12
  ];
  List<int> encode(String text, {int max = 256}) =>
      WordPieceTokenizer(vocabulary, maxLength: max).encode(text);

  test('splits ideographs, punctuation and word pieces', () {
    expect(encode('空调。'), [2, 4, 5, 6, 3]);
    expect(encode('iPhone 16'), [2, 7, 10, 3], reason: '大写先转小写');
    expect(encode('空ThinkPad-16”'), [2, 4, 8, 9, 11, 10, 12, 3]);
    expect(encode('thinkpadx 空'), [2, 1, 4, 3], reason: '整词未知');
    expect(encode('a' * 101), [2, 1, 3]);
  });

  test('ignores control characters and any kind of space', () {
    expect(encode('空\u200b调\u0000\ufffd'), [2, 4, 5, 3]);
    expect(encode(' 空\u3000\t调\u00a0\n'), [2, 4, 5, 3]);
    expect(encode(''), [2, 3]);
  });

  test('truncation keeps the end marker', () {
    expect(encode('空调' * 10, max: 6), [2, 4, 5, 4, 5, 3]);
    expect(encode('空 thinkpad', max: 4), [2, 4, 8, 3]);
  });

  test('parses ids from line numbers and requires the markers', () {
    final parsed = WordPieceTokenizer.parse('${vocabulary.join('\n')}\n');
    expect(parsed.encode('空'), [2, 4, 3]);
    expect(() => WordPieceTokenizer(['空']), throwsFormatException);
  });
}
