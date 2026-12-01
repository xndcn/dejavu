import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'stores.dart';
import 'trade_intelligence.dart';

extension type const AiPromptKey(String name) {
  static const summaryStandard = AiPromptKey('summaryStandard');
  static const summaryDebate = AiPromptKey('summaryDebate');
  static const summaryTakeaways = AiPromptKey('summaryTakeaways');
  static const summaryTrade = AiPromptKey('summaryTrade');
  static const threadQa = AiPromptKey('threadQa');
  static const dailyRecap = AiPromptKey('dailyRecap');
  static const watchlistRadar = AiPromptKey('watchlistRadar');
  static const topicBroadsheet = AiPromptKey('topicBroadsheet');
}

class PromptOverride {
  const PromptOverride(
    this.key,
    this.customInstruction, {
    this.fullOverride = false,
    this.fullSystemPrompt,
  });
  final AiPromptKey key;
  final String customInstruction;
  final bool fullOverride;
  final String? fullSystemPrompt;
}

const followupMarker = '<!--DEJAVU_FOLLOWUPS-->';
const _floorGuard = '每个事实或观点须用对应楼层 [n] 标注。帖子未提及时请明确说明。';

class AiPromptDefinition {
  const AiPromptDefinition(
    this.key,
    this.title,
    this.defaultInstruction,
    this.protocolGuard, {
    this.isEdition = false,
    this.summaryMode,
  });
  final AiPromptKey key;
  final String title, defaultInstruction, protocolGuard;
  final bool isEdition;
  final SummaryMode? summaryMode;
  String get group => !isEdition ? '单帖工作室' : 'AI 情报局';
  String get description => defaultInstruction.split('\n').first;
  Map<String, String> get supportedVariables => {
    if (!isEdition) 'board_name': '所在版块',
    'user_interests': '个人阅读偏好',
    if (isEdition) ...{'date': '刊期', 'watchlist_topics': '关注主题'},
  };
}

const _interests = '\n{{user_interests}}';
const _edition = '\n{{date}}\n{{user_interests}}\n{{watchlist_topics}}';

class PromptRegistry {
  const PromptRegistry({
    this.store,
    this.userInterests = '',
    this.definitions = standaloneDefinitions,
  });
  final List<AiPromptDefinition> definitions;
  AiPromptDefinition? forMode(SummaryMode mode) =>
      definitions.where((d) => d.summaryMode == mode).firstOrNull;
  String labelFor(SummaryMode mode) => forMode(mode)?.title ?? mode.name;
  Future<({String text, String promptHash})> resolveMode(
    SummaryMode mode, {
    Map<String, String> variables = const {},
  }) {
    final definition = forMode(mode);
    if (definition == null) throw StateError('未注册摘要视角 ${mode.name}');
    return resolve(definition.key, variables: variables);
  }

  final PromptOverrideStore? store;
  final String userInterests;
  static const standaloneDefinitions = [
    ...generalDefinitions,
    TradeIntelligence.estimatePrompt,
  ];
  static const generalDefinitions = [
    AiPromptDefinition(
      AiPromptKey.summaryStandard,
      '综合脉络',
      '提炼主题背景、核心结论与主要分歧。$_interests',
      '按 ## 概要、## 要点、## 分歧 输出。$_floorGuard',
      summaryMode: SummaryMode.standard,
    ),
    AiPromptDefinition(
      AiPromptKey.summaryDebate,
      '争议与正反方',
      '还原真实争议，保留有价值的少数派反例。$_interests',
      '按 ## 核心争议焦点、## 正方 / 主流观点、## 反方 / 少数派质疑、## 未决问题 输出。$_floorGuard',
      summaryMode: SummaryMode.debate,
    ),
    AiPromptDefinition(
      AiPromptKey.summaryTakeaways,
      '干货清单',
      '提取可复用方案、具体型号、参数和实操经验。$_interests',
      '按 ## 一句话结论、## 实用推荐与具体方案、## 避坑与注意事项 输出。$_floorGuard',
      summaryMode: SummaryMode.takeaways,
    ),
    AiPromptDefinition(
      AiPromptKey.threadQa,
      '追问本帖',
      '用简体中文严格依据本帖回答。$_interests',
      '$_floorGuard\n正文结束后严格按以下格式追加三条帖内可查的追问。问题末尾省略楼层引用，每条最多22字，尖括号内换成具体问题：\n$followupMarker\n- <细节深挖>\n- <反方质疑或避坑>\n- <后续进展或实操结论>',
    ),
    AiPromptDefinition(
      AiPromptKey.dailyRecap,
      '昨日回顾',
      '根据阅读足迹串联已读讨论，精选3–5篇遗珠，说明推荐理由与楼内进展。没有足迹时为读者补课。$_edition',
      '输出 ## 昨日已读脉络 与 ## 昨日可能错过的遗珠。有足够候选时精选 3–5 篇，每项附材料编号（如 [T1]）。',
      isEdition: true,
    ),
    AiPromptDefinition(
      AiPromptKey.watchlistRadar,
      '关注雷达',
      '按关注主题提炼跨帖动态、变化与证据。$_edition\n{{extension_instruction}}',
      '按主题使用 Markdown 二级标题。每项结论附材料中对应的帖子编号（如 [T1]）。',
      isEdition: true,
    ),
    AiPromptDefinition(
      AiPromptKey.topicBroadsheet,
      '社区专题',
      '把相关帖子合成 3–5 个专题。每个专题用 1–2 句话概括共识、分歧或新进展，引 2–3 个代表帖。全文以 350 个汉字为目标。$_edition\n{{extension_instruction}}',
      '按事件聚合成 3–5 个专题。每个专题独占一个 ## 二级标题，正文写明共识、分歧，并列出相关帖编号（如 [T1] [T3]）。',
      isEdition: true,
    ),
  ];
  Future<({String text, String promptHash})> resolve(
    AiPromptKey key, {
    Map<String, String> variables = const {},
  }) async => assemble(key, await store?.load(key), variables: variables);
  ({String text, String promptHash}) assemble(
    AiPromptKey key,
    PromptOverride? override, {
    Map<String, String> variables = const {},
  }) {
    final def = definitions.firstWhere((def) => def.key == key);
    final values = {'user_interests': userInterests, ...variables};
    String render(String template) => template
        .split('\n')
        .map((line) {
          final variable = RegExp(r'\{\{(\w+)\}\}');
          final placeholders = variable.allMatches(line);
          if (placeholders.isNotEmpty &&
              placeholders.every((m) => (values[m[1]] ?? '').trim().isEmpty)) {
            final label = line.replaceAll(variable, '').trim();
            if (label.isEmpty || label.endsWith('：') || label.endsWith(':')) {
              return '';
            }
          }
          return line
              .replaceAllMapped(variable, (m) => values[m[1]]?.trim() ?? '')
              .trimRight();
        })
        .join('\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    final raw = override?.fullSystemPrompt?.trim();
    final text = override?.fullOverride == true && raw != null && raw.isNotEmpty
        ? render(raw)
        : [
            render(override?.customInstruction ?? def.defaultInstruction),
            render(def.protocolGuard),
          ].where((s) => s.isNotEmpty).join('\n\n');
    return (
      text: text,
      promptHash: sha256.convert(utf8.encode(text)).toString().substring(0, 12),
    );
  }
}
