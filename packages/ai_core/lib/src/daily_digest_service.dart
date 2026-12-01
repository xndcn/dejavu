import 'package:forum_core/forum_core.dart';

import 'llm_provider.dart';
import 'stores.dart';
import 'token_estimator.dart';

/// Generates an editorial Daily Broadsheet from the selected boards.
class DailyDigestService {
  DailyDigestService({
    required this.provider,
    required this.store,
    required this.usageLedger,
    required this.model,
    this.budget = const AiBudgetConfig(),
    DateTime Function()? clock,
  }) : _clock = clock ?? _defaultClock;

  static DateTime _defaultClock() => DateTime.now().toUtc();

  final LlmProvider provider;
  final DailyDigestStore store;
  final UsageLedger usageLedger;
  final String model;
  final AiBudgetConfig budget;
  final DateTime Function() _clock;

  static String formatDateKey(DateTime dt) {
    final local = dt.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<StoredDailyDigest?> loadForDate(
    String siteId,
    String dateKey, {
    String boardScope = 'all',
  }) => store.load(siteId, dateKey, boardScope);

  Future<StoredDailyDigest> generate({
    required String siteId,
    required List<ThreadSummary> threads,
    TradeExtension? extension,
    String? dateKey,
    String boardScope = 'all',
    Map<String, String> opSnippetsByThreadId = const <String, String>{},
    bool force = false,
    void Function(String delta)? onTextDelta,
    LlmCancelToken? cancelToken,
  }) async {
    final now = _clock();
    final key = dateKey ?? formatDateKey(now);
    final trade = extension ?? TradeExtension(siteBoardCatalog(siteId));

    if (!force) {
      final cached = await store.load(siteId, key, boardScope);
      if (cached != null) return cached;
    }

    final filtered = <ThreadSummary>[];
    final scope = BoardScope.decode(boardScope);
    final seen = <String>{};
    for (final t in threads) {
      if (!scope.includes(t.boardId) || t.isSticky || !seen.add(t.id)) continue;
      filtered.add(t);
    }
    if (filtered.isEmpty) {
      throw ArgumentError.value(threads, 'threads', 'no non-sticky threads');
    }

    // Rank by replyCount desc, take up to 120 threads (low token footprint ~2k-4k).
    filtered.sort((a, b) => b.replyCount.compareTo(a.replyCount));
    final selected = filtered.length > 120
        ? filtered.sublist(0, 120)
        : filtered;

    await _checkBudgets();

    final tagToThread = <String, ThreadSummary>{};
    final sections = <String, StringBuffer>{};

    for (var i = 0; i < selected.length; i++) {
      final t = selected[i];
      final tag = 'T${i + 1}';
      tagToThread[tag] = t;

      final price = trade.applies(t.boardId) && t.tradeSignal?.priceText != null
          ? ' ${t.tradeSignal!.priceText}'
          : '';
      final line =
          '[$tag] ${t.title}$price (回复:${t.replyCount}, 浏览:${t.viewCount})';
      final snippet = opSnippetsByThreadId[t.id];
      final target = sections.putIfAbsent(t.boardId, StringBuffer.new);
      target.writeln(line);
      if (snippet != null && snippet.trim().isNotEmpty) {
        final trimmed = snippet.trim();
        final compact = trimmed.length > 140
            ? '${trimmed.substring(0, 140)}…'
            : trimmed;
        target.writeln('  首楼摘录：$compact');
      }
    }

    final userPrompt = StringBuffer('日期：$key');
    for (final entry in sections.entries) {
      userPrompt.writeln('\n=== ${trade.catalog.label(entry.key)} ===');
      userPrompt.write(entry.value);
    }
    final messages = <LlmMessage>[
      LlmMessage.system(
        '你是社区精装电子早报主编，风格克制、敏锐、高信息密度。用简体中文撰写以下栏目。\n'
        '## 今日头条\n精选 3–5 条，用两句编辑点评交代讨论焦点与社区情绪，标注 [T编号]。\n'
        '## 讨论风向\n按话题归类当日讨论，关注值得阅读的冷门帖，附上 [T编号]。\n'
        '${selected.any((t) => trade.applies(t.boardId)) ? '有交易材料时可附行情观察，并注明来源。' : ''}',
      ),
      LlmMessage.user(userPrompt.toString()),
    ];

    final estimatedPrompt = const TokenEstimator().estimateMessages(messages);
    final buffer = StringBuffer();
    LlmUsage? reportedUsage;

    try {
      await for (final chunk in provider.stream(
        messages,
        opts: LlmOptions(
          model: model,
          maxTokens: budget.maxOutputTokens < 1200
              ? 1200
              : budget.maxOutputTokens,
        ),
        cancelToken: cancelToken,
      )) {
        if (chunk.text.isNotEmpty) {
          buffer.write(chunk.text);
          onTextDelta?.call(chunk.text);
        }
        if (chunk.usage != null) reportedUsage = chunk.usage;
      }
    } finally {
      final text = buffer.toString();
      final actualUsage =
          reportedUsage ??
          LlmUsage(
            promptTokens: estimatedPrompt,
            completionTokens: const TokenEstimator().estimateText(text),
          );
      await usageLedger.record(
        UsageRecord(
          timestamp: now,
          siteId: siteId,
          provider: provider.id,
          model: model,
          feature: AiFeature.dailyDigest,
          estimatedPromptTokens: estimatedPrompt,
          promptTokens: actualUsage.promptTokens,
          completionTokens: actualUsage.completionTokens,
          cachedTokens: actualUsage.cachedTokens,
          estimatedCost: budget.estimateCost(actualUsage),
        ),
      );
    }

    final markdown = buffer.toString().trim();
    final highlights = extractHighlights(
      markdown,
      tagToThread,
      extension: trade,
    );
    final digest = StoredDailyDigest(
      siteId: siteId,
      dateKey: key,
      boardScope: boardScope,
      digestMd: markdown,
      highlights: highlights,
      coveredThreadCount: selected.length,
      model: model,
      createdAt: now,
    );
    await store.save(digest);
    return digest;
  }

  /// Extracts clickable structured [DigestHighlight] cards from `[T#]` bullet lines.
  static List<DigestHighlight> extractHighlights(
    String markdown,
    Map<String, ThreadSummary> tagToThread, {
    TradeExtension? extension,
  }) {
    final highlights = <DigestHighlight>[];
    final seenThreads = <String>{};
    final tagPattern = RegExp(r'\[(T\d+)\]');

    var idx = 1;
    for (final rawLine in markdown.split('\n')) {
      final line = rawLine.trim();
      if (!line.startsWith('-') && !line.startsWith('*')) continue;
      final match = tagPattern.firstMatch(line);
      if (match == null) continue;
      final tag = match.group(1)!;
      final thread = tagToThread[tag];
      if (thread == null || !seenThreads.add(thread.id)) continue;

      final cleaned = line
          .replaceFirst(RegExp(r'^[-*]\s*'), '')
          .replaceAll('**', '')
          .replaceAll('[$tag]', '')
          .trim();
      final colonIdx = cleaned.indexOf('：');
      final asciiColonIdx = cleaned.indexOf(':');
      final splitAt = colonIdx > 0
          ? colonIdx
          : (asciiColonIdx > 0 ? asciiColonIdx : -1);

      final headline = splitAt > 0
          ? cleaned.substring(0, splitAt).trim()
          : thread.title;
      final takeaway = splitAt > 0
          ? cleaned.substring(splitAt + 1).trim()
          : cleaned;

      highlights.add(
        DigestHighlight(
          index: idx++,
          threadId: thread.id,
          boardId: thread.boardId,
          title: thread.title,
          headline: headline.isEmpty ? thread.title : headline,
          takeaway: takeaway,
          replyCount: thread.replyCount,
          priceText: extension?.applies(thread.boardId) == false
              ? null
              : thread.tradeSignal?.priceText,
        ),
      );
    }
    return highlights;
  }

  Future<void> _checkBudgets() async {
    final now = _clock();
    if (budget.dailyTokenLimit > 0) {
      final start = DateTime.utc(now.year, now.month, now.day);
      final used = await usageLedger.sumRange(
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
