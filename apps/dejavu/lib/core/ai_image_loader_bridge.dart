import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:ai_core/ai_core.dart';
import 'package:crypto/crypto.dart';
import 'package:forum_core/forum_core.dart';
import 'package:image/image.dart' as im;

import 'forum_image_store.dart';
import 'ocr/engine.dart';
import 'ocr_service.dart';

final class AiImageLoaderBridge implements AiImageLoader, AiImageOcr {
  const AiImageLoaderBridge(this.store, this.referer, {this.ocr});
  final OcrService? ocr;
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
    final file = await _file(target, detail, cancelToken);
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
    await ocr?.initialized;
    cancelToken.check();
    return result;
  }

  Future<CachedForumImage?> _file(
    AiImageTarget target,
    LlmImageDetail detail,
    LlmCancelToken cancelToken,
  ) async {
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
    return file;
  }

  @override
  bool get ocrEnabled => ocr?.enabled == true;
  @override
  ForumCancellation? get ocrGeneration => ocr?.generation;

  @override
  Future<AiOcrPage?> readText(
    AiImageTarget target,
    LlmCancelToken token,
  ) async {
    token.check();
    if (!ocrEnabled) return null;
    final original = await _file(target, LlmImageDetail.high, token);
    if (original == null) return null;
    final url = target.image.url;
    // Cancelling an AI question must not interrupt a gallery subscriber.
    final stop = Completer<OcrDocument?>();
    final detach = token.addListener(() => stop.complete(null));
    try {
      final doc = await Future.any([
        stop.future,
        ocr!.recognize(url, original, origin: target.ocrOrigin),
      ]);
      token.check();
      return doc == null ? null : ocr!.page(url);
    } finally {
      detach();
    }
  }

  @override
  Future<List<LlmImageAttachment>?> viewRegions(
    AiImageTarget target,
    AiOcrPage page,
    List<AiOcrRange> ranges,
    LlmCancelToken token,
  ) async {
    token.check();
    final url = target.image.url;
    final doc = ocr?.snapshot(url, page.revision);
    final original = store.cached(url);
    if (doc == null ||
        original == null ||
        ranges.isEmpty ||
        ranges.length > 4 ||
        ranges.any(
          (r) =>
              r.start < 1 ||
              r.end < r.start ||
              r.end > doc.lines.length ||
              r.end - r.start >= 4,
        )) {
      return null;
    }
    final images = await _cropRegions(original, doc, page.revision, ranges);
    token.check();
    return ocr?.snapshot(url, page.revision) == doc ? images : null;
  }

  @override
  Future<void> correctText(
    AiImageTarget target,
    AiOcrPage page,
    Map<int, String> replacements,
    LlmCancelToken token,
  ) async {
    token.check();
    final url = target.image.url;
    final original = store.cached(url);
    if (!ocrEnabled ||
        original == null ||
        !await _matches(original, page.revision)) {
      return;
    }
    await ocr!.correct(url, page.revision, replacements, token);
  }
}

Future<bool> _matches(CachedForumImage file, String revision) =>
    Isolate.run(() async {
      final digest = await sha256.bind(file.file.openRead()).first;
      return revision.startsWith('$digest:');
    });

Future<List<LlmImageAttachment>?> _cropRegions(
  CachedForumImage file,
  OcrDocument doc,
  String revision,
  List<AiOcrRange> ranges,
) => Isolate.run(() {
  final bytes = file.file.readAsBytesSync();
  if (!revision.startsWith('${sha256.convert(bytes)}:')) return null;
  final image = decodePixels(bytes, file.info.mimeExt == 'avif');
  if (doc.width != image.width || doc.height != image.height) return null;
  return [for (final r in ranges) _crop(image, doc, r)];
});

LlmImageAttachment _crop(im.Image image, OcrDocument doc, AiOcrRange range) {
  final lines = doc.lines.sublist(range.start - 1, range.end);
  final bounds = lines
      .map((l) => l.rect)
      .reduce((a, b) => a.expandToInclude(b));
  final pad = (lines.first.rect.height * .7).ceil().clamp(12, 80);
  final x = math.max(0, bounds.left.floor() - pad);
  final y = math.max(0, bounds.top.floor() - pad);
  final crop = im.copyCrop(
    image,
    x: x,
    y: y,
    width: math.min(image.width, bounds.right.ceil() + pad) - x,
    height: math.min(image.height, bounds.bottom.ceil() + pad) - y,
  );
  return _prepare(crop, LlmImageDetail.high, quality: 95);
}

/// Reconstruct from pixels only. No EXIF, ICC, comment or thumbnail is copied.
Future<LlmImageAttachment> prepareImageAttachment(
  String path,
  bool avif,
  LlmImageDetail detail,
) => Isolate.run(() {
  try {
    return _prepare(decodePixels(File(path).readAsBytesSync(), avif), detail);
  } on FormatException {
    throw const LlmOtherException('无法解码该配图。');
  }
});

LlmImageAttachment _prepare(
  im.Image oriented,
  LlmImageDetail detail, {
  int quality = 84,
}) {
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
    base64Data: base64Encode(im.encodeJpg(clean, quality: quality)),
    detail: detail,
    width: w,
    height: h,
  );
}
