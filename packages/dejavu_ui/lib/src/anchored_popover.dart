import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Horizontal alignment of an anchored popover relative to its trigger [Rect].
enum EditorialPopoverHorizontalAlign {
  /// Aligns the popover's left edge with the anchor's left edge.
  left,

  /// Aligns the popover's right edge with the anchor's right edge.
  right,
}

/// Computes the global [Rect] of a trigger widget from its [BuildContext],
/// suitable for passing as `anchorRect` to [showEditorialAnchoredPopover].
Rect? editorialAnchorRectFromContext(BuildContext? context) {
  if (context == null) return null;
  final renderObject = context.findRenderObject();
  if (renderObject is! RenderBox || !renderObject.hasSize) return null;
  final origin = renderObject.localToGlobal(Offset.zero);
  return origin & renderObject.size;
}

/// Presents a lightweight desktop anchored popover matching Dejavu's `Aa`
/// editorial optical language (`tokens.bgSurface`, dark `borderStrong` / light
/// `borderSubtle`, dark `1px floatingTopHighlight`, soft `floatingShadowColor`,
/// transparent barrier, outside-click & `Esc` dismissal, and automatic vertical
/// flip when near the bottom of the viewport).
Future<T?> showEditorialAnchoredPopover<T>({
  required BuildContext context,
  required Rect? anchorRect,
  required Widget Function(BuildContext context, VoidCallback close) builder,
  double width = 300,
  double margin = 12,
  double gap = 6,
  EditorialPopoverHorizontalAlign align = EditorialPopoverHorizontalAlign.right,
  String barrierLabel = '关闭弹层',
  Key? surfaceKey,
  EdgeInsetsGeometry padding = const EdgeInsets.all(12),
}) {
  final disableAnimations = MediaQuery.disableAnimationsOf(context);
  final duration = disableAnimations
      ? Duration.zero
      : DejavuMotion.micro(context);

  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: barrierLabel,
    barrierColor: Colors.transparent,
    transitionDuration: duration,
    pageBuilder: (dialogCtx, _, _) => _EditorialAnchoredPopoverHost(
      anchorRect: anchorRect,
      width: width,
      margin: margin,
      gap: gap,
      align: align,
      surfaceKey: surfaceKey,
      padding: padding,
      onClose: () => Navigator.of(dialogCtx).maybePop(),
      builder: (ctx) => builder(ctx, () => Navigator.of(dialogCtx).maybePop()),
    ),
    transitionBuilder: (ctx, animation, _, child) {
      if (MediaQuery.disableAnimationsOf(ctx)) {
        return child;
      }
      final curved = CurvedAnimation(
        parent: animation,
        curve: DejavuMotion.microCurve,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: AnimatedBuilder(
          animation: curved,
          builder: (context, inner) => Transform.translate(
            offset: Offset(0, -6 * (1 - curved.value)),
            child: inner,
          ),
          child: child,
        ),
      );
    },
  );
}

class _EditorialAnchoredPopoverHost extends StatefulWidget {
  const _EditorialAnchoredPopoverHost({
    required this.anchorRect,
    required this.width,
    required this.margin,
    required this.gap,
    required this.align,
    required this.surfaceKey,
    required this.padding,
    required this.onClose,
    required this.builder,
  });

  final Rect? anchorRect;
  final double width;
  final double margin;
  final double gap;
  final EditorialPopoverHorizontalAlign align;
  final Key? surfaceKey;
  final EdgeInsetsGeometry padding;
  final VoidCallback onClose;
  final WidgetBuilder builder;

  @override
  State<_EditorialAnchoredPopoverHost> createState() =>
      _EditorialAnchoredPopoverHostState();
}

class _EditorialAnchoredPopoverHostState
    extends State<_EditorialAnchoredPopoverHost> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    super.dispose();
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return false;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      widget.onClose();
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    const radius = BorderRadius.all(Radius.circular(DejavuThemeTokens.rMd));
    final screenSize = MediaQuery.sizeOf(context);
    final panelWidth = math.min(
      widget.width,
      math.max(200.0, screenSize.width - widget.margin * 2),
    );

    return CustomSingleChildLayout(
      delegate: EditorialAnchoredPopoverLayoutDelegate(
        anchorRect: widget.anchorRect,
        panelWidth: panelWidth,
        margin: widget.margin,
        gap: widget.gap,
        align: widget.align,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SizedBox(
          width: panelWidth,
          child: ClipRRect(
            key: widget.surfaceKey,
            borderRadius: radius,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: tokens.bgSurface,
                borderRadius: radius,
                border: Border.all(
                  color: tokens.isDark
                      ? tokens.borderStrong
                      : tokens.borderSubtle,
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: tokens.floatingShadowColor,
                    blurRadius: tokens.isDark ? 26 : 18,
                    offset: const Offset(0, 6),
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
                  SingleChildScrollView(
                    padding: widget.padding,
                    child: widget.builder(context),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Layout delegate positioning a popover below (or flipping above) [anchorRect],
/// clamped strictly within viewport [margin].
class EditorialAnchoredPopoverLayoutDelegate extends SingleChildLayoutDelegate {
  const EditorialAnchoredPopoverLayoutDelegate({
    required this.anchorRect,
    required this.panelWidth,
    required this.margin,
    required this.gap,
    this.align = EditorialPopoverHorizontalAlign.right,
  });

  final Rect? anchorRect;
  final double panelWidth;
  final double margin;
  final double gap;
  final EditorialPopoverHorizontalAlign align;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final maxW = math.min(
      panelWidth,
      math.max(0.0, constraints.maxWidth - 2 * margin),
    );
    final maxH = math.max(0.0, constraints.maxHeight - 2 * margin);
    return BoxConstraints(maxWidth: maxW, maxHeight: maxH);
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final anchor = anchorRect;
    final maxX = math.max(margin, size.width - childSize.width - margin);
    final maxY = math.max(margin, size.height - childSize.height - margin);
    if (anchor == null) {
      final dx = align == EditorialPopoverHorizontalAlign.left
          ? margin
          : (size.width - childSize.width - margin)
                .clamp(margin, maxX)
                .toDouble();
      final dy = math.min(56.0, maxY);
      return Offset(dx, dy);
    }

    final rawX = align == EditorialPopoverHorizontalAlign.left
        ? anchor.left
        : anchor.right - childSize.width;
    final dx = rawX.clamp(margin, maxX).toDouble();

    final belowY = anchor.bottom + gap;
    final fitsBelow = belowY + childSize.height <= size.height - margin;
    final aboveY = anchor.top - gap - childSize.height;
    final double dy;
    if (fitsBelow) {
      dy = belowY.clamp(margin, maxY).toDouble();
    } else if (aboveY >= margin) {
      dy = aboveY;
    } else {
      dy = belowY.clamp(margin, maxY).toDouble();
    }
    return Offset(dx, dy);
  }

  @override
  bool shouldRelayout(EditorialAnchoredPopoverLayoutDelegate oldDelegate) =>
      oldDelegate.anchorRect != anchorRect ||
      oldDelegate.panelWidth != panelWidth ||
      oldDelegate.margin != margin ||
      oldDelegate.gap != gap ||
      oldDelegate.align != align;
}
