import 'dart:async';
import 'dart:convert';
import 'dart:math' show min;

import 'package:forum_core/forum_core.dart';

import 'editorial_request.dart';
import 'llm_provider.dart';
import 'llm_trace.dart';
import 'progress.dart';
import 'prompt_registry.dart';
import 'stores.dart';

part 'image_ocr.dart';

/// Only the host and the VFS can construct targets. Tool input never supplies a URL.
final class AiImageTarget {
  const AiImageTarget({
    required this.threadId,
    required this.postId,
    required this.floor,
    required this.imageIndex,
    required this.image,
    required this.ref,
  });
  final String threadId, postId, ref;
  final int? floor;
  final int imageIndex;
  final ImageBlock image;
  String get key => forumImageKey(image.url);
  String get label =>
      '图$imageIndex·#${floor ?? ref.split('#').last.split('·').first}';
}

abstract interface class AiImageLoader {
  bool isCached(ImageBlock image);
  Future<LlmImageAttachment> load(
    AiImageTarget target, {
    required LlmImageDetail detail,
    required LlmCancelToken cancelToken,
  });
}

typedef ImageInspection = ({
  String answer,
  List<StoredImageReading> readings,
  List<String> failures,
});

final class ImageReadingService {
  const ImageReadingService({
    required this.request,
    required this.store,
    required this.loader,
  });
  final EditorialRequest request;
  final AiImageReadingStore store;
  final AiImageLoader loader;

  Future<Map<String, StoredImageReading>> forPosts(
    String siteId,
    Iterable<Post> posts,
  ) => store.loadByKeys(
    siteId,
    posts
        .expand((p) => p.content.collectImages())
        .map((i) => forumImageKey(i.url)),
  );

  Future<StoredImageReading> readImage({
    required String siteId,
    required String threadId,
    required String postId,
    required int? floor,
    required int imageIndex,
    required String imageUrl,
    String? attachmentId,
    String? thumbUrl,
    bool forceReread = false,
    LlmCancelToken? cancelToken,
    ProgressCallback? onProgress,
    AiRunTraceController? trace,
  }) async {
    final token = cancelToken ?? LlmCancelToken();
    token.check();
    final target = AiImageTarget(
      threadId: threadId,
      postId: postId,
      floor: floor,
      imageIndex: imageIndex,
      image: ImageBlock(
        url: imageUrl,
        attachmentId: attachmentId,
        thumbUrl: thumbUrl,
      ),
      ref: '#${floor ?? 1}·$imageIndex',
    );
    if (!forceReread) {
      final cached = await store.loadByKey(siteId, target.key);
      token.check();
      if (cached != null && cached.detailLevel == 'high') return cached;
    }
    final result = await inspect(
      siteId,
      [target],
      '客观描述这张图，提取关键原文与数字。',
      detail: LlmImageDetail.high,
      manual: true,
      cancelToken: token,
      onProgress: onProgress,
      trace: trace,
    );
    return result.readings.single;
  }

  Future<ImageInspection> inspect(
    String siteId,
    List<AiImageTarget> requested,
    String question, {
    required LlmImageDetail detail,
    required LlmCancelToken cancelToken,
    bool manual = false,
    ProgressCallback? onProgress,
    AiRunTraceController? trace,
    void Function(Map<AiImageTarget, LlmImageAttachment>)? onPrepared,
  }) async {
    cancelToken.check();
    final provider = request.provider;
    if (provider is! LlmVisionProvider ||
        !(provider as LlmVisionProvider).visionSupported) {
      throw const LlmVisionUnsupportedException();
    }
    await request.checkBudget(request.clock().toUtc());
    final prepared = <AiImageTarget, LlmImageAttachment>{};
    final failures = <String>[];
    onProgress?.call(
      const AiStageProgress(
        stepIndex: 1,
        totalSteps: 3,
        fraction: 0,
        title: '准备图片',
        detail: '读取缓存与安全缩放',
      ),
    );
    for (final target in requested) {
      cancelToken.check();
      try {
        prepared[target] = await loader.load(
          target,
          detail: detail,
          cancelToken: cancelToken,
        );
      } on LlmOtherException catch (e) {
        failures.add('${target.ref} ${e.message}');
      } on LlmException {
        rethrow;
      } on Exception {
        failures.add('${target.ref} 配图加载失败');
      }
    }
    cancelToken.check();
    if (prepared.isEmpty) {
      throw LlmOtherException(failures.join('、'));
    }
    // Keep the original refs through every OCR round and archive only those
    // images whose pixels were actually submitted.
    final targets = prepared.keys.toList();
    final attachments = prepared.values.toList();
    onPrepared?.call(prepared);
    final scope = failures.isEmpty
        ? ''
        : '本批有图片未取得。仅描述图片顺序中列出的图号，涉及缺图的对照请明确回答无法比较，不得推断缺失内容。\n';
    onProgress?.call(
      AiStageProgress(
        stepIndex: 2,
        totalSteps: 3,
        fraction: 1 / 3,
        title: '正在读图',
        detail: '主模型解析中 · ${attachments.length} 张',
      ),
    );
    final prompt = await request.prompts.resolve(
      AiPromptKey.imageReadingPrompt,
    );
    final ocr = switch (loader) {
      AiImageOcr host when host.ocrEnabled => _OcrInspection(
        host,
        targets,
        cancelToken,
        onProgress,
      ),
      _ => null,
    };
    var raw = '';
    Map<String, dynamic>? json;
    Future<void> ask(
      String rules,
      String stage, {
      bool includeEvidence = false,
    }) async {
      cancelToken.check();
      final evidence = includeEvidence ? ocr! : null;
      Future<({String text, LlmUsage usage})> send(LlmCancelToken token) =>
          request.stream(
            siteId,
            AiFeature.imageReading,
            [
              LlmMessage.system('${prompt.text}$rules'),
              LlmMessage.user(
                '图片顺序：${targets.map((t) => t.ref).join('、')}\n$scope$question\n'
                '${evidence?.evidence ?? ""}\n只输出 JSON。',
              ),
            ],
            images: [...attachments, ...?evidence?.crops.values],
            responseFormat: const LlmResponseFormat.jsonObject(),
            streaming: false,
            cancelToken: token,
            beforeDispatch: evidence?.checkAccess,
            stageLabel: stage,
            runTraceController: trace,
          );
      final response =
          await (evidence?.withEvidence(send) ?? send(cancelToken));
      cancelToken.check();
      raw = response.text.trim();
      json = _decode(raw);
    }

    await ask(ocr == null ? '' : imageOcrReadRules, 'AI 读图');
    final read = json?['read_image_text'];
    if (ocr != null && read is List && read.isNotEmpty) {
      await ocr.read(read);
      await ask(
        ocr.pages.isEmpty ? imageOcrFinishRules : imageOcrZoomRules,
        '核对端侧文字',
        includeEvidence: true,
      );
      final zoom = json?['zoom_lines'];
      if (ocr.pages.isNotEmpty && zoom is List && zoom.isNotEmpty) {
        await ocr.zoom(zoom);
        await ask(imageOcrFinishRules, '核对原图局部', includeEvidence: true);
      }
    }
    // An invalid or repeated request is not a reading, even if a provider
    // also supplied a partial draft. Never publish its tool text or edits.
    if ((json == null && (raw.startsWith('{') || raw.startsWith('```json'))) ||
        json?.containsKey('read_image_text') == true ||
        json?.containsKey('zoom_lines') == true) {
      throw const LlmOtherException('读图结果不完整，请重试。');
    }
    onProgress?.call(
      const AiStageProgress(
        stepIndex: 3,
        totalSteps: 3,
        fraction: 2 / 3,
        title: '保存读图档案',
      ),
    );
    final answer = DiagnosticText.redact(
      // The generic credentials scrubber treats a JSON 'answer' as a login
      // challenge reply. Prefer 'finding', retaining old-provider compatibility.
      json?['finding']?.toString() ??
          json?['answer']?.toString() ??
          (json == null ? raw : ''),
    );
    final entries = json?['readings'];
    final readings = <StoredImageReading>[];
    final now = request.clock().millisecondsSinceEpoch;
    for (final target in targets) {
      final matches = entries is List
          ? entries
                .whereType<Map<String, dynamic>>()
                .where((e) => e['ref'] == target.ref)
                .take(2)
                .toList()
          : const <Map<String, dynamic>>[];
      final entry = matches.firstOrNull;
      // Never associate an unlabelled multi-image answer with a specific image.
      if (entry == null && requested.length > 1) continue;
      final summary = _clip(
        entry?['summary'] ?? (requested.length == 1 ? answer : ''),
        160,
      );
      final excerpt = _clip(entry?['ocr'], 3000);
      if (summary.isEmpty && excerpt.isEmpty) continue;
      final label = _clip(entry?['short_label'], 18);
      final old = await store.loadByKey(siteId, target.key);
      final high = detail == LlmImageDetail.high;
      final reading = StoredImageReading(
        siteId: siteId,
        imageKey: target.key,
        imageUrl: target.image.url,
        attachmentId: target.image.attachmentId,
        threadId: target.threadId,
        postId: target.postId,
        floor: target.floor,
        imageIndex: target.imageIndex,
        shortLabel: label.isEmpty
            ? _clip(summary.isEmpty ? excerpt : summary, 18)
            : label,
        summaryText: summary,
        ocrText: excerpt,
        detailLevel: high ? 'high' : 'standard',
        source: manual ? 'manual' : 'auto_tool',
        model: request.model,
        createdAtMs: old?.createdAtMs ?? now,
        updatedAtMs: now,
      );
      cancelToken.check();
      if (manual || old == null || (high && old.detailLevel != 'high')) {
        await store.upsert(reading);
      }
      if (matches.length == 1) {
        await ocr?.save(target, matches.single['corrections']);
      }
      readings.add(reading);
    }
    if (readings.isEmpty && manual) {
      throw const LlmOtherException('未得到有效图注，请重试。');
    }
    return (answer: answer, readings: readings, failures: failures);
  }

  static Map<String, dynamic>? _decode(String raw) {
    final start = raw.indexOf('{'), end = raw.lastIndexOf('}');
    if (start >= 0 && end > start) {
      try {
        final parsed = jsonDecode(raw.substring(start, end + 1));
        if (parsed is Map<String, dynamic>) return parsed;
      } on FormatException {
        // Preserve single-image plain text compatibility.
      }
    }
    return null;
  }

  static String _clip(Object? text, int n) => String.fromCharCodes(
    DiagnosticText.redact(
      text?.toString() ?? '',
    ).trim().replaceAll(RegExp(r'[\t\r\n]+'), ' ').runes.take(n),
  );
}

/// A zone binds each concurrent tool invocation to its own step and trace.
final class ImageToolStep {
  const ImageToolStep(this.trace, this.update);
  final AiRunTraceController? trace;
  final void Function(List<String>) update;
  static ImageToolStep? get current =>
      Zone.current[ImageToolStep] as ImageToolStep?;
}
