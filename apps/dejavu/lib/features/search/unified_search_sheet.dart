import 'dart:async';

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
import '../ai_studio/intelligence_hub_page.dart';
import '../collections/archive_toolbar_widgets.dart';
import '../feed/feed_row.dart';
import 'contextual_find_bar.dart';

/// Active track in the Plan A1 Dual-Track Unified Search surface.
enum UnifiedSearchTrack { local, remote }

/// Launch parameters when opening [UnifiedSearchSurface] from a top bar,
/// keyboard shortcut, or contextual find-bar promotion ("全站搜 ↗").
final class UnifiedSearchLaunchArgs {
  const UnifiedSearchLaunchArgs({
    this.initialQuery = '',
    this.initialTrack = UnifiedSearchTrack.local,
    this.initialLocalCategory = LocalSearchCategory.all,
    this.initialBoardId,
    this.initialRemoteType = ForumSearchType.title,
    this.autoTriggerRemote = false,
  });

  final String initialQuery;
  final UnifiedSearchTrack initialTrack;
  final LocalSearchCategory initialLocalCategory;
  final String? initialBoardId;
  final ForumSearchType initialRemoteType;
  final bool autoTriggerRemote;
}

/// Plan A1 Dual-Track Unified Search surface:
/// - Track 1 (`本地即时 · 0ms`): zero-network SQLite FTS5 trigram + hybrid short-term
///   search across all 6 local assets (缓存正文 / 朱批划线与笔记 / 缓存主题 / 主题收藏 /
///   阅读足迹 / AI 摘要与活档案). In `全部本地`, results are lightly grouped by category
///   with per-group `仅看此类 →` drill-down; bottom bridge card explicitly promotes to
///   4D4Y remote search without forcibly blending local & remote rankings.
/// - Track 2 (`4D4Y 论坛 · search.php`): explicit submit-triggered remote search
///   supporting title (`srchtype=title`) and full-text (`srchtype=fulltext`, `sp_list`
///   with `gotopost.php?pid` exact floor resolution), board (`srchfid[]`), time window,
///   sort, pagination, cancel token, and transparent local fallback on cooldown/offline.
class UnifiedSearchSurface extends ConsumerStatefulWidget {
  const UnifiedSearchSurface({
    required this.onOpenThread,
    this.launchArgs = const UnifiedSearchLaunchArgs(),
    this.isDialog = false,
    super.key,
  });

  final ValueChanged<ThreadSelection> onOpenThread;
  final UnifiedSearchLaunchArgs launchArgs;
  final bool isDialog;

  /// Opens the Plan A1 search surface adaptively:
  /// - Desktop (`>= 760px`): centered 740px editorial modal dialog
  /// - Mobile (`< 760px`): full-screen editorial route
  static Future<void> open(
    BuildContext context, {
    required ValueChanged<ThreadSelection> onOpenThread,
    UnifiedSearchLaunchArgs launchArgs = const UnifiedSearchLaunchArgs(),
  }) {
    final isWide =
        MediaQuery.sizeOf(context).width >= DejavuThemeTokens.mediumBreakpoint;
    if (isWide) {
      return showDialog<void>(
        context: context,
        barrierColor: Colors.black.withValues(alpha: 0.45),
        builder: (_) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 24,
            vertical: 38,
          ),
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 740, maxHeight: 620),
            child: DejavuSurface(
              elevated: true,
              borderRadius: DejavuThemeTokens.rMd,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
                child: UnifiedSearchSurface(
                  onOpenThread: onOpenThread,
                  launchArgs: launchArgs,
                  isDialog: true,
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          body: SafeArea(
            child: UnifiedSearchSurface(
              onOpenThread: onOpenThread,
              launchArgs: launchArgs,
              isDialog: false,
            ),
          ),
        ),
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

  late UnifiedSearchTrack _track;
  late LocalSearchCategory _localCategory;
  String? _boardFilter;

  // Local search state
  UnifiedLocalSearchResult? _localResult;
  List<UnifiedLocalHit> _recentLocal = const <UnifiedLocalHit>[];
  bool _localLoading = false;
  int _localGeneration = 0;
  Timer? _localDebounce;

  // Remote search (`search.php`) state
  late ForumSearchType _remoteType;
  int _remoteDays = 0;
  ThreadListSort _remoteSort = ThreadListSort.lastPost;
  ForumSearchFilter _remoteFilter = ForumSearchFilter.all;
  bool _remoteLoading = false;
  bool _remoteLoadingMore = false;
  String? _remoteError;
  Duration? _remoteCooldown;
  String? _lastRemoteQuery;
  ForumSearchPage? _remotePage;
  final List<ThreadSummary> _remoteThreads = <ThreadSummary>[];
  final List<ForumSearchPostHit> _remotePostHits = <ForumSearchPostHit>[];
  LlmCancelToken? _remoteCancel;
  String? _resolvingPid;
  int _selectedLocalIdx = 0;
  final GlobalKey _remoteFilterBtnKey = GlobalKey();
  final GlobalKey _remoteSortBtnKey = GlobalKey();
  Map<String, ReadProgress> _remoteReadStates = const <String, ReadProgress>{};
  Set<String> _remoteSummarizedIds = const <String>{};
  StreamSubscription<Map<String, ReadProgress>>? _remoteReadSub;
  StreamSubscription<Set<String>>? _remoteSummarySub;
  ForumLinkTarget? _pastedForumLink;
  CachedThreadLinkMeta? _pastedLinkMeta;
  int _pastedLinkGen = 0;
  @override
  void initState() {
    super.initState();
    final args = widget.launchArgs;
    _queryCtrl = TextEditingController(text: args.initialQuery);
    _track = args.initialTrack;
    _localCategory = args.initialLocalCategory;
    _boardFilter = args.initialBoardId;
    _remoteType = args.initialRemoteType;

    unawaited(_loadRecent());
    if (args.initialQuery.trim().isNotEmpty) {
      _syncPastedForumLink(args.initialQuery);
      unawaited(_runLocalSearch(args.initialQuery));
      if (args.initialTrack == UnifiedSearchTrack.remote ||
          args.autoTriggerRemote) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_runRemoteSearch());
        });
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _inputFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _localDebounce?.cancel();
    _remoteReadSub?.cancel();
    _remoteSummarySub?.cancel();
    _remoteCancel?.cancel();
    _queryCtrl.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  Future<void> _loadRecent() async {
    try {
      final recent = await ref
          .read(unifiedLocalSearchStoreProvider)
          .loadRecentLocal(limit: 8);
      if (mounted) setState(() => _recentLocal = recent);
    } catch (_) {}
  }

  void _onQueryChanged(String value) {
    setState(() => _selectedLocalIdx = 0);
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
    final parentContext = nav.context;
    final onOpenThread = widget.onOpenThread;
    // Always dismiss the search sheet/dialog cleanly before routing or opening
    // C1 peek so Esc layering, mobile routes, and full-thread promotion never collide.
    nav.pop();
    await openResolvedForumLinkWithContainer(
      parentContext,
      container,
      target,
      mode: mode,
      onOpenThreadOverride: onOpenThread,
      sourceLabel: mode == ForumLinkOpenMode.direct ? '搜索直达' : '搜索速览',
      cachedMeta: meta,
    );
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
      }
      return;
    }
    setState(() => _localLoading = true);
    try {
      final res = await ref
          .read(unifiedLocalSearchStoreProvider)
          .searchAll(trimmed, category: _localCategory, boardId: _boardFilter);
      if (!mounted || gen != _localGeneration) return;
      setState(() {
        _localResult = res;
        _localLoading = false;
        _selectedLocalIdx = 0;
      });
    } catch (_) {
      if (!mounted || gen != _localGeneration) return;
      setState(() => _localLoading = false);
    }
  }

  Future<void> _runRemoteSearch({bool loadMore = false}) async {
    final keyword = _queryCtrl.text.trim();
    if (keyword.isEmpty) return;
    final nextPath = loadMore ? _remotePage?.nextPagePath : null;
    if (loadMore && (nextPath == null || nextPath.isEmpty)) return;

    _remoteCancel?.cancel();
    final cancel = LlmCancelToken();
    _remoteCancel = cancel;

    setState(() {
      if (loadMore) {
        _remoteLoadingMore = true;
      } else {
        _remoteLoading = true;
        _remoteError = null;
        _remoteCooldown = null;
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
      );
      if (!mounted || cancel.isCancelled) return;
      setState(() {
        _remotePage = page;
        if (page.searchType == ForumSearchType.fulltext ||
            page.postHits.isNotEmpty) {
          _remotePostHits.addAll(page.postHits);
        } else {
          final seen = _remoteThreads.map((t) => t.id).toSet();
          for (final item in page.items) {
            if (seen.add(item.id)) _remoteThreads.add(item);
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
      });
      // Ensure local fallback results are populated.
      if (_localResult?.query != keyword) {
        unawaited(_runLocalSearch(keyword));
      }
    } on ForumException catch (e) {
      if (!mounted || cancel.isCancelled) return;
      setState(() {
        _remoteLoading = false;
        _remoteLoadingMore = false;
        _remoteError = e.message;
      });
      if (_localResult?.query != keyword) {
        unawaited(_runLocalSearch(keyword));
      }
    } catch (_) {
      if (!mounted || cancel.isCancelled) return;
      setState(() {
        _remoteLoading = false;
        _remoteLoadingMore = false;
        _remoteError = '论坛搜索暂时不可用，已提供本地缓存命中';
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
    setState(() => _track = next);
    if (next == UnifiedSearchTrack.remote &&
        _queryCtrl.text.trim().isNotEmpty &&
        _lastRemoteQuery != _queryCtrl.text.trim() &&
        !_remoteLoading) {
      unawaited(_runRemoteSearch());
    }
  }

  void _jumpToRemoteWithCurrentQuery() {
    unawaited(HapticFeedback.selectionClick());
    setState(() => _track = UnifiedSearchTrack.remote);
    unawaited(_runRemoteSearch());
  }

  void _openLocalHit(UnifiedLocalHit hit) {
    unawaited(HapticFeedback.selectionClick());
    final nav = Navigator.of(context);
    if (hit.artifactId != null) {
      final isDaily = hit.artifactKind == 'daily';
      ref
          .read(activeIntelligenceTabProvider.notifier)
          .set(
            isDaily ? IntelligenceHubTab.daily : IntelligenceHubTab.dossiers,
          );
      if (!isDaily) {
        ref.read(selectedHubDossierIdProvider.notifier).set(hit.artifactId);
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
    nav.pop();
    widget.onOpenThread(
      ThreadSelection(
        threadId: tid,
        initialTitle: hit.title,
        boardId: hit.boardId.isEmpty ? null : hit.boardId,
        locator: locator,
      ),
    );
  }

  void _openRemoteThread(ThreadSummary thread, {bool openReplies = false}) {
    unawaited(HapticFeedback.selectionClick());
    Navigator.of(context).pop();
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
      Navigator.of(context).pop();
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
        Navigator.of(context).pop();
        widget.onOpenThread(
          ThreadSelection(
            threadId: resolved.threadId,
            initialTitle: hit.title,
            boardId: hit.boardId.isEmpty ? null : hit.boardId,
            locator: ContainingPost(hit.postId),
          ),
        );
      } else {
        setState(() => _remoteError = '无法定位该楼层（pid=${hit.postId}），原帖可能已删除');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _resolvingPid = null;
        _remoteError = e is ForumException ? e.message : '楼层跳转失败，请稍后重试';
      });
    }
  }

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
    if (q.isEmpty) return _recentLocal;
    final allHits = _localResult?.hits ?? const <UnifiedLocalHit>[];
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
    setState(() {
      _selectedLocalIdx = (_selectedLocalIdx + delta).clamp(
        0,
        items.length - 1,
      );
    });
  }

  void _activateCurrentOrSubmit() {
    if (_pastedForumLink != null) {
      unawaited(_openPastedForumLink(mode: ForumLinkOpenMode.direct));
      return;
    }
    if (_track == UnifiedSearchTrack.remote) {
      if (ref.read(forumAdapterProvider) is SearchForumAdapter &&
          _queryCtrl.text.trim().isNotEmpty) {
        unawaited(_runRemoteSearch());
      }
      return;
    }
    final items = _visibleLocalHits();
    if (items.isNotEmpty) {
      final idx = _selectedLocalIdx.clamp(0, items.length - 1);
      _openLocalHit(items[idx]);
      return;
    }
    if (_queryCtrl.text.trim().isNotEmpty &&
        ref.read(forumAdapterProvider) is SearchForumAdapter) {
      _jumpToRemoteWithCurrentQuery();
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

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.tab): () {
          if (supportsRemote) {
            _switchTrack(
              _track == UnifiedSearchTrack.local
                  ? UnifiedSearchTrack.remote
                  : UnifiedSearchTrack.local,
            );
          }
        },
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _moveLocalSelection(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _moveLocalSelection(-1),
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).pop(),
      },
      child: ColoredBox(
        color: tokens.bgCanvas,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _buildHeaderBar(tokens, type, supportsRemote: supportsRemote),
            if (_pastedForumLink != null)
              _buildPastedForumLinkBanner(tokens, type, _pastedForumLink!),
            _buildTrackTabs(
              tokens,
              type,
              localCount: localCount,
              remoteCount: remoteCount,
              supportsRemote: supportsRemote,
            ),
            if (_track == UnifiedSearchTrack.local)
              _buildLocalScopeBar(tokens, type)
            else
              _buildRemoteFilterBar(tokens, type),
            Expanded(
              child: _track == UnifiedSearchTrack.local
                  ? _buildLocalBody(
                      tokens,
                      type,
                      query: q,
                      supportsRemote: supportsRemote,
                    )
                  : _buildRemoteBody(tokens, type, query: q),
            ),
            if (widget.isDialog) _buildDesktopFooter(tokens, type),
          ],
        ),
      ),
    );
  }

  Widget _buildHeaderBar(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required bool supportsRemote,
  }) {
    final isRemote = _track == UnifiedSearchTrack.remote;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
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
                        contentPadding: const EdgeInsets.symmetric(vertical: 9),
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
                  if (_queryCtrl.text.isNotEmpty)
                    InkWell(
                      key: const Key('unified_search_clear_btn'),
                      onTap: () {
                        _queryCtrl.clear();
                        setState(() {
                          _localResult = null;
                          _remoteError = null;
                          _remoteCooldown = null;
                        });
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
                  : () => unawaited(_runRemoteSearch()),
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
                'Enter 直达',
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
            stackActions ? '直达 ↵' : '直达打开 ↵',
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
  }) {
    Widget tab({
      required Key key,
      required bool active,
      required IconData icon,
      required String label,
      required String badge,
      required VoidCallback? onTap,
    }) {
      return Expanded(
        child: InkWell(
          key: key,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: active ? tokens.accentPrimary : Colors.transparent,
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
                    color: active ? tokens.accentPrimary : tokens.inkMuted,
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
                  const SizedBox(width: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: active
                          ? tokens.accentPrimarySoft
                          : tokens.bgSubtle,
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
                        color: active
                            ? tokens.accentPrimary
                            : tokens.inkSecondary,
                      ),
                    ),
                  ),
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
            badge: hasQuery ? '$localCount · 0ms' : '0ms',
            onTap: () => _switchTrack(UnifiedSearchTrack.local),
          ),
          if (supportsRemote)
            tab(
              key: const Key('unified_track_remote'),
              active: _track == UnifiedSearchTrack.remote,
              icon: FLucideIcons.globe,
              label: '4D4Y 论坛',
              badge: remoteCount != null ? '$remoteCount' : 'search.php',
              onTap: () => _switchTrack(UnifiedSearchTrack.remote),
            ),
        ],
      ),
    );
  }

  Widget _buildLocalScopeBar(DejavuThemeTokens tokens, DejavuTypography type) {
    const items = <(LocalSearchCategory, String)>[
      (LocalSearchCategory.all, '全部'),
      (LocalSearchCategory.post, '正文'),
      (LocalSearchCategory.thread, '主题'),
      (LocalSearchCategory.note, '笔记'),
      (LocalSearchCategory.favorite, '收藏'),
      (LocalSearchCategory.footprint, '足迹'),
      (LocalSearchCategory.ai, 'AI'),
    ];
    final hasQuery = _queryCtrl.text.trim().isNotEmpty;
    return Container(
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      height: 42,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final (cat, label) = items[index];
          final active = _localCategory == cat;
          final isAi = cat == LocalSearchCategory.ai;
          final count = hasQuery ? (_localResult?.countFor(cat) ?? 0) : null;
          final activeFg = isAi ? tokens.accentAi : tokens.accentPrimary;
          final activeBg = isAi
              ? tokens.accentAiSoft
              : tokens.accentPrimarySoft;
          final activeBorder = isAi
              ? tokens.accentAiBorder
              : tokens.accentPrimaryBorder;
          return Material(
            color: active ? activeBg : tokens.bgCanvas,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
            child: InkWell(
              key: Key('local_scope_${cat.name}'),
              onTap: () {
                if (_localCategory == cat) return;
                unawaited(HapticFeedback.selectionClick());
                setState(() => _localCategory = cat);
                if (hasQuery) unawaited(_runLocalSearch(_queryCtrl.text));
              },
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
                  border: Border.all(
                    color: active ? activeBorder : tokens.borderSubtle,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      label,
                      style: type.uiLabel.copyWith(
                        fontSize: 11.5,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                        color: active ? activeFg : tokens.inkSecondary,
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
    );
  }

  Widget _buildRemoteFilterBar(
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    final catalog = ref.watch(boardCatalogProvider);
    final activeFilterCount =
        (_boardFilter != null ? 1 : 0) +
        (_remoteDays > 0 ? 1 : 0) +
        (_remoteFilter == ForumSearchFilter.digest ? 1 : 0);

    String filterSummaryLabel() {
      if (activeFilterCount == 0) return '全部筛选';
      if (activeFilterCount == 1) {
        if (_boardFilter != null) return catalog.label(_boardFilter!);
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
    setState(() {
      _boardFilter = null;
      _remoteDays = 0;
      _remoteFilter = ForumSearchFilter.all;
    });
    if (_queryCtrl.text.trim().isNotEmpty) {
      unawaited(_runRemoteSearch());
    }
  }

  static String _remoteDaysLabel(int days) => switch (days) {
    30 => '近 1 个月',
    90 => '近 3 个月',
    365 => '近 1 年',
    _ => '全部时间',
  };

  static String _remoteSortLabel(ThreadListSort sort) => switch (sort) {
    ThreadListSort.lastPost => '按末回',
    ThreadListSort.dateline => '按发帖',
    ThreadListSort.replies => '按回复',
    ThreadListSort.views => '按浏览',
  };

  Future<void> _showRemoteSortMenu(BuildContext context) async {
    final isWide =
        MediaQuery.sizeOf(context).width >= DejavuThemeTokens.mediumBreakpoint;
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
    final isWide =
        MediaQuery.sizeOf(context).width >= DejavuThemeTokens.mediumBreakpoint;
    final anchorRect = editorialAnchorRectFromContext(
      _remoteFilterBtnKey.currentContext,
    );
    final roots = ref.read(boardCatalogProvider).roots;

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
                  options: const <({Key key, int value, String label})>[
                    (key: Key('remote_filter_days_0'), value: 0, label: '全部时间'),
                    (
                      key: Key('remote_filter_days_30'),
                      value: 30,
                      label: '近 1 个月',
                    ),
                    (
                      key: Key('remote_filter_days_90'),
                      value: 90,
                      label: '近 3 个月',
                    ),
                    (
                      key: Key('remote_filter_days_365'),
                      value: 365,
                      label: '近 1 年',
                    ),
                  ],
                  onSelect: (next) {
                    setState(() => _remoteDays = next);
                    setLocal(() {});
                    triggerRemote();
                  },
                ),
                if (roots.isNotEmpty) ...<Widget>[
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
                    label: '全部版块',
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
        if (hits.isEmpty)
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
          )
        else if (_localCategory == LocalSearchCategory.all)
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
        if (supportsRemote) _buildRemoteHandoffCard(tokens, type, query),
      ],
    );
  }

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
              _selectedLocalIdx = 0;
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

    final isTitleResultList =
        _remoteError == null &&
        _remotePage != null &&
        hasRemoteResults &&
        !isFulltext;
    return ListView(
      key: const ValueKey<String>('unified_remote_results_list'),
      padding: isTitleResultList
          ? const EdgeInsets.only(bottom: 20)
          : const EdgeInsets.fromLTRB(12, 10, 12, 20),
      children: <Widget>[
        if (_remoteError != null) ...<Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: tokens.semanticWarningSoft,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(color: tokens.semanticWarningBorder),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    _remoteCooldown != null
                        ? '${_remoteError!}（冷却 ${_remoteCooldown!.inSeconds}s）'
                        : _remoteError!,
                    style: type.uiLabel.copyWith(
                      fontSize: 12,
                      color: tokens.semanticWarning,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                EditorialButton(
                  label: '重试',
                  compact: true,
                  variant: EditorialButtonVariant.subtle,
                  onPressed: () => unawaited(_runRemoteSearch()),
                ),
              ],
            ),
          ),
          if (!hasRemoteResults && fallbackHits.isNotEmpty) ...<Widget>[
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
                  '4D4Y 未找到匹配「$query」的${isFulltext ? '楼层正文' : '主题标题'}',
                  style: type.uiLabel.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                if (!isFulltext)
                  EditorialButton(
                    label: '改用「帖子全文 (pid)」重试',
                    compact: true,
                    variant: EditorialButtonVariant.subtle,
                    onPressed: () {
                      setState(() => _remoteType = ForumSearchType.fulltext);
                      unawaited(_runRemoteSearch());
                    },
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
        ],
      ],
    );
  }

  Widget _buildLocalHitCard(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    UnifiedLocalHit hit,
    String query, {
    bool selected = false,
  }) {
    final isAi = hit.isAiChannel;
    final isNote = hit.category == LocalSearchCategory.note;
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
                      _formatTimestamp(hit.timestampMs),
                      style: type.metaMono.copyWith(
                        fontSize: 10.5,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                RichText(
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  text: buildHighlightedSearchSpan(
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
                  RichText(
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    text: buildHighlightedSearchSpan(
                      hit.snippet,
                      query,
                      baseStyle: type.uiLabel.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                        color: tokens.inkSecondary,
                        height: 1.5,
                      ),
                      tokens: tokens,
                      isAiChannel: isAi,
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
                        left: BorderSide(color: tokens.accentPrimary, width: 2),
                      ),
                    ),
                    child: RichText(
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      text: buildHighlightedSearchSpan(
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
                    if (hit.metaLabel != null)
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
                RichText(
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  text: buildHighlightedSearchSpan(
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
                  RichText(
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    text: buildHighlightedSearchSpan(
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

  Widget _buildRemoteHandoffCard(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    String query,
  ) {
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: tokens.borderStrong),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '去 4D4Y 论坛全库搜「$query」',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.uiLabel.copyWith(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'search.php · 支持标题与帖子全文（pid 精确跳楼）',
                  style: type.metaMono.copyWith(
                    fontSize: 10.5,
                    color: tokens.inkMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          EditorialButton(
            key: const Key('unified_search_handoff_remote_btn'),
            label: '搜论坛',
            icon: FLucideIcons.globe,
            compact: true,
            variant: EditorialButtonVariant.primary,
            onPressed: _jumpToRemoteWithCurrentQuery,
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

  Widget _buildDesktopFooter(DejavuThemeTokens tokens, DejavuTypography type) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: tokens.bgSubtle.withValues(alpha: 0.55),
        border: Border(top: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Row(
        children: <Widget>[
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
          const KeyCapBadge('Tab'),
          const SizedBox(width: 5),
          Text(
            '切换本地 / 4D4Y',
            style: type.metaMono.copyWith(
              fontSize: 10.5,
              color: tokens.inkMuted,
            ),
          ),
          const SizedBox(width: 10),
          const KeyCapBadge('Enter'),
          const SizedBox(width: 5),
          Text(
            _track == UnifiedSearchTrack.remote ? '发起 search.php' : '打开命中',
            style: type.metaMono.copyWith(
              fontSize: 10.5,
              color: tokens.inkMuted,
            ),
          ),
          const Spacer(),
          const KeyCapBadge('Esc'),
          const SizedBox(width: 4),
          Text(
            '关闭',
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
