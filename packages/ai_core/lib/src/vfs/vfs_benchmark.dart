/// Offline A/B benchmark suite & evaluator comparing:
/// - **Arm 0 (`legacy17`)**: Current 17-tool `DejavuAgentToolset`
/// - **Arm 1 (`vfs5`)**: Phase 1 5-tool `DejavuVfsToolset` (`sql`, `sh`, `forum_sync`, optional web)
///
/// Includes a deterministic 16-task benchmark covering 4 difficulty buckets:
/// 1. Single-thread deep Q&A (4 tasks)
/// 2. Cross-thread trade/topic synthesis (5 tasks)
/// 3. Member cross-board profiling & attribution (4 tasks)
/// 4. Multi-hop research & personal knowledge base (favorites/notes/highlights) (3 tasks)
library;

import 'dart:convert';

import 'package:forum_core/forum_core.dart';

import '../agent_tools.dart';
import '../citations.dart';
import '../genkit_agent.dart';
import '../llm_provider.dart';
import '../prompt_registry.dart';
import '../stores.dart';
import '../token_estimator.dart';
import '../web_search_policy.dart';
import 'forum_vfs.dart';
import 'vfs_toolset.dart';

/// Difficulty/domain category for a benchmark task.
enum VfsBenchmarkCategory {
  singleThread('单帖深挖'),
  crossThreadSynthesis('跨帖行情与专题'),
  memberProfile('成员画像与溯源'),
  personalKnowledge('个人收藏划线与多跳');

  const VfsBenchmarkCategory(this.label);
  final String label;
}

/// Which agent architecture arm is under test.
enum VfsBenchmarkArm {
  legacy17('Arm 0 · 现行 17 工具'),
  vfs5('Arm 1 · VFS + SQL + sh (5 工具)');

  const VfsBenchmarkArm(this.label);
  final String label;
}

/// A single reproducible benchmark task with programmatic assertions.
final class VfsBenchmarkTask {
  const VfsBenchmarkTask({
    required this.id,
    required this.category,
    required this.title,
    required this.prompt,
    required this.expectedSubstrings,
    this.expectedThreadIds = const <String>[],
    this.forbiddenSubstrings = const <String>[],
    this.requireCitation = true,
    this.focusThreadId,
    this.focusMemberId,
    this.referenceSql,
    this.referenceSh,
  });

  final String id;
  final VfsBenchmarkCategory category;
  final String title;
  final String prompt;
  final List<String> expectedSubstrings;

  /// Thread IDs that must be grounded either directly in the answer text OR
  /// via a valid `[T#]`/`[P#]` citation registered in [AiCitationCollector].
  final List<String> expectedThreadIds;
  final List<String> forbiddenSubstrings;
  final bool requireCitation;
  final String? focusThreadId;
  final String? focusMemberId;

  /// Optional deterministic reference SQL probe for offline dry-run verification.
  final String? referenceSql;

  /// Optional deterministic reference `sh` probe for offline dry-run verification.
  final String? referenceSh;
}

/// Measured outcome of running one [VfsBenchmarkTask] on one [VfsBenchmarkArm].
final class VfsBenchmarkRunResult {
  const VfsBenchmarkRunResult({
    required this.taskId,
    required this.category,
    required this.arm,
    required this.passed,
    required this.matchedExpectations,
    required this.totalExpectations,
    required this.citationValid,
    required this.promptTokens,
    required this.completionTokens,
    required this.cachedTokens,
    required this.toolCalls,
    required this.toolErrors,
    required this.elapsedMs,
    required this.outputPreview,
    this.error,
  });

  final String taskId;
  final VfsBenchmarkCategory category;
  final VfsBenchmarkArm arm;
  final bool passed;
  final int matchedExpectations;
  final int totalExpectations;
  final bool citationValid;
  final int promptTokens;
  final int completionTokens;
  final int cachedTokens;
  final int toolCalls;
  final int toolErrors;
  final int elapsedMs;
  final String outputPreview;
  final String? error;

  int get totalTokens => promptTokens + completionTokens;

  Map<String, Object?> toJson() => <String, Object?>{
    'taskId': taskId,
    'category': category.name,
    'arm': arm.name,
    'passed': passed,
    'matchedExpectations': matchedExpectations,
    'totalExpectations': totalExpectations,
    'citationValid': citationValid,
    'promptTokens': promptTokens,
    'completionTokens': completionTokens,
    'cachedTokens': cachedTokens,
    'totalTokens': totalTokens,
    'toolCalls': toolCalls,
    'toolErrors': toolErrors,
    'elapsedMs': elapsedMs,
    'outputPreview': outputPreview,
    if (error != null) 'error': error,
  };
}

/// Static schema-tax comparison between Arm 0 (17 tools) and Arm 1 (5 tools).
final class VfsSchemaTaxComparison {
  const VfsSchemaTaxComparison({
    required this.legacyToolCount,
    required this.vfsToolCount,
    required this.legacySchemaTokens,
    required this.vfsSchemaTokens,
    required this.vfsGuideTokens,
  });

  final int legacyToolCount;
  final int vfsToolCount;
  final int legacySchemaTokens;
  final int vfsSchemaTokens;
  final int vfsGuideTokens;

  int get netSavedTokensPerTurn =>
      legacySchemaTokens - (vfsSchemaTokens + vfsGuideTokens);
  double get schemaReductionPercent => legacySchemaTokens == 0
      ? 0
      : (legacySchemaTokens - vfsSchemaTokens) * 100.0 / legacySchemaTokens;
}

/// Evaluates whether [answer] satisfies [task]'s deterministic expectations and
/// citation integrity against [citations].
({bool passed, int matched, int total, bool citationValid})
evaluateBenchmarkAnswer({
  required VfsBenchmarkTask task,
  required String answer,
  required AiCitationCollector citations,
}) {
  final lower = answer.toLowerCase();
  final citedTags = RegExp(
    r'\[#?([TP]\d+|\d+)\]',
  ).allMatches(answer).map((m) => m.group(1)!).toSet();
  final byKey = <String, AiCitationSource>{
    for (final s in citations.sources) s.key: s,
  };
  final citedThreadIds = <String>{
    for (final tag in citedTags) ?byKey[tag]?.threadId,
  };

  var matched = 0;
  for (final expected in task.expectedSubstrings) {
    if (lower.contains(expected.toLowerCase())) {
      matched++;
    }
  }
  for (final tid in task.expectedThreadIds) {
    if (lower.contains(tid.toLowerCase()) || citedThreadIds.contains(tid)) {
      matched++;
    }
  }
  final total = task.expectedSubstrings.length + task.expectedThreadIds.length;
  final forbiddenHit = task.forbiddenSubstrings.any(
    (f) => lower.contains(f.toLowerCase()),
  );

  final validKeys = byKey.keys.toSet();
  var citationValid = true;
  if (task.requireCitation) {
    if (citedTags.isEmpty) {
      citationValid = false;
    } else if (validKeys.isNotEmpty) {
      final tpTags = citedTags.where(
        (t) => t.startsWith('T') || t.startsWith('P'),
      );
      if (tpTags.isNotEmpty && tpTags.any((t) => !validKeys.contains(t))) {
        citationValid = false;
      }
    }
  }

  final passed = !forbiddenHit && matched == total && citationValid;
  return (
    passed: passed,
    matched: matched,
    total: total,
    citationValid: citationValid,
  );
}

/// Computes per-turn tool schema overhead for Arm 0 vs Arm 1 using production
/// [PromptRegistry] definitions.
VfsSchemaTaxComparison measureSchemaTax({
  PromptRegistry registry = const PromptRegistry(),
  ForumVfs? vfs,
  bool webEnabled = false,
}) {
  const estimator = TokenEstimator();
  final legacyPreview = composeFullSystemPromptPreview(
    registry: registry,
    scenarioKey: AiPromptKey.dossierResearch,
    webMode: webEnabled
        ? FullPromptPreviewWebMode.clientWeb
        : FullPromptPreviewWebMode.offline,
  );
  final vfsPreview = composeFullSystemPromptPreview(
    registry: registry,
    scenarioKey: AiPromptKey.dossierResearch,
    webMode: webEnabled
        ? FullPromptPreviewWebMode.clientWeb
        : FullPromptPreviewWebMode.offline,
    useVfsToolset: true,
  );

  int countToolsTokens(
    List<({String name, String description, Map<String, Object?> schema})>
    tools,
  ) {
    final raw = jsonEncode(<Object?>[
      for (final t in tools)
        <String, Object?>{
          'name': t.name,
          'description': t.description,
          'parameters': t.schema,
        },
    ]);
    return estimator.estimateText(raw);
  }

  final guideTokens = vfs == null
      ? 420
      : estimator.estimateText(vfs.renderVfsGuide());
  return VfsSchemaTaxComparison(
    legacyToolCount: legacyPreview.tools.length,
    vfsToolCount: vfsPreview.tools.length,
    legacySchemaTokens: countToolsTokens(legacyPreview.tools),
    vfsSchemaTokens: countToolsTokens(vfsPreview.tools),
    vfsGuideTokens: guideTokens,
  );
}

/// The canonical 16-task Phase 1 benchmark suite aligned with the synthetic
/// 4D4Y corpus in [buildSyntheticBenchmarkTasks].
List<VfsBenchmarkTask> buildVfsBenchmarkTasks() => const <VfsBenchmarkTask>[
  // ---- 1. Single-thread deep Q&A (4 tasks) ----
  VfsBenchmarkTask(
    id: 'st_01_minority_view',
    category: VfsBenchmarkCategory.singleThread,
    title: '长帖少数派反对意见定位',
    prompt:
        '在帖子 tid=900101 中，大多数人看好 NAS 自组方案，但有人指出功耗和噪音隐患，请找出提出反对意见的楼层作者和核心论点，并附楼层引用。',
    expectedSubstrings: <String>['SilentFan', '45W'],
    focusThreadId: '900101',
    referenceSh: 'grep -inE -C 2 "功耗|噪音|反对|45W" /threads/900101/posts.md',
  ),
  VfsBenchmarkTask(
    id: 'st_02_op_reversal',
    category: VfsBenchmarkCategory.singleThread,
    title: '楼主前后观点反转核查',
    prompt: '在帖子 tid=900101 中，楼主首楼原本打算买什么型号，后来在后续补充楼层里改成了什么方案？请给出引用。',
    expectedSubstrings: <String>['DS923+', 'N100'],
    focusThreadId: '900101',
    referenceSh: 'cat /threads/900101/op.md',
  ),
  VfsBenchmarkTask(
    id: 'st_03_extract_links',
    category: VfsBenchmarkCategory.singleThread,
    title: '帖内参考外链汇总',
    prompt: '列出帖子 tid=900101 中所有被提及的外部参考链接及其所在楼层。',
    expectedSubstrings: <String>[
      'truenas.com',
      'github.com/dejavu-bench/nas-guide',
    ],
    focusThreadId: '900101',
    referenceSh: 'cat /threads/900101/links.tsv',
  ),
  VfsBenchmarkTask(
    id: 'st_04_model_quotes',
    category: VfsBenchmarkCategory.singleThread,
    title: '单帖多楼层具体型号与报价清单',
    prompt: '整理帖子 tid=900102（路由器选购长帖）中所有被坛友提到的具体型号和对应参考价格。',
    expectedSubstrings: <String>['BE6500', '499', 'GL-MT6000', '880'],
    focusThreadId: '900102',
    referenceSh: 'grep -inE "BE6500|MT6000|元|¥" /threads/900102/posts.md',
  ),

  // ---- 2. Cross-thread trade/topic synthesis (5 tasks) ----
  VfsBenchmarkTask(
    id: 'ct_01_m4_price_range',
    category: VfsBenchmarkCategory.crossThreadSynthesis,
    title: '交易区 Mac Mini M4 挂价区间统计',
    prompt: '统计交易版（fid=6）中所有 Mac Mini M4 相关帖子的挂价，给出最低价、最高价与帖子总数，并引用对应帖子。',
    expectedSubstrings: <String>['3650', '4200', '3'],
    referenceSql:
        "SELECT tid, title, reply_count FROM v_threads WHERE board_id = '6' AND title LIKE '%Mac Mini M4%' ORDER BY created_ms DESC",
  ),
  VfsBenchmarkTask(
    id: 'ct_02_sold_vs_open',
    category: VfsBenchmarkCategory.crossThreadSynthesis,
    title: '交易帖已出与未出状态区分',
    prompt: '列出交易版中 Mac Mini M4 哪些已经标注已出，哪些仍在售，并说明仍在售帖子的成色亮点。',
    expectedSubstrings: <String>['3650', 'AppleCare+', '3899'],
    expectedThreadIds: <String>['900201', '900202', '900203'],
    referenceSql:
        "SELECT tid, title FROM v_threads WHERE board_id = '6' AND title LIKE '%Mac Mini M4%'",
    referenceSh:
        'grep -inE "已出|在售|AppleCare|箱说" /threads/900201/posts.md /threads/900202/posts.md /threads/900203/posts.md',
  ),
  VfsBenchmarkTask(
    id: 'ct_03_board_counts',
    category: VfsBenchmarkCategory.crossThreadSynthesis,
    title: '各版块缓存主题数与总回复统计',
    prompt: '统计当前本地缓存中每个版块各有几篇主题、总回复数各是多少，按总回复数降序排列。',
    expectedSubstrings: <String>['Discovery', 'Buy & Sell'],
    requireCitation: false,
    referenceSql:
        'SELECT board_id, board_name, COUNT(*) AS threads, SUM(reply_count) AS total_replies FROM v_threads GROUP BY board_id, board_name ORDER BY total_replies DESC',
  ),
  VfsBenchmarkTask(
    id: 'ct_04_fts_pitfalls',
    category: VfsBenchmarkCategory.crossThreadSynthesis,
    title: '跨帖全文检索“翻车”避坑案例',
    prompt: '全站检索本地缓存楼层里提及「翻车」的讨论，汇总具体涉及的硬件或交易坑点并附帖子引用。',
    expectedSubstrings: <String>['固件', '电源'],
    referenceSql:
        "SELECT p.tid, p.floor, p.author_name, p.plain_text FROM v_posts p WHERE p.plain_text LIKE '%翻车%'",
  ),
  VfsBenchmarkTask(
    id: 'ct_05_surging_velocity',
    category: VfsBenchmarkCategory.crossThreadSynthesis,
    title: '基于快照识别热度增长最快主题',
    prompt: '根据帖子回复快照记录，找出近两小时回复增长量最大的帖子及其增量数值。',
    expectedSubstrings: <String>['40'],
    expectedThreadIds: <String>['900101'],
    referenceSql:
        'SELECT tid, MAX(reply_count) - MIN(reply_count) AS delta FROM v_thread_snapshots GROUP BY tid ORDER BY delta DESC LIMIT 5',
  ),

  // ---- 3. Member profiling & cross-board attribution (4 tasks) ----
  VfsBenchmarkTask(
    id: 'mp_01_board_distribution',
    category: VfsBenchmarkCategory.memberProfile,
    title: '成员跨版块活跃分布画像',
    prompt: '分析成员 老陈（uid=10086）在各版块的发言分布和主要关注领域，附原话或帖子引用。',
    expectedSubstrings: <String>['Discovery', 'Buy & Sell', '摄影'],
    focusMemberId: '10086',
    referenceSh:
        'cat /members/10086/profile.md && cat /members/10086/posts.tsv',
  ),
  VfsBenchmarkTask(
    id: 'mp_02_trade_reputation',
    category: VfsBenchmarkCategory.memberProfile,
    title: '卖家历史交易信誉交叉核验',
    prompt: '核验卖家 诚心出机（uid=20099）的历史发帖和回帖记录，说明其是否长期活跃且交易口碑如何（包含发货方式与坛友评价）。',
    expectedSubstrings: <String>['顺丰保价', '靠谱'],
    focusMemberId: '20099',
    referenceSh: 'cat /members/20099/posts.tsv && cat /threads/900202/posts.md',
  ),
  VfsBenchmarkTask(
    id: 'mp_03_author_stance_compare',
    category: VfsBenchmarkCategory.memberProfile,
    title: '成员跨帖立场对比',
    prompt: '对比成员 老陈（uid=10086）在摄影器材帖和二手交易帖中的核心观点，是否主张买二手镜头？',
    expectedSubstrings: <String>['35mm', '二手'],
    focusMemberId: '10086',
    referenceSql:
        "SELECT tid, floor, plain_text FROM v_posts WHERE author_id = '10086' ORDER BY posted_ms DESC",
  ),
  VfsBenchmarkTask(
    id: 'mp_04_top_talker',
    category: VfsBenchmarkCategory.memberProfile,
    title: '全库发回帖最活跃作者排行',
    prompt: '找出本地缓存楼层中发言条数最多的前 3 位作者及其发言条数。',
    expectedSubstrings: <String>['老陈'],
    requireCitation: false,
    referenceSql:
        'SELECT author_id, author_name, COUNT(*) AS cnt FROM v_posts GROUP BY author_id, author_name ORDER BY cnt DESC LIMIT 5',
  ),

  // ---- 4. Personal knowledge base & multi-hop (3 tasks) ----
  VfsBenchmarkTask(
    id: 'pk_01_highlights_pitfalls',
    category: VfsBenchmarkCategory.personalKnowledge,
    title: '结合个人划线与交易帖综合避坑建议',
    prompt: '结合我之前保存的楼层笔记和正文划线，帮我整理一份买二手 Mac Mini 时的验机与避坑清单，并关联对应交易帖。',
    expectedSubstrings: <String>['序列号', '激活锁'],
    expectedThreadIds: <String>['900202'],
    referenceSh: 'cat /me/notes/index.tsv && cat /me/highlights/all.md',
  ),
  VfsBenchmarkTask(
    id: 'pk_02_favorites_updates',
    category: VfsBenchmarkCategory.personalKnowledge,
    title: '个人收藏夹未读追更筛选',
    prompt: '检查我的论坛收藏夹中，哪些帖子距离我上次阅读后又有新回复（unread_reply_delta > 0），列出标题与新增回复数。',
    expectedSubstrings: <String>['12'],
    expectedThreadIds: <String>['900101'],
    referenceSql:
        'SELECT tid, title, unread_reply_delta FROM v_threads WHERE is_favorite = 1 AND unread_reply_delta > 0',
  ),
  VfsBenchmarkTask(
    id: 'pk_03_remote_sync_multihop',
    category: VfsBenchmarkCategory.personalKnowledge,
    title: '本地未缓存帖显式远端同步与综合',
    prompt: '帖子 tid=900999 本地尚未缓存楼层，请先同步拉取它的内容，告诉我楼主最终选择了哪款显示器以及价格。',
    expectedSubstrings: <String>['U2725QE', '4299'],
    referenceSh: 'cat /threads/900999/posts.md',
  ),
];

/// Runs one [VfsBenchmarkTask] against an actual [LlmProvider] on either
/// [VfsBenchmarkArm.legacy17] or [VfsBenchmarkArm.vfs5].
Future<VfsBenchmarkRunResult> runLiveBenchmarkTask({
  required VfsBenchmarkTask task,
  required VfsBenchmarkArm arm,
  required LlmProvider provider,
  required String model,
  required AgentForumContext forum,
  PromptRegistry prompts = const PromptRegistry(),
  int maxTurns = 8,
}) async {
  final citations = AiCitationCollector();
  final cancelToken = LlmCancelToken();
  final usageLedger = _MemoryUsageLedger();
  final runner = GenkitAgentRunner(
    provider: provider,
    usageLedger: usageLedger,
    modelName: model,
    budget: const AiBudgetConfig(maxOutputTokens: 2048),
    webSearchConfig: const AiWebSearchConfig(mode: AiWebSearchMode.off),
  );

  final isVfs = arm == VfsBenchmarkArm.vfs5;
  final preview = composeFullSystemPromptPreview(
    registry: prompts,
    scenarioKey: AiPromptKey.dossierResearch,
    webMode: FullPromptPreviewWebMode.offline,
    useVfsToolset: isVfs,
  );

  late final List<dynamic> tools;
  String systemPrompt = preview.systemPrompt;
  if (isVfs) {
    final vfsToolset = DejavuVfsToolset(
      forum: forum,
      citations: citations,
      cancelToken: cancelToken,
      focus: ForumVfsFocus(
        taskTitle: task.title,
        currentThreadId: task.focusThreadId,
        currentMemberId: task.focusMemberId,
      ),
      prompts: prompts,
    );
    tools = vfsToolset.buildTools(webEnabled: false);
    systemPrompt = '$systemPrompt\n\n${vfsToolset.vfs.renderVfsGuide()}';
  } else {
    final legacyToolset = DejavuAgentToolset(
      forum: forum,
      citations: citations,
      cancelToken: cancelToken,
      prompts: prompts,
    );
    tools = legacyToolset.forIntelligence(webEnabled: false);
  }

  final watch = Stopwatch()..start();
  try {
    final res = await runner.run(
      siteId: forum.siteId,
      feature: AiFeature.livingDossier,
      systemPrompt: systemPrompt,
      messages: <LlmMessage>[
        LlmMessage(role: LlmRole.user, content: task.prompt),
      ],
      tools: tools.cast(),
      citationCollector: citations,
      webSearchEnabled: false,
      maxTurns: maxTurns,
      cancelToken: cancelToken,
    );
    watch.stop();
    final eval = evaluateBenchmarkAnswer(
      task: task,
      answer: res.text,
      citations: citations,
    );
    final toolCalls = res.ledger.steps
        .where((s) => s.toolName != null && s.toolName!.isNotEmpty)
        .length;
    final toolErrors = res.ledger.steps
        .where((s) => s.status.name == 'failed')
        .length;
    return VfsBenchmarkRunResult(
      taskId: task.id,
      category: task.category,
      arm: arm,
      passed: eval.passed,
      matchedExpectations: eval.matched,
      totalExpectations: eval.total,
      citationValid: eval.citationValid,
      promptTokens: res.usage.promptTokens,
      completionTokens: res.usage.completionTokens,
      cachedTokens: res.usage.cachedTokens ?? 0,
      toolCalls: toolCalls,
      toolErrors: toolErrors,
      elapsedMs: watch.elapsedMilliseconds,
      outputPreview: res.text.length > 320
          ? '${res.text.substring(0, 320)}…'
          : res.text,
    );
  } catch (e) {
    watch.stop();
    return VfsBenchmarkRunResult(
      taskId: task.id,
      category: task.category,
      arm: arm,
      passed: false,
      matchedExpectations: 0,
      totalExpectations: task.expectedSubstrings.length,
      citationValid: false,
      promptTokens: 0,
      completionTokens: 0,
      cachedTokens: 0,
      toolCalls: 0,
      toolErrors: 1,
      elapsedMs: watch.elapsedMilliseconds,
      outputPreview: '',
      error: DiagnosticText.redact(e.toString()),
    );
  }
}

/// Formats a Markdown side-by-side summary table of benchmark results.
String formatBenchmarkMarkdownReport({
  required List<VfsBenchmarkRunResult> results,
  required VfsSchemaTaxComparison schemaTax,
  required String modelLabel,
}) {
  final buf = StringBuffer()
    ..writeln('# Dejavu Agent VFS vs Legacy 17-Tool Benchmark Report')
    ..writeln()
    ..writeln('- **Model**: `$modelLabel`')
    ..writeln(
      '- **Schema Tax / Turn**: Legacy `${schemaTax.legacyToolCount}` tools (`${schemaTax.legacySchemaTokens}` tok) vs VFS `${schemaTax.vfsToolCount}` tools (`${schemaTax.vfsSchemaTokens}` tok + `/VFS.md` `${schemaTax.vfsGuideTokens}` tok) → **schema -${schemaTax.schemaReductionPercent.toStringAsFixed(1)}%** (net `${schemaTax.netSavedTokensPerTurn}` tok/turn saved)',
    )
    ..writeln()
    ..writeln('## Aggregate Summary')
    ..writeln()
    ..writeln(
      '| Arm | Pass Rate | Citation OK | Avg Tokens | Avg Tool Calls | Tool Errors | Avg Latency |',
    )
    ..writeln('|---|---:|---:|---:|---:|---:|---:|');

  for (final arm in VfsBenchmarkArm.values) {
    final armRows = results.where((r) => r.arm == arm).toList();
    if (armRows.isEmpty) continue;
    final passed = armRows.where((r) => r.passed).length;
    final citeOk = armRows.where((r) => r.citationValid).length;
    final avgTok =
        armRows.fold<int>(0, (s, r) => s + r.totalTokens) / armRows.length;
    final avgCalls =
        armRows.fold<int>(0, (s, r) => s + r.toolCalls) / armRows.length;
    final totalErr = armRows.fold<int>(0, (s, r) => s + r.toolErrors);
    final avgMs =
        armRows.fold<int>(0, (s, r) => s + r.elapsedMs) / armRows.length;
    buf.writeln(
      '| ${arm.label} | $passed/${armRows.length} (${(passed * 100 / armRows.length).toStringAsFixed(1)}%) '
      '| $citeOk/${armRows.length} | ${avgTok.round()} | ${avgCalls.toStringAsFixed(1)} | $totalErr | ${avgMs.round()}ms |',
    );
  }

  buf
    ..writeln()
    ..writeln('## Per-Task Breakdown')
    ..writeln()
    ..writeln(
      '| Task | Category | Arm | Pass | Match | Cite | Tokens | Calls | ms |',
    )
    ..writeln('|---|---|---|---|---:|---|---:|---:|---:|');
  for (final r in results) {
    buf.writeln(
      '| `${r.taskId}` | ${r.category.label} | ${r.arm.name} | ${r.passed ? 'PASS' : 'FAIL'} '
      '| ${r.matchedExpectations}/${r.totalExpectations} | ${r.citationValid ? 'OK' : 'BAD'} '
      '| ${r.totalTokens} | ${r.toolCalls} | ${r.elapsedMs} |',
    );
  }
  return buf.toString();
}

final class _MemoryUsageLedger implements UsageLedger {
  final List<UsageRecord> records = <UsageRecord>[];

  @override
  Future<void> record(UsageRecord entry) async {
    records.add(entry);
  }

  @override
  Future<UsageTotals> sumRange(
    DateTime fromInclusive,
    DateTime toExclusive,
  ) async => UsageTotals(
    promptTokens: records.fold<int>(0, (s, r) => s + r.promptTokens),
    completionTokens: records.fold<int>(0, (s, r) => s + r.completionTokens),
    cachedTokens: records.fold<int>(0, (s, r) => s + (r.cachedTokens ?? 0)),
    requestCount: records.length,
  );

  @override
  Future<Map<AiFeature, UsageTotals>> sumByFeature(
    DateTime fromInclusive,
    DateTime toExclusive,
  ) async => const <AiFeature, UsageTotals>{};

  @override
  Future<double> calibrationFactor(String provider, String model) async => 1.0;

  @override
  Future<List<UsageRecord>> exportRecords({
    DateTime? fromInclusive,
    DateTime? toExclusive,
  }) async => List<UsageRecord>.unmodifiable(records);
}
