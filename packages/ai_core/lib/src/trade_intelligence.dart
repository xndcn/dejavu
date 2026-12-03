import 'package:forum_core/forum_core.dart';

import 'prompt_registry.dart';
import 'stores.dart';
import 'board_intelligence.dart';

/// Contributions from the compiled trade extension to the shared AI workflows.
class TradeIntelligence implements BoardAiExtension {
  const TradeIntelligence(this.trade);
  final TradeExtension trade;
  @override
  String get id => TradeExtension.id;
  static const estimatePrompt = AiPromptDefinition(
    AiPromptKey.summaryTrade,
    '买卖验机估价',
    '核对物品、价格、成色配件、交易方式和最新状态。\n{{user_interests}}',
    '按 ## 交易概况、## 价格与成色评估、## 关键补充、## 风险与避坑提示 输出。每个事实或观点须用对应楼层 [n] 标注。帖子未提及时请明确说明。\n$followupProtocolSuffix',
    summaryMode: SummaryMode.trade,
    summary: '核对交易物品、价格、成色配件、交易方式与避坑风险。',
  );
  static const watchlistAddendumPrompt = AiPromptDefinition(
    AiPromptKey.tradeWatchlistAddendum,
    '交易比价补充',
    '仅在同一关注主题有可比交易帖时，对比标价、成色及最新状态，引用各自的材料编号。',
    '',
    category: AiPromptCategory.boardExtension,
    summary: '关注雷达命中 ≥ 2 篇交易帖时，自动注入 {{extension_instruction}} 的跨帖比价指令。',
    variables: {'user_interests': '个人阅读偏好'},
    supportsFullOverride: false,
  );
  static const broadsheetAddendumPrompt = AiPromptDefinition(
    AiPromptKey.tradeBroadsheetAddendum,
    '交易市场切面',
    '用独立的 ## 市场切面 概括交易材料，引用对应帖子。',
    '',
    category: AiPromptCategory.boardExtension,
    summary: '社区专题包含交易材料时，自动注入 {{extension_instruction}} 的市场切面栏目指令。',
    variables: {'user_interests': '个人阅读偏好'},
    supportsFullOverride: false,
  );
  @override
  Set<String> get sectionTitles => const {'市场切面', 'Buy & Sell 市场切面'};
  @override
  List<AiPromptDefinition> get prompts => const [
    estimatePrompt,
    watchlistAddendumPrompt,
    broadsheetAddendumPrompt,
  ];
  @override
  bool get enabled => trade.enabled;
  @override
  String evidence(ThreadSummary thread) {
    if (!trade.applies(thread.boardId)) return '';
    final signal =
        thread.tradeSignal ?? trade.signal(thread.boardId, thread.title);
    return [signal?.kind?.name, signal?.priceText].nonNulls.join(' ');
  }

  @override
  List<String> starterQuestions(String? board) => trade.applies(board)
      ? const [
          '回复里有没有谈价、降价或补充瑕疵说明？',
          '这个标价和成色在同类商品里值不值得入手？',
          '目前物品是在售、已预订还是已出？',
        ]
      : const [];

  @override
  String editionInstruction(AiPromptKey key, Iterable<EditionSource> sources) {
    final count = sources.where((s) => trade.applies(s.boardId)).length;
    if (key == AiPromptKey.watchlistRadar && count >= 2) {
      return watchlistAddendumPrompt.defaultInstruction;
    }
    if (key == AiPromptKey.topicBroadsheet && count > 0) {
      return broadsheetAddendumPrompt.defaultInstruction;
    }
    return '';
  }

  /// Resolves the active trade addendum instruction for [key] when [sources]
  /// satisfy the trade threshold, honoring any Prompt Workshop customization
  /// persisted in [prompts].
  Future<String> resolveEditionInstruction(
    AiPromptKey key,
    Iterable<EditionSource> sources,
    PromptRegistry prompts,
  ) async {
    final count = sources.where((s) => trade.applies(s.boardId)).length;
    if (key == AiPromptKey.watchlistRadar && count >= 2) {
      return prompts.resolveInstruction(AiPromptKey.tradeWatchlistAddendum);
    }
    if (key == AiPromptKey.topicBroadsheet && count > 0) {
      return prompts.resolveInstruction(AiPromptKey.tradeBroadsheetAddendum);
    }
    return '';
  }
}
