import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/board_scope_picker.dart';
import 'ai_studio_ui_bridge.dart';
import 'forum_agent_context.dart';
import 'forum_intelligence_source.dart';
import '../settings/settings_subpages.dart' show AiEngineSettingsPage;
import 'markdown_editorial_view.dart';
import 'streaming_markdown.dart';
import '../../core/settings_state.dart';
import 'watchlist_editor.dart';

enum IntelligenceHubTab {
  dailyRecap('昨日回顾', FLucideIcons.clock),
  watchlistRadar('关注雷达', FLucideIcons.radar),
  topicBroadsheet('社区专题', FLucideIcons.layoutGrid);

  const IntelligenceHubTab(this.title, this.icon);
  final String title;
  final IconData icon;
}

class _IntelligenceTabNotifier extends Notifier<IntelligenceHubTab> {
  @override
  IntelligenceHubTab build() => IntelligenceHubTab.dailyRecap;
  void set(IntelligenceHubTab tab) => state = tab;
}

final activeIntelligenceTabProvider =
    NotifierProvider<_IntelligenceTabNotifier, IntelligenceHubTab>(
      _IntelligenceTabNotifier.new,
    );

class IntelligenceHubPage extends ConsumerWidget {
  const IntelligenceHubPage({
    required this.onOpenThread,
    required this.onOpenSettings,
    this.providerBuilder,
    super.key,
  });

  final ValueChanged<ThreadSelection> onOpenThread;
  final VoidCallback onOpenSettings;
  final LlmProviderBuilder? providerBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final tab = ref.watch(activeIntelligenceTabProvider);

    return ColoredBox(
      color: tokens.bgCanvas,
      child: Column(
        children: <Widget>[
          SafeArea(
            bottom: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 11),
              decoration: BoxDecoration(
                color: tokens.bgSurface,
                border: Border(
                  bottom: BorderSide(color: tokens.borderHairline),
                ),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 9,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Container(
                              width: 26,
                              height: 26,
                              decoration: BoxDecoration(
                                color: tokens.accentAiSoft,
                                borderRadius: BorderRadius.circular(
                                  DejavuThemeTokens.rSm,
                                ),
                                border: Border.all(
                                  color: tokens.accentAi.withValues(
                                    alpha: 0.28,
                                  ),
                                ),
                              ),
                              child: Icon(
                                FLucideIcons.sparkles,
                                size: 13.5,
                                color: tokens.accentAi,
                              ),
                            ),
                            const SizedBox(width: 9),
                            Text(
                              'AI 情报中心',
                              style: type.sectionHeading.copyWith(fontSize: 16),
                            ),
                          ],
                        ),
                        _HubTabSwitch(
                          active: tab,
                          onChange: (next) {
                            if (next == tab) return;
                            unawaited(HapticFeedback.selectionClick());
                            ref
                                .read(activeIntelligenceTabProvider.notifier)
                                .set(next);
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : DejavuMotion.micro(context),
              switchInCurve: DejavuMotion.microCurve,
              switchOutCurve: Curves.easeOut,
              transitionBuilder: (child, animation) =>
                  FadeTransition(opacity: animation, child: child),
              child: _EditionPage(key: ValueKey(tab), tab: tab, hub: this),
            ),
          ),
        ],
      ),
    );
  }
}

class _HubTabSwitch extends StatelessWidget {
  const _HubTabSwitch({required this.active, required this.onChange});

  final IntelligenceHubTab active;
  final ValueChanged<IntelligenceHubTab> onChange;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: tokens.bgSubtle,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm + 2),
        border: Border.all(color: tokens.borderHairline),
      ),
      child: Wrap(
        spacing: 2,
        runSpacing: 2,
        children: <Widget>[
          for (final choice in IntelligenceHubTab.values)
            TactilePress(
              child: InkWell(
                onTap: () => onChange(choice),
                hoverColor: tokens.accentAi.withValues(alpha: 0.06),
                splashColor: tokens.accentAi.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                child: AnimatedContainer(
                  duration: DejavuMotion.micro(context),
                  curve: DejavuMotion.microCurve,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: active == choice
                        ? tokens.bgSurface
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                    border: Border.all(
                      color: active == choice
                          ? tokens.accentAi.withValues(alpha: 0.28)
                          : Colors.transparent,
                    ),
                    boxShadow: active == choice
                        ? <BoxShadow>[
                            BoxShadow(
                              color: tokens.floatingShadowColor,
                              blurRadius: 6,
                              offset: const Offset(0, 1),
                            ),
                          ]
                        : null,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        choice.icon,
                        size: 13,
                        color: active == choice
                            ? tokens.accentAi
                            : tokens.inkTertiary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        choice.title,
                        style: type.uiLabel.copyWith(
                          fontSize: 12,
                          fontWeight: active == choice
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: active == choice
                              ? tokens.accentAi
                              : tokens.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _EditionPage extends ConsumerStatefulWidget {
  const _EditionPage({required this.tab, required this.hub, super.key});

  final IntelligenceHubPage hub;
  final IntelligenceHubTab tab;

  @override
  ConsumerState<_EditionPage> createState() => _EditionPageState();
}

class _EditionPageState extends ConsumerState<_EditionPage> {
  late final ForumIntelligenceSource _source = ForumIntelligenceSource(
    ref.read(forumRepositoryProvider),
    ref.read(summaryStoreProvider),
    ref.read(hotRadarStoreProvider),
    () => ref.read(boardIntelligenceProvider),
  );
  late final WatchlistRadarService _radar = WatchlistRadarService(_source);

  bool get _recap => widget.tab == IntelligenceHubTab.dailyRecap;
  bool get _watch => widget.tab == IntelligenceHubTab.watchlistRadar;

  late final DateTime _now = DateTime.now();
  late final List<String> _dates = <String>[
    for (var i = 0; i < 14; i++)
      localDateKey(
        DateTime(_now.year, _now.month, _now.day - i - (_recap ? 1 : 0)),
      ),
  ];
  late String _date = _dates.first;
  final AiTextBuffer _buffer = AiTextBuffer();

  List<WatchlistTopic> _topics = <WatchlistTopic>[];
  List<WatchlistHit> _hits = <WatchlistHit>[];
  List<ThreadSummary> _ranked = <ThreadSummary>[];
  Map<String, double> _velocity = <String, double>{};
  Set<String> _unread = <String>{};
  List<EditionSource> _alerts = <EditionSource>[];
  Map<String, int> _stats = <String, int>{};
  Set<String> _cachedFirstPages = <String>{};
  BoardScope _scope = const BoardScope.all();
  bool _onlyUnread = false;
  bool _stale = false;
  Object?
  _error; // Either display text or a model error with a recovery action.
  IntelligenceEdition? _edition;
  StoredDailyDigest? _legacy;
  AiStageProgress? _progress;
  AiStepLedgerSnapshot? _stepLedger;
  final Set<String> _skippedTools = <String>{};
  bool? _sessionWebSearchOverride;
  LlmCancelToken? _running;
  LlmCancelToken? _skip;

  bool _isWebSearchOn(AppSettings settings) =>
      _sessionWebSearchOverride ??
      (settings.webSearchMode != AiWebSearchMode.off);

  AiWebSearchConfig _effectiveWebSearchConfig(AppSettings settings) {
    if (!_isWebSearchOn(settings)) {
      return settings.toWebSearchConfig(sessionEnabled: false);
    }
    final mode = settings.webSearchMode == AiWebSearchMode.off
        ? AiWebSearchMode.auto
        : settings.webSearchMode;
    return AiWebSearchConfig(
      mode: mode,
      searxngUrl: settings.searxngUrl.trim(),
      allowJinaReader: settings.allowJinaReader,
    );
  }

  Map<String, EditorialCitationData> _buildEditionCitations(
    IntelligenceEdition edition,
  ) {
    final map = <String, EditorialCitationData>{};
    final refs = edition.citations;
    for (var i = 0; i < refs.length; i++) {
      final src = refs[i];
      final key = 'T${i + 1}';
      final board = src.boardId.isNotEmpty
          ? _source.repo.catalog.label(src.boardId)
          : '';
      final shortLabel = src.title.length > 14
          ? '${src.title.substring(0, 13)}…'
          : src.title;
      map[key] = EditorialCitationData(
        key: key,
        voice: EditorialCitationVoice.thread,
        code: '¶ $key',
        contextLabel: shortLabel,
        title: src.title,
        excerpt: src.excerpt.isNotEmpty
            ? ThreadSummaryService.extractLeadBrief(src.excerpt, maxChars: 200)
            : '',
        meta: board,
        primaryActionLabel: '打开原帖',
        onPrimaryAction: () => _open(src),
      );
    }
    for (final web in edition.webCitations) {
      if (web.key.isEmpty) continue;
      final url = web.url ?? '';
      map[web.key] = EditorialCitationData(
        key: web.key,
        voice: EditorialCitationVoice.web,
        code: '↗',
        contextLabel: web.label.isNotEmpty ? web.label : extractWebDomain(url),
        title: web.title.isNotEmpty ? web.title : url,
        excerpt: web.excerpt,
        meta: url,
        primaryActionLabel: '在浏览器打开 ↗',
        onPrimaryAction: url.isEmpty
            ? null
            : () => unawaited(launchExternalCitationUrl(url)),
      );
    }
    return map;
  }

  late final StreamSubscription<List<WatchlistTopic>> _subscription;
  StreamSubscription<Object?>? _localChanges;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    _subscription = ref.read(watchlistStoreProvider).watch().listen((value) {
      _topics = value;
      unawaited(_load());
    });
    final db = _source.repo.db;
    _localChanges = db
        .tableUpdates()
        .where(
          (events) => events.any(
            (e) => const <String>{
              'ai_prompt_override',
              'thread_page',
              'thread_meta',
              'read_state',
              'daily_read_log',
              'reading_activity',
            }.contains(e.table),
          ),
        )
        .listen((_) {
          if (_running == null) unawaited(_load());
        });
  }

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    unawaited(_localChanges?.cancel());
    _running?.cancel();
    _buffer.dispose();
    super.dispose();
  }

  EditionStore get _store => switch (widget.tab) {
    IntelligenceHubTab.dailyRecap => ref.read(dailyRecapStoreProvider),
    IntelligenceHubTab.watchlistRadar => ref.read(
      watchlistBriefingStoreProvider,
    ),
    IntelligenceHubTab.topicBroadsheet => ref.read(
      topicBroadsheetStoreProvider,
    ),
  };

  PromptRegistry get _prompts => ref
      .read(boardIntelligenceProvider)
      .prompts(
        store: ref.read(promptOverrideStoreProvider),
        userInterests: ref.read(appSettingsProvider).aiUserInterests,
      );

  Future<void> _load() async {
    final rev = ++_revision;
    final registry = _prompts;
    final legacyStore = ref.read(dailyDigestStoreProvider);
    try {
      final loaded = await _store.load(_source.siteId, _date);
      final key = switch (widget.tab) {
        IntelligenceHubTab.dailyRecap => AiPromptKey.dailyRecap,
        IntelligenceHubTab.watchlistRadar => AiPromptKey.watchlistRadar,
        IntelligenceHubTab.topicBroadsheet => AiPromptKey.topicBroadsheet,
      };
      final prompt = await registry.resolve(
        key,
        variables: editionVariables(
          loaded?.dateKey ?? _date,
          _topics,
          extension: _source.intelligence,
          key: key,
          sources: loaded?.sources ?? [],
        ),
      );
      final pool = _recap
          ? <ThreadSummary>[]
          : await _source.cachedCandidates(
              boardIds: _watch
                  ? _radar.candidateBoardIds(_topics, _scope)
                  : null,
            );
      final cutoff = DateTime.now().subtract(const Duration(hours: 24));
      pool.removeWhere((t) => t.lastPostAt.isBefore(cutoff));
      final matches = _watch
          ? await _radar.match(_topics, pool)
          : <WatchlistHit>[];
      final speeds = _watch || _recap
          ? <String, double>{}
          : await _source.velocities(pool);
      final unreadIds = _watch || _recap
          ? <String>{}
          : await _source.unread(pool);
      pool.removeWhere((t) => t.isSticky);
      pool.sort((a, b) => (speeds[b.id] ?? 0).compareTo(speeds[a.id] ?? 0));
      final read = _recap ? await _source.reads(_date) : <DailyFootprint>[];
      final updates = await DailyRecapService.followupAlerts(_source, read);
      final seconds = _recap ? await _source.activeSeconds(_date) : 0;
      final archive = !_recap && !_watch && loaded == null
          ? await legacyStore.load(_source.siteId, _date, 'all')
          : null;
      final available = <String>{};
      if (_recap && loaded != null) {
        for (final s in loaded.missedHighlights) {
          if (await _source.repo.cachedFirstPage(s.threadId) != null) {
            available.add(s.threadId);
          }
        }
      }
      if (!mounted || rev != _revision) return;
      setState(() {
        _edition = loaded;
        _legacy = archive;
        _stale = loaded != null && loaded.promptHash != prompt.promptHash;
        _hits = matches;
        _ranked = pool;
        _velocity = speeds;
        _unread = unreadIds;
        _alerts = updates;
        _cachedFirstPages = available;
        _stats = DailyRecapService.readingStats(
          read.map((r) => r.source).toList(),
          seconds,
        );
      });
    } catch (_) {
      if (mounted && rev == _revision) setState(() => _error = '读取本地情报失败');
    }
  }

  Future<void> _run({bool syncOnly = false}) async {
    if (_running != null) return;
    final settings = ref.read(appSettingsProvider);
    final deps = ref.read(appDependenciesProvider);
    final webConfig = _effectiveWebSearchConfig(settings);
    final provider = syncOnly
        ? null
        : (widget.hub.providerBuilder == null
              ? deps.createLlmProvider(
                  settings,
                  featureTag: _recap
                      ? 'daily_recap'
                      : _watch
                      ? 'watchlist_radar'
                      : 'topic_broadsheet',
                  webSearchConfigOverride: webConfig,
                  onProtocolNegotiated: (baseUrl, model, protocol) {
                    if (!mounted) return;
                    unawaited(
                      ref
                          .read(appSettingsProvider.notifier)
                          .recordNegotiatedProtocol(baseUrl, model, protocol),
                    );
                  },
                )
              : widget.hub.providerBuilder!(settings));
    if (!syncOnly && provider == null) {
      setState(() => _error = '请先在设置中配置 AI 模型端点');
      return;
    }

    final token = LlmCancelToken();
    final peek = LlmCancelToken();
    _revision++;
    _skippedTools.clear();
    setState(() {
      _running = token;
      _skip = peek;
      _error = null;
      _stepLedger = const AiStepLedgerSnapshot(
        phase: AiRunPhase.tooling,
        steps: <AiStepEntry>[],
        elapsedMs: 0,
        headline: '整理本地素材',
      );
      _progress = AiStageProgress(
        stepIndex: 1,
        totalSteps: _recap
            ? 4
            : syncOnly
            ? 1
            : 2,
        fraction: 0,
        title: '整理本地素材',
        detail: '读取 $_date 的帖子',
      );
    });

    void report(AiStageProgress p) {
      if (mounted && !token.isCancelled) setState(() => _progress = p);
    }

    void reportLedger(AiStepLedgerSnapshot snapshot) {
      if (mounted && !token.isCancelled) setState(() => _stepLedger = snapshot);
    }

    void delta(String s) {
      if (mounted && !token.isCancelled) {
        if (_stepLedger?.phase == AiRunPhase.tooling) {
          setState(
            () => _stepLedger = AiStepLedgerSnapshot(
              phase: AiRunPhase.streaming,
              headline: '正在撰写简报正文…',
              steps: _stepLedger?.steps ?? const <AiStepEntry>[],
              elapsedMs: _stepLedger?.elapsedMs ?? 0,
            ),
          );
        }
        _buffer.append(s);
      }
    }

    try {
      if (syncOnly) {
        await _radar.sync(
          token,
          topics: _topics,
          filter: _scope,
          onProgress: (p) => report(
            AiStageProgress(
              stepIndex: 1,
              totalSteps: 1,
              fraction: p.fraction * 2,
              title: p.title,
              detail: p.detail,
            ),
          ),
        );
      } else {
        final agentForum = ForumAgentContext(
          repository: _source.repo,
          intelligenceSource: _source,
        );
        final request = EditorialRequest(
          provider: provider!,
          usageLedger: ref.read(usageLedgerProvider),
          model: settings.llmModel,
          budget: settings.toBudgetConfig(),
          prompts: _prompts,
          webSearchConfig: webConfig,
        );
        switch (widget.tab) {
          case IntelligenceHubTab.dailyRecap:
            await DailyRecapService(
              _source,
              request,
              ref.read(dailyRecapStoreProvider),
            ).generate(
              dateKey: _date,
              cancelToken: token,
              skipPeek: peek,
              topics: _topics,
              agentForum: agentForum,
              webSearchEnabled: webConfig.isEnabled,
              onProgress: report,
              onStepLedger: reportLedger,
              onTextDelta: delta,
            );
          case IntelligenceHubTab.watchlistRadar:
            await _radar.generate(
              request,
              ref.read(watchlistBriefingStoreProvider),
              _topics,
              filter: _scope,
              cancelToken: token,
              agentForum: agentForum,
              webSearchEnabled: webConfig.isEnabled,
              onProgress: report,
              onStepLedger: reportLedger,
              onTextDelta: delta,
            );
          case IntelligenceHubTab.topicBroadsheet:
            await TopicBroadsheetService(
              _source,
              request,
              ref.read(topicBroadsheetStoreProvider),
            ).generate(
              _date,
              topics: _topics,
              cancelToken: token,
              agentForum: agentForum,
              webSearchEnabled: webConfig.isEnabled,
              onProgress: report,
              onStepLedger: reportLedger,
              onTextDelta: delta,
            );
        }
      }
      if (mounted && !token.isCancelled) {
        unawaited(HapticFeedback.lightImpact());
      }
    } catch (e) {
      if (mounted && !token.isCancelled) {
        setState(
          () => _error = e is LlmException
              ? e
              : e is StateError
              ? e.message
              : '同步失败，请检查论坛连接后重试',
        );
      }
    } finally {
      provider?.close();
      if (mounted) {
        setState(() {
          _running = null;
          _progress = null;
          _buffer.clear();
        });
        await _load();
      }
    }
  }

  void _open(EditionSource s) => widget.hub.onOpenThread(
    ThreadSelection(
      threadId: s.threadId,
      boardId: s.boardId,
      initialTitle: s.title,
      locator: s.lastReadPostId == null
          ? const PageNumber(1)
          : ContainingPost(s.lastReadPostId!),
    ),
  );

  void _cite(String tag) {
    final n = int.tryParse(tag.replaceFirst('T', '')) ?? 0;
    final refs = _edition?.citations ?? const <EditionSource>[];
    if (n > 0 && n <= refs.length) _open(refs[n - 1]);
  }

  Map<String, List<WatchlistHit>> get _groupedHits {
    final groups = <String, List<WatchlistHit>>{};
    for (final hit in _hits) {
      if ((_onlyUnread && !hit.isUnread) ||
          !_scope.includes(hit.thread.boardId)) {
        continue;
      }
      for (final topic in hit.topics) {
        (groups[topic] ??= <WatchlistHit>[]).add(hit);
      }
    }
    return groups;
  }

  String get _primaryCtaLabel => _recap
      ? '生成昨日回顾'
      : _watch
      ? '生成定向简报'
      : '生成专题简报';

  void _openWatchlistSheet() {
    unawaited(
      showEditorialAdaptiveSheet<void>(
        context: context,
        desktopMaxWidth: 500,
        builder: (ctx, isDialog) {
          final editor = WatchlistEditor(
            ref.read(watchlistStoreProvider),
            extension: ref.read(tradeExtensionProvider),
            isDialog: isDialog,
          );
          if (isDialog) return editor;
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(ctx).bottom,
            ),
            child: editor,
          );
        },
      ),
    );
  }

  Widget _buildThreadCard(
    EditionSource s, {
    String? detail,
    String? badgeText,
    Color? badgeColor,
    IconData? badgeIcon,
    int? citation,
    bool showUnreadDot = false,
    bool insetCanvas = false,
  }) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final bLabel = s.boardId.isNotEmpty
        ? _source.repo.catalog.label(s.boardId)
        : '';
    final isTrade = ref.read(tradeExtensionProvider).applies(s.boardId);

    return _HoverThreadSurface(
      insetCanvas: insetCanvas,
      onTap: () => _open(s),
      childBuilder: (hovered) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (citation != null) ...<Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: tokens.accentAiSoft,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                  border: Border.all(
                    color: tokens.accentAi.withValues(alpha: 0.28),
                  ),
                ),
                child: Text(
                  '[T$citation]',
                  style: type.metaMono.copyWith(
                    color: tokens.accentAi,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 9),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (badgeText != null ||
                      bLabel.isNotEmpty ||
                      showUnreadDot) ...<Widget>[
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        if (showUnreadDot)
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: tokens.accentEditorial,
                              shape: BoxShape.circle,
                            ),
                          ),
                        if (badgeText != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: (badgeColor ?? tokens.accentAi).withValues(
                                alpha: 0.12,
                              ),
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rPill,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                if (badgeIcon != null) ...<Widget>[
                                  Icon(
                                    badgeIcon,
                                    size: 10.5,
                                    color: badgeColor ?? tokens.accentAi,
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Text(
                                  badgeText,
                                  style: type.metaMono.copyWith(
                                    fontSize: 10.5,
                                    color: badgeColor ?? tokens.accentAi,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (bLabel.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: isTrade
                                  ? tokens.semanticTrade.withValues(alpha: 0.10)
                                  : tokens.bgSubtle,
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rPill,
                              ),
                            ),
                            child: Text(
                              bLabel,
                              style: type.metaMono.copyWith(
                                fontSize: 10,
                                color: isTrade
                                    ? tokens.semanticTrade
                                    : tokens.inkSecondary,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                  ],
                  Text(
                    s.title,
                    style: type.uiLabel.copyWith(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      height: 1.4,
                    ),
                  ),
                  if (detail != null && detail.trim().isNotEmpty) ...<Widget>[
                    const SizedBox(height: 5),
                    Text(
                      detail,
                      style: type.metaMono.copyWith(
                        fontSize: 11.5,
                        color: tokens.inkSecondary,
                        height: 1.45,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: AnimatedSlide(
                offset: hovered && !MediaQuery.disableAnimationsOf(context)
                    ? const Offset(0.14, -0.14)
                    : Offset.zero,
                duration: DejavuMotion.micro(context),
                curve: DejavuMotion.microCurve,
                child: Icon(
                  FLucideIcons.arrowUpRight,
                  size: 14,
                  color: hovered ? tokens.accentAi : tokens.inkTertiary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUnreadSwitchRow(
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    return Row(
      children: <Widget>[
        Icon(FLucideIcons.eyeOff, size: 13.5, color: tokens.inkTertiary),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '仅看未读',
            style: type.uiLabel.copyWith(
              fontSize: 12.5,
              color: tokens.inkSecondary,
            ),
          ),
        ),
        EditorialSwitch(
          value: _onlyUnread,
          activeColor: tokens.accentAi,
          onChanged: (v) {
            unawaited(HapticFeedback.selectionClick());
            setState(() => _onlyUnread = v);
          },
        ),
      ],
    );
  }

  Widget _buildReadingImprintCard(
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    final count = _stats['count'] ?? 0;
    final minutes = (_stats['seconds'] ?? 0) ~/ 60;
    final shares = _stats.entries
        .where((e) => e.key.startsWith('board:'))
        .toList();
    final breakdown = [
      for (final e in shares)
        '${_source.repo.catalog.label(e.key.substring(6))} ${(100 * e.value / count).round()}%',
    ].join(' / ');

    return DejavuSurface(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    FLucideIcons.bookOpen,
                    size: 13,
                    color: tokens.accentEditorial,
                  ),
                  const SizedBox(width: 6),
                  Text('昨日阅读印记', style: type.microCaps),
                ],
              ),
              Text(
                '$count 篇 · $minutes 分钟${breakdown.isEmpty ? '' : ' · $breakdown'}',
                style: type.metaMono.copyWith(color: tokens.inkSecondary),
              ),
            ],
          ),
          if (count > 0) ...<Widget>[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
              child: SizedBox(
                height: 4,
                child: Row(
                  children: <Widget>[
                    for (final (i, e) in shares.indexed)
                      Expanded(
                        flex: e.value,
                        child: ColoredBox(
                          color: [
                            tokens.accentEditorial,
                            tokens.inkSecondary,
                            tokens.inkTertiary,
                          ][i % 3],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEditionLeadNote(
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    final (
      IconData icon,
      String heading,
      String subtitle,
    ) = switch (widget.tab) {
      IntelligenceHubTab.dailyRecap => (
        FLucideIcons.clock,
        '$_date 回顾尚未生成',
        '汇总昨日读过的帖子与后续新回复，并精选可能错过的热门讨论。',
      ),
      IntelligenceHubTab.watchlistRadar => (
        FLucideIcons.radar,
        '主题动态简报',
        '基于已订阅的主题，汇总相关讨论进展与买卖区价格参考。',
      ),
      IntelligenceHubTab.topicBroadsheet => (
        FLucideIcons.layoutGrid,
        '$_date 专题尚未生成',
        '将过去 24 小时的活跃讨论归拢为数个主题脉络，兼顾主流共识与不同声音。',
      ),
    };

    return DejavuSurface(
      color: Color.alphaBlend(
        tokens.accentAi.withValues(alpha: tokens.isDark ? 0.07 : 0.03),
        tokens.bgSurface,
      ),
      borderColor: tokens.accentAi.withValues(alpha: 0.24),
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: tokens.accentAiSoft,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(
                color: tokens.accentAi.withValues(alpha: 0.26),
              ),
            ),
            child: Icon(icon, size: 17, color: tokens.accentAi),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  heading,
                  style: type.uiLabel.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: type.quoteBody.copyWith(
                    fontSize: 12.5,
                    color: tokens.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(
    String title, {
    String? trailing,
    Color? accent,
    IconData? icon,
  }) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 9),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: 14, color: accent ?? tokens.accentAi),
                const SizedBox(width: 6),
              ],
              Text(title, style: type.sectionHeading.copyWith(fontSize: 16)),
            ],
          ),
          if (trailing != null)
            Text(
              trailing,
              style: type.metaMono.copyWith(
                fontSize: 11,
                color: tokens.inkTertiary,
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(tradeExtensionProvider, (_, _) {
      _running?.cancel();
      unawaited(_load());
    });
    ref.listen(
      appSettingsProvider.select((s) => s.aiUserInterests),
      (_, _) => unawaited(_load()),
    );
    final type = DejavuTypography.of(context);
    final tokens = DejavuThemeTokens.of(context);
    final settings = ref.watch(appSettingsProvider);
    final error = _error;
    final errorMessage = error is LlmException
        ? error.message
        : error.toString();
    final (errorAction, onErrorAction) = switch (error) {
      LlmOutputLimitException() => (
        '调整输出上限',
        () => AiEngineSettingsPage.openAtOutputLimit(context),
      ),
      _ when errorMessage.contains('端点') => ('配置模型', widget.hub.onOpenSettings),
      _ => ('重试', () => _run()),
    };
    final edition = _edition;
    final result =
        !_watch ||
            _scope.isAll ||
            (edition != null &&
                edition.sources.isNotEmpty &&
                edition.sources.every((s) => _scope.includes(s.boardId)))
        ? edition
        : null;
    final p = _progress;
    final enabledTopics = _topics.where((t) => t.enabled).toList();
    final grouped = _groupedHits;

    return Column(
      children: <Widget>[
        EditorialAiHairline(
          phase: p == null
              ? EditorialAiProgressPhase.idle
              : (_stepLedger != null
                    ? mapAiRunPhase(_stepLedger!.phase)
                    : EditorialAiProgressPhase.tooling),
          progress: p?.fraction ?? 0,
        ),
        Expanded(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Material(
                type: MaterialType.transparency,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 92),
                  children: <Widget>[
                    // Broadsheet Masthead
                    Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.end,
                      children: <Widget>[
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              _recap
                                  ? "YESTERDAY'S RECAP · ${_source.repo.adapter.displayName}"
                                  : _watch
                                  ? 'WATCHLIST RADAR · ${_source.repo.adapter.displayName}'
                                  : 'COMMUNITY EDITION · ${_source.repo.adapter.displayName}',
                              style: type.microCaps.copyWith(
                                color: tokens.accentAi,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              _watch
                                  ? widget.tab.title
                                  : '${widget.tab.title} · $_date',
                              style: type.masthead.copyWith(fontSize: 23),
                            ),
                          ],
                        ),
                        if (p == null)
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: <Widget>[
                              EditorialWebSearchTogglePill(
                                key: const Key('hub_web_search_toggle'),
                                enabled: _isWebSearchOn(settings),
                                tooltip: describeActiveWebSearchEngine(
                                  baseUrl: settings.llmBaseUrl,
                                  config: _effectiveWebSearchConfig(settings),
                                ),
                                onToggle: () {
                                  unawaited(HapticFeedback.selectionClick());
                                  setState(() {
                                    _sessionWebSearchOverride = !_isWebSearchOn(
                                      settings,
                                    );
                                  });
                                },
                              ),
                              EditorialButton(
                                label: result == null
                                    ? _primaryCtaLabel
                                    : '重新生成',
                                icon: result == null
                                    ? FLucideIcons.sparkles
                                    : FLucideIcons.refreshCw,
                                compact: true,
                                variant: EditorialButtonVariant.ai,
                                onPressed: _run,
                              ),
                            ],
                          ),
                      ],
                    ),
                    const SizedBox(height: 11),
                    EditorialDatelineRule(
                      leading: _recap
                          ? 'DAILY RECAP · 48H ARCHIVE'
                          : _watch
                          ? 'WATCHLIST · LIVE SIGNALS'
                          : '24H EDITION · COMMUNITY TOPICS',
                      trailing: _source.repo.adapter.displayName,
                    ),
                    const SizedBox(height: 12),

                    // 14-Day History Date Capsule Strip
                    if (!_watch) ...<Widget>[
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: <Widget>[
                            for (final (i, key) in _dates.indexed) ...<Widget>[
                              TactilePress(
                                enabled: _running == null,
                                child: InkWell(
                                  onTap: _running != null
                                      ? null
                                      : () {
                                          unawaited(
                                            HapticFeedback.selectionClick(),
                                          );
                                          setState(() {
                                            _date = key;
                                            _edition = null;
                                            _legacy = null;
                                            _alerts = <EditionSource>[];
                                            _stats = <String, int>{};
                                            _error = null;
                                          });
                                          unawaited(_load());
                                        },
                                  borderRadius: BorderRadius.circular(
                                    DejavuThemeTokens.rPill,
                                  ),
                                  hoverColor: tokens.accentAi.withValues(
                                    alpha: 0.06,
                                  ),
                                  splashColor: tokens.accentAi.withValues(
                                    alpha: 0.12,
                                  ),
                                  child: AnimatedContainer(
                                    duration: DejavuMotion.micro(context),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 11,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: key == _date
                                          ? tokens.accentAiSoft
                                          : tokens.bgSurface,
                                      borderRadius: BorderRadius.circular(
                                        DejavuThemeTokens.rPill,
                                      ),
                                      border: Border.all(
                                        color: key == _date
                                            ? tokens.accentAi.withValues(
                                                alpha: 0.42,
                                              )
                                            : tokens.borderHairline,
                                      ),
                                    ),
                                    child: Text(
                                      _recap && i == 0 ? '$key · 昨日' : key,
                                      style: type.metaMono.copyWith(
                                        color: key == _date
                                            ? tokens.accentAi
                                            : tokens.inkSecondary,
                                        fontWeight: key == _date
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],

                    // Active Live Step Ledger + Streaming Box
                    if (p != null) ...<Widget>[
                      EditorialLiveStepLedger(
                        phase: _stepLedger != null
                            ? mapAiRunPhase(_stepLedger!.phase)
                            : EditorialAiProgressPhase.tooling,
                        headline:
                            _stepLedger?.headline != null &&
                                _stepLedger!.headline!.trim().isNotEmpty
                            ? _stepLedger!.headline!
                            : p.title,
                        elapsedMs: _stepLedger?.elapsedMs ?? 0,
                        steps:
                            _stepLedger != null && _stepLedger!.steps.isNotEmpty
                            ? mapAiStepEntries(_stepLedger!.steps)
                            : <EditorialLiveStep>[
                                EditorialLiveStep(
                                  id: 'stage_${p.stepIndex}',
                                  title: p.title,
                                  detail: p.detail,
                                  toolName: p.canSkip ? 'peek_thread' : null,
                                  status: EditorialStepStatus.running,
                                  canSkip: p.canSkip,
                                ),
                              ],
                        onStop: _running!.cancel,
                        onSkipTool: (toolName) {
                          setState(() => _skippedTools.add(toolName));
                          if (toolName == 'peek_thread') _skip?.cancel();
                        },
                      ),
                      const SizedBox(height: 12),
                      ValueListenableBuilder<String>(
                        valueListenable: _buffer,
                        builder: (_, text, _) {
                          if (text.isEmpty) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: DejavuSurface(
                              padding: const EdgeInsets.all(18),
                              child: StreamingAiMarkdown(
                                buffer: _buffer,
                                placeholder: const SizedBox.shrink(),
                              ),
                            ),
                          );
                        },
                      ),
                    ],

                    // Banners
                    if (_stale && result != null) ...<Widget>[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rSm,
                        ),
                        child: EditorialStatusBanner(
                          tone: EditorialBannerTone.ai,
                          message: '提示词已更新，可重新生成',
                          actionLabel: '重新生成',
                          onAction: _running == null ? _run : null,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (error != null) ...<Widget>[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rSm,
                        ),
                        child: EditorialStatusBanner(
                          tone: EditorialBannerTone.warn,
                          message: errorMessage,
                          actionLabel: errorAction,
                          wrapActionOnNarrow: error is LlmOutputLimitException,
                          onAction: onErrorAction,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],

                    // ==================== TAB 1: RECAP TOP SECTIONS ====================
                    if (_recap) ...<Widget>[
                      _buildReadingImprintCard(tokens, type),
                      if (_alerts.isNotEmpty) ...<Widget>[
                        _buildSectionHeader(
                          '看完后的新动态',
                          trailing: '点击直达上次楼层',
                          accent: tokens.accentEditorial,
                          icon: FLucideIcons.trendingUp,
                        ),
                        for (final s in _alerts) ...<Widget>[
                          _buildThreadCard(
                            s,
                            badgeText: '+${s.deltaReplies} 新回复',
                            badgeColor: tokens.accentEditorial,
                            badgeIcon: FLucideIcons.messageSquare,
                          ),
                          const SizedBox(height: 8),
                        ],
                      ],
                      if (p == null && result == null) ...<Widget>[
                        const SizedBox(height: 12),
                        _buildEditionLeadNote(tokens, type),
                      ],
                    ],

                    // ==================== TAB 2: WATCHLIST CONTROLS & HITS ====================
                    if (_watch) ...<Widget>[
                      DejavuSurface(
                        padding: const EdgeInsets.all(15),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: <Widget>[
                                Text(
                                  '已订阅主题 (${enabledTopics.length})',
                                  style: type.microCaps,
                                ),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: <Widget>[
                                    EditorialButton(
                                      label: '管理关注主题',
                                      icon: FLucideIcons.slidersHorizontal,
                                      compact: true,
                                      variant: EditorialButtonVariant.subtle,
                                      onPressed: _running != null
                                          ? null
                                          : _openWatchlistSheet,
                                    ),
                                    EditorialButton(
                                      label: '同步最新帖',
                                      icon: FLucideIcons.refreshCw,
                                      compact: true,
                                      variant: EditorialButtonVariant.subtle,
                                      onPressed: _running != null
                                          ? null
                                          : () => _run(syncOnly: true),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            if (enabledTopics.isEmpty)
                              Text(
                                '尚未启用关注主题，点击「管理关注主题」添加关键词或一键导入预设。',
                                style: type.quoteBody.copyWith(
                                  fontSize: 12.5,
                                  color: tokens.inkTertiary,
                                ),
                              )
                            else
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: <Widget>[
                                  for (final t in enabledTopics)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: tokens.accentAiSoft,
                                        borderRadius: BorderRadius.circular(
                                          DejavuThemeTokens.rPill,
                                        ),
                                        border: Border.all(
                                          color: tokens.accentAi.withValues(
                                            alpha: 0.28,
                                          ),
                                        ),
                                      ),
                                      child: Text(
                                        t.title,
                                        style: type.metaMono.copyWith(
                                          color: tokens.accentAi,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Board filter + unread switch
                      DejavuSurface(
                        color: tokens.bgSubtle.withValues(alpha: 0.65),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 10,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            BoardScopePicker(
                              catalog: _source.repo.catalog,
                              scope: _scope,
                              onChanged: _running != null
                                  ? null
                                  : (next) {
                                      setState(() => _scope = next);
                                      unawaited(_load());
                                    },
                            ),
                            const SizedBox(height: 8),
                            Divider(height: 1, color: tokens.borderHairline),
                            const SizedBox(height: 8),
                            _buildUnreadSwitchRow(tokens, type),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Stage 2 Directed Briefing (leads above Stage 1 hits once generated)
                      if (result != null &&
                          result.markdown.trim().isNotEmpty) ...<Widget>[
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              maxWidth: DejavuThemeTokens.maxReadingWidth,
                            ),
                            child: DejavuSurface(
                              color: Color.alphaBlend(
                                tokens.accentAi.withValues(
                                  alpha: tokens.isDark ? 0.07 : 0.025,
                                ),
                                tokens.bgSurface,
                              ),
                              borderColor: tokens.accentAi.withValues(
                                alpha: 0.30,
                              ),
                              padding: const EdgeInsets.all(18),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  Row(
                                    children: <Widget>[
                                      Icon(
                                        FLucideIcons.sparkles,
                                        size: 13,
                                        color: tokens.accentAi,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        '主题动态简报',
                                        style: type.microCaps.copyWith(
                                          color: tokens.accentAi,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  if (result
                                      .auditSummary
                                      .isNotEmpty) ...<Widget>[
                                    EditorialLiveStepLedger(
                                      phase: EditorialAiProgressPhase.completed,
                                      headline: result.auditSummary,
                                      receiptSummary: result.auditSummary,
                                      steps: const <EditorialLiveStep>[],
                                      initiallyExpanded: false,
                                    ),
                                    const SizedBox(height: 10),
                                  ],
                                  AiEditorialMarkdownView(
                                    markdown: result.markdown,
                                    citationsByKey: _buildEditionCitations(
                                      result,
                                    ),
                                    onTapThreadTag: _cite,
                                    onTapWebCitation: (_, citation) =>
                                        citation?.onPrimaryAction?.call(),
                                  ),
                                  const SizedBox(height: 14),
                                  Divider(
                                    height: 1,
                                    color: tokens.borderHairline,
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '由 ${result.model} 整理 · 基于 ${result.sources.length} 篇相关讨论',
                                    style: type.metaMono.copyWith(
                                      color: tokens.inkTertiary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],

                      // Stage 1 Grouped Hits
                      if (grouped.isEmpty && enabledTopics.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: DejavuSurface(
                            color: tokens.bgCanvas,
                            padding: const EdgeInsets.all(16),
                            child: Text(
                              '当前筛选条件下暂无命中帖子，可尝试点击「同步最新帖」或取消「仅看未读」。',
                              style: type.quoteBody.copyWith(
                                fontSize: 12.5,
                                color: tokens.inkTertiary,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      else
                        for (final group in grouped.entries) ...<Widget>[
                          Padding(
                            padding: const EdgeInsets.only(top: 10, bottom: 8),
                            child: Row(
                              children: <Widget>[
                                Container(
                                  width: 3,
                                  height: 14,
                                  decoration: BoxDecoration(
                                    color: tokens.accentAi,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '${group.key} · ${group.value.length} 篇',
                                  style: type.uiLabel.copyWith(
                                    color: tokens.accentAi,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          for (final h in group.value) ...<Widget>[
                            _buildThreadCard(
                              EditionSource(
                                h.thread.id,
                                h.thread.boardId,
                                h.thread.title,
                              ),
                              detail:
                                  '${_source.repo.catalog.label(h.thread.boardId)} · ${h.velocity.toStringAsFixed(1)} 回复/小时',
                              showUnreadDot: h.isUnread,
                            ),
                            const SizedBox(height: 8),
                          ],
                        ],
                    ],

                    // ==================== TAB 3: EMPTY LEAD NOTE ====================
                    if (!_recap &&
                        !_watch &&
                        p == null &&
                        result == null) ...<Widget>[
                      _buildEditionLeadNote(tokens, type),
                      const SizedBox(height: 14),
                    ],

                    // ==================== GENERATED EDITION OUTPUT ====================
                    if (result != null) ...<Widget>[
                      if (_recap) ...<Widget>[
                        if (result.read.isNotEmpty) ...<Widget>[
                          _buildSectionHeader(
                            '昨日已读脉络',
                            trailing: '${result.read.length} 篇足迹',
                            icon: FLucideIcons.bookOpen,
                          ),
                          for (final s in result.read) ...<Widget>[
                            _buildThreadCard(
                              s,
                              detail: s.excerpt.isEmpty
                                  ? null
                                  : ThreadSummaryService.extractLeadBrief(
                                      s.excerpt,
                                      maxChars: 120,
                                    ),
                            ),
                            const SizedBox(height: 8),
                          ],
                        ],
                        if (result.missedHighlights.isNotEmpty) ...<Widget>[
                          _buildSectionHeader(
                            '昨日遗珠',
                            trailing: '结合你的阅读偏好精选',
                            icon: FLucideIcons.sparkles,
                          ),
                          for (final s in result.missedHighlights) ...<Widget>[
                            _buildThreadCard(
                              s,
                              badgeText: _cachedFirstPages.contains(s.threadId)
                                  ? '已缓存首页'
                                  : null,
                              badgeColor: tokens.semanticTrade,
                              badgeIcon: FLucideIcons.zap,
                            ),
                            const SizedBox(height: 8),
                          ],
                        ],
                      ],

                      // Structured Topic Cluster Cards
                      if (result.cards.isNotEmpty) ...<Widget>[
                        _buildSectionHeader(
                          '聚合专题',
                          trailing: '展开查看关联原帖',
                          icon: FLucideIcons.layoutGrid,
                        ),
                        for (final (idx, card)
                            in result.cards.indexed) ...<Widget>[
                          DejavuSurface(
                            borderColor: tokens.borderHairline,
                            child: ExpansionTile(
                              shape: const Border(),
                              collapsedShape: const Border(),
                              tilePadding: const EdgeInsets.fromLTRB(
                                14,
                                10,
                                14,
                                10,
                              ),
                              childrenPadding: const EdgeInsets.fromLTRB(
                                14,
                                0,
                                14,
                                14,
                              ),
                              trailing: const Icon(
                                FLucideIcons.chevronDown,
                                size: 16,
                              ),
                              expandedCrossAxisAlignment:
                                  CrossAxisAlignment.stretch,
                              iconColor: tokens.accentAi,
                              collapsedIconColor: tokens.inkSecondary,
                              leading: Container(
                                width: 30,
                                height: 30,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: tokens.accentAiSoft,
                                  borderRadius: BorderRadius.circular(
                                    DejavuThemeTokens.rSm,
                                  ),
                                  border: Border.all(
                                    color: tokens.accentAi.withValues(
                                      alpha: 0.28,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  '${idx + 1}'.padLeft(2, '0'),
                                  style: type.metaMono.copyWith(
                                    color: tokens.accentAi,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              title: Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: <Widget>[
                                  Text(
                                    card.title,
                                    style: type.sectionHeading.copyWith(
                                      fontSize: 15.5,
                                    ),
                                  ),
                                  if (card.references.isNotEmpty)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: tokens.bgSubtle,
                                        borderRadius: BorderRadius.circular(
                                          DejavuThemeTokens.rPill,
                                        ),
                                      ),
                                      child: Text(
                                        '${card.references.length} 篇相关',
                                        style: type.metaMono.copyWith(
                                          fontSize: 10,
                                          color: tokens.inkTertiary,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  ThreadSummaryService.extractLeadBrief(
                                    card.body,
                                    maxChars: 100,
                                  ),
                                  style: type.quoteBody.copyWith(
                                    fontSize: 12.5,
                                    color: tokens.inkSecondary,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              children: <Widget>[
                                Divider(
                                  height: 1,
                                  color: tokens.borderHairline,
                                ),
                                const SizedBox(height: 12),
                                AiEditorialMarkdownView(
                                  markdown: card.body,
                                  citationsByKey: _buildEditionCitations(
                                    result,
                                  ),
                                  onTapThreadTag: _cite,
                                  onTapWebCitation: (_, citation) =>
                                      citation?.onPrimaryAction?.call(),
                                ),
                                if (card.references.isNotEmpty) ...<Widget>[
                                  const SizedBox(height: 12),
                                  Text('专题关联原帖', style: type.microCaps),
                                  const SizedBox(height: 7),
                                  for (final i in card.references) ...<Widget>[
                                    _buildThreadCard(
                                      result.sources[i - 1],
                                      citation: i,
                                      insetCanvas: true,
                                    ),
                                    const SizedBox(height: 6),
                                  ],
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                      ],

                      // Full Archival Markdown Prose (680px measure; Watchlist renders above hits)
                      if (!_watch &&
                          result.markdown.trim().isNotEmpty) ...<Widget>[
                        const SizedBox(height: 10),
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              maxWidth: DejavuThemeTokens.maxReadingWidth,
                            ),
                            child: DejavuSurface(
                              borderColor: tokens.borderHairline,
                              padding: const EdgeInsets.all(20),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  if (result.cards.isNotEmpty) ...<Widget>[
                                    Text(
                                      '完整版面正文',
                                      style: type.microCaps.copyWith(
                                        color: tokens.accentAi,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                  ],
                                  if (result
                                      .auditSummary
                                      .isNotEmpty) ...<Widget>[
                                    EditorialLiveStepLedger(
                                      phase: EditorialAiProgressPhase.completed,
                                      headline: result.auditSummary,
                                      receiptSummary: result.auditSummary,
                                      steps: const <EditorialLiveStep>[],
                                      initiallyExpanded: false,
                                    ),
                                    const SizedBox(height: 12),
                                  ],
                                  AiEditorialMarkdownView(
                                    markdown: result.markdown,
                                    citationsByKey: _buildEditionCitations(
                                      result,
                                    ),
                                    onTapThreadTag: _cite,
                                    onTapWebCitation: (_, citation) =>
                                        citation?.onPrimaryAction?.call(),
                                  ),
                                  const SizedBox(height: 14),
                                  Divider(
                                    height: 1,
                                    color: tokens.borderHairline,
                                  ),
                                  const SizedBox(height: 9),
                                  Text(
                                    '由 ${result.model} 撰写 · 涵盖 ${result.sources.length} 篇讨论',
                                    style: type.metaMono.copyWith(
                                      color: tokens.inkTertiary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],

                    // Legacy Digest Archive (Read-only Compatibility)
                    if (_legacy != null) ...<Widget>[
                      const SizedBox(height: 14),
                      DejavuSurface(
                        child: ExpansionTile(
                          shape: const Border(),
                          collapsedShape: const Border(),
                          tilePadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 4,
                          ),
                          childrenPadding: const EdgeInsets.fromLTRB(
                            16,
                            0,
                            16,
                            16,
                          ),
                          trailing: const Icon(
                            FLucideIcons.chevronDown,
                            size: 16,
                          ),
                          leading: Icon(
                            FLucideIcons.archive,
                            size: 15,
                            color: tokens.inkSecondary,
                          ),
                          title: Text('历史每日简报', style: type.uiLabel),
                          children: <Widget>[
                            AiEditorialMarkdownView(
                              markdown: _legacy!.digestMd,
                              onTapThreadTag: (tag) {
                                final i = int.tryParse(tag.substring(1));
                                for (final h in _legacy!.highlights) {
                                  if (h.index == i) {
                                    _open(
                                      EditionSource(
                                        h.threadId,
                                        h.boardId,
                                        h.title,
                                      ),
                                    );
                                  }
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ],

                    // Live Velocity Pulse Appendix (Tab 3)
                    if (!_recap && !_watch) ...<Widget>[
                      const SizedBox(height: 14),
                      DejavuSurface(
                        child: ExpansionTile(
                          shape: const Border(),
                          collapsedShape: const Border(),
                          tilePadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 4,
                          ),
                          childrenPadding: const EdgeInsets.fromLTRB(
                            14,
                            0,
                            14,
                            14,
                          ),
                          trailing: const Icon(
                            FLucideIcons.chevronDown,
                            size: 16,
                          ),
                          leading: Icon(
                            FLucideIcons.flame,
                            size: 15,
                            color: tokens.accentEditorial,
                          ),
                          title: Text('此刻实时增速榜', style: type.uiLabel),
                          subtitle: Text(
                            '按回复增速实时排序 · ${_ranked.length} 篇活跃',
                            style: type.metaMono.copyWith(
                              fontSize: 11,
                              color: tokens.inkTertiary,
                            ),
                          ),
                          children: <Widget>[
                            Divider(height: 1, color: tokens.borderHairline),
                            const SizedBox(height: 10),
                            _buildUnreadSwitchRow(tokens, type),
                            const SizedBox(height: 10),
                            for (final t
                                in _ranked
                                    .where(
                                      (t) =>
                                          !_onlyUnread ||
                                          _unread.contains(t.id),
                                    )
                                    .take(30)) ...<Widget>[
                              _buildThreadCard(
                                EditionSource(t.id, t.boardId, t.title),
                                detail:
                                    '${(_velocity[t.id] ?? 0).toStringAsFixed(1)} 回复/小时',
                                showUnreadDot: _unread.contains(t.id),
                                insetCanvas: true,
                              ),
                              const SizedBox(height: 7),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _HoverThreadSurface extends StatefulWidget {
  const _HoverThreadSurface({
    required this.onTap,
    required this.childBuilder,
    this.insetCanvas = false,
  });

  final VoidCallback onTap;
  final Widget Function(bool hovered) childBuilder;
  final bool insetCanvas;

  @override
  State<_HoverThreadSurface> createState() => _HoverThreadSurfaceState();
}

class _HoverThreadSurfaceState extends State<_HoverThreadSurface> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final baseBg = widget.insetCanvas ? tokens.bgCanvas : tokens.bgSurface;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: TactilePress(
        child: DejavuSurface(
          color: _hovered
              ? Color.alphaBlend(
                  tokens.accentAi.withValues(
                    alpha: tokens.isDark ? 0.07 : 0.025,
                  ),
                  baseBg,
                )
              : baseBg,
          borderColor: _hovered
              ? tokens.accentAi.withValues(alpha: 0.36)
              : tokens.borderHairline,
          borderRadius: DejavuThemeTokens.rMd,
          child: InkWell(
            onTap: widget.onTap,
            hoverColor: Colors.transparent,
            splashColor: tokens.accentAi.withValues(alpha: 0.10),
            child: widget.childBuilder(_hovered),
          ),
        ),
      ),
    );
  }
}
