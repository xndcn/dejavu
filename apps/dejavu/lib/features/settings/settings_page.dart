import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/device_guide.dart';
import '../../core/ocr_service.dart';
import '../../core/semantic_service.dart';
import '../../core/providers.dart';
import '../../core/app_update/app_update.dart';
import 'update_widgets.dart';
import '../../core/settings_state.dart';
import '../collections/collections_page.dart';
import '../debug/debug_workbench_page.dart';
import '../profile/footprint_page.dart';
import '../profile/inbox_controller.dart';
import '../profile/inbox_page.dart';
import '../profile/my_activity_page.dart';
import '../profile/profile_widgets.dart';
import '../search/contextual_find_bar.dart';
import 'device_intelligence_panel.dart';
import 'ocr_plan.dart';
import 'semantic_status.dart';
import 'on_device_guide_sheet.dart';
import 'reminder_marker.dart';
import 'settings_subpages.dart';
import 'usage_ledger_page.dart' show formatCompactTokens;

final class _SettingsSearchTarget {
  const _SettingsSearchTarget({
    required this.section,
    required this.subTabLabel,
    required this.keywords,
    this.appearanceTab,
    this.aiTab,
  });

  final MeWorkspaceSection section;
  final String subTabLabel;
  final List<String> keywords;
  final AppearanceSettingsTab? appearanceTab;
  final AiSettingsTab? aiTab;
}

const List<_SettingsSearchTarget> _kSearchTargets = <_SettingsSearchTarget>[
  _SettingsSearchTarget(
    section: MeWorkspaceSection.overview,
    subTabLabel: '阅读洞察',
    keywords: <String>[
      '热力图',
      '节律',
      '统计',
      '连续',
      '阅读时长',
      '版块占比',
      '洞察',
      'heatmap',
    ],
  ),
  _SettingsSearchTarget(
    section: MeWorkspaceSection.activity,
    subTabLabel: '发言（主题 / 回帖 / 草稿）',
    keywords: <String>[
      '发言',
      '我的发帖',
      '我的回帖',
      '已发主题',
      '已发回帖',
      '编辑',
      '草稿',
      '草稿箱',
      'draft',
      'posts',
      'threads',
    ],
  ),
  _SettingsSearchTarget(
    section: MeWorkspaceSection.alerts,
    subTabLabel: '提醒',
    keywords: ['消息', '回复', '私信', '提醒'],
  ),
  _SettingsSearchTarget(
    section: MeWorkspaceSection.footprint,
    subTabLabel: '阅读足迹',
    keywords: <String>[
      '足迹',
      '阅读足迹',
      '历史',
      '已读',
      '浏览记录',
      'footprint',
      'history',
    ],
  ),
  _SettingsSearchTarget(
    section: MeWorkspaceSection.collections,
    subTabLabel: '收藏与读书笔记',
    keywords: <String>[
      '收藏',
      '笔记',
      '书签',
      '摘录',
      '批注',
      'favorites',
      'bookmarks',
      '快照',
    ],
  ),
  _SettingsSearchTarget(
    section: MeWorkspaceSection.appearance,
    appearanceTab: AppearanceSettingsTab.typographyPreview,
    subTabLabel: '排印与实时预览',
    keywords: <String>[
      '主题',
      '素宣',
      '松烟',
      '玄漆',
      '字号',
      '字体',
      '衬线',
      '无衬线',
      '行高',
      '节奏',
      '排版',
      '排印',
      '预览',
      '降亮',
      '暗色图片',
      '拼图',
      '合并',
      '多图',
      '多视频',
      'appearance',
      'serif',
    ],
  ),
  _SettingsSearchTarget(
    section: MeWorkspaceSection.appearance,
    appearanceTab: AppearanceSettingsTab.behaviorAndExtensions,
    subTabLabel: '行为、微图与扩展',
    keywords: <String>[
      '微图',
      '滚动导航',
      '续读',
      '上次阅读',
      '阅读位置',
      '原图',
      '流量',
      '缩略图',
      '交易',
      '买卖',
      '扩展',
      '版块',
      '隐藏',
      '顺序',
      '默认首版',
      'minimap',
    ],
  ),
  _SettingsSearchTarget(
    section: MeWorkspaceSection.onDevice,
    subTabLabel: '端侧智能',
    keywords: [
      '本机文字识别',
      '图片识别',
      '端侧',
      '本地',
      '离线',
      'ocr',
      '自动ocr',
      '自动 ocr',
      '正文图片',
      '图片文字',
      '图片',
      '识字',
      '选字',
      '语义搜索',
      '相似',
      '向量',
      'embedding',
      '文字提取',
      'tiny',
      'small',
    ],
  ),
  _SettingsSearchTarget(
    section: MeWorkspaceSection.ai,
    aiTab: AiSettingsTab.connection,
    subTabLabel: '引擎连接',
    keywords: <String>[
      'ai',
      'llm',
      '模型',
      '端点',
      '密钥',
      'api',
      'key',
      'base url',
      'openai',
      'deepseek',
      '协议',
      'responses',
      'chat',
      '推理',
      '输出上限',
      'token',
      '测试连接',
    ],
  ),
  _SettingsSearchTarget(
    section: MeWorkspaceSection.ai,
    aiTab: AiSettingsTab.webAndPrompts,
    subTabLabel: '联网与提示词',
    keywords: <String>[
      '联网',
      '检索',
      'searxng',
      'jina',
      '提示词',
      '工坊',
      'prompt',
      '偏好',
      '兴趣',
      '置顶',
      '记忆',
      '做梦',
      'reader_memory',
      'schema',
    ],
  ),
  _SettingsSearchTarget(
    section: MeWorkspaceSection.ai,
    aiTab: AiSettingsTab.usageAndBudget,
    subTabLabel: '用量与预算',
    keywords: <String>[
      '用量',
      '预算',
      '单价',
      '费用',
      '账本',
      'csv',
      '导出',
      '缓存命中',
      'prompt cache',
      '消耗',
      '护栏',
    ],
  ),
  _SettingsSearchTarget(
    section: MeWorkspaceSection.storage,
    subTabLabel: '应用与账号',
    keywords: <String>[
      '缓存',
      '清理',
      '清空',
      '存储',
      '图片缓存',
      '帖子缓存',
      '应用',
      '更新',
      '升级',
      'release',
      'github',
      '账号',
      '退出',
      '登录',
      'cookie',
      '版本',
      '反馈',
      '问题',
      'bug',
      '崩溃',
      '诊断',
      '开发者',
    ],
  ),
  _SettingsSearchTarget(
    section: MeWorkspaceSection.debug,
    subTabLabel: '开发者调试',
    keywords: <String>[
      '调试',
      'debug',
      'hud',
      '探针',
      '沙盒',
      'ir',
      'trace',
      '日志',
      'embedding',
      '基准',
    ],
  ),
];

/// Plan C — Editorial Dossier & Precision Settings Workbench ("我的"):
/// - Preserves real 4D4Y `space.php` profile masthead, upgraded Monday-aligned GitHub heatmap,
///   Zeitgeber 24h circadian rhythm chart, and recent/all reading footprint
/// - Adds keyword instant search, 2x2 high-frequency quick-control strip (theme dots, font stepper,
///   instant AI toggle, monthly budget micro-meter), and scoped settings workbenches
/// - Desktop (>=840px): Master-Detail workbench; Mobile (<840px): single-column dossier + predictive back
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
  int _loadedHeatmapWeeks = 12;

  ReadingInsightsSnapshot? _insights;
  int? _logicalCacheBytes;
  List<UsageRecord> _monthRecords = const [];
  UsageAnalyticsSnapshot? _snapshot;
  AppSettings? _snapshotSettings;
  UsageAnalyticsSnapshot _monthly(AppSettings s) {
    if (_snapshot == null || _snapshotSettings != s) {
      _snapshot = const UsageAnalyticsAggregator().aggregate(
        _monthRecords,
        range: UsageTimeRange.thisMonth,
        budget: s.toBudgetConfig(),
      );
      _snapshotSettings = s;
    }
    return _snapshot!;
  }

  CollectionCounts _collectionCounts = const CollectionCounts(
    favoriteCount: 0,
    uncaughtFavoriteCount: 0,
    noteCount: 0,
    annotatedNoteCount: 0,
  );
  int _draftCount = 0;
  StreamSubscription<void>? _countsSub;
  StreamSubscription<void>? _activityCountsSub;
  StreamSubscription<void>? _draftsCountSub;
  ({int threadCount, int postCount}) _activityCounts = (
    threadCount: 0,
    postCount: 0,
  );

  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  late final DeviceGuide _deviceGuide;
  bool _guideScheduled = false;
  bool _guideShowing = false;

  @override
  void initState() {
    super.initState();
    _initialLoad = _bootstrapData(forceProfile: false);
    _readSub = ref.read(profileStatsStoreProvider).readingChanges.listen((_) {
      if (mounted) unawaited(_loadLocalTelemetry());
    });
    _countsSub = ref.read(collectionsStoreProvider).collectionChanges.listen((
      _,
    ) {
      if (mounted) unawaited(_loadCollectionCounts());
    });
    _activityCountsSub = ref
        .read(myActivityStoreProvider)
        .activityChanges
        .listen((_) {
          if (mounted) unawaited(_loadActivityCounts());
        });
    _draftsCountSub = ref.read(composeDraftStoreProvider).draftChanges.listen((
      _,
    ) {
      if (mounted) unawaited(_loadDraftCount());
    });
    unawaited(_loadCollectionCounts());
    unawaited(_loadDraftCount());
    unawaited(_loadActivityCounts());
    _deviceGuide = ref.read(deviceGuideProvider)..addListener(_maybeShowGuide);
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowGuide());
  }

  /// The guide opens by itself only over the overview, with nothing above it.
  bool get _guideMayOpen =>
      mounted &&
      _deviceGuide.pending &&
      ref.read(activeNavTabProvider) == 2 &&
      ref.read(meWorkspaceSectionProvider) == MeWorkspaceSection.overview &&
      ModalRoute.of(context)?.isCurrent == true;

  void _maybeShowGuide() {
    if (_guideScheduled || _guideShowing || !_guideMayOpen) return;
    _guideScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _guideScheduled = false;
      if (!_guideShowing && _guideMayOpen) unawaited(_showGuide());
    });
  }

  Future<void> _showGuide() async {
    _guideShowing = true;
    final ocr = ref.read(ocrServiceProvider);
    final semantic = ref.read(semanticServiceProvider);
    DeviceGuideChoice? choice;
    var offer = noDeviceGuide;
    try {
      final floors = _deviceGuide.value.semantic
          ? await semantic.cachedFloors()
          : null;
      // Counting may take a moment, and the reader may have moved on.
      if (!mounted || !_guideMayOpen) return;
      offer = _deviceGuide.value;
      unawaited(_deviceGuide.markSeen(offer));
      choice = await showOnDeviceGuideSheet(
        context: context,
        offer: offer,
        cachedFloors: floors,
        ocrEnabled: ocr.enabled,
      );
    } finally {
      _guideShowing = false;
    }
    if (!mounted || choice == null) return;
    if (choice.openSettings) {
      _openDevicePage(
        ProviderScope.containerOf(context, listen: false),
        switch (offer) {
          (ocr: true, semantic: true) => DevicePage.hub,
          (ocr: true, semantic: _) => DevicePage.ocr,
          _ => DevicePage.semantic,
        },
      );
      return;
    }
    startDeviceGuideChoice(choice, ocr: ocr, semantic: semantic);
    _confirmGuideStart();
  }

  /// On a phone the progress is far below the fold, so say that it started.
  void _confirmGuideStart() {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    final tokens = DejavuThemeTokens.of(context);
    final compact = !DejavuLayoutProfile.of(context).usesMasterDetail;
    final width = MediaQuery.sizeOf(context).width;
    // The message outlives this page, which goes away with its tab.
    final container = ProviderScope.containerOf(context, listen: false);
    final navigator = Navigator.of(context, rootNavigator: true);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const Key('on_device_guide_started'),
          behavior: SnackBarBehavior.floating,
          // Above the floating navigation on a phone.
          margin: compact ? const EdgeInsets.fromLTRB(20, 0, 20, 76) : null,
          width: compact ? null : math.min(420, width - 24),
          backgroundColor: tokens.bgSurface,
          elevation: 0,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: tokens.borderSubtle),
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          ),
          persist: false,
          action: SnackBarAction(
            label: '查看进度',
            textColor: tokens.accentAi,
            onPressed: () {
              if (!navigator.mounted) return;
              navigator.popUntil((route) => route.isFirst);
              container.read(activeNavTabProvider.notifier).set(2);
              _openDevicePage(container, DevicePage.hub);
            },
          ),
          content: Text(
            '已在后台下载，不影响浏览',
            style: DejavuTypography.of(context).uiLabel,
          ),
        ),
      );
  }

  static void _openDevicePage(ProviderContainer container, DevicePage page) {
    container.read(devicePageProvider.notifier).set(page);
    container
        .read(meWorkspaceSectionProvider.notifier)
        .set(MeWorkspaceSection.onDevice);
    // A panel that is already open also goes back to its top.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => container.read(deviceNavigationProvider).open?.call(page),
    );
  }

  Future<void> _loadDraftCount() async {
    try {
      final siteId = ref.read(forumAdapterProvider).siteId;
      final drafts = await ref
          .read(composeDraftStoreProvider)
          .searchDrafts(siteId, '', limit: 1000);
      if (mounted && drafts.length != _draftCount) {
        setState(() => _draftCount = drafts.length);
      }
    } catch (_) {}
  }

  Future<void> _loadActivityCounts() async {
    try {
      final siteId = ref.read(forumAdapterProvider).siteId;
      final counts = await ref
          .read(myActivityStoreProvider)
          .loadMyActivityCounts(siteId);
      if (mounted && counts != _activityCounts) {
        setState(() => _activityCounts = counts);
      }
    } catch (_) {}
  }

  Future<void> _loadCollectionCounts() async {
    try {
      final counts = await ref
          .read(collectionsStoreProvider)
          .loadCollectionCounts();
      if (mounted && counts != _collectionCounts) {
        setState(() => _collectionCounts = counts);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    unawaited(_readSub?.cancel());
    unawaited(_countsSub?.cancel());
    unawaited(_activityCountsSub?.cancel());
    unawaited(_draftsCountSub?.cancel());
    _deviceGuide.removeListener(_maybeShowGuide);
    _removeSectionHistory();
    _searchCtrl.dispose();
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
      final session =
          ref.read(currentSessionProvider) ??
          await ref.read(currentSessionProvider.notifier).restore();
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

  Future<void> _loadLocalTelemetry({int? heatmapWeeks}) async {
    final deps = ref.read(appDependenciesProvider);
    final generation = ++_telemetryGeneration;
    final siteId = deps.repository.siteId;
    final weeks = heatmapWeeks ?? (_splitView ? 16 : 12);
    _loadedHeatmapWeeks = weeks;

    final nowLocal = DateTime.now();
    final monthStart = DateTime(nowLocal.year, nowLocal.month, 1).toUtc();
    final nowUtc = nowLocal.toUtc().add(const Duration(seconds: 1));

    try {
      final results = await Future.wait<Object>(<Future<Object>>[
        deps.profileStatsStore.loadReadingInsights(siteId, heatmapWeeks: weeks),
        deps.cacheEvictor.computeLogicalCacheBytes(),
        deps.usageLedger.exportRecords(
          fromInclusive: monthStart,
          toExclusive: nowUtc,
        ),
      ]);
      if (!mounted || generation != _telemetryGeneration) return;
      setState(() {
        _insights = results[0] as ReadingInsightsSnapshot;
        _logicalCacheBytes = results[1] as int;
        _monthRecords = results[2] as List<UsageRecord>;
        _snapshot = null;
      });
    } catch (_) {}
  }

  void _selectSection(
    MeWorkspaceSection section, {
    AppearanceSettingsTab? appearanceTab,
    AiSettingsTab? aiTab,
  }) {
    if (appearanceTab != null) {
      ref.read(appearanceSettingsTabProvider.notifier).set(appearanceTab);
    }
    if (aiTab != null) {
      ref.read(aiSettingsTabProvider.notifier).set(aiTab);
    }
    ref.read(meWorkspaceSectionProvider.notifier).set(section);
    ref.read(devicePageProvider.notifier).set(DevicePage.hub);
    if (section == MeWorkspaceSection.overview) {
      unawaited(_loadLocalTelemetry());
      unawaited(_loadDraftCount());
      unawaited(_loadActivityCounts());
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowGuide());
    }
  }

  Widget _mobileSection(MeWorkspaceSection section) {
    return switch (section) {
      MeWorkspaceSection.collections => CollectionsPage(
        onBack: _closeMobileSection,
        onReturnToFeed: _returnFromCollectionsToFeed,
        onOpenThread: widget.onOpenThread,
      ),
      MeWorkspaceSection.activity => MyActivityPage(
        onBack: _closeMobileSection,
        onOpenThread: widget.onOpenThread,
      ),
      MeWorkspaceSection.alerts => InboxPageView(
        key: GlobalObjectKey(ref.read(inboxProvider)),
        onBack: _closeMobileSection,
        openThread: widget.onOpenThread,
      ),
      MeWorkspaceSection.footprint => FootprintPage(
        onBack: _closeMobileSection,
        onOpenThread: widget.onOpenThread,
      ),
      MeWorkspaceSection.appearance => const EditorialSettingsSubpageScaffold(
        kicker: 'TYPOGRAPHY & BEHAVIOR',
        title: '排印预览与阅读行为',
        scrollable: false,
        child: AppearanceSettingsPanel(fillViewport: true),
      ),
      MeWorkspaceSection.onDevice => _buildOnDeviceMobile(),
      MeWorkspaceSection.ai => AiEngineSettingsPage(
        providerBuilder: widget.providerBuilder,
        csvExportDirectoryOverride: widget.csvExportDirectoryOverride,
        onBudgetChanged: () => unawaited(_loadLocalTelemetry()),
      ),
      MeWorkspaceSection.storage => EditorialSettingsSubpageScaffold(
        kicker: 'APP & ACCOUNT',
        title: '应用与账号',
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

  Widget _buildOnDeviceMobile() {
    final page = ref.watch(devicePageProvider);
    final detail = page != DevicePage.hub;
    return EditorialSettingsSubpageScaffold(
      kicker: detail ? 'ON DEVICE · ${page.title}' : 'ON DEVICE',
      title: page.title,
      onBack: () {
        if (detail) {
          ref.read(devicePageProvider.notifier).set(DevicePage.hub);
        } else {
          _closeMobileSection();
        }
      },
      child: DeviceIntelligencePanel(
        hudHandlesBack: ref.watch(hudHandlesBackProvider),
        showBreadcrumb: false,
        showHubHeader: false,
      ),
    );
  }

  void _closeMobileSection() {
    ref
        .read(meWorkspaceSectionProvider.notifier)
        .set(MeWorkspaceSection.overview);
    ref.read(devicePageProvider.notifier).set(DevicePage.hub);
    unawaited(_loadLocalTelemetry());
    unawaited(_loadDraftCount());
    unawaited(_loadActivityCounts());
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowGuide());
  }

  void _returnFromCollectionsToFeed() {
    ref
        .read(meWorkspaceSectionProvider.notifier)
        .set(MeWorkspaceSection.overview);
    ref.read(activeNavTabProvider.notifier).set(0);
  }

  void _handleMobileSectionSystemBack() {
    final section = ref.read(meWorkspaceSectionProvider);
    if (section == MeWorkspaceSection.onDevice &&
        ref.read(deviceNavigationProvider).back != null) {
      return;
    }
    if (section == MeWorkspaceSection.alerts) {
      final close = ref.read(inboxProvider).closeConversation;
      if (close != null) {
        close();
        return;
      }
    }
    if (section == MeWorkspaceSection.collections ||
        section == MeWorkspaceSection.activity) {
      final handled =
          ref.read(collectionsKeyboardHandleProvider).handleEscape?.call() ??
          false;
      if (handled) return;
    }
    _closeMobileSection();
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
          _handleMobileSectionSystemBack();
        },
      );
      _sectionHistory = entry;
      route.addLocalHistoryEntry(entry);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    ref.watch(inboxProvider.select((m) => (m.account, m.summary)));
    final session = ref.watch(currentSessionProvider);
    final activeSection = ref.watch(meWorkspaceSectionProvider);
    final hudHandlesBack = ref.watch(hudHandlesBackProvider);
    ref.listen<int>(activeNavTabProvider, (_, _) => _maybeShowGuide());
    ref.listen<MeWorkspaceSection>(
      meWorkspaceSectionProvider,
      (_, _) => _maybeShowGuide(),
    );
    _maybeShowGuide();

    final profile = DejavuLayoutProfile.of(context);
    return ColoredBox(
      color: tokens.bgCanvas,
      child: SafeArea(
        top: !profile.showDesktopTitleBar,
        left: !profile.usesMasterDetail,
        right: !profile.isDesktopPlatform,
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isDesktopSplit = constraints.maxWidth >= 840;
            final desiredWeeks = isDesktopSplit ? 16 : 12;
            if (_splitView != isDesktopSplit) {
              _splitView = isDesktopSplit;
              if (_loadedHeatmapWeeks != desiredWeeks) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) {
                    unawaited(_loadLocalTelemetry(heatmapWeeks: desiredWeeks));
                  }
                });
              }
            } else {
              _splitView = isDesktopSplit;
            }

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
                  if (!didPop && !hudHandlesBack) {
                    _handleMobileSectionSystemBack();
                  }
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

  void _openSelfSpaceInBrowser(Session? session) {
    if (session == null) return;
    final adapter = ref.read(forumAdapterProvider);
    if (adapter is! UserProfileAdapter) return;
    final uri = adapter.userProfileWebUri(session.userId);
    unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
  }

  Widget _reminderShortcut() {
    final inbox = ref.read(inboxProvider);
    return IconButton(
      key: const Key('me_reminder_shortcut'),
      tooltip: inbox.total == 0 ? '查看提醒' : '查看提醒 · ${inbox.description}',
      onPressed: () => _selectSection(MeWorkspaceSection.alerts),
      icon: ReminderBell(unread: inbox.total > 0, size: 18, standalone: true),
    );
  }

  Widget _dossierHeader(double fontSize, List<Widget> actions) => Consumer(
    builder: (context, ref, _) {
      final label = ref.watch(appUpdateProvider.select((u) => u.capsule));
      final type = DejavuTypography.of(context);
      final kicker = Text(
        'PERSONAL DOSSIER',
        style: type.microCaps.copyWith(
          color: DejavuThemeTokens.of(context).accentPrimary,
        ),
      );
      final title = Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('我的档案', style: type.masthead.copyWith(fontSize: fontSize)),
          if (label != null)
            UpdateButton(
              key: const Key('update_capsule'),
              label: label,
              icon: FLucideIcons.arrowUp,
              pill: true,
              onTap: () => _selectSection(MeWorkspaceSection.storage),
            ),
        ],
      );
      if (label != null) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: kicker),
                ...actions,
              ],
            ),
            title,
          ],
        );
      }
      return Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [kicker, const SizedBox(height: 4), title],
            ),
          ),
          ...actions,
        ],
      );
    },
  );

  Widget _buildDesktopWorkbench(
    BuildContext context, {
    required Session? session,
    required MeWorkspaceSection activeSection,
  }) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final adapter = ref.watch(forumAdapterProvider);
    final avatarCache = ref.watch(avatarCacheProvider);

    final isPhoneLandscape = DejavuLayoutProfile.of(context).isPhoneLandscape;
    final masterWidth = isPhoneLandscape ? 280.0 : 344.0;
    final detailGutter = isPhoneLandscape ? 10.0 : 28.0;
    const detailWidth = 1060.0;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: masterWidth + 1 + detailWidth + 2 * detailGutter,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Left Master Column: Masthead -> Profile -> Search -> Quick Strip -> Settings
            SizedBox(
              width: masterWidth,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 22, 14, 32),
                children: <Widget>[
                  _dossierHeader(24, [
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
                    if (session != null && adapter is UserProfileAdapter)
                      IconButton(
                        tooltip: '在浏览器打开 space.php',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          FLucideIcons.externalLink,
                          size: 16,
                          color: tokens.inkSecondary,
                        ),
                        onPressed: () => _openSelfSpaceInBrowser(session),
                      ),
                    if (session != null && ref.read(inboxProvider).available)
                      _reminderShortcut(),
                  ]),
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
                  if (_profileError != null) ...<Widget>[
                    const SizedBox(height: 6),
                    Text(
                      _profileError!,
                      style: type.metaMono.copyWith(
                        color: tokens.semanticWarning,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  _buildSettingsSearchBar(context),
                  const SizedBox(height: 12),
                  _buildQuickControlGrid(context),
                  const SizedBox(height: 14),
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
                    ),
                  ),
                ],
              ),
            ),
            VerticalDivider(width: 1, color: tokens.borderSubtle),
            // Right Detail Column
            Expanded(
              child: activeSection == MeWorkspaceSection.alerts
                  ? InboxPageView(
                      key: GlobalObjectKey(ref.read(inboxProvider)),
                      openThread: widget.onOpenThread,
                    )
                  : activeSection == MeWorkspaceSection.collections
                  ? CollectionsPage(
                      onReturnToFeed: _returnFromCollectionsToFeed,
                      onOpenThread: widget.onOpenThread,
                      embeddedInDesktopWorkbench: true,
                    )
                  : activeSection == MeWorkspaceSection.activity
                  ? MyActivityPage(
                      onOpenThread: widget.onOpenThread,
                      embeddedInDesktopWorkbench: true,
                    )
                  : activeSection == MeWorkspaceSection.footprint
                  ? FootprintPage(
                      onOpenThread: widget.onOpenThread,
                      embeddedInDesktopWorkbench: true,
                    )
                  : activeSection == MeWorkspaceSection.appearance
                  ? Padding(
                      padding: EdgeInsets.fromLTRB(
                        detailGutter,
                        isPhoneLandscape ? 6 : 18,
                        detailGutter,
                        isPhoneLandscape ? 8 : 16,
                      ),
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: detailWidth,
                          ),
                          child: const AppearanceSettingsPanel(
                            fillViewport: true,
                          ),
                        ),
                      ),
                    )
                  : ListView(
                      padding: EdgeInsets.fromLTRB(
                        detailGutter,
                        isPhoneLandscape ? 10 : 22,
                        detailGutter,
                        isPhoneLandscape ? 24 : 48,
                      ),
                      children: <Widget>[
                        Align(
                          alignment: Alignment.topLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              maxWidth: detailWidth,
                            ),
                            child: switch (activeSection) {
                              MeWorkspaceSection.debug =>
                                const DebugWorkbenchPage(),
                              MeWorkspaceSection.collections => CollectionsPage(
                                onReturnToFeed: _returnFromCollectionsToFeed,
                                onOpenThread: widget.onOpenThread,
                                embeddedInDesktopWorkbench: true,
                              ),
                              MeWorkspaceSection.activity => MyActivityPage(
                                onOpenThread: widget.onOpenThread,
                                embeddedInDesktopWorkbench: true,
                              ),
                              MeWorkspaceSection.alerts => InboxPageView(
                                key: GlobalObjectKey(ref.read(inboxProvider)),
                                onBack: _closeMobileSection,
                                openThread: widget.onOpenThread,
                              ),
                              MeWorkspaceSection.footprint => FootprintPage(
                                onOpenThread: widget.onOpenThread,
                                embeddedInDesktopWorkbench: true,
                              ),
                              MeWorkspaceSection.overview => _buildInsights(
                                context,
                                wide: true,
                              ),
                              MeWorkspaceSection.appearance =>
                                const AppearanceSettingsPanel(),
                              MeWorkspaceSection.onDevice =>
                                DeviceIntelligencePanel(
                                  hudHandlesBack: ref.watch(
                                    hudHandlesBackProvider,
                                  ),
                                ),
                              MeWorkspaceSection.ai => AiEngineSettingsPanel(
                                desktopSplit: true,
                                providerBuilder: widget.providerBuilder,
                                csvExportDirectoryOverride:
                                    widget.csvExportDirectoryOverride,
                                onBudgetChanged: () =>
                                    unawaited(_loadLocalTelemetry()),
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
          color: tokens.accentPrimary,
          onRefresh: _refreshProfile,
          child: ListView(
            key: const PageStorageKey('mobile-dossier'),
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 100),
            children: <Widget>[
              _dossierHeader(26, [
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
                if (session != null && adapter is UserProfileAdapter)
                  IconButton(
                    tooltip: '在浏览器打开 space.php',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      FLucideIcons.externalLink,
                      size: 16,
                      color: tokens.inkSecondary,
                    ),
                    onPressed: () => _openSelfSpaceInBrowser(session),
                  ),
                if (session != null && ref.read(inboxProvider).available)
                  _reminderShortcut(),
                const SizedBox(width: 4),
                EditorialSearchAnchorButton(
                  buttonKey: const Key('me_search_anchor_btn'),
                  tooltip: '统一搜索',
                  onPressed: () =>
                      ref.read(globalSearchLauncherProvider).openSearch?.call(),
                ),
              ]),
              const SizedBox(height: 10),
              EditorialDatelineRule(
                leading: adapter.displayName,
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
              if (_profileError != null) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  _profileError!,
                  style: type.metaMono.copyWith(color: tokens.semanticWarning),
                ),
              ],
              const SizedBox(height: 14),
              _buildMobileAssetPairCards(context),
              const SizedBox(height: 20),
              _buildInsights(context, wide: false),
              const SizedBox(height: 22),
              Text('工作台偏好与设置', style: type.microCaps),
              const SizedBox(height: 8),
              _buildSettingsSearchBar(context),
              const SizedBox(height: 10),
              _buildQuickControlGrid(context),
              const SizedBox(height: 10),
              DejavuSurface(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: _buildSettingsMenuColumn(
                  context,
                  includeOverview: false,
                  activeSection: null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMobileAssetPairCards(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final counts = _collectionCounts;
    final totalThreadsRead = _insights?.totalThreadsRead ?? 0;
    final weekThreadsOpened = _insights?.weekThreadsOpened ?? 0;
    final draftCount = _draftCount;
    final myThreads = _activityCounts.threadCount;
    final myPosts = _activityCounts.postCount;
    final activityTotal = myThreads + myPosts + draftCount;

    final favPart = counts.uncaughtFavoriteCount > 0
        ? '主题${counts.favoriteCount}(${counts.uncaughtFavoriteCount}新)'
        : '主题${counts.favoriteCount}';
    final collectionsSub = '$favPart · 笔记${counts.noteCount}';
    final activitySub = draftCount > 0
        ? (myThreads + myPosts > 0
              ? '帖$myThreads·回$myPosts·草稿$draftCount'
              : '草稿 $draftCount')
        : (myThreads + myPosts > 0 ? '帖$myThreads · 回$myPosts' : '发帖与回帖');
    final footprintSub = weekThreadsOpened > 0
        ? '本周 $weekThreadsOpened 帖'
        : '本地阅读记录';

    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14.0;
        final twoPlusOne = constraints.maxWidth < 552 * scale;

        final collectionsCard = _MeAssetCard(
          key: const Key('me_asset_card_collections'),
          iconWidget: EditorialBookmarkGlyph(
            saved: true,
            size: 15,
            cutoutColor: tokens.bgSurface,
          ),
          title: '收藏',
          countLabel: '${counts.total}',
          subtitle: collectionsSub,
          accentColor: tokens.accentPrimary,
          onTap: () => _selectSection(MeWorkspaceSection.collections),
        );
        final activityCard = _MeAssetCard(
          key: const Key('me_asset_card_activity'),
          iconWidget: Icon(
            FLucideIcons.penLine,
            size: 15,
            color: tokens.accentPrimary,
          ),
          title: '发言',
          countLabel: '$activityTotal',
          subtitle: activitySub,
          accentColor: tokens.accentPrimary,
          onTap: () => _selectSection(MeWorkspaceSection.activity),
        );
        final footprintCard = _MeAssetCard(
          key: const Key('me_asset_card_footprint'),
          iconWidget: Icon(
            FLucideIcons.history,
            size: 15,
            color: tokens.inkSecondary,
          ),
          title: '足迹',
          countLabel: '$totalThreadsRead',
          subtitle: footprintSub,
          accentColor: tokens.inkPrimary,
          onTap: () => _selectSection(MeWorkspaceSection.footprint),
        );

        final box = ref.read(inboxProvider);
        final alertCard = _MeAssetCard(
          key: const Key('me_inbox'),
          inbox: box,
          iconWidget: ReminderBell(unread: box.total > 0, size: 16),
          title: '提醒',
          countLabel: box.total == 0 ? '' : box.total.toString(),
          subtitle: box.summary,
          accentColor: tokens.accentPrimary,
          onTap: () => _selectSection(MeWorkspaceSection.alerts),
        );
        if (twoPlusOne) {
          final stackAll = constraints.maxWidth < 218 * scale;
          if (stackAll) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                collectionsCard,
                const SizedBox(height: 8),
                activityCard,
                const SizedBox(height: 8),
                alertCard,
                const SizedBox(height: 8),
                footprintCard,
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(child: collectionsCard),
                    const SizedBox(width: 8),
                    Expanded(child: activityCard),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: alertCard),
                    const SizedBox(width: 8),
                    Expanded(child: footprintCard),
                  ],
                ),
              ),
            ],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(child: collectionsCard),
              const SizedBox(width: 8),
              Expanded(child: activityCard),
              const SizedBox(width: 8),
              Expanded(child: alertCard),
              const SizedBox(width: 8),
              Expanded(child: footprintCard),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSettingsSearchBar(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return TextField(
      key: const Key('settings_keyword_search'),
      controller: _searchCtrl,
      onChanged: (value) => setState(() => _searchQuery = value.trim()),
      style: type.uiLabel.copyWith(fontSize: 13),
      decoration: InputDecoration(
        hintText: '搜索设置（如 微图、衬线、拼图、预算、单价、密钥）',
        hintStyle: type.metaMono.copyWith(
          fontSize: 11.5,
          color: tokens.inkMuted,
        ),
        prefixIcon: Icon(FLucideIcons.search, size: 14, color: tokens.inkMuted),
        suffixIcon: _searchQuery.isNotEmpty
            ? IconButton(
                tooltip: '清除搜索',
                onPressed: () {
                  _searchCtrl.clear();
                  setState(() => _searchQuery = '');
                },
                icon: Icon(FLucideIcons.x, size: 14, color: tokens.inkMuted),
              )
            : null,
        filled: true,
        fillColor: tokens.bgSurface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          borderSide: BorderSide(color: tokens.borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          borderSide: BorderSide(color: tokens.borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          borderSide: BorderSide(color: tokens.borderStrong, width: 1.2),
        ),
      ),
    );
  }

  Widget _buildQuickControlGrid(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final settings = ref.watch(appSettingsProvider);
    final budget = settings.toBudgetConfig();

    final themeName = switch (settings.themePreference) {
      DejavuThemePreference.system => '跟随系统',
      DejavuThemePreference.xuanPaper => '素宣',
      DejavuThemePreference.songYan => '松烟',
      DejavuThemePreference.xuanQi => '玄漆',
    };

    final data = _monthly(settings);
    final money = budget.guardrailMode == BudgetGuardrailMode.cost;
    final currency = budget.activeModelPricing?.currency;
    final monthLimit = money
        ? budget.monthlyCostLimit
        : settings.monthlyTokenLimit;
    final monthUsed = money
        ? data.monthCostByCurrency[currency] ?? 0
        : data.monthTokens;
    final monthCost = data.monthCostByCurrency.formatted(preferred: currency);
    final monthRatio = monthLimit <= 0
        ? 0.0
        : (monthUsed / monthLimit).clamp(0.0, 1.0);
    final monthPct = monthLimit <= 0
        ? 0
        : (monthUsed * 100 / monthLimit).round();
    final meterColor = monthRatio >= 1.0
        ? tokens.semanticDanger
        : monthRatio >= 0.8
        ? tokens.semanticWarning
        : tokens.accentAi;
    final tileTheme = _QuickTileCard(
      key: const Key('quick_tile_theme'),
      kicker: '纸面主题',
      headline: themeName,
      accent: tokens.accentPrimary,
      child: Wrap(
        spacing: 7,
        runSpacing: 6,
        children: <Widget>[
          EditorialThemeSwatchDot(
            key: const Key('quick_theme_xuanPaper'),
            tooltip: '素宣',
            bgColor: DejavuThemeTokens.xuanPaper.bgCanvas,
            accentColor: DejavuThemeTokens.xuanPaper.accentPrimary,
            selected:
                settings.themePreference == DejavuThemePreference.xuanPaper,
            onTap: () {
              unawaited(HapticFeedback.selectionClick());
              unawaited(
                ref
                    .read(appSettingsProvider.notifier)
                    .updateAppearance(
                      themePreference: DejavuThemePreference.xuanPaper,
                    ),
              );
            },
          ),
          EditorialThemeSwatchDot(
            key: const Key('quick_theme_songYan'),
            tooltip: '松烟',
            bgColor: DejavuThemeTokens.songYan.bgCanvas,
            accentColor: DejavuThemeTokens.songYan.accentPrimary,
            selected: settings.themePreference == DejavuThemePreference.songYan,
            onTap: () {
              unawaited(HapticFeedback.selectionClick());
              unawaited(
                ref
                    .read(appSettingsProvider.notifier)
                    .updateAppearance(
                      themePreference: DejavuThemePreference.songYan,
                    ),
              );
            },
          ),
          EditorialThemeSwatchDot(
            key: const Key('quick_theme_xuanQi'),
            tooltip: '玄漆',
            bgColor: DejavuThemeTokens.xuanQi.bgCanvas,
            accentColor: DejavuThemeTokens.xuanQi.accentPrimary,
            selected: settings.themePreference == DejavuThemePreference.xuanQi,
            onTap: () {
              unawaited(HapticFeedback.selectionClick());
              unawaited(
                ref
                    .read(appSettingsProvider.notifier)
                    .updateAppearance(
                      themePreference: DejavuThemePreference.xuanQi,
                    ),
              );
            },
          ),
          EditorialThemeSwatchDot(
            key: const Key('quick_theme_system'),
            tooltip: '跟随系统',
            bgColor: DejavuThemeTokens.xuanPaper.bgCanvas,
            accentColor: DejavuThemeTokens.xuanQi.bgCanvas,
            selected: settings.themePreference == DejavuThemePreference.system,
            onTap: () {
              unawaited(HapticFeedback.selectionClick());
              unawaited(
                ref
                    .read(appSettingsProvider.notifier)
                    .updateAppearance(
                      themePreference: DejavuThemePreference.system,
                    ),
              );
            },
          ),
        ],
      ),
    );

    final tileFont = _QuickTileCard(
      key: const Key('quick_tile_font'),
      kicker: '正文字号',
      headline:
          '${settings.bodyFontSize.toStringAsFixed(1)} px · ${settings.readingRhythm.label}',
      accent: tokens.accentPrimary,
      child: Row(
        children: <Widget>[
          _QuickStepChip(
            key: const Key('quick_font_dec'),
            label: 'A-',
            enabled: settings.bodyFontSize > 14.0,
            onTap: () {
              final next = (((settings.bodyFontSize - 0.5) * 2).round() / 2.0)
                  .clamp(14.0, 19.0);
              unawaited(HapticFeedback.selectionClick());
              unawaited(
                ref
                    .read(appSettingsProvider.notifier)
                    .updateAppearance(bodyFontSize: next),
              );
            },
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '${settings.bodyFontSize.toStringAsFixed(1)}px',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.metaMono.copyWith(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: tokens.accentPrimary,
              ),
            ),
          ),
          const SizedBox(width: 6),
          _QuickStepChip(
            key: const Key('quick_font_inc'),
            label: 'A+',
            enabled: settings.bodyFontSize < 19.0,
            onTap: () {
              final next = (((settings.bodyFontSize + 0.5) * 2).round() / 2.0)
                  .clamp(14.0, 19.0);
              unawaited(HapticFeedback.selectionClick());
              unawaited(
                ref
                    .read(appSettingsProvider.notifier)
                    .updateAppearance(bodyFontSize: next),
              );
            },
          ),
        ],
      ),
    );

    final tileAi = _QuickTileCard(
      key: const Key('quick_tile_ai'),
      kicker: 'AI 引擎',
      headline: settings.isLlmConfigured ? settings.llmModel : '未配置模型',
      accent: tokens.accentAi,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Flexible(
            child: Text(
              settings.aiEnabled ? '已启用' : '已暂停',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.metaMono.copyWith(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: settings.aiEnabled ? tokens.accentAi : tokens.inkMuted,
              ),
            ),
          ),
          const SizedBox(width: 6),
          EditorialSwitch(
            key: const Key('quick_ai_switch'),
            value: settings.aiEnabled,
            activeColor: tokens.accentAi,
            onChanged: (v) =>
                ref.read(appSettingsProvider.notifier).setAiEnabled(v),
          ),
        ],
      ),
    );

    final tileBudget = _QuickTileCard(
      key: const Key('quick_tile_budget'),
      kicker: '本月 AI 预算',
      headline: money && currency == null
          ? '未设单价'
          : monthLimit > 0
          ? '$monthPct%'
          : '无上限',
      accent: meterColor,
      onTap: () => _selectSection(
        MeWorkspaceSection.ai,
        aiTab: AiSettingsTab.usageAndBudget,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
            child: Container(
              height: 4,
              color: tokens.bgSubtle,
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: monthRatio,
                child: ColoredBox(color: meterColor),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${formatCompactTokens(data.monthTokens)} tok${monthCost.isEmpty ? '' : ' · $monthCost'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: type.metaMono.copyWith(
              fontSize: 10.5,
              color: tokens.inkMuted,
            ),
          ),
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14.0;
        final singleColumn = constraints.maxWidth < 270 * scale;
        if (singleColumn) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              tileTheme,
              const SizedBox(height: 8),
              tileFont,
              const SizedBox(height: 8),
              tileAi,
              const SizedBox(height: 8),
              tileBudget,
            ],
          );
        }
        return Column(
          children: <Widget>[
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Expanded(child: tileTheme),
                  const SizedBox(width: 8),
                  Expanded(child: tileFont),
                ],
              ),
            ),
            const SizedBox(height: 8),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Expanded(child: tileAi),
                  const SizedBox(width: 8),
                  Expanded(child: tileBudget),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildInsights(BuildContext context, {required bool wide}) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final insights = _insights;
    final weeksLabel = wide ? 16 : 12;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 4,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Text('本地阅读洞察 · 近 $weeksLabel 周', style: type.microCaps),
            if (insights != null)
              Text(
                '本周 ${formatReadingDuration(insights.weekActiveSeconds)} · ${insights.weekThreadsOpened} 帖',
                style: type.metaMono.copyWith(
                  color: tokens.accentPrimary,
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
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                DejavuSurface(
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
                      ReadingHeatmapView(
                        buckets: insights.dailyHeatmap,
                        currentStreakDays: insights.currentStreakDays,
                        activeDaysInWindow: insights.activeDaysInWindow,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                DejavuSurface(
                  padding: const EdgeInsets.all(16),
                  child: CircadianRhythmChart(insights: insights),
                ),
              ],
            )
          else
            DejavuSurface(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  ReadingHeatmapView(
                    buckets: insights.dailyHeatmap,
                    currentStreakDays: insights.currentStreakDays,
                    activeDaysInWindow: insights.activeDaysInWindow,
                  ),
                  const SizedBox(height: 14),
                  Divider(height: 1, color: tokens.borderSubtle),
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
                    color: tokens.accentPrimary,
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
      ],
    );
  }

  Widget _buildSettingsMenuColumn(
    BuildContext context, {
    required bool includeOverview,
    required MeWorkspaceSection? activeSection,
  }) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final settings = ref.watch(appSettingsProvider);
    final debugVisible = ref.watch(debugVisibleProvider);

    final themeName = switch (settings.themePreference) {
      DejavuThemePreference.system => '跟随系统',
      DejavuThemePreference.xuanPaper => '素宣',
      DejavuThemePreference.songYan => '松烟',
      DejavuThemePreference.xuanQi => '玄漆',
    };
    final appearanceSubtitle =
        '$themeName · ${settings.bodyFontSize.toStringAsFixed(1)} px · ${settings.readingRhythm.label} · ${settings.readerMinimapEnabled ? '微图开' : '微图关'}';

    final data = _monthly(settings);
    final monthCost = data.monthCostByCurrency.formatted(
      preferred: settings.activeModelPricing?.currency,
    );
    final usageTag = data.monthTokens > 0
        ? ' · 本月 ${formatCompactTokens(data.monthTokens)}${monthCost.isEmpty ? '' : ' ($monthCost)'}'
        : '';
    final aiSubtitle = !settings.aiEnabled
        ? '已暂停$usageTag'
        : settings.isLlmConfigured
        ? '${settings.llmModel}$usageTag'
        : '未配置模型端点';
    final updateTag = ref.watch(appUpdateProvider.select((u) => u.badge));
    final cacheSubtitle = _logicalCacheBytes == null
        ? '200 MiB 上限 · 账号与退出'
        : '缓存 ${formatStorageBytes(_logicalCacheBytes!)} / 200 MiB · 退出登录';

    final query = _searchQuery.toLowerCase();

    _SettingsSearchTarget? matchFor(
      MeWorkspaceSection section,
      String title,
      String subtitle,
    ) {
      if (query.isEmpty) return null;
      for (final target in _kSearchTargets) {
        if (target.section != section) continue;
        if (target.subTabLabel.toLowerCase().contains(query) ||
            target.keywords.any((k) => k.toLowerCase().contains(query))) {
          return target;
        }
      }
      if (title.toLowerCase().contains(query) ||
          subtitle.toLowerCase().contains(query)) {
        return _kSearchTargets.firstWhere(
          (t) => t.section == section,
          orElse: () => _SettingsSearchTarget(
            section: section,
            subTabLabel: title,
            keywords: const <String>[],
          ),
        );
      }
      return null;
    }

    final items = <Widget>[];
    final ocr = ref.read(ocrServiceProvider);
    final semantic = ref.read(semanticServiceProvider);
    void addEntry({
      required Key key,
      required MeWorkspaceSection section,
      required IconData icon,
      required Color iconColor,
      required Color iconBg,
      required String title,
      required String subtitle,
    }) {
      final matched = matchFor(section, title, subtitle);
      if (query.isNotEmpty && matched == null) return;
      _MeMenuRow buildRow(String subtitleText, {double? progress}) =>
          _MeMenuRow(
            key: key,
            icon: icon,
            iconColor: iconColor,
            iconBg: iconBg,
            title: title,
            subtitle: subtitleText,
            progress: progress,
            subtitleMaxLines: section == MeWorkspaceSection.onDevice ? 2 : null,
            updateTag: section == MeWorkspaceSection.storage ? updateTag : null,
            matchedTag: matched?.subTabLabel,
            inbox: section == MeWorkspaceSection.alerts
                ? ref.read(inboxProvider)
                : null,
            selected: activeSection == section,
            onTap: () => _selectSection(
              section,
              appearanceTab: matched?.appearanceTab,
              aiTab: matched?.aiTab,
            ),
          );
      if (section == MeWorkspaceSection.onDevice) {
        items.add(
          ListenableBuilder(
            listenable: Listenable.merge([ocr, semantic]),
            builder: (context, _) => buildRow(
              [
                // One line unless both abilities have something to say.
                if (semantic.phase == SemanticPhase.off ||
                    ocr.enabled ||
                    ocr.downloading != null)
                  ocrMenuSubtitle(ocr),
                if (semantic.phase != SemanticPhase.off)
                  '语义搜索${semanticStatusSummary(semantic).label}',
              ].join(' · '),
              progress: ocr.downloading != null
                  ? ocr.progress
                  : semantic.downloading
                  ? semantic.downloadProgress
                  : null,
            ),
          ),
        );
        return;
      }
      items.add(buildRow(subtitle));
    }

    if (includeOverview) {
      addEntry(
        key: const Key('me_menu_overview'),
        section: MeWorkspaceSection.overview,
        icon: FLucideIcons.barChart2,
        iconColor: tokens.accentPrimary,
        iconBg: tokens.accentPrimarySoft,
        title: '阅读洞察',
        subtitle: _insights == null
            ? '热力图 · 24h 节律'
            : '累计 ${_insights!.totalThreadsRead} 帖 · ${_insights!.rhythmPersona}',
      );
      final counts = _collectionCounts;
      final favPart = counts.uncaughtFavoriteCount > 0
          ? '主题 ${counts.favoriteCount} (${counts.uncaughtFavoriteCount}新)'
          : '主题 ${counts.favoriteCount}';
      addEntry(
        key: const Key('me_menu_collections'),
        section: MeWorkspaceSection.collections,
        icon: FLucideIcons.bookmark,
        iconColor: tokens.accentPrimary,
        iconBg: tokens.accentPrimarySoft,
        title: '收藏',
        subtitle: '$favPart · 笔记 ${counts.noteCount}',
      );
      final myThreads = _activityCounts.threadCount;
      final myPosts = _activityCounts.postCount;
      final draftPart = _draftCount > 0 ? ' · 草稿 $_draftCount' : '';
      addEntry(
        key: const Key('me_menu_activity'),
        section: MeWorkspaceSection.activity,
        icon: FLucideIcons.penLine,
        iconColor: tokens.accentPrimary,
        iconBg: tokens.accentPrimarySoft,
        title: '发言',
        subtitle: (myThreads + myPosts) > 0
            ? '主题 $myThreads · 回帖 $myPosts$draftPart'
            : '已发主题 · 回帖${draftPart.isNotEmpty ? draftPart : ' · 本地草稿'}',
      );
      final totalThreadsRead = _insights?.totalThreadsRead ?? 0;
      final weekThreadsOpened = _insights?.weekThreadsOpened ?? 0;
      final inbox = ref.read(inboxProvider);
      addEntry(
        key: const Key('me_menu_inbox'),
        section: MeWorkspaceSection.alerts,
        icon: FLucideIcons.bell,
        iconColor: tokens.accentPrimary,
        iconBg: inbox.total > 0 ? tokens.accentPrimarySoft : tokens.bgSubtle,
        title: '提醒',
        subtitle: inbox.summary,
      );
      addEntry(
        key: const Key('me_menu_footprint'),
        section: MeWorkspaceSection.footprint,
        icon: FLucideIcons.history,
        iconColor: tokens.inkSecondary,
        iconBg: tokens.bgSubtle,
        title: '足迹',
        subtitle: weekThreadsOpened > 0
            ? '累计 $totalThreadsRead 帖 · 本周 $weekThreadsOpened 帖'
            : '累计 $totalThreadsRead 帖 · 本地阅读记录',
      );
    }
    addEntry(
      key: const Key('me_menu_appearance'),
      section: MeWorkspaceSection.appearance,
      icon: FLucideIcons.type,
      iconColor: tokens.accentPrimary,
      iconBg: tokens.accentPrimarySoft,
      title: '排印预览与阅读行为',
      subtitle: appearanceSubtitle,
    );
    addEntry(
      key: const Key('me_menu_on_device'),
      section: MeWorkspaceSection.onDevice,
      icon: FLucideIcons.cpu,
      iconColor: tokens.accentAi,
      iconBg: tokens.accentAiSoft,
      title: '端侧智能',
      subtitle: '图片识字 · 语义搜索 · 全程本机推理',
    );
    addEntry(
      key: const Key('me_menu_ai'),
      section: MeWorkspaceSection.ai,
      icon: FLucideIcons.sparkles,
      iconColor: tokens.accentAi,
      iconBg: tokens.accentAiSoft,
      title: 'AI 引擎、工坊与账本',
      subtitle: aiSubtitle,
    );
    addEntry(
      key: const Key('me_menu_storage'),
      section: MeWorkspaceSection.storage,
      icon: FLucideIcons.hardDrive,
      iconColor: updateTag == null
          ? tokens.inkSecondary
          : tokens.semanticPositive,
      iconBg: updateTag == null ? tokens.bgSubtle : tokens.semanticPositiveSoft,
      title: '应用与账号',
      subtitle: updateTag == null
          ? cacheSubtitle
          : '新版 $updateTag 待更新 · ${_logicalCacheBytes == null ? '缓存统计中…' : cacheSubtitle}',
    );
    if (debugVisible) {
      addEntry(
        key: const Key('me_menu_debug'),
        section: MeWorkspaceSection.debug,
        icon: FLucideIcons.activity,
        iconColor: tokens.accentAi,
        iconBg: tokens.accentAiSoft,
        title: '开发者调试',
        subtitle: settings.debugHudEnabled
            ? '实时 HUD 已开启 · 缓存 / 网络 / AI 沙盒'
            : '缓存 IR · 4D4Y 探针 · AI 沙盒 · 状态流',
      );
    }

    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        child: Text(
          '未找到包含「$_searchQuery」的设置项',
          style: type.metaMono.copyWith(color: tokens.inkMuted),
          textAlign: TextAlign.center,
        ),
      );
    }

    return Column(
      children: <Widget>[
        for (var i = 0; i < items.length; i++) ...<Widget>[
          if (i > 0) Divider(height: 1, color: tokens.borderSubtle),
          items[i],
        ],
      ],
    );
  }
}

class _QuickTileCard extends StatelessWidget {
  const _QuickTileCard({
    required this.kicker,
    required this.headline,
    required this.accent,
    required this.child,
    this.onTap,
    super.key,
  });

  final String kicker;
  final String headline;
  final Color accent;
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final content = DejavuSurface(
      padding: const EdgeInsets.all(11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                kicker,
                style: type.microCaps.copyWith(
                  fontSize: 9.5,
                  color: tokens.inkMuted,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                headline,
                style: type.metaMono.copyWith(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
    if (onTap == null) return content;
    return TactilePress(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
        child: content,
      ),
    );
  }
}

class _QuickStepChip extends StatelessWidget {
  const _QuickStepChip({
    required this.label,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Opacity(
      opacity: enabled ? 1.0 : 0.4,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
          decoration: BoxDecoration(
            color: tokens.bgSubtle,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
            border: Border.all(color: tokens.borderSubtle),
          ),
          child: Text(
            label,
            style: type.uiLabel.copyWith(
              fontFamily: DejavuFonts.serif,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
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
    this.matchedTag,
    this.updateTag,
    this.progress,
    this.subtitleMaxLines,
    super.key,
    this.inbox,
  });

  final IconData icon;
  final Color iconColor;
  final Color iconBg;
  final String title;
  final InboxState? inbox;
  final String subtitle;
  final double? progress;
  final int? subtitleMaxLines;
  final String? matchedTag, updateTag;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final row = ReminderEntry(
      onTap: onTap,
      inbox: inbox,
      inset: 0,
      child: InkWell(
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
                child: inbox == null
                    ? Icon(icon, size: 16, color: iconColor)
                    : Center(
                        child: ReminderBell(unread: inbox!.total > 0, size: 17),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Wrap(
                      spacing: 6,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          title,
                          style: type.uiLabel.copyWith(
                            color: (inbox?.total ?? 0) == 0
                                ? tokens.inkPrimary
                                : tokens.accentPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (updateTag != null) UpdateStamp('$updateTag 可用'),
                        if (matchedTag != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: iconBg,
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rPill,
                              ),
                            ),
                            child: Text(
                              '直达 · $matchedTag',
                              style: type.metaMono.copyWith(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                                color: iconColor,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: type.metaMono.copyWith(
                        fontSize: 11,
                        color: tokens.inkMuted,
                      ),
                      maxLines: subtitleMaxLines ?? (updateTag == null ? 1 : 2),
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (progress != null) ...[
                      const SizedBox(height: 5),
                      EditorialAiHairline(
                        key: const Key('me_menu_on_device_progress'),
                        phase: EditorialAiProgressPhase.tooling,
                        determinateProgress: progress,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                FLucideIcons.chevronRight,
                size: 16,
                color: selected ? tokens.inkPrimary : tokens.inkMuted,
              ),
            ],
          ),
        ),
      ),
    );
    if (updateTag == null) return row;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        row,
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          child: IgnorePointer(
            child: Center(
              child: Container(
                key: const Key('update_spine'),
                width: 3,
                height: 24,
                color: tokens.semanticPositive,
              ),
            ),
          ),
        ),
      ],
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
          style: type.metaMono.copyWith(fontSize: 10.5, color: tokens.inkMuted),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _MeAssetCard extends StatelessWidget {
  const _MeAssetCard({
    super.key,
    this.inbox,
    required this.iconWidget,
    required this.title,
    required this.countLabel,
    required this.subtitle,
    required this.accentColor,
    required this.onTap,
  });

  final Widget iconWidget;
  final String title;
  final InboxState? inbox;
  final String countLabel;
  final String subtitle;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return ReminderEntry(
      onTap: onTap,
      inbox: inbox,
      child: TactilePress(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
          child: DejavuSurface(
            padding: const EdgeInsets.fromLTRB(13, 12, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    iconWidget,
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.uiLabel.copyWith(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: (inbox?.total ?? 0) == 0
                              ? tokens.inkPrimary
                              : tokens.accentPrimary,
                        ),
                      ),
                    ),
                    Text(
                      countLabel,
                      style: type.metaMono.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: accentColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      FLucideIcons.chevronRight,
                      size: 13,
                      color: tokens.inkMuted,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
