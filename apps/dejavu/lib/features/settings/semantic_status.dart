import '../../core/semantic_service.dart';
import 'ocr_plan.dart';

/// Size labels share one format: `23.0 MiB`.
String formatMiB(int bytes) => bytes > 0 && bytes < 1024 * 1024 * .05
    ? '不足 0.1 MiB'
    : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MiB';

/// Thousands separators for document counts.
String formatCount(int value) =>
    '$value'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

/// Rounds down, so 100% only appears when the work is finished.
int semanticPercent(double progress) => (progress * 100).floor();

OcrStatusSummary semanticStatusSummary(SemanticService service) {
  final label = switch (service.phase) {
    SemanticPhase.off => service.installed ? '已关闭' : '未启用',
    SemanticPhase.downloading =>
      '正在下载 ${semanticPercent(service.downloadProgress)}%',
    SemanticPhase.indexing =>
      service.total == 0
          ? '正在清点内容'
          : '正在整理 ${semanticPercent(service.progress)}%',
    SemanticPhase.paused when service.total == 0 => '已暂停',
    SemanticPhase.paused => '已暂停 · 已整理 ${semanticPercent(service.progress)}%',
    SemanticPhase.waiting => '等待充电',
    SemanticPhase.failed => '整理中断',
    SemanticPhase.ready => '已就绪',
  };
  final tone = service.error != null
      ? OcrStatusTone.warning
      : service.phase == SemanticPhase.off
      ? OcrStatusTone.muted
      : OcrStatusTone.ai;
  return OcrStatusSummary(label, tone);
}
