import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:avif_native/avif_native.dart';
import 'package:flutter/painting.dart';

Future<({int width, int height})> describeForumAvif(String path) =>
    Isolate.run(() {
      final frame = firstForumAvifFrame(path);
      return (width: frame.width, height: frame.height);
    });

Future<AvifFrame> _decodeFirst(String path) =>
    Isolate.run(() => firstForumAvifFrame(path));

AvifFrame firstForumAvifFrame(String path) {
  final decoder = AvifDecoder(
    File(path).readAsBytesSync(),
    premultiplyAlpha: true,
  );
  try {
    return decoder.getNextFrame();
  } finally {
    decoder.dispose();
  }
}

/// Provides the AVIF cover frame for Flutter engines without an AVIF decoder.
/// The cache and export still point at the original AVIF container.
final class ForumAvifFileImage extends FileImage {
  const ForumAvifFileImage(super.file, {this.width, this.height});

  final int? width;
  final int? height;

  @override
  ImageStreamCompleter loadImage(FileImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(_load(key.file.path, key.scale));

  Future<ImageInfo> _load(String path, double scale) async {
    try {
      final frame = await _decodeFirst(path);
      final buffer = await ui.ImmutableBuffer.fromUint8List(frame.rgba);
      try {
        final descriptor = ui.ImageDescriptor.raw(
          buffer,
          width: frame.width,
          height: frame.height,
          pixelFormat: ui.PixelFormat.rgba8888,
        );
        try {
          final ratio = math.min(
            width == null ? 1.0 : width! / frame.width,
            height == null ? 1.0 : height! / frame.height,
          );
          final codec = await descriptor.instantiateCodec(
            targetWidth: math.max(1, (frame.width * ratio).round()),
            targetHeight: math.max(1, (frame.height * ratio).round()),
          );
          try {
            final decoded = await codec.getNextFrame();
            return ImageInfo(image: decoded.image, scale: scale);
          } finally {
            codec.dispose();
          }
        } finally {
          descriptor.dispose();
        }
      } finally {
        buffer.dispose();
      }
    } catch (_) {
      PaintingBinding.instance.imageCache.evict(this);
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is ForumAvifFileImage &&
      other.file.path == file.path &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(file.path, width, height);
}
