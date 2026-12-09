import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

void main() {
  group('compose models', () {
    test('ComposeTarget copyWith and value equality', () {
      final t = ComposeTarget(
        postId: '75008004',
        floor: 1,
        authorName: 'DTHY',
        authorId: '547409',
        postedAt: DateTime.utc(2026, 12, 8, 14, 2),
        timeText: '2026-12-8 22:02',
        excerpt: '看起来很好玩的样子',
      );
      final same = t.copyWith();
      expect(same, equals(t));
      expect(same.hashCode, equals(t.hashCode));

      final trimmed = t.copyWith(excerpt: '很好玩', floor: 2);
      expect(trimmed.excerpt, '很好玩');
      expect(trimmed.floor, 2);
      expect(trimmed, isNot(equals(t)));
    });

    test('BoardThreadType equality and hashCode', () {
      const a = BoardThreadType(id: '38', name: '大杂烩');
      const b = BoardThreadType(id: '38', name: '大杂烩');
      const c = BoardThreadType(id: '56', name: 'Discovery');
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });

    test('ComposeOptions JSON round-trip and copyWith', () {
      const opts = ComposeOptions(
        useSignature: true,
        watchReplies: true,
        reverseOrder: false,
        disableUrlParse: true,
        disableSmilies: false,
      );
      final decoded = ComposeOptions.fromJson(opts.toJson());
      expect(decoded, equals(opts));
      expect(decoded.hashCode, equals(opts.hashCode));

      final updated = opts.copyWith(reverseOrder: true, disableSmilies: true);
      expect(updated.reverseOrder, isTrue);
      expect(updated.disableSmilies, isTrue);
      expect(updated, isNot(equals(opts)));
    });

    test('ComposeAttachment JSON round-trip and copyWith flags', () {
      const pending = ComposeAttachment(
        localId: 'att-1',
        filePath: '/tmp/a.jpg',
        filename: 'a.jpg',
        sizeBytes: 120000,
        originalSizeBytes: 9400000,
        width: 1600,
        height: 1200,
        description: '开箱图',
        optimized: true,
        exifStripped: true,
      );
      expect(pending.isUploaded, isFalse);

      final uploaded = pending.copyWith(
        remoteAid: '998123',
        uploadHash: 'abcd1234',
        status: ComposeAttachmentStatus.uploaded,
        progress: 1.0,
        errorMessage: 'transient',
      );
      expect(uploaded.isUploaded, isTrue);

      final roundTripped = ComposeAttachment.fromJson(uploaded.toJson());
      expect(roundTripped.remoteAid, '998123');
      expect(roundTripped.uploadHash, 'abcd1234');
      expect(roundTripped.isUploaded, isTrue);
      expect(roundTripped.originalSizeBytes, 9400000);
      expect(roundTripped.width, 1600);
      expect(roundTripped.height, 1200);
      expect(roundTripped.optimized, isTrue);
      expect(roundTripped.exifStripped, isTrue);
      expect(roundTripped.description, '开箱图');

      final cleared = uploaded.copyWith(
        clearRemoteAid: true,
        clearUploadHash: true,
        clearError: true,
        status: ComposeAttachmentStatus.pending,
        progress: 0,
      );
      expect(cleared.remoteAid, isNull);
      expect(cleared.uploadHash, isNull);
      expect(cleared.errorMessage, isNull);
      expect(cleared.isUploaded, isFalse);
      expect(cleared, equals(pending));
      expect(cleared.hashCode, equals(pending.hashCode));
    });

    test(
      'ComposeFormSpec helpers and UploadedAttachment / PostSubmitResult',
      () {
        final spec = ComposeFormSpec(
          formhash: '00000000',
          posttime: '1796779583',
          boardId: '2',
          allowAttach: true,
          uploadUid: '1',
          uploadHash: 'hash00',
          availableTypes: const <BoardThreadType>[
            BoardThreadType(id: '38', name: '大杂烩'),
          ],
        );
        expect(spec.canUploadImages, isTrue);
        expect(spec.requiresVerification, isFalse);

        final guarded = ComposeFormSpec(
          formhash: '00000000',
          posttime: '1796779583',
          allowAttach: true,
          seccodeRequired: true,
        );
        expect(guarded.canUploadImages, isFalse);
        expect(guarded.requiresVerification, isTrue);

        const u1 = UploadedAttachment(aid: '12', isImage: true);
        const u2 = UploadedAttachment(aid: '12', isImage: true);
        expect(u1, equals(u2));
        expect(u1.hashCode, equals(u2.hashCode));

        const r1 = PostSubmitResult(
          threadId: '3479930',
          postId: '75008999',
          boardId: '2',
          page: 1,
          redirectUrl: 'viewthread.php?tid=3479930',
        );
        const r2 = PostSubmitResult(
          threadId: '3479930',
          postId: '75008999',
          boardId: '2',
          page: 1,
          redirectUrl: 'viewthread.php?tid=3479930',
        );
        expect(r1, equals(r2));
        expect(r1.hashCode, equals(r2.hashCode));
        expect(ForumCapability.values, contains(ForumCapability.posting));
      },
    );
  });
}
