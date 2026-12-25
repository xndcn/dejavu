import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderParagraph, RenderTransform;
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/avatar_cache.dart';
import 'feed_velocity.dart';
import 'feed_velocity_widgets.dart';

part 'feed_gist_widgets.dart';

enum ThreadReadVisualState { neverRead, hasNewReplies, caughtUp }

const _authorRailWidth = 38.0;
const _avatarSize = 34.0;
const _rowTopInset = 11.0;
const _replyBadgeHeight = 20.0;
const _metadataSize = 10.5;
const _metadataHeight = 1.4;
const _dateLetterSpacing = -0.2;

ThreadReadVisualState deriveReadVisualState(
  ThreadSummary thread,
  ReadProgress? progress,
) => readVisualStateAt(thread.lastPostAt.millisecondsSinceEpoch, progress);
ThreadReadVisualState readVisualStateAt(int lastMs, ReadProgress? progress) {
  if (progress == null) return ThreadReadVisualState.neverRead;
  if (progress.caughtUpAt(lastMs)) return ThreadReadVisualState.caughtUp;
  return lastMs > progress.lastOpenedAt.millisecondsSinceEpoch
      ? ThreadReadVisualState.hasNewReplies
      : ThreadReadVisualState.neverRead;
}

/// Editorial feed row with a left-edge read-state spine,
/// Buy & Sell price badges, fluid mobile swipe actions, and 150ms intent prefetch.
class EditorialFeedRow extends StatefulWidget {
  const EditorialFeedRow({
    required this.thread,
    required this.readState,
    required this.selected,
    required this.hasAiSummary,
    required this.avatarCache,
    required this.avatarUri,
    required this.onOpenThread,
    required this.onOpenReplies,
    required this.onPrefetchIntent,
    super.key,
    this.now,
    this.tradeExtension,
    this.highlighted = false,
    this.enableSwipeActions = false,
    this.showBottomBorder = true,
    this.onMarkRead,
    this.onQuickAiSummary,
    this.threadGist,
    this.showGistInline = false,
    this.gistGenerating = false,
    this.gistStage,
    this.onGenerateGist,
    this.onStopGist,
    this.gistPeekOpen = false,
    this.onToggleGistPeek,
    this.onOpenAiStudio,
    this.onBackgroundAiSummary,
    this.onStopAiSummary,
    this.aiRunning = false,
    this.aiUnreadCompleted = false,
    this.aiStepRatio = '',
    this.aiHairlinePhase = EditorialAiProgressPhase.idle,
    this.onOpenInBrowser,
    this.onCopyLink,
    this.onFindSimilar,
    this.velocity,
    this.onInspectVelocity,
    this.boardBadgeLabel,
    this.uncachedRemoteMeta = false,
    this.uncachedMetaLabel = '远端未缓存',
    this.uncachedSealGlyph = '藏',
    this.noteCount = 0,
    this.hasDraft = false,
    this.onTapDraft,
    this.onTapNoteCount,
    this.isFavorited = false,
    this.showFavoriteIndicator = true,
    this.onToggleFavorite,
    this.swipeEndActionOverride,
    this.onEditThread,
    this.highlightQuery,
  });

  final ThreadSummary thread;
  final ThreadReadVisualState readState;
  final DateTime? now;
  final bool selected;
  final TradeExtension? tradeExtension;
  final bool highlighted;
  final bool hasAiSummary;
  final AvatarDiskCache avatarCache;
  final Uri? avatarUri;
  final VoidCallback onOpenThread;
  final VoidCallback onOpenReplies;
  final VoidCallback onPrefetchIntent;
  final bool enableSwipeActions;
  final bool showBottomBorder;
  final VoidCallback? onMarkRead;
  final VoidCallback? onQuickAiSummary;
  final StoredThreadGist? threadGist;
  final bool showGistInline, gistGenerating, gistPeekOpen;
  final String? gistStage;
  final VoidCallback? onGenerateGist,
      onStopGist,
      onToggleGistPeek,
      onOpenAiStudio;
  final VoidCallback? onBackgroundAiSummary;
  final VoidCallback? onStopAiSummary;
  final bool aiRunning;
  final bool aiUnreadCompleted;
  final String aiStepRatio;
  final EditorialAiProgressPhase aiHairlinePhase;
  final VoidCallback? onOpenInBrowser;
  final VoidCallback? onCopyLink;
  final VoidCallback? onFindSimilar;
  final FeedVelocityMetric? velocity;
  final VoidCallback? onInspectVelocity;
  final String? boardBadgeLabel;
  final bool uncachedRemoteMeta;
  final String uncachedMetaLabel;
  final String uncachedSealGlyph;
  final int noteCount;
  final bool hasDraft;
  final VoidCallback? onTapDraft;
  final VoidCallback? onTapNoteCount;
  final bool isFavorited;
  final bool showFavoriteIndicator;
  final VoidCallback? onToggleFavorite;
  final SwipeActionConfig? swipeEndActionOverride;
  final VoidCallback? onEditThread;
  final String? highlightQuery;
  @override
  State<EditorialFeedRow> createState() => _EditorialFeedRowState();
}

class _EditorialFeedRowState extends State<EditorialFeedRow> {
  String get _replyActionLabel => widget.thread.replyCount == 0
      ? '查看首楼'
      : widget.readState == ThreadReadVisualState.hasNewReplies
      ? '跳到第一条新回复'
      : '跳到最后一条回复';

  bool _hovered = false;
  Timer? _intentTimer;
  ({int pointer, Offset origin, double slop})? _press;

  @override
  void dispose() {
    _intentTimer?.cancel();
    super.dispose();
  }

  void _startIntent() {
    _intentTimer?.cancel();
    _intentTimer = Timer(const Duration(milliseconds: 150), () {
      if (mounted) widget.onPrefetchIntent();
    });
  }

  void _cancelIntent() {
    _intentTimer?.cancel();
    _intentTimer = null;
    _press = null;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final isDesktop = DejavuMotion.isDesktopPlatform();
    final gist = widget.threadGist;
    final stale = gist?.isStaleFor(widget.thread.replyCount) ?? false;
    final now = widget.now ?? DateTime.now();
    final readStateLabel = switch (widget.readState) {
      ThreadReadVisualState.neverRead => '未读帖子',
      ThreadReadVisualState.hasNewReplies => '有新回复',
      ThreadReadVisualState.caughtUp => null,
    };
    final titleLabel = [
      ?readStateLabel,
      if (widget.thread.titleStyle?.color != null) '论坛高亮',
    ].join('，');

    final bgColor = widget.selected
        ? tokens.bgActive
        : (widget.highlighted || _hovered)
        ? tokens.bgSubtle.withValues(alpha: 0.72)
        : Colors.transparent;

    Widget rowContent = AnimatedContainer(
      duration: DejavuMotion.micro(context),
      curve: DejavuMotion.microCurve,
      decoration: BoxDecoration(
        color: bgColor,
        border: Border(
          right: BorderSide(
            color: widget.selected
                ? tokens.accentPrimary
                : widget.highlighted
                ? tokens.borderStrong
                : Colors.transparent,
            width: 2.5,
          ),
        ),
      ),
      child: InkWell(
        onTap: widget.onOpenThread,
        onLongPress: !isDesktop ? () => _showMobileActionSheet(context) : null,
        child: Stack(
          children: [
            FeedRowGrid(
              leading: _AuthorRail(
                thread: widget.thread,
                readState: widget.readState,
                now: now,
                velocity: widget.velocity,
                uncachedRemoteMeta: widget.uncachedRemoteMeta,
                uncachedSealGlyph: widget.uncachedSealGlyph,
                boardBadgeLabel: widget.boardBadgeLabel,
                imageProvider:
                    widget.avatarUri == null || widget.uncachedRemoteMeta
                    ? null
                    : AvatarImageProvider(
                        cache: widget.avatarCache,
                        userId: widget.thread.authorId,
                        uri: widget.avatarUri!,
                      ),
              ),
              body: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    label: titleLabel.isEmpty ? null : titleLabel,
                    child: _ThreadHeadline(
                      trade: widget.tradeExtension == null
                          ? widget.thread.tradeSignal
                          : widget.tradeExtension!.signal(
                              widget.thread.boardId,
                              widget.thread.title,
                              parsed: widget.thread.tradeSignal,
                            ),
                      thread: widget.thread,
                      readState: widget.readState,
                      boardBadgeLabel: widget.boardBadgeLabel,
                      highlightQuery: widget.highlightQuery,
                    ),
                  ),
                  if (gist != null &&
                      (widget.showGistInline || widget.gistPeekOpen)) ...[
                    const SizedBox(height: 5),
                    _GistAnnotation(widget, gist, stale),
                  ],
                  const SizedBox(height: 6),
                  _Byline(
                    refresh:
                        widget.showGistInline &&
                            gist != null &&
                            stale &&
                            !widget.gistGenerating
                        ? _GistRefresh(
                            widget.thread.id,
                            widget.thread.replyCount - gist.coveredReplyCount,
                            widget.onGenerateGist,
                          )
                        : null,
                    thread: widget.thread,
                    readState: widget.readState,
                    velocity: widget.velocity,
                    onInspectVelocity: widget.onInspectVelocity,
                    uncachedRemoteMeta: widget.uncachedRemoteMeta,
                    uncachedMetaLabel: widget.uncachedMetaLabel,
                    noteCount: widget.noteCount,
                    hasDraft: widget.hasDraft,
                    onTapDraft: widget.onTapDraft,
                    onTapNoteCount: widget.onTapNoteCount,
                    rowSurfaceColor: widget.selected
                        ? tokens.bgActive
                        : (widget.highlighted || _hovered)
                        ? Color.alphaBlend(
                            tokens.bgSubtle.withValues(alpha: 0.72),
                            tokens.bgSurface,
                          )
                        : tokens.bgSurface,
                  ),
                ],
              ),
              trailing: Semantics(
                key: ValueKey('feed_open_replies_${widget.thread.id}'),
                container: true,
                button: true,
                label: _replyActionLabel,
                onTap: widget.onOpenReplies,
                child: Tooltip(
                  excludeFromSemantics: true,
                  triggerMode: TooltipTriggerMode.manual,
                  message: _replyActionLabel,
                  waitDuration: const Duration(milliseconds: 500),
                  child: GestureDetector(
                    excludeFromSemantics: true,
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onOpenReplies,
                    child: _ActivityRail(
                      thread: widget.thread,
                      readState: widget.readState,
                      hasAiSummary: widget.hasAiSummary || gist != null,
                      stale: stale && !widget.gistGenerating,
                      gistGenerating: widget.gistGenerating,
                      gistStage: widget.gistStage,
                      onBadgeTap: !widget.showGistInline && gist != null
                          ? widget.onToggleGistPeek
                          : widget.gistGenerating
                          ? widget.onStopGist
                          : null,
                      aiRunning: widget.aiRunning,
                      aiUnreadCompleted: widget.aiUnreadCompleted,
                      aiStepRatio: widget.aiStepRatio,
                      now: now,
                    ),
                  ),
                ),
              ),
            ),
            if (widget.readState != ThreadReadVisualState.caughtUp)
              _ReadStateSpine(
                color: widget.readState == ThreadReadVisualState.neverRead
                    ? tokens.accentPrimary
                    : tokens.inkSecondary,
              ),
            if (widget.isFavorited && widget.showFavoriteIndicator)
              Positioned(
                key: ValueKey<String>(
                  'feed_row_fav_ribbon_${widget.thread.id}',
                ),
                top: 0,
                right: 0,
                child: IgnorePointer(
                  child: Semantics(
                    label: '已收藏主题',
                    child: CustomPaint(
                      size: const Size(12, 12),
                      painter: _FavoriteCornerRibbonPainter(
                        color: tokens.accentPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            if (widget.aiRunning || widget.gistGenerating)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 2,
                child: EditorialAiHairline(
                  key: Key('feed_row_ai_hairline_${widget.thread.id}'),
                  phase: widget.aiHairlinePhase == EditorialAiProgressPhase.idle
                      ? EditorialAiProgressPhase.tooling
                      : widget.aiHairlinePhase,
                ),
              ),
          ],
        ),
      ),
    );
    // Switch the seam immediately when a date divider takes its place.
    rowContent = Container(
      decoration: BoxDecoration(
        border: widget.showBottomBorder
            ? Border(bottom: BorderSide(color: tokens.borderSubtle))
            : null,
      ),
      child: rowContent,
    );

    if (isDesktop) {
      rowContent = MouseRegion(
        onEnter: (_) {
          setState(() => _hovered = true);
          _startIntent();
        },
        onExit: (_) {
          setState(() => _hovered = false);
          _cancelIntent();
        },
        child: GestureDetector(
          onSecondaryTapDown: (details) {
            _cancelIntent();
            unawaited(_showContextMenu(context, details.globalPosition));
          },
          child: rowContent,
        ),
      );
    } else if (defaultTargetPlatform == TargetPlatform.android) {
      final gestureSettings = MediaQuery.gestureSettingsOf(context);
      rowContent = Listener(
        onPointerDown: (event) {
          if (_press != null) {
            _cancelIntent();
            return;
          }
          _press = (
            pointer: event.pointer,
            origin: event.position,
            slop: computeHitSlop(event.kind, gestureSettings),
          );
          _startIntent();
        },
        onPointerMove: (event) {
          final press = _press;
          if (press == null || press.pointer != event.pointer) return;
          if ((event.position - press.origin).distanceSquared >
              press.slop * press.slop) {
            _cancelIntent();
          }
        },
        onPointerUp: (_) => _cancelIntent(),
        onPointerCancel: (_) => _cancelIntent(),
        child: rowContent,
      );
    }

    if (widget.enableSwipeActions && !isDesktop) {
      final isUnread = widget.readState != ThreadReadVisualState.caughtUp;
      final endAction =
          widget.swipeEndActionOverride ??
          (isUnread && widget.onMarkRead != null
              ? SwipeActionConfig(
                  icon: FLucideIcons.checkCheck,
                  label: '标为已读',
                  accentColor: tokens.semanticPositive,
                  onTriggered: widget.onMarkRead!,
                )
              : widget.onQuickAiSummary != null
              ? SwipeActionConfig(
                  icon: FLucideIcons.sparkles,
                  label: 'AI 速览',
                  accentColor: tokens.accentAi,
                  onTriggered: widget.onQuickAiSummary!,
                )
              : null);

      rowContent = SwipeActionTile(
        startAction: SwipeActionConfig(
          icon: FLucideIcons.arrowDownToLine,
          label: widget.thread.replyCount == 0
              ? '首楼'
              : widget.readState == ThreadReadVisualState.hasNewReplies
              ? '新回复'
              : '末楼',
          accentColor: tokens.accentPrimary,
          onTriggered: widget.onOpenReplies,
        ),
        endAction: endAction,
        child: rowContent,
      );
    }

    return rowContent;
  }

  // Capture intent and label together. The row can finish generating while
  // a menu is open. A visible Stop command must never dispatch Generate.
  ({
    String symbol,
    IconData icon,
    String label,
    String? hint,
    VoidCallback? run,
  })
  get _gistAction => widget.gistGenerating
      ? (
          symbol: '■',
          icon: FLucideIcons.square,
          label: '停止此帖极速省流',
          hint: null,
          run: widget.onStopGist,
        )
      : widget.threadGist != null
      ? (
          symbol: '↻',
          icon: FLucideIcons.refreshCw,
          label: '刷新一句话速览',
          hint: null,
          run: widget.onGenerateGist,
        )
      : (
          symbol: '✦',
          icon: FLucideIcons.sparkles,
          label: '一句话省流',
          hint: '（极速 · 仅首末页）',
          run: widget.onGenerateGist,
        );

  Future<void> _showContextMenu(BuildContext context, Offset globalPos) async {
    final gist = _gistAction;
    final overlay =
        Navigator.of(
              context,
              rootNavigator: true,
            ).overlay?.context.findRenderObject()
            as RenderBox?;
    if (overlay == null) return;
    final choice = await showMenu<String>(
      useRootNavigator: true,
      context: context,
      popUpAnimationStyle: AnimationStyle.noAnimation,
      position: RelativeRect.fromRect(
        overlay.globalToLocal(globalPos) & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: <PopupMenuEntry<String>>[
        const PopupMenuItem<String>(value: 'open', child: Text('打开帖子')),
        PopupMenuItem<String>(value: 'replies', child: Text(_replyActionLabel)),
        if (gist.run != null)
          PopupMenuItem<String>(
            value: 'gist',
            child: Text(
              '${gist.symbol} ${gist.label}${gist.hint ?? ''}',
              style: TextStyle(color: DejavuThemeTokens.of(context).accentAi),
            ),
          ),
        if (widget.aiRunning) ...<PopupMenuEntry<String>>[
          if (widget.onQuickAiSummary != null)
            PopupMenuItem<String>(
              value: 'ai_progress',
              child: Text(
                widget.aiStepRatio.isNotEmpty
                    ? '✦ 查看脉络总结进度（${widget.aiStepRatio}）'
                    : '✦ 查看脉络总结进度',
              ),
            ),
          if (widget.onStopAiSummary != null)
            const PopupMenuItem<String>(
              value: 'ai_stop',
              child: Text('■ 停止此帖 AI 总结'),
            ),
        ] else ...<PopupMenuEntry<String>>[
          if (widget.onBackgroundAiSummary != null)
            const PopupMenuItem<String>(
              value: 'ai_background',
              child: Text('✦ 后台生成脉络总结'),
            ),
          if (widget.onQuickAiSummary != null)
            const PopupMenuItem<String>(
              value: 'ai',
              child: Text('✦ 打开帖子并展开 AI 工作室'),
            ),
        ],
        if (widget.onToggleFavorite != null)
          PopupMenuItem<String>(
            value: 'toggle_favorite',
            child: Text(
              widget.isFavorited ? '取消收藏此主题（4D4Y）' : '收藏此主题（同步至 4D4Y）',
            ),
          ),
        if (widget.onEditThread != null)
          const PopupMenuItem<String>(
            value: 'edit_thread',
            child: Text('编辑主题'),
          ),
        if (widget.onMarkRead != null &&
            widget.readState != ThreadReadVisualState.caughtUp)
          const PopupMenuItem<String>(value: 'mark_read', child: Text('标记为已读')),
        if (widget.onFindSimilar != null)
          const PopupMenuItem<String>(value: 'similar', child: Text('找相似的主题')),
        const PopupMenuItem<String>(value: 'copy', child: Text('复制帖子链接')),
        const PopupMenuItem<String>(value: 'browser', child: Text('在浏览器中打开')),
      ],
    );
    switch (choice) {
      case 'gist':
        gist.run?.call();
      case 'open':
        widget.onOpenThread();
      case 'replies':
        widget.onOpenReplies();
      case 'toggle_favorite':
        widget.onToggleFavorite?.call();
      case 'edit_thread':
        widget.onEditThread?.call();
      case 'ai_background':
        widget.onBackgroundAiSummary?.call();
      case 'ai':
      case 'ai_progress':
        widget.onQuickAiSummary?.call();
      case 'ai_stop':
        widget.onStopAiSummary?.call();
      case 'mark_read':
        widget.onMarkRead?.call();
      case 'similar':
        widget.onFindSimilar?.call();
      case 'copy':
        widget.onCopyLink?.call();
      case 'browser':
        widget.onOpenInBrowser?.call();
    }
  }

  Future<void> _showMobileActionSheet(BuildContext context) async {
    final gist = _gistAction;
    final tokens = DejavuThemeTokens.of(context);
    await showModalBottomSheet<void>(
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SingleChildScrollView(
        child: EditorialSheetContainer(
          title: widget.thread.title,
          subtitle:
              '${widget.thread.authorName} · ${widget.thread.replyCount} 回复',
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ListTile(
                  leading: const Icon(FLucideIcons.bookOpen, size: 18),
                  title: const Text('打开帖子'),
                  onTap: () {
                    Navigator.pop(ctx);
                    widget.onOpenThread();
                  },
                ),
                ListTile(
                  leading: const Icon(FLucideIcons.arrowDownToLine, size: 18),
                  title: Text(_replyActionLabel),
                  onTap: () {
                    Navigator.pop(ctx);
                    widget.onOpenReplies();
                  },
                ),
                if (gist.run != null)
                  ListTile(
                    key: const Key('feed_sheet_gist'),
                    leading: Icon(gist.icon, size: 18, color: tokens.accentAi),
                    title: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(gist.label),
                        if (gist.hint case final hint?)
                          Text(
                            hint,
                            style: DejavuTypography.of(ctx).uiLabel.copyWith(
                              fontSize: 12,
                              color: tokens.inkSecondary,
                            ),
                          ),
                      ],
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      gist.run?.call();
                    },
                  ),
                if (widget.aiRunning) ...<Widget>[
                  if (widget.onQuickAiSummary != null)
                    ListTile(
                      key: const Key('feed_sheet_ai_progress'),
                      leading: Icon(
                        FLucideIcons.sparkles,
                        size: 18,
                        color: tokens.accentAi,
                      ),
                      title: Text(
                        widget.aiStepRatio.isNotEmpty
                            ? '查看脉络总结进度（${widget.aiStepRatio}）'
                            : '查看脉络总结进度',
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        widget.onQuickAiSummary?.call();
                      },
                    ),
                  if (widget.onStopAiSummary != null)
                    ListTile(
                      key: const Key('feed_sheet_ai_stop'),
                      leading: Icon(
                        FLucideIcons.square,
                        size: 18,
                        color: tokens.semanticDanger,
                      ),
                      title: const Text('停止此帖 AI 总结'),
                      onTap: () {
                        Navigator.pop(ctx);
                        widget.onStopAiSummary?.call();
                      },
                    ),
                ] else ...<Widget>[
                  if (widget.onBackgroundAiSummary != null)
                    ListTile(
                      key: const Key('feed_sheet_ai_background'),
                      leading: Icon(
                        FLucideIcons.sparkles,
                        size: 18,
                        color: tokens.accentAi,
                      ),
                      title: const Text('后台生成脉络总结'),
                      onTap: () {
                        Navigator.pop(ctx);
                        widget.onBackgroundAiSummary?.call();
                      },
                    ),
                  if (widget.onQuickAiSummary != null)
                    ListTile(
                      key: const Key('feed_sheet_ai_open_studio'),
                      leading: Icon(
                        FLucideIcons.panelRightOpen,
                        size: 18,
                        color: tokens.accentAi,
                      ),
                      title: const Text('打开帖子并展开 AI 工作室'),
                      onTap: () {
                        Navigator.pop(ctx);
                        widget.onQuickAiSummary?.call();
                      },
                    ),
                ],
                if (widget.onToggleFavorite != null)
                  ListTile(
                    leading: EditorialBookmarkGlyph(
                      saved: widget.isFavorited,
                      size: 18,
                      cutoutColor: tokens.bgSurface,
                    ),
                    title: Text(
                      widget.isFavorited ? '取消收藏此主题（4D4Y）' : '收藏此主题（同步至 4D4Y）',
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      widget.onToggleFavorite?.call();
                    },
                  ),
                if (widget.onEditThread != null)
                  ListTile(
                    key: const Key('feed_sheet_edit_thread'),
                    leading: Icon(
                      FLucideIcons.penLine,
                      size: 18,
                      color: tokens.accentPrimary,
                    ),
                    title: const Text('编辑主题'),
                    onTap: () {
                      Navigator.pop(ctx);
                      widget.onEditThread?.call();
                    },
                  ),
                if (widget.onMarkRead != null &&
                    widget.readState != ThreadReadVisualState.caughtUp)
                  ListTile(
                    leading: const Icon(FLucideIcons.checkCheck, size: 18),
                    title: const Text('标记为已读'),
                    onTap: () {
                      Navigator.pop(ctx);
                      widget.onMarkRead?.call();
                    },
                  ),
                if (widget.onFindSimilar != null)
                  ListTile(
                    key: const Key('feed_sheet_similar'),
                    leading: const Icon(FLucideIcons.textSearch, size: 18),
                    title: const Text('找相似的主题'),
                    onTap: () {
                      Navigator.pop(ctx);
                      widget.onFindSimilar?.call();
                    },
                  ),
                if (widget.onCopyLink != null)
                  ListTile(
                    leading: const Icon(FLucideIcons.copy, size: 18),
                    title: const Text('复制原帖链接'),
                    onTap: () {
                      Navigator.pop(ctx);
                      widget.onCopyLink?.call();
                    },
                  ),
                if (widget.onOpenInBrowser != null)
                  ListTile(
                    leading: const Icon(FLucideIcons.externalLink, size: 18),
                    title: const Text('在浏览器中打开'),
                    onTap: () {
                      Navigator.pop(ctx);
                      widget.onOpenInBrowser?.call();
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared track widths and insets keep loading placeholders aligned with posts.
class FeedRowGrid extends StatelessWidget {
  const FeedRowGrid({
    required this.leading,
    required this.body,
    required this.trailing,
    super.key,
  });

  final Widget leading;
  final Widget body;
  final Widget trailing;

  static double titleLineHeight(BuildContext context) {
    final title = DejavuTypography.of(context).feedTitle;
    return MediaQuery.textScalerOf(context).scale(title.fontSize!) *
        title.height!;
  }

  static double bylineHeight(BuildContext context) =>
      _metadataFontSize(context) * _metadataHeight;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final leftInset = defaultTargetPlatform == TargetPlatform.android
        ? 16.0
        : 14.0;
    final twoLineHeight =
        2 * titleLineHeight(context) + 6 + bylineHeight(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(leftInset, _rowTopInset, 13, 11),
      // At large text sizes a short headline would otherwise leave the fixed
      // avatar to determine row height, a full scaled line below a long post.
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: (twoLineHeight - 16).clamp(52, double.infinity),
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: _authorRailWidth, child: leading),
              const SizedBox(width: 10),
              Expanded(child: body),
              const SizedBox(width: 10),
              SizedBox(
                width: (50 * scaler.scale(10.5) / 10.5).clamp(50, 64),
                child: trailing,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FavoriteCornerRibbonPainter extends CustomPainter {
  const _FavoriteCornerRibbonPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(covariant _FavoriteCornerRibbonPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _ReadStateSpine extends StatelessWidget {
  const _ReadStateSpine({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    const height = 24.0;
    return Positioned(
      // An extra inset keeps the marker clear of curved Android screen edges.
      left: defaultTargetPlatform == TargetPlatform.android ? 8 : 4,
      top: _rowTopInset + (_avatarSize - height) / 2,
      width: 3,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.zero,
        ),
      ),
    );
  }
}

double _metadataFontSize(BuildContext context) {
  // Five JetBrains Mono glyphs (0.6em each) set the shared footer size cap.
  const maxFontSize = (_authorRailWidth - 5 * _dateLetterSpacing) / (5 * 0.6);
  return MediaQuery.textScalerOf(
    context,
  ).scale(_metadataSize).clamp(0, maxFontSize);
}

class _FeedMetadataText extends StatelessWidget {
  const _FeedMetadataText(
    this.text, {
    required this.style,
    this.semanticsLabel,
  });

  final String text;
  final TextStyle style;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final fontSize = _metadataFontSize(context);
    final line = DejavuTypography.of(
      context,
    ).metaMono.copyWith(fontSize: fontSize, height: _metadataHeight);
    return Text(
      text,
      textScaler: TextScaler.noScaling,
      strutStyle: StrutStyle.fromTextStyle(line, forceStrutHeight: true),
      style: style.copyWith(fontSize: fontSize, height: _metadataHeight),
      semanticsLabel: semanticsLabel,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _AuthorRail extends StatelessWidget {
  const _AuthorRail({
    required this.thread,
    required this.readState,
    required this.now,
    required this.imageProvider,
    this.velocity,
    this.uncachedRemoteMeta = false,
    this.uncachedSealGlyph = '藏',
    this.boardBadgeLabel,
  });

  final ThreadSummary thread;
  final ThreadReadVisualState readState;
  final DateTime now;
  final ImageProvider? imageProvider;
  final FeedVelocityMetric? velocity;
  final bool uncachedRemoteMeta;
  final String uncachedSealGlyph;
  final String? boardBadgeLabel;

  // Preserve luminance while reducing saturation to 65%.
  static const _caughtUpFilter = ColorFilter.matrix([
    0.72441, 0.25032, 0.02527, 0, 0, //
    0.07441, 0.90032, 0.02527, 0, 0, //
    0.07441, 0.25032, 0.67527, 0, 0, //
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final caughtUp = readState == ThreadReadVisualState.caughtUp;
    if (uncachedRemoteMeta) {
      final board = (boardBadgeLabel ?? '').trim();
      final abbr = board.isEmpty
          ? uncachedSealGlyph
          : board.runes.length <= 2
          ? board
          : String.fromCharCodes(board.runes.take(2));
      return Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          SizedBox(
            width: _avatarSize,
            height: _avatarSize,
            child: CustomPaint(
              painter: _DashedSealPainter(
                borderColor: tokens.borderStrong,
                fillColor: tokens.bgSubtle.withValues(alpha: 0.6),
              ),
              child: Center(
                child: Text(
                  abbr,
                  maxLines: 1,
                  style: DejavuTypography.of(context).metaMono.copyWith(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkMuted,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          _FeedMetadataText(
            '未缓存',
            semanticsLabel: '远端老收藏尚未缓存本地元数据',
            style: DejavuTypography.of(context).metaMono.copyWith(
              color: tokens.inkMuted,
              fontWeight: FontWeight.w400,
              letterSpacing: _dateLetterSpacing,
            ),
          ),
        ],
      );
    }
    final avatar = MonogramAvatar(
      name: thread.authorName,
      seed: thread.authorId,
      size: _avatarSize,
      imageProvider: imageProvider,
    );
    final hasValidCreatedDate = thread.createdDate.millisecondsSinceEpoch > 0;
    final createdText = hasValidCreatedDate
        ? formatCreatedDate(thread.createdDate, now: now)
        : '—';
    final metric = velocity;
    final String slotText;
    final String slotLabel;
    final Color slotColor;
    final FontWeight slotWeight;
    final double slotLetterSpacing;
    if (metric != null) {
      final isTopThree = metric.rank <= 3 && !caughtUp;
      slotText = metric.rankLabel;
      slotLabel = hasValidCreatedDate
          ? '第 ${metric.rank} 名 · 发帖日期：$createdText'
          : '第 ${metric.rank} 名';
      slotColor = isTopThree ? tokens.accentPrimary : tokens.inkMuted;
      slotWeight = caughtUp
          ? FontWeight.w400
          : isTopThree
          ? FontWeight.w700
          : FontWeight.w500;
      slotLetterSpacing = 0;
    } else {
      slotText = hasValidCreatedDate
          ? formatCompactCreatedDate(thread.createdDate, now: now)
          : '—';
      slotLabel = hasValidCreatedDate ? '发帖日期：$createdText' : '发帖日期未知';
      slotColor = tokens.inkMuted;
      slotWeight = FontWeight.w400;
      slotLetterSpacing = _dateLetterSpacing;
    }
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        if (caughtUp)
          Opacity(
            opacity: 0.62,
            child: ColorFiltered(colorFilter: _caughtUpFilter, child: avatar),
          )
        else
          avatar,
        const SizedBox(height: 4),
        Tooltip(
          excludeFromSemantics: true,
          triggerMode: TooltipTriggerMode.manual,
          message: slotLabel,
          child: _FeedMetadataText(
            slotText,
            semanticsLabel: slotLabel,
            style: DejavuTypography.of(context).metaMono.copyWith(
              color: slotColor,
              fontWeight: slotWeight,
              letterSpacing: slotLetterSpacing,
            ),
          ),
        ),
      ],
    );
  }
}

class _DashedSealPainter extends CustomPainter {
  const _DashedSealPainter({
    required this.borderColor,
    required this.fillColor,
  });

  final Color borderColor;
  final Color fillColor;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(DejavuThemeTokens.rSm),
    );
    canvas.drawRRect(rrect, Paint()..color = fillColor);
    final path = Path()..addRRect(rrect.deflate(0.6));
    final paint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 5.5) {
        final end = (d + 3.0).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(d, end), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedSealPainter oldDelegate) =>
      oldDelegate.borderColor != borderColor ||
      oldDelegate.fillColor != fillColor;
}

class _ThreadHeadline extends StatelessWidget {
  const _ThreadHeadline({
    required this.thread,
    required this.readState,
    required this.trade,
    this.boardBadgeLabel,
    this.highlightQuery,
  });
  final TradeSignal? trade;

  final ThreadSummary thread;
  final ThreadReadVisualState readState;
  final String? boardBadgeLabel;
  final String? highlightQuery;

  static final _cjkGlyph = RegExp(
    r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]',
    unicode: true,
  );

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    final sold = trade?.kind == TradeKind.sold;
    final muted = sold || readState == ThreadReadVisualState.caughtUp;
    final tags = [
      if (boardBadgeLabel != null && boardBadgeLabel!.trim().isNotEmpty)
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 88),
          child: _MicroTag(
            boardBadgeLabel!.trim(),
            bg: tokens.bgSubtle,
            fg: tokens.inkSecondary,
            border: tokens.borderSubtle,
            fontSize: 10.5,
          ),
        ),
      if (thread.isDigest)
        _MicroTag(
          '精',
          bg: tokens.accentPrimarySoft,
          fg: tokens.accentPrimary,
          border: tokens.accentPrimaryBorder,
          weight: FontWeight.w700,
        ),
      if (thread.isRated)
        Tooltip(
          triggerMode: TooltipTriggerMode.manual,
          excludeFromSemantics: true,
          message: '帖子被加分',
          child: Icon(
            FLucideIcons.thumbsUp,
            size: 14,
            color: tokens.accentPrimary,
            semanticLabel: '帖子被加分',
          ),
        ),
      if (sold) _MicroTag('已出', bg: tokens.bgSubtle, fg: tokens.inkMuted),
      if (thread.typeLabel case final label?)
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 80),
          child: _MicroTag(
            label,
            bg: tokens.bgSubtle,
            fg: tokens.inkSecondary,
            fontSize: 11,
          ),
        ),
      if (trade?.isFreeShipping == true)
        _MicroTag(
          '包邮',
          bg: tokens.semanticPositiveSoft,
          fg: tokens.semanticPositive,
        ),
    ];
    final forumColor = thread.titleStyle?.color;
    final titleSize = MediaQuery.textScalerOf(
      context,
    ).scale(type.feedTitle.fontSize!);
    final cjk = _cjkGlyph.firstMatch(thread.title);
    // Text selections include the single placeholder for the tag group.
    final prefixLength = tags.isEmpty ? 0 : 1;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _AlignedHeadline(
            fontSize: titleSize,
            cjkGlyph: cjk == null
                ? null
                : TextSelection(
                    baseOffset: prefixLength + cjk.start,
                    extentOffset: prefixLength + cjk.end,
                  ),
            child: _washed(
              color: forumColor == null
                  ? null
                  : ForumTitleWash.resolve(forumColor, tokens, muted: muted),
              fontSize: titleSize,
              textStart: prefixLength,
              text: Text.rich(
                TextSpan(
                  children: [
                    if (tags.isNotEmpty)
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        // WidgetSpan scales the whole prefix. Fit it on one line so
                        // a fully tagged trade post still has room for its title.
                        child: MediaQuery.withNoTextScaling(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (final tag in tags)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 3),
                                    child: tag,
                                  ),
                                // Keep the wash clear of the last tag.
                                if (forumColor != null)
                                  const SizedBox(width: 3),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ..._buildTitleSpans(
                      title: thread.title,
                      query: highlightQuery,
                      sold: sold,
                      tokens: tokens,
                    ),
                  ],
                ),
                style: type.feedTitle.copyWith(
                  fontWeight: muted
                      ? FontWeight.w400
                      : readState == ThreadReadVisualState.hasNewReplies
                      ? FontWeight.w500
                      : FontWeight.w600,
                  color: muted ? tokens.inkSecondary : tokens.inkPrimary,
                ),
                textHeightBehavior: const TextHeightBehavior(
                  applyHeightToFirstAscent: false,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
        if (trade?.priceText case final price?) ...[
          SizedBox(width: forumColor == null ? 4 : 7),
          Container(
            constraints: const BoxConstraints(maxWidth: 82),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
            decoration: BoxDecoration(
              color: sold ? tokens.bgSubtle : tokens.semanticPositiveSoft,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
              border: Border.all(
                color: sold
                    ? tokens.borderSubtle
                    : tokens.semanticPositiveBorder,
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                price,
                maxLines: 1,
                softWrap: false,
                style: type.metaMono.copyWith(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: sold ? tokens.inkMuted : tokens.semanticPositive,
                  decoration: sold ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  static Widget _washed({
    required Color? color,
    required double fontSize,
    required int textStart,
    required Text text,
  }) => color == null
      ? text
      : ForumTitleWash(
          color: color,
          fontSize: fontSize,
          textStart: textStart,
          child: text,
        );

  static List<InlineSpan> _buildTitleSpans({
    required String title,
    required String? query,
    required bool sold,
    required DejavuThemeTokens tokens,
  }) {
    final soldStyle = sold
        ? const TextStyle(decoration: TextDecoration.lineThrough)
        : null;
    final terms = (query ?? '')
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (terms.isEmpty || title.isEmpty) {
      return <InlineSpan>[TextSpan(text: title, style: soldStyle)];
    }
    final lower = title.toLowerCase();
    final spans = <InlineSpan>[];
    final hlStyle = TextStyle(
      color: tokens.accentPrimary,
      backgroundColor: tokens.accentPrimarySoft,
      fontWeight: FontWeight.w700,
      decoration: sold ? TextDecoration.lineThrough : null,
    );
    var cursor = 0;
    while (cursor < title.length) {
      var bestIdx = -1;
      var bestLen = 0;
      for (final term in terms) {
        final idx = lower.indexOf(term, cursor);
        if (idx != -1 &&
            (bestIdx == -1 ||
                idx < bestIdx ||
                (idx == bestIdx && term.length > bestLen))) {
          bestIdx = idx;
          bestLen = term.length;
        }
      }
      if (bestIdx == -1 || bestLen == 0) {
        spans.add(TextSpan(text: title.substring(cursor), style: soldStyle));
        break;
      }
      if (bestIdx > cursor) {
        spans.add(
          TextSpan(text: title.substring(cursor, bestIdx), style: soldStyle),
        );
      }
      spans.add(
        TextSpan(
          text: title.substring(bestIdx, bestIdx + bestLen),
          style: hlStyle,
        ),
      );
      cursor = bestIdx + bestLen;
    }
    return spans;
  }
}

class _AlignedHeadline extends SingleChildRenderObjectWidget {
  const _AlignedHeadline({
    required this.fontSize,
    required this.cjkGlyph,
    required super.child,
  });

  final double fontSize;
  final TextSelection? cjkGlyph;

  @override
  _RenderAlignedHeadline createRenderObject(BuildContext context) =>
      _RenderAlignedHeadline((fontSize, cjkGlyph));

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderAlignedHeadline renderObject,
  ) => renderObject.headline = (fontSize, cjkGlyph);
}

class _RenderAlignedHeadline extends RenderTransform {
  _RenderAlignedHeadline(this._headline) : super(transform: Matrix4.identity());

  (double, TextSelection?) _headline;

  set headline((double, TextSelection?) value) {
    if (_headline == value) return;
    _headline = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    super.performLayout();
    final content = child;
    final paragraph = content is RenderForumTitleWash ? content.child : content;
    if (content == null || paragraph is! RenderParagraph) return;
    final baseline = content.getDistanceToBaseline(TextBaseline.alphabetic)!;
    final (fontSize, cjkGlyph) = _headline;
    final firstLineHasCjk =
        cjkGlyph != null &&
        paragraph
            .getBoxesForSelection(cjkGlyph)
            .any((box) => box.top < baseline && box.bottom > baseline);
    // Inter capitals and common CJK glyphs have different visible heights.
    // Subtract the shaped first-line baseline so fallback font ascents cannot
    // move the visible headline away from the avatar and reply badge.
    final inkHeight = fontSize * (firstLineHasCjk ? 0.85 : 0.74);
    transform = Matrix4.translationValues(0, inkHeight - baseline, 0);
  }
}

class _Byline extends StatelessWidget {
  const _Byline({
    required this.thread,
    required this.readState,
    required this.rowSurfaceColor,
    this.velocity,
    this.refresh,
    this.onInspectVelocity,
    this.uncachedRemoteMeta = false,
    this.uncachedMetaLabel = '远端未缓存',
    this.noteCount = 0,
    this.hasDraft = false,
    this.onTapDraft,
    this.onTapNoteCount,
  });

  final Widget? refresh;
  final ThreadSummary thread;
  final ThreadReadVisualState readState;
  final Color rowSurfaceColor;
  final FeedVelocityMetric? velocity;
  final VoidCallback? onInspectVelocity;
  final bool uncachedRemoteMeta;
  final String uncachedMetaLabel;
  final int noteCount;
  final bool hasDraft;
  final VoidCallback? onTapDraft;
  final VoidCallback? onTapNoteCount;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final caughtUp = readState == ThreadReadVisualState.caughtUp;
    final style = DejavuTypography.of(context).uiLabel.copyWith(
      fontWeight: caughtUp ? FontWeight.w400 : FontWeight.w500,
      color: caughtUp ? tokens.inkMuted : tokens.inkSecondary,
    );

    final metric = velocity;
    if (metric != null) {
      final telemetry = _VelocityTelemetryTrigger(
        threadId: thread.id,
        metric: metric,
        caughtUp: caughtUp,
        rowSurfaceColor: rowSurfaceColor,
        onTap: onInspectVelocity,
      );
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          Expanded(child: _FeedMetadataText(thread.authorName, style: style)),
          const SizedBox(width: 8),
          if (refresh == null)
            telemetry
          else ...[
            Flexible(
              flex: 3,
              fit: FlexFit.tight,
              child: FittedBox(
                alignment: Alignment.centerRight,
                fit: BoxFit.scaleDown,
                child: telemetry,
              ),
            ),
            refresh!,
          ],
        ],
      );
    }

    final authorDisplay = uncachedRemoteMeta || thread.authorName.isEmpty
        ? uncachedMetaLabel
        : thread.authorName;
    final selfReply =
        !uncachedRemoteMeta &&
        thread.authorName.isNotEmpty &&
        thread.lastPosterName == thread.authorName;
    final lastPoster = _FeedMetadataText(
      selfReply ? '楼主' : thread.lastPosterName,
      style: style,
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Flexible(
          flex: 46,
          child: _FeedMetadataText(
            authorDisplay,
            style: uncachedRemoteMeta
                ? style.copyWith(color: tokens.inkMuted)
                : style,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 54,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (hasDraft) ...<Widget>[
                GestureDetector(
                  key: ValueKey<String>('feed_draft_badge_${thread.id}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: onTapDraft,
                  child: Semantics(
                    button: onTapDraft != null,
                    label: '继续编辑本帖草稿',
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4.5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.accentPrimarySoft,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rXs,
                        ),
                        border: Border.all(color: tokens.accentPrimaryBorder),
                      ),
                      child: Text(
                        '草稿',
                        maxLines: 1,
                        textScaler: TextScaler.noScaling,
                        style: DejavuTypography.of(context).metaMono.copyWith(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.accentPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
              ],
              if (noteCount > 0) ...<Widget>[
                Flexible(
                  child: GestureDetector(
                    key: ValueKey<String>('favorite_note_badge_${thread.id}'),
                    behavior: HitTestBehavior.opaque,
                    onTap: onTapNoteCount,
                    child: Semantics(
                      label: '$noteCount 条本机楼层笔记',
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4.5,
                          vertical: 1,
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
                              size: 9.5,
                              color: tokens.accentPrimary,
                            ),
                            const SizedBox(width: 2.5),
                            Flexible(
                              child: Text(
                                '$noteCount',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textScaler: TextScaler.noScaling,
                                style: DejavuTypography.of(context).metaMono
                                    .copyWith(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: tokens.accentPrimary,
                                    ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
              ],
              if (thread.replyCount <= 0)
                Flexible(
                  child: _FeedMetadataText(
                    '暂无回复',
                    style: style.copyWith(
                      color: tokens.inkMuted.withValues(alpha: 0.72),
                    ),
                  ),
                )
              else ...[
                Icon(
                  FLucideIcons.cornerDownLeft,
                  size: 10.5,
                  color: tokens.inkMuted,
                ),
                const SizedBox(width: 3),
                Flexible(
                  child: selfReply
                      ? DecoratedBox(
                          decoration: BoxDecoration(
                            color: tokens.bgSubtle,
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rXs,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: lastPoster,
                          ),
                        )
                      : lastPoster,
                ),
              ],
            ],
          ),
        ),
        ?refresh,
      ],
    );
  }
}

class _VelocityTelemetryTrigger extends StatefulWidget {
  const _VelocityTelemetryTrigger({
    required this.threadId,
    required this.metric,
    required this.caughtUp,
    required this.rowSurfaceColor,
    this.onTap,
  });

  final String threadId;
  final FeedVelocityMetric metric;
  final bool caughtUp;
  final Color rowSurfaceColor;
  final VoidCallback? onTap;

  @override
  State<_VelocityTelemetryTrigger> createState() =>
      _VelocityTelemetryTriggerState();
}

class _VelocityTelemetryTriggerState extends State<_VelocityTelemetryTrigger> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final metric = widget.metric;
    final caughtUp = widget.caughtUp;
    final rateColor = caughtUp
        ? tokens.inkMuted
        : metric.isSurging
        ? tokens.accentPrimary
        : tokens.inkSecondary;
    final sparkColor = caughtUp
        ? tokens.inkMuted.withValues(alpha: 0.6)
        : rateColor;
    final rateWeight = caughtUp
        ? FontWeight.w400
        : metric.isSurging
        ? FontWeight.w700
        : FontWeight.w600;
    final tooltipMessage = metric.measured
        ? '实测增速 ${metric.rateLabel}（${metric.deltaSummaryLabel}）· 点击查看采样明细'
        : '存活均值估算 ${metric.rateLabel} · 点击查看采样说明';
    final hollowCenter = _hovered ? tokens.bgSubtle : widget.rowSurfaceColor;

    final content = AnimatedContainer(
      duration: DejavuMotion.micro(context),
      curve: DejavuMotion.microCurve,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: _hovered ? tokens.bgSubtle : Colors.transparent,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          FeedVelocitySparkline(
            measured: metric.measured,
            points: metric.sparkPoints,
            color: sparkColor,
            hollowCenterColor: hollowCenter,
            width: 34,
            height: 12,
          ),
          const SizedBox(width: 5),
          _FeedMetadataText(
            metric.rateLabel,
            style: DejavuTypography.of(
              context,
            ).metaMono.copyWith(color: rateColor, fontWeight: rateWeight),
          ),
        ],
      ),
    );

    return Semantics(
      key: ValueKey('feed_velocity_inspect_${widget.threadId}'),
      container: true,
      button: widget.onTap != null,
      label: tooltipMessage,
      onTap: widget.onTap,
      child: Tooltip(
        excludeFromSemantics: true,
        triggerMode: TooltipTriggerMode.manual,
        message: tooltipMessage,
        waitDuration: const Duration(milliseconds: 450),
        child: MouseRegion(
          cursor: widget.onTap != null
              ? SystemMouseCursors.click
              : MouseCursor.defer,
          onEnter: (_) {
            if (!_hovered) setState(() => _hovered = true);
          },
          onExit: (_) {
            if (_hovered) setState(() => _hovered = false);
          },
          child: GestureDetector(
            excludeFromSemantics: true,
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: content,
          ),
        ),
      ),
    );
  }
}

class _ActivityRail extends StatelessWidget {
  const _ActivityRail({
    required this.thread,
    required this.readState,
    required this.hasAiSummary,
    required this.now,
    required this.stale,
    required this.gistGenerating,
    this.gistStage,
    this.onBadgeTap,
    this.aiRunning = false,
    this.aiUnreadCompleted = false,
    this.aiStepRatio = '',
  });

  final ThreadSummary thread;
  final ThreadReadVisualState readState;
  final bool hasAiSummary;
  final DateTime now;
  final bool stale, gistGenerating;
  final String? gistStage;
  final VoidCallback? onBadgeTap;
  final bool aiRunning;
  final bool aiUnreadCompleted;
  final String aiStepRatio;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final hasNewReplies = readState == ThreadReadVisualState.hasNewReplies;
    final hasValidTime = thread.lastPostAt.millisecondsSinceEpoch > 0;
    final time = hasValidTime
        ? formatLastPostTime(thread.lastPostAt, now: now)
        : '—';
    final timeLabel = hasValidTime ? '末回时间：$time' : '末回时间未知';
    final showAiSlot =
        aiRunning || aiUnreadCompleted || hasAiSummary || gistGenerating;

    Widget buildAiBadge() {
      if (aiRunning) {
        return Tooltip(
          triggerMode: TooltipTriggerMode.manual,
          message: aiStepRatio.isNotEmpty ? 'AI 总结中（$aiStepRatio）' : 'AI 总结运行中',
          child: Container(
            key: Key('feed_row_ai_running_${thread.id}'),
            height: 14,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tokens.accentAiSoft,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
              border: Border.all(color: tokens.accentAiBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(FLucideIcons.sparkles, size: 8.5, color: tokens.accentAi),
                if (aiStepRatio.isNotEmpty) ...<Widget>[
                  const SizedBox(width: 2),
                  Text(
                    aiStepRatio,
                    textScaler: TextScaler.noScaling,
                    style: type.metaMono.copyWith(
                      fontSize: 8.5,
                      height: 1,
                      fontWeight: FontWeight.w700,
                      color: tokens.accentAi,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      }
      if (aiUnreadCompleted) {
        return Tooltip(
          triggerMode: TooltipTriggerMode.manual,
          message: 'AI 摘要已就绪（未查看）',
          child: Container(
            key: Key('feed_row_ai_ready_${thread.id}'),
            height: 14,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tokens.semanticPositiveSoft,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
              border: Border.all(color: tokens.semanticPositiveBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  FLucideIcons.check,
                  size: 8.5,
                  color: tokens.semanticPositive,
                ),
                const SizedBox(width: 1.5),
                Text(
                  '摘要',
                  textScaler: TextScaler.noScaling,
                  style: type.metaMono.copyWith(
                    fontSize: 8.5,
                    height: 1,
                    fontWeight: FontWeight.w700,
                    color: tokens.semanticPositive,
                  ),
                ),
              ],
            ),
          ),
        );
      }
      Widget badge = Container(
        width: 16,
        height: 12,
        alignment: Alignment.center,
        decoration: stale
            ? null
            : BoxDecoration(
                color: tokens.accentAiSoft,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
              ),
        child: Icon(
          FLucideIcons.sparkles,
          size: 10.5,
          color: stale ? tokens.inkMuted : tokens.accentAi,
        ),
      );
      if (stale) {
        badge = CustomPaint(
          painter: _DashedSealPainter(
            borderColor: tokens.accentAiBorder,
            fillColor: tokens.bgCanvas.withValues(alpha: 0),
          ),
          child: badge,
        );
      }
      if (gistGenerating && !MediaQuery.disableAnimationsOf(context)) {
        badge = _GistPulse(badge);
      }
      return Tooltip(
        triggerMode: TooltipTriggerMode.manual,
        message: gistGenerating
            ? (gistStage ?? '生成速览中')
            : stale
            ? '速览有新进展'
            : 'AI 已解析',
        child: GestureDetector(
          key: Key('feed_gist_badge_${thread.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: onBadgeTap,
          child: badge,
        ),
      );
    }

    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        // The badge and indicators share the top and bottom edges of the avatar.
        SizedBox(
          height: _avatarSize,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              FeedReplyBadge(count: thread.replyCount, readState: readState),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (thread.hasImage)
                      Tooltip(
                        triggerMode: TooltipTriggerMode.manual,
                        message: '包含附图',
                        child: Icon(
                          FLucideIcons.image,
                          size: 12,
                          color: tokens.inkMuted,
                        ),
                      ),
                    if (thread.hasAttachment) ...[
                      if (thread.hasImage) const SizedBox(width: 3),
                      Tooltip(
                        message: '包含附件',
                        triggerMode: TooltipTriggerMode.manual,
                        child: Icon(
                          FLucideIcons.paperclip,
                          size: 12,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ],
                    if ((thread.hasImage || thread.hasAttachment) && showAiSlot)
                      const SizedBox(width: 3),
                    if (showAiSlot) buildAiBadge(),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        _FeedMetadataText(
          time,
          semanticsLabel: timeLabel,
          style: DejavuTypography.of(context).metaMono.copyWith(
            color: hasNewReplies ? tokens.inkSecondary : tokens.inkMuted,
            fontWeight: hasNewReplies ? FontWeight.w500 : FontWeight.w400,
          ),
        ),
      ],
    );
  }
}

class FeedReplyBadge extends StatelessWidget {
  const FeedReplyBadge({
    required this.count,
    required this.readState,
    super.key,
  });

  final int count;
  final ThreadReadVisualState readState;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final caughtUp = readState == ThreadReadVisualState.caughtUp;
    final (background, foreground, border, weight) = switch (count) {
      _ when caughtUp => (
        // Keep muted text legible even over the selected row's darker paper.
        Color.alphaBlend(
          tokens.bgSubtle.withValues(alpha: 0.65),
          tokens.bgSurface,
        ),
        tokens.inkMuted,
        null,
        FontWeight.w400,
      ),
      0 => (
        Colors.transparent,
        tokens.inkMuted,
        tokens.borderSubtle,
        FontWeight.w400,
      ),
      >= 100 => (
        tokens.accentPrimarySoft,
        tokens.accentPrimary,
        tokens.accentPrimaryBorder,
        FontWeight.w700,
      ),
      _ => (
        tokens.bgSubtle,
        tokens.inkPrimary,
        tokens.borderSubtle,
        FontWeight.w600,
      ),
    };
    return Container(
      constraints: const BoxConstraints(minWidth: 34),
      height: _replyBadgeHeight,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(
        color: background,
        border: border == null ? null : Border.all(color: border),
        borderRadius: BorderRadius.circular(5),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          '$count',
          maxLines: 1,
          softWrap: false,
          style: DejavuTypography.of(context).metaMono.copyWith(
            fontSize: 11.5,
            height: 1,
            color: foreground,
            fontWeight: weight,
          ),
        ),
      ),
    );
  }
}

class _MicroTag extends StatelessWidget {
  const _MicroTag(
    this.text, {
    required this.bg,
    required this.fg,
    this.border,
    this.fontSize = 10,
    this.weight = FontWeight.w600,
  });

  final String text;
  final Color bg;
  final Color fg;
  final Color? border;
  final double fontSize;
  final FontWeight weight;

  @override
  Widget build(BuildContext context) {
    final type = DejavuTypography.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: bg,
        border: border == null ? null : Border.all(color: border!),
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: type.uiLabel.copyWith(
          fontSize: fontSize,
          fontWeight: weight,
          color: fg,
          height: 1.2,
        ),
      ),
    );
  }
}

/// Formats date-only thread creation date (never fabricates `00:00` for today).
String formatCreatedDate(DateTime createdUtc, {DateTime? now}) {
  final ref = (now ?? DateTime.now()).toLocal();
  final d = createdUtc.toUtc();
  final mm = d.month.toString().padLeft(2, '0');
  final dd = d.day.toString().padLeft(2, '0');
  if (d.year == ref.year) return '$mm-$dd';
  return '${d.year}-$mm-$dd';
}

/// Five-character feed date. Discuz stores the creation day as a UTC date.
String formatCompactCreatedDate(DateTime createdUtc, {DateTime? now}) {
  final date = createdUtc.toUtc();
  final reference = (now ?? DateTime.now()).toLocal();
  final month = date.month.toString().padLeft(2, '0');
  if (date.year == reference.year) {
    final day = date.day.toString().padLeft(2, '0');
    return '$month-$day';
  }
  final year = (date.year % 100).toString().padLeft(2, '0');
  return '$year/$month';
}

/// Formats the local last-post instant as HH:mm today and MM-dd otherwise.
String formatLastPostTime(DateTime lastPostUtc, {DateTime? now}) {
  final ref = (now ?? DateTime.now()).toLocal();
  final local = lastPostUtc.toLocal();
  if (local.year == ref.year &&
      local.month == ref.month &&
      local.day == ref.day) {
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }
  final mo = local.month.toString().padLeft(2, '0');
  final dy = local.day.toString().padLeft(2, '0');
  return '$mo-$dy';
}

typedef FeedDateBucket = ({
  DateTime day,
  String label,
  String? dateLabel,
  String eyebrow,
});

/// Returns the date headers by row index in a latest-mode feed.
Map<int, FeedDateBucket> bucketFeedDates(
  List<ThreadSummary> threads, {
  DateTime? now,
}) {
  final localNow = (now ?? DateTime.now()).toLocal();
  final today = DateTime(localNow.year, localNow.month, localNow.day);
  final yesterday = DateTime(today.year, today.month, today.day - 1);
  const weekdays = ['一', '二', '三', '四', '五', '六', '日'];
  const shortWeekdays = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
  final buckets = <int, FeedDateBucket>{};
  var lastBucketDay = today;
  for (var index = 0; index < threads.length; index++) {
    final local = threads[index].lastPostAt.toLocal();
    final day = DateTime(local.year, local.month, local.day);
    if (!day.isBefore(lastBucketDay)) continue;
    lastBucketDay = day;
    if (day == yesterday) {
      final month = day.month.toString().padLeft(2, '0');
      final date = day.day.toString().padLeft(2, '0');
      buckets[index] = (
        day: day,
        label: '昨天',
        dateLabel: '$month-$date',
        eyebrow: 'YESTERDAY',
      );
    } else {
      final sameYear = day.year == today.year;
      final yearPrefix = sameYear ? '' : '${day.year}年';
      final weekday = day.weekday - DateTime.monday;
      buckets[index] = (
        day: day,
        label: '$yearPrefix${day.month}月${day.day}日 · 周${weekdays[weekday]}',
        dateLabel: null,
        eyebrow: sameYear ? shortWeekdays[weekday] : '${day.year}',
      );
    }
  }
  return buckets;
}
