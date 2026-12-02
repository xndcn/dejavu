import 'citations.dart';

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
