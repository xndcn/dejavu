import 'package:ai_core/ai_core.dart';
import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

void main() {
  test(
    'view_image delegates only; both local phases share one stable tool',
    () async {
      const registry = PromptRegistry();
      final outer = (await registry.resolveToolSpec(
        AiPromptKey.toolViewImage,
      ))!;
      expect(
        (outer.schema['properties']! as Map<String, Object?>).keys,
        unorderedEquals(['images', 'question', 'detail']),
      );
      final inner = (await registry.resolveToolSpec(
        AiPromptKey.toolInspectImageDetail,
      ))!;
      for (final phase in [ImageReadingPhase.read, ImageReadingPhase.zoom]) {
        final preview = composeFullSystemPromptPreview(
          registry: registry,
          scenarioKey: AiPromptKey.imageReadingPrompt,
          imagePhase: phase,
        );
        expect(preview.tools.single.name, 'inspect_image_detail');
        expect(preview.systemPrompt, contains('inspect_image_detail'));
        expect(preview.systemPrompt, isNot(contains('read_image_text')));
        expect(preview.tools.single.description, contains('原图裁片'));
        expect(preview.tools.single.schema, inner.schema);
        expect(
          preview.includedPromptKeys,
          isNot(contains(AiPromptKey.toolViewImage)),
        );
      }
    },
  );
  test(
    'vision previews expose only the current operation with workshop overrides',
    () {
      for (final phase in ImageReadingPhase.values) {
        final result = composeFullSystemPromptPreview(
          registry: const PromptRegistry(),
          scenarioKey: AiPromptKey.imageReadingPrompt,
          imagePhase: phase,
          // Persisted workshop keys predate the wire-level rename.
          overrides: const {
            AiPromptKey('toolReadImageText'): PromptOverride(
              AiPromptKey('toolReadImageText'),
              '测试工具说明',
            ),
          },
        );
        expect(result.tools.map((t) => t.name), [
          if (phase.toolName != null) phase.toolName,
        ]);
        if (result.tools.isNotEmpty) {
          expect(result.tools.single.description, startsWith('测试工具说明'));
          expect(result.tools.single.schema['additionalProperties'], false);
        }
        expect(result.systemPrompt, endsWith(phase.rules));
        expect(result.systemPrompt, isNot(contains('{"inspect_image_detail"')));
      }
    },
  );

  test(
    'forum_sync advertises optional search mode, rolling window and PID lookup',
    () async {
      final spec = await const PromptRegistry().resolveToolSpec(
        AiPromptKey.toolForumSync,
      );
      final properties = spec!.schema['properties'] as Map<String, dynamic>;
      expect((properties['search_type'] as Map<String, dynamic>)['enum'], [
        'title',
        'fulltext',
      ]);
      final days = properties['days'] as Map<String, dynamic>;
      expect(days['type'], 'integer');
      expect(days['enum'], [0, 1, 2, 7, 30, 90, 180, 365]);
      expect(days['description'], contains('省略或 0 不限时间'));
      expect((properties['post_id'] as Map<String, dynamic>)['type'], 'string');
      expect(spec.schema['required'], ['action']);
    },
  );

  test(
    'search and single-thread prompts distinguish evidence and next steps',
    () async {
      const registry = PromptRegistry();
      final search = (await registry.resolve(AiPromptKey.forumGlobalQa)).text;
      final guide = (await registry.resolve(
        AiPromptKey.agentVfsToolGuide,
      )).text;
      for (final prompt in [search, guide]) {
        expect(prompt, contains('[T1#4]'));
        expect(prompt, contains('严禁拆'));
        expect(prompt, contains('裸数字'));
      }
      expect(search, contains('默认不限时间'));
      expect(search, isNot(contains('[#n]')));
      expect(search, contains('[I#]'));
      expect(search, contains('不得在自行推演的做法后挂原帖引用'));
      expect(search, contains('缺页属于查询状态'));
      final recap = (await registry.resolve(AiPromptKey.dailyDayRecap)).text;
      expect(recap, contains('不从题名推断正文'));
      expect(recap, contains('仅凭题名推荐补看仍须写「据标题」'));
      expect(recap, isNot(contains('只能说「据标题')));
      expect(
        (await registry.resolve(AiPromptKey.dailyCatchupBrief)).text,
        contains('只能说「据标题'),
      );
      expect(recap, contains('不得用作当日结局'));
      expect(recap, contains('仅有 SQL 结果、标题或同步回执时不得标楼号'));
      expect(guide, contains('单帖'));
      expect(guide, contains('[n]'));

      final summary = (await registry.resolve(
        AiPromptKey.summaryStandard,
      )).text;
      expect(summary, contains('原始错误码与错误提示'));
      final trade = (await registry.resolve(AiPromptKey.summaryTrade)).text;
      expect(trade, contains('已知条件和缺失细项'));
      for (final prompt in [guide, trade]) {
        expect(prompt, contains('按楼层先后'));
        expect(prompt, contains('view_image'));
        expect(prompt, contains('[I#]'));
        expect(prompt, contains('未答复'));
        expect(prompt, contains('待确认'));
      }
      final refresh = (await registry.resolve(
        AiPromptKey.threadQaFollowups,
      )).text;
      for (final prompt in [refresh, followupProtocolSuffix]) {
        expect(prompt, contains('禁止复述'));
        expect(prompt, contains('未展开'));
        expect(prompt, contains('下一步'));
        expect(prompt, isNot(contains('帖内可查')));
      }
      expect(refresh, contains('最多16字'));
      expect(followupProtocolSuffix, contains('最多22字'));
      final lines = followupProtocolSuffix
          .split(followupMarker)
          .last
          .trim()
          .split('\n');
      expect(lines, hasLength(3));
      expect(lines, everyElement(matches(RegExp(r'^- <.+>$'))));
      expect(trade, endsWith(followupProtocolSuffix));
      expect(search, endsWith(followupProtocolSuffix));
    },
  );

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
      expect(registry.definitions.length, 38);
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
