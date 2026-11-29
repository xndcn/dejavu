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
    this.showBottomBorder = true,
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
  final bool showBottomBorder;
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
    final isDesktop = DejavuMotion.isDesktopPlatform();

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
        ),
      ),
      child: InkWell(
        onTap: widget.onOpenThread,
        onLongPress: !isDesktop ? () => _showMobileActionSheet(context) : null,
        child: FeedRowGrid(
          leading: _AuthorRail(
            thread: widget.thread,
            imageProvider: widget.avatarUri == null
                ? null
                : AvatarImageProvider(
                    cache: widget.avatarCache,
                    userId: widget.thread.authorId,
                    uri: widget.avatarUri!,
                  ),
          ),
          titleMark: widget.readState == ThreadReadVisualState.caughtUp
              ? null
              : _TitleReadMark(
                  state: widget.readState,
                  title: widget.thread.title,
                ),
          body: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ThreadHeadline(
                thread: widget.thread,
                readState: widget.readState,
              ),
              const SizedBox(height: 6),
              _Byline(thread: widget.thread, readState: widget.readState),
            ],
          ),
          trailing: Tooltip(
            triggerMode: TooltipTriggerMode.manual,
            message: '直达最新回复页',
            waitDuration: const Duration(milliseconds: 500),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onOpenLastPage,
              child: _ActivityRail(
                thread: widget.thread,
                readState: widget.readState,
                hasAiSummary: widget.hasAiSummary,
              ),
            ),
          ),
        ),
      ),
    );
    // Switch the seam immediately when a date divider takes its place.
    rowContent = Container(
      decoration: BoxDecoration(
        border: widget.showBottomBorder
            ? Border(bottom: BorderSide(color: tokens.borderHairline))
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
    this.titleMark,
    super.key,
  });

  final Widget leading;
  final Widget? titleMark;
  final Widget body;
  final Widget trailing;

  static double titleLineHeight(BuildContext context) {
    final title = DejavuTypography.of(context).feedTitle;
    return MediaQuery.textScalerOf(context).scale(title.fontSize!) *
        title.height!;
  }

  static double bylineHeight(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(11.5) * 1.35;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final twoLineHeight =
        2 * titleLineHeight(context) + 6 + bylineHeight(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 11, 13, 11),
      // At large text sizes a short headline would otherwise leave the fixed
      // avatar to determine row height, a full scaled line below a long post.
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: (twoLineHeight - 12).clamp(52, double.infinity),
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: 38, child: leading),
              SizedBox(
                width: 10,
                child: titleMark == null
                    ? null
                    : Align(
                        alignment: Alignment.topCenter,
                        child: SizedBox(
                          height: titleLineHeight(context),
                          child: Center(child: titleMark),
                        ),
                      ),
              ),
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

class _AuthorRail extends StatelessWidget {
  const _AuthorRail({required this.thread, required this.imageProvider});

  final ThreadSummary thread;
  final ImageProvider? imageProvider;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        MonogramAvatar(
          name: thread.authorName,
          seed: thread.authorId,
          size: 34,
          imageProvider: imageProvider,
        ),
        const SizedBox(height: 4),
        Tooltip(
          triggerMode: TooltipTriggerMode.manual,
          message: '发帖日期：${formatCreatedDate(thread.createdDate)}',
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              formatCompactCreatedDate(thread.createdDate),
              style: DejavuTypography.of(context).metaMono.copyWith(
                fontSize: 10,
                height: 1.4,
                color: tokens.inkTertiary,
                letterSpacing: -0.2,
              ),
              maxLines: 1,
              softWrap: false,
            ),
          ),
        ),
      ],
    );
  }
}

class _TitleReadMark extends StatelessWidget {
  const _TitleReadMark({required this.state, required this.title});

  final ThreadReadVisualState state;
  final String title;

  @override
  Widget build(BuildContext context) {
    final accent = DejavuThemeTokens.of(context).accentEditorial;
    final unread = state == ThreadReadVisualState.neverRead;
    return Semantics(
      label: unread ? '未读帖子 $title' : '有新回复 $title',
      child: Container(
        width: unread ? 6 : 7,
        height: unread ? 6 : 7,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: unread ? accent : null,
          border: unread ? null : Border.all(color: accent, width: 1.5),
        ),
      ),
    );
  }
}

class _ThreadHeadline extends StatelessWidget {
  const _ThreadHeadline({required this.thread, required this.readState});

  final ThreadSummary thread;
  final ThreadReadVisualState readState;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final trade = thread.tradeSignal;
    final sold = trade?.kind == TradeKind.sold;
    final muted = sold || readState == ThreadReadVisualState.caughtUp;
    final tags = [
      if (thread.isDigest)
        _MicroTag(
          '精',
          bg: tokens.accentEditorialSoft,
          fg: tokens.accentEditorial,
          weight: FontWeight.w700,
        ),
      if (sold) _MicroTag('已出', bg: tokens.bgSubtle, fg: tokens.inkTertiary),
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
          bg: tokens.semanticTrade.withValues(alpha: 0.09),
          fg: tokens.semanticTrade,
        ),
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text.rich(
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
                          ],
                        ),
                      ),
                    ),
                  ),
                TextSpan(
                  text: thread.title,
                  style: sold
                      ? const TextStyle(decoration: TextDecoration.lineThrough)
                      : null,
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
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (trade?.priceText case final price?) ...[
          const SizedBox(width: 4),
          Container(
            constraints: const BoxConstraints(maxWidth: 82),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
            decoration: BoxDecoration(
              color: sold
                  ? tokens.bgSubtle
                  : tokens.semanticTrade.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
              border: Border.all(
                color: sold
                    ? tokens.borderHairline
                    : tokens.semanticTrade.withValues(alpha: 0.28),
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
                  color: sold ? tokens.inkTertiary : tokens.semanticTrade,
                  decoration: sold ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _Byline extends StatelessWidget {
  const _Byline({required this.thread, required this.readState});

  final ThreadSummary thread;
  final ThreadReadVisualState readState;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final style = DejavuTypography.of(context).uiLabel.copyWith(
      fontSize: 11.5,
      fontWeight: FontWeight.w500,
      height: 1.35,
      color: tokens.inkSecondary,
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          flex: 46,
          child: Text(
            thread.authorName,
            style: style,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 54,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (thread.replyCount <= 0)
                Flexible(
                  child: Text(
                    '暂无回复',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.copyWith(
                      fontSize: 10.5,
                      color: tokens.inkTertiary.withValues(alpha: 0.72),
                    ),
                  ),
                )
              else ...[
                Icon(
                  FLucideIcons.cornerDownLeft,
                  size: 10.5,
                  color: tokens.inkTertiary,
                ),
                const SizedBox(width: 3),
                Flexible(
                  child: thread.lastPosterName == thread.authorName
                      ? _MicroTag(
                          '楼主',
                          bg: tokens.bgSubtle,
                          fg: tokens.inkSecondary,
                        )
                      : Text(
                          thread.lastPosterName,
                          style: style.copyWith(
                            color: readState == ThreadReadVisualState.caughtUp
                                ? tokens.inkTertiary
                                : tokens.inkSecondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ActivityRail extends StatelessWidget {
  const _ActivityRail({
    required this.thread,
    required this.readState,
    required this.hasAiSummary,
  });

  final ThreadSummary thread;
  final ThreadReadVisualState readState;
  final bool hasAiSummary;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _ReplyBadge(count: thread.replyCount, readState: readState),
        // Reserve the same slot for every row, including posts without icons.
        SizedBox(
          height: 22,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (thread.hasImage)
                  Tooltip(
                    triggerMode: TooltipTriggerMode.manual,
                    message: '包含附图',
                    child: Icon(
                      FLucideIcons.image,
                      size: 12,
                      color: tokens.inkTertiary,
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
                      color: tokens.inkTertiary,
                    ),
                  ),
                ],
                if ((thread.hasImage || thread.hasAttachment) && hasAiSummary)
                  const SizedBox(width: 3),
                if (hasAiSummary)
                  Tooltip(
                    triggerMode: TooltipTriggerMode.manual,
                    message: 'AI 已解析',
                    child: Container(
                      width: 16,
                      height: 16,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: tokens.accentAiSoft,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rXs,
                        ),
                      ),
                      child: Icon(
                        FLucideIcons.sparkles,
                        size: 10.5,
                        color: tokens.accentAi,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(
            formatLastPostTime(thread.lastPostAt),
            maxLines: 1,
            softWrap: false,
            style: DejavuTypography.of(context).metaMono.copyWith(
              fontSize: 10.5,
              height: 1.4,
              color: readState == ThreadReadVisualState.hasNewReplies
                  ? tokens.inkSecondary
                  : tokens.inkTertiary,
            ),
          ),
        ),
      ],
    );
  }
}

class _ReplyBadge extends StatelessWidget {
  const _ReplyBadge({required this.count, required this.readState});

  final int count;
  final ThreadReadVisualState readState;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final (background, foreground, border, weight) = switch ((
      count,
      readState,
    )) {
      (0, _) => (
        Colors.transparent,
        tokens.inkTertiary,
        tokens.borderHairline,
        FontWeight.w400,
      ),
      (_, ThreadReadVisualState.caughtUp) => (
        tokens.bgSubtle.withValues(alpha: 0.65),
        tokens.inkTertiary,
        null,
        FontWeight.w500,
      ),
      (_, ThreadReadVisualState.hasNewReplies) => (
        tokens.accentEditorialSoft,
        tokens.accentEditorial,
        tokens.accentEditorial.withValues(alpha: 0.28),
        FontWeight.w700,
      ),
      (>= 100, _) => (
        tokens.semanticWarn.withValues(alpha: 0.12),
        tokens.semanticWarn,
        tokens.semanticWarn.withValues(alpha: 0.28),
        FontWeight.w700,
      ),
      _ => (tokens.bgSubtle, tokens.inkSecondary, null, FontWeight.w600),
    };
    return Container(
      constraints: const BoxConstraints(minWidth: 34),
      height: 20,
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
    this.fontSize = 10,
    this.weight = FontWeight.w600,
  });

  final String text;
  final Color bg;
  final Color fg;
  final double fontSize;
  final FontWeight weight;

  @override
  Widget build(BuildContext context) {
    final type = DejavuTypography.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: bg,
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
