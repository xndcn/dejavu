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
    '核对物品、价格、成色配件、交易方式和最新状态。',
    '按 ## 交易概况、## 价格与成色评估、## 关键补充、## 风险与避坑提示 输出。每个事实或观点须用对应楼层 [n] 标注。帖子未提及时请明确说明。\n'
        '$imageReplyChronologyGuard'
        '部分获答时分清已知条件和缺失细项，后文风险提示也只列出仍需核实的细项。\n$followupProtocolSuffix',
    summaryMode: SummaryMode.trade,
    summary: '核对交易物品、价格、成色配件、交易方式与避坑风险。',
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
  String editionInstruction(AiPromptKey key, Iterable<EditionSource> sources) =>
      '';

  /// Resolves any active trade addendum instruction for [key].
  Future<String> resolveEditionInstruction(
    AiPromptKey key,
    Iterable<EditionSource> sources,
    PromptRegistry prompts,
  ) async => '';
}
