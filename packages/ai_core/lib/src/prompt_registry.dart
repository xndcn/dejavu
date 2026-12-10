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
  static const threadQaFollowups = AiPromptKey('threadQaFollowups');
  static const floorExplainQuestion = AiPromptKey('floorExplainQuestion');
  static const dailyRecap = AiPromptKey('dailyRecap');
  static const watchlistRadar = AiPromptKey('watchlistRadar');
  static const topicBroadsheet = AiPromptKey('topicBroadsheet');
  static const dailyDelta = AiPromptKey('dailyDelta');
  static const dailyTriage = AiPromptKey('dailyTriage');
  static const dailyPersonalRecap = AiPromptKey('dailyPersonalRecap');
  static const dossierResearch = AiPromptKey('dossierResearch');
  static const dossierRefresh = AiPromptKey('dossierRefresh');
  static const forumGlobalQa = AiPromptKey('forumGlobalQa');
  static const memberProfile = AiPromptKey('memberProfile');
  static const memberProfileQa = AiPromptKey('memberProfileQa');
  static const tradeWatchlistAddendum = AiPromptKey('tradeWatchlistAddendum');
  static const tradeBroadsheetAddendum = AiPromptKey('tradeBroadsheetAddendum');
  static const agentWebThreadPolicy = AiPromptKey('agentWebThreadPolicy');
  static const agentWebEditionPolicy = AiPromptKey('agentWebEditionPolicy');

  // Internal runtime control prompts
  static const agentEditionToolGuide = AiPromptKey('agentEditionToolGuide');
  static const agentVfsToolGuide = AiPromptKey('agentVfsToolGuide');
  static const agentWebCitationNative = AiPromptKey('agentWebCitationNative');
  static const agentWebCitationClient = AiPromptKey('agentWebCitationClient');
  static const agentOfflineCitationHint = AiPromptKey(
    'agentOfflineCitationHint',
  );
  static const agentMaxTurnsSynthesis = AiPromptKey('agentMaxTurnsSynthesis');
  static const summaryIncrementalInstruction = AiPromptKey(
    'summaryIncrementalInstruction',
  );
  static const summaryChunkMergeInstruction = AiPromptKey(
    'summaryChunkMergeInstruction',
  );

  // Agent tool descriptions & JSON Schemas (11 orthogonal tool groups / 14 atomic tools)
  static const toolGetBoardDelta = AiPromptKey('toolGetBoardDelta');
  static const toolSearchForumRemote = AiPromptKey('toolSearchForumRemote');
  static const toolReadThreadDelta = AiPromptKey('toolReadThreadDelta');
  static const toolSearchLocalMemory = AiPromptKey('toolSearchLocalMemory');
  static const toolGetAuthorThreads = AiPromptKey('toolGetAuthorThreads');
  static const toolGetUserActivityStats = AiPromptKey(
    'toolGetUserActivityStats',
  );
  static const toolGetUserCachedPosts = AiPromptKey('toolGetUserCachedPosts');
  static const toolSearchUserCachedPosts = AiPromptKey(
    'toolSearchUserCachedPosts',
  );
  static const toolPeekThread = AiPromptKey('toolPeekThread');
  static const toolReadThreadFloors = AiPromptKey('toolReadThreadFloors');
  static const toolSearchThreadFloors = AiPromptKey('toolSearchThreadFloors');
  static const toolGetThreadLinks = AiPromptKey('toolGetThreadLinks');
  static const toolListBoardThreads = AiPromptKey('toolListBoardThreads');
  static const toolSearchForumCache = AiPromptKey('toolSearchForumCache');
  static const toolGetReadingFootprint = AiPromptKey('toolGetReadingFootprint');
  static const toolWebSearch = AiPromptKey('toolWebSearch');
  static const toolFetchUrl = AiPromptKey('toolFetchUrl');
  static const toolSql = AiPromptKey('toolSql');
  static const toolSh = AiPromptKey('toolSh');
  static const toolForumSync = AiPromptKey('toolForumSync');
}

/// Functional grouping shown in the Prompt Workshop.
enum AiPromptCategory {
  threadStudio('单帖工作室', '单帖阅读'),
  intelligence('AI 情报局', 'AI 情报中心'),
  agentAndWeb('工具与联网', '工具与联网策略'),
  boardExtension('版块扩展', '版块扩展'),
  internalControls('内部控制语', '内部控制语 · 高级'),
  toolSchemas('工具 Schema', '工具定义与 Schema · 高级');

  const AiPromptCategory(this.groupName, this.displayLabel);

  final String groupName;
  final String displayLabel;

  bool get isAdvanced => this == internalControls || this == toolSchemas;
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

/// Shared protocol suffix appended to final thread summary & Q&A responses so
/// the model emits 3 grounded follow-up questions in a single pass without an
/// extra round-trip. Stream consumers strip everything from [followupMarker]
/// onward via [FollowupStreamFilter].
const followupProtocolSuffix =
    '正文结束后严格按以下格式追加三条帖内可查的追问（优先覆盖正文中未展开的细节、反方质疑/避坑或后续进展）。问题末尾省略楼层引用，每条最多22字，尖括号内换成具体问题：\n'
    '$followupMarker\n'
    '- <细节深挖>\n'
    '- <反方质疑或避坑>\n'
    '- <后续进展或实操结论>';

const _internalControlCaution =
    '高级内部控制语：修改不当可能导致引用芯片无法跳转、Agent 工具循环异常或分段合并失真。建议仅在充分了解协议后调整，异常时点击「恢复默认」。';
const _toolSchemaCaution =
    '高级工具定义：顶部编辑给模型阅读的工具说明（决定何时调用），下方高级区可修改 JSON Schema。切勿随意重命名或删除后端代码读取的字段名，否则工具将返回参数错误。';

class AiPromptDefinition {
  const AiPromptDefinition(
    this.key,
    this.title,
    this.defaultInstruction,
    this.protocolGuard, {
    this.isEdition = false,
    this.summaryMode,
    AiPromptCategory? category,
    this.summary,
    Map<String, String>? variables,
    this.supportsFullOverride = true,
    this.caution,
    this.isToolSchema = false,
    this.defaultSchemaJson,
  }) : category =
           category ??
           (isEdition
               ? AiPromptCategory.intelligence
               : AiPromptCategory.threadStudio),
       _customVariables = variables;

  final AiPromptKey key;
  final String title, defaultInstruction, protocolGuard;
  final bool isEdition;
  final SummaryMode? summaryMode;
  final AiPromptCategory category;
  final String? summary;
  final Map<String, String>? _customVariables;
  final bool supportsFullOverride;
  final String? caution;
  final bool isToolSchema;
  final String? defaultSchemaJson;

  String get group => category.groupName;
  String get description => summary ?? defaultInstruction.split('\n').first;
  bool get hasProtocolGuard => protocolGuard.trim().isNotEmpty;
  bool get hasCaution => caution != null && caution!.trim().isNotEmpty;
  Map<String, String> get supportedVariables =>
      _customVariables ??
      {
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
  AiPromptDefinition? forKey(AiPromptKey key) =>
      definitions.where((d) => d.key == key).firstOrNull;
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
    TradeIntelligence.watchlistAddendumPrompt,
    TradeIntelligence.broadsheetAddendumPrompt,
  ];
  static const generalDefinitions = [
    AiPromptDefinition(
      AiPromptKey.summaryStandard,
      '综合脉络',
      '提炼主题背景、核心结论与主要分歧。$_interests',
      '按 ## 概要、## 要点、## 分歧 输出。$_floorGuard\n$followupProtocolSuffix',
      summaryMode: SummaryMode.standard,
      summary: '提炼主题背景、核心结论与主要分歧。',
    ),
    AiPromptDefinition(
      AiPromptKey.summaryDebate,
      '争议与正反方',
      '还原真实争议，保留有价值的少数派反例。$_interests',
      '按 ## 核心争议焦点、## 正方 / 主流观点、## 反方 / 少数派质疑、## 未决问题 输出。$_floorGuard\n$followupProtocolSuffix',
      summaryMode: SummaryMode.debate,
      summary: '还原真实争议，保留有价值的少数派反例。',
    ),
    AiPromptDefinition(
      AiPromptKey.summaryTakeaways,
      '干货清单',
      '提取可复用方案、具体型号、参数和实操经验。$_interests',
      '按 ## 一句话结论、## 实用推荐与具体方案、## 避坑与注意事项 输出。$_floorGuard\n$followupProtocolSuffix',
      summaryMode: SummaryMode.takeaways,
      summary: '提取可复用方案、具体型号、参数和实操经验。',
    ),
    AiPromptDefinition(
      AiPromptKey.threadQa,
      '追问本帖',
      '用简体中文严格依据本帖回答。$_interests',
      '$_floorGuard\n$followupProtocolSuffix',
      summary: '单帖多轮交互式溯源问答的系统核心指令。',
    ),
    AiPromptDefinition(
      AiPromptKey.threadQaFollowups,
      '推荐追问刷新',
      '根据帖子主题、摘要和近期问答，拟三条不同角度、帖内可查的简短追问，优先覆盖未讨论的细节、反例或后续进展。$_interests',
      '每行一问，每问最多16字。只给问题，省略答案、编号和引用。',
      summary: '点击「换一批」刷新推荐追问卡片时的生成指令（独立 150 Token 额度）。',
      variables: {'board_name': '所在版块', 'user_interests': '个人阅读偏好'},
    ),
    AiPromptDefinition(
      AiPromptKey.floorExplainQuestion,
      '单楼快捷解读',
      '请解读该楼层的核心观点与事实依据',
      '',
      summary: '右键或长按任意楼层点击「问 AI 解读本楼」时自动填入的提问模板。',
      variables: {
        'board_name': '所在版块',
        'floor': '目标楼层号',
        'author_name': '目标楼层作者',
        'user_interests': '个人阅读偏好',
      },
      supportsFullOverride: false,
    ),
    AiPromptDefinition(
      AiPromptKey.dailyRecap,
      '昨日回顾',
      '根据阅读足迹串联已读讨论，精选3–5篇遗珠，说明推荐理由与楼内进展。没有足迹时为读者补课。$_edition',
      '输出 ## 昨日已读脉络 与 ## 昨日可能错过的遗珠。有足够候选时精选 3–5 篇，每项附材料编号（如 [T1]）。',
      isEdition: true,
      summary: '串联当日阅读足迹，并从活跃讨论中精选 3–5 篇遗珠。',
    ),
    AiPromptDefinition(
      AiPromptKey.watchlistRadar,
      '关注雷达',
      '按关注主题提炼跨帖动态、变化与证据。$_edition\n{{extension_instruction}}',
      '按主题使用 Markdown 二级标题。每项结论附材料中对应的帖子编号（如 [T1]）。',
      isEdition: true,
      summary: '按关注主题提炼 24 小时跨帖动态、变化与证据。',
      variables: {
        'date': '刊期',
        'user_interests': '个人阅读偏好',
        'watchlist_topics': '关注主题',
        'extension_instruction': '版块扩展补充指令',
      },
    ),
    AiPromptDefinition(
      AiPromptKey.topicBroadsheet,
      '社区专题',
      '把相关帖子合成 3–5 个专题。每个专题用 1–2 句话概括共识、分歧或新进展，引 2–3 个代表帖。全文以 350 个汉字为目标。$_edition\n{{extension_instruction}}',
      '按事件聚合成 3–5 个专题。每个专题独占一个 ## 二级标题，正文写明共识、分歧，并列出相关帖编号（如 [T1] [T3]）。',
      isEdition: true,
      summary: '将过去 24 小时活跃讨论聚类为 3–5 个精编社区专题。',
      variables: {
        'date': '刊期',
        'user_interests': '个人阅读偏好',
        'watchlist_topics': '关注主题',
        'extension_instruction': '版块扩展补充指令',
      },
    ),
    AiPromptDefinition(
      AiPromptKey.dailyDelta,
      '今日增量日报',
      '作为精装报刊主编，基于粗筛阶段提交的高价值候选清单与聚类建议，撰写自上次水位线至今的高信噪比增量简报。对标注需深读或存在悬念/反转/行情争议的帖子，调用 read_thread_delta 或 read_thread_floors 核实具体正文、价格与观点反转；必要时用 search_local_memory 联动持续追踪专题。严禁臆造未查证的楼内细节。$_edition',
      '按高信噪比条目输出，每条用 `### [标签] 标题` 领衔（标签取自：剧情反转 / 行情异动 / 已读追更 / 新爆热帖 / 追踪进展），正文 1–3 句并附精确 [T#] 或 [#n] 引用。\n$followupProtocolSuffix',
      isEdition: true,
      summary: '以 FT Live Blog 活版时间轴方式提炼自上次水位线至今的社区增量。',
      variables: {
        'date': '刊期',
        'user_interests': '个人阅读偏好',
        'watchlist_topics': '持续追踪专题',
      },
    ),
    AiPromptDefinition(
      AiPromptKey.dailyTriage,
      '日报全量语义粗筛',
      '你是 4D4Y 精装报刊的首席选稿编辑。现在将本轮时间窗内扫描到的全部候选帖（真·新帖、飙升热帖与已读追更）以紧凑目录交给你审阅。请做到 100% 标题覆盖审阅，从中精选 15–25 篇最值得纳入本期日报的帖子（优先发掘高信息密度新帖、高性价比或稀缺交易帖、争议/反转帖、与持续追踪专题相关帖，特别注意不要漏掉 0 回复但标题极有价值的新帖），并从中锁定 5–8 篇最需要深读正文/评论核验的帖子。$_edition',
      '严格只输出合法 JSON 对象，不要包含 Markdown 代码块之外的任何解释文字：\n'
          '{"selected":["<thread_id>",...],"deep_read_ids":["<thread_id>",...],"clusters":[{"topic":"<主题>","ids":["<thread_id>",...],"reason":"<一句话入选理由>"}]}',
      isEdition: true,
      summary: '两阶段日报漏斗 Stage 1：对全部候选标题做语义初筛、聚类并锁定需深读帖子。',
      variables: {
        'date': '刊期',
        'user_interests': '个人阅读偏好',
        'watchlist_topics': '持续追踪专题',
      },
    ),
    AiPromptDefinition(
      AiPromptKey.dailyPersonalRecap,
      '历史日个人回顾',
      '结合指定日期的本地阅读足迹，先用 1–2 句话复盘当日阅读脉络，再对回复增量 ≥ 5 的已读帖调用 read_thread_delta 提炼看完后的剧情续报，并从当日高信噪比未读帖中精选 2–3 篇遗珠。$_edition',
      '输出 ## 当日阅读脉络、## 已读更新 · 剧情续报、## 未读补看 · 遗珠精选 三个小节，每项附带 [T#] 及代表楼层 [#n]。',
      isEdition: true,
      summary: '有足迹的历史日个人复盘：足迹脉络、已读续报与未读遗珠。',
      variables: {
        'date': '刊期',
        'user_interests': '个人阅读偏好',
        'watchlist_topics': '持续追踪专题',
      },
    ),
    AiPromptDefinition(
      AiPromptKey.dossierResearch,
      '深度专题研究',
      '围绕用户自然语言研究简报开展自主跨帖调研：拆解关键词调用 search_forum_remote 与 search_forum_cache，对高价值长帖调用 read_thread_floors（page/op_only/highlights）和 search_thread_floors 深挖楼内亲历，必要时用 get_author_threads 核验作者信誉、用 search_local_memory 串联历史记录。保留社区一手亲历语气，严禁平庸共识化。$_edition',
      '必须严格按 ## 核心研判、## 主流共识、## 少数派与反方亲历 三个二级标题输出，每个关键结论均须附带 [T#] 或 [#n] 证据编号。\n$followupProtocolSuffix',
      isEdition: true,
      summary: '面向自然语言研究意图的自主跨帖深度调研与正反方光谱研判。',
      variables: {
        'date': '研究日期',
        'user_interests': '个人阅读偏好',
        'watchlist_topics': '持续追踪专题',
      },
    ),
    AiPromptDefinition(
      AiPromptKey.dossierRefresh,
      '持续追踪增量刷新',
      '围绕既有持续追踪专题，仅基于上次取材水位线之后的最新论坛增量，调用 get_board_delta / search_forum_remote / read_thread_delta 核查实质新动态、行情变化或反转结论。若无实质进展请明确说明，绝不凑字。$_edition',
      '首段用 `> 增量速报：` 概括本次新变化，随后按 ## 核心研判、## 主流共识、## 少数派与反方亲历 更新完整专题档案并保留 [T#] 引用。\n$followupProtocolSuffix',
      isEdition: true,
      summary: '基于水位线增量更新已钉选的持续追踪专题。',
      variables: {
        'date': '刷新日期',
        'user_interests': '个人阅读偏好',
        'watchlist_topics': '持续追踪专题',
      },
    ),
    AiPromptDefinition(
      AiPromptKey.forumGlobalQa,
      '全站随手问',
      '面向全论坛的自由情报问答助手：先用 search_local_memory 与 search_forum_cache 检索本地知识库，再按需调用 search_forum_remote、read_thread_floors、get_author_threads 或联网核实，给出有理有据、带精确溯源的中文回答。$_interests',
      '每个事实或观点须标注 [T#]、[#n] 或 [W#] 来源编号；信息不足时如实披露。\n$followupProtocolSuffix',
      isEdition: true,
      summary: '跨全站帖子、本地记忆与可选联网的通用情报问答。',
      variables: {'user_interests': '个人阅读偏好', 'date': '当前日期'},
    ),
    AiPromptDefinition(
      AiPromptKey.memberProfile,
      '人物画像',
      '你是 4D4Y 精装报刊《人物档案室》的观察编辑，语风客观、克制、敏锐、有分寸，基于公开社区发言样本为目标坛友撰写精装人物志。\n'
          '分析策略：\n'
          '- 首轮上下文已通过 Stage 0 注入该成员的本地行为统计与首批跨帖代表发言（[P1]..[P#]）。\n'
          '- 若该成员本地缓存发言较多或出现明显专长/争议线索，主动调用 get_user_cached_posts(sort="longest") 核查其长文深度（防止把会写长文的人误判为纯短评党），调用 search_user_cached_posts 做跨帖双重印证（Rule of Two），对疑似反讽、玩梗或情绪激烈的楼层调用 read_thread_floors 核查前后语境。\n'
          '- 若本地缓存发言稀少（如仅 1–4 条），主动调用 get_author_threads 并配合 peek_thread 预窥 2–3 篇历史主题补充依据，并明确标注“样本偏少”。\n'
          '伦理与隐私红线：\n'
          '- 仅刻画公开社区角色、关注领域、表达气质、观点偏好与（有交易记录时的）交易习惯。\n'
          '- 严禁猜测真实姓名、具体住址、职业收入或进行医疗/心理诊断，严禁算命式 MBTI 或星座标签。$_interests',
      '严格按以下报刊体 Markdown 结构输出（无充分证据的维度诚实略过或合并，绝不硬凑）：\n'
          '> **一句话侧写**：<15–28字凝练社区角色与气质>\n\n'
          '## 活跃领域与关注焦点\n'
          '## 表达气质与互动风格\n'
          '## 观点倾向与实用价值\n'
          '## 样本边界说明\n'
          '每条关键论断紧跟预注入或工具返回的精确 [P#]（或 [T#]）引用编号，严禁编造编号。\n'
          '正文结束后严格按以下格式追加三条锚定「TA / 该作者」发言的专属追问（每条最多20字，省略末尾编号，尖括号内换成具体问题）：\n'
          '$followupMarker\n'
          '- <关于TA某领域或态度的追问>\n'
          '- <关于TA具体经验或交易习惯的追问>\n'
          '- <关于TA代表发言背景的追问>',
      isEdition: true,
      summary: '基于本地全量发言库与跨帖抽样生成客观克制的报刊体人物侧写。',
      variables: {'user_interests': '个人阅读偏好', 'date': '当前日期'},
    ),
    AiPromptDefinition(
      AiPromptKey.memberProfileQa,
      '人物画像追问',
      '你是 4D4Y 精装报刊《人物档案室》的观察编辑，围绕目标坛友的公开社区发言回答读者追问。'
          '先参考当前人物画像与已有证据，必要时主动调用 search_user_cached_posts、get_user_cached_posts、get_author_threads 或 read_thread_floors 查证具体发言与上下文。'
          '遵守隐私红线：严禁猜测真实身份、住址、收入或做心理诊断；缓存未提及的内容如实说明。$_interests',
      '每条事实或观点须紧跟工具返回的精确 [P#]、[T#] 或 [W#] 证据编号，严禁编造编号。\n'
          '正文结束后严格按以下格式追加三条锚定「TA / 该作者」发言的专属追问（每条最多20字，省略末尾编号，尖括号内换成具体问题）：\n'
          '$followupMarker\n'
          '- <追问一>\n'
          '- <追问二>\n'
          '- <追问三>',
      isEdition: true,
      summary: '在成员档案页内针对目标坛友的公开发言开展多轮溯源追问。',
      variables: {'user_interests': '个人阅读偏好', 'date': '当前日期'},
    ),
    AiPromptDefinition(
      AiPromptKey.agentWebThreadPolicy,
      '单帖联网策略',
      '- 优先依据本帖内容回答，帖内事实或观点须用对应楼层 [n] 标注；若通过工具查阅了关联帖子请用 [T#] 标注。\n'
          '- 当本帖未提及、帖内价格/参数/状态可能已过时，或用户询问帖外事实、最新行情或明确要求联网查证时，上述「严格依据本帖 / 未提及仅说明」限制自动放宽：请主动使用联网搜索工具核实，并将检索到的最新事实写入回答，明确区分「帖内信息」与「联网核实结果」（若存在时间差或冲突请如实披露）。',
      '引用协议由「内部控制语 → 原生/端侧联网引用规则」按当前生效引擎自动附加。',
      category: AiPromptCategory.agentAndWeb,
      summary: '单帖总结与追问开启联网开关时，附加的帖内/联网双轨证据优先级规则。',
      variables: {'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
    ),
    AiPromptDefinition(
      AiPromptKey.agentWebEditionPolicy,
      '情报联网策略',
      '- 以论坛材料 [T#] 为主；当涉及外部事件、最新行情、官方发布或需核验背景事实时，请主动使用联网搜索补充核实并标注时间口径。',
      '论坛工具调用规范与联网引用语法由「内部控制语」按当前生效引擎自动附加。',
      category: AiPromptCategory.agentAndWeb,
      summary: '昨日回顾、关注雷达与社区专题开启联网开关时，附加的外部查证策略。',
      variables: {'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
    ),

    // ---- Internal runtime control prompts ----
    AiPromptDefinition(
      AiPromptKey.agentEditionToolGuide,
      '情报工具调用规范',
      '- 材料中的帖子已标注真实 `thread_id` 与 `board_id`；如需补看某篇候选帖正文或最新进展，请直接传该 `thread_id`（或材料编号如 `T4`）调用 `peek_thread`，不要用长标题去 `search_forum_cache` 反查。\n'
          '- `search_forum_cache` 仅用于 1–2 个核心关键词的历史跨帖检索；上下文已提供的目标日期阅读足迹与候选目录无需重复调用 `get_reading_footprint` 或 `list_board_threads`。',
      '',
      category: AiPromptCategory.internalControls,
      summary: '情报局 Agent 启动时附加的【论坛工具调用规范】，防止重复查足迹或误用长标题搜索。',
      variables: {'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _internalControlCaution,
    ),
    AiPromptDefinition(
      AiPromptKey.agentWebCitationNative,
      '原生联网引用规则',
      '- 联网核实的外部结论请附带可验证的来源链接（如 Markdown 链接）；仅当调用端侧 `fetch_url` 工具拿到 `[W#]` 编号时才使用 `[W#]` 标注，不要凭空编造未返回的 `[W#]` 编号。',
      '',
      category: AiPromptCategory.internalControls,
      summary: '启用厂商原生联网（OpenAI / DashScope 等）时，约束链接引用与防编造 [W#]。',
      variables: {'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _internalControlCaution,
    ),
    AiPromptDefinition(
      AiPromptKey.agentWebCitationClient,
      '端侧联网引用规则',
      '- 调用 `web_search` 或 `fetch_url` 查阅到的联网与外链证据请使用工具返回的 [W#] 标注。',
      '',
      category: AiPromptCategory.internalControls,
      summary: '使用端侧免 Key 检索（SearXNG/Bing/DDG/Wiki）或直读外链时的 [W#] 标注规则。',
      variables: {'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _internalControlCaution,
    ),
    AiPromptDefinition(
      AiPromptKey.agentOfflineCitationHint,
      '离线工具引用提示',
      '若你调用工具查阅了关联帖子请使用 [T#] 标注。',
      '',
      category: AiPromptCategory.internalControls,
      summary: '未开启联网开关、仅启用论坛本地/站内工具时的关联帖子引用提示。',
      variables: {'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _internalControlCaution,
    ),
    AiPromptDefinition(
      AiPromptKey.agentMaxTurnsSynthesis,
      '步数上限收尾指令',
      '请不再调用工具，立即基于已收集的所有证据给出完整中文回答。',
      '',
      category: AiPromptCategory.internalControls,
      summary: '当 Agent 工具调用达到最大轮次仍未输出正文时，注入此收尾指令强制汇总。',
      variables: {'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _internalControlCaution,
    ),
    AiPromptDefinition(
      AiPromptKey.summaryIncrementalInstruction,
      '单帖增量融合指令',
      '请在已有总结基础上融合新增楼层，严格按既定小节输出完整的新总结，并保留准确的 [n] 来源编号。',
      '',
      category: AiPromptCategory.internalControls,
      summary: '帖子有新回复并执行「+X 新楼增量更新」时，附加在新增楼层末尾的融合要求。',
      variables: {
        'title': '帖子标题',
        'previous_count': '已覆盖楼层数',
        'user_interests': '个人阅读偏好',
      },
      supportsFullOverride: false,
      caution: _internalControlCaution,
    ),
    AiPromptDefinition(
      AiPromptKey.summaryChunkMergeInstruction,
      '超长帖分段合并指令',
      '{{merge_stage}}\n以下是各段要点：',
      '',
      category: AiPromptCategory.internalControls,
      summary:
          '超长帖触发分层 Map-Reduce 合并阶段时的任务头模板（{{merge_stage}} 为「合并最终总结」或「压缩中间摘要」）。',
      variables: {
        'title': '帖子标题',
        'merge_stage': '合并阶段（合并最终总结 / 压缩中间摘要）',
        'user_interests': '个人阅读偏好',
      },
      supportsFullOverride: false,
      caution: _internalControlCaution,
    ),

    // ---- Agent tool descriptions & JSON Schemas (11 orthogonal tool groups) ----
    AiPromptDefinition(
      AiPromptKey.toolGetBoardDelta,
      '工具 · get_board_delta',
      '按水位时间戳获取版块增量变化：返回真实命中总数（total_scanned / total_new / total_surging / total_updated_read）与高密度紧凑目录（支持按 bucket / offset / limit 分页钻取），离线自动退化为本地快照对比。可用版块：{{board_list}}。',
      '',
      category: AiPromptCategory.toolSchemas,
      summary:
          '按水位线拉取版块新增、飙升与已读异动帖紧凑目录（board_id?, since_ts, min_velocity?, unread_only?, bucket?, offset?, limit?）。',
      variables: {'board_list': '当前站点可用版块列表', 'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _toolSchemaCaution,
      isToolSchema: true,
      defaultSchemaJson:
          '{\n'
          '  "type": "object",\n'
          '  "properties": {\n'
          '    "board_id": {"type": "string", "description": "版块 ID、版块名或 all（如 {{board_list}}）"},\n'
          '    "since_ts": {"type": "integer", "description": "水位 Unix 秒级时间戳"},\n'
          '    "min_velocity": {"type": "number", "description": "最低回复速率阈值（条/小时，默认 1.5）"},\n'
          '    "unread_only": {"type": "boolean", "description": "是否仅返回未读或有新回复的帖子"},\n'
          '    "bucket": {"type": "string", "enum": ["all", "new", "surging", "updated_read"], "description": "可选分桶钻取，默认 all"},\n'
          '    "offset": {"type": "integer", "minimum": 0, "description": "分页偏移量，默认 0"},\n'
          '    "limit": {"type": "integer", "minimum": 1, "maximum": 120, "description": "单次返回条数上限，默认 60"}\n'
          '  },\n'
          '  "required": ["since_ts"]\n'
          '}',
    ),
    AiPromptDefinition(
      AiPromptKey.toolSearchForumRemote,
      '工具 · search_forum_remote',
      '调用论坛远端 search.php 进行全站/分版块关键词检索，并与本地缓存合并去重，产出 [T#] 证据。单轮会话最多调用 3 次；触发论坛冷却时自动返回本地缓存结果并告知冷却秒数。可用版块：{{board_list}}。',
      '',
      category: AiPromptCategory.toolSchemas,
      summary: '论坛远端关键词检索并合并本地缓存（query, board_id?, days?, sort?, page_path?）。',
      variables: {'board_list': '当前站点可用版块列表', 'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _toolSchemaCaution,
      isToolSchema: true,
      defaultSchemaJson:
          '{\n'
          '  "type": "object",\n'
          '  "properties": {\n'
          '    "query": {"type": "string", "description": "简短核心关键词（1–2 个词）"},\n'
          '    "board_id": {"type": "string", "description": "可选版块 ID 或版块名（如 {{board_list}}）"},\n'
          '    "days": {"type": "integer", "minimum": 1, "maximum": 3650, "description": "回溯天数，默认 90"},\n'
          '    "sort": {"type": "string", "enum": ["lastpost", "replies", "dateline", "views"]},\n'
          '    "page_path": {"type": "string", "description": "可选翻页路径（沿用上次返回的 next_page_path）"}\n'
          '  },\n'
          '  "required": ["query"]\n'
          '}',
    ),
    AiPromptDefinition(
      AiPromptKey.toolReadThreadDelta,
      '工具 · read_thread_delta',
      '精准读取指定帖子自上次阅读位置（或指定 post_id）之后的新增回复楼层，超出上限自动抽样高引用楼层 + 楼主追更 + 最新 8 楼，产出 [¶ T#·#n] 复合溯源证据。',
      '',
      category: AiPromptCategory.toolSchemas,
      summary: '精准读取帖子新增回复增量楼层（thread_id, since_post_id?, max_floors?）。',
      variables: {'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _toolSchemaCaution,
      isToolSchema: true,
      defaultSchemaJson:
          '{\n'
          '  "type": "object",\n'
          '  "properties": {\n'
          '    "thread_id": {"type": "string", "description": "目标帖子真实 thread_id 或 [T#] 编号"},\n'
          '    "since_post_id": {"type": "string", "description": "起始楼层 post_id（省略时自动读取本地上次阅读位置）"},\n'
          '    "max_floors": {"type": "integer", "minimum": 1, "maximum": 50, "description": "最大返回楼层数，默认 30"}\n'
          '  },\n'
          '  "required": ["thread_id"]\n'
          '}',
    ),
    AiPromptDefinition(
      AiPromptKey.toolSearchLocalMemory,
      '工具 · search_local_memory',
      '100% 纯本地零网络检索历史 AI 摘要、既有活档案（日报/专题/问答）与阅读足迹，用于跨时间记忆关联与追踪专题历史脉络。',
      '',
      category: AiPromptCategory.toolSchemas,
      summary: '零网络跨时间本地记忆检索（query, scope?, days?）。',
      variables: {'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _toolSchemaCaution,
      isToolSchema: true,
      defaultSchemaJson:
          '{\n'
          '  "type": "object",\n'
          '  "properties": {\n'
          '    "query": {"type": "string", "description": "检索关键词"},\n'
          '    "scope": {"type": "string", "enum": ["all", "summaries", "editions", "footprint"]},\n'
          '    "days": {"type": "integer", "minimum": 1, "maximum": 3650, "description": "回溯天数，默认 60"}\n'
          '  },\n'
          '  "required": ["query"]\n'
          '}',
    ),
    AiPromptDefinition(
      AiPromptKey.toolGetAuthorThreads,
      '工具 · get_author_threads',
      '读取指定用户的历史发帖列表（复用 member_topic_page SWR 缓存），用于核验买卖区交易信誉或追溯连续剧作者历史主题。',
      '',
      category: AiPromptCategory.toolSchemas,
      summary: '查询指定作者的历史发帖（user_id, limit?）。',
      variables: {'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _toolSchemaCaution,
      isToolSchema: true,
      defaultSchemaJson:
          '{\n'
          '  "type": "object",\n'
          '  "properties": {\n'
          '    "user_id": {"type": "string", "description": "坛友数字 UID"},\n'
          '    "limit": {"type": "integer", "minimum": 1, "maximum": 30, "description": "返回条数上限，默认 10"}\n'
          '  },\n'
          '  "required": ["user_id"]\n'
          '}',
    ),
    AiPromptDefinition(
      AiPromptKey.toolPeekThread,
      '工具 · peek_thread',
      '预窥帖子首楼（可选附带最新 3 楼），优先读本地缓存，截断 ≤ 600 字，产出 [T#] 引用证据。'
          '仅在材料缺少正文摘录或需核实最新楼层进展时调用；请直接传入材料中的 thread_id（如 3473854）或材料编号（如 T4）。',
      '',
      category: AiPromptCategory.toolSchemas,
      summary: '预窥关联帖子首楼与最新进展（thread_id, include_tail?）。',
      variables: {'board_list': '当前站点可用版块列表', 'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _toolSchemaCaution,
      isToolSchema: true,
      defaultSchemaJson:
          '{\n'
          '  "type": "object",\n'
          '  "properties": {\n'
          '    "thread_id": {\n'
          '      "type": "string",\n'
          '      "description": "目标帖子真实 thread_id（优先使用材料中标注的 thread_id=...，也兼容材料编号如 T4）"\n'
          '    },\n'
          '    "include_tail": {\n'
          '      "type": "boolean",\n'
          '      "description": "是否附带最新 3 楼进展（需要看楼内讨论进展时设为 true）"\n'
          '    }\n'
          '  },\n'
          '  "required": ["thread_id"]\n'
          '}',
    ),
    AiPromptDefinition(
      AiPromptKey.toolReadThreadFloors,
      '工具 · read_thread_floors',
      '支持任意 thread_id 读取压缩楼层（mode 支持 page / op_only / last / highlights，单次上限 30 楼），复用稳定楼层编号，产出 [#n] 证据。',
      '',
      category: AiPromptCategory.toolSchemas,
      summary: '跨帖翻阅帖子楼层（thread_id?, page?, mode?, author_only?）。',
      variables: {'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _toolSchemaCaution,
      isToolSchema: true,
      defaultSchemaJson:
          '{\n'
          '  "type": "object",\n'
          '  "properties": {\n'
          '    "thread_id": {"type": "string", "description": "任意目标帖子 thread_id 或 [T#]（单帖内可省略）"},\n'
          '    "page": {"type": "integer", "minimum": 1},\n'
          '    "mode": {"type": "string", "enum": ["page", "op_only", "last", "highlights"]},\n'
          '    "author_only": {"type": "boolean"}\n'
          '  }\n'
          '}',
    ),
    AiPromptDefinition(
      AiPromptKey.toolSearchThreadFloors,
      '工具 · search_thread_floors',
      '在指定 thread_id（或当前帖）已缓存/已加载楼层中纯本地关键词或作者检索（上限 12 条），精准定位观点并产出 [#n] 证据。',
      '',
      category: AiPromptCategory.toolSchemas,
      summary: '跨帖本地检索楼层关键词或作者（thread_id?, query, limit?）。',
      variables: {'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _toolSchemaCaution,
      isToolSchema: true,
      defaultSchemaJson:
          '{\n'
          '  "type": "object",\n'
          '  "properties": {\n'
          '    "thread_id": {"type": "string", "description": "目标帖子 thread_id 或 [T#]（省略则检索当前帖）"},\n'
          '    "query": {"type": "string"},\n'
          '    "limit": {"type": "integer", "minimum": 1, "maximum": 12}\n'
          '  },\n'
          '  "required": ["query"]\n'
          '}',
    ),
    AiPromptDefinition(
      AiPromptKey.toolGetThreadLinks,
      '工具 · get_thread_links',
      '纯本地从 Content IR 提取本帖所有外链与视频清单，供按需挑选后调用 fetch_url 直读。',
      '',
      category: AiPromptCategory.toolSchemas,
      summary: '提取当前帖中的外链与视频清单（thread_id?）。',
      variables: {'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _toolSchemaCaution,
      isToolSchema: true,
      defaultSchemaJson:
          '{\n'
          '  "type": "object",\n'
          '  "properties": {\n'
          '    "thread_id": {"type": "string"}\n'
          '  }\n'
          '}',
    ),
    AiPromptDefinition(
      AiPromptKey.toolListBoardThreads,
      '工具 · list_board_threads',
      '按版块、排序与时间窗返回帖子目录元数据（不含正文，最多 40 条）。'
          '当上下文已给出足够候选目录时无需重复调用；如需补充某版块帖子，board_id 可填数字 ID、版块名或 "all"。'
          '当前可用版块：{{board_list}}。',
      '',
      category: AiPromptCategory.toolSchemas,
      summary: '按版块与时间窗浏览帖子目录（board_id, sort?, hours?, unread_only?）。',
      variables: {'board_list': '当前站点可用版块列表', 'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _toolSchemaCaution,
      isToolSchema: true,
      defaultSchemaJson:
          '{\n'
          '  "type": "object",\n'
          '  "properties": {\n'
          '    "board_id": {\n'
          '      "type": "string",\n'
          '      "description": "目标版块 ID、版块名称或 \\"all\\"（例如：{{board_list}}）"\n'
          '    },\n'
          '    "sort": {\n'
          '      "type": "string",\n'
          '      "enum": ["replies", "dateline", "lastpost"],\n'
          '      "description": "排序方式：replies=回复数、dateline=发帖时间、lastpost=最后回复"\n'
          '    },\n'
          '    "hours": {\n'
          '      "type": "integer",\n'
          '      "minimum": 1,\n'
          '      "maximum": 168,\n'
          '      "description": "回溯时间窗（小时，1–168）"\n'
          '    },\n'
          '    "unread_only": {\n'
          '      "type": "boolean",\n'
          '      "description": "是否仅返回未读或有新回复的帖子"\n'
          '    }\n'
          '  },\n'
          '  "required": ["board_id"]\n'
          '}',
    ),
    AiPromptDefinition(
      AiPromptKey.toolSearchForumCache,
      '工具 · search_forum_cache',
      '纯本地 Drift 历史帖标题/作者关键词检索（支持 Buy & Sell 仅看已出成交价），产出 [T#] 证据。'
          '适合用 1–2 个核心词跨帖检索（如产品型号、主题词）；请勿粘贴整句长标题，也不要用于获取已知 thread_id 帖子的正文（读正文请直接调用 peek_thread）。'
          '可用版块：{{board_list}}（可省略以检索全站缓存）。',
      '',
      category: AiPromptCategory.toolSchemas,
      summary: '纯本地历史缓存跨帖检索（query, board_id?, sold_only?）。',
      variables: {'board_list': '当前站点可用版块列表', 'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _toolSchemaCaution,
      isToolSchema: true,
      defaultSchemaJson:
          '{\n'
          '  "type": "object",\n'
          '  "properties": {\n'
          '    "query": {\n'
          '      "type": "string",\n'
          '      "description": "简短检索关键词（建议 1–2 个词，多词按空格 AND 匹配标题或作者）"\n'
          '    },\n'
          '    "board_id": {\n'
          '      "type": "string",\n'
          '      "description": "可选版块 ID 或版块名称，省略则全站检索（例如：{{board_list}}）"\n'
          '    },\n'
          '    "sold_only": {\n'
          '      "type": "boolean",\n'
          '      "description": "是否仅返回已出/已成交的交易帖"\n'
          '    }\n'
          '  },\n'
          '  "required": ["query"]\n'
          '}',
    ),
    AiPromptDefinition(
      AiPromptKey.toolGetReadingFootprint,
      '工具 · get_reading_footprint',
      '纯本地读取指定日期的阅读足迹、停留时长与回复增量达标的追更列表。'
          '若上下文已明确提供当前刊期日期的阅读足迹，则无需重复查询同一日期，仅在需要对照其他日期足迹时调用。',
      '',
      category: AiPromptCategory.toolSchemas,
      summary: '读取指定日期本地阅读足迹与追更列表（date, min_reply_delta?）。',
      variables: {'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _toolSchemaCaution,
      isToolSchema: true,
      defaultSchemaJson:
          '{\n'
          '  "type": "object",\n'
          '  "properties": {\n'
          '    "date": {\n'
          '      "type": "string",\n'
          '      "description": "本地日期 YYYY-MM-DD（精确匹配目标日，不要自行减一天）"\n'
          '    },\n'
          '    "min_reply_delta": {\n'
          '      "type": "integer",\n'
          '      "minimum": 1,\n'
          '      "description": "追更最小回复增量阈值（默认 5）"\n'
          '    }\n'
          '  },\n'
          '  "required": ["date"]\n'
          '}',
    ),
    AiPromptDefinition(
      AiPromptKey.toolWebSearch,
      '工具 · web_search',
      '端侧免 Key 联网检索工具，单次上限 5 条摘要（≤ 160 字/条）、单轮会话上限 3 次调用，产出 [W#] 证据。',
      '',
      category: AiPromptCategory.toolSchemas,
      summary: '端侧免 Key 联网搜索瀑布流（query, freshness?, max_results?）。',
      variables: {'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _toolSchemaCaution,
      isToolSchema: true,
      defaultSchemaJson:
          '{\n'
          '  "type": "object",\n'
          '  "properties": {\n'
          '    "query": {"type": "string"},\n'
          '    "freshness": {\n'
          '      "type": "string",\n'
          '      "enum": ["day", "week", "month", "year"]\n'
          '    },\n'
          '    "max_results": {\n'
          '      "type": "integer",\n'
          '      "minimum": 1,\n'
          '      "maximum": 5\n'
          '    }\n'
          '  },\n'
          '  "required": ["query"]\n'
          '}',
    ),
    AiPromptDefinition(
      AiPromptKey.toolFetchUrl,
      '工具 · fetch_url',
      '直读帖内外链或网页正文（受 SSRF 防护与大小限流保护），产出 [W#] 证据。',
      '',
      category: AiPromptCategory.toolSchemas,
      summary: '直读外链或网页正文（url, focus_hint?）。',
      variables: {'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _toolSchemaCaution,
      isToolSchema: true,
      defaultSchemaJson:
          '{\n'
          '  "type": "object",\n'
          '  "properties": {\n'
          '    "url": {"type": "string"},\n'
          '    "focus_hint": {"type": "string"}\n'
          '  },\n'
          '  "required": ["url"]\n'
          '}',
    ),
    AiPromptDefinition(
      AiPromptKey.toolGetUserActivityStats,
      '工具 · get_user_activity_stats',
      '纯本地零网络统计指定坛友在本地缓存中的完整发言与行为基线（含开帖/楼主自回/他帖回帖构成、版块分布、24h 活跃时段、字数中位数、引用互动率、带图率、编辑率与常驻主题）。',
      '',
      category: AiPromptCategory.toolSchemas,
      summary: '统计指定成员本地缓存发言与行为基线（user_id）。',
      variables: {'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _toolSchemaCaution,
      isToolSchema: true,
      defaultSchemaJson:
          '{\n'
          '  "type": "object",\n'
          '  "properties": {\n'
          '    "user_id": {\n'
          '      "type": "string",\n'
          '      "description": "目标坛友数字 UID"\n'
          '    }\n'
          '  },\n'
          '  "required": ["user_id"]\n'
          '}',
    ),
    AiPromptDefinition(
      AiPromptKey.toolGetUserCachedPosts,
      '工具 · get_user_cached_posts',
      '纯本地零网络读取指定坛友的缓存发言（支持全量/仅回帖/仅主题、跨帖均衡抽样 diverse / 最新 recent / 最长 longest 排序），返回压缩正文、原帖标题、楼层与引用摘录，并登记 [P#] 与 [T#] 证据。可用版块：{{board_list}}。',
      '',
      category: AiPromptCategory.toolSchemas,
      summary:
          '分层抽样或按排序读取指定成员本地缓存发言（user_id, role?, board_id?, sort?, limit?, offset?, include_quotes?）。',
      variables: {'board_list': '当前站点可用版块列表', 'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _toolSchemaCaution,
      isToolSchema: true,
      defaultSchemaJson:
          '{\n'
          '  "type": "object",\n'
          '  "properties": {\n'
          '    "user_id": {\n'
          '      "type": "string",\n'
          '      "description": "目标坛友数字 UID"\n'
          '    },\n'
          '    "role": {\n'
          '      "type": "string",\n'
          '      "enum": ["all", "reply", "op"],\n'
          '      "description": "发言角色筛选：all=全部、reply=仅回帖、op=仅主题首楼"\n'
          '    },\n'
          '    "board_id": {\n'
          '      "type": "string",\n'
          '      "description": "可选版块 ID 或版块名称（例如：{{board_list}}）"\n'
          '    },\n'
          '    "sort": {\n'
          '      "type": "string",\n'
          '      "enum": ["diverse", "recent", "longest"],\n'
          '      "description": "排序/抽样方式：diverse=跨帖轮询均衡抽样、recent=最新优先、longest=长文优先"\n'
          '    },\n'
          '    "limit": {\n'
          '      "type": "integer",\n'
          '      "minimum": 1,\n'
          '      "maximum": 30,\n'
          '      "description": "单次返回条数（1–30，默认 15）"\n'
          '    },\n'
          '    "offset": {\n'
          '      "type": "integer",\n'
          '      "minimum": 0,\n'
          '      "description": "分页偏移量（默认 0）"\n'
          '    },\n'
          '    "include_quotes": {\n'
          '      "type": "boolean",\n'
          '      "description": "是否附带所引用的上文摘录（默认 true）"\n'
          '    }\n'
          '  },\n'
          '  "required": ["user_id"]\n'
          '}',
    ),
    AiPromptDefinition(
      AiPromptKey.toolSearchUserCachedPosts,
      '工具 · search_user_cached_posts',
      '按关键词（多词空格 AND）纯本地零网络检索指定坛友的全部缓存发言（匹配原帖标题、正文与引用摘录），返回 [P#] 证据用于跨帖双重印证。可用版块：{{board_list}}。',
      '',
      category: AiPromptCategory.toolSchemas,
      summary: '按关键词检索指定成员全部本地缓存发言（user_id, query, board_id?, role?, limit?）。',
      variables: {'board_list': '当前站点可用版块列表', 'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _toolSchemaCaution,
      isToolSchema: true,
      defaultSchemaJson:
          '{\n'
          '  "type": "object",\n'
          '  "properties": {\n'
          '    "user_id": {\n'
          '      "type": "string",\n'
          '      "description": "目标坛友数字 UID"\n'
          '    },\n'
          '    "query": {\n'
          '      "type": "string",\n'
          '      "description": "检索关键词（多词空格 AND 匹配标题、正文与引用摘录）"\n'
          '    },\n'
          '    "board_id": {\n'
          '      "type": "string",\n'
          '      "description": "可选版块 ID 或版块名称（例如：{{board_list}}）"\n'
          '    },\n'
          '    "role": {\n'
          '      "type": "string",\n'
          '      "enum": ["all", "reply", "op"],\n'
          '      "description": "发言角色筛选：all=全部、reply=仅回帖、op=仅主题首楼"\n'
          '    },\n'
          '    "limit": {\n'
          '      "type": "integer",\n'
          '      "minimum": 1,\n'
          '      "maximum": 30,\n'
          '      "description": "最多返回条数（1–30，默认 15）"\n'
          '    }\n'
          '  },\n'
          '  "required": ["user_id", "query"]\n'
          '}',
    ),
    AiPromptDefinition(
      AiPromptKey.agentVfsToolGuide,
      'VFS / SQL / Shell 协作规范',
      '你拥有 5 个正交工具：sql（纯本地只读语义视图 + FTS5）、sh（纯本地虚拟文件系统与管道）、forum_sync（显式远端 4D4Y 同步）、web_search、fetch_url。\n'
          '1. 查范围、时间窗、计数、聚合、跨表关联（帖子/楼层/收藏/划线/笔记/足迹/历史摘要）优先一步调用 sql（尽量用 JOIN / CTE / UNION 合并查询，减少来回轮次）；结果较大时传 save_to: "/tmp/xxx.tsv" 落盘再交给 sh 精加工。\n'
          '2. 精读正文与个人知识库使用 sh 访问 /current/、/threads/<tid>/{meta,op,posts}.md、/me/{favorites.tsv,notes/,highlights/,footprints/}、/members/<uid>/、/memory/；系统提示词已附完整目录与视图地图，切勿重复 cat /VFS.md 或用 ls 逐层试探已知路径；禁止对 / 或 /threads 执行全库递归 grep/find。\n'
          '3. 最小必要调用原则：单轮可合并的 shell 读取尽量用一条 && / 管道完成（如 `cat /members/<uid>/profile.md && cat /members/<uid>/posts.tsv`）；若 sql 已返回完整所需的 plain_text、统计或笔记内容，无需再重复用 sh 读同一批数据，也不要在拿到足够证据后对已读帖反复调用 forum_sync。\n'
          '4. 本地缓存确实缺页（cached_posts == 0 或明确缺最新回复）或需站内远端搜索时，再显式调用 forum_sync（支持批量 thread_ids），物化后再用 sh 查阅。\n'
          '5. 严格复用工具和文件头标注的 [T#]、[n]、[P#] 引用编号（如 [T1]、[2]、[P1]，勿自造未见编号）。',
      '',
      category: AiPromptCategory.internalControls,
      summary:
          'VFS + SQL + Shell 实验工作流的系统工具使用规范、防冗余核验护栏与引用边界（仅在 VFS 模式或全量预览开启 VFS 时注入）。',
      variables: {'board_list': '当前站点可用版块列表', 'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _internalControlCaution,
    ),
    AiPromptDefinition(
      AiPromptKey.toolSql,
      '工具 · sql（只读语义视图）',
      '在本地只读 SQLite 语义视图（v_threads, v_posts, post_cache_fts, v_thread_snapshots, v_favorites, v_notes, v_highlights, v_reading_log, v_summaries, v_artifacts）上执行只读 SELECT / WITH 查询。零网络，支持可选 save_to 将完整 TSV 写入 /tmp/*.tsv 供 sh 二次加工。可用版块：{{board_list}}。',
      '',
      category: AiPromptCategory.toolSchemas,
      summary: '纯本地只读 SQL 语义视图与 FTS5 检索（query, save_to?, max_rows?）。',
      variables: {'board_list': '当前站点可用版块列表', 'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _toolSchemaCaution,
      isToolSchema: true,
      defaultSchemaJson:
          '{\n'
          '  "type": "object",\n'
          '  "properties": {\n'
          '    "query": {"type": "string", "description": "只读 SELECT 或 WITH ... SELECT 语句，仅可查询 v_* 视图与 post_cache_fts"},\n'
          '    "save_to": {"type": "string", "description": "可选，将完整 TSV 结果落盘到 /tmp/ 路径（如 /tmp/m4.tsv）"},\n'
          '    "max_rows": {"type": "integer", "minimum": 1, "maximum": 500, "description": "最大返回行数（1–500，默认 200）"}\n'
          '  },\n'
          '  "required": ["query"]\n'
          '}',
    ),
    AiPromptDefinition(
      AiPromptKey.toolSh,
      '工具 · sh（虚拟 Shell）',
      '在只读论坛虚拟文件系统（/VFS.md, /current/, /boards/, /threads/<tid>/, /me/, /members/<uid>/, /memory/）与会话可写 /tmp/ 工作区执行纯本地安全 Shell 命令（ls, find, tree, cat, head, tail, sed, grep, rg, cut, sort, uniq, wc, tr, comm, diff, echo, printf, tee, mkdir, rm 及 |、&&、> /tmp/...）。零网络，读帖自动注册可点击引用芯片。',
      '',
      category: AiPromptCategory.toolSchemas,
      summary: '纯本地虚拟 Shell 与 VFS 文件浏览/管道检索/笔记暂存（command）。',
      variables: {'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _toolSchemaCaution,
      isToolSchema: true,
      defaultSchemaJson:
          '{\n'
          '  "type": "object",\n'
          '  "properties": {\n'
          '    "command": {"type": "string", "description": "虚拟 Shell 命令，如 \\"cat /VFS.md\\" 或 \\"grep -in 报价 /threads/3477894/posts.md | head -n 40\\""}\n'
          '  },\n'
          '  "required": ["command"]\n'
          '}',
    ),
    AiPromptDefinition(
      AiPromptKey.toolForumSync,
      '工具 · forum_sync（远端同步）',
      '唯一触碰 4D4Y 远端站点的同步工具：按需拉取缺失帖页/尾楼/增量回复、执行站内远端搜索、拉取作者主题或版块最新增量，并自动物化进 VFS（/threads/<tid>/、/members/<uid>/、/tmp/）。可用版块：{{board_list}}。',
      '',
      category: AiPromptCategory.toolSchemas,
      summary:
          '显式 4D4Y 远端 I/O 与物化（action: fetch_thread|search_remote|fetch_author|board_delta）。',
      variables: {'board_list': '当前站点可用版块列表', 'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
      caution: _toolSchemaCaution,
      isToolSchema: true,
      defaultSchemaJson:
          '{\n'
          '  "type": "object",\n'
          '  "properties": {\n'
          '    "action": {"type": "string", "enum": ["fetch_thread", "search_remote", "fetch_author", "board_delta"], "description": "远端同步动作"},\n'
          '    "thread_ids": {"type": "array", "items": {"type": "string"}, "description": "fetch_thread 批量目标帖子 ID 或 [T#]（最多 6 篇）"},\n'
          '    "thread_id": {"type": "string", "description": "fetch_thread 单篇目标帖子 ID 或 [T#]"},\n'
          '    "mode": {"type": "string", "enum": ["peek", "page", "tail", "delta"], "description": "拉取模式，默认 peek"},\n'
          '    "page": {"type": "integer", "minimum": 1, "description": "mode=page 时的页码"},\n'
          '    "query": {"type": "string", "description": "search_remote 检索关键词"},\n'
          '    "board_id": {"type": "string", "description": "可选版块 ID 或名称（如 {{board_list}}）"},\n'
          '    "user_id": {"type": "string", "description": "fetch_author 目标 UID"},\n'
          '    "hours": {"type": "integer", "minimum": 1, "maximum": 168, "description": "board_delta 回溯小时数，默认 24"}\n'
          '  },\n'
          '  "required": ["action"]\n'
          '}',
    ),
  ];

  String _renderTemplate(String template, Map<String, String> values) =>
      template
          .split('\n')
          .map((line) {
            final variable = RegExp(r'\{\{(\w+)\}\}');
            final placeholders = variable.allMatches(line);
            if (placeholders.isNotEmpty &&
                placeholders.every(
                  (m) => (values[m[1]] ?? '').trim().isEmpty,
                )) {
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
    final raw = override?.fullSystemPrompt?.trim();
    final useFull =
        def.supportsFullOverride &&
        override?.fullOverride == true &&
        raw != null &&
        raw.isNotEmpty;
    final text = useFull
        ? _renderTemplate(raw, values)
        : [
            _renderTemplate(
              override?.customInstruction ?? def.defaultInstruction,
              values,
            ),
            if (def.hasProtocolGuard)
              _renderTemplate(def.protocolGuard, values),
          ].where((s) => s.isNotEmpty).join('\n\n');
    return (
      text: text,
      promptHash: sha256.convert(utf8.encode(text)).toString().substring(0, 12),
    );
  }

  /// Resolves only the editable instruction segment (without [AiPromptDefinition.protocolGuard]),
  /// useful for runtime policy addenda or prefilled user-facing templates whose
  /// protocol guard is appended dynamically by the caller.
  Future<String> resolveInstruction(
    AiPromptKey key, {
    Map<String, String> variables = const {},
  }) async {
    final def = forKey(key);
    if (def == null) return '';
    final override = await store?.load(key);
    final values = {'user_interests': userInterests, ...variables};
    final template = override?.customInstruction.trim().isNotEmpty == true
        ? override!.customInstruction
        : def.defaultInstruction;
    return _renderTemplate(template, values);
  }

  /// Resolves a tool's description and JSON Schema, honoring any custom
  /// overrides stored in [store] (where `customInstruction` overrides the tool
  /// description and `fullSystemPrompt` overrides the JSON Schema when valid).
  Future<({String description, Map<String, Object?> schema})?> resolveToolSpec(
    AiPromptKey key, {
    Map<String, String> variables = const {},
  }) async {
    final def = forKey(key);
    if (def == null || !def.isToolSchema) return null;
    final override = await store?.load(key);
    return assembleToolSpec(def, override, variables: variables);
  }

  /// Synchronously assembles a tool's description and validated JSON Schema.
  /// Falls back cleanly to [AiPromptDefinition.defaultSchemaJson] if custom
  /// JSON is missing or fails validation.
  ({String description, Map<String, Object?> schema}) assembleToolSpec(
    AiPromptDefinition def,
    PromptOverride? override, {
    Map<String, String> variables = const {},
  }) {
    final values = {'user_interests': userInterests, ...variables};
    final descTemplate = override?.customInstruction.trim().isNotEmpty == true
        ? override!.customInstruction
        : def.defaultInstruction;
    final description = _renderTemplate(descTemplate, values);

    final rawSchema =
        (override?.fullOverride == true &&
            override?.fullSystemPrompt?.trim().isNotEmpty == true)
        ? override!.fullSystemPrompt!
        : (def.defaultSchemaJson ?? '{"type":"object","properties":{}}');
    final parsed = parseToolSchemaJson(rawSchema, values: values);
    if (parsed.schema != null) {
      return (description: description, schema: parsed.schema!);
    }
    final fallback = parseToolSchemaJson(
      def.defaultSchemaJson ?? '{"type":"object","properties":{}}',
      values: values,
    );
    return (
      description: description,
      schema:
          fallback.schema ??
          const <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{},
          },
    );
  }

  /// Loads all persisted overrides into a map keyed by [AiPromptKey] for fast
  /// synchronous lookup when constructing agent toolsets.
  Future<Map<AiPromptKey, PromptOverride>> loadOverrideMap() async {
    final list = await store?.list();
    if (list == null || list.isEmpty) return const {};
    return <AiPromptKey, PromptOverride>{for (final o in list) o.key: o};
  }

  /// Validates a JSON Schema string for an agent tool, optionally substituting
  /// `{{var}}` placeholders inside string values before validation.
  static ({Map<String, Object?>? schema, String? error}) parseToolSchemaJson(
    String rawJson, {
    Map<String, String> values = const {},
  }) {
    final trimmed = rawJson.trim();
    if (trimmed.isEmpty) {
      return (schema: null, error: 'JSON Schema 不能为空');
    }
    Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException catch (e) {
      return (schema: null, error: 'JSON 语法错误：${e.message}');
    }
    if (decoded is! Map) {
      return (schema: null, error: '根节点必须是 JSON 对象（{ ... }）');
    }
    final map = _substituteSchemaVariables(decoded, values);
    if (map['type'] != 'object') {
      return (schema: null, error: '根节点必须包含 "type": "object"');
    }
    final props = map['properties'];
    if (props is! Map) {
      return (schema: null, error: '根节点必须包含对象类型的 "properties" 字段');
    }
    final req = map['required'];
    if (req != null && (req is! List || req.any((item) => item is! String))) {
      return (schema: null, error: '"required" 必须是字符串数组');
    }
    return (schema: map, error: null);
  }

  static Map<String, Object?> _substituteSchemaVariables(
    Map<dynamic, dynamic> input,
    Map<String, String> values,
  ) {
    final variable = RegExp(r'\{\{(\w+)\}\}');
    Object? walk(Object? node) {
      if (node is String) {
        return node.replaceAllMapped(
          variable,
          (m) => values[m[1]]?.trim() ?? '',
        );
      }
      if (node is List) {
        return <Object?>[for (final item in node) walk(item)];
      }
      if (node is Map) {
        return <String, Object?>{
          for (final e in node.entries) e.key.toString(): walk(e.value),
        };
      }
      return node;
    }

    return <String, Object?>{
      for (final e in input.entries) e.key.toString(): walk(e.value),
    };
  }

  /// Checks whether [template] references any `{{var}}` keys outside
  /// [AiPromptDefinition.supportedVariables].
  static List<String> findUnknownVariables(
    AiPromptDefinition definition,
    String template,
  ) {
    final allowed = definition.supportedVariables.keys.toSet();
    final found = <String>[];
    for (final match in RegExp(r'\{\{(\w+)\}\}').allMatches(template)) {
      final name = match[1]!;
      if (!allowed.contains(name) && !found.contains(name)) {
        found.add(name);
      }
    }
    return found;
  }
}
