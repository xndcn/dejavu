import 'dart:async';
import 'dart:math' as math;
import 'package:ai_core/ai_core.dart';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/avatar_cache.dart';
import '../../core/providers.dart';
import '../../core/settings_state.dart';
import '../gallery/image_gallery_page.dart';
import 'content_view.dart';
import '../ai_studio/daily_reading.dart';
import 'post_attachment.dart';
import 'post_image.dart';
part 'daily_peek.dart';

/// Shows the C1 Editorial Thread Peek container matching [MemberDossier]:
/// - Desktop (`>= 760px`): right-docked `420px ↔ 680px` drawer with subtle scrim,
///   `Esc` dismissal, and zero disturbance to the 3-column workbench.
/// - Mobile (`< 760px`): architectural `DraggableScrollableSheet` (`0.60 → 0.92`).
typedef ThreadPeekNestedUrlCallback =
    Future<void> Function(
      BuildContext sheetContext,
      String url,
      VoidCallback dismissPeek,
    );

int _nextPeekSessionId = 0;

Future<void> showThreadPeekSheet(
  BuildContext context, {
  required ThreadLinkTarget target,
  required ValueChanged<ThreadSelection> onEnterFullThread,
  int? targetFloor,
  DailyPeekContext? daily,
  void Function(PeekReadReceipt, String)? onPeekUndo,
  String? sourceLabel,
  String? enterLabel,
  CachedThreadLinkMeta? cachedMeta,
  ContentImageWidgetBuilder? imageWidgetBuilder,
  GalleryImageWidgetBuilder? galleryImageBuilder,
  ThreadPeekNestedUrlCallback? onOpenNestedUrl,
}) {
  final sessionId = ++_nextPeekSessionId;
  final isWide = DejavuLayoutProfile.of(context).usesSideDrawerPanels;
  final tokens = DejavuThemeTokens.of(context);

  if (!isWide) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
        return Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(DejavuThemeTokens.rLg),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: tokens.bgCanvas,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(DejavuThemeTokens.rLg),
                ),
                border: Border(
                  top: BorderSide(
                    color: tokens.isDark
                        ? tokens.floatingTopHighlight
                        : tokens.borderSubtle,
                  ),
                ),
                boxShadow: tokens.isDark
                    ? null
                    : <BoxShadow>[
                        BoxShadow(
                          color: tokens.floatingShadowColor,
                          blurRadius: 18,
                          offset: const Offset(0, -4),
                        ),
                      ],
              ),
              child: DraggableScrollableSheet(
                initialChildSize: 0.68,
                minChildSize: 0.45,
                maxChildSize: 0.94,
                expand: false,
                builder: (sheetCtx, scrollController) => Column(
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: 10, bottom: 4),
                      child: Center(
                        child: Container(
                          width: 34,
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
                    Expanded(
                      child: _ThreadPeekBody(
                        sessionId: sessionId,
                        daily: daily,
                        onPeekUndo: onPeekUndo,
                        target: target,
                        targetFloor: targetFloor,
                        sourceLabel: sourceLabel,
                        enterLabel: enterLabel,
                        cachedMeta: cachedMeta,
                        scrollController: scrollController,
                        isWide: false,
                        imageWidgetBuilder: imageWidgetBuilder,
                        galleryImageBuilder: galleryImageBuilder,
                        onOpenNestedUrl: onOpenNestedUrl,
                        onEnterFullThread: (selection) {
                          Navigator.of(ctx).pop();
                          onEnterFullThread(selection);
                        },
                        onClose: () => Navigator.of(ctx).pop(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭站内速览',
    barrierColor: Colors.black.withValues(alpha: tokens.isDark ? 0.42 : 0.18),
    transitionDuration: DejavuMotion.standard(context),
    pageBuilder: (ctx, animation, secondaryAnimation) =>
        _DesktopThreadPeekDrawer(
          sessionId: sessionId,
          daily: daily,
          onPeekUndo: onPeekUndo,
          target: target,
          targetFloor: targetFloor,
          sourceLabel: sourceLabel,
          enterLabel: enterLabel,
          cachedMeta: cachedMeta,
          imageWidgetBuilder: imageWidgetBuilder,
          galleryImageBuilder: galleryImageBuilder,
          onOpenNestedUrl: onOpenNestedUrl,
          onEnterFullThread: (selection) {
            Navigator.of(ctx).pop();
            onEnterFullThread(selection);
          },
          onClose: () => Navigator.of(ctx).pop(),
        ),
    transitionBuilder: (ctx, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: DejavuMotion.standardCurve,
      );
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      );
    },
  );
}

class _DesktopThreadPeekDrawer extends StatefulWidget {
  const _DesktopThreadPeekDrawer({
    required this.sessionId,
    this.daily,
    this.onPeekUndo,
    required this.target,
    required this.onEnterFullThread,
    required this.onClose,
    this.targetFloor,
    this.sourceLabel,
    this.enterLabel,
    this.cachedMeta,
    this.imageWidgetBuilder,
    this.galleryImageBuilder,
    this.onOpenNestedUrl,
  });

  final int sessionId;
  final DailyPeekContext? daily;
  final void Function(PeekReadReceipt, String)? onPeekUndo;
  final ThreadLinkTarget target;
  final int? targetFloor;
  final String? sourceLabel, enterLabel;
  final CachedThreadLinkMeta? cachedMeta;
  final ValueChanged<ThreadSelection> onEnterFullThread;
  final VoidCallback onClose;
  final ContentImageWidgetBuilder? imageWidgetBuilder;
  final GalleryImageWidgetBuilder? galleryImageBuilder;
  final ThreadPeekNestedUrlCallback? onOpenNestedUrl;
  @override
  State<_DesktopThreadPeekDrawer> createState() =>
      _DesktopThreadPeekDrawerState();
}

class _DesktopThreadPeekDrawerState extends State<_DesktopThreadPeekDrawer> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final profile = DejavuLayoutProfile.of(context);
    final screenW = MediaQuery.sizeOf(context).width;
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    final baseW = profile.isPhoneLandscape
        ? (screenW * 0.50).clamp(340.0, 440.0)
        : 440.0;
    final expandedW = profile.isPhoneLandscape
        ? math.min(620.0, math.max(baseW, screenW - 72.0))
        : math.min(680.0, math.max(420.0, screenW - 48.0));
    final targetW = _expanded ? expandedW : baseW;
    final reduce = MediaQuery.disableAnimationsOf(context);

    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          DismissIntent: CallbackAction<DismissIntent>(
            onInvoke: (_) {
              widget.onClose();
              return null;
            },
          ),
        },
        child: Focus(
          autofocus: true,
          child: Align(
            alignment: Alignment.centerRight,
            child: Material(
              color: Colors.transparent,
              child: AnimatedContainer(
                key: const Key('thread_peek_desktop_drawer'),
                duration: reduce
                    ? Duration.zero
                    : DejavuMotion.standard(context),
                curve: DejavuMotion.standardCurve,
                width: targetW,
                height: double.infinity,
                decoration: BoxDecoration(
                  color: tokens.bgCanvas,
                  border: Border(left: BorderSide(color: tokens.borderStrong)),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: tokens.floatingShadowColor,
                      blurRadius: 28,
                      offset: const Offset(-6, 0),
                    ),
                  ],
                ),
                child: Padding(
                  padding: EdgeInsets.only(bottom: viewInsetsBottom),
                  child: SafeArea(
                    top: true,
                    left: false,
                    right: true,
                    bottom: viewInsetsBottom == 0,
                    child: _ThreadPeekBody(
                      sessionId: widget.sessionId,
                      daily: widget.daily,
                      onPeekUndo: widget.onPeekUndo,
                      target: widget.target,
                      targetFloor: widget.targetFloor,
                      sourceLabel: widget.sourceLabel,
                      enterLabel: widget.enterLabel,
                      cachedMeta: widget.cachedMeta,
                      isWide: true,
                      isExpandedWidth: _expanded,
                      onToggleExpandWidth: () =>
                          setState(() => _expanded = !_expanded),
                      imageWidgetBuilder: widget.imageWidgetBuilder,
                      galleryImageBuilder: widget.galleryImageBuilder,
                      onOpenNestedUrl: widget.onOpenNestedUrl,
                      onEnterFullThread: widget.onEnterFullThread,
                      onClose: widget.onClose,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ThreadPeekBody extends ConsumerStatefulWidget {
  const _ThreadPeekBody({
    required this.sessionId,
    this.daily,
    this.onPeekUndo,
    required this.target,
    required this.isWide,
    required this.onEnterFullThread,
    required this.onClose,
    this.targetFloor,
    this.sourceLabel,
    this.enterLabel,
    this.cachedMeta,
    this.scrollController,
    this.isExpandedWidth = false,
    this.onToggleExpandWidth,
    this.imageWidgetBuilder,
    this.galleryImageBuilder,
    this.onOpenNestedUrl,
  });

  final int sessionId;
  final DailyPeekContext? daily;
  final void Function(PeekReadReceipt, String)? onPeekUndo;
  final ThreadLinkTarget target;
  final int? targetFloor;
  final String? sourceLabel, enterLabel;
  final CachedThreadLinkMeta? cachedMeta;
  final bool isWide;
  final bool isExpandedWidth;
  final VoidCallback? onToggleExpandWidth;
  final ScrollController? scrollController;
  final ValueChanged<ThreadSelection> onEnterFullThread;
  final VoidCallback onClose;
  final ContentImageWidgetBuilder? imageWidgetBuilder;
  final GalleryImageWidgetBuilder? galleryImageBuilder;
  final ThreadPeekNestedUrlCallback? onOpenNestedUrl;
  @override
  ConsumerState<_ThreadPeekBody> createState() => _ThreadPeekBodyState();
}

class _ThreadPeekBodyState extends ConsumerState<_ThreadPeekBody>
    with WidgetsBindingObserver {
  void _refreshVisit(_PeekVisit v) {
    if (mounted && v == _visit) setState(() {});
  }

  late _PeekVisit _visit;
  final _visits = <_PeekVisit>[];
  Timer? _tick;
  bool _foreground = true;
  bool _entering = false;
  bool _pushing = false;
  final _progress = ValueNotifier<double>(0);
  final _remaining = ValueNotifier<int>(6);
  static const int _maxPreviewFloors = 5;

  late ThreadLinkTarget _activeTarget;
  int? _activeTargetFloor;
  String? _activeSourceLabel;
  CachedThreadLinkMeta? _activeCachedMeta;
  final List<
    ({
      _PeekVisit visit,
      ThreadLinkTarget target,
      int? targetFloor,
      String? sourceLabel,
      CachedThreadLinkMeta? cachedMeta,
    })
  >
  _peekBackStack =
      <
        ({
          _PeekVisit visit,
          ThreadLinkTarget target,
          int? targetFloor,
          String? sourceLabel,
          CachedThreadLinkMeta? cachedMeta,
        })
      >[];
  ThreadPage? _page;
  ReadProgress? _readProgress;
  int? _lastReadFloor;
  bool _loading = true;
  bool _fromCache = false;
  Object? _error;
  StreamSubscription<ThreadPage>? _sub;
  LlmCancelToken? _cancel;
  int _loadGen = 0;
  Future<Map<String, CachedThreadLinkMeta>>? _previewLinkMetasFuture;
  int? _previewLinkMetasIdentity;
  final ScrollController _internalScrollController = ScrollController();
  final GlobalKey _focusPostKey = GlobalKey();
  String? _scrolledFocusKey;

  ScrollController get _effectiveScrollController =>
      widget.scrollController ?? _internalScrollController;
  String get _heroSessionPrefix =>
      'peek_${widget.sessionId}_${_activeTarget.threadId}_';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _visit = _PeekVisit(widget.daily);
    _visits.add(_visit);
    _activeTarget = widget.target;
    _activeTargetFloor = widget.targetFloor;
    _activeSourceLabel = widget.sourceLabel;
    _activeCachedMeta = widget.cachedMeta;
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) _visit.interrupted = true;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    _progress.dispose();
    _remaining.dispose();
    for (final v in _visits) {
      v.closed = true;
      v.offer();
    }
    _cancel?.cancel();
    unawaited(_sub?.cancel());
    _internalScrollController.dispose();
    super.dispose();
  }

  PageLocator _initialPeekLocator(ReadProgress? progress, bool resumeEnabled) {
    final t = _activeTarget;
    if (t.postId != null && t.postId!.isNotEmpty) {
      return ContainingPost(t.postId!);
    }
    if (t.lastPage) return const LastPage();
    if (t.page != null && t.page! > 1) return PageNumber(t.page!);
    // A floor-only citation can survive eviction of its PID. Try the site's
    // usual page size, then verify the floor against the returned page.
    final floor = _activeTargetFloor;
    if (floor != null && floor > 0) return PageNumber((floor - 1) ~/ 50 + 1);
    if (resumeEnabled && progress?.lastReadPostId != null) {
      return ContainingPost(progress!.lastReadPostId!);
    }
    return const PageNumber(1);
  }

  PageLocator _fullThreadLocator() {
    final resumeEnabled = ref.read(appSettingsProvider).resumeReadingPosition;
    final resolvedExplicit = _resolveExplicitFocusPostId(_page);
    if (resolvedExplicit != null && resolvedExplicit.isNotEmpty) {
      return ContainingPost(resolvedExplicit);
    }
    return _initialPeekLocator(_readProgress, resumeEnabled);
  }

  Future<void> _pushInPlacePeek(
    ThreadLinkTarget nextTarget, {
    String? sourceLabel,
  }) async {
    if (_pushing) return;
    _pushing = true;
    _tick?.cancel();
    final parent = _visit;
    parent.offset = _effectiveScrollController.hasClients
        ? _effectiveScrollController.offset
        : 0;
    final generation = _loadGen;
    _peekBackStack.add((
      visit: parent,
      target: _activeTarget,
      targetFloor: _activeTargetFloor,
      sourceLabel: _activeSourceLabel,
      cachedMeta: _activeCachedMeta,
    ));
    CachedThreadLinkMeta? nextMeta;
    try {
      final map = await ref
          .read(forumRepositoryProvider)
          .loadCachedThreadLinkMetas(<String>[nextTarget.threadId]);
      nextMeta = map[nextTarget.threadId];
    } catch (_) {}
    _pushing = false;
    if (!mounted || generation != _loadGen || _visit != parent) return;
    setState(() {
      _visit = _PeekVisit(
        widget.daily == null
            ? null
            : DailyPeekContext(
                nextTarget.threadId,
                nextMeta?.title ?? '',
                nextMeta?.boardId ?? '',
              ),
      );
      _visits.add(_visit);
      _activeTarget = nextTarget;
      _activeTargetFloor = null;
      _activeSourceLabel = sourceLabel ?? '速览内链接';
      _activeCachedMeta = nextMeta;
      _page = null;
      _readProgress = null;
      _lastReadFloor = nextMeta?.lastReadFloor;
      _scrolledFocusKey = null;
    });
    unawaited(_load());
  }

  void _popInPlacePeek() {
    if (_pushing) return;
    if (_peekBackStack.isEmpty) return;
    final prev = _peekBackStack.removeLast();
    setState(() {
      _visit = prev.visit;
      _activeTarget = prev.target;
      _activeTargetFloor = prev.targetFloor;
      _activeSourceLabel = prev.sourceLabel;
      _activeCachedMeta = prev.cachedMeta;
      _page = null;
      _readProgress = null;
      _lastReadFloor = prev.cachedMeta?.lastReadFloor;
      _scrolledFocusKey = null;
    });
    unawaited(_load());
  }

  Future<void> _handleNestedUrl(String url) async {
    final adapter = ref.read(forumAdapterProvider);
    final parsed = adapter is ForumLinkResolver
        ? (adapter as ForumLinkResolver).resolveForumLink(url)
        : null;
    if (parsed is ThreadLinkTarget) {
      unawaited(HapticFeedback.selectionClick());
      await _pushInPlacePeek(parsed, sourceLabel: '速览内链接');
      return;
    }
    if (widget.onOpenNestedUrl != null) {
      await widget.onOpenNestedUrl!(context, url, widget.onClose);
      return;
    }
    final uri = Uri.tryParse(url);
    if (uri != null) {
      unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
    }
  }

  Future<void> _load() async {
    _cancel?.cancel();
    unawaited(_sub?.cancel());
    final cancel = LlmCancelToken();
    _cancel = cancel;
    _tick?.cancel();
    _progress.value = 0;
    final gen = ++_loadGen;

    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
        _fromCache = false;
      });
    }

    final repo = ref.read(forumRepositoryProvider);
    final tid = _activeTarget.threadId;
    ReadProgress? progress;
    final lastReadFloor = _activeCachedMeta?.lastReadFloor;
    try {
      // The landing locator depends on the checkpoint; nothing else may
      // delay the page read.
      progress = await repo.loadReadProgress(tid);
    } catch (_) {}

    if (!mounted || cancel.isCancelled || gen != _loadGen) return;
    setState(() {
      _readProgress = progress;
      _lastReadFloor = lastReadFloor;
    });

    final resumeEnabled = ref.read(appSettingsProvider).resumeReadingPosition;
    final locator = _initialPeekLocator(progress, resumeEnabled);

    // SWR emits a local hit before it starts revalidation. Another cached
    // page of this thread says nothing about this specific locator.
    var fetching = false;
    _sub = repo
        .watchThreadPage(
          tid,
          locator,
          scope: 'thread_peek:$tid',
          cancellation: cancel,
          onRefresh: () => fetching = true,
        )
        .listen(
          (page) {
            if (!mounted || cancel.isCancelled || gen != _loadGen) return;
            setState(() {
              _page = page;
              _previewLinkMetasFuture = null;
              _previewLinkMetasIdentity = null;
              _loading = false;
              _error = null;
              _fromCache = !fetching;
            });
            _scheduleScrollToFocusedPost(gen);
            if (_visit.daily != null) _ready(page, gen);
          },
          onError: (Object err) {
            if (!mounted || cancel.isCancelled || gen != _loadGen) return;
            if (err is RequestCancelledException) return;
            setState(() {
              _loading = false;
              _tick?.cancel();
              _visit.ready = false;
              _error = err;
            });
          },
          onDone: () {
            if (!mounted || cancel.isCancelled || gen != _loadGen) return;
            if (_loading) {
              setState(() => _loading = false);
            }
          },
        );
    final lastReadPostId = progress?.lastReadPostId;
    if (lastReadPostId != null && lastReadFloor == null) {
      unawaited(_resolveLastReadFloor(tid, lastReadPostId, gen, cancel));
    }
  }

  /// The floor label is secondary: it is resolved after the page read is
  /// queued, from one column instead of a decoded post.
  Future<void> _resolveLastReadFloor(
    String threadId,
    String postId,
    int gen,
    LlmCancelToken cancel,
  ) async {
    int? floor;
    try {
      floor = await ref
          .read(forumRepositoryProvider)
          .cachedPostFloor(threadId, postId);
    } catch (_) {
      // The badge simply stays hidden without a cached floor.
      return;
    }
    if (floor == null || !mounted || cancel.isCancelled || gen != _loadGen) {
      return;
    }
    setState(() => _lastReadFloor = floor);
  }

  String? _resolveExplicitFocusPostId(ThreadPage? page) {
    final explicitPid = _activeTarget.postId;
    if (explicitPid != null && explicitPid.isNotEmpty) return explicitPid;
    final targetFloor = _activeTargetFloor;
    if (targetFloor != null && targetFloor > 0 && page != null) {
      final alive = page.posts.where((p) => !p.isDeleted).toList();
      for (final p in alive) {
        if (p.floor == targetFloor) return p.id;
      }
      if (alive.isNotEmpty) {
        for (final resolved in resolvePostFloors(alive)) {
          if (resolved.floor == targetFloor) return resolved.post.id;
        }
      }
    }
    return null;
  }

  String? _resolveFocusPostId(ThreadPage? page, bool resumeEnabled) {
    final explicit = _resolveExplicitFocusPostId(page);
    if (explicit != null || _activeTargetFloor != null) return explicit;
    return resumeEnabled ? _readProgress?.lastReadPostId : null;
  }

  void _scheduleScrollToFocusedPost(int gen) {
    final page = _page;
    if (page == null) return;
    final settings = ref.read(appSettingsProvider);
    final focusPid = _resolveFocusPostId(page, settings.resumeReadingPosition);
    if (focusPid == null || focusPid.isEmpty) return;
    final preview = _selectPreviewPosts(page);
    final focusIdx = preview.indexWhere((p) => p.id == focusPid);
    if (focusIdx <= 0) return;
    final scrollKey = '$gen:$focusPid';
    if (_scrolledFocusKey == scrollKey) return;
    _scrolledFocusKey = scrollKey;
    void tryScroll(int attemptsLeft) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || gen != _loadGen) return;
        final focusCtx = _focusPostKey.currentContext;
        final scrollCtrl = _effectiveScrollController;
        if (focusCtx != null && scrollCtrl.hasClients) {
          final renderObj = focusCtx.findRenderObject();
          if (renderObj != null) {
            final viewport = RenderAbstractViewport.of(renderObj);
            final reveal = viewport.getOffsetToReveal(renderObj, 0.04);
            final pos = scrollCtrl.position;
            final targetOffset = reveal.offset.clamp(
              pos.minScrollExtent,
              pos.maxScrollExtent,
            );
            if ((pos.pixels - targetOffset).abs() > 0.5) {
              scrollCtrl.jumpTo(targetOffset);
            }
            return;
          }
          unawaited(
            Scrollable.ensureVisible(
              focusCtx,
              alignment: 0.04,
              duration: Duration.zero,
            ),
          );
          return;
        }
        if (attemptsLeft > 0) {
          tryScroll(attemptsLeft - 1);
        }
      });
    }

    tryScroll(6);
  }

  List<Post> _selectPreviewPosts(ThreadPage page) {
    final all = page.posts.where((p) => !p.isDeleted).toList(growable: false);
    if (all.isEmpty) return const <Post>[];

    final filterAuthorId = _activeTarget.authorId;
    final filtered = (filterAuthorId != null && filterAuthorId.isNotEmpty)
        ? all.where((p) => p.authorId == filterAuthorId).toList(growable: false)
        : all;
    final source = filtered.isNotEmpty ? filtered : all;

    // Anchor around target postId, targetFloor, or resume postId if present on this page.
    final focusPid = _resolveFocusPostId(
      page,
      ref.read(appSettingsProvider).resumeReadingPosition,
    );
    if (focusPid != null) {
      final idx = source.indexWhere((p) => p.id == focusPid);
      if (idx != -1) {
        final start = (idx - 1).clamp(0, source.length - 1);
        final end = math.min(source.length, start + _maxPreviewFloors);
        final slice = source.sublist(start, end);
        // If OP is on the page and not in slice, keep OP first for context.
        if (source.first.floor == 1 && slice.first.id != source.first.id) {
          return <Post>[source.first, ...slice.take(_maxPreviewFloors - 1)];
        }
        return slice;
      }
    }
    if (_activeTarget.lastPage) {
      final start = math.max(0, source.length - _maxPreviewFloors);
      return source.sublist(start);
    }
    return source.take(_maxPreviewFloors).toList(growable: false);
  }

  String _landingSummary(bool resumeEnabled) {
    final t = _activeTarget;
    final explicitPid = _resolveExplicitFocusPostId(_page);
    if (_activeTargetFloor != null && explicitPid == null && _page != null) {
      return '当前页未找到 #$_activeTargetFloor 楼';
    }
    if (explicitPid != null || _activeTargetFloor != null) {
      final matched = explicitPid != null
          ? _page?.posts.where((p) => p.id == explicitPid).firstOrNull
          : null;
      final floorNum = matched?.floor ?? _activeTargetFloor;
      return floorNum != null ? '链接定位至 #$floorNum 楼' : '链接定位至指定楼层';
    }
    if (t.authorId != null && t.authorId!.isNotEmpty) {
      return '打开后仅看作者 UID ${t.authorId}';
    }
    if (t.lastPage) return '链接直达末页最新回复';
    if (t.page != null && t.page! > 1) return '链接定位至第 ${t.page} 页';
    if (resumeEnabled && _readProgress?.lastReadPostId != null) {
      return _lastReadFloor != null
          ? '按设置自动续读 · 上次读至 #$_lastReadFloor 楼'
          : '按设置自动续读 · 回到上次阅读位置';
    }
    return '从首楼 #1 开始阅读';
  }

  String _primaryCtaLabel(bool resumeEnabled, {bool compact = false}) {
    if (widget.enterLabel case final label?) return label;
    // The daily location bar already identifies the destination floor.
    if (_visit.daily != null) return '完整阅读 →';
    final t = _activeTarget;
    final explicitPid = _resolveExplicitFocusPostId(_page);
    if (_activeTargetFloor != null && explicitPid == null) return '完整阅读 →';
    if (explicitPid != null) {
      final matched = _page?.posts
          .where((p) => p.id == explicitPid)
          .firstOrNull;
      final floorNum = matched?.floor ?? _activeTargetFloor;
      if (compact) {
        return floorNum != null ? '定位 #$floorNum →' : '定位楼层 →';
      }
      return floorNum != null ? '定位 #$floorNum 完整阅读 →' : '定位楼层完整阅读 →';
    }
    if (t.lastPage) return compact ? '去末页 →' : '前往末页完整阅读 →';
    if (t.page != null && t.page! > 1) {
      return compact ? '第 ${t.page} 页 →' : '前往第 ${t.page} 页阅读 →';
    }
    if (resumeEnabled && _readProgress?.lastReadPostId != null) {
      return _lastReadFloor != null ? '继续 #$_lastReadFloor 楼 →' : '继续阅读 →';
    }
    if (compact) return '完整阅读 →';
    final totalPages = _page?.totalPages ?? 1;
    if (totalPages > 1) return '完整阅读（$totalPages 页）→';
    return '完整阅读 →';
  }

  void _enterFullThread() {
    unawaited(HapticFeedback.selectionClick());
    final locator = _fullThreadLocator();
    final t = _activeTarget;
    final explicitPid = _resolveExplicitFocusPostId(_page);
    _promote(
      ThreadSelection(
        threadId: t.threadId,
        locator: locator,
        initialTitle: _page?.title ?? _activeCachedMeta?.title,
        boardId: _page?.boardId ?? _activeCachedMeta?.boardId,
        replyCount: _activeCachedMeta?.replyCount,
        filterAuthorId: t.authorId,
        spotlightOnEnter: explicitPid != null && explicitPid.isNotEmpty,
      ),
    );
  }

  void _promote(ThreadSelection target) {
    if (_entering) return;
    _entering = true;
    _tick?.cancel();
    for (final v in _visits) {
      if (v.daily?.tid == target.threadId) v.transferred = true;
    }
    final current = _visit.daily;
    final same = current?.tid == target.threadId;
    widget.onEnterFullThread(
      ThreadSelection(
        threadId: target.threadId,
        locator: target.locator,
        initialTitle: target.initialTitle,
        boardId: target.boardId,
        replyCount: target.replyCount,
        filterAuthorId: target.filterAuthorId,
        spotlightOnEnter: target.spotlightOnEnter,
        readOrigin: current == null
            ? ReadOrigin.feed
            : same
            ? current.origin
            : ReadOrigin.dailyBrief,
        readTopic: same ? current?.topic : null,
      ),
    );
  }

  void _openInBrowser() {
    unawaited(
      launchUrl(
        _activeTarget.canonicalUri,
        mode: LaunchMode.externalApplication,
      ),
    );
  }

  void _openGallery(String heroTag, List<Post> posts) {
    final adapter = ref.read(forumAdapterProvider);
    final deps = ref.read(appDependenciesProvider);
    final referer = adapter.threadWebUri(_activeTarget.threadId);
    final items = <GalleryImageItem>[];
    for (final post in posts) {
      final imgs = post.content.collectImages();
      for (var i = 0; i < imgs.length; i++) {
        items.add(
          GalleryImageItem(
            ocrOrigin: (
              url: imgs[i].url,
              threadId: _activeTarget.threadId,
              postId: post.id,
              floor: post.floor,
              imageIndex: i + 1,
            ),
            url: imgs[i].url,
            thumbUrl: imgs[i].thumbUrl,
            attachmentId: imgs[i].attachmentId,
            referer: referer,
            heroTag: '$_heroSessionPrefix${post.id}_$i',
            postId: post.id,
            floor: post.floor,
            authorName: post.authorName,
          ),
        );
      }
    }
    final idx = items.indexWhere((e) => e.heroTag == heroTag);
    if (idx == -1) return;
    unawaited(
      ImageGalleryPage.open(
        context,
        items: items,
        initialIndex: idx,
        imageBuilder: widget.galleryImageBuilder,
        store: deps.imageStore,
        saver: deps.imageSaveService,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final settings = ref.watch(appSettingsProvider);
    final catalog = ref.watch(boardCatalogProvider);
    final adapter = ref.watch(forumAdapterProvider);
    final deps = ref.watch(appDependenciesProvider);
    final avatarCache = ref.watch(avatarCacheProvider);

    final boardId = _page?.boardId ?? _activeCachedMeta?.boardId;
    final boardLabel = catalog.label(boardId);
    final visibleRootIds = ref.watch(visibleRootBoardIdsProvider);
    final hiddenRootId =
        (boardId != null &&
            boardId.isNotEmpty &&
            !isBoardIdVisible(
              boardId,
              catalog: catalog,
              visibleRootIds: visibleRootIds,
            ))
        ? catalog.rootOf(boardId)
        : null;
    final siteId = ref.watch(forumRepositoryProvider).siteId;
    final title = _page?.title.isNotEmpty == true
        ? _page!.title
        : (_activeCachedMeta?.title.isNotEmpty == true
              ? _activeCachedMeta!.title
              : '站内主题 #${_activeTarget.threadId}');
    final focusPid = _resolveFocusPostId(_page, settings.resumeReadingPosition);
    final media = MediaQuery.of(context);
    final compactFooter =
        !widget.isWide &&
        (media.size.width < 430 || media.textScaler.scale(14) > 17);
    final imageEnv = (
      store: deps.imageStore,
      saver: deps.imageSaveService,
      network: deps.networkPolicy,
      mode: settings.autoFullImageMode,
      referer: adapter.threadWebUri(_activeTarget.threadId),
    );
    final attachmentService = deps.attachmentService;
    final ReaderAttachmentEnvironment? attachEnv = attachmentService == null
        ? null
        : (
            service: attachmentService,
            referer: adapter.threadWebUri(_activeTarget.threadId),
            openThread: _openInBrowser,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Editorial Peek Header
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
          decoration: BoxDecoration(
            color: tokens.bgSurface,
            border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        if (_peekBackStack.isNotEmpty)
                          InkWell(
                            key: const Key('thread_peek_back_btn'),
                            onTap: _popInPlacePeek,
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rXs,
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.bgSubtle,
                                border: Border.all(color: tokens.borderStrong),
                                borderRadius: BorderRadius.circular(
                                  DejavuThemeTokens.rXs,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(
                                    FLucideIcons.arrowLeft,
                                    size: 11,
                                    color: tokens.inkPrimary,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    '上一速览',
                                    style: type.metaMono.copyWith(
                                      fontSize: 10,
                                      color: tokens.inkPrimary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.accentPrimarySoft,
                            border: Border.all(
                              color: tokens.accentPrimaryBorder,
                            ),
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rXs,
                            ),
                          ),
                          child: Text(
                            '站内速览',
                            style: type.metaMono.copyWith(
                              fontSize: 10,
                              color: tokens.accentPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          '$boardLabel · #${_activeTarget.threadId}',
                          style: type.metaMono.copyWith(
                            fontSize: 11,
                            color: tokens.inkMuted,
                          ),
                        ),
                        if (_visit.daily != null &&
                            !_visit.daily!.transient &&
                            _fromCache)
                          Text(
                            '本地缓存',
                            style: type.metaMono.copyWith(
                              fontSize: 10.5,
                              color: tokens.inkMuted,
                            ),
                          ),
                        if (_activeSourceLabel != null &&
                            _activeSourceLabel!.isNotEmpty)
                          Text(
                            _activeSourceLabel!,
                            style: type.metaMono.copyWith(
                              fontSize: 10.5,
                              color: tokens.inkMuted,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      title,
                      style: type.sectionHeading.copyWith(
                        fontSize: 15.5,
                        height: 1.35,
                      ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              if (widget.isWide && widget.onToggleExpandWidth != null)
                IconButton(
                  key: const Key('thread_peek_expand_width_btn'),
                  tooltip: widget.isExpandedWidth
                      ? '收窄至 440px'
                      : '展开至 680px 测度',
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.onToggleExpandWidth,
                  icon: Icon(
                    widget.isExpandedWidth
                        ? FLucideIcons.minimize2
                        : FLucideIcons.maximize2,
                    size: 16,
                    color: tokens.inkSecondary,
                  ),
                ),
              IconButton(
                key: const Key('thread_peek_close_btn'),
                tooltip: '关闭 (Esc)',
                visualDensity: VisualDensity.compact,
                onPressed: widget.onClose,
                icon: Icon(
                  FLucideIcons.x,
                  size: 17,
                  color: tokens.inkSecondary,
                ),
              ),
            ],
          ),
        ),

        if (hiddenRootId != null)
          Container(
            key: const Key('thread_peek_hidden_board_banner'),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: tokens.softTint(tokens.semanticWarning),
              border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  FLucideIcons.eyeOff,
                  size: 13.5,
                  color: tokens.semanticWarning,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    '来自已隐藏版块「${catalog.label(hiddenRootId)}」· 临时查看',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: type.uiLabel.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: tokens.semanticWarning,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  key: const Key('thread_peek_reenable_board_btn'),
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  onTap: () {
                    unawaited(HapticFeedback.selectionClick());
                    unawaited(
                      ref
                          .read(appSettingsProvider.notifier)
                          .setBoardEnabled(siteId, hiddenRootId, true, catalog),
                    );
                  },
                  child: Container(
                    constraints: BoxConstraints(
                      minHeight: widget.isWide ? 32 : 40,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: tokens.bgSurface,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rSm,
                      ),
                      border: Border.all(
                        color: tokens.softBorder(tokens.semanticWarning),
                      ),
                    ),
                    child: Text(
                      '重新启用',
                      style: type.uiLabel.copyWith(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.semanticWarning,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

        // Landing status bar
        if (_visit.daily != null && !_visit.daily!.transient)
          _dailyBar(settings.resumeReadingPosition)
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: tokens.bgSubtle,
              border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  FLucideIcons.compass,
                  size: 13,
                  color: tokens.accentPrimary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _landingSummary(settings.resumeReadingPosition),
                    style: type.uiLabel.copyWith(
                      fontSize: 11.5,
                      color: tokens.inkSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (_page != null) ...<Widget>[
                  const SizedBox(width: 8),
                  Text(
                    _fromCache
                        ? '本地缓存'
                        : '第 ${_page!.page}/${_page!.totalPages} 页',
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: _fromCache
                          ? tokens.semanticPositive
                          : tokens.inkMuted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),

        // Scrollable preview floors
        Expanded(
          child: NotificationListener<ScrollNotification>(
            onNotification: _onPreviewScroll,
            child: _buildBodyContent(
              tokens: tokens,
              type: type,
              settings: settings,
              adapter: adapter,
              avatarCache: avatarCache,
              imageEnv: imageEnv,
              attachEnv: attachEnv,
              focusPid: focusPid,
            ),
          ),
        ),

        // Sticky Footer Actions
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          decoration: BoxDecoration(
            color: tokens.bgSurface,
            border: Border(top: BorderSide(color: tokens.borderSubtle)),
          ),
          child: SafeArea(
            top: false,
            child: Row(
              children: <Widget>[
                if (compactFooter) ...<Widget>[
                  IconButton(
                    key: const Key('thread_peek_browser_btn'),
                    tooltip: '在浏览器中打开',
                    visualDensity: VisualDensity.compact,
                    onPressed: _openInBrowser,
                    icon: Icon(
                      FLucideIcons.externalLink,
                      size: 16,
                      color: tokens.inkSecondary,
                    ),
                  ),
                  IconButton(
                    key: const Key('thread_peek_copy_btn'),
                    tooltip: '复制链接',
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      unawaited(
                        Clipboard.setData(
                          ClipboardData(
                            text: _activeTarget.canonicalUri.toString(),
                          ),
                        ),
                      );
                      unawaited(HapticFeedback.lightImpact());
                    },
                    icon: Icon(
                      FLucideIcons.copy,
                      size: 16,
                      color: tokens.inkSecondary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: FilledButton(
                      key: const Key('thread_peek_enter_full_btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: tokens.accentPrimary,
                        foregroundColor: tokens.inkOnAccent,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rSm,
                          ),
                        ),
                        elevation: 0,
                      ),
                      onPressed: _enterFullThread,
                      child: Text(
                        _primaryCtaLabel(
                          settings.resumeReadingPosition,
                          compact: true,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.uiLabel.copyWith(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkOnAccent,
                        ),
                      ),
                    ),
                  ),
                ] else ...<Widget>[
                  EditorialButton(
                    key: const Key('thread_peek_browser_btn'),
                    icon: FLucideIcons.externalLink,
                    label: '浏览器',
                    variant: EditorialButtonVariant.ghost,
                    compact: true,
                    onPressed: _openInBrowser,
                  ),
                  const SizedBox(width: 4),
                  EditorialButton(
                    key: const Key('thread_peek_copy_btn'),
                    icon: FLucideIcons.copy,
                    label: '复制',
                    variant: EditorialButtonVariant.ghost,
                    compact: true,
                    onPressed: () {
                      unawaited(
                        Clipboard.setData(
                          ClipboardData(
                            text: _activeTarget.canonicalUri.toString(),
                          ),
                        ),
                      );
                      unawaited(HapticFeedback.lightImpact());
                    },
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton(
                        key: const Key('thread_peek_enter_full_btn'),
                        style: FilledButton.styleFrom(
                          backgroundColor: tokens.accentPrimary,
                          foregroundColor: tokens.inkOnAccent,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rSm,
                            ),
                          ),
                          elevation: 0,
                        ),
                        onPressed: _enterFullThread,
                        child: Text(
                          _primaryCtaLabel(settings.resumeReadingPosition),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.uiLabel.copyWith(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: tokens.inkOnAccent,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBodyContent({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required AppSettings settings,
    required ForumAdapter adapter,
    required AvatarDiskCache avatarCache,
    required ReaderImageEnvironment imageEnv,
    required ReaderAttachmentEnvironment? attachEnv,
    required String? focusPid,
  }) {
    if (_loading && _page == null) {
      return ListView(
        controller: _effectiveScrollController,
        padding: const EdgeInsets.all(16),
        children: const <Widget>[
          EditorialPulseSkeleton(height: 18, width: 180),
          SizedBox(height: 12),
          EditorialPulseSkeleton(height: 76),
          SizedBox(height: 14),
          EditorialPulseSkeleton(height: 18, width: 140),
          SizedBox(height: 10),
          EditorialPulseSkeleton(height: 54),
        ],
      );
    }

    if (_error != null && _page == null) {
      final msg = _error is ForumException
          ? (_error! as ForumException).message
          : '无法加载该站内帖子预览';
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(FLucideIcons.wifiOff, size: 28, color: tokens.inkMuted),
              const SizedBox(height: 10),
              Text(
                msg,
                textAlign: TextAlign.center,
                style: type.uiLabel.copyWith(color: tokens.inkSecondary),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                children: <Widget>[
                  EditorialButton(
                    icon: FLucideIcons.refreshCw,
                    label: '重试',
                    variant: EditorialButtonVariant.subtle,
                    compact: true,
                    onPressed: _load,
                  ),
                  EditorialButton(
                    icon: FLucideIcons.externalLink,
                    label: '浏览器打开',
                    variant: EditorialButtonVariant.ghost,
                    compact: true,
                    onPressed: _openInBrowser,
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final page = _page;
    if (page == null) return const SizedBox.shrink();

    final previewPosts = _selectPreviewPosts(page);
    final opAuthorId = page.posts.firstOrNull?.floor == 1
        ? page.posts.first.authorId
        : null;
    final catalog = ref.read(boardCatalogProvider);
    ForumLinkTarget? resolveLink(String rawUrl) => adapter is ForumLinkResolver
        ? (adapter as ForumLinkResolver).resolveForumLink(rawUrl)
        : null;
    final pageIdentity = identityHashCode(page);
    if (_previewLinkMetasIdentity != pageIdentity) {
      _previewLinkMetasIdentity = pageIdentity;
      final ids = <String>{};
      void collectBlocks(List<Block> blocks) {
        for (final block in blocks) {
          if (block is TextBlock) {
            for (final inline in block.inlines) {
              if (inline is! TextRun) continue;
              final url = inline.href ?? inline.text.trim();
              if (url.isEmpty) continue;
              final target = resolveLink(url);
              if (target is ThreadLinkTarget) ids.add(target.threadId);
            }
          } else if (block is QuoteBlock) {
            collectBlocks(block.blocks);
          }
        }
      }

      for (final post in previewPosts) {
        collectBlocks(post.content.blocks);
      }
      _previewLinkMetasFuture = ids.isEmpty
          ? null
          : ref
                .read(forumRepositoryProvider)
                .loadCachedThreadLinkMetas(ids)
                .catchError(
                  (Object _) => const <String, CachedThreadLinkMeta>{},
                );
    }
    final ReaderForumLinkEnvironment peekLinkEnv = (
      resolveLink: resolveLink,
      cachedThreadMetas: _previewLinkMetasFuture,
      boardLabel: catalog.label,
      onPeekLink: (target, meta) =>
          unawaited(_handleNestedUrl(target.canonicalUri.toString())),
      onOpenLinkDirect: (target, meta) {
        if (target is ThreadLinkTarget) {
          _promote(
            ThreadSelection(
              threadId: target.threadId,
              locator: target.postId != null
                  ? ContainingPost(target.postId!)
                  : target.lastPage
                  ? const LastPage()
                  : PageNumber(target.page ?? 1),
              initialTitle: meta?.title,
              boardId: meta?.boardId,
              replyCount: meta?.replyCount,
              filterAuthorId: target.authorId,
              spotlightOnEnter: target.postId != null,
            ),
          );
          return;
        }
        unawaited(_handleNestedUrl(target.canonicalUri.toString()));
      },
    );

    Widget buildPreviewPost(Post post) {
      final isFocus = focusPid != null && post.id == focusPid;
      final isOp =
          post.floor == 1 ||
          (opAuthorId != null && post.authorId == opAuthorId);
      final avatarUri = adapter.avatarUri(post.authorId);
      final avatarProvider = avatarUri == null
          ? null
          : AvatarImageProvider(
              cache: avatarCache,
              userId: post.authorId,
              uri: avatarUri,
            );
      return Container(
        key: isFocus ? _focusPostKey : null,
        padding: isFocus
            ? const EdgeInsets.symmetric(horizontal: 10, vertical: 10)
            : EdgeInsets.zero,
        decoration: isFocus
            ? BoxDecoration(
                color: tokens.accentPrimarySoft,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                border: Border.all(color: tokens.accentPrimaryBorder),
              )
            : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                MonogramAvatar(
                  name: post.authorName,
                  seed: post.authorId,
                  size: 24,
                  imageProvider: avatarProvider,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          post.authorName,
                          style: type.uiLabel.copyWith(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (isOp) ...<Widget>[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.accentPrimarySoft,
                            border: Border.all(
                              color: tokens.accentPrimaryBorder,
                            ),
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rXs,
                            ),
                          ),
                          child: Text(
                            '楼主',
                            style: type.metaMono.copyWith(
                              fontSize: 9.5,
                              color: tokens.accentPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                      if (isFocus) ...<Widget>[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.accentPrimary,
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rXs,
                            ),
                          ),
                          child: Text(
                            (_activeTarget.postId != null ||
                                    _activeTargetFloor != null)
                                ? '定位楼层'
                                : '上次读到这里',
                            style: type.metaMono.copyWith(
                              color: tokens.inkOnAccent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  post.floor != null ? '#${post.floor}' : '',
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    color: tokens.inkMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            PostContentView(
              content: post.content,
              postId: post.id,
              threadId: _activeTarget.threadId,
              imageTagPrefix: '$_heroSessionPrefix${post.id}_',
              dimImagesInDarkMode: settings.dimImagesInDarkMode,
              mergeConsecutiveImages: settings.mergeConsecutiveImages,
              imageEnvironment: imageEnv,
              attachmentEnvironment: attachEnv,
              imageWidgetBuilder: widget.imageWidgetBuilder,
              onLocatePost: (pid) {
                _promote(
                  ThreadSelection(
                    threadId: _activeTarget.threadId,
                    locator: ContainingPost(pid),
                    initialTitle: page.title,
                    boardId: page.boardId,
                    spotlightOnEnter: true,
                  ),
                );
              },
              onOpenThreadPost: (tid, pid) {
                _promote(
                  ThreadSelection(
                    threadId: tid,
                    locator: ContainingPost(pid),
                    spotlightOnEnter: true,
                  ),
                );
              },
              onOpenImage: (tag, _) => _openGallery(tag, previewPosts),
              onOpenUrl: (url) => unawaited(_handleNestedUrl(url)),
              forumLinkEnvironment: peekLinkEnv,
            ),
          ],
        ),
      );
    }

    return SelectionArea(
      child: SingleChildScrollView(
        key: const Key('thread_peek_scroll_view'),
        controller: _effectiveScrollController,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (
              var index = 0;
              index < previewPosts.length;
              index++
            ) ...<Widget>[
              if (index > 0)
                Divider(height: 24, thickness: 1, color: tokens.borderSubtle),
              buildPreviewPost(previewPosts[index]),
            ],
          ],
        ),
      ),
    );
  }
}
