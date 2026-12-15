import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../collections/archive_toolbar_widgets.dart';
import '../compose/editorial_composer.dart';
import '../search/contextual_find_bar.dart';
import 'profile_widgets.dart';

enum _DraftSort { recentUpdated, createdTime }

/// Session-scoped sync cursors keyed by `siteId:threads|posts`. Lets a page
/// reopened within [MyActivityStore.mirrorTtl] skip the on-open download and
/// still continue pagination. Cleared on restart, which forces a fresh sync.
final myActivitySyncCursorsProvider =
    Provider<
      Map<String, ({int page, String? nextPath, int count, DateTime syncedAt})>
    >(
      (ref) =>
          <
            String,
            ({int page, String? nextPath, int count, DateTime syncedAt})
          >{},
    );

/// Plan C "发言" workspace:
/// Unifies the complete personal writing lifecycle into three honest tabs:
/// 1. `已发主题` (`☁ 4D4Y 同步`, `my.php?item=threads`)
/// 2. `已发回帖` (`☁ 4D4Y 同步`, `my.php?item=posts`)
/// 3. `本地草稿` (`✎ 永不淘汰`, SQLite `compose_draft`, incl. edit drafts)
class MyActivityPage extends ConsumerStatefulWidget {
  const MyActivityPage({
    this.onOpenThread,
    this.onBack,
    this.embeddedInDesktopWorkbench = false,
    super.key,
  });

  final ValueChanged<ThreadSelection>? onOpenThread;
  final VoidCallback? onBack;
  final bool embeddedInDesktopWorkbench;

  @override
  ConsumerState<MyActivityPage> createState() => _MyActivityPageState();
}

class _MyActivityPageState extends ConsumerState<MyActivityPage> {
  int _activeTab = 0; // 0 = 已发主题, 1 = 已发回帖, 2 = 本地草稿
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  String _searchQuery = '';
  bool _findBarOpen = false;

  // Remote filter state (client-side over synced pages; avoids 4D4Y SQL bug on my.php?item=posts)
  MyActivityStatus? _statusFilter;
  String? _boardFilter;

  // Remote sync & pagination state
  bool _syncingThreads = false;
  bool _syncingPosts = false;
  String? _threadsError;
  String? _postsError;
  String? _threadsNextPath;
  String? _postsNextPath;
  int _threadsPage = 1;
  int _postsPage = 1;
  int _syncedThreadsCount = 0;
  int _syncedPostsCount = 0;
  bool _loadingMoreThreads = false;
  bool _loadingMorePosts = false;
  bool _initialThreadsSynced = false;
  bool _initialPostsSynced = false;
  _ActivityCancellation? _threadsCancel;
  _ActivityCancellation? _postsCancel;
  // Streamed local mirrors
  MyActivityStore? _activityStore;
  String? _threadsStreamKey;
  String? _postsStreamKey;
  StreamSubscription<List<EnrichedMyThread>>? _threadsSub;
  StreamSubscription<List<EnrichedMyPost>>? _postsSub;
  List<EnrichedMyThread> _threads = const <EnrichedMyThread>[];
  List<EnrichedMyPost> _posts = const <EnrichedMyPost>[];
  bool _threadsLoaded = false;
  bool _postsLoaded = false;
  Map<String, int> _threadBoardCounts = const <String, int>{};
  Map<String, int> _postBoardCounts = const <String, int>{};

  // Drafts tab state
  ComposeDraftKind? _selectedDraftKind;
  String? _selectedDraftBoardId;
  _DraftSort _draftSort = _DraftSort.recentUpdated;
  ComposeDraftStore? _draftStreamStore;
  StreamSubscription<List<ComposeDraft>>? _draftsSub;
  StreamSubscription<Map<String, int>>? _draftBoardCountsSub;
  List<ComposeDraft> _allDrafts = const <ComposeDraft>[];
  Map<String, int> _draftBoardCounts = const <String, int>{};
  bool _draftsLoaded = false;

  final GlobalKey _filterBtnKey = GlobalKey();
  final GlobalKey _draftFilterBtnKey = GlobalKey();
  ({String message, VoidCallback? onUndo, String? actionLabel})? _toast;
  Timer? _toastTimer;

  late final CollectionsKeyboardHandle _keyboardHandle;

  @override
  void initState() {
    super.initState();
    _applyLaunchIntentIfAny();
    _keyboardHandle = ref.read(collectionsKeyboardHandleProvider);
    _keyboardHandle.handleEscape = _handleEscape;
    _keyboardHandle.openFindBar = _openFindBar;
    _ensureStreams();
    unawaited(_syncThreads(onlyIfStale: true));
    unawaited(_syncPosts(onlyIfStale: true));
  }

  void _applyLaunchIntentIfAny() {
    final intent = ref.read(activityLaunchIntentProvider);
    if (intent == null) return;
    _activeTab = intent.initialTabIndex.clamp(0, 2);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(activityLaunchIntentProvider.notifier).set(null);
      }
    });
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _threadsCancel?.cancel();
    _postsCancel?.cancel();
    if (_keyboardHandle.handleEscape == _handleEscape) {
      _keyboardHandle.handleEscape = null;
    }
    if (_keyboardHandle.openFindBar == _openFindBar) {
      _keyboardHandle.openFindBar = null;
    }
    unawaited(_threadsSub?.cancel());
    unawaited(_postsSub?.cancel());
    unawaited(_draftsSub?.cancel());
    unawaited(_draftBoardCountsSub?.cancel());
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _openFindBar() {
    if (!_findBarOpen) setState(() => _findBarOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  void _closeFindBar() {
    if (!_findBarOpen) return;
    _searchFocus.unfocus();
    setState(() => _findBarOpen = false);
  }

  void _clearSearch() {
    _searchCtrl.clear();
    setState(() => _searchQuery = '');
    _ensureStreams();
  }

  bool _handleEscape() {
    if (_searchFocus.hasFocus) {
      _searchFocus.unfocus();
      return true;
    }
    if (_findBarOpen) {
      _closeFindBar();
      return true;
    }
    if (_searchQuery.isNotEmpty) {
      _clearSearch();
      return true;
    }
    if (widget.onBack != null) {
      widget.onBack!();
      return true;
    }
    return false;
  }

  void _showToast(String message, {String? actionLabel, VoidCallback? onUndo}) {
    _toastTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _toast = (message: message, actionLabel: actionLabel, onUndo: onUndo);
    });
    _toastTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  void _ensureStreams() {
    final siteId = ref.read(forumAdapterProvider).siteId;
    final store = ref.read(myActivityStoreProvider);
    final filterKey =
        '$siteId|${_searchQuery.trim()}|${_boardFilter ?? ''}|${_statusFilter?.storageKey ?? ''}';

    if (!identical(_activityStore, store) || _threadsStreamKey != filterKey) {
      _activityStore = store;
      _threadsStreamKey = filterKey;
      unawaited(_threadsSub?.cancel());
      _threadsSub = store
          .watchMyThreads(
            siteId,
            boardId: _boardFilter,
            status: _statusFilter,
            search: _searchQuery,
          )
          .listen((items) {
            if (!mounted) return;
            setState(() {
              _threads = items;
              _threadsLoaded = true;
            });
          });
    }

    if (!identical(_activityStore, store) || _postsStreamKey != filterKey) {
      _postsStreamKey = filterKey;
      unawaited(_postsSub?.cancel());
      _postsSub = store
          .watchMyPosts(
            siteId,
            boardId: _boardFilter,
            status: _statusFilter,
            search: _searchQuery,
          )
          .listen((items) {
            if (!mounted) return;
            setState(() {
              _posts = items;
              _postsLoaded = true;
            });
          });
    }

    final draftStore = ref.read(composeDraftStoreProvider);
    if (!identical(_draftStreamStore, draftStore)) {
      _draftStreamStore = draftStore;
      unawaited(_draftsSub?.cancel());
      _draftsSub = draftStore.watchAllDrafts(siteId).listen((items) {
        if (!mounted) return;
        setState(() {
          _allDrafts = items;
          _draftsLoaded = true;
        });
      });
      unawaited(_draftBoardCountsSub?.cancel());
      _draftBoardCountsSub = draftStore.watchDraftBoardCounts(siteId).listen((
        counts,
      ) {
        if (mounted) setState(() => _draftBoardCounts = counts);
      });
    }
  }

  Future<void> _refreshBoardCounts() async {
    final siteId = ref.read(forumAdapterProvider).siteId;
    final store = ref.read(myActivityStoreProvider);
    try {
      final results = await Future.wait<Map<String, int>>(
        <Future<Map<String, int>>>[
          store.loadThreadBoardCounts(siteId),
          store.loadPostBoardCounts(siteId),
        ],
      );
      if (!mounted) return;
      setState(() {
        _threadBoardCounts = results[0];
        _postBoardCounts = results[1];
      });
    } catch (_) {}
  }

  Future<void> _syncThreads({
    bool loadMore = false,
    bool onlyIfStale = false,
  }) async {
    final adapter = ref.read(forumAdapterProvider);
    if (adapter is! MyActivityForumAdapter) return;
    // Opening the page shows the local mirror; a recent sync of this session
    // needs no request and keeps its pagination cursor for "load more".
    final cursorKey = '${adapter.siteId}:threads';
    final cursors = ref.read(myActivitySyncCursorsProvider);
    final cursor = cursors[cursorKey];
    if (onlyIfStale &&
        cursor != null &&
        await ref
            .read(myActivityStoreProvider)
            .isMirrorFresh(adapter.siteId, syncedAt: cursor.syncedAt)) {
      if (!mounted) return;
      setState(() {
        _threadsPage = cursor.page;
        _threadsNextPath = cursor.nextPath;
        _syncedThreadsCount = cursor.count;
        _initialThreadsSynced = true;
      });
      return;
    }
    if (!mounted) return;
    if (loadMore) {
      if (_loadingMoreThreads || _threadsNextPath == null) return;
      setState(() {
        _loadingMoreThreads = true;
        _threadsError = null;
      });
    } else {
      if (_syncingThreads) return;
      _threadsCancel?.cancel();
      setState(() {
        _syncingThreads = true;
        _threadsError = null;
      });
    }

    final cancel = _ActivityCancellation();
    _threadsCancel = cancel;
    // Anything authored after the request left is not in its response.
    final syncStartedAt = DateTime.now().toUtc();
    try {
      final targetPage = loadMore ? _threadsPage + 1 : 1;
      // Through the shared scheduler: concurrency, spacing and 429 backoff.
      final page = await ref
          .read(appDependenciesProvider)
          .scheduler
          .schedule(
            () => adapter.fetchMyThreads(
              page: targetPage,
              pagePath: loadMore ? _threadsNextPath : null,
              cancellation: cancel,
            ),
            cancellation: cancel,
          );
      if (!mounted || cancel.isCancelled) return;
      final store = ref.read(myActivityStoreProvider);
      await store.replaceMyThreads(
        adapter.siteId,
        page.items,
        startOrder: loadMore ? _syncedThreadsCount : 0,
        replaceAll: !loadMore,
      );
      if (!mounted || cancel.isCancelled) return;
      setState(() {
        _threadsPage = page.page;
        _threadsNextPath = page.nextPagePath;
        _syncedThreadsCount = loadMore
            ? _syncedThreadsCount + page.items.length
            : page.items.length;
        _initialThreadsSynced = true;
        _syncingThreads = false;
        _loadingMoreThreads = false;
      });
      cursors[cursorKey] = (
        page: _threadsPage,
        nextPath: _threadsNextPath,
        count: _syncedThreadsCount,
        syncedAt: syncStartedAt,
      );
      unawaited(_refreshBoardCounts());
    } catch (e) {
      if (!mounted || cancel.isCancelled) return;
      setState(() {
        _syncingThreads = false;
        _loadingMoreThreads = false;
        _threadsError = e is ForumException ? e.message : '同步我的主题失败：$e';
      });
    }
  }

  Future<void> _syncPosts({
    bool loadMore = false,
    bool onlyIfStale = false,
  }) async {
    final adapter = ref.read(forumAdapterProvider);
    if (adapter is! MyActivityForumAdapter) return;
    // Opening the page shows the local mirror; a recent sync of this session
    // needs no request and keeps its pagination cursor for "load more".
    final cursorKey = '${adapter.siteId}:posts';
    final cursors = ref.read(myActivitySyncCursorsProvider);
    final cursor = cursors[cursorKey];
    if (onlyIfStale &&
        cursor != null &&
        await ref
            .read(myActivityStoreProvider)
            .isMirrorFresh(adapter.siteId, syncedAt: cursor.syncedAt)) {
      if (!mounted) return;
      setState(() {
        _postsPage = cursor.page;
        _postsNextPath = cursor.nextPath;
        _syncedPostsCount = cursor.count;
        _initialPostsSynced = true;
      });
      return;
    }
    if (!mounted) return;
    if (loadMore) {
      if (_loadingMorePosts || _postsNextPath == null) return;
      setState(() {
        _loadingMorePosts = true;
        _postsError = null;
      });
    } else {
      if (_syncingPosts) return;
      _postsCancel?.cancel();
      setState(() {
        _syncingPosts = true;
        _postsError = null;
      });
    }

    final cancel = _ActivityCancellation();
    _postsCancel = cancel;
    // Anything authored after the request left is not in its response.
    final syncStartedAt = DateTime.now().toUtc();
    try {
      final targetPage = loadMore ? _postsPage + 1 : 1;
      final page = await ref
          .read(appDependenciesProvider)
          .scheduler
          .schedule(
            () => adapter.fetchMyPosts(
              page: targetPage,
              pagePath: loadMore ? _postsNextPath : null,
              cancellation: cancel,
            ),
            cancellation: cancel,
          );
      if (!mounted || cancel.isCancelled) return;
      final store = ref.read(myActivityStoreProvider);
      await store.replaceMyPosts(
        adapter.siteId,
        page.items,
        startOrder: loadMore ? _syncedPostsCount : 0,
        replaceAll: !loadMore,
      );
      if (!mounted || cancel.isCancelled) return;
      setState(() {
        _postsPage = page.page;
        _postsNextPath = page.nextPagePath;
        _syncedPostsCount = loadMore
            ? _syncedPostsCount + page.items.length
            : page.items.length;
        _initialPostsSynced = true;
        _syncingPosts = false;
        _loadingMorePosts = false;
      });
      cursors[cursorKey] = (
        page: _postsPage,
        nextPath: _postsNextPath,
        count: _syncedPostsCount,
        syncedAt: syncStartedAt,
      );
      unawaited(_refreshBoardCounts());
    } catch (e) {
      if (!mounted || cancel.isCancelled) return;
      setState(() {
        _syncingPosts = false;
        _loadingMorePosts = false;
        _postsError = e is ForumException ? e.message : '同步我的回帖失败：$e';
      });
    }
  }

  Future<void> _editMyThread(EnrichedMyThread item) async {
    final entry = item.entry;
    if (entry.isLocked || entry.status == MyActivityStatus.closed) {
      _showToast('该主题已关闭，暂不支持编辑');
      return;
    }
    final adapter = ref.read(forumAdapterProvider);
    if (adapter is! EditableForumAdapter) {
      _showToast('当前论坛适配器暂不支持编辑帖子');
      return;
    }

    // Resolve first post ID: prefer cached OP post ID, else load page 1 once.
    var firstPostId = item.firstPostId;
    if (firstPostId == null || firstPostId.isEmpty) {
      _showToast('正在定位主题首楼…');
      try {
        final repo = ref.read(forumRepositoryProvider);
        // Post IDs are stable, so a cached first page is enough.
        final page1 =
            await repo.cachedFirstPage(entry.threadId) ??
            await repo.refreshThreadPage(entry.threadId, const PageNumber(1));
        final op =
            page1.posts.where((p) => p.floor == 1).firstOrNull ??
            page1.posts.firstOrNull;
        firstPostId = op?.id;
      } catch (e) {
        _showToast(e is ForumException ? e.message : '无法定位首楼：$e');
        return;
      }
    }
    if (!mounted || firstPostId == null || firstPostId.isEmpty) {
      _showToast('未找到主题首楼，请在原帖中打开后再编辑');
      return;
    }

    final existingDraft = await ref
        .read(composeDraftStoreProvider)
        .getDraft(ComposeDraft.editPostDraftId(adapter.siteId, firstPostId));
    if (!mounted) return;

    final result = await openEditPostComposerModal(
      context,
      boardId: entry.boardId,
      boardName: entry.boardName,
      threadId: entry.threadId,
      postId: firstPostId,
      page: 1,
      threadTitle: entry.title,
      isFirstPost: true,
      initialDraft: existingDraft,
    );
    if (!mounted || result == null) return;
    _showToast(result.deleted ? '主题已删除' : '主题已更新');
    unawaited(_syncThreads());
  }

  Future<void> _editMyPost(EnrichedMyPost item) async {
    final entry = item.entry;
    if (entry.isLocked || entry.status == MyActivityStatus.closed) {
      _showToast('该主题已关闭，暂不支持编辑');
      return;
    }
    final adapter = ref.read(forumAdapterProvider);
    if (adapter is! EditableForumAdapter) {
      _showToast('当前论坛适配器暂不支持编辑帖子');
      return;
    }
    final existingDraft = await ref
        .read(composeDraftStoreProvider)
        .getDraft(ComposeDraft.editPostDraftId(adapter.siteId, entry.postId));
    if (!mounted) return;

    final result = await openEditPostComposerModal(
      context,
      boardId: entry.boardId,
      boardName: entry.boardName,
      threadId: entry.threadId,
      postId: entry.postId,
      page: 1,
      threadTitle: entry.threadTitle,
      isFirstPost: item.floor == 1 ? true : null,
      initialDraft: existingDraft,
    );
    if (!mounted || result == null) return;
    _showToast(result.deleted ? '回帖已删除' : '回帖已更新');
    unawaited(_syncPosts());
  }

  Future<void> _openDraft(ComposeDraft draft) async {
    if (draft.kind == ComposeDraftKind.newThread) {
      final result = await openNewThreadComposerModal(
        context,
        boardId: draft.boardId,
        boardName: draft.boardName,
        initialDraft: draft,
      );
      if (result != null && mounted) {
        _showToast('新主题已发布');
        unawaited(_syncThreads());
        widget.onOpenThread?.call(
          ThreadSelection(
            threadId: result.threadId,
            locator: const PageNumber(1),
            boardId: result.boardId ?? draft.boardId,
          ),
        );
      }
      return;
    }
    if (draft.kind == ComposeDraftKind.editPost) {
      final pid = draft.target?.postId ?? '';
      final tid = draft.threadId ?? '';
      if (pid.isEmpty || tid.isEmpty) {
        _showToast('该编辑草稿缺少目标楼层信息');
        return;
      }
      final result = await openEditPostComposerModal(
        context,
        boardId: draft.boardId,
        boardName: draft.boardName,
        threadId: tid,
        postId: pid,
        threadTitle: draft.threadTitle,
        isFirstPost: draft.target?.floor == 1 ? true : null,
        initialDraft: draft,
      );
      if (result != null && mounted) {
        _showToast(result.deleted ? '帖子已删除' : '修改已保存');
        unawaited(_syncThreads());
        unawaited(_syncPosts());
      }
      return;
    }
    // Reply draft -> open target thread (and target floor if present) with composer expanded
    final tid = draft.threadId;
    if (tid == null || tid.isEmpty) return;
    final hasTarget = draft.target != null && draft.target!.postId.isNotEmpty;
    widget.onOpenThread?.call(
      ThreadSelection(
        threadId: tid,
        locator: hasTarget
            ? ContainingPost(draft.target!.postId)
            : const LastPage(),
        initialTitle: draft.threadTitle,
        boardId: draft.boardId,
        openComposerOnEnter: true,
        spotlightOnEnter: hasTarget,
      ),
    );
  }

  Future<void> _deleteDraft(ComposeDraft draft) async {
    final removed = await ref
        .read(composeDraftStoreProvider)
        .deleteDraft(draft.id);
    if (removed == null || !mounted) return;
    _showToast(
      '已删除草稿',
      actionLabel: '撤销',
      onUndo: () {
        unawaited(ref.read(composeDraftStoreProvider).upsertDraft(removed));
      },
    );
  }

  List<ComposeDraft> _filteredDrafts() {
    final needle = _searchQuery.trim().toLowerCase();
    final result = _allDrafts.where((d) {
      if (_selectedDraftKind != null && d.kind != _selectedDraftKind) {
        return false;
      }
      if (_selectedDraftBoardId != null &&
          _selectedDraftBoardId!.isNotEmpty &&
          d.boardId != _selectedDraftBoardId) {
        return false;
      }
      if (needle.isNotEmpty) {
        final hay =
            '${d.subject} ${d.threadTitle} ${d.markdownBody} ${d.boardName} ${d.target?.authorName ?? ''}'
                .toLowerCase();
        if (!hay.contains(needle)) return false;
      }
      return true;
    }).toList();
    result.sort((a, b) {
      return _draftSort == _DraftSort.recentUpdated
          ? b.updatedAt.compareTo(a.updatedAt)
          : b.createdAt.compareTo(a.createdAt);
    });
    return result;
  }

  List<BoardCollectionCount> _boardCountEntries(
    Map<String, int> raw,
    BoardCatalog catalog,
  ) {
    final list = <BoardCollectionCount>[
      for (final e in raw.entries)
        BoardCollectionCount(
          boardId: e.key,
          boardName: catalog.label(e.key),
          count: e.value,
        ),
    ]..sort((a, b) => b.count.compareTo(a.count));
    return list;
  }

  Future<void> _showRemoteFilterMenu(
    BuildContext context,
    BoardCatalog catalog,
  ) async {
    final type = DejavuTypography.of(context);
    final boards = _boardCountEntries(
      _activeTab == 0 ? _threadBoardCounts : _postBoardCounts,
      catalog,
    );

    Widget buildBody(VoidCallback close) {
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text('状态筛选', style: type.microCaps),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  for (final entry
                      in <({MyActivityStatus? status, String label})>[
                        (status: null, label: '全部状态'),
                        (status: MyActivityStatus.common, label: '正常'),
                        (status: MyActivityStatus.closed, label: '已关闭'),
                        (status: MyActivityStatus.pendingAudit, label: '待审核'),
                        (status: MyActivityStatus.recycleBin, label: '回收站'),
                      ])
                    _FilterChipPill(
                      label: entry.label,
                      selected: _statusFilter == entry.status,
                      onTap: () {
                        setState(() => _statusFilter = entry.status);
                        setSheetState(() {});
                        _ensureStreams();
                      },
                    ),
                ],
              ),
              if (boards.isNotEmpty) ...<Widget>[
                const SizedBox(height: 14),
                Text('按版块筛选', style: type.microCaps),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    _FilterChipPill(
                      label: '全部版块',
                      selected: _boardFilter == null,
                      onTap: () {
                        setState(() => _boardFilter = null);
                        setSheetState(() {});
                        _ensureStreams();
                      },
                    ),
                    for (final b in boards)
                      _FilterChipPill(
                        label: '${b.boardName} (${b.count})',
                        selected: _boardFilter == b.boardId,
                        onTap: () {
                          setState(() => _boardFilter = b.boardId);
                          setSheetState(() {});
                          _ensureStreams();
                        },
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  if (_statusFilter != null || _boardFilter != null)
                    EditorialButton(
                      label: '重置',
                      variant: EditorialButtonVariant.subtle,
                      compact: true,
                      onPressed: () {
                        setState(() {
                          _statusFilter = null;
                          _boardFilter = null;
                        });
                        _ensureStreams();
                        close();
                      },
                    ),
                  const SizedBox(width: 8),
                  EditorialButton(label: '完成', compact: true, onPressed: close),
                ],
              ),
            ],
          );
        },
      );
    }

    await showEditorialAdaptiveSheet<void>(
      context: context,
      desktopMaxWidth: 380,
      builder: (sheetCtx, isDialog) => EditorialSheetContainer(
        title: '筛选发言记录',
        subtitle: '基于已同步列表即时过滤',
        isDialog: isDialog,
        child: Material(
          type: MaterialType.transparency,
          child: buildBody(() => Navigator.of(sheetCtx).pop()),
        ),
      ),
    );
  }

  Future<void> _showDraftFilterMenu(
    BuildContext context,
    BoardCatalog catalog,
  ) async {
    final type = DejavuTypography.of(context);
    final boards = _boardCountEntries(_draftBoardCounts, catalog);

    Widget buildBody(VoidCallback close) {
      return StatefulBuilder(
        builder: (ctx, setSheetState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text('草稿类型', style: type.microCaps),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final entry
                    in <
                      ({ComposeDraftKind? kind, String label, String keyName})
                    >[
                      (
                        kind: null,
                        label: '全部草稿',
                        keyName: 'draft_filter_kind_all',
                      ),
                      (
                        kind: ComposeDraftKind.newThread,
                        label: '发新帖',
                        keyName: 'draft_filter_kind_new',
                      ),
                      (
                        kind: ComposeDraftKind.reply,
                        label: '回帖',
                        keyName: 'draft_filter_kind_reply',
                      ),
                      (
                        kind: ComposeDraftKind.editPost,
                        label: '编辑草稿',
                        keyName: 'draft_filter_kind_edit',
                      ),
                    ])
                  _FilterChipPill(
                    key: Key(entry.keyName),
                    label: entry.label,
                    selected: _selectedDraftKind == entry.kind,
                    onTap: () {
                      setState(() => _selectedDraftKind = entry.kind);
                      setSheetState(() {});
                    },
                  ),
              ],
            ),
            if (boards.isNotEmpty) ...<Widget>[
              const SizedBox(height: 14),
              Text('按版块筛选', style: type.microCaps),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  _FilterChipPill(
                    label: '全部版块',
                    selected: _selectedDraftBoardId == null,
                    onTap: () {
                      setState(() => _selectedDraftBoardId = null);
                      setSheetState(() {});
                    },
                  ),
                  for (final b in boards)
                    _FilterChipPill(
                      label: '${b.boardName} (${b.count})',
                      selected: _selectedDraftBoardId == b.boardId,
                      onTap: () {
                        setState(() => _selectedDraftBoardId = b.boardId);
                        setSheetState(() {});
                      },
                    ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                if (_selectedDraftKind != null || _selectedDraftBoardId != null)
                  EditorialButton(
                    label: '重置',
                    variant: EditorialButtonVariant.subtle,
                    compact: true,
                    onPressed: () {
                      setState(() {
                        _selectedDraftKind = null;
                        _selectedDraftBoardId = null;
                      });
                      close();
                    },
                  ),
                const SizedBox(width: 8),
                EditorialButton(label: '完成', compact: true, onPressed: close),
              ],
            ),
          ],
        ),
      );
    }

    await showEditorialAdaptiveSheet<void>(
      context: context,
      desktopMaxWidth: 380,
      builder: (sheetCtx, isDialog) => EditorialSheetContainer(
        title: '筛选本地草稿',
        isDialog: isDialog,
        child: Material(
          type: MaterialType.transparency,
          child: buildBody(() => Navigator.of(sheetCtx).pop()),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pendingIntent = ref.watch(activityLaunchIntentProvider);
    if (pendingIntent != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _activeTab = pendingIntent.initialTabIndex.clamp(0, 2);
        });
        ref.read(activityLaunchIntentProvider.notifier).set(null);
      });
    }

    _ensureStreams();

    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final catalog = ref.watch(boardCatalogProvider);
    final hasQuery = _searchQuery.trim().isNotEmpty;
    final drafts = _filteredDrafts();

    final badgeLabel = switch (_activeTab) {
      0 => '${_threads.length} 主题',
      1 => '${_posts.length} 回帖',
      _ => '永不淘汰 · ${_allDrafts.length}',
    };

    return ColoredBox(
      color: tokens.bgCanvas,
      child: SafeArea(
        top: !widget.embeddedInDesktopWorkbench,
        bottom: false,
        child: Stack(
          children: <Widget>[
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _buildTopBar(tokens, type, badgeLabel: badgeLabel),
                if (_findBarOpen)
                  EditorialContextualFindBar(
                    scopeLabel: '发言/草稿',
                    fieldKey: const Key('activity_search_field'),
                    clearKey: const Key('activity_search_clear'),
                    closeKey: const Key('activity_search_close'),
                    promoteKey: const Key('activity_search_promote_global'),
                    controller: _searchCtrl,
                    focusNode: _searchFocus,
                    query: _searchQuery,
                    hintText: '筛选已发主题、回帖摘录或本地草稿…',
                    statusText: hasQuery
                        ? '${_activeTab == 0
                              ? _threads.length
                              : _activeTab == 1
                              ? _posts.length
                              : drafts.length} 项'
                        : null,
                    onChanged: (value) {
                      setState(() => _searchQuery = value);
                      _ensureStreams();
                    },
                    onClear: _clearSearch,
                    onClose: _closeFindBar,
                    onPromoteToGlobalSearch: () => ref
                        .read(globalSearchLauncherProvider)
                        .openSearch
                        ?.call(initialQuery: _searchQuery.trim()),
                  )
                else if (hasQuery)
                  EditorialActiveFilterReminderStrip(
                    scopeLabel: '发言/草稿',
                    query: _searchQuery.trim(),
                    resultSummary:
                        '${_activeTab == 0
                            ? _threads.length
                            : _activeTab == 1
                            ? _posts.length
                            : drafts.length} 项',
                    onEdit: _openFindBar,
                    onClear: _clearSearch,
                    onPromoteToGlobalSearch: () => ref
                        .read(globalSearchLauncherProvider)
                        .openSearch
                        ?.call(initialQuery: _searchQuery.trim()),
                  ),
                _buildTripleTabs(
                  tokens,
                  type,
                  threadCount: _threads.length,
                  postCount: _posts.length,
                  draftCount: drafts.length,
                  hasQuery: hasQuery,
                ),
                Expanded(
                  child: switch (_activeTab) {
                    0 => _buildThreadsTab(tokens, type, catalog, hasQuery),
                    1 => _buildPostsTab(tokens, type, catalog, hasQuery),
                    _ => _buildDraftsTab(
                      tokens,
                      type,
                      catalog,
                      drafts,
                      hasQuery,
                    ),
                  },
                ),
              ],
            ),
            if (_toast != null)
              Positioned(
                left: 16,
                right: 16,
                bottom: 18,
                child: Center(
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 420),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.isDark
                          ? tokens.bgActive
                          : tokens.inkPrimary,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rPill,
                      ),
                      border: Border.all(
                        color: tokens.isDark
                            ? tokens.borderStrong
                            : Colors.transparent,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            _toast!.message,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type.uiLabel.copyWith(
                              fontSize: 12.5,
                              color: tokens.isDark
                                  ? tokens.inkPrimary
                                  : tokens.bgSurface,
                            ),
                          ),
                        ),
                        if (_toast!.actionLabel != null &&
                            _toast!.onUndo != null) ...<Widget>[
                          const SizedBox(width: 10),
                          InkWell(
                            onTap: () {
                              final fn = _toast!.onUndo!;
                              setState(() => _toast = null);
                              fn();
                            },
                            child: Text(
                              _toast!.actionLabel!,
                              style: type.uiLabel.copyWith(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: tokens.accentPrimary,
                              ),
                            ),
                          ),
                        ],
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

  Widget _buildTopBar(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required String badgeLabel,
  }) {
    final syncing = _activeTab == 0
        ? _syncingThreads
        : _activeTab == 1
        ? _syncingPosts
        : false;
    return Container(
      padding: EdgeInsets.fromLTRB(
        widget.onBack != null ? 4 : 16,
        widget.embeddedInDesktopWorkbench ? 12 : 8,
        8,
        8,
      ),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Row(
        children: <Widget>[
          if (widget.onBack != null)
            IconButton(
              tooltip: '返回我的档案',
              onPressed: widget.onBack,
              icon: Icon(
                FLucideIcons.arrowLeft,
                size: 18,
                color: tokens.inkPrimary,
              ),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  'MY ACTIVITY · 4D4Y',
                  style: type.microCaps.copyWith(
                    color: tokens.accentPrimary,
                    fontSize: 9.5,
                  ),
                ),
                Row(
                  children: <Widget>[
                    Text(
                      '发言',
                      style: type.masthead.copyWith(
                        fontSize: widget.embeddedInDesktopWorkbench ? 20 : 19,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      badgeLabel,
                      style: type.metaMono.copyWith(
                        fontSize: 11,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_activeTab != 2)
            IconButton(
              key: const Key('activity_sync_btn'),
              tooltip: '同步 4D4Y 发言记录',
              onPressed: syncing
                  ? null
                  : () {
                      if (_activeTab == 0) {
                        unawaited(_syncThreads());
                      } else {
                        unawaited(_syncPosts());
                      }
                    },
              icon: syncing
                  ? SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: tokens.accentPrimary,
                      ),
                    )
                  : Icon(
                      FLucideIcons.refreshCw,
                      size: 16,
                      color: tokens.inkSecondary,
                    ),
            ),
          IconButton(
            key: const Key('activity_find_toggle_btn'),
            tooltip: '页内筛选 (Ctrl+F)',
            onPressed: _findBarOpen ? _closeFindBar : _openFindBar,
            icon: Icon(
              FLucideIcons.search,
              size: 16,
              color: _findBarOpen || _searchQuery.isNotEmpty
                  ? tokens.accentPrimary
                  : tokens.inkSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTripleTabs(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required int threadCount,
    required int postCount,
    required int draftCount,
    required bool hasQuery,
  }) {
    Widget buildTab({
      required int index,
      required String keyName,
      required String countKeyName,
      required String title,
      required String subtitle,
      required IconData subIcon,
      required int count,
    }) {
      final selected = _activeTab == index;
      final highlightOpposite = hasQuery && !selected && count > 0;
      return Expanded(
        child: InkWell(
          key: Key(keyName),
          onTap: () {
            _searchFocus.unfocus();
            setState(() => _activeTab = index);
          },
          child: Container(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: selected ? tokens.accentPrimary : Colors.transparent,
                  width: 2,
                ),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.uiLabel.copyWith(
                          fontSize: 13,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: selected
                              ? tokens.inkPrimary
                              : tokens.inkSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '$count',
                      key: Key(countKeyName),
                      style: type.metaMono.copyWith(
                        fontSize: 11,
                        fontWeight: selected || highlightOpposite
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: selected || highlightOpposite
                            ? tokens.accentPrimary
                            : tokens.inkMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(subIcon, size: 10, color: tokens.inkMuted),
                    const SizedBox(width: 3),
                    Flexible(
                      child: Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.metaMono.copyWith(
                          fontSize: 9.5,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Row(
        children: <Widget>[
          buildTab(
            index: 0,
            keyName: 'activity_tab_threads',
            countKeyName: 'activity_tab_threads_count',
            title: '已发主题',
            subtitle: '4D4Y 同步',
            subIcon: FLucideIcons.cloud,
            count: threadCount,
          ),
          buildTab(
            index: 1,
            keyName: 'activity_tab_posts',
            countKeyName: 'activity_tab_posts_count',
            title: '已发回帖',
            subtitle: '4D4Y 同步',
            subIcon: FLucideIcons.cloud,
            count: postCount,
          ),
          buildTab(
            index: 2,
            keyName: 'activity_tab_drafts',
            countKeyName: 'activity_tab_drafts_count',
            title: '本地草稿',
            subtitle: '永不淘汰',
            subIcon: FLucideIcons.penLine,
            count: draftCount,
          ),
        ],
      ),
    );
  }

  Widget _buildRemoteToolbar(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    BoardCatalog catalog,
  ) {
    final activeFilters =
        (_statusFilter != null ? 1 : 0) + (_boardFilter != null ? 1 : 0);
    final filterLabel = activeFilters == 0
        ? '全部筛选'
        : [
            if (_statusFilter != null) _statusFilter!.displayLabel,
            if (_boardFilter != null) catalog.label(_boardFilter!),
          ].join(' · ');

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 7, 14, 7),
      decoration: BoxDecoration(
        color: tokens.bgCanvas,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Row(
        children: <Widget>[
          Flexible(
            child: EditorialToolbarDropdownButton(
              key: const Key('activity_remote_filter_btn'),
              anchorKey: _filterBtnKey,
              icon: FLucideIcons.listFilter,
              label: filterLabel,
              active: activeFilters > 0,
              onTap: () => _showRemoteFilterMenu(context, catalog),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _activeTab == 0 ? '点进原帖 · 编辑首楼' : '点定原楼 · 编辑/删楼',
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.metaMono.copyWith(
                fontSize: 10.5,
                color: tokens.inkMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildThreadsTab(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    BoardCatalog catalog,
    bool hasQuery,
  ) {
    final hasFilters = _statusFilter != null || _boardFilter != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildRemoteToolbar(tokens, type, catalog),
        if (_threadsError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: EditorialStatusBanner(
              message: _threadsError!,
              tone: EditorialBannerTone.warn,
              actionLabel: '重试',
              onAction: () => unawaited(_syncThreads()),
            ),
          ),
        Expanded(
          child: !_threadsLoaded && _syncingThreads
              ? _buildSkeletonList()
              : _threads.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: EditorialEmptyState(
                      icon: hasQuery || hasFilters
                          ? FLucideIcons.searchX
                          : FLucideIcons.fileText,
                      title: hasQuery || hasFilters
                          ? '当前条件下暂无已发主题'
                          : (_initialThreadsSynced ? '暂无已发主题' : '正在同步我的主题…'),
                      subtitle: hasQuery || hasFilters
                          ? '可清空筛选或切换关键词'
                          : '你在 4D4Y 发布的主题会同步显示在此处，支持快速回看与编辑。',
                    ),
                  ),
                )
              : RefreshIndicator(
                  color: tokens.accentPrimary,
                  onRefresh: () => _syncThreads(),
                  child: ListView.builder(
                    padding: const EdgeInsets.only(bottom: 72),
                    itemCount:
                        _threads.length + (_threadsNextPath != null ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index >= _threads.length) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: Center(
                            child: EditorialButton(
                              label: _loadingMoreThreads ? '加载中…' : '加载下一页',
                              variant: EditorialButtonVariant.subtle,
                              compact: true,
                              onPressed: _loadingMoreThreads
                                  ? null
                                  : () =>
                                        unawaited(_syncThreads(loadMore: true)),
                            ),
                          ),
                        );
                      }
                      final item = _threads[index];
                      return _MyThreadRow(
                        item: item,
                        onOpen: () {
                          widget.onOpenThread?.call(
                            ThreadSelection(
                              threadId: item.entry.threadId,
                              locator: threadTitleLocator(
                                ref,
                                item.lastReadPostId,
                              ),
                              initialTitle: item.entry.title,
                              boardId: item.entry.boardId,
                              replyCount: item.cachedReplyCount,
                            ),
                          );
                        },
                        onEdit: () => unawaited(_editMyThread(item)),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildPostsTab(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    BoardCatalog catalog,
    bool hasQuery,
  ) {
    final hasFilters = _statusFilter != null || _boardFilter != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildRemoteToolbar(tokens, type, catalog),
        if (_postsError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: EditorialStatusBanner(
              message: _postsError!,
              tone: EditorialBannerTone.warn,
              actionLabel: '重试',
              onAction: () => unawaited(_syncPosts()),
            ),
          ),
        Expanded(
          child: !_postsLoaded && _syncingPosts
              ? _buildSkeletonList()
              : _posts.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: EditorialEmptyState(
                      icon: hasQuery || hasFilters
                          ? FLucideIcons.searchX
                          : FLucideIcons.messageSquare,
                      title: hasQuery || hasFilters
                          ? '当前条件下暂无回帖记录'
                          : (_initialPostsSynced ? '暂无回帖记录' : '正在同步我的回帖…'),
                      subtitle: hasQuery || hasFilters
                          ? '可清空筛选或切换关键词'
                          : '你在 4D4Y 发出的回帖会同步展示于此，可一键定位原楼或编辑。',
                    ),
                  ),
                )
              : RefreshIndicator(
                  color: tokens.accentPrimary,
                  onRefresh: () => _syncPosts(),
                  child: ListView.builder(
                    padding: const EdgeInsets.only(bottom: 72),
                    itemCount: _posts.length + (_postsNextPath != null ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index >= _posts.length) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: Center(
                            child: EditorialButton(
                              label: _loadingMorePosts ? '加载中…' : '加载下一页',
                              variant: EditorialButtonVariant.subtle,
                              compact: true,
                              onPressed: _loadingMorePosts
                                  ? null
                                  : () => unawaited(_syncPosts(loadMore: true)),
                            ),
                          ),
                        );
                      }
                      final item = _posts[index];
                      return _MyPostRow(
                        item: item,
                        onOpenPost: () {
                          widget.onOpenThread?.call(
                            ThreadSelection(
                              threadId: item.entry.threadId,
                              locator: ContainingPost(item.entry.postId),
                              initialTitle: item.entry.threadTitle,
                              boardId: item.entry.boardId,
                              spotlightOnEnter: true,
                            ),
                          );
                        },
                        onEdit: () => unawaited(_editMyPost(item)),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildDraftsTab(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    BoardCatalog catalog,
    List<ComposeDraft> drafts,
    bool hasQuery,
  ) {
    final activeFilters =
        (_selectedDraftKind != null ? 1 : 0) +
        (_selectedDraftBoardId != null ? 1 : 0);
    final filterLabel = activeFilters == 0
        ? '全部筛选'
        : [
            if (_selectedDraftKind != null)
              switch (_selectedDraftKind!) {
                ComposeDraftKind.newThread => '发新帖',
                ComposeDraftKind.reply => '回帖',
                ComposeDraftKind.editPost => '编辑草稿',
              },
            if (_selectedDraftBoardId != null)
              catalog.label(_selectedDraftBoardId!),
          ].join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.fromLTRB(14, 7, 14, 7),
          decoration: BoxDecoration(
            color: tokens.bgCanvas,
            border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
          ),
          child: Row(
            children: <Widget>[
              Flexible(
                child: EditorialToolbarDropdownButton(
                  key: const Key('draft_filter_btn'),
                  anchorKey: _draftFilterBtnKey,
                  icon: FLucideIcons.listFilter,
                  label: filterLabel,
                  active: activeFilters > 0,
                  onTap: () => _showDraftFilterMenu(context, catalog),
                ),
              ),
              const SizedBox(width: 8),
              EditorialDualSegmentToggle<_DraftSort>(
                key: const Key('draft_sort_toggle'),
                value: _draftSort,
                firstValue: _DraftSort.recentUpdated,
                firstLabel: '最近编辑',
                firstKey: const Key('activity_draft_sort_recent'),
                secondValue: _DraftSort.createdTime,
                secondLabel: '创建时间',
                secondKey: const Key('activity_draft_sort_created'),
                onChanged: (v) => setState(() => _draftSort = v),
              ),
            ],
          ),
        ),
        Expanded(
          child: !_draftsLoaded
              ? _buildSkeletonList()
              : drafts.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: EditorialEmptyState(
                      icon: hasQuery || activeFilters > 0
                          ? FLucideIcons.searchX
                          : FLucideIcons.fileEdit,
                      title: hasQuery || activeFilters > 0
                          ? '当前筛选条件下暂无草稿'
                          : '暂无本地草稿',
                      subtitle: hasQuery || activeFilters > 0
                          ? '可清空筛选查看全部本机草稿'
                          : '撰写新主题、回复或编辑旧帖时离开，内容与暂存配图会自动安全保存于此，永不淘汰。',
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 72),
                  itemCount: drafts.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final draft = drafts[index];
                    final boardLabel = draft.boardName.isNotEmpty
                        ? draft.boardName
                        : catalog.label(draft.boardId);
                    return _ActivityDraftCard(
                      draft: draft,
                      boardLabel: boardLabel,
                      onOpen: () => unawaited(_openDraft(draft)),
                      onDelete: () => unawaited(_deleteDraft(draft)),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildSkeletonList() {
    return ListView.builder(
      itemCount: 6,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      itemBuilder: (context, _) => const Padding(
        padding: EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            EditorialPulseSkeleton(height: 14, width: 220),
            SizedBox(height: 7),
            EditorialPulseSkeleton(height: 11, width: 150),
          ],
        ),
      ),
    );
  }
}

class _MyThreadRow extends StatelessWidget {
  const _MyThreadRow({
    required this.item,
    required this.onOpen,
    required this.onEdit,
  });

  final EnrichedMyThread item;
  final VoidCallback onOpen;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final entry = item.entry;
    final locked = entry.isLocked || entry.status == MyActivityStatus.closed;
    final lastTime = item.effectiveLastPostAt != null
        ? formatRelativeMoment(item.effectiveLastPostAt!)
        : null;

    return Container(
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: InkWell(
        key: ValueKey<String>('my_thread_row_${entry.threadId}'),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 3,
                height: 22,
                margin: const EdgeInsets.only(top: 2, right: 10),
                color: locked
                    ? tokens.borderStrong
                    : item.hasUnreadReplies
                    ? tokens.accentPrimary
                    : tokens.inkSecondary.withValues(alpha: 0.45),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      entry.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: type.feedTitle.copyWith(
                        fontWeight: FontWeight.w600,
                        color: locked ? tokens.inkSecondary : tokens.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        if (entry.boardName.isNotEmpty)
                          Text(
                            entry.boardName,
                            style: type.metaMono.copyWith(
                              fontSize: 11,
                              color: tokens.inkSecondary,
                            ),
                          ),
                        if (item.effectiveLastPoster.isNotEmpty ||
                            lastTime != null)
                          Text(
                            '末回 ${item.effectiveLastPoster}${lastTime != null ? ' · $lastTime' : ''}',
                            style: type.metaMono.copyWith(
                              fontSize: 10.5,
                              color: tokens.inkMuted,
                            ),
                          ),
                        if (entry.status != MyActivityStatus.common)
                          _ActivityStatusBadge(
                            status: entry.status,
                            label: entry.statusLabel,
                          ),
                        if (item.hasLocalMarkdownSource)
                          const _SourceHintPill(label: 'MD 源码'),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  if (item.cachedReplyCount != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      margin: const EdgeInsets.only(bottom: 6),
                      decoration: BoxDecoration(
                        color: item.cachedReplyCount! >= 100
                            ? tokens.accentPrimarySoft
                            : tokens.bgSubtle,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rXs,
                        ),
                        border: Border.all(
                          color: item.cachedReplyCount! >= 100
                              ? tokens.accentPrimaryBorder
                              : tokens.borderSubtle,
                        ),
                      ),
                      child: Text(
                        '${item.cachedReplyCount}',
                        style: type.metaMono.copyWith(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: item.cachedReplyCount! >= 100
                              ? tokens.accentPrimary
                              : tokens.inkPrimary,
                        ),
                      ),
                    ),
                  if (!locked)
                    InkWell(
                      key: ValueKey<String>('my_thread_edit_${entry.threadId}'),
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rXs,
                      ),
                      onTap: onEdit,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.accentPrimarySoft,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rXs,
                          ),
                          border: Border.all(color: tokens.accentPrimaryBorder),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              FLucideIcons.penLine,
                              size: 11.5,
                              color: tokens.accentPrimary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '编辑',
                              style: type.uiLabel.copyWith(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: tokens.accentPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MyPostRow extends StatelessWidget {
  const _MyPostRow({
    required this.item,
    required this.onOpenPost,
    required this.onEdit,
  });

  final EnrichedMyPost item;
  final VoidCallback onOpenPost;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final entry = item.entry;
    final locked = entry.isLocked || entry.status == MyActivityStatus.closed;
    final timeText = entry.postedAt != null
        ? formatRelativeMoment(entry.postedAt!)
        : null;

    return Container(
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: InkWell(
        key: ValueKey<String>('my_post_row_${entry.postId}'),
        onTap: onOpenPost,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        if (item.floor != null) ...<Widget>[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.accentPrimarySoft,
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rXs,
                              ),
                              border: Border.all(
                                color: tokens.accentPrimaryBorder,
                              ),
                            ),
                            child: Text(
                              '#${item.floor}',
                              style: type.metaMono.copyWith(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: tokens.accentPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: Text(
                            entry.threadTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type.uiLabel.copyWith(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.inkSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (entry.excerpt.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(9, 6, 9, 6),
                        decoration: BoxDecoration(
                          color: tokens.bgCanvas,
                          border: Border(
                            left: BorderSide(
                              color: tokens.borderStrong,
                              width: 2,
                            ),
                          ),
                        ),
                        child: Text(
                          entry.excerpt,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: type.quoteBody.copyWith(
                            fontSize: 13,
                            color: tokens.inkPrimary,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        if (entry.boardName.isNotEmpty)
                          Text(
                            entry.boardName,
                            style: type.metaMono.copyWith(
                              fontSize: 10.5,
                              color: tokens.inkSecondary,
                            ),
                          ),
                        if (timeText != null)
                          Text(
                            timeText,
                            style: type.metaMono.copyWith(
                              fontSize: 10.5,
                              color: tokens.inkMuted,
                            ),
                          ),
                        if (entry.status != MyActivityStatus.common)
                          _ActivityStatusBadge(
                            status: entry.status,
                            label: entry.statusLabel,
                          ),
                        if (item.hasLocalMarkdownSource)
                          const _SourceHintPill(label: 'MD 源码'),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (!locked)
                InkWell(
                  key: ValueKey<String>('my_post_edit_${entry.postId}'),
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                  onTap: onEdit,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.accentPrimarySoft,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rXs,
                      ),
                      border: Border.all(color: tokens.accentPrimaryBorder),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          FLucideIcons.penLine,
                          size: 11.5,
                          color: tokens.accentPrimary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '编辑',
                          style: type.uiLabel.copyWith(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: tokens.accentPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActivityStatusBadge extends StatelessWidget {
  const _ActivityStatusBadge({required this.status, required this.label});

  final MyActivityStatus status;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final (bg, border, fg) = switch (status) {
      MyActivityStatus.pendingAudit => (
        tokens.semanticWarningSoft,
        tokens.semanticWarningBorder,
        tokens.semanticWarning,
      ),
      MyActivityStatus.recycleBin => (
        tokens.semanticDangerSoft,
        tokens.semanticDangerBorder,
        tokens.semanticDanger,
      ),
      _ => (tokens.bgSubtle, tokens.borderSubtle, tokens.inkMuted),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
        border: Border.all(color: border),
      ),
      child: Text(
        label,
        style: type.metaMono.copyWith(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}

class _SourceHintPill extends StatelessWidget {
  const _SourceHintPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: tokens.semanticPositiveSoft,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
        border: Border.all(color: tokens.semanticPositiveBorder),
      ),
      child: Text(
        label,
        style: type.metaMono.copyWith(
          fontSize: 9.5,
          fontWeight: FontWeight.w600,
          color: tokens.semanticPositive,
        ),
      ),
    );
  }
}

class _FilterChipPill extends StatelessWidget {
  const _FilterChipPill({
    super.key,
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
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? tokens.accentPrimarySoft : tokens.bgSubtle,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
          border: Border.all(
            color: selected ? tokens.accentPrimaryBorder : tokens.borderSubtle,
          ),
        ),
        child: Text(
          label,
          style: type.uiLabel.copyWith(
            fontSize: 12,
            color: selected ? tokens.accentPrimary : tokens.inkSecondary,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _ActivityDraftCard extends StatelessWidget {
  const _ActivityDraftCard({
    required this.draft,
    required this.boardLabel,
    required this.onOpen,
    required this.onDelete,
  });

  final ComposeDraft draft;
  final String boardLabel;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final kindLabel = switch (draft.kind) {
      ComposeDraftKind.newThread => '发新帖',
      ComposeDraftKind.reply => '回帖',
      ComposeDraftKind.editPost => '编辑草稿',
    };
    final title = draft.kind == ComposeDraftKind.newThread
        ? (draft.subject.trim().isNotEmpty ? draft.subject.trim() : '未命名新主题')
        : (draft.subject.trim().isNotEmpty
              ? draft.subject.trim()
              : (draft.threadTitle.trim().isNotEmpty
                    ? draft.threadTitle.trim()
                    : '主题 #${draft.threadId ?? ''}'));
    final preview = draft.markdownBody.replaceAll(RegExp(r'\s+'), ' ').trim();
    final updated = draft.updatedAt.toLocal();
    final timeStr =
        '${updated.month.toString().padLeft(2, '0')}-${updated.day.toString().padLeft(2, '0')} '
        '${updated.hour.toString().padLeft(2, '0')}:${updated.minute.toString().padLeft(2, '0')}';

    return DejavuSurface(
      borderRadius: DejavuThemeTokens.rSm,
      child: InkWell(
        key: ValueKey<String>('draft_card_${draft.id}'),
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.accentPrimarySoft,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rXs,
                      ),
                      border: Border.all(color: tokens.accentPrimaryBorder),
                    ),
                    child: Text(
                      kindLabel,
                      style: type.metaMono.copyWith(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: tokens.accentPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      boardLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.metaMono.copyWith(
                        fontSize: 11,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ),
                  Text(
                    timeStr,
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: tokens.inkMuted,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Tooltip(
                    message: '删除草稿',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rXs,
                      ),
                      onTap: onDelete,
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          FLucideIcons.trash2,
                          size: 14,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: type.feedTitle.copyWith(
                  fontWeight: FontWeight.w600,
                  color: tokens.inkPrimary,
                ),
              ),
              if (draft.kind == ComposeDraftKind.reply &&
                  draft.target != null) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  '${draft.targetMode == ReplyTargetMode.quote ? '引用' : '回复'} '
                  '${draft.target!.floor != null ? '#${draft.target!.floor} ' : ''}'
                  '${draft.target!.authorName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    color: tokens.accentPrimary,
                  ),
                ),
              ],
              if (preview.isNotEmpty) ...<Widget>[
                const SizedBox(height: 5),
                Text(
                  preview,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: type.quoteBody.copyWith(
                    fontSize: 13,
                    color: tokens.inkSecondary,
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  Text(
                    '${draft.bodyCharCount} 字'
                    '${draft.attachments.isNotEmpty ? ' · ${draft.attachments.length} 张配图' : ''}',
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: tokens.inkMuted,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '继续编辑 →',
                    style: type.uiLabel.copyWith(
                      fontSize: 11.5,
                      color: tokens.accentPrimary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActivityCancellation implements ForumCancellation {
  bool _cancelled = false;
  final Set<void Function()> _listeners = <void Function()>{};

  @override
  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final fn in List<void Function()>.of(_listeners)) {
      fn();
    }
    _listeners.clear();
  }

  @override
  void Function() addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return () {};
    }
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }
}
