import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/deferred_work.dart';
import '../../core/forum_image_store.dart';
import '../../core/ocr_service.dart';
import '../gallery/image_progress.dart';

/// Mounted only for a visible, decoded forum image. The parent keys this
/// overlay by origin and cache object so a recycled tile cannot inherit work.
class ReaderImageOcr extends ConsumerStatefulWidget {
  const ReaderImageOcr({
    super.key,
    required this.origin,
    required this.image,
    required this.thumbnail,
    required this.reserveRight,
    required this.showLabel,
  });

  final OcrOrigin origin;
  final CachedForumImage image;
  final bool thumbnail, reserveRight, showLabel;

  @override
  ConsumerState<ReaderImageOcr> createState() => _ReaderImageOcrState();
}

class _ReaderImageOcrState extends ConsumerState<ReaderImageOcr> {
  late final OcrService _service;
  IdleTask? _idle;
  double? _progress;
  int _request = 0;
  bool _enabled = false;

  @override
  void initState() {
    super.initState();
    _service = ref.read(ocrServiceProvider)..addListener(_sync);
    _sync();
  }

  void _sync() {
    if (_enabled == _service.readerEnabled) return;
    _enabled = _service.readerEnabled;
    final request = ++_request;
    _idle?.cancel();
    if (_enabled) {
      _idle = runWhenIdle(() => unawaited(_index(request)));
    } else if (_progress != null) {
      setState(() => _progress = null);
    }
  }

  Future<void> _index(int request) async {
    bool wanted() => mounted && request == _request;
    void update(double? value) {
      if (wanted() && _progress != value) setState(() => _progress = value);
    }

    try {
      await _service.indexReaderImage(
        widget.origin,
        widget.image,
        thumbnail: widget.thumbnail,
        wanted: wanted,
        onProgress: update,
      );
    } finally {
      update(null);
    }
  }

  @override
  void dispose() {
    _idle?.cancel();
    _service.removeListener(_sync);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = _progress;
    if (value == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: Semantics(
        label: '正在识别图片文字',
        value: imagePercent(value),
        child: LayoutBuilder(
          builder: (context, box) {
            final scale = MediaQuery.textScalerOf(context);
            final labelWidth = widget.reserveRight ? 290.0 : 86.0;
            return Stack(
              children: [
                if (widget.showLabel &&
                    box.maxWidth >= scale.scale(labelWidth) &&
                    box.maxHeight >= scale.scale(36))
                  Positioned(
                    left: widget.reserveRight ? 8 : null,
                    right: widget.reserveRight ? null : 8,
                    bottom: 9,
                    child: PhotoBadge('OCR ${imagePercent(value)}'),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: ImageProgress(
                    key: const Key('reader_ocr_progress'),
                    fraction: value,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
