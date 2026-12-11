import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

/// Structured per-thread catchup card (§8.2).
///
/// Strictly enforces dual-channel color semantics:
/// - Community voice (`accentPrimary` + ink): title, `+N 回`, verbatim quotes,
///   floor chips, primary "从 #n 读起" action.
/// - AI voice (`accentAi` only): `2px accentAi` hairline, `✦ 你走后` label,
///   gist, points, stance tags.
class DailyCatchupCard extends StatefulWidget {
  const DailyCatchupCard({
    required this.card,
    required this.boardName,
    required this.dismissed,
    required this.focused,
    required this.developerMode,
    required this.onJumpFloor,
    required this.onToggleDismiss,
    this.onRegenerate,
    this.onPreviewFloor,
    this.currentMaxFloor,
    this.invalidated = false,
    this.regenerating = false,
    super.key,
  });

  final CatchupCard card;
  final String boardName;
  final bool dismissed;
  final bool focused;
  final bool developerMode;
  final void Function(int floor, String? postId) onJumpFloor;
  final VoidCallback onToggleDismiss;
  final VoidCallback? onRegenerate;
  final Future<String?> Function(String threadId, int floor, String? postId)?
  onPreviewFloor;
  final int? currentMaxFloor;
  final bool invalidated;
  final bool regenerating;

  @override
  State<DailyCatchupCard> createState() => _DailyCatchupCardState();
}

class _DailyCatchupCardState extends State<DailyCatchupCard> {
  bool _showDroppedReasons = false;

  String get _effectiveStatus =>
      widget.invalidated ? 'invalidated' : widget.card.status;

  int get _unincludedFloors {
    final maxF = widget.currentMaxFloor;
    if (maxF == null || maxF <= widget.card.toFloor) return 0;
    return maxF - widget.card.toFloor;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final card = widget.card;

    if (widget.dismissed) {
      return Opacity(
        opacity: 0.5,
        child: Container(
          key: Key('catchup_card_dismissed_${card.id}'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: tokens.bgSurface,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
            border: Border.all(
              color: widget.focused
                  ? tokens.accentAiBorder
                  : tokens.borderSubtle,
            ),
          ),
          child: Row(
            children: <Widget>[
              Icon(FLucideIcons.check, size: 13, color: tokens.inkMuted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  card.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.uiLabel.copyWith(
                    color: tokens.inkSecondary,
                    decoration: TextDecoration.lineThrough,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              EditorialButton(
                key: Key('catchup_card_undo_${card.id}'),
                label: '撤销',
                variant: EditorialButtonVariant.ghost,
                compact: true,
                onPressed: widget.onToggleDismiss,
              ),
            ],
          ),
        ),
      );
    }

    final status = _effectiveStatus;
    final borderColor = widget.focused ? tokens.accentAi : tokens.borderSubtle;

    return Container(
      key: Key('catchup_card_${card.id}'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
        border: Border.all(color: borderColor, width: widget.focused ? 1.5 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _buildHeader(context, tokens, type, status),
          if (status == 'failed') ...<Widget>[
            const SizedBox(height: 10),
            _buildFailedBody(tokens, type),
          ] else if (status == 'invalidated') ...<Widget>[
            const SizedBox(height: 10),
            _buildInvalidatedBody(tokens, type),
          ] else if (status == 'zeroToken') ...<Widget>[
            const SizedBox(height: 10),
            _buildZeroTokenFooter(tokens, type),
          ] else ...<Widget>[
            const SizedBox(height: 10),
            _buildAiContent(context, tokens, type),
            if (card.positions.isNotEmpty) ...<Widget>[
              const SizedBox(height: 10),
              _buildPositions(context, tokens, type),
            ],
            if (_effectiveTurn != null) ...<Widget>[
              const SizedBox(height: 8),
              _buildTurnLine(tokens, type, _effectiveTurn!),
            ],
            if (card.droppedClaims >= 3) ...<Widget>[
              const SizedBox(height: 8),
              _buildDroppedNotice(tokens, type),
            ],
            const SizedBox(height: 12),
            _buildActionBar(context, tokens, type),
          ],
        ],
      ),
    );
  }

  /// Deduplicates `turn` when identical to first point text (§6.6).
  String? get _effectiveTurn {
    final t = widget.card.turn?.trim();
    if (t == null || t.isEmpty) return null;
    if (widget.card.points.isNotEmpty &&
        widget.card.points.first.text.trim() == t) {
      return null;
    }
    return t;
  }

  Widget _buildHeader(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type,
    String status,
  ) {
    final card = widget.card;
    final cursorFloor = card.readCursorFloor;
    final cursorText = cursorFloor == null
        ? '首次'
        : (cursorFloor <= 1 ? '仅读过主楼' : '读到 #$cursorFloor');
    final titleJumpFloor = card.jumpToFloor ?? card.fromFloor;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: InkWell(
                key: Key('catchup_card_title_${card.id}'),
                onTap: () => widget.onJumpFloor(
                  titleJumpFloor,
                  card.postIdByFloor[titleJumpFloor],
                ),
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                child: Text(
                  card.title,
                  style: type.feedTitle.copyWith(
                    fontSize: 16,
                    height: 1.35,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
            ),
            if (status == 'ok' &&
                (widget.onRegenerate != null || widget.developerMode))
              _CardOverflowMenu(
                card: card,
                developerMode: widget.developerMode,
                regenerating: widget.regenerating,
                onRegenerate: widget.onRegenerate,
              ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 5,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Text(
              card.windowReplies > 0 ? '+${card.windowReplies} 回' : '有新回复',
              style: type.metaMono.copyWith(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: tokens.accentPrimary,
              ),
            ),
            Text('·', style: type.metaMono.copyWith(color: tokens.inkMuted)),
            Text(
              widget.boardName,
              style: type.metaMono.copyWith(
                fontSize: 11,
                color: tokens.inkMuted,
              ),
            ),
            Text('·', style: type.metaMono.copyWith(color: tokens.inkMuted)),
            Text(
              cursorText,
              style: type.metaMono.copyWith(
                fontSize: 11,
                color: tokens.inkSecondary,
              ),
            ),
            if (status == 'ok' && card.verdict != null)
              _VerdictBadge(verdict: card.verdict!),
            if (_unincludedFloors > 0)
              _OutlinedTag(
                label: '+$_unincludedFloors 楼未纳入',
                color: tokens.semanticWarning,
                borderColor: tokens.semanticWarning,
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildAiContent(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    final card = widget.card;
    return Container(
      padding: const EdgeInsets.only(left: 11, top: 2, bottom: 2),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: tokens.accentAi, width: 2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '✦ 你走后',
            style: type.metaMono.copyWith(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: tokens.accentAi,
            ),
          ),
          if (card.gist != null && card.gist!.isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              card.gist!,
              style: type.readingBody.copyWith(
                fontSize: 14.5,
                height: 1.55,
                color: tokens.inkPrimary,
              ),
            ),
          ],
          if (card.points.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            for (var i = 0; i < card.points.length; i++) ...<Widget>[
              if (i > 0) const SizedBox(height: 6),
              Wrap(
                spacing: 5,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text(
                    '• ${card.points[i].text}',
                    style: type.uiLabel.copyWith(
                      fontSize: 13,
                      height: 1.48,
                      color: tokens.inkPrimary,
                    ),
                  ),
                  for (final f in card.points[i].floors)
                    _FloorChip(
                      floor: f,
                      threadId: card.threadId,
                      postId: card.postIdByFloor[f],
                      onJump: () =>
                          widget.onJumpFloor(f, card.postIdByFloor[f]),
                      onPreview: widget.onPreviewFloor,
                    ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildPositions(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    final card = widget.card;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: tokens.bgSubtle,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var i = 0; i < card.positions.length; i++) ...<Widget>[
            if (i > 0) ...<Widget>[
              const SizedBox(height: 8),
              Divider(height: 1, color: tokens.borderSubtle),
              const SizedBox(height: 8),
            ],
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                _OutlinedTag(
                  label: card.positions[i].minority ? '少数' : '立场',
                  color: card.positions[i].minority
                      ? tokens.accentAi
                      : tokens.inkSecondary,
                  borderColor: card.positions[i].minority
                      ? tokens.accentAiBorder
                      : tokens.borderSubtle,
                ),
                Text(
                  card.positions[i].stance,
                  style: type.uiLabel.copyWith(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                  ),
                ),
                for (final f in card.positions[i].floors)
                  _FloorChip(
                    floor: f,
                    threadId: card.threadId,
                    postId: card.postIdByFloor[f],
                    onJump: () => widget.onJumpFloor(f, card.postIdByFloor[f]),
                    onPreview: widget.onPreviewFloor,
                  ),
              ],
            ),
            if (card.positions[i].quote.isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                '「${card.positions[i].quote}」',
                style: type.readingBody.copyWith(
                  fontSize: 12.5,
                  height: 1.45,
                  color: tokens.inkMuted,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildTurnLine(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    String turn,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: tokens.accentPrimary,
              shape: BoxShape.circle,
            ),
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            turn,
            style: type.uiLabel.copyWith(
              fontSize: 12.5,
              height: 1.45,
              color: tokens.inkPrimary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDroppedNotice(DejavuThemeTokens tokens, DejavuTypography type) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        InkWell(
          onTap: widget.developerMode
              ? () => setState(() => _showDroppedReasons = !_showDroppedReasons)
              : null,
          child: Text(
            '部分 AI 论断未通过原文核对，已隐藏'
            '${widget.developerMode ? (_showDroppedReasons ? ' ▴' : ' ▾') : ''}',
            style: type.metaMono.copyWith(fontSize: 11, color: tokens.inkMuted),
          ),
        ),
        if (widget.developerMode &&
            _showDroppedReasons &&
            widget.card.droppedReasons.isNotEmpty) ...<Widget>[
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: tokens.bgSubtle,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (final r in widget.card.droppedReasons)
                  Text(
                    '• $r',
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: tokens.inkMuted,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildActionBar(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    final card = widget.card;
    final jumpFloor = card.jumpToFloor ?? card.fromFloor;
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        EditorialButton(
          key: Key('catchup_card_jump_${card.id}'),
          label: '从 #$jumpFloor 读起',
          icon: FLucideIcons.arrowUpRight,
          variant: EditorialButtonVariant.primary,
          compact: true,
          onPressed: () =>
              widget.onJumpFloor(jumpFloor, card.postIdByFloor[jumpFloor]),
        ),
        EditorialButton(
          key: Key('catchup_card_dismiss_${card.id}'),
          label: '已追平',
          icon: FLucideIcons.check,
          variant: EditorialButtonVariant.subtle,
          compact: true,
          onPressed: widget.onToggleDismiss,
        ),
      ],
    );
  }

  Widget _buildZeroTokenFooter(
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    final card = widget.card;
    final jumpFloor = card.jumpToFloor ?? card.fromFloor;
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        EditorialButton(
          key: Key('catchup_card_jump_${card.id}'),
          label: '从 #$jumpFloor 读起',
          icon: FLucideIcons.arrowUpRight,
          variant: EditorialButtonVariant.subtle,
          compact: true,
          onPressed: () =>
              widget.onJumpFloor(jumpFloor, card.postIdByFloor[jumpFloor]),
        ),
        EditorialButton(
          key: Key('catchup_card_dismiss_${card.id}'),
          label: '已追平',
          icon: FLucideIcons.check,
          variant: EditorialButtonVariant.ghost,
          compact: true,
          onPressed: widget.onToggleDismiss,
        ),
      ],
    );
  }

  Widget _buildFailedBody(DejavuThemeTokens tokens, DejavuTypography type) {
    final reason = DiagnosticText.redact(
      widget.card.errorMessage?.trim().isNotEmpty == true
          ? widget.card.errorMessage!
          : '生成失败',
    );
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        Text(
          '生成失败 · $reason',
          style: type.uiLabel.copyWith(
            fontSize: 12.5,
            color: tokens.semanticDanger,
          ),
        ),
        if (widget.onRegenerate != null)
          EditorialButton(
            key: Key('catchup_card_retry_${widget.card.id}'),
            label: widget.regenerating ? '重试中…' : '重试',
            icon: FLucideIcons.refreshCw,
            variant: EditorialButtonVariant.subtle,
            compact: true,
            onPressed: widget.regenerating ? null : widget.onRegenerate,
          ),
      ],
    );
  }

  Widget _buildInvalidatedBody(
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        Text(
          '原楼已变动，已隐藏旧立场与原话',
          style: type.uiLabel.copyWith(
            fontSize: 12.5,
            color: tokens.semanticWarning,
          ),
        ),
        if (widget.onRegenerate != null)
          EditorialButton(
            key: Key('catchup_card_regen_${widget.card.id}'),
            label: widget.regenerating ? '重生成中…' : '重新生成',
            icon: FLucideIcons.refreshCw,
            variant: EditorialButtonVariant.subtle,
            compact: true,
            onPressed: widget.regenerating ? null : widget.onRegenerate,
          ),
      ],
    );
  }
}

class _VerdictBadge extends StatelessWidget {
  const _VerdictBadge({required this.verdict});

  final String verdict;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final (String label, Color fg, Color border) = switch (verdict) {
      'substantive' => ('实质进展', tokens.accentPrimary, tokens.accentPrimary),
      'none' => ('新楼以闲聊为主', tokens.inkMuted, tokens.borderSubtle),
      _ => ('观点为主', tokens.inkSecondary, tokens.borderSubtle),
    };
    return _OutlinedTag(label: label, color: fg, borderColor: border);
  }
}

class _OutlinedTag extends StatelessWidget {
  const _OutlinedTag({
    required this.label,
    required this.color,
    required this.borderColor,
  });

  final String label;
  final Color color;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    final type = DejavuTypography.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
        border: Border.all(color: borderColor),
      ),
      child: Text(
        label,
        style: type.metaMono.copyWith(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _FloorChip extends StatefulWidget {
  const _FloorChip({
    required this.floor,
    required this.threadId,
    required this.postId,
    required this.onJump,
    this.onPreview,
  });

  final int floor;
  final String threadId;
  final String? postId;
  final VoidCallback onJump;
  final Future<String?> Function(String threadId, int floor, String? postId)?
  onPreview;

  @override
  State<_FloorChip> createState() => _FloorChipState();
}

class _FloorChipState extends State<_FloorChip> {
  final LayerLink _link = LayerLink();
  OverlayEntry? _overlayEntry;
  Timer? _openTimer;
  Timer? _closeTimer;
  bool _hoveringTrigger = false;
  bool _hoveringCard = false;
  String? _loadedPreview;
  bool _loadingPreview = false;

  @override
  void dispose() {
    _openTimer?.cancel();
    _closeTimer?.cancel();
    _removeOverlay();
    super.dispose();
  }

  void _removeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  void _scheduleClose() {
    _closeTimer?.cancel();
    _closeTimer = Timer(const Duration(milliseconds: 160), () {
      if (!_hoveringTrigger && !_hoveringCard) {
        _removeOverlay();
      }
    });
  }

  void _onHoverEnter() {
    if (widget.onPreview == null) return;
    _hoveringTrigger = true;
    _closeTimer?.cancel();
    if (_overlayEntry != null) return;
    _openTimer?.cancel();
    _openTimer = Timer(const Duration(milliseconds: 180), () {
      if (!mounted || !_hoveringTrigger) return;
      _showHoverPopover();
    });
  }

  void _onHoverExit() {
    _hoveringTrigger = false;
    _openTimer?.cancel();
    _scheduleClose();
  }

  Future<void> _ensurePreviewLoaded() async {
    if (_loadedPreview != null || _loadingPreview || widget.onPreview == null) {
      return;
    }
    _loadingPreview = true;
    try {
      final text = await widget.onPreview!(
        widget.threadId,
        widget.floor,
        widget.postId,
      );
      _loadedPreview = text?.isNotEmpty == true
          ? text!
          : '原楼未缓存本地正文，点击跳转阅读器加载。';
    } catch (_) {
      _loadedPreview = '原楼未缓存本地正文，点击跳转阅读器加载。';
    } finally {
      _loadingPreview = false;
      _overlayEntry?.markNeedsBuild();
    }
  }

  void _showHoverPopover() {
    if (!mounted || _overlayEntry != null) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final renderBox = context.findRenderObject() as RenderBox?;
    if (overlay == null || renderBox == null || !renderBox.hasSize) return;
    unawaited(_ensurePreviewLoaded());

    final triggerOffset = renderBox.localToGlobal(Offset.zero);
    final triggerSize = renderBox.size;
    final screen = MediaQuery.sizeOf(context);
    const cardMaxWidth = 320.0;
    const margin = 12.0;
    final showBelow =
        triggerOffset.dy < 160 &&
        (screen.height - triggerOffset.dy - triggerSize.height) >
            triggerOffset.dy;
    final clampedLeft = triggerOffset.dx.clamp(
      margin,
      (screen.width - cardMaxWidth - margin).clamp(margin, screen.width),
    );
    final dxOffset = clampedLeft - triggerOffset.dx;

    _overlayEntry = OverlayEntry(
      builder: (overlayCtx) {
        final tokens = DejavuThemeTokens.of(overlayCtx);
        final type = DejavuTypography.of(overlayCtx);
        return Positioned(
          width: cardMaxWidth.clamp(220.0, screen.width - margin * 2),
          child: CompositedTransformFollower(
            link: _link,
            showWhenUnlinked: false,
            targetAnchor: showBelow ? Alignment.bottomLeft : Alignment.topLeft,
            followerAnchor: showBelow
                ? Alignment.topLeft
                : Alignment.bottomLeft,
            offset: Offset(dxOffset, showBelow ? 6 : -6),
            child: MouseRegion(
              onEnter: (_) {
                _hoveringCard = true;
                _closeTimer?.cancel();
              },
              onExit: (_) {
                _hoveringCard = false;
                _scheduleClose();
              },
              child: Material(
                color: Colors.transparent,
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: tokens.bgSurface,
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
                    border: Border.all(
                      color: tokens.isDark
                          ? tokens.borderStrong
                          : tokens.borderSubtle,
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: tokens.floatingShadowColor,
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Text(
                            '#${widget.floor} 原楼摘录',
                            style: type.metaMono.copyWith(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: tokens.accentPrimary,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '点击跳楼',
                            style: type.metaMono.copyWith(
                              fontSize: 10,
                              color: tokens.inkMuted,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _loadedPreview ?? '读取缓存中…',
                        maxLines: 6,
                        overflow: TextOverflow.ellipsis,
                        style: type.readingBody.copyWith(
                          fontSize: 12.5,
                          height: 1.5,
                          color: tokens.inkPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    overlay.insert(_overlayEntry!);
  }

  Future<void> _showPreviewSheet(BuildContext context) async {
    _removeOverlay();
    final previewText = widget.onPreview != null
        ? await widget.onPreview!(widget.threadId, widget.floor, widget.postId)
        : null;
    if (!context.mounted) return;
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    await showEditorialAdaptiveSheet<void>(
      context: context,
      builder: (ctx, _) => EditorialSheetContainer(
        title: '#${widget.floor} 原楼摘录',
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                previewText?.isNotEmpty == true
                    ? previewText!
                    : '原楼未缓存本地正文，点击下方直接前往阅读。',
                style: type.readingBody.copyWith(
                  fontSize: 14,
                  height: 1.6,
                  color: tokens.inkPrimary,
                ),
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerRight,
                child: EditorialButton(
                  label: '跳至 #${widget.floor}',
                  icon: FLucideIcons.arrowUpRight,
                  variant: EditorialButtonVariant.primary,
                  compact: true,
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    widget.onJump();
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final isCompactWidth =
        MediaQuery.sizeOf(context).width < DejavuThemeTokens.mediumBreakpoint;
    return CompositedTransformTarget(
      link: _link,
      child: MouseRegion(
        onEnter: (_) => _onHoverEnter(),
        onExit: (_) => _onHoverExit(),
        child: InkWell(
          key: Key('floor_chip_${widget.threadId}_${widget.floor}'),
          onTap: () {
            _removeOverlay();
            if (isCompactWidth && widget.onPreview != null) {
              unawaited(_showPreviewSheet(context));
            } else {
              widget.onJump();
            }
          },
          onLongPress: () => _showPreviewSheet(context),
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1.5),
            decoration: BoxDecoration(
              color: tokens.accentPrimarySoft,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
              border: Border.all(
                color: tokens.accentPrimary.withValues(alpha: 0.35),
              ),
            ),
            child: Text(
              '#${widget.floor}',
              style: type.metaMono.copyWith(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: tokens.accentPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CardOverflowMenu extends StatelessWidget {
  const _CardOverflowMenu({
    required this.card,
    required this.developerMode,
    required this.regenerating,
    required this.onRegenerate,
  });

  final CatchupCard card;
  final bool developerMode;
  final bool regenerating;
  final VoidCallback? onRegenerate;

  Future<void> _openMenu(BuildContext context) async {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final anchor = editorialAnchorRectFromContext(context);
    final isCompact = MediaQuery.sizeOf(context).width < 760;

    Widget menuBody(BuildContext ctx, VoidCallback close) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (onRegenerate != null)
            InkWell(
              key: Key('catchup_card_menu_regen_${card.id}'),
              onTap: regenerating
                  ? null
                  : () {
                      close();
                      onRegenerate!();
                    },
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 9,
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      FLucideIcons.refreshCw,
                      size: 14,
                      color: regenerating ? tokens.inkMuted : tokens.inkPrimary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      regenerating ? '重生成中…' : '重新生成',
                      style: type.uiLabel.copyWith(
                        color: regenerating
                            ? tokens.inkMuted
                            : tokens.inkPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (developerMode)
            InkWell(
              key: Key('catchup_card_menu_debug_${card.id}'),
              onTap: () {
                close();
                _openDebugSheet(context);
              },
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 9,
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      FLucideIcons.terminal,
                      size: 14,
                      color: tokens.accentAi,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '查看输入与原始输出',
                      style: type.uiLabel.copyWith(color: tokens.inkPrimary),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    }

    if (isCompact || anchor == null) {
      await showEditorialAdaptiveSheet<void>(
        context: context,
        builder: (ctx, _) => EditorialSheetContainer(
          title: '卡片操作',
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
            child: menuBody(ctx, () => Navigator.of(ctx).pop()),
          ),
        ),
      );
    } else {
      await showEditorialAnchoredPopover<void>(
        context: context,
        anchorRect: anchor,
        width: 196,
        padding: const EdgeInsets.all(6),
        builder: menuBody,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    return Builder(
      builder: (btnCtx) => InkWell(
        key: Key('catchup_card_menu_${card.id}'),
        onTap: () => _openMenu(btnCtx),
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(FLucideIcons.ellipsis, size: 15, color: tokens.inkMuted),
        ),
      ),
    );
  }

  void _openDebugSheet(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    showEditorialAdaptiveSheet<void>(
      context: context,
      builder: (_, _) => EditorialSheetContainer(
        title: '追平卡调试信息',
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '输入摘录（已脱敏）',
                style: type.metaMono.copyWith(color: tokens.inkMuted),
              ),
              const SizedBox(height: 6),
              SelectableText(
                card.debugInputPreview ?? '（无记录）',
                style: type.metaMono.copyWith(
                  fontSize: 11,
                  color: tokens.inkPrimary,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '模型原始输出（已脱敏）',
                style: type.metaMono.copyWith(color: tokens.inkMuted),
              ),
              const SizedBox(height: 6),
              SelectableText(
                card.debugRawOutput ?? '（无记录）',
                style: type.metaMono.copyWith(
                  fontSize: 11,
                  color: tokens.inkPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
