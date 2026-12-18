part of 'image_reading_service.dart';

/// One bounded vision conversation shared by gallery and forum tools.
/// It has no access to the VFS or to the archive. Resolve the tool once, so
/// edits in the workshop cannot change its schema midway through a request.
final class _ImageInspectionSession {
  const _ImageInspectionSession(this.request, this.ocr);

  final EditorialRequest request;
  final _OcrInspection? ocr;

  Future<String> run({
    required String siteId,
    required String question,
    required List<LlmImageAttachment> attachments,
    required LlmCancelToken cancelToken,
    required AiRunTraceController? trace,
  }) async {
    final ocr = this.ocr;
    final prompt = await request.prompts.resolve(
      AiPromptKey.imageReadingPrompt,
    );
    final spec = ocr == null
        ? null
        : await request.prompts.resolveToolSpec(
            AiPromptKey.toolInspectImageDetail,
          );
    var phase = spec == null ? ImageReadingPhase.plain : ImageReadingPhase.read;
    final history = <VisionExchange>[];
    while (true) {
      cancelToken.check();
      final tool = phase.toolName == null
          ? null
          : (
              name: phase.toolName!,
              description: spec!.description,
              schema: spec.schema,
            );
      List<VisionCall> calls = const [];
      Future<({String text, LlmUsage usage})> send(LlmCancelToken token) =>
          request.stream(
            siteId,
            AiFeature.imageReading,
            [
              LlmMessage.system('${prompt.text}${phase.rules}'),
              LlmMessage.user(question),
            ],
            images: attachments,
            visionTool: tool,
            visionHistory: List.unmodifiable(history),
            onVisionCalls: (value) => calls = value,
            responseFormat: const LlmResponseFormat.jsonObject(),
            streaming: false,
            cancelToken: token,
            beforeDispatch: history.isEmpty ? null : ocr!.checkAccess,
            stageLabel:
                phase == ImageReadingPhase.finish &&
                    history.last.regions.isEmpty
                ? '根据已有图片成稿'
                : phase.stage,
            runTraceController: trace,
          );
      final response = await (history.isEmpty
          ? send(cancelToken)
          : ocr!.withEvidence(send));
      cancelToken.check();
      if (calls.isEmpty) return response.text.trim();
      if (tool == null ||
          ocr == null ||
          calls.length != 1 ||
          calls.single.name != tool.name ||
          calls.single.id.trim().isEmpty ||
          calls.single.id.length > 256 ||
          calls.single.arguments.length > 4096 ||
          history.any((e) => e.call.id == calls.single.id)) {
        throw const LlmOtherException('读图工具调用无效，请重试。');
      }
      final call = calls.single;
      final watch = Stopwatch()..start();
      final exchange = await ocr.execute(phase, call);
      history.add(exchange);
      trace?.recordToolCall(
        toolName: call.name,
        input: {'phase': phase.name},
        output: {'pages': ocr.pages.length, 'crops': ocr.crops.length},
        durationMs: watch.elapsedMilliseconds,
        status: 'ok',
        summary: phase.label,
      );
      phase = phase.afterCall(hasText: ocr.pages.isNotEmpty);
    }
  }
}
