import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

void main() {
  test(
    'FavoriteThreadEntry, FavoriteThreadsPage, and LocalPostNote value equality & copyWith',
    () {
      final t1 = DateTime.utc(2026, 12, 8, 10, 0);
      final t2 = DateTime.utc(2026, 12, 8, 12, 0);

      final entryA = FavoriteThreadEntry(
        threadId: '1879739',
        favId: '1879739',
        title: '你的知识需要管理',
        boardId: '2',
        boardName: 'Discovery',
        replyCount: 525,
        lastPostAt: t1,
        lastPoster: '洋叶子',
        favoritedAt: t2,
      );
      final entryB = FavoriteThreadEntry(
        threadId: '1879739',
        favId: '1879739',
        title: '你的知识需要管理',
        boardId: '2',
        boardName: 'Discovery',
        replyCount: 525,
        lastPostAt: t1,
        lastPoster: '洋叶子',
        favoritedAt: t2,
      );
      expect(entryA, equals(entryB));
      expect(entryA.hashCode, equals(entryB.hashCode));

      final pageA = FavoriteThreadsPage(
        items: <FavoriteThreadEntry>[entryA],
        page: 1,
        totalPages: 5,
        nextPagePath: 'my.php?item=favorites&type=thread&page=2',
        totalCount: 350,
      );
      final pageB = FavoriteThreadsPage(
        items: <FavoriteThreadEntry>[entryB],
        page: 1,
        totalPages: 5,
        nextPagePath: 'my.php?item=favorites&type=thread&page=2',
        totalCount: 350,
      );
      expect(pageA, equals(pageB));
      expect(pageA.hashCode, equals(pageB.hashCode));
      expect(
        FavoriteThreadsPage(items: const <FavoriteThreadEntry>[]),
        isNot(equals(pageA)),
      );

      expect(LocalPostNoteLiveStatus.parse('ok'), LocalPostNoteLiveStatus.ok);
      expect(
        LocalPostNoteLiveStatus.parse('edited'),
        LocalPostNoteLiveStatus.edited,
      );
      expect(
        LocalPostNoteLiveStatus.parse('deleted'),
        LocalPostNoteLiveStatus.deleted,
      );
      expect(
        LocalPostNoteLiveStatus.parse('unknown'),
        LocalPostNoteLiveStatus.ok,
      );

      final content = Content(<Block>[
        TextBlock(<Inline>[const TextRun('测试正文摘录')]),
      ]);
      final note = LocalPostNote(
        siteId: '4d4y',
        threadId: '1879739',
        postId: '9001',
        floor: 38,
        page: 2,
        boardId: '2',
        boardName: 'Discovery',
        threadTitle: '知识管理',
        authorId: '100',
        authorName: 'alice',
        isOp: false,
        postedAt: t1,
        savedAt: t2,
        updatedAt: t2,
        content: content,
        plainText: '测试正文摘录',
        contentHash: 'abc123',
        noteText: '  核心观点  ',
        imageCount: 2,
        coverImageUrl: 'https://img.example/1.jpg',
        clientTag: 'via iPhone',
        liveStatus: LocalPostNoteLiveStatus.ok,
        rawHtml: '<p>测试正文摘录</p>',
        parserVersion: 3,
      );
      expect(note.hasNote, isTrue);

      final edited = note.copyWith(
        noteText: '',
        clearCoverImageUrl: true,
        clearClientTag: true,
        liveStatus: LocalPostNoteLiveStatus.edited,
        liveEditedAt: t2,
        livePreviewDiff: 'new text',
      );
      expect(edited.hasNote, isFalse);
      expect(edited.coverImageUrl, isNull);
      expect(edited.clientTag, isNull);
      expect(edited.liveStatus, LocalPostNoteLiveStatus.edited);
      expect(edited, isNot(equals(note)));
      expect(note.copyWith(), equals(note));
      expect(note.copyWith().hashCode, equals(note.hashCode));
      expect(ForumCapability.values, contains(ForumCapability.favorites));
    },
  );
}
