import 'dart:async';
import 'dart:math' as math;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai_task_orchestrator.dart';
import '../../core/forum_link_router.dart';
import '../../core/providers.dart';
import '../../core/semantic/seed.dart';
import '../../core/semantic_service.dart';
import '../../core/settings_state.dart';
import '../ai_studio/ai_studio_ui_bridge.dart';
import '../ai_studio/ai_task_companion_widgets.dart';
import '../collections/archive_toolbar_widgets.dart';
import '../feed/feed_row.dart';
import '../reader/image_reading_widgets.dart';
import '../settings/semantic_enable_sheet.dart';
import 'ai_search_track_view.dart';
import 'contextual_find_bar.dart';
import 'similar_search.dart';

/// Active track in the Three-Track Unified Search surface (micro-plan A3).
/// Strict order: `local` (本地即时) | `ai` (AI 搜索) | `remote` (4D4Y 论坛).
enum UnifiedSearchTrack { local, ai, remote }

/// Launch parameters when opening [UnifiedSearchSurface] from a top bar,
/// keyboard shortcut, Intelligence Hub ("✦ AI 搜索 ↗"), or contextual find-bar
/// promotion ("全站搜 ↗").
final class UnifiedSearchLaunchArgs {
  const UnifiedSearchLaunchArgs({
    this.initialQuery = '',
    this.initialTrack = UnifiedSearchTrack.local,
    this.initialLocalCategory = LocalSearchCategory.all,
    this.initialBoardId,
    this.initialRemoteType = ForumSearchType.title,
    this.autoTriggerRemote = false,
    this.initialIncludeRemote,
    this.initialAiArtifactId,
    this.autoTriggerAi = false,
    this.similarTo,
  });

  final String initialQuery;
  final UnifiedSearchTrack initialTrack;
  final LocalSearchCategory initialLocalCategory;
  final String? initialBoardId;
  final ForumSearchType initialRemoteType;
  final bool autoTriggerRemote;
  final bool? initialIncludeRemote;
  final String? initialAiArtifactId;
  final bool autoTriggerAi;

  /// Lists what is like this instead of what matches words.
  final SemanticSeed? similarTo;
}

/// Three-Track Unified Search surface (micro-plan A3 · zero double-input):
/// - Track 1 (`本地即时 · 0ms`): zero-network SQLite FTS5 trigram + hybrid short-term
///   search across all 6 local assets (缓存正文 / 朱批划线与笔记 / 缓存主题 / 主题收藏 /
///   阅读足迹 / AI 摘要与活档案). Bottom bridge card offers `[搜论坛]` + `[✦ AI 查证]`.
/// - Track 2 (`AI 搜索 · Agent`, center): top bar collapses to a compact session header
///   with `2px EditorialAiHairline`; all first questions and multi-turn follow-ups live in
///   the bottom dual-row composer with M1 `AiEffortSplitSendButton`. Default `includeRemote=false`
///   (persisted) physically omits `forum_sync`; history persists as `LivingArtifactKind.adHocQa`.
/// - Track 3 (`4D4Y 论坛 · search.php`): explicit submit-triggered remote search
///   supporting title and full-text (`sp_list` + `gotopost.php?pid`), filters, cooldown
///   fallback, and `[✦ 转 AI 查证]` bridge.
class UnifiedSearchSurface extends ConsumerStatefulWidget {
  const UnifiedSearchSurface({
    required this.onOpenThread,
    this.launchArgs = const UnifiedSearchLaunchArgs(),
    this.isDialog = false,
    this.providerBuilder,
    super.key,
  });

  final ValueChanged<ThreadSelection> onOpenThread;
  final UnifiedSearchLaunchArgs launchArgs;
  final bool isDialog;
  final LlmProviderBuilder? providerBuilder;

  /// Creates the adaptive [Route] for [UnifiedSearchSurface]:
  /// - Desktop (`>= 760px`): centered 740px editorial modal dialog (no width jump)
  /// - Mobile (`< 760px`): full-screen editorial route
  static Route<void> createRoute(
    BuildContext context, {
    required ValueChanged<ThreadSelection> onOpenThread,
    UnifiedSearchLaunchArgs launchArgs = const UnifiedSearchLaunchArgs(),
    LlmProviderBuilder? providerBuilder,
  }) {
    final profile = DejavuLayoutProfile.of(context);
    final isDialog =
        profile.usesMasterDetail && !profile.prefersFullscreenCompactModals;
    if (isDialog) {
      return DialogRoute<void>(
        context: context,
        barrierColor: Colors.black.withValues(alpha: 0.45),
        builder: (dialogCtx) {
          final maxH = math.min(
            620.0,
            math.max(280.0, MediaQuery.sizeOf(dialogCtx).height - 80),
          );
          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 24,
              vertical: 38,
            ),
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 740, maxHeight: maxH),
              child: DejavuSurface(
                elevated: true,
                borderRadius: DejavuThemeTokens.rMd,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
                  child: UnifiedSearchSurface(
                    onOpenThread: onOpenThread,
                    launchArgs: launchArgs,
                    isDialog: true,
                    providerBuilder: providerBuilder,
                  ),
                ),
              ),
            ),
          );
        },
      );
    }
    return MaterialPageRoute<void>(
      builder: (pageCtx) => Scaffold(
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          bottom: MediaQuery.viewInsetsOf(pageCtx).bottom == 0,
          child: UnifiedSearchSurface(
            onOpenThread: onOpenThread,
            launchArgs: launchArgs,
            isDialog: false,
            providerBuilder: providerBuilder,
          ),
        ),
      ),
    );
  }

  /// Opens the Three-Track Unified Search surface adaptively.
  static Future<void> open(
    BuildContext context, {
    required ValueChanged<ThreadSelection> onOpenThread,
    UnifiedSearchLaunchArgs launchArgs = const UnifiedSearchLaunchArgs(),
    LlmProviderBuilder? providerBuilder,
  }) {
    return Navigator.of(context).push<void>(
      createRoute(
        context,
        onOpenThread: onOpenThread,
        launchArgs: launchArgs,
        providerBuilder: providerBuilder,
      ),
    );
  }

  @override
  ConsumerState<UnifiedSearchSurface> createState() =>
      _UnifiedSearchSurfaceState();
}

class _UnifiedSearchSurfaceState extends ConsumerState<UnifiedSearchSurface> {
  late final TextEditingController _queryCtrl;
  final FocusNode _inputFocus = FocusNode();
  final FocusNode _surfaceFocus = FocusNode();
  // Micro-plan A3 AI Search state (single input dock, zero double-input).
  late final TextEditingController _aiDraftCtrl;
  final FocusNode _aiDraftFocus = FocusNode();
  LivingArtifact? _aiActiveSession;
  List<LivingArtifact> _aiHistory = const <LivingArtifact>[];
  StreamSubscription<List<LivingArtifact>>? _aiHistorySub;
  EditorialCitationData? _aiDockedCitation;
  bool _aiSourcesDrawerOpen = false;
  String? _aiStartNotice;
  bool _aiRemoteOverrideApplied = false;
  late bool _includeRemoteDefault;
  String? _composerOverrideId;
  bool get _aiIncludeRemote =>
      _composerOverrideId != null && _aiActiveSession?.id == _composerOverrideId
      ? widget.launchArgs.initialIncludeRemote ?? _includeRemoteDefault
      : _includeRemoteDefault;
  UnifiedSearchKeyboardHandle? _searchKeyHandle;
  late UnifiedSearchTrack _track;
  late LocalSearchCategory _localCategory;
  String? _boardFilter;

  // Local search state
  UnifiedLocalSearchResult? _localResult;
  List<UnifiedLocalHit> _recentLocal = const <UnifiedLocalHit>[];
  bool _localLoading = false;
  int _localGeneration = 0;
  Timer? _localDebounce;
  StreamSubscription<void>? _imageUpdates;

  // Remote search (`search.php`) state
  late ForumSearchType _remoteType;
  int _remoteDays = 0;
  ThreadListSort _remoteSort = ThreadListSort.lastPost;
  ForumSearchFilter _remoteFilter = ForumSearchFilter.all;
  bool _remoteLoading = false;
  bool _remoteLoadingMore = false;
  String? _remoteError;
  Duration? _remoteCooldown;

  /// The next page failed, so retrying must not start the search again.
  bool _remotePagingFailed = false;
  String? _lastRemoteQuery;
  ForumSearchPage? _remotePage;
  final List<ThreadSummary> _remoteThreads = <ThreadSummary>[];
  final List<ForumSearchPostHit> _remotePostHits = <ForumSearchPostHit>[];
  LlmCancelToken? _remoteCancel;
  String? _resolvingPid;
  int? _selectedLocalIdx;
  String? _selectedHitId;
  LocalSearchMode _localMode = LocalSearchMode.exact;
  SemanticSeed? _seed;
  late final SemanticService _semantic;
  late final SimilarSearchController _similar;
  late SemanticPhase _semanticPhase;
  final _similarRefresh = Stopwatch()..start();
  final GlobalKey _remoteFilterBtnKey = GlobalKey();
  final GlobalKey _remoteSortBtnKey = GlobalKey();
  Map<String, ReadProgress> _remoteReadStates = const <String, ReadProgress>{};
  Set<String> _remoteSummarizedIds = const <String>{};
  StreamSubscription<Map<String, ReadProgress>>? _remoteReadSub;
  StreamSubscription<Set<String>>? _remoteSummarySub;
  ForumLinkTarget? _pastedForumLink;
  CachedThreadLinkMeta? _pastedLinkMeta;
  int _pastedLinkGen = 0;

  late final AiTaskOrchestrator _orchestrator;
  String get _siteId => ref.read(forumRepositoryProvider).siteId;

  @override
  void initState() {
    super.initState();
    _orchestrator = ref.read(aiTaskOrchestratorProvider.notifier);
    final handle = ref.read(unifiedSearchKeyboardHandleProvider);
    _searchKeyHandle = handle;
    handle.handleEscape = _handleGlobalEscape;
    final args = widget.launchArgs;
    // A duplicate check starts with forum-wide evidence. Keep the override
    // local to this sheet and leave the user's saved search settings alone.
    final fromComposer =
        args.initialAiArtifactId?.startsWith(
          PrePostDuplicateCheckResult.artifactIdPrefix,
        ) ??
        false;
    _queryCtrl = TextEditingController(text: args.initialQuery);
    _aiDraftCtrl = TextEditingController(
      text: args.initialTrack == UnifiedSearchTrack.ai ? args.initialQuery : '',
    );
    _aiDraftCtrl.addListener(_onAiDraftChanged);
    _inputFocus.addListener(_onInputFocusChanged);
    _track = args.initialTrack;
    _localCategory = args.initialLocalCategory;
    _semantic = ref.read(semanticServiceProvider)
      ..addListener(_onSemanticChanged);
    _semanticPhase = _semantic.phase;
    _similar = SimilarSearchController(_semantic)
      ..addListener(_onSimilarChanged);
    _imageUpdates = ref
        .read(forumRepositoryProvider)
        .db
        .tableUpdates()
        .where(
          (events) => events.any(
            (e) =>
                e.table == 'ai_image_reading' ||
                e.table == 'local_image_text' ||
                e.table == 'local_image_source',
          ),
        )
        .listen((_) {
          if (mounted && _queryCtrl.text.trim().isNotEmpty) {
            unawaited(_runLocalSearch(_queryCtrl.text));
          }
        });
    final visibleRoots = ref.read(visibleRootBoardsProvider);
    final visibleIds = <String>[for (final b in visibleRoots) b.id];
    _seed = args.similarTo;
    if (_seed != null) _localMode = LocalSearchMode.similar;
    if (args.initialBoardId != null && args.initialBoardId!.isNotEmpty) {
      _boardFilter = args.initialBoardId;
    } else if (visibleIds.length == 1) {
      _boardFilter = visibleIds.first;
    } else if (visibleIds.length >= 2 && !fromComposer && _seed == null) {
      final activeTab = ref.read(activeNavTabProvider);
      final activeParent = ref.read(activeParentBoardProvider);
      if (activeTab == 0 && visibleIds.contains(activeParent)) {
        _boardFilter = activeParent;
      } else {
        _boardFilter = null;
      }
    } else {
      _boardFilter = null;
    }
    _remoteType = args.initialRemoteType;
    final savedIncludeRemote = ref
        .read(appSettingsProvider)
        .aiSearchIncludeRemote;
    if (fromComposer) _composerOverrideId = args.initialAiArtifactId;
    _includeRemoteDefault = fromComposer
        ? savedIncludeRemote
        : args.initialIncludeRemote ?? savedIncludeRemote;
    if (!fromComposer &&
        args.initialIncludeRemote != null &&
        args.initialIncludeRemote != savedIncludeRemote) {
      _aiRemoteOverrideApplied = true;
    }

    if (_seed != null) _updateSimilar();
    unawaited(_loadRecent());
    unawaited(_initAiSearchState());
    if (args.initialQuery.trim().isNotEmpty) {
      _syncPastedForumLink(args.initialQuery);
      unawaited(_runLocalSearch(args.initialQuery));
      if (args.initialTrack == UnifiedSearchTrack.remote ||
          args.autoTriggerRemote) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_runRemoteSearch());
        });
      } else if (args.initialTrack == UnifiedSearchTrack.ai &&
          args.autoTriggerAi) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _triggerAiSearchDirectly(
              args.initialQuery,
              includeRemote: _aiIncludeRemote,
            );
          }
        });
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_aiRemoteOverrideApplied) {
        unawaited(
          ref
              .read(appSettingsProvider.notifier)
              .setAiSearchIncludeRemote(_aiIncludeRemote),
        );
      }
      _syncAiSearchSheetVisibility();
      if (_track == UnifiedSearchTrack.ai) {
        if (fromComposer && !widget.isDialog) {
          _surfaceFocus.requestFocus();
        } else {
          _aiDraftFocus.requestFocus();
        }
      } else {
        _focusLocalInput();
      }
    });
  }

  /// The chip of a seed takes the place of the text field.
  void _focusLocalInput() =>
      (_seed != null && _track == UnifiedSearchTrack.local
              ? _surfaceFocus
              : _inputFocus)
          .requestFocus();

  Future<void> _initAiSearchState() async {
    final store = ref.read(livingArtifactStoreProvider);
    _aiHistorySub = store
        .watchByKind(_siteId, LivingArtifactKind.adHocQa, limit: 40)
        .listen((list) {
          if (!mounted) return;
          setState(() {
            _aiHistory = list;
            if (_aiActiveSession != null) {
              final refreshed = list
                  .where((a) => a.id == _aiActiveSession!.id)
                  .firstOrNull;
              if (refreshed != null) {
                _aiActiveSession = refreshed;
              }
            }
          });
        });
    final initialHistory = await store.listByKind(
      _siteId,
      LivingArtifactKind.adHocQa,
      limit: 40,
    );
    LivingArtifact? initialSession;
    final targetId = widget.launchArgs.initialAiArtifactId;
    if (targetId != null && targetId.isNotEmpty) {
      initialSession =
          initialHistory.where((a) => a.id == targetId).firstOrNull ??
          await store.load(_siteId, targetId);
    } else if (widget.launchArgs.initialTrack == UnifiedSearchTrack.ai &&
        !widget.launchArgs.autoTriggerAi &&
        widget.launchArgs.initialQuery.trim().isEmpty) {
      // Rehydrate active running/recently completed AI search session if any.
      final gqa = ref
          .read(aiTaskOrchestratorProvider)
          .taskById(AiTaskOrchestrator.globalQaKey);
      if (gqa != null) {
        final sid = gqa.resultArtifact?.id ?? gqa.targetRoute.searchArtifactId;
        if (gqa.resultArtifact != null &&
            gqa.resultArtifact!.kind == LivingArtifactKind.adHocQa) {
          initialSession = gqa.resultArtifact;
        } else if (sid != null && sid.isNotEmpty) {
          initialSession = initialHistory.where((a) => a.id == sid).firstOrNull;
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _aiHistory = initialHistory;
      if (initialSession != null) {
        _aiActiveSession = initialSession;
      }
    });
    _syncAiSearchSheetVisibility();
  }

  void _syncAiSearchSheetVisibility() {
    if (!mounted) return;
    _orchestrator.setAiSearchSheetOpen(
      open: _track == UnifiedSearchTrack.ai,
      artifactId: _aiActiveSession?.id,
    );
  }

  void _onAiDraftChanged() {
    if (mounted && _track == UnifiedSearchTrack.ai) {
      setState(() {});
    }
  }

  void _onInputFocusChanged() {
    if (mounted && _track == UnifiedSearchTrack.local) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    // NEVER cancel AiTaskOrchestrator AI search tasks here — tasks run in background!
    _orchestrator.setAiSearchSheetOpen(open: false);
    final handle = _searchKeyHandle;
    if (handle != null && handle.handleEscape == _handleGlobalEscape) {
      handle.handleEscape = null;
    }
    unawaited(_imageUpdates?.cancel());
    _semantic.removeListener(_onSemanticChanged);
    _similar.dispose();
    _aiDraftCtrl.removeListener(_onAiDraftChanged);
    _inputFocus.removeListener(_onInputFocusChanged);
    _localDebounce?.cancel();
    _remoteReadSub?.cancel();
    _remoteSummarySub?.cancel();
    _aiHistorySub?.cancel();
    _remoteCancel?.cancel();
    _queryCtrl.dispose();
    _inputFocus.dispose();
    _surfaceFocus.dispose();
    _aiDraftCtrl.dispose();
    _aiDraftFocus.dispose();
    super.dispose();
  }

  Set<String> _allowedBoardIdsForFilter(String? boardFilter) => boardIdsUnder(
    ref.read(boardCatalogProvider),
    boardFilter != null && boardFilter.isNotEmpty
        ? [boardFilter]
        : ref.read(visibleRootBoardIdsProvider),
  );

  List<String> _scopedBoardIdsForAi() {
    if (_boardFilter != null && _boardFilter!.isNotEmpty) {
      return <String>[_boardFilter!];
    }
    return ref.read(visibleRootBoardIdsProvider);
  }

  Future<void> _loadRecent() async {
    try {
      final allowed = _allowedBoardIdsForFilter(_boardFilter);
      final recent = await ref
          .read(unifiedLocalSearchStoreProvider)
          .loadRecentLocal(limit: 8, allowedBoardIds: allowed);
      if (mounted) setState(() => _recentLocal = recent);
    } catch (_) {}
  }

  void _onQueryChanged(String value) {
    // Words typed on the forum track replace the seed here too.
    if (_seed != null) _dropSeed();
    setState(() => _selectedLocalIdx = null);
    _syncPastedForumLink(value);
    _localDebounce?.cancel();
    _localDebounce = Timer(const Duration(milliseconds: 90), () {
      if (mounted) unawaited(_runLocalSearch(value));
    });
  }

  void _syncPastedForumLink(String raw) {
    final target = resolveActiveForumLink(ref, raw, allowEmbeddedUrl: true);
    final sameTarget = target == _pastedForumLink;
    if (sameTarget) return;
    final gen = ++_pastedLinkGen;
    setState(() {
      _pastedForumLink = target;
      _pastedLinkMeta = null;
    });
    if (target is ThreadLinkTarget) {
      unawaited(
        ref
            .read(forumRepositoryProvider)
            .loadCachedThreadLinkMetas(<String>[target.threadId])
            .then((map) {
              if (!mounted || gen != _pastedLinkGen) return;
              final meta = map[target.threadId];
              if (meta != null) {
                setState(() => _pastedLinkMeta = meta);
              }
            })
            .catchError((Object _) {}),
      );
    }
  }

  Future<void> _openPastedForumLink({required ForumLinkOpenMode mode}) async {
    final target = _pastedForumLink;
    if (target == null) return;
    final meta = _pastedLinkMeta;
    final container = ProviderScope.containerOf(context, listen: false);
    final nav = Navigator.of(context);
    final onOpenThread = widget.onOpenThread;
    final keepRouteOnThreadJump =
        !widget.isDialog && target is! BoardLinkTarget;
    // On desktop modal dialog or board-jump, dismiss the search overlay cleanly
    // before routing so Esc layering and workspace navigation never collide.
    // On mobile full-screen search route, keep search mounted on the stack when
    // jumping to a thread/member so Back returns to the search page & results.
    final targetContext = keepRouteOnThreadJump ? context : nav.context;
    if (!keepRouteOnThreadJump) {
      nav.pop();
    }
    await openResolvedForumLinkWithContainer(
      targetContext,
      container,
      target,
      mode: mode,
      onOpenThreadOverride: onOpenThread,
      sourceLabel: mode == ForumLinkOpenMode.direct ? '搜索直达' : '搜索速览',
      cachedMeta: meta,
    );
  }

  void _dropSeed() {
    _seed = null;
    _localMode = LocalSearchMode.exact;
    _similar.clear();
  }

  void _removeSeed() {
    setState(() {
      _dropSeed();
      _selectedLocalIdx = null;
    });
    if (_queryCtrl.text.trim().isNotEmpty) {
      unawaited(_runLocalSearch(_queryCtrl.text));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _inputFocus.requestFocus();
    });
  }

  /// Runs the current request again after a filter changed.
  void _refreshLocal() {
    if (_seed != null) {
      _updateSimilar();
    } else if (_queryCtrl.text.trim().isNotEmpty) {
      unawaited(_runLocalSearch(_queryCtrl.text));
    }
  }

  Future<void> _runLocalSearch(String raw) async {
    final gen = ++_localGeneration;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      if (mounted) {
        setState(() {
          _localResult = null;
          _localLoading = false;
        });
        _similar.clear();
      }
      return;
    }
    setState(() => _localLoading = true);
    try {
      final allowed = _allowedBoardIdsForFilter(_boardFilter);
      final res = await ref
          .read(unifiedLocalSearchStoreProvider)
          .searchAll(
            trimmed,
            category: _localCategory,
            boardId: null,
            allowedBoardIds: allowed,
          );
      if (!mounted || gen != _localGeneration) return;
      setState(() {
        _localResult = res;
        _localLoading = false;
        _selectedLocalIdx = null;
      });
      _updateSimilar();
    } catch (_) {
      if (!mounted || gen != _localGeneration) return;
      setState(() => _localLoading = false);
    }
  }

  void _onSemanticChanged() {
    if (!mounted) return;
    final phase = _semantic.phase;
    final changed = phase != _semanticPhase;
    _semanticPhase = phase;
    // The same query finds more once a pass is over. During a long first pass
    // a short list also fills in, but a full one stays still to be read.
    final growing =
        phase == SemanticPhase.indexing &&
        _semantic.total > 0 &&
        !_similar.loading &&
        _similar.cards.length < similarResultLimit &&
        _similarRefresh.elapsed > similarRefreshInterval;
    if (changed || growing) {
      _similarRefresh.reset();
      _updateSimilar(refresh: true);
    }
    if (_track == UnifiedSearchTrack.local) setState(() {});
  }

  void _onSimilarChanged() {
    if (!mounted) return;
    if (_selectedLocalIdx != null) {
      // Better matches may arrive above the selected card.
      final at = _visibleLocalHits().indexWhere((h) => h.id == _selectedHitId);
      _selectedLocalIdx = at < 0 ? null : at;
    }
    if (_track == UnifiedSearchTrack.local) setState(() {});
  }

  bool _similarAnswers(String query) => _similar.answers(
    query,
    _localCategory,
    _allowedBoardIdsForFilter(_boardFilter),
    seed: _seed,
  );

  /// Literal hits with text of their own; thread rows and footprints would
  /// only repeat the same titles.
  List<UnifiedLocalHit> get _literalHits => [
    for (final hit in _localResult?.hits ?? const <UnifiedLocalHit>[])
      if (hit.category != LocalSearchCategory.thread &&
          hit.category != LocalSearchCategory.footprint)
        hit,
  ];

  /// The model runs only in similar mode or when literal search found nothing.
  void _updateSimilar({bool refresh = false}) {
    if (_seed case final seed?) {
      return _similar.update(
        query: '',
        seed: seed,
        category: _localCategory,
        boardIds: _allowedBoardIdsForFilter(_boardFilter),
        literal: const [],
        refresh: refresh,
      );
    }
    final result = _localResult;
    if (result == null || result.query != _queryCtrl.text.trim()) return;
    final similar = _localMode == LocalSearchMode.similar;
    if (!similar && result.hits.isNotEmpty) return;
    _similar.update(
      query: result.query,
      category: _localCategory,
      boardIds: _allowedBoardIdsForFilter(_boardFilter),
      literal: _literalHits.take(literalHitsInSimilar).toList(),
      refresh: refresh,
    );
  }

  void _setLocalMode(LocalSearchMode mode) {
    if (_localMode == mode || _seed != null) return;
    final resetCategory =
        mode == LocalSearchMode.similar &&
        (_localCategory == LocalSearchCategory.thread ||
            _localCategory == LocalSearchCategory.footprint);
    setState(() {
      _localMode = mode;
      _selectedLocalIdx = null;
      if (resetCategory) _localCategory = LocalSearchCategory.all;
    });
    if (resetCategory) {
      unawaited(_runLocalSearch(_queryCtrl.text));
    } else {
      _updateSimilar();
    }
  }

  /// [force] is the explicit search button: always ask the forum. Mode and
  /// filter changes may reuse a recent identical result.
  Future<void> _runRemoteSearch({
    bool loadMore = false,
    bool force = false,
  }) async {
    // The field may hold an unsent edit. Later pages belong to the old query.
    final keyword =
        (loadMore ? _lastRemoteQuery : null) ?? _queryCtrl.text.trim();
    if (keyword.isEmpty) return;
    final nextPath = loadMore ? _remotePage?.nextPagePath : null;
    if (loadMore && (nextPath == null || nextPath.isEmpty)) return;

    _remoteCancel?.cancel();
    final cancel = LlmCancelToken();
    _remoteCancel = cancel;

    setState(() {
      _remoteError = null;
      _remoteCooldown = null;
      _remotePagingFailed = false;
      if (loadMore) {
        _remoteLoadingMore = true;
      } else {
        _remoteLoading = true;
        _remoteThreads.clear();
        _remotePostHits.clear();
        _remotePage = null;
        _lastRemoteQuery = keyword;
      }
    });

    try {
      final repo = ref.read(forumRepositoryProvider);
      final page = await repo.searchForumRemoteOnly(
        ForumSearchQuery(
          keyword: keyword,
          boardId: _boardFilter,
          days: _remoteDays,
          sort: _remoteSort,
          searchType: _remoteType,
          filter: _remoteFilter,
          pagePath: nextPath,
        ),
        cancellation: cancel,
        force: force,
      );
      if (!mounted || cancel.isCancelled) return;
      final allowed = _allowedBoardIdsForFilter(_boardFilter);
      final catalog = ref.read(boardCatalogProvider);
      bool remoteBoardAllowed(String bid) {
        if (allowed.isEmpty || bid.isEmpty) return true;
        return allowed.contains(bid) || allowed.contains(catalog.rootOf(bid));
      }

      setState(() {
        _remotePage = page;
        if (page.searchType == ForumSearchType.fulltext ||
            page.postHits.isNotEmpty) {
          final seen = _remotePostHits.map((h) => h.postId).toSet();
          _remotePostHits.addAll(
            page.postHits.where(
              (h) => remoteBoardAllowed(h.boardId) && seen.add(h.postId),
            ),
          );
        } else {
          final seen = _remoteThreads.map((t) => t.id).toSet();
          for (final item in page.items) {
            if (remoteBoardAllowed(item.boardId) && seen.add(item.id)) {
              _remoteThreads.add(item);
            }
          }
        }
        _remoteLoading = false;
        _remoteLoadingMore = false;
      });
      _rewatchRemoteThreadMeta();
    } on RateLimitedException catch (e) {
      if (!mounted || cancel.isCancelled) return;
      setState(() {
        _remoteLoading = false;
        _remoteLoadingMore = false;
        _remoteError = e.message;
        _remoteCooldown = e.retryAfter;
        _remotePagingFailed = loadMore;
      });
      // Ensure local fallback results are populated.
      if (!loadMore && _localResult?.query != keyword) {
        unawaited(_runLocalSearch(keyword));
      }
    } on ForumException catch (e) {
      if (!mounted || cancel.isCancelled) return;
      setState(() {
        _remoteLoading = false;
        _remoteLoadingMore = false;
        _remoteError = e.message;
        _remotePagingFailed = loadMore;
      });
      if (!loadMore && _localResult?.query != keyword) {
        unawaited(_runLocalSearch(keyword));
      }
    } catch (_) {
      if (!mounted || cancel.isCancelled) return;
      setState(() {
        _remoteLoading = false;
        _remoteLoadingMore = false;
        _remoteError = loadMore ? '下一页暂时无法加载' : '论坛搜索暂时不可用，已提供本地缓存命中';
        _remotePagingFailed = loadMore;
      });
    }
  }

  void _rewatchRemoteThreadMeta() {
    _remoteReadSub?.cancel();
    _remoteSummarySub?.cancel();
    final ids = _remoteThreads.map((t) => t.id).toList(growable: false);
    if (ids.isEmpty) {
      if (mounted) {
        setState(() {
          _remoteReadStates = const <String, ReadProgress>{};
          _remoteSummarizedIds = const <String>{};
        });
      }
      return;
    }
    final repo = ref.read(forumRepositoryProvider);
    _remoteReadSub = repo.watchReadStates(ids).listen((map) {
      if (mounted) setState(() => _remoteReadStates = map);
    });
    _remoteSummarySub = repo.watchSummarizedThreadIds(ids).listen((set) {
      if (mounted) setState(() => _remoteSummarizedIds = set);
    });
  }

  void _switchTrack(UnifiedSearchTrack next) {
    if (_track == next) return;
    unawaited(HapticFeedback.selectionClick());
    final enteringAi = next == UnifiedSearchTrack.ai;
    if (enteringAi && _aiActiveSession == null) {
      final gqa = ref
          .read(aiTaskOrchestratorProvider)
          .taskById(AiTaskOrchestrator.globalQaKey);
      if (gqa != null &&
          gqa.isRunning &&
          gqa.targetRoute.searchArtifactId != null) {
        final runningSession = _aiHistory
            .where((a) => a.id == gqa.targetRoute.searchArtifactId)
            .firstOrNull;
        if (runningSession != null) {
          _aiActiveSession = runningSession;
        }
      } else if (_aiDraftCtrl.text.trim().isEmpty &&
          _queryCtrl.text.trim().isNotEmpty) {
        _aiDraftCtrl.text = _queryCtrl.text.trim();
      }
    }
    setState(() {
      _track = next;
      if (!enteringAi) {
        _aiDockedCitation = null;
        _aiSourcesDrawerOpen = false;
      }
    });
    _syncAiSearchSheetVisibility();
    if (enteringAi) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _aiDraftFocus.requestFocus();
      });
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusLocalInput();
      });
    }
    if (next == UnifiedSearchTrack.remote &&
        _queryCtrl.text.trim().isNotEmpty &&
        _lastRemoteQuery != _queryCtrl.text.trim() &&
        !_remoteLoading) {
      unawaited(_runRemoteSearch());
    }
  }

  void _cycleTrack(bool supportsRemote) {
    final next = switch (_track) {
      UnifiedSearchTrack.local => UnifiedSearchTrack.ai,
      UnifiedSearchTrack.ai =>
        supportsRemote ? UnifiedSearchTrack.remote : UnifiedSearchTrack.local,
      UnifiedSearchTrack.remote => UnifiedSearchTrack.local,
    };
    _switchTrack(next);
  }

  void _jumpToRemoteWithCurrentQuery() {
    unawaited(HapticFeedback.selectionClick());
    setState(() => _track = UnifiedSearchTrack.remote);
    _syncAiSearchSheetVisibility();
    unawaited(_runRemoteSearch());
  }

  void _jumpToAiWithCurrentQuery({required bool includeRemote}) {
    final keyword = _queryCtrl.text.trim();
    var q = keyword;
    if (_track == UnifiedSearchTrack.remote && keyword.isNotEmpty) {
      final scope = _remoteType == ForumSearchType.fulltext ? '全文' : '按标题';
      final window = _remoteDays > 0 ? '只查近 $_remoteDays 天，' : '';
      q = '请在 4D4Y $scope搜索「$keyword」，$window核实原楼后归纳讨论，逐项标注来源。';
    }
    unawaited(HapticFeedback.selectionClick());
    _setAiIncludeRemote(includeRemote);
    setState(() {
      _track = UnifiedSearchTrack.ai;
      _aiActiveSession = null;
      _aiDockedCitation = null;
      _aiSourcesDrawerOpen = false;
    });
    _syncAiSearchSheetVisibility();
    if (q.isNotEmpty) {
      _triggerAiSearchDirectly(q, includeRemote: includeRemote);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _aiDraftFocus.requestFocus();
      });
    }
  }

  void _triggerAiSearchDirectly(
    String question, {
    required bool includeRemote,
  }) {
    final q = question.trim();
    if (q.isEmpty) return;
    final settings = ref.read(appSettingsProvider);
    final res = ref
        .read(aiTaskOrchestratorProvider.notifier)
        .startAiSearch(
          question: q,
          existingSession: _aiActiveSession,
          includeRemoteForum: includeRemote,
          scopedBoardIds: _scopedBoardIdsForAi(),
          effort: settings.llmReasoningEffort,
          providerBuilder: widget.providerBuilder,
        );
    if (res.status == AiTaskStartStatus.concurrencyFull ||
        res.status == AiTaskStartStatus.unconfigured) {
      setState(() {
        _aiStartNotice = res.message ?? '无法启动 AI 搜索任务';
        _aiDraftCtrl.text = q;
      });
    } else {
      _aiDraftCtrl.clear();
      setState(() => _aiStartNotice = null);
    }
  }

  void _setAiIncludeRemote(bool enabled) {
    setState(() {
      _composerOverrideId = null;
      _includeRemoteDefault = enabled;
    });
    unawaited(
      ref.read(appSettingsProvider.notifier).setAiSearchIncludeRemote(enabled),
    );
  }

  void _startNewAiSession() {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _aiActiveSession = null;
      _aiDockedCitation = null;
      _aiSourcesDrawerOpen = false;
      _aiDraftCtrl.clear();
    });
    _syncAiSearchSheetVisibility();
    _aiDraftFocus.requestFocus();
  }

  Future<void> _deleteAiHistorySession(LivingArtifact art) async {
    await ref.read(livingArtifactStoreProvider).delete(_siteId, art.id);
    if (!mounted) return;
    setState(() {
      _aiHistory = _aiHistory.where((a) => a.id != art.id).toList();
      if (_aiActiveSession?.id == art.id) {
        _aiActiveSession = null;
        _aiDockedCitation = null;
        _aiSourcesDrawerOpen = false;
      }
    });
  }

  Future<void> _clearAiHistory() async {
    final store = ref.read(livingArtifactStoreProvider);
    for (final art in List<LivingArtifact>.of(_aiHistory)) {
      await store.delete(_siteId, art.id);
    }
    if (!mounted) return;
    setState(() {
      _aiHistory = const <LivingArtifact>[];
      _aiActiveSession = null;
      _aiDockedCitation = null;
      _aiSourcesDrawerOpen = false;
    });
  }

  bool _handleGlobalEscape() {
    if (!mounted) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    if (_track == UnifiedSearchTrack.ai && _aiSourcesDrawerOpen) {
      setState(() => _aiSourcesDrawerOpen = false);
      return true;
    }
    if (_track == UnifiedSearchTrack.ai && _aiDockedCitation != null) {
      setState(() => _aiDockedCitation = null);
      return true;
    }
    return false;
  }

  void _handleEscapeKey() {
    if (_handleGlobalEscape()) return;
    Navigator.of(context).pop();
  }

  void _openLocalHit(UnifiedLocalHit hit) {
    unawaited(HapticFeedback.selectionClick());
    final nav = Navigator.of(context);
    if (hit.artifactId != null) {
      if (hit.artifactKind == 'adHocQa') {
        final found = _aiHistory
            .where((a) => a.id == hit.artifactId)
            .firstOrNull;
        setState(() {
          _track = UnifiedSearchTrack.ai;
          if (found != null) _aiActiveSession = found;
          _aiDockedCitation = null;
        });
        if (found == null) {
          unawaited(
            ref
                .read(livingArtifactStoreProvider)
                .load(_siteId, hit.artifactId!)
                .then((loaded) {
                  if (mounted && loaded != null) {
                    setState(() => _aiActiveSession = loaded);
                  }
                }),
          );
        }
        _syncAiSearchSheetVisibility();
        return;
      }
      if (hit.artifactKind == 'daily') {
        final parsed = LivingArtifact.parseDailyId(hit.artifactId!);
        if (parsed != null && parsed.dateKey.isNotEmpty) {
          ref.read(selectedHubDateProvider.notifier).set(parsed.dateKey);
          if (parsed.boardId != null && parsed.boardId!.isNotEmpty) {
            ref.read(selectedHubBoardIdProvider.notifier).set(parsed.boardId!);
          }
        }
      }
      ref.read(activeNavTabProvider.notifier).set(1);
      nav.pop();
      return;
    }
    final tid = hit.threadId;
    if (tid == null || tid.isEmpty) return;
    final locator = (hit.postId != null && hit.postId!.isNotEmpty)
        ? ContainingPost(hit.postId!)
        : (hit.page != null && hit.page! > 1
              ? PageNumber(hit.page!)
              : const PageNumber(1));
    if (widget.isDialog || (hit.imageKey != null && nav.canPop())) {
      nav.pop();
    }
    widget.onOpenThread(
      ThreadSelection(
        threadId: tid,
        initialTitle: hit.title,
        spotlightOnEnter: hit.imageKey != null,
        spotlightIsAi: hit.imageKey != null && hit.isAiChannel,
        boardId: hit.boardId.isEmpty ? null : hit.boardId,
        locator: locator,
      ),
    );
  }

  void _openRemoteThread(ThreadSummary thread, {bool openReplies = false}) {
    unawaited(HapticFeedback.selectionClick());
    if (widget.isDialog) {
      Navigator.of(context).pop();
    }
    widget.onOpenThread(
      ThreadSelection(
        threadId: thread.id,
        initialTitle: thread.title,
        boardId: thread.boardId.isEmpty ? null : thread.boardId,
        authorName: thread.authorName,
        replyCount: thread.replyCount,
        locator: openReplies
            ? const LastPage()
            : threadTitleLocator(
                ref,
                _remoteReadStates[thread.id]?.lastReadPostId,
              ),
        openReplies: openReplies,
      ),
    );
  }

  Future<void> _openRemotePostHit(ForumSearchPostHit hit) async {
    unawaited(HapticFeedback.selectionClick());
    if (hit.threadId != null && hit.threadId!.isNotEmpty) {
      if (widget.isDialog) {
        Navigator.of(context).pop();
      }
      widget.onOpenThread(
        ThreadSelection(
          threadId: hit.threadId!,
          initialTitle: hit.title,
          boardId: hit.boardId.isEmpty ? null : hit.boardId,
          locator: ContainingPost(hit.postId),
        ),
      );
      return;
    }
    setState(() => _resolvingPid = hit.postId);
    try {
      final resolved = await ref
          .read(forumRepositoryProvider)
          .resolveRemotePostLocation(hit.postId);
      if (!mounted) return;
      setState(() => _resolvingPid = null);
      if (resolved != null && resolved.threadId.isNotEmpty) {
        if (widget.isDialog) {
          Navigator.of(context).pop();
        }
        widget.onOpenThread(
          ThreadSelection(
            threadId: resolved.threadId,
            initialTitle: hit.title,
            boardId: hit.boardId.isEmpty ? null : hit.boardId,
            locator: ContainingPost(hit.postId),
          ),
        );
      } else {
        _showJumpFailure('无法定位该楼层（pid=${hit.postId}），原帖可能已删除');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _resolvingPid = null);
      _showJumpFailure(e is ForumException ? e.message : '楼层跳转失败，请稍后重试');
    }
  }

  void _showJumpFailure(String message) => setState(() {
    _remoteError = message;
    _remoteCooldown = null;
    _remotePagingFailed = false;
  });

  String _boardLabel(String boardId, String? boardName) {
    if (boardName != null && boardName.trim().isNotEmpty) return boardName;
    if (boardId.isEmpty) return '全站';
    return ref.read(boardCatalogProvider).label(boardId);
  }

  String _formatTimestamp(int ms) {
    if (ms <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
    final now = DateTime.now();
    final mm = dt.month.toString().padLeft(2, '0');
    final dd = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
      return '$hh:$min';
    }
    if (dt.year == now.year) return '$mm-$dd';
    return '${dt.year % 100}/$mm/$dd';
  }

  List<UnifiedLocalHit> _visibleLocalHits() {
    final q = _queryCtrl.text.trim();
    if (_seed != null) {
      return [
        if (_semantic.enabled && _similarAnswers(''))
          for (final card in _similar.cards) card.hit,
      ];
    }
    if (q.isEmpty) return _recentLocal;
    final allHits = _localResult?.hits ?? const <UnifiedLocalHit>[];
    if (_localMode == LocalSearchMode.similar) {
      if (!_semantic.enabled) return const <UnifiedLocalHit>[];
      return [
        ..._literalHits.take(literalHitsInSimilar),
        if (_similarAnswers(q))
          for (final card in _similar.cards) card.hit,
      ];
    }
    if (allHits.isEmpty) {
      return [
        if (_semantic.enabled && _similarAnswers(q))
          for (final card in _similar.cards.take(similarPreviewCount)) card.hit,
      ];
    }
    if (_localCategory != LocalSearchCategory.all) return allHits;
    const order = <LocalSearchCategory>[
      LocalSearchCategory.post,
      LocalSearchCategory.thread,
      LocalSearchCategory.note,
      LocalSearchCategory.favorite,
      LocalSearchCategory.footprint,
      LocalSearchCategory.ai,
    ];
    final flat = <UnifiedLocalHit>[];
    for (final cat in order) {
      flat.addAll(allHits.where((h) => h.category == cat).take(3));
    }
    return flat;
  }

  void _moveLocalSelection(int delta) {
    if (_track != UnifiedSearchTrack.local) return;
    final items = _visibleLocalHits();
    if (items.isEmpty) return;
    if (!_surfaceFocus.hasPrimaryFocus) {
      _surfaceFocus.requestFocus();
    }
    setState(() {
      final cur = _selectedLocalIdx;
      if (cur == null) {
        _selectedLocalIdx = delta >= 0 ? 0 : items.length - 1;
      } else {
        _selectedLocalIdx = (cur + delta).clamp(0, items.length - 1);
      }
      _selectedHitId = items[_selectedLocalIdx!].id;
    });
  }

  void _activateSelectedLocalHit() {
    if (_track != UnifiedSearchTrack.local) return;
    final sel = _selectedLocalIdx;
    if (sel == null) return;
    final items = _visibleLocalHits();
    if (sel < 0 || sel >= items.length) return;
    _openLocalHit(items[sel]);
  }

  void _activateCurrentOrSubmit() {
    if (_track == UnifiedSearchTrack.remote) {
      if (ref.read(forumAdapterProvider) is SearchForumAdapter &&
          _queryCtrl.text.trim().isNotEmpty) {
        unawaited(_runRemoteSearch());
      }
      return;
    }
    if (_track == UnifiedSearchTrack.local && _seed == null) {
      _localDebounce?.cancel();
      unawaited(_runLocalSearch(_queryCtrl.text));
      _surfaceFocus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final q = _queryCtrl.text.trim();
    final localCount = _localResult?.countFor(LocalSearchCategory.all) ?? 0;
    final remoteCount = _remotePage?.totalCount;
    final supportsRemote =
        ref.watch(forumAdapterProvider) is SearchForumAdapter;
    final orchestratorState = ref.watch(aiTaskOrchestratorProvider);
    final aiTask = orchestratorState.taskById(AiTaskOrchestrator.globalQaKey);
    final aiRunning = aiTask?.isRunning ?? false;
    final aiUnread =
        (aiTask?.isCompleted ?? false) && (aiTask?.unreadCompleted ?? false);

    // Hydrate completed AI Search artifact automatically when task finishes.
    ref.listen<AiOrchestratorState>(aiTaskOrchestratorProvider, (prev, next) {
      final gqa = next.taskById(AiTaskOrchestrator.globalQaKey);
      final prevGqa = prev?.taskById(AiTaskOrchestrator.globalQaKey);
      if (gqa != null &&
          gqa.isCompleted &&
          gqa.resultArtifact != null &&
          gqa.resultArtifact!.kind == LivingArtifactKind.adHocQa &&
          (gqa.updatedAtMs != prevGqa?.updatedAtMs ||
              prevGqa?.status != AiTaskStatus.completed)) {
        if (mounted) {
          setState(() => _aiActiveSession = gqa.resultArtifact);
          _syncAiSearchSheetVisibility();
        }
      }
    });

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.tab): () =>
            _cycleTrack(supportsRemote),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _moveLocalSelection(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _moveLocalSelection(-1),
        if (!_inputFocus.hasFocus && _selectedLocalIdx != null)
          const SingleActivator(LogicalKeyboardKey.enter):
              _activateSelectedLocalHit,
        if (_track == UnifiedSearchTrack.local)
          const SingleActivator(LogicalKeyboardKey.keyS, alt: true): () =>
              _setLocalMode(
                _localMode == LocalSearchMode.exact
                    ? LocalSearchMode.similar
                    : LocalSearchMode.exact,
              ),
        if (_track == UnifiedSearchTrack.local && _seed != null)
          const SingleActivator(LogicalKeyboardKey.backspace): _removeSeed,
        const SingleActivator(LogicalKeyboardKey.escape): _handleEscapeKey,
      },
      child: Focus(
        focusNode: _surfaceFocus,
        child: ColoredBox(
          color: tokens.bgCanvas,
          child: LayoutBuilder(
            builder: (context, searchConstraints) {
              final availH = searchConstraints.maxHeight;
              final hideSecondaryStrips = availH.isFinite && availH < 185;
              final ultraTightIme = availH.isFinite && availH < 88;
              final headerBar = _track == UnifiedSearchTrack.ai
                  ? _buildAiHeaderBar(
                      tokens,
                      type,
                      aiTask: aiTask,
                      aiRunning: aiRunning,
                    )
                  : _buildHeaderBar(
                      tokens,
                      type,
                      supportsRemote: supportsRemote,
                    );
              final trackTabs = _buildTrackTabs(
                tokens,
                type,
                localCount: localCount,
                remoteCount: remoteCount,
                supportsRemote: supportsRemote,
                aiRunning: aiRunning,
                aiUnread: aiUnread,
              );
              if (ultraTightIme) {
                return SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[headerBar, trackTabs],
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  headerBar,
                  if (_track != UnifiedSearchTrack.ai &&
                      _pastedForumLink != null &&
                      !hideSecondaryStrips)
                    _buildPastedForumLinkBanner(
                      tokens,
                      type,
                      _pastedForumLink!,
                    ),
                  trackTabs,
                  if (_track == UnifiedSearchTrack.local) ...<Widget>[
                    if (!hideSecondaryStrips) _buildLocalScopeBar(tokens, type),
                    Expanded(
                      child: _buildLocalBody(
                        tokens,
                        type,
                        query: q,
                        supportsRemote: supportsRemote,
                      ),
                    ),
                  ] else if (_track == UnifiedSearchTrack.ai) ...<Widget>[
                    if (!hideSecondaryStrips)
                      _buildBoardScopeStrip(tokens, type, accentAi: true),
                    Expanded(
                      child: AiSearchTrackView(
                        draftController: _aiDraftCtrl,
                        draftFocus: _aiDraftFocus,
                        activeSession: _aiActiveSession,
                        history: _aiHistory,
                        includeRemote: _aiIncludeRemote,
                        scopedBoardIds: _scopedBoardIdsForAi(),
                        externalNotice: _aiStartNotice,
                        onDismissExternalNotice: () =>
                            setState(() => _aiStartNotice = null),
                        onToggleIncludeRemote: _setAiIncludeRemote,
                        onSelectHistorySession: (art) {
                          setState(() {
                            _aiActiveSession = art;
                            _aiDockedCitation = null;
                            _aiSourcesDrawerOpen = false;
                            _aiStartNotice = null;
                          });
                          _syncAiSearchSheetVisibility();
                        },
                        onDeleteHistorySession: (art) =>
                            unawaited(_deleteAiHistorySession(art)),
                        onClearHistory: () => unawaited(_clearAiHistory()),
                        onNewSession: _startNewAiSession,
                        onOpenThread: widget.onOpenThread,
                        onDismissSurface: widget.isDialog
                            ? () => Navigator.of(context).pop()
                            : () {},
                        dockedCitation: _aiDockedCitation,
                        onUpdateDockedCitation: (c) =>
                            setState(() => _aiDockedCitation = c),
                        sourcesDrawerOpen: _aiSourcesDrawerOpen,
                        onToggleSourcesDrawer: (open) =>
                            setState(() => _aiSourcesDrawerOpen = open),
                        isDialog: widget.isDialog,
                        providerBuilder: widget.providerBuilder,
                      ),
                    ),
                  ] else ...<Widget>[
                    if (!hideSecondaryStrips)
                      _buildRemoteFilterBar(tokens, type),
                    Expanded(child: _buildRemoteBody(tokens, type, query: q)),
                  ],
                  if (widget.isDialog &&
                      DejavuLayoutProfile.of(context).showKeyboardHints)
                    _buildDesktopFooter(tokens, type, aiRunning: aiRunning),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildAiHeaderBar(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required AiManagedTask? aiTask,
    required bool aiRunning,
  }) {
    final phase = aiRunning
        ? liveAiPhase(aiTask?.ledger)
        : EditorialAiProgressPhase.idle;
    final catalog = ref.watch(boardCatalogProvider);
    final visibleRoots = ref.watch(visibleRootBoardsProvider);
    final boardScopeTag = _boardFilter != null && _boardFilter!.isNotEmpty
        ? catalog.label(_boardFilter!)
        : (visibleRoots.length == 1 ? visibleRoots.first.name : '全部已订阅');
    final scopeSummary = _aiIncludeRemote
        ? '$boardScopeTag · 本地知识库 + 4D4Y 全站'
        : '$boardScopeTag · 仅本地缓存与笔记';
    final shortCompact =
        !widget.isDialog && DejavuLayoutProfile.of(context).isShortViewport;
    return Stack(
      key: const Key('unified_search_ai_header'),
      children: <Widget>[
        Container(
          padding: shortCompact
              ? const EdgeInsets.fromLTRB(8, 4, 8, 4)
              : const EdgeInsets.fromLTRB(10, 10, 10, 10),
          decoration: BoxDecoration(
            color: tokens.bgSurface,
            border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
          ),
          child: Row(
            children: <Widget>[
              if (!widget.isDialog) ...<Widget>[
                IconButton(
                  key: const Key('unified_search_back_btn'),
                  tooltip: '返回',
                  onPressed: () => Navigator.of(context).pop(),
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    FLucideIcons.arrowLeft,
                    size: 18,
                    color: tokens.inkPrimary,
                  ),
                ),
                const SizedBox(width: 2),
              ],
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: tokens.accentAiSoft,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  border: Border.all(color: tokens.accentAiBorder),
                ),
                child: Icon(
                  FLucideIcons.sparkles,
                  size: 13,
                  color: tokens.accentAi,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      _aiActiveSession != null
                          ? 'AI 搜索 · ${_aiActiveSession!.title}'
                          : 'AI 搜索',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.uiLabel.copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.inkPrimary,
                      ),
                    ),
                    if (!shortCompact)
                      Text(
                        scopeSummary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          color: tokens.inkMuted,
                        ),
                      ),
                  ],
                ),
              ),
              if (_aiActiveSession != null ||
                  _aiDraftCtrl.text.trim().isNotEmpty) ...<Widget>[
                const SizedBox(width: 6),
                EditorialButton(
                  key: const Key('ai_search_header_new_btn'),
                  label: '新搜索',
                  compact: true,
                  variant: EditorialButtonVariant.subtle,
                  onPressed: aiRunning ? null : _startNewAiSession,
                ),
              ],
              if (widget.isDialog) ...<Widget>[
                const SizedBox(width: 6),
                IconButton(
                  key: const Key('unified_search_close_btn'),
                  tooltip: aiRunning ? '收起并在后台续跑 (Esc)' : '关闭 (Esc)',
                  onPressed: () => Navigator.of(context).pop(),
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    FLucideIcons.x,
                    size: 16,
                    color: tokens.inkSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 2,
          child: EditorialAiHairline(phase: phase),
        ),
      ],
    );
  }

  Widget _buildHeaderBar(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required bool supportsRemote,
  }) {
    final isRemote = _track == UnifiedSearchTrack.remote;
    final seed = isRemote ? null : _seed;
    final shortCompact =
        !widget.isDialog && DejavuLayoutProfile.of(context).isShortViewport;
    return Container(
      padding: shortCompact
          ? const EdgeInsets.fromLTRB(8, 4, 8, 4)
          : const EdgeInsets.fromLTRB(10, 10, 10, 10),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Row(
        children: <Widget>[
          if (!widget.isDialog) ...<Widget>[
            IconButton(
              key: const Key('unified_search_back_btn'),
              tooltip: '返回',
              onPressed: () => Navigator.of(context).pop(),
              visualDensity: VisualDensity.compact,
              icon: Icon(
                FLucideIcons.arrowLeft,
                size: 18,
                color: tokens.inkPrimary,
              ),
            ),
            const SizedBox(width: 2),
          ],
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: tokens.bgSubtle,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                border: Border.all(color: tokens.borderStrong),
              ),
              child: Row(
                children: <Widget>[
                  Icon(FLucideIcons.search, size: 15, color: tokens.inkMuted),
                  const SizedBox(width: 8),
                  if (seed != null)
                    Expanded(
                      child: SimilarSeedChip(seed: seed, onRemove: _removeSeed),
                    )
                  else
                    Expanded(
                      child: TextField(
                        key: const Key('unified_search_input'),
                        controller: _queryCtrl,
                        focusNode: _inputFocus,
                        onChanged: _onQueryChanged,
                        onSubmitted: (_) => _activateCurrentOrSubmit(),
                        textInputAction: TextInputAction.search,
                        style: type.uiLabel.copyWith(
                          fontSize: 14,
                          color: tokens.inkPrimary,
                        ),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(
                            vertical: shortCompact ? 6 : 9,
                          ),
                          hintText: isRemote
                              ? '输入关键词按回车检索 4D4Y 论坛 (search.php)…'
                              : '搜本地正文、主题、划线笔记、或粘贴 4D4Y 链接…',
                          hintStyle: type.uiLabel.copyWith(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w400,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ),
                    ),
                  if (seed == null && _queryCtrl.text.isNotEmpty)
                    InkWell(
                      key: const Key('unified_search_clear_btn'),
                      onTap: () {
                        _queryCtrl.clear();
                        setState(() {
                          _localResult = null;
                          _remoteError = null;
                          _remoteCooldown = null;
                        });
                        _similar.clear();
                        _inputFocus.requestFocus();
                      },
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rPill,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          FLucideIcons.x,
                          size: 14,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (isRemote && supportsRemote) ...<Widget>[
            const SizedBox(width: 8),
            EditorialButton(
              key: const Key('unified_search_remote_submit_btn'),
              label: _remoteLoading ? '检索中' : '检索',
              compact: true,
              variant: EditorialButtonVariant.primary,
              onPressed: _remoteLoading || _queryCtrl.text.trim().isEmpty
                  ? null
                  : () => unawaited(_runRemoteSearch(force: true)),
            ),
          ],
          if (widget.isDialog) ...<Widget>[
            const SizedBox(width: 6),
            IconButton(
              key: const Key('unified_search_close_btn'),
              tooltip: '关闭 (Esc)',
              onPressed: () => Navigator.of(context).pop(),
              visualDensity: VisualDensity.compact,
              icon: Icon(FLucideIcons.x, size: 16, color: tokens.inkSecondary),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPastedForumLinkBanner(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    ForumLinkTarget target,
  ) {
    final info = describeForumLinkTarget(
      target,
      catalog: ref.watch(boardCatalogProvider),
      cachedMeta: _pastedLinkMeta,
    );
    final media = MediaQuery.of(context);
    final stackActions =
        media.size.width < 420 || media.textScaler.scale(14) > 17;
    final infoSection = InkWell(
      onTap: () =>
          unawaited(_openPastedForumLink(mode: ForumLinkOpenMode.direct)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: 6,
            runSpacing: 3,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 1.5,
                ),
                decoration: BoxDecoration(
                  color: tokens.bgSurface,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                  border: Border.all(color: tokens.accentPrimaryBorder),
                ),
                child: Text(
                  info.badge,
                  style: type.metaMono.copyWith(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: tokens.accentPrimary,
                  ),
                ),
              ),
              Text(
                '点击直达',
                style: type.metaMono.copyWith(
                  fontSize: 10.5,
                  color: tokens.accentPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            info.title,
            style: type.uiLabel.copyWith(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: tokens.inkPrimary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 1),
          Text(
            info.subtitle,
            style: type.metaMono.copyWith(
              fontSize: 11,
              color: tokens.inkSecondary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (target is ThreadLinkTarget) ...<Widget>[
          EditorialButton(
            key: const Key('unified_search_forum_link_peek_btn'),
            label: '速览',
            variant: EditorialButtonVariant.subtle,
            compact: true,
            onPressed: () =>
                unawaited(_openPastedForumLink(mode: ForumLinkOpenMode.peek)),
          ),
          const SizedBox(width: 6),
        ],
        FilledButton(
          key: const Key('unified_search_forum_link_open_btn'),
          style: FilledButton.styleFrom(
            backgroundColor: tokens.accentPrimary,
            foregroundColor: tokens.inkOnAccent,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            ),
            elevation: 0,
          ),
          onPressed: () =>
              unawaited(_openPastedForumLink(mode: ForumLinkOpenMode.direct)),
          child: Text(
            stackActions ? '直达' : '直达打开',
            style: type.uiLabel.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: tokens.inkOnAccent,
            ),
          ),
        ),
      ],
    );
    return Container(
      key: const Key('unified_search_forum_link_card'),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: tokens.accentPrimarySoft,
        border: Border(bottom: BorderSide(color: tokens.accentPrimaryBorder)),
      ),
      child: stackActions
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                infoSection,
                const SizedBox(height: 8),
                Align(alignment: Alignment.centerRight, child: actions),
              ],
            )
          : Row(
              children: <Widget>[
                Expanded(child: infoSection),
                const SizedBox(width: 10),
                actions,
              ],
            ),
    );
  }

  Widget _buildTrackTabs(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required int localCount,
    required int? remoteCount,
    required bool supportsRemote,
    required bool aiRunning,
    required bool aiUnread,
  }) {
    final showBadge = MediaQuery.sizeOf(context).width >= 380;
    Widget tab({
      required Key key,
      required bool active,
      required IconData icon,
      required String label,
      required String badge,
      required Color accent,
      required Color accentSoft,
      required VoidCallback? onTap,
      bool showLiveDot = false,
      bool liveDotRunning = false,
    }) {
      return Expanded(
        child: InkWell(
          key: key,
          onTap: onTap,
          child: Container(
            padding: EdgeInsets.symmetric(
              vertical: DejavuLayoutProfile.of(context).isShortViewport ? 5 : 9,
              horizontal: 6,
            ),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: active ? accent : Colors.transparent,
                  width: 2,
                ),
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(
                    icon,
                    size: 13.5,
                    color: active ? accent : tokens.inkMuted,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.uiLabel.copyWith(
                      fontSize: 12.5,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      color: active ? tokens.inkPrimary : tokens.inkMuted,
                    ),
                  ),
                  if (showLiveDot) ...<Widget>[
                    const SizedBox(width: 5),
                    AiStatusBreathingDot(
                      key: const Key('unified_track_ai_live_dot'),
                      running: liveDotRunning,
                      size: 5.5,
                    ),
                  ] else if (showBadge && badge.isNotEmpty) ...<Widget>[
                    const SizedBox(width: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5.5,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: active ? accentSoft : tokens.bgSubtle,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rPill,
                        ),
                      ),
                      child: Text(
                        badge,
                        maxLines: 1,
                        style: type.metaMono.copyWith(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: active ? accent : tokens.inkSecondary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    final hasQuery = _queryCtrl.text.trim().isNotEmpty;
    return Container(
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Row(
        children: <Widget>[
          tab(
            key: const Key('unified_track_local'),
            active: _track == UnifiedSearchTrack.local,
            icon: FLucideIcons.database,
            label: '本地即时',
            // Counts belong to literal matching, not to a ranking.
            badge: _localMode == LocalSearchMode.similar
                ? ''
                : hasQuery
                ? '$localCount · 0ms'
                : '0ms',
            accent: tokens.accentPrimary,
            accentSoft: tokens.accentPrimarySoft,
            onTap: () => _switchTrack(UnifiedSearchTrack.local),
          ),
          tab(
            key: const Key('unified_track_ai'),
            active: _track == UnifiedSearchTrack.ai,
            icon: FLucideIcons.sparkles,
            label: 'AI 搜索',
            badge: 'Agent',
            accent: tokens.accentAi,
            accentSoft: tokens.accentAiSoft,
            showLiveDot: aiRunning || aiUnread,
            liveDotRunning: aiRunning,
            onTap: () => _switchTrack(UnifiedSearchTrack.ai),
          ),
          if (supportsRemote)
            tab(
              key: const Key('unified_track_remote'),
              active: _track == UnifiedSearchTrack.remote,
              icon: FLucideIcons.globe,
              label: '4D4Y 论坛',
              badge: remoteCount != null ? '$remoteCount' : 'search.php',
              accent: tokens.accentPrimary,
              accentSoft: tokens.accentPrimarySoft,
              onTap: () => _switchTrack(UnifiedSearchTrack.remote),
            ),
        ],
      ),
    );
  }

  void _setBoardFilter(String? nextBoardId) {
    if (_boardFilter == nextBoardId) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() => _boardFilter = nextBoardId);
    unawaited(_loadRecent());
    _refreshLocal();
  }

  Widget _buildBoardScopeStrip(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    bool accentAi = false,
  }) {
    final visibleRoots = ref.watch(visibleRootBoardsProvider);
    if (visibleRoots.isEmpty) return const SizedBox.shrink();
    final activeFg = accentAi ? tokens.accentAi : tokens.accentPrimary;
    final activeBg = accentAi ? tokens.accentAiSoft : tokens.accentPrimarySoft;
    final activeBorder = accentAi
        ? tokens.accentAiBorder
        : tokens.accentPrimaryBorder;

    if (visibleRoots.length == 1) {
      final only = visibleRoots.first;
      return Container(
        key: const Key('search_single_board_scope_badge'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: tokens.bgCanvas,
          border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
        ),
        child: Row(
          children: <Widget>[
            Icon(FLucideIcons.newspaper, size: 12, color: tokens.inkMuted),
            const SizedBox(width: 6),
            Text(
              '搜索范围：${only.name}',
              style: type.metaMono.copyWith(
                fontSize: 11,
                color: tokens.inkSecondary,
              ),
            ),
          ],
        ),
      );
    }

    Widget scopeChip({
      required Key key,
      required String label,
      required bool active,
      required VoidCallback onTap,
    }) {
      return Material(
        color: active ? activeBg : tokens.bgSubtle,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        child: InkWell(
          key: key,
          onTap: onTap,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(
                color: active ? activeBorder : tokens.borderSubtle,
              ),
            ),
            child: Text(
              label,
              maxLines: 1,
              style: type.uiLabel.copyWith(
                fontSize: 11,
                fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                color: active ? activeFg : tokens.inkSecondary,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      key: const Key('search_board_scope_bar'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: tokens.bgCanvas,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: <Widget>[
            Text(
              '版块',
              style: type.metaMono.copyWith(
                fontSize: 10.5,
                color: tokens.inkMuted,
              ),
            ),
            const SizedBox(width: 8),
            for (final board in visibleRoots) ...<Widget>[
              scopeChip(
                key: ValueKey<String>('search_scope_board_${board.id}'),
                label: board.name,
                active: _boardFilter == board.id,
                onTap: () => _setBoardFilter(board.id),
              ),
              const SizedBox(width: 6),
            ],
            scopeChip(
              key: const Key('search_scope_board_all'),
              label: '全部已订阅',
              active: _boardFilter == null,
              onTap: () => _setBoardFilter(null),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLocalScopeBar(DejavuThemeTokens tokens, DejavuTypography type) {
    final similar = _localMode == LocalSearchMode.similar;
    final items = <(LocalSearchCategory, String)>[
      (LocalSearchCategory.all, '全部'),
      (LocalSearchCategory.post, '正文'),
      if (!similar) (LocalSearchCategory.thread, '主题'),
      (LocalSearchCategory.note, '笔记'),
      (LocalSearchCategory.favorite, '收藏'),
      if (!similar) (LocalSearchCategory.footprint, '足迹'),
      (LocalSearchCategory.ai, 'AI'),
    ];
    final hasQuery = _queryCtrl.text.trim().isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildBoardScopeStrip(tokens, type),
        Container(
          decoration: BoxDecoration(
            color: tokens.bgSurface,
            border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
          ),
          height: 42,
          child: Row(
            children: <Widget>[
              Expanded(
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (context, index) {
                    final (cat, label) = items[index];
                    final active = _localCategory == cat;
                    final isAi = cat == LocalSearchCategory.ai;
                    // A ranking has no meaningful total.
                    final count = hasQuery && !similar
                        ? (_localResult?.countFor(cat) ?? 0)
                        : null;
                    final activeFg = isAi
                        ? tokens.accentAi
                        : tokens.accentPrimary;
                    final activeBg = isAi
                        ? tokens.accentAiSoft
                        : tokens.accentPrimarySoft;
                    final activeBorder = isAi
                        ? tokens.accentAiBorder
                        : tokens.accentPrimaryBorder;
                    return Material(
                      color: active ? activeBg : tokens.bgCanvas,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rPill,
                      ),
                      child: InkWell(
                        key: Key('local_scope_${cat.name}'),
                        onTap: () {
                          if (_localCategory == cat) return;
                          unawaited(HapticFeedback.selectionClick());
                          setState(() => _localCategory = cat);
                          _refreshLocal();
                        },
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rPill,
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rPill,
                            ),
                            border: Border.all(
                              color: active
                                  ? activeBorder
                                  : tokens.borderSubtle,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                label,
                                style: type.uiLabel.copyWith(
                                  fontSize: 11.5,
                                  fontWeight: active
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: active
                                      ? activeFg
                                      : tokens.inkSecondary,
                                ),
                              ),
                              if (count != null) ...<Widget>[
                                const SizedBox(width: 4),
                                Text(
                                  '$count',
                                  style: type.metaMono.copyWith(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: active ? activeFg : tokens.inkMuted,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              // Chips fade out here instead of being cut by the switch.
              SizedBox(
                width: 0,
                child: OverflowBox(
                  maxWidth: 20,
                  alignment: Alignment.centerRight,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: <Color>[
                            tokens.bgSurface.withValues(alpha: 0),
                            tokens.bgSurface,
                          ],
                        ),
                      ),
                      child: const SizedBox(width: 20, height: 41),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: LocalSearchModeSwitch(
                  exactAvailable: _seed == null,
                  mode: _localMode,
                  onChanged: _setLocalMode,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRemoteFilterBar(
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    final catalog = ref.watch(boardCatalogProvider);
    final visibleRoots = ref.watch(visibleRootBoardsProvider);
    final hasMultiBoardFilter = visibleRoots.length > 1 && _boardFilter != null;
    final activeFilterCount =
        (hasMultiBoardFilter ? 1 : 0) +
        (_remoteDays > 0 ? 1 : 0) +
        (_remoteFilter == ForumSearchFilter.digest ? 1 : 0);

    String filterSummaryLabel() {
      if (activeFilterCount == 0) return '全部筛选';
      if (activeFilterCount == 1) {
        if (hasMultiBoardFilter) return catalog.label(_boardFilter!);
        if (_remoteDays > 0) return _remoteDaysLabel(_remoteDays);
        return '仅精华';
      }
      return '已筛选 · $activeFilterCount';
    }

    Widget modeChip(ForumSearchType mode, String label) {
      final active = _remoteType == mode;
      return Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: Key('remote_mode_${mode.name}'),
          onTap: () {
            if (_remoteType == mode) return;
            unawaited(HapticFeedback.selectionClick());
            setState(() => _remoteType = mode);
            if (_queryCtrl.text.trim().isNotEmpty) {
              unawaited(_runRemoteSearch());
            }
          },
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
            decoration: BoxDecoration(
              color: active ? tokens.accentPrimarySoft : tokens.bgSurface,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
              border: Border.all(
                color: active
                    ? tokens.accentPrimaryBorder
                    : tokens.borderSubtle,
              ),
            ),
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: type.uiLabel.copyWith(
                fontSize: 11.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? tokens.accentPrimary : tokens.inkSecondary,
              ),
            ),
          ),
        ),
      );
    }

    final modeSwitch = Row(
      key: const Key('remote_mode_toggle'),
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        modeChip(ForumSearchType.title, '标题'),
        const SizedBox(width: 6),
        modeChip(ForumSearchType.fulltext, '全文'),
      ],
    );

    final sortButton = EditorialToolbarDropdownButton(
      key: const Key('remote_sort_toggle'),
      anchorKey: _remoteSortBtnKey,
      icon: FLucideIcons.arrowUpDown,
      label: _remoteSortLabel(_remoteSort),
      active: _remoteSort != ThreadListSort.lastPost,
      onTap: () => unawaited(_showRemoteSortMenu(context)),
    );

    return Container(
      constraints: const BoxConstraints(minHeight: 40),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: tokens.bgCanvas,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(12) / 12.0;
          final effectiveWidth = constraints.maxWidth / scale;
          final showInlineReset =
              activeFilterCount > 0 && effectiveWidth >= 500;

          final filterCluster = Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Flexible(
                child: EditorialToolbarDropdownButton(
                  key: const Key('remote_filters_toggle'),
                  anchorKey: _remoteFilterBtnKey,
                  icon: FLucideIcons.listFilter,
                  label: filterSummaryLabel(),
                  active: activeFilterCount > 0,
                  onTap: () => unawaited(_showRemoteFilterMenu(context)),
                ),
              ),
              if (showInlineReset) ...<Widget>[
                const SizedBox(width: 6),
                GestureDetector(
                  key: const Key('remote_filter_reset_inline'),
                  onTap: _resetRemoteFilters,
                  child: Text(
                    '清空',
                    style: type.uiLabel.copyWith(
                      fontSize: 11.5,
                      color: tokens.inkMuted,
                    ),
                  ),
                ),
              ],
            ],
          );

          if (effectiveWidth < 310) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: filterCluster,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(child: sortButton),
                  ],
                ),
                const SizedBox(height: 6),
                Center(child: modeSwitch),
              ],
            );
          }

          return Row(
            children: <Widget>[
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: filterCluster,
                ),
              ),
              const SizedBox(width: 6),
              modeSwitch,
              const SizedBox(width: 6),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: sortButton,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _resetRemoteFilters() {
    final visibleRoots = ref.read(visibleRootBoardsProvider);
    setState(() {
      _boardFilter = visibleRoots.length == 1 ? visibleRoots.first.id : null;
      _remoteDays = 0;
      _remoteFilter = ForumSearchFilter.all;
    });
    if (_queryCtrl.text.trim().isNotEmpty) {
      unawaited(_runRemoteSearch());
    }
  }

  static String _remoteDaysLabel(int days) => days == 0 ? '全部时间' : '近 $days 天';

  static String _remoteSortLabel(ThreadListSort sort) => switch (sort) {
    ThreadListSort.lastPost => '按末回',
    ThreadListSort.dateline => '按发帖',
    ThreadListSort.replies => '按回复',
    ThreadListSort.views => '按浏览',
  };

  Future<void> _showRemoteSortMenu(BuildContext context) async {
    final profile = DejavuLayoutProfile.of(context);
    final isWide =
        profile.usesMasterDetail && !profile.prefersFullscreenCompactModals;
    final anchorRect = editorialAnchorRectFromContext(
      _remoteSortBtnKey.currentContext,
    );

    const options = <({Key key, ThreadListSort value, String label})>[
      (
        key: Key('remote_sort_lastpost'),
        value: ThreadListSort.lastPost,
        label: '按末回',
      ),
      (
        key: Key('remote_sort_dateline'),
        value: ThreadListSort.dateline,
        label: '按发帖',
      ),
      (
        key: Key('remote_sort_replies'),
        value: ThreadListSort.replies,
        label: '按回复',
      ),
      (
        key: Key('remote_sort_views'),
        value: ThreadListSort.views,
        label: '按浏览',
      ),
    ];

    Widget buildBody(VoidCallback close) {
      return Builder(
        builder: (ctx) {
          final tokens = DejavuThemeTokens.of(ctx);
          final type = DejavuTypography.of(ctx);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '排序方式',
                style: type.microCaps.copyWith(
                  fontSize: 10.5,
                  color: tokens.inkMuted,
                ),
              ),
              const SizedBox(height: 6),
              for (final opt in options)
                InkWell(
                  key: opt.key,
                  onTap: () {
                    final changed = _remoteSort != opt.value;
                    setState(() => _remoteSort = opt.value);
                    close();
                    if (changed && _queryCtrl.text.trim().isNotEmpty) {
                      unawaited(_runRemoteSearch());
                    }
                  },
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: _remoteSort == opt.value
                          ? tokens.accentPrimarySoft
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rSm,
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            opt.label,
                            style: type.uiLabel.copyWith(
                              fontSize: 12.5,
                              fontWeight: _remoteSort == opt.value
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: _remoteSort == opt.value
                                  ? tokens.accentPrimary
                                  : tokens.inkPrimary,
                            ),
                          ),
                        ),
                        if (_remoteSort == opt.value) ...<Widget>[
                          const SizedBox(width: 6),
                          Icon(
                            FLucideIcons.check,
                            size: 13.5,
                            color: tokens.accentPrimary,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      );
    }

    if (isWide) {
      await showEditorialAnchoredPopover<void>(
        context: context,
        anchorRect: anchorRect,
        width: 196,
        margin: 12,
        gap: 6,
        align: EditorialPopoverHorizontalAlign.right,
        barrierLabel: '关闭排序选择',
        surfaceKey: const Key('remote_sort_popover'),
        padding: const EdgeInsets.all(10),
        builder: (popCtx, close) => buildBody(close),
      );
      return;
    }

    await showEditorialAdaptiveSheet<void>(
      context: context,
      builder: (sheetCtx, _) => EditorialSheetContainer(
        title: '排序方式 · 4D4Y 论坛',
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Material(
          type: MaterialType.transparency,
          child: buildBody(() => Navigator.of(sheetCtx).pop()),
        ),
      ),
    );
  }

  Future<void> _showRemoteFilterMenu(BuildContext context) async {
    final profile = DejavuLayoutProfile.of(context);
    final isWide =
        profile.usesMasterDetail && !profile.prefersFullscreenCompactModals;
    final anchorRect = editorialAnchorRectFromContext(
      _remoteFilterBtnKey.currentContext,
    );
    final roots = ref.read(visibleRootBoardsProvider);

    Widget buildBody(VoidCallback close) {
      return StatefulBuilder(
        builder: (ctx, setLocal) {
          final tokens = DejavuThemeTokens.of(ctx);
          final type = DejavuTypography.of(ctx);
          final hasActive =
              _boardFilter != null ||
              _remoteDays > 0 ||
              _remoteFilter == ForumSearchFilter.digest;

          void triggerRemote() {
            if (_queryCtrl.text.trim().isNotEmpty) {
              unawaited(_runRemoteSearch());
            }
          }

          Widget radioRow({
            Key? key,
            required String label,
            required bool selected,
            required VoidCallback onTap,
          }) {
            return InkWell(
              key: key,
              onTap: onTap,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 6.5,
                ),
                decoration: BoxDecoration(
                  color: selected
                      ? tokens.accentPrimarySoft
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.uiLabel.copyWith(
                          fontSize: 12.5,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: selected
                              ? tokens.accentPrimary
                              : tokens.inkPrimary,
                        ),
                      ),
                    ),
                    if (selected) ...<Widget>[
                      const SizedBox(width: 6),
                      Icon(
                        FLucideIcons.check,
                        size: 13.5,
                        color: tokens.accentPrimary,
                      ),
                    ],
                  ],
                ),
              ),
            );
          }

          Widget choiceChips<T>({
            required List<({Key key, T value, String label})> options,
            required T current,
            required ValueChanged<T> onSelect,
          }) {
            return Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final opt in options)
                  InkWell(
                    key: opt.key,
                    onTap: () => onSelect(opt.value),
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: current == opt.value
                            ? tokens.accentPrimarySoft
                            : tokens.bgSurface,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rSm,
                        ),
                        border: Border.all(
                          color: current == opt.value
                              ? tokens.accentPrimaryBorder
                              : tokens.borderSubtle,
                        ),
                      ),
                      child: Text(
                        opt.label,
                        style: type.uiLabel.copyWith(
                          fontSize: 11.5,
                          fontWeight: current == opt.value
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: current == opt.value
                              ? tokens.accentPrimary
                              : tokens.inkSecondary,
                        ),
                      ),
                    ),
                  ),
              ],
            );
          }

          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '主题范围',
                        style: type.microCaps.copyWith(
                          fontSize: 10.5,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                    TextButton(
                      key: const Key('remote_filter_reset_btn'),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        minimumSize: const Size(0, 24),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: hasActive
                          ? () {
                              _resetRemoteFilters();
                              close();
                            }
                          : null,
                      child: Text(
                        '重置',
                        style: type.uiLabel.copyWith(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: hasActive
                              ? tokens.accentPrimary
                              : tokens.inkMuted.withValues(alpha: 0.45),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                radioRow(
                  key: const Key('remote_filter_all_scope'),
                  label: '全部主题',
                  selected: _remoteFilter == ForumSearchFilter.all,
                  onTap: () {
                    setState(() => _remoteFilter = ForumSearchFilter.all);
                    setLocal(() {});
                    triggerRemote();
                  },
                ),
                radioRow(
                  key: const Key('remote_filter_digest'),
                  label: '仅看精华主题',
                  selected: _remoteFilter == ForumSearchFilter.digest,
                  onTap: () {
                    setState(() => _remoteFilter = ForumSearchFilter.digest);
                    setLocal(() {});
                    triggerRemote();
                  },
                ),
                const SizedBox(height: 8),
                Divider(height: 1, color: tokens.borderSubtle),
                const SizedBox(height: 8),
                Text(
                  '时间范围',
                  style: type.microCaps.copyWith(
                    fontSize: 10.5,
                    color: tokens.inkMuted,
                  ),
                ),
                const SizedBox(height: 6),
                choiceChips<int>(
                  current: _remoteDays,
                  options: [
                    for (final days in ForumSearchQuery.supportedDays)
                      (
                        key: Key('remote_filter_days_$days'),
                        value: days,
                        label: _remoteDaysLabel(days),
                      ),
                  ],
                  onSelect: (next) {
                    setState(() => _remoteDays = next);
                    setLocal(() {});
                    triggerRemote();
                  },
                ),
                if (roots.length > 1) ...<Widget>[
                  const SizedBox(height: 8),
                  Divider(height: 1, color: tokens.borderSubtle),
                  const SizedBox(height: 8),
                  Text(
                    '来源版块',
                    style: type.microCaps.copyWith(
                      fontSize: 10.5,
                      color: tokens.inkMuted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  radioRow(
                    key: const Key('remote_filter_board_all'),
                    label: '全部已订阅',
                    selected: _boardFilter == null,
                    onTap: () {
                      setState(() => _boardFilter = null);
                      setLocal(() {});
                      triggerRemote();
                    },
                  ),
                  for (final b in roots)
                    radioRow(
                      key: ValueKey<String>('remote_filter_board_${b.id}'),
                      label: b.name,
                      selected: _boardFilter == b.id,
                      onTap: () {
                        setState(
                          () =>
                              _boardFilter = _boardFilter == b.id ? null : b.id,
                        );
                        setLocal(() {});
                        triggerRemote();
                      },
                    ),
                ],
              ],
            ),
          );
        },
      );
    }

    if (isWide) {
      await showEditorialAnchoredPopover<void>(
        context: context,
        anchorRect: anchorRect,
        width: 288,
        margin: 12,
        gap: 6,
        align: EditorialPopoverHorizontalAlign.left,
        barrierLabel: '关闭论坛筛选',
        surfaceKey: const Key('remote_filter_popover'),
        padding: const EdgeInsets.all(12),
        builder: (popCtx, close) => buildBody(close),
      );
      return;
    }

    await showEditorialAdaptiveSheet<void>(
      context: context,
      builder: (sheetCtx, _) => EditorialSheetContainer(
        title: '筛选 · 4D4Y 论坛',
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Material(
          type: MaterialType.transparency,
          child: buildBody(() => Navigator.of(sheetCtx).pop()),
        ),
      ),
    );
  }

  Widget _buildLocalBody(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required String query,
    required bool supportsRemote,
  }) {
    if (_seed != null) {
      return ListView(
        key: const ValueKey<String>('unified_local_seed_list'),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 20),
        children: _buildSimilarResults(tokens, type, ''),
      );
    }
    if (query.isEmpty) {
      return ListView(
        key: const ValueKey<String>('unified_local_recent_list'),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 18),
        children: <Widget>[
          _sectionHeader(tokens, type, '零输入 · 最近阅读足迹'),
          if (_recentLocal.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: Text(
                  '输入关键词即时搜索本地缓存正文、主题、划线笔记、收藏、足迹与 AI 归档',
                  textAlign: TextAlign.center,
                  style: type.uiLabel.copyWith(color: tokens.inkMuted),
                ),
              ),
            )
          else
            for (var i = 0; i < _recentLocal.length; i++)
              _buildLocalHitCard(
                tokens,
                type,
                _recentLocal[i],
                '',
                selected: widget.isDialog && i == _selectedLocalIdx,
              ),
        ],
      );
    }

    if (_localLoading && _localResult == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  EditorialBreathingDot(color: tokens.accentPrimary, size: 6.5),
                  const SizedBox(width: 8),
                  Text(
                    '正在检索本地缓存…',
                    style: type.metaMono.copyWith(
                      fontSize: 11.5,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: 140,
                child: EditorialAiHairline(
                  phase: EditorialAiProgressPhase.tooling,
                  color: tokens.accentPrimary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final result = _localResult;
    final hits = result?.hits ?? const <UnifiedLocalHit>[];

    return ListView(
      key: const ValueKey<String>('unified_local_results_list'),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 20),
      children: <Widget>[
        if (_localMode == LocalSearchMode.similar)
          ..._buildSimilarResults(tokens, type, query)
        else if (hits.isEmpty) ...<Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 22),
            decoration: BoxDecoration(
              color: tokens.bgSurface,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: Column(
              children: <Widget>[
                Text(
                  '本地缓存与档案中未找到「$query」',
                  style: type.uiLabel.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  '仅检索已缓存页、主题元数据、收藏、足迹、朱批笔记与 AI 归档',
                  textAlign: TextAlign.center,
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    color: tokens.inkMuted,
                  ),
                ),
              ],
            ),
          ),
          ..._buildSimilarPreview(tokens, type, query),
        ] else if (_localCategory == LocalSearchCategory.all)
          ..._buildGroupedLocalSections(tokens, type, hits, query)
        else ...<Widget>[
          _sectionHeader(
            tokens,
            type,
            '${_categoryHeading(_localCategory)} · ${hits.length} 条',
          ),
          for (var i = 0; i < hits.length; i++)
            _buildLocalHitCard(
              tokens,
              type,
              hits[i],
              query,
              selected: widget.isDialog && i == _selectedLocalIdx,
            ),
        ],
        _buildLocalHandoffCard(
          tokens,
          type,
          query,
          supportsRemote: supportsRemote,
        ),
      ],
    );
  }

  void _enableSemanticSearch() =>
      unawaited(enableSemanticSearch(context, _semantic));

  List<Widget> _buildSimilarResults(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    String query,
  ) {
    if (_semantic.downloading) {
      return <Widget>[SimilarProgressLine(service: _semantic)];
    }
    if (!_semantic.enabled) {
      return <Widget>[
        SimilarSetupCard(service: _semantic, onEnable: _enableSemanticSearch),
      ];
    }
    final seed = _seed;
    final literal = seed == null ? _literalHits : const <UnifiedLocalHit>[];
    final shown = literal.take(literalHitsInSimilar).toList();
    final cards = _similar.cards;
    final shortened = seed is FloorSeed && _similar.wholeThread;
    return <Widget>[
      SimilarProgressLine(
        service: _semantic,
        onRefresh: cards.length < similarResultLimit
            ? null
            : () => _updateSimilar(refresh: true),
      ),
      if (shortened)
        Padding(
          key: const Key('similar_whole_thread'),
          padding: const EdgeInsets.fromLTRB(2, 2, 2, 4),
          child: Text(
            '${seed.floor == null ? '这一楼' : '#${seed.floor} 楼'}太短，已改按整帖查找。',
            style: type.uiLabel.copyWith(
              fontSize: 11.5,
              color: tokens.inkSecondary,
            ),
          ),
        ),
      _sectionHeader(tokens, type, '按意思接近排列，未必都相关'),
      for (var i = 0; i < shown.length; i++)
        _buildLocalHitCard(
          tokens,
          type,
          shown[i],
          query,
          literalBadge: true,
          selected: widget.isDialog && i == _selectedLocalIdx,
        ),
      if (literal.length > shown.length)
        _sectionHeader(
          tokens,
          type,
          '另有 ${literal.length - shown.length} 条字面命中',
          trailingLabel: '按精确查看 →',
          onTrailingTap: () => _setLocalMode(LocalSearchMode.exact),
        ),
      for (var i = 0; i < cards.length; i++)
        // Cards of the previous query stay in place, dimmed, until replaced.
        Opacity(
          opacity: _similarAnswers(query) ? 1 : .45,
          child: IgnorePointer(
            ignoring: !_similarAnswers(query),
            child: _buildLocalHitCard(
              tokens,
              type,
              cards[i].hit,
              '',
              similar: cards[i],
              selected:
                  widget.isDialog && shown.length + i == _selectedLocalIdx,
            ),
          ),
        ),
      if (_similar.failed)
        _buildSimilarNotice(tokens, type, '相似搜索没有完成', retry: true)
      else if (!_similar.searched && _similar.loading)
        const EditorialAiHairline(phase: EditorialAiProgressPhase.tooling)
      else if (_semantic.phase != SemanticPhase.indexing &&
          _similar.searched &&
          _similarAnswers(query) &&
          cards.isEmpty &&
          shown.isEmpty)
        _buildSimilarNotice(tokens, type, '这一类还没有可比较的内容'),
    ];
  }

  /// Picks up where literal search found nothing.
  List<Widget> _buildSimilarPreview(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    String query,
  ) {
    if (_localLoading) return const <Widget>[];
    if (!_semantic.enabled) {
      return <Widget>[
        const SizedBox(height: 10),
        if (_semantic.downloading)
          SimilarProgressLine(service: _semantic)
        else
          SimilarSetupCard(service: _semantic, onEnable: _enableSemanticSearch),
      ];
    }
    final cards = _similar.cards.take(similarPreviewCount).toList();
    if (cards.isEmpty || !_similarAnswers(query)) return const <Widget>[];
    return <Widget>[
      const SizedBox(height: 10),
      _sectionHeader(
        tokens,
        type,
        // Early on the best of what is there may still be far off.
        _semantic.remaining > 0 ? '内容还没整理完，目前这几条最接近' : '这几条意思相近',
        trailingLabel: '按相似查看 →',
        onTrailingTap: () => _setLocalMode(LocalSearchMode.similar),
      ),
      for (var i = 0; i < cards.length; i++)
        _buildLocalHitCard(
          tokens,
          type,
          cards[i].hit,
          '',
          similar: cards[i],
          selected: widget.isDialog && i == _selectedLocalIdx,
        ),
    ];
  }

  Widget _buildSimilarNotice(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    String text, {
    bool retry = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Column(
      children: <Widget>[
        Text(text, style: type.uiLabel.copyWith(color: tokens.inkMuted)),
        if (retry) ...<Widget>[
          const SizedBox(height: 8),
          EditorialButton(
            key: const Key('similar_retry'),
            label: '重试',
            compact: true,
            variant: EditorialButtonVariant.subtle,
            onPressed: _updateSimilar,
          ),
        ],
      ],
    ),
  );

  List<Widget> _buildGroupedLocalSections(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    List<UnifiedLocalHit> allHits,
    String query,
  ) {
    const order = <LocalSearchCategory>[
      LocalSearchCategory.post,
      LocalSearchCategory.thread,
      LocalSearchCategory.note,
      LocalSearchCategory.favorite,
      LocalSearchCategory.footprint,
      LocalSearchCategory.ai,
    ];
    final widgets = <Widget>[];
    var flatIndex = 0;
    for (final cat in order) {
      final group = allHits.where((h) => h.category == cat).toList();
      if (group.isEmpty) continue;
      widgets.add(
        _sectionHeader(
          tokens,
          type,
          '${_categoryHeading(cat)} · ${group.length}',
          trailingLabel: group.length > 3
              ? '查看全部 ${group.length} 条 →'
              : '仅看此类 →',
          onTrailingTap: () {
            setState(() {
              _localCategory = cat;
              _selectedLocalIdx = null;
            });
            unawaited(_runLocalSearch(query));
          },
        ),
      );
      for (final hit in group.take(3)) {
        final idx = flatIndex++;
        widgets.add(
          _buildLocalHitCard(
            tokens,
            type,
            hit,
            query,
            selected: widget.isDialog && idx == _selectedLocalIdx,
          ),
        );
      }
    }
    return widgets;
  }

  Widget _buildRemoteBody(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required String query,
  }) {
    if (query.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(FLucideIcons.globe, size: 28, color: tokens.inkMuted),
              const SizedBox(height: 10),
              Text(
                '4D4Y 论坛远端检索（search.php）',
                style: type.uiLabel.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                '输入关键词后点击「检索」或按 Enter 发送请求，支持标题与帖子全文精确跳楼。',
                textAlign: TextAlign.center,
                style: type.uiLabel.copyWith(
                  fontSize: 12,
                  color: tokens.inkMuted,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_remoteLoading) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  EditorialBreathingDot(color: tokens.accentPrimary, size: 6.5),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      '正在检索 4D4Y（${_remoteType == ForumSearchType.fulltext ? '帖子全文' : '标题'}）…',
                      style: type.metaMono.copyWith(
                        fontSize: 11.5,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: 180,
                child: EditorialAiHairline(
                  phase: EditorialAiProgressPhase.tooling,
                  color: tokens.accentPrimary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final isFulltext = _remoteType == ForumSearchType.fulltext;
    final hasRemoteResults = isFulltext
        ? _remotePostHits.isNotEmpty
        : _remoteThreads.isNotEmpty;
    final fallbackHits = _localResult?.hits ?? const <UnifiedLocalHit>[];

    // Once results are on screen, a failed next page or floor jump is only a
    // notice below them. The list keeps its place and its scroll offset.
    final failed = _remoteError != null && !hasRemoteResults;
    final isTitleResultList =
        _remotePage != null && hasRemoteResults && !isFulltext;
    final list = ListView(
      key: const ValueKey<String>('unified_remote_results_list'),
      padding: isTitleResultList
          ? const EdgeInsets.only(bottom: 20)
          : const EdgeInsets.fromLTRB(12, 10, 12, 20),
      children: <Widget>[
        if (failed) ...<Widget>[
          _buildRemoteNotice(
            tokens,
            type,
            label: '重试',
            onPressed: () => unawaited(_runRemoteSearch()),
          ),
          const SizedBox(height: 10),
          if (fallbackHits.isNotEmpty) ...<Widget>[
            _sectionHeader(
              tokens,
              type,
              '已透明回退至本地缓存命中 · ${fallbackHits.length}',
            ),
            for (final hit in fallbackHits.take(10))
              _buildLocalHitCard(tokens, type, hit, query),
          ],
        ] else if (_remotePage == null) ...<Widget>[
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: tokens.bgSurface,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: Column(
              children: <Widget>[
                Text(
                  '准备在 4D4Y 检索「$query」',
                  style: type.uiLabel.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                EditorialButton(
                  label: '立即发起 search.php 检索',
                  icon: FLucideIcons.globe,
                  compact: true,
                  variant: EditorialButtonVariant.primary,
                  onPressed: () => unawaited(_runRemoteSearch()),
                ),
              ],
            ),
          ),
        ] else if (!hasRemoteResults) ...<Widget>[
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: tokens.bgSurface,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: Column(
              children: <Widget>[
                Text(
                  '${_remoteDays > 0 ? '近 $_remoteDays 天内' : ''}未找到含「$query」的${isFulltext ? '正文' : '标题'}',
                  style: type.uiLabel.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: <Widget>[
                    if (!isFulltext)
                      EditorialButton(
                        label: '改用「帖子全文 (pid)」重试',
                        compact: true,
                        variant: EditorialButtonVariant.subtle,
                        onPressed: () {
                          setState(
                            () => _remoteType = ForumSearchType.fulltext,
                          );
                          unawaited(_runRemoteSearch());
                        },
                      ),
                    EditorialButton(
                      key: const Key('unified_remote_empty_to_ai_btn'),
                      label: '转 AI 查证',
                      icon: FLucideIcons.sparkles,
                      compact: true,
                      variant: EditorialButtonVariant.ai,
                      onPressed: () =>
                          _jumpToAiWithCurrentQuery(includeRemote: true),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ] else ...<Widget>[
          Container(
            padding: isTitleResultList
                ? const EdgeInsets.symmetric(horizontal: 12, vertical: 6)
                : const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            margin: isTitleResultList
                ? EdgeInsets.zero
                : const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: tokens.bgSubtle,
              borderRadius: isTitleResultList
                  ? BorderRadius.zero
                  : BorderRadius.circular(DejavuThemeTokens.rSm),
              border: isTitleResultList
                  ? Border(bottom: BorderSide(color: tokens.borderSubtle))
                  : Border.all(color: tokens.borderSubtle),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '4D4Y ${isFulltext ? '全文检索' : '标题检索'} · 共 ${_remotePage!.totalCount} 条',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.metaMono.copyWith(
                      fontSize: 11,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '已载 ${isFulltext ? _remotePostHits.length : _remoteThreads.length}',
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    color: tokens.inkMuted,
                  ),
                ),
              ],
            ),
          ),
          if (isFulltext)
            for (final hit in _remotePostHits)
              _buildRemotePostCard(tokens, type, hit, query)
          else
            ColoredBox(
              color: tokens.bgSurface,
              child: Column(
                children: <Widget>[
                  for (var i = 0; i < _remoteThreads.length; i++)
                    _buildRemoteThreadFeedRow(
                      tokens,
                      _remoteThreads[i],
                      query,
                      showBottomBorder: i < _remoteThreads.length - 1,
                    ),
                ],
              ),
            ),
          if (_remotePage?.nextPagePath != null &&
              _remotePage!.nextPagePath!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Center(
                child: EditorialButton(
                  key: const Key('unified_search_remote_load_more'),
                  label: _remoteLoadingMore ? '加载下一页…' : '加载下一页结果',
                  compact: true,
                  variant: EditorialButtonVariant.subtle,
                  onPressed: _remoteLoadingMore
                      ? null
                      : () => unawaited(_runRemoteSearch(loadMore: true)),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: _buildRemoteToAiBridgeCard(tokens, type, query),
          ),
        ],
      ],
    );
    return Column(
      children: <Widget>[
        Expanded(child: list),
        if (_remoteError != null && !failed)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: _buildRemoteNotice(
              tokens,
              type,
              label: _remotePagingFailed ? '重试' : '知道了',
              onPressed: _remotePagingFailed
                  ? () => unawaited(_runRemoteSearch(loadMore: true))
                  : () => setState(() => _remoteError = null),
            ),
          ),
      ],
    );
  }

  Widget _buildRemoteNotice(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required String label,
    required VoidCallback onPressed,
  }) {
    final message = _remoteError!;
    final cooldown = _remoteCooldown;
    return Container(
      key: const Key('unified_search_remote_notice'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: tokens.semanticWarningSoft,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: tokens.semanticWarningBorder),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              // The forum's own message usually names the seconds already.
              cooldown == null || message.contains('秒')
                  ? message
                  : '$message（冷却 ${cooldown.inSeconds}s）',
              style: type.uiLabel.copyWith(
                fontSize: 12,
                color: tokens.semanticWarning,
              ),
            ),
          ),
          const SizedBox(width: 8),
          EditorialButton(
            label: label,
            compact: true,
            variant: EditorialButtonVariant.subtle,
            onPressed: onPressed,
          ),
        ],
      ),
    );
  }

  Widget _buildLocalHitCard(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    UnifiedLocalHit hit,
    String query, {
    bool selected = false,
    bool literalBadge = false,
    SemanticHit? similar,
  }) {
    final isAi = hit.isAiChannel;
    final isNote = hit.category == LocalSearchCategory.note;
    final excerptStyle = type.uiLabel.copyWith(
      fontSize: 12,
      fontWeight: FontWeight.w400,
      color: tokens.inkSecondary,
      height: 1.5,
    );
    final tagColor = isAi
        ? tokens.accentAi
        : (isNote || hit.category == LocalSearchCategory.favorite
              ? tokens.accentPrimary
              : tokens.inkSecondary);
    final tagBg = isAi
        ? tokens.accentAiSoft
        : (isNote || hit.category == LocalSearchCategory.favorite
              ? tokens.accentPrimarySoft
              : tokens.bgSubtle);
    final tagBorder = isAi
        ? tokens.accentAiBorder
        : (isNote || hit.category == LocalSearchCategory.favorite
              ? tokens.accentPrimaryBorder
              : tokens.borderSubtle);

    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      decoration: BoxDecoration(
        color: selected ? tokens.bgActive : tokens.bgSurface,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(
          color: selected ? tokens.accentPrimaryBorder : tokens.borderSubtle,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: Key('search_hit_${hit.id}'),
          onTap: () => _openLocalHit(hit),
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          child: Container(
            padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
            decoration: BoxDecoration(
              border: (isAi || isNote)
                  ? Border(
                      left: BorderSide(
                        color: isAi ? tokens.accentAi : tokens.accentPrimary,
                        width: 2.5,
                      ),
                    )
                  : null,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hit.imageKey != null) ...[
                  ReadingThumbnail(hit.imageKey!, width: 56, height: 42),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      if (hit.imageKey != null)
                        Text(
                          '${hit.metaLabel} · ${_boardLabel(hit.boardId, hit.boardName)}${literalBadge ? ' · 字面命中' : ''}',
                          style: type.metaMono.copyWith(
                            color: isAi
                                ? tokens.accentAi
                                : tokens.accentPrimary,
                            fontSize: 10.5,
                          ),
                        )
                      else
                        Row(
                          children: <Widget>[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5.5,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: tagBg,
                                borderRadius: BorderRadius.circular(
                                  DejavuThemeTokens.rXs,
                                ),
                                border: Border.all(color: tagBorder),
                              ),
                              child: Text(
                                _categoryShortTag(hit.category),
                                style: type.metaMono.copyWith(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: tagColor,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${_boardLabel(hit.boardId, hit.boardName)}${hit.floor != null ? ' · #${hit.floor}' : ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.metaMono.copyWith(
                                  fontSize: 10.5,
                                  color: tokens.inkMuted,
                                ),
                              ),
                            ),
                            Text(
                              '${literalBadge ? '字面命中 · ' : ''}${_formatTimestamp(hit.timestampMs)}',
                              style: type.metaMono.copyWith(
                                fontSize: 10.5,
                                color: tokens.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      const SizedBox(height: 4),
                      EditorialRuledText(
                        maxLines: 2,
                        buildHighlightedSearchSpan(
                          hit.title,
                          query,
                          baseStyle: type.uiLabel.copyWith(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: tokens.inkPrimary,
                            height: 1.38,
                          ),
                          tokens: tokens,
                          isAiChannel: isAi,
                        ),
                      ),
                      if (hit.snippet.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 3.5),
                        EditorialRuledText(
                          maxLines: similar == null ? 2 : 3,
                          similar == null
                              ? buildHighlightedSearchSpan(
                                  hit.snippet,
                                  query,
                                  baseStyle: excerptStyle,
                                  tokens: tokens,
                                  isAiChannel: isAi,
                                )
                              : similarExcerptSpan(
                                  similar,
                                  _similar.sentenceFor(hit),
                                  baseStyle: excerptStyle,
                                  tokens: tokens,
                                ),
                        ),
                      ],
                      if (hit.noteExcerpt != null &&
                          hit.noteExcerpt!.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 5),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.fromLTRB(8, 4.5, 8, 4.5),
                          decoration: BoxDecoration(
                            color: tokens.bgCanvas,
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rXs,
                            ),
                            border: Border(
                              left: BorderSide(
                                color: tokens.accentPrimary,
                                width: 2,
                              ),
                            ),
                          ),
                          child: EditorialRuledText(
                            maxLines: 2,
                            buildHighlightedSearchSpan(
                              '批注：${hit.noteExcerpt!}',
                              query,
                              baseStyle: type.uiLabel.copyWith(
                                fontSize: 11.5,
                                color: tokens.inkPrimary,
                              ),
                              tokens: tokens,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              hit.authorName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: type.metaMono.copyWith(
                                fontSize: 10.5,
                                color: tokens.inkMuted,
                              ),
                            ),
                          ),
                          if (hit.imageKey == null && hit.metaLabel != null)
                            Text(
                              hit.metaLabel!,
                              style: type.metaMono.copyWith(
                                fontSize: 10.5,
                                color: tokens.inkMuted,
                              ),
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
      ),
    );
  }

  Widget _buildRemoteThreadFeedRow(
    DejavuThemeTokens tokens,
    ThreadSummary thread,
    String query, {
    required bool showBottomBorder,
  }) {
    final adapter = ref.watch(forumAdapterProvider);
    final avatarCache = ref.watch(avatarCacheProvider);
    final trade = ref.watch(tradeExtensionProvider);
    final favoriteIds =
        ref.watch(favoriteThreadIdsProvider).asData?.value ?? const <String>{};
    final draftIds =
        ref.watch(draftThreadIdsProvider).asData?.value ?? const <String>{};
    final readState = deriveReadVisualState(
      thread,
      _remoteReadStates[thread.id],
    );
    final boardBadge = thread.boardId.isEmpty
        ? null
        : _boardLabel(thread.boardId, null);
    return EditorialFeedRow(
      key: Key('remote_thread_${thread.id}'),
      thread: thread,
      readState: readState,
      selected: false,
      hasAiSummary: _remoteSummarizedIds.contains(thread.id),
      avatarCache: avatarCache,
      avatarUri: thread.authorId.isNotEmpty && thread.authorId != '0'
          ? adapter.avatarUri(thread.authorId)
          : null,
      tradeExtension: trade,
      boardBadgeLabel: boardBadge,
      highlightQuery: query,
      isFavorited: favoriteIds.contains(thread.id),
      hasDraft: draftIds.contains(thread.id),
      showBottomBorder: showBottomBorder,
      onOpenThread: () => _openRemoteThread(thread),
      onOpenReplies: () => _openRemoteThread(thread, openReplies: true),
      onPrefetchIntent: () {},
    );
  }

  Widget _buildRemotePostCard(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    ForumSearchPostHit hit,
    String query,
  ) {
    final resolving = _resolvingPid == hit.postId;
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: Key('remote_post_${hit.postId}'),
          onTap: resolving ? null : () => unawaited(_openRemotePostHit(hit)),
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5.5,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.accentPrimarySoft,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rXs,
                        ),
                        border: Border.all(color: tokens.accentPrimaryBorder),
                      ),
                      child: Text(
                        resolving ? '定位中…' : '4D4Y 全文 · pid',
                        style: type.metaMono.copyWith(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: tokens.accentPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _boardLabel(hit.boardId, hit.boardName),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                    Text(
                      _formatTimestamp(hit.lastPostAt.millisecondsSinceEpoch),
                      style: type.metaMono.copyWith(
                        fontSize: 10.5,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                EditorialRuledText(
                  maxLines: 2,
                  buildHighlightedSearchSpan(
                    hit.title,
                    query,
                    baseStyle: type.uiLabel.copyWith(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkPrimary,
                      height: 1.38,
                    ),
                    tokens: tokens,
                  ),
                ),
                if (hit.snippet.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 3.5),
                  EditorialRuledText(
                    maxLines: 3,
                    buildHighlightedSearchSpan(
                      hit.snippet,
                      query,
                      baseStyle: type.uiLabel.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                        color: tokens.inkSecondary,
                        height: 1.5,
                      ),
                      tokens: tokens,
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '${hit.authorName} · pid=${hit.postId}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${hit.replyCount} 回 / ${hit.viewCount} 阅',
                      style: type.metaMono.copyWith(
                        fontSize: 10.5,
                        color: tokens.inkMuted,
                      ),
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

  Widget _buildLocalHandoffCard(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    String query, {
    required bool supportsRemote,
  }) {
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: tokens.borderStrong),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '进一步检索或 AI 查证「$query」',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.uiLabel.copyWith(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  supportsRemote
                      ? '可切至 4D4Y 论坛关键词检索，或交由 AI 搜索跨帖整理结论'
                      : '交由 AI 搜索跨本地缓存、划线笔记与历史日报整理结论',
                  style: type.metaMono.copyWith(
                    fontSize: 10.5,
                    color: tokens.inkMuted,
                  ),
                ),
              ],
            ),
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              if (supportsRemote)
                EditorialButton(
                  key: const Key('unified_search_handoff_remote_btn'),
                  label: '搜论坛',
                  icon: FLucideIcons.globe,
                  compact: true,
                  variant: EditorialButtonVariant.primary,
                  onPressed: _jumpToRemoteWithCurrentQuery,
                ),
              EditorialButton(
                key: const Key('unified_search_handoff_ai_btn'),
                label: 'AI 查证',
                icon: FLucideIcons.sparkles,
                compact: true,
                variant: EditorialButtonVariant.ai,
                onPressed: () =>
                    _jumpToAiWithCurrentQuery(includeRemote: _aiIncludeRemote),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRemoteToAiBridgeCard(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    String query,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: tokens.accentAiSoft,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: tokens.accentAiBorder),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 6,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Text(
            '想让 AI 帮你翻帖提炼「$query」的共识与分歧？',
            style: type.uiLabel.copyWith(
              fontSize: 12,
              color: tokens.inkPrimary,
            ),
          ),
          EditorialButton(
            key: const Key('unified_remote_tail_to_ai_btn'),
            label: '转 AI 查证',
            icon: FLucideIcons.sparkles,
            compact: true,
            variant: EditorialButtonVariant.ai,
            onPressed: () => _jumpToAiWithCurrentQuery(includeRemote: true),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    String title, {
    String? trailingLabel,
    VoidCallback? onTrailingTap,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 6, 2, 6),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.microCaps.copyWith(
                fontSize: 10.5,
                color: tokens.inkMuted,
              ),
            ),
          ),
          if (trailingLabel != null && onTrailingTap != null) ...<Widget>[
            const SizedBox(width: 8),
            InkWell(
              onTap: onTrailingTap,
              child: Text(
                trailingLabel,
                style: type.uiLabel.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: tokens.accentPrimary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDesktopFooter(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required bool aiRunning,
  }) {
    final enterHint = switch (_track) {
      UnifiedSearchTrack.local =>
        (!_inputFocus.hasFocus && _selectedLocalIdx != null) ? '打开选中' : '立即检索',
      UnifiedSearchTrack.ai => '发送提问',
      UnifiedSearchTrack.remote => '发起 search.php',
    };
    final escHint = _track == UnifiedSearchTrack.ai && _aiSourcesDrawerOpen
        ? '收起抽屉'
        : (_track == UnifiedSearchTrack.ai && _aiDockedCitation != null
              ? '收起证据'
              : (aiRunning ? '后台续跑' : '关闭'));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: tokens.bgSubtle.withValues(alpha: 0.55),
        border: Border(top: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Row(
        children: <Widget>[
          if (_track == UnifiedSearchTrack.local) ...<Widget>[
            const KeyCapBadge('↑↓'),
            const SizedBox(width: 5),
            Text(
              '选择',
              style: type.metaMono.copyWith(
                fontSize: 10.5,
                color: tokens.inkMuted,
              ),
            ),
            const SizedBox(width: 10),
          ],
          const KeyCapBadge('Tab'),
          const SizedBox(width: 5),
          Text(
            '切换 本地 / AI / 4D4Y',
            style: type.metaMono.copyWith(
              fontSize: 10.5,
              color: tokens.inkMuted,
            ),
          ),
          if (_track == UnifiedSearchTrack.local && _seed == null) ...<Widget>[
            const SizedBox(width: 10),
            const KeyCapBadge('Alt+S'),
            const SizedBox(width: 5),
            Text(
              '精确 / 相似',
              style: type.metaMono.copyWith(
                fontSize: 10.5,
                color: tokens.inkMuted,
              ),
            ),
          ],
          const SizedBox(width: 10),
          const KeyCapBadge('Enter'),
          const SizedBox(width: 5),
          Text(
            enterHint,
            style: type.metaMono.copyWith(
              fontSize: 10.5,
              color: tokens.inkMuted,
            ),
          ),
          const Spacer(),
          const KeyCapBadge('Esc'),
          const SizedBox(width: 4),
          Text(
            escHint,
            style: type.metaMono.copyWith(
              fontSize: 10.5,
              color: tokens.inkMuted,
            ),
          ),
        ],
      ),
    );
  }

  static String _categoryHeading(LocalSearchCategory cat) => switch (cat) {
    LocalSearchCategory.all => '全部',
    LocalSearchCategory.post => '正文',
    LocalSearchCategory.thread => '主题',
    LocalSearchCategory.note => '笔记',
    LocalSearchCategory.favorite => '收藏',
    LocalSearchCategory.footprint => '足迹',
    LocalSearchCategory.ai => 'AI',
  };

  static String _categoryShortTag(LocalSearchCategory cat) => switch (cat) {
    LocalSearchCategory.all => '全部',
    LocalSearchCategory.post => '正文',
    LocalSearchCategory.thread => '主题',
    LocalSearchCategory.note => '笔记',
    LocalSearchCategory.favorite => '收藏',
    LocalSearchCategory.footprint => '足迹',
    LocalSearchCategory.ai => 'AI',
  };
}
