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
    '按 ## 交易概况、## 价格与成色评估、## 关键补充、## 风险与避坑提示 输出。每个事实或观点须用对应楼层 [n] 标注。帖子未提及时请明确说明。',
    summaryMode: SummaryMode.trade,
  );
  @override
  Set<String> get sectionTitles => const {'市场切面', 'Buy & Sell 市场切面'};
  @override
  List<AiPromptDefinition> get prompts => const [estimatePrompt];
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
      return '仅在同一关注主题有可比交易帖时，对比标价、成色及最新状态，引用各自的材料编号。';
    }
    if (key == AiPromptKey.topicBroadsheet && count > 0) {
      return '用独立的 ## 市场切面 概括交易材料，引用对应帖子。';
    }
    return '';
  }
}
