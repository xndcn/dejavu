import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ocr_service.dart';
import 'semantic_service.dart';

/// The on-device abilities a reader has not been introduced to yet.
typedef DeviceGuideOffer = ({bool ocr, bool semantic});

const DeviceGuideOffer noDeviceGuide = (ocr: false, semantic: false);

/// What the first-run guide should introduce. One guide covers everything that
/// is new to this reader, so nobody sees two in a row: a new installation gets
/// both abilities, someone who already settled image OCR only semantic search.
///
/// Listeners hear about a changed offer, not about download progress.
class DeviceGuide extends ValueNotifier<DeviceGuideOffer> {
  DeviceGuide(this._ocr, this._semantic) : super(noDeviceGuide) {
    _ocr.addListener(_sync);
    _semantic.addListener(_sync);
    _sync();
  }

  final OcrService _ocr;
  final SemanticService _semantic;

  bool get pending => value != noDeviceGuide;

  /// Waits for both services. Otherwise the faster one would open a guide of
  /// its own and the other would follow with a second.
  void _sync() => value = _ocr.ready && _semantic.ready
      ? (
          ocr: _ocr.shouldShowGuidePrompt,
          semantic: _semantic.shouldShowGuidePrompt,
        )
      : noDeviceGuide;

  /// Records that the abilities in [offer] were shown.
  Future<void> markSeen(DeviceGuideOffer offer) => Future.wait([
    if (offer.ocr) _ocr.markGuidePromptSeen(),
    if (offer.semantic) _semantic.markGuidePromptSeen(),
  ]);

  @override
  void dispose() {
    _ocr.removeListener(_sync);
    _semantic.removeListener(_sync);
    super.dispose();
  }
}

final deviceGuideProvider = Provider<DeviceGuide>((ref) {
  final guide = DeviceGuide(
    ref.watch(ocrServiceProvider),
    ref.watch(semanticServiceProvider),
  );
  ref.onDispose(guide.dispose);
  return guide;
});
