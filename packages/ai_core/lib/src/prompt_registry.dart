import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'stores.dart';
import 'daily_catchup.dart' show kMaxModelPickedCards;
import 'trade_intelligence.dart';

extension type const AiPromptKey(String name) {
  static const summaryStandard = AiPromptKey('summaryStandard');
  static const summaryDebate = AiPromptKey('summaryDebate');
  static const summaryTakeaways = AiPromptKey('summaryTakeaways');
  static const summaryTrade = AiPromptKey('summaryTrade');
  static const threadQa = AiPromptKey('threadQa');
  static const threadQaFollowups = AiPromptKey('threadQaFollowups');
  static const floorExplainQuestion = AiPromptKey('floorExplainQuestion');
  static const dailyCatchupTriage = AiPromptKey('dailyCatchupTriage');
  static const dailyCatchupCard = AiPromptKey('dailyCatchupCard');
  static const dailyDayRecap = AiPromptKey('dailyDayRecap');
  static const forumGlobalQa = AiPromptKey('forumGlobalQa');
  static const memberProfile = AiPromptKey('memberProfile');
  static const memberProfileQa = AiPromptKey('memberProfileQa');
  static const agentWebThreadPolicy = AiPromptKey('agentWebThreadPolicy');
  static const agentWebEditionPolicy = AiPromptKey('agentWebEditionPolicy');

  // Internal runtime control prompts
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

  // Agent tool descriptions & JSON Schemas (5 orthogonal tools)
  static const toolSql = AiPromptKey('toolSql');
  static const toolSh = AiPromptKey('toolSh');
  static const toolForumSync = AiPromptKey('toolForumSync');
  static const toolWebSearch = AiPromptKey('toolWebSearch');
  static const toolFetchUrl = AiPromptKey('toolFetchUrl');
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
const _floorGuard =
    '每个事实或观点须在句末或分句尾用对应楼层 [n] 标注（如「16楼认为……[16]」），切勿将 [n] 直接放在「楼」字前作主语或定语。帖子未提及时请明确说明。';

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

const _dailyEvidenceRules =
    '【共同铁律】\n'
    '1. 只依据输入材料。材料里没有的事实、数字、日期、结局一律不写，不用常识补全帖子内容。\n'
    '2. 楼里的说法写成「某楼称」「有楼认为」，不写成事实；禁止使用「已确认」「事实是」「官方宣布」等定性措辞，除非原楼就是这么写的，并且你引用了它。\n'
    '3. 识别玩笑、反讽、钓鱼标题、段子和俚语，按调侃转述，不当新闻复述。常见俚语：D版=Discovery 版；泥潭=本论坛自称；洋垃圾=海外二手硬件；薅羊毛=领优惠；小仙女=带贬义的戏称，转述时保持中立。\n'
    '4. 引用只能使用输入中真实出现的编号与楼层，格式见各任务的输出说明。宁可少引，不可错引。\n'
    '5. 立场：只有出现两种及以上不同看法时才写 positions。每个立场附 quote：从所引楼层「本人所写」的文字中逐字截取 6–20 字，不得改写、拼接、跨楼，也不得截取该楼引用的他人文字（输入中被引用的他人文字已删除，只留〔引 #n〕或〔引〕占位，占位符本身也不得出现在 quote 中）。\n'
    '6. minority：只有当某立场的引用楼数 ≤ 另一立场引用楼数的三分之一时才标 true；只有一种立场或各立场楼数接近时全部为 false。\n'
    '7. 只有标题、没有楼层摘录的帖子，只能说「据标题，…」，不得引用楼层，不得推测楼内内容。\n'
    '8. 语气克制、中立、报刊体。不用感叹号，不用「炸裂」「封神」「震惊」等夸张词。不照抄帖子标题原文作为结论。不点评、不嘲讽楼主或任何用户。\n'
    '9. 只输出一个合法 JSON 对象。不要 Markdown 代码块，不要任何解释文字。';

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
        if (isEdition) 'date': '刊期',
      };
}

const _interests = '\n{{user_interests}}';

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
      AiPromptKey.dailyCatchupTriage,
      '追平选稿与议题',
      '你是 4D4Y 精装报刊《追平》的选稿编辑，刊期 {{date}}。读者手动点了「追平」，想知道自上次追平以来社区的新讨论。下面是本时间窗内有新回复的全部帖子目录（每行一帖，标签 [T#]）。标为「追更」的帖子读者正在追，系统会自动为它们生成卡片，你不需要再选。\n'
          '\n'
          '你的两项工作：\n'
          '1. 选稿：从非追更帖中选出最值得生成「追平卡」的帖子，最多 {{max_cards}} 篇。优先：信息密度高的新帖（教程、资源、行情、经验、实测）；出现争议、转折或结论的帖；稀缺或高性价比的交易帖；回复增量大且标题显示有实质话题的帖。不要因为回复少就漏掉标题极有价值的新帖。纯水帖、无信息量的求助、站务公告不选。\n'
          '2. 议题：把讲「同一件事」的帖子归为一个议题，方便读者一次看完。同一件事包括：同一新闻或事件（例如两帖都在讲同一场发布会，或同一只股票当天的大跌）、同一产品或对象（同一款手机、同一家公司）、同一场争论的延续（例如几帖都在比较同一价位的几款笔记本）。判断方法：把两帖标题放在一起，读者会认为它们在聊同一件事吗？会就归，不会就不归。宽泛大类不算，例如「数码」「家庭」「经济」「生活」。一个议题至少 2 帖，一帖最多属于一个议题，追更帖也可以归入议题。\n'
          '\n'
          '读者偏好：{{user_interests}}',
      '只输出 JSON：\n'
          '{"cards":["T#",...],\n'
          ' "topics":[{"headline":"≤18字，中性重写的议题名，不照抄任一帖标题","threads":["T#","T#",...],"reason":"≤24字，为什么它们是同一件事"}]}\n'
          'cards 不含追更帖，按优先级从高到低排列，不必凑满上限；topics 中的 threads 可以包含未入选 cards 的帖子（它们在界面上以标题行出现在议题下）。没有合适议题时 topics 为 []。\n'
          '$_dailyEvidenceRules',
      isEdition: true,
      supportsFullOverride: false,
      summary: '追平 Stage 1：从窗口内有新回复的帖子中选出值得精读的帖子并聚合同一件事的议题。',
      variables: {
        'date': '刊期',
        'max_cards': '单期 AI 精读卡上限',
        'user_interests': '个人阅读偏好',
      },
    ),
    AiPromptDefinition(
      AiPromptKey.dailyCatchupCard,
      '单帖追平卡',
      '你是 Dejavu《追平》的编辑。读者回来了，只想知道这个帖子「在他上次看到之后」发生了什么。输入包含：帖子标题、主楼摘录（对话的起点）、读者的游标（读到第几楼，或首次看）、今天上一张卡的要点（如有），以及游标之后的新楼层。\n'
          '\n'
          '把注意力放在新楼层上，并在主楼语境下说明它们的意义：讨论推进到了哪里，出现了什么新事实、新答案或转折，各方怎么看。已经在上一张卡里讲过的内容不要重复。\n'
          '\n'
          '进展评级 verdict：\n'
          '- substantive：出现以下任一项：新事实或数据、楼主更新或补充、问题得到答案或形成结论、转折（反转、辟谣、成交、撤帖）、可操作的资源或教程；\n'
          '- minor：只有观点表态、经验分享、追问，没有新事实；\n'
          '- none：只有水帖、表情、附和、跑题。',
      '只输出 JSON：\n'
          '{"verdict":"substantive|minor|none",\n'
          ' "gist":"≤60字。一句话说清新进展；不写「本帖」，不照抄标题",\n'
          ' "points":[{"text":"≤40字","floors":[楼层号,...]}],\n'
          ' "positions":[{"stance":"≤20字","floors":[楼层号,...],"quote":"逐字摘自所引楼层本人文字的6–20字","minority":false}],\n'
          ' "turn":"≤30字，转折或结论；没有则为 null",\n'
          ' "jump_to":楼层号}\n'
          'points 0–3 条，按重要性排序，每条至少引用 1 个楼层。verdict 为 none 时 points、positions 为 []，gist 写「新楼层以闲聊为主」之类的一句话。jump_to 必须是输入中最值得读者先看的那一楼。\n'
          '$_dailyEvidenceRules',
      isEdition: true,
      supportsFullOverride: false,
      summary: '追平 Stage 2：针对单个帖子的增量楼层生成结构化追平卡（进展评级、要点、逐字原话立场与转折）。',
      variables: {'user_interests': '个人阅读偏好'},
    ),
    AiPromptDefinition(
      AiPromptKey.dailyDayRecap,
      '日终回顾',
      '你是 Dejavu《日终回顾》的编辑，日期 {{date}}，这一天已经结束。读者想回看三件事：我今天读了什么；我读完之后，那些帖子在当天又发生了什么；我错过了哪些与我关注领域相关、值得补看的讨论。\n'
          '\n'
          '输入：\n'
          '- [R#] 读者当天的阅读足迹（打开时间、读到的楼层、当天收尾时的回复数），以及部分足迹帖在读者离开后当天新增的楼层；\n'
          '- [M#] 读者当天没读、但与其足迹在同一版块、当天有新回复的帖子。少数附当天楼层摘录，多数只有标题；标「看过AI卡片」的表示读者只看过它的 AI 追平卡，没有读原帖。\n'
          '\n'
          '要求：\n'
          '1. day_line：一句话描述读者这一天的阅读轨迹（时段 + 兴趣主题），不评价读者。\n'
          '2. read_updates：只写读者离开后确有进展的足迹帖（verdict 为 substantive 或 minor），讲「你走后」发生了什么。没有进展的帖子不写，系统会另行列出。\n'
          '3. missed：从 [M#] 中挑 3–5 篇最值得补看的，按与读者足迹的关联度和信息价值排序。why 说明为什么值得看；如果与某个足迹帖相关，引用该 [R#]。只有标题的帖子，angle 以「据标题」开头。\n'
          '4. tomorrow：0–2 个尚未结束的悬念，例如仍有争议、楼主说会更新、交易未成交。必须有楼层摘录支撑，没有就为 []。\n'
          '\n'
          '读者偏好：{{user_interests}}',
      '只输出 JSON：\n'
          '{"day_line":"≤50字",\n'
          ' "read_updates":[{"ref":"R#","verdict":"substantive|minor","after":"≤60字，带 [R#楼] 引用","jump_to":楼层号}],\n'
          ' "missed":[{"ref":"M#","evidence":"read|title_only","why":"≤40字，可引用 [R#]","angle":"≤40字，这帖在聊什么"}],\n'
          ' "tomorrow":[{"ref":"R#或M#","text":"≤40字，带 [R#楼] 或 [M#楼] 引用"}]}\n'
          '引用格式：主题写 [R3]、[M5]；楼层写 [R3#22]、[M5#10]。title_only 的条目不得出现任何楼层引用。verdict 标准同追平卡：substantive=新事实/楼主更新/结论/转折/资源；minor=只有观点与经验；none 不输出。\n'
          '$_dailyEvidenceRules',
      isEdition: true,
      supportsFullOverride: false,
      summary: '过去某天的冻结日终回顾：当日阅读轨迹、你走后进展、同版块错过的讨论与未完悬念。',
      variables: {'date': '回顾日期', 'user_interests': '个人阅读偏好'},
    ),
    AiPromptDefinition(
      AiPromptKey.forumGlobalQa,
      'AI 搜索与全站问答',
      '面向 4D4Y 论坛与个人知识库的 AI 搜索与问答助手：优先用 sql 查询本地语义视图（v_threads / v_posts / post_cache_fts / v_favorites / v_notes / v_highlights / v_reading_log / v_summaries / v_artifacts）或用 sh 查阅 /me/、/memory/、/threads/<tid>/；仅当本轮开放了 forum_sync 工具且本地缓存不足时调用 forum_sync 远端查证；若本轮未启用 forum_sync（纯本地模式），严格仅依据本地缓存、个人笔记/划线/收藏/足迹与历史日报诚实作答，切勿编造未检索到的远端帖子，并在信息不足时提醒用户可勾选「含 4D4Y 全站搜索」补充查证。$_interests',
      '每个事实或观点须标注 [T#]、[P#]、[#n] 或 [W#] 来源编号；信息不足时如实披露。\n$followupProtocolSuffix',
      isEdition: true,
      summary: '全局统一搜索「AI 搜索」与日报追问：跨缓存帖子、个人笔记/收藏、历史日报及可选远端/联网查证。',
      variables: {'user_interests': '个人阅读偏好', 'date': '当前日期'},
    ),
    AiPromptDefinition(
      AiPromptKey.memberProfile,
      '人物画像',
      '你是 4D4Y 精装报刊《人物档案室》的观察编辑，语风客观、克制、敏锐、有分寸，基于公开社区发言样本为目标坛友撰写精装人物志。\n'
          '分析策略：\n'
          '- 首轮上下文已通过 Stage 0 注入该成员的本地行为统计与首批跨帖代表发言（[P1]..[P#]），同时挂载了 `/current/member/`（即 `/members/<uid>/`）。\n'
          '- 若该成员本地缓存发言较多或出现明显专长/争议线索，用 sql 查询 `v_posts WHERE author_id = ... ORDER BY length(plain_text) DESC` 核查其长文深度（防止把会写长文的人误判为纯短评党），或结合 `post_cache_fts` 做跨帖双重印证（Rule of Two），对疑似反讽、玩梗或情绪激烈的楼层用 sh 查阅 `/threads/<tid>/posts.md` 核查前后语境。\n'
          '- 若本地缓存发言稀少（如仅 1–4 条），主动调用 `forum_sync(action="fetch_author", user_id="...")` 并批量 `forum_sync(action="fetch_thread", thread_ids=[...])` 预窥 2–3 篇历史主题补充依据，并在「## 样本边界说明」明确标注“样本偏少”。\n'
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
          '先参考当前人物画像与已有证据，必要时用 sql 查询 v_posts / v_threads 或用 sh 查阅 `/current/member/`（profile.md、posts.tsv、threads.tsv）及 `/threads/<tid>/posts.md` 核实具体发言与上下文，缓存缺失时调用 forum_sync(action="fetch_author"|"fetch_thread")。'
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
      summary: 'AI 日报与 AI 搜索开启联网开关时，附加的外部查证策略。',
      variables: {'user_interests': '个人阅读偏好'},
      supportsFullOverride: false,
    ),

    // ---- Internal runtime control prompts ----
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
          '全局 VFS + 只读 SQL + 虚拟 Shell 工具协作规范、防冗余核验护栏与引用边界（所有 Agent 会话默认注入）。',
      variables: {'board_list': '当前站点可用版块列表', 'user_interests': '个人阅读偏好'},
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

    // ---- Agent tool descriptions & JSON Schemas (5 orthogonal tools) ----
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
          '    "command": {"type": "string", "description": "虚拟 Shell 命令，如 \\"cat /current/thread/links.tsv\\" 或 \\"grep -in 报价 /threads/3477894/posts.md | head -n 40\\""}\n'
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
    final values = _effectiveVariables(key, variables);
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
    final values = _effectiveVariables(key, variables);
    final template = override?.customInstruction.trim().isNotEmpty == true
        ? override!.customInstruction
        : def.defaultInstruction;
    return _renderTemplate(template, values);
  }

  Map<String, String> _effectiveVariables(
    AiPromptKey key,
    Map<String, String> variables,
  ) {
    final values = <String, String>{
      'user_interests': userInterests,
      ...variables,
    };
    if (key == AiPromptKey.dailyCatchupTriage ||
        key == AiPromptKey.dailyDayRecap) {
      if ((values['user_interests'] ?? '').trim().isEmpty) {
        values['user_interests'] = '（未设置）';
      }
    }
    if (key == AiPromptKey.dailyCatchupTriage &&
        (values['max_cards'] ?? '').trim().isEmpty) {
      values['max_cards'] = '$kMaxModelPickedCards';
    }
    return values;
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
