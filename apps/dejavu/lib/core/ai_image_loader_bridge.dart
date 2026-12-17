import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:ai_core/ai_core.dart';
import 'package:forum_core/forum_core.dart';
import 'package:image/image.dart' as im;

import 'forum_avif.dart';
import 'forum_image_store.dart';

final class AiImageLoaderBridge implements AiImageLoader {
  const AiImageLoaderBridge(this.store, this.referer);
  final ForumImageStore store;
  final Uri Function(String) referer;
  @override
  bool isCached(ImageBlock image) =>
      store.hasLocalCopy(ForumImageSource(image.url, thumbUrl: image.thumbUrl));

  @override
  Future<LlmImageAttachment> load(
    AiImageTarget target, {
    required LlmImageDetail detail,
    required LlmCancelToken cancelToken,
  }) async {
    cancelToken.check();
    final image = target.image;
    final source = ForumImageSource(
      image.url,
      thumbUrl: image.thumbUrl,
      referer: referer(target.threadId),
      validate: ExternalUrlFetcher().validateSsrf,
    );
    var file = detail == LlmImageDetail.high
        ? store.cached(image.url)
        : store.bestCached(source);
    if (file == null || !await file.file.exists()) {
      cancelToken.check();
      file = await store.ensureVisionImage(source, cancelToken);
    }
    cancelToken.check();
    if (file == null) {
      throw LlmOtherException(
        store.watch(target.image.url).value.failure ?? '未取得原图',
      );
    }
    final result = await prepareImageAttachment(
      file.file.path,
      file.info.mimeExt == 'avif',
      detail,
    );
    cancelToken.check();
    return result;
  }
}

/// Reconstruct from pixels only. No EXIF, ICC, comment or thumbnail is copied.
Future<LlmImageAttachment> prepareImageAttachment(
  String path,
  bool avif,
  LlmImageDetail detail,
) => Isolate.run(() {
  final im.Image? decoded;
  if (avif) {
    final frame = firstForumAvifFrame(path);
    decoded = im.Image.fromBytes(
      width: frame.width,
      height: frame.height,
      bytes: frame.rgba.buffer,
      bytesOffset: frame.rgba.offsetInBytes,
      numChannels: 4,
    );
  } else {
    decoded = im.decodeImage(File(path).readAsBytesSync(), frame: 0);
  }
  if (decoded == null) throw const LlmOtherException('无法解码该配图。');
  final oriented = im.bakeOrientation(decoded);
  final (edge, area) = switch (detail) {
    LlmImageDetail.high => (1568, 2097152),
    LlmImageDetail.auto => (1024, 1048576),
    LlmImageDetail.low => (768, 589824),
  };
  final ratio = math.min(
    1.0,
    math.min(
      edge / math.max(oriented.width, oriented.height),
      math.sqrt(area / (oriented.width * oriented.height)),
    ),
  );
  final w = math.max(1, (ratio * oriented.width).floor()),
      h = math.max(1, (ratio * oriented.height).floor());
  final resized = ratio < 1
      ? im.copyResize(
          oriented,
          width: w,
          height: h,
          interpolation: im.Interpolation.average,
        )
      : oriented;
  final clean = im.Image(width: w, height: h, numChannels: 3);
  im.fill(clean, color: im.ColorRgb8(255, 255, 255));
  im.compositeImage(clean, resized);
  return LlmImageAttachment(
    mimeType: 'image/jpeg',
    base64Data: base64Encode(im.encodeJpg(clean, quality: 84)),
    detail: detail,
    width: w,
    height: h,
  );
});
