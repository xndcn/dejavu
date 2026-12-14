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

  test(
    'daily catchup prompts register new keys, retire old keys, protect protocolGuard, and fill （未设置）',
    () async {
      const registry = PromptRegistry(userInterests: '');
      expect(registry.definitions.length, 29);
      expect(registry.forKey(AiPromptKey.dailyCatchupBrief), isNotNull);
      expect(registry.forKey(AiPromptKey.dailyCatchupTriage), isNotNull);
      expect(registry.forKey(AiPromptKey.dailyCatchupCard), isNotNull);
      expect(registry.forKey(AiPromptKey.dailyDayRecap), isNotNull);
      expect(registry.forKey(AiPromptKey.readerMemoryDream), isNotNull);
      expect(registry.forKey(const AiPromptKey('dailyDelta')), isNull);
      expect(registry.forKey(const AiPromptKey('dailyTriage')), isNull);
      expect(registry.forKey(const AiPromptKey('dailyPersonalRecap')), isNull);
      expect(registry.forKey(const AiPromptKey('dailyRecap')), isNull);

      for (final key in const <AiPromptKey>[
        AiPromptKey.dailyCatchupBrief,
        AiPromptKey.dailyCatchupTriage,
        AiPromptKey.dailyCatchupCard,
        AiPromptKey.dailyDayRecap,
      ]) {
        final def = registry.forKey(key)!;
        expect(def.supportsFullOverride, isFalse);
        expect(def.protocolGuard, contains('【共同铁律】'));
        final resolved = await registry.resolve(
          key,
          variables: const {'date': '2026-12-11'},
        );
        expect(resolved.text, contains('【共同铁律】'));
        expect(resolved.text, isNot(contains('{{')));
      }

      final triage = await registry.resolve(
        AiPromptKey.dailyCatchupTriage,
        variables: const {'date': '2026-12-11'},
      );
      expect(triage.text, contains('读者偏好：（未设置）'));
      expect(triage.text, contains('最多 10 篇'));

      final recap = await registry.resolve(
        AiPromptKey.dailyDayRecap,
        variables: const {'date': '2026-12-10'},
      );
      expect(recap.text, contains('读者偏好与记忆：\n（未设置）'));

      // Full system prompt preview exposes VFS tools (sql/sh/forum_sync, no web)
      // for Hybrid VFS Editor Agent scenarios (`dailyCatchupBrief`, `dailyDayRecap`),
      // while keeping legacy card/triage and dreaming prompts standalone.
      for (final key in const <AiPromptKey>[
        AiPromptKey.dailyCatchupBrief,
        AiPromptKey.dailyDayRecap,
      ]) {
        final fullPreview = composeFullSystemPromptPreview(
          registry: registry,
          scenarioKey: key,
          webMode: FullPromptPreviewWebMode.clientWeb,
        );
        expect(
          fullPreview.tools.map((t) => t.name),
          containsAll(<String>['sql', 'sh', 'forum_sync']),
          reason: '${key.name} should expose bounded VFS tools',
        );
        expect(
          fullPreview.tools.map((t) => t.name),
          isNot(contains('web_search')),
          reason: '${key.name} keeps web_search disabled',
        );
        expect(
          fullPreview.includedPromptKeys,
          contains(AiPromptKey.agentVfsToolGuide),
        );
      }
      for (final key in const <AiPromptKey>[
        AiPromptKey.dailyCatchupTriage,
        AiPromptKey.dailyCatchupCard,
        AiPromptKey.readerMemoryDream,
      ]) {
        final fullPreview = composeFullSystemPromptPreview(
          registry: registry,
          scenarioKey: key,
        );
        expect(fullPreview.tools, isEmpty, reason: '${key.name} has no tools');
        expect(
          fullPreview.includedPromptKeys,
          isNot(contains(AiPromptKey.agentVfsToolGuide)),
        );
      }
    },
  );
}
