import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:forum_core/forum_core.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

/// Result of preprocessing a picked image for forum upload.
final class ProcessedComposeImage {
  const ProcessedComposeImage({
    required this.attachment,
    required this.convertedToJpeg,
  });

  final ComposeAttachment attachment;
  final bool convertedToJpeg;
}

/// Validation failure thrown when raw upload mode rejects an unsupported or
/// oversized image before hitting the forum server.
final class ComposeImageValidationException implements Exception {
  const ComposeImageValidationException(
    this.message, {
    required this.sourcePath,
    required this.canAutoConvert,
  });

  final String message;
  final String sourcePath;
  final bool canAutoConvert;

  @override
  String toString() => message;
}

/// Background-isolate image preprocessor & draft staging manager.
///
/// Default behavior (`optimize == true`):
/// - Copies image into `<supportDir>/compose_drafts/<draftId>/`.
/// - Keeps animated/static GIF intact when `<= maxBytes` (so animations survive).
/// - Converts HEIC/WebP/BMP/oversized images or JPEG/PNG with EXIF metadata into
///   clean, EXIF-free JPEG under `7.5 MiB` (safe headroom below 4D4Y's `8 MiB` cap).
///
/// Raw mode (`optimize == false`):
/// - Enforces local preflight validation against allowed extensions
///   (`jpg, jpeg, gif, png, bmp`) and `maxAttachBytes` (`8 MiB`), throwing
///   [ComposeImageValidationException] with `canAutoConvert: true` so the UI can
///   offer a one-tap "转为 JPG 并压缩" fix.
class ComposeImageProcessor {
  ComposeImageProcessor({required this.rootDirPath});

  final String rootDirPath;

  static const int defaultMaxBytes = 8 * 1024 * 1024;
  static const int safeTargetBytes = 7500 * 1024; // 7.5 MB headroom
  static const Set<String> defaultAllowedExtensions = <String>{
    'jpg',
    'jpeg',
    'gif',
    'png',
    'bmp',
  };

  Directory draftDirectory(String draftId) {
    final safeName = draftId.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return Directory(p.join(rootDirPath, 'compose_drafts', safeName));
  }

  /// Removes all staged local image files belonging to [draftId].
  Future<void> cleanupDraftFiles(String draftId) async {
    final dir = draftDirectory(draftId);
    if (await dir.exists()) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
  }

  /// Removes a single staged attachment file if it lives under `compose_drafts/`.
  Future<void> deleteStagedFile(String filePath) async {
    if (filePath.isEmpty) return;
    final normalizedRoot = p.normalize(p.join(rootDirPath, 'compose_drafts'));
    final normalizedPath = p.normalize(filePath);
    if (!p.isWithin(normalizedRoot, normalizedPath)) return;
    final file = File(normalizedPath);
    if (await file.exists()) {
      try {
        await file.delete();
      } catch (_) {}
    }
  }

  /// Preprocesses [sourcePath] into `<rootDir>/compose_drafts/<draftId>/` in a
  /// background Isolate and returns a staged [ComposeAttachment].
  Future<ProcessedComposeImage> prepareImage({
    required String draftId,
    required String sourcePath,
    required bool optimize,
    int maxBytes = defaultMaxBytes,
    Set<String> allowedExtensions = defaultAllowedExtensions,
    bool useIsolate = true,
  }) async {
    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists()) {
      throw ComposeImageValidationException(
        '找不到所选图片文件',
        sourcePath: sourcePath,
        canAutoConvert: false,
      );
    }

    final rawBytes = await sourceFile.readAsBytes();
    final originalSize = rawBytes.length;
    final ext = p.extension(sourcePath).replaceFirst('.', '').toLowerCase();
    final baseName = p.basenameWithoutExtension(sourcePath);

    if (!optimize) {
      if (!allowedExtensions.contains(ext)) {
        throw ComposeImageValidationException(
          '当前为原图直传，4D4Y 不支持 .$ext 格式（仅支持 ${allowedExtensions.join('/')}）',
          sourcePath: sourcePath,
          canAutoConvert: true,
        );
      }
      if (originalSize > maxBytes) {
        final mb = (originalSize / (1024 * 1024)).toStringAsFixed(1);
        final capMb = (maxBytes / (1024 * 1024)).toStringAsFixed(0);
        throw ComposeImageValidationException(
          '原图体积 ${mb}MB 超出论坛 ${capMb}MB 上限，可一键压缩转 JPG 后上传',
          sourcePath: sourcePath,
          canAutoConvert: true,
        );
      }
    }

    final dir = draftDirectory(draftId);
    await dir.create(recursive: true);
    final localId = 'img_${DateTime.now().toUtc().microsecondsSinceEpoch}';

    final work = _ImageWorkInput(
      rawBytes: rawBytes,
      ext: ext,
      optimize: optimize,
      maxBytes: maxBytes,
      targetBytes: maxBytes < safeTargetBytes ? maxBytes : safeTargetBytes,
    );

    final processed = useIsolate
        ? await Isolate.run(() => _processImageBytes(work))
        : _processImageBytes(work);

    final outExt = processed.outputExtension;
    final outFilename = '${_sanitizeFilename(baseName)}.$outExt';
    final outPath = p.join(dir.path, '${localId}_$outFilename');
    await File(outPath).writeAsBytes(processed.bytes, flush: true);

    return ProcessedComposeImage(
      convertedToJpeg: processed.convertedToJpeg,
      attachment: ComposeAttachment(
        localId: localId,
        filePath: outPath,
        filename: outFilename,
        sizeBytes: processed.bytes.length,
        originalSizeBytes: originalSize,
        width: processed.width,
        height: processed.height,
        optimized: processed.optimized,
        exifStripped: processed.exifStripped,
      ),
    );
  }

  /// Prepares raw image bytes directly (e.g. from clipboard paste).
  Future<ProcessedComposeImage> prepareImageBytes({
    required String draftId,
    required Uint8List rawBytes,
    String filenameHint = 'clipboard.png',
    required bool optimize,
    int maxBytes = defaultMaxBytes,
    bool useIsolate = true,
  }) async {
    final dir = draftDirectory(draftId);
    await dir.create(recursive: true);
    final localId = 'img_${DateTime.now().toUtc().microsecondsSinceEpoch}';
    final ext = p.extension(filenameHint).replaceFirst('.', '').toLowerCase();
    final work = _ImageWorkInput(
      rawBytes: rawBytes,
      ext: ext.isEmpty ? 'png' : ext,
      optimize: optimize,
      maxBytes: maxBytes,
      targetBytes: maxBytes < safeTargetBytes ? maxBytes : safeTargetBytes,
    );
    final processed = useIsolate
        ? await Isolate.run(() => _processImageBytes(work))
        : _processImageBytes(work);
    final outExt = processed.outputExtension;
    final outFilename =
        '${_sanitizeFilename(p.basenameWithoutExtension(filenameHint))}.$outExt';
    final outPath = p.join(dir.path, '${localId}_$outFilename');
    await File(outPath).writeAsBytes(processed.bytes, flush: true);

    return ProcessedComposeImage(
      convertedToJpeg: processed.convertedToJpeg,
      attachment: ComposeAttachment(
        localId: localId,
        filePath: outPath,
        filename: outFilename,
        sizeBytes: processed.bytes.length,
        originalSizeBytes: rawBytes.length,
        width: processed.width,
        height: processed.height,
        optimized: processed.optimized,
        exifStripped: processed.exifStripped,
      ),
    );
  }

  static String _sanitizeFilename(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[^A-Za-z0-9._\-\u4E00-\u9FFF]'), '_')
        .trim();
    return cleaned.isEmpty ? 'image' : cleaned;
  }

  static String formatBytes(int bytes) {
    if (bytes < 1024) return '${bytes}B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

final class _ImageWorkInput {
  const _ImageWorkInput({
    required this.rawBytes,
    required this.ext,
    required this.optimize,
    required this.maxBytes,
    required this.targetBytes,
  });

  final Uint8List rawBytes;
  final String ext;
  final bool optimize;
  final int maxBytes;
  final int targetBytes;
}

final class _ImageWorkOutput {
  const _ImageWorkOutput({
    required this.bytes,
    required this.outputExtension,
    required this.optimized,
    required this.exifStripped,
    required this.convertedToJpeg,
    this.width,
    this.height,
  });

  final Uint8List bytes;
  final String outputExtension;
  final bool optimized;
  final bool exifStripped;
  final bool convertedToJpeg;
  final int? width;
  final int? height;
}

_ImageWorkOutput _processImageBytes(_ImageWorkInput input) {
  final isGifMagic =
      input.rawBytes.length >= 6 &&
      input.rawBytes[0] == 0x47 &&
      input.rawBytes[1] == 0x49 &&
      input.rawBytes[2] == 0x46;

  // Preserve GIF (including animated GIF) when within limit.
  if (isGifMagic && input.rawBytes.length <= input.maxBytes) {
    final decoded = img.decodeGif(input.rawBytes);
    return _ImageWorkOutput(
      bytes: input.rawBytes,
      outputExtension: 'gif',
      optimized: false,
      exifStripped: false,
      convertedToJpeg: false,
      width: decoded?.width,
      height: decoded?.height,
    );
  }

  final decoded = img.decodeImage(input.rawBytes);
  if (decoded == null) {
    // Unknown/undecodable format (e.g. platform-specific HEIC without native codec):
    if (!input.optimize &&
        ComposeImageProcessor.defaultAllowedExtensions.contains(input.ext) &&
        input.rawBytes.length <= input.maxBytes) {
      return _ImageWorkOutput(
        bytes: input.rawBytes,
        outputExtension: input.ext,
        optimized: false,
        exifStripped: false,
        convertedToJpeg: false,
      );
    }
    throw ComposeImageValidationException(
      '无法解码该图片格式（.${input.ext}），请先转换为 JPG 或 PNG 后重试',
      sourcePath: '',
      canAutoConvert: false,
    );
  }

  if (!input.optimize) {
    final normalizedExt = input.ext.isEmpty ? 'jpg' : input.ext;
    return _ImageWorkOutput(
      bytes: input.rawBytes,
      outputExtension: normalizedExt,
      optimized: false,
      exifStripped: false,
      convertedToJpeg: false,
      width: decoded.width,
      height: decoded.height,
    );
  }

  // Apply EXIF orientation into pixels and drop all EXIF metadata by re-encoding.
  var working = img.bakeOrientation(decoded);
  // Strip any carried EXIF object explicitly before encoding.
  working.exif.clear();

  // Keep transparent PNG when small enough & valid format; otherwise convert to clean JPEG.
  final isPng = input.ext == 'png';
  if (isPng && working.hasAlpha && input.rawBytes.length <= input.targetBytes) {
    final cleanPng = Uint8List.fromList(img.encodePng(working, level: 6));
    if (cleanPng.length <= input.targetBytes) {
      return _ImageWorkOutput(
        bytes: cleanPng,
        outputExtension: 'png',
        optimized: cleanPng.length < input.rawBytes.length,
        exifStripped: true,
        convertedToJpeg: false,
        width: working.width,
        height: working.height,
      );
    }
  }

  // Re-encode to JPEG with adaptive quality & long-edge downscale until under targetBytes.
  var quality = 88;
  var encoded = Uint8List.fromList(img.encodeJpg(working, quality: quality));
  var resized = false;

  while (encoded.length > input.targetBytes && quality > 58) {
    quality -= 10;
    encoded = Uint8List.fromList(img.encodeJpg(working, quality: quality));
  }

  while (encoded.length > input.targetBytes &&
      (working.width > 1280 || working.height > 1280)) {
    final nextW = (working.width * 0.78).round().clamp(640, working.width);
    final nextH = (working.height * 0.78).round().clamp(640, working.height);
    working = img.copyResize(
      working,
      width: nextW,
      height: nextH,
      interpolation: img.Interpolation.linear,
    );
    resized = true;
    encoded = Uint8List.fromList(img.encodeJpg(working, quality: quality));
  }

  final converted = input.ext != 'jpg' && input.ext != 'jpeg';
  return _ImageWorkOutput(
    bytes: encoded,
    outputExtension: 'jpg',
    optimized: resized || converted || encoded.length < input.rawBytes.length,
    exifStripped: true,
    convertedToJpeg: converted,
    width: working.width,
    height: working.height,
  );
}
