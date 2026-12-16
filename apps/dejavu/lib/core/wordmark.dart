import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Editorial Fold and the masthead share one line even on narrow login screens.
class DejavuWordmark extends StatelessWidget {
  const DejavuWordmark({required this.style, required this.size, super.key});

  final TextStyle style;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CustomPaint(size: Size.square(size), painter: _FoldPainter(tokens)),
          SizedBox(width: size * 0.3),
          Text('DÉJÀ VU', style: style),
        ],
      ),
    );
  }
}

class _FoldPainter extends CustomPainter {
  const _FoldPainter(this.tokens);
  final DejavuThemeTokens tokens;

  // The 512-unit source artwork is shared with linux/io.dejavu.reader.svg.
  static final _echo = Path()
    ..moveTo(336, 132)
    ..cubicTo(394, 156, 424, 202, 424, 256)
    ..cubicTo(424, 310, 394, 356, 336, 380)
    ..cubicTo(366, 346, 380, 306, 380, 256)
    ..cubicTo(380, 206, 366, 166, 336, 132)
    ..close();
  static final _page = Path()
    ..moveTo(168, 112)
    ..lineTo(236, 112)
    ..cubicTo(324, 112, 370, 166, 370, 256)
    ..cubicTo(370, 346, 324, 400, 236, 400)
    ..lineTo(168, 400)
    ..lineTo(168, 344)
    ..lineTo(232, 344)
    ..cubicTo(288, 344, 314, 312, 314, 256)
    ..cubicTo(314, 200, 288, 168, 232, 168)
    ..lineTo(168, 168)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final box = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.width * 0.23),
    );
    final paint = Paint()..color = tokens.bgCanvas;
    canvas.drawRRect(box, paint);
    canvas.drawRRect(
      box.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = tokens.borderSubtle,
    );
    canvas.save();
    canvas.scale(size.width / 512);
    canvas.translate(-9, 0);
    canvas.drawPath(_echo, paint..color = tokens.accentAi);
    canvas.drawPath(_page, paint..color = tokens.inkPrimary);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(110, 112, 42, 288),
        const Radius.circular(4),
      ),
      paint..color = tokens.accentPrimary,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FoldPainter oldDelegate) => tokens != oldDelegate.tokens;
}
