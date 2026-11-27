import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import 'markdown_editorial_view.dart';
import 'thread_summary_panel.dart';

enum IntelligenceHubTab { dailyDigest, hotRadar }

class _IntelligenceTabNotifier extends Notifier<IntelligenceHubTab> {
  @override
  IntelligenceHubTab build() => IntelligenceHubTab.dailyDigest;
  void set(IntelligenceHubTab tab) => state = tab;
}

final activeIntelligenceTabProvider =
    NotifierProvider<_IntelligenceTabNotifier, IntelligenceHubTab>(
      _IntelligenceTabNotifier.new,
    );

/// AI Intelligence Hub combining:
/// 1. **Daily Broadsheet** (`每日简报`): 14-day history strip, clickable `01/02/03`
///    highlights + `[T#]` citations, 40ms-coalesced streaming.
/// 2. **Hot Radar** (`热帖雷达`): instant zero-token Stage 1 local velocity ranking
///    + one-click Stage 2 LLM semantic clustering & editorial pitches.
class IntelligenceHubPage extends ConsumerStatefulWidget {
  const IntelligenceHubPage({
    required this.onOpenThread,
    required this.onOpenSettings,
    super.key,
    this.providerBuilder,
  });

  final void Function(ThreadSelection selection) onOpenThread;
  final VoidCallback onOpenSettings;
  final LlmProviderBuilder? providerBuilder;

  @override
  ConsumerState<IntelligenceHubPage> createState() =>
      _IntelligenceHubPageState();
}

class _IntelligenceHubPageState extends ConsumerState<IntelligenceHubPage> {
  // Daily Digest state
  String _selectedDateKey = DailyDigestService.formatDateKey(DateTime.now());
  List<String> _historyDateKeys = <String>[];
  StoredDailyDigest? _digest;
  bool _digestLoading = true;
  bool _digestGenerating = false;
  String _digestStreamText = '';
  final StringBuffer _digestPending = StringBuffer();
  Timer? _digestFlushTimer;
  LlmCancelToken? _digestCancel;
  String? _digestError;

  // Hot Radar state
  StoredHotRadar? _radar;
  bool _radarLoading = true;
  bool _radarEnriching = false;
  String? _selectedCluster;
  String? _selectedRadarBoard;
  LlmCancelToken? _radarCancel;
  String? _radarError;

  @override
  void initState() {
    super.initState();
    unawaited(_loadInitialDigest());
    unawaited(_loadLocalRadar(forceFetchIfEmpty: false));
  }

  @override
  void dispose() {
    _digestFlushTimer?.cancel();
    _digestCancel?.cancel();
    _radarCancel?.cancel();
    super.dispose();
  }

  Future<List<ThreadSummary>> _collectCandidateThreads({
    required bool allowNetworkFallback,
  }) async {
    final repo = ref.read(forumRepositoryProvider);
    var threads = await repo.loadRecentCachedThreads(
      boardIds: const <String>['2', '6'],
      limit: 160,
    );
    if (threads.isEmpty && allowNetworkFallback) {
      for (final boardId in const <String>['2', '6']) {
        try {
          await repo.refreshThreadList(boardId, page: 1);
        } catch (_) {}
      }
      threads = await repo.loadRecentCachedThreads(
        boardIds: const <String>['2', '6'],
        limit: 160,
      );
    }
    return threads;
  }

  Future<void> _loadInitialDigest() async {
    setState(() => _digestLoading = true);
    final repo = ref.read(forumRepositoryProvider);
    final store = ref.read(dailyDigestStoreProvider);
    final today = DailyDigestService.formatDateKey(DateTime.now());
    final keys = await store.listDateKeys(repo.siteId, 'all', limit: 14);
    final allKeys = <String>{today, ...keys}.toList()
      ..sort((a, b) => b.compareTo(a));
    final loaded = await store.load(repo.siteId, _selectedDateKey, 'all');
    if (!mounted) return;
    setState(() {
      _historyDateKeys = allKeys;
      _digest = loaded;
      _digestLoading = false;
    });
  }

  Future<void> _selectDateKey(String dateKey) async {
    if (_selectedDateKey == dateKey) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _selectedDateKey = dateKey;
      _digestLoading = true;
      _digestError = null;
    });
    final repo = ref.read(forumRepositoryProvider);
    final loaded = await ref
        .read(dailyDigestStoreProvider)
        .load(repo.siteId, dateKey, 'all');
    if (!mounted) return;
    setState(() {
      _digest = loaded;
      _digestLoading = false;
    });
  }

  void _enqueueDigestDelta(String delta) {
    _digestPending.write(delta);
    _digestFlushTimer ??= Timer(const Duration(milliseconds: 40), () {
      _digestFlushTimer = null;
      if (!mounted || _digestPending.isEmpty) return;
      final chunk = _digestPending.toString();
      _digestPending.clear();
      setState(() => _digestStreamText += chunk);
    });
  }

  Future<void> _generateDigest({required bool force}) async {
    final settings = ref.read(appSettingsProvider);
    final deps = ref.read(appDependenciesProvider);
    final provider = widget.providerBuilder != null
        ? widget.providerBuilder!(settings)
        : deps.createLlmProvider(settings);

    if (provider == null) {
      setState(() => _digestError = '请先在设置中配置 AI 模型端点');
      return;
    }

    final token = LlmCancelToken();
    _digestCancel = token;
    _digestPending.clear();

    setState(() {
      _digestGenerating = true;
      _digestStreamText = '';
      _digestError = null;
    });

    try {
      final repo = ref.read(forumRepositoryProvider);
      final candidates = await _collectCandidateThreads(
        allowNetworkFallback: true,
      );
      if (candidates.where((t) => !t.isSticky).isEmpty) {
        throw StateError('当前暂无可用于生成简报的缓存帖子，请先浏览 Discovery 或 Buy & Sell');
      }

      final service = DailyDigestService(
        provider: provider,
        store: ref.read(dailyDigestStoreProvider),
        usageLedger: ref.read(usageLedgerProvider),
        model: settings.llmModel.isEmpty ? 'gpt-6.1-terra' : settings.llmModel,
        budget: settings.toBudgetConfig(),
      );

      final result = await service.generate(
        siteId: repo.siteId,
        threads: candidates,
        dateKey: _selectedDateKey,
        force: force,
        cancelToken: token,
        onTextDelta: _enqueueDigestDelta,
      );

      _digestFlushTimer?.cancel();
      _digestFlushTimer = null;
      _digestPending.clear();

      if (!mounted) return;
      unawaited(HapticFeedback.lightImpact());
      final keys = await ref
          .read(dailyDigestStoreProvider)
          .listDateKeys(repo.siteId, 'all', limit: 14);
      final today = DailyDigestService.formatDateKey(DateTime.now());
      final merged = <String>{today, ...keys}.toList()
        ..sort((a, b) => b.compareTo(a));
      if (!mounted) return;
      setState(() {
        _digest = result;
        _historyDateKeys = merged;
        _digestGenerating = false;
        _digestStreamText = '';
      });
    } on LlmCancelledException {
      if (!mounted) return;
      setState(() {
        _digestGenerating = false;
        _digestStreamText = '';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _digestGenerating = false;
        _digestStreamText = '';
        _digestError = error is LlmException
            ? error.message
            : error.toString().replaceFirst('Bad state: ', '');
      });
    } finally {
      _digestCancel = null;
      provider.close();
    }
  }

  Future<void> _loadLocalRadar({required bool forceFetchIfEmpty}) async {
    setState(() {
      _radarLoading = true;
      _radarError = null;
    });
    final repo = ref.read(forumRepositoryProvider);
    final store = ref.read(hotRadarStoreProvider);

    // Check existing LLM-enriched radar within 30m TTL first.
    final cached = await store.loadLatest(repo.siteId, 'all');
    final now = DateTime.now().toUtc();
    if (cached != null &&
        cached.isLlmEnriched &&
        now.difference(cached.generatedAt) <= const Duration(minutes: 30)) {
      if (!mounted) return;
      setState(() {
        _radar = cached;
        _radarLoading = false;
      });
      return;
    }

    final candidates = await _collectCandidateThreads(
      allowNetworkFallback: forceFetchIfEmpty,
    );
    final statMap = await repo.loadStatSnapshots(
      candidates.map((t) => t.id).toList(),
    );
    final velocitySnaps = <String, List<VelocitySnapshot>>{
      for (final entry in statMap.entries)
        entry.key: entry.value
            .map(
              (pt) => VelocitySnapshot(
                timestamp: pt.timestamp,
                replyCount: pt.replyCount,
                viewCount: pt.viewCount,
              ),
            )
            .toList(),
    };

    final service = HotRadarService(store: store);
    final items = service.rankLocally(
      candidates: candidates,
      snapshots: velocitySnaps,
    );
    if (!mounted) return;
    setState(() {
      _radar = StoredHotRadar(
        siteId: repo.siteId,
        boardScope: 'all',
        generatedAt: now,
        items: items,
      );
      _radarLoading = false;
    });
  }

  Future<void> _enrichRadarWithLlm() async {
    final settings = ref.read(appSettingsProvider);
    final deps = ref.read(appDependenciesProvider);
    final provider = widget.providerBuilder != null
        ? widget.providerBuilder!(settings)
        : deps.createLlmProvider(settings);

    if (provider == null) {
      setState(() => _radarError = '请先在设置中配置 AI 模型端点');
      return;
    }

    final token = LlmCancelToken();
    _radarCancel = token;
    setState(() {
      _radarEnriching = true;
      _radarError = null;
    });

    try {
      final repo = ref.read(forumRepositoryProvider);
      final candidates = await _collectCandidateThreads(
        allowNetworkFallback: true,
      );
      final statMap = await repo.loadStatSnapshots(
        candidates.map((t) => t.id).toList(),
      );
      final velocitySnaps = <String, List<VelocitySnapshot>>{
        for (final entry in statMap.entries)
          entry.key: entry.value
              .map(
                (pt) => VelocitySnapshot(
                  timestamp: pt.timestamp,
                  replyCount: pt.replyCount,
                  viewCount: pt.viewCount,
                ),
              )
              .toList(),
      };

      final service = HotRadarService(
        store: ref.read(hotRadarStoreProvider),
        provider: provider,
        usageLedger: ref.read(usageLedgerProvider),
        model: settings.llmModel.isEmpty ? 'gpt-6.1-terra' : settings.llmModel,
        budget: settings.toBudgetConfig(),
      );
      final enriched = await service.generate(
        siteId: repo.siteId,
        boardScope: 'all',
        candidates: candidates,
        snapshots: velocitySnaps,
        useLlm: true,
        force: true,
        cancelToken: token,
      );
      if (!mounted) return;
      unawaited(HapticFeedback.lightImpact());
      setState(() {
        _radar = enriched;
        _radarEnriching = false;
        _selectedCluster = null;
      });
    } on LlmCancelledException {
      if (!mounted) return;
      setState(() => _radarEnriching = false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _radarEnriching = false;
        _radarError = error is LlmException ? error.message : '热帖雷达 AI 聚类失败';
      });
    } finally {
      _radarCancel = null;
      provider.close();
    }
  }

  void _openThreadById({
    required String threadId,
    required String title,
    String? boardId,
    int? replyCount,
  }) {
    widget.onOpenThread(
      ThreadSelection(
        threadId: threadId,
        locator: const PageNumber(1),
        initialTitle: title,
        boardId: boardId,
        replyCount: replyCount,
      ),
    );
  }

  void _handleDigestTagTap(String tag) {
    final digest = _digest;
    if (digest == null) return;
    final numStr = tag.replaceFirst('T', '');
    final idx = int.tryParse(numStr);
    if (idx == null) return;
    for (final h in digest.highlights) {
      if (h.index == idx) {
        _openThreadById(
          threadId: h.threadId,
          title: h.title,
          boardId: h.boardId,
          replyCount: h.replyCount,
        );
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final tab = ref.watch(activeIntelligenceTabProvider);

    return ColoredBox(
      color: tokens.bgCanvas,
      child: Column(
        children: <Widget>[
          // Editorial Hub Masthead Bar
          SafeArea(
            bottom: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
              decoration: BoxDecoration(
                color: tokens.bgSurface,
                border: Border(
                  bottom: BorderSide(color: tokens.borderHairline),
                ),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              FLucideIcons.sparkles,
                              size: 16,
                              color: tokens.accentAi,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'AI 情报中心',
                              style: type.sectionHeading.copyWith(fontSize: 16),
                            ),
                          ],
                        ),
                        _HubTabSwitch(
                          active: tab,
                          onChange: (next) {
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
            child: tab == IntelligenceHubTab.dailyDigest
                ? _buildDailyDigestView(tokens, type)
                : _buildHotRadarView(tokens, type),
          ),
        ],
      ),
    );
  }

  Widget _buildDailyDigestView(
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    final settings = ref.watch(appSettingsProvider);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 88),
          children: <Widget>[
            // Broadsheet Masthead with Double-Hairline Dateline Rule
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
                      'THE DAILY BRIEFING · 4D4Y',
                      style: type.microCaps.copyWith(color: tokens.accentAi),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '每日社区简报 · $_selectedDateKey',
                      style: type.masthead.copyWith(fontSize: 24),
                    ),
                  ],
                ),
                if (_digestGenerating)
                  EditorialButton(
                    label: '停止',
                    icon: FLucideIcons.square,
                    compact: true,
                    variant: EditorialButtonVariant.subtle,
                    onPressed: () => _digestCancel?.cancel(),
                  )
                else if (_digest != null)
                  EditorialButton(
                    key: const Key('generate_digest_button'),
                    label: '重新生成',
                    icon: FLucideIcons.sparkles,
                    compact: true,
                    variant: EditorialButtonVariant.ai,
                    onPressed: () => unawaited(_generateDigest(force: true)),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            const EditorialDatelineRule(
              leading: 'DISCOVERY & BUY & SELL EDITION',
              trailing: 'AI STUDIO',
            ),
            const SizedBox(height: 12),
            // 14-day History Date Capsule Strip
            if (_historyDateKeys.isNotEmpty)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    for (final key in _historyDateKeys) ...<Widget>[
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: InkWell(
                          onTap: () => unawaited(_selectDateKey(key)),
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rPill,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: key == _selectedDateKey
                                  ? tokens.accentAiSoft
                                  : tokens.bgSurface,
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rPill,
                              ),
                              border: Border.all(
                                color: key == _selectedDateKey
                                    ? tokens.accentAi.withValues(alpha: 0.4)
                                    : tokens.borderHairline,
                              ),
                            ),
                            child: Text(
                              key,
                              style: type.metaMono.copyWith(
                                color: key == _selectedDateKey
                                    ? tokens.accentAi
                                    : tokens.inkSecondary,
                                fontWeight: key == _selectedDateKey
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 18),
            if (_digestError != null) ...<Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                child: EditorialStatusBanner(
                  tone: EditorialBannerTone.danger,
                  message: _digestError!,
                  actionLabel: settings.isLlmConfigured ? '重试' : '去配置',
                  onAction: settings.isLlmConfigured
                      ? () => unawaited(_generateDigest(force: true))
                      : widget.onOpenSettings,
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (_digestLoading)
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  EditorialPulseSkeleton(width: 180, height: 18),
                  SizedBox(height: 14),
                  EditorialPulseSkeleton(height: 88),
                  SizedBox(height: 10),
                  EditorialPulseSkeleton(height: 88),
                ],
              )
            else if (_digestGenerating)
              DejavuSurface(
                padding: const EdgeInsets.all(20),
                child: _digestStreamText.isNotEmpty
                    ? AiEditorialMarkdownView(
                        markdown: _digestStreamText,
                        isStreaming: true,
                      )
                    : const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          EditorialPulseSkeleton(width: 150, height: 14),
                          SizedBox(height: 12),
                          EditorialPulseSkeleton(height: 12),
                          SizedBox(height: 8),
                          EditorialPulseSkeleton(width: 280, height: 12),
                        ],
                      ),
              )
            else if (_digest != null) ...<Widget>[
              if (_digest!.highlights.isNotEmpty) ...<Widget>[
                Text('今日精选看点', style: type.microCaps),
                const SizedBox(height: 10),
                for (
                  var i = 0;
                  i < _digest!.highlights.length;
                  i++
                ) ...<Widget>[
                  _DigestHighlightCard(
                    number: i + 1,
                    highlight: _digest!.highlights[i],
                    onTap: () => _openThreadById(
                      threadId: _digest!.highlights[i].threadId,
                      title: _digest!.highlights[i].title,
                      boardId: _digest!.highlights[i].boardId,
                      replyCount: _digest!.highlights[i].replyCount,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 16),
              ],
              DejavuSurface(
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    AiEditorialMarkdownView(
                      markdown: _digest!.digestMd,
                      onTapThreadTag: _handleDigestTagTap,
                    ),
                    const SizedBox(height: 16),
                    Divider(height: 1, color: tokens.borderHairline),
                    const SizedBox(height: 10),
                    Text(
                      '由 ${_digest!.model} 提炼自 ${_digest!.coveredThreadCount} 篇当日活跃帖子',
                      style: type.metaMono,
                    ),
                  ],
                ),
              ),
            ] else
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 32,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: tokens.accentAiSoft,
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rMd,
                            ),
                            border: Border.all(
                              color: tokens.accentAi.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Icon(
                            FLucideIcons.newspaper,
                            size: 21,
                            color: tokens.accentAi,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          '尚未生成 $_selectedDateKey 每日简报',
                          style: type.sectionHeading,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '汇总当日 Discovery 讨论焦点与 Buy & Sell 行情雷达，一键直达热帖。',
                          style: type.quoteBody.copyWith(
                            color: tokens.inkTertiary,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 20),
                        EditorialButton(
                          key: const Key('generate_digest_button'),
                          label:
                              (settings.isLlmConfigured ||
                                  widget.providerBuilder != null)
                              ? '生成今日简报'
                              : '前往配置 AI 端点',
                          icon: FLucideIcons.sparkles,
                          variant: EditorialButtonVariant.ai,
                          onPressed:
                              (settings.isLlmConfigured ||
                                  widget.providerBuilder != null)
                              ? () => unawaited(_generateDigest(force: false))
                              : widget.onOpenSettings,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildHotRadarView(DejavuThemeTokens tokens, DejavuTypography type) {
    final radar = _radar;
    final items = radar?.items ?? const <HotRadarItem>[];
    final clusters = items
        .map((e) => e.cluster)
        .whereType<String>()
        .where((s) => s.trim().isNotEmpty)
        .toSet()
        .toList();
    final boardFiltered = _selectedRadarBoard == null
        ? items
        : items.where((e) => e.boardId == _selectedRadarBoard).toList();
    final filtered = _selectedCluster == null
        ? boardFiltered
        : boardFiltered.where((e) => e.cluster == _selectedCluster).toList();

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 96),
          children: <Widget>[
            // Clean non-wrapping Hot Radar Masthead + Stage 2 LLM Trigger
            Text(
              radar?.isLlmEnriched == true
                  ? 'STAGE 2 · AI 聚类与编辑推荐'
                  : 'STAGE 1 · 本地实时热度榜（零 TOKEN）',
              style: type.microCaps.copyWith(color: tokens.accentAi),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text('热帖雷达', style: type.masthead.copyWith(fontSize: 24)),
                if (_radarEnriching)
                  EditorialButton(
                    label: '取消',
                    icon: FLucideIcons.square,
                    compact: true,
                    variant: EditorialButtonVariant.subtle,
                    onPressed: () => _radarCancel?.cancel(),
                  )
                else
                  EditorialButton(
                    key: const Key('radar_enrich_button'),
                    label: radar?.isLlmEnriched == true
                        ? '刷新 AI 推荐'
                        : 'AI 聚类与推荐语',
                    icon: FLucideIcons.sparkles,
                    compact: true,
                    variant: EditorialButtonVariant.ai,
                    onPressed: () => unawaited(_enrichRadarWithLlm()),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            const EditorialDatelineRule(
              leading: 'VELOCITY INDEX · REAL-TIME RANKING',
              trailing: '4D4Y',
            ),
            const SizedBox(height: 12),
            // Board Scope Filter Strip (All / Discovery / Buy & Sell)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: <Widget>[
                  _ClusterChip(
                    label: '全部版块',
                    selected: _selectedRadarBoard == null,
                    onTap: () => setState(() => _selectedRadarBoard = null),
                  ),
                  const SizedBox(width: 6),
                  _ClusterChip(
                    label: 'Discovery',
                    selected: _selectedRadarBoard == '2',
                    onTap: () => setState(() => _selectedRadarBoard = '2'),
                  ),
                  const SizedBox(width: 6),
                  _ClusterChip(
                    label: 'Buy & Sell',
                    selected: _selectedRadarBoard == '6',
                    onTap: () => setState(() => _selectedRadarBoard = '6'),
                  ),
                ],
              ),
            ),
            if (clusters.isNotEmpty) ...<Widget>[
              const SizedBox(height: 14),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    _ClusterChip(
                      label: '全部话题',
                      selected: _selectedCluster == null,
                      onTap: () => setState(() => _selectedCluster = null),
                    ),
                    for (final c in clusters) ...<Widget>[
                      const SizedBox(width: 6),
                      _ClusterChip(
                        label: c,
                        selected: _selectedCluster == c,
                        onTap: () => setState(() => _selectedCluster = c),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            if (_radarError != null) ...<Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                child: EditorialStatusBanner(
                  tone: EditorialBannerTone.danger,
                  message: _radarError!,
                  actionLabel: '前往设置',
                  onAction: widget.onOpenSettings,
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (_radarLoading)
              const Column(
                children: <Widget>[
                  EditorialPulseSkeleton(height: 72),
                  SizedBox(height: 10),
                  EditorialPulseSkeleton(height: 72),
                ],
              )
            else if (filtered.isEmpty)
              EditorialEmptyState(
                icon: FLucideIcons.flame,
                title: '尚无候选热度帖子',
                subtitle: '拉取 Discovery 与 Buy & Sell 最新列表即可秒出本地热度榜。',
                actionLabel: '立即拉取并排行',
                onAction: () =>
                    unawaited(_loadLocalRadar(forceFetchIfEmpty: true)),
              )
            else
              for (var i = 0; i < filtered.length; i++) ...<Widget>[
                _HotRadarCard(
                  rank: i + 1,
                  item: filtered[i],
                  onTap: () => _openThreadById(
                    threadId: filtered[i].threadId,
                    title: filtered[i].title,
                    boardId: filtered[i].boardId,
                    replyCount: filtered[i].replyCount,
                  ),
                ),
                const SizedBox(height: 10),
              ],
          ],
        ),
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
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: tokens.borderHairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _item(
            '每日简报',
            IntelligenceHubTab.dailyDigest,
            tokens,
            type,
            const Key('hub_tab_digest'),
          ),
          _item(
            '热帖雷达',
            IntelligenceHubTab.hotRadar,
            tokens,
            type,
            const Key('hub_tab_radar'),
          ),
        ],
      ),
    );
  }

  Widget _item(
    String label,
    IntelligenceHubTab tab,
    DejavuThemeTokens tokens,
    DejavuTypography type,
    Key key,
  ) {
    final selected = active == tab;
    return GestureDetector(
      key: key,
      onTap: () => onChange(tab),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? tokens.bgSurface : Colors.transparent,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
        ),
        child: Text(
          label,
          style: type.uiLabel.copyWith(
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? tokens.accentAi : tokens.inkSecondary,
          ),
        ),
      ),
    );
  }
}

class _DigestHighlightCard extends StatelessWidget {
  const _DigestHighlightCard({
    required this.number,
    required this.highlight,
    required this.onTap,
  });

  final int number;
  final DigestHighlight highlight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final numLabel = number.toString().padLeft(2, '0');

    return DejavuSurface(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                numLabel,
                style: type.masthead.copyWith(
                  fontSize: 22,
                  color: tokens.accentAi.withValues(alpha: 0.72),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          highlight.boardId == '6' ? 'BUY & SELL' : 'DISCOVERY',
                          style: type.microCaps.copyWith(
                            fontSize: 10,
                            color: tokens.accentEditorial,
                          ),
                        ),
                        if (highlight.priceText != null) ...<Widget>[
                          const SizedBox(width: 8),
                          Text(
                            highlight.priceText!,
                            style: type.metaMono.copyWith(
                              color: tokens.semanticTrade,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        const Spacer(),
                        Text(
                          '${highlight.replyCount} 回复',
                          style: type.metaMono,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      highlight.headline,
                      style: type.feedTitle.copyWith(fontSize: 15),
                    ),
                    if (highlight.takeaway.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 5),
                      Text(
                        highlight.takeaway,
                        style: type.quoteBody,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                FLucideIcons.arrowUpRight,
                size: 16,
                color: tokens.inkTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HotRadarCard extends StatelessWidget {
  const _HotRadarCard({
    required this.rank,
    required this.item,
    required this.onTap,
  });

  final int rank;
  final HotRadarItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final rankText = rank.toString().padLeft(2, '0');
    final isLead = rank == 1;
    final boardLabel = item.boardId == '6' ? 'BUY & SELL' : 'DISCOVERY';

    if (isLead) {
      return TactilePress(
        child: DejavuSurface(
          elevated: true,
          borderColor: tokens.accentEditorial.withValues(alpha: 0.35),
          child: InkWell(
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Container(
                  height: 3,
                  color: item.cluster != null
                      ? tokens.accentAi
                      : tokens.accentEditorial,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.accentEditorialSoft,
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rXs,
                              ),
                            ),
                            child: Text(
                              'TOP 01 · $boardLabel',
                              style: type.microCaps.copyWith(
                                fontSize: 10,
                                color: tokens.accentEditorial,
                              ),
                            ),
                          ),
                          if (item.cluster != null &&
                              item.cluster!.isNotEmpty) ...<Widget>[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.accentAiSoft,
                                borderRadius: BorderRadius.circular(
                                  DejavuThemeTokens.rXs,
                                ),
                              ),
                              child: Text(
                                item.cluster!,
                                style: type.metaMono.copyWith(
                                  fontSize: 10.5,
                                  color: tokens.accentAi,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                          const Spacer(),
                          if (item.tradePriceText != null)
                            Text(
                              item.tradePriceText!,
                              style: type.metaMono.copyWith(
                                color: tokens.semanticTrade,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        item.title,
                        style: type.sectionHeading.copyWith(
                          fontSize: 18,
                          height: 1.35,
                        ),
                      ),
                      if (item.editorialPitch != null &&
                          item.editorialPitch!.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 8),
                        Text(
                          item.editorialPitch!,
                          style: type.quoteBody.copyWith(
                            color: tokens.inkSecondary,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Row(
                        children: <Widget>[
                          Text(
                            '+${item.repliesPerHour.toStringAsFixed(1)} 回复/h · ${item.replyCount} 回复 · ${item.authorName}',
                            style: type.metaMono.copyWith(
                              color: tokens.inkTertiary,
                            ),
                          ),
                          const Spacer(),
                          Icon(
                            FLucideIcons.arrowUpRight,
                            size: 16,
                            color: tokens.accentEditorial,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return TactilePress(
      child: DejavuSurface(
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SizedBox(
                  width: 32,
                  child: Text(
                    rankText,
                    style: type.metaMono.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: rank <= 3
                          ? tokens.accentEditorial
                          : tokens.inkTertiary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          Text(
                            boardLabel,
                            style: type.microCaps.copyWith(
                              fontSize: 9.5,
                              color: tokens.inkTertiary,
                            ),
                          ),
                          if (item.cluster != null && item.cluster!.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.accentAiSoft,
                                borderRadius: BorderRadius.circular(
                                  DejavuThemeTokens.rXs,
                                ),
                              ),
                              child: Text(
                                item.cluster!,
                                style: type.metaMono.copyWith(
                                  fontSize: 10.5,
                                  color: tokens.accentAi,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          if (item.tradePriceText != null)
                            Text(
                              item.tradePriceText!,
                              style: type.metaMono.copyWith(
                                color: tokens.semanticTrade,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          Text(
                            '+${item.repliesPerHour.toStringAsFixed(1)} 回复/h · ${item.replyCount} 回复',
                            style: type.metaMono,
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        item.title,
                        style: type.feedTitle.copyWith(fontSize: 14.8),
                      ),
                      if (item.editorialPitch != null &&
                          item.editorialPitch!.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 5),
                        Text(
                          item.editorialPitch!,
                          style: type.quoteBody.copyWith(
                            color: tokens.inkSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  FLucideIcons.chevronRight,
                  size: 16,
                  color: tokens.inkTertiary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ClusterChip extends StatelessWidget {
  const _ClusterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? tokens.accentAiSoft : tokens.bgSurface,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
          border: Border.all(
            color: selected
                ? tokens.accentAi.withValues(alpha: 0.4)
                : tokens.borderHairline,
          ),
        ),
        child: Text(
          label,
          style: type.uiLabel.copyWith(
            fontSize: 12,
            color: selected ? tokens.accentAi : tokens.inkSecondary,
          ),
        ),
      ),
    );
  }
}
