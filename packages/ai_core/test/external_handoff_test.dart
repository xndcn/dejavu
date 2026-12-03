import 'package:ai_core/ai_core.dart';
import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

Post _post(
  String id,
  int floor,
  String author,
  String text, {
  List<Block>? extraBlocks,
  bool isDeleted = false,
}) {
  return Post(
    id: id,
    authorId: 'u_$author',
    authorName: author,
    postedAt: DateTime.utc(2026, 12, 1, 10, floor % 60),
    sortKey: floor * 10,
    floor: floor,
    isDeleted: isDeleted,
    rawHtml: '<p>$text</p>',
    contentHash: 'hash_$id',
    content: Content(<Block>[
      ...?extraBlocks,
      TextBlock(<Inline>[TextRun(text)]),
    ]),
  );
}

void main() {
  group('ExternalHandoffBuilder', () {
    test('builds inline text payload when under 10,000 chars', () async {
      final posts = <Post>[
        _post('p1', 1, '楼主', '想入手一台 A7C2，主要拍人像和旅行。'),
        _post('p2', 2, '老王', 'A7C2 对焦很好，搭配 40G 很轻便。'),
        _post('p3', 3, 'deleted', '已删除内容', isDeleted: true),
        _post('p4', 4, '小李', '建议考虑二手成色好的，能省两千块。'),
      ];

      final payload = await ExternalHandoffBuilder.buildThreadSummary(
        threadId: '3473854',
        threadTitle: 'A7C2 值得买吗？/ 讨论:2026',
        posts: posts,
        mode: SummaryMode.standard,
        boardName: 'Discovery',
      );

      expect(payload.kind, ExternalHandoffKind.threadSummary);
      expect(payload.transportMode, ExternalHandoffTransportMode.inlineText);
      expect(payload.usesMarkdownFile, isFalse);
      expect(payload.floorCount, 3);
      expect(payload.postIdsBySequence, const <int, String>{
        1: 'p1',
        2: 'p2',
        3: 'p4',
      });
      expect(payload.coveredUntilSortKey, 40);
      expect(payload.inlineText, contains('综合脉络'));
      expect(payload.inlineText, contains('[1] 楼主'));
      expect(payload.inlineText, contains('[3] 小李'));
      expect(payload.inlineText, isNot(contains(followupMarker)));
      expect(payload.clipboardText, payload.inlineText);
      expect(
        payload.outboundHash,
        ExternalHandoffBuilder.contentHash(payload.clipboardText),
      );
      expect(payload.suggestedFileName, endsWith('.md'));
      expect(payload.suggestedFileName, isNot(contains('/')));
      expect(payload.suggestedFileName, isNot(contains(':')));
    });

    test(
      'switches automatically to markdownFile transport when exceeding 10,000 chars',
      () async {
        final longBody = '索尼微单色彩与对焦实测体验细节记录。' * 400;
        final posts = <Post>[
          _post('p1', 1, '楼主', longBody),
          _post('p2', 2, '老王', longBody),
        ];

        final payload = await ExternalHandoffBuilder.buildThreadSummary(
          threadId: '999',
          threadTitle: '超长实测帖',
          posts: posts,
          mode: SummaryMode.takeaways,
        );

        expect(payload.charCount, greaterThan(kExternalHandoffTextCharLimit));
        expect(
          payload.transportMode,
          ExternalHandoffTransportMode.markdownFile,
        );
        expect(payload.usesMarkdownFile, isTrue);
        expect(payload.markdownFileContent, contains('# 超长实测帖'));
        expect(payload.markdownFileContent, contains('## 帖子正文'));
        expect(payload.clipboardText.length, lessThan(2000));
        expect(payload.clipboardText, contains('干货清单'));
        expect(payload.clipboardText, contains('附件'));
        expect(
          payload.outboundHash,
          ExternalHandoffBuilder.contentHash(payload.clipboardText),
        );
      },
    );

    test(
      'builds single-floor handoff including OP, quoted floor, and neighbors',
      () async {
        final posts = <Post>[
          _post('p1', 1, '楼主', '开帖讨论 NAS 硬盘选型。'),
          _post('p2', 2, '甲', '西数红盘 Pro 噪音略大但稳定。'),
          _post('p3', 3, '乙', '银河企业盘性价比更高。'),
          _post('p4', 4, '丙', '散热风道比盘本身更关键。'),
          _post(
            'p5',
            5,
            '丁',
            '不同意前面说的，我觉得企业盘放客厅太吵了。',
            extraBlocks: <Block>[
              QuoteBlock(
                <Block>[
                  TextBlock(<Inline>[const TextRun('西数红盘 Pro 噪音略大')]),
                ],
                authorName: '甲',
                postId: 'p2',
              ),
            ],
          ),
          _post('p6', 6, '戊', '放弱电箱就完全听不到了。'),
        ];

        final payload = await ExternalHandoffBuilder.buildSingleFloor(
          threadId: '888',
          threadTitle: 'NAS 硬盘推荐',
          posts: posts,
          focusedPostId: 'p5',
          focusedFloor: 5,
          boardName: 'Discovery',
        );

        expect(payload.kind, ExternalHandoffKind.singleFloor);
        expect(payload.focusedFloor, 5);
        expect(payload.focusedPostId, 'p5');
        expect(
          payload.postIdsBySequence.keys,
          containsAll(<int>[1, 2, 4, 5, 6]),
        );
        expect(payload.postIdsBySequence.containsKey(3), isFalse);
        expect(payload.inlineText, contains('[5] 楼（#5 · 丁）'));
        expect(payload.suggestedFileName, contains('_f5_'));
      },
    );

    test('sanitizes filenames with illegal chars, traversal, and length', () {
      expect(
        ExternalHandoffBuilder.sanitizeFileName('../a/b:c*d?"<>|   test'),
        'a_b_c_d_test.md',
      );
      expect(
        ExternalHandoffBuilder.sanitizeFileName('///...   '),
        'dejavu_thread.md',
      );
      final longName = ExternalHandoffBuilder.sanitizeFileName('很长的标题' * 30);
      expect(longName.endsWith('.md'), isTrue);
      expect(longName.runes.length, lessThanOrEqualTo(51));
    });

    test('throws on empty active posts or missing focusedPostId', () async {
      await expectLater(
        () => ExternalHandoffBuilder.buildThreadSummary(
          threadId: '1',
          threadTitle: 't',
          posts: <Post>[_post('p1', 1, 'a', 'x', isDeleted: true)],
          mode: SummaryMode.standard,
        ),
        throwsArgumentError,
      );
      await expectLater(
        () => ExternalHandoffBuilder.buildSingleFloor(
          threadId: '1',
          threadTitle: 't',
          posts: <Post>[_post('p1', 1, 'a', 'x')],
          focusedPostId: 'missing',
        ),
        throwsArgumentError,
      );
    });
  });

  group('ExternalReplyDetector & normalizeFloorCitations', () {
    PendingExternalHandoff makePending({
      ExternalHandoffKind kind = ExternalHandoffKind.threadSummary,
      String outbound = 'OUTBOUND PROMPT',
      DateTime? sentAt,
    }) {
      return PendingExternalHandoff(
        siteId: '4d4y',
        threadId: '3473854',
        kind: kind,
        mode: kind == ExternalHandoffKind.threadSummary
            ? SummaryMode.standard
            : null,
        focusedFloor: kind == ExternalHandoffKind.singleFloor ? 14 : null,
        focusedPostId: kind == ExternalHandoffKind.singleFloor ? 'p14' : null,
        targetAppName: 'DeepSeek',
        outboundHash: ExternalHandoffBuilder.contentHash(outbound),
        promptHash: 'abc123',
        coveredUntilSortKey: 140,
        coveredPostCount: 3,
        postIdsBySequence: const <int, String>{1: 'p1', 5: 'p5', 14: 'p14'},
        sentAt: sentAt ?? DateTime.utc(2026, 12, 3, 12, 0),
      );
    }

    test(
      'normalizes [#14], #14, 14楼, 第14楼 to [14] and preserves valid [n]',
      () {
        const input = '''## 概要
- 楼主在 [1] 提出问题，[#5] 给出正面评价。
- 第14楼 补充了实测数据，同时 #14 提到保修细节，14楼 的结论最清晰。
- 越界编号 #99 和 88楼 与 [999] 不应被改写。''';

        final res = ExternalReplyDetector.normalizeFloorCitations(
          input,
          validSequences: const <int>{1, 5, 14},
        );

        expect(res.markdown, contains('[1] 提出问题，[5] 给出正面评价'));
        expect(
          res.markdown,
          contains('[14] 补充了实测数据，同时 [14] 提到保修细节，[14] 的结论最清晰'),
        );
        expect(res.markdown, contains('#99'));
        expect(res.markdown, contains('88楼'));
        expect(res.markdown, contains('[999]'));
        expect(res.matchedCount, 5);
      },
    );

    test(
      'protects fenced code blocks, inline code, markdown links, and bare URLs',
      () {
        const input = '''正文提到 14楼 的观点。
参考链接 [14楼评测](https://example.com/thread#14) 和 https://foo.bar/a#14 与 `#14` / `14楼`。
```dart
// #14 和 第14楼 在代码块内必须保持原样
const x = "[#14]";
```
结束时再引用 [#5]。''';

        final res = ExternalReplyDetector.normalizeFloorCitations(
          input,
          validSequences: const <int>{5, 14},
        );

        expect(res.markdown, contains('正文提到 [14] 的观点。'));
        expect(
          res.markdown,
          contains('[14楼评测](https://example.com/thread#14)'),
        );
        expect(res.markdown, contains('https://foo.bar/a#14'));
        expect(res.markdown, contains('`#14` / `14楼`'));
        expect(res.markdown, contains('// #14 和 第14楼 在代码块内必须保持原样'));
        expect(res.markdown, contains('const x = "[#14]";'));
        expect(res.markdown, contains('结束时再引用 [5]。'));
        expect(res.matchedCount, 2);
      },
    );

    test(
      'detects valid external reply and rejects expired / identical / noise inputs',
      () {
        final sent = DateTime.utc(2026, 12, 3, 12, 0);
        final pending = makePending(sentAt: sent, outbound: 'OUTBOUND PROMPT');

        expect(
          ExternalReplyDetector.detect(
            clipboardText: 'OUTBOUND PROMPT',
            pending: pending,
            now: sent.add(const Duration(minutes: 2)),
          ),
          isNull,
        );

        expect(
          ExternalReplyDetector.detect(
            clipboardText: '''## 概要
这是一段超过六十个字的有效总结回复，用来验证超过十五分钟窗口后不会被误触发剪贴板归档。第14楼给出了关键价格参考和实测数据。''',
            pending: pending,
            now: sent.add(const Duration(minutes: 16)),
          ),
          isNull,
        );

        expect(
          ExternalReplyDetector.detect(
            clipboardText: '第14楼说得很有道理，推荐购买。',
            pending: pending,
            now: sent.add(const Duration(minutes: 1)),
          ),
          isNull,
        );

        expect(
          ExternalReplyDetector.detect(
            clipboardText:
                'https://www.4d4y.com/forum/viewthread.php?tid=3473854&extra=page%3D1&long_query=12345678901234567890',
            pending: pending,
            now: sent.add(const Duration(minutes: 1)),
          ),
          isNull,
        );

        expect(
          ExternalReplyDetector.detect(
            clipboardText:
                'abcdefghijklmnopqrstuvwxyz0123456789abcdefghijklmnopqrstuvwxyz0123456789',
            pending: pending,
            now: sent.add(const Duration(minutes: 1)),
          ),
          isNull,
        );

        final detected = ExternalReplyDetector.detect(
          clipboardText: '''## 概要
本帖围绕主力微单选购展开讨论，楼主在 1楼 说明预算与轻便诉求，#5 推荐了轻便定焦组合，第14楼 给出了详细的二手价格区间与避坑建议。''',
          pending: pending,
          now: sent.add(const Duration(minutes: 3)),
        );
        expect(detected, isNotNull);
        expect(detected!.matchedCitationCount, 3);
        expect(detected.normalizedMarkdown, contains('[1]'));
        expect(detected.normalizedMarkdown, contains('[5]'));
        expect(detected.normalizedMarkdown, contains('[14]'));
      },
    );

    test('uses lower 40-char threshold for singleFloor replies', () {
      final sent = DateTime.utc(2026, 12, 3, 12, 0);
      final pending = makePending(
        kind: ExternalHandoffKind.singleFloor,
        sentAt: sent,
      );
      const reply = '第14楼的核心观点是企业盘放客厅噪音偏大，更建议放进弱电箱，并反驳了前面的观点。';
      expect(reply.length, greaterThanOrEqualTo(40));
      expect(reply.length, lessThan(60));

      final detected = ExternalReplyDetector.detect(
        clipboardText: reply,
        pending: pending,
        now: sent.add(const Duration(minutes: 1)),
      );
      expect(detected, isNotNull);
      expect(detected!.normalizedMarkdown, contains('[14]'));
      expect(detected.matchedCitationCount, 1);
    });
  });
}
