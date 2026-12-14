import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:forui/forui.dart' show FLucideIcons;
import 'package:material_ui/material_ui.dart';
import 'layout_profile.dart';

import 'interaction_primitives.dart';
import 'primitives.dart' show EditorialButtonVariant;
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
  static bool get hasActivePopover => _EffortPopoverRegistry.hasActivePopover;

  /// Dismisses the topmost open desktop effort popover (used by global `Esc`
  /// peel-back before closing modals or the AI side pane).
  static bool dismissActivePopover() =>
      _EffortPopoverRegistry.dismissTopmostPopover();

  @override
  State<EditorialEffortSelector<T>> createState() =>
      _EditorialEffortSelectorState<T>();
}

/// Shared root-overlay registry for desktop effort popovers opened by
/// [EditorialEffortSelector], [EditorialEffortSplitButton], and
/// [EditorialEffortSplitSendButton].
abstract final class _EffortPopoverRegistry {
  static final List<VoidCallback> _activePopoverDismissers = <VoidCallback>[];

  static bool get hasActivePopover => _activePopoverDismissers.isNotEmpty;

  static void register(VoidCallback dismiss) {
    _activePopoverDismissers.add(dismiss);
  }

  static void unregister(VoidCallback dismiss) {
    _activePopoverDismissers.remove(dismiss);
  }

  static bool dismissTopmostPopover() {
    if (_activePopoverDismissers.isEmpty) return false;
    final dismiss = _activePopoverDismissers.last;
    dismiss();
    return true;
  }
}

/// Shared desktop anchored popover / mobile adaptive bottom sheet launcher used
/// by all reasoning-effort selectors and M1 split buttons.
mixin _EffortPopoverHostMixin<T, W extends StatefulWidget> on State<W> {
  final LayerLink _layerLink = LayerLink();
  final GlobalKey _anchorKey = GlobalKey();
  OverlayEntry? _popoverEntry;

  bool get _popoverOpen => _popoverEntry != null;

  T get _effortSelected;
  List<EditorialEffortOption<T>> get _effortOptions;
  ValueChanged<T> get _onEffortChanged;
  bool get _effortPickerEnabled;
  String get _effortSheetTitle;

  EditorialEffortOption<T> get _currentEffortOption =>
      _effortOptions.firstWhere(
        (o) => o.value == _effortSelected,
        orElse: () => _effortOptions.first,
      );

  bool _isExplicitEffortAccent(bool highlighted) {
    if (highlighted) return true;
    final level = _currentEffortOption.level;
    return level == EditorialEffortLevel.low ||
        level == EditorialEffortLevel.medium ||
        level == EditorialEffortLevel.high;
  }

  void _closeEffortPopover({bool notify = true}) {
    final entry = _popoverEntry;
    if (entry == null) return;
    _popoverEntry = null;
    _EffortPopoverRegistry.unregister(_closeEffortPopover);
    entry.remove();
    if (notify && mounted) {
      setState(() {});
    }
  }

  void _selectEffortOption(T value) {
    _closeEffortPopover();
    unawaited(HapticFeedback.selectionClick());
    if (value != _effortSelected) {
      _onEffortChanged(value);
    }
  }

  Future<void> _handleEffortTap() async {
    if (!_effortPickerEnabled || _effortOptions.isEmpty) return;
    unawaited(HapticFeedback.selectionClick());
    if (_popoverOpen) {
      _closeEffortPopover();
      return;
    }

    final profile = DejavuLayoutProfile.of(context);
    final useAnchoredPopover =
        profile.usesMasterDetail && !profile.prefersFullscreenCompactModals;
    if (!useAnchoredPopover) {
      await _openCompactEffortSheet();
      return;
    }
    _openDesktopEffortPopover();
  }

  Future<void> _openCompactEffortSheet() async {
    final picked = await showEditorialAdaptiveSheet<T>(
      context: context,
      builder: (ctx, isDialog) => EditorialSheetContainer(
        title: _effortSheetTitle,
        subtitle: '仅影响当前任务面板，不改动全局默认设置',
        isDialog: isDialog,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Flexible(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (var i = 0; i < _effortOptions.length; i++) ...<Widget>[
                  if (i > 0) const SizedBox(height: 4),
                  _EffortOptionTile<T>(
                    option: _effortOptions[i],
                    selected: _effortOptions[i].value == _effortSelected,
                    onTap: () => Navigator.of(ctx).pop(_effortOptions[i].value),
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
      if (picked != _effortSelected) {
        _onEffortChanged(picked);
      }
    }
  }

  void _openDesktopEffortPopover() {
    final overlay = Overlay.of(context, rootOverlay: true);
    final anchorBox =
        _anchorKey.currentContext?.findRenderObject() as RenderBox?;
    if (anchorBox == null || !anchorBox.hasSize) {
      unawaited(_openCompactEffortSheet());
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
        title: _effortSheetTitle,
        options: _effortOptions,
        selected: _effortSelected,
        onSelect: _selectEffortOption,
        onDismiss: _closeEffortPopover,
      ),
    );
    _popoverEntry = entry;
    _EffortPopoverRegistry.register(_closeEffortPopover);
    overlay.insert(entry);
    setState(() {});
  }
}

class _EditorialEffortSelectorState<T> extends State<EditorialEffortSelector<T>>
    with _EffortPopoverHostMixin<T, EditorialEffortSelector<T>> {
  bool _hovered = false;

  @override
  T get _effortSelected => widget.selected;

  @override
  List<EditorialEffortOption<T>> get _effortOptions => widget.options;

  @override
  ValueChanged<T> get _onEffortChanged => widget.onChanged;

  @override
  bool get _effortPickerEnabled => widget.enabled;

  @override
  String get _effortSheetTitle => widget.sheetTitle;

  @override
  void didUpdateWidget(covariant EditorialEffortSelector<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _popoverOpen) {
      _closeEffortPopover();
    }
  }

  @override
  void dispose() {
    _closeEffortPopover(notify: false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final option = _currentEffortOption;
    final active = _isExplicitEffortAccent(widget.highlighted) || _popoverOpen;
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
                onTap: widget.enabled
                    ? () => unawaited(_handleEffortTap())
                    : null,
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

/// M1 Paper-Well Inlay split action button (`[effort well] | [execute]`).
///
/// Unified under a single `1px` outer border (`rSm = 8px`), separating the
/// left recessed paper-well reasoning-effort selector from the right primary
/// execution trigger. Supports [EditorialButtonVariant.ai] (solid `accentAi`
/// trigger) and [EditorialButtonVariant.subtle] (quiet `bgSubtle` trigger).
/// When [effortEnabled] is true while [actionEnabled] is false (e.g. an empty
/// brief form), the left effort well stays crisp and interactive while only
/// the right execution trigger is dimmed and disabled.
class EditorialEffortSplitButton<T> extends StatefulWidget {
  const EditorialEffortSplitButton({
    required this.selected,
    required this.options,
    required this.onEffortChanged,
    required this.label,
    required this.onPressed,
    this.icon,
    this.variant = EditorialButtonVariant.ai,
    this.compact = false,
    this.highlighted = false,
    this.effortEnabled = true,
    bool? actionEnabled,
    this.effortKey,
    this.actionKey,
    this.sheetTitle = '思考深度',
    this.effortTooltip,
    super.key,
  }) : actionEnabled = actionEnabled ?? onPressed != null;

  final T selected;
  final List<EditorialEffortOption<T>> options;
  final ValueChanged<T> onEffortChanged;
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final EditorialButtonVariant variant;
  final bool compact;
  final bool highlighted;
  final bool effortEnabled;
  final bool actionEnabled;
  final Key? effortKey;
  final Key? actionKey;
  final String sheetTitle;
  final String? effortTooltip;

  @override
  State<EditorialEffortSplitButton<T>> createState() =>
      _EditorialEffortSplitButtonState<T>();
}

class _EditorialEffortSplitButtonState<T>
    extends State<EditorialEffortSplitButton<T>>
    with _EffortPopoverHostMixin<T, EditorialEffortSplitButton<T>> {
  @override
  T get _effortSelected => widget.selected;

  @override
  List<EditorialEffortOption<T>> get _effortOptions => widget.options;

  @override
  ValueChanged<T> get _onEffortChanged => widget.onEffortChanged;

  @override
  bool get _effortPickerEnabled => widget.effortEnabled;

  @override
  String get _effortSheetTitle => widget.sheetTitle;

  @override
  void didUpdateWidget(covariant EditorialEffortSplitButton<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.effortEnabled && _popoverOpen) {
      _closeEffortPopover();
    }
  }

  @override
  void dispose() {
    _closeEffortPopover(notify: false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final option = _currentEffortOption;
    final isSubtle = widget.variant == EditorialButtonVariant.subtle;
    final accentActive =
        _isExplicitEffortAccent(widget.highlighted) || _popoverOpen;

    final canTriggerAction = widget.actionEnabled && widget.onPressed != null;
    final wholeDisabled = !widget.effortEnabled && !canTriggerAction;
    final actionOnlyDisabled = widget.effortEnabled && !canTriggerAction;

    final outerBorderColor = isSubtle ? tokens.borderStrong : tokens.accentAi;
    final dividerColor = isSubtle
        ? tokens.borderStrong
        : tokens.accentAi.withValues(alpha: 0.35);

    final effortBg = tokens.bgSurface;
    final effortFg = accentActive ? tokens.accentAi : tokens.inkSecondary;
    final effortHover = isSubtle ? tokens.bgSubtle : tokens.accentAiSoft;
    final effortSplash = isSubtle
        ? tokens.inkPrimary.withValues(alpha: tokens.isDark ? 0.10 : 0.06)
        : tokens.accentAi.withValues(alpha: tokens.isDark ? 0.20 : 0.14);

    final actionBg = isSubtle ? tokens.bgSubtle : tokens.accentAi;
    final actionFg = isSubtle ? tokens.inkPrimary : tokens.inkOnAccent;
    final actionHover = isSubtle
        ? tokens.bgActive
        : tokens.inkOnAccent.withValues(alpha: 0.12);
    final actionSplash = isSubtle
        ? tokens.inkPrimary.withValues(alpha: tokens.isDark ? 0.14 : 0.09)
        : tokens.inkOnAccent.withValues(alpha: 0.20);

    final tooltipMessage =
        widget.effortTooltip ??
        '${widget.sheetTitle}：${option.label}（${option.description}）';

    const outerRadius = DejavuThemeTokens.rSm;
    const innerRadius = Radius.circular(outerRadius - 1);
    final verticalPad = widget.compact ? 5.5 : 8.5;

    final effortSegment = Semantics(
      button: true,
      enabled: widget.effortEnabled,
      label: '${widget.sheetTitle}：${option.label}',
      hint: option.description,
      child: Tooltip(
        message: tooltipMessage,
        waitDuration: const Duration(milliseconds: 240),
        child: Material(
          color: effortBg,
          borderRadius: const BorderRadius.horizontal(left: innerRadius),
          child: InkWell(
            key: widget.effortKey,
            onTap: widget.effortEnabled
                ? () => unawaited(_handleEffortTap())
                : null,
            hoverColor: effortHover,
            splashColor: effortSplash,
            borderRadius: const BorderRadius.horizontal(left: innerRadius),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 34),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: widget.compact ? 8 : 10,
                  vertical: verticalPad,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    EditorialEffortBarsIcon(
                      level: option.level,
                      color: effortFg,
                      size: widget.compact ? 11.5 : 13.0,
                    ),
                    const SizedBox(width: 4.5),
                    Flexible(
                      child: Text(
                        option.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.uiLabel.copyWith(
                          fontSize: widget.compact ? 11.5 : 12.5,
                          fontWeight: accentActive
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: effortFg,
                          height: 1.2,
                        ),
                      ),
                    ),
                    const SizedBox(width: 2.5),
                    Icon(
                      _popoverOpen
                          ? FLucideIcons.chevronUp
                          : FLucideIcons.chevronDown,
                      size: 11.5,
                      color: effortFg,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    Widget actionSegment = Semantics(
      button: true,
      enabled: canTriggerAction,
      label: widget.label,
      child: Material(
        color: actionBg,
        borderRadius: const BorderRadius.horizontal(right: innerRadius),
        child: InkWell(
          key: widget.actionKey,
          onTap: canTriggerAction
              ? () {
                  unawaited(HapticFeedback.lightImpact());
                  widget.onPressed?.call();
                }
              : null,
          hoverColor: actionHover,
          splashColor: actionSplash,
          borderRadius: const BorderRadius.horizontal(right: innerRadius),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: widget.compact ? 10 : 14,
              vertical: verticalPad,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                if (widget.icon != null) ...<Widget>[
                  Icon(
                    widget.icon,
                    size: widget.compact ? 13 : 15,
                    color: actionFg,
                  ),
                  const SizedBox(width: 5.5),
                ],
                Flexible(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.uiLabel.copyWith(
                      color: actionFg,
                      fontSize: widget.compact ? 12 : 13,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (actionOnlyDisabled) {
      actionSegment = Opacity(opacity: 0.45, child: actionSegment);
    }

    final splitBody = CompositedTransformTarget(
      link: _layerLink,
      child: Container(
        key: _anchorKey,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(outerRadius),
          border: Border.all(color: outerBorderColor),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(outerRadius - 1),
          child: IntrinsicHeight(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Flexible(flex: 0, child: effortSegment),
                Container(width: 1, color: dividerColor),
                Flexible(child: actionSegment),
              ],
            ),
          ),
        ),
      ),
    );

    return TactilePress(
      enabled: !wholeDisabled,
      child: Opacity(opacity: wholeDisabled ? 0.50 : 1.0, child: splitBody),
    );
  }
}

/// M1 Paper-Well Inlay composer split send button (`[effort well] | [↑]`),
/// morphing in-place via `AnimatedSwitcher(140ms)` into a compact `[■ 停止]`
/// pill while [generating] is true.
///
/// - **Empty idle (`!canSend && !generating`)**: `borderStrong` outline,
///   left effort well stays 100% interactive on `bgSurface`, right `↑` stays
///   quietly disabled on `bgSubtle` with `inkMuted`.
/// - **Ready (`canSend && !generating`)**: smoothly transitions (`140ms`) to
///   `accentAi` outline, `accentAi @ 35%` seam, crisp `bgSurface` left well,
///   and lit solid `accentAi` + `inkOnAccent` right `↑` trigger.
/// - **Generating (`generating == true`)**: morphs in-place to compact
///   `semanticDanger` + `inkOnAccent` `[■ 停止]` pill preserving [stopKey].
class EditorialEffortSplitSendButton<T> extends StatefulWidget {
  const EditorialEffortSplitSendButton({
    required this.selected,
    required this.options,
    required this.onEffortChanged,
    required this.canSend,
    required this.generating,
    required this.onSend,
    required this.onStop,
    this.highlighted = false,
    this.compact = true,
    this.effortKey,
    this.sendKey,
    this.stopKey,
    this.sheetTitle = '思考深度',
    this.effortTooltip,
    this.sendTooltip = '发送',
    super.key,
  });

  final T selected;
  final List<EditorialEffortOption<T>> options;
  final ValueChanged<T> onEffortChanged;
  final bool canSend;
  final bool generating;
  final VoidCallback onSend;
  final VoidCallback onStop;
  final bool highlighted;
  final bool compact;
  final Key? effortKey;
  final Key? sendKey;
  final Key? stopKey;
  final String sheetTitle;
  final String? effortTooltip;
  final String sendTooltip;

  @override
  State<EditorialEffortSplitSendButton<T>> createState() =>
      _EditorialEffortSplitSendButtonState<T>();
}

class _EditorialEffortSplitSendButtonState<T>
    extends State<EditorialEffortSplitSendButton<T>>
    with _EffortPopoverHostMixin<T, EditorialEffortSplitSendButton<T>> {
  @override
  T get _effortSelected => widget.selected;

  @override
  List<EditorialEffortOption<T>> get _effortOptions => widget.options;

  @override
  ValueChanged<T> get _onEffortChanged => widget.onEffortChanged;

  @override
  bool get _effortPickerEnabled => !widget.generating;

  @override
  String get _effortSheetTitle => widget.sheetTitle;

  @override
  void didUpdateWidget(covariant EditorialEffortSplitSendButton<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.generating && _popoverOpen) {
      _closeEffortPopover();
    }
  }

  @override
  void dispose() {
    _closeEffortPopover(notify: false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final morphDuration = reduce
        ? Duration.zero
        : const Duration(milliseconds: 140);

    final Widget activeChild;
    if (widget.generating) {
      activeChild = TactilePress(
        key: const ValueKey<String>('split_send_stop_mode'),
        child: Semantics(
          button: true,
          label: '停止生成',
          child: Material(
            color: tokens.semanticDanger,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
            child: InkWell(
              key: widget.stopKey,
              onTap: () {
                unawaited(HapticFeedback.lightImpact());
                widget.onStop();
              },
              hoverColor: tokens.inkOnAccent.withValues(alpha: 0.12),
              splashColor: tokens.inkOnAccent.withValues(alpha: 0.20),
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 31),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 5,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        FLucideIcons.square,
                        size: 11,
                        color: tokens.inkOnAccent,
                      ),
                      const SizedBox(width: 4.5),
                      Text(
                        '停止',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.uiLabel.copyWith(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkOnAccent,
                          height: 1.15,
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
    } else {
      final option = _currentEffortOption;
      final ready = widget.canSend;
      final accentActive =
          _isExplicitEffortAccent(widget.highlighted) || _popoverOpen;

      final borderColor = ready ? tokens.accentAi : tokens.borderStrong;
      final dividerColor = ready
          ? tokens.accentAi.withValues(alpha: 0.35)
          : tokens.borderSubtle;
      final effortFg = accentActive ? tokens.accentAi : tokens.inkSecondary;
      final effortHover = ready ? tokens.accentAiSoft : tokens.bgSubtle;
      final sendBg = ready ? tokens.accentAi : tokens.bgSubtle;
      final sendFg = ready ? tokens.inkOnAccent : tokens.inkMuted;
      final tooltipMessage =
          widget.effortTooltip ??
          '${widget.sheetTitle}：${option.label}（${option.description}）';

      const pillRadius = Radius.circular(DejavuThemeTokens.rPill);

      activeChild = TactilePress(
        key: const ValueKey<String>('split_send_idle_or_ready_mode'),
        child: CompositedTransformTarget(
          link: _layerLink,
          child: AnimatedContainer(
            key: _anchorKey,
            duration: morphDuration,
            curve: DejavuMotion.microCurve,
            constraints: const BoxConstraints(minHeight: 31),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
              border: Border.all(color: borderColor),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
              child: IntrinsicHeight(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Flexible(
                      child: Semantics(
                        button: true,
                        enabled: true,
                        label: '${widget.sheetTitle}：${option.label}',
                        hint: option.description,
                        child: Tooltip(
                          message: tooltipMessage,
                          waitDuration: const Duration(milliseconds: 240),
                          child: Material(
                            color: tokens.bgSurface,
                            borderRadius: const BorderRadius.horizontal(
                              left: pillRadius,
                            ),
                            child: InkWell(
                              key: widget.effortKey,
                              onTap: () => unawaited(_handleEffortTap()),
                              hoverColor: effortHover,
                              splashColor: tokens.accentAi.withValues(
                                alpha: tokens.isDark ? 0.18 : 0.12,
                              ),
                              borderRadius: const BorderRadius.horizontal(
                                left: pillRadius,
                              ),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minWidth: 34),
                                child: Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: widget.compact ? 8 : 9,
                                    vertical: 5,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      EditorialEffortBarsIcon(
                                        level: option.level,
                                        color: effortFg,
                                        size: 11.5,
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          option.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: type.uiLabel.copyWith(
                                            fontSize: 11.5,
                                            fontWeight: accentActive
                                                ? FontWeight.w600
                                                : FontWeight.w500,
                                            color: effortFg,
                                            height: 1.15,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 2),
                                      Icon(
                                        _popoverOpen
                                            ? FLucideIcons.chevronUp
                                            : FLucideIcons.chevronDown,
                                        size: 11,
                                        color: effortFg,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    AnimatedContainer(
                      duration: morphDuration,
                      curve: DejavuMotion.microCurve,
                      width: 1,
                      color: dividerColor,
                    ),
                    Semantics(
                      button: true,
                      enabled: ready,
                      label: widget.sendTooltip,
                      child: Tooltip(
                        message: widget.sendTooltip,
                        waitDuration: const Duration(milliseconds: 280),
                        child: AnimatedContainer(
                          duration: morphDuration,
                          curve: DejavuMotion.microCurve,
                          width: 34,
                          color: sendBg,
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              key: widget.sendKey,
                              onTap: ready
                                  ? () {
                                      unawaited(HapticFeedback.lightImpact());
                                      widget.onSend();
                                    }
                                  : null,
                              hoverColor: ready
                                  ? tokens.inkOnAccent.withValues(alpha: 0.12)
                                  : Colors.transparent,
                              splashColor: ready
                                  ? tokens.inkOnAccent.withValues(alpha: 0.20)
                                  : Colors.transparent,
                              borderRadius: const BorderRadius.horizontal(
                                right: pillRadius,
                              ),
                              child: Center(
                                child: Icon(
                                  FLucideIcons.arrowUp,
                                  size: 15,
                                  color: sendFg,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return AnimatedSwitcher(
      duration: morphDuration,
      switchInCurve: DejavuMotion.microCurve,
      switchOutCurve: DejavuMotion.microCurve,
      child: activeChild,
    );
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
