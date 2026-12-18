import 'package:forum_core/forum_core.dart';
import 'citations.dart';
import 'llm_provider.dart';
import 'model_pricing.dart';
import 'prompt_registry.dart';
import 'step_ledger.dart';

/// Stable archive identity. The installed extension supplies its prompt and label.
extension type const SummaryMode(String name) {
  static const standard = SummaryMode('standard');
  static const debate = SummaryMode('debate');
  static const takeaways = SummaryMode('takeaways');
  static const trade = SummaryMode('trade');
  static const general = [standard, debate, takeaways];
}

enum AiFeature {
  threadSummary,
  threadGist,
  selectionExplain,
  threadQa,
  hotRadar,
  dailyDigest,
  dailyRecap,
  watchlistRadar,
  topicBroadsheet,
  dailyChronicle,
  livingDossier,
  forumGlobalQa,
  memberProfile,
  debugProbe,
  imageReading,
  composerAssist,
  prePostDuplicateCheck,
  // Historical ledger key. Keep separate from threadSummary on import.
  priceLookup,
}

final class AiBudgetConfig {
  static const defaultMaxOutputTokens = 3200;

  const AiBudgetConfig({
    this.contextWindow = 128000,
    this.maxOutputTokens = defaultMaxOutputTokens,
    this.dailyTokenLimit = 300000,
    this.monthlyTokenLimit = 5000000,
    this.guardrailMode = BudgetGuardrailMode.tokens,
    this.dailyCostLimit = 0,
    this.monthlyCostLimit = 0,
    this.ledgerProvider,
    this.activeModelPricing,
    this.pricingByModel = const {},
    this.legacyUntilMs,
    this.inputPricePerMillion,
    this.outputPricePerMillion,
  });

  final int contextWindow;
  final int maxOutputTokens;
  final int dailyTokenLimit;
  final int monthlyTokenLimit;
  final double? inputPricePerMillion;
  final double? outputPricePerMillion;

  final BudgetGuardrailMode guardrailMode;
  final double dailyCostLimit, monthlyCostLimit;
  final String? ledgerProvider;
  final ModelPricing? activeModelPricing;
  final Map<String, ModelPricing> pricingByModel;
  final int? legacyUntilMs;

  ModelPricing? get legacyPricing =>
      inputPricePerMillion == null && outputPricePerMillion == null
      ? null
      : ModelPricing(
          currency: PricingCurrency.usd,
          inputPerMillion: inputPricePerMillion ?? 0,
          outputPerMillion: outputPricePerMillion ?? 0,
          source: ModelPricingSource.manual,
        );
  ModelPricing? priceFor(String provider, String model) {
    if (isLocalFreeEndpoint(provider)) return ModelPricing.localFree;
    return pricingByModel[modelPricingKey(provider, model)];
  }

  double? estimateCost(LlmUsage usage) =>
      (activeModelPricing ?? (legacyUntilMs == null ? legacyPricing : null))
          ?.calculateCost(
            usage.promptTokens,
            usage.cachedTokens,
            usage.completionTokens,
          );

  // The legacy numeric column has no currency tag. Never write CNY as USD.
  double? ledgerEstimate(LlmUsage usage) =>
      activeModelPricing?.currency == PricingCurrency.cny
      ? null
      : estimateCost(usage);

  ({
    PricingCurrency currency,
    double amount,
    double savings,
    ModelPricing? pricing,
  })?
  charge(UsageRecord record) {
    var price = priceFor(record.provider, record.model);
    if (price == null) {
      final estimate = record.estimatedCost;
      if (estimate != null && estimate >= 0 && estimate.isFinite) {
        return (
          currency: PricingCurrency.usd,
          amount: estimate,
          savings: 0.0,
          pricing: null,
        );
      }
      if (legacyUntilMs != null &&
          record.timestamp.millisecondsSinceEpoch >= legacyUntilMs!) {
        return null;
      }
      price = legacyPricing;
    }
    if (price == null) return null;
    return (
      pricing: price,
      currency: price.currency,
      amount: price.calculateCost(
        record.promptTokens,
        record.cachedTokens,
        record.completionTokens,
      ),
      savings: price.calculateCacheSavings(
        (record.cachedTokens ?? 0).clamp(
          0,
          record.promptTokens < 0 ? 0 : record.promptTokens,
        ),
      ),
    );
  }
}

final class AiBudgetGuardrailChecker {
  const AiBudgetGuardrailChecker(this.ledger, this.budget);
  final UsageLedger ledger;
  final AiBudgetConfig budget;
  Future<void> check(DateTime timestamp, {LlmUsage? accumulated}) async {
    final now = timestamp.toLocal();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final month = DateTime(now.year, now.month);
    if (budget.guardrailMode == BudgetGuardrailMode.tokens) {
      for (final (start, end, limit, label) in [
        (today, tomorrow, budget.dailyTokenLimit, '今日'),
        (
          month,
          DateTime(now.year, now.month + 1),
          budget.monthlyTokenLimit,
          '本月',
        ),
      ]) {
        if (limit <= 0) continue;
        final used =
            (await ledger.sumRange(start.toUtc(), end.toUtc())).totalTokens +
            (accumulated?.totalTokens ?? 0);
        if (used >= limit) {
          throw LlmBudgetExceededException(
            '$label Token 用量已达上限（$used / $limit）',
          );
        }
      }
      return;
    }
    final price = budget.activeModelPricing;
    if (price == null ||
        price.isFree ||
        (budget.dailyCostLimit <= 0 && budget.monthlyCostLimit <= 0)) {
      return;
    }
    final pending = accumulated == null
        ? 0.0
        : budget.estimateCost(accumulated)!;
    var dayCost = pending, monthCost = pending;
    final records = await ledger.exportRecords(
      fromInclusive: (budget.monthlyCostLimit > 0 ? month : today).toUtc(),
      toExclusive: tomorrow.toUtc(),
    );
    for (final r in records) {
      if (r.timestamp.isBefore(month) || !r.timestamp.isBefore(tomorrow)) {
        continue;
      }
      final charge = budget.charge(r);
      if (charge == null || charge.currency != price.currency) continue;
      if (!r.timestamp.isBefore(today)) dayCost += charge.amount;
      monthCost += charge.amount;
    }
    final format = price.currency.formatAmount;
    for (final (used, limit, label) in [
      (dayCost, budget.dailyCostLimit, '今日'),
      (monthCost, budget.monthlyCostLimit, '本月'),
    ]) {
      if (limit > 0 && used >= limit * (1 - 1e-12)) {
        throw LlmBudgetExceededException(
          '$label AI 费用已达上限（${format(used)} / ${format(limit)}）',
        );
      }
    }
  }
}

final class StoredSummary implements AiRunReceipt {
  StoredSummary({
    required this.siteId,
    required this.threadId,
    required this.coveredUntilSortKey,
    required this.coveredPostCount,
    required this.summaryMd,
    required Map<int, String> postIdsBySequence,
    List<AiCitationSource> citations = const <AiCitationSource>[],
    List<String> suggestedFollowups = const <String>[],
    this.auditSummary = '',
    List<AiStepEntry> steps = const <AiStepEntry>[],
    this.elapsedMs = 0,
    required this.mode,
    required this.model,
    required this.promptVersion,
    this.promptHash = '',
    required this.createdAt,
  }) : postIdsBySequence = Map<int, String>.unmodifiable(postIdsBySequence),
       citations = List<AiCitationSource>.unmodifiable(citations),
       suggestedFollowups = List<String>.unmodifiable(suggestedFollowups),
       steps = List<AiStepEntry>.unmodifiable(steps);

  final String siteId;
  final String threadId;
  final int coveredUntilSortKey;
  final int coveredPostCount;
  final String summaryMd;
  final Map<int, String> postIdsBySequence;
  final List<AiCitationSource> citations;
  final List<String> suggestedFollowups;
  @override
  final String auditSummary;
  @override
  final List<AiStepEntry> steps;
  @override
  final int elapsedMs;
  final SummaryMode mode;
  final String model;
  final int promptVersion;
  final String promptHash;
  final DateTime createdAt;
}

abstract interface class SummaryStore {
  Future<StoredSummary?> load(
    String siteId,
    String threadId, {
    SummaryMode? mode,
  });
  Future<List<StoredSummary>> loadAll(String siteId, String threadId);
  Stream<StoredSummary?> watch(
    String siteId,
    String threadId, {
    SummaryMode? mode,
  });
  Future<void> save(StoredSummary summary);
  Future<void> delete(String siteId, String threadId, {SummaryMode? mode});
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

abstract interface class PromptOverrideStore {
  Future<PromptOverride?> load(AiPromptKey key);
  Future<List<PromptOverride>> list();
  Future<void> save(PromptOverride value);
  Future<void> reset(AiPromptKey key);
}

class WatchlistTopic {
  const WatchlistTopic({
    required this.id,
    required this.title,
    required this.keywords,
    this.scope = const BoardScope.all(),
    this.enabled = true,
    this.sortOrder = 0,
    required this.createdAt,
  });
  final String id, title;
  final BoardScope scope;
  final List<String> keywords;
  final bool enabled;
  final int sortOrder;
  final DateTime createdAt;
}

abstract interface class WatchlistStore {
  Stream<List<WatchlistTopic>> watch();
  Future<void> save(WatchlistTopic topic);
  Future<void> remove(String id);
}

class ThreadQaTurn implements AiRunReceipt {
  const ThreadQaTurn({
    required this.question,
    required this.answer,
    this.usage,
    this.focusedFloor,
    this.citations = const <AiCitationSource>[],
    this.auditSummary = '',
    this.steps = const <AiStepEntry>[],
    this.elapsedMs = 0,
    this.id = '',
    this.model = '',
    this.createdAt,
  });
  final String id, question, answer, model;
  @override
  final String auditSummary;
  final DateTime? createdAt;
  final LlmUsage? usage;
  final int? focusedFloor;
  final List<AiCitationSource> citations;
  @override
  final List<AiStepEntry> steps;
  @override
  final int elapsedMs;
  Map<String, Object?> toJson() => {
    'id': id,
    'question': question,
    'answer': answer,
    'model': model,
    'at': createdAt?.millisecondsSinceEpoch,
    'floor': focusedFloor,
    'input': usage?.promptTokens,
    'output': usage?.completionTokens,
    'cached': usage?.cachedTokens,
    if (citations.isNotEmpty)
      'citations': citations.map((c) => c.toJson()).toList(),
    if (auditSummary.isNotEmpty) 'audit': auditSummary,
    if (steps.isNotEmpty) 'steps': steps.map((s) => s.toJson()).toList(),
    if (elapsedMs > 0) 'elapsedMs': elapsedMs,
  };
  factory ThreadQaTurn.fromJson(Map<String, dynamic> j) => ThreadQaTurn(
    id: j['id'] as String,
    question: j['question'] as String,
    answer: j['answer'] as String,
    model: j['model'] as String,
    createdAt: j['at'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(j['at'] as int, isUtc: true),
    focusedFloor: j['floor'] as int?,
    usage: j['input'] == null
        ? null
        : LlmUsage(
            promptTokens: j['input'] as int,
            completionTokens: j['output'] as int,
            cachedTokens: j['cached'] as int?,
          ),
    citations: j['citations'] is List
        ? (j['citations'] as List)
              .whereType<Map<dynamic, dynamic>>()
              .map((m) => AiCitationSource.fromJson(m.cast<String, dynamic>()))
              .toList()
        : const <AiCitationSource>[],
    auditSummary: j['audit'] as String? ?? '',
    steps: j['steps'] is List
        ? (j['steps'] as List)
              .whereType<Map<dynamic, dynamic>>()
              .map((m) => AiStepEntry.fromJson(m.cast<String, dynamic>()))
              .toList()
        : const <AiStepEntry>[],
    elapsedMs: (j['elapsedMs'] as num?)?.toInt() ?? 0,
  );
}

class StoredThreadQaSession {
  const StoredThreadQaSession({
    required this.siteId,
    required this.threadId,
    required this.turns,
    required this.postIdsBySequence,
    required this.suggestedFollowups,
    required this.coveredUntilSortKey,
    required this.model,
    required this.promptHash,
    required this.updatedAt,
  });
  final String siteId, threadId, model, promptHash;
  final List<ThreadQaTurn> turns;
  final Map<int, String> postIdsBySequence;
  final List<String> suggestedFollowups;
  final int coveredUntilSortKey;
  final DateTime updatedAt;
}

abstract interface class ThreadQaStore {
  Future<StoredThreadQaSession?> load(String siteId, String threadId);
  Future<void> save(
    StoredThreadQaSession session, {
    required DateTime? previousUpdate,
  });
  Future<void> clear(String siteId, String threadId);
}

class EditionSource {
  const EditionSource(
    this.threadId,
    this.boardId,
    this.title, {
    this.excerpt = '',
    this.cached = false,
    this.deltaReplies = 0,
    this.origin = ReadOrigin.feed,
    this.fullSeconds = '',
    this.interacted = false,
    this.activeSeconds = 0,
    this.lastReadPostId,
  });
  final String threadId, boardId, title, excerpt;
  final bool cached;
  final int deltaReplies;
  final int activeSeconds;
  final ReadOrigin origin;
  final String fullSeconds;
  final bool interacted;
  ReadIntent get intent => classifyRead(
    origin: origin,
    seconds: activeSeconds,
    fullSeconds: fullSeconds,
    interacted: interacted,
  );
  final String? lastReadPostId;
  Map<String, Object?> toJson() => {
    'id': threadId,
    'board': boardId,
    'title': title,
    'excerpt': excerpt,
    'cached': cached,
    'delta': deltaReplies,
    'origin': origin.wire,
    'fullSeconds': fullSeconds,
    'activeSeconds': activeSeconds,
    'interacted': interacted,
    'post': lastReadPostId,
  };
  factory EditionSource.fromJson(Map<String, dynamic> j) => EditionSource(
    j['id'] as String,
    j['board'] as String,
    j['title'] as String,
    excerpt: j['excerpt'] as String,
    cached: j['cached'] as bool,
    deltaReplies: j['delta'] as int,
    origin: ReadOrigin.fromWire(j['origin']?.toString()),
    activeSeconds: (j['activeSeconds'] as num?)?.toInt() ?? 0,
    fullSeconds: j['fullSeconds']?.toString() ?? '',
    interacted: j['interacted'] == true,
    lastReadPostId: j['post'] as String?,
  );
}

class TopicClusterCard {
  const TopicClusterCard(this.title, this.body, this.references);
  final String title, body;
  final List<int> references;
  Map<String, Object> toJson() => {
    'title': title,
    'body': body,
    'refs': references,
  };
  factory TopicClusterCard.fromJson(Map<String, dynamic> j) => TopicClusterCard(
    j['title'] as String,
    j['body'] as String,
    (j['refs'] as List).cast<int>(),
  );
}

class IntelligenceEdition implements AiRunReceipt {
  const IntelligenceEdition({
    required this.siteId,
    required this.dateKey,
    required this.markdown,
    required this.model,
    required this.promptHash,
    required this.createdAt,
    this.read = const [],
    this.sources = const [],
    this.alerts = const [],
    this.stats = const {},
    this.cards = const [],
    this.webCitations = const <AiCitationSource>[],
    this.auditSummary = '',
    this.steps = const <AiStepEntry>[],
    this.elapsedMs = 0,
  });
  final String siteId, dateKey, markdown, model, promptHash;
  @override
  final String auditSummary;
  final DateTime createdAt;
  final List<EditionSource> read, sources, alerts;
  final List<TopicClusterCard> cards;
  final Map<String, int> stats;
  final List<AiCitationSource> webCitations;
  @override
  final List<AiStepEntry> steps;
  @override
  final int elapsedMs;
  List<EditionSource> get missedHighlights {
    final section = RegExp(
      r'^##[ \t]+昨日可能错过的遗珠[^\n]*',
      multiLine: true,
    ).firstMatch(markdown);
    if (section == null) return sources.take(6).toList();
    final body = markdown
        .substring(section.end)
        .split(RegExp(r'^## ', multiLine: true))
        .first;
    final indices = RegExp(r'\[T(\d+)\]')
        .allMatches(body)
        .map((m) => (int.tryParse(m[1]!) ?? 0) - read.length - 1)
        .where((i) => i >= 0 && i < sources.length)
        .toSet();
    return indices.isEmpty
        ? sources.take(6).toList()
        : [for (final i in indices.take(5)) sources[i]];
  }

  List<EditionSource> get citations => [...read, ...sources];
}

abstract interface class EditionStore {
  Future<IntelligenceEdition?> load(String siteId, String dateKey);
  Future<void> save(IntelligenceEdition edition);
}

abstract interface class DailyRecapStore implements EditionStore {}

abstract interface class TopicBroadsheetStore implements EditionStore {}

abstract interface class WatchlistBriefingStore implements EditionStore {}

final class StoredImageReading {
  const StoredImageReading({
    required this.siteId,
    required this.imageKey,
    required this.imageUrl,
    this.attachmentId,
    required this.threadId,
    required this.postId,
    this.floor,
    required this.imageIndex,
    required this.shortLabel,
    required this.summaryText,
    required this.ocrText,
    required this.detailLevel,
    required this.source,
    required this.model,
    this.promptVersion = 1,
    required this.createdAtMs,
    required this.updatedAtMs,
  });
  final String siteId;
  final String imageKey;
  final String imageUrl;
  final String? attachmentId;
  final String threadId;
  final String postId;
  final int? floor;
  final int imageIndex;
  final String shortLabel;
  final String summaryText;
  final String ocrText;
  final String detailLevel;
  final String source;
  final String model;
  final int promptVersion;
  final int createdAtMs;
  final int updatedAtMs;
}

abstract interface class AiImageReadingStore {
  Stream<StoredImageReading?> watchByKey(String siteId, String imageKey);
  Future<StoredImageReading?> loadByKey(String siteId, String imageKey);
  Future<Map<String, StoredImageReading>> loadByKeys(
    String siteId,
    Iterable<String> keys,
  );
  Future<List<StoredImageReading>> loadForThread(
    String siteId,
    String threadId,
  );
  Stream<List<StoredImageReading>> watchForThread(
    String siteId,
    String threadId,
  );
  Future<List<StoredImageReading>> listRecent(String siteId, {int limit = 500});
  Future<void> upsert(StoredImageReading reading);
  Future<void> deleteByKey(String siteId, String imageKey);
}

enum ThreadGistSource { dedicated, summary, dailyBrief }

final class StoredThreadGist {
  const StoredThreadGist({
    required this.siteId,
    required this.threadId,
    required this.gist,
    required this.source,
    required this.coveredReplyCount,
    this.coveredUntilSortKey,
    this.model = '',
    this.promptHash = '',
    required this.createdAt,
    required this.updatedAt,
  });
  final String siteId, threadId, gist, model, promptHash;
  final ThreadGistSource source;
  final int coveredReplyCount;
  final int? coveredUntilSortKey;
  final DateTime createdAt, updatedAt;

  bool isStaleFor(int currentReplyCount, {int threshold = 15}) =>
      coveredReplyCount >= 0 &&
      currentReplyCount - coveredReplyCount >= threshold;
}

abstract interface class ThreadGistStore {
  Future<StoredThreadGist?> load(String siteId, String threadId);
  Future<Map<String, StoredThreadGist>> loadBatch(
    String siteId,
    List<String> threadIds,
  );
  Stream<Map<String, StoredThreadGist>> watchBatch(
    String siteId,
    List<String> threadIds,
  );
  Future<void> save(StoredThreadGist gist, {bool forceOverwrite = false});
  Future<void> saveAll(List<StoredThreadGist> gists);
  Future<void> delete(String siteId, String threadId);
}
