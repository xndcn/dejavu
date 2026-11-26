import 'dart:convert';

import 'package:ai_core/ai_core.dart';
import 'package:drift/drift.dart';

import 'database.dart';

class DriftSummaryStore implements SummaryStore {
  DriftSummaryStore(this._db);

  final DejavuDatabase _db;

  @override
  Future<StoredSummary?> load(String siteId, String threadId) async {
    final row =
        await (_db.select(_db.aiSummaryTable)..where(
              (t) => t.siteId.equals(siteId) & t.threadId.equals(threadId),
            ))
            .getSingleOrNull();
    return row == null ? null : _toDomain(row);
  }

  @override
  Stream<StoredSummary?> watch(String siteId, String threadId) {
    final query = _db.select(_db.aiSummaryTable)
      ..where((t) => t.siteId.equals(siteId) & t.threadId.equals(threadId));
    return query.watchSingleOrNull().map(
      (row) => row == null ? null : _toDomain(row),
    );
  }

  @override
  Future<void> save(StoredSummary summary) async {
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
            mode: Value<String>(summary.mode.name),
            model: summary.model,
            promptVersion: summary.promptVersion,
            createdAtMs: summary.createdAt.toUtc().millisecondsSinceEpoch,
          ),
        );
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

    final mode = SummaryMode.values.firstWhere(
      (m) => m.name == row.mode,
      orElse: () => SummaryMode.standard,
    );

    return StoredSummary(
      siteId: row.siteId,
      threadId: row.threadId,
      coveredUntilSortKey: row.coveredUntilSortKey,
      coveredPostCount: row.coveredPostCount,
      summaryMd: row.summaryMd,
      postIdsBySequence: seqMap,
      mode: mode,
      model: row.model,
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
              boardId: raw['bid']?.toString() ?? '2',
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
              boardId: raw['bid']?.toString() ?? '2',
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
String encodeUsageCsv(List<UsageRecord> records) {
  final buffer = StringBuffer()
    ..writeln(
      'timestamp_utc,site_id,provider,model,feature,'
      'estimated_prompt_tokens,prompt_tokens,completion_tokens,'
      'cached_tokens,estimated_cost',
    );
  for (final r in records) {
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
      r.estimatedCost == null ? '' : r.estimatedCost!.toStringAsFixed(6),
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
