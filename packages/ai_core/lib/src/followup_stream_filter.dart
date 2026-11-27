import 'prompt_registry.dart';

class FollowupStreamFilter {
  String _pending = '';
  bool _hidden = false;
  String add(String delta) {
    if (_hidden) return '';
    final text = _pending + delta;
    final marker = text.indexOf(followupMarker);
    if (marker >= 0) {
      _pending = '';
      _hidden = true;
      return text.substring(0, marker);
    }
    var n = text.length.clamp(0, followupMarker.length - 1);
    while (n > 0 && !text.endsWith(followupMarker.substring(0, n))) {
      n--;
    }
    _pending = text.substring(text.length - n);
    return text.substring(0, text.length - n);
  }

  String finish() {
    // An interrupted delimiter must stay hidden.
    _pending = '';
    return '';
  }
}

List<String> parseFollowups(String text) =>
    normalizeFollowups(text.split('\n'));

List<String> normalizeFollowups(Iterable<String> questions) => questions
    .map(
      (s) => s
          .replaceFirst(RegExp(r'^\s*(?:[-*]|\d+[.)、])\s*'), '')
          .replaceFirst(RegExp(r'(?:\s*\[\d+\])+\s*$'), '')
          .trim(),
    )
    .where((s) => s.isNotEmpty && s.runes.length <= 22)
    .toSet()
    .take(3)
    .toList();

({String answer, List<String> followups}) parseAnswerAndFollowups(
  String rawText,
) {
  final split = rawText.indexOf(followupMarker);
  if (split < 0) {
    return (
      answer: FollowupStreamFilter().add(rawText).trim(),
      followups: <String>[],
    );
  }
  return (
    answer: rawText.substring(0, split).trim(),
    followups: parseFollowups(rawText.substring(split + followupMarker.length)),
  );
}
