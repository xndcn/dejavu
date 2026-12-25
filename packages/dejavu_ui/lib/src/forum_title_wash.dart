import 'dart:math';
import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'color_contrast.dart';
import 'highlight_primitives.dart';
import 'tokens.dart';

/// Paints the color a forum moderator gave a thread behind its title text.
///
/// Each visible line gets its own rounded strip. The strips are painted under
/// the text and never change its layout. They carry no underline, which keeps
/// them apart from the reader's own [EditorialHighlightStyle] marks.
class ForumTitleWash extends SingleChildRenderObjectWidget {
  const ForumTitleWash({
    required this.color,
    required this.fontSize,
    required Text super.child,
    this.textStart = 0,
    super.key,
  });

  final Color color;

  /// Font size of the title after text scaling.
  final double fontSize;

  /// Offset of the title in the paragraph, past any inline tags.
  final int textStart;

  /// How far a strip reaches past the text on each side, in font sizes.
  static const double bleed = 0.2;

  /// Resolves the wash for a forum color given as `0xRRGGBB`.
  static Color resolve(
    int rgb,
    DejavuThemeTokens tokens, {
    bool muted = false,
  }) {
    final raw = Color(0xFF000000 | rgb);
    final color = tokens.isDark ? adaptForumColor(raw, tokens.bgSurface) : raw;
    return color.withValues(
      alpha: (tokens.isDark ? 0.30 : 0.18) * (muted ? 0.55 : 1),
    );
  }

  @override
  RenderForumTitleWash createRenderObject(BuildContext context) =>
      RenderForumTitleWash((color, fontSize, textStart));

  @override
  void updateRenderObject(
    BuildContext context,
    RenderForumTitleWash renderObject,
  ) => renderObject.wash = (color, fontSize, textStart);
}

class RenderForumTitleWash extends RenderProxyBox {
  RenderForumTitleWash(this._wash);

  (Color, double, int) _wash;
  List<Rect> _strips = const [];

  /// One strip per visible title line, in local coordinates.
  @visibleForTesting
  List<Rect> get strips => List.unmodifiable(_strips);

  @visibleForTesting
  Color get color => _wash.$1;

  set wash((Color, double, int) value) {
    if (_wash == value) return;
    final sameShape = _wash.$2 == value.$2 && _wash.$3 == value.$3;
    _wash = value;
    sameShape ? markNeedsPaint() : markNeedsLayout();
  }

  @override
  void performLayout() {
    super.performLayout();
    final paragraph = child;
    _strips = paragraph is RenderParagraph ? _measure(paragraph) : const [];
  }

  List<Rect> _measure(RenderParagraph paragraph) {
    final (_, fontSize, start) = _wash;
    final end = paragraph.text.toPlainText().length;
    List<TextBox> boxes(int from) => paragraph.getBoxesForSelection(
      TextSelection(baseOffset: from, extentOffset: end),
      boxHeightStyle: BoxHeightStyle.max,
    );
    final all = boxes(0);
    if (all.isEmpty) return const [];
    final firstBaseline = paragraph.getDistanceToBaseline(
      TextBaseline.alphabetic,
    )!;
    final firstBottom = all.first.bottom;

    // Bidi and font fallback can split one line into several boxes.
    final lines = <({double left, double right, double bottom})>[];
    for (final box in start == 0 ? all : boxes(start)) {
      if (box.right <= box.left || box.bottom > size.height + 1) continue;
      final last = lines.lastOrNull;
      if (last != null && (last.bottom - box.bottom).abs() < fontSize / 2) {
        lines.last = (
          left: min(last.left, box.left),
          right: max(last.right, box.right),
          bottom: last.bottom,
        );
      } else {
        lines.add((left: box.left, right: box.right, bottom: box.bottom));
      }
    }
    // A wrapped line's selection includes the spaces at the break.
    if (lines.length > 1) {
      final text = paragraph.text.toPlainText();
      for (final space in RegExp(r'\s+').allMatches(text, start)) {
        for (final box in paragraph.getBoxesForSelection(
          TextSelection(baseOffset: space.start, extentOffset: space.end),
          boxHeightStyle: BoxHeightStyle.max,
        )) {
          final index = lines.indexWhere(
            (line) =>
                (line.bottom - box.bottom).abs() < fontSize / 2 &&
                (line.right - box.right).abs() < 0.5,
          );
          if (index < 0) continue;
          final line = lines[index];
          lines[index] = (
            left: line.left,
            right: max(line.left, box.left),
            bottom: line.bottom,
          );
        }
      }
    }
    final bleed = fontSize * ForumTitleWash.bleed;
    return [
      for (final (index, line) in lines.indexed)
        // Anchor to the baseline: line boxes differ between fallback fonts,
        // while the visible glyphs do not.
        Rect.fromLTRB(
          line.left - bleed,
          firstBaseline + line.bottom - firstBottom - fontSize * 0.99,
          // The selection stops before the ellipsis.
          (paragraph.didExceedMaxLines && index == lines.length - 1
                  ? size.width
                  : min(line.right, size.width)) +
              bleed,
          firstBaseline + line.bottom - firstBottom + fontSize * 0.27,
        ),
    ];
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final (color, fontSize, _) = _wash;
    final paint = Paint()..color = color;
    final radius = Radius.circular(fontSize * 0.28);
    for (final strip in _strips) {
      context.canvas.drawRRect(
        RRect.fromRectAndRadius(strip.shift(offset), radius),
        paint,
      );
    }
    super.paint(context, offset);
  }
}
