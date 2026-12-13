import 'dart:convert';

/// Threshold (in seconds) below which an opened thread is treated as a
/// drive-by / bounce ("秒关") and excluded from positive interest signals.
const int kBounceReadSecondsThreshold = 15;

/// Threshold (in seconds) at or above which a thread is treated as a deep read.
const int kDeepReadSecondsThreshold = 120;

/// Default TTL in days for short-lived active quests consolidated by dreaming.
const int kDefaultQuestTtlDays = 7;

/// Long-term stable interest distilled from repeated reading/note/reply signals.
final class MemoryStableInterest {
  const MemoryStableInterest({
    required this.id,
    required this.topic,
    this.why = '',
    this.confidence = 'medium',
    this.evidence = const <String>[],
    this.updatedAtMs = 0,
  });

  final String id;
  final String topic;
  final String why;

  /// `'high'` | `'medium'`
  final String confidence;
  final List<String> evidence;
  final int updatedAtMs;

  MemoryStableInterest copyWith({
    String? id,
    String? topic,
    String? why,
    String? confidence,
    List<String>? evidence,
    int? updatedAtMs,
  }) => MemoryStableInterest(
    id: id ?? this.id,
    topic: topic ?? this.topic,
    why: why ?? this.why,
    confidence: confidence ?? this.confidence,
    evidence: evidence ?? this.evidence,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'topic': topic,
    if (why.isNotEmpty) 'why': why,
    'confidence': confidence,
    if (evidence.isNotEmpty) 'evidence': evidence,
    if (updatedAtMs > 0) 'updatedAtMs': updatedAtMs,
  };

  factory MemoryStableInterest.fromJson(Map<String, dynamic> json) =>
      MemoryStableInterest(
        id: json['id']?.toString() ?? '',
        topic: json['topic']?.toString() ?? '',
        why: json['why']?.toString() ?? '',
        confidence: json['confidence']?.toString() ?? 'medium',
        evidence: _decodeStringList(json['evidence']),
        updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
      );
}

/// Short-lived active quest (e.g. "选购某产品" / "研究某工具") with automatic TTL decay.
final class MemoryActiveQuest {
  const MemoryActiveQuest({
    required this.id,
    required this.quest,
    this.evidence = const <String>[],
    this.createdAtMs = 0,
    this.expiresAtMs = 0,
  });

  final String id;
  final String quest;
  final List<String> evidence;
  final int createdAtMs;
  final int expiresAtMs;

  bool isExpiredAt(int nowMs) => expiresAtMs > 0 && nowMs > expiresAtMs;

  int remainingDaysAt(int nowMs) {
    if (expiresAtMs <= 0) return kDefaultQuestTtlDays;
    final diffMs = expiresAtMs - nowMs;
    if (diffMs <= 0) return 0;
    return (diffMs / Duration.millisecondsPerDay).ceil();
  }

  MemoryActiveQuest copyWith({
    String? id,
    String? quest,
    List<String>? evidence,
    int? createdAtMs,
    int? expiresAtMs,
  }) => MemoryActiveQuest(
    id: id ?? this.id,
    quest: quest ?? this.quest,
    evidence: evidence ?? this.evidence,
    createdAtMs: createdAtMs ?? this.createdAtMs,
    expiresAtMs: expiresAtMs ?? this.expiresAtMs,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'quest': quest,
    if (evidence.isNotEmpty) 'evidence': evidence,
    if (createdAtMs > 0) 'createdAtMs': createdAtMs,
    if (expiresAtMs > 0) 'expiresAtMs': expiresAtMs,
  };

  factory MemoryActiveQuest.fromJson(Map<String, dynamic> json) =>
      MemoryActiveQuest(
        id: json['id']?.toString() ?? '',
        quest: json['quest']?.toString() ?? '',
        evidence: _decodeStringList(json['evidence']),
        createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
        expiresAtMs: (json['expiresAtMs'] as num?)?.toInt() ?? 0,
      );
}

/// Anti-filter-bubble adjacent domain direction fed into the daily "破茧一隅" slot.
final class MemoryExplorationEdge {
  const MemoryExplorationEdge({
    required this.id,
    required this.direction,
    this.bridge = '',
  });

  final String id;
  final String direction;
  final String bridge;

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'direction': direction,
    if (bridge.isNotEmpty) 'bridge': bridge,
  };

  factory MemoryExplorationEdge.fromJson(Map<String, dynamic> json) =>
      MemoryExplorationEdge(
        id: json['id']?.toString() ?? '',
        direction: json['direction']?.toString() ?? '',
        bridge: json['bridge']?.toString() ?? '',
      );
}

/// Bounce / low-interest noise signal isolated so it does not pollute interests.
final class MemoryMuteSignal {
  const MemoryMuteSignal({
    required this.id,
    required this.pattern,
    this.reason = '',
  });

  final String id;
  final String pattern;
  final String reason;

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'pattern': pattern,
    if (reason.isNotEmpty) 'reason': reason,
  };

  factory MemoryMuteSignal.fromJson(Map<String, dynamic> json) =>
      MemoryMuteSignal(
        id: json['id']?.toString() ?? '',
        pattern: json['pattern']?.toString() ?? '',
        reason: json['reason']?.toString() ?? '',
      );
}

/// Semi-automatic memory proposal surfaced at the end of a past-day recap.
/// The user explicitly clicks "记住" or "忽略" before it mutates [ReaderMemoryProfile].
final class MemoryDreamProposal {
  const MemoryDreamProposal({
    required this.id,
    required this.action,
    required this.label,
    required this.because,
    this.ttlDays = kDefaultQuestTtlDays,
    this.status = 'pending',
  });

  final String id;

  /// `'add_quest'` | `'reinforce_interest'` | `'add_exploration'`
  final String action;
  final String label;
  final String because;
  final int ttlDays;

  /// `'pending'` | `'accepted'` | `'dismissed'`
  final String status;

  bool get isPending => status == 'pending';
  bool get isAccepted => status == 'accepted';
  bool get isDismissed => status == 'dismissed';

  MemoryDreamProposal copyWith({
    String? id,
    String? action,
    String? label,
    String? because,
    int? ttlDays,
    String? status,
  }) => MemoryDreamProposal(
    id: id ?? this.id,
    action: action ?? this.action,
    label: label ?? this.label,
    because: because ?? this.because,
    ttlDays: ttlDays ?? this.ttlDays,
    status: status ?? this.status,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'action': action,
    'label': label,
    'because': because,
    if (ttlDays != kDefaultQuestTtlDays) 'ttlDays': ttlDays,
    'status': status,
  };

  factory MemoryDreamProposal.fromJson(Map<String, dynamic> json) =>
      MemoryDreamProposal(
        id: json['id']?.toString() ?? '',
        action: json['action']?.toString() ?? 'add_quest',
        label: json['label']?.toString() ?? '',
        because: json['because']?.toString() ?? '',
        ttlDays: (json['ttlDays'] as num?)?.toInt() ?? kDefaultQuestTtlDays,
        status: json['status']?.toString() ?? 'pending',
      );
}

/// Transparent, user-editable local reading memory consolidated by Dreaming.
/// Persisted inside `ai_living_artifact` under ID `'reader_memory:profile'`
/// (zero Drift schema migration).
final class ReaderMemoryProfile {
  const ReaderMemoryProfile({
    this.schema = 1,
    this.summaryLine = '',
    this.stableInterests = const <MemoryStableInterest>[],
    this.activeQuests = const <MemoryActiveQuest>[],
    this.explorationEdges = const <MemoryExplorationEdge>[],
    this.muteSignals = const <MemoryMuteSignal>[],
    this.lastDreamedAtMs = 0,
    this.lastDreamedDateKey,
  });

  static const String artifactId = 'reader_memory:profile';

  final int schema;
  final String summaryLine;
  final List<MemoryStableInterest> stableInterests;
  final List<MemoryActiveQuest> activeQuests;
  final List<MemoryExplorationEdge> explorationEdges;
  final List<MemoryMuteSignal> muteSignals;
  final int lastDreamedAtMs;
  final String? lastDreamedDateKey;

  bool get isEmpty =>
      summaryLine.isEmpty &&
      stableInterests.isEmpty &&
      activeQuests.isEmpty &&
      explorationEdges.isEmpty &&
      muteSignals.isEmpty;

  /// Returns a pruned copy removing expired [activeQuests] at [nowMs].
  ReaderMemoryProfile pruneExpired(int nowMs) {
    final kept = activeQuests
        .where((q) => !q.isExpiredAt(nowMs))
        .toList(growable: false);
    if (kept.length == activeQuests.length) return this;
    return copyWith(activeQuests: kept);
  }

  /// Applies a user-accepted [MemoryDreamProposal] into this profile cleanly
  /// with deduplication and bounded list lengths.
  ReaderMemoryProfile applyProposal(
    MemoryDreamProposal proposal, {
    required int nowMs,
  }) {
    final pruned = pruneExpired(nowMs);
    final label = proposal.label.trim();
    if (label.isEmpty) return pruned;
    final norm = _normKey(label);

    switch (proposal.action) {
      case 'reinforce_interest':
        final existingIdx = pruned.stableInterests.indexWhere(
          (e) => _normKey(e.topic) == norm,
        );
        final list = List<MemoryStableInterest>.of(pruned.stableInterests);
        if (existingIdx >= 0) {
          final prev = list[existingIdx];
          final mergedEvidence = <String>{
            ...prev.evidence,
            if (proposal.because.isNotEmpty) proposal.because,
          }.take(4).toList();
          list[existingIdx] = prev.copyWith(
            confidence: 'high',
            evidence: mergedEvidence,
            updatedAtMs: nowMs,
          );
        } else {
          list.insert(
            0,
            MemoryStableInterest(
              id: 'si_$nowMs',
              topic: label,
              why: proposal.because,
              confidence: 'medium',
              evidence: <String>[
                if (proposal.because.isNotEmpty) proposal.because,
              ],
              updatedAtMs: nowMs,
            ),
          );
        }
        return pruned.copyWith(
          stableInterests: list.take(8).toList(),
          lastDreamedAtMs: nowMs,
        );
      case 'add_exploration':
        final exists = pruned.explorationEdges.any(
          (e) => _normKey(e.direction) == norm,
        );
        if (exists) return pruned;
        final edges = <MemoryExplorationEdge>[
          MemoryExplorationEdge(
            id: 'ex_$nowMs',
            direction: label,
            bridge: proposal.because,
          ),
          ...pruned.explorationEdges,
        ].take(5).toList();
        return pruned.copyWith(explorationEdges: edges, lastDreamedAtMs: nowMs);
      case 'add_quest':
      default:
        final ttl = proposal.ttlDays.clamp(1, 30);
        final expiresAtMs = nowMs + ttl * Duration.millisecondsPerDay;
        final list = List<MemoryActiveQuest>.of(pruned.activeQuests);
        final idx = list.indexWhere((q) => _normKey(q.quest) == norm);
        if (idx >= 0) {
          final prev = list[idx];
          list[idx] = prev.copyWith(
            evidence: <String>{
              ...prev.evidence,
              if (proposal.because.isNotEmpty) proposal.because,
            }.take(4).toList(),
            expiresAtMs: expiresAtMs,
          );
        } else {
          list.insert(
            0,
            MemoryActiveQuest(
              id: 'aq_$nowMs',
              quest: label,
              evidence: <String>[
                if (proposal.because.isNotEmpty) proposal.because,
              ],
              createdAtMs: nowMs,
              expiresAtMs: expiresAtMs,
            ),
          );
        }
        return pruned.copyWith(
          activeQuests: list.take(6).toList(),
          lastDreamedAtMs: nowMs,
        );
    }
  }

  /// Formats a compact, bounded prompt block for injection into Daily Catchup
  /// & Day Recap prompts. Manual [manualUserInterests] always takes precedence.
  String toPromptBlock({
    required String manualUserInterests,
    required int nowMs,
  }) {
    final active = pruneExpired(nowMs);
    final manual = manualUserInterests.trim();
    final lines = <String>[];
    if (manual.isNotEmpty) {
      lines.add('- 手动设置偏好（最高优先级）：$manual');
    }
    if (active.stableInterests.isNotEmpty) {
      final s = active.stableInterests
          .take(5)
          .map((e) => e.why.isNotEmpty ? '${e.topic}（${e.why}）' : e.topic)
          .join('、');
      lines.add('- 稳定关注：$s');
    }
    if (active.activeQuests.isNotEmpty) {
      final q = active.activeQuests.take(4).map((e) => e.quest).join('、');
      lines.add('- 近期课题：$q');
    }
    if (active.explorationEdges.isNotEmpty) {
      final ex = active.explorationEdges
          .take(3)
          .map(
            (e) => e.bridge.isNotEmpty
                ? '${e.direction}（${e.bridge}）'
                : e.direction,
          )
          .join('、');
      lines.add('- 破茧邻接地带（供「破茧一隅」优先参考，刻意跳出常规主轴）：$ex');
    }
    if (active.muteSignals.isNotEmpty) {
      final m = active.muteSignals.take(4).map((e) => e.pattern).join('、');
      lines.add('- 弱兴趣/秒关噪声（自动降权）：$m');
    }
    if (lines.isEmpty) {
      return '（暂无已沉淀偏好；请均衡兼顾高信息密度实用帖、争议讨论与跨领域好帖）';
    }
    return lines.join('\n');
  }

  ReaderMemoryProfile copyWith({
    int? schema,
    String? summaryLine,
    List<MemoryStableInterest>? stableInterests,
    List<MemoryActiveQuest>? activeQuests,
    List<MemoryExplorationEdge>? explorationEdges,
    List<MemoryMuteSignal>? muteSignals,
    int? lastDreamedAtMs,
    String? lastDreamedDateKey,
  }) => ReaderMemoryProfile(
    schema: schema ?? this.schema,
    summaryLine: summaryLine ?? this.summaryLine,
    stableInterests: stableInterests ?? this.stableInterests,
    activeQuests: activeQuests ?? this.activeQuests,
    explorationEdges: explorationEdges ?? this.explorationEdges,
    muteSignals: muteSignals ?? this.muteSignals,
    lastDreamedAtMs: lastDreamedAtMs ?? this.lastDreamedAtMs,
    lastDreamedDateKey: lastDreamedDateKey ?? this.lastDreamedDateKey,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'schema': schema,
    if (summaryLine.isNotEmpty) 'summaryLine': summaryLine,
    if (stableInterests.isNotEmpty)
      'stableInterests': stableInterests.map((e) => e.toJson()).toList(),
    if (activeQuests.isNotEmpty)
      'activeQuests': activeQuests.map((e) => e.toJson()).toList(),
    if (explorationEdges.isNotEmpty)
      'explorationEdges': explorationEdges.map((e) => e.toJson()).toList(),
    if (muteSignals.isNotEmpty)
      'muteSignals': muteSignals.map((e) => e.toJson()).toList(),
    if (lastDreamedAtMs > 0) 'lastDreamedAtMs': lastDreamedAtMs,
    if (lastDreamedDateKey != null && lastDreamedDateKey!.isNotEmpty)
      'lastDreamedDateKey': lastDreamedDateKey,
  };

  factory ReaderMemoryProfile.fromJson(
    Map<String, dynamic> json,
  ) => ReaderMemoryProfile(
    schema: (json['schema'] as num?)?.toInt() ?? 1,
    summaryLine: json['summaryLine']?.toString() ?? '',
    stableInterests:
        (json['stableInterests'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map(
              (m) => MemoryStableInterest.fromJson(m.cast<String, dynamic>()),
            )
            .toList() ??
        const <MemoryStableInterest>[],
    activeQuests:
        (json['activeQuests'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map((m) => MemoryActiveQuest.fromJson(m.cast<String, dynamic>()))
            .toList() ??
        const <MemoryActiveQuest>[],
    explorationEdges:
        (json['explorationEdges'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map(
              (m) => MemoryExplorationEdge.fromJson(m.cast<String, dynamic>()),
            )
            .toList() ??
        const <MemoryExplorationEdge>[],
    muteSignals:
        (json['muteSignals'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map((m) => MemoryMuteSignal.fromJson(m.cast<String, dynamic>()))
            .toList() ??
        const <MemoryMuteSignal>[],
    lastDreamedAtMs: (json['lastDreamedAtMs'] as num?)?.toInt() ?? 0,
    lastDreamedDateKey: json['lastDreamedDateKey']?.toString(),
  );

  static ReaderMemoryProfile? tryParseJsonString(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        return ReaderMemoryProfile.fromJson(decoded);
      }
      if (decoded is Map) {
        return ReaderMemoryProfile.fromJson(decoded.cast<String, dynamic>());
      }
    } catch (_) {}
    return null;
  }
}

List<String> _decodeStringList(Object? raw) {
  if (raw is! List) return const <String>[];
  return raw
      .map((e) => e?.toString().trim() ?? '')
      .where((s) => s.isNotEmpty)
      .toList(growable: false);
}

String _normKey(String s) => s.toLowerCase().replaceAll(RegExp(r'\s+'), '');
