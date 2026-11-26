import 'package:flutter/services.dart';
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

/// Architectural bottom sheet container with precision drag handle,
/// Obsidian 1px top specular highlight, and SafeArea protection.
class EditorialSheetContainer extends StatelessWidget {
  const EditorialSheetContainer({
    required this.child,
    super.key,
    this.title,
    this.subtitle,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(20, 10, 20, 18),
  });

  final Widget child;
  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(DejavuThemeTokens.rLg),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.bgSurface,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(DejavuThemeTokens.rLg),
          ),
          border: Border(
            top: BorderSide(
              color: tokens.isDark
                  ? tokens.borderStrong
                  : tokens.borderHairline,
            ),
          ),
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
              child: Padding(
                padding: padding,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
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
  });

  final List<EditorialSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final selectedIndex = segments
        .indexWhere((s) => s.value == selected)
        .clamp(0, segments.length - 1);
    final height = compact ? 32.0 : 36.0;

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
                                  maxLines: 1,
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

    _crossedDetent = false;
    _snapAnimation = Tween<double>(begin: _dragExtent, end: 0).animate(
      CurvedAnimation(parent: _snapController, curve: Curves.easeOutCubic),
    );
    _snapController.forward(from: 0);

    if (triggered != null) {
      HapticFeedback.lightImpact();
      triggered.onTriggered();
    }
  }

  void _onDragCancel() {
    _crossedDetent = false;
    _snapAnimation = Tween<double>(begin: _dragExtent, end: 0).animate(
      CurvedAnimation(parent: _snapController, curve: Curves.easeOutCubic),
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
      onHorizontalDragCancel: _onDragCancel,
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
                          Icons.close,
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
