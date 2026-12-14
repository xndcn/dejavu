import 'dart:convert';
import 'dart:math';

import 'package:ai_core/ai_core.dart';
import 'package:test/test.dart';

void main() {
  for (final document in [
    {
      'pulse': '早安 "引言" \\ { [🌥️]}',
      'follow_updates': [
        {'ref': 'T2', 'update': '更新[T2#3]', 'jump_floor': 3},
      ],
      'quiet_follows': ['T1', 'T21'],
      'lead_stories': [
        {
          'kicker': '新鲜',
          'headline': '标题',
          'tag': '社区热点',
          'is_update': false,
          'threads': ['T1'],
          'prose': '第一行\n第二行[T1#2]',
          'takeaway': '摘录',
          'sides': [
            {'label': '观点', 'view': '甲'},
          ],
          'picks': [
            {'ref': 'T1', 'label': '证据', 'jump_floor': 12},
          ],
        },
      ],
      'quick_scan': [
        {'ref': 'T2', 'tag': '讨论', 'one_liner': '速览', 'jump_floor': 2},
      ],
      'serendipity': [
        {'ref': 'T3', 'angle': '角度', 'why_outside': '破茧', 'jump_floor': 1},
      ],
    },
    {
      'journal_title': '昨日',
      'journal_prose': '正文 [R1#3]',
      'day_line': '短评',
      'closures': [
        {
          'ref': 'R1',
          'badge': '方案',
          'verdict': 'substantive',
          'conclusion': '结论',
          'jump_floor': 2,
        },
      ],
      'worth_picking_up': [
        {
          'ref': 'M1',
          'slot': 'related',
          'evidence': 'title_only',
          'reason': '兴趣',
          'hook': '据标题',
          'jump_floor': null,
        },
      ],
      'tomorrow': [
        {'ref': 'R1', 'text': '下文'},
      ],
      'dream_proposals': [
        {'action': 'add_quest', 'label': '旅行', 'because': '证据', 'ttl_days': 7},
      ],
    },
  ]) {
    test('every prefix and seeded random chunks: ${document.keys.first}', () {
      final raw = const JsonEncoder.withIndent('  ').convert(document);
      final random = Random(42339);
      for (final maxSize in [1, 7, 19]) {
        var end = 0;
        while (end < raw.length) {
          end = min(raw.length, end + 1 + random.nextInt(maxSize));
          final result = parsePartialJsonObject(raw.substring(0, end));
          expect(result.value, isNotNull, reason: 'offset $end');
          expect(result.isComplete, end == raw.length);
          void checkKeys(Object? item, Object? template) {
            if (item is Map<String, dynamic> &&
                template is Map<String, dynamic>) {
              for (final key in item.keys) {
                expect(template.containsKey(key), isTrue, reason: '$end: $key');
                checkKeys(item[key], template[key]);
              }
            } else if (item is List<Object?> && template is List<Object?>) {
              for (var i = 0; i < item.length; i++) {
                checkKeys(item[i], template[i]);
              }
            }
          }

          checkKeys(result.value, document);
          if (result.isComplete) {
            expect(result.value, jsonDecode(raw));
            expect(result.closedTopLevelKeys, document.keys.toSet());
            expect(result.activeTopLevelKey, isNull);
          }
        }
      }
    });
  }

  test('fences, quoted controls, escapes and formatting whitespace', () {
    expect(parsePartialJsonObject('说明').value, isNull);
    const raw = '{\n  "k":"a\nb\rc\td\u0001"\n}';
    expect(escapeJsonStringControls(raw), '{\n  "k":"a\\nb\\rc\\td\\u0001"\n}');
    for (final suffix in ['', '\n```']) {
      final result = parsePartialJsonObject('先说明\n```json\n$raw$suffix');
      expect(result.value, {'k': 'a\nb\rc\td\u0001'});
      expect(result.isComplete, isTrue);
    }
    for (final tail in [r'\', r'\u', r'\u12', r'\u123']) {
      final result = parsePartialJsonObject('{"pulse":"内容$tail');
      expect(result.value, {'pulse': '内容'});
      expect(result.activeTopLevelKey, 'pulse');
    }
    expect(parsePartialJsonObject(r'{"a":"\u4f60\"\\末').value, {'a': '你"\\末'});
    expect(parsePartialJsonObject(r'{"a":"\x"}').value, isNull);
    expect(parsePartialJsonObject('{[').value, isNull);
  });

  test(
    'dangling keys and scalars never escape, nested array counts are stable',
    () {
      for (final tail in [
        '',
        '"lead_',
        '"lead_stories":',
        for (final token in ['tru', 'fal', 'nu', '-', '12.', '1e+'])
          '"x":$token',
      ]) {
        final result = parsePartialJsonObject('{"pulse":"ok",$tail');
        expect(result.value, {'pulse': 'ok'});
        expect(result.closedTopLevelKeys, {'pulse'});
      }
      final result = parsePartialJsonObject(
        '{"pulse":"a","lead_stories":[{"t":[1,2]}, {"t":["a',
      );
      expect(result.activeTopLevelKey, 'lead_stories');
      expect(result.closedArrayCounts, {'lead_stories': 1});
      expect(result.closedTopLevelKeys, {'pulse'});
      expect(result.value?['lead_stories'], [
        {
          't': [1, 2],
        },
        {
          't': ['a'],
        },
      ]);
      expect(
        parsePartialJsonObject(
          '{"a":[true,null,"x",1.5e-2,12',
        ).closedArrayCounts,
        {'a': 4},
      );
      expect(parsePartialJsonObject('{"a":[[],{},').closedArrayCounts, {
        'a': 2,
      });
    },
  );

  test('throttle, duplicate suppression, final flush and tool reset', () async {
    var now = DateTime.utc(2026);
    final seen = <String>[];
    final decoder = StructuredJsonStreamDecoder<String>(
      clock: () => now,
      preview: (r) => r.value?['pulse'] as String?,
      onPartial: seen.add,
    );
    decoder.add('');
    decoder.add('前导');
    decoder.add('{"pulse":"忽略');
    decoder.reset();
    decoder.add('{"pulse":"今');
    decoder.add('日');
    expect(seen, ['今']);
    now = now.add(const Duration(milliseconds: 41));
    decoder.add('风');
    expect(seen, ['今', '今日风']);
    decoder.add('"');
    decoder.flush();
    decoder.add('}');
    await decoder.track(Future.value(1));
    decoder.flush();
    expect(seen, ['今', '今日风']);
    decoder.add('{"pulse":"新');
    decoder.add('稿');
    await Future<void>.delayed(const Duration(milliseconds: 65));
    expect(seen.last, '新稿');
    decoder.reset();
    decoder.add('{');
    decoder.flush();
    decoder.reset();
  });
}
