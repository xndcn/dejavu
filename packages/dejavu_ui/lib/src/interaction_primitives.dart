import 'package:flutter/services.dart';
import 'package:forui/forui.dart' show FLucideIcons;
import 'package:material_ui/material_ui.dart';

import 'primitives.dart';
import 'tokens.dart';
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
/// on mobile, elevated card framing on desktop, Obsidian 1px top specular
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
  });

  final Widget child;
  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final bool isDialog;
  final EdgeInsetsGeometry padding;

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
                      : tokens.borderHairline,
                )
              : Border(
                  top: BorderSide(
                    color: tokens.isDark
                        ? tokens.borderStrong
                        : tokens.borderHairline,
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
                    ? const EdgeInsets.fromLTRB(22, 18, 22, 20)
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
                                      color: tokens.inkTertiary,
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

/// Presents a sleek centered popover [Dialog] (`maxWidth`) on desktop/wide
/// viewports (`>= mediumBreakpoint`), and a native [showModalBottomSheet] on
/// compact mobile screens.
Future<T?> showEditorialAdaptiveSheet<T>({
  required BuildContext context,
  required Widget Function(BuildContext context, bool isDialog) builder,
  double desktopMaxWidth = 440,
}) {
  final isWide =
      MediaQuery.sizeOf(context).width >= DejavuThemeTokens.mediumBreakpoint;
  if (isWide) {
    return showDialog<T>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.36),
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: desktopMaxWidth),
          child: builder(ctx, true),
        ),
      ),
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
              style: type.metaMono.copyWith(color: tokens.accentEditorial),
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
  const EditorialSegment({required this.value, required this.label, this.icon});

  final T value;
  final String label;
  final IconData? icon;
}

/// Smooth sliding-thumb editorial segmented control with zero clipping on narrow viewports.
class EditorialSegmentedControl<T> extends StatelessWidget {
  const EditorialSegmentedControl({
    required this.segments,
    required this.selected,
    required this.onChanged,
    super.key,
    this.compact = false,
    this.maxLabelLines = 1,
  });

  final List<EditorialSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;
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
    final height = maxLabelLines == 1
        ? (compact ? 32.0 : 36.0)
        : 12 +
              MediaQuery.textScalerOf(context).scale(lineSize) *
                  1.3 *
                  maxLabelLines;

    return Container(
      height: height,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: tokens.bgSubtle,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm + 2),
        border: Border.all(color: tokens.borderHairline),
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
                      border: Border.all(color: tokens.borderHairline),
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
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          if (seg.value != selected) {
                            HapticFeedback.selectionClick();
                            onChanged(seg.value);
                          }
                        },
                        child: Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              if (seg.icon != null) ...<Widget>[
                                Icon(
                                  seg.icon,
                                  size: compact ? 12 : 13.5,
                                  color: seg.value == selected
                                      ? tokens.inkPrimary
                                      : tokens.inkTertiary,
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
                                        ? tokens.inkPrimary
                                        : tokens.inkSecondary,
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
    final type = DejavuTypography.of(context);
    final accent = accentColor ?? tokens.accentEditorial;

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
              padding: EdgeInsets.fromLTRB(
                14,
                8,
                onDismiss == null ? 14 : 8,
                8,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    Icon(icon, size: 14, color: accent),
                    const SizedBox(width: 7),
                  ],
                  Text(
                    label,
                    style: type.uiLabel.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkPrimary,
                    ),
                  ),
                  if (onDismiss != null) ...<Widget>[
                    const SizedBox(width: 6),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onDismiss,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          FLucideIcons.x,
                          size: 13,
                          color: tokens.inkTertiary,
                        ),
                      ),
                    ),
                  ],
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
    final active = activeColor ?? tokens.accentEditorial;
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
                    color: value
                        ? const Color(0xFFFCFBF8)
                        : tokens.inkSecondary,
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
    final accent = accentColor ?? tokens.accentEditorial;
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
                    color: tokens.borderHairline,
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

/// Miniature architectural Paper / Obsidian / System swatch selector shared
/// across the Reader `Aa` Studio Sheet and Preferences.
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
    final tokens = DejavuThemeTokens.of(context);
    return Row(
      children: <Widget>[
        Expanded(
          child: _SwatchCard(
            label: 'Editorial Paper',
            shortLabel: 'Paper',
            caption: '暖棉纸',
            previewBg: DejavuThemeTokens.paper.bgCanvas,
            previewInk: DejavuThemeTokens.paper.inkPrimary,
            previewAccent: DejavuThemeTokens.paper.accentEditorial,
            selected: selected == DejavuThemePreference.paper,
            onTap: () {
              HapticFeedback.selectionClick();
              onSelected(DejavuThemePreference.paper);
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _SwatchCard(
            label: 'Obsidian Ink',
            shortLabel: 'Ink',
            caption: '暗夜墨',
            previewBg: DejavuThemeTokens.obsidian.bgCanvas,
            previewInk: DejavuThemeTokens.obsidian.inkPrimary,
            previewAccent: DejavuThemeTokens.obsidian.accentEditorial,
            selected: selected == DejavuThemePreference.obsidian,
            onTap: () {
              HapticFeedback.selectionClick();
              onSelected(DejavuThemePreference.obsidian);
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _SwatchCard(
            label: '跟随系统',
            shortLabel: '系统',
            caption: '自动',
            previewBg: DejavuThemeTokens.paper.bgCanvas,
            previewInk: tokens.inkPrimary,
            previewAccent: tokens.accentEditorial,
            isSplitSystem: true,
            selected: selected == DejavuThemePreference.system,
            onTap: () {
              HapticFeedback.selectionClick();
              onSelected(DejavuThemePreference.system);
            },
          ),
        ),
      ],
    );
  }
}

class _SwatchCard extends StatelessWidget {
  const _SwatchCard({
    required this.label,
    required this.caption,
    required this.previewBg,
    required this.previewInk,
    required this.previewAccent,
    required this.selected,
    required this.onTap,
    this.isSplitSystem = false,
    required this.shortLabel,
  });

  final String label;
  final String shortLabel;
  final String caption;
  final Color previewBg;
  final Color previewInk;
  final Color previewAccent;
  final bool selected;
  final VoidCallback onTap;
  final bool isSplitSystem;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return TactilePress(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
        child: AnimatedContainer(
          duration: DejavuMotion.micro(context),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: selected ? tokens.accentEditorialSoft : tokens.bgCanvas,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
            border: Border.all(
              color: selected ? tokens.accentEditorial : tokens.borderHairline,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                child: Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: previewBg,
                    border: Border.all(color: tokens.borderHairline),
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  ),
                  child: isSplitSystem
                      ? Row(
                          children: <Widget>[
                            Expanded(
                              child: ColoredBox(
                                color: DejavuThemeTokens.paper.bgCanvas,
                                child: const SizedBox.expand(),
                              ),
                            ),
                            Expanded(
                              child: ColoredBox(
                                color: DejavuThemeTokens.obsidian.bgCanvas,
                                child: const SizedBox.expand(),
                              ),
                            ),
                          ],
                        )
                      : Padding(
                          padding: const EdgeInsets.all(7),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Container(
                                width: 22,
                                height: 3,
                                decoration: BoxDecoration(
                                  color: previewAccent,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Container(
                                height: 3.5,
                                width: double.infinity,
                                decoration: BoxDecoration(
                                  color: previewInk.withValues(alpha: 0.72),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Container(
                                height: 3,
                                width: 42,
                                decoration: BoxDecoration(
                                  color: previewInk.withValues(alpha: 0.35),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 7),
              LayoutBuilder(
                builder: (context, constraints) {
                  final style = type.uiLabel.copyWith(
                    fontSize: 11.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected
                        ? tokens.accentEditorial
                        : tokens.inkPrimary,
                  );
                  final measure = TextPainter(
                    text: TextSpan(text: label, style: style),
                    textDirection: Directionality.of(context),
                    textScaler: MediaQuery.textScalerOf(context),
                  )..layout();
                  final name = measure.width > constraints.maxWidth
                      ? shortLabel
                      : label;
                  measure.dispose();
                  return Text(name, semanticsLabel: label, style: style);
                },
              ),
              Text(
                caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.metaMono.copyWith(
                  fontSize: 10,
                  color: tokens.inkTertiary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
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
        Container(height: 0.7, color: tokens.borderHairline),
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
                        color: tokens.inkTertiary,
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
                      color: tokens.inkTertiary,
                      letterSpacing: 0.5,
                    ),
                  ),
              ],
            ),
          ),
          Container(height: 0.7, color: tokens.borderHairline),
        ],
      ],
    );
  }
}
