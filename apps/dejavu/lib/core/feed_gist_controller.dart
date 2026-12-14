part of 'providers.dart';

final threadGistStoreProvider = Provider<ThreadGistStore>(
  (ref) => DriftThreadGistStore(ref.watch(forumRepositoryProvider).db),
);

final feedGistBackfillProvider = FutureProvider<void>((ref) async {
  final store = ref.watch(threadGistStoreProvider);
  final site = ref.watch(forumRepositoryProvider).siteId;
  final prefs = ref.watch(appDependenciesProvider).prefs;
  final key = 'dejavu_gists_backfilled_v23_$site';
  if (store is DriftThreadGistStore && prefs.getBool(key) != true) {
    await store.backfillFromExistingSummariesAndBriefs(site);
    await prefs.setBool(key, true);
  }
});

final threadGistServiceProvider = Provider<ThreadGistService?>((ref) {
  // Appearance changes, including the inline toggle, should not close a live client.
  ref.watch(
    appSettingsProvider.select(
      (s) => (
        s.aiEnabled,
        s.llmPresetId,
        s.llmBaseUrl,
        s.llmApiMode,
        s.llmModel,
        s.apiKey,
        s.contextWindow,
        s.maxOutputTokens,
        s.dailyTokenLimit,
        s.monthlyTokenLimit,
        s.inputPricePerMillion,
        s.outputPricePerMillion,
      ),
    ),
  );
  final settings = ref.read(appSettingsProvider);
  if (settings.apiKey.trim().isEmpty) return null;
  final provider = ref
      .watch(appDependenciesProvider)
      .createLlmProvider(
        settings,
        featureTag: AiFeature.threadGist.name,
        reasoningEffortOverride: LlmReasoningEffort.none,
      );
  if (provider == null) return null;
  ref.onDispose(provider.close);
  return ThreadGistService(
    request: EditorialRequest(
      provider: provider,
      model: settings.llmModel,
      usageLedger: ref.watch(usageLedgerProvider),
      budget: settings.toBudgetConfig(),
      prompts: ref
          .watch(boardIntelligenceProvider)
          .prompts(store: ref.watch(promptOverrideStoreProvider)),
    ),
    store: ref.watch(threadGistStoreProvider),
    loadPosts: ref.watch(forumRepositoryProvider).loadThreadPostsForGist,
  );
});

final feedGistControllerProvider =
    NotifierProvider<FeedGistController, FeedGistState>(FeedGistController.new);

class FeedGistState {
  const FeedGistState({
    this.runningThreadIds = const {},
    this.stages = const {},
    this.batch,
  });
  final Set<String> runningThreadIds;
  final Map<String, String> stages;
  final AiStageProgress? batch;
  bool get batchRunning => batch != null;
  int get batchCompleted => batch?.stepIndex ?? 0;
  int get batchTotal => batch?.totalSteps ?? 0;
  String? get batchStageLabel => batch?.title;
}

typedef FeedGistNotice = ({String message, AiSettingsTab? settings});

class FeedGistController extends Notifier<FeedGistState> {
  final _tokens = <String, LlmCancelToken>{};
  final _stages = <String, String>{};
  LlmCancelToken? _batch;
  AiStageProgress? _progress;

  @override
  FeedGistState build() {
    // A batch belongs to the list where the user started it. Do not spend
    // more tokens once its controls disappear or its scope changes.
    ref.listen(appSettingsProvider.select((s) => s.feedGistEnabled), (
      _,
      enabled,
    ) {
      if (!enabled) stopBatch();
    });
    ref.listen(activeParentBoardProvider, (_, _) => stopBatch());
    ref.listen(activeSubforumIdProvider, (_, _) => stopBatch());
    ref.listen(activeFeedModeProvider, (_, _) => stopBatch());
    ref.listen(activeNavTabProvider, (_, _) => stopBatch());
    ref.onDispose(() {
      stopBatch();
      for (final token in _tokens.values.toList()) {
        token.cancel();
      }
    });
    return const FeedGistState();
  }

  void stopBatch() => _batch?.cancel();
  void stopThread(String id) => _tokens[id]?.cancel();
  void _publish() {
    if (ref.mounted) {
      state = FeedGistState(
        runningThreadIds: Set.unmodifiable(_tokens.keys),
        stages: Map.unmodifiable(_stages),
        batch: _progress,
      );
    }
  }

  Future<FeedGistNotice?> run(
    List<String> ids, {
    required bool batch,
    required Set<String> refreshIds,
  }) async {
    if (ids.isEmpty) return null;
    if (_batch != null ||
        (batch && _tokens.isNotEmpty) ||
        _tokens.length >= 2) {
      return (message: '速览生成中，请稍后再试', settings: null);
    }
    if (_tokens.containsKey(ids.first)) return null;
    final service = ref.read(threadGistServiceProvider);
    if (service == null) {
      return (
        message: '请在 AI 设置中启用 AI 并配置模型和 API Key',
        settings: AiSettingsTab.connection,
      );
    }
    final site = ref.read(forumRepositoryProvider).siteId;
    final token = LlmCancelToken();
    try {
      if (batch) {
        _batch = token;
        await service.generateBatch(
          site,
          ids,
          cancelToken: token,
          refreshIds: refreshIds,
          onStart: (id, child) {
            _tokens[id] = child;
            _publish();
          },
          onThreadProgress: (id, p) => _stages[id] = p.title,
          onProgress: (p) {
            _progress = p;
            _publish();
          },
          onComplete: (id, _) {
            _tokens.remove(id);
            _stages.remove(id);
            _publish();
          },
        );
      } else {
        final id = ids.single;
        _tokens[id] = token;
        _publish();
        await service.generate(
          site,
          id,
          cancelToken: token,
          forceRefreshTail: refreshIds.contains(id),
          onProgress: (p) {
            _stages[id] = p.title;
            _publish();
          },
        );
      }
    } catch (e) {
      if (token.isCancelled) return null;
      return switch (e) {
        LlmBudgetExceededException() => (
          message: e.message,
          settings: AiSettingsTab.usageAndBudget,
        ),
        ForumException() => (message: '无法读取首末页，请稍后重试', settings: null),
        LlmAuthException() => (
          message: '模型认证失败，请检查 API Key',
          settings: AiSettingsTab.connection,
        ),
        _ => (
          message: '速览未能全部生成，已保留原有内容，请检查网络与 AI 设置',
          settings: AiSettingsTab.connection,
        ),
      };
    } finally {
      if (batch) {
        _batch = null;
        _progress = null;
      } else {
        _tokens.remove(ids.single);
        _stages.remove(ids.single);
      }
      _publish();
    }
    return null;
  }
}
