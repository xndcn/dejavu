import 'dart:convert';

enum ReadOrigin {
  feed('feed', 5),
  dailyCatalog('daily_catalog', 4),
  dailySerendipity('daily_serendipity', 3),
  dailyBrief('daily_brief', 2),
  peek('peek', 1);

  const ReadOrigin(this.wire, this.priority);
  final String wire;
  final int priority;

  static ReadOrigin fromWire(String? value) =>
      values.where((o) => o.wire == value).firstOrNull ?? feed;

  ReadOrigin mergeHigherIntent(ReadOrigin other) =>
      priority >= other.priority ? this : other;

  ReadOrigin get preview => switch (this) {
    dailyCatalog || dailySerendipity => this,
    _ => peek,
  };
}

/// A missing map is a pre-v26 record. An empty map explicitly records a
/// preview-only day. Zero is a legitimate legacy feed duration.
Map<String, int> fullReadSeconds(
  String encoded,
  ReadOrigin origin,
  int seconds,
) {
  if (encoded.isEmpty) {
    return origin == ReadOrigin.peek ? {} : {origin.wire: seconds};
  }
  try {
    final raw = jsonDecode(encoded) as Map<String, dynamic>;
    return {
      for (final o in ReadOrigin.values)
        if (raw[o.wire] is int) o.wire: raw[o.wire] as int,
    };
  } catch (_) {
    return {};
  }
}

typedef ReadIntent = ({
  bool verification,
  bool bounce,
  bool canFollow,
  bool deep,
  bool interestEvidence,
  bool serendipityHit,
  String label,
});

ReadIntent classifyRead({
  required ReadOrigin origin,
  int seconds = 0,
  String fullSeconds = '',
  int previewSeconds = 0,
  bool interacted = false,
}) {
  final times = fullReadSeconds(fullSeconds, origin, seconds);
  final feed = times[ReadOrigin.feed.wire];
  final catalog = times[ReadOrigin.dailyCatalog.wire] ?? 0;
  final brief = times[ReadOrigin.dailyBrief.wire] ?? 0;
  final surprise = times[ReadOrigin.dailySerendipity.wire] ?? 0;
  final discovered = catalog >= 15;
  final deep = interacted || times.values.any((s) => s >= 120);
  final bounce = !interacted && feed != null && feed > 0 && feed < 15;
  final verification =
      !interacted && feed == null && !discovered && brief < 15 && surprise < 15;
  return (
    verification: verification,
    bounce: bounce && !discovered && brief < 90 && surprise < 90,
    canFollow:
        interacted ||
        (feed != null && !bounce) ||
        discovered ||
        brief >= 90 ||
        surprise >= 90,
    deep: deep,
    interestEvidence: deep || discovered || (feed != null && !bounce),
    serendipityHit:
        surprise >= 45 ||
        (origin == ReadOrigin.dailySerendipity && previewSeconds >= 20),
    label: deep
        ? '深读'
        : discovered
        ? '窗内全貌·自主发现'
        : feed != null && !bounce
        ? '自主阅读'
        : verification
        ? '查证'
        : brief >= 15 || surprise >= 15
        ? '源自日报·轻看'
        : bounce
        ? '秒关'
        : '自主阅读',
  );
}

String shortReadTopic(String? topic, String title) {
  final text = topic?.trim() ?? '';
  return String.fromCharCodes(
    (text.isEmpty ? title.trim() : text).runes.take(10),
  );
}
