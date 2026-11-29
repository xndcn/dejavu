import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

void main() {
  test(
    'file codec preserves v1 old tuples and deterministic optional metadata',
    () {
      for (final old in [
        '{"v":1,"b":[["file","old-token","test.zip"]]}',
        '{"v":1,"b":[["file","42","test.zip",17]]}',
      ]) {
        final decoded = ContentCodec.decode(old);
        expect(ContentCodec.encode(decoded), old);
        expect(decoded.validate(), isEmpty);
      }
      final content = Content([
        FileBlock(
          attachmentId: '42',
          filename: 'test.zip',
          downloadUrl: 'https://forum.test/forum/attachment.php?aid=test',
          downloadCount: 0,
          uploadedAt: DateTime.parse('2026-11-29T11:54:00+08:00'),
          description: '说明',
        ),
      ]);
      final encoded = ContentCodec.encode(content);
      expect(
        encoded,
        '{"v":1,"b":[["file","42","test.zip",null,{"u":"https://forum.test/forum/attachment.php?aid=test","n":0,"t":"2026-11-29T03:54:00.000Z","d":"说明"}]]}',
      );
      expect(ContentCodec.decode(encoded), content);
      expect(content.validate(), isEmpty);
      expect(
        Content(const [
          FileBlock(
            attachmentId: '42',
            filename: 'test.zip',
            downloadUrl: 'https:/attachment.php',
            sizeBytes: -1,
            downloadCount: -2,
          ),
        ]).validate(),
        hasLength(3),
      );
    },
  );

  test('author and board models preserve independent attachment markers', () {
    final date = DateTime.utc(2026);
    final item = UserThreadItem(
      threadId: '42',
      title: 'topic',
      boardId: '2',
      boardName: 'board',
      authorId: '3',
      authorName: 'author',
      createdDate: date,
      replyCount: 0,
      viewCount: 0,
      lastPostAt: date,
      lastPosterName: 'author',
      hasAttachment: true,
    );
    final json = item.toJson();
    expect(UserThreadItem.fromJson(json).hasAttachment, isTrue);
    expect(
      UserThreadItem.fromJson(json..remove('hasAttachment')).hasAttachment,
      isFalse,
    );
    ThreadSummary summary({bool hasAttachment = false}) => ThreadSummary(
      id: '42',
      title: 'topic',
      boardId: '2',
      authorId: '3',
      authorName: 'author',
      createdDate: date,
      replyCount: 0,
      viewCount: 0,
      lastPostAt: date,
      lastPosterName: 'author',
      hasAttachment: hasAttachment,
    );
    expect(summary().hasAttachment, isFalse);
    expect(summary(hasAttachment: true), isNot(summary()));
    expect(
      summary(hasAttachment: true).hashCode,
      summary(hasAttachment: true).hashCode,
    );
  });
}
