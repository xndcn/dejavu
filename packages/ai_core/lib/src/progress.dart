final class AiStageProgress {
  const AiStageProgress({
    required this.stepIndex,
    required this.totalSteps,
    required this.fraction,
    required this.title,
    this.detail,
    this.canSkip = false,
    this.resetPreview = false,
  });
  final int stepIndex, totalSteps;
  final double fraction;
  final String title;
  final String? detail;
  final bool canSkip;
  final bool resetPreview;
}

typedef ProgressCallback = void Function(AiStageProgress progress);

/// Reports completed output milestones without guessing the final token count.
class EditionStreamProgress {
  EditionStreamProgress({
    required this.title,
    required this.step,
    required this.start,
    required this.onProgress,
    required this.onText,
  });
  final String title;
  final int step;
  final double start;
  final ProgressCallback? onProgress;
  final void Function(String)? onText;
  int _characters = 0;
  bool _received = false;
  void add(String delta) {
    onText?.call(delta);
    final before = _characters;
    _characters += delta.runes.length;
    if (!_received || before ~/ 200 != _characters ~/ 200) {
      _received = true;
      onProgress?.call(
        AiStageProgress(
          stepIndex: step,
          totalSteps: step,
          fraction: start + (1 - start) * .5,
          title: title,
          detail: '已收到 $_characters 字 · 生成 1/1 份',
        ),
      );
    }
  }
}
