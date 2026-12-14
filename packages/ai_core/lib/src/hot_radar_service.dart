import 'dart:convert';
import 'dart:math';

import 'package:forum_core/forum_core.dart';

import 'llm_provider.dart';
import 'stores.dart';
import 'token_estimator.dart';

final class VelocitySnapshot {
  const VelocitySnapshot({
    required this.timestamp,
    required this.replyCount,
    required this.viewCount,
  });

  final DateTime timestamp;
  final int replyCount;
  final int viewCount;
}

/// Two-stage client-only Hot Radar:
/// - Stage 1: Deterministic zero-token velocity + engagement + decay ranking.
/// - Stage 2: Optional LLM semantic clustering & editorial pitch synthesis.
class HotRadarService {
  HotRadarService({
    required this.store,
    this.provider,
    this.usageLedger,
    this.model,
    this.budget = const AiBudgetConfig(),
    this.cacheTtl = const Duration(minutes: 30),
    DateTime Function()? clock,
  }) : _clock = clock ?? _defaultClock;

  static DateTime _defaultClock() => DateTime.now().toUtc();

  final HotRadarStore store;
  final LlmProvider? provider;
  final UsageLedger? usageLedger;
  final String? model;
  final AiBudgetConfig budget;
  final Duration cacheTtl;
  final DateTime Function() _clock;

  /// Stage 1: Zero-token local deterministic hot ranking.
  List<HotRadarItem> rankLocally({
    required List<ThreadSummary> candidates,
    Map<String, List<VelocitySnapshot>> snapshots =
        const <String, List<VelocitySnapshot>>{},
    Set<String> nativeHotThreadIds = const <String>{},
    TradeExtension? extension,
    int limit = 30,
  }) {
    final now = _clock();
    final seen = <String>{};
    final ranked = <HotRadarItem>[];

    for (final thread in candidates) {
      if (thread.isSticky || !seen.add(thread.id)) continue;

      final ageHours = max(
        0.25,
        now.difference(thread.lastPostAt.toUtc()).inMinutes / 60.0,
      );
      final snaps = snapshots[thread.id];
      double repliesPerHour = 0;
      if (snaps != null && snaps.length >= 2) {
        final first = snaps.first;
        final last = snaps.last;
        final deltaHours = max(
          0.5,
          last.timestamp.difference(first.timestamp).inMinutes / 60.0,
        );
        final deltaReplies = max(0, last.replyCount - first.replyCount);
        repliesPerHour = deltaReplies / deltaHours;
      } else {
        final lifeHours = max(
          1.0,
          now.difference(thread.createdDate.toUtc()).inMinutes / 60.0,
        );
        repliesPerHour = thread.replyCount / lifeHours;
      }

      final engagement =
          2.2 * log(1 + max(0, thread.replyCount)) +
          0.35 * log(1 + max(0, thread.viewCount));
      final heatBonus = nativeHotThreadIds.contains(thread.id) ? 3.5 : 0.0;
      final decay = exp(-0.045 * ageHours);
      final score = (repliesPerHour * 2.8 + engagement + heatBonus) * decay;

      ranked.add(
        HotRadarItem(
          threadId: thread.id,
          boardId: thread.boardId,
          title: thread.title,
          authorName: thread.authorName,
          replyCount: thread.replyCount,
          viewCount: thread.viewCount,
          score: double.parse(score.toStringAsFixed(2)),
          repliesPerHour: double.parse(repliesPerHour.toStringAsFixed(1)),
          tradePriceText: extension?.applies(thread.boardId) == false
              ? null
              : thread.tradeSignal?.priceText,
        ),
      );
    }

    ranked.sort((a, b) => b.score.compareTo(a.score));
    return ranked.length > limit ? ranked.sublist(0, limit) : ranked;
  }

  /// Stage 2: Enriches local top candidates with LLM topic clusters & editorial pitches.
  Future<StoredHotRadar> generate({
    required String siteId,
    required String boardScope,
    TradeExtension? extension,
    required List<ThreadSummary> candidates,
    Map<String, List<VelocitySnapshot>> snapshots =
        const <String, List<VelocitySnapshot>>{},
    Set<String> nativeHotThreadIds = const <String>{},
    bool useLlm = true,
    bool force = false,
    LlmCancelToken? cancelToken,
  }) async {
    final now = _clock();
    if (!force) {
      final cached = await store.loadLatest(siteId, boardScope);
      if (cached != null &&
          now.difference(cached.generatedAt) <= cacheTtl &&
          (!useLlm || cached.isLlmEnriched)) {
        return cached;
      }
    }

    final trade = extension ?? TradeExtension(siteBoardCatalog(siteId));
    final scope = BoardScope.decode(boardScope);
    final localTop = rankLocally(
      extension: trade,
      candidates: candidates.where((t) => scope.includes(t.boardId)).toList(),
      snapshots: snapshots,
      nativeHotThreadIds: nativeHotThreadIds,
      limit: 30,
    );

    if (!useLlm || provider == null || model == null || localTop.isEmpty) {
      final radar = StoredHotRadar(
        siteId: siteId,
        boardScope: boardScope,
        generatedAt: now,
        items: localTop,
      );
      await store.save(radar);
      return radar;
    }

    await _checkBudgets();

    final promptBody = StringBuffer();
    for (var i = 0; i < localTop.length; i++) {
      final item = localTop[i];
      final boardLabel = trade.catalog.label(item.boardId);
      final price = item.tradePriceText != null
          ? ' ${item.tradePriceText}'
          : '';
      promptBody.writeln(
        '[T${i + 1}] [$boardLabel] ${item.title}$price '
        '(回复:${item.replyCount}, 增速:+${item.repliesPerHour}/h)',
      );
    }

    final messages = <LlmMessage>[
      const LlmMessage.system(
        '你是社区编辑部主编。请从候选热帖中精选最值得阅读的 10–15 条，'
        '按话题归类（如：数码硬件、生活消费、职场理财、时事热点），为每条写一句精炼有判断力的中文推荐语（15–32字）。\n'
        '严格返回 JSON 对象，不要包裹额外解释：\n'
        '{"items":[{"id":"T1","cluster":"数码硬件","pitch":"一句话推荐语"}]}',
      ),
      LlmMessage.user(promptBody.toString()),
    ];

    final estimatedPrompt = const TokenEstimator().estimateMessages(messages);
    final response = await provider!.chat(
      messages,
      opts: LlmOptions(
        responseFormat: const LlmResponseFormat.jsonObject(),
        model: model,
        maxTokens: budget.maxOutputTokens,
      ),
      cancelToken: cancelToken,
    );

    final actualUsage =
        response.usage ??
        LlmUsage(
          promptTokens: estimatedPrompt,
          completionTokens: const TokenEstimator().estimateText(response.text),
        );
    await usageLedger?.record(
      UsageRecord(
        timestamp: now,
        siteId: siteId,
        provider: provider!.id,
        model: model!,
        feature: AiFeature.hotRadar,
        estimatedPromptTokens: estimatedPrompt,
        promptTokens: actualUsage.promptTokens,
        completionTokens: actualUsage.completionTokens,
        cachedTokens: actualUsage.cachedTokens,
        estimatedCost: budget.estimateCost(actualUsage),
      ),
    );

    if (response.finishReason == 'length') {
      throw LlmOutputLimitException(budget.maxOutputTokens);
    }
    final enriched = _mergeLlmEnrichment(localTop, response.text);
    final radar = StoredHotRadar(
      siteId: siteId,
      boardScope: boardScope,
      generatedAt: now,
      items: enriched,
      model: model,
    );
    await store.save(radar);
    return radar;
  }

  List<HotRadarItem> _mergeLlmEnrichment(
    List<HotRadarItem> localTop,
    String rawText,
  ) {
    final annotations = _parseAnnotations(rawText);
    if (annotations.isEmpty) return localTop;

    final byTag = <String, HotRadarItem>{
      for (var i = 0; i < localTop.length; i++) 'T${i + 1}': localTop[i],
    };

    final prioritized = <HotRadarItem>[];
    final used = <String>{};
    for (final note in annotations) {
      final base = byTag[note.tag];
      if (base == null || !used.add(base.threadId)) continue;
      prioritized.add(
        HotRadarItem(
          threadId: base.threadId,
          boardId: base.boardId,
          title: base.title,
          authorName: base.authorName,
          replyCount: base.replyCount,
          viewCount: base.viewCount,
          score: base.score,
          repliesPerHour: base.repliesPerHour,
          cluster: note.cluster,
          editorialPitch: note.pitch,
          tradePriceText: base.tradePriceText,
        ),
      );
    }
    for (final item in localTop) {
      if (used.add(item.threadId)) {
        prioritized.add(item);
      }
    }
    return prioritized;
  }

  List<({String tag, String cluster, String pitch})> _parseAnnotations(
    String raw,
  ) {
    final start = raw.indexOf('[');
    final end = raw.lastIndexOf(']');
    if (start < 0 || end <= start) return const [];
    try {
      final decoded = jsonDecode(raw.substring(start, end + 1));
      if (decoded is! List<Object?>) return const [];
      final out = <({String tag, String cluster, String pitch})>[];
      for (final entry in decoded) {
        if (entry is! Map<String, Object?>) continue;
        final id = entry['id']?.toString().trim() ?? '';
        final cluster = entry['cluster']?.toString().trim() ?? '';
        final pitch = entry['pitch']?.toString().trim() ?? '';
        if (id.isNotEmpty && pitch.isNotEmpty) {
          out.add((
            tag: id.replaceAll('[', '').replaceAll(']', ''),
            cluster: cluster.isEmpty ? '热议' : cluster,
            pitch: pitch,
          ));
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<void> _checkBudgets() async {
    final ledger = usageLedger;
    if (ledger == null) return;
    final now = _clock();
    if (budget.dailyTokenLimit > 0) {
      final start = DateTime.utc(now.year, now.month, now.day);
      final used = await ledger.sumRange(
        start,
        start.add(const Duration(days: 1)),
      );
      if (used.totalTokens >= budget.dailyTokenLimit) {
        throw LlmBudgetExceededException(
          '今日 Token 用量已达上限（${used.totalTokens} / ${budget.dailyTokenLimit}）',
        );
      }
    }
  }
}
