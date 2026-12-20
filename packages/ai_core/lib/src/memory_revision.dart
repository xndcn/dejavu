part of 'reader_memory.dart';

/// A single local undo point. The snapshot deliberately excludes scheduling,
/// pins, explicit feedback and any older undo point.
final class MemoryRevision {
  const MemoryRevision(this.atMs, this.added, this.updated, this.before);

  final int atMs;
  final List<String> added, updated;
  final ReaderMemoryProfile before;

  String get detail => '新增 ${added.length} 条 · 更新 ${updated.length} 条';
  bool get changed => added.isNotEmpty || updated.isNotEmpty;

  Map<String, Object?> toJson() => {
    'atMs': atMs,
    'added': added,
    'updated': updated,
    if (changed) 'before': before.toJson(),
  };

  factory MemoryRevision.fromJson(Map<String, dynamic> json) {
    final old = json['before'];
    return MemoryRevision(
      (json['atMs'] as num?)?.toInt() ?? 0,
      _decodeStringList(json['added']),
      _decodeStringList(json['updated']),
      ReaderMemoryProfile.fromJson({
        if (old is Map)
          for (final key in [
            'summaryLine',
            'stableInterests',
            'activeQuests',
            'explorationEdges',
            'muteSignals',
          ])
            key: old[key],
      }),
    );
  }
}

extension MemoryEditing on ReaderMemoryProfile {
  ReaderMemoryProfile _snapshot() => ReaderMemoryProfile(
    summaryLine: summaryLine,
    stableInterests: stableInterests,
    activeQuests: activeQuests,
    explorationEdges: explorationEdges
        .where((e) => e.sourceKind != explicitSerendipity)
        .toList(),
    muteSignals: muteSignals
        .where((m) => m.sourceKind != explicitSerendipity)
        .toList(),
  );

  /// Merge only the supported rows into the latest state in the write
  /// transaction. The model never supplies the resulting summary or pins.
  ReaderMemoryProfile consolidate(ReaderMemoryProfile draft) {
    final added = <String>[], updated = <String>[];
    final blocked = <String>{
      ...excludedTopics,
      ...pinnedInterests.map(_normKey),
      for (final e in stableInterests)
        if (e.id.startsWith('edit:')) _normKey(e.topic),
      for (final e in activeQuests)
        if (e.id.startsWith('edit:')) _normKey(e.quest),
      for (final e in explorationEdges)
        if (e.sourceKind == explicitSerendipity || e.id.startsWith('edit:'))
          _normKey(e.direction),
      for (final m in muteSignals)
        if (m.sourceKind == explicitSerendipity) _normKey(m.pattern),
    };
    final seen = <String>{...blocked};
    List<T> merge<T>(
      List<T> current,
      List<T> incoming,
      String Function(T) name,
      String Function(T) id,
      String Function(T) proof,
      int cap, {
      bool rotate = false,
    }) {
      final kept = [...current];
      final fresh = <T>[];
      for (final item in incoming) {
        final key = _normKey(name(item));
        if (key.isEmpty || !seen.add(key)) continue;
        final index = kept.indexWhere((v) => _normKey(name(v)) == key);
        if (index >= 0) {
          // Replaying the same sources cannot renew a seven-day lifetime.
          if (proof(kept[index]) == proof(item)) continue;
          kept.removeAt(index);
          updated.add(id(item));
        } else {
          if (!rotate && fresh.length + kept.length >= cap) continue;
          added.add(id(item));
        }
        fresh.add(item);
      }
      if (rotate && fresh.isNotEmpty) {
        final older = kept.where((e) => !id(e).startsWith('edit:'));
        final edited = kept.where((e) => id(e).startsWith('edit:'));
        return [
          ...edited,
          ...fresh,
          ...older.take((cap - fresh.length).clamp(0, cap)),
        ];
      }
      return [...fresh, ...kept];
    }

    final old = _snapshot();
    final stable = merge(
      stableInterests,
      draft.stableInterests,
      (e) => e.topic,
      (e) => e.id,
      (e) => e.evidence.join('\n'),
      8,
    );
    final quests = merge(
      activeQuests,
      draft.activeQuests,
      (e) => e.quest,
      (e) => e.id,
      (e) => e.evidence.join('\n'),
      6,
    );
    final edges = merge(
      old.explorationEdges,
      draft.explorationEdges,
      (e) => e.direction,
      (e) => e.id,
      (e) => e.evidence.join('\n'),
      4,
      rotate: true,
    );
    final mutes = merge(
      old.muteSignals,
      draft.muteSignals,
      (e) => e.pattern,
      (e) => e.id,
      (e) => e.reason,
      5,
      rotate: true,
    );
    final receipt = MemoryRevision(draft.lastDreamedAtMs, added, updated, old);
    return copyWith(
      revision: receipt,
      lastDreamedAtMs: draft.lastDreamedAtMs,
      lastDreamedDateKey: draft.lastDreamedDateKey,
      summaryLine: receipt.changed ? '' : summaryLine,
      stableInterests: stable,
      activeQuests: quests,
      explorationEdges: [
        ...explorationEdges.where((e) => e.sourceKind == explicitSerendipity),
        ...edges,
      ],
      muteSignals: [
        ...muteSignals.where((m) => m.sourceKind == explicitSerendipity),
        ...mutes,
      ],
    );
  }

  /// Preserve newer direct edits even when the user reverses the batch.
  ReaderMemoryProfile undoDream(int atMs, int nowMs) {
    final batch = revision;
    if (batch == null || !batch.changed || batch.atMs != atMs) return this;
    final old = batch.before;
    List<T> restore<T>(
      List<T> prior,
      List<T> current,
      String Function(T) id,
      String Function(T) name,
    ) {
      final edits = current.where((v) => id(v).startsWith('edit:'));
      final excluded = {
        ...excludedTopics,
        for (final item in edits) _normKey(name(item)),
      };
      return [
        ...edits,
        for (final item in prior)
          if (!id(item).startsWith('edit:') &&
              !excluded.contains(_normKey(name(item))))
            item,
      ];
    }

    return copyWith(
      clearRevision: true,
      summaryLine: excludedTopics.isEmpty ? old.summaryLine : '',
      stableInterests: restore(
        old.stableInterests,
        stableInterests,
        (v) => v.id,
        (v) => v.topic,
      ),
      activeQuests: restore(
        old.activeQuests,
        activeQuests,
        (v) => v.id,
        (v) => v.quest,
      ),
      explorationEdges: [
        ...explorationEdges.where((v) => v.sourceKind == explicitSerendipity),
        ...restore(
          old.explorationEdges,
          explorationEdges,
          (v) => v.id,
          (v) => v.direction,
        ),
      ],
      muteSignals: [
        ...muteSignals.where((v) => v.sourceKind == explicitSerendipity),
        ...restore(old.muteSignals, muteSignals, (v) => v.id, (v) => v.pattern),
      ],
    ).pruneExpired(nowMs);
  }

  /// Null deletes a row. Protect both the original and corrected spelling
  /// against exact reintroduction by subsequent model runs.
  ReaderMemoryProfile reviseMemory(String id, String? replacement) {
    final label = replacement?.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (label != null && (label.isEmpty || label.runes.length > 40)) {
      return this;
    }
    final names = {
      for (final v in stableInterests) v.id: v.topic,
      for (final v in activeQuests) v.id: v.quest,
      for (final v in explorationEdges) v.id: v.direction,
      for (final v in muteSignals) v.id: v.pattern,
    };
    final original = names[id];
    if (original == null || original == label) return this;
    if (label != null &&
        names.entries.any(
          (e) => e.key != id && _normKey(e.value) == _normKey(label),
        )) {
      return this;
    }
    final editedId = id.startsWith('edit:') ? id : 'edit:$id';
    return copyWith(
      summaryLine: '',
      excludedTopics: {
        _normKey(original),
        if (label != null) _normKey(label),
        ...excludedTopics,
      }.take(128).toList(),
      stableInterests: [
        for (final v in stableInterests)
          if (v.id != id)
            v
          else if (label != null)
            v.copyWith(id: editedId, topic: label, why: '手动纠正'),
      ],
      activeQuests: [
        for (final v in activeQuests)
          if (v.id != id)
            v
          else if (label != null)
            v.copyWith(id: editedId, quest: label),
      ],
      explorationEdges: [
        for (final v in explorationEdges)
          if (v.id != id)
            v
          else if (label != null)
            MemoryExplorationEdge(
              id: editedId,
              direction: label,
              bridge: '手动纠正',
              evidence: v.evidence,
            ),
      ],
      muteSignals: [
        for (final v in muteSignals)
          if (v.id != id)
            v
          else if (label != null)
            MemoryMuteSignal(
              id: editedId,
              pattern: label,
              reason: v.reason,
              expiresAtMs: v.expiresAtMs,
            ),
      ],
    );
  }
}
