import 'dart:convert';

import 'package:ai_core/ai_core.dart';
import 'package:test/test.dart';

void main() {
  const now = 1800000000000;
  const week = 7 * Duration.millisecondsPerDay;
  const sources = <String, DreamEvidence>{
    'E1': (tid: 'a', day: '2026-12-10', detail: '深读甲', bounce: false),
    'E2': (tid: 'b', day: '2026-12-10', detail: '收藏乙', bounce: false),
    'E3': (tid: 'a', day: '2026-12-11', detail: '深读甲', bounce: false),
    'E4': (tid: 'b', day: '', detail: '回帖乙', bounce: false),
    'E5': (tid: 'x', day: '2026-12-10', detail: '秒关丙', bounce: true),
    'E6': (tid: 'y', day: '2026-12-11', detail: '秒关丁', bounce: true),
  };
  ReaderMemoryProfile validate(
    Map<String, Object?> body, {
    Set<String>? fresh,
  }) => validateDreamMemoryOutput(
    rawText: jsonEncode(body),
    nowMs: now,
    sources: sources,
    freshRefs: fresh,
    dateKey: '2026-12-11',
  ).profile!;
  ReaderMemoryProfile reload(ReaderMemoryProfile profile) =>
      ReaderMemoryProfile.tryParseJsonString(jsonEncode(profile.toJson()))!;

  test(
    'cross-post and cross-day support must come from the actual cited rows',
    () {
      for (final refs in [
        ['E1'],
        ['E1', 'E1'],
        ['E1', 'E2'],
        ['E1', 'E3'],
        ['E1', 'E3', 'E4'],
        ['E2', 'E3', 'E99'],
        ['E1', 'E6'],
        ['E5', 'E6'],
        ['未提供的记录'],
      ]) {
        final draft = validate({
          'stable_interests': [
            {'topic': '摄影', 'evidence': refs},
          ],
        });
        expect(draft.stableInterests, isEmpty, reason: refs.toString());
      }
      final draft = validate({
        'stable_interests': [
          {
            'topic': '摄影',
            'evidence': ['E2', 'E3'],
          },
        ],
        'active_quests': [
          {
            'quest': '新增：镜头',
            'ttl_days': 30,
            'evidence': ['E3'],
          },
        ],
        'exploration_edges': [
          {
            'direction': '暗房',
            'evidence': ['E5'],
          },
        ],
        'mute_signals': [
          {
            'pattern': '单次',
            'evidence': ['E5'],
          },
          {
            'pattern': '凭空',
            'evidence': ['E5', 'E8'],
          },
          {
            'pattern': '错配',
            'evidence': ['E1', 'E6'],
          },
          {
            'pattern': '重复噪声',
            'evidence': ['E5', 'E6'],
          },
        ],
      });
      expect(draft.stableInterests.single.evidence, [
        '2026-12-10 收藏乙',
        '2026-12-11 深读甲',
      ]);
      expect(draft.explorationEdges, isEmpty);
      expect(draft.muteSignals.single.pattern, '重复噪声');
      expect(draft.activeQuests.single.quest, '镜头');
      expect(draft.activeQuests.single.expiresAtMs, now + week);
      final active = reload(
        const ReaderMemoryProfile()
            .setFeedback('42', '手动降权', '来源', false)
            .consolidate(draft),
      );
      expect(active.pruneExpired(now + week - 1).muteSignals, hasLength(2));
      final expired = active.pruneExpired(now + week);
      expect(expired.muteSignals.single.sourceKind, explicitSerendipity);
      expect(expired.activeQuests, isEmpty);
      expect(expired.stableInterests.single.topic, '摄影');
    },
  );

  test('no renewal from stale evidence or free form summaries', () {
    final draft = validate(
      {
        'summary_line': '没有依据的概括',
        'active_quests': [
          {
            'quest': '历史',
            'evidence': ['E1'],
          },
        ],
        'mute_signals': [
          {
            'pattern': '旧降权',
            'evidence': ['E5', 'E6'],
          },
        ],
      },
      fresh: {'E2'},
    );
    expect(draft.hasDreamedEntries, isFalse);
    final migrated = ReaderMemoryProfile.fromJson({
      'pendingDreams': [
        {'id': 'old', 'label': '旧提议', 'because': '旧说明'},
      ],
      'pinnedInterests': ['置顶'],
    });
    expect(migrated.toJson(), isNot(contains('pendingDreams')));
    expect(migrated.consolidate(draft).revision!.changed, isFalse);
    expect(migrated.toMarkdownDocument(nowMs: now), isNot(contains('旧提议')));
  });

  test('journal acceptance survives undo and repeat consolidation once', () {
    const old = ReaderMemoryProfile(
      stableInterests: [
        MemoryStableInterest(id: 'old', topic: '摄影', evidence: ['旧依据']),
      ],
    );
    final draft = validate({
      'stable_interests': [
        {
          'topic': '摄影',
          'evidence': ['E2', 'E3'],
        },
      ],
    });
    const proposal = MemoryDreamProposal(
      id: 'dream_1',
      action: 'reinforce_interest',
      label: '摄影',
      because: '深读相机实测 [R1]',
    );
    final accepted = old
        .consolidate(draft)
        .resolveReadProposal(proposal, true, now + 1);
    final undone = reload(accepted).undoDream(now, now + 2);
    expect(undone.stableInterests.single.evidence.first, proposal.because);
    final later = reload(
      undone,
    ).consolidate(draft.copyWith(lastDreamedAtMs: now + 3));
    expect(later.stableInterests.single.id, accepted.stableInterests.single.id);
    expect(later.revision!.changed, isFalse);
  });

  test(
    'one-level undo preserves edits, removals, feedback, pins and deadlines',
    () {
      final old = const ReaderMemoryProfile(
        stableInterests: [
          MemoryStableInterest(id: 'old', topic: '摄影', evidence: ['旧依据']),
        ],
        activeQuests: [
          MemoryActiveQuest(
            id: 'oldQuest',
            quest: '旧课题',
            expiresAtMs: now + 10,
          ),
        ],
      ).setFeedback('42', '胶片', '相机', true);
      final draft = validate({
        'stable_interests': [
          {
            'topic': '摄影',
            'evidence': ['E2', 'E3'],
          },
        ],
        'active_quests': [
          {
            'quest': '镜头',
            'evidence': ['E3'],
          },
        ],
        'exploration_edges': [
          {
            'direction': '暗房',
            'evidence': ['E2'],
          },
        ],
      });
      final merged = reload(old.consolidate(draft));
      expect(merged.revision!.detail, '新增 2 条 · 更新 1 条');
      expect(merged.stableInterests.single.evidence, isNot(contains('旧依据')));
      expect(merged.undoDream(now - 1, now), same(merged));
      final changed = merged
          .reviseMemory(merged.activeQuests.first.id, '定焦镜头')
          .reviseMemory(merged.explorationEdges.last.id, null)
          .addPinnedInterest('新置顶')
          .setMuted('90', '不再追更', now, true)
          .setFeedback('42', '胶片', '相机', false);
      final undone = reload(changed).undoDream(now, now + 11);
      expect(undone.pinnedInterests, ['新置顶']);
      expect(undone.feedback('42'), false);
      expect(undone.muted('90', now + 11), isTrue);
      expect(undone.stableInterests.single.evidence, ['旧依据']);
      expect(undone.activeQuests.single.quest, '定焦镜头');
      expect(undone.explorationEdges, isEmpty);
      expect(undone.revision, isNull);
      final later = undone.consolidate(
        draft.copyWith(lastDreamedAtMs: now + 20),
      );
      expect(later.explorationEdges, isEmpty);
      expect(later.activeQuests.single.quest, '定焦镜头');
      expect(later.revision!.before.revision, isNull);
      expect(reload(later).revision!.before.revision, isNull);
      final removed = merged.reviseMemory(
        merged.stableInterests.single.id,
        null,
      );
      expect(removed.undoDream(now, now).stableInterests, isEmpty);
    },
  );
}
