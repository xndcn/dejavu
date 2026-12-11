import 'dart:convert';

import 'package:ai_core/ai_core.dart';
import 'package:test/test.dart';

void main() {
  group('parseStrictJsonObject (§7.1)', () {
    test('accepts plain JSON and fenced ```json blocks with whitespace', () {
      final a = parseStrictJsonObject('  {"verdict":"minor"} \n');
      expect(a.map?['verdict'], 'minor');

      final b = parseStrictJsonObject(
        '```json\n{"verdict":"substantive"}\n```',
      );
      expect(b.map?['verdict'], 'substantive');
    });

    test('rejects surrounding prose or non-object JSON', () {
      expect(parseStrictJsonObject('解释如下：{"a":1}').map, isNull);
      expect(parseStrictJsonObject('[1,2,3]').map, isNull);
      expect(parseStrictJsonObject('').map, isNull);
    });
  });

  group('validateDailyTriageOutput (§7.2)', () {
    final tagMap = <String, String>{
      'T1': '1001',
      'T2': '1002',
      'T3': '1003',
      'T4': '1004',
    };

    test(
      'filters fabricated tags, following tags in cards, single-thread topics, and duplicate topic assignments',
      () {
        final raw = jsonEncode(<String, Object?>{
          'cards': <String>['T1', 'T2', 'T99', 'T3'],
          'topics': <Map<String, Object?>>[
            <String, Object?>{
              'headline': '合成议题甲',
              'threads': <String>['T1', 'T2'],
              'reason': '均讨论同一新款设备实测',
            },
            <String, Object?>{
              'headline': '重复归类议题',
              'threads': <String>[
                'T2',
                'T3',
              ], // T2 already assigned -> only T3 left -> dropped!
              'reason': '测试冲突',
            },
            <String, Object?>{
              'headline': '单帖议题',
              'threads': <String>['T4'],
              'reason': '不足两帖',
            },
          ],
        });

        final res = validateDailyTriageOutput(
          rawText: raw,
          threadIdByTag: tagMap,
          followingTags: const <String>{'T1'},
        );
        expect(res.ok, isTrue);
        // T1 dropped (following), T99 dropped (fabricated)
        expect(res.cardThreadIds, <String>['1002', '1003']);
        // Only topic 1 survives
        expect(res.topics.length, 1);
        expect(res.topics.first.threadIds, <String>['1001', '1002']);
        expect(res.droppedClaims, greaterThanOrEqualTo(4));
      },
    );

    test(
      'records length warning without truncating headline/reason (§7.8)',
      () {
        final longHeadline = '这是一个超过十八个字符的合成议题标题示例测试文本';
        final raw = jsonEncode(<String, Object?>{
          'cards': <String>['T2'],
          'topics': <Map<String, Object?>>[
            <String, Object?>{
              'headline': longHeadline,
              'threads': <String>['T1', 'T2'],
              'reason': '这是一个超过二十四个字的议题归类说明用于测试不截断规则',
            },
          ],
        });
        final res = validateDailyTriageOutput(
          rawText: raw,
          threadIdByTag: tagMap,
        );
        expect(res.topics.first.headline, longHeadline);
        expect(res.lengthWarnings.length, 2);
      },
    );
  });

  group('validateCatchupCardOutput (§7.1–7.8)', () {
    final validFloors = <int>{1, 10, 11, 12, 13, 14};
    final ownText = <int, String>{
      1: '主楼提出合成笔记本续航测试对比',
      10: '实测亮屏可达十二小时且机身不烫',
      11: '高负载下风扇噪声明显偏大',
      12: '续航数据可靠但价格偏高',
      13: '支持十楼的说法续航确实稳',
      14: '同样觉得续航表现超出预期\u0000附带充电功率记录',
    };

    test('passes valid card, recomputes minority strictly (≤ 1/3 rule)', () {
      final raw = jsonEncode(<String, Object?>{
        'verdict': 'substantive',
        'gist': '新楼层补充了十二小时续航实测与风扇噪声反馈',
        'points': <Map<String, Object?>>[
          <String, Object?>{
            'text': '有楼实测亮屏十二小时',
            'floors': <int>[10],
          },
          <String, Object?>{
            'text': '有楼反馈高负载噪声明显',
            'floors': <int>[11],
          },
        ],
        'positions': <Map<String, Object?>>[
          <String, Object?>{
            'stance': '认可续航表现',
            'floors': <int>[10, 13, 14],
            'quote': '实测亮屏可达十二小时',
            'minority':
                true, // Model mistakenly marked true -> code must recompute to false!
          },
          <String, Object?>{
            'stance': '指出噪声短板',
            'floors': <int>[11],
            'quote': '风扇噪声明显偏大',
            'minority': false, // 1 * 3 <= 3 -> code must recompute to true!
          },
        ],
        'turn': '楼主后续补充了完整测试表格',
        'jump_to': 10,
      });

      final res = validateCatchupCardOutput(
        rawText: raw,
        validFloors: validFloors,
        ownTextByFloor: ownText,
        fallbackJumpFloor: 10,
      );
      expect(res.ok, isTrue);
      expect(res.verdict, 'substantive');
      expect(res.points.length, 2);
      expect(res.positions.length, 2);
      expect(res.positions[0].minority, isFalse);
      expect(res.positions[1].minority, isTrue);
      expect(res.jumpToFloor, 10);
      expect(res.droppedClaims, 0);
    });

    test(
      'drops invalid floors, non-verbatim quotes, cross-quote splices, and falls back jump_to & verdict',
      () {
        final raw = jsonEncode(<String, Object?>{
          'verdict': 'amazing', // invalid -> minor + dropped
          'gist': '新楼讨论续航 [T9] [#999] 很热闹',
          'points': <Map<String, Object?>>[
            <String, Object?>{
              'text': '合法要点',
              'floors': <int>[10],
            },
            <String, Object?>{
              'text': '虚构楼层要点',
              'floors': <int>[99],
            },
          ],
          'positions': <Map<String, Object?>>[
            <String, Object?>{
              'stance': '改写原话',
              'floors': <int>[10],
              'quote': '续航特别好可以十二小时', // paraphrased, not verbatim -> dropped
              'minority': false,
            },
            <String, Object?>{
              'stance': '跨引用拼接',
              'floors': <int>[14],
              'quote': '超出预期附带充电', // crosses \u0000 boundary -> dropped
              'minority': false,
            },
            <String, Object?>{
              'stance': '含占位符',
              'floors': <int>[14],
              'quote': '〔引 #10〕超出预期',
              'minority': false,
            },
            <String, Object?>{
              'stance': '唯一合法立场',
              'floors': <int>[11],
              'quote': '高负载下风扇噪声明显偏大',
              'minority':
                  true, // single remaining position -> minority forced false
            },
          ],
          'turn': null,
          'jump_to': 888, // invalid -> fallback to 10
        });

        final res = validateCatchupCardOutput(
          rawText: raw,
          validFloors: validFloors,
          ownTextByFloor: ownText,
          fallbackJumpFloor: 10,
        );
        expect(res.ok, isTrue);
        expect(res.verdict, 'minor');
        expect(res.gist, isNot(contains('[T9]')));
        expect(res.gist, isNot(contains('[#999]')));
        expect(res.gist, contains('新楼讨论续航'));
        expect(res.points.length, 1);
        // Only 1 position survived verbatim quote checks -> cleared per §6.1 rule 5 (>=2 distinct stances).
        expect(res.positions, isEmpty);
        expect(res.jumpToFloor, 10);
        expect(res.droppedClaims, greaterThanOrEqualTo(7));
      },
    );

    test('clears points/positions when verdict is none', () {
      final raw = jsonEncode(<String, Object?>{
        'verdict': 'none',
        'gist': '新楼层以闲聊为主',
        'points': <Map<String, Object?>>[
          <String, Object?>{
            'text': '多余要点',
            'floors': <int>[10],
          },
        ],
        'positions': <Map<String, Object?>>[],
        'turn': '多余转折',
        'jump_to': 10,
      });
      final res = validateCatchupCardOutput(
        rawText: raw,
        validFloors: validFloors,
        ownTextByFloor: ownText,
        fallbackJumpFloor: 10,
      );
      expect(res.ok, isTrue);
      expect(res.points, isEmpty);
      expect(res.positions, isEmpty);
      expect(res.turn, isNull);
    });
  });

  group('validateDayRecapOutput (§7.2, §7.4)', () {
    final readRefs = <String, RecapReadRefInput>{
      'R1': const RecapReadRefInput(
        ref: 'R1',
        threadId: 't1',
        boardId: '2',
        title: '合成阅读帖',
        afterReplies: 6,
        readCursorFloor: 10,
        validFloors: <int>{11, 12, 13},
        fallbackJumpFloor: 11,
      ),
    };
    final missedRefs = <String, RecapMissedRefInput>{
      'M1': const RecapMissedRefInput(
        ref: 'M1',
        threadId: 't2',
        boardId: '2',
        title: '有摘录错过帖',
        replyCount: 40,
        dayReplies: 20,
        hasExcerpts: true,
        validFloors: <int>{1, 5, 8},
        cardSeen: true,
      ),
      'M2': const RecapMissedRefInput(
        ref: 'M2',
        threadId: 't3',
        boardId: '2',
        title: '仅标题错过帖',
        replyCount: 15,
        dayReplies: 15,
        hasExcerpts: false,
      ),
    };

    test(
      'strips floor refs from title_only missed items, rewrites evidence, drops fabricated refs',
      () {
        final raw = jsonEncode(<String, Object?>{
          'day_line': '上午看了 [R1]，也涉及 [R99] 的讨论',
          'read_updates': <Map<String, Object?>>[
            <String, Object?>{
              'ref': 'R1',
              'verdict': 'substantive',
              'after': '后来有新进展 [R1#12] 与虚构 [R1#99]',
              'jump_to': 99,
            },
            <String, Object?>{
              'ref': 'R88',
              'verdict': 'minor',
              'after': '不存在的足迹',
              'jump_to': 2,
            },
          ],
          'missed': <Map<String, Object?>>[
            <String, Object?>{
              'ref': 'M1',
              'evidence': 'read',
              'why': '与 [R1] 相关',
              'angle': '讨论实测对比 [M1#5]',
            },
            <String, Object?>{
              'ref': 'M2',
              'evidence': 'read', // lied -> must be rewritten to title_only!
              'why': '跟 [R1] 同版块 [M2#3]',
              'angle': '据标题讨论电池寿命 #7',
            },
          ],
          'tomorrow': <Map<String, Object?>>[
            <String, Object?>{'ref': 'R1', 'text': '楼主称明日更新 [R1#13]'},
            <String, Object?>{
              'ref': 'M2', // title_only -> must be dropped!
              'text': '据标题可能继续讨论',
            },
          ],
        });

        final res = validateDayRecapOutput(
          rawText: raw,
          readRefs: readRefs,
          missedRefs: missedRefs,
        );
        expect(res.ok, isTrue);
        expect(res.dayLine, contains('[R1]'));
        expect(res.dayLine, isNot(contains('[R99]')));

        expect(res.readUpdates.length, 1);
        expect(res.readUpdates.first.after, contains('[R1#12]'));
        expect(res.readUpdates.first.after, isNot(contains('[R1#99]')));
        expect(res.readUpdates.first.jumpToFloor, 11); // fell back to 11

        expect(res.missed.length, 2);
        expect(res.missed[0].evidence, 'read');
        expect(res.missed[0].cardSeen, isTrue);
        expect(res.missed[1].evidence, 'title_only');
        expect(res.missed[1].why, isNot(contains('#3')));
        expect(res.missed[1].angle, isNot(contains('#7')));

        expect(res.tomorrow.length, 1);
        expect(res.tomorrow.first.ref, 'R1');
        expect(res.tomorrow.first.jumpToFloor, 13);
        expect(res.droppedClaims, greaterThanOrEqualTo(5));
      },
    );

    test('drops tomorrow referencing quiet footprint R# with no excerpts', () {
      final refs = <String, RecapReadRefInput>{
        'R2': const RecapReadRefInput(
          ref: 'R2',
          threadId: 't2',
          boardId: '2',
          title: '安静足迹',
          afterReplies: 0,
          validFloors: <int>{},
        ),
      };
      final raw = jsonEncode(<String, Object?>{
        'day_line': '读了 [R2]',
        'read_updates': const <Object?>[],
        'missed': const <Object?>[],
        'tomorrow': <Map<String, Object?>>[
          <String, Object?>{'ref': 'R2', 'text': '可能会继续更新'},
        ],
      });
      final res = validateDayRecapOutput(
        rawText: raw,
        readRefs: refs,
        missedRefs: const <String, RecapMissedRefInput>{},
      );
      expect(res.ok, isTrue);
      expect(res.tomorrow, isEmpty);
      expect(res.droppedClaims, greaterThanOrEqualTo(1));
    });
  });
}
