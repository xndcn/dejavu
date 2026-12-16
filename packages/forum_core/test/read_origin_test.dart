import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

void main() {
  test('stable origin codecs, order independent merges', () {
    expect(ReadOrigin.values.map((e) => e.wire), [
      'feed',
      'daily_catalog',
      'daily_serendipity',
      'daily_brief',
      'peek',
    ]);
    for (final entry in ReadOrigin.values) {
      expect(ReadOrigin.fromWire(entry.wire), entry);
      for (final other in ReadOrigin.values) {
        expect(
          entry.mergeHigherIntent(other),
          entry.priority > other.priority ? entry : other,
        );
      }
    }
    expect(ReadOrigin.fromWire(null), ReadOrigin.feed);
    expect(ReadOrigin.fromWire('future'), ReadOrigin.feed);
  });
  test('source and method specific intent, including unknown legacy time', () {
    ReadIntent assess(ReadOrigin o, int s) =>
        classifyRead(origin: o, seconds: s);
    for (final o in ReadOrigin.values) {
      expect(assess(o, 8).bounce, o == ReadOrigin.feed);
      expect(assess(o, 8).verification, o != ReadOrigin.feed);
      expect(
        classifyRead(origin: o, seconds: 8, interacted: true).canFollow,
        isTrue,
      );
    }
    expect(assess(ReadOrigin.feed, 0).canFollow, isTrue);
    for (final n in [14, 15, 38, 89, 90, 119, 120]) {
      expect(assess(ReadOrigin.dailyCatalog, n).canFollow, n >= 15);
      for (final o in [ReadOrigin.dailyBrief, ReadOrigin.dailySerendipity]) {
        expect(assess(o, n).canFollow, n >= 90);
        expect(assess(o, n).deep, n >= 120);
      }
      expect(assess(ReadOrigin.peek, n).canFollow, isFalse);
    }
    for (final s in [19, 20]) {
      expect(
        classifyRead(
          origin: ReadOrigin.dailySerendipity,
          previewSeconds: s,
          seconds: 26,
        ).serendipityHit,
        s >= 20,
      );
    }
    for (final n in [44, 45]) {
      expect(assess(ReadOrigin.dailySerendipity, n).serendipityHit, n >= 45);
    }
    expect(
      classifyRead(
        origin: ReadOrigin.dailyCatalog,
        seconds: 15,
        previewSeconds: 6,
        fullSeconds: '{"daily_catalog":9}',
      ).canFollow,
      isFalse,
    );
    expect(
      classifyRead(
        origin: ReadOrigin.dailyCatalog,
        seconds: 97,
        fullSeconds: '{"daily_brief":89,"daily_catalog":8}',
      ).canFollow,
      isFalse,
    );
    expect(shortReadTopic('', '🙂123456789ABC'), '🙂123456789');
  });
}
