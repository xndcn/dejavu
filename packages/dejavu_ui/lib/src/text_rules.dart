import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'typography_fonts.dart';

/// A straight line under a stretch of text, and the wash behind it.
///
/// [TextStyle.decoration] and [TextStyle.backgroundColor] are placed by the
/// metrics of each font, so both break into steps where Latin letters meet the
/// Chinese fallback font. A rule has one height and one weight per line.
@immutable
class EditorialTextRule {
  const EditorialTextRule({
    this.color,
    this.thickness = 1,
    this.style = TextDecorationStyle.solid,
    this.wash,
  });

  /// The colour of the line. Null draws only the [wash].
  final Color? color;

  /// In logical pixels, whatever the font says.
  final double thickness;

  /// Solid, double or dashed. Other styles are drawn solid.
  final TextDecorationStyle style;
  final Color? wash;

  bool _sameLine(EditorialTextRule other) =>
      color == other.color &&
      thickness == other.thickness &&
      style == other.style;

  @override
  bool operator ==(Object other) =>
      other is EditorialTextRule && _sameLine(other) && wash == other.wash;

  @override
  int get hashCode => Object.hash(color, thickness, style, wash);
}

/// Text with a [rule], drawn by the [EditorialTextRules] around the paragraph.
///
/// The [style] must not have a background: the paragraph would paint it over
/// the rule. Use [EditorialTextRule.wash] instead.
class RuledTextSpan extends TextSpan {
  const RuledTextSpan({
    required this.rule,
    required String super.text,
    super.style,
    super.recognizer,
    super.mouseCursor,
  });

  final EditorialTextRule rule;

  // A paragraph ignores a new span that compares as identical.
  @override
  RenderComparison compareTo(InlineSpan other) {
    final result = super.compareTo(other);
    return result.index < RenderComparison.paint.index &&
            other is RuledTextSpan &&
            other.rule != rule
        ? RenderComparison.paint
        : result;
  }

  @override
  bool operator ==(Object other) =>
      super == other && other is RuledTextSpan && other.rule == rule;

  @override
  int get hashCode => Object.hash(super.hashCode, rule);
}

/// Draws the rules of every [RuledTextSpan] in the one paragraph below it.
/// That paragraph must use [strut].
class EditorialTextRules extends SingleChildRenderObjectWidget {
  const EditorialTextRules({required Widget super.child, super.key});

  /// Far too small to affect the layout. It exists because the engine reports
  /// the baseline of a line only as the place of its strut.
  static const strut = StrutStyle(
    fontFamily: DejavuFonts.sans,
    fontSize: .1,
    height: 1,
    leading: 0,
  );

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderTextRules();
}

/// [RichText] for spans with rules.
class EditorialRuledText extends StatelessWidget {
  const EditorialRuledText(
    this.text, {
    this.maxLines,
    this.overflow = TextOverflow.ellipsis,
    super.key,
  });

  final InlineSpan text;
  final int? maxLines;
  final TextOverflow overflow;

  @override
  Widget build(BuildContext context) => EditorialTextRules(
    child: RichText(
      text: text,
      strutStyle: EditorialTextRules.strut,
      // Unlike [Text], [RichText] does not look this up.
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: maxLines,
      overflow: overflow,
    ),
  );
}

/// One line of ruled text, in the coordinates of its paragraph.
typedef EditorialRuledLine = ({
  EditorialTextRule rule,
  double left,
  double right,
  double baseline,

  /// Top of the first stroke.
  double top,
});

typedef _Run = ({int start, int end, double fontSize, EditorialTextRule rule});

/// Where the lines of [paragraph] run. Neighbouring spans that share a line
/// style are joined, so bold or found words inside do not interrupt it.
List<EditorialRuledLine> editorialRuledLines(RenderParagraph paragraph) =>
    _Layout(paragraph).lines;

/// Below the baseline, in ems: clear of the lowest strokes of Chinese glyphs.
const _drop = .14;

/// Clear space between the two strokes of a double line.
const _doubleGap = 1.5;

List<_Run> _runs(RenderParagraph paragraph) {
  final runs = <_Run>[];
  var at = 0;
  paragraph.text.visitChildren((span) {
    final length = switch (span) {
      TextSpan(:final text) => text?.length ?? 0,
      PlaceholderSpan() => 1,
      _ => 0,
    };
    if (span is RuledTextSpan && length > 0) {
      assert(
        span.style?.backgroundColor == null && span.style?.background == null,
        'A background hides the rule; use its wash.',
      );
      runs.add((
        start: at,
        end: at + length,
        fontSize: paragraph.textScaler.scale(
          span.style?.fontSize ?? kDefaultFontSize,
        ),
        rule: span.rule,
      ));
    }
    at += length;
    return true;
  });
  return runs;
}

List<_Run> _join(
  List<_Run> runs,
  bool Function(EditorialTextRule, EditorialTextRule) same,
) {
  final joined = <_Run>[];
  for (final run in runs) {
    final last = joined.lastOrNull;
    if (last != null && last.end == run.start && same(last.rule, run.rule)) {
      joined.last = (
        start: last.start,
        end: run.end,
        fontSize: math.max(last.fontSize, run.fontSize),
        rule: last.rule,
      );
    } else {
      joined.add(run);
    }
  }
  return joined;
}

/// The washes and lines of one laid-out paragraph.
class _Layout {
  _Layout(this._paragraph)
    : _span = _paragraph.text,
      _constraints = _paragraph.constraints,
      _align = _paragraph.textAlign,
      _scaler = _paragraph.textScaler {
    final runs = _runs(_paragraph);
    for (final run in _join(runs, (a, b) => a.wash == b.wash)) {
      if (run.rule.wash case final color?) {
        for (final box in _boxes(run, ui.BoxHeightStyle.max)) {
          washes.add((color: color, box: box));
        }
      }
    }
    for (final run in _join(runs, (a, b) => a._sameLine(b))) {
      if (run.rule.color == null) continue;
      for (final box in _boxes(run, ui.BoxHeightStyle.strut)) {
        lines.add((
          rule: run.rule,
          left: box.left,
          right: box.right,
          baseline: box.bottom,
          top: box.bottom + run.fontSize * _drop,
        ));
      }
    }
  }

  final RenderParagraph _paragraph;
  final InlineSpan _span;
  final BoxConstraints _constraints;
  final TextAlign _align;
  final TextScaler _scaler;
  final washes = <({Color color, Rect box})>[];
  final lines = <EditorialRuledLine>[];

  late final String _text = _span.toPlainText(includeSemanticsLabels: false);

  /// Whether nothing that moves text in [paragraph] has changed since.
  bool describes(RenderParagraph paragraph) =>
      identical(paragraph, _paragraph) &&
      identical(paragraph.text, _span) &&
      paragraph.constraints == _constraints &&
      paragraph.textAlign == _align &&
      paragraph.textScaler == _scaler;

  /// The engine returns one box per font; this returns one per line, without
  /// the space on which a line was wrapped.
  List<Rect> _boxes(_Run run, ui.BoxHeightStyle height) {
    final lines = _lineBoxes(run.start, run.end, height);
    return [
      for (final (i, line) in lines.indexed)
        _withoutEndSpace(run, line, height, last: i == lines.length - 1),
    ];
  }

  List<Rect> _lineBoxes(int start, int end, ui.BoxHeightStyle height) {
    final lines = <Rect>[];
    for (final box in _paragraph.getBoxesForSelection(
      TextSelection(baseOffset: start, extentOffset: end),
      boxHeightStyle: height,
    )) {
      final rect = box.toRect();
      if (rect.width <= 0) continue;
      if (lines.isNotEmpty && _sameRow(lines.last, rect)) {
        lines.last = lines.last.expandToInclude(rect);
      } else {
        lines.add(rect);
      }
    }
    return lines;
  }

  static bool _sameRow(Rect a, Rect b) => (a.top - b.top).abs() < .5;

  Rect _withoutEndSpace(
    _Run run,
    Rect line,
    ui.BoxHeightStyle height, {
    required bool last,
  }) {
    // Most lines end the run on a word.
    if (last && !_isSpace(run.end - 1)) return line;
    final stop = last
        ? run.end
        : _paragraph
              .getPositionForOffset(Offset(line.right, line.center.dy))
              .offset
              .clamp(run.start, run.end);
    var end = stop;
    while (end > run.start && _isSpace(end - 1)) {
      end--;
    }
    if (end == stop) return line;
    if (last && stop < _text.length) {
      // More text on the same row makes this an ordinary space.
      final next = _lineBoxes(stop, math.min(stop + 2, _text.length), height);
      if (next.isNotEmpty && _sameRow(next.first, line)) return line;
    }
    final spaces = _lineBoxes(end, stop, height);
    if (spaces.isEmpty) return line;
    final space = spaces.last;
    // In right-to-left text the logical end is not at the right.
    if (!_sameRow(space, line) || (space.right - line.right).abs() > .5) {
      return line;
    }
    return Rect.fromLTRB(line.left, line.top, space.left, line.bottom);
  }

  bool _isSpace(int at) => const {' ', '\u3000', '\t'}.contains(_text[at]);
}

class _RenderTextRules extends RenderProxyBox {
  _Layout? _layout;

  @override
  void performLayout() {
    super.performLayout();
    _layout = null;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final paragraph = _paragraph(child);
    if (paragraph != null) {
      assert(
        paragraph.strutStyle == EditorialTextRules.strut,
        'EditorialTextRules needs its strut to find the baselines.',
      );
      var layout = _layout;
      if (layout == null || !layout.describes(paragraph)) {
        layout = _layout = _Layout(paragraph);
      }
      final at =
          offset +
          MatrixUtils.transformPoint(
            paragraph.getTransformTo(this),
            Offset.zero,
          );
      _paintRules(context.canvas, at, layout);
    }
    super.paint(context, offset);
  }

  @override
  void dispose() {
    _layout = null;
    super.dispose();
  }

  static RenderParagraph? _paragraph(RenderObject? node) {
    if (node is RenderParagraph?) return node;
    RenderParagraph? found;
    node.visitChildren((child) => found ??= _paragraph(child));
    return found;
  }

  static void _paintRules(Canvas canvas, Offset at, _Layout layout) {
    for (final (:color, :box) in layout.washes) {
      canvas.drawRect(box.shift(at), Paint()..color = color);
    }
    for (final (:rule, :left, :right, :top, baseline: _) in layout.lines) {
      final paint = Paint()..color = rule.color!;
      void stroke(double left, double right, [double down = 0]) =>
          canvas.drawRect(
            Rect.fromLTRB(
              left,
              top + down,
              right,
              top + down + rule.thickness,
            ).shift(at),
            paint,
          );
      switch (rule.style) {
        case TextDecorationStyle.double:
          stroke(left, right);
          stroke(left, right, rule.thickness + _doubleGap);
        case TextDecorationStyle.dashed:
          for (var x = left; x < right; x += _dash + _dashGap) {
            stroke(x, math.min(x + _dash, right));
          }
        default:
          stroke(left, right);
      }
    }
  }
}

const _dash = 4.5;
const _dashGap = 2.5;
