import 'llm_provider.dart';

/// Conservative CJK-aware token estimator with historical calibration support.
final class TokenEstimator {
  const TokenEstimator({this.calibrationFactor = 1.0});

  final double calibrationFactor;

  int estimateText(String text) {
    if (text.isEmpty) return 0;
    var cjk = 0;
    var other = 0;
    for (final rune in text.runes) {
      if (_isCjkOrWide(rune)) {
        cjk++;
      } else {
        other++;
      }
    }
    final raw = cjk + ((other + 3) ~/ 4);
    final scaled = (raw * calibrationFactor).ceil();
    return scaled < 1 ? 1 : scaled;
  }

  int estimateMessages(List<LlmMessage> messages) {
    var total = 0;
    for (final msg in messages) {
      total += estimateText(msg.content) + 4;
    }
    return total + 3;
  }

  static const minimumInputTokens = 512;
  static int _usableWindow(int contextWindow) =>
      contextWindow - (contextWindow * 0.10).floor();

  static int maximumOutputForWindow(int contextWindow) =>
      _usableWindow(contextWindow) - minimumInputTokens;

  /// Available prompt token budget after reserving output tokens and 10% safety headroom.
  static int availableInputBudget({
    required int contextWindow,
    required int maxOutputTokens,
  }) {
    final budget = _usableWindow(contextWindow) - maxOutputTokens;
    return budget < minimumInputTokens ? minimumInputTokens : budget;
  }

  static bool _isCjkOrWide(int rune) {
    return (rune >= 0x4E00 && rune <= 0x9FFF) || // CJK Unified
        (rune >= 0x3400 && rune <= 0x4DBF) || // CJK Ext A
        (rune >= 0x3000 && rune <= 0x303F) || // CJK punctuation
        (rune >= 0x3040 && rune <= 0x30FF) || // Hiragana & Katakana
        (rune >= 0xAC00 && rune <= 0xD7AF) || // Hangul
        (rune >= 0xFF00 && rune <= 0xFFEF); // Fullwidth forms
  }
}
