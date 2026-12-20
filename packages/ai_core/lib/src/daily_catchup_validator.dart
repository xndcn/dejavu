import 'dart:convert';

import 'package:forum_core/forum_core.dart';

import 'citations.dart';
import 'daily_catchup.dart';
import 'partial_json_parser.dart';
import 'reader_memory.dart';

/// Hide even the opening bracket when a delta ends immediately before T/I/R/M.
String stripTrailingIncompleteCitation(String text) {
  final start = text.lastIndexOf('[');
  if (start < 0 || text.indexOf(']', start) >= 0) return text;
  if (start == text.length - 1 || 'TIiRM'.contains(text[start + 1])) {
    return text.substring(0, start);
  }
  return text;
}

// A prompt-only gateway can still return containers in place of copy.
// Never let Map/List.toString() turn a malformed draft into a saved article.
bool _invalidDailyCopy(Map<String, dynamic> input) {
  for (final MapEntry(:key, :value) in input.entries) {
    if (value is List) {
      if (const {'threads', 'quiet_follows'}.contains(key)) {
        if (value.any((item) => item is! String)) return true;
      } else if (_dailyRows.contains(key) ||
          const {
            'dream_proposals',
            'memory_proposals',
            'memory_nudge',
          }.contains(key)) {
        if (value.whereType<Map<String, dynamic>>().any(_invalidDailyCopy)) {
          return true;
        }
      } else {
        return true;
      }
    } else if (value is Map) {
      return true;
    }
  }
  return false;
}

const _dailyRows = {
  'follow_updates',
  'lead_stories',
  'fresh_threads',
  'quick_scan',
  'serendipity',
  'sides',
  'picks',
  'closures',
  'read_updates',
  'missed',
  'worth_picking_up',
  'tomorrow',
};

// Only schema-shaped data reaches the shared evidence mappers. In particular,
// never stringify an object in a text field or a partially written ref ID.
Map<String, dynamic> _previewFields(Map<String, dynamic> input) {
  final out = <String, dynamic>{};
  for (final MapEntry(:key, :value) in input.entries) {
    if (value is String) {
      out[key] = stripTrailingIncompleteCitation(value);
    } else if (value is List && _dailyRows.contains(key)) {
      out[key] = value
          .whereType<Map<String, dynamic>>()
          .map(_previewFields)
          .toList();
    } else if (value is List && (key == 'threads' || key == 'quiet_follows')) {
      out[key] = value.whereType<String>().toList();
    } else if (key == 'is_update' && value is bool ||
        (key == 'jump_floor' || key == 'jump_to') && value is int) {
      out[key] = value;
    }
  }
  return out;
}

Map<String, dynamic> _projectPartial(PartialJsonParseResult partial) {
  final map = _previewFields(partial.value!);
  // T1 is a prefix of T10. With reordered fields the sentence may already
  // exist when the first digit arrives. Wait for the actual closing quote.
  if (partial.openStringField == 'ref') {
    final rows = map[partial.activeTopLevelKey];
    if (rows is List && rows.lastOrNull is Map) {
      final row = rows.last as Map;
      if (partial.activeTopLevelKey == 'lead_stories') {
        final picks = row['picks'];
        if (picks is List && picks.lastOrNull is Map) {
          (picks.last as Map).remove('ref');
        }
      } else {
        row.remove('ref');
      }
    }
  }
  return map;
}

CatchupBriefEdition? previewDailyBriefPartial({
  required PartialJsonParseResult partial,
  required Map<String, BriefThreadInputMeta> threadsByRef,
  Map<String, AiCitationSource> imageRefs = const <String, AiCitationSource>{},
  bool isDelta = false,
}) {
  final input = partial.value;
  if (input == null) return null;
  final map = _projectPartial(partial);
  if (partial.openStringField == 'threads' &&
      map[partial.activeTopLevelKey] is List) {
    final last = (map[partial.activeTopLevelKey] as List).lastOrNull;
    if (last is Map) {
      final refs = last['threads'];
      if (refs is List<String> && refs.isNotEmpty) refs.removeLast();
    }
  }
  if (map['quiet_follows'] case final List<String> refs) {
    map['quiet_follows'] = refs
        .take(partial.closedArrayCounts['quiet_follows'] ?? refs.length)
        .toList();
  }
  return _mapBrief(
    map,
    {
      for (final e in threadsByRef.entries)
        if (e.value.threadId.isNotEmpty) e.key: e.value,
    },
    isDelta,
    preview: true,
    imageRefs: imageRefs,
    openFreshIndex: partial.activeTopLevelKey == 'fresh_threads'
        ? partial.closedArrayCounts['fresh_threads'] ?? 0
        : null,
    openLeadIndex: partial.activeTopLevelKey == 'lead_stories'
        ? partial.closedArrayCounts['lead_stories']
        : null,
  ).brief;
}

DayRecap? previewDayRecapPartial({
  required PartialJsonParseResult partial,
  required Map<String, RecapReadRefInput> readRefs,
  required Map<String, RecapMissedRefInput> missedRefs,
  int generatedAtMs = 0,
  int deepReadCount = 0,
  int bouncedReadCount = 0,
  int totalReadCount = 0,
  List<int> hourlyReadCounts = const [],
  List<RecapQuietRead> quietReads = const [],
}) {
  final input = partial.value;
  if (input == null) return null;
  final map = _projectPartial(partial);
  map.putIfAbsent('day_line', () => '');
  final result = _mapRecap(map, readRefs, missedRefs);
  final missed = result.missed
      .where((m) => m.angle.isNotEmpty && m.threadId.isNotEmpty)
      .toList();
  final updates = result.readUpdates
      .where((u) => u.threadId.isNotEmpty)
      .toList();
  if (result.dayLine.isEmpty &&
      result.journalProse.isEmpty &&
      result.journalTitle.isEmpty &&
      updates.isEmpty &&
      missed.isEmpty &&
      result.tomorrow.isEmpty) {
    return null;
  }
  return DayRecap(
    dayLine: result.dayLine,
    journalTitle: result.journalTitle,
    journalProse: result.journalProse,
    readUpdates: updates,
    missed: missed,
    tomorrow: result.tomorrow,
    generatedAtMs: generatedAtMs,
    deepReadCount: deepReadCount,
    bouncedReadCount: bouncedReadCount,
    totalReadCount: totalReadCount,
    hourlyReadCounts: hourlyReadCounts,
    quietReads: quietReads,
    dreamProposals: const [],
  );
}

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
    if (firstNl < 0 ||
        lastFence <= firstNl ||
        lastFence != trimmed.length - 3) {
      return (map: null, error: '代码块围栏未闭合，无法解析 JSON');
    }
    final fenceLang = trimmed.substring(3, firstNl).trim().toLowerCase();
    if (fenceLang.isNotEmpty && fenceLang != 'json') {
      return (map: null, error: '不支持的代码块类型：$fenceLang');
    }
    trimmed = trimmed.substring(firstNl + 1, lastFence).trim();
  }
  try {
    final decoded = jsonDecode(escapeJsonStringControls(trimmed));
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
    this.journalTitle = '',
    this.journalProse = '',
    this.readUpdates = const <RecapReadUpdate>[],
    this.missed = const <RecapMissedItem>[],
    this.tomorrow = const <RecapTomorrowItem>[],
    this.dreamProposals = const <MemoryDreamProposal>[],
    this.droppedClaims = 0,
    this.droppedReasons = const <String>[],
    this.lengthWarnings = const <String>[],
    this.error,
  });

  final bool ok;
  final String dayLine;
  final String journalTitle;
  final String journalProse;
  final List<RecapReadUpdate> readUpdates;
  final List<RecapMissedItem> missed;
  final List<RecapTomorrowItem> tomorrow;
  final List<MemoryDreamProposal> dreamProposals;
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
  if (_invalidDailyCopy(parsed.map!)) {
    return const ValidatedRecapResult(ok: false, error: '日终回顾字段格式错误');
  }
  final result = _mapRecap(parsed.map!, readRefs, missedRefs);
  if (result.dayLine.isEmpty &&
      result.journalProse.isEmpty &&
      result.readUpdates.isEmpty &&
      result.missed.isEmpty &&
      result.tomorrow.isEmpty) {
    return const ValidatedRecapResult(ok: false, error: '日终回顾未产出任何有效内容');
  }
  return result;
}

// Only suppress titles made entirely of navigation actions. The same
// construction with concrete subjects can express a real comparison.
const _readingAction = r'(?:阅读|浏览|切换|翻帖|停留|跳转|深读|收藏|回看)';
final _navigationTitle = RegExp(
  '^在?$_readingAction[与和]$_readingAction之间'
  r'$',
);

String _journalSubtitle(String validated) {
  // The heading is plain text. Inline links belong in the essay below.
  final title = validated.replaceAll(_recapRefRegex, '').trim();
  if (title.runes.length > 16 ||
      title == '昨日手账' ||
      _navigationTitle.hasMatch(title)) {
    return '';
  }
  return title;
}

ValidatedRecapResult _mapRecap(
  Map<String, dynamic> map,
  Map<String, RecapReadRefInput> readRefs,
  Map<String, RecapMissedRefInput> missedRefs,
) {
  var dropped = 0;
  final reasons = <String>[];
  final warnings = <String>[];

  final validFloorsByRef = <String, Set<int>>{
    for (final e in readRefs.entries) e.key: e.value.validFloors,
    for (final e in missedRefs.entries)
      e.key: e.value.hasExcerpts ? e.value.validFloors : const <int>{},
  };
  final allValidRefs = <String>{...readRefs.keys, ...missedRefs.keys};

  // 1. journal_title / journal_prose / day_line
  final rawJournalTitle =
      (map['journal_title'] ?? map['diary_title'] ?? map['title'])
          ?.toString()
          .trim() ??
      '';
  final rawJournalProse =
      (map['journal_prose'] ?? map['diary'] ?? map['journal'])
          ?.toString()
          .trim() ??
      '';
  final journalTitle = _journalSubtitle(
    _stripIllegalRecapRefs(
      rawJournalTitle,
      validRefs: allValidRefs,
      validFloorsByRef: validFloorsByRef,
      forbidAllFloors: false,
      onDropped: (r) {
        dropped++;
        reasons.add('journal_title $r');
      },
    ),
  );
  final journalProse = _stripIllegalRecapRefs(
    rawJournalProse,
    validRefs: allValidRefs,
    validFloorsByRef: validFloorsByRef,
    forbidAllFloors: false,
    onDropped: (r) {
      dropped++;
      reasons.add('journal_prose $r');
    },
  );
  final rawDayLine =
      (map['day_line'] ?? map['day_headline'])?.toString().trim() ??
      (journalTitle.isNotEmpty ? journalTitle : '');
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

  // 2. read_updates / closures
  final readUpdates = <RecapReadUpdate>[];
  final seenReadRefs = <String>{};
  final rawUpdatesList = map['closures'] is List
      ? map['closures'] as List
      : (map['read_updates'] is List ? map['read_updates'] as List : null);
  final isClosureMode = map['closures'] is List;
  if (rawUpdatesList != null) {
    for (final raw in rawUpdatesList) {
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
      if (isClosureMode) {
        verdict = rawVerdict == 'minor' ? 'minor' : 'substantive';
      } else if (rawVerdict == 'substantive' || rawVerdict == 'minor') {
        verdict = rawVerdict;
      } else {
        verdict = 'minor';
        dropped++;
        reasons.add('read_updates[$ref] 无效 verdict "$rawVerdict"，已回退 minor');
      }
      final badge = raw['badge']?.toString().trim() ?? '';

      final afterRaw =
          (raw['conclusion'] ?? raw['after'])?.toString().trim() ?? '';
      final after = _stripIllegalRecapRefs(
        afterRaw,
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

      final rawJump = raw['jump_floor'] ?? raw['jump_to'];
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
          badge: badge,
          jumpToFloor: jumpTo,
          afterReplies: meta.afterReplies,
          readCursorFloor: meta.readCursorFloor,
          postIdByFloor: meta.postIdByFloor,
        ),
      );
    }
  }

  // 3. missed / worth_picking_up (§7.4: title_only cannot cite floors; rewrite evidence to title_only if no excerpts)
  final missed = <RecapMissedItem>[];
  final seenMissedRefs = <String>{};
  final rawMissedList = map['worth_picking_up'] is List
      ? map['worth_picking_up'] as List
      : (map['missed'] is List ? map['missed'] as List : null);
  if (rawMissedList != null) {
    for (final raw in rawMissedList) {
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

      final modelEvidence =
          raw['evidence']?.toString().trim() ??
          (meta.hasExcerpts ? 'read' : 'title_only');
      final effectiveEvidence = meta.hasExcerpts && modelEvidence == 'read'
          ? 'read'
          : 'title_only';
      final isTitleOnly = effectiveEvidence == 'title_only';
      if (!meta.hasExcerpts && modelEvidence == 'read') {
        dropped++;
        reasons.add('missed[$ref] 无摘录却标为 read，已改写为 title_only');
      }

      final rawSlot = raw['slot']?.toString().trim() ?? 'related';
      final slot = rawSlot == 'serendipity' ? 'serendipity' : 'related';

      final whyRaw = (raw['reason'] ?? raw['why'])?.toString().trim() ?? '';
      final angleRaw = (raw['hook'] ?? raw['angle'])?.toString().trim() ?? '';
      final why = _stripIllegalRecapRefs(
        whyRaw,
        validRefs: allValidRefs,
        validFloorsByRef: validFloorsByRef,
        forbidAllFloors: isTitleOnly,
        onDropped: (r) {
          dropped++;
          reasons.add('missed[$ref].why $r');
        },
      );
      final angle = _stripIllegalRecapRefs(
        angleRaw,
        validRefs: allValidRefs,
        validFloorsByRef: validFloorsByRef,
        forbidAllFloors: isTitleOnly,
        onDropped: (r) {
          dropped++;
          reasons.add('missed[$ref].angle $r');
        },
      );
      if (why.isEmpty && angle.isEmpty) {
        dropped++;
        reasons.add('missed[$ref] 缺少补看文案');
        continue;
      }
      if (why.runes.length > 40) {
        warnings.add('missed[$ref].why 超长(${why.runes.length}字)');
      }
      if (angle.runes.length > 55) {
        warnings.add('missed[$ref].angle 超长(${angle.runes.length}字)');
      }

      final rawJump = raw['jump_floor'] ?? raw['jump_to'];
      final parsedJump = rawJump is num
          ? rawJump.toInt()
          : int.tryParse(rawJump?.toString() ?? '');
      int? jumpTo;
      if (!isTitleOnly &&
          parsedJump != null &&
          meta.validFloors.contains(parsedJump)) {
        jumpTo = parsedJump;
      } else if (!isTitleOnly && meta.validFloors.isNotEmpty) {
        jumpTo = _extractFirstFloorForRef(angle, ref) ?? meta.validFloors.first;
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
          slot: slot,
          jumpToFloor: jumpTo,
          postIdByFloor: meta.postIdByFloor,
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
  // 5. dream_proposals / memory_nudge (semi-automatic dreaming suggestions)
  final dreamProposals = <MemoryDreamProposal>[];
  final rawNudges = map['dream_proposals'] is List
      ? map['dream_proposals'] as List
      : map['memory_proposals'] is List
      ? map['memory_proposals'] as List
      : (map['memory_nudge'] is List ? map['memory_nudge'] as List : null);
  if (rawNudges != null) {
    var idx = 1;
    for (final raw in rawNudges) {
      if (raw is! Map) continue;
      final label = (raw['label'] ?? raw['topic'])?.toString().trim() ?? '';
      final because = (raw['because'] ?? raw['basis'])?.toString().trim() ?? '';
      if (label.isEmpty) continue;
      final rawAction = raw['action']?.toString().trim() ?? 'add_quest';
      final action =
          const <String>{
            'add_quest',
            'reinforce_interest',
            'add_exploration',
          }.contains(rawAction)
          ? rawAction
          : 'add_quest';
      final ttlDays =
          ((raw['ttl_days'] as num?)?.toInt() ?? kDefaultQuestTtlDays).clamp(
            1,
            30,
          );
      dreamProposals.add(
        MemoryDreamProposal(
          id: 'dream_$idx',
          action: action,
          label: label,
          because: because,
          ttlDays: ttlDays,
          status: 'pending',
        ),
      );
      idx++;
      if (dreamProposals.length >= 2) break;
    }
  }

  return ValidatedRecapResult(
    ok: true,
    dayLine: dayLine,
    journalTitle: journalTitle,
    journalProse: journalProse,
    readUpdates: readUpdates,
    missed: missed,
    tomorrow: tomorrow,
    dreamProposals: dreamProposals,
    droppedClaims: dropped,
    droppedReasons: reasons,
    lengthWarnings: warnings,
  );
}

// ============================================================================
// Stage 1 Unified Editorial Brief Validator (v6.0 Hybrid Catchup)
// ============================================================================

final class BriefThreadInputMeta {
  const BriefThreadInputMeta({
    required this.ref,
    required this.threadId,
    required this.boardId,
    required this.title,
    required this.following,
    this.readCursorFloor,
    this.windowReplies,
    this.isNewInWindow = false,
    this.createdDateKey,
    this.authorName,
    this.totalReplies,
    this.lastPostAtMs,
    this.coveredMaxFloor,
    this.previouslyCoveredToday = false,
    this.validFloors = const <int>{},
    this.fallbackJumpFloor = 1,
    this.postIdByFloor = const <int, String>{},
  });

  final String ref;
  final String threadId;
  final String boardId;
  final String title;
  final bool following;
  final int? readCursorFloor;
  final int? windowReplies;
  final bool isNewInWindow;
  final String? createdDateKey;
  final String? authorName;
  final int? totalReplies;
  final int? lastPostAtMs;

  BriefThreadRef toThreadRef() => BriefThreadRef(
    ref: ref,
    threadId: threadId,
    boardId: boardId,
    title: title,
    following: following,
    readCursorFloor: readCursorFloor,
    windowReplies: windowReplies,
    coveredMaxFloor: coveredMaxFloor,
    postIdByFloor: postIdByFloor,
    isNewInWindow: isNewInWindow,
    createdDateKey: createdDateKey,
    authorName: authorName,
    totalReplies: totalReplies,
    lastPostAtMs: lastPostAtMs,
  );
  final int? coveredMaxFloor;
  final bool previouslyCoveredToday;
  final Set<int> validFloors;
  final int fallbackJumpFloor;
  final Map<int, String> postIdByFloor;
}

final class ValidatedBriefResult {
  const ValidatedBriefResult({
    required this.ok,
    this.brief,
    this.droppedClaims = 0,
    this.droppedReasons = const <String>[],
    this.lengthWarnings = const <String>[],
    this.error,
  });

  final bool ok;
  final CatchupBriefEdition? brief;
  final int droppedClaims;
  final List<String> droppedReasons;
  final List<String> lengthWarnings;
  final String? error;
}

final RegExp _briefRefRegex = RegExp(r'\[(T\d+)(?:#(\d+)楼?)?\]');
final RegExp _briefImageRegex = RegExp(r'\[(I\d+)\]', caseSensitive: false);

/// Validates unified `dailyCatchupBrief` JSON output against real `[T#]` tags
/// and hydrated floor sets.
ValidatedBriefResult validateDailyBriefOutput({
  required String rawText,
  required Map<String, BriefThreadInputMeta> threadsByRef,
  Map<String, AiCitationSource> imageRefs = const <String, AiCitationSource>{},
  bool isDelta = false,
}) {
  final parsed = parseStrictJsonObject(rawText);
  if (parsed.map == null) {
    return ValidatedBriefResult(
      ok: false,
      error: DiagnosticText.redact(parsed.error ?? 'JSON 解析失败'),
    );
  }
  if (_invalidDailyCopy(parsed.map!) ||
      (parsed.map!.containsKey('fresh_threads') &&
          parsed.map!['fresh_threads'] is! List)) {
    return const ValidatedBriefResult(ok: false, error: '追平简报字段格式错误');
  }
  return _mapBrief(
    parsed.map!,
    threadsByRef,
    isDelta,
    preview: false,
    imageRefs: imageRefs,
  );
}

ValidatedBriefResult _mapBrief(
  Map<String, dynamic> map,
  Map<String, BriefThreadInputMeta> catalog,
  bool isDelta, {
  required bool preview,
  Map<String, AiCitationSource> imageRefs = const <String, AiCitationSource>{},
  int? openFreshIndex,
  int? openLeadIndex,
}) {
  var dropped = 0;
  final reasons = <String>[];
  final warnings = <String>[];

  // Background-only records stay in the directory and may be quiet follows.
  // They cannot supply a fallback jump to a floor predating the cutoff.
  final threadsByRef = {
    for (final e in catalog.entries)
      if (e.value.validFloors.isNotEmpty ||
          (!e.value.previouslyCoveredToday && !e.value.following))
        e.key: e.value,
  };
  final validRefs = threadsByRef.keys.toSet();
  final visible = {for (final t in threadsByRef.values) t.threadId: t};
  final resolvedImageRefs = <String, AiCitationSource>{
    for (final MapEntry(:key, :value) in imageRefs.entries)
      if (value.isImageCitation &&
          value.key == key &&
          visible.containsKey(value.threadId) &&
          ((!visible[value.threadId]!.previouslyCoveredToday &&
                  !visible[value.threadId]!.following) ||
              visible[value.threadId]!.validFloors.contains(value.floor)))
        key: value,
  };
  final validFloorsByRef = <String, Set<int>>{
    for (final e in threadsByRef.entries) e.key: e.value.validFloors,
  };

  String cleanRefs(String raw, String field) {
    if (raw.isEmpty) return '';
    final before = dropped;
    final withImages = raw.replaceAllMapped(_briefImageRegex, (m) {
      final ref = m[1]!.toUpperCase();
      if (resolvedImageRefs.containsKey(ref)) return '[$ref]';
      dropped++;
      reasons.add('$field 引用了不存在的图片编号 ${m[0]}');
      return '';
    });
    final out = withImages.replaceAllMapped(_briefRefRegex, (m) {
      final ref = m[1]!.toUpperCase();
      final floorStr = m[2];
      if (!validRefs.contains(ref)) {
        dropped++;
        reasons.add('$field 引用了不存在的编号 ${m[0]}');
        return '';
      }
      if (floorStr != null) {
        final floor = int.tryParse(floorStr);
        final allowed = validFloorsByRef[ref] ?? const <int>{};
        if (floor == null || !allowed.contains(floor)) {
          dropped++;
          reasons.add('$field 引用了不存在的楼层 ${m[0]}');
          return '[$ref]';
        }
        return '[$ref#$floor]';
      }
      return '[$ref]';
    });
    if (preview &&
        (field == 'lead.side' || field == 'lead.takeaway') &&
        dropped != before) {
      return '';
    }
    return out.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
  }

  int resolveJumpFloor(
    BriefThreadInputMeta meta,
    Object? rawJump,
    String text,
  ) {
    final parsedFloor = rawJump is num
        ? rawJump.toInt()
        : int.tryParse(rawJump?.toString() ?? '');
    if (parsedFloor != null && meta.validFloors.contains(parsedFloor)) {
      return parsedFloor;
    }
    if (parsedFloor != null) {
      dropped++;
      reasons.add('jump_floor [${meta.ref}#$parsedFloor] 不在范围内，已回退');
    }
    for (final m in _briefRefRegex.allMatches(text)) {
      if (m[1]?.toUpperCase() == meta.ref && m[2] != null) {
        final f = int.tryParse(m[2]!);
        if (f != null && meta.validFloors.contains(f)) return f;
      }
    }
    return meta.fallbackJumpFloor;
  }

  final pulse = cleanRefs(map['pulse']?.toString().trim() ?? '', 'pulse');
  if (pulse.runes.length > 48) {
    warnings.add('pulse 超长(${pulse.runes.length}字)');
  }

  // 1. follow_updates + quiet_follows
  final followUpdates = <BriefFollowUpdate>[];
  final seenFollowRefs = <String>{};
  final rawFollows = map['follow_updates'];
  if (rawFollows is List) {
    for (final item in rawFollows) {
      if (item is! Map) continue;
      final ref = _normalizeTag(item['ref']?.toString() ?? '');
      final meta = threadsByRef[ref];
      if (meta == null) {
        dropped++;
        reasons.add('follow_updates 含未知编号 $ref');
        continue;
      }
      if (!meta.following) {
        dropped++;
        reasons.add('follow_updates 未获追更资格 $ref');
        continue;
      }
      if (!seenFollowRefs.add(ref)) continue;
      final update = cleanRefs(
        (item['update'] ?? item['delta'])?.toString().trim() ?? '',
        'follow_updates[$ref]',
      );
      if (update.isEmpty) continue;
      final jf = resolveJumpFloor(meta, item['jump_floor'], update);
      followUpdates.add(
        BriefFollowUpdate(
          ref: ref,
          threadId: meta.threadId,
          boardId: meta.boardId,
          title: meta.title,
          update: update,
          jumpFloor: jf,
          jumpPostId: meta.postIdByFloor[jf],
          readCursorFloor: meta.readCursorFloor,
          windowReplies: meta.windowReplies ?? 0,
        ),
      );
    }
  }

  final quietFollowRefs = <BriefThreadRef>[];
  final seenQuiet = <String>{...seenFollowRefs};
  final rawQuiet = map['quiet_follows'];
  if (rawQuiet is List) {
    for (final item in rawQuiet) {
      final ref = _normalizeTag(item?.toString() ?? '');
      final meta = catalog[ref];
      if (meta != null && meta.following && seenQuiet.add(ref)) {
        quietFollowRefs.add(meta.toThreadRef());
      }
    }
  }

  // 2. lead_stories (narrative cross-thread brief + takeaway + optional sides + picks)
  final leadStories = <BriefLeadStory>[];
  final fusedIds = <String>{};
  final rawLeads = map['lead_stories'];
  if (rawLeads is List) {
    for (final (index, item) in rawLeads.indexed) {
      final drafting = preview && index == openLeadIndex;
      if (item is! Map) continue;
      final headline = cleanRefs(
        item['headline']?.toString().trim() ?? '',
        'lead.headline',
      );
      final prose = cleanRefs(
        (item['prose'] ?? item['summary'])?.toString().trim() ?? '',
        'lead.prose',
      );
      if (headline.isEmpty || (!drafting && prose.isEmpty)) {
        dropped++;
        reasons.add('lead_story 缺少 headline 或 prose');
        continue;
      }
      final kicker = item['kicker']?.toString().trim() ?? '';
      final tag = item['tag']?.toString().trim() ?? '议题聚合';
      final rawStatus = (item['status'] ?? '').toString().trim().toLowerCase();
      final rawIsUpdate =
          item['is_update'] == true ||
          item['isUpdate'] == true ||
          rawStatus == 'update';
      final takeaway = cleanRefs(
        item['takeaway']?.toString().trim() ?? '',
        'lead.takeaway',
      );
      final tRefs = <String>[];
      final tIds = <String>[];
      final seenLeadT = <String>{};
      if (item['threads'] is List) {
        for (final t in item['threads'] as List) {
          final ref = _normalizeTag(t?.toString() ?? '');
          final meta = threadsByRef[ref];
          if (meta != null && seenLeadT.add(ref)) {
            tRefs.add(ref);
            tIds.add(meta.threadId);
          }
        }
      }
      // cleanRefs has already downgraded out-of-range floors to bare refs.
      final grounded = <String>{};
      for (final m in _briefRefRegex.allMatches(prose)) {
        final ref = m[1]!.toUpperCase();
        if (m[2] != null) grounded.add(ref);
        final meta = threadsByRef[ref];
        if (meta != null && seenLeadT.add(ref)) {
          tRefs.add(ref);
          tIds.add(meta.threadId);
        }
      }
      if (tRefs.isEmpty &&
          (!drafting ||
              (item['threads'] is List &&
                  (item['threads'] as List).isNotEmpty))) {
        dropped++;
        reasons.add('lead_story「$headline」未关联有效帖子');
        continue;
      }

      final sides = <BriefLeadSide>[];
      if (item['sides'] is List) {
        for (final s in item['sides'] as List) {
          if (s is! Map) continue;
          final label = s['label']?.toString().trim() ?? '';
          final view = cleanRefs(
            s['view']?.toString().trim() ?? '',
            'lead.side',
          );
          if (label.isNotEmpty && view.isNotEmpty) {
            sides.add(BriefLeadSide(label: label, view: view));
          }
          if (sides.length >= 2) break;
        }
      }

      final picks = <BriefLeadPick>[];
      final seenPickRefs = <String>{};
      if (item['picks'] is List) {
        for (final p in item['picks'] as List) {
          if (p is! Map) continue;
          final ref = _normalizeTag(p['ref']?.toString() ?? '');
          final meta = threadsByRef[ref];
          if (meta == null ||
              !seenLeadT.contains(ref) ||
              !seenPickRefs.add(ref)) {
            continue;
          }
          final label = p['label']?.toString().trim() ?? '';
          if (preview &&
              (label.isEmpty || !meta.validFloors.contains(p['jump_floor']))) {
            continue;
          }
          final jf = resolveJumpFloor(meta, p['jump_floor'], prose);
          picks.add(
            BriefLeadPick(
              ref: ref,
              threadId: meta.threadId,
              boardId: meta.boardId,
              title: meta.title,
              label: label.isEmpty ? meta.title : label,
              jumpFloor: jf,
              jumpPostId: meta.postIdByFloor[jf],
            ),
          );
        }
      }
      // A declared source alone must not hide the reader's follow-up.
      final fused = tIds.toSet().length > 1 && tRefs.every(grounded.contains);
      if (fused) fusedIds.addAll(tIds);
      if (!preview && (picks.isEmpty || fused && picks.length < 2)) {
        for (final ref in tRefs) {
          if (picks.length >= 2) break;
          if (!seenPickRefs.add(ref)) continue;
          final meta = threadsByRef[ref]!;
          final jf = resolveJumpFloor(meta, null, prose);
          picks.add(
            BriefLeadPick(
              ref: ref,
              threadId: meta.threadId,
              boardId: meta.boardId,
              title: meta.title,
              label: picks.isEmpty ? '查看原帖' : '对照原帖',
              jumpFloor: jf,
              jumpPostId: meta.postIdByFloor[jf],
            ),
          );
        }
      }

      final inferredUpdate =
          isDelta &&
          (rawIsUpdate ||
              (tRefs.isNotEmpty &&
                  tRefs.every(
                    (r) => threadsByRef[r]?.previouslyCoveredToday == true,
                  )));
      leadStories.add(
        BriefLeadStory(
          headline: headline,
          kicker: kicker,
          tag: tag,
          isUpdate: inferredUpdate,
          threadRefs: tRefs,
          threadIds: tIds,
          prose: prose,
          takeaway: takeaway,
          sides: sides,
          picks: picks,
        ),
      );
      if (leadStories.length >= kBriefMaxLeadStories) break;
    }
  }

  if (fusedIds.isNotEmpty) {
    followUpdates.removeWhere((f) => fusedIds.contains(f.threadId));
    quietFollowRefs.removeWhere((f) => fusedIds.contains(f.threadId));
  }

  // OP summaries share the same evidence table in previews and final copy.
  final featured = <String>{
    for (final f in followUpdates) f.threadId,
    for (final f in quietFollowRefs) f.threadId,
    for (final story in leadStories) ...story.threadIds,
  };
  bool freshEligible(BriefThreadInputMeta m) =>
      m.isNewInWindow && !m.previouslyCoveredToday && m.validFloors.contains(1);

  // Multi-source copy cannot be safely split after the fact. Never attach
  // someone else's claim to the anchor if a cited source fails validation.
  List<BriefLeadPick>? relatedSources(
    Map<dynamic, dynamic> row,
    BriefThreadInputMeta anchor,
    String raw, {
    required bool fresh,
  }) {
    final floors = <String, int>{};
    final refs = <String>{anchor.ref};
    if (row['threads'] case final List<dynamic> declared) {
      refs.addAll(declared.whereType<String>().map(_normalizeTag));
    }
    for (final m in _briefRefRegex.allMatches(raw)) {
      final ref = m[1]!;
      refs.add(ref);
      final floor = int.tryParse(m[2] ?? '');
      if (floor != null &&
          threadsByRef[ref]?.validFloors.contains(floor) == true) {
        floors.putIfAbsent(ref, () => floor);
      } else if (floor != null) {
        return null;
      }
    }
    if (refs.length == 1) return const [];
    if (refs.length > 3 || !refs.every(floors.containsKey)) return null;
    final ids = <String>{};
    final related = <BriefLeadPick>[];
    for (final ref in refs) {
      final m = threadsByRef[ref];
      if (m == null ||
          !ids.add(m.threadId) ||
          featured.contains(m.threadId) ||
          (fresh ? !freshEligible(m) : m.previouslyCoveredToday)) {
        return null;
      }
      if (ref == anchor.ref) continue;
      final floor = floors[ref]!;
      related.add(
        BriefLeadPick(
          ref: ref,
          threadId: m.threadId,
          boardId: m.boardId,
          title: m.title,
          label: m.title,
          jumpFloor: floor,
          jumpPostId: m.postIdByFloor[floor],
        ),
      );
    }
    return related;
  }

  final freshThreads = <BriefFreshThreadItem>[];
  if (map['fresh_threads'] case final List<dynamic> rows) {
    for (final (index, item) in rows.indexed) {
      if (item is! Map<String, dynamic>) continue;
      final ref = _normalizeTag(item['ref']?.toString() ?? '');
      final meta = threadsByRef[ref];
      if (meta == null || !freshEligible(meta)) {
        dropped++;
        reasons.add('fresh_threads 缺少本窗新发主楼 $ref');
        continue;
      }
      if (featured.contains(meta.threadId)) continue;
      final field = 'fresh_threads[$ref]';
      final raw = item['gist'] is String ? item['gist'] as String : '';
      final gist = cleanRefs(raw, field);
      final prose = gist
          .replaceAll(_briefRefRegex, '')
          .replaceAll(_briefImageRegex, '')
          .trim();
      final inProgress = preview && openFreshIndex == index;
      if (prose.isEmpty) {
        if (!inProgress) {
          dropped++;
          reasons.add('$field 缺少摘要正文');
        }
        continue;
      }
      // A missing chip can fall back to the verified OP. A nonexistent
      // floor downgraded to [Tn] by cleanRefs is not an original [Tn].
      final refs = _briefRefRegex.allMatches(raw);
      final cited = _briefRefRegex
          .allMatches(gist)
          .any((m) => m[1] == ref && m[2] != null);
      if (!inProgress && !cited) {
        if (refs.isNotEmpty && !refs.any((m) => m[1] == ref && m[2] == null)) {
          dropped++;
          reasons.add('$field 引用与本帖有效楼层不符');
          continue;
        }
        warnings.add('$field 缺少本帖引楼');
      }
      final related = relatedSources(item, meta, raw, fresh: true);
      if (related == null) {
        if (!preview) {
          dropped++;
          reasons.add('$field 缺少有效的逐帖证据');
        }
        continue;
      }
      final length = prose.runes.length;
      if (length > (related.isEmpty ? 45 : 75)) {
        warnings.add('$field.gist 超长($length字)');
      }
      final jump = item['jump_floor'];
      final jf = jump is int && meta.validFloors.contains(jump) ? jump : 1;
      if (jump != null && jump != jf) {
        dropped++;
        reasons.add('fresh_threads[$ref] jump_floor 已回退主楼');
      }
      featured.add(meta.threadId);
      featured.addAll(related.map((p) => p.threadId));
      freshThreads.add(
        BriefFreshThreadItem(
          related: related,
          ref: ref,
          threadId: meta.threadId,
          boardId: meta.boardId,
          title: meta.title,
          tag: item['tag']?.toString().trim() ?? '分享',
          gist: gist,
          jumpFloor: jf,
          jumpPostId: meta.postIdByFloor[jf],
          replyCount: meta.totalReplies ?? meta.windowReplies ?? 0,
        ),
      );
      if (freshThreads.length >= kBriefMaxFreshThreads) break;
    }
  }

  // quick_scan
  final quickScan = <BriefQuickScanItem>[];
  final seenQuick = <String>{};
  if (map['quick_scan'] is List) {
    for (final item in map['quick_scan'] as List) {
      if (item is! Map) continue;
      final ref = _normalizeTag(item['ref']?.toString() ?? '');
      final meta = threadsByRef[ref];
      if (meta == null || !seenQuick.add(ref)) {
        if (meta == null) {
          dropped++;
          reasons.add('quick_scan 含未知编号 $ref');
        }
        continue;
      }
      if (map.containsKey('fresh_threads') &&
          (meta.isNewInWindow || featured.contains(meta.threadId))) {
        continue;
      }
      final oneLiner = cleanRefs(
        item['one_liner']?.toString().trim() ?? '',
        'quick_scan[$ref]',
      );
      if (oneLiner.isEmpty) continue;
      final tag = item['tag']?.toString().trim() ?? '讨论';
      final jf = resolveJumpFloor(meta, item['jump_floor'], oneLiner);
      featured.add(meta.threadId);
      quickScan.add(
        BriefQuickScanItem(
          ref: ref,
          threadId: meta.threadId,
          boardId: meta.boardId,
          title: meta.title,
          tag: tag,
          oneLiner: oneLiner,
          jumpFloor: jf,
          jumpPostId: meta.postIdByFloor[jf],
        ),
      );
      if (quickScan.length >= kBriefMaxQuickScan) break;
    }
  }

  // 4. serendipity ("破茧一隅")
  final serendipity = <BriefSerendipityItem>[];
  final seenSeren = <String>{};
  if (map['serendipity'] is List) {
    for (final item in map['serendipity'] as List) {
      if (item is! Map) continue;
      final ref = _normalizeTag(item['ref']?.toString() ?? '');
      final meta = threadsByRef[ref];
      if (meta == null || seenSeren.contains(ref)) {
        if (meta == null) {
          dropped++;
          reasons.add('serendipity 含未知编号 $ref');
        }
        continue;
      }
      final angle = cleanRefs(
        item['angle']?.toString().trim() ?? '',
        'serendipity[$ref]',
      );
      if (angle
          .replaceAll(_briefRefRegex, '')
          .replaceAll(_briefImageRegex, '')
          .trim()
          .isEmpty) {
        continue;
      }
      final related = relatedSources(
        item,
        meta,
        item['angle'].toString(),
        fresh: false,
      );
      if (related == null) {
        if (!preview) {
          dropped++;
          reasons.add('serendipity[$ref] 缺少有效的逐帖证据');
        }
        continue;
      }
      if (meta.previouslyCoveredToday ||
          (featured.contains(meta.threadId) &&
              (item.containsKey('threads') ||
                  map.containsKey('fresh_threads')))) {
        continue;
      }
      featured.add(meta.threadId);
      featured.addAll(related.map((p) => p.threadId));
      seenSeren.add(ref);
      final whyOutside = item['why_outside']?.toString().trim() ?? '';
      final jf = resolveJumpFloor(meta, item['jump_floor'], angle);
      serendipity.add(
        BriefSerendipityItem(
          related: related,
          ref: ref,
          threadId: meta.threadId,
          boardId: meta.boardId,
          title: meta.title,
          angle: angle,
          topic: item['topic']?.toString(),
          whyOutside: whyOutside,
          jumpFloor: jf,
          jumpPostId: meta.postIdByFloor[jf],
        ),
      );
      if (serendipity.length >= kBriefMaxSerendipity) break;
    }
  }

  if (!preview &&
      !isDelta &&
      followUpdates.isEmpty &&
      quietFollowRefs.isEmpty &&
      leadStories.isEmpty &&
      freshThreads.isEmpty &&
      quickScan.isEmpty &&
      serendipity.isEmpty) {
    return ValidatedBriefResult(
      ok: false,
      error: '总编简报未产出任何有效条目',
      droppedClaims: dropped,
      droppedReasons: reasons,
    );
  }
  if ((preview || isDelta) &&
      pulse.isEmpty &&
      followUpdates.isEmpty &&
      quietFollowRefs.isEmpty &&
      leadStories.isEmpty &&
      freshThreads.isEmpty &&
      quickScan.isEmpty &&
      serendipity.isEmpty) {
    return ValidatedBriefResult(
      ok: false,
      error: '增量追平简报未产出任何有效内容',
      droppedClaims: dropped,
      droppedReasons: reasons,
    );
  }

  final resolvedThreadRefs = <String, BriefThreadRef>{
    for (final e in catalog.entries) e.key: e.value.toThreadRef(),
  };

  return ValidatedBriefResult(
    ok: true,
    brief: CatchupBriefEdition(
      pulse: preview || pulse.isNotEmpty
          ? pulse
          : (isDelta ? '本时段以旧帖续聊为主，暂无新的实质反转。' : '本时段社区更新已整理完毕。'),
      isDelta: isDelta,
      followUpdates: followUpdates,
      quietFollowRefs: quietFollowRefs,
      leadStories: leadStories,
      freshThreads: freshThreads,
      quickScan: quickScan,
      serendipity: serendipity,
      threadRefs: resolvedThreadRefs,
      imageRefs: Map<String, AiCitationSource>.unmodifiable(resolvedImageRefs),
      droppedClaims: dropped,
      droppedReasons: reasons,
    ),
    droppedClaims: dropped,
    droppedReasons: reasons,
    lengthWarnings: warnings,
  );
}

// ============================================================================
// Dreaming Memory Consolidation Validator
// ============================================================================

final class ValidatedDreamMemoryResult {
  const ValidatedDreamMemoryResult({
    required this.ok,
    this.profile,
    this.error,
  });

  final bool ok;
  final ReaderMemoryProfile? profile;
  final String? error;
}

/// Identifiers are request-local. Only the client supplies the date, thread
/// and gesture used to substantiate a model suggestion.
typedef DreamEvidence = ({String tid, String day, String detail, bool bounce});

ValidatedDreamMemoryResult validateDreamMemoryOutput({
  required String rawText,
  required int nowMs,
  required Map<String, DreamEvidence> sources,
  Set<String>? freshRefs,
  String? dateKey,
  List<String> preservedPinnedInterests = const <String>[],
}) {
  final parsed = parseStrictJsonObject(rawText);
  final map = parsed.map;
  if (map == null ||
      ![
        'stable_interests',
        'active_quests',
        'exploration_edges',
        'mute_signals',
      ].any((k) => map[k] is List)) {
    return ValidatedDreamMemoryResult(
      ok: false,
      error: DiagnosticText.redact(parsed.error ?? '记忆整理未返回有效列表，已保留原档案'),
    );
  }

  String text(Object? value) =>
      value is String ? value.replaceAll(RegExp(r'\s+'), ' ').trim() : '';
  final seen = <String>{};
  Iterable<({String label, List<String> proof, Map<String, dynamic> row})> rows(
    String field,
    String key,
  ) sync* {
    final raw = map[field];
    if (raw is! List) return;
    final negative = field == 'mute_signals';
    final repeated = negative || field == 'stable_interests';
    for (final row in raw.whereType<Map<String, dynamic>>()) {
      // Status is calculated locally, never part of the memory identity.
      final label = text(
        row[key],
      ).replaceFirst(RegExp(r'^(?:新增|更新)\s*[:：]\s*'), '');
      final refs = row['evidence'];
      if (label.isEmpty ||
          label.runes.length > 40 ||
          refs is! List ||
          refs.isEmpty ||
          refs.length > 6) {
        continue;
      }
      // Expired or rolled-back preferences must not reappear on the same
      // old evidence simply because a different topic triggered a new run.
      if (freshRefs != null && !refs.any(freshRefs.contains)) continue;
      final entries = <DreamEvidence>[];
      for (final id in refs.toSet()) {
        final entry = sources[id];
        if (entry == null || entry.bounce != negative || entry.tid.isEmpty) {
          entries.clear();
          break;
        }
        entries.add(entry);
      }
      if (entries.isEmpty) continue;
      if (repeated) {
        final dated = entries.where((e) => e.day.isNotEmpty);
        if (dated.map((e) => e.day).toSet().length < 2 ||
            dated.map((e) => e.tid).toSet().length < 2) {
          continue;
        }
      }
      if (!seen.add(label.toLowerCase().replaceAll(RegExp(r'\s+'), ''))) {
        continue;
      }
      final proof =
          entries.map((e) => '${e.day} ${e.detail}'.trim()).toSet().toList()
            ..sort();
      yield (label: label, proof: proof, row: row);
    }
  }

  final expiry =
      nowMs + const Duration(days: kDefaultQuestTtlDays).inMilliseconds;
  final stable = <MemoryStableInterest>[];
  for (final r in rows('stable_interests', 'topic').take(6)) {
    stable.add(
      MemoryStableInterest(
        id: 'si_${nowMs}_${stable.length}',
        topic: r.label,
        why: text(r.row['why']),
        confidence: r.row['confidence'] == 'high' ? 'high' : 'medium',
        evidence: r.proof,
        updatedAtMs: nowMs,
      ),
    );
  }
  final quests = <MemoryActiveQuest>[];
  for (final r in rows('active_quests', 'quest').take(5)) {
    quests.add(
      MemoryActiveQuest(
        id: 'aq_${nowMs}_${quests.length}',
        quest: r.label,
        evidence: r.proof,
        createdAtMs: nowMs,
        expiresAtMs: expiry,
      ),
    );
  }
  final edges = <MemoryExplorationEdge>[];
  for (final r in rows('exploration_edges', 'direction').take(4)) {
    edges.add(
      MemoryExplorationEdge(
        id: 'ex_${nowMs}_${edges.length}',
        direction: r.label,
        bridge: text(r.row['bridge']),
        evidence: r.proof,
      ),
    );
  }
  final mutes = <MemoryMuteSignal>[];
  for (final r in rows('mute_signals', 'pattern').take(5)) {
    mutes.add(
      MemoryMuteSignal(
        id: 'mt_${nowMs}_${mutes.length}',
        pattern: r.label,
        reason: r.proof.join(' · '),
        expiresAtMs: expiry,
      ),
    );
  }

  // A valid empty change set is allowed. Never project unvalidated free-form
  // summaries, which can restate rejected inferences.
  return ValidatedDreamMemoryResult(
    ok: true,
    profile: ReaderMemoryProfile(
      pinnedInterests: List.unmodifiable(preservedPinnedInterests),
      stableInterests: stable,
      activeQuests: quests,
      explorationEdges: edges,
      muteSignals: mutes,
      lastDreamedAtMs: nowMs,
      lastDreamedDateKey: dateKey,
    ),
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

final RegExp _recapRefRegex = RegExp(r'\[([RM]\d+)(?:#(\d+)楼?)?\]');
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
        return '[$ref]';
      }
      return '[$ref#$floor]';
    }
    return '[$ref]';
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
