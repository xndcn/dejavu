import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

void main() {
  final day = DateTime.utc(2026, 12, 17);
  bool? classify({
    String id = '101',
    DateTime? created,
    bool? op,
    bool known = false,
    int? maxTid = 100,
    String? throughDay,
  }) => inferNewThread(
    thread: ThreadSummary(
      id: id,
      boardId: '2',
      title: '讨论',
      authorId: '1',
      authorName: '甲',
      createdDate: created ?? day,
      lastPostAt: day,
      lastPosterName: '乙',
      replyCount: 9,
      viewCount: 10,
    ),
    fromDay: '2026-12-17',
    throughDay: throughDay,
    previousMaxTid: maxTid,
    firstPostInWindow: op,
    knownBefore: known,
  );

  test('first post evidence wins, then confirmed prior activity', () {
    expect(classify(op: false), isFalse);
    expect(classify(id: '10', op: true, known: true), isTrue);
    expect(classify(known: true), isFalse);
  });

  test(
    'creation day rules out a bump and respects the upper day of a report',
    () {
      expect(classify(created: DateTime.utc(2026, 12, 16)), isFalse);
      final next = DateTime.utc(2026, 12, 18);
      expect(classify(created: next, id: '10'), isTrue);
      expect(classify(created: next, throughDay: '2026-12-17'), isFalse);
      expect(threadCreationDay(DateTime(2026, 12, 17, 10)), '2026-12-17');
      expect(threadCreationDay(day), '2026-12-17');
    },
  );

  test('only comparable positive IDs decide otherwise ambiguous topics', () {
    expect(classify(), isTrue);
    expect(classify(id: '100'), isFalse);
    expect(classify(id: '99'), isFalse);
    expect(classify(maxTid: null), isNull);
    expect(classify(maxTid: 0), isNull);
    expect(classify(id: '0'), isNull);
    expect(classify(id: 'external'), isNull);
    expect(classify(created: DateTime.fromMillisecondsSinceEpoch(0)), isTrue);
  });
}
