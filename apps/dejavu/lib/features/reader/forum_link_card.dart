import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Restrained editorial citation strip for a standalone internal forum link
/// inside a post body (Plan C1).
///
/// - Zero extra network requests: renders cached title/board/reply count/OP
///   excerpt/reading progress from local SQLite when present; falls back cleanly
///   to `4D4Y 主题 #tid` + raw URL when uncached.
/// - Primary tap invokes [onPeek] (C1 peek drawer).
/// - Trailing compact action button invokes [onOpenDirect] (straight into full
///   reader, respecting `resumeReadingPosition`).
/// - Right-click (desktop) / long-press (mobile) exposes peek, direct open,
///   copy link, and open in external browser.
class ForumLinkReferenceCard extends StatefulWidget {
  const ForumLinkReferenceCard({
    required this.target,
    required this.rawUrl,
    required this.boardLabel,
    required this.onPeek,
    required this.onOpenDirect,
    super.key,
    this.cachedMeta,
    this.displayText,
  });

  final ForumLinkTarget target;
  final String rawUrl;
  final String? boardLabel;
  final CachedThreadLinkMeta? cachedMeta;
  final String? displayText;
  final VoidCallback onPeek;
  final VoidCallback onOpenDirect;

  @override
  State<ForumLinkReferenceCard> createState() => _ForumLinkReferenceCardState();
}

class _ForumLinkReferenceCardState extends State<ForumLinkReferenceCard> {
  bool _hovered = false;

  void _copyLink() {
    unawaited(
      Clipboard.setData(
        ClipboardData(text: widget.target.canonicalUri.toString()),
      ),
    );
    unawaited(HapticFeedback.lightImpact());
  }

  void _openInBrowser() {
    unawaited(
      launchUrl(
        widget.target.canonicalUri,
        mode: LaunchMode.externalApplication,
      ),
    );
  }

  Future<void> _showContextMenu(Offset globalPos) async {
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final tokens = DejavuThemeTokens.of(context);
    final isThread = widget.target is ThreadLinkTarget;
    final choice = await showMenu<String>(
      context: context,
      color: tokens.bgSurface,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPos.dx, globalPos.dy, 1, 1),
        Offset.zero & overlay.size,
      ),
      items: <PopupMenuEntry<String>>[
        if (isThread)
          const PopupMenuItem<String>(value: 'peek', child: Text('速览预览')),
        PopupMenuItem<String>(
          value: 'direct',
          child: Text(isThread ? '在应用内完整打开' : '在应用内打开'),
        ),
        const PopupMenuDivider(height: 8),
        const PopupMenuItem<String>(value: 'copy', child: Text('复制链接')),
        const PopupMenuItem<String>(value: 'browser', child: Text('在浏览器中打开 ↗')),
      ],
    );
    switch (choice) {
      case 'peek':
        widget.onPeek();
      case 'direct':
        widget.onOpenDirect();
      case 'copy':
        _copyLink();
      case 'browser':
        _openInBrowser();
    }
  }

  Future<void> _showMobileMenu() async {
    final tokens = DejavuThemeTokens.of(context);
    final isThread = widget.target is ThreadLinkTarget;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => EditorialSheetContainer(
        title: _titleText(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (isThread)
                ListTile(
                  leading: Icon(
                    FLucideIcons.eye,
                    size: 18,
                    color: tokens.accentPrimary,
                  ),
                  title: const Text('速览预览'),
                  onTap: () {
                    Navigator.pop(ctx);
                    widget.onPeek();
                  },
                ),
              ListTile(
                leading: Icon(
                  FLucideIcons.arrowRight,
                  size: 18,
                  color: tokens.accentPrimary,
                ),
                title: Text(isThread ? '在应用内完整打开' : '在应用内打开'),
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onOpenDirect();
                },
              ),
              ListTile(
                leading: Icon(
                  FLucideIcons.copy,
                  size: 18,
                  color: tokens.inkSecondary,
                ),
                title: const Text('复制链接'),
                onTap: () {
                  Navigator.pop(ctx);
                  _copyLink();
                },
              ),
              ListTile(
                leading: Icon(
                  FLucideIcons.externalLink,
                  size: 18,
                  color: tokens.inkSecondary,
                ),
                title: const Text('在浏览器中打开'),
                onTap: () {
                  Navigator.pop(ctx);
                  _openInBrowser();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _titleText() {
    final meta = widget.cachedMeta;
    final t = widget.target;
    if (meta != null && meta.title.isNotEmpty) {
      return meta.title;
    }
    final customLabel = widget.displayText?.trim();
    if (customLabel != null &&
        customLabel.isNotEmpty &&
        !customLabel.startsWith('http://') &&
        !customLabel.startsWith('https://')) {
      return customLabel;
    }
    return switch (t) {
      ThreadLinkTarget(:final threadId) => '站内主题 #$threadId',
      PostOnlyLinkTarget(:final postId) => '站内楼层 #pid$postId',
      BoardLinkTarget(:final boardId) => widget.boardLabel ?? '站内版块 #$boardId',
      MemberLinkTarget(:final userId, :final username) =>
        username != null ? '成员档案 · $username' : '成员档案 · UID $userId',
    };
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final isDesktop = DejavuMotion.isDesktopPlatform();
    final meta = widget.cachedMeta;
    final t = widget.target;
    final isThread = t is ThreadLinkTarget;

    final badgeLabel = switch (t) {
      ThreadLinkTarget() => '站内主题',
      PostOnlyLinkTarget() => '站内楼层',
      BoardLinkTarget() => '站内版块',
      MemberLinkTarget() => '成员档案',
    };

    final metaChips = <String>[];
    if (meta != null) {
      if (widget.boardLabel != null && widget.boardLabel!.isNotEmpty) {
        metaChips.add(widget.boardLabel!);
      }
      if (meta.replyCount > 0) {
        metaChips.add('${meta.replyCount} 回复');
      }
      if (meta.lastReadFloor != null) {
        metaChips.add('上次读至 #${meta.lastReadFloor}');
      }
    } else if (t is ThreadLinkTarget) {
      metaChips.add('tid=${t.threadId}');
      if (t.postId != null) metaChips.add('pid=${t.postId}');
      if (t.page != null && t.page! > 1) metaChips.add('第 ${t.page} 页');
      if (t.lastPage) metaChips.add('直达末页');
      if (t.authorId != null) metaChips.add('只看作者');
    } else if (t is BoardLinkTarget) {
      metaChips.add('fid=${t.boardId}');
    } else if (t is MemberLinkTarget && t.userId != null) {
      metaChips.add('UID ${t.userId}');
    }

    final subtitle = (meta?.opExcerpt?.isNotEmpty ?? false)
        ? meta!.opExcerpt!
        : widget.rawUrl;

    return SelectionContainer.disabled(
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPeek,
          onSecondaryTapUp: isDesktop
              ? (details) => unawaited(_showContextMenu(details.globalPosition))
              : null,
          onLongPress: !isDesktop ? () => unawaited(_showMobileMenu()) : null,
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : DejavuMotion.micro(context),
            curve: DejavuMotion.microCurve,
            decoration: BoxDecoration(
              color: _hovered ? tokens.bgActive : tokens.bgSurface,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(
                color: _hovered ? tokens.borderStrong : tokens.borderSubtle,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm - 1),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // Editorial vermilion/amber left spine (2.5px)
                    Container(width: 2.5, color: tokens.accentPrimary),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(11, 9, 10, 9),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 3,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: <Widget>[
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
                                          badgeLabel,
                                          style: type.metaMono.copyWith(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w600,
                                            color: tokens.accentPrimary,
                                          ),
                                        ),
                                      ),
                                      if (meta != null)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 5,
                                            vertical: 1,
                                          ),
                                          decoration: BoxDecoration(
                                            color: tokens.semanticPositiveSoft,
                                            border: Border.all(
                                              color:
                                                  tokens.semanticPositiveBorder,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              DejavuThemeTokens.rXs,
                                            ),
                                          ),
                                          child: Text(
                                            '已缓存',
                                            style: type.metaMono.copyWith(
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w600,
                                              color: tokens.semanticPositive,
                                            ),
                                          ),
                                        ),
                                      if (metaChips.isNotEmpty)
                                        Text(
                                          metaChips.join(' · '),
                                          style: type.metaMono.copyWith(
                                            fontSize: 10.5,
                                            color: tokens.inkMuted,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _titleText(),
                                    style: type.uiLabel.copyWith(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      height: 1.38,
                                      color: tokens.inkPrimary,
                                    ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    subtitle,
                                    style: type.metaMono.copyWith(
                                      fontSize: 11,
                                      color: tokens.inkSecondary,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            if (isThread) ...<Widget>[
                              const SizedBox(width: 8),
                              Tooltip(
                                message: '直接进入完整阅读（点击卡片主体可速览）',
                                child: InkWell(
                                  key: ValueKey<String>(
                                    'forum_ref_direct_${t.threadId}',
                                  ),
                                  onTap: widget.onOpenDirect,
                                  borderRadius: BorderRadius.circular(
                                    DejavuThemeTokens.rXs,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: tokens.bgCanvas,
                                      borderRadius: BorderRadius.circular(
                                        DejavuThemeTokens.rXs,
                                      ),
                                      border: Border.all(
                                        color: tokens.borderSubtle,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        Text(
                                          '直达',
                                          style: type.metaMono.copyWith(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: tokens.inkSecondary,
                                          ),
                                        ),
                                        const SizedBox(width: 3),
                                        Icon(
                                          FLucideIcons.arrowRight,
                                          size: 12,
                                          color: tokens.inkSecondary,
                                        ),
                                      ],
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
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
