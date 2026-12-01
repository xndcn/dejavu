import 'dart:async';
import 'dart:io';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/providers.dart';
import '../../core/settings_state.dart';
import '../profile/footprint_page.dart';
import '../profile/profile_widgets.dart';
import 'settings_subpages.dart';
import '../debug/debug_workbench_page.dart';

/// Proposal A — Editorial Dossier ("我的" 精装个人档案室):
/// - Real 4D4Y `space.php` profile masthead (SWR cached + offline resilient)
/// - Local reading telemetry (8-week heatmap, 24h circadian rhythm, Discovery vs Buy & Sell share)
/// - Recent reading footprint preview with full searchable history drill-down
/// - Grouped secondary menus for Appearance & Typography, AI Engine & Usage Ledger, and Cache & Account
/// - Desktop (>=840px): Master-Detail workbench; Mobile (<840px): single-column dossier + pushed secondary pages
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({
    required this.onLoggedOut,
    super.key,
    this.onOpenThread,
    this.providerBuilder,
    this.csvExportDirectoryOverride,
  });

  final VoidCallback onLoggedOut;
  final ValueChanged<ThreadSelection>? onOpenThread;
  final LlmProviderBuilder? providerBuilder;
  final Directory? csvExportDirectoryOverride;

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  UserProfile? _profile;
  bool _loadingProfile = false;
  String? _profileError;
  Future<void>? _refresh;
  Future<void>? _initialLoad;
  StreamSubscription<void>? _readSub;
  LocalHistoryEntry? _sectionHistory;
  bool _splitView = false;
  int _telemetryGeneration = 0;

  ReadingInsightsSnapshot? _insights;
  List<FootprintItem> _recentFootprint = const <FootprintItem>[];
  int? _logicalCacheBytes;

  @override
  void initState() {
    super.initState();
    _initialLoad = _bootstrapData(forceProfile: false);
    _readSub = ref.read(profileStatsStoreProvider).readingChanges.listen((_) {
      if (mounted) unawaited(_loadLocalTelemetry());
    });
  }

  @override
  void dispose() {
    unawaited(_readSub?.cancel());
    _removeSectionHistory();
    super.dispose();
  }

  Future<void> _refreshProfile() =>
      _refresh ??= _refreshAfterInitial().whenComplete(() => _refresh = null);

  Future<void> _refreshAfterInitial() async {
    await _initialLoad;
    if (mounted) await _bootstrapData(forceProfile: true);
  }

  Future<void> _bootstrapData({required bool forceProfile}) async {
    final telemetry = _loadLocalTelemetry();
    final adapter = ref.read(forumAdapterProvider);
    try {
      var session = ref.read(currentSessionProvider);
      if (session == null) {
        session = await adapter.restoreSession();
        if (session != null && mounted) {
          await ref.read(currentSessionProvider.notifier).setSession(session);
        }
      }
      if (!mounted || session == null || adapter is! UserProfileAdapter) return;
      setState(() {
        _loadingProfile = true;
        _profileError = null;
      });
      final deps = ref.read(appDependenciesProvider);
      await for (final fresh in deps.profileStatsStore.watchUserProfile(
        adapter.siteId,
        session.userId,
        adapter: adapter,
        scheduler: deps.scheduler,
        force: forceProfile,
        scope: 'profile:self',
      )) {
        if (!mounted) break;
        setState(() => _profile = fresh);
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _profileError = error is ForumException
              ? error.message
              : '无法刷新空间资料',
        );
      }
    } finally {
      if (mounted && _loadingProfile) setState(() => _loadingProfile = false);
      await telemetry;
    }
  }

  Future<void> _loadLocalTelemetry() async {
    final deps = ref.read(appDependenciesProvider);
    final generation = ++_telemetryGeneration;
    final siteId = deps.repository.siteId;
    try {
      final results = await Future.wait<Object>(<Future<Object>>[
        deps.profileStatsStore.loadReadingInsights(siteId),
        deps.profileStatsStore.loadFootprint(siteId, limit: 4),
        deps.cacheEvictor.computeLogicalCacheBytes(),
      ]);
      if (!mounted || generation != _telemetryGeneration) return;
      setState(() {
        _insights = results[0] as ReadingInsightsSnapshot;
        _recentFootprint = results[1] as List<FootprintItem>;
        _logicalCacheBytes = results[2] as int;
      });
    } catch (_) {}
  }

  Widget _mobileSection(MeWorkspaceSection section) {
    return switch (section) {
      MeWorkspaceSection.appearance => const EditorialSettingsSubpageScaffold(
        kicker: 'TYPOGRAPHY & THEME',
        title: '外观与阅读排印',
        child: AppearanceSettingsPanel(),
      ),
      MeWorkspaceSection.ai => AiEngineSettingsPage(
        providerBuilder: widget.providerBuilder,
        csvExportDirectoryOverride: widget.csvExportDirectoryOverride,
      ),
      MeWorkspaceSection.storage => EditorialSettingsSubpageScaffold(
        kicker: 'STORAGE & SESSION',
        title: '本地缓存与账号',
        child: StorageAccountSettingsPanel(
          onLoggedOut: widget.onLoggedOut,
          onCacheCleared: () => unawaited(_loadLocalTelemetry()),
        ),
      ),
      MeWorkspaceSection.debug => const EditorialSettingsSubpageScaffold(
        kicker: 'DEVELOPER',
        title: '开发者调试',
        child: DebugWorkbenchPage(),
      ),
      MeWorkspaceSection.overview => const SizedBox.shrink(),
    };
  }

  void _closeMobileSection() {
    ref
        .read(meWorkspaceSectionProvider.notifier)
        .set(MeWorkspaceSection.overview);
    unawaited(_loadLocalTelemetry());
  }

  void _removeSectionHistory() {
    final previous = _sectionHistory;
    _sectionHistory = null;
    previous?.remove();
  }

  // The compact detail belongs to the workspace route. Resizing can therefore
  // move it back into the detail column without popping another route or dialog.
  void _syncSectionHistory() {
    if (!mounted) return;
    final section = ref.read(meWorkspaceSectionProvider);
    if (_splitView || section == MeWorkspaceSection.overview) {
      _removeSectionHistory();
    } else if (_sectionHistory == null) {
      final route = ModalRoute.of(context);
      if (route == null) return;
      late final LocalHistoryEntry entry;
      entry = LocalHistoryEntry(
        onRemove: () {
          if (!mounted || _sectionHistory != entry) return;
          _sectionHistory = null;
          _closeMobileSection();
        },
      );
      _sectionHistory = entry;
      route.addLocalHistoryEntry(entry);
    }
  }

  void _openFootprintPage() {
    unawaited(
      Navigator.of(context)
          .push<void>(
            MaterialPageRoute<void>(
              builder: (_) => FootprintPage(
                onOpenThread: (selection) {
                  if (MediaQuery.sizeOf(context).width >=
                      DejavuThemeTokens.mediumBreakpoint) {
                    Navigator.of(context, rootNavigator: true).pop();
                  }
                  widget.onOpenThread?.call(selection);
                },
              ),
            ),
          )
          .whenComplete(() {
            if (mounted) unawaited(_loadLocalTelemetry());
          }),
    );
  }

  void _openSelfSpaceInBrowser(Session? session) {
    if (session == null) return;
    final adapter = ref.read(forumAdapterProvider);
    if (adapter is! UserProfileAdapter) return;
    final uri = adapter.userProfileWebUri(session.userId);
    unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final session = ref.watch(currentSessionProvider);
    final activeSection = ref.watch(meWorkspaceSectionProvider);
    final hudHandlesBack = ref.watch(hudHandlesBackProvider);

    return ColoredBox(
      color: tokens.bgCanvas,
      child: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isDesktopSplit = constraints.maxWidth >= 840;

            _splitView = isDesktopSplit;
            final needsHistory =
                !isDesktopSplit && activeSection != MeWorkspaceSection.overview;
            if (needsHistory != (_sectionHistory != null)) {
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => _syncSectionHistory(),
              );
            }
            if (needsHistory) {
              // Android predictive back needs the route to advertise that it
              // handles Back, including when the workspace is the first route.
              return PopScope<Object?>(
                canPop: false,
                onPopInvokedWithResult: (didPop, _) {
                  if (!didPop && !hudHandlesBack) _closeMobileSection();
                },
                child: _mobileSection(activeSection),
              );
            }
            if (isDesktopSplit) {
              return _buildDesktopWorkbench(
                context,
                session: session,
                activeSection: activeSection,
              );
            }
            return _buildMobileDossier(context, session: session);
          },
        ),
      ),
    );
  }

  Widget _buildDesktopWorkbench(
    BuildContext context, {
    required Session? session,
    required MeWorkspaceSection activeSection,
  }) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final adapter = ref.watch(forumAdapterProvider);
    final avatarCache = ref.watch(avatarCacheProvider);

    const masterWidth = 344.0;
    const detailGutter = 28.0;
    final detailWidth = activeSection == MeWorkspaceSection.debug
        ? 960.0
        : 720.0;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: masterWidth + 1 + detailWidth + 2 * detailGutter,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Left Master Column: Self Identity Card + Grouped Navigation Menu
            SizedBox(
              width: masterWidth,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 22, 14, 32),
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'PERSONAL DOSSIER',
                              style: type.microCaps.copyWith(
                                color: tokens.accentEditorial,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '我的档案',
                              style: type.masthead.copyWith(fontSize: 24),
                            ),
                          ],
                        ),
                      ),
                      if (session != null)
                        IconButton(
                          tooltip: '刷新 ${adapter.displayName} 空间资料',
                          icon: Icon(
                            FLucideIcons.refreshCw,
                            size: 16,
                            color: tokens.inkSecondary,
                          ),
                          onPressed: () => unawaited(_refreshProfile()),
                        ),
                      if (session != null)
                        IconButton(
                          tooltip: '在浏览器打开 space.php',
                          icon: Icon(
                            FLucideIcons.externalLink,
                            size: 16,
                            color: tokens.inkSecondary,
                          ),
                          onPressed: adapter is UserProfileAdapter
                              ? () => _openSelfSpaceInBrowser(session)
                              : null,
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  UserProfileIdentityCard(
                    userId: session?.userId ?? '0',
                    username: session?.username ?? '${adapter.displayName} 成员',
                    avatarCache: avatarCache,
                    avatarUri: session != null
                        ? adapter.avatarUri(session.userId)
                        : null,
                    profile: _profile,
                    loading: _loadingProfile,
                  ),
                  if (_profileError != null)
                    Text(
                      _profileError!,
                      style: type.metaMono.copyWith(color: tokens.semanticWarn),
                    ),
                  const SizedBox(height: 18),
                  Text('工作台导航', style: type.microCaps),
                  const SizedBox(height: 8),
                  DejavuSurface(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    child: _buildSettingsMenuColumn(
                      context,
                      includeOverview: true,
                      activeSection: activeSection,
                      onSelect: (sec) {
                        ref.read(meWorkspaceSectionProvider.notifier).set(sec);
                        if (sec == MeWorkspaceSection.overview) {
                          unawaited(_loadLocalTelemetry());
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
            VerticalDivider(width: 1, color: tokens.borderHairline),
            // Right Detail Column: Active Dossier / Secondary Settings Panel
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  detailGutter,
                  22,
                  detailGutter,
                  48,
                ),
                children: <Widget>[
                  Align(
                    alignment: Alignment.topLeft,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: detailWidth),
                      child: switch (activeSection) {
                        MeWorkspaceSection.debug => const DebugWorkbenchPage(),
                        MeWorkspaceSection.overview =>
                          _buildInsightsAndFootprint(context, wide: true),
                        MeWorkspaceSection.appearance =>
                          const AppearanceSettingsPanel(),
                        MeWorkspaceSection.ai => AiEngineSettingsPanel(
                          desktopSplit: true,
                          providerBuilder: widget.providerBuilder,
                          csvExportDirectoryOverride:
                              widget.csvExportDirectoryOverride,
                        ),
                        MeWorkspaceSection.storage =>
                          StorageAccountSettingsPanel(
                            onLoggedOut: widget.onLoggedOut,
                            onCacheCleared: () =>
                                unawaited(_loadLocalTelemetry()),
                          ),
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileDossier(
    BuildContext context, {
    required Session? session,
  }) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final adapter = ref.watch(forumAdapterProvider);
    final avatarCache = ref.watch(avatarCacheProvider);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: RefreshIndicator(
          color: tokens.accentEditorial,
          onRefresh: _refreshProfile,
          child: ListView(
            key: const PageStorageKey('mobile-dossier'),
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 100),
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'PERSONAL DOSSIER',
                          style: type.microCaps.copyWith(
                            color: tokens.accentEditorial,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '我的档案',
                          style: type.masthead.copyWith(fontSize: 26),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '快速切换主题',
                    onPressed: () => ref
                        .read(appSettingsProvider.notifier)
                        .toggleThemeQuick(currentlyDark: tokens.isDark),
                    icon: Icon(
                      tokens.isDark ? FLucideIcons.sun : FLucideIcons.moon,
                      size: 18,
                      color: tokens.inkSecondary,
                    ),
                  ),
                  if (session != null)
                    IconButton(
                      tooltip: '在浏览器打开 space.php',
                      onPressed: adapter is UserProfileAdapter
                          ? () => _openSelfSpaceInBrowser(session)
                          : null,
                      icon: Icon(
                        FLucideIcons.externalLink,
                        size: 17,
                        color: tokens.inkSecondary,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              EditorialDatelineRule(
                leading: '${adapter.displayName} · SPACE & LOCAL TELEMETRY',
                trailing: 'DÉJÀ VU',
              ),
              const SizedBox(height: 16),
              UserProfileIdentityCard(
                userId: session?.userId ?? '0',
                username: session?.username ?? '${adapter.displayName} 成员',
                avatarCache: avatarCache,
                avatarUri: session != null
                    ? adapter.avatarUri(session.userId)
                    : null,
                profile: _profile,
                loading: _loadingProfile,
              ),
              if (_profileError != null)
                Text(
                  _profileError!,
                  style: type.metaMono.copyWith(color: tokens.semanticWarn),
                ),
              const SizedBox(height: 20),
              _buildInsightsAndFootprint(context, wide: false),
              const SizedBox(height: 22),
              Text('工作台偏好与设置', style: type.microCaps),
              const SizedBox(height: 8),
              DejavuSurface(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: _buildSettingsMenuColumn(
                  context,
                  includeOverview: false,
                  activeSection: null,
                  onSelect: ref.read(meWorkspaceSectionProvider.notifier).set,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInsightsAndFootprint(
    BuildContext context, {
    required bool wide,
  }) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final insights = _insights;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 4,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Text('本地阅读洞察 · 近 8 周', style: type.microCaps),
            if (insights != null)
              Text(
                '本周 ${formatReadingDuration(insights.weekActiveSeconds)} · ${insights.weekThreadsOpened} 帖',
                style: type.metaMono.copyWith(
                  color: tokens.accentEditorial,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (insights == null)
          const DejavuSurface(
            padding: EdgeInsets.all(20),
            child: Center(
              child: EditorialPulseSkeleton(width: 180, height: 16),
            ),
          )
        else ...<Widget>[
          if (wide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: DejavuSurface(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Text(
                              '阅读热力图',
                              style: type.uiLabel.copyWith(fontSize: 13),
                            ),
                            const Spacer(),
                            Text(
                              '累计 ${insights.totalThreadsRead} 帖',
                              style: type.metaMono,
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        ReadingHeatmapView(buckets: insights.dailyHeatmap),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: DejavuSurface(
                    padding: const EdgeInsets.all(16),
                    child: CircadianRhythmChart(insights: insights),
                  ),
                ),
              ],
            )
          else
            DejavuSurface(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  ReadingHeatmapView(buckets: insights.dailyHeatmap),
                  const SizedBox(height: 14),
                  Divider(height: 1, color: tokens.borderHairline),
                  const SizedBox(height: 12),
                  CircadianRhythmChart(insights: insights),
                ],
              ),
            ),
          const SizedBox(height: 10),
          // Compact summary strip for lifetime reading & AI assets
          DejavuSurface(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceAround,
                spacing: 10,
                runSpacing: 8,
                children: <Widget>[
                  _MiniStatPill(
                    label: '累计阅读',
                    value: '${insights.totalThreadsRead} 帖',
                    color: tokens.inkPrimary,
                  ),
                  _MiniStatPill(
                    label: '累计时长',
                    value: formatReadingDuration(insights.totalActiveSeconds),
                    color: tokens.accentEditorial,
                  ),
                  _MiniStatPill(
                    label: 'AI 摘要/简报',
                    value:
                        '${insights.aiSummaryCount} / ${insights.aiDigestCount}',
                    color: tokens.accentAi,
                  ),
                ],
              ),
            ),
          ),
        ],

        const SizedBox(height: 20),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Text('近期阅读足迹', style: type.microCaps),
            InkWell(
              key: const Key('me_open_all_footprint'),
              onTap: _openFootprintPage,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      insights != null && insights.totalThreadsRead > 0
                          ? '全部 ${insights.totalThreadsRead} 帖'
                          : '全部足迹',
                      style: type.metaMono.copyWith(
                        color: tokens.accentEditorial,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      FLucideIcons.chevronRight,
                      size: 13,
                      color: tokens.accentEditorial,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        DejavuSurface(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: _recentFootprint.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Text(
                    '读过的帖子会按最近打开的时间排列在这里。',
                    style: type.quoteBody.copyWith(color: tokens.inkTertiary),
                  ),
                )
              : Column(
                  children: <Widget>[
                    for (
                      var i = 0;
                      i < _recentFootprint.length;
                      i++
                    ) ...<Widget>[
                      if (i > 0)
                        Divider(height: 1, color: tokens.borderHairline),
                      FootprintThreadRow(
                        title: _recentFootprint[i].title,
                        boardLabel: ref
                            .read(boardCatalogProvider)
                            .label(_recentFootprint[i].boardId),
                        isBuySell: ref
                            .watch(tradeExtensionProvider)
                            .applies(_recentFootprint[i].boardId),
                        tradeSignal: _recentFootprint[i].tradeSignal,
                        subtitle:
                            '${_recentFootprint[i].authorName} · ${formatRelativeMoment(_recentFootprint[i].lastOpenedAt)}',
                        onTap: () {
                          final item = _recentFootprint[i];
                          widget.onOpenThread?.call(
                            ThreadSelection(
                              threadId: item.threadId,
                              locator: threadTitleLocator(
                                ref,
                                item.lastReadPostId,
                              ),
                              initialTitle: item.title,
                              boardId: item.boardId,
                              authorName: item.authorName,
                              replyCount: item.replyCount,
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildSettingsMenuColumn(
    BuildContext context, {
    required bool includeOverview,
    required MeWorkspaceSection? activeSection,
    required ValueChanged<MeWorkspaceSection> onSelect,
  }) {
    final tokens = DejavuThemeTokens.of(context);
    final settings = ref.watch(appSettingsProvider);

    final themeName = switch (settings.themePreference) {
      DejavuThemePreference.system => '跟随系统',
      DejavuThemePreference.paper => '暖棉纸',
      DejavuThemePreference.obsidian => '黑曜碳',
    };
    final appearanceSubtitle =
        '$themeName · ${settings.bodyFontSize.toStringAsFixed(1)} px · ${settings.readingRhythm.label} · ${settings.useSerifHeadings ? '衬线标题' : '无衬线'}';
    final aiSubtitle = !settings.aiEnabled
        ? '已关闭'
        : settings.isLlmConfigured
        ? '已启用 · ${settings.llmModel}'
        : '未配置模型端点';
    final cacheSubtitle = _logicalCacheBytes == null
        ? '200 MiB 上限 · 账号与退出'
        : '缓存 ${formatStorageBytes(_logicalCacheBytes!)} / 200 MiB · 退出登录';

    final items = <Widget>[
      if (includeOverview)
        _MeMenuRow(
          key: const Key('me_menu_overview'),
          icon: FLucideIcons.barChart2,
          iconColor: tokens.accentEditorial,
          iconBg: tokens.accentEditorialSoft,
          title: '阅读洞察与足迹',
          subtitle: _insights == null
              ? '热力图 · 24h 节律 · 足迹'
              : '累计 ${_insights!.totalThreadsRead} 帖 · ${_insights!.rhythmPersona}',
          selected: activeSection == MeWorkspaceSection.overview,
          onTap: () => onSelect(MeWorkspaceSection.overview),
        ),
      _MeMenuRow(
        key: const Key('me_menu_appearance'),
        icon: FLucideIcons.type,
        iconColor: tokens.accentEditorial,
        iconBg: tokens.accentEditorialSoft,
        title: '外观与阅读排印',
        subtitle: appearanceSubtitle,
        selected: activeSection == MeWorkspaceSection.appearance,
        onTap: () => onSelect(MeWorkspaceSection.appearance),
      ),
      _MeMenuRow(
        key: const Key('me_menu_ai'),
        icon: FLucideIcons.sparkles,
        iconColor: tokens.accentAi,
        iconBg: tokens.accentAiSoft,
        title: 'AI 引擎与预算账本',
        subtitle: aiSubtitle,
        selected: activeSection == MeWorkspaceSection.ai,
        onTap: () => onSelect(MeWorkspaceSection.ai),
      ),
      _MeMenuRow(
        key: const Key('me_menu_storage'),
        icon: FLucideIcons.hardDrive,
        iconColor: tokens.inkSecondary,
        iconBg: tokens.bgSubtle,
        title: '本地缓存与账号',
        subtitle: cacheSubtitle,
        selected: activeSection == MeWorkspaceSection.storage,
        onTap: () => onSelect(MeWorkspaceSection.storage),
      ),
      if (ref.watch(debugVisibleProvider))
        _MeMenuRow(
          key: const Key('me_menu_debug'),
          icon: FLucideIcons.activity,
          iconColor: tokens.accentAi,
          iconBg: tokens.accentAiSoft,
          title: '开发者调试',
          subtitle: settings.debugHudEnabled
              ? '实时 HUD 已开启 · 缓存 / 网络 / AI 沙盒'
              : '缓存 IR · 4D4Y 探针 · AI 沙盒 · 状态流',
          selected: activeSection == MeWorkspaceSection.debug,
          onTap: () => onSelect(MeWorkspaceSection.debug),
        ),
    ];

    return Column(
      children: <Widget>[
        for (var i = 0; i < items.length; i++) ...<Widget>[
          if (i > 0) Divider(height: 1, color: tokens.borderHairline),
          items[i],
        ],
      ],
    );
  }
}

class _MeMenuRow extends StatelessWidget {
  const _MeMenuRow({
    required this.icon,
    required this.iconColor,
    required this.iconBg,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final Color iconColor;
  final Color iconBg;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
        decoration: BoxDecoration(
          color: selected ? tokens.bgSubtle : Colors.transparent,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              ),
              child: Icon(icon, size: 16, color: iconColor),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: type.uiLabel.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: type.metaMono.copyWith(
                      fontSize: 11,
                      color: tokens.inkTertiary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              FLucideIcons.chevronRight,
              size: 16,
              color: selected ? tokens.inkPrimary : tokens.inkTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniStatPill extends StatelessWidget {
  const _MiniStatPill({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          value,
          style: type.metaMono.copyWith(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: color,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: type.metaMono.copyWith(
            fontSize: 10.5,
            color: tokens.inkTertiary,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
