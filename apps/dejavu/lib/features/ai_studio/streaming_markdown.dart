import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'markdown_editorial_view.dart';

/// Batches deltas from a single live answer. The service owns the final result.
class AiTextBuffer extends ValueNotifier<String> {
  AiTextBuffer() : super('');

  final _pending = StringBuffer();
  Timer? _timer;

  /// Immediate accumulated text including buffered chunks not yet flushed by
  /// the 40ms UI frame batching timer.
  String get latestText => _pending.isEmpty ? value : '$value$_pending';

  void append(String delta) {
    _pending.write(delta);
    _timer ??= Timer(const Duration(milliseconds: 40), () {
      _timer = null;
      final chunk = _pending.toString();
      _pending.clear();
      value += chunk;
    });
  }

  void clear() {
    _timer?.cancel();
    _timer = null;
    _pending.clear();
    value = '';
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

class StreamingAiMarkdown extends StatelessWidget {
  const StreamingAiMarkdown({
    required this.buffer,
    required this.placeholder,
    super.key,
  });

  final AiTextBuffer buffer;
  final Widget placeholder;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: buffer,
      child: placeholder,
      builder: (_, text, waiting) => text.isEmpty
          ? waiting!
          : AiEditorialMarkdownView(markdown: text, isStreaming: true),
    );
  }
}
