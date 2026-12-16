import 'dart:convert';
import 'dart:math' as math;

import 'package:ai_core/ai_core.dart';
import 'package:drift/drift.dart';
import 'package:forum_core/forum_core.dart' show BoardScope;

import 'database.dart';

class DriftSummaryStore implements SummaryStore {
  DriftSummaryStore(this._db);

  final DejavuDatabase _db;

  @override
  Future<StoredSummary?> load(
    String siteId,
    String threadId, {
    SummaryMode? mode,
  }) async {
    final query = _db.select(_db.aiSummaryTable)
      ..where((t) {
        final base = t.siteId.equals(siteId) & t.threadId.equals(threadId);
        return mode == null ? base : base & t.mode.equals(mode.name);
      })
      ..orderBy([(t) => OrderingTerm.desc(t.createdAtMs)])
      ..limit(1);
    final row = await query.getSingleOrNull();
    return row == null ? null : _toDomain(row);
  }

  @override
  Future<List<StoredSummary>> loadAll(String siteId, String threadId) async {
    final query = _db.select(_db.aiSummaryTable)
      ..where((t) => t.siteId.equals(siteId) & t.threadId.equals(threadId))
      ..orderBy([(t) => OrderingTerm.desc(t.createdAtMs)]);
    final rows = await query.get();
    return rows.map(_toDomain).toList(growable: false);
  }

  @override
  Stream<StoredSummary?> watch(
    String siteId,
    String threadId, {
    SummaryMode? mode,
  }) {
    final query = _db.select(_db.aiSummaryTable)
      ..where((t) {
        final base = t.siteId.equals(siteId) & t.threadId.equals(threadId);
        return mode == null ? base : base & t.mode.equals(mode.name);
      })
      ..orderBy([(t) => OrderingTerm.desc(t.createdAtMs)])
      ..limit(1);
    return query.watchSingleOrNull().map(
      (row) => row == null ? null : _toDomain(row),
    );
  }

  @override
  Future<void> save(StoredSummary summary) => _db.transaction(() async {
    final encodedMap = jsonEncode(<String, String>{
      for (final entry in summary.postIdsBySequence.entries)
        '${entry.key}': entry.value,
    });
    await _db
        .into(_db.aiSummaryTable)
        .insertOnConflictUpdate(
          AiSummaryTableCompanion.insert(
            siteId: summary.siteId,
            threadId: summary.threadId,
            coveredUntilSortKey: summary.coveredUntilSortKey,
            coveredPostCount: summary.coveredPostCount,
            summaryMd: summary.summaryMd,
            postIdsBySequenceJson: encodedMap,
            citationsJson: Value<String>(
              jsonEncode(summary.citations.map((c) => c.toJson()).toList()),
            ),
            suggestedFollowupsJson: Value<String>(
              jsonEncode(summary.suggestedFollowups),
            ),
            auditSummary: Value<String>(summary.auditSummary),
            stepsJson: Value<String>(
              jsonEncode(summary.steps.map((s) => s.toJson()).toList()),
            ),
            elapsedMs: Value<int>(summary.elapsedMs),
            mode: Value<String>(summary.mode.name),
            model: summary.model,
            promptHash: Value(summary.promptHash),
            promptVersion: summary.promptVersion,
            createdAtMs: summary.createdAt.toUtc().millisecondsSinceEpoch,
          ),
        );
    await DriftThreadGistStore(_db)._fromSummary(summary);
  });

  @override
  Future<void> delete(
    String siteId,
    String threadId, {
    SummaryMode? mode,
  }) async {
    await (_db.delete(_db.aiSummaryTable)..where((t) {
          final base = t.siteId.equals(siteId) & t.threadId.equals(threadId);
          return mode == null ? base : base & t.mode.equals(mode.name);
        }))
        .go();
  }

  StoredSummary _toDomain(AiSummaryRow row) {
    final seqMap = <int, String>{};
    try {
      final decoded = jsonDecode(row.postIdsBySequenceJson);
      if (decoded is Map<String, Object?>) {
        for (final entry in decoded.entries) {
          final k = int.tryParse(entry.key);
          final v = entry.value;
          if (k != null && v is String && v.isNotEmpty) {
            seqMap[k] = v;
          }
        }
      }
    } catch (_) {
      // Malformed sequence map degrades gracefully to empty map while keeping markdown readable.
    }

    return StoredSummary(
      siteId: row.siteId,
      threadId: row.threadId,
      coveredUntilSortKey: row.coveredUntilSortKey,
      coveredPostCount: row.coveredPostCount,
      summaryMd: row.summaryMd,
      postIdsBySequence: seqMap,
      citations: _decodeCitations(row.citationsJson),
      suggestedFollowups: _decodeStringList(row.suggestedFollowupsJson),
      auditSummary: row.auditSummary,
      steps: _decodeStepEntries(row.stepsJson),
      elapsedMs: row.elapsedMs,
      mode: SummaryMode(row.mode),
      model: row.model,
      promptHash: row.promptHash,
      promptVersion: row.promptVersion,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        row.createdAtMs,
        isUtc: true,
      ),
    );
  }
}

class DriftHotRadarStore implements HotRadarStore {
  DriftHotRadarStore(this._db);

  final DejavuDatabase _db;

  @override
  Future<StoredHotRadar?> loadLatest(String siteId, String boardScope) async {
    final row =
        await (_db.select(_db.aiHotRadarTable)
              ..where(
                (t) =>
                    t.siteId.equals(siteId) & t.boardScope.equals(boardScope),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.generatedAtMs)])
              ..limit(1))
            .getSingleOrNull();
    return row == null ? null : _toDomain(row);
  }

  @override
  Stream<StoredHotRadar?> watchLatest(String siteId, String boardScope) {
    final query = _db.select(_db.aiHotRadarTable)
      ..where((t) => t.siteId.equals(siteId) & t.boardScope.equals(boardScope))
      ..orderBy([(t) => OrderingTerm.desc(t.generatedAtMs)])
      ..limit(1);
    return query.watchSingleOrNull().map(
      (row) => row == null ? null : _toDomain(row),
    );
  }

  @override
  Future<void> save(StoredHotRadar radar) async {
    final itemsJson = jsonEncode(<Map<String, Object?>>[
      for (final item in radar.items)
        <String, Object?>{
          'tid': item.threadId,
          'bid': item.boardId,
          'title': item.title,
          'author': item.authorName,
          'replies': item.replyCount,
          'views': item.viewCount,
          'score': item.score,
          'rph': item.repliesPerHour,
          if (item.cluster != null) 'cluster': item.cluster,
          if (item.editorialPitch != null) 'pitch': item.editorialPitch,
          if (item.tradePriceText != null) 'price': item.tradePriceText,
        },
    ]);
    await _db
        .into(_db.aiHotRadarTable)
        .insert(
          AiHotRadarTableCompanion.insert(
            siteId: radar.siteId,
            boardScope: radar.boardScope,
            generatedAtMs: radar.generatedAt.toUtc().millisecondsSinceEpoch,
            itemsJson: itemsJson,
            model: Value<String?>(radar.model),
          ),
        );
  }

  StoredHotRadar _toDomain(AiHotRadarRow row) {
    final items = <HotRadarItem>[];
    try {
      final decoded = jsonDecode(row.itemsJson);
      if (decoded is List<Object?>) {
        for (final raw in decoded) {
          if (raw is! Map<String, Object?>) continue;
          items.add(
            HotRadarItem(
              threadId: raw['tid']?.toString() ?? '',
              boardId: raw['bid']?.toString() ?? '',
              title: raw['title']?.toString() ?? '',
              authorName: raw['author']?.toString() ?? '',
              replyCount: (raw['replies'] as num?)?.toInt() ?? 0,
              viewCount: (raw['views'] as num?)?.toInt() ?? 0,
              score: (raw['score'] as num?)?.toDouble() ?? 0,
              repliesPerHour: (raw['rph'] as num?)?.toDouble() ?? 0,
              cluster: raw['cluster'] as String?,
              editorialPitch: raw['pitch'] as String?,
              tradePriceText: raw['price'] as String?,
            ),
          );
        }
      }
    } catch (_) {
      // Corrupted JSON falls back cleanly to empty items.
    }
    return StoredHotRadar(
      siteId: row.siteId,
      boardScope: row.boardScope,
      generatedAt: DateTime.fromMillisecondsSinceEpoch(
        row.generatedAtMs,
        isUtc: true,
      ),
      items: items,
      model: row.model,
    );
  }
}

class DriftDailyDigestStore implements DailyDigestStore {
  DriftDailyDigestStore(this._db);

  final DejavuDatabase _db;

  @override
  Future<StoredDailyDigest?> load(
    String siteId,
    String dateKey,
    String boardScope,
  ) async {
    final row =
        await (_db.select(_db.aiDailyDigestTable)..where(
              (t) =>
                  t.siteId.equals(siteId) &
                  t.dateKey.equals(dateKey) &
                  t.boardScope.equals(boardScope),
            ))
            .getSingleOrNull();
    return row == null ? null : _toDomain(row);
  }

  @override
  Future<List<String>> listDateKeys(
    String siteId,
    String boardScope, {
    int limit = 14,
  }) async {
    final rows =
        await (_db.select(_db.aiDailyDigestTable)
              ..where(
                (t) =>
                    t.siteId.equals(siteId) & t.boardScope.equals(boardScope),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.dateKey)])
              ..limit(limit))
            .get();
    return rows.map((r) => r.dateKey).toList();
  }

  @override
  Stream<List<StoredDailyDigest>> watchRecent(
    String siteId,
    String boardScope, {
    int limit = 14,
  }) {
    final query = _db.select(_db.aiDailyDigestTable)
      ..where((t) => t.siteId.equals(siteId) & t.boardScope.equals(boardScope))
      ..orderBy([(t) => OrderingTerm.desc(t.dateKey)])
      ..limit(limit);
    return query.watch().map((rows) => rows.map(_toDomain).toList());
  }

  @override
  Future<void> save(StoredDailyDigest digest) async {
    final highlightsJson = jsonEncode(<Map<String, Object?>>[
      for (final h in digest.highlights)
        <String, Object?>{
          'idx': h.index,
          'tid': h.threadId,
          'bid': h.boardId,
          'title': h.title,
          'headline': h.headline,
          'takeaway': h.takeaway,
          'replies': h.replyCount,
          if (h.priceText != null) 'price': h.priceText,
        },
    ]);
    await _db
        .into(_db.aiDailyDigestTable)
        .insertOnConflictUpdate(
          AiDailyDigestTableCompanion.insert(
            siteId: digest.siteId,
            dateKey: digest.dateKey,
            boardScope: digest.boardScope,
            digestMd: digest.digestMd,
            highlightsJson: highlightsJson,
            coveredThreadCount: digest.coveredThreadCount,
            model: digest.model,
            createdAtMs: digest.createdAt.toUtc().millisecondsSinceEpoch,
          ),
        );
  }

  StoredDailyDigest _toDomain(AiDailyDigestRow row) {
    final highlights = <DigestHighlight>[];
    try {
      final decoded = jsonDecode(row.highlightsJson);
      if (decoded is List<Object?>) {
        for (final raw in decoded) {
          if (raw is! Map<String, Object?>) continue;
          highlights.add(
            DigestHighlight(
              index: (raw['idx'] as num?)?.toInt() ?? 0,
              threadId: raw['tid']?.toString() ?? '',
              boardId: raw['bid']?.toString() ?? '',
              title: raw['title']?.toString() ?? '',
              headline: raw['headline']?.toString() ?? '',
              takeaway: raw['takeaway']?.toString() ?? '',
              replyCount: (raw['replies'] as num?)?.toInt() ?? 0,
              priceText: raw['price'] as String?,
            ),
          );
        }
      }
    } catch (_) {
      // Keep markdown readable even if highlights JSON is malformed.
    }
    return StoredDailyDigest(
      siteId: row.siteId,
      dateKey: row.dateKey,
      boardScope: row.boardScope,
      digestMd: row.digestMd,
      highlights: highlights,
      coveredThreadCount: row.coveredThreadCount,
      model: row.model,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        row.createdAtMs,
        isUtc: true,
      ),
    );
  }
}

class DriftUsageLedger implements UsageLedger {
  DriftUsageLedger(this._db);

  final DejavuDatabase _db;

  @override
  Future<void> record(UsageRecord entry) async {
    await _db
        .into(_db.llmUsageLogTable)
        .insert(
          LlmUsageLogTableCompanion.insert(
            tsMs: entry.timestamp.toUtc().millisecondsSinceEpoch,
            siteId: Value<String?>(entry.siteId),
            provider: entry.provider,
            model: entry.model,
            feature: entry.feature.name,
            estimatedPromptTokens: entry.estimatedPromptTokens,
            promptTokens: entry.promptTokens,
            completionTokens: entry.completionTokens,
            cachedTokens: Value<int?>(entry.cachedTokens),
            estimatedCost: Value<double?>(entry.estimatedCost),
          ),
        );
  }

  @override
  Future<UsageTotals> sumRange(
    DateTime fromInclusive,
    DateTime toExclusive,
  ) async {
    final fromMs = fromInclusive.toUtc().millisecondsSinceEpoch;
    final toMs = toExclusive.toUtc().millisecondsSinceEpoch;
    final row = await _db
        .customSelect(
          '''
          SELECT COALESCE(SUM(prompt_tokens), 0) AS p,
                 COALESCE(SUM(completion_tokens), 0) AS c,
                 COALESCE(SUM(COALESCE(cached_tokens, 0)), 0) AS cached,
                 COUNT(*) AS cnt
          FROM llm_usage_log
          WHERE ts_ms >= ? AND ts_ms < ?
          ''',
          variables: <Variable<Object>>[
            Variable.withInt(fromMs),
            Variable.withInt(toMs),
          ],
        )
        .getSingle();
    return UsageTotals(
      promptTokens: row.read<int>('p'),
      completionTokens: row.read<int>('c'),
      cachedTokens: row.read<int>('cached'),
      requestCount: row.read<int>('cnt'),
    );
  }

  @override
  Future<Map<AiFeature, UsageTotals>> sumByFeature(
    DateTime fromInclusive,
    DateTime toExclusive,
  ) async {
    final fromMs = fromInclusive.toUtc().millisecondsSinceEpoch;
    final toMs = toExclusive.toUtc().millisecondsSinceEpoch;
    final rows = await _db
        .customSelect(
          '''
          SELECT feature,
                 COALESCE(SUM(prompt_tokens), 0) AS p,
                 COALESCE(SUM(completion_tokens), 0) AS c,
                 COALESCE(SUM(COALESCE(cached_tokens, 0)), 0) AS cached,
                 COUNT(*) AS cnt
          FROM llm_usage_log
          WHERE ts_ms >= ? AND ts_ms < ?
          GROUP BY feature
          ''',
          variables: <Variable<Object>>[
            Variable.withInt(fromMs),
            Variable.withInt(toMs),
          ],
        )
        .get();
    final result = <AiFeature, UsageTotals>{};
    for (final row in rows) {
      final rawFeature = row.read<String>('feature');
      final feature = AiFeature.values.firstWhere(
        (f) => f.name == rawFeature,
        orElse: () => AiFeature.threadSummary,
      );
      result[feature] = UsageTotals(
        promptTokens: row.read<int>('p'),
        completionTokens: row.read<int>('c'),
        cachedTokens: row.read<int>('cached'),
        requestCount: row.read<int>('cnt'),
      );
    }
    return result;
  }

  @override
  Future<double> calibrationFactor(String provider, String model) async {
    final row = await _db
        .customSelect(
          '''
          SELECT AVG(CAST(prompt_tokens AS REAL) / CAST(estimated_prompt_tokens AS REAL)) AS factor
          FROM llm_usage_log
          WHERE provider = ? AND model = ?
            AND prompt_tokens > 0 AND estimated_prompt_tokens > 0
          ''',
          variables: <Variable<Object>>[
            Variable.withString(provider),
            Variable.withString(model),
          ],
        )
        .getSingle();
    final factor = row.readNullable<double>('factor');
    if (factor == null || !factor.isFinite || factor <= 0) return 1.0;
    return factor.clamp(0.4, 2.5);
  }

  @override
  Future<List<UsageRecord>> exportRecords({
    DateTime? fromInclusive,
    DateTime? toExclusive,
  }) async {
    final query = _db.select(_db.llmUsageLogTable)
      ..where((t) {
        Expression<bool> expr = const Constant<bool>(true);
        if (fromInclusive != null) {
          expr =
              expr &
              t.tsMs.isBiggerOrEqualValue(
                fromInclusive.toUtc().millisecondsSinceEpoch,
              );
        }
        if (toExclusive != null) {
          expr =
              expr &
              t.tsMs.isSmallerThanValue(
                toExclusive.toUtc().millisecondsSinceEpoch,
              );
        }
        return expr;
      })
      ..orderBy([
        (t) => OrderingTerm.asc(t.tsMs),
        (t) => OrderingTerm.asc(t.id),
      ]);
    final rows = await query.get();
    return rows
        .map(
          (row) => UsageRecord(
            timestamp: DateTime.fromMillisecondsSinceEpoch(
              row.tsMs,
              isUtc: true,
            ),
            siteId: row.siteId,
            provider: row.provider,
            model: row.model,
            feature: AiFeature.values.firstWhere(
              (f) => f.name == row.feature,
              orElse: () => AiFeature.threadSummary,
            ),
            estimatedPromptTokens: row.estimatedPromptTokens,
            promptTokens: row.promptTokens,
            completionTokens: row.completionTokens,
            cachedTokens: row.cachedTokens,
            estimatedCost: row.estimatedCost,
          ),
        )
        .toList();
  }
}

/// Encodes [UsageRecord] rows into standard RFC 4180 CSV (never includes post bodies or API keys).
String encodeUsageCsv(List<UsageRecord> records, {AiBudgetConfig? budget}) {
  final buffer = StringBuffer()
    ..writeln(
      'timestamp_utc,site_id,provider,model,feature,'
      'estimated_prompt_tokens,prompt_tokens,completion_tokens,'
      'cached_tokens,estimated_cost${budget == null ? '' : ',currency'}',
    );
  for (final r in records) {
    final charge = budget?.charge(r);
    final cells = <String>[
      r.timestamp.toUtc().toIso8601String(),
      r.siteId ?? '',
      r.provider,
      r.model,
      r.feature.name,
      '${r.estimatedPromptTokens}',
      '${r.promptTokens}',
      '${r.completionTokens}',
      r.cachedTokens == null ? '' : '${r.cachedTokens}',
      (budget == null ? r.estimatedCost : charge?.amount)?.toStringAsFixed(6) ??
          '',
      if (budget != null) charge?.currency.code ?? '',
    ];
    buffer.writeln(cells.map(_escapeCsvCell).join(','));
  }
  return buffer.toString();
}

String _escapeCsvCell(String value) {
  if (value.contains(',') ||
      value.contains('"') ||
      value.contains('\n') ||
      value.contains('\r')) {
    return '"${value.replaceAll('"', '""')}"';
  }
  return value;
}

class DriftPromptOverrideStore implements PromptOverrideStore {
  DriftPromptOverrideStore(this.db);
  final DejavuDatabase db;
  PromptOverride _decode(AiPromptOverrideRow row) => PromptOverride(
    AiPromptKey(row.promptKey),
    row.customInstruction,
    fullOverride: row.fullOverride,
    fullSystemPrompt: row.fullSystemPrompt,
  );
  @override
  Future<PromptOverride?> load(AiPromptKey key) async {
    final row = await (db.select(
      db.aiPromptOverrideTable,
    )..where((t) => t.promptKey.equals(key.name))).getSingleOrNull();
    return row == null ? null : _decode(row);
  }

  @override
  Future<List<PromptOverride>> list() async =>
      (await db.select(db.aiPromptOverrideTable).get()).map(_decode).toList();
  @override
  Future<void> save(PromptOverride value) async {
    await db
        .into(db.aiPromptOverrideTable)
        .insertOnConflictUpdate(
          AiPromptOverrideTableCompanion.insert(
            promptKey: value.key.name,
            customInstruction: value.customInstruction,
            fullOverride: Value(value.fullOverride),
            fullSystemPrompt: Value(value.fullSystemPrompt),
            updatedAtMs: DateTime.now().millisecondsSinceEpoch,
          ),
        );
  }

  @override
  Future<void> reset(AiPromptKey key) async {
    await (db.delete(
      db.aiPromptOverrideTable,
    )..where((t) => t.promptKey.equals(key.name))).go();
  }
}

class DriftThreadQaStore implements ThreadQaStore {
  DriftThreadQaStore(this.db);
  final DejavuDatabase db;
  @override
  Future<StoredThreadQaSession?> load(String siteId, String threadId) async {
    final r =
        await (db.select(db.aiThreadQaSessionTable)..where(
              (t) => t.siteId.equals(siteId) & t.threadId.equals(threadId),
            ))
            .getSingleOrNull();
    if (r == null) return null;
    return StoredThreadQaSession(
      siteId: siteId,
      threadId: threadId,
      turns: _objects(r.turnsJson).map(ThreadQaTurn.fromJson).toList(),
      postIdsBySequence:
          (jsonDecode(r.postIdsBySequenceJson) as Map<String, dynamic>).map(
            (k, v) => MapEntry(int.parse(k), v as String),
          ),
      suggestedFollowups: normalizeFollowups(
        (jsonDecode(r.suggestedFollowupsJson) as List).cast<String>(),
      ),
      coveredUntilSortKey: r.coveredUntilSortKey,
      model: r.model,
      promptHash: r.promptHash,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        r.updatedAtMs,
        isUtc: true,
      ),
    );
  }

  @override
  Future<void> save(
    StoredThreadQaSession s, {
    required DateTime? previousUpdate,
  }) => db.transaction(() async {
    final previous = await load(s.siteId, s.threadId);
    if (previous?.updatedAt.millisecondsSinceEpoch !=
        previousUpdate?.millisecondsSinceEpoch) {
      throw StateError('会话已更新，请重新打开后重试');
    }
    final ms = s.updatedAt.millisecondsSinceEpoch;
    final previousMs = previous?.updatedAt.millisecondsSinceEpoch ?? -1;
    await db
        .into(db.aiThreadQaSessionTable)
        .insertOnConflictUpdate(
          AiThreadQaSessionTableCompanion.insert(
            siteId: s.siteId,
            threadId: s.threadId,
            turnsJson: jsonEncode(s.turns),
            postIdsBySequenceJson: jsonEncode(
              s.postIdsBySequence.map((k, v) => MapEntry(k.toString(), v)),
            ),
            suggestedFollowupsJson: jsonEncode(s.suggestedFollowups),
            coveredUntilSortKey: s.coveredUntilSortKey,
            model: s.model,
            promptHash: s.promptHash,
            updatedAtMs: ms > previousMs ? ms : previousMs + 1,
          ),
        );
  });
  @override
  Future<void> clear(String siteId, String threadId) async {
    await (db.delete(db.aiThreadQaSessionTable)
          ..where((t) => t.siteId.equals(siteId) & t.threadId.equals(threadId)))
        .go();
  }
}

List<Map<String, dynamic>> _objects(String json) =>
    (jsonDecode(json) as List).cast<Map<String, dynamic>>();
List<EditionSource> _sources(String json) =>
    _objects(json).map(EditionSource.fromJson).toList();
List<AiCitationSource> _decodeCitations(Object? raw) {
  try {
    final decoded = raw is String ? jsonDecode(raw) : raw;
    if (decoded is! List) return const <AiCitationSource>[];
    return <AiCitationSource>[
      for (final item in decoded)
        if (item is Map<String, dynamic>) AiCitationSource.fromJson(item),
    ];
  } catch (_) {
    return const <AiCitationSource>[];
  }
}

List<String> _decodeStringList(Object? raw) {
  try {
    final decoded = raw is String ? jsonDecode(raw) : raw;
    if (decoded is! List) return const <String>[];
    return normalizeFollowups(decoded.whereType<String>());
  } catch (_) {
    return const <String>[];
  }
}

List<AiStepEntry> _decodeStepEntries(Object? raw) {
  try {
    final decoded = raw is String ? jsonDecode(raw) : raw;
    if (decoded is! List) return const <AiStepEntry>[];
    return <AiStepEntry>[
      for (final item in decoded)
        if (item is Map) AiStepEntry.fromJson(item.cast<String, dynamic>()),
    ];
  } catch (_) {
    return const <AiStepEntry>[];
  }
}

class DriftWatchlistStore implements WatchlistStore {
  DriftWatchlistStore(this.db, {this.siteId = '4d4y'});
  final String siteId;
  final DejavuDatabase db;
  @override
  Stream<List<WatchlistTopic>> watch() =>
      (db.select(db.aiWatchlistTopicTable)
            ..where((t) => t.siteId.equals(siteId))
            ..orderBy([
              (t) => OrderingTerm.asc(t.sortOrder),
              (t) => OrderingTerm.asc(t.createdAtMs),
            ]))
          .watch()
          .map(
            (rows) => [
              for (final r in rows)
                WatchlistTopic(
                  id: r.id,
                  title: r.title,
                  keywords: (jsonDecode(r.keywordsJson) as List).cast<String>(),
                  scope: BoardScope.decode(r.boardScope),
                  enabled: r.enabled,
                  sortOrder: r.sortOrder,
                  createdAt: DateTime.fromMillisecondsSinceEpoch(r.createdAtMs),
                ),
            ],
          );
  @override
  Future<void> save(WatchlistTopic t) async {
    await db
        .into(db.aiWatchlistTopicTable)
        .insertOnConflictUpdate(
          AiWatchlistTopicTableCompanion.insert(
            siteId: siteId,
            id: t.id,
            title: t.title,
            keywordsJson: jsonEncode(t.keywords),
            boardScope: t.scope.encode(),
            enabled: Value(t.enabled),
            sortOrder: t.sortOrder,
            createdAtMs: t.createdAt.millisecondsSinceEpoch,
          ),
        );
  }

  @override
  Future<void> remove(String id) async {
    await (db.delete(
      db.aiWatchlistTopicTable,
    )..where((t) => t.siteId.equals(siteId) & t.id.equals(id))).go();
  }
}

class DriftDailyRecapStore implements DailyRecapStore {
  DriftDailyRecapStore(this.db);
  final DejavuDatabase db;
  @override
  Future<IntelligenceEdition?> load(String siteId, String dateKey) async {
    final r =
        await (db.select(db.aiDailyRecapTable)..where(
              (t) => t.siteId.equals(siteId) & t.dateKey.equals(dateKey),
            ))
            .getSingleOrNull();
    if (r == null) return null;

    return IntelligenceEdition(
      siteId: siteId,
      dateKey: dateKey,
      markdown: r.recapMd,
      model: r.model,
      promptHash: r.promptHash,
      createdAt: DateTime.fromMillisecondsSinceEpoch(r.createdAtMs),
      read: _sources(r.readHighlightsJson),
      sources: _sources(r.missedHighlightsJson),
      alerts: _sources(r.followupAlertsJson),
      stats: (jsonDecode(r.statsJson) as Map).cast<String, int>(),
      webCitations: _decodeCitations(r.webCitationsJson),
      auditSummary: r.auditSummary,
      steps: _decodeStepEntries(r.stepsJson),
      elapsedMs: r.elapsedMs,
    );
  }

  @override
  Future<void> save(IntelligenceEdition e) async {
    await db
        .into(db.aiDailyRecapTable)
        .insertOnConflictUpdate(
          AiDailyRecapTableCompanion.insert(
            siteId: e.siteId,
            dateKey: e.dateKey,
            recapMd: e.markdown,
            model: e.model,
            promptHash: e.promptHash,
            createdAtMs: e.createdAt.millisecondsSinceEpoch,
            readHighlightsJson: jsonEncode(e.read),
            missedHighlightsJson: jsonEncode(e.sources),
            followupAlertsJson: jsonEncode(e.alerts),
            statsJson: jsonEncode(e.stats),
            webCitationsJson: Value<String>(
              jsonEncode(e.webCitations.map((c) => c.toJson()).toList()),
            ),
            auditSummary: Value<String>(e.auditSummary),
            stepsJson: Value<String>(
              jsonEncode(e.steps.map((s) => s.toJson()).toList()),
            ),
            elapsedMs: Value<int>(e.elapsedMs),
          ),
        );
  }
}

class DriftTopicBroadsheetStore implements TopicBroadsheetStore {
  DriftTopicBroadsheetStore(this.db);
  final DejavuDatabase db;
  @override
  Future<IntelligenceEdition?> load(String siteId, String dateKey) async {
    final r =
        await (db.select(db.aiTopicBroadsheetTable)..where(
              (t) => t.siteId.equals(siteId) & t.dateKey.equals(dateKey),
            ))
            .getSingleOrNull();
    if (r == null) return null;
    final sections = jsonDecode(r.topicsJson) as Map<String, dynamic>;
    return IntelligenceEdition(
      siteId: siteId,
      dateKey: dateKey,
      markdown: r.broadsheetMd,
      model: r.model,
      promptHash: r.promptHash,
      createdAt: DateTime.fromMillisecondsSinceEpoch(r.createdAtMs),
      cards: (sections['cards'] as List)
          .cast<Map<String, dynamic>>()
          .map(TopicClusterCard.fromJson)
          .toList(),
      sources: (sections['sources'] as List)
          .cast<Map<String, dynamic>>()
          .map(EditionSource.fromJson)
          .toList(),
      webCitations: _decodeCitations(sections['webCitations']),
      auditSummary: sections['auditSummary'] as String? ?? '',
      steps: _decodeStepEntries(sections['steps']),
      elapsedMs: (sections['elapsedMs'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Future<void> save(IntelligenceEdition e) async {
    await db
        .into(db.aiTopicBroadsheetTable)
        .insertOnConflictUpdate(
          AiTopicBroadsheetTableCompanion.insert(
            siteId: e.siteId,
            dateKey: e.dateKey,
            broadsheetMd: e.markdown,
            model: e.model,
            promptHash: e.promptHash,
            createdAtMs: e.createdAt.millisecondsSinceEpoch,
            topicsJson: jsonEncode(<String, Object?>{
              'cards': e.cards,
              'sources': e.sources,
              if (e.webCitations.isNotEmpty)
                'webCitations': e.webCitations.map((c) => c.toJson()).toList(),
              if (e.auditSummary.isNotEmpty) 'auditSummary': e.auditSummary,
              if (e.steps.isNotEmpty)
                'steps': e.steps.map((s) => s.toJson()).toList(),
              if (e.elapsedMs > 0) 'elapsedMs': e.elapsedMs,
            }),
            coveredThreadCount: e.sources.length,
          ),
        );
  }
}

class DriftWatchlistBriefingStore implements WatchlistBriefingStore {
  DriftWatchlistBriefingStore(this.db);
  final DejavuDatabase db;
  @override
  Future<IntelligenceEdition?> load(String siteId, String dateKey) async {
    final r = await (db.select(
      db.aiWatchlistBriefingTable,
    )..where((t) => t.siteId.equals(siteId))).getSingleOrNull();
    if (r == null) return null;
    final sections = jsonDecode(r.hitsJson) as Map<String, dynamic>;
    return IntelligenceEdition(
      siteId: siteId,
      dateKey: sections['date'] as String,
      markdown: r.briefingMd,
      model: r.model,
      promptHash: r.promptHash,
      createdAt: DateTime.fromMillisecondsSinceEpoch(r.createdAtMs),
      sources: (sections['sources'] as List)
          .cast<Map<String, dynamic>>()
          .map(EditionSource.fromJson)
          .toList(),
      webCitations: _decodeCitations(sections['webCitations']),
      auditSummary: sections['auditSummary'] as String? ?? '',
      steps: _decodeStepEntries(sections['steps']),
      elapsedMs: (sections['elapsedMs'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Future<void> save(IntelligenceEdition e) async {
    await db
        .into(db.aiWatchlistBriefingTable)
        .insertOnConflictUpdate(
          AiWatchlistBriefingTableCompanion.insert(
            siteId: e.siteId,
            briefingMd: e.markdown,
            model: e.model,
            promptHash: e.promptHash,
            createdAtMs: e.createdAt.millisecondsSinceEpoch,
            hitsJson: jsonEncode(<String, Object?>{
              'date': e.dateKey,
              'sources': e.sources,
              if (e.webCitations.isNotEmpty)
                'webCitations': e.webCitations.map((c) => c.toJson()).toList(),
              if (e.auditSummary.isNotEmpty) 'auditSummary': e.auditSummary,
              if (e.steps.isNotEmpty)
                'steps': e.steps.map((s) => s.toJson()).toList(),
              if (e.elapsedMs > 0) 'elapsedMs': e.elapsedMs,
            }),
          ),
        );
  }
}

class DriftLivingArtifactStore
    implements LivingArtifactStore, MemoryTransaction {
  @override
  Future<T> inMemoryTransaction<T>(Future<T> Function() action) =>
      _db.transaction(action);
  DriftLivingArtifactStore(this._db);

  final DejavuDatabase _db;

  @override
  Future<LivingArtifact?> load(String siteId, String id) async {
    final row =
        await (_db.select(_db.aiLivingArtifactTable)
              ..where((t) => t.siteId.equals(siteId) & t.id.equals(id)))
            .getSingleOrNull();
    return row == null ? null : _toDomain(row);
  }

  @override
  Future<LivingArtifact?> loadDaily(
    String siteId,
    String dateKey, {
    String? boardId,
  }) => load(siteId, LivingArtifact.dailyId(dateKey, boardId: boardId));
  @override
  Future<List<LivingArtifact>> listByKind(
    String siteId,
    LivingArtifactKind kind, {
    int limit = 50,
  }) async {
    final rows =
        await (_db.select(_db.aiLivingArtifactTable)
              ..where((t) => t.siteId.equals(siteId) & t.kind.equals(kind.name))
              ..orderBy([
                (t) => OrderingTerm.desc(t.pinned),
                (t) => OrderingTerm.desc(t.updatedAtMs),
              ])
              ..limit(limit))
            .get();
    return rows.map(_toDomain).toList();
  }

  @override
  Stream<List<LivingArtifact>> watchByKind(
    String siteId,
    LivingArtifactKind kind, {
    int limit = 50,
  }) {
    final query = _db.select(_db.aiLivingArtifactTable)
      ..where((t) => t.siteId.equals(siteId) & t.kind.equals(kind.name))
      ..orderBy([
        (t) => OrderingTerm.desc(t.pinned),
        (t) => OrderingTerm.desc(t.updatedAtMs),
      ])
      ..limit(limit);
    return query.watch().map((rows) => rows.map(_toDomain).toList());
  }

  @override
  Future<void> save(LivingArtifact artifact) => _db.transaction(() async {
    await _db
        .into(_db.aiLivingArtifactTable)
        .insertOnConflictUpdate(
          AiLivingArtifactTableCompanion.insert(
            siteId: artifact.siteId,
            id: artifact.id,
            kind: artifact.kind.name,
            dateKey: Value<String?>(artifact.dateKey),
            title: artifact.title,
            brief: Value<String>(artifact.brief),
            boardScope: Value<String>(artifact.boardScope.encode()),
            pinned: Value<bool>(artifact.pinned),
            watermarkMs: Value<int>(artifact.watermarkMs),
            unreadDeltaCount: Value<int>(artifact.unreadDeltaCount),
            payloadJson: Value<String>(jsonEncode(artifact.payload.toJson())),
            qaTurnsJson: Value<String>(
              jsonEncode(artifact.qaTurns.map((t) => t.toJson()).toList()),
            ),
            promptHash: Value<String>(artifact.promptHash),
            createdAtMs: artifact.createdAtMs,
            updatedAtMs: artifact.updatedAtMs,
          ),
        );
    await DriftThreadGistStore(_db)._fromDaily(artifact);
  });

  @override
  Future<void> delete(String siteId, String id) async {
    await (_db.delete(
      _db.aiLivingArtifactTable,
    )..where((t) => t.siteId.equals(siteId) & t.id.equals(id))).go();
  }

  @override
  Future<void> clearUnreadDelta(String siteId, String id) async {
    await (_db.update(
      _db.aiLivingArtifactTable,
    )..where((t) => t.siteId.equals(siteId) & t.id.equals(id))).write(
      const AiLivingArtifactTableCompanion(unreadDeltaCount: Value(0)),
    );
  }

  LivingArtifact _toDomain(AiLivingArtifactRow row) {
    final kind = LivingArtifactKind.values.firstWhere(
      (k) => k.name == row.kind,
      orElse: () => LivingArtifactKind.adHocQa,
    );
    var payload = const LivingArtifactPayload();
    try {
      final decoded = jsonDecode(row.payloadJson);
      if (decoded is Map) {
        payload = LivingArtifactPayload.fromJson(
          decoded.cast<String, dynamic>(),
        );
      }
    } catch (_) {}
    var qaTurns = const <ArtifactQaTurn>[];
    try {
      final decoded = jsonDecode(row.qaTurnsJson);
      if (decoded is List) {
        qaTurns = <ArtifactQaTurn>[
          for (final item in decoded)
            if (item is Map)
              ArtifactQaTurn.fromJson(item.cast<String, dynamic>()),
        ];
      }
    } catch (_) {}
    return LivingArtifact(
      siteId: row.siteId,
      id: row.id,
      kind: kind,
      dateKey: row.dateKey,
      title: row.title,
      brief: row.brief,
      boardScope: BoardScope.decode(row.boardScope),
      pinned: row.pinned,
      watermarkMs: row.watermarkMs,
      unreadDeltaCount: row.unreadDeltaCount,
      payload: payload,
      qaTurns: qaTurns,
      promptHash: row.promptHash,
      createdAtMs: row.createdAtMs,
      updatedAtMs: row.updatedAtMs,
    );
  }
}

final class DriftImageReadingStore implements AiImageReadingStore {
  DriftImageReadingStore(this.db);
  final DejavuDatabase db;
  $AiImageReadingTableTable get _table => db.aiImageReadingTable;
  StoredImageReading _decode(ImageReadingRow r) => StoredImageReading(
    siteId: r.siteId,
    imageKey: r.imageKey,
    imageUrl: r.imageUrl,
    attachmentId: r.attachmentId,
    threadId: r.threadId,
    postId: r.postId,
    floor: r.floor,
    imageIndex: r.imageIndex,
    shortLabel: r.shortLabel,
    summaryText: r.summaryText,
    ocrText: r.ocrText,
    detailLevel: r.detailLevel,
    source: r.source,
    model: r.model,
    promptVersion: r.promptVersion,
    createdAtMs: r.createdAtMs,
    updatedAtMs: r.updatedAtMs,
  );
  @override
  Stream<StoredImageReading?> watchByKey(String siteId, String imageKey) =>
      (db.select(_table)..where(
            (t) => t.siteId.equals(siteId) & t.imageKey.equals(imageKey),
          ))
          .map(_decode)
          .watchSingleOrNull();

  @override
  Future<StoredImageReading?> loadByKey(String siteId, String imageKey) async =>
      (await loadByKeys(siteId, [imageKey]))[imageKey];
  @override
  Future<Map<String, StoredImageReading>> loadByKeys(
    String siteId,
    Iterable<String> keys,
  ) async {
    final ids = keys.toSet().toList();
    final result = <String, StoredImageReading>{};
    for (var i = 0; i < ids.length; i += 500) {
      final rows =
          await (db.select(_table)..where(
                (t) =>
                    t.siteId.equals(siteId) &
                    t.imageKey.isIn(ids.skip(i).take(500)),
              ))
              .get();
      for (final row in rows) {
        result[row.imageKey] = _decode(row);
      }
    }
    return result;
  }

  SimpleSelectStatement<$AiImageReadingTableTable, ImageReadingRow> _thread(
    String site,
    String thread,
  ) => db.select(_table)
    ..where((t) => t.siteId.equals(site) & t.threadId.equals(thread))
    ..orderBy([
      (t) => OrderingTerm.asc(t.floor),
      (t) => OrderingTerm.asc(t.imageIndex),
    ]);
  @override
  Future<List<StoredImageReading>> loadForThread(
    String siteId,
    String threadId,
  ) => _thread(siteId, threadId).map(_decode).get();
  @override
  Stream<List<StoredImageReading>> watchForThread(
    String siteId,
    String threadId,
  ) => _thread(siteId, threadId).map(_decode).watch();
  @override
  Future<List<StoredImageReading>> listRecent(
    String siteId, {
    int limit = 500,
  }) =>
      (db.select(_table)
            ..where((t) => t.siteId.equals(siteId))
            ..orderBy([(t) => OrderingTerm.desc(t.updatedAtMs)])
            ..limit(limit))
          .map(_decode)
          .get();
  @override
  Future<void> upsert(StoredImageReading r) async {
    await db
        .into(_table)
        .insertOnConflictUpdate(
          ImageReadingRow(
            siteId: r.siteId,
            imageKey: r.imageKey,
            imageUrl: r.imageUrl,
            attachmentId: r.attachmentId,
            threadId: r.threadId,
            postId: r.postId,
            floor: r.floor,
            imageIndex: r.imageIndex,
            shortLabel: r.shortLabel,
            summaryText: r.summaryText,
            ocrText: r.ocrText,
            detailLevel: r.detailLevel,
            source: r.source,
            model: r.model,
            promptVersion: r.promptVersion,
            createdAtMs: r.createdAtMs,
            updatedAtMs: r.updatedAtMs,
          ),
        );
  }

  @override
  Future<void> deleteByKey(String siteId, String imageKey) async {
    await (db.delete(_table)
          ..where((t) => t.siteId.equals(siteId) & t.imageKey.equals(imageKey)))
        .go();
  }
}

class DriftThreadGistStore implements ThreadGistStore {
  DriftThreadGistStore(this._db);
  final DejavuDatabase _db;

  SimpleSelectStatement<$AiThreadGistTableTable, AiThreadGistRow> _query(
    String site,
    List<String> ids,
  ) =>
      _db.select(_db.aiThreadGistTable)
        ..where((t) => t.siteId.equals(site) & t.threadId.isIn(ids));

  Map<String, StoredThreadGist> _map(List<AiThreadGistRow> rows) => {
    for (final r in rows)
      r.threadId: StoredThreadGist(
        siteId: r.siteId,
        threadId: r.threadId,
        gist: r.gist,
        source: ThreadGistSource.values.byName(r.source),
        coveredReplyCount: r.coveredReplyCount,
        coveredUntilSortKey: r.coveredUntilSortKey,
        model: r.model,
        promptHash: r.promptHash,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          r.createdAtMs,
          isUtc: true,
        ),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          r.updatedAtMs,
          isUtc: true,
        ),
      ),
  };

  @override
  Future<StoredThreadGist?> load(String siteId, String threadId) async =>
      (await loadBatch(siteId, [threadId]))[threadId];
  @override
  Future<Map<String, StoredThreadGist>> loadBatch(
    String siteId,
    List<String> threadIds,
  ) async => threadIds.isEmpty
      ? const {}
      : _map(await _query(siteId, threadIds).get());
  @override
  Stream<Map<String, StoredThreadGist>> watchBatch(
    String siteId,
    List<String> threadIds,
  ) => threadIds.isEmpty
      ? Stream.value(const {})
      : _query(siteId, threadIds).watch().map(_map);

  @override
  Future<void> save(StoredThreadGist gist, {bool forceOverwrite = false}) =>
      _write(gist, force: forceOverwrite);

  Future<void> _write(
    StoredThreadGist g, {
    bool force = false,
    int? replyCount,
  }) async {
    final count = replyCount ?? g.coveredReplyCount;
    final updated = g.updatedAt.millisecondsSinceEpoch;
    final row = AiThreadGistRow(
      siteId: g.siteId,
      threadId: g.threadId,
      gist: g.gist,
      source: g.source.name,
      coveredReplyCount: count,
      coveredUntilSortKey: g.coveredUntilSortKey,
      model: g.model,
      promptHash: g.promptHash,
      createdAtMs: g.createdAt.millisecondsSinceEpoch,
      updatedAtMs: updated,
    );
    // Compare atomically in SQL, even when a summary and a batch finish together.
    await _db
        .into(_db.aiThreadGistTable)
        .insert(
          row,
          onConflict: DoUpdate(
            (_) => row
                .toCompanion(false)
                .copyWith(createdAtMs: const Value.absent()),
            where: force
                ? null
                : (old) {
                    final noRegression =
                        old.updatedAtMs.isSmallerOrEqualValue(updated) &
                        old.coveredReplyCount.isSmallerOrEqualValue(count);
                    final changed =
                        old.updatedAtMs.isSmallerThanValue(updated) |
                        old.coveredReplyCount.isSmallerThanValue(count) |
                        (old.source.equals(g.source.name) &
                            old.gist.equals(g.gist).not());
                    return noRegression & changed;
                  },
          ),
        );
  }

  @override
  Future<void> saveAll(List<StoredThreadGist> gists) =>
      _db.transaction(() async {
        for (final gist in gists) {
          await save(gist);
        }
      });

  @override
  Future<void> delete(String siteId, String threadId) async {
    await (_db.delete(_db.aiThreadGistTable)
          ..where((t) => t.siteId.equals(siteId) & t.threadId.equals(threadId)))
        .go();
  }

  Future<void> _fromSummary(StoredSummary summary) async {
    // The board can have moved on while this summary was being generated.
    // Only the actual input to that run can establish its coverage.
    final gist = deriveGistFromSummary(
      summary,
      replyCountHint: math.max(0, summary.coveredPostCount - 1),
    );
    if (gist != null) await save(gist);
  }

  Future<void> _fromDaily(LivingArtifact artifact) async {
    final gists = extractGistsFromDailyArtifact(artifact);
    if (gists.isEmpty) return;
    final missing = gists
        .where((g) => g.coveredReplyCount < 0)
        .map((g) => g.threadId)
        .toList();
    final counts = <String, int>{};
    if (missing.isNotEmpty) {
      final rows =
          await (_db.select(_db.threadMetaTable)..where(
                (t) =>
                    t.siteId.equals(artifact.siteId) & t.threadId.isIn(missing),
              ))
              .get();
      for (final r in rows) {
        counts[r.threadId] = r.replyCount;
      }
    }
    for (final g in gists) {
      await _write(g, replyCount: counts[g.threadId]);
    }
  }

  Future<void> backfillFromExistingSummariesAndBriefs(String siteId) async {
    final summaries = DriftSummaryStore(_db);
    final artifacts = DriftLivingArtifactStore(_db);
    const size = 32;
    for (var offset = 0; ; offset += size) {
      final rows =
          await (_db.select(_db.aiSummaryTable)
                ..where((t) => t.siteId.equals(siteId))
                ..orderBy([(t) => OrderingTerm.desc(t.createdAtMs)])
                ..limit(size, offset: offset))
              .get();
      await _db.transaction(() async {
        for (final r in rows) {
          await _fromSummary(summaries._toDomain(r));
        }
      });
      if (rows.length < size) break;
    }
    for (var offset = 0; ; offset += size) {
      final rows =
          await (_db.select(_db.aiLivingArtifactTable)
                ..where(
                  (t) =>
                      t.siteId.equals(siteId) &
                      t.kind.equals(LivingArtifactKind.daily.name),
                )
                ..orderBy([(t) => OrderingTerm.desc(t.updatedAtMs)])
                ..limit(size, offset: offset))
              .get();
      for (final r in rows) {
        await _db.transaction(() => _fromDaily(artifacts._toDomain(r)));
      }
      if (rows.length < size) break;
    }
  }
}
