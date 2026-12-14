import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

void main() {
  group('HighlightColor & LocalPostHighlight', () {
    test('parse resolves keys safely and preserves markdown dots', () {
      expect(HighlightColor.parse('c1'), HighlightColor.c1);
      expect(HighlightColor.parse('C2'), HighlightColor.c2);
      expect(HighlightColor.parse(' c3 '), HighlightColor.c3);
      expect(HighlightColor.parse('c4'), HighlightColor.c4);
      expect(HighlightColor.parse('unknown'), HighlightColor.c2);
      expect(
        HighlightColor.parse(null, fallback: HighlightColor.c1),
        HighlightColor.c1,
      );
      expect(HighlightColor.c1.markdownDot, '🟡');
      expect(HighlightColor.c2.markdownDot, '🔴');
      expect(HighlightColor.c3.markdownDot, '🟢');
      expect(HighlightColor.c4.markdownDot, '🔵');
    });

    test('value equality, copyWith, and hasNote behave consistently', () {
      final now = DateTime.utc(2026, 12, 9, 10, 0);
      final hl = LocalPostHighlight(
        id: 'hl-1',
        siteId: '4d4y',
        threadId: '100',
        postId: 'p1',
        color: HighlightColor.c2,
        blockIndex: 0,
        startOffset: 2,
        endOffset: 8,
        exactText: '核心结论在此',
        prefix: '前文',
        suffix: '后文',
        noteText: '  ',
        createdAt: now,
        updatedAt: now,
      );
      expect(hl.hasNote, isFalse);
      expect(hl.isAi, isFalse);
      expect(hl.aiMode, isEmpty);
      for (final origin in HighlightOrigin.values) {
        expect(HighlightOrigin.parse(origin.key), origin);
      }
      expect(HighlightOrigin.parse(null), HighlightOrigin.user);
      expect(HighlightOrigin.parse('invalid'), HighlightOrigin.user);
      final ai = hl.copyWith(origin: HighlightOrigin.ai, aiMode: 'check');
      expect(ai.isAi, isTrue);
      expect(ai.copyWith(), ai);
      expect(ai.copyWith(aiMode: 'explain'), isNot(ai));
      expect(ai.copyWith(origin: HighlightOrigin.user), isNot(ai));

      final updated = hl.copyWith(
        color: HighlightColor.c4,
        noteText: '值得复查',
        updatedAt: now.add(const Duration(minutes: 5)),
      );
      expect(updated.hasNote, isTrue);
      expect(updated.color, HighlightColor.c4);
      expect(updated, isNot(equals(hl)));
      expect(updated.copyWith(), equals(updated));
      expect(updated.copyWith().hashCode, updated.hashCode);
    });
  });

  group('TextQuoteSelector re-anchoring', () {
    final now = DateTime.utc(2026, 12, 9, 12, 0);

    Content buildContent(List<String> paragraphs) => Content(<Block>[
      for (final p in paragraphs) TextBlock(<Inline>[TextRun(p)]),
    ]);

    test('matches exact offset when post has not been edited', () {
      final content = buildContent(<String>['第一段内容：长焦镜头防抖表现出色。']);
      final ctx = extractHighlightQuoteContext('第一段内容：长焦镜头防抖表现出色。', 6, 16);
      final hl = LocalPostHighlight(
        id: 'h1',
        siteId: '4d4y',
        threadId: '1',
        postId: 'p1',
        color: HighlightColor.c1,
        blockIndex: 0,
        startOffset: 6,
        endOffset: 16,
        exactText: '长焦镜头防抖表现出色',
        prefix: ctx.prefix,
        suffix: ctx.suffix,
        createdAt: now,
        updatedAt: now,
      );

      final anchored = reanchorHighlight(content, hl);
      expect(anchored.status, HighlightAnchorStatus.exact);
      expect(anchored.blockIndex, 0);
      expect(anchored.startOffset, 6);
      expect(anchored.endOffset, 16);
    });

    test('re-anchors shifted offsets inside the same block after edit', () {
      final edited = buildContent(<String>['【补充说明】第一段内容：长焦镜头防抖表现出色，夜景也很稳。']);
      final hl = LocalPostHighlight(
        id: 'h2',
        siteId: '4d4y',
        threadId: '1',
        postId: 'p1',
        color: HighlightColor.c2,
        blockIndex: 0,
        startOffset: 6,
        endOffset: 16,
        exactText: '长焦镜头防抖表现出色',
        prefix: '第一段内容：',
        suffix: '，夜景也很稳',
        createdAt: now,
        updatedAt: now,
      );

      final anchored = reanchorHighlight(edited, hl);
      expect(anchored.status, HighlightAnchorStatus.reanchored);
      expect(anchored.blockIndex, 0);
      expect(anchored.startOffset, 12);
      expect(anchored.endOffset, 22);
    });

    test(
      'disambiguates repeated exactText using prefix/suffix across blocks',
      () {
        final edited = buildContent(<String>[
          '新增开头段落，这里也有一句话：性能提升明显。',
          '旧第一段被挤到第二段，这里强调电池：性能提升明显，续航翻倍。',
        ]);
        final hl = LocalPostHighlight(
          id: 'h3',
          siteId: '4d4y',
          threadId: '1',
          postId: 'p1',
          color: HighlightColor.c3,
          blockIndex: 0,
          startOffset: 10,
          endOffset: 16,
          exactText: '性能提升明显',
          prefix: '这里强调电池：',
          suffix: '，续航翻倍。',
          createdAt: now,
          updatedAt: now,
        );

        final anchored = reanchorHighlight(edited, hl);
        expect(anchored.status, HighlightAnchorStatus.reanchored);
        expect(anchored.blockIndex, 1);
        final b1 = textBlockRawPlainText(edited.blocks[1] as TextBlock);
        expect(
          b1.substring(anchored.startOffset!, anchored.endOffset!),
          '性能提升明显',
        );
      },
    );

    test(
      'falls back to unique exact match when prefix/suffix both changed',
      () {
        final edited = buildContent(<String>['完全重写了前文，但保留了唯一金句，后文也改了。']);
        final hl = LocalPostHighlight(
          id: 'h4',
          siteId: '4d4y',
          threadId: '1',
          postId: 'p1',
          color: HighlightColor.c4,
          blockIndex: 3,
          startOffset: 0,
          endOffset: 4,
          exactText: '唯一金句',
          prefix: '已不存在的前缀',
          suffix: '已不存在的后缀',
          createdAt: now,
          updatedAt: now,
        );

        final anchored = reanchorHighlight(edited, hl);
        expect(anchored.status, HighlightAnchorStatus.reanchored);
        expect(anchored.blockIndex, 0);
        expect(anchored.isAnchored, isTrue);
      },
    );

    test('returns unanchored cleanly when quoted text was deleted', () {
      final edited = buildContent(<String>['原句已被彻底删除。']);
      final hl = LocalPostHighlight(
        id: 'h5',
        siteId: '4d4y',
        threadId: '1',
        postId: 'p1',
        color: HighlightColor.c2,
        blockIndex: 0,
        startOffset: 0,
        endOffset: 6,
        exactText: '消失的句子',
        createdAt: now,
        updatedAt: now,
      );

      final anchored = reanchorHighlight(edited, hl);
      expect(anchored.status, HighlightAnchorStatus.unanchored);
      expect(anchored.isAnchored, isFalse);

      final grouped = anchorPostHighlights(edited, <LocalPostHighlight>[hl]);
      expect(grouped.byBlock, isEmpty);
      expect(grouped.unanchored, <LocalPostHighlight>[hl]);
    });

    test(
      'textBlockRawPlainText handles mentions, post refs, fallback, and ignores emoji',
      () {
        final block = TextBlock(<Inline>[
          const TextRun('回复 '),
          const PostRefInline(postId: 'p9', label: '#9', authorName: '老王'),
          const TextRun(' '),
          const MentionInline(userId: 'u2', name: '小李'),
          const EmojiInline(code: ':smile:'),
          const FallbackInline(text: '[表]', source: '<table></table>'),
        ]);
        expect(textBlockRawPlainText(block), '回复 #9 老王 @小李[表]');
      },
    );
  });

  group('ThreadNotesMarkdownExporter (M3-A)', () {
    final t0 = DateTime.utc(2026, 11, 20, 8, 30);
    final t1 = DateTime.utc(2026, 12, 9, 10, 0);

    LocalPostNote makeNote({
      required String postId,
      required int floor,
      required String author,
      required String plainText,
      String noteText = '',
      bool explicitBookmark = true,
      LocalPostNoteLiveStatus liveStatus = LocalPostNoteLiveStatus.ok,
    }) {
      return LocalPostNote(
        siteId: '4d4y',
        threadId: '3479930',
        postId: postId,
        floor: floor,
        page: 1,
        boardId: '2',
        boardName: 'Discovery',
        threadTitle: '测试 "双引号" 与\n换行标题',
        authorId: 'u$floor',
        authorName: author,
        isOp: floor == 1,
        postedAt: t0.add(Duration(minutes: floor)),
        savedAt: t1,
        updatedAt: t1,
        content: Content(<Block>[
          TextBlock(<Inline>[TextRun(plainText)]),
        ]),
        plainText: plainText,
        contentHash: 'hash-$postId',
        noteText: noteText,
        explicitBookmark: explicitBookmark,
        liveStatus: liveStatus,
      );
    }

    test(
      'exports all 4 floor states without == marks and escapes YAML safely',
      () {
        final floor1 = ThreadExportFloorEntry(
          note: makeNote(
            postId: 'p1',
            floor: 1,
            author: '楼主甲',
            plainText: '整楼正文甲',
            noteText: '第一行总批注\n第二行总批注',
            explicitBookmark: true,
          ),
          highlights: <LocalPostHighlight>[
            LocalPostHighlight(
              id: 'hl-2',
              siteId: '4d4y',
              threadId: '3479930',
              postId: 'p1',
              color: HighlightColor.c1,
              blockIndex: 1,
              startOffset: 0,
              endOffset: 8,
              exactText: '第二段无批注划线',
              createdAt: t1,
              updatedAt: t1,
            ),
            LocalPostHighlight(
              id: 'hl-1',
              siteId: '4d4y',
              threadId: '3479930',
              postId: 'p1',
              color: HighlightColor.c2,
              blockIndex: 0,
              startOffset: 0,
              endOffset: 7,
              exactText: '第一段核心句',
              noteText: '句批注首行\n句批注次行',
              createdAt: t1,
              updatedAt: t1,
            ),
          ],
        );

        final floor2 = ThreadExportFloorEntry(
          note: makeNote(
            postId: 'p2',
            floor: 2,
            author: '隐式划线者',
            plainText: '整楼正文乙',
            explicitBookmark: false,
          ),
          highlights: <LocalPostHighlight>[
            LocalPostHighlight(
              id: 'hl-3',
              siteId: '4d4y',
              threadId: '3479930',
              postId: 'p2',
              color: HighlightColor.c3,
              blockIndex: 0,
              startOffset: 0,
              endOffset: 5,
              exactText: '青绿摘录句',
              createdAt: t1,
              updatedAt: t1,
            ),
            LocalPostHighlight(
              id: 'hl-4',
              siteId: '4d4y',
              threadId: '3479930',
              postId: 'p2',
              color: HighlightColor.c4,
              blockIndex: 0,
              startOffset: 6,
              endOffset: 11,
              exactText: '青蓝摘录句',
              noteText: '青蓝批注',
              createdAt: t1,
              updatedAt: t1,
            ),
          ],
        );

        final floor3 = ThreadExportFloorEntry(
          note: makeNote(
            postId: 'p3',
            floor: 3,
            author: '纯收楼带批注',
            plainText: '纯整楼快照第一行\n纯整楼快照第二行',
            noteText: '仅整楼批注',
            explicitBookmark: true,
          ),
        );

        final floor4 = ThreadExportFloorEntry(
          note: makeNote(
            postId: 'p4',
            floor: 4,
            author: '已删快照',
            plainText: '已被原帖删除的正文',
            explicitBookmark: true,
            liveStatus: LocalPostNoteLiveStatus.deleted,
          ),
        );

        final md = ThreadNotesMarkdownExporter.exportThread(
          threadId: '3479930',
          threadTitle: '测试 "双引号" 与\n换行标题',
          boardName: 'Buy & Sell',
          sourceUrl: 'https://www.4d4y.com/forum/viewthread.php?tid=3479930',
          floors: <ThreadExportFloorEntry>[floor4, floor2, floor1, floor3],
          publishedAt: t0,
          exportedAt: t1,
        );

        final mixed = ThreadNotesMarkdownExporter.exportThread(
          threadId: '3479930',
          threadTitle: '批注',
          boardName: '摄影',
          sourceUrl: 'url',
          floors: [
            ThreadExportFloorEntry(
              note: floor2.note,
              highlights: [
                floor2.highlights.first,
                floor2.highlights.last.copyWith(
                  origin: HighlightOrigin.ai,
                  aiMode: 'check',
                ),
              ],
            ),
          ],
          publishedAt: t0,
          exportedAt: t1,
        );
        expect(mixed, contains('- 🟢 青绿摘录句\n- ✦ 青蓝摘录句\n  - [AI 解读] 青蓝批注'));
        expect(md, isNot(contains('==')));
        expect(md, contains(r'title: "测试 \"双引号\" 与 换行标题"'));
        expect(md, contains('forum: "4D4Y"'));
        expect(md, contains('board: "Buy & Sell"'));
        expect(md, contains('thread_id: "3479930"'));
        expect(md, contains('floors: 4'));
        expect(md, contains('highlights: 4'));
        expect(md, contains('  - 4d4y'));
        expect(md, contains('  - "Buy & Sell"'));
        expect(
          md,
          contains(
            '> 来源：4D4Y · Buy & Sell · [原帖 #3479930](https://www.4d4y.com/forum/viewthread.php?tid=3479930)',
          ),
        );
        expect(md, contains('> **整楼批注**：第一行总批注\n> 第二行总批注'));
        expect(
          md,
          contains('- 🔴 第一段核心句\n  - 句批注首行\n    句批注次行\n- 🟡 第二段无批注划线'),
        );
        expect(md, contains('- 🟢 青绿摘录句\n- 🔵 青蓝摘录句\n  - 青蓝批注'));
        expect(md, contains('> **整楼批注**：仅整楼批注\n\n> 纯整楼快照第一行\n> 纯整楼快照第二行'));
        expect(md, contains('（原楼已删 · 本机快照）\n\n> 已被原帖删除的正文'));

        // Floor order must be strictly ascending: #1 -> #2 -> #3 -> #4
        final i1 = md.indexOf('### #1');
        final i2 = md.indexOf('### #2');
        final i3 = md.indexOf('### #3');
        final i4 = md.indexOf('### #4');
        expect(i1, lessThan(i2));
        expect(i2, lessThan(i3));
        expect(i3, lessThan(i4));
      },
    );

    test('suggestedFileName sanitizes illegal chars and truncates safely', () {
      final name = ThreadNotesMarkdownExporter.suggestedFileName(
        threadTitle: '  foo/bar\\baz:a*b?c"d<e>f|g\nh  ',
        threadId: '123',
        exportedAt: DateTime.utc(2026, 12, 9, 12, 0),
      );
      expect(
        name,
        matches(RegExp(r'^2026-12-09-foo bar baz a b c d e f g h\.md$')),
      );

      final fallback = ThreadNotesMarkdownExporter.suggestedFileName(
        threadTitle: '///:::***\n',
        threadId: '999',
        exportedAt: DateTime.utc(2026, 12, 9, 12, 0),
      );
      expect(fallback, '2026-12-09-thread-999.md');

      final truncated = ThreadNotesMarkdownExporter.suggestedFileName(
        threadTitle: '这是一段非常非常非常长的中文测试标题用于验证文件名自动截断逻辑是否正常运作不会过长',
        threadId: '888',
        exportedAt: DateTime.utc(2026, 12, 9, 12, 0),
        maxTitleChars: 12,
      );
      expect(truncated, '2026-12-09-这是一段非常非常非常长的.md');
    });
  });
}
