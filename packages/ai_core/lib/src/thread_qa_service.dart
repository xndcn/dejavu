import 'package:forum_core/forum_core.dart';

import 'llm_provider.dart';
import 'post_compressor.dart';
import 'stores.dart';
import 'token_estimator.dart';

/// Single completed turn in an interactive "Ask This Thread" (`追问本帖`) conversation.
final class ThreadQaTurn {
  const ThreadQaTurn({
    required this.question,
    required this.answer,
    this.usage,
    this.focusedFloor,
  });

  final String question;
  final String answer;
  final LlmUsage? usage;
  final int? focusedFloor;
}

/// Output of a single grounded Q&A request with persistent `[n] -> postId` mapping.
final class ThreadQaResult {
  ThreadQaResult({
    required this.answer,
    required Map<int, String> postIdsBySequence,
    required this.usage,
    this.truncatedContext = false,
  }) : postIdsBySequence = Map<int, String>.unmodifiable(postIdsBySequence);

  final String answer;
  final Map<int, String> postIdsBySequence;
  final LlmUsage usage;
  final bool truncatedContext;
}

/// Interactive grounded Q&A service ("追问本帖") over a forum thread's posts.
/// - Anchors every factual claim with clickable `[n]` floor citations
/// - Supports multi-turn follow-ups and floor-focused questions
/// - Enforces daily/monthly token budgets and logs usage under [AiFeature.threadQa]
/// - Safely trims ultra-long threads to OP + most recent dense floors within budget
class ThreadQaService {
  ThreadQaService({
    required this.provider,
    required this.usageLedger,
    required this.model,
    this.budget = const AiBudgetConfig(),
    DateTime Function()? clock,
  }) : _clock = clock ?? _defaultClock;

  static DateTime _defaultClock() => DateTime.now().toUtc();

  final LlmProvider provider;
  final UsageLedger usageLedger;
  final String model;
  final AiBudgetConfig budget;
  final DateTime Function() _clock;

  /// Context-aware starter questions tailored to Discovery vs Buy & Sell.
  static List<String> suggestedQuestions({required String boardId}) {
    if (boardId == '6' || boardId == '63') {
      return const <String>[
        '回复里有没有谈价、降价或补充瑕疵说明？',
        '这个标价和成色在同类商品里值不值得入手？',
        '目前物品是在售、已预订还是已出？',
      ];
    }
    return const <String>[
      '谁提出了最有价值的反对意见或反例？',
      '楼里具体推荐了哪些型号、方案或工具？',
      '楼主后续有补充进展或最终结论吗？',
    ];
  }

  Future<ThreadQaResult> ask({
    required String siteId,
    required String threadTitle,
    required List<Post> posts,
    required String question,
    List<ThreadQaTurn> history = const <ThreadQaTurn>[],
    String? focusedPostId,
    void Function(String delta)? onTextDelta,
    LlmCancelToken? cancelToken,
  }) async {
    final trimmedQ = question.trim();
    if (trimmedQ.isEmpty) {
      throw ArgumentError.value(question, 'question', 'must not be empty');
    }
    if (posts.isEmpty) {
      throw ArgumentError.value(posts, 'posts', 'must not be empty');
    }

    await _checkBudgets();

    final compressed = PostCompressor.compress(posts);
    final calibration = await usageLedger.calibrationFactor(provider.id, model);
    final estimator = TokenEstimator(calibrationFactor: calibration);
    final inputBudget = TokenEstimator.availableInputBudget(
      contextWindow: budget.contextWindow,
      maxOutputTokens: budget.maxOutputTokens,
    );

    final (:body, :truncated) = _fitUnitsToBudget(
      units: compressed.units,
      focusedPostId: focusedPostId,
      estimator: estimator,
      maxThreadTokens: (inputBudget * 0.72).floor().clamp(1200, inputBudget),
    );

    final focusedSeq = focusedPostId == null
        ? null
        : compressed.postIdsBySequence.entries
              .where((e) => e.value == focusedPostId)
              .map((e) => e.key)
              .firstOrNull;

    final messages = <LlmMessage>[
      const LlmMessage.system(
        '你是 4D4Y 论坛的精准阅读研究助手。请严格基于下方提供的帖子楼层内容用简体中文回答用户追问：\n'
        '1. 每一个事实、观点或细节必须用 [n] 标注对应来源编号（严格使用原文中的 [n] 编号，禁止编造编号）；\n'
        '2. 如果帖子中确实没有提及相关内容，请直接坦诚说明「本帖目前未提及」；\n'
        '3. 回答精炼、结构清晰，优先用短段落或要点列表呈现，不要寒暄。',
      ),
      LlmMessage.user(
        '帖子标题：$threadTitle\n'
        '${truncated ? '（注：原帖较长，已保留首楼及关键近期楼层）\n' : ''}\n'
        '$body',
      ),
      for (final turn in history.take(6)) ...<LlmMessage>[
        LlmMessage.user(turn.question),
        LlmMessage.assistant(turn.answer),
      ],
      LlmMessage.user(
        focusedSeq != null ? '（重点参考 [$focusedSeq] 楼）$trimmedQ' : trimmedQ,
      ),
    ];

    final estimatedPrompt = estimator.estimateMessages(messages);
    final buffer = StringBuffer();
    LlmUsage? reportedUsage;

    try {
      await for (final chunk in provider.stream(
        messages,
        opts: LlmOptions(model: model, maxTokens: budget.maxOutputTokens),
        cancelToken: cancelToken,
      )) {
        if (chunk.text.isNotEmpty) {
          buffer.write(chunk.text);
          onTextDelta?.call(chunk.text);
        }
        if (chunk.usage != null) reportedUsage = chunk.usage;
      }
    } finally {
      final textSoFar = buffer.toString();
      final actualUsage =
          reportedUsage ??
          LlmUsage(
            promptTokens: estimatedPrompt,
            completionTokens: const TokenEstimator().estimateText(textSoFar),
          );
      await usageLedger.record(
        UsageRecord(
          timestamp: _clock(),
          siteId: siteId,
          provider: provider.id,
          model: model,
          feature: AiFeature.threadQa,
          estimatedPromptTokens: estimatedPrompt,
          promptTokens: actualUsage.promptTokens,
          completionTokens: actualUsage.completionTokens,
          cachedTokens: actualUsage.cachedTokens,
          estimatedCost: budget.estimateCost(actualUsage),
        ),
      );
    }

    final finalUsage =
        reportedUsage ??
        LlmUsage(
          promptTokens: estimatedPrompt,
          completionTokens: const TokenEstimator().estimateText(
            buffer.toString(),
          ),
        );

    return ThreadQaResult(
      answer: buffer.toString().trim(),
      postIdsBySequence: compressed.postIdsBySequence,
      usage: finalUsage,
      truncatedContext: truncated,
    );
  }

  ({String body, bool truncated}) _fitUnitsToBudget({
    required List<CompressedPostUnit> units,
    required String? focusedPostId,
    required TokenEstimator estimator,
    required int maxThreadTokens,
  }) {
    final full = units.map((u) => u.text).join('\n\n');
    if (estimator.estimateText(full) <= maxThreadTokens) {
      return (body: full, truncated: false);
    }

    // Keep OP (index 0) + focused post (if any) + as many recent floors as fit.
    final selectedIndices = <int>{0};
    var usedTokens = estimator.estimateText(units.first.text);

    if (focusedPostId != null) {
      final focusIdx = units.indexWhere((u) => u.postId == focusedPostId);
      if (focusIdx > 0) {
        final cost = estimator.estimateText(units[focusIdx].text);
        if (usedTokens + cost <= maxThreadTokens) {
          selectedIndices.add(focusIdx);
          usedTokens += cost;
        }
      }
    }

    for (var i = units.length - 1; i > 0; i--) {
      if (selectedIndices.contains(i)) continue;
      final cost = estimator.estimateText(units[i].text);
      if (usedTokens + cost > maxThreadTokens) break;
      selectedIndices.add(i);
      usedTokens += cost;
    }

    final sorted = selectedIndices.toList()..sort();
    final body = sorted.map((i) => units[i].text).join('\n\n');
    return (body: body, truncated: sorted.length < units.length);
  }

  Future<void> _checkBudgets() async {
    final now = _clock();
    if (budget.dailyTokenLimit > 0) {
      final dayStart = DateTime.utc(now.year, now.month, now.day);
      final dayUsage = await usageLedger.sumRange(
        dayStart,
        dayStart.add(const Duration(days: 1)),
      );
      if (dayUsage.totalTokens >= budget.dailyTokenLimit) {
        throw LlmBudgetExceededException(
          '今日 Token 用量已达上限（${dayUsage.totalTokens} / ${budget.dailyTokenLimit}）',
        );
      }
    }
    if (budget.monthlyTokenLimit > 0) {
      final monthStart = DateTime.utc(now.year, now.month, 1);
      final nextMonth = DateTime.utc(now.year, now.month + 1, 1);
      final monthUsage = await usageLedger.sumRange(monthStart, nextMonth);
      if (monthUsage.totalTokens >= budget.monthlyTokenLimit) {
        throw LlmBudgetExceededException(
          '本月 Token 用量已达上限（${monthUsage.totalTokens} / ${budget.monthlyTokenLimit}）',
        );
      }
    }
  }
}
