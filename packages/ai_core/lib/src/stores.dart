import 'llm_provider.dart';

enum SummaryMode { standard, debate, takeaways, trade }

enum AiFeature { threadSummary, threadQa, hotRadar, dailyDigest }

final class AiBudgetConfig {
  const AiBudgetConfig({
    this.contextWindow = 128000,
    this.maxOutputTokens = 900,
    this.dailyTokenLimit = 300000,
    this.monthlyTokenLimit = 5000000,
    this.inputPricePerMillion,
    this.outputPricePerMillion,
  });

  final int contextWindow;
  final int maxOutputTokens;
  final int dailyTokenLimit;
  final int monthlyTokenLimit;
  final double? inputPricePerMillion;
  final double? outputPricePerMillion;

  double? estimateCost(LlmUsage usage) {
    if (inputPricePerMillion == null && outputPricePerMillion == null) {
      return null;
    }
    final inCost = (inputPricePerMillion ?? 0) * usage.promptTokens / 1000000;
    final outCost =
        (outputPricePerMillion ?? 0) * usage.completionTokens / 1000000;
    return inCost + outCost;
  }
}

final class StoredSummary {
  StoredSummary({
    required this.siteId,
    required this.threadId,
    required this.coveredUntilSortKey,
    required this.coveredPostCount,
    required this.summaryMd,
    required Map<int, String> postIdsBySequence,
    required this.mode,
    required this.model,
    required this.promptVersion,
    required this.createdAt,
  }) : postIdsBySequence = Map<int, String>.unmodifiable(postIdsBySequence);

  final String siteId;
  final String threadId;
  final int coveredUntilSortKey;
  final int coveredPostCount;
  final String summaryMd;
  final Map<int, String> postIdsBySequence;
  final SummaryMode mode;
  final String model;
  final int promptVersion;
  final DateTime createdAt;
}

abstract interface class SummaryStore {
  Future<StoredSummary?> load(String siteId, String threadId);
  Stream<StoredSummary?> watch(String siteId, String threadId);
  Future<void> save(StoredSummary summary);
}

final class HotRadarItem {
  const HotRadarItem({
    required this.threadId,
    required this.boardId,
    required this.title,
    required this.authorName,
    required this.replyCount,
    required this.viewCount,
    required this.score,
    required this.repliesPerHour,
    this.cluster,
    this.editorialPitch,
    this.tradePriceText,
  });

  final String threadId;
  final String boardId;
  final String title;
  final String authorName;
  final int replyCount;
  final int viewCount;
  final double score;
  final double repliesPerHour;
  final String? cluster;
  final String? editorialPitch;
  final String? tradePriceText;
}

final class StoredHotRadar {
  StoredHotRadar({
    required this.siteId,
    required this.boardScope,
    required this.generatedAt,
    required List<HotRadarItem> items,
    this.model,
  }) : items = List<HotRadarItem>.unmodifiable(items);

  final String siteId;
  final String boardScope;
  final DateTime generatedAt;
  final List<HotRadarItem> items;
  final String? model;

  bool get isLlmEnriched => model != null && model!.isNotEmpty;
}

abstract interface class HotRadarStore {
  Future<StoredHotRadar?> loadLatest(String siteId, String boardScope);
  Stream<StoredHotRadar?> watchLatest(String siteId, String boardScope);
  Future<void> save(StoredHotRadar radar);
}

final class DigestHighlight {
  const DigestHighlight({
    required this.index,
    required this.threadId,
    required this.boardId,
    required this.title,
    required this.headline,
    required this.takeaway,
    this.replyCount = 0,
    this.priceText,
  });

  final int index;
  final String threadId;
  final String boardId;
  final String title;
  final String headline;
  final String takeaway;
  final int replyCount;
  final String? priceText;
}

final class StoredDailyDigest {
  StoredDailyDigest({
    required this.siteId,
    required this.dateKey,
    required this.boardScope,
    required this.digestMd,
    required List<DigestHighlight> highlights,
    required this.coveredThreadCount,
    required this.model,
    required this.createdAt,
  }) : highlights = List<DigestHighlight>.unmodifiable(highlights);

  final String siteId;
  final String dateKey;
  final String boardScope;
  final String digestMd;
  final List<DigestHighlight> highlights;
  final int coveredThreadCount;
  final String model;
  final DateTime createdAt;
}

abstract interface class DailyDigestStore {
  Future<StoredDailyDigest?> load(
    String siteId,
    String dateKey,
    String boardScope,
  );
  Future<List<String>> listDateKeys(
    String siteId,
    String boardScope, {
    int limit = 14,
  });
  Stream<List<StoredDailyDigest>> watchRecent(
    String siteId,
    String boardScope, {
    int limit = 14,
  });
  Future<void> save(StoredDailyDigest digest);
}

final class UsageRecord {
  const UsageRecord({
    required this.timestamp,
    required this.provider,
    required this.model,
    required this.feature,
    required this.estimatedPromptTokens,
    required this.promptTokens,
    required this.completionTokens,
    this.siteId,
    this.cachedTokens,
    this.estimatedCost,
  });

  final DateTime timestamp;
  final String? siteId;
  final String provider;
  final String model;
  final AiFeature feature;
  final int estimatedPromptTokens;
  final int promptTokens;
  final int completionTokens;
  final int? cachedTokens;
  final double? estimatedCost;

  int get totalTokens => promptTokens + completionTokens;
}

final class UsageTotals {
  const UsageTotals({
    required this.promptTokens,
    required this.completionTokens,
    this.cachedTokens = 0,
    this.requestCount = 0,
  });

  static const UsageTotals zero = UsageTotals(
    promptTokens: 0,
    completionTokens: 0,
  );

  final int promptTokens;
  final int completionTokens;
  final int cachedTokens;
  final int requestCount;

  int get totalTokens => promptTokens + completionTokens;
}

abstract interface class UsageLedger {
  Future<void> record(UsageRecord entry);

  Future<UsageTotals> sumRange(DateTime fromInclusive, DateTime toExclusive);

  Future<Map<AiFeature, UsageTotals>> sumByFeature(
    DateTime fromInclusive,
    DateTime toExclusive,
  );

  Future<double> calibrationFactor(String provider, String model);

  Future<List<UsageRecord>> exportRecords({
    DateTime? fromInclusive,
    DateTime? toExclusive,
  });
}
