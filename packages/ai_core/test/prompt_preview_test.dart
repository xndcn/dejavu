import 'package:ai_core/ai_core.dart';
import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

void main() {
  test(
    'offline summary preview resolves actual prompt and compressor in every mode',
    () async {
      final posts = [
        Post(
          id: 'p',
          sortKey: 1,
          authorName: 'A',
          authorId: 'a',
          postedAt: DateTime.utc(2026),
          content: Content([
            TextBlock([const TextRun('正文')]),
          ]),
          rawHtml: '<p>正文</p>',
          contentHash: 'h',
        ),
      ];
      for (final def in const PromptRegistry().definitions) {
        final mode = def.summaryMode;
        if (mode == null) continue;
        final v = await ThreadSummaryService.previewSummaryPrompt(
          threadTitle: '标题',
          posts: posts,
          mode: mode,
          boardName: 'Discovery',
          contextWindow: 64,
          calibrationFactor: 10,
        );
        final system = await const PromptRegistry().resolve(
          def.key,
          variables: {'board_name': 'Discovery'},
        );
        expect(v.messages.first.content, system.text);
        expect(v.compressedText, PostCompressor.compress(posts).joinUnits());
        expect(v.messages.last.content, '帖子标题：标题\n\n${v.compressedText}');
        expect(
          v.estimatedPromptTokens,
          const TokenEstimator(
            calibrationFactor: 10,
          ).estimateMessages(v.messages),
        );
        expect(v.willChunk, isTrue);
        expect(v.postCount, 1);
      }
    },
  );
}
