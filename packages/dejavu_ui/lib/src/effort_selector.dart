import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:forui/forui.dart' show FLucideIcons;
import 'package:material_ui/material_ui.dart';

import 'interaction_primitives.dart';
import 'tokens.dart';
import 'typography.dart';

/// Visual intensity level for [EditorialEffortBarsIcon].
enum EditorialEffortLevel { auto, none, low, medium, high }

/// Immutable option model for [EditorialEffortSelector], keeping `dejavu_ui`
/// strictly decoupled from `ai_core` enums.
@immutable
class EditorialEffortOption<T> {
  const EditorialEffortOption({
    required this.value,
    required this.label,
    required this.description,
    required this.speedHint,
    required this.level,
  });

  final T value;
  final String label;
  final String description;
  final String speedHint;
  final EditorialEffortLevel level;
}

/// Precision architectural 3-bar effort meter icon (1.5–2.5px rounded vertical
/// bars with stepped heights 4 / 7 / 10.5px) communicating reasoning intensity:
/// - `auto` (默认): crisp 1.5px Lucide `slidersHorizontal` glyph so model-default
///   state is immediately distinguishable from explicit effort tiers.
/// - `none` (极速): crisp 1.5px Lucide `zap` glyph for instant non-reasoning
///   response with full contrast across all 3 traditional themes.
/// - `low` (轻思): 1 bar lit
/// - `medium` (均衡): 2 bars lit
/// - `high` (深度): all 3 bars lit
class EditorialEffortBarsIcon extends StatelessWidget {
  const EditorialEffortBarsIcon({
    required this.level,
    this.color,
    this.size = 13.0,
    this.semanticsLabel,
    super.key,
  });

  final EditorialEffortLevel level;
  final Color? color;
  final double size;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final fg = color ?? IconTheme.of(context).color ?? tokens.inkSecondary;

    final Widget iconWidget;
    if (level == EditorialEffortLevel.auto ||
        level == EditorialEffortLevel.none) {
      iconWidget = Icon(
        level == EditorialEffortLevel.auto
            ? FLucideIcons.slidersHorizontal
            : FLucideIcons.zap,
        size: size,
        color: fg,
        semanticLabel: semanticsLabel,
      );
    } else {
      final litCount = switch (level) {
        EditorialEffortLevel.low => 1,
        EditorialEffortLevel.medium => 2,
        EditorialEffortLevel.high => 3,
        EditorialEffortLevel.auto || EditorialEffortLevel.none => 0,
      };
      final scale = size / 13.0;
      final barWidth = 2.2 * scale;
      final gap = 1.6 * scale;
      final heights = <double>[4.2 * scale, 7.2 * scale, 10.6 * scale];
      final dimColor = fg.withValues(alpha: 0.28);

      iconWidget = SizedBox(
        width: barWidth * 3 + gap * 2,
        height: 11.5 * scale,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            for (var i = 0; i < 3; i++) ...<Widget>[
              if (i > 0) SizedBox(width: gap),
              Container(
                width: barWidth,
                height: heights[i],
                decoration: BoxDecoration(
                  color: i < litCount ? fg : dimColor,
                  borderRadius: BorderRadius.circular(1.2 * scale),
                ),
              ),
            ],
          ],
        ),
      );
    }

    if (semanticsLabel == null ||
        level == EditorialEffortLevel.auto ||
        level == EditorialEffortLevel.none) {
      return iconWidget;
    }
    return Semantics(label: semanticsLabel, child: iconWidget);
  }
}

/// Unified Plan A reasoning-effort capsule selector:
/// - **Desktop (`>= mediumBreakpoint`)**: opens a restrained anchored overlay
///   popover (`bgSurface` + `1px borderStrong` + light ambient paper shadow /
///   dark 1px top specular highlight) that automatically picks above vs below
///   placement, dismisses on outside tap or `Esc` without closing the AI pane.
/// - **Compact (`< mediumBreakpoint`)**: opens [showEditorialAdaptiveSheet]
///   with [EditorialSheetContainer] for thumb-friendly selection without edge
///   clipping.
class EditorialEffortSelector<T> extends StatefulWidget {
  const EditorialEffortSelector({
    required this.selected,
    required this.options,
    required this.onChanged,
    this.prefixLabel,
    this.compact = false,
    this.highlighted = false,
    this.enabled = true,
    this.sheetTitle = '思考深度',
    this.tooltip,
    super.key,
  });

  final T selected;
  final List<EditorialEffortOption<T>> options;
  final ValueChanged<T> onChanged;
  final String? prefixLabel;
  final bool compact;
  final bool highlighted;
  final bool enabled;
  final String sheetTitle;
  final String? tooltip;

  /// True while any desktop effort popover is mounted in the root overlay.
  static bool get hasActivePopover =>
      _EditorialEffortSelectorState.hasActivePopover;

  /// Dismisses the topmost open desktop effort popover (used by global `Esc`
  /// peel-back before closing modals or the AI side pane).
  static bool dismissActivePopover() =>
      _EditorialEffortSelectorState.dismissTopmostPopover();

  @override
  State<EditorialEffortSelector<T>> createState() =>
      _EditorialEffortSelectorState<T>();
}

class _EditorialEffortSelectorState<T>
    extends State<EditorialEffortSelector<T>> {
  final LayerLink _layerLink = LayerLink();
  final GlobalKey _anchorKey = GlobalKey();
  OverlayEntry? _popoverEntry;
  bool _hovered = false;

  static final List<VoidCallback> _activePopoverDismissers = <VoidCallback>[];

  /// Returns true when any desktop [EditorialEffortSelector] popover is open.
  static bool get hasActivePopover => _activePopoverDismissers.isNotEmpty;

  /// Dismisses the topmost open desktop popover and returns true if one closed.
  static bool dismissTopmostPopover() {
    if (_activePopoverDismissers.isEmpty) return false;
    final dismiss = _activePopoverDismissers.last;
    dismiss();
    return true;
  }

  bool get _popoverOpen => _popoverEntry != null;

  EditorialEffortOption<T> get _currentOption => widget.options.firstWhere(
    (o) => o.value == widget.selected,
    orElse: () => widget.options.first,
  );

  bool get _isAccentActive {
    if (widget.highlighted) return true;
    final level = _currentOption.level;
    return level == EditorialEffortLevel.low ||
        level == EditorialEffortLevel.medium ||
        level == EditorialEffortLevel.high;
  }

  @override
  void didUpdateWidget(covariant EditorialEffortSelector<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _popoverOpen) {
      _closePopover();
    }
  }

  @override
  void dispose() {
    _closePopover(notify: false);
    super.dispose();
  }

  void _closePopover({bool notify = true}) {
    final entry = _popoverEntry;
    if (entry == null) return;
    _popoverEntry = null;
    _activePopoverDismissers.remove(_closePopover);
    entry.remove();
    if (notify && mounted) {
      setState(() {});
    }
  }

  void _selectOption(T value) {
    _closePopover();
    unawaited(HapticFeedback.selectionClick());
    if (value != widget.selected) {
      widget.onChanged(value);
    }
  }

  Future<void> _handleTap() async {
    if (!widget.enabled || widget.options.isEmpty) return;
    if (_popoverOpen) {
      _closePopover();
      return;
    }

    final isWide =
        MediaQuery.sizeOf(context).width >= DejavuThemeTokens.mediumBreakpoint;
    if (!isWide) {
      await _openCompactSheet();
      return;
    }
    _openDesktopPopover();
  }

  Future<void> _openCompactSheet() async {
    final picked = await showEditorialAdaptiveSheet<T>(
      context: context,
      builder: (ctx, isDialog) => EditorialSheetContainer(
        title: widget.sheetTitle,
        subtitle: '仅影响当前任务面板，不改动全局默认设置',
        isDialog: isDialog,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Flexible(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (var i = 0; i < widget.options.length; i++) ...<Widget>[
                  if (i > 0) const SizedBox(height: 4),
                  _EffortOptionTile<T>(
                    option: widget.options[i],
                    selected: widget.options[i].value == widget.selected,
                    onTap: () => Navigator.of(ctx).pop(widget.options[i].value),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    if (picked != null && mounted) {
      unawaited(HapticFeedback.selectionClick());
      if (picked != widget.selected) {
        widget.onChanged(picked);
      }
    }
  }

  void _openDesktopPopover() {
    final overlay = Overlay.of(context, rootOverlay: true);
    final anchorBox =
        _anchorKey.currentContext?.findRenderObject() as RenderBox?;
    if (anchorBox == null || !anchorBox.hasSize) {
      unawaited(_openCompactSheet());
      return;
    }
    final overlayBox = overlay.context.findRenderObject() as RenderBox?;
    final overlaySize = overlayBox?.size ?? MediaQuery.sizeOf(context);
    final anchorTopLeft = anchorBox.localToGlobal(
      Offset.zero,
      ancestor: overlayBox,
    );
    final anchorSize = anchorBox.size;

    const edgeMargin = 10.0;
    final popoverWidth = math.min(
      284.0,
      math.max(200.0, overlaySize.width - edgeMargin * 2),
    );
    const estimatedPopoverHeight = 296.0;
    const verticalGap = 6.0;

    final spaceBelow =
        overlaySize.height - (anchorTopLeft.dy + anchorSize.height);
    final spaceAbove = anchorTopLeft.dy;
    final openAbove =
        spaceBelow < estimatedPopoverHeight && spaceAbove > spaceBelow;

    // Horizontal alignment clamped inside the overlay viewport.
    var targetLeft = anchorTopLeft.dx;
    if (targetLeft + popoverWidth > overlaySize.width - edgeMargin) {
      targetLeft = overlaySize.width - edgeMargin - popoverWidth;
    }
    if (targetLeft < edgeMargin) {
      targetLeft = edgeMargin;
    }
    final horizontalOffset = targetLeft - anchorTopLeft.dx;

    final maxAvailableHeight =
        ((openAbove ? spaceAbove : spaceBelow) - edgeMargin - verticalGap)
            .clamp(160.0, 380.0);

    final entry = OverlayEntry(
      builder: (overlayCtx) => _EffortPopoverOverlay<T>(
        link: _layerLink,
        openAbove: openAbove,
        horizontalOffset: horizontalOffset,
        verticalGap: verticalGap,
        width: popoverWidth,
        maxHeight: maxAvailableHeight,
        title: widget.sheetTitle,
        options: widget.options,
        selected: widget.selected,
        onSelect: _selectOption,
        onDismiss: _closePopover,
      ),
    );
    _popoverEntry = entry;
    _activePopoverDismissers.add(_closePopover);
    overlay.insert(entry);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final option = _currentOption;
    final active = _isAccentActive || _popoverOpen;
    final reduce = MediaQuery.disableAnimationsOf(context);

    final fg = !widget.enabled
        ? tokens.inkMuted.withValues(alpha: 0.55)
        : active
        ? tokens.accentAi
        : tokens.inkSecondary;
    final bg = !widget.enabled
        ? tokens.bgSubtle.withValues(alpha: 0.65)
        : active
        ? tokens.accentAiSoft
        : (_hovered ? tokens.bgActive : tokens.bgSubtle);
    final border = !widget.enabled
        ? tokens.borderSubtle.withValues(alpha: 0.65)
        : active
        ? tokens.accentAiBorder
        : (_hovered ? tokens.borderStrong : tokens.borderSubtle);

    final displayLabel =
        widget.prefixLabel != null && widget.prefixLabel!.isNotEmpty
        ? '${widget.prefixLabel} · ${option.label}'
        : option.label;
    final tooltipMessage =
        widget.tooltip ??
        '${widget.sheetTitle}：${option.label}（${option.description}）';

    final capsule = CompositedTransformTarget(
      link: _layerLink,
      child: Semantics(
        button: true,
        enabled: widget.enabled,
        label: '${widget.sheetTitle}：${option.label}',
        hint: option.description,
        child: Tooltip(
          message: tooltipMessage,
          waitDuration: const Duration(milliseconds: 240),
          child: MouseRegion(
            cursor: widget.enabled
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            onEnter: (_) {
              if (!_hovered) setState(() => _hovered = true);
            },
            onExit: (_) {
              if (_hovered) setState(() => _hovered = false);
            },
            child: Material(
              key: _anchorKey,
              color: Colors.transparent,
              child: InkWell(
                onTap: widget.enabled ? () => unawaited(_handleTap()) : null,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
                child: AnimatedContainer(
                  duration: reduce
                      ? Duration.zero
                      : DejavuMotion.micro(context),
                  curve: DejavuMotion.microCurve,
                  padding: EdgeInsets.symmetric(
                    horizontal: widget.compact ? 8 : 10,
                    vertical: widget.compact ? 4 : 5,
                  ),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(
                      DejavuThemeTokens.rPill,
                    ),
                    border: Border.all(color: border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      EditorialEffortBarsIcon(
                        level: option.level,
                        color: fg,
                        size: widget.compact ? 12.0 : 13.0,
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          displayLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.uiLabel.copyWith(
                            fontSize: widget.compact ? 11.5 : 12.0,
                            fontWeight: active
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: fg,
                            height: 1.15,
                          ),
                        ),
                      ),
                      const SizedBox(width: 3),
                      Icon(
                        _popoverOpen
                            ? FLucideIcons.chevronUp
                            : FLucideIcons.chevronDown,
                        size: 11.5,
                        color: fg,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return TactilePress(enabled: widget.enabled, child: capsule);
  }
}

class _EffortPopoverOverlay<T> extends StatefulWidget {
  const _EffortPopoverOverlay({
    required this.link,
    required this.openAbove,
    required this.horizontalOffset,
    required this.verticalGap,
    required this.width,
    required this.maxHeight,
    required this.title,
    required this.options,
    required this.selected,
    required this.onSelect,
    required this.onDismiss,
  });

  final LayerLink link;
  final bool openAbove;
  final double horizontalOffset;
  final double verticalGap;
  final double width;
  final double maxHeight;
  final String title;
  final List<EditorialEffortOption<T>> options;
  final T selected;
  final ValueChanged<T> onSelect;
  final VoidCallback onDismiss;

  @override
  State<_EffortPopoverOverlay<T>> createState() =>
      _EffortPopoverOverlayState<T>();
}

class _EffortPopoverOverlayState<T> extends State<_EffortPopoverOverlay<T>> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'effort_popover');

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    _focusNode.dispose();
    super.dispose();
  }

  bool _handleHardwareKey(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return false;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      widget.onDismiss();
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    final card = ClipRRect(
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.bgSurface,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
          border: Border.all(color: tokens.borderStrong),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: tokens.floatingShadowColor,
              blurRadius: tokens.isDark ? 24 : 18,
              offset: Offset(0, widget.openAbove ? -6 : 6),
            ),
          ],
        ),
        child: Stack(
          children: <Widget>[
            if (tokens.isDark)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 1,
                child: ColoredBox(color: tokens.floatingTopHighlight),
              ),
            Material(
              color: Colors.transparent,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: widget.width,
                  maxWidth: widget.width,
                  maxHeight: widget.maxHeight,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 9, 8, 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                widget.title,
                                style: type.microCaps.copyWith(
                                  color: tokens.accentAi,
                                  fontSize: 10,
                                ),
                              ),
                            ),
                            Text(
                              '仅作用于当前面板',
                              style: type.metaMono.copyWith(
                                fontSize: 10,
                                color: tokens.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Flexible(
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              for (
                                var i = 0;
                                i < widget.options.length;
                                i++
                              ) ...<Widget>[
                                if (i > 0) const SizedBox(height: 2),
                                _EffortOptionTile<T>(
                                  option: widget.options[i],
                                  selected:
                                      widget.options[i].value ==
                                      widget.selected,
                                  compact: true,
                                  onTap: () =>
                                      widget.onSelect(widget.options[i].value),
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
          ],
        ),
      ),
    );

    return Focus(
      focusNode: _focusNode,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape) {
          widget.onDismiss();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onDismiss,
            ),
          ),
          CompositedTransformFollower(
            link: widget.link,
            showWhenUnlinked: false,
            targetAnchor: widget.openAbove
                ? Alignment.topLeft
                : Alignment.bottomLeft,
            followerAnchor: widget.openAbove
                ? Alignment.bottomLeft
                : Alignment.topLeft,
            offset: Offset(
              widget.horizontalOffset,
              widget.openAbove ? -widget.verticalGap : widget.verticalGap,
            ),
            child: card,
          ),
        ],
      ),
    );
  }
}

class _EffortOptionTile<T> extends StatelessWidget {
  const _EffortOptionTile({
    required this.option,
    required this.selected,
    required this.onTap,
    this.compact = false,
  });

  final EditorialEffortOption<T> option;
  final bool selected;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final fg = selected ? tokens.accentAi : tokens.inkPrimary;

    return Semantics(
      selected: selected,
      button: true,
      label: '${option.label}，${option.speedHint}，${option.description}',
      child: Material(
        color: selected ? tokens.accentAiSoft : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          side: BorderSide(
            color: selected ? tokens.accentAiBorder : Colors.transparent,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 8 : 10,
              vertical: compact ? 7 : 9,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: EditorialEffortBarsIcon(
                    level: option.level,
                    color: selected ? tokens.accentAi : tokens.inkSecondary,
                    size: 13,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Wrap(
                        spacing: 6,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          Text(
                            option.label,
                            style: type.uiLabel.copyWith(
                              fontSize: compact ? 12.5 : 13.5,
                              fontWeight: selected
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: fg,
                            ),
                          ),
                          Text(
                            option.speedHint,
                            style: type.metaMono.copyWith(
                              fontSize: 10.5,
                              color: selected
                                  ? tokens.accentAi
                                  : tokens.inkMuted,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        option.description,
                        style: type.quoteBody.copyWith(
                          fontSize: compact ? 11.5 : 12.0,
                          color: tokens.inkSecondary,
                          height: 1.38,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 16,
                  child: selected
                      ? Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Icon(
                            FLucideIcons.check,
                            size: 14,
                            color: tokens.accentAi,
                          ),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
