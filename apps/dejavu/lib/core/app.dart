import 'dart:async';
import 'debug/debug_hud_overlay.dart';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:go_router/go_router.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../features/ai_studio/ai_task_companion_widgets.dart';
import '../features/ai_studio/intelligence_hub_page.dart';
import '../features/ai_studio/reader_memory_sheet.dart';
import '../features/ai_studio/thread_summary_panel.dart';
import '../features/auth/login_page.dart';
import '../features/collections/collections_page.dart';
import '../features/command_palette/command_palette_dialog.dart';
import '../features/command_palette/shortcuts_cheatsheet_dialog.dart';
import '../features/feed/feed_page.dart';
import '../features/feedback/editorial_error_recovery.dart';
import '../features/feedback/quick_feedback_popover.dart';
import '../features/profile/member_dossier_sheet.dart';
import '../features/reader/thread_reader_pane.dart';
import '../features/search/unified_search_sheet.dart';
import '../features/settings/settings_page.dart';
import '../features/settings/settings_subpages.dart';
import 'adaptive_shell.dart';
import 'app_update/app_update.dart';
import 'ai_task_orchestrator.dart';
import 'debug/debug_hub.dart';
import 'external_ai_handoff.dart';
import 'keyboard_shortcuts.dart';
import 'providers.dart';
import 'semantic/seed.dart';
import 'semantic_service.dart';

/// Root Dejavu application with three traditional Chinese themes
/// (`xuanPaper`, `songYan`, `xuanQi`), `forui` theme bridge, `GoRouter`
/// navigation, single-shot session-expiry redirect, and `AppLifecycleListener`.
class DejavuApp extends ConsumerStatefulWidget {
  const DejavuApp({
    super.key,
    this.startUpdates = false,
    this.initialLocation = '/login',
    this.enableWindowControls = true,
    this.aiSidePaneBuilder,
    this.intelligenceHubBuilder,
    this.settingsBuilder,
    this.onOpenCommandPalette,
    this.wrapRoot,
  });

  final bool startUpdates;
  final String initialLocation;
  final bool enableWindowControls;
  final Widget Function(BuildContext context, ThreadSelection selection)?
  aiSidePaneBuilder;
  final WidgetBuilder? intelligenceHubBuilder;
  final WidgetBuilder? settingsBuilder;
  final VoidCallback? onOpenCommandPalette;
  final Widget Function(BuildContext context, Widget child)? wrapRoot;

  @override
  ConsumerState<DejavuApp> createState() => _DejavuAppState();
}

class _HudNavigationObserver extends NavigatorObserver {
  _HudNavigationObserver({this.onTopRouteChanged});

  final void Function(Route<dynamic> topRoute)? onTopRouteChanged;
  final visible = ValueNotifier(false);
  bool _eligible = false;
  int _closingRoutes = 0;
  bool _disposed = false;

  static bool _supportsHud(Route<dynamic> route) =>
      const {'workspace', 'thread'}.contains(route.settings.name);

  void dispose() {
    _disposed = true;
    visible.dispose();
  }

  bool get hudRouteIsCurrent => _eligible && _closingRoutes == 0;

  // Navigator can change its top route while building the Router below the
  // HUD. Notify its ancestor after that build, and only across visibility
  // boundaries. Workspace-to-reader navigation never unmounts the capsule.
  void _syncVisibility() {
    if (visible.value != hudRouteIsCurrent) {
      scheduleMicrotask(() {
        if (!_disposed) visible.value = hudRouteIsCurrent;
      });
    }
  }

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    _eligible = _supportsHud(topRoute);
    _syncVisibility();
    final onChanged = onTopRouteChanged;
    if (onChanged != null) {
      scheduleMicrotask(() {
        if (!_disposed) onChanged(topRoute);
      });
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is TransitionRoute<dynamic> && !_supportsHud(route)) {
      _closingRoutes++;
      unawaited(
        route.completed.then((_) {
          _closingRoutes--;
          _syncVisibility();
        }),
      );
    }
  }
}

class _DejavuAppState extends ConsumerState<DejavuApp> {
  final GlobalKey<NavigatorState> _rootNavKey = GlobalKey<NavigatorState>();
  final _workspaceFeedNav = GlobalKey<NavigatorState>();
  late final GoRouter _router;
  late final AppLifecycleListener _lifecycleListener;
  late final ActiveReadFlusher _readFlusher;
  late final AiTaskNavigationHandle _aiNavHandle;
  StreamSubscription<SessionState>? _sessionSub;
  bool _handlingExpiry = false;
  bool _paletteOpen = false;
  bool _cheatsheetOpen = false;
  bool _unifiedSearchOpen = false;
  int _unifiedSearchOpenGen = 0;
  Route<void>? _unifiedSearchRoute;
  Route<dynamic>? _topNonPopupRoute;
  late final GlobalSearchLauncher _searchLauncher;
  late final ForumLinkNavigationHandle _linkNavHandle;
  bool? _lastUsesMasterDetail;
  bool _syncingLayoutRotation = false;
  ThreadSelection? _lastMobileThreadSelection;
  bool? _pendingUsesMasterDetail;
  void _openCommandPalette() {
    if (widget.onOpenCommandPalette != null) {
      widget.onOpenCommandPalette!();
      return;
    }
    final nav = _rootNavKey.currentState;
    final navContext = _rootNavKey.currentContext;
    if (nav == null || navContext == null) return;
    if (_paletteOpen) {
      nav.maybePop();
      return;
    }
    _paletteOpen = true;
    unawaited(
      CommandPaletteDialog.open(navContext).whenComplete(() {
        _paletteOpen = false;
      }),
    );
  }

  void _openUnifiedSearch({
    String initialQuery = '',
    bool startInRemote = false,
    bool startInAi = false,
    bool? initialIncludeRemote,
    String? initialAiArtifactId,
    LocalSearchCategory initialCategory = LocalSearchCategory.all,
    String? boardId,
    SemanticSeed? similarTo,
    ValueChanged<ThreadSelection>? onOpenThread,
  }) {
    final nav = _rootNavKey.currentState;
    final navContext = _rootNavKey.currentContext;
    if (nav == null || navContext == null) return;
    final searchOnTop = _unifiedSearchRoute?.isCurrent ?? false;
    if (_unifiedSearchOpen &&
        searchOnTop &&
        initialQuery.isEmpty &&
        !startInAi &&
        !startInRemote &&
        similarTo == null &&
        initialAiArtifactId == null) {
      nav.maybePop();
      return;
    }
    if (_unifiedSearchOpen && searchOnTop) {
      nav.pop();
    }
    final openGen = ++_unifiedSearchOpenGen;
    _unifiedSearchOpen = true;
    final initialTrack = startInAi
        ? UnifiedSearchTrack.ai
        : (startInRemote
              ? UnifiedSearchTrack.remote
              : UnifiedSearchTrack.local);
    final launchArgs = UnifiedSearchLaunchArgs(
      initialQuery: initialQuery,
      initialTrack: initialTrack,
      initialLocalCategory: initialCategory,
      initialBoardId: boardId,
      initialIncludeRemote: initialIncludeRemote,
      initialAiArtifactId: initialAiArtifactId,
      similarTo: similarTo,
    );
    final route = UnifiedSearchSurface.createRoute(
      navContext,
      onOpenThread: onOpenThread ?? _openThreadFromSearch,
      launchArgs: launchArgs,
    );
    _unifiedSearchRoute = route;
    unawaited(
      nav.push<void>(route).whenComplete(() {
        if (_unifiedSearchOpenGen == openGen) {
          _unifiedSearchOpen = false;
          _unifiedSearchRoute = null;
        }
      }),
    );
  }

  void _openSimilar(SemanticSeed seed, {ReaderHistoryEntry? from}) =>
      _openUnifiedSearch(
        similarTo: seed,
        onOpenThread: from == null
            ? null
            : (selection) =>
                  _openThreadViaForumLink(selection, pushOrigin: from),
      );

  void _pushMobileThread(ThreadSelection selection) {
    _lastMobileThreadSelection = selection;
    final nav = _rootNavKey.currentState;
    if (nav != null && (_unifiedSearchRoute?.isActive ?? false)) {
      // Push directly onto the root Navigator above the active mobile search
      // route so pressing Back returns cleanly to the preserved search page
      // (including nested thread -> thread hops started from search).
      unawaited(
        nav.push<void>(
          MaterialPageRoute<void>(
            settings: RouteSettings(
              name: 'thread',
              arguments: selection.threadId,
            ),
            builder: (ctx) => _buildMobileThreadRoute(ctx, selection),
          ),
        ),
      );
      return;
    }
    unawaited(_router.push('/thread/${selection.threadId}', extra: selection));
  }

  Widget _buildMobileThreadRoute(
    BuildContext context,
    ThreadSelection selection,
  ) {
    return HudRouteBackScope(
      child: Scaffold(
        body: ThreadReaderPane(
          selection: selection,
          isWide: false,
          onOpenMemberTopics: (source) =>
              _openMemberTopics(source, inDesktopPane: false),
          onOpenAppearanceSettings: (tab) =>
              _openMobileAppearanceSettings(context, tab),
          onOpenCollections: (intent) =>
              _openMobileCollections(context, intent),
          onBack: () {
            final nav = Navigator.of(context);
            if (nav.canPop()) {
              nav.pop();
            } else if (_router.canPop()) {
              _router.pop();
            } else {
              _router.go('/');
            }
          },
          onOpenAiSummary: () => _openMobileAiSheet(context, selection),
          onOpenAiQa: () => _openMobileAiSheet(
            context,
            selection,
            initialTab: AiStudioTab.qa,
          ),
          onAskFloor: (post) => _openMobileAiSheet(
            context,
            selection,
            initialTab: AiStudioTab.qa,
            focusedPost: post,
          ),
          onOpenThread: _pushMobileThread,
        ),
      ),
    );
  }

  void _openThreadFromSearch(ThreadSelection selection) {
    final navContext = _rootNavKey.currentContext;
    final isWide =
        navContext != null &&
        DejavuLayoutProfile.of(navContext).usesMasterDetail;
    if (isWide) {
      ref.read(readerHistoryStackProvider.notifier).clear();
      ref.read(selectedThreadProvider.notifier).select(selection);
      ref.read(activeNavTabProvider.notifier).set(0);
    } else {
      _pushMobileThread(selection);
    }
  }

  void _openThreadViaForumLink(
    ThreadSelection selection, {
    ReaderHistoryEntry? pushOrigin,
  }) {
    final navContext = _rootNavKey.currentContext;
    final isWide =
        navContext != null &&
        DejavuLayoutProfile.of(navContext).usesMasterDetail;
    if (isWide) {
      if (pushOrigin != null) {
        ref.read(readerHistoryStackProvider.notifier).push(pushOrigin);
      }
      ref.read(selectedThreadProvider.notifier).select(selection);
      ref.read(activeNavTabProvider.notifier).set(0);
    } else {
      _pushMobileThread(selection);
    }
  }

  void _openBoardViaForumLink(String boardId, {FeedSortMode? mode}) {
    _dismissTopModals();
    final catalog = ref.read(boardCatalogProvider);
    final board = catalog.boards.where((b) => b.id == boardId).firstOrNull;
    final rootId = board?.parentId != null ? catalog.rootOf(boardId) : boardId;
    ref.read(activeParentBoardProvider.notifier).set(rootId);
    if (board?.parentId != null) {
      ref.read(activeSubforumIdProvider.notifier).set(boardId);
      ref.read(activeSubforumNameProvider.notifier).set(board!.name);
    } else {
      ref.read(activeSubforumIdProvider.notifier).set(null);
      ref.read(activeSubforumNameProvider.notifier).set(null);
    }
    if (mode != null) {
      ref.read(activeFeedModeProvider.notifier).set(mode);
    }
    ref.read(activeNavTabProvider.notifier).set(0);
    ref.read(feedKeyboardHandleProvider).showBoard?.call();
    // Pop any pushed non-GoRouter routes (e.g. mobile collections/settings) and return to '/'.
    final nav = _rootNavKey.currentState;
    if (nav != null) {
      nav.popUntil((route) => route.isFirst);
    }
    final location = _currentRouteLocation();
    if (location != '/') {
      _router.go('/');
    }
  }

  void _navigateBackInReaderHistory() {
    final prev = ref.read(readerHistoryStackProvider.notifier).pop();
    if (prev == null) return;
    ref.read(selectedThreadProvider.notifier).select(prev.selection);
    ref.read(activeNavTabProvider.notifier).set(0);
  }

  void _openShortcutsCheatsheet() {
    final nav = _rootNavKey.currentState;
    final navContext = _rootNavKey.currentContext;
    if (nav == null || navContext == null) return;
    if (_cheatsheetOpen) {
      nav.maybePop();
      return;
    }
    _cheatsheetOpen = true;
    unawaited(
      ShortcutsCheatsheetDialog.open(navContext).whenComplete(() {
        _cheatsheetOpen = false;
      }),
    );
  }

  late final _hudRoutes = _HudNavigationObserver(
    onTopRouteChanged: _handleTopRouteChanged,
  );

  String? _activeMobileThreadId() {
    final top = _topNonPopupRoute;
    if (top != null) {
      if (top.settings.name == 'thread' && top.settings.arguments is String) {
        return top.settings.arguments! as String;
      }
      if (top.settings.name != 'thread') {
        return null;
      }
    }
    final location = _currentRouteLocation();
    if (location.startsWith('/thread/')) {
      return location.substring('/thread/'.length);
    }
    return null;
  }

  void _handleTopRouteChanged(Route<dynamic> topRoute) {
    if (!mounted) return;
    if (topRoute is PopupRoute) return;
    _topNonPopupRoute = topRoute;
    final threadId = _activeMobileThreadId();
    final onThread = threadId != null;
    final hub = ref.read(appDependenciesProvider).debugHub;
    final loc = _currentRouteLocation();
    hub.updateActiveContext(
      onThread
          ? hub.activeContext.copyWith(
              route: '/thread/$threadId',
              threadId: threadId,
            )
          : DiagnosticViewContext(
              route: loc.isEmpty ? '/' : loc,
              boardId: ref.read(activeParentBoardProvider),
            ),
    );
    ref
        .read(aiTaskOrchestratorProvider.notifier)
        .setThreadRouteState(
          onThreadRoute: onThread,
          mobileThreadId: threadId,
          sheetOpen:
              onThread && ref.read(mobileThreadAiSheetOpenProvider) == threadId,
        );
  }

  bool _hasModalOverlay() {
    if (_paletteOpen || _cheatsheetOpen) return true;
    if (_unifiedSearchOpen && (_unifiedSearchRoute?.isCurrent ?? false)) {
      return true;
    }
    return _rootNavKey.currentState?.canPop() ?? false;
  }

  String _currentRouteLocation() {
    final last = _router.routerDelegate.currentConfiguration.lastOrNull;
    if (last != null && last.matchedLocation.isNotEmpty) {
      return last.matchedLocation;
    }
    return _router.routeInformationProvider.value.uri.path;
  }

  bool _isOnWorkspace() => !_router.canPop() && _currentRouteLocation() == '/';

  void _dismissTopModals() {
    final nav = _rootNavKey.currentState;
    if (nav == null) return;
    nav.popUntil((route) => route is! PopupRoute);
  }

  void _returnToWorkspace() {
    _dismissTopModals();
    final nav = _rootNavKey.currentState;
    if (nav != null) {
      nav.popUntil((route) => route.isFirst);
    }
    while (_router.canPop()) {
      _router.pop();
    }
    if (_currentRouteLocation() != '/') {
      _router.go('/');
    }
  }

  void _navigateToAiTask(AiManagedTask task) {
    final navContext = _rootNavKey.currentContext;
    final isWide =
        navContext != null &&
        DejavuLayoutProfile.of(navContext).usesMasterDetail;
    ref.read(aiTaskOrchestratorProvider.notifier).markTaskRead(task.id);
    if (task.kind == AiTaskKind.memoryDream) {
      _dismissTopModals();
      final ctx = _rootNavKey.currentContext;
      if (ctx != null && mounted) unawaited(showReaderMemorySheet(ctx));
      return;
    }
    if (task.kind.isMemberProfileTask) {
      final uid = task.targetRoute.userId;
      if (uid == null || uid.isEmpty || navContext == null) return;
      final uname = task.targetRoute.username ?? 'UID $uid';
      _dismissTopModals();
      final ctx = _rootNavKey.currentContext;
      if (ctx == null || !mounted) return;
      unawaited(
        showMemberDossier(
          ctx,
          userId: uid,
          username: uname,
          initialTab: MemberDossierTab.aiProfile,
          onOpenThread: (selection) {
            if (isWide) {
              _returnToWorkspace();
              ref.read(activeNavTabProvider.notifier).set(0);
              ref.read(selectedThreadProvider.notifier).select(selection);
            } else {
              _pushMobileThread(selection);
            }
          },
          onOpenSettings: () {
            _returnToWorkspace();
            ref
                .read(meWorkspaceSectionProvider.notifier)
                .set(MeWorkspaceSection.ai);
            ref.read(activeNavTabProvider.notifier).set(2);
          },
        ),
      );
      return;
    }
    if (task.kind == AiTaskKind.imageReading) {
      final route = task.targetRoute;
      if (route.threadId == null || route.focusedPostId == null) return;
      _dismissTopModals();
      final selection = ThreadSelection(
        threadId: route.threadId!,
        locator: ContainingPost(route.focusedPostId!),
        spotlightOnEnter: true,
        spotlightIsAi: true,
      );
      if (isWide) {
        _returnToWorkspace();
        ref.read(activeNavTabProvider.notifier).set(0);
        ref.read(selectedThreadProvider.notifier).select(selection);
      } else if (_activeMobileThreadId() == route.threadId) {
        unawaited(
          ref
              .read(readerKeyboardHandleProvider)
              .locatePost
              ?.call(route.focusedPostId!, isAiCitation: true),
        );
      } else {
        _pushMobileThread(selection);
      }
      return;
    }
    if (task.kind.isThreadTask) {
      final tid = task.targetRoute.threadId;
      if (tid == null || tid.isEmpty) return;
      final selection = ThreadSelection(
        threadId: tid,
        locator: const PageNumber(1),
        initialTitle: task.targetRoute.threadTitle ?? task.title,
        boardId: task.targetRoute.boardId,
        openAiOnEnter: true,
      );
      if (isWide) {
        _returnToWorkspace();
        ref.read(activeNavTabProvider.notifier).set(0);
        ref.read(selectedThreadProvider.notifier).select(selection);
        ref
            .read(aiStudioLaunchIntentProvider.notifier)
            .set(
              AiStudioLaunchIntent(
                threadId: tid,
                startInQa: task.targetRoute.openQaTab,
                summaryMode: task.targetRoute.summaryMode,
              ),
            );
        ref.read(aiSidePaneOpenProvider.notifier).set(true);
      } else {
        final alreadyOnThread = _activeMobileThreadId() == tid;
        final sheetAlreadyOpen =
            ref.read(mobileThreadAiSheetOpenProvider) == tid;
        final mobileSelection = ThreadSelection(
          threadId: tid,
          locator: const PageNumber(1),
          initialTitle: task.targetRoute.threadTitle ?? task.title,
          boardId: task.targetRoute.boardId,
          openAiOnEnter: !alreadyOnThread,
        );
        if (alreadyOnThread) {
          if (!sheetAlreadyOpen) {
            _dismissTopModals();
            final ctx = _rootNavKey.currentContext;
            if (ctx != null && mounted) {
              _openMobileAiSheet(
                ctx,
                mobileSelection,
                initialTab: task.targetRoute.openQaTab
                    ? AiStudioTab.qa
                    : AiStudioTab.summary,
                initialSummaryMode: task.targetRoute.summaryMode,
              );
            }
          } else {
            ref
                .read(aiStudioLaunchIntentProvider.notifier)
                .set(
                  AiStudioLaunchIntent(
                    threadId: tid,
                    startInQa: task.targetRoute.openQaTab,
                    summaryMode: task.targetRoute.summaryMode,
                  ),
                );
          }
        } else {
          _dismissTopModals();
          ref
              .read(aiStudioLaunchIntentProvider.notifier)
              .set(
                AiStudioLaunchIntent(
                  threadId: tid,
                  startInQa: task.targetRoute.openQaTab,
                  summaryMode: task.targetRoute.summaryMode,
                ),
              );
          _pushMobileThread(mobileSelection);
        }
      }
      return;
    }

    // Global AI Search task -> re-open unified search directly on AI Search tab.
    if (task.kind.isAiSearchTask) {
      _dismissTopModals();
      final artifactId =
          task.resultArtifact?.id ?? task.targetRoute.searchArtifactId;
      _openUnifiedSearch(
        startInAi: true,
        initialAiArtifactId: artifactId,
        initialIncludeRemote: task.replayPayload?.includeRemoteForum,
      );
      return;
    }

    // Intelligence Hub task (Daily Chronicle / Daily Q&A)
    _returnToWorkspace();
    ref.read(mobileChromeHiddenProvider.notifier).set(false);
    if (task.targetRoute.dateKey != null) {
      ref.read(selectedHubDateProvider.notifier).set(task.targetRoute.dateKey!);
    }
    if (task.targetRoute.boardId != null &&
        task.targetRoute.boardId!.isNotEmpty) {
      ref
          .read(selectedHubBoardIdProvider.notifier)
          .set(task.targetRoute.boardId!);
    }
    ref.read(activeNavTabProvider.notifier).set(1);
    ref
        .read(aiTaskOrchestratorProvider.notifier)
        .setThreadRouteState(onThreadRoute: false);
  }

  void _openAiTaskQueueSheet() {
    final navContext = _rootNavKey.currentContext;
    if (navContext == null) return;
    unawaited(
      showAiTaskQueueSheet(navContext, onNavigateTask: _navigateToAiTask),
    );
  }

  @override
  void initState() {
    super.initState();
    _readFlusher = ref.read(activeReadFlusherProvider);
    _aiNavHandle = ref.read(aiTaskNavigationHandleProvider);
    _aiNavHandle.navigateToTask = _navigateToAiTask;
    _aiNavHandle.openQueueSheet = _openAiTaskQueueSheet;
    _searchLauncher = ref.read(globalSearchLauncherProvider);
    _searchLauncher.openSearch = _openUnifiedSearch;
    _searchLauncher.openSimilar = _openSimilar;
    _linkNavHandle = ref.read(forumLinkNavigationHandleProvider);
    _linkNavHandle.openThread = _openThreadViaForumLink;
    _linkNavHandle.openBoard = _openBoardViaForumLink;
    _linkNavHandle.openMemberTopics = (source) {
      final navContext = _rootNavKey.currentContext;
      final isWide =
          navContext != null &&
          DejavuLayoutProfile.of(navContext).usesMasterDetail;
      _openMemberTopics(source, inDesktopPane: isWide);
    };
    _linkNavHandle.navigateBackInReaderHistory = _navigateBackInReaderHistory;
    // Touch orchestrator early so native Android callbacks & interrupted drafts bind on launch.
    ref.read(aiTaskOrchestratorProvider);
    final settings = ref.read(appSettingsProvider.notifier);
    if (settings.legacyAiUserInterests.trim().isNotEmpty) {
      unawaited(
        loadReaderMemoryProfileWithMigration(
          store: ref.read(livingArtifactStoreProvider),
          siteId: ref.read(forumRepositoryProvider).siteId,
          settingsController: settings,
        ),
      );
    }
    _router = GoRouter(
      navigatorKey: _rootNavKey,
      observers: [_hudRoutes],
      initialLocation: widget.initialLocation,
      routes: <RouteBase>[
        GoRoute(
          path: '/login',
          builder: (context, state) {
            final expired = state.uri.queryParameters['expired'] == '1';
            return LoginPage(
              sessionExpired: expired,
              onAuthenticated: () {
                _handlingExpiry = false;
                _router.go('/');
              },
            );
          },
        ),
        GoRoute(
          path: '/',
          name: 'workspace',
          builder: (context, state) => HudRouteBackScope(
            child: widget.startUpdates
                ? UpdateStartup(child: _buildWorkspace(context))
                : _buildWorkspace(context),
          ),
        ),
        GoRoute(
          path: '/members/:uid/threads',
          builder: (context, state) {
            final uid = state.pathParameters['uid']!;
            final extra = state.extra;
            final member = extra is MemberTopics && extra.userId == uid
                ? extra
                : (userId: uid, username: 'UID $uid', searchPath: null);
            return Scaffold(
              body: _feedPane(
                false,
                member: member,
                onBack: () {
                  if (_router.canPop()) {
                    _router.pop();
                  } else {
                    _router.go('/');
                  }
                },
              ),
            );
          },
        ),
        GoRoute(
          path: '/thread/:id',
          name: 'thread',
          builder: (context, state) {
            final id = state.pathParameters['id'] ?? '';
            final extra = state.extra;
            final selection = extra is ThreadSelection
                ? extra
                : ThreadSelection(threadId: id, locator: const PageNumber(1));
            _lastMobileThreadSelection = selection;
            return _buildMobileThreadRoute(context, selection);
          },
        ),
      ],
    );
    final deps = ref.read(appDependenciesProvider);
    editorialErrorRecoveryFeedbackHost = (errCtx, record) {
      final hostCtx = _rootNavKey.currentContext ?? errCtx;
      unawaited(
        showEditorialQuickFeedback(
          hostCtx,
          launch: FeedbackLaunchContext(
            initialSymptom: '页面白屏/崩溃',
            primaryError: record,
          ),
        ),
      );
    };
    editorialErrorRecoveryThreadUriBuilder = deps.adapter.threadWebUri;
    final network = deps.networkPolicy;
    if (widget.startUpdates) {
      // Starts background indexing for readers who enabled semantic search.
      unawaited(
        WidgetsBinding.instance.waitUntilFirstFrameRasterized.then((_) {
          if (mounted) ref.read(semanticServiceProvider);
        }),
      );
    }
    _lifecycleListener = AppLifecycleListener(
      onResume: () {
        unawaited(network.refresh());
        unawaited(ref.read(appUpdateProvider).onResume());
        unawaited(ref.read(externalAiHandoffProvider.notifier).onAppResumed());
        unawaited(ref.read(aiTaskOrchestratorProvider.notifier).onAppResumed());
      },
      onInactive: () => unawaited(_readFlusher.flushNow(pauseSession: true)),
      onPause: () {
        unawaited(_readFlusher.flushNow(pauseSession: true));
        unawaited(
          ref.read(aiTaskOrchestratorProvider.notifier).onAppBackgrounded(),
        );
      },
      onHide: () {
        unawaited(_readFlusher.flushNow(pauseSession: true));
        unawaited(
          ref.read(aiTaskOrchestratorProvider.notifier).onAppBackgrounded(),
        );
      },
      onDetach: () => unawaited(_readFlusher.flushNow(pauseSession: true)),
    );

    final adapter = ref.read(forumAdapterProvider);
    _sessionSub = adapter.sessionChanges.listen((state) {
      if (state == SessionState.expired && !_handlingExpiry) {
        _handlingExpiry = true;
        ref.read(currentSessionProvider.notifier).invalidateRestore();
        ref.read(boardLatestSnapshotsProvider).clear();
        unawaited(_readFlusher.flushNow());
        // A first-time visitor already on the login page has no session to lose.
        if (_router.routeInformationProvider.value.uri.path != '/login' ||
            ref.read(currentSessionProvider) != null) {
          _router.go('/login?expired=1');
        }
      } else if (state == SessionState.authenticated) {
        _handlingExpiry = false;
      }
    });
    // Login owns the startup race. Direct routes still need an identity.
    final initialPath = Uri.parse(widget.initialLocation).path;
    if (initialPath != '/login' && ref.read(currentSessionProvider) == null) {
      final entry = initialPath == '/' && adapter is EntryForumAdapter
          ? deps.repository.openEntry(ref.read(activeParentBoardProvider))
          : null;
      ref.read(currentSessionProvider.notifier).restore(entry: entry).ignore();
    }
  }

  @override
  void dispose() {
    editorialErrorRecoveryFeedbackHost = null;
    editorialErrorRecoveryThreadUriBuilder = null;
    if (_aiNavHandle.navigateToTask == _navigateToAiTask) {
      _aiNavHandle.navigateToTask = null;
      _aiNavHandle.openQueueSheet = null;
    }
    if (_searchLauncher.openSearch == _openUnifiedSearch) {
      _searchLauncher.openSearch = null;
      _searchLauncher.openSimilar = null;
    }
    if (_linkNavHandle.openThread == _openThreadViaForumLink) {
      _linkNavHandle.openThread = null;
      _linkNavHandle.openBoard = null;
      _linkNavHandle.openMemberTopics = null;
      _linkNavHandle.navigateBackInReaderHistory = null;
    }
    unawaited(_sessionSub?.cancel());
    _lifecycleListener.dispose();
    _router.dispose();
    _hudRoutes.dispose();
    super.dispose();
  }

  Widget _feedPane(bool isWide, {MemberTopics? member, VoidCallback? onBack}) =>
      EditorialFeedPane(
        memberTopics: member,
        onExitMemberTopics: onBack,
        isWide: isWide,
        onScrollChromeVisibilityChanged: isWide || member != null
            ? null
            : (hide) => ref.read(mobileChromeHiddenProvider.notifier).set(hide),
        onOpenThread: (selection) {
          if (isWide) {
            ref.read(readerHistoryStackProvider.notifier).clear();
            ref.read(selectedThreadProvider.notifier).select(selection);
            if (selection.openAiOnEnter) {
              ref
                  .read(aiStudioLaunchIntentProvider.notifier)
                  .set(
                    AiStudioLaunchIntent(
                      threadId: selection.threadId,
                      startInQa: false,
                    ),
                  );
              ref.read(aiSidePaneOpenProvider.notifier).set(true);
            }
          } else {
            _pushMobileThread(selection);
          }
        },
      );

  Widget _workspaceFeedRoute(
    BuildContext context, {
    MemberTopics? member,
    VoidCallback? onBack,
  }) => _feedPane(
    DejavuLayoutProfile.of(context).usesMasterDetail,
    member: member,
    onBack: onBack,
  );

  void _openMobileAppearanceSettings(
    BuildContext context,
    AppearanceSettingsTab tab,
  ) {
    ref.read(appearanceSettingsTabProvider.notifier).set(tab);
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => EditorialSettingsSubpageScaffold(
            kicker: 'TYPOGRAPHY & BEHAVIOR',
            title: '排印预览与阅读行为',
            scrollable: false,
            child: AppearanceSettingsPanel(fillViewport: true, initialTab: tab),
          ),
        ),
      ),
    );
  }

  void _openMobileCollections(
    BuildContext context,
    CollectionsLaunchIntent intent,
  ) {
    ref.read(collectionsLaunchIntentProvider.notifier).set(intent);
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (routeCtx) => Scaffold(
            body: CollectionsPage(
              onBack: () => Navigator.of(routeCtx).maybePop(),
              onOpenThread: _pushMobileThread,
            ),
          ),
        ),
      ),
    );
  }

  void _openMemberTopics(MemberTopics member, {required bool inDesktopPane}) {
    final desktopNav = _workspaceFeedNav.currentState;
    if (inDesktopPane && desktopNav != null) {
      unawaited(
        desktopNav.push<void>(
          MaterialPageRoute<void>(
            builder: (ctx) => _workspaceFeedRoute(
              ctx,
              member: member,
              onBack: desktopNav.pop,
            ),
          ),
        ),
      );
      return;
    }
    final nav = _rootNavKey.currentState;
    if (nav != null && (_unifiedSearchRoute?.isActive ?? false)) {
      unawaited(
        nav.push<void>(
          MaterialPageRoute<void>(
            builder: (ctx) => Scaffold(
              body: _feedPane(
                false,
                member: member,
                onBack: () {
                  final localNav = Navigator.of(ctx);
                  if (localNav.canPop()) {
                    localNav.pop();
                  } else {
                    _router.go('/');
                  }
                },
              ),
            ),
          ),
        ),
      );
      return;
    }
    unawaited(_router.push('/members/${member.userId}/threads', extra: member));
  }

  Widget _buildWorkspace(BuildContext context) {
    return AdaptiveWorkspaceShell(
      enableWindowControls: widget.enableWindowControls,
      onOpenCommandPalette: _openCommandPalette,
      onOpenUnifiedSearch: _openUnifiedSearch,
      onOpenShortcutsCheatsheet: _openShortcutsCheatsheet,
      onMobileOpenThread: (selection) {
        unawaited(
          _router.push('/thread/${selection.threadId}', extra: selection),
        );
      },
      feedBuilder: (ctx, isWide) => Consumer(
        builder: (context, ref, child) => NavigatorPopHandler<void>(
          onPopWithResult: ref.watch(hudHandlesBackProvider)
              ? null
              : (_) {
                  final nav = _workspaceFeedNav.currentState;
                  if (nav != null && nav.canPop()) nav.pop();
                },
          child: child!,
        ),
        child: Navigator(
          key: _workspaceFeedNav,
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            builder: (ctx) => _workspaceFeedRoute(ctx),
          ),
        ),
      ),
      readerBuilder: (ctx, selection) => ThreadReaderPane(
        key: ValueKey<String>('reader_${selection.threadId}'),
        selection: selection,
        isWide: true,
        onOpenMemberTopics: (source) =>
            _openMemberTopics(source, inDesktopPane: true),
        onOpenAppearanceSettings: (tab) {
          ref.read(appearanceSettingsTabProvider.notifier).set(tab);
          ref
              .read(meWorkspaceSectionProvider.notifier)
              .set(MeWorkspaceSection.appearance);
          ref.read(activeNavTabProvider.notifier).set(2);
        },
        onOpenCollections: (intent) {
          ref.read(collectionsLaunchIntentProvider.notifier).set(intent);
          ref
              .read(meWorkspaceSectionProvider.notifier)
              .set(MeWorkspaceSection.collections);
          ref.read(activeNavTabProvider.notifier).set(2);
        },
        onToggleAiSummary: () =>
            ref.read(aiSidePaneOpenProvider.notifier).toggle(),
        onOpenAiSummary: () {
          ref
              .read(aiStudioLaunchIntentProvider.notifier)
              .set(
                AiStudioLaunchIntent(
                  threadId: selection.threadId,
                  startInQa: false,
                ),
              );
          ref.read(aiSidePaneOpenProvider.notifier).set(true);
        },
        onOpenAiQa: () {
          // Preserve image and selection handoffs when opening the QA tab.
          final pending = ref.read(aiStudioLaunchIntentProvider);
          if (pending?.threadId == selection.threadId &&
              (pending?.focusedImage != null ||
                  pending?.prefilledQuestion != null)) {
            ref.read(aiSidePaneOpenProvider.notifier).set(true);
            return;
          }
          ref
              .read(aiStudioLaunchIntentProvider.notifier)
              .set(
                AiStudioLaunchIntent(
                  threadId: selection.threadId,
                  startInQa: true,
                ),
              );
          ref.read(aiSidePaneOpenProvider.notifier).set(true);
        },
        onAskFloor: (post) {
          unawaited(_launchAskFloor(selection, post));
        },
        onOpenThread: (next) {
          ref.read(selectedThreadProvider.notifier).select(next);
        },
      ),
      aiSidePaneBuilder: (ctx, selection) {
        if (widget.aiSidePaneBuilder != null) {
          return widget.aiSidePaneBuilder!(ctx, selection);
        }
        return ThreadSummaryPanel(
          key: ValueKey<String>('ai_${selection.threadId}'),
          selection: selection,
          onLocatePost: (postId) => unawaited(
            ref
                .read(readerKeyboardHandleProvider)
                .locatePost
                ?.call(postId, isAiCitation: true),
          ),
          onOpenSettings: () {
            ref
                .read(meWorkspaceSectionProvider.notifier)
                .set(MeWorkspaceSection.ai);
            ref.read(activeNavTabProvider.notifier).set(2);
          },
          onClose: () => ref.read(aiSidePaneOpenProvider.notifier).set(false),
        );
      },
      intelligenceHubBuilder: (ctx) {
        if (widget.intelligenceHubBuilder != null) {
          return widget.intelligenceHubBuilder!(ctx);
        }
        return IntelligenceHubPage(
          onOpenThread: (selection) {
            final isWide = DejavuLayoutProfile.of(ctx).usesMasterDetail;
            if (isWide) {
              ref.read(selectedThreadProvider.notifier).select(selection);
              ref.read(activeNavTabProvider.notifier).set(0);
            } else {
              _pushMobileThread(selection);
            }
          },
          onOpenSettings: () {
            ref
                .read(meWorkspaceSectionProvider.notifier)
                .set(MeWorkspaceSection.ai);
            ref.read(activeNavTabProvider.notifier).set(2);
          },
        );
      },
      settingsBuilder: (ctx) {
        if (widget.settingsBuilder != null) {
          return widget.settingsBuilder!(ctx);
        }
        return SettingsPage(
          onOpenThread: (selection) {
            final isWide = DejavuLayoutProfile.of(ctx).usesMasterDetail;
            if (isWide) {
              ref.read(selectedThreadProvider.notifier).select(selection);
              ref.read(activeNavTabProvider.notifier).set(0);
            } else {
              _pushMobileThread(selection);
            }
          },
          onLoggedOut: () {
            ref.read(boardLatestSnapshotsProvider).clear();
            ref.read(selectedThreadProvider.notifier).select(null);
            _router.go('/login');
          },
        );
      },
    );
  }

  Future<String> _resolveFloorExplainQuestion(
    ThreadSelection selection,
    Post post,
  ) async {
    final prompts = ref
        .read(boardIntelligenceProvider)
        .prompts(store: ref.read(promptOverrideStoreProvider));
    final boardName = ref.read(boardCatalogProvider).label(selection.boardId);
    final resolved = await prompts.resolveInstruction(
      AiPromptKey.floorExplainQuestion,
      variables: {
        'board_name': boardName,
        'floor': post.floor != null ? '#${post.floor}' : '',
        'author_name': post.authorName,
      },
    );
    return resolved.isNotEmpty ? resolved : '请解读该楼层的核心观点与事实依据';
  }

  Future<void> _launchAskFloor(ThreadSelection selection, Post post) async {
    final target = ref.read(aiStudioLaunchIntentProvider)?.focusedImage;
    if (target?.threadId == selection.threadId && target?.postId == post.id) {
      ref.read(aiSidePaneOpenProvider.notifier).set(true);
      return;
    }
    final question = await _resolveFloorExplainQuestion(selection, post);
    if (!mounted) return;
    ref
        .read(aiStudioLaunchIntentProvider.notifier)
        .set(
          AiStudioLaunchIntent(
            threadId: selection.threadId,
            startInQa: true,
            focusedPostId: post.id,
            focusedFloor: post.floor,
            prefilledQuestion: question,
          ),
        );
    ref.read(aiSidePaneOpenProvider.notifier).set(true);
  }

  void _openMobileAiSheet(
    BuildContext context,
    ThreadSelection selection, {
    AiStudioTab initialTab = AiStudioTab.summary,
    SummaryMode? initialSummaryMode,
    Post? focusedPost,
  }) {
    unawaited(
      _openMobileAiSheetAsync(
        context,
        selection,
        initialTab: initialTab,
        initialSummaryMode: initialSummaryMode,
        focusedPost: focusedPost,
      ),
    );
  }

  Future<void> _openMobileAiSheetAsync(
    BuildContext context,
    ThreadSelection selection, {
    AiStudioTab initialTab = AiStudioTab.summary,
    SummaryMode? initialSummaryMode,
    Post? focusedPost,
  }) async {
    final focus = ref.read(aiStudioLaunchIntentProvider)?.focusedImage;
    final fromImage =
        focus != null &&
        focus.threadId == selection.threadId &&
        (focusedPost == null || focus.postId == focusedPost.id);
    final initialQuestion = focusedPost != null && !fromImage
        ? await _resolveFloorExplainQuestion(selection, focusedPost)
        : null;
    if (!context.mounted) return;
    final tokens = DejavuThemeTokens.of(context);
    ref.read(mobileThreadAiSheetOpenProvider.notifier).set(selection.threadId);
    ref
        .read(aiTaskOrchestratorProvider.notifier)
        .updateActiveViewContext(
          AiActiveViewContext(
            navTab: 0,
            onThreadRoute: true,
            activeThreadId: selection.threadId,
            threadStudioOpen: true,
          ),
        );
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) {
          final keyboardBottom = MediaQuery.viewInsetsOf(ctx).bottom;
          final screenHeight = MediaQuery.sizeOf(ctx).height;
          final availableHeight = (screenHeight - keyboardBottom).clamp(
            220.0,
            screenHeight,
          );
          return Padding(
            padding: EdgeInsets.only(bottom: keyboardBottom),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: availableHeight * 0.94),
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(DejavuThemeTokens.rLg),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: tokens.bgSurface,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(DejavuThemeTokens.rLg),
                    ),
                    border: Border(
                      top: BorderSide(
                        color: tokens.isDark
                            ? tokens.borderStrong
                            : tokens.borderSubtle,
                      ),
                    ),
                  ),
                  child: DraggableScrollableSheet(
                    // Leave room for the film strip above a scaled composer.
                    initialChildSize: keyboardBottom > 0
                        ? 0.92
                        : fromImage
                        ? 0.84
                        : 0.68,
                    minChildSize: 0.40,
                    maxChildSize: 0.92,
                    expand: false,
                    builder: (context, controller) {
                      final panel = widget.aiSidePaneBuilder != null
                          ? widget.aiSidePaneBuilder!(context, selection)
                          : ThreadSummaryPanel(
                              selection: selection,
                              scrollController: controller,
                              initialTab: initialTab,
                              initialSummaryMode: initialSummaryMode,
                              initialFocusedPostId: focusedPost?.id,
                              initialFocusedFloor: focusedPost?.floor,
                              initialQuestion: initialQuestion,
                              onLocatePost: (postId) {
                                Navigator.of(ctx).pop();
                                unawaited(
                                  ref
                                      .read(readerKeyboardHandleProvider)
                                      .locatePost
                                      ?.call(postId, isAiCitation: true),
                                );
                              },
                              onOpenSettings: () {
                                Navigator.of(ctx).pop();
                                _returnToWorkspace();
                                ref
                                    .read(meWorkspaceSectionProvider.notifier)
                                    .set(MeWorkspaceSection.ai);
                                ref.read(activeNavTabProvider.notifier).set(2);
                              },
                              onClose: () => Navigator.of(ctx).pop(),
                            );
                      return Column(
                        children: <Widget>[
                          Container(
                            color: tokens.bgSurface,
                            padding: const EdgeInsets.only(top: 10, bottom: 2),
                            child: Center(
                              child: Container(
                                width: 36,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: tokens.borderStrong,
                                  borderRadius: BorderRadius.circular(
                                    DejavuThemeTokens.rPill,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Expanded(child: panel),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          );
        },
      ).whenComplete(() {
        if (!mounted) return;
        if (ref.read(mobileThreadAiSheetOpenProvider) == selection.threadId) {
          ref.read(mobileThreadAiSheetOpenProvider.notifier).set(null);
        }
        final activeTid = _activeMobileThreadId();
        final onThread = activeTid != null;
        ref
            .read(aiTaskOrchestratorProvider.notifier)
            .setThreadRouteState(
              onThreadRoute: onThread,
              mobileThreadId: activeTid ?? selection.threadId,
              sheetOpen: false,
            );
      }),
    );
  }

  /// Bidirectional portrait <-> landscape route synchronization for touch
  /// devices crossing the [DejavuLayoutProfile.usesMasterDetail] boundary.
  void _syncRotationState({
    required bool fromMasterDetail,
    required bool toMasterDetail,
  }) {
    if (!mounted) {
      _syncingLayoutRotation = false;
      return;
    }
    try {
      final loc = _currentRouteLocation();
      if (loc.startsWith('/login')) return;

      if (!fromMasterDetail && toMasterDetail) {
        // Portrait -> Landscape: migrate active mobile /thread/:id route into
        // dual-pane selectedThreadProvider, preserving exact floor position.
        final activeTid = _activeMobileThreadId();
        if (activeTid == null) return;
        final liveSnap = _readFlusher.snapshotActiveSelection();
        unawaited(_readFlusher.flushNow());
        final syncSelection =
            (liveSnap != null && liveSnap.threadId == activeTid)
            ? liveSnap
            : (_lastMobileThreadSelection?.threadId == activeTid
                  ? _lastMobileThreadSelection!
                  : ThreadSelection(
                      threadId: activeTid,
                      locator: const PageNumber(1),
                    ));
        ref.read(readerHistoryStackProvider.notifier).clear();
        ref.read(selectedThreadProvider.notifier).select(syncSelection);
        ref.read(activeNavTabProvider.notifier).set(0);
        ref.read(mobileChromeHiddenProvider.notifier).set(false);
        _dismissTopModals();
        _rootNavKey.currentState?.popUntil((route) => route.isFirst);
        _router.go('/');
      } else if (fromMasterDetail && !toMasterDetail) {
        // Landscape -> Portrait: reset landscape-only focus/AI drawer states
        // and push /thread/:id if actively reading in Tab 0 so user is never
        // kicked back to the board list.
        ref.read(readerHistoryStackProvider.notifier).clear();
        ref.read(readerFocusExpandedProvider.notifier).set(false);
        if (ref.read(aiSidePaneOpenProvider)) {
          ref.read(aiSidePaneOpenProvider.notifier).set(false);
        }
        _dismissTopModals();
        final hasImperativePageOnTop =
            _rootNavKey.currentState?.canPop() ?? false;
        final activeTab = ref.read(activeNavTabProvider);
        final sel = ref.read(selectedThreadProvider);
        if (activeTab == 0 &&
            sel != null &&
            _activeMobileThreadId() == null &&
            _isOnWorkspace() &&
            !hasImperativePageOnTop) {
          final liveSnap = _readFlusher.snapshotActiveSelection();
          unawaited(_readFlusher.flushNow());
          final syncSelection =
              (liveSnap != null && liveSnap.threadId == sel.threadId)
              ? liveSnap
              : sel;
          _lastMobileThreadSelection = syncSelection;
          unawaited(
            _router.push(
              '/thread/${syncSelection.threadId}',
              extra: syncSelection,
            ),
          );
        }
      }
    } finally {
      _syncingLayoutRotation = false;
      final pending = _pendingUsesMasterDetail;
      _pendingUsesMasterDetail = null;
      if (mounted &&
          pending != null &&
          _lastUsesMasterDetail != null &&
          pending != _lastUsesMasterDetail) {
        final prev = _lastUsesMasterDetail!;
        _lastUsesMasterDetail = pending;
        _syncingLayoutRotation = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _syncRotationState(fromMasterDetail: prev, toMasterDetail: pending);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    final themeMode = switch (settings.themePreference) {
      DejavuThemePreference.system => ThemeMode.system,
      DejavuThemePreference.xuanPaper => ThemeMode.light,
      DejavuThemePreference.songYan ||
      DejavuThemePreference.xuanQi => ThemeMode.dark,
    };
    final darkTokens = settings.themePreference == DejavuThemePreference.songYan
        ? DejavuThemeTokens.songYan
        : DejavuThemeTokens.xuanQi;

    final isDesktop = DejavuMotion.isDesktopPlatform();
    final lightMaterial = DejavuThemeFactory.materialTheme(
      DejavuThemeTokens.xuanPaper,
      bodyFontSize: settings.bodyFontSize,
      readingRhythm: settings.readingRhythm,
      useSerifHeadings: settings.useSerifHeadings,
      compactDesktop: isDesktop,
    );
    final darkMaterial = DejavuThemeFactory.materialTheme(
      darkTokens,
      bodyFontSize: settings.bodyFontSize,
      readingRhythm: settings.readingRhythm,
      useSerifHeadings: settings.useSerifHeadings,
      compactDesktop: isDesktop,
    );

    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: 'DÉJÀ VU',
      theme: lightMaterial,
      darkTheme: darkMaterial,
      themeMode: themeMode,
      routerConfig: _router,
      builder: (context, child) {
        final tokens = DejavuThemeTokens.of(context);
        final profile = DejavuLayoutProfile.of(context);
        final usesMasterDetail = profile.usesMasterDetail;
        if (!profile.isDesktopPlatform) {
          if (_syncingLayoutRotation) {
            _pendingUsesMasterDetail = usesMasterDetail;
          } else if (_lastUsesMasterDetail != null &&
              _lastUsesMasterDetail != usesMasterDetail) {
            final prev = _lastUsesMasterDetail!;
            _lastUsesMasterDetail = usesMasterDetail;
            _syncingLayoutRotation = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _syncRotationState(
                fromMasterDetail: prev,
                toMasterDetail: usesMasterDetail,
              );
            });
          } else {
            _lastUsesMasterDetail ??= usesMasterDetail;
          }
        } else {
          _lastUsesMasterDetail = usesMasterDetail;
          _pendingUsesMasterDetail = null;
        }
        final fTheme = DejavuThemeFactory.foruiTheme(
          tokens,
          isTouch: !profile.isDesktopPlatform,
        );
        Widget content = FTheme(
          data: fTheme,
          child: DejavuKeyboardShortcutsLayer(
            onOpenCommandPalette: _openCommandPalette,
            onOpenUnifiedSearch: _openUnifiedSearch,
            onOpenShortcutsCheatsheet: _openShortcutsCheatsheet,
            hasModalOverlay: _hasModalOverlay,
            hudRouteIsCurrent: () => _hudRoutes.hudRouteIsCurrent,
            exitAuthorFeed: () {
              final nav = _workspaceFeedNav.currentState;
              if (nav == null || !nav.canPop()) return false;
              nav.pop();
              return true;
            },
            onDismissModal: () => _rootNavKey.currentState?.maybePop(),
            isCheatsheetOpen: () => _cheatsheetOpen,
            isOnWorkspace: _isOnWorkspace,
            child: ValueListenableBuilder<bool>(
              valueListenable: _hudRoutes.visible,
              child: child,
              builder: (context, visible, navigator) => DebugHudOverlay(
                visible: visible,
                onOpen: () {
                  if (!_isOnWorkspace()) _router.go('/');
                },
                child: navigator ?? const SizedBox.shrink(),
              ),
            ),
          ),
        );
        if (widget.wrapRoot != null) {
          content = widget.wrapRoot!(context, content);
        }
        return content;
      },
    );
  }
}
