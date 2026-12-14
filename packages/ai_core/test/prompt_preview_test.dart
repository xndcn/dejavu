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
    'daily catchup prompts register keys, omit empty memory noise, and tail-mount scenario-sliced <reader_memory>',
    () async {
      const registry = PromptRegistry();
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
        expect(resolved.text, isNot(contains('（未设置）')));
      }

      final triage = await registry.resolve(
        AiPromptKey.dailyCatchupTriage,
        variables: const {'date': '2026-12-11'},
      );
      expect(triage.text, contains('最多 10 篇'));

      const sampleMemory = ReaderMemoryProfile(
        pinnedInterests: <String>['数码硬件、NAS'],
        stableInterests: <MemoryStableInterest>[
          MemoryStableInterest(id: 's1', topic: '离线工具', why: '多次深读'),
        ],
        explorationEdges: <MemoryExplorationEdge>[
          MemoryExplorationEdge(id: 'e1', direction: '工业设计', bridge: '器物延伸'),
        ],
        muteSignals: <MemoryMuteSignal>[
          MemoryMuteSignal(id: 'm1', pattern: '纯水帖', reason: '秒关'),
        ],
      );

      // Full system prompt preview exposes VFS tools (sql/sh/forum_sync, no web)
      // and tail-mounts Full <reader_memory> for Hybrid VFS Editor Agent scenarios.
      for (final key in const <AiPromptKey>[
        AiPromptKey.dailyCatchupBrief,
        AiPromptKey.dailyDayRecap,
      ]) {
        final fullPreview = composeFullSystemPromptPreview(
          registry: registry,
          scenarioKey: key,
          webMode: FullPromptPreviewWebMode.clientWeb,
          readerMemory: sampleMemory,
          nowMs: 1700000000000,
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
        expect(fullPreview.systemPrompt, endsWith('</reader_memory>'));
        expect(fullPreview.systemPrompt, contains('置顶偏好（最高优先级）：数码硬件、NAS'));
        expect(fullPreview.systemPrompt, contains('破茧方向'));
        expect(fullPreview.systemPrompt, contains('秒关降权'));
        // Static prefix invariant: VFS guide precedes <reader_memory>
        expect(
          fullPreview.systemPrompt.indexOf('【VFS / SQL / Shell 工具协作规范】'),
          lessThan(fullPreview.systemPrompt.indexOf('<reader_memory>')),
        );
      }

      // Interactive Q&A / Global Search receive Core slice only.
      for (final key in const <AiPromptKey>[
        AiPromptKey.forumGlobalQa,
        AiPromptKey.threadQa,
        AiPromptKey.threadQaFollowups,
      ]) {
        final qaPreview = composeFullSystemPromptPreview(
          registry: registry,
          scenarioKey: key,
          readerMemory: sampleMemory,
          nowMs: 1700000000000,
        );
        expect(qaPreview.systemPrompt, endsWith('</reader_memory>'));
        expect(qaPreview.systemPrompt, contains('数码硬件、NAS'));
        expect(qaPreview.systemPrompt, contains('离线工具'));
        expect(qaPreview.systemPrompt, isNot(contains('破茧方向')));
        expect(qaPreview.systemPrompt, isNot(contains('秒关降权')));
      }

      // Thread summaries & member profiles stay strictly objective (no memory injected).
      for (final key in const <AiPromptKey>[
        AiPromptKey.summaryStandard,
        AiPromptKey.summaryDebate,
        AiPromptKey.summaryTakeaways,
        AiPromptKey.summaryTrade,
        AiPromptKey.memberProfile,
        AiPromptKey.memberProfileQa,
      ]) {
        final objPreview = composeFullSystemPromptPreview(
          registry: registry,
          scenarioKey: key,
          readerMemory: sampleMemory,
          nowMs: 1700000000000,
        );
        expect(
          objPreview.systemPrompt,
          isNot(contains('<reader_memory>')),
          reason: '${key.name} must not inject reader memory',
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
