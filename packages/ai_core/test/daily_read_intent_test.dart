import 'dart:convert';
import 'package:ai_core/ai_core.dart';
import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

void main() {
  test(
    'discovery observations remain durable without creating preferences',
    () {
      const day = '2026-12-12';
      const read = SerendipityRead(day, '42', '2', '胶片', '速览满 20 秒');
      final raw = ReaderMemoryProfile.fromJson(
        {},
      ).recordDiscovery(read).recordDiscovery(read);
      final p = ReaderMemoryProfile.fromJson(
        jsonDecode(jsonEncode(raw.toJson())) as Map<String, dynamic>,
      );
      expect(p.discoveries, hasLength(1));
      expect(p.explorationEdges, isEmpty);
      expect(p.discoveries.single.dateKey, day);
      expect(p.discoveries.single.boardId, '2');
      expect(p.feedback('42'), isNull);
      expect(p.recapProposals(day, (b) => b == '6', []), isEmpty);
      expect(p.recapProposals('2026-12-13', null, []), isEmpty);
      final proposal = p.recapProposals(day, (b) => b == '2', []).single;
      expect(
        p.resolveReadProposal(proposal, false, 3).recapProposals(day, null, []),
        isEmpty,
      );
      final accepted = p.resolveReadProposal(proposal, true, 3);
      expect(accepted.explorationEdges.single.direction, '胶片');
      expect(accepted.lastDreamedAtMs, 0);
      expect(accepted.recapProposals(day, null, []), isEmpty);
      expect(p.toSystemMemoryEnvelope(nowMs: 3), isEmpty);
      expect(p.setFeedback('42', '胶片', '标题', false).feedback('42'), isFalse);
    },
  );
  test(
    'explicit choice, muted follow and pins survive consolidation and exact removal',
    () {
      const start = 1700000000000;
      final expiry = start + const Duration(days: 14).inMilliseconds;
      const generated = ReaderMemoryProfile(
        explorationEdges: [MemoryExplorationEdge(id: 'model', direction: '摄影')],
      );
      final profile = generated
          .addPinnedInterest('手动')
          .setFeedback('a', '摄影', '街拍', true)
          .setFeedback('b', '摄影', '风景', true)
          .setFeedback('b', '摄影', '风景', false)
          .setMuted('b', '不追这篇', start, true);
      final next = ReaderMemoryProfile.fromJson(
        jsonDecode(jsonEncode(profile.toJson())) as Map<String, dynamic>,
      ).consolidate(generated);
      expect(next.pinnedInterests, ['手动']);
      expect(next.feedback('a'), true);
      expect(next.feedback('b'), false);
      expect(next.muted('b', expiry - 1), isTrue);
      expect(next.pruneExpired(expiry).mutedFollows, isEmpty);
      expect(next.toMarkdownDocument(nowMs: start), contains('不追这篇'));
      expect(
        next.toSystemMemoryEnvelope(
          slice: ReaderMemorySlice.full,
          nowMs: start,
        ),
        isNot(contains('不追这篇')),
      );
      final undo = next.setFeedback('a', '摄影', '街拍', null);
      expect(undo.explorationEdges.single.id, 'model');
      expect(undo.feedback('b'), isFalse);
    },
  );
  test('old brief topic fallback, unicode and JSON round trip', () {
    final item = BriefSerendipityItem.fromJson({'title': '  旧刊的短标题  '});
    expect(item.topic, '旧刊的短标题');
    final updated = BriefSerendipityItem.fromJson({
      ...item.toJson(),
      'topic': '春天里的白玉兰和雨后🌸。',
    });
    expect(updated.topic.runes.length, 10);
    expect(
      BriefSerendipityItem.fromJson(updated.toJson()).topic,
      updated.topic,
    );
    expect(jsonEncode(kDailyBriefJsonSchema), contains('"topic"'));
  });
  test('durations in a cursor and footprint have the same classification', () {
    for (final o in ReadOrigin.values) {
      for (final n in [0, 8, 14, 15, 38, 44, 45, 89, 90, 119, 120]) {
        final c = ThreadReadCursor(
          lastOpenedAtMs: 1,
          activeSeconds: n,
          origin: o,
        );
        final f = AgentDailyFootprintDetail(
          threadId: '1',
          boardId: '6',
          title: '测试',
          firstOpenedAtMs: 1,
          lastOpenedAtMs: 1,
          activeSeconds: n,
          origin: o,
        );
        expect(c.intent, f.intent);
      }
    }
  });
}
