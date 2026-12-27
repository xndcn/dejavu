import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:image/image.dart' as im;

import 'forum_avif.dart';
import 'forum_image_store.dart';

typedef _Whole = ({Uint8List rgba, int width, int height});
typedef _Pixels = ({TransferableTypedData rgba, int width, int height});

/// Decodes horizontal strips of a cached picture at close to its own
/// resolution.
///
/// A picture much taller than the screen cannot be one texture: the engine
/// clamps each side to the GPU limit on its own, which squashes it. Android
/// reads only the requested rows. Elsewhere, and for formats the platform
/// cannot read by region, the file is decoded once off the main isolate and
/// cut into strips.
final class ForumImageRegions {
  ForumImageRegions(this.image);

  static const _channel = MethodChannel('dejavu/image_region');

  /// The fallback holds every pixel at once, so it declines larger files.
  static const _maxFallbackPixels = 48 * 1000 * 1000;

  /// Texture height every supported GPU can hold.
  static const overviewHeight = 4096;

  final CachedForumImage image;

  Future<_Whole>? _whole;

  /// Widest decode of the whole picture within [overviewHeight].
  static int overviewWidth(CachedForumImage image) {
    final (:width, :height) = image.info.dimensions;
    return math.max(1, (overviewHeight * width / height).floor());
  }

  /// How to sample strips of [image] shown [targetWidth] physical pixels wide,
  /// or null when the overview alone is about as sharp as that can look.
  ///
  /// The result is the coarsest power of two that still fills the target.
  static int? sampleFor(CachedForumImage image, num targetWidth) {
    if (image.info.animated) return null;
    final source = image.info.dimensions.width;
    if (overviewWidth(image) * 1.1 >= math.min(targetWidth, source)) {
      return null;
    }
    var sample = 1;
    while (source ~/ (sample * 2) >= targetWidth) {
      sample *= 2;
    }
    return sample;
  }

  /// Decodes source rows [top] (inclusive) to [bottom] (exclusive), with one
  /// decoded pixel for every [sample] source pixels along each side.
  Future<ui.Image> decode(int top, int bottom, {int sample = 1}) async {
    if (Platform.isAndroid && _whole == null && image.info.mimeExt != 'avif') {
      try {
        return await _decodeOnAndroid(top, bottom, sample);
      } on PlatformException catch (error) {
        // Rotated or unusual files take the whole-picture path below, which
        // needs far more memory than the strip that just did not fit.
        if (error.code == 'region_out_of_memory') rethrow;
      }
    }
    final whole = await (_whole ??= _decodeWhole());
    final first = top.clamp(0, whole.height - 1);
    final last = bottom.clamp(first + 1, whole.height);
    final stride = whole.width * 4;
    return _upload(
      Uint8List.sublistView(whole.rgba, first * stride, last * stride),
      whole.width,
      last - first,
      sample: sample,
    );
  }

  /// Lets go of pixels kept for further strips. They are read again on demand.
  void release() => _whole = null;

  Future<ui.Image> _decodeOnAndroid(int top, int bottom, int sample) async {
    final dimensions = image.info.dimensions;
    final region = await _channel.invokeMapMethod<String, Object?>('decode', {
      'path': image.file.path,
      'width': dimensions.width,
      'height': dimensions.height,
      'top': top,
      'bottom': bottom,
      'sample': sample,
    });
    if (region case {
      'rgba': final Uint8List rgba,
      'width': final int width,
      'height': final int height,
    }) {
      return _upload(rgba, width, height);
    }
    throw PlatformException(code: 'invalid_region');
  }

  Future<_Whole> _decodeWhole() async {
    final (:width, :height) = image.info.dimensions;
    if (width * height > _maxFallbackPixels) {
      throw const FormatException('Picture too large to decode in strips');
    }
    final path = image.file.path;
    final avif = image.info.mimeExt == 'avif';
    final pixels = await Isolate.run(() => _readPixels(path, avif));
    return (
      rgba: pixels.rgba.materialize().asUint8List(),
      width: pixels.width,
      height: pixels.height,
    );
  }

  static Future<ui.Image> _upload(
    Uint8List rgba,
    int width,
    int height, {
    int sample = 1,
  }) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      descriptor = ui.ImageDescriptor.raw(
        buffer,
        width: width,
        height: height,
        pixelFormat: ui.PixelFormat.rgba8888,
      );
      codec = await descriptor.instantiateCodec(
        targetWidth: (width / sample).ceil(),
        targetHeight: (height / sample).ceil(),
      );
      return (await codec.getNextFrame()).image;
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }
}

/// Reads the first frame as premultiplied RGBA.
_Pixels _readPixels(String path, bool avif) {
  im.Image? image;
  if (avif) {
    final frame = firstForumAvifFrame(path);
    image = im.Image.fromBytes(
      width: frame.width,
      height: frame.height,
      bytes: frame.rgba.buffer,
      bytesOffset: frame.rgba.offsetInBytes,
      numChannels: 4,
    );
  } else {
    image = im.decodeImage(File(path).readAsBytesSync(), frame: 0);
  }
  if (image == null) throw const FormatException('Unreadable picture');
  final exif = image.exif.imageIfd;
  if (exif.hasOrientation && exif.orientation != 1) {
    image = im.bakeOrientation(image);
  }
  // AVIF frames arrive premultiplied, as the engine expects.
  final premultiply = !avif && image.hasAlpha;
  if (image.format != im.Format.uint8 ||
      image.hasPalette ||
      image.numChannels != 4) {
    image = image.convert(format: im.Format.uint8, numChannels: 4, alpha: 255);
  }
  final rgba = image.getBytes(order: im.ChannelOrder.rgba);
  if (premultiply) {
    for (var i = 0; i < rgba.length; i += 4) {
      final alpha = rgba[i + 3];
      if (alpha == 255) continue;
      rgba[i] = (rgba[i] * alpha + 127) ~/ 255;
      rgba[i + 1] = (rgba[i + 1] * alpha + 127) ~/ 255;
      rgba[i + 2] = (rgba[i + 2] * alpha + 127) ~/ 255;
    }
  }
  return (
    rgba: TransferableTypedData.fromList([rgba]),
    width: image.width,
    height: image.height,
  );
}
