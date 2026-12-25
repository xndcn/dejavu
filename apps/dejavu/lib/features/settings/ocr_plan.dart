import '../../core/ocr_service.dart';

/// User-facing packaging of the two OCR model bundles (Plan B).
///
/// The underlying engine still keeps Tiny for the reader's silent indexing and
/// lets the gallery choose either model; the UI only exposes these two plans.
enum OcrPlan { lite, high }

const double _bytesPerMiB = 1024 * 1024;

/// Rounded per-model size, matching the labels shown in settings.
String formatOcrModelSize(OcrModel model) =>
    '${(model.bytes / _bytesPerMiB).toStringAsFixed(1)} MiB';

/// Sum of the rounded per-model labels so `6.0 + 29.7` reads `35.7 MiB`.
String formatOcrInstalledSize(Iterable<OcrModel> models) =>
    formatOcrInstalledBytes(models.map((model) => model.bytes));

String formatOcrInstalledBytes(Iterable<int> sizes) {
  final tenths = sizes.fold(
    0,
    (sum, bytes) => sum + (bytes / _bytesPerMiB * 10).round(),
  );
  return '${(tenths / 10).toStringAsFixed(1)} MiB';
}

String formatOcrInstalledSizeFor(OcrService service) =>
    formatOcrInstalledSize(OcrModel.values.where(service.installed));

/// Compact decimal-tenths label used for pending download deltas (`29.7M`).
String formatOcrCompactSize(Iterable<OcrModel> models) =>
    formatOcrInstalledSize(models).replaceAll(' MiB', 'M');

const String ocrLiteSize = '6.0 MiB';
const String ocrSmallSize = '29.7 MiB';
const String ocrHighSize = '35.7 MiB';

extension OcrPlanInfo on OcrPlan {
  OcrModel get galleryModel =>
      this == OcrPlan.lite ? OcrModel.tiny : OcrModel.small;

  /// Everything the plan downloads.
  List<OcrModel> get models => this == OcrPlan.lite
      ? const [OcrModel.tiny]
      : const [OcrModel.small, OcrModel.tiny];

  String get title => this == OcrPlan.lite ? '轻巧标准' : '高精增强';

  String sizeLabel({required bool autoOcr}) => switch (this) {
    OcrPlan.lite => ocrLiteSize,
    OcrPlan.high => autoOcr ? ocrHighSize : ocrSmallSize,
  };

  String engineLine({required bool autoOcr}) => switch (this) {
    OcrPlan.lite => 'Tiny 单引擎全能',
    OcrPlan.high => autoOcr ? 'Small 画廊 + Tiny 正文' : 'Small 画廊精识',
  };

  String get summary => this == OcrPlan.lite
      ? '同时开启画廊选字与正文静默识字。'
      : '画廊识密集排版与生僻字，开启正文静默时自动搭配 Tiny 防卡顿。';
}

/// One-line menu subtitle for the 「端侧智能」 row in 「我的」.
String ocrMenuSubtitle(OcrService service) {
  final downloading = service.downloading;
  if (downloading != null) {
    return '正在后台下载 ${downloading.label} · ${(service.progress * 100).floor()}%';
  }
  if (!service.enabled) {
    if (OcrModel.values.any(service.installed)) {
      return '图片识字已关闭 · 保留 ${formatOcrInstalledSizeFor(service)}';
    }
    return '离线图片选字、按意思搜索 · 全程本机推理';
  }
  final selected = service.selected;
  if (selected == OcrModel.small) {
    if (service.autoOcr && !service.installed(OcrModel.tiny)) {
      return '图片识字 · 画廊 Small（正文待补 Tiny）';
    }
    if (service.installed(OcrModel.tiny)) {
      return '图片识字已开 · 高精增强 (Small + Tiny)';
    }
    return '图片识字已开 · 高精增强 (Small)';
  }
  return '图片识字已开 · 轻巧标准 (Tiny)';
}

enum OcrStatusTone { muted, ai, warning, danger }

class OcrStatusSummary {
  const OcrStatusSummary(this.label, this.tone);
  final String label;
  final OcrStatusTone tone;
}

/// Unified, contradiction-free status copy shared by the hub and detail pages.
OcrStatusSummary ocrStatusSummary(OcrService service) {
  if (!service.ready) {
    return const OcrStatusSummary('正在检查模型', OcrStatusTone.muted);
  }
  final downloading = service.downloading;
  if (downloading != null) {
    return OcrStatusSummary(
      '正在下载 ${downloading.label} · ${(service.progress * 100).floor()}%',
      OcrStatusTone.ai,
    );
  }
  if (service.error case final message? when !service.enabled) {
    return OcrStatusSummary(message, OcrStatusTone.danger);
  }
  if (!service.enabled) {
    if (OcrModel.values.any(service.installed)) {
      return OcrStatusSummary(
        '已关闭 · 保留 ${formatOcrInstalledSizeFor(service)}',
        OcrStatusTone.muted,
      );
    }
    return const OcrStatusSummary('未启用', OcrStatusTone.muted);
  }
  final selected = service.selected;
  if (selected == OcrModel.small) {
    if (service.autoOcr && !service.installed(OcrModel.tiny)) {
      return const OcrStatusSummary('高精增强 · 正文待补 Tiny', OcrStatusTone.warning);
    }
    return OcrStatusSummary(
      service.installed(OcrModel.tiny) ? '高精增强 (Small + Tiny)' : '高精增强 (Small)',
      OcrStatusTone.ai,
    );
  }
  return const OcrStatusSummary('轻巧标准 (Tiny)', OcrStatusTone.ai);
}
