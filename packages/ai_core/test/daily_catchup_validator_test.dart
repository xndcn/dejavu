import 'dart:convert';

import 'package:ai_core/ai_core.dart';
import 'package:test/test.dart';

void main() {
  group('multi-source shorts', () {
    final refs = {
      for (var i = 1; i <= 6; i++)
        'T$i': BriefThreadInputMeta(
          ref: 'T$i',
          threadId: 'tid$i',
          boardId: '2',
          title: '主题$i',
          following: false,
          isNewInWindow: i <= 3,
          previouslyCoveredToday: i == 6,
          validFloors: {1, 2},
          postIdByFloor: {1: 'op$i', 2: 'reply$i'},
        ),
    };
    test('preview, archive, entry points and per-thread coverage agree', () {
      final raw = jsonEncode({
        'pulse': '工具与观察',
        'fresh_threads': [
          {
            'ref': 'T1',
            'threads': ['T1', 'T2', 'T2'],
            'gist': '条件甲[T1#1]，条件乙[T2#2]',
          },
          {'ref': 'T2', 'gist': '重复[T2#1]'},
        ],
        'serendipity': [
          {
            'ref': 'T4',
            'threads': ['T4', 'T5'],
            'angle': '清晨[T4#1]，傍晚[T5#2]',
            'topic': '观察',
          },
          {
            'ref': 'T5',
            'threads': ['T5'],
            'angle': '重复[T5#2]',
          },
        ],
      });
      final result = validateDailyBriefOutput(rawText: raw, threadsByRef: refs);
      expect(result.droppedClaims, 0);
      final brief = result.brief!;
      for (final b in [
        brief,
        previewDailyBriefPartial(
          partial: parsePartialJsonObject(raw),
          threadsByRef: refs,
        )!,
        CatchupBriefEdition.fromJson(
          jsonDecode(jsonEncode(brief.toJson())) as Map<String, dynamic>,
        ),
      ]) {
        expect(b.scanCount, 1);
        expect(b.freshThreads.single.related.single.jumpPostId, 'reply2');
        expect(b.serendipity.single.related.single.jumpPostId, 'reply5');
        expect(b.featuredByTid, {
          'tid1': '新帖首发',
          'tid2': '新帖首发',
          'tid4': '破茧',
          'tid5': '破茧',
        });
      }
      final catchup = DailyCatchupPayload(
        editions: [
          CatchupEdition(
            id: 'ed',
            fromMs: 1,
            toMs: 2,
            createdAtMs: 2,
            kind: 'brief',
            brief: brief,
          ),
        ],
      );
      expect(catchup.cardSeenThreadIds, brief.featuredByTid.keys.toSet());
      expect(
        extractGistsFromDailyArtifact(
          LivingArtifact(
            siteId: '4d4y',
            id: 'daily:2026-12-12',
            kind: LivingArtifactKind.daily,
            title: '日报',
            createdAtMs: 2,
            updatedAtMs: 2,
            payload: LivingArtifactPayload(catchup: catchup),
          ),
        ),
        isEmpty,
      );
    });
    test(
      'reject padding, false floors, old fresh entries and previously covered surprises',
      () {
        for (final (field, key) in [
          ('fresh_threads', 'gist'),
          ('serendipity', 'angle'),
        ]) {
          for (final (other, copy) in [
            ('T2', '只有主帖[T1#1]'),
            ('T2', '甲[T1#1]乙[T2#99]'),
            ('T2', '甲[T1#1]乙[T2]'),
            ('T6', '甲[T1#1]乙[T6#1]'),
            if (field == 'fresh_threads') ('T5', '甲[T1#1]乙[T5#1]'),
          ]) {
            final result = validateDailyBriefOutput(
              rawText: jsonEncode({
                'pulse': '暂无',
                field: [
                  {
                    'ref': 'T1',
                    'threads': ['T1', other],
                    key: copy,
                  },
                ],
              }),
              threadsByRef: refs,
              isDelta: true,
            );
            expect(result.brief!.featuredByTid, isEmpty);
            expect(result.droppedClaims, greaterThan(0));
          }
        }
      },
    );
    test('legacy missing array infers only verified inline references', () {
      final b = validateDailyBriefOutput(
        rawText:
            '{"fresh_threads":[{"ref":"T1","gist":"主[T1#1]补[T2#1]对照[T3#2]"}]}',
        threadsByRef: refs,
      ).brief!;
      expect(b.freshThreads.single.threadIds, ['tid1', 'tid2', 'tid3']);
    });
  });

  test('no eligible new floor keeps the directory but rejects stale jumps', () {
    final result = validateDailyBriefOutput(
      rawText: jsonEncode({
        'pulse': '暂无新进展',
        'follow_updates': [
          {'ref': 'T1', 'update': '重复 [T1#18]', 'jump_floor': 18},
        ],
        'quiet_follows': ['T1'],
        'quick_scan': [
          {'ref': 'T2', 'one_liner': '重复 [T2#19]', 'jump_floor': 19},
        ],
      }),
      threadsByRef: {
        for (final id in ['T1', 'T2'])
          id: BriefThreadInputMeta(
            ref: id,
            threadId: id,
            boardId: '2',
            title: '旧话题',
            following: id == 'T1',
            previouslyCoveredToday: true,
            coveredMaxFloor: 19,
            fallbackJumpFloor: 19,
          ),
      },
      isDelta: true,
    );
    expect(result.brief!.followUpdates, isEmpty);
    expect(result.brief!.quickScan, isEmpty);
    expect(result.brief!.quietFollowRefs.single.ref, 'T1');
    expect(result.brief!.threadRefs, hasLength(2));
    expect(result.droppedClaims, greaterThan(0));
  });

  test(
    'fresh prose survives long copy and missing inline chips, never invented evidence',
    () {
      const metas = {
        'T14': BriefThreadInputMeta(
          ref: 'T14',
          threadId: '14',
          boardId: '2',
          title: '新帖',
          following: false,
          isNewInWindow: true,
          validFloors: {1},
          fallbackJumpFloor: 1,
          postIdByFloor: {1: 'op'},
        ),
      };
      for (final (gist, warn) in [
        ('${'甲' * 45} [T14#1]', false),
        ('${'乙' * 46} [T14#1]', true),
        ('主楼摘要 [T14]', true),
        ('主楼摘要', true),
      ]) {
        final raw = jsonEncode({
          'fresh_threads': [
            {'ref': 'T14', 'gist': gist},
          ],
        });
        final result = validateDailyBriefOutput(
          rawText: raw,
          threadsByRef: metas,
        );
        expect(result.droppedClaims, 0, reason: gist);
        expect(result.lengthWarnings.isNotEmpty, warn);
        final item = result.brief!.freshThreads.single;
        expect(item.gist, gist);
        expect(item.jumpFloor, 1);
        expect(item.jumpPostId, 'op');
        expect(
          previewDailyBriefPartial(
            partial: parsePartialJsonObject(raw),
            threadsByRef: metas,
          )!.freshThreads.single.gist,
          gist,
        );
      }
      for (final gist in ['[T14#1]', '冒用 [T99#1]', '错楼 [T14#4]']) {
        final result = validateDailyBriefOutput(
          rawText: jsonEncode({
            'pulse': '今日',
            'fresh_threads': [
              {'ref': 'T14', 'gist': gist},
            ],
          }),
          threadsByRef: metas,
        );
        expect(result.brief?.freshThreads ?? [], isEmpty);
        expect(result.droppedClaims, greaterThan(0));
      }
    },
  );

  test(
    'fresh summaries validate OP evidence, slots, jumps and progressive refs',
    () {
      final metas = {
        for (var i = 1; i <= 11; i++)
          'T$i': BriefThreadInputMeta(
            ref: 'T$i',
            threadId: '$i',
            boardId: '2',
            title: '新帖',
            following: i == 3,
            isNewInWindow: i != 1,
            validFloors: {1, 2},
            postIdByFloor: {1: 'op$i'},
            totalReplies: 3,
            fallbackJumpFloor: 2,
          ),
      };
      final result = validateDailyBriefOutput(
        rawText: jsonEncode({
          'lead_stories': [
            {
              'headline': '头条',
              'threads': ['T2'],
              'prose': '实测 [T2#1]',
            },
          ],
          'follow_updates': [
            {'ref': 'T3', 'update': '进展 [T3#2]'},
          ],
          'fresh_threads': [
            {'ref': 'T11', 'gist': '无效 [T11#99]'},
            for (final i in [1, 2, 3, 4, 4, 5, 6, 7, 8, 9, 10])
              {
                'ref': 'T$i',
                'tag': '实测',
                'gist': '结果 [T$i#1][I9]',
                'jump_floor': i == 5 ? 2 : 90,
              },
          ],
          'quick_scan': [
            {'ref': 'T4', 'one_liner': '重复'},
            {'ref': 'T1', 'one_liner': '新回 [T1#2]'},
          ],
        }),
        threadsByRef: metas,
      );
      final fresh = result.brief!.freshThreads;
      expect(fresh.map((e) => e.threadId), ['4', '5', '6', '7', '8']);
      expect(fresh.first.gist, '结果 [T4#1]');
      expect(fresh.first.jumpFloor, 1);
      expect(fresh.first.jumpPostId, 'op4');
      expect(fresh.first.replyCount, 3);
      expect(fresh[1].jumpFloor, 2);
      expect(result.brief!.quickScan.single.ref, 'T1');
      expect(
        validateDailyBriefOutput(
          rawText: '{"pulse":"无变化"}',
          isDelta: true,
          threadsByRef: metas,
        ).brief!.freshThreads,
        isEmpty,
      );
      CatchupBriefEdition? preview(String value) => previewDailyBriefPartial(
        partial: parsePartialJsonObject(value),
        threadsByRef: metas,
      );
      expect(preview('{"fresh_threads":[{"gist":"工具","ref":"T1'), isNull);
      expect(
        preview(
          '{"fresh_threads":[{"ref":"T4","gist":"无引用"}]}',
        )!.freshThreads.single.gist,
        '无引用',
      );
      expect(
        validateDailyBriefOutput(
          rawText: '{"pulse":"续刊","fresh_threads":"坏数组"}',
          isDelta: true,
          threadsByRef: metas,
        ).ok,
        isFalse,
      );
      expect(
        preview(
          '{"fresh_threads":[{"ref":"T4","gist":"工具 [T4#',
        )!.freshThreads.single.gist,
        '工具',
      );
      expect(
        preview(
          '{"fresh_threads":[{"ref":"T4","gist":"工具 [T4#1]"}',
        )!.freshThreads.single.gist,
        '工具 [T4#1]',
      );
    },
  );

  test(
    'brief image evidence survives JSON and is optional in old editions',
    () {
      const legacy = CatchupBriefEdition(pulse: '简报');
      expect(legacy.toJson(), isNot(contains('imageRefs')));
      expect(CatchupBriefEdition.fromJson(legacy.toJson()).imageRefs, isEmpty);
      expect(
        CatchupBriefEdition.fromJson({'imageRefs': 'invalid'}).imageRefs,
        isEmpty,
      );
      final source = AiCitationCollector().registerImage(
        imageKey: 'error',
        imageUrl: 'https://example.org/error.jpg',
        threadId: 'a',
        postId: 'p1',
        floor: 1,
        index: 1,
        label: '截图',
        excerpt: 'E702',
      );
      final brief = CatchupBriefEdition(
        pulse: '截图 [I1]',
        imageRefs: {'I1': source},
      );
      final decoded = CatchupBriefEdition.fromJson(
        jsonDecode(jsonEncode(brief.toJson())) as Map<String, dynamic>,
      );
      expect(decoded.imageRefs['I1']!.toJson(), source.toJson());
    },
  );

  test('preview and final brief only trust visible registered images', () {
    const threads = {
      'T1': BriefThreadInputMeta(
        ref: 'T1',
        threadId: 'a',
        boardId: '2',
        title: '求助',
        following: false,
        validFloors: {1},
      ),
    };
    final collector = AiCitationCollector();
    for (final (index, tid) in ['a', 'a', 'hidden'].indexed) {
      collector.registerImage(
        imageKey: 'img$index',
        imageUrl: 'https://example.org/$index.jpg',
        threadId: tid,
        postId: 'p$tid',
        floor: 1,
        index: index + 1,
        label: '图',
        excerpt: '图文',
      );
    }
    const raw =
        '{"lead_stories":[{"threads":["T1"],"headline":"求助",'
        '"prose":"只读[i1][I9]，截图[T1#1]","takeaway":"待核[I3]",'
        '"sides":[{"label":"甲","view":"推测[I9]"}]}]}';
    final result = validateDailyBriefOutput(
      rawText: raw,
      threadsByRef: threads,
      imageRefs: collector.byKey,
    );
    final preview = previewDailyBriefPartial(
      partial: parsePartialJsonObject(raw),
      threadsByRef: threads,
      imageRefs: collector.byKey,
    )!;
    expect(result.ok, isTrue);
    expect(result.droppedClaims, 3);
    for (final brief in [preview, result.brief!]) {
      expect(brief.imageRefs.keys, ['I1', 'I2']);
      expect(brief.leadStories.single.prose, '只读[I1]，截图[T1#1]');
      expect(brief.droppedClaims, 3);
      expect(brief.droppedReasons, contains('lead.prose 引用了不存在的图片编号 [I9]'));
    }
    expect(preview.leadStories.single.takeaway, isEmpty);
    expect(preview.leadStories.single.sides, isEmpty);
    expect(result.brief!.leadStories.single.takeaway, '待核');
    expect(result.brief!.leadStories.single.sides.single.view, '推测');
  });

  test(
    'final publication rejects object-valued copy and trailing text after a fence',
    () {
      expect(
        validateDayRecapOutput(
          rawText: '{"day_line":{"error":"upstream"}}',
          readRefs: const {},
          missedRefs: const {},
        ).ok,
        isFalse,
      );
      expect(
        validateDailyBriefOutput(
          rawText: '{"pulse":["error"]}',
          threadsByRef: const {},
          isDelta: true,
        ).ok,
        isFalse,
      );
      expect(
        parseStrictJsonObject('```json\n{"x":true}\n``` extra').map,
        isNull,
      );
    },
  );
  test(
    'preview crops unfinished citations and never substitutes for strict parsing',
    () {
      for (final fragment in [
        '[',
        '[T',
        '[T1#',
        '[I',
        '[i1',
        '[R2#7',
        '[M2#17楼',
      ]) {
        expect(stripTrailingIncompleteCitation('正文[T1]$fragment'), '正文[T1]');
      }
      expect(stripTrailingIncompleteCitation('正文[T1#2]'), '正文[T1#2]');
      expect(stripTrailingIncompleteCitation('正文[其他'), '正文[其他');
      expect(parseStrictJsonObject('{"k":"a\nb"}').map?['k'], 'a\nb');
      const refs = {
        'T1': BriefThreadInputMeta(
          ref: 'T1',
          threadId: 'a',
          boardId: '2',
          title: '标题',
          following: true,
          validFloors: {1},
        ),
      };
      CatchupBriefEdition? preview(String raw) => previewDailyBriefPartial(
        partial: parsePartialJsonObject(raw),
        threadsByRef: refs,
      );
      expect(preview('{"pulse":"[T'), isNull);
      expect(preview('{"pulse":"今[T1#')?.pulse, '今');
      expect(preview('{"quiet_follows":["T1'), isNull);
      expect(preview('{"quick_scan":[{"one_liner":"尚未确认帖子","ref":"T1'), isNull);
      expect(preview('{"lead_stories":[{"headline":"只有标题"}]}'), isNull);
      expect(
        preview('{"quiet_follows":["T1"')?.quietFollowRefs.single.threadId,
        'a',
      );
      expect(
        preview(
          '{"follow_updates":[{"ref":"T9","update":"假"}],"lead_stories":[{"headline":""',
        ),
        isNull,
      );
      const head = '{"lead_stories":[{"headline":"新进展"';
      expect(preview(head)?.leadStories.single.headline, '新进展');
      expect(
        preview('$head,"threads":["T1')?.leadStories.single.threadIds,
        isEmpty,
      );
      expect(preview('$head,"threads":["T1"')?.leadStories.single.threadIds, [
        'a',
      ]);
      const draft = '$head,"threads":["T1"],"prose":"上文[T1#';
      expect(preview(draft)?.leadStories.single.prose, '上文');
      expect(preview(draft)?.leadStories.single.picks, isEmpty);
      expect(
        validateDailyBriefOutput(rawText: draft, threadsByRef: refs).ok,
        isFalse,
      );
      expect(
        validateDailyBriefOutput(rawText: '$head}]}', threadsByRef: refs).ok,
        isFalse,
      );
      final brief = preview(
        '${draft}1]","takeaway":"论点[T9]","sides":[{"label":"甲","view":"观点[T1#9]"}],"picks":[{"ref":"T1","label":"看点","jump_floor":1}]}],'
        '"quick_scan":[{"ref":"T1","one_liner":"一句"}],"serendipity":[{"ref":"T1","angle":"意外"}]}',
      )!;
      expect(brief.leadStories.single.takeaway, isEmpty);
      expect(brief.leadStories.single.sides, isEmpty);
      expect(brief.leadStories.single.picks.single.label, '看点');
      expect(brief.quickScan.single.oneLiner, '一句');
      expect(brief.serendipity.single.angle, '意外');
    },
  );

  test(
    'recap subtitles keep topics, omit navigation filler and leave prose intact',
    () {
      const reads = {
        'R1': RecapReadRefInput(
          ref: 'R1',
          threadId: 'a',
          boardId: '2',
          title: '原片存储',
          afterReplies: 3,
          validFloors: {4},
        ),
      };
      const prose = '原片存储帖里又有人问起了噪音[R1#4]。';
      for (final (title, expected) in [
        ('在阅读与切换之间', ''),
        ('在浏览和停留之间', ''),
        ('昨日手账', ''),
        ('在本地与云端之间', '在本地与云端之间'),
        ('原片放哪儿 [R1#4]', '原片放哪儿'),
        ('原片存储：四盘位和双盘位究竟应该选哪一个', ''),
        ('', ''),
      ]) {
        final raw = jsonEncode({
          'journal_title': title,
          'journal_prose': prose,
        });
        final preview = previewDayRecapPartial(
          partial: parsePartialJsonObject(raw),
          readRefs: reads,
          missedRefs: const {},
        )!;
        final result = validateDayRecapOutput(
          rawText: raw,
          readRefs: reads,
          missedRefs: const {},
        );
        expect(result.ok, isTrue);
        expect(preview.journalTitle, expected, reason: title);
        expect(result.journalTitle, expected, reason: title);
        expect(result.journalProse, prose);
        expect(result.dayLine, expected);
      }
    },
  );

  test('recap preview contains grounded rows and never actionable memory', () {
    const reads = {
      'R1': RecapReadRefInput(
        ref: 'R1',
        threadId: 'a',
        boardId: '2',
        title: '已读',
        afterReplies: 4,
        validFloors: {1},
      ),
    };
    const missed = {
      'M1': RecapMissedRefInput(
        ref: 'M1',
        threadId: 'b',
        boardId: '2',
        title: '补看',
        replyCount: 2,
        hasExcerpts: false,
      ),
    };
    DayRecap? preview(String raw) => previewDayRecapPartial(
      partial: parsePartialJsonObject(raw),
      readRefs: reads,
      missedRefs: missed,
    );
    expect(preview('{"dream_proposals":[{"label":"提议"}]}'), isNull);
    expect(
      validateDayRecapOutput(
        rawText: '{}',
        readRefs: reads,
        missedRefs: missed,
      ).ok,
      isFalse,
    );
    expect(preview('{"diary_title":"昨","diary":"正文[R1#')?.journalProse, '正文');
    const raw =
        '{"day_line":"昨天","journal_title":"回忆","journal_prose":"内容[R1#1]",'
        '"closures":[{"ref":"R1","conclusion":"结果[R1#"},{"ref":"R9","conclusion":"错"}],'
        '"worth_picking_up":[{"ref":"M1","hook":"据标题[M1#7]"}],'
        '"memory_proposals":[{"label":"提议","because":"说明"}]}';
    final partial = preview(raw)!;
    expect(partial.readUpdates.single.after, '结果');
    expect(partial.missed.single.angle, isNot(contains('#7')));
    expect(
      validateDayRecapOutput(
        rawText: raw,
        readRefs: reads,
        missedRefs: missed,
      ).dreamProposals.single.label,
      '提议',
    );
    expect(partial.dreamProposals, isEmpty);
    expect(
      validateDayRecapOutput(
        rawText: raw,
        readRefs: reads,
        missedRefs: missed,
      ).journalProse,
      '内容[R1#1]',
    );
  });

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

  group('validateDailyBriefOutput & validateDreamMemoryOutput', () {
    test(
      'verified fusion claims both follow slots and fills a missing pick',
      () {
        final refs = {
          for (final i in [1, 2])
            'T$i': BriefThreadInputMeta(
              ref: 'T$i',
              threadId: 't$i',
              boardId: '2',
              title: '方案$i',
              following: true,
              readCursorFloor: 2,
              validFloors: {3, 4},
              postIdByFloor: {3: 'p${i}3', 4: 'p${i}4'},
            ),
        };
        ValidatedBriefResult run(String citation) => validateDailyBriefOutput(
          threadsByRef: refs,
          isDelta: true,
          rawText: jsonEncode({
            'follow_updates': [
              {'ref': 'T1', 'update': '省力 [T1#3]', 'jump_floor': 3},
            ],
            'quiet_follows': ['T2'],
            'lead_stories': [
              {
                'threads': ['T1', 'T2'],
                'headline': '取舍',
                'prose': '一款省力 [T1#3]，另一款可离线 $citation。',
                'picks': [
                  {'ref': 'T1', 'label': '省力', 'jump_floor': 3},
                ],
              },
            ],
          }),
        );
        final good = run('[T2#4]');
        expect(good.droppedClaims, 0);
        expect(good.brief!.followUpdates, isEmpty);
        expect(good.brief!.quietFollowRefs, isEmpty);
        expect(good.brief!.leadStories.single.picks.map((p) => p.jumpPostId), [
          'p13',
          'p24',
        ]);
        for (final citation in ['[T2]', '[T2#2]', '']) {
          final partial = run(citation).brief!;
          expect(partial.followUpdates.single.ref, 'T1');
          expect(partial.quietFollowRefs.single.ref, 'T2');
        }
      },
    );

    test(
      'multi-thread leads retain cited cold floors and scope picks to the story',
      () {
        final refs = {
          for (final i in [1, 14, 15])
            'T$i': BriefThreadInputMeta(
              ref: 'T$i',
              threadId: 't$i',
              boardId: '2',
              title: '样本 $i',
              following: false,
              validFloors: {1, 2},
              postIdByFloor: {1: 'p${i}_1', 2: 'p${i}_2'},
            ),
        };
        for (final explicit in [true, false]) {
          final result = validateDailyBriefOutput(
            threadsByRef: refs,
            rawText: jsonEncode({
              'lead_stories': [
                {
                  'headline': '回退确认',
                  'threads': ['T1', 'T1', if (explicit) 'T14'],
                  'prose': '故障 [T1#1]，撤包 [T14#1]，实测 [T14#2]。',
                  'picks': [
                    if (explicit) ...[
                      {'ref': 'T1', 'label': '原帖', 'jump_floor': 1},
                      {'ref': 'T14', 'label': '实测', 'jump_floor': 2},
                      {'ref': 'T14', 'label': '重复', 'jump_floor': 1},
                      {'ref': 'T15', 'label': '无关', 'jump_floor': 2},
                    ],
                  ],
                },
              ],
            }),
          );
          expect(result.droppedClaims, 0);
          final story = result.brief!.leadStories.single;
          expect(story.threadRefs, ['T1', 'T14']);
          expect(story.threadIds, ['t1', 't14']);
          expect(story.prose, contains('[T14#2]'));
          expect(story.picks.map((p) => p.ref), ['T1', 'T14']);
          expect(story.picks.map((p) => p.jumpPostId), [
            'p1_1',
            explicit ? 'p14_2' : 'p14_1',
          ]);
        }
      },
    );

    test(
      'validates hybrid brief refs/floors, strips fabricated citations, and falls back jump_floor',
      () {
        final refs = <String, BriefThreadInputMeta>{
          'T1': const BriefThreadInputMeta(
            ref: 'T1',
            threadId: 't1',
            boardId: '2',
            title: '追更帖',
            following: true,
            validFloors: <int>{1, 4, 5},
            fallbackJumpFloor: 4,
            postIdByFloor: <int, String>{4: 'pid4'},
          ),
          'T2': const BriefThreadInputMeta(
            ref: 'T2',
            threadId: 't2',
            boardId: '2',
            title: '头条帖',
            following: false,
            validFloors: <int>{1, 2, 3},
            fallbackJumpFloor: 2,
          ),
          'T3': const BriefThreadInputMeta(
            ref: 'T3',
            threadId: 't3',
            boardId: '2',
            title: '破茧帖',
            following: false,
            validFloors: <int>{1, 6},
            fallbackJumpFloor: 1,
          ),
        };
        final raw = jsonEncode(<String, Object?>{
          'pulse': '今天关注实测与 [T99] 虚构编号。',
          'follow_updates': <Object?>[
            <String, Object?>{
              'ref': 'T1',
              'update': '新结论出炉 [T1#4] 与假楼 [T1#99]',
              'jump_floor': 99,
            },
          ],
          'lead_stories': <Object?>[
            <String, Object?>{
              'headline': '实测汇总',
              'threads': <String>['T2', 'T88'],
              'prose': '楼内分享了实测细节 [T2#2]。',
              'takeaway': '可参考',
              'sides': <Object?>[],
              'picks': <Object?>[],
            },
          ],
          'quick_scan': <Object?>[
            <String, Object?>{
              'ref': 'T2',
              'tag': '干货',
              'one_liner': '单行速览 [T2#3]',
              'jump_floor': 3,
            },
          ],
          'serendipity': <Object?>[
            <String, Object?>{
              'ref': 'T3',
              'angle': '跨领域好帖 [T3#6]',
              'why_outside': '拓宽视野',
              'jump_floor': 6,
            },
          ],
        });
        final res = validateDailyBriefOutput(rawText: raw, threadsByRef: refs);
        expect(res.ok, isTrue);
        expect(res.brief!.pulse, isNot(contains('[T99]')));
        expect(res.brief!.followUpdates.single.jumpFloor, 4);
        expect(res.brief!.followUpdates.single.jumpPostId, 'pid4');
        expect(res.brief!.followUpdates.single.update, isNot(contains('#99')));
        expect(res.brief!.leadStories.single.threadIds, const <String>['t2']);
        expect(res.brief!.leadStories.single.picks.single.jumpFloor, 2);
        expect(res.brief!.serendipity.single.threadId, 't3');
        expect(res.droppedClaims, greaterThanOrEqualTo(3));
      },
    );

    const sources = <String, DreamEvidence>{
      'E1': (tid: 'a', day: '2026-12-11', detail: '深读', bounce: false),
      'E2': (tid: 'b', day: '2026-12-12', detail: '收藏', bounce: false),
      'E3': (tid: 'c', day: '2026-12-11', detail: '秒关', bounce: true),
      'E4': (tid: 'd', day: '2026-12-12', detail: '秒关', bounce: true),
    };
    test('validates dreaming memory consolidation JSON cleanly', () {
      final res = validateDreamMemoryOutput(
        sources: sources,
        rawText: jsonEncode(<String, Object?>{
          'summary_line': '聚焦工程工具',
          'stable_interests': <Object?>[
            <String, Object?>{
              'topic': '本地工具',
              'why': '深读多篇',
              'confidence': 'high',
              'evidence': <String>['E1', 'E2'],
            },
          ],
          'active_quests': <Object?>[
            <String, Object?>{
              'quest': 'Rust 阅读器',
              'ttl_days': 7,
              'evidence': ['E1'],
            },
          ],
          'exploration_edges': <Object?>[
            <String, Object?>{
              'direction': '法律边界',
              'bridge': '延伸思考',
              'evidence': ['E2'],
            },
          ],
          'mute_signals': <Object?>[
            <String, Object?>{
              'pattern': '水帖',
              'reason': '停留 6 秒',
              'evidence': ['E3', 'E4'],
            },
          ],
        }),
        nowMs: 1700000000000,
        dateKey: '2026-12-12',
      );
      expect(res.ok, isTrue);
      expect(res.profile!.stableInterests.single.topic, '本地工具');
      expect(res.profile!.activeQuests.single.quest, 'Rust 阅读器');
      expect(res.profile!.explorationEdges.single.direction, '法律边界');
      expect(res.profile!.muteSignals.single.pattern, '水帖');
    });

    test('accepts quiet_follows-only brief and normalizes [T#楼] suffix', () {
      final refs = <String, BriefThreadInputMeta>{
        'T1': const BriefThreadInputMeta(
          ref: 'T1',
          threadId: 't1',
          boardId: '2',
          title: '安静追更帖',
          following: true,
          validFloors: <int>{1, 2},
          fallbackJumpFloor: 2,
        ),
      };
      final res = validateDailyBriefOutput(
        rawText: jsonEncode(<String, Object?>{
          'pulse': '社区风平浪静 [T1#2楼]',
          'follow_updates': const <Object?>[],
          'quiet_follows': const <String>['T1'],
          'lead_stories': const <Object?>[],
          'quick_scan': const <Object?>[],
          'serendipity': const <Object?>[],
        }),
        threadsByRef: refs,
      );
      expect(res.ok, isTrue);
      expect(res.brief!.quietFollowRefs.single.threadId, 't1');
      expect(res.brief!.pulse, contains('[T1#2]'));
    });

    test(
      'rejects empty JSON object in validateDreamMemoryOutput and deduplicates topics',
      () {
        final empty = validateDreamMemoryOutput(
          sources: sources,
          rawText: '{}',
          nowMs: 1700000000000,
        );
        expect(empty.ok, isFalse);

        final dedup = validateDreamMemoryOutput(
          sources: sources,
          rawText: jsonEncode(<String, Object?>{
            'summary_line': '聚焦工具',
            'stable_interests': <Object?>[
              <String, Object?>{
                'topic': 'Rust 工具',
                'why': '深读',
                'evidence': ['E1', 'E2'],
              },
              <String, Object?>{
                'topic': 'rust工具',
                'why': '重复',
                'evidence': ['E1', 'E2'],
              },
            ],
          }),
          nowMs: 1700000000000,
        );
        expect(dedup.ok, isTrue);
        expect(dedup.profile!.stableInterests, hasLength(1));
      },
    );

    test(
      'delta brief accepts pulse-only fail-closed silence, propagates coveredMaxFloor & infers isUpdate',
      () {
        final refs = <String, BriefThreadInputMeta>{
          'T1': const BriefThreadInputMeta(
            ref: 'T1',
            threadId: 't_old',
            boardId: '2',
            title: '早盘已报老帖',
            following: false,
            coveredMaxFloor: 24,
            previouslyCoveredToday: true,
            validFloors: <int>{1, 22, 24},
            fallbackJumpFloor: 22,
          ),
        };
        // 1. Fail-closed quiet delta edition (no leads/quickScan/serendipity, pulse only)
        final quietDelta = validateDailyBriefOutput(
          rawText: jsonEncode(<String, Object?>{
            'pulse': '本窗以旧帖续聊为主，暂无新的实质反转。',
            'follow_updates': const <Object?>[],
            'quiet_follows': const <String>[],
            'lead_stories': const <Object?>[],
            'quick_scan': const <Object?>[],
            'serendipity': const <Object?>[],
          }),
          threadsByRef: refs,
          isDelta: true,
        );
        expect(quietDelta.ok, isTrue);
        expect(quietDelta.brief!.isDelta, isTrue);
        expect(quietDelta.brief!.leadStories, isEmpty);
        expect(quietDelta.brief!.threadRefs['T1']?.coveredMaxFloor, 24);

        // 2. Previously covered thread promoted in delta edition auto-marks isUpdate=true
        final updateDelta = validateDailyBriefOutput(
          rawText: jsonEncode(<String, Object?>{
            'pulse': '早盘帖楼主补测了长任务掉速数据。',
            'lead_stories': <Object?>[
              <String, Object?>{
                'kicker': '硬件实测',
                'headline': '老显卡长上下文实测掉速补报',
                'tag': '深度实测',
                'threads': <String>['T1'],
                'prose': '下午新增实测显示长任务吞吐减半 [T1#22]。',
                'takeaway': '长上下文仍受显存带宽限制',
              },
            ],
          }),
          threadsByRef: refs,
          isDelta: true,
        );
        expect(updateDelta.ok, isTrue);
        expect(updateDelta.brief!.leadStories.single.isUpdate, isTrue);

        // 3. First edition of the day (isDelta=false) MUST NOT pass through is_update: true
        final firstEdWithHallucinatedUpdate = validateDailyBriefOutput(
          rawText: jsonEncode(<String, Object?>{
            'pulse': '今日早盘实测与讨论并行。',
            'lead_stories': <Object?>[
              <String, Object?>{
                'kicker': '硬件实测',
                'headline': '首期头条不应标续报',
                'tag': '深度实测',
                'is_update': true,
                'threads': <String>['T1'],
                'prose': '早盘实测结果已发布 [T1#22]。',
                'takeaway': '首期结论',
              },
            ],
          }),
          threadsByRef: refs,
          isDelta: false,
        );
        expect(firstEdWithHallucinatedUpdate.ok, isTrue);
        expect(
          firstEdWithHallucinatedUpdate.brief!.leadStories.single.isUpdate,
          isFalse,
        );
      },
    );
  });
}
