import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as im;

/// Tightly packed RGB pixels used by the Dart-side OCR preprocessor.
class OcrImage {
  OcrImage(this.rgb, this.width, this.height);

  factory OcrImage.fromImage(im.Image image) {
    var source = image;
    if (source.format != im.Format.uint8 || source.hasPalette) {
      source = source.convert(
        format: im.Format.uint8,
        numChannels: 3,
        alpha: 255,
      );
    }
    final rgb = source.getBytes(order: im.ChannelOrder.rgb);
    if (rgb.length != source.width * source.height * 3) {
      throw const FormatException('图片像素格式异常');
    }
    return OcrImage(rgb, source.width, source.height);
  }

  /// Converts straight-alpha RGBA pixels to packed RGB over a white backdrop.
  factory OcrImage.fromRgba(Uint8List rgba, int width, int height) {
    if (width <= 0 || height <= 0 || rgba.length != width * height * 4) {
      throw const FormatException('图片像素格式异常');
    }
    final pixels = width * height;
    final rgb = Uint8List(pixels * 3);
    var dst = 0;
    for (var src = 0; src < rgba.length; src += 4) {
      final alpha = rgba[src + 3];
      if (alpha == 255) {
        rgb[dst++] = rgba[src];
        rgb[dst++] = rgba[src + 1];
        rgb[dst++] = rgba[src + 2];
      } else if (alpha == 0) {
        rgb[dst++] = 255;
        rgb[dst++] = 255;
        rgb[dst++] = 255;
      } else {
        final inverse = 255 - alpha;
        rgb[dst++] = (rgba[src] * alpha + 255 * inverse + 127) ~/ 255;
        rgb[dst++] = (rgba[src + 1] * alpha + 255 * inverse + 127) ~/ 255;
        rgb[dst++] = (rgba[src + 2] * alpha + 255 * inverse + 127) ~/ 255;
      }
    }
    return OcrImage(rgb, width, height);
  }

  final Uint8List rgb;
  final int width;
  final int height;
}

/// Pixels decoded by the Flutter engine on the root isolate.
class PlatformPixels {
  const PlatformPixels(this.rgba, this.width, this.height);
  final Uint8List rgba;
  final int width;
  final int height;
}

/// Decodes an encoded image with the platform codec on the root isolate.
/// Background isolates cannot reach Flutter's image decoder registry, so the
/// caller must run this before handing pixels to the OCR worker. Returns null
/// when the platform codec rejects the input, or squashes a picture beyond the
/// GPU texture limit, so callers can fall back to the pure-Dart decoder in the
/// worker.
Future<PlatformPixels?> decodePlatformPixels(Uint8List bytes) async {
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    codec = await descriptor.instantiateCodec();
    final frame = await codec.getNextFrame();
    image = frame.image;
    if (image.width != descriptor.width || image.height != descriptor.height) {
      return null;
    }
    final data = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    if (data == null) return null;
    final rgba = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    return PlatformPixels(rgba, image.width, image.height);
  } catch (_) {
    return null;
  } finally {
    image?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer?.dispose();
  }
}
