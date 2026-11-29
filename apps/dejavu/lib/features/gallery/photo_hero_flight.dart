import 'dart:ui' as ui;

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/widgets.dart';

// The visible aperture and the uncropped pixel rectangle are separate. The
// latter always preserves aspect ratio, even as a grid tile or long photo
// opens from a crop into the gallery's contained image.
typedef _PhotoPlacement = ({Rect aperture, Rect pixels});

class PhotoHeroFlight extends StatefulWidget {
  const PhotoHeroFlight({
    required this.image,
    required this.animation,
    required this.readerSize,
    required this.gallerySize,
    required this.fit,
    required this.alignment,
    required this.readerRadius,
    required this.dimmed,
    super.key,
  });

  final ui.Image image;
  final Animation<double> animation;
  final Size readerSize, gallerySize;
  final BoxFit fit;
  final Alignment alignment;
  final BorderRadius readerRadius;
  final bool dimmed;

  @override
  State<PhotoHeroFlight> createState() => _PhotoHeroFlightState();
}

class _PhotoHeroFlightState extends State<PhotoHeroFlight> {
  // Keep the exact decoded frame alive even if the store promotes it, or an
  // animated image advances a frame while the flight is on screen.
  late final ui.Image _frame = widget.image.clone();

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _PhotoFlightPainter(widget, _frame),
    child: const SizedBox.expand(),
  );

  @override
  void dispose() {
    _frame.dispose();
    super.dispose();
  }
}

class _PhotoFlightPainter extends CustomPainter {
  _PhotoFlightPainter(this.flight, this.frame)
    : super(repaint: flight.animation);

  final PhotoHeroFlight flight;
  final ui.Image frame;

  late final _imageBounds = Rect.fromLTWH(
    0,
    0,
    frame.width.toDouble(),
    frame.height.toDouble(),
  );
  late final _reader = _placement(
    flight.readerSize,
    flight.fit,
    flight.alignment,
  );
  late final _gallery = _placement(
    flight.gallerySize,
    BoxFit.contain,
    Alignment.center,
  );

  _PhotoPlacement _placement(Size size, BoxFit fit, Alignment alignment) {
    final fitted = applyBoxFit(fit, _imageBounds.size, size);
    final source = alignment.inscribe(fitted.source, _imageBounds);
    final aperture = alignment.inscribe(fitted.destination, Offset.zero & size);
    final scale = aperture.width / source.width;
    return (
      aperture: aperture,
      pixels: Rect.fromLTWH(
        aperture.left - source.left * scale,
        aperture.top - source.top * scale,
        _imageBounds.width * scale,
        _imageBounds.height * scale,
      ),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = flight.animation.value.clamp(0.0, 1.0);
    final aperture = Rect.lerp(_reader.aperture, _gallery.aperture, t)!;
    final pixels = Rect.lerp(_reader.pixels, _gallery.pixels, t)!;
    final radius = BorderRadius.lerp(
      flight.readerRadius,
      BorderRadius.zero,
      t,
    )!;
    final paint = Paint()..filterQuality = FilterQuality.medium;
    if (flight.dimmed && t < 1) {
      final gain = ui.lerpDouble(DejavuThemeTokens.darkPhotoBrightness, 1, t)!;
      // dart format off
      paint.colorFilter = ColorFilter.matrix([
        gain, 0, 0, 0, 0,
        0, gain, 0, 0, 0,
        0, 0, gain, 0, 0,
        0, 0, 0, 1, 0,
      ]);
      // dart format on
    }
    canvas
      ..save()
      ..clipRRect(radius.toRRect(aperture))
      ..drawImageRect(frame, _imageBounds, pixels, paint)
      ..restore();
  }

  @override
  bool shouldRepaint(_PhotoFlightPainter oldDelegate) =>
      flight != oldDelegate.flight || frame != oldDelegate.frame;
}
