import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/avatar_cache.dart';

enum ThreadReadVisualState { neverRead, hasNewReplies, caughtUp }

ThreadReadVisualState deriveReadVisualState(
  ThreadSummary thread,
  ReadProgress? progress,
) {
  if (progress == null) return ThreadReadVisualState.neverRead;
  if (thread.lastPostAt.toUtc().isAfter(progress.lastOpenedAt.toUtc())) {
    return ThreadReadVisualState.hasNewReplies;
  }
  return ThreadReadVisualState.caughtUp;
}

/// Editorial feed row with 3-state read dot, squircle UCenter avatar,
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
    required this.onOpenLastPage,
    required this.onPrefetchIntent,
    super.key,
    this.highlighted = false,
    this.enableSwipeActions = false,
    this.onMarkRead,
    this.onQuickAiSummary,
    this.onOpenInBrowser,
    this.onCopyLink,
  });

  final ThreadSummary thread;
  final ThreadReadVisualState readState;
  final bool selected;
  final bool highlighted;
  final bool hasAiSummary;
  final AvatarDiskCache avatarCache;
  final Uri? avatarUri;
  final VoidCallback onOpenThread;
  final VoidCallback onOpenLastPage;
  final VoidCallback onPrefetchIntent;
  final bool enableSwipeActions;
  final VoidCallback? onMarkRead;
  final VoidCallback? onQuickAiSummary;
  final VoidCallback? onOpenInBrowser;
  final VoidCallback? onCopyLink;

  @override
  State<EditorialFeedRow> createState() => _EditorialFeedRowState();
}

class _EditorialFeedRowState extends State<EditorialFeedRow> {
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
    final type = DejavuTypography.of(context);
    final t = widget.thread;
    final isSold = t.tradeSignal?.kind == TradeKind.sold;
    final isDesktop = DejavuMotion.isDesktopPlatform();

    final titleStyle = type.feedTitle.copyWith(
      fontWeight: widget.readState == ThreadReadVisualState.neverRead
          ? FontWeight.w600
          : FontWeight.w400,
      color: (widget.readState == ThreadReadVisualState.caughtUp || isSold)
          ? tokens.inkSecondary
          : tokens.inkPrimary,
      decoration: isSold ? TextDecoration.lineThrough : null,
    );

    final avatarProvider = widget.avatarUri == null
        ? null
        : AvatarImageProvider(
            cache: widget.avatarCache,
            userId: t.authorId,
            uri: widget.avatarUri!,
          );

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
          left: BorderSide(
            color: widget.selected
                ? tokens.accentEditorial
                : widget.highlighted
                ? tokens.borderStrong
                : Colors.transparent,
            width: 2.5,
          ),
          bottom: BorderSide(color: tokens.borderHairline, width: 1),
        ),
      ),
      child: InkWell(
        onTap: widget.onOpenThread,
        onLongPress: !isDesktop ? () => _showMobileActionSheet(context) : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 13, 14, 13),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              // Squircle Avatar + 3-state read dot overlay
              Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  MonogramAvatar(
                    name: t.authorName,
                    seed: t.authorId,
                    size: 40,
                    imageProvider: avatarProvider,
                  ),
                  if (widget.readState != ThreadReadVisualState.caughtUp)
                    Positioned(
                      top: -2,
                      right: -2,
                      child: Semantics(
                        label:
                            widget.readState == ThreadReadVisualState.neverRead
                            ? '未读帖子 ${t.title}'
                            : '有新回复 ${t.title}',
                        child: Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color:
                                widget.readState ==
                                    ThreadReadVisualState.neverRead
                                ? tokens.accentEditorial
                                : tokens.bgSurface,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color:
                                  widget.readState ==
                                      ThreadReadVisualState.neverRead
                                  ? tokens.bgSurface
                                  : tokens.accentEditorial,
                              width: 1.6,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    // Title + right-aligned Buy & Sell Market Price Pill
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            t.title,
                            style: titleStyle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (t.tradeSignal?.priceText != null) ...<Widget>[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: isSold
                                  ? tokens.bgSubtle
                                  : tokens.semanticTrade.withValues(
                                      alpha: 0.13,
                                    ),
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rXs,
                              ),
                              border: Border.all(
                                color: isSold
                                    ? tokens.borderHairline
                                    : tokens.semanticTrade.withValues(
                                        alpha: 0.28,
                                      ),
                              ),
                            ),
                            child: Text(
                              t.tradeSignal!.priceText!,
                              style: type.metaMono.copyWith(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: isSold
                                    ? tokens.inkTertiary
                                    : tokens.semanticTrade,
                                decoration: isSold
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (t.typeLabel != null ||
                        t.tradeSignal?.kind == TradeKind.sold ||
                        t.tradeSignal?.isFreeShipping == true ||
                        t.isDigest ||
                        widget.hasAiSummary) ...<Widget>[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          if (t.typeLabel != null)
                            _MicroTag(
                              t.typeLabel!,
                              bg: tokens.bgSubtle,
                              fg: tokens.inkSecondary,
                            ),
                          if (t.tradeSignal?.kind == TradeKind.sold)
                            _MicroTag(
                              '已出',
                              bg: tokens.bgSubtle,
                              fg: tokens.inkTertiary,
                            ),
                          if (t.tradeSignal?.isFreeShipping == true)
                            _MicroTag(
                              '包邮',
                              bg: tokens.semanticTrade.withValues(alpha: 0.09),
                              fg: tokens.semanticTrade,
                            ),
                          if (t.isDigest)
                            _MicroTag(
                              '精华',
                              bg: tokens.accentEditorialSoft,
                              fg: tokens.accentEditorial,
                            ),
                          if (t.hasImage)
                            Icon(
                              FLucideIcons.image,
                              size: 12.5,
                              color: tokens.inkTertiary,
                            ),
                          if (widget.hasAiSummary)
                            _MicroTag(
                              '✦ AI 已析',
                              bg: tokens.accentAiSoft,
                              fg: tokens.accentAi,
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 7),
                    // Two-column overflow-safe single-line metadata row
                    Row(
                      children: <Widget>[
                        Expanded(
                          flex: 5,
                          child: Row(
                            children: <Widget>[
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 70),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    formatCreatedDate(t.createdDate),
                                    style: type.metaMono,
                                    maxLines: 1,
                                    softWrap: false,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  t.authorName,
                                  style: type.metaMono.copyWith(
                                    color: tokens.inkSecondary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        // Right-side dual anchor: optional inline photo glyph + reply count + lastPostAt -> LastPage()
                        Expanded(
                          flex: 6,
                          child: Tooltip(
                            message: '直达最新回复页',
                            waitDuration: const Duration(milliseconds: 500),
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: widget.onOpenLastPage,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 32,
                                  minWidth: 44,
                                ),
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: <Widget>[
                                      if (t.hasImage &&
                                          t.typeLabel == null &&
                                          t.tradeSignal?.kind !=
                                              TradeKind.sold &&
                                          t.tradeSignal?.isFreeShipping !=
                                              true &&
                                          !t.isDigest &&
                                          !widget.hasAiSummary) ...<Widget>[
                                        Icon(
                                          FLucideIcons.image,
                                          size: 11.5,
                                          color: tokens.inkTertiary,
                                        ),
                                        const SizedBox(width: 5),
                                      ],
                                      Text(
                                        '${t.replyCount}·',
                                        style: type.metaMono.copyWith(
                                          color: tokens.inkSecondary,
                                          fontWeight: FontWeight.w500,
                                        ),
                                        maxLines: 1,
                                        softWrap: false,
                                      ),
                                      Flexible(
                                        child: Text(
                                          t.lastPosterName,
                                          style: type.metaMono,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 64,
                                        ),
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerRight,
                                          child: Text(
                                            formatLastPostTime(t.lastPostAt),
                                            style: type.metaMono,
                                            maxLines: 1,
                                            softWrap: false,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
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
          onSecondaryTapDown: (details) =>
              _showContextMenu(context, details.globalPosition),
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
      final endAction = isUnread && widget.onMarkRead != null
          ? SwipeActionConfig(
              icon: FLucideIcons.checkCheck,
              label: '标为已读',
              accentColor: tokens.semanticTrade,
              onTriggered: widget.onMarkRead!,
            )
          : widget.onQuickAiSummary != null
          ? SwipeActionConfig(
              icon: FLucideIcons.sparkles,
              label: 'AI 速览',
              accentColor: tokens.accentAi,
              onTriggered: widget.onQuickAiSummary!,
            )
          : null;

      rowContent = SwipeActionTile(
        startAction: SwipeActionConfig(
          icon: FLucideIcons.arrowDownToLine,
          label: '最新回复',
          accentColor: tokens.accentEditorial,
          onTriggered: widget.onOpenLastPage,
        ),
        endAction: endAction,
        child: rowContent,
      );
    }

    return rowContent;
  }

  Future<void> _showContextMenu(BuildContext context, Offset globalPos) async {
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
        const PopupMenuItem<String>(value: 'last', child: Text('直达最新回复页')),
        if (widget.onQuickAiSummary != null)
          const PopupMenuItem<String>(
            value: 'ai',
            child: Text('✦ 生成 / 查看 AI 总结'),
          ),
        if (widget.onMarkRead != null &&
            widget.readState != ThreadReadVisualState.caughtUp)
          const PopupMenuItem<String>(value: 'mark_read', child: Text('标记为已读')),
        const PopupMenuItem<String>(value: 'copy', child: Text('复制帖子链接')),
        const PopupMenuItem<String>(value: 'browser', child: Text('在浏览器中打开')),
      ],
    );
    switch (choice) {
      case 'open':
        widget.onOpenThread();
      case 'last':
        widget.onOpenLastPage();
      case 'ai':
        widget.onQuickAiSummary?.call();
      case 'mark_read':
        widget.onMarkRead?.call();
      case 'copy':
        widget.onCopyLink?.call();
      case 'browser':
        widget.onOpenInBrowser?.call();
    }
  }

  Future<void> _showMobileActionSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      useRootNavigator: true,
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => EditorialSheetContainer(
        title: widget.thread.title,
        subtitle:
            '${widget.thread.authorName} · ${widget.thread.replyCount} 回复',
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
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
              title: const Text('直达最新回复页'),
              onTap: () {
                Navigator.pop(ctx);
                widget.onOpenLastPage();
              },
            ),
            if (widget.onQuickAiSummary != null)
              ListTile(
                leading: Icon(
                  FLucideIcons.sparkles,
                  size: 18,
                  color: DejavuThemeTokens.of(context).accentAi,
                ),
                title: const Text('生成 / 查看 AI 总结'),
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onQuickAiSummary?.call();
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
    );
  }
}

class _MicroTag extends StatelessWidget {
  const _MicroTag(this.text, {required this.bg, required this.fg});

  final String text;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    final type = DejavuTypography.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
      ),
      child: Text(
        text,
        style: type.uiLabel.copyWith(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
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

/// Formats last-post instant in local timezone: today `HH:mm`, this year `MM-dd`, older `yyyy-MM-dd`.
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
  if (local.year == ref.year) return '$mo-$dy';
  return '${local.year}-$mo-$dy';
}
