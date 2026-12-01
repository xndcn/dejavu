import 'package:ai_core/ai_core.dart';
import 'package:drift/native.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:test/test.dart';

class _Photography implements BoardAiExtension {
  const _Photography({this.enabled = true});
  static const exposure = SummaryMode('exposure');
  static const prompt = AiPromptDefinition(
    AiPromptKey('photoExposure'),
    '曝光分析',
    '核对曝光参数',
    '引用楼层 [n]',
    summaryMode: exposure,
  );
  @override
  final bool enabled;
  @override
  String get id => 'photography';
  @override
  List<AiPromptDefinition> get prompts => const [prompt];
  @override
  Set<String> get sectionTitles => const {};
  @override
  String editionInstruction(AiPromptKey key, Iterable<EditionSource> sources) =>
      '';
  @override
  String evidence(ThreadSummary thread) => '';
  @override
  List<String> starterQuestions(String? board) => const [];
}

class _RecordingProvider implements LlmProvider {
  final systems = <String>[];
  @override
  String get id => 'test';
  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async* {
    systems.add(messages.first.content);
    yield const LlmChunk(text: 'ISO 100 [1]', finishReason: 'stop');
  }

  @override
  Future<LlmResponse> chat(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) => throw UnsupportedError('stream only');
  @override
  Future<List<String>> listModels({LlmCancelToken? cancelToken}) async => [];
  @override
  Future<Duration> testConnection({LlmCancelToken? cancelToken}) async =>
      Duration.zero;
  @override
  void close() {}
}

void main() {
  test(
    'install one extension to select, customize, generate and reopen its lens',
    () async {
      final db = DejavuDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalog = BoardCatalog(
        'site',
        const [Board(id: 'art', name: '摄影'), Board(id: 'news', name: '新闻')],
        bindings: const {
          'photography': {'art'},
        },
        defaultLenses: const {'art': 'exposure'},
      );
      final ai = BoardIntelligence(catalog, const [_Photography()]);
      final overrides = DriftPromptOverrideStore(db);
      final registry = ai.prompts(store: overrides);
      final mode = ai.defaultLens('art');
      expect(mode, _Photography.exposure);
      expect(ai.lenses('news'), isNot(contains(mode)));
      expect(ai.availablePrompts, contains(_Photography.prompt));
      await overrides.save(PromptOverride(_Photography.prompt.key, '检查快门速度'));
      final posts = [
        Post(
          id: 'p',
          sortKey: 1,
          authorId: 'a',
          authorName: 'A',
          postedAt: DateTime.utc(2026),
          content: Content([
            TextBlock([const TextRun('ISO 100')]),
          ]),
          contentHash: 'h',
          rawHtml: 'ISO 100',
        ),
      ];
      final preview = await ThreadSummaryService.previewSummaryPrompt(
        threadTitle: '照片',
        posts: posts,
        mode: mode,
        prompts: registry,
      );
      final provider = _RecordingProvider();
      final service = ThreadSummaryService(
        provider: provider,
        summaryStore: DriftSummaryStore(db),
        usageLedger: DriftUsageLedger(db),
        model: 'test',
        prompts: registry,
      );
      await service.summarize(
        siteId: 'site',
        threadId: 't',
        threadTitle: '照片',
        posts: posts,
        mode: mode,
      );
      expect(provider.systems.single, '检查快门速度\n\n引用楼层 [n]');
      expect(preview.messages.first.content, provider.systems.single);

      final store = DriftSummaryStore(db);
      final archive = (await store.load('site', 't'))!;
      expect(archive.mode, _Photography.exposure);
      expect((await store.watch('site', 't').first)!.mode, mode);
      expect(archive.summaryMd, contains('ISO 100'));
      final disabled = BoardIntelligence(catalog, const [
        _Photography(enabled: false),
      ]);
      expect(disabled.lenses('art'), isNot(contains(mode)));
      expect(disabled.availablePrompts, isNot(contains(_Photography.prompt)));
      expect(disabled.prompts().labelFor(archive.mode), '曝光分析');
      expect(
        BoardIntelligence(catalog, []).prompts().labelFor(archive.mode),
        'exposure',
      );
    },
  );
}
