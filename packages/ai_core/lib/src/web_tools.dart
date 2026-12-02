import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:enough_convert/enough_convert.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import 'citations.dart';
import 'llm_provider.dart';
import 'web_search_policy.dart';

/// Structured result item returned by Tier 2 client-side keyless web search.
final class WebSearchHit {
  const WebSearchHit({
    required this.title,
    required this.url,
    required this.domain,
    required this.snippet,
    required this.source,
  });

  final String title;
  final String url;
  final String domain;
  final String snippet;
  final String source;
}

/// Outcome of a Tier 2 waterfall web search call.
final class WebSearchResponse {
  const WebSearchResponse({
    required this.hits,
    required this.usedSource,
    this.notes = const <String>[],
  });

  final List<WebSearchHit> hits;
  final String usedSource;
  final List<String> notes;
}

/// Pure-Dart client-side keyless web search waterfall:
/// 1. Optional user-configured SearXNG (`/search?q=...&format=json`)
/// 2. Bing public HTML search (China/Chinese-friendly)
/// 3. DuckDuckGo Lite / HTML
/// 4. Wikipedia MediaWiki Action API (zh + en)
///
/// Strictly respects anti-bot boundaries: HTTP 403/429 or CAPTCHA/challenge
/// pages immediately short-circuit to the next source with transparent notes.
class ClientWebSearchEngine {
  ClientWebSearchEngine({
    http.Client Function()? clientFactory,
    this.perSourceTimeout = const Duration(seconds: 4),
    this.useIsolateParsing = true,
  }) : _clientFactory = clientFactory ?? http.Client.new;

  final http.Client Function() _clientFactory;
  final Duration perSourceTimeout;
  final bool useIsolateParsing;

  static const String _desktopUa =
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  static const Map<String, String> _defaultHeaders = <String, String>{
    'User-Agent': _desktopUa,
    'Accept':
        'text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8',
    'Accept-Language': 'zh-CN,zh;q=0.9,en-US;q=0.8,en;q=0.7',
  };

  Future<WebSearchResponse> search(
    String query, {
    required AiWebSearchConfig config,
    String? freshness,
    int maxResults = 5,
    LlmCancelToken? cancelToken,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return const WebSearchResponse(
        hits: <WebSearchHit>[],
        usedSource: 'none',
        notes: <String>['空查询已跳过'],
      );
    }
    final capped = maxResults.clamp(1, 5);
    final notes = <String>[];

    // 1. User-configured SearXNG
    final searxBase = config.searxngUrl.trim();
    if (searxBase.isNotEmpty) {
      final res = await _trySearxng(
        searxBase,
        trimmed,
        freshness: freshness,
        maxResults: capped,
        cancelToken: cancelToken,
        notes: notes,
      );
      if (res.isNotEmpty) {
        return WebSearchResponse(
          hits: _dedupeAndCap(res, capped),
          usedSource: 'SearXNG',
          notes: notes,
        );
      }
    }

    // 2. Bing public web search
    final bingHits = await _tryBing(
      trimmed,
      maxResults: capped,
      cancelToken: cancelToken,
      notes: notes,
    );
    if (bingHits.isNotEmpty) {
      return WebSearchResponse(
        hits: _dedupeAndCap(bingHits, capped),
        usedSource: 'Bing',
        notes: notes,
      );
    }

    // 3. DuckDuckGo Lite
    final ddgHits = await _tryDuckDuckGo(
      trimmed,
      maxResults: capped,
      cancelToken: cancelToken,
      notes: notes,
    );
    if (ddgHits.isNotEmpty) {
      return WebSearchResponse(
        hits: _dedupeAndCap(ddgHits, capped),
        usedSource: 'DuckDuckGo',
        notes: notes,
      );
    }

    // 4. Wikipedia MediaWiki API (zh then en)
    final wikiHits = await _tryWikipedia(
      trimmed,
      maxResults: capped,
      cancelToken: cancelToken,
      notes: notes,
    );
    if (wikiHits.isNotEmpty) {
      return WebSearchResponse(
        hits: _dedupeAndCap(wikiHits, capped),
        usedSource: 'Wikipedia',
        notes: notes,
      );
    }

    return WebSearchResponse(
      hits: const <WebSearchHit>[],
      usedSource: 'none',
      notes: notes,
    );
  }

  Future<List<WebSearchHit>> _trySearxng(
    String baseUrl,
    String query, {
    String? freshness,
    required int maxResults,
    LlmCancelToken? cancelToken,
    required List<String> notes,
  }) async {
    final base = Uri.tryParse(baseUrl);
    if (base == null || (base.scheme != 'http' && base.scheme != 'https')) {
      notes.add('SearXNG URL 无效');
      return const <WebSearchHit>[];
    }
    final normalizedPath = base.path.endsWith('/search')
        ? base.path
        : '${base.path.replaceFirst(RegExp(r'/+$'), '')}/search';
    final uri = base.replace(
      path: normalizedPath,
      queryParameters: <String, String>{
        'q': query,
        'format': 'json',
        if (freshness != null && freshness.isNotEmpty) 'time_range': freshness,
      },
    );
    final body = await _getText(
      uri,
      sourceName: 'SearXNG',
      cancelToken: cancelToken,
      notes: notes,
    );
    if (body == null) return const <WebSearchHit>[];
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map) return const <WebSearchHit>[];
      final results = decoded['results'];
      if (results is! List) return const <WebSearchHit>[];
      final hits = <WebSearchHit>[];
      for (final item in results.whereType<Map<dynamic, dynamic>>()) {
        final url = item['url']?.toString().trim() ?? '';
        final title = item['title']?.toString().trim() ?? '';
        final snippet = item['content']?.toString().trim() ?? '';
        if (!_isValidHttpUrl(url) || title.isEmpty) continue;
        hits.add(
          WebSearchHit(
            title: title,
            url: url,
            domain: extractWebDomain(url),
            snippet: _clipSnippet(snippet),
            source: 'SearXNG',
          ),
        );
        if (hits.length >= maxResults) break;
      }
      return hits;
    } catch (_) {
      notes.add('SearXNG 返回格式无法解析');
      return const <WebSearchHit>[];
    }
  }

  Future<List<WebSearchHit>> _tryBing(
    String query, {
    required int maxResults,
    LlmCancelToken? cancelToken,
    required List<String> notes,
  }) async {
    final uri = Uri.https('www.bing.com', '/search', <String, String>{
      'q': query,
      'setlang': 'zh-Hans',
    });
    final html = await _getText(
      uri,
      sourceName: 'Bing',
      cancelToken: cancelToken,
      notes: notes,
    );
    if (html == null) return const <WebSearchHit>[];
    if (_looksLikeAntiBotChallenge(html)) {
      notes.add('Bing 触发人机校验，已安全短路切换下一来源');
      return const <WebSearchHit>[];
    }
    return _parseInIsolate(() => parseBingSearchHtml(html, maxResults));
  }

  Future<List<WebSearchHit>> _tryDuckDuckGo(
    String query, {
    required int maxResults,
    LlmCancelToken? cancelToken,
    required List<String> notes,
  }) async {
    final uri = Uri.https('lite.duckduckgo.com', '/lite/', <String, String>{
      'q': query,
    });
    final html = await _getText(
      uri,
      sourceName: 'DuckDuckGo',
      cancelToken: cancelToken,
      notes: notes,
    );
    if (html == null) return const <WebSearchHit>[];
    if (_looksLikeAntiBotChallenge(html)) {
      notes.add('DuckDuckGo 触发人机校验，已安全短路切换下一来源');
      return const <WebSearchHit>[];
    }
    return _parseInIsolate(() => parseDuckDuckGoLiteHtml(html, maxResults));
  }

  Future<List<WebSearchHit>> _tryWikipedia(
    String query, {
    required int maxResults,
    LlmCancelToken? cancelToken,
    required List<String> notes,
  }) async {
    final prefersZh = RegExp(r'[\u4e00-\u9fff]').hasMatch(query);
    final hosts = prefersZh
        ? const <String>['zh.wikipedia.org', 'en.wikipedia.org']
        : const <String>['en.wikipedia.org', 'zh.wikipedia.org'];
    for (final host in hosts) {
      final uri = Uri.https(host, '/w/api.php', <String, String>{
        'action': 'query',
        'list': 'search',
        'srsearch': query,
        'srlimit': '$maxResults',
        'format': 'json',
        'utf8': '1',
      });
      final body = await _getText(
        uri,
        sourceName: host,
        cancelToken: cancelToken,
        notes: notes,
      );
      if (body == null) continue;
      final parsed = parseWikipediaSearchJson(body, host, maxResults);
      if (parsed.isNotEmpty) return parsed;
    }
    return const <WebSearchHit>[];
  }

  Future<String?> _getText(
    Uri uri, {
    required String sourceName,
    LlmCancelToken? cancelToken,
    required List<String> notes,
  }) async {
    if (cancelToken?.isCancelled == true) {
      throw const LlmCancelledException();
    }
    final client = _clientFactory();
    final detach = cancelToken?.addListener(client.close);
    try {
      final resp = await client
          .get(uri, headers: _defaultHeaders)
          .timeout(perSourceTimeout);
      if (cancelToken?.isCancelled == true) {
        throw const LlmCancelledException();
      }
      if (resp.statusCode == 403 || resp.statusCode == 429) {
        notes.add('$sourceName 返回 HTTP ${resp.statusCode}，已短路降级');
        return null;
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        notes.add('$sourceName 不可用 (HTTP ${resp.statusCode})');
        return null;
      }
      return decodeHttpBodyBytes(resp.bodyBytes, resp.headers['content-type']);
    } on LlmCancelledException {
      rethrow;
    } on TimeoutException {
      notes.add('$sourceName 超时 (${perSourceTimeout.inSeconds}s)');
      return null;
    } catch (_) {
      if (cancelToken?.isCancelled == true) {
        throw const LlmCancelledException();
      }
      notes.add('$sourceName 请求失败');
      return null;
    } finally {
      detach?.call();
      client.close();
    }
  }

  Future<T> _parseInIsolate<T>(T Function() fn) async {
    if (!useIsolateParsing) return fn();
    return Isolate.run(fn);
  }

  static List<WebSearchHit> _dedupeAndCap(List<WebSearchHit> hits, int max) {
    final seen = <String>{};
    final out = <WebSearchHit>[];
    for (final h in hits) {
      final norm = h.url.trim();
      if (seen.add(norm)) {
        out.add(h);
        if (out.length >= max) break;
      }
    }
    return out;
  }
}

/// Parses Bing organic search results, filtering ads and decoding `u=a1...` redirect wrappers.
List<WebSearchHit> parseBingSearchHtml(String html, int maxResults) {
  final doc = html_parser.parse(html);
  final hits = <WebSearchHit>[];
  for (final li in doc.querySelectorAll('li.b_algo')) {
    final anchor = li.querySelector('h2 a');
    if (anchor == null) continue;
    final rawHref = anchor.attributes['href']?.trim() ?? '';
    final url = unwrapBingRedirectUrl(rawHref);
    if (!_isValidHttpUrl(url)) continue;
    final title = anchor.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (title.isEmpty) continue;
    final caption =
        li.querySelector('.b_caption p')?.text ??
        li.querySelector('p')?.text ??
        '';
    hits.add(
      WebSearchHit(
        title: title,
        url: url,
        domain: extractWebDomain(url),
        snippet: _clipSnippet(caption),
        source: 'Bing',
      ),
    );
    if (hits.length >= maxResults) break;
  }
  return hits;
}

/// Decodes Bing `/ck/a?...&u=a1<base64url>` redirect URLs to their true destination.
String unwrapBingRedirectUrl(String href) {
  final uri = Uri.tryParse(href);
  if (uri == null) return href;
  if (uri.host.endsWith('bing.com') && uri.path.startsWith('/ck/a')) {
    final u = uri.queryParameters['u'];
    if (u != null && u.startsWith('a1') && u.length > 2) {
      final payload = u.substring(2);
      final padded = payload.padRight((payload.length + 3) ~/ 4 * 4, '=');
      try {
        final decoded = utf8.decode(base64Url.decode(padded));
        if (_isValidHttpUrl(decoded)) return decoded;
      } catch (_) {}
    }
  }
  return href;
}

/// Parses DuckDuckGo Lite HTML search results (and falls back to DDG HTML classes).
List<WebSearchHit> parseDuckDuckGoLiteHtml(String html, int maxResults) {
  final doc = html_parser.parse(html);
  final hits = <WebSearchHit>[];
  final links = doc.querySelectorAll('a.result-link');
  final snippets = doc.querySelectorAll('td.result-snippet');
  for (var i = 0; i < links.length; i++) {
    final rawHref = links[i].attributes['href']?.trim() ?? '';
    final url = unwrapDuckDuckGoUrl(rawHref);
    if (!_isValidHttpUrl(url)) continue;
    final title = links[i].text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (title.isEmpty) continue;
    final snippet = i < snippets.length ? snippets[i].text : '';
    hits.add(
      WebSearchHit(
        title: title,
        url: url,
        domain: extractWebDomain(url),
        snippet: _clipSnippet(snippet),
        source: 'DuckDuckGo',
      ),
    );
    if (hits.length >= maxResults) break;
  }
  if (hits.isNotEmpty) return hits;

  // Fallback for html.duckduckgo.com markup.
  for (final block in doc.querySelectorAll('.result')) {
    final a = block.querySelector('a.result__a');
    if (a == null) continue;
    final url = unwrapDuckDuckGoUrl(a.attributes['href']?.trim() ?? '');
    if (!_isValidHttpUrl(url)) continue;
    final title = a.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (title.isEmpty) continue;
    final snippet = block.querySelector('.result__snippet')?.text ?? '';
    hits.add(
      WebSearchHit(
        title: title,
        url: url,
        domain: extractWebDomain(url),
        snippet: _clipSnippet(snippet),
        source: 'DuckDuckGo',
      ),
    );
    if (hits.length >= maxResults) break;
  }
  return hits;
}

String unwrapDuckDuckGoUrl(String href) {
  var candidate = href;
  if (candidate.startsWith('//')) candidate = 'https:$candidate';
  final uri = Uri.tryParse(candidate);
  if (uri == null) return candidate;
  final uddg = uri.queryParameters['uddg'];
  if (uddg != null && uddg.isNotEmpty) {
    final decoded = Uri.decodeComponent(uddg);
    if (_isValidHttpUrl(decoded)) return decoded;
  }
  return candidate;
}

List<WebSearchHit> parseWikipediaSearchJson(
  String rawJson,
  String host,
  int maxResults,
) {
  try {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map) return const <WebSearchHit>[];
    final query = decoded['query'];
    if (query is! Map) return const <WebSearchHit>[];
    final search = query['search'];
    if (search is! List) return const <WebSearchHit>[];
    final hits = <WebSearchHit>[];
    for (final item in search.whereType<Map<dynamic, dynamic>>()) {
      final title = item['title']?.toString().trim() ?? '';
      if (title.isEmpty) continue;
      final rawSnippet = item['snippet']?.toString() ?? '';
      final plainSnippet = html_parser.parseFragment(rawSnippet).text ?? '';
      final url =
          'https://$host/wiki/${Uri.encodeComponent(title.replaceAll(' ', '_'))}';
      hits.add(
        WebSearchHit(
          title: title,
          url: url,
          domain: host,
          snippet: _clipSnippet(plainSnippet),
          source: 'Wikipedia',
        ),
      );
      if (hits.length >= maxResults) break;
    }
    return hits;
  } catch (_) {
    return const <WebSearchHit>[];
  }
}

/// Decodes response bytes using Content-Type charset, HTML `<meta charset>`,
/// or UTF-8 with automatic GBK fallback.
String decodeHttpBodyBytes(List<int> bytes, String? contentTypeHeader) {
  final ct = (contentTypeHeader ?? '').toLowerCase();
  final declaresGbk =
      ct.contains('gbk') || ct.contains('gb2312') || ct.contains('gb18030');
  if (declaresGbk) {
    return const GbkCodec(allowInvalid: true).decode(bytes);
  }
  final asciiHead = String.fromCharCodes(
    bytes.take(2048).map((b) => b < 128 ? b : 32),
  ).toLowerCase();
  if (RegExp(
    r'charset\s*=\s*["\x27]?(gbk|gb2312|gb18030)',
  ).hasMatch(asciiHead)) {
    return const GbkCodec(allowInvalid: true).decode(bytes);
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return const GbkCodec(allowInvalid: true).decode(bytes);
  }
}

/// Result of fetching and extracting an external URL via Tier 3 `fetch_url`.
final class UrlFetchResult {
  const UrlFetchResult({
    required this.url,
    required this.domain,
    required this.title,
    required this.content,
    required this.excerpt,
    required this.via,
    this.ok = true,
    this.error,
  });

  final String url;
  final String domain;
  final String title;
  final String content;
  final String excerpt;
  final String via;
  final bool ok;
  final String? error;
}

typedef DnsLookupFn = Future<List<InternetAddress>> Function(String host);

/// Tier 3 external URL reader with strict SSRF protection, 1.5 MiB byte cap,
/// UTF-8/GBK decoding, local Readability extraction, GitHub public repo API
/// fast-path, and optional opt-in `r.jina.ai` fallback (disabled by default).
class ExternalUrlFetcher {
  ExternalUrlFetcher({
    http.Client Function()? clientFactory,
    DnsLookupFn? dnsLookup,
    this.timeout = const Duration(seconds: 8),
    this.maxBytes = 1572864, // 1.5 MiB
    this.maxChars = 3500,
    this.useIsolateParsing = true,
  }) : _clientFactory = clientFactory ?? http.Client.new,
       _dnsLookup = dnsLookup ?? InternetAddress.lookup;

  final http.Client Function() _clientFactory;
  final DnsLookupFn _dnsLookup;
  final Duration timeout;
  final int maxBytes;
  final int maxChars;
  final bool useIsolateParsing;

  static const String _desktopUa =
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  /// Validates that [uri] uses http/https and none of its resolved IPs fall in
  /// loopback, RFC1918 private, link-local, or ULA ranges.
  Future<String?> validateSsrf(Uri uri) async {
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      return '仅允许读取 http 或 https 链接';
    }
    final host = uri.host.trim().toLowerCase();
    if (host.isEmpty) return '链接缺少主机名';
    if (host == 'localhost' ||
        host.endsWith('.local') ||
        host.endsWith('.internal')) {
      return '出于安全策略，已拒绝访问内网或本地地址';
    }
    final literal = InternetAddress.tryParse(host);
    if (literal != null) {
      if (isBlockedIpAddress(literal)) {
        return '出于安全策略，已拒绝访问私有/回环网段 IP';
      }
      return null;
    }
    try {
      final addresses = await _dnsLookup(
        host,
      ).timeout(const Duration(seconds: 3));
      if (addresses.isEmpty) return '无法解析目标域名';
      for (final addr in addresses) {
        if (isBlockedIpAddress(addr)) {
          return '出于安全策略，目标域名解析到了私有或回环网段，已拒绝访问';
        }
      }
      return null;
    } catch (_) {
      return '域名解析失败，无法安全校验目标地址';
    }
  }

  /// Checks IPv4 (`127.0.0.0/8`, `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`,
  /// `169.254.0.0/16`, `0.0.0.0/8`) and IPv6 (`::1`, `fc00::/7`, `fe80::/10`, `::`,
  /// IPv4-mapped `::ffff:0:0/96`).
  static bool isBlockedIpAddress(InternetAddress address) {
    final raw = address.rawAddress;
    if (address.type == InternetAddressType.IPv4 && raw.length == 4) {
      return _isBlockedIpv4Bytes(raw[0], raw[1], raw[2], raw[3]);
    }
    if (address.type == InternetAddressType.IPv6 && raw.length == 16) {
      // :: (unspecified) or ::1 (loopback)
      var allZeroPrefix = true;
      for (var i = 0; i < 15; i++) {
        if (raw[i] != 0) {
          allZeroPrefix = false;
          break;
        }
      }
      if (allZeroPrefix && (raw[15] == 0 || raw[15] == 1)) return true;
      // fc00::/7 (Unique local address)
      if ((raw[0] & 0xFE) == 0xFC) return true;
      // fe80::/10 (Link-local)
      if (raw[0] == 0xFE && (raw[1] & 0xC0) == 0x80) return true;
      // IPv4-mapped IPv6 ::ffff:a.b.c.d
      var isMapped = true;
      for (var i = 0; i < 10; i++) {
        if (raw[i] != 0) {
          isMapped = false;
          break;
        }
      }
      if (isMapped && raw[10] == 0xFF && raw[11] == 0xFF) {
        return _isBlockedIpv4Bytes(raw[12], raw[13], raw[14], raw[15]);
      }
    }
    return false;
  }

  static bool _isBlockedIpv4Bytes(int a, int b, int c, int d) {
    if (a == 127) return true; // 127.0.0.0/8 loopback
    if (a == 10) return true; // 10.0.0.0/8 private
    if (a == 0) return true; // 0.0.0.0/8 current network
    if (a == 172 && b >= 16 && b <= 31) return true; // 172.16.0.0/12
    if (a == 192 && b == 168) return true; // 192.168.0.0/16
    if (a == 169 && b == 254) return true; // 169.254.0.0/16 link-local
    if (a == 100 && b >= 64 && b <= 127) return true; // 100.64.0.0/10 CGNAT
    return false;
  }

  Future<UrlFetchResult> fetch(
    String rawUrl, {
    bool allowJinaReader = false,
    LlmCancelToken? cancelToken,
  }) async {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) {
      return UrlFetchResult(
        url: rawUrl,
        domain: '',
        title: '',
        content: '',
        excerpt: '',
        via: 'error',
        ok: false,
        error: '无效的 URL',
      );
    }
    final domain = extractWebDomain(uri.toString());
    final ssrfError = await validateSsrf(uri);
    if (ssrfError != null) {
      return UrlFetchResult(
        url: uri.toString(),
        domain: domain,
        title: domain,
        content: '',
        excerpt: '',
        via: 'blocked',
        ok: false,
        error: ssrfError,
      );
    }

    // Fast path for github.com/<owner>/<repo>
    final ghResult = await _tryGitHubRepoApi(uri, cancelToken: cancelToken);
    if (ghResult != null) return ghResult;

    final fetched = await _downloadCapped(uri, cancelToken: cancelToken);
    if (!fetched.ok) {
      return UrlFetchResult(
        url: uri.toString(),
        domain: domain,
        title: domain,
        content: '',
        excerpt: '',
        via: 'direct',
        ok: false,
        error: fetched.error ?? '网页读取失败',
      );
    }

    final decoded = decodeHttpBodyBytes(fetched.bytes, fetched.contentType);
    if (_looksLikeAntiBotChallenge(decoded)) {
      return UrlFetchResult(
        url: uri.toString(),
        domain: domain,
        title: domain,
        content: '',
        excerpt: '',
        via: 'blocked',
        ok: false,
        error: '目标网页触发人机校验或反爬验证，已安全中止读取',
      );
    }

    final extracted = useIsolateParsing
        ? await Isolate.run(() => extractReadableHtml(decoded, maxChars))
        : extractReadableHtml(decoded, maxChars);

    if (extracted.body.runes.length >= 120) {
      final title = extracted.title.isNotEmpty ? extracted.title : domain;
      return UrlFetchResult(
        url: uri.toString(),
        domain: domain,
        title: title,
        content: extracted.body,
        excerpt: _clipSnippet(
          extracted.description.isNotEmpty
              ? extracted.description
              : extracted.body,
          maxRunes: 180,
        ),
        via: '帖内外链直读',
      );
    }

    if (allowJinaReader) {
      final jinaUri = Uri.parse('https://r.jina.ai/${uri.toString()}');
      final jinaFetched = await _downloadCapped(
        jinaUri,
        cancelToken: cancelToken,
      );
      if (jinaFetched.ok) {
        final jinaText = decodeHttpBodyBytes(
          jinaFetched.bytes,
          jinaFetched.contentType,
        ).trim();
        if (jinaText.isNotEmpty && !_looksLikeAntiBotChallenge(jinaText)) {
          final clipped = _clipRunes(jinaText, maxChars);
          return UrlFetchResult(
            url: uri.toString(),
            domain: domain,
            title: extracted.title.isNotEmpty ? extracted.title : domain,
            content: clipped,
            excerpt: _clipSnippet(clipped, maxRunes: 180),
            via: 'r.jina.ai 辅助读取',
          );
        }
      }
    }

    if (extracted.body.isNotEmpty || extracted.description.isNotEmpty) {
      final combined = [
        if (extracted.description.isNotEmpty) extracted.description,
        if (extracted.body.isNotEmpty) extracted.body,
      ].join('\n\n');
      return UrlFetchResult(
        url: uri.toString(),
        domain: domain,
        title: extracted.title.isNotEmpty ? extracted.title : domain,
        content: _clipRunes(combined, maxChars),
        excerpt: _clipSnippet(combined, maxRunes: 180),
        via: '帖内外链直读',
      );
    }

    return UrlFetchResult(
      url: uri.toString(),
      domain: domain,
      title: extracted.title.isNotEmpty ? extracted.title : domain,
      content: '',
      excerpt: '',
      via: 'direct',
      ok: false,
      error: '该网页可能需要登录或纯前端动态渲染，本地无法提取有效正文',
    );
  }

  Future<UrlFetchResult?> _tryGitHubRepoApi(
    Uri uri, {
    LlmCancelToken? cancelToken,
  }) async {
    if (uri.host.toLowerCase() != 'github.com') return null;
    final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segs.length != 2) return null;
    final owner = segs[0];
    final repo = segs[1].replaceFirst(RegExp(r'\.git$'), '');
    if (const {
      'topics',
      'search',
      'explore',
      'settings',
      'orgs',
    }.contains(owner)) {
      return null;
    }
    final apiUri = Uri.https('api.github.com', '/repos/$owner/$repo');
    final resp = await _downloadCapped(apiUri, cancelToken: cancelToken);
    if (!resp.ok) return null;
    try {
      final map = jsonDecode(utf8.decode(resp.bytes)) as Map<String, dynamic>;
      final fullName = map['full_name']?.toString() ?? '$owner/$repo';
      final desc = map['description']?.toString() ?? '';
      final stars = map['stargazers_count'];
      final lang = map['language']?.toString() ?? '';
      final license = (map['license'] as Map?)?['spdx_id']?.toString() ?? '';
      final updated = map['pushed_at']?.toString() ?? '';
      final summary = [
        'GitHub 仓库：$fullName',
        if (desc.isNotEmpty) '简介：$desc',
        if (stars != null) 'Stars：$stars',
        if (lang.isNotEmpty) '主要语言：$lang',
        if (license.isNotEmpty) '协议：$license',
        if (updated.isNotEmpty) '最近推送：$updated',
      ].join('\n');
      return UrlFetchResult(
        url: uri.toString(),
        domain: 'github.com',
        title: fullName,
        content: summary,
        excerpt: desc.isNotEmpty ? desc : summary,
        via: 'GitHub 公开 API',
      );
    } catch (_) {
      return null;
    }
  }

  Future<({bool ok, List<int> bytes, String? contentType, String? error})>
  _downloadCapped(Uri uri, {LlmCancelToken? cancelToken}) async {
    if (cancelToken?.isCancelled == true) {
      throw const LlmCancelledException();
    }
    final client = _clientFactory();
    final detach = cancelToken?.addListener(client.close);
    try {
      final req = http.Request('GET', uri)
        ..headers['User-Agent'] = _desktopUa
        ..headers['Accept'] =
            'text/html,application/xhtml+xml,application/json,text/plain;q=0.9,*/*;q=0.8'
        ..headers['Accept-Language'] = 'zh-CN,zh;q=0.9,en;q=0.8';
      final streamed = await client.send(req).timeout(timeout);
      if (streamed.statusCode == 403 || streamed.statusCode == 429) {
        return (
          ok: false,
          bytes: const <int>[],
          contentType: null,
          error: '目标站点返回 HTTP ${streamed.statusCode}（访问受限或频率限制）',
        );
      }
      if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
        return (
          ok: false,
          bytes: const <int>[],
          contentType: null,
          error: '目标网页返回 HTTP ${streamed.statusCode}',
        );
      }
      final collected = <int>[];
      await for (final chunk in streamed.stream.timeout(timeout)) {
        if (cancelToken?.isCancelled == true) {
          throw const LlmCancelledException();
        }
        final remaining = maxBytes - collected.length;
        if (remaining <= 0) break;
        if (chunk.length <= remaining) {
          collected.addAll(chunk);
        } else {
          collected.addAll(chunk.sublist(0, remaining));
          break;
        }
      }
      return (
        ok: true,
        bytes: collected,
        contentType: streamed.headers['content-type'],
        error: null,
      );
    } on LlmCancelledException {
      rethrow;
    } on TimeoutException {
      return (
        ok: false,
        bytes: const <int>[],
        contentType: null,
        error: '读取网页超时 (${timeout.inSeconds}s)',
      );
    } catch (_) {
      if (cancelToken?.isCancelled == true) {
        throw const LlmCancelledException();
      }
      return (
        ok: false,
        bytes: const <int>[],
        contentType: null,
        error: '网络连接失败，无法读取该外链',
      );
    } finally {
      detach?.call();
      client.close();
    }
  }
}

/// Local pure-Dart HTML readability extractor stripping boilerplate nodes.
({String title, String description, String body}) extractReadableHtml(
  String html,
  int maxChars,
) {
  final doc = html_parser.parse(html);
  final title =
      doc
          .querySelector('meta[property="og:title"]')
          ?.attributes['content']
          ?.trim() ??
      doc.querySelector('title')?.text.replaceAll(RegExp(r'\s+'), ' ').trim() ??
      '';
  final description =
      doc
          .querySelector('meta[property="og:description"]')
          ?.attributes['content']
          ?.trim() ??
      doc
          .querySelector('meta[name="description"]')
          ?.attributes['content']
          ?.trim() ??
      '';

  for (final selector in const <String>[
    'script',
    'style',
    'noscript',
    'nav',
    'footer',
    'aside',
    'iframe',
    'svg',
    'form',
  ]) {
    for (final node in doc.querySelectorAll(selector)) {
      node.remove();
    }
  }

  final mainNode =
      doc.querySelector('article') ??
      doc.querySelector('main') ??
      doc.querySelector('[role="main"]') ??
      doc.body;
  final rawText = mainNode?.text ?? '';
  final normalized = rawText
      .replaceAll('\r\n', '\n')
      .split('\n')
      .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((l) => l.isNotEmpty)
      .join('\n');
  return (
    title: title,
    description: description,
    body: _clipRunes(normalized, maxChars),
  );
}

bool _looksLikeAntiBotChallenge(String body) {
  final lower = body.toLowerCase();
  return lower.contains('cf-turnstile') ||
      lower.contains('just a moment...') ||
      lower.contains('challenge-platform') ||
      lower.contains('verify you are human') ||
      lower.contains('g-recaptcha') ||
      lower.contains('hcaptcha') ||
      lower.contains('please complete the captcha') ||
      lower.contains('人机验证') ||
      lower.contains('安全验证');
}

bool _isValidHttpUrl(String url) {
  final uri = Uri.tryParse(url);
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}

String _clipSnippet(String raw, {int maxRunes = 160}) {
  final clean = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  return _clipRunes(clean, maxRunes);
}

String _clipRunes(String text, int maxRunes) {
  final runes = text.runes.toList();
  if (runes.length <= maxRunes) return text;
  return '${String.fromCharCodes(runes.take(maxRunes))}…';
}
