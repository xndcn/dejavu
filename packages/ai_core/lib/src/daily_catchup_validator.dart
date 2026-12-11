import 'dart:convert';

import 'package:forum_core/forum_core.dart';

import 'daily_catchup.dart';

/// Strict JSON object extractor (§7.1):
/// Tolerates leading/trailing whitespace and accidental ```json ... ``` fences;
/// everything else fails.
({Map<String, dynamic>? map, String? error}) parseStrictJsonObject(String raw) {
  var trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return (map: null, error: '模型返回为空');
  }
  if (trimmed.startsWith('```')) {
    final firstNl = trimmed.indexOf('\n');
    final lastFence = trimmed.lastIndexOf('```');
    if (firstNl < 0 || lastFence <= firstNl) {
      return (map: null, error: '代码块围栏未闭合，无法解析 JSON');
    }
    final fenceLang = trimmed.substring(3, firstNl).trim().toLowerCase();
    if (fenceLang.isNotEmpty && fenceLang != 'json') {
      return (map: null, error: '不支持的代码块类型：$fenceLang');
    }
    trimmed = trimmed.substring(firstNl + 1, lastFence).trim();
  }
  try {
    final decoded = jsonDecode(trimmed);
    if (decoded is! Map) {
      return (map: null, error: '根节点不是 JSON 对象');
    }
    return (map: decoded.cast<String, dynamic>(), error: null);
  } on FormatException catch (e) {
    return (map: null, error: 'JSON 解析失败：${e.message}');
  }
}

// ============================================================================
// Stage 1: Triage & Topics Validator
// ============================================================================

final class ValidatedTriageResult {
  const ValidatedTriageResult({
    required this.ok,
    this.cardThreadIds = const <String>[],
    this.topics = const <CatchupTopic>[],
    this.droppedClaims = 0,
    this.droppedReasons = const <String>[],
    this.lengthWarnings = const <String>[],
    this.error,
  });

  final bool ok;
  final List<String> cardThreadIds;
  final List<CatchupTopic> topics;
  final int droppedClaims;
  final List<String> droppedReasons;
  final List<String> lengthWarnings;
  final String? error;
}

/// Validates Stage 1 `dailyCatchupTriage` JSON output (§6.2, §7).
ValidatedTriageResult validateDailyTriageOutput({
  required String rawText,
  required Map<String, String> threadIdByTag,
  Set<String> followingTags = const <String>{},
  int maxCards = kMaxModelPickedCards,
}) {
  final parsed = parseStrictJsonObject(rawText);
  if (parsed.map == null) {
    return ValidatedTriageResult(
      ok: false,
      error: DiagnosticText.redact(parsed.error ?? 'JSON 解析失败'),
    );
  }
  final map = parsed.map!;
  if (!map.containsKey('cards') && !map.containsKey('topics')) {
    return const ValidatedTriageResult(
      ok: false,
      error: '粗筛 JSON 缺少 cards/topics 字段',
    );
  }

  var dropped = 0;
  final reasons = <String>[];
  final warnings = <String>[];

  final cardThreadIds = <String>[];
  final seenCards = <String>{};
  final rawCards = map['cards'];
  if (rawCards is List) {
    for (final item in rawCards) {
      final tag = _normalizeTag(item?.toString() ?? '');
      final tid = threadIdByTag[tag];
      if (tid == null) {
        dropped++;
        reasons.add('粗筛 cards 含未知编号 $tag');
        continue;
      }
      if (followingTags.contains(tag)) {
        dropped++;
        reasons.add('粗筛 cards 重复纳入追更帖 $tag');
        continue;
      }
      if (seenCards.add(tid) && cardThreadIds.length < maxCards) {
        cardThreadIds.add(tid);
      }
    }
  } else if (rawCards != null) {
    dropped++;
    reasons.add('粗筛 cards 字段不是数组');
  }

  final topics = <CatchupTopic>[];
  final assignedThreads = <String>{};
  final rawTopics = map['topics'];
  if (rawTopics is List) {
    var topicIndex = 1;
    for (final item in rawTopics) {
      if (item is! Map) {
        dropped++;
        reasons.add('议题项不是对象');
        continue;
      }
      final headline = item['headline']?.toString().trim() ?? '';
      final reason = item['reason']?.toString().trim() ?? '';
      final rawThreads = item['threads'];
      if (headline.isEmpty || rawThreads is! List) {
        dropped++;
        reasons.add('议题缺少标题或 threads');
        continue;
      }
      if (headline.runes.length > 18) {
        warnings.add('议题标题超长(${headline.runes.length}字): $headline');
      }
      if (reason.runes.length > 24) {
        warnings.add('议题理由超长(${reason.runes.length}字): $reason');
      }
      final tids = <String>[];
      final localSeen = <String>{};
      for (final t in rawThreads) {
        final tag = _normalizeTag(t?.toString() ?? '');
        final tid = threadIdByTag[tag];
        if (tid == null) {
          dropped++;
          reasons.add('议题「$headline」含未知编号 $tag');
          continue;
        }
        if (assignedThreads.contains(tid)) {
          dropped++;
          reasons.add('议题「$headline」重复归类 $tag');
          continue;
        }
        if (localSeen.add(tid)) {
          tids.add(tid);
        }
      }
      if (tids.length < 2) {
        dropped++;
        reasons.add('议题「$headline」有效帖数不足 2 篇，已丢弃');
        continue;
      }
      assignedThreads.addAll(tids);
      topics.add(
        CatchupTopic(
          id: 'topic_$topicIndex',
          headline: headline,
          reason: reason,
          threadIds: tids,
        ),
      );
      topicIndex++;
    }
  }

  return ValidatedTriageResult(
    ok: true,
    cardThreadIds: cardThreadIds,
    topics: topics,
    droppedClaims: dropped,
    droppedReasons: reasons,
    lengthWarnings: warnings,
  );
}

// ============================================================================
// Stage 2: Single-Thread Catchup Card Validator
// ============================================================================

final class ValidatedCardResult {
  const ValidatedCardResult({
    required this.ok,
    this.verdict,
    this.gist,
    this.turn,
    this.points = const <CardPoint>[],
    this.positions = const <CardPosition>[],
    this.jumpToFloor,
    this.droppedClaims = 0,
    this.droppedReasons = const <String>[],
    this.lengthWarnings = const <String>[],
    this.error,
  });

  final bool ok;
  final String? verdict;
  final String? gist;
  final String? turn;
  final List<CardPoint> points;
  final List<CardPosition> positions;
  final int? jumpToFloor;
  final int droppedClaims;
  final List<String> droppedReasons;
  final List<String> lengthWarnings;
  final String? error;
}

const Set<String> _validCardVerdicts = <String>{'substantive', 'minor', 'none'};

/// Validates a single `dailyCatchupCard` JSON output (§6.3, §7).
///
/// - [validFloors]: exact set of floor numbers sent to the model (including `#1` if OP excerpt was provided).
/// - [ownTextByFloor]: map from floor number to the post's OWN text (with QuoteBlocks stripped and
///   replaced by `\u0000` boundary markers so quotes cannot span removed quotes).
/// - [fallbackJumpFloor]: first floor in the card's new range, used if `jump_to` is invalid.
ValidatedCardResult validateCatchupCardOutput({
  required String rawText,
  required Set<int> validFloors,
  required Map<int, String> ownTextByFloor,
  required int fallbackJumpFloor,
}) {
  final parsed = parseStrictJsonObject(rawText);
  if (parsed.map == null) {
    return ValidatedCardResult(
      ok: false,
      error: DiagnosticText.redact(parsed.error ?? 'JSON 解析失败'),
    );
  }
  final map = parsed.map!;
  var dropped = 0;
  final reasons = <String>[];
  final warnings = <String>[];

  // 1. Verdict enum check (§7.6)
  final rawVerdict = map['verdict']?.toString().trim() ?? '';
  String verdict;
  if (_validCardVerdicts.contains(rawVerdict)) {
    verdict = rawVerdict;
  } else {
    verdict = 'minor';
    dropped++;
    reasons.add('无效 verdict "$rawVerdict"，已回退 minor');
  }

  // 2. Gist (strip illegal citations, keep text; record length warning, no truncation)
  final rawGist = map['gist']?.toString().trim() ?? '';
  final cleanedGist = _stripIllegalCardRefs(
    rawGist,
    validFloors,
    onDropped: (r) {
      dropped++;
      reasons.add('gist $r');
    },
  );
  if (cleanedGist.runes.length > 60) {
    warnings.add('gist 超长(${cleanedGist.runes.length}字)');
  }

  // 3. Turn
  final rawTurnObj = map['turn'];
  String? turn;
  if (rawTurnObj != null) {
    final t = rawTurnObj.toString().trim();
    if (t.isNotEmpty && t.toLowerCase() != 'null') {
      turn = _stripIllegalCardRefs(
        t,
        validFloors,
        onDropped: (r) {
          dropped++;
          reasons.add('turn $r');
        },
      );
      if (turn.runes.length > 30) {
        warnings.add('turn 超长(${turn.runes.length}字)');
      }
    }
  }

  // 4. Points (§7.2: remove point if any floor invalid or empty)
  final points = <CardPoint>[];
  if (verdict != 'none' && map['points'] is List) {
    for (final rawPt in map['points'] as List) {
      if (rawPt is! Map) {
        dropped++;
        reasons.add('point 结构非法');
        continue;
      }
      final text = rawPt['text']?.toString().trim() ?? '';
      final floors = _parseIntList(rawPt['floors'] ?? rawPt['refs']);
      if (text.isEmpty || floors.isEmpty) {
        dropped++;
        reasons.add('point 缺少文本或楼层引用');
        continue;
      }
      final bad = floors.where((f) => !validFloors.contains(f)).toList();
      if (bad.isNotEmpty) {
        dropped++;
        reasons.add('point 引用了不存在的楼层 $bad');
        continue;
      }
      final cleanText = _stripIllegalCardRefs(
        text,
        validFloors,
        onDropped: (r) {
          dropped++;
          reasons.add('point $r');
        },
      );
      if (cleanText.runes.length > 40) {
        warnings.add('point 超长(${cleanText.runes.length}字)');
      }
      points.add(CardPoint(text: cleanText, floors: floors.toSet().toList()));
    }
  }

  // 5. Positions (§7.2, §7.3 verbatim quote check, §7.5 minority recompute)
  final validPositions = <CardPosition>[];
  if (verdict != 'none' && map['positions'] is List) {
    for (final rawPos in map['positions'] as List) {
      if (rawPos is! Map) {
        dropped++;
        reasons.add('position 结构非法');
        continue;
      }
      final stance = rawPos['stance']?.toString().trim() ?? '';
      final quote = rawPos['quote']?.toString().trim() ?? '';
      final floors = _parseIntList(rawPos['floors'] ?? rawPos['refs']);
      if (stance.isEmpty || floors.isEmpty) {
        dropped++;
        reasons.add('position 缺少立场或楼层');
        continue;
      }
      final bad = floors.where((f) => !validFloors.contains(f)).toList();
      if (bad.isNotEmpty) {
        dropped++;
        reasons.add('position「$stance」引用了不存在的楼层 $bad');
        continue;
      }
      if (!_isVerbatimQuoteInFloors(quote, floors, ownTextByFloor)) {
        dropped++;
        reasons.add('position「$stance」原话未通过逐字核对');
        continue;
      }
      if (stance.runes.length > 20) {
        warnings.add('stance 超长(${stance.runes.length}字)');
      }
      validPositions.add(
        CardPosition(
          stance: stance,
          floors: floors.toSet().toList(),
          quote: quote,
        ),
      );
    }
  }

  // Spec §6.1 rule 5: only write positions when >=2 distinct stances exist.
  final List<CardPosition> normalizedPositions;
  if (validPositions.length < 2) {
    if (validPositions.length == 1) {
      dropped++;
      reasons.add('仅剩 1 条有效立场，不构成多方立场已清除');
    }
    normalizedPositions = const <CardPosition>[];
  } else {
    normalizedPositions = recomputeMinorityFlags(validPositions);
  }
  // 6. jump_to (§7.2: fallback to first floor in range if invalid)
  final rawJump = map['jump_to'];
  final parsedJump = rawJump is num
      ? rawJump.toInt()
      : int.tryParse(rawJump?.toString() ?? '');
  final int jumpTo;
  if (parsedJump != null && validFloors.contains(parsedJump)) {
    jumpTo = parsedJump;
  } else {
    jumpTo = fallbackJumpFloor;
    if (parsedJump != null) {
      dropped++;
      reasons.add('jump_to #$parsedJump 不在输入范围内，已回退 #$fallbackJumpFloor');
    }
  }

  return ValidatedCardResult(
    ok: true,
    verdict: verdict,
    gist: cleanedGist.isEmpty
        ? (verdict == 'none' ? '新楼层以闲聊为主' : '本时段有新回复')
        : cleanedGist,
    turn: verdict == 'none' ? null : turn,
    points: points,
    positions: normalizedPositions,
    jumpToFloor: jumpTo,
    droppedClaims: dropped,
    droppedReasons: reasons,
    lengthWarnings: warnings,
  );
}

/// Recomputes `minority` strictly by §6.1 rule 6:
/// `minority = positions.length >= 2 && count(i) * 3 <= max(count(j) for j != i)`.
List<CardPosition> recomputeMinorityFlags(List<CardPosition> positions) {
  if (positions.length < 2) {
    return <CardPosition>[
      for (final p in positions) p.copyWith(minority: false),
    ];
  }
  final counts = positions.map((p) => p.floors.toSet().length).toList();
  return <CardPosition>[
    for (var i = 0; i < positions.length; i++)
      () {
        var maxOther = 0;
        for (var j = 0; j < counts.length; j++) {
          if (j != i && counts[j] > maxOther) {
            maxOther = counts[j];
          }
        }
        final isMinority = maxOther > 0 && counts[i] * 3 <= maxOther;
        return positions[i].copyWith(minority: isMinority);
      }(),
  ];
}

// ============================================================================
// Past-Day Recap Validator (§6.4, §7)
// ============================================================================

/// Reference metadata passed to [validateDayRecapOutput] for each `[R#]` footprint.
final class RecapReadRefInput {
  const RecapReadRefInput({
    required this.ref,
    required this.threadId,
    required this.boardId,
    required this.title,
    required this.afterReplies,
    this.readCursorFloor,
    required this.validFloors,
    this.fallbackJumpFloor,
    this.postIdByFloor = const <int, String>{},
  });

  final String ref;
  final String threadId;
  final String boardId;
  final String title;
  final int afterReplies;
  final int? readCursorFloor;
  final Set<int> validFloors;
  final int? fallbackJumpFloor;
  final Map<int, String> postIdByFloor;
}

/// Reference metadata passed to [validateDayRecapOutput] for each `[M#]` missed thread.
final class RecapMissedRefInput {
  const RecapMissedRefInput({
    required this.ref,
    required this.threadId,
    required this.boardId,
    required this.title,
    required this.replyCount,
    this.dayReplies,
    required this.hasExcerpts,
    this.validFloors = const <int>{},
    this.cardSeen = false,
    this.postIdByFloor = const <int, String>{},
  });

  final String ref;
  final String threadId;
  final String boardId;
  final String title;
  final int replyCount;
  final int? dayReplies;
  final bool hasExcerpts;
  final Set<int> validFloors;
  final bool cardSeen;
  final Map<int, String> postIdByFloor;
}

final class ValidatedRecapResult {
  const ValidatedRecapResult({
    required this.ok,
    this.dayLine = '',
    this.readUpdates = const <RecapReadUpdate>[],
    this.missed = const <RecapMissedItem>[],
    this.tomorrow = const <RecapTomorrowItem>[],
    this.droppedClaims = 0,
    this.droppedReasons = const <String>[],
    this.lengthWarnings = const <String>[],
    this.error,
  });

  final bool ok;
  final String dayLine;
  final List<RecapReadUpdate> readUpdates;
  final List<RecapMissedItem> missed;
  final List<RecapTomorrowItem> tomorrow;
  final int droppedClaims;
  final List<String> droppedReasons;
  final List<String> lengthWarnings;
  final String? error;
}

/// Validates `dailyDayRecap` JSON output (§6.4, §7).
ValidatedRecapResult validateDayRecapOutput({
  required String rawText,
  required Map<String, RecapReadRefInput> readRefs,
  required Map<String, RecapMissedRefInput> missedRefs,
}) {
  final parsed = parseStrictJsonObject(rawText);
  if (parsed.map == null) {
    return ValidatedRecapResult(
      ok: false,
      error: DiagnosticText.redact(parsed.error ?? 'JSON 解析失败'),
    );
  }
  final map = parsed.map!;
  var dropped = 0;
  final reasons = <String>[];
  final warnings = <String>[];

  final validFloorsByRef = <String, Set<int>>{
    for (final e in readRefs.entries) e.key: e.value.validFloors,
    for (final e in missedRefs.entries)
      e.key: e.value.hasExcerpts ? e.value.validFloors : const <int>{},
  };
  final allValidRefs = <String>{...readRefs.keys, ...missedRefs.keys};

  // 1. day_line
  final rawDayLine = map['day_line']?.toString().trim() ?? '';
  final dayLine = _stripIllegalRecapRefs(
    rawDayLine,
    validRefs: allValidRefs,
    validFloorsByRef: validFloorsByRef,
    forbidAllFloors: false,
    onDropped: (r) {
      dropped++;
      reasons.add('day_line $r');
    },
  );
  if (dayLine.runes.length > 50) {
    warnings.add('day_line 超长(${dayLine.runes.length}字)');
  }

  // 2. read_updates
  final readUpdates = <RecapReadUpdate>[];
  final seenReadRefs = <String>{};
  if (map['read_updates'] is List) {
    for (final raw in map['read_updates'] as List) {
      if (raw is! Map) {
        dropped++;
        reasons.add('read_updates 项不是对象');
        continue;
      }
      final ref = _normalizeTag(raw['ref']?.toString() ?? '');
      final meta = readRefs[ref];
      if (meta == null) {
        dropped++;
        reasons.add('read_updates 含未知足迹编号 $ref');
        continue;
      }
      if (!seenReadRefs.add(ref)) continue;

      final rawVerdict = raw['verdict']?.toString().trim() ?? '';
      if (rawVerdict == 'none') continue;
      String verdict;
      if (rawVerdict == 'substantive' || rawVerdict == 'minor') {
        verdict = rawVerdict;
      } else {
        verdict = 'minor';
        dropped++;
        reasons.add('read_updates[$ref] 无效 verdict "$rawVerdict"，已回退 minor');
      }

      final after = _stripIllegalRecapRefs(
        raw['after']?.toString().trim() ?? '',
        validRefs: allValidRefs,
        validFloorsByRef: validFloorsByRef,
        forbidAllFloors: false,
        onDropped: (r) {
          dropped++;
          reasons.add('read_updates[$ref].after $r');
        },
      );
      if (after.isEmpty) {
        dropped++;
        reasons.add('read_updates[$ref] after 为空');
        continue;
      }
      if (after.runes.length > 60) {
        warnings.add('read_updates[$ref].after 超长(${after.runes.length}字)');
      }

      final rawJump = raw['jump_to'];
      final parsedJump = rawJump is num
          ? rawJump.toInt()
          : int.tryParse(rawJump?.toString() ?? '');
      int? jumpTo;
      if (parsedJump != null && meta.validFloors.contains(parsedJump)) {
        jumpTo = parsedJump;
      } else {
        jumpTo = meta.fallbackJumpFloor;
        if (parsedJump != null) {
          dropped++;
          reasons.add('read_updates[$ref] jump_to #$parsedJump 不在范围内，已回退');
        }
      }

      readUpdates.add(
        RecapReadUpdate(
          ref: ref,
          threadId: meta.threadId,
          boardId: meta.boardId,
          title: meta.title,
          verdict: verdict,
          after: after,
          jumpToFloor: jumpTo,
          afterReplies: meta.afterReplies,
          readCursorFloor: meta.readCursorFloor,
          postIdByFloor: meta.postIdByFloor,
        ),
      );
    }
  }

  // 3. missed (§7.4: title_only cannot cite floors; rewrite evidence to title_only if no excerpts)
  final missed = <RecapMissedItem>[];
  final seenMissedRefs = <String>{};
  if (map['missed'] is List) {
    for (final raw in map['missed'] as List) {
      if (raw is! Map) {
        dropped++;
        reasons.add('missed 项不是对象');
        continue;
      }
      final ref = _normalizeTag(raw['ref']?.toString() ?? '');
      final meta = missedRefs[ref];
      if (meta == null) {
        dropped++;
        reasons.add('missed 含未知编号 $ref');
        continue;
      }
      if (!seenMissedRefs.add(ref)) continue;

      final modelEvidence = raw['evidence']?.toString().trim() ?? 'title_only';
      final effectiveEvidence = meta.hasExcerpts && modelEvidence == 'read'
          ? 'read'
          : 'title_only';
      final isTitleOnly = effectiveEvidence == 'title_only';
      if (!meta.hasExcerpts && modelEvidence == 'read') {
        dropped++;
        reasons.add('missed[$ref] 无摘录却标为 read，已改写为 title_only');
      }

      final why = _stripIllegalRecapRefs(
        raw['why']?.toString().trim() ?? '',
        validRefs: allValidRefs,
        validFloorsByRef: validFloorsByRef,
        forbidAllFloors: isTitleOnly,
        onDropped: (r) {
          dropped++;
          reasons.add('missed[$ref].why $r');
        },
      );
      final angle = _stripIllegalRecapRefs(
        raw['angle']?.toString().trim() ?? '',
        validRefs: allValidRefs,
        validFloorsByRef: validFloorsByRef,
        forbidAllFloors: isTitleOnly,
        onDropped: (r) {
          dropped++;
          reasons.add('missed[$ref].angle $r');
        },
      );
      if (why.runes.length > 40) {
        warnings.add('missed[$ref].why 超长(${why.runes.length}字)');
      }
      if (angle.runes.length > 40) {
        warnings.add('missed[$ref].angle 超长(${angle.runes.length}字)');
      }

      missed.add(
        RecapMissedItem(
          ref: ref,
          threadId: meta.threadId,
          boardId: meta.boardId,
          title: meta.title,
          replyCount: meta.replyCount,
          dayReplies: meta.dayReplies,
          evidence: effectiveEvidence,
          why: why,
          angle: angle,
          cardSeen: meta.cardSeen,
        ),
      );
    }
  }

  // 4. tomorrow (must be backed by excerpts; strip illegal refs)
  final tomorrow = <RecapTomorrowItem>[];
  if (map['tomorrow'] is List) {
    for (final raw in map['tomorrow'] as List) {
      if (raw is! Map) {
        dropped++;
        reasons.add('tomorrow 项不是对象');
        continue;
      }
      final ref = _normalizeTag(raw['ref']?.toString() ?? '');
      final rMeta = readRefs[ref];
      final mMeta = missedRefs[ref];
      if (rMeta == null && mMeta == null) {
        dropped++;
        reasons.add('tomorrow 含未知编号 $ref');
        continue;
      }
      if (mMeta != null && !mMeta.hasExcerpts) {
        dropped++;
        reasons.add('tomorrow[$ref] 仅有标题无楼层摘录支撑，已丢弃');
        continue;
      }
      if (rMeta != null && rMeta.validFloors.isEmpty) {
        dropped++;
        reasons.add('tomorrow[$ref] 足迹帖无读后楼层摘录支撑，已丢弃');
        continue;
      }
      final text = _stripIllegalRecapRefs(
        raw['text']?.toString().trim() ?? '',
        validRefs: allValidRefs,
        validFloorsByRef: validFloorsByRef,
        forbidAllFloors: false,
        onDropped: (r) {
          dropped++;
          reasons.add('tomorrow[$ref].text $r');
        },
      );
      if (text.isEmpty) continue;
      if (text.runes.length > 40) {
        warnings.add('tomorrow[$ref].text 超长(${text.runes.length}字)');
      }

      final firstFloor = _extractFirstFloorForRef(text, ref);
      final validFloors = validFloorsByRef[ref] ?? const <int>{};
      final jumpFloor = firstFloor != null && validFloors.contains(firstFloor)
          ? firstFloor
          : (rMeta?.fallbackJumpFloor ??
                (validFloors.isNotEmpty ? validFloors.first : null));

      tomorrow.add(
        RecapTomorrowItem(
          ref: ref,
          threadId: rMeta?.threadId ?? mMeta!.threadId,
          boardId: rMeta?.boardId ?? mMeta!.boardId,
          title: rMeta?.title ?? mMeta!.title,
          text: text,
          jumpToFloor: jumpFloor,
          postIdByFloor: rMeta?.postIdByFloor ?? mMeta!.postIdByFloor,
        ),
      );
    }
  }

  return ValidatedRecapResult(
    ok: true,
    dayLine: dayLine,
    readUpdates: readUpdates,
    missed: missed,
    tomorrow: tomorrow,
    droppedClaims: dropped,
    droppedReasons: reasons,
    lengthWarnings: warnings,
  );
}

// ============================================================================
// Helpers
// ============================================================================

String _normalizeTag(String raw) {
  var t = raw.trim();
  if (t.startsWith('[') && t.endsWith(']') && t.length >= 2) {
    t = t.substring(1, t.length - 1).trim();
  }
  return t.toUpperCase();
}

List<int> _parseIntList(Object? raw) {
  if (raw is! List) return const <int>[];
  final out = <int>[];
  for (final item in raw) {
    final v = item is num ? item.toInt() : int.tryParse(item?.toString() ?? '');
    if (v != null) out.add(v);
  }
  return out;
}

String _normalizeForQuote(String s) => s.replaceAll(RegExp(r'\s+'), '');

/// §7.3: After stripping whitespace, [quote] must be a substring of the cited floors'
/// OWN text (with QuoteBlocks removed and replaced by `\u0000` separators).
/// Never allows placeholder tokens (`〔引`) or cross-quote/cross-floor splicing.
bool _isVerbatimQuoteInFloors(
  String quote,
  List<int> floors,
  Map<int, String> ownTextByFloor,
) {
  final normQuote = _normalizeForQuote(quote);
  if (normQuote.isEmpty) return false;
  if (normQuote.contains('〔引') || normQuote.contains('\u0000')) return false;

  // Join cited floors' own texts with `\u0000` so a quote matches any contiguous
  // run of author-written text inside any cited floor without crossing QuoteBlocks
  // or stitching across separate floors.
  final pool = floors
      .map((f) => _normalizeForQuote(ownTextByFloor[f] ?? ''))
      .where((s) => s.isNotEmpty)
      .join('\u0000');
  if (pool.isEmpty) return false;
  return pool.contains(normQuote);
}

final RegExp _cardIllegalBracketRef = RegExp(
  r'\[(?:[TRM]\d+(?:#\d+)?|#(\d+)|(\d+))\]',
);

String _stripIllegalCardRefs(
  String text,
  Set<int> validFloors, {
  required void Function(String reason) onDropped,
}) {
  if (text.isEmpty) return text;
  final cleaned = text.replaceAllMapped(_cardIllegalBracketRef, (m) {
    final whole = m[0]!;
    final floorStr = m[1] ?? m[2];
    if (floorStr != null) {
      final f = int.tryParse(floorStr);
      if (f != null && validFloors.contains(f)) {
        return whole;
      }
      onDropped('含非法楼层引用 $whole');
      return '';
    }
    // Single-card text must not carry [T#]/[R#]/[M#] tags.
    onDropped('含非法跨帖引用 $whole');
    return '';
  });
  return cleaned.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
}

final RegExp _recapRefRegex = RegExp(r'\[([RM]\d+)(?:#(\d+))?\]');
final RegExp _bareFloorInTitleOnlyRegex = RegExp(
  r'(?:\[#\d+\]|(?<![A-Za-z0-9])#\d+楼?)',
);

String _stripIllegalRecapRefs(
  String text, {
  required Set<String> validRefs,
  required Map<String, Set<int>> validFloorsByRef,
  required bool forbidAllFloors,
  required void Function(String reason) onDropped,
}) {
  if (text.isEmpty) return text;
  var out = text.replaceAllMapped(_recapRefRegex, (m) {
    final ref = m[1]!.toUpperCase();
    final floorStr = m[2];
    if (!validRefs.contains(ref)) {
      onDropped('引用了不存在的编号 ${m[0]}');
      return '';
    }
    if (floorStr != null) {
      final floor = int.tryParse(floorStr);
      if (forbidAllFloors) {
        onDropped('title_only 违规引用楼层 ${m[0]}');
        return '[$ref]';
      }
      final allowed = validFloorsByRef[ref] ?? const <int>{};
      if (floor == null || !allowed.contains(floor)) {
        onDropped('引用了不存在的楼层 ${m[0]}');
        return '';
      }
    }
    return m[0]!;
  });
  if (forbidAllFloors) {
    out = out.replaceAllMapped(_bareFloorInTitleOnlyRegex, (m) {
      onDropped('title_only 违规出现楼层号 ${m[0]}');
      return '';
    });
  }
  return out.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
}

int? _extractFirstFloorForRef(String text, String ref) {
  for (final m in _recapRefRegex.allMatches(text)) {
    if (m[1]?.toUpperCase() == ref && m[2] != null) {
      return int.tryParse(m[2]!);
    }
  }
  return null;
}
