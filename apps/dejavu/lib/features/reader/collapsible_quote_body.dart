import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

/// Keeps the quote's original selectable subtree mounted through expansion.
class CollapsibleQuoteBody extends StatefulWidget {
  const CollapsibleQuoteBody({required this.child, super.key});

  final Widget child;

  @override
  State<CollapsibleQuoteBody> createState() => _CollapsibleQuoteBodyState();
}

class _CollapsibleQuoteBodyState extends State<CollapsibleQuoteBody> {
  bool _expanded = false;

  void _toggle(Duration duration) {
    if (_expanded) {
      final position = Scrollable.maybeOf(context)?.position;
      final layout = context.findRenderObject()! as _RenderQuoteLayout;
      if (position != null) {
        final top = RenderAbstractViewport.of(
          layout,
        ).getOffsetToReveal(layout, 0).offset;
        // When reading the tail of a quote taller than the viewport, keep
        // the tapped footer in place as the text above it contracts.
        if (position.pixels > top &&
            layout._visibleHeight > layout._previewHeight) {
          unawaited(
            position.moveTo(
              position.pixels - (layout._visibleHeight - layout._previewHeight),
              duration: duration,
              curve: DejavuMotion.standardCurve,
            ),
          );
        }
      }
    }
    setState(() => _expanded = !_expanded);
  }

  @override
  Widget build(BuildContext context) {
    final type = DejavuTypography.of(context);
    final tokens = DejavuThemeTokens.of(context);
    final lineHeight =
        MediaQuery.textScalerOf(context).scale(type.quoteBody.fontSize!) *
        type.quoteBody.height!;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : DejavuMotion.standard(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: _expanded ? 1.0 : 0.0),
      duration: duration,
      curve: DejavuMotion.standardCurve,
      child: widget.child,
      builder: (context, expansion, body) => _QuoteLayout(
        previewHeight: lineHeight * 4.5,
        expansion: expansion,
        body: body!,
        footer: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxHeight == 0) return const SizedBox.shrink();
            return Stack(
              clipBehavior: Clip.none,
              children: [
                if (expansion < 1)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: -24,
                    height: 24,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              tokens.bgSubtle.withValues(alpha: 0),
                              tokens.bgSubtle.withValues(alpha: 1 - expansion),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                Semantics(
                  button: true,
                  expanded: _expanded,
                  child: InkWell(
                    onTap: () => _toggle(duration),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              _expanded ? '收起引用' : '展开完整引用',
                              style: type.metaMono.copyWith(
                                color: tokens.accentEditorial,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            _expanded
                                ? FLucideIcons.chevronUp
                                : FLucideIcons.chevronDown,
                            size: 14,
                            color: tokens.accentEditorial,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Lay out the body once at its real width. Its measured height determines
/// both the clip and whether to build the footer in this same layout pass.
class _QuoteLayout extends MultiChildRenderObjectWidget {
  _QuoteLayout({
    required this.previewHeight,
    required this.expansion,
    required Widget body,
    required Widget footer,
  }) : super(children: [body, footer]);

  final double previewHeight, expansion;

  @override
  _RenderQuoteLayout createRenderObject(BuildContext context) =>
      _RenderQuoteLayout(previewHeight, expansion);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderQuoteLayout renderObject,
  ) {
    renderObject.update(previewHeight, expansion);
  }
}

class _QuoteParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderQuoteLayout extends RenderBox
    with
        ContainerRenderObjectMixin<
          RenderBox,
          ContainerBoxParentData<RenderBox>
        >,
        RenderBoxContainerDefaultsMixin<
          RenderBox,
          ContainerBoxParentData<RenderBox>
        > {
  _RenderQuoteLayout(this._previewHeight, this._expansion);

  double _previewHeight, _expansion;
  double _visibleHeight = 0;

  void update(double previewHeight, double expansion) {
    if (previewHeight == _previewHeight && expansion == _expansion) return;
    _previewHeight = previewHeight;
    _expansion = expansion;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _QuoteParentData) {
      child.parentData = _QuoteParentData();
    }
  }

  @override
  void performLayout() {
    final body = firstChild!;
    final footer = lastChild!;
    final width = constraints.maxWidth;
    final column = BoxConstraints.tightFor(width: width);
    body.layout(column, parentUsesSize: true);
    final fullHeight = body.size.height;
    final folds = fullHeight > _previewHeight + 22;
    _visibleHeight = folds
        ? _previewHeight + (fullHeight - _previewHeight) * _expansion
        : fullHeight;
    footer.layout(
      folds ? column : BoxConstraints.tightFor(width: width, height: 0),
      parentUsesSize: true,
    );
    (footer.parentData! as BoxParentData).offset = Offset(0, _visibleHeight);
    size = constraints.constrain(
      Size(width, _visibleHeight + footer.size.height),
    );
  }

  @override
  Rect? describeApproximatePaintClip(RenderObject child) =>
      child == firstChild && _visibleHeight < firstChild!.size.height
      ? Rect.fromLTWH(0, 0, size.width, _visibleHeight)
      : null;

  @override
  void paint(PaintingContext context, Offset offset) {
    final body = firstChild!;
    final clip = describeApproximatePaintClip(body);
    if (clip == null) {
      context.paintChild(body, offset);
    } else {
      context.pushClipRect(
        needsCompositing,
        offset,
        clip,
        (context, offset) => context.paintChild(body, offset),
      );
    }
    context.paintChild(lastChild!, offset + Offset(0, _visibleHeight));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
