import 'package:forum_core/forum_core.dart';

import 'llm_provider.dart';
import 'post_compressor.dart';
import 'stores.dart';
import 'token_estimator.dart';

enum SummaryNotice {
  truncated,
  usageEstimated,
  suggestSmallerContext,
  largeInputWarning,
}

final class ThreadSummaryResult {
  ThreadSummaryResult({
    required this.summary,
    required this.usage,
    required this.fromCache,
    Set<SummaryNotice> notices = const <SummaryNotice>{},
  }) : notices = Set<SummaryNotice>.unmodifiable(notices);

  final StoredSummary summary;
  final LlmUsage usage;
  final bool fromCache;
  final Set<SummaryNotice> notices;
}

/// Orchestrates single-pass, chunked hierarchical Map-Reduce, and incremental
/// thread summaries with budget enforcement and persistent `[n]` floor maps.
class ThreadSummaryService {
  ThreadSummaryService({
    required this.provider,
    required this.summaryStore,
    required this.usageLedger,
    required this.model,
    this.budget = const AiBudgetConfig(),
    DateTime Function()? clock,
  }) : _clock = clock ?? _defaultClock;

  static const int currentPromptVersion = 2;
  static const int maxMergeDepth = 32;
  static DateTime _defaultClock() => DateTime.now().toUtc();

  final LlmProvider provider;
  final SummaryStore summaryStore;
  final UsageLedger usageLedger;
  final String model;
  final AiBudgetConfig budget;
  final DateTime Function() _clock;

  Future<StoredSummary?> loadCached(String siteId, String threadId) =>
      summaryStore.load(siteId, threadId);

  Future<ThreadSummaryResult> summarize({
    required String siteId,
    required String threadId,
    required String threadTitle,
    required List<Post> posts,
    SummaryMode mode = SummaryMode.standard,
    bool forceRegenerate = false,
    void Function(String delta)? onTextDelta,
    void Function(String stage)? onStageChange,
    LlmCancelToken? cancelToken,
  }) async {
    if (posts.isEmpty) {
      throw ArgumentError.value(posts, 'posts', 'must not be empty');
    }

    final existing = await summaryStore.load(siteId, threadId);
    final highestSortKey = posts.last.sortKey;

    final canReuseExact =
        !forceRegenerate &&
        existing != null &&
        existing.model == model &&
        existing.promptVersion == currentPromptVersion &&
        existing.mode == mode &&
        existing.postIdsBySequence.isNotEmpty &&
        highestSortKey <= existing.coveredUntilSortKey;

    if (canReuseExact) {
      return ThreadSummaryResult(
        summary: existing,
        usage: const LlmUsage(promptTokens: 0, completionTokens: 0),
        fromCache: true,
      );
    }

    final canIncremental =
        !forceRegenerate &&
        existing != null &&
        existing.model == model &&
        existing.promptVersion == currentPromptVersion &&
        existing.mode == mode &&
        existing.postIdsBySequence.isNotEmpty &&
        highestSortKey > existing.coveredUntilSortKey;

    final calibration = await usageLedger.calibrationFactor(provider.id, model);
    final estimator = TokenEstimator(calibrationFactor: calibration);
    final inputBudget = TokenEstimator.availableInputBudget(
      contextWindow: budget.contextWindow,
      maxOutputTokens: budget.maxOutputTokens,
    );

    final notices = <SummaryNotice>{};
    var aggregatedUsage = const LlmUsage(promptTokens: 0, completionTokens: 0);

    final CompressedThread compressed;
    final String? previousSummaryMd;
    final int coveredPostCount;

    if (canIncremental) {
      final newPosts = posts
          .where((p) => p.sortKey > existing.coveredUntilSortKey)
          .toList();
      final existingSeqByPostId = <String, int>{
        for (final entry in existing.postIdsBySequence.entries)
          entry.value: entry.key,
      };
      compressed = PostCompressor.compress(
        newPosts,
        startingSequence: existing.coveredPostCount + 1,
        existingSeqByPostId: existingSeqByPostId,
      );
      previousSummaryMd = existing.summaryMd;
      coveredPostCount = existing.coveredPostCount + newPosts.length;
    } else {
      compressed = PostCompressor.compress(posts);
      previousSummaryMd = null;
      coveredPostCount = posts.length;
    }

    final singleMessages = _buildSingleMessages(
      title: threadTitle,
      body: compressed.joinUnits(),
      mode: mode,
      previousSummary: previousSummaryMd,
      previousCount: existing?.coveredPostCount ?? 0,
    );
    final estimatedSingle = estimator.estimateMessages(singleMessages);
    if (estimatedSingle > 20000) {
      notices.add(SummaryNotice.largeInputWarning);
    }

    late final String finalMarkdown;
    late final String? finishReason;

    if (estimatedSingle <= inputBudget) {
      try {
        onStageChange?.call(canIncremental ? '正在增量更新总结…' : '正在生成总结…');
        final res = await _runStreamed(
          singleMessages,
          estimatedPrompt: estimatedSingle,
          onDelta: onTextDelta,
          cancelToken: cancelToken,
          notices: notices,
        );
        aggregatedUsage = aggregatedUsage + res.usage;
        finalMarkdown = res.text.trim();
        finishReason = res.finishReason;
      } on LlmContextOverflow {
        notices.add(SummaryNotice.suggestSmallerContext);
        final chunked = await _runChunked(
          title: threadTitle,
          units: compressed.units,
          mode: mode,
          previousSummary: previousSummaryMd,
          estimator: estimator,
          inputBudget: (inputBudget * 0.75).floor(),
          onDelta: onTextDelta,
          onStageChange: onStageChange,
          cancelToken: cancelToken,
          notices: notices,
        );
        aggregatedUsage = aggregatedUsage + chunked.usage;
        finalMarkdown = chunked.text.trim();
        finishReason = chunked.finishReason;
      }
    } else {
      final chunked = await _runChunked(
        title: threadTitle,
        units: compressed.units,
        mode: mode,
        previousSummary: previousSummaryMd,
        estimator: estimator,
        inputBudget: inputBudget,
        onDelta: onTextDelta,
        onStageChange: onStageChange,
        cancelToken: cancelToken,
        notices: notices,
      );
      aggregatedUsage = aggregatedUsage + chunked.usage;
      finalMarkdown = chunked.text.trim();
      finishReason = chunked.finishReason;
    }

    if (finishReason == 'length') {
      notices.add(SummaryNotice.truncated);
    }

    final stored = StoredSummary(
      siteId: siteId,
      threadId: threadId,
      coveredUntilSortKey: highestSortKey,
      coveredPostCount: coveredPostCount,
      summaryMd: finalMarkdown,
      postIdsBySequence: compressed.postIdsBySequence,
      mode: mode,
      model: model,
      promptVersion: currentPromptVersion,
      createdAt: _clock(),
    );
    await summaryStore.save(stored);

    return ThreadSummaryResult(
      summary: stored,
      usage: aggregatedUsage,
      fromCache: false,
      notices: notices,
    );
  }

  Future<({String text, LlmUsage usage, String? finishReason})> _runChunked({
    required String title,
    required List<CompressedPostUnit> units,
    required SummaryMode mode,
    required String? previousSummary,
    required TokenEstimator estimator,
    required int inputBudget,
    required void Function(String delta)? onDelta,
    required void Function(String stage)? onStageChange,
    required LlmCancelToken? cancelToken,
    required Set<SummaryNotice> notices,
  }) async {
    final chunks = _partitionUnits(
      title: title,
      units: units,
      estimator: estimator,
      inputBudget: inputBudget,
    );

    var totalUsage = const LlmUsage(promptTokens: 0, completionTokens: 0);
    final partials = <String>[];
    if (previousSummary != null && previousSummary.isNotEmpty) {
      partials.add('【已有前期总结】\n$previousSummary');
    }

    for (var i = 0; i < chunks.length; i++) {
      onStageChange?.call('正在分析第 ${i + 1}/${chunks.length} 段…');
      final messages = _buildChunkMessages(
        title: title,
        chunkBody: chunks[i],
        chunkIndex: i + 1,
        chunkCount: chunks.length,
        mode: mode,
      );
      final est = estimator.estimateMessages(messages);
      final res = await _runStreamed(
        messages,
        estimatedPrompt: est,
        onDelta:
            null, // Intermediate chunks do not stream raw output into final panel.
        cancelToken: cancelToken,
        notices: notices,
      );
      totalUsage = totalUsage + res.usage;
      if (res.finishReason == 'length') {
        throw const LlmOtherException('分段摘要被截断，请适当调大最大输出上限');
      }
      partials.add(res.text.trim());
    }

    // Hierarchical merge up to maxMergeDepth.
    var level = partials;
    var depth = 0;
    while (level.length > 1) {
      depth++;
      if (depth > maxMergeDepth) {
        throw const LlmOtherException('合并层级超过上限');
      }
      final combined = level.join('\n\n---\n\n');
      final finalMessages = _buildMergeMessages(
        title: title,
        partialsBody: combined,
        mode: mode,
        isFinal: true,
      );
      final est = estimator.estimateMessages(finalMessages);
      if (est <= inputBudget) {
        onStageChange?.call('正在合并最终总结…');
        final res = await _runStreamed(
          finalMessages,
          estimatedPrompt: est,
          onDelta: onDelta,
          cancelToken: cancelToken,
          notices: notices,
        );
        totalUsage = totalUsage + res.usage;
        return (
          text: res.text,
          usage: totalUsage,
          finishReason: res.finishReason,
        );
      }

      // Greedy intermediate grouping.
      final nextLevel = <String>[];
      var currentGroup = <String>[];
      for (final part in level) {
        final candidate = <String>[...currentGroup, part];
        final testMsg = _buildMergeMessages(
          title: title,
          partialsBody: candidate.join('\n\n---\n\n'),
          mode: mode,
          isFinal: false,
        );
        if (currentGroup.isNotEmpty &&
            estimator.estimateMessages(testMsg) > inputBudget) {
          onStageChange?.call('正在压缩中间摘要（第 $depth 层）…');
          final groupMsg = _buildMergeMessages(
            title: title,
            partialsBody: currentGroup.join('\n\n---\n\n'),
            mode: mode,
            isFinal: false,
          );
          final res = await _runStreamed(
            groupMsg,
            estimatedPrompt: estimator.estimateMessages(groupMsg),
            onDelta: null,
            cancelToken: cancelToken,
            notices: notices,
          );
          totalUsage = totalUsage + res.usage;
          nextLevel.add(res.text.trim());
          currentGroup = <String>[part];
        } else {
          currentGroup.add(part);
        }
      }
      if (currentGroup.isNotEmpty) {
        final groupMsg = _buildMergeMessages(
          title: title,
          partialsBody: currentGroup.join('\n\n---\n\n'),
          mode: mode,
          isFinal: false,
        );
        final res = await _runStreamed(
          groupMsg,
          estimatedPrompt: estimator.estimateMessages(groupMsg),
          onDelta: null,
          cancelToken: cancelToken,
          notices: notices,
        );
        totalUsage = totalUsage + res.usage;
        nextLevel.add(res.text.trim());
      }
      level = nextLevel;
    }

    // Single chunk case reached after fallback.
    onStageChange?.call('正在整理最终总结…');
    final finalMsg = _buildMergeMessages(
      title: title,
      partialsBody: level.single,
      mode: mode,
      isFinal: true,
    );
    final res = await _runStreamed(
      finalMsg,
      estimatedPrompt: estimator.estimateMessages(finalMsg),
      onDelta: onDelta,
      cancelToken: cancelToken,
      notices: notices,
    );
    totalUsage = totalUsage + res.usage;
    return (text: res.text, usage: totalUsage, finishReason: res.finishReason);
  }

  List<String> _partitionUnits({
    required String title,
    required List<CompressedPostUnit> units,
    required TokenEstimator estimator,
    required int inputBudget,
  }) {
    final chunks = <String>[];
    final current = <String>[];

    for (final unit in units) {
      final singleTest = _buildChunkMessages(
        title: title,
        chunkBody: unit.text,
        chunkIndex: 1,
        chunkCount: 2,
        mode: SummaryMode.standard,
      );
      if (estimator.estimateMessages(singleTest) > inputBudget) {
        throw ArgumentError('单楼内容超出当前模型上下文窗口预算');
      }
      final candidate = <String>[...current, unit.text].join('\n\n');
      final testMsg = _buildChunkMessages(
        title: title,
        chunkBody: candidate,
        chunkIndex: 1,
        chunkCount: 2,
        mode: SummaryMode.standard,
      );
      if (current.isNotEmpty &&
          estimator.estimateMessages(testMsg) > inputBudget) {
        chunks.add(current.join('\n\n'));
        current
          ..clear()
          ..add(unit.text);
      } else {
        current.add(unit.text);
      }
    }
    if (current.isNotEmpty) {
      chunks.add(current.join('\n\n'));
    }
    return chunks;
  }

  Future<({String text, LlmUsage usage, String? finishReason})> _runStreamed(
    List<LlmMessage> messages, {
    required int estimatedPrompt,
    required void Function(String delta)? onDelta,
    required LlmCancelToken? cancelToken,
    required Set<SummaryNotice> notices,
  }) async {
    await _checkBudgets();
    final buffer = StringBuffer();
    LlmUsage? reportedUsage;
    String? finishReason;

    try {
      await for (final chunk in provider.stream(
        messages,
        opts: LlmOptions(model: model, maxTokens: budget.maxOutputTokens),
        cancelToken: cancelToken,
      )) {
        if (chunk.text.isNotEmpty) {
          buffer.write(chunk.text);
          onDelta?.call(chunk.text);
        }
        if (chunk.usage != null) reportedUsage = chunk.usage;
        if (chunk.finishReason != null) finishReason = chunk.finishReason;
      }
    } finally {
      final textSoFar = buffer.toString();
      final actualUsage =
          reportedUsage ??
          LlmUsage(
            promptTokens: estimatedPrompt,
            completionTokens: const TokenEstimator().estimateText(textSoFar),
          );
      if (reportedUsage == null) {
        notices.add(SummaryNotice.usageEstimated);
      }
      await usageLedger.record(
        UsageRecord(
          timestamp: _clock(),
          provider: provider.id,
          model: model,
          feature: AiFeature.threadSummary,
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
    return (
      text: buffer.toString(),
      usage: finalUsage,
      finishReason: finishReason,
    );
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

  List<LlmMessage> _buildSingleMessages({
    required String title,
    required String body,
    required SummaryMode mode,
    String? previousSummary,
    int previousCount = 0,
  }) {
    final sys = _systemPrompt(mode);
    if (previousSummary != null && previousSummary.isNotEmpty) {
      return <LlmMessage>[
        LlmMessage.system(sys),
        LlmMessage.user(
          '帖子标题：$title\n\n'
          '已有总结（已覆盖前 $previousCount 楼）：\n$previousSummary\n\n'
          '新增楼层：\n$body\n\n'
          '请在已有总结基础上融合新增楼层，严格按既定小节输出完整的新总结，并保留准确的 [n] 来源编号。',
        ),
      ];
    }
    return <LlmMessage>[
      LlmMessage.system(sys),
      LlmMessage.user('帖子标题：$title\n\n$body'),
    ];
  }

  List<LlmMessage> _buildChunkMessages({
    required String title,
    required String chunkBody,
    required int chunkIndex,
    required int chunkCount,
    required SummaryMode mode,
  }) {
    return <LlmMessage>[
      LlmMessage.system(
        '你是专业论坛编辑助手。请提炼这一片段中的关键事实、观点与争议，保留每条来源的 [n] 编号。'
        '${mode == SummaryMode.trade ? '重点保留价格、成色、配件、交易方式与是否已出信息。' : ''}',
      ),
      LlmMessage.user('帖子标题：$title（第 $chunkIndex/$chunkCount 段）\n\n$chunkBody'),
    ];
  }

  List<LlmMessage> _buildMergeMessages({
    required String title,
    required String partialsBody,
    required SummaryMode mode,
    required bool isFinal,
  }) {
    final sys = isFinal
        ? _systemPrompt(mode)
        : '你是论坛编辑助手。请将多段分段摘要合并为更精炼的中间摘要，严禁丢失 [n] 来源编号。';
    return <LlmMessage>[
      LlmMessage.system(sys),
      LlmMessage.user('帖子标题：$title\n\n以下是各段要点：\n\n$partialsBody'),
    ];
  }

  /// Extracts a clean 1–2 sentence lead preview from structured Markdown for
  /// progressive-disclosure inline brief cards in the reading canvas.
  static String extractLeadBrief(String summaryMd, {int maxChars = 150}) {
    final lines = summaryMd.split('\n');
    final buf = StringBuffer();
    for (final raw in lines) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final cleaned = line
          .replaceFirst(RegExp(r'^[-*]\s+'), '')
          .replaceAll('**', '')
          .replaceAll('`', '')
          .trim();
      if (cleaned.isEmpty) continue;
      if (buf.isNotEmpty) buf.write(' ');
      buf.write(cleaned);
      if (buf.length >= maxChars) break;
    }
    final text = buf.toString().trim();
    if (text.length <= maxChars) return text;
    return '${text.substring(0, maxChars - 1).trimRight()}…';
  }

  String _systemPrompt(SummaryMode mode) {
    return switch (mode) {
      SummaryMode.trade =>
        '你是 4D4Y 买卖区交易编辑助手。请用简体中文总结下面的交易贴，严格按以下 Markdown 小节输出，不要输出多余寒暄：\n\n'
            '## 交易概况\n'
            '2-3 句，明确物品型号、标价/议价空间、成色配件、交易方式（闲鱼/面交/包邮）及当前状态（在售/已出）。\n\n'
            '## 价格与成色评估\n'
            '- 客观梳理成色细节、配件完整度与坛友对价格的反馈，每条末尾用 [n] 标注来源楼层。\n\n'
            '## 关键补充\n'
            '- 列出楼主或回复中的关键补充细节，每条末尾用 [n] 标注来源楼层，最多 5 条。\n\n'
            '## 风险与避坑提示\n'
            '- 价格争议、瑕疵说明或交易注意事项；没有就写「无」。',
      SummaryMode.debate =>
        '你是 4D4Y 深度编辑助手，擅长还原真实争议而绝不强行和稀泥。请用简体中文按以下 Markdown 小节剖析本帖多方观点，不要输出多余寒暄：\n\n'
            '## 核心争议焦点\n'
            '1-2 句概括引发讨论的核心矛盾或分歧点。\n\n'
            '## 正方 / 主流观点\n'
            '- 提炼支持方或主流阵营的核心论据，每条末尾用 [n] 标注来源楼层，最多 4 条。\n\n'
            '## 反方 / 少数派质疑\n'
            '- 显式保留有价值的反对声音、反例与尖锐质疑，每条末尾用 [n] 标注来源楼层，最多 4 条；如无反对意见则写「无明显反对声音」。\n\n'
            '## 未决问题\n'
            '- 列出讨论中尚未达成共识或仍缺证据的关键问题。',
      SummaryMode.takeaways =>
        '你是 4D4Y 干货提炼编辑助手。请彻底过滤寒暄与水楼，仅提取可复用、可执行的硬核信息，严格按以下 Markdown 小节输出：\n\n'
            '## 一句话结论\n'
            '1-2 句给出最具参考价值的结论。\n\n'
            '## 实用推荐与具体方案\n'
            '- 提取具体型号、工具、参数、价格或操作步骤，每条末尾用 [n] 标注来源楼层，最多 6 条。\n\n'
            '## 避坑与注意事项\n'
            '- 提炼亲测踩坑经验或前提条件，末尾标注 [n]；没有则写「无」。',
      SummaryMode.standard =>
        '你是 4D4Y 论坛编辑部助手。请用简体中文总结下面的帖子，严格按以下 Markdown 小节输出，不要输出多余寒暄：\n\n'
            '## 概要\n'
            '2-3 句，提炼主题背景与核心结论。\n\n'
            '## 要点\n'
            '- 每条一句高信息密度要点，末尾用 [n] 标注来源楼层，最多 5 条。\n\n'
            '## 分歧\n'
            '- 列出主要争议观点并标注 [n]；没有明显分歧就写「无」。',
    };
  }
}
