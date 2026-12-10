import 'citations.dart';
import 'prompt_registry.dart';

/// Unified hybrid web-search mode persisted in user preferences.
enum AiWebSearchMode {
  /// Prefer native provider web search (DashScope / OpenAI / OpenRouter / Perplexity / xAI)
  /// and fall back to keyless client-side waterfall on unsupported endpoints.
  auto,

  /// Always use keyless client-side waterfall (SearXNG -> Bing -> DDG -> Wikipedia)
  /// without sending vendor-specific search parameters.
  clientOnly,

  /// Disable web search completely.
  off,
}

/// Configuration for hybrid web search & external link fetching.
final class AiWebSearchConfig {
  const AiWebSearchConfig({
    this.mode = AiWebSearchMode.auto,
    this.searxngUrl = '',
    this.allowJinaReader = false,
  });

  final AiWebSearchMode mode;
  final String searxngUrl;
  final bool allowJinaReader;

  bool get isEnabled => mode != AiWebSearchMode.off;

  AiWebSearchConfig copyWith({
    AiWebSearchMode? mode,
    String? searxngUrl,
    bool? allowJinaReader,
  }) => AiWebSearchConfig(
    mode: mode ?? this.mode,
    searxngUrl: searxngUrl ?? this.searxngUrl,
    allowJinaReader: allowJinaReader ?? this.allowJinaReader,
  );
}

enum NativeWebSearchVendor {
  none,
  dashscope,
  openai,
  openrouter,
  perplexity,
  xai,
}

/// Resolves which native search vendor (if any) a baseUrl belongs to.
/// Strictly returns [NativeWebSearchVendor.none] for DeepSeek, Ollama, and
/// unknown custom endpoints to avoid 400 errors on non-standard fields.
NativeWebSearchVendor detectNativeWebSearchVendor(String baseUrl) {
  final host = Uri.tryParse(baseUrl)?.host.toLowerCase() ?? '';
  if (host == 'dashscope.aliyuncs.com' ||
      host.endsWith('.dashscope.aliyuncs.com')) {
    return NativeWebSearchVendor.dashscope;
  }
  if (host == 'api.openai.com') {
    return NativeWebSearchVendor.openai;
  }
  if (host == 'openrouter.ai' || host.endsWith('.openrouter.ai')) {
    return NativeWebSearchVendor.openrouter;
  }
  if (host == 'api.perplexity.ai' || host.endsWith('.perplexity.ai')) {
    return NativeWebSearchVendor.perplexity;
  }
  if (host == 'api.x.ai' || host.endsWith('.x.ai')) {
    return NativeWebSearchVendor.xai;
  }
  return NativeWebSearchVendor.none;
}

/// Returns human-readable engine status for the lightweight globe toggle tooltip.
String describeActiveWebSearchEngine({
  required AiWebSearchConfig config,
  required String baseUrl,
  bool sessionEnabled = true,
}) {
  if (!sessionEnabled || config.mode == AiWebSearchMode.off) {
    return '联网已关 · 仅基于本帖与本地缓存';
  }
  final vendor = detectNativeWebSearchVendor(baseUrl);
  if (config.mode == AiWebSearchMode.auto &&
      vendor != NativeWebSearchVendor.none) {
    final vendorLabel = switch (vendor) {
      NativeWebSearchVendor.dashscope => '通义原生联网',
      NativeWebSearchVendor.openai => 'OpenAI 原生联网',
      NativeWebSearchVendor.openrouter => 'OpenRouter 原生联网',
      NativeWebSearchVendor.perplexity => 'Perplexity 原生联网',
      NativeWebSearchVendor.xai => 'xAI 原生联网',
      NativeWebSearchVendor.none => '',
    };
    return '联网已开 · $vendorLabel';
  }
  final hasSearx = config.searxngUrl.trim().isNotEmpty;
  return hasSearx
      ? '联网已开 · 端侧免 Key（SearXNG / Bing / DDG）'
      : '联网已开 · 端侧免 Key（Bing / DDG / Wiki）';
}

/// Whether the current request should inject Tier 1 native search parameters
/// instead of registering the Tier 2 client-side `web_search` tool.
bool shouldUseNativeWebSearch({
  required AiWebSearchConfig config,
  required String baseUrl,
  required bool webSearchEnabled,
  bool nativeSearchFailed = false,
}) {
  if (!webSearchEnabled || nativeSearchFailed) return false;
  if (config.mode != AiWebSearchMode.auto) return false;
  return detectNativeWebSearchVendor(baseUrl) != NativeWebSearchVendor.none;
}

/// Builds a conflict-free system-prompt addendum that aligns the model's
/// evidence hierarchy with the active web-search and tool-calling mode.
///
/// Modern strong-instruction models (e.g. GPT-5/6) obey strict "only use the
/// thread" guards over weak trailing notes, causing them either to skip
/// `web_search` or to discard results returned by native `web_search`. When
/// [webSearchEnabled] is true, this explicitly elevates a two-tier evidence
/// priority (thread first, live web search allowed & expected for missing /
/// time-sensitive / external facts) and matches citation syntax to native vs.
/// client-side search.
String buildAgentToolSystemPrompt({
  required String basePrompt,
  required bool webSearchEnabled,
  required bool useNativeWebSearch,
  bool isThreadScope = true,
  String? customWebPolicy,
  String? customEditionToolGuide,
  String? customWebCitationNative,
  String? customWebCitationClient,
  String? customOfflineCitationHint,
}) {
  final lines = <String>[basePrompt.trimRight(), ''];
  if (!isThreadScope) {
    final guide = customEditionToolGuide?.trim() ?? '';
    lines.add('【论坛工具调用规范】');
    if (guide.isNotEmpty) {
      lines.add(guide);
    } else {
      lines.addAll(const <String>[
        '- 材料中的帖子已标注真实 `thread_id` 与 `board_id`；如需补看某篇候选帖正文或最新进展，请直接传该 `thread_id`（或材料编号如 `T4`）调用 `peek_thread`，不要用长标题去 `search_forum_cache` 反查。',
        '- `search_forum_cache` 仅用于 1–2 个核心关键词的历史跨帖检索；上下文已提供的目标日期阅读足迹与候选目录无需重复调用 `get_reading_footprint` 或 `list_board_threads`。',
      ]);
    }
  }
  if (webSearchEnabled) {
    final trimmedPolicy = customWebPolicy?.trim() ?? '';
    if (isThreadScope) {
      lines.add('【联网检索已开启 · 证据优先级】');
      if (trimmedPolicy.isNotEmpty) {
        lines.add(trimmedPolicy);
      } else {
        lines.addAll(const <String>[
          '- 优先依据本帖内容回答，帖内事实或观点须用对应楼层 [n] 标注；若通过工具查阅了关联帖子请用 [T#] 标注。',
          '- 当本帖未提及、帖内价格/参数/状态可能已过时，或用户询问帖外事实、最新行情或明确要求联网查证时，上述「严格依据本帖 / 未提及仅说明」限制自动放宽：请主动使用联网搜索工具核实，并将检索到的最新事实写入回答，明确区分「帖内信息」与「联网核实结果」（若存在时间差或冲突请如实披露）。',
        ]);
      }
    } else {
      lines.add('【联网检索已开启】');
      lines.add(
        trimmedPolicy.isNotEmpty
            ? trimmedPolicy
            : '- 以论坛材料 [T#] 为主；当涉及外部事件、最新行情、官方发布或需核验背景事实时，请主动使用联网搜索补充核实并标注时间口径。',
      );
    }
    if (useNativeWebSearch) {
      final nativeRule = customWebCitationNative?.trim() ?? '';
      lines.add(
        nativeRule.isNotEmpty
            ? nativeRule
            : '- 联网核实的外部结论请附带可验证的来源链接（如 Markdown 链接）；仅当调用端侧 `fetch_url` 工具拿到 `[W#]` 编号时才使用 `[W#]` 标注，不要凭空编造未返回的 `[W#]` 编号。',
      );
    } else {
      final clientRule = customWebCitationClient?.trim() ?? '';
      lines.add(
        clientRule.isNotEmpty
            ? clientRule
            : '- 调用 `web_search` 或 `fetch_url` 查阅到的联网与外链证据请使用工具返回的 [W#] 标注。',
      );
    }
  } else {
    final offlineHint = customOfflineCitationHint?.trim() ?? '';
    lines.add(
      offlineHint.isNotEmpty
          ? offlineHint
          : (isThreadScope
                ? '若你调用工具查阅了关联帖子请使用 [T#] 标注。'
                : '若你调用工具查阅了关联历史帖请使用 [T#] 标注。'),
    );
  }
  return lines.join(String.fromCharCode(10));
}

/// Resolves all internal agent & web policy prompt overrides from [prompts]
/// and assembles the full system prompt for an agent run.
Future<String> resolveAgentToolSystemPrompt({
  required PromptRegistry prompts,
  required String basePrompt,
  required bool webSearchEnabled,
  required bool useNativeWebSearch,
  bool isThreadScope = true,
}) async {
  final customWebPolicy = webSearchEnabled
      ? await prompts.resolveInstruction(
          isThreadScope
              ? AiPromptKey.agentWebThreadPolicy
              : AiPromptKey.agentWebEditionPolicy,
        )
      : null;
  final customEditionToolGuide = !isThreadScope
      ? await prompts.resolveInstruction(AiPromptKey.agentEditionToolGuide)
      : null;
  final customWebCitationNative = webSearchEnabled && useNativeWebSearch
      ? await prompts.resolveInstruction(AiPromptKey.agentWebCitationNative)
      : null;
  final customWebCitationClient = webSearchEnabled && !useNativeWebSearch
      ? await prompts.resolveInstruction(AiPromptKey.agentWebCitationClient)
      : null;
  final customOfflineCitationHint = !webSearchEnabled
      ? await prompts.resolveInstruction(AiPromptKey.agentOfflineCitationHint)
      : null;
  return buildAgentToolSystemPrompt(
    basePrompt: basePrompt,
    webSearchEnabled: webSearchEnabled,
    useNativeWebSearch: useNativeWebSearch,
    isThreadScope: isThreadScope,
    customWebPolicy: customWebPolicy,
    customEditionToolGuide: customEditionToolGuide,
    customWebCitationNative: customWebCitationNative,
    customWebCitationClient: customWebCitationClient,
    customOfflineCitationHint: customOfflineCitationHint,
  );
}

/// Runtime web/tool mode for full system-prompt composition preview.
enum FullPromptPreviewWebMode {
  /// No web search; forum/local tools only.
  offline('关闭联网（仅站内工具）'),

  /// Client-side keyless waterfall (`web_search` + `fetch_url`).
  clientWeb('端侧联网（[W#] 工具）'),

  /// Vendor native web search (Markdown links + `fetch_url`).
  nativeWeb('原生联网（厂商引擎）');

  const FullPromptPreviewWebMode(this.label);
  final String label;
}

/// Complete assembled runtime system prompt + attached tool specs for a
/// production AI workflow scenario.
final class FullSystemPromptPreview {
  const FullSystemPromptPreview({
    required this.scenarioKey,
    required this.scenarioTitle,
    required this.systemPrompt,
    required this.includedPromptKeys,
    required this.tools,
  });

  final AiPromptKey scenarioKey;
  final String scenarioTitle;
  final String systemPrompt;
  final List<AiPromptKey> includedPromptKeys;
  final List<({String name, String description, Map<String, Object?> schema})>
  tools;
}

/// Composes the exact end-to-end runtime System Prompt and attached Agent tool
/// declarations for a main production scenario, combining every relevant prompt
/// piece (base instruction, protocol guard, trade extension addendum, forum
/// tool guide, web policy, citation rule, and tool descriptions/schemas).
FullSystemPromptPreview composeFullSystemPromptPreview({
  required PromptRegistry registry,
  required AiPromptKey scenarioKey,
  Map<AiPromptKey, PromptOverride> overrides =
      const <AiPromptKey, PromptOverride>{},
  FullPromptPreviewWebMode webMode = FullPromptPreviewWebMode.clientWeb,
  Map<String, String> variables = const <String, String>{},
  bool includeTradeExtension = true,
  bool useVfsToolset = false,
}) {
  final def = registry.forKey(scenarioKey);
  if (def == null) {
    throw ArgumentError('未注册场景提示词 ${scenarioKey.name}');
  }

  final included = <AiPromptKey>[scenarioKey];
  String resolvePart(AiPromptKey key) {
    final partDef = registry.forKey(key);
    if (partDef == null) return '';
    final override = overrides[key];
    final template = override?.customInstruction.trim().isNotEmpty == true
        ? override!.customInstruction
        : partDef.defaultInstruction;
    return registry
        .assemble(key, PromptOverride(key, template), variables: variables)
        .text;
  }

  String resolveInstructionOnly(AiPromptKey key) {
    final partDef = registry.forKey(key);
    if (partDef == null) return '';
    final override = overrides[key];
    final template = override?.customInstruction.trim().isNotEmpty == true
        ? override!.customInstruction
        : partDef.defaultInstruction;
    final values = <String, String>{
      'user_interests': registry.userInterests,
      ...variables,
    };
    return template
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
  }

  final effectiveVars = Map<String, String>.of(variables);
  if (includeTradeExtension) {
    if (scenarioKey == AiPromptKey.watchlistRadar &&
        registry.forKey(AiPromptKey.tradeWatchlistAddendum) != null) {
      included.add(AiPromptKey.tradeWatchlistAddendum);
      effectiveVars['extension_instruction'] = resolveInstructionOnly(
        AiPromptKey.tradeWatchlistAddendum,
      );
    } else if (scenarioKey == AiPromptKey.topicBroadsheet &&
        registry.forKey(AiPromptKey.tradeBroadsheetAddendum) != null) {
      included.add(AiPromptKey.tradeBroadsheetAddendum);
      effectiveVars['extension_instruction'] = resolveInstructionOnly(
        AiPromptKey.tradeBroadsheetAddendum,
      );
    }
  }

  final base = registry
      .assemble(scenarioKey, overrides[scenarioKey], variables: effectiveVars)
      .text;

  // Standalone non-agent prompts (followup refresh / floor explain) do not wrap
  // with buildAgentToolSystemPrompt.
  if (scenarioKey == AiPromptKey.threadQaFollowups ||
      scenarioKey == AiPromptKey.floorExplainQuestion) {
    return FullSystemPromptPreview(
      scenarioKey: scenarioKey,
      scenarioTitle: def.title,
      systemPrompt: base,
      includedPromptKeys: included,
      tools: const [],
    );
  }

  final isThreadScope = !def.isEdition;
  final webEnabled = webMode != FullPromptPreviewWebMode.offline;
  final useNative = webMode == FullPromptPreviewWebMode.nativeWeb;

  String? customEditionGuide;
  if (useVfsToolset) {
    included.add(AiPromptKey.agentVfsToolGuide);
    customEditionGuide = resolvePart(AiPromptKey.agentVfsToolGuide);
  } else if (!isThreadScope) {
    included.add(AiPromptKey.agentEditionToolGuide);
    customEditionGuide = resolvePart(AiPromptKey.agentEditionToolGuide);
  }

  String? customWebPolicy;
  String? customNativeCite;
  String? customClientCite;
  String? customOfflineHint;
  if (webEnabled) {
    final policyKey = isThreadScope
        ? AiPromptKey.agentWebThreadPolicy
        : AiPromptKey.agentWebEditionPolicy;
    included.add(policyKey);
    customWebPolicy = resolveInstructionOnly(policyKey);
    if (useNative) {
      included.add(AiPromptKey.agentWebCitationNative);
      customNativeCite = resolveInstructionOnly(
        AiPromptKey.agentWebCitationNative,
      );
    } else {
      included.add(AiPromptKey.agentWebCitationClient);
      customClientCite = resolveInstructionOnly(
        AiPromptKey.agentWebCitationClient,
      );
    }
  } else {
    included.add(AiPromptKey.agentOfflineCitationHint);
    customOfflineHint = resolveInstructionOnly(
      AiPromptKey.agentOfflineCitationHint,
    );
  }

  final systemPrompt = buildAgentToolSystemPrompt(
    basePrompt: base,
    webSearchEnabled: webEnabled,
    useNativeWebSearch: useNative,
    isThreadScope: useVfsToolset ? false : isThreadScope,
    customWebPolicy: customWebPolicy,
    customEditionToolGuide: customEditionGuide,
    customWebCitationNative: customNativeCite,
    customWebCitationClient: customClientCite,
    customOfflineCitationHint: customOfflineHint,
  );

  final toolEntries = <(String, AiPromptKey)>[
    if (useVfsToolset) ...[
      ('sql', AiPromptKey.toolSql),
      ('sh', AiPromptKey.toolSh),
      ('forum_sync', AiPromptKey.toolForumSync),
      if (webEnabled && !useNative) ('web_search', AiPromptKey.toolWebSearch),
      if (webEnabled) ('fetch_url', AiPromptKey.toolFetchUrl),
    ] else if (scenarioKey == AiPromptKey.memberProfile ||
        scenarioKey == AiPromptKey.memberProfileQa) ...[
      ('get_user_activity_stats', AiPromptKey.toolGetUserActivityStats),
      ('get_user_cached_posts', AiPromptKey.toolGetUserCachedPosts),
      ('search_user_cached_posts', AiPromptKey.toolSearchUserCachedPosts),
      ('get_author_threads', AiPromptKey.toolGetAuthorThreads),
      ('peek_thread', AiPromptKey.toolPeekThread),
      ('read_thread_floors', AiPromptKey.toolReadThreadFloors),
      ('search_local_memory', AiPromptKey.toolSearchLocalMemory),
      if (webEnabled && !useNative) ('web_search', AiPromptKey.toolWebSearch),
      if (webEnabled) ('fetch_url', AiPromptKey.toolFetchUrl),
    ] else if (scenarioKey == AiPromptKey.threadQa) ...[
      ('read_thread_floors', AiPromptKey.toolReadThreadFloors),
      ('search_thread_floors', AiPromptKey.toolSearchThreadFloors),
      ('get_thread_links', AiPromptKey.toolGetThreadLinks),
      ('search_forum_cache', AiPromptKey.toolSearchForumCache),
      ('search_local_memory', AiPromptKey.toolSearchLocalMemory),
      ('get_author_threads', AiPromptKey.toolGetAuthorThreads),
      ('get_user_activity_stats', AiPromptKey.toolGetUserActivityStats),
      ('get_user_cached_posts', AiPromptKey.toolGetUserCachedPosts),
      ('search_user_cached_posts', AiPromptKey.toolSearchUserCachedPosts),
      ('peek_thread', AiPromptKey.toolPeekThread),
      if (webEnabled) ('fetch_url', AiPromptKey.toolFetchUrl),
      if (webEnabled && !useNative) ('web_search', AiPromptKey.toolWebSearch),
    ] else if (isThreadScope) ...[
      ('get_thread_links', AiPromptKey.toolGetThreadLinks),
      if (scenarioKey == AiPromptKey.summaryTrade)
        ('search_forum_cache', AiPromptKey.toolSearchForumCache),
      if (webEnabled) ('fetch_url', AiPromptKey.toolFetchUrl),
      if (webEnabled && !useNative) ('web_search', AiPromptKey.toolWebSearch),
    ] else ...[
      ('get_board_delta', AiPromptKey.toolGetBoardDelta),
      ('search_forum_remote', AiPromptKey.toolSearchForumRemote),
      ('read_thread_delta', AiPromptKey.toolReadThreadDelta),
      ('read_thread_floors', AiPromptKey.toolReadThreadFloors),
      ('search_thread_floors', AiPromptKey.toolSearchThreadFloors),
      ('search_local_memory', AiPromptKey.toolSearchLocalMemory),
      ('get_author_threads', AiPromptKey.toolGetAuthorThreads),
      ('get_user_activity_stats', AiPromptKey.toolGetUserActivityStats),
      ('get_user_cached_posts', AiPromptKey.toolGetUserCachedPosts),
      ('search_user_cached_posts', AiPromptKey.toolSearchUserCachedPosts),
      ('get_reading_footprint', AiPromptKey.toolGetReadingFootprint),
      ('search_forum_cache', AiPromptKey.toolSearchForumCache),
      ('list_board_threads', AiPromptKey.toolListBoardThreads),
      ('peek_thread', AiPromptKey.toolPeekThread),
      ('get_thread_links', AiPromptKey.toolGetThreadLinks),
      if (webEnabled && !useNative) ('web_search', AiPromptKey.toolWebSearch),
      if (webEnabled) ('fetch_url', AiPromptKey.toolFetchUrl),
    ],
  ];

  final tools =
      <({String name, String description, Map<String, Object?> schema})>[];
  for (final (name, key) in toolEntries) {
    final toolDef = registry.forKey(key);
    if (toolDef == null) continue;
    included.add(key);
    final spec = registry.assembleToolSpec(
      toolDef,
      overrides[key],
      variables: effectiveVars,
    );
    tools.add((name: name, description: spec.description, schema: spec.schema));
  }

  return FullSystemPromptPreview(
    scenarioKey: scenarioKey,
    scenarioTitle: def.title,
    systemPrompt: systemPrompt,
    includedPromptKeys: included,
    tools: tools,
  );
}

/// Decorates the outgoing Chat Completions JSON body with vendor-specific
/// Tier 1 native web search fields.
void decorateNativeWebSearchBody(
  Map<String, dynamic> body,
  NativeWebSearchVendor vendor,
) {
  switch (vendor) {
    case NativeWebSearchVendor.dashscope:
      body['enable_search'] = true;
      body['search_options'] = const <String, Object?>{
        'enable_source': true,
        'enable_citation': true,
      };
    case NativeWebSearchVendor.openai:
      body['web_search_options'] = const <String, Object?>{};
    case NativeWebSearchVendor.openrouter:
      body['plugins'] = const <Map<String, Object?>>[
        <String, Object?>{'id': 'web', 'max_results': 5},
      ];
    case NativeWebSearchVendor.perplexity:
    case NativeWebSearchVendor.xai:
    case NativeWebSearchVendor.none:
      break;
  }
}

/// Extracts native web citations from provider responses (DashScope search_info,
/// OpenAI annotations, Perplexity/xAI citations) into [AiCitationSource] entries.
List<AiCitationSource> extractNativeWebCitations(
  Map<String, dynamic> payload,
  AiCitationCollector collector,
) {
  final added = <AiCitationSource>[];

  void addItem({
    required String url,
    String title = '',
    String excerpt = '',
    String meta = '厂商原生联网',
  }) {
    final trimmed = url.trim();
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return;
    }
    added.add(
      collector.registerWeb(
        url: trimmed,
        title: title.trim(),
        excerpt: excerpt.trim(),
        meta: meta,
      ),
    );
  }

  // Perplexity / xAI top-level `citations`: List<String | Map>
  final rawCitations = payload['citations'];
  if (rawCitations is List) {
    for (final item in rawCitations) {
      if (item is String) {
        addItem(url: item);
      } else if (item is Map) {
        addItem(
          url: item['url']?.toString() ?? '',
          title: item['title']?.toString() ?? '',
          excerpt:
              item['snippet']?.toString() ?? item['text']?.toString() ?? '',
        );
      }
    }
  }

  // DashScope `search_info.search_results`
  final searchInfo = payload['search_info'];
  if (searchInfo is Map) {
    final results = searchInfo['search_results'];
    if (results is List) {
      for (final item in results.whereType<Map<dynamic, dynamic>>()) {
        addItem(
          url: item['url']?.toString() ?? '',
          title: item['title']?.toString() ?? '',
          excerpt:
              item['snippet']?.toString() ??
              item['site_name']?.toString() ??
              '',
          meta: '通义原生联网',
        );
      }
    }
  }

  // OpenAI / OpenRouter `choices[].message.annotations` or `delta.annotations`
  final choices = payload['choices'];
  if (choices is List) {
    for (final choice in choices.whereType<Map<dynamic, dynamic>>()) {
      for (final container in [choice['message'], choice['delta']]) {
        if (container is! Map) continue;
        final annotations = container['annotations'];
        if (annotations is! List) continue;
        for (final ann in annotations.whereType<Map<dynamic, dynamic>>()) {
          final urlCitation = ann['url_citation'];
          if (urlCitation is Map) {
            addItem(
              url: urlCitation['url']?.toString() ?? '',
              title: urlCitation['title']?.toString() ?? '',
              excerpt: urlCitation['content']?.toString() ?? '',
              meta: '原生联网引用',
            );
          } else if (ann['url'] != null) {
            addItem(
              url: ann['url']?.toString() ?? '',
              title: ann['title']?.toString() ?? '',
              excerpt: ann['snippet']?.toString() ?? '',
              meta: '原生联网引用',
            );
          }
        }
      }
    }
  }

  return added;
}
