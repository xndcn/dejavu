import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:forui/forui.dart' show FLucideIcons;
import 'package:material_ui/material_ui.dart';

import 'primitives.dart';
import 'tokens.dart';
import 'layout_profile.dart';
import 'typography.dart';

/// Restrained tactile scale feedback (`0.982`) on pointer press without stealing
/// gestures from child [InkWell] or [GestureDetector] widgets.
class TactilePress extends StatefulWidget {
  const TactilePress({
    required this.child,
    super.key,
    this.enabled = true,
    this.pressedScale = 0.982,
  });

  final Widget child;
  final bool enabled;
  final double pressedScale;

  @override
  State<TactilePress> createState() => _TactilePressState();
}

class _TactilePressState extends State<TactilePress> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (!widget.enabled || _pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (reduce || !widget.enabled) {
      return widget.child;
    }

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: DejavuMotion.micro(context),
        curve: DejavuMotion.microCurve,
        child: widget.child,
      ),
    );
  }
}

/// Architectural sheet / desktop popover container with precision drag handle
/// on mobile, elevated card framing on desktop, dark 1px top specular
/// highlight, and SafeArea protection.
class EditorialSheetContainer extends StatelessWidget {
  const EditorialSheetContainer({
    required this.child,
    super.key,
    this.title,
    this.subtitle,
    this.trailing,
    this.isDialog = false,
    this.padding = const EdgeInsets.fromLTRB(20, 10, 20, 18),
    this.dialogPadding,
  });

  final Widget child;
  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final bool isDialog;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? dialogPadding;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final radius = isDialog
        ? BorderRadius.circular(DejavuThemeTokens.rLg)
        : const BorderRadius.vertical(
            top: Radius.circular(DejavuThemeTokens.rLg),
          );

    return ClipRRect(
      borderRadius: radius,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.bgSurface,
          borderRadius: radius,
          border: isDialog
              ? Border.all(
                  color: tokens.isDark
                      ? tokens.borderStrong
                      : tokens.borderSubtle,
                )
              : Border(
                  top: BorderSide(
                    color: tokens.isDark
                        ? tokens.borderStrong
                        : tokens.borderSubtle,
                  ),
                ),
          boxShadow: isDialog
              ? <BoxShadow>[
                  BoxShadow(
                    color: tokens.floatingShadowColor,
                    blurRadius: tokens.isDark ? 32 : 24,
                    offset: const Offset(0, 10),
                  ),
                ]
              : null,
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
            SafeArea(
              top: false,
              bottom: !isDialog,
              child: Padding(
                padding: isDialog
                    ? (dialogPadding ??
                          const EdgeInsets.fromLTRB(22, 18, 22, 20))
                    : padding,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (!isDialog)
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 14),
                          decoration: BoxDecoration(
                            color: tokens.borderStrong,
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rPill,
                            ),
                          ),
                        ),
                      ),
                    if (title != null) ...<Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  title!,
                                  style: type.sectionHeading.copyWith(
                                    fontSize: 16,
                                  ),
                                ),
                                if (subtitle != null &&
                                    subtitle!.isNotEmpty) ...<Widget>[
                                  const SizedBox(height: 2),
                                  Text(
                                    subtitle!,
                                    style: type.metaMono.copyWith(
                                      color: tokens.inkMuted,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          ?trailing,
                          if (isDialog) ...<Widget>[
                            const SizedBox(width: 4),
                            IconButton(
                              tooltip: '关闭 (Esc)',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => Navigator.of(context).maybePop(),
                              icon: Icon(
                                FLucideIcons.x,
                                size: 17,
                                color: tokens.inkSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 14),
                    ],
                    child,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Presents a sleek centered popover [Dialog] (`maxWidth`) on wide viewports
/// (`usesMasterDetail`), and a native [showModalBottomSheet] on compact screens.
/// On short viewports, tightens vertical inset padding and constrains height
/// inside [SafeArea] so bottom actions never clip.
Future<T?> showEditorialAdaptiveSheet<T>({
  required BuildContext context,
  required Widget Function(BuildContext context, bool isDialog) builder,
  double desktopMaxWidth = 440,
}) {
  final profile = DejavuLayoutProfile.of(context);
  if (profile.usesMasterDetail) {
    final insetV = profile.isShortViewport ? 12.0 : 32.0;
    return showDialog<T>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.36),
      builder: (ctx) {
        final dialog = Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding: EdgeInsets.symmetric(horizontal: 24, vertical: insetV),
          child: LayoutBuilder(
            builder: (layoutCtx, constraints) => ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: desktopMaxWidth,
                maxHeight: constraints.maxHeight,
              ),
              child: builder(layoutCtx, true),
            ),
          ),
        );
        return profile.isShortViewport ? SafeArea(child: dialog) : dialog;
      },
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) => builder(ctx, false),
  );
}

/// Non-interactive bottom gradient veil so scrolling editorial prose dissolves
/// gracefully beneath floating navigation pills instead of colliding sharply.
class BottomChromeScrim extends StatelessWidget {
  const BottomChromeScrim({super.key, this.height = 88});

  final double height;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return IgnorePointer(
      child: Container(
        height: height + bottomInset,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const <double>[0.0, 0.45, 0.82, 1.0],
            colors: <Color>[
              tokens.bgCanvas.withValues(alpha: 0.0),
              tokens.bgCanvas.withValues(alpha: 0.72),
              tokens.bgCanvas.withValues(alpha: 0.94),
              tokens.bgCanvas,
            ],
          ),
        ),
      ),
    );
  }
}

/// Shared rhythm selector for the reader sheet and appearance settings.
class EditorialReadingRhythmControl extends StatelessWidget {
  const EditorialReadingRhythmControl({
    required this.selected,
    required this.onChanged,
    super.key,
  });

  final DejavuReadingRhythm selected;
  final ValueChanged<DejavuReadingRhythm> onChanged;

  @override
  Widget build(BuildContext context) {
    final type = DejavuTypography.of(context);
    final tokens = DejavuThemeTokens.of(context);
    const levels = DejavuReadingRhythm.values;
    final last = levels.length - 1;
    final index = selected.index;
    String announce(int i) =>
        '第 ${i + 1} 档，共 ${levels.length} 档，${levels[i].label}';
    // A drag may cross several ticks before the parent rebuilds.
    var lastReported = index;
    void select(int next) {
      if (next == lastReported) return;
      lastReported = next;
      HapticFeedback.selectionClick();
      onChanged(levels[next]);
    }

    final decrease = index > 0 ? () => select(index - 1) : null;
    final increase = index < last ? () => select(index + 1) : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('排版节奏', style: type.uiLabel)),
            Text(
              selected.label,
              style: type.uiLabel.copyWith(color: tokens.inkSecondary),
            ),
            const SizedBox(width: 8),
            Text(
              '${selected.bodyHeight.toStringAsFixed(2)}×',
              style: type.metaMono.copyWith(color: tokens.accentPrimary),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            EditorialButton(
              label: '收紧',
              compact: true,
              variant: EditorialButtonVariant.subtle,
              onPressed: decrease,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Semantics(
                slider: true,
                label: '排版节奏',
                value: announce(index),
                onDecrease: decrease,
                decreasedValue: index > 0 ? announce(index - 1) : null,
                onIncrease: increase,
                increasedValue: index < last ? announce(index + 1) : null,
                child: EditorialRulerSlider(
                  steps: last,
                  value: index / last,
                  onChanged: (fraction) => select((fraction * last).round()),
                ),
              ),
            ),
            const SizedBox(width: 10),
            EditorialButton(
              label: '放宽',
              compact: true,
              variant: EditorialButtonVariant.subtle,
              onPressed: increase,
            ),
          ],
        ),
      ],
    );
  }
}

/// Segment descriptor for [EditorialSegmentedControl].
@immutable
class EditorialSegment<T> {
  const EditorialSegment({
    required this.value,
    required this.label,
    this.icon,
    this.enabled = true,
  });

  final T value;
  final String label;
  final IconData? icon;
  final bool enabled;
}

/// Smooth sliding-thumb editorial segmented control with zero clipping on narrow viewports.
class EditorialSegmentedControl<T> extends StatelessWidget {
  const EditorialSegmentedControl({
    required this.segments,
    required this.selected,
    required this.onChanged,
    super.key,
    this.activeColor,
    this.compact = false,
    this.maxLabelLines = 1,
  });

  final List<EditorialSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;
  final Color? activeColor;
  final bool compact;
  final int maxLabelLines;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final selectedIndex = segments
        .indexWhere((s) => s.value == selected)
        .clamp(0, segments.length - 1);
    final lineSize = compact ? 12.0 : 12.5;
    final baseHeight = compact ? 32.0 : 36.0;
    final scaledHeight =
        12 +
        MediaQuery.textScalerOf(context).scale(lineSize) * 1.3 * maxLabelLines;
    final height = math.max(baseHeight, scaledHeight);

    return Container(
      height: height,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: tokens.bgSubtle,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm + 2),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final count = segments.length;
          final slotWidth = count == 0 ? 0.0 : constraints.maxWidth / count;
          return Stack(
            children: <Widget>[
              if (count > 0)
                AnimatedPositioned(
                  duration: DejavuMotion.standard(context),
                  curve: DejavuMotion.standardCurve,
                  left: selectedIndex * slotWidth,
                  top: 0,
                  bottom: 0,
                  width: slotWidth,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: tokens.bgSurface,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rSm,
                      ),
                      border: Border.all(color: tokens.borderSubtle),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: tokens.floatingShadowColor,
                          blurRadius: 6,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                ),
              Row(
                children: <Widget>[
                  for (final seg in segments)
                    Expanded(
                      child: Semantics(
                        container: true,
                        button: true,
                        inMutuallyExclusiveGroup: true,
                        selected: seg.value == selected,
                        enabled: seg.enabled,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: seg.enabled
                              ? () {
                                  if (seg.value != selected) {
                                    HapticFeedback.selectionClick();
                                    onChanged(seg.value);
                                  }
                                }
                              : null,
                          child: Center(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                if (seg.icon != null) ...<Widget>[
                                  Icon(
                                    seg.icon,
                                    size: compact ? 12 : 13.5,
                                    color: seg.value == selected
                                        ? (activeColor ?? tokens.inkPrimary)
                                        : tokens.inkMuted,
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Flexible(
                                  child: Text(
                                    seg.label,
                                    maxLines: maxLabelLines,
                                    textAlign: TextAlign.center,
                                    overflow: TextOverflow.ellipsis,
                                    style: type.uiLabel.copyWith(
                                      fontSize: compact ? 12 : 12.5,
                                      fontWeight: seg.value == selected
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: seg.value == selected
                                          ? (activeColor ?? tokens.inkPrimary)
                                          : seg.enabled
                                          ? tokens.inkSecondary
                                          : tokens.inkMuted.withValues(
                                              alpha: .55,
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
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Configuration for one horizontal swipe side on [SwipeActionTile].
@immutable
class SwipeActionConfig {
  const SwipeActionConfig({
    required this.icon,
    required this.label,
    required this.accentColor,
    required this.onTriggered,
  });

  final IconData icon;
  final String label;
  final Color accentColor;
  final VoidCallback onTriggered;
}

/// Apollo/Readwise-style fluid horizontal swipe gesture wrapper with
/// spring-damped rubber-band resistance, progressive reveal, and haptic detent.
class SwipeActionTile extends StatefulWidget {
  const SwipeActionTile({
    required this.child,
    super.key,
    this.startAction,
    this.endAction,
    this.enabled = true,
    this.threshold = 72,
    this.maxExtent = 112,
  });

  final Widget child;

  /// Revealed when swiping left-to-right (start -> end).
  final SwipeActionConfig? startAction;

  /// Revealed when swiping right-to-left (end -> start).
  final SwipeActionConfig? endAction;

  final bool enabled;
  final double threshold;
  final double maxExtent;

  @override
  State<SwipeActionTile> createState() => _SwipeActionTileState();
}

class _SwipeActionTileState extends State<SwipeActionTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _snapController;
  Animation<double>? _snapAnimation;
  double _dragExtent = 0;
  bool _crossedDetent = false;

  @override
  void initState() {
    super.initState();
    _snapController =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 220),
        )..addListener(() {
          if (_snapAnimation != null) {
            setState(() => _dragExtent = _snapAnimation!.value);
          }
        });
  }

  @override
  void dispose() {
    _snapController.dispose();
    super.dispose();
  }

  void _onDragStart(DragStartDetails details) {
    _snapController.stop();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    final delta = details.primaryDelta ?? 0;
    var next = _dragExtent + delta;

    // Prevent dragging in directions without a configured action.
    if (next > 0 && widget.startAction == null) next = 0;
    if (next < 0 && widget.endAction == null) next = 0;

    // Apply soft rubber-band resistance past the detent threshold.
    final absNext = next.abs();
    if (absNext > widget.threshold) {
      final overflow = absNext - widget.threshold;
      final damped = widget.threshold + overflow * 0.38;
      next = next.sign * damped.clamp(0.0, widget.maxExtent);
    }

    final crossedNow = next.abs() >= widget.threshold;
    if (crossedNow != _crossedDetent) {
      _crossedDetent = crossedNow;
      HapticFeedback.selectionClick();
    }

    setState(() => _dragExtent = next);
  }

  void _onDragEnd(DragEndDetails details) {
    SwipeActionConfig? triggered;
    if (_dragExtent >= widget.threshold && widget.startAction != null) {
      triggered = widget.startAction;
    } else if (_dragExtent <= -widget.threshold && widget.endAction != null) {
      triggered = widget.endAction;
    }

    _snapBack();

    if (triggered != null) {
      HapticFeedback.lightImpact();
      triggered.onTriggered();
    }
  }

  void _snapBack() {
    _crossedDetent = false;
    if (_dragExtent == 0 || _snapController.isAnimating) return;
    _snapAnimation = _snapController.drive(
      Tween<double>(
        begin: _dragExtent,
        end: 0,
      ).chain(CurveTween(curve: Curves.easeOutCubic)),
    );
    _snapController.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled ||
        (widget.startAction == null && widget.endAction == null)) {
      return widget.child;
    }

    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final isStart = _dragExtent > 0;
    final active = isStart ? widget.startAction : widget.endAction;
    final progress = (_dragExtent.abs() / widget.threshold).clamp(0.0, 1.0);
    final armed = _dragExtent.abs() >= widget.threshold;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: _onDragStart,
      onHorizontalDragUpdate: _onDragUpdate,
      onHorizontalDragEnd: _onDragEnd,
      onHorizontalDragCancel: _snapBack,
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: <Widget>[
          if (_dragExtent != 0 && active != null)
            Positioned.fill(
              child: ColoredBox(
                color: active.accentColor.withValues(
                  alpha: armed
                      ? (tokens.isDark ? 0.24 : 0.16)
                      : (tokens.isDark ? 0.10 : 0.07) * progress,
                ),
                child: Align(
                  alignment: isStart
                      ? Alignment.centerLeft
                      : Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Opacity(
                      opacity: (0.35 + progress * 0.65).clamp(0.0, 1.0),
                      child: Transform.scale(
                        scale: 0.84 + progress * 0.18,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            if (isStart) ...<Widget>[
                              Icon(
                                active.icon,
                                size: 17,
                                color: active.accentColor,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                active.label,
                                style: type.uiLabel.copyWith(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: active.accentColor,
                                ),
                              ),
                            ] else ...<Widget>[
                              Text(
                                active.label,
                                style: type.uiLabel.copyWith(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: active.accentColor,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(
                                active.icon,
                                size: 17,
                                color: active.accentColor,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Transform.translate(
            offset: Offset(_dragExtent, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

/// Keep dot-separated phrases together when an action needs a second line.
class EditorialPillLabel extends StatelessWidget {
  const EditorialPillLabel(
    this.label, {
    required this.color,
    this.align = TextAlign.start,
    super.key,
  });

  final String label;
  final Color color;
  final TextAlign align;

  @override
  Widget build(BuildContext context) {
    final style = DejavuTypography.of(context).uiLabel.copyWith(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: color,
    );
    Widget text(String value) =>
        Text(value, style: style, textAlign: align, semanticsLabel: label);

    const separator = ' · ';
    if (!label.contains(separator)) return text(label);
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        );
        bool fits(String value) {
          painter.text = TextSpan(text: value, style: style);
          painter.layout(maxWidth: constraints.maxWidth);
          return !painter.didExceedMaxLines;
        }

        try {
          if (fits(label)) return text(label);
          final parts = label.split(separator);
          for (var i = parts.length - 1; i > 0; i--) {
            final first = parts.take(i).join(separator);
            final second = parts.skip(i).join(separator);
            if (fits(first) && fits(second)) return text('$first\n$second');
          }
          return text(parts.join('\n'));
        } finally {
          painter.dispose();
        }
      },
    );
  }
}

class EditorialPillDismissButton extends StatelessWidget {
  const EditorialPillDismissButton({required this.onDismiss, super.key});

  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 40,
    child: IconButton(
      tooltip: '关闭提示',
      padding: EdgeInsets.zero,
      onPressed: onDismiss,
      icon: Icon(
        FLucideIcons.x,
        size: 14,
        color: DejavuThemeTokens.of(context).inkMuted,
      ),
    ),
  );
}

/// Refined elevated editorial action pill used for non-disruptive feed updates,
/// reader jump-back return context, and AI quick-return affordances.
class EditorialFloatingPill extends StatelessWidget {
  const EditorialFloatingPill({
    required this.label,
    required this.onTap,
    super.key,
    this.icon,
    this.accentColor,
    this.onDismiss,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? accentColor;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final accent = accentColor ?? tokens.accentPrimary;

    return TactilePress(
      child: DejavuSurface(
        elevated: true,
        borderRadius: DejavuThemeTokens.rPill,
        borderColor: accent.withValues(alpha: 0.40),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
            child: Padding(
              padding: EdgeInsets.only(
                left: 14,
                right: onDismiss == null ? 14 : 0,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    Icon(icon, size: 14, color: accent),
                    const SizedBox(width: 7),
                  ],
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: EditorialPillLabel(
                        label,
                        color: tokens.inkPrimary,
                        align: TextAlign.center,
                      ),
                    ),
                  ),
                  if (onDismiss != null)
                    EditorialPillDismissButton(onDismiss: onDismiss!),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Precision architectural pill switch replacing raw Material [Switch].
class EditorialSwitch extends StatelessWidget {
  const EditorialSwitch({
    required this.value,
    required this.onChanged,
    super.key,
    this.activeColor,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? activeColor;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final active = activeColor ?? tokens.accentPrimary;
    final enabled = onChanged != null;

    return Semantics(
      toggled: value,
      enabled: enabled,
      child: TactilePress(
        enabled: enabled,
        pressedScale: 0.96,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled
              ? () {
                  HapticFeedback.selectionClick();
                  onChanged!(!value);
                }
              : null,
          child: Opacity(
            opacity: enabled ? 1.0 : 0.45,
            child: AnimatedContainer(
              duration: DejavuMotion.micro(context),
              curve: DejavuMotion.microCurve,
              width: 42,
              height: 24,
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                color: value ? active : tokens.bgSubtle,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
                border: Border.all(
                  color: value ? active : tokens.borderStrong,
                  width: 1,
                ),
              ),
              child: AnimatedAlign(
                duration: DejavuMotion.micro(context),
                curve: DejavuMotion.standardCurve,
                alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: 17,
                  height: 17,
                  decoration: BoxDecoration(
                    color: value ? tokens.inkOnAccent : tokens.inkSecondary,
                    shape: BoxShape.circle,
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: tokens.floatingShadowColor,
                        blurRadius: 4,
                        offset: const Offset(0, 1),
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
  }
}

/// Hairline-ticked architectural precision horizontal slider replacing raw Material [Slider].
class EditorialRulerSlider extends StatelessWidget {
  const EditorialRulerSlider({
    required this.value,
    required this.steps,
    required this.onChanged,
    super.key,
    this.accentColor,
  });

  /// Normalized value in `[0.0, 1.0]`.
  final double value;
  final int steps;
  final ValueChanged<double> onChanged;
  final Color? accentColor;

  void _updateFromLocalX(double localX, double width) {
    if (width <= 0) return;
    onChanged((localX / width).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final accent = accentColor ?? tokens.accentPrimary;
    final clamped = value.clamp(0.0, 1.0);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final thumbLeft = (clamped * (width - 20)).clamp(0.0, width - 20);

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _updateFromLocalX(d.localPosition.dx, width),
          onHorizontalDragStart: (d) =>
              _updateFromLocalX(d.localPosition.dx, width),
          onHorizontalDragUpdate: (d) =>
              _updateFromLocalX(d.localPosition.dx, width),
          child: SizedBox(
            height: 36,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: <Widget>[
                Positioned.fill(
                  child: CustomPaint(
                    painter: _EditorialRulerTicksPainter(
                      steps: steps,
                      activeFraction: clamped,
                      activeColor: accent,
                      inactiveColor: tokens.borderStrong,
                    ),
                  ),
                ),
                Container(
                  height: 3,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: tokens.borderSubtle,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                FractionallySizedBox(
                  widthFactor: clamped,
                  child: Container(
                    height: 3,
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Positioned(
                  left: thumbLeft,
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: tokens.bgSurface,
                      shape: BoxShape.circle,
                      border: Border.all(color: accent, width: 2.5),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: tokens.floatingShadowColor,
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _EditorialRulerTicksPainter extends CustomPainter {
  const _EditorialRulerTicksPainter({
    required this.steps,
    required this.activeFraction,
    required this.activeColor,
    required this.inactiveColor,
  });

  final int steps;
  final double activeFraction;
  final Color activeColor;
  final Color inactiveColor;

  @override
  void paint(Canvas canvas, Size size) {
    final count = steps.clamp(2, 32);
    final midY = size.height / 2;
    for (var i = 0; i <= count; i++) {
      final frac = i / count;
      final x = 10 + frac * (size.width - 20);
      final isMajor = i == 0 || i == count || i % 5 == 0;
      final halfH = isMajor ? 7.0 : 4.0;
      final paint = Paint()
        ..color = (frac <= activeFraction
            ? activeColor.withValues(alpha: 0.45)
            : inactiveColor.withValues(alpha: 0.65))
        ..strokeWidth = isMajor ? 1.2 : 0.9;
      canvas.drawLine(Offset(x, midY - halfH), Offset(x, midY + halfH), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _EditorialRulerTicksPainter oldDelegate) {
    return oldDelegate.activeFraction != activeFraction ||
        oldDelegate.steps != steps ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.inactiveColor != inactiveColor;
  }
}

/// Miniature 4-card Chinese traditional pigment stamp swatch selector shared
/// across Appearance Preferences.
///
/// Automatically transitions from a 4-column row to a 2×2 grid on narrow widths
/// or scaled system text so Chinese captions stay crisp with zero overflow.
class EditorialThemeSwatchRow extends StatelessWidget {
  const EditorialThemeSwatchRow({
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final DejavuThemePreference selected;
  final ValueChanged<DejavuThemePreference> onSelected;

  @override
  Widget build(BuildContext context) {
    final cards = <Widget>[
      _SwatchCard(
        key: const ValueKey('theme_swatch_xuanPaper'),
        label: '素宣',
        caption: '暖纸朱砂',
        semanticsLabel: '素宣，暖纸朱砂亮色主题',
        previewTokens: DejavuThemeTokens.xuanPaper,
        selected: selected == DejavuThemePreference.xuanPaper,
        onTap: () {
          HapticFeedback.selectionClick();
          onSelected(DejavuThemePreference.xuanPaper);
        },
      ),
      _SwatchCard(
        key: const ValueKey('theme_swatch_songYan'),
        label: '松烟',
        caption: '暖墨琥珀',
        semanticsLabel: '松烟，暖墨琥珀暗色主题',
        previewTokens: DejavuThemeTokens.songYan,
        selected: selected == DejavuThemePreference.songYan,
        onTap: () {
          HapticFeedback.selectionClick();
          onSelected(DejavuThemePreference.songYan);
        },
      ),
      _SwatchCard(
        key: const ValueKey('theme_swatch_xuanQi'),
        label: '玄漆',
        caption: '汉漆丹砂',
        semanticsLabel: '玄漆，汉漆丹砂暗色主题',
        previewTokens: DejavuThemeTokens.xuanQi,
        selected: selected == DejavuThemePreference.xuanQi,
        onTap: () {
          HapticFeedback.selectionClick();
          onSelected(DejavuThemePreference.xuanQi);
        },
      ),
      _SwatchCard(
        key: const ValueKey('theme_swatch_system'),
        label: '跟随系统',
        caption: '素宣 / 玄漆',
        semanticsLabel: '跟随系统，亮色素宣暗色玄漆',
        previewTokens: DejavuThemeTokens.xuanPaper,
        isSplitSystem: true,
        selected: selected == DejavuThemePreference.system,
        onTap: () {
          HapticFeedback.selectionClick();
          onSelected(DejavuThemePreference.system);
        },
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(11.5) / 11.5;
        final useGrid = constraints.maxWidth < 368 * textScale;
        if (!useGrid) {
          return Row(
            children: <Widget>[
              Expanded(child: cards[0]),
              const SizedBox(width: 8),
              Expanded(child: cards[1]),
              const SizedBox(width: 8),
              Expanded(child: cards[2]),
              const SizedBox(width: 8),
              Expanded(child: cards[3]),
            ],
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(child: cards[0]),
                const SizedBox(width: 8),
                Expanded(child: cards[1]),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Expanded(child: cards[2]),
                const SizedBox(width: 8),
                Expanded(child: cards[3]),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _SwatchCard extends StatelessWidget {
  const _SwatchCard({
    required this.label,
    required this.caption,
    required this.semanticsLabel,
    required this.previewTokens,
    required this.selected,
    required this.onTap,
    this.isSplitSystem = false,
    super.key,
  });

  final String label;
  final String caption;
  final String semanticsLabel;
  final DejavuThemeTokens previewTokens;
  final bool selected;
  final VoidCallback onTap;
  final bool isSplitSystem;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return Semantics(
      button: true,
      selected: selected,
      label: semanticsLabel,
      child: TactilePress(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
          child: AnimatedContainer(
            duration: DejavuMotion.micro(context),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: selected ? tokens.accentPrimarySoft : tokens.bgCanvas,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
              border: Border.all(
                color: selected ? tokens.accentPrimary : tokens.borderSubtle,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: previewTokens.bgCanvas,
                    border: Border.all(color: tokens.borderSubtle),
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(
                      DejavuThemeTokens.rSm - 1,
                    ),
                    child: isSplitSystem
                        ? Stack(
                            fit: StackFit.expand,
                            children: <Widget>[
                              const Row(
                                children: <Widget>[
                                  Expanded(
                                    child: _SwatchSpecimen(
                                      palette: DejavuThemeTokens.xuanPaper,
                                      half: true,
                                    ),
                                  ),
                                  Expanded(
                                    child: _SwatchSpecimen(
                                      palette: DejavuThemeTokens.xuanQi,
                                      half: true,
                                    ),
                                  ),
                                ],
                              ),
                              Center(
                                child: Container(
                                  width: 1,
                                  color: tokens.borderSubtle,
                                ),
                              ),
                            ],
                          )
                        : _SwatchSpecimen(palette: previewTokens),
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.uiLabel.copyWith(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? tokens.accentPrimary : tokens.inkPrimary,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  caption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.metaMono.copyWith(
                    fontSize: 10,
                    color: tokens.inkMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SwatchSpecimen extends StatelessWidget {
  const _SwatchSpecimen({required this.palette, this.half = false});

  final DejavuThemeTokens palette;
  final bool half;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: palette.bgCanvas,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Padding(
            padding: EdgeInsets.fromLTRB(half ? 5 : 6, 7, half ? 5 : 7, 7),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Container(
                  width: 3,
                  decoration: BoxDecoration(
                    color: palette.accentPrimary,
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
                SizedBox(width: half ? 4 : 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Container(
                        height: 3.5,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: palette.inkPrimary.withValues(alpha: 0.78),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(height: 5),
                      FractionallySizedBox(
                        widthFactor: 0.68,
                        child: Container(
                          height: 3,
                          decoration: BoxDecoration(
                            color: palette.inkSecondary.withValues(alpha: 0.65),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (!half)
            Positioned(
              right: 6,
              bottom: 5,
              child: Container(
                width: 5.5,
                height: 5.5,
                decoration: BoxDecoration(
                  color: palette.accentAi,
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Diagonal split-color circular traditional pigment stamp dot shared between
/// the "我的" quick-control grid and the reader `Aa` compact typography drawer.
class EditorialThemeSwatchDot extends StatelessWidget {
  const EditorialThemeSwatchDot({
    required this.tooltip,
    required this.bgColor,
    required this.accentColor,
    required this.selected,
    required this.onTap,
    this.size = 24,
    this.semanticsLabel,
    super.key,
  });

  final String tooltip;
  final Color bgColor;
  final Color accentColor;
  final bool selected;
  final VoidCallback onTap;
  final double size;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: semanticsLabel ?? '切换主题：$tooltip',
      child: Tooltip(
        message: tooltip,
        excludeFromSemantics: true,
        child: TactilePress(
          pressedScale: 0.94,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: AnimatedContainer(
              duration: DejavuMotion.micro(context),
              curve: DejavuMotion.microCurve,
              width: size,
              height: size,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? tokens.accentPrimary : tokens.borderSubtle,
                  width: selected ? 2.0 : 1.0,
                ),
              ),
              child: ClipOval(
                child: CustomPaint(
                  painter: _DiagonalThemeSwatchPainter(
                    primary: bgColor,
                    secondary: accentColor,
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

class _DiagonalThemeSwatchPainter extends CustomPainter {
  const _DiagonalThemeSwatchPainter({
    required this.primary,
    required this.secondary,
  });

  final Color primary;
  final Color secondary;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = primary);
    final path = Path()
      ..moveTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = secondary);
  }

  @override
  bool shouldRepaint(_DiagonalThemeSwatchPainter oldDelegate) =>
      oldDelegate.primary != primary || oldDelegate.secondary != secondary;
}

/// Classic broadsheet double-hairline editorial rule (`1.5px` + `2.5px` gap + `0.7px`).
class EditorialDatelineRule extends StatelessWidget {
  const EditorialDatelineRule({super.key, this.leading, this.trailing});

  final String? leading;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(height: 1.4, color: tokens.borderStrong),
        const SizedBox(height: 2.5),
        Container(height: 0.7, color: tokens.borderSubtle),
        if (leading != null || trailing != null) ...<Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: <Widget>[
                if (leading != null)
                  Expanded(
                    child: Text(
                      leading!,
                      style: type.metaMono.copyWith(
                        fontSize: 10.5,
                        color: tokens.inkMuted,
                        letterSpacing: 0.6,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (trailing != null)
                  Text(
                    trailing!,
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: tokens.inkMuted,
                      letterSpacing: 0.5,
                    ),
                  ),
              ],
            ),
          ),
          Container(height: 0.7, color: tokens.borderSubtle),
        ],
      ],
    );
  }
}
