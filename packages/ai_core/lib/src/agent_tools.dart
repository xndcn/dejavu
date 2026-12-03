import 'dart:async';

import 'package:forum_core/forum_core.dart';
import 'package:genkit/lite.dart' as gk;
import 'package:schemantic/schemantic.dart';

import 'citations.dart';
import 'intelligence_source.dart';
import 'llm_provider.dart';
import 'post_compressor.dart';
import 'post_excerpt_builder.dart';
import 'prompt_registry.dart';
import 'web_search_policy.dart';
import 'web_tools.dart';

/// Pure-Dart data provider interface backing all 9 agent tools.
/// Implemented in the app layer over `ForumRepository` / `IntelligenceSource`,
/// and easily mocked in unit tests.
abstract interface class AgentForumContext {
  String get siteId;
  BoardCatalog get catalog;

  /// Optional current thread context (set during Thread QA / Thread Summary).
  String? get currentThreadId;
  List<Post> get currentThreadPosts;
  Map<int, String> get currentPostIdsBySequence;

  /// Reads cached posts for [threadId] (optionally fetching page 1 if allowed).
  Future<({ThreadSummary? meta, List<Post> posts, bool fromCache})> peekThread(
    String threadId, {
    bool includeTail = false,
    LlmCancelToken? cancelToken,
  });

  /// Reads a specific page (1-based) of posts for [threadId].
  Future<List<Post>> readThreadPage(
    String threadId,
    int page, {
    LlmCancelToken? cancelToken,
  });

  /// Lists board thread metadata (no post body) within [hours].
  Future<List<ThreadSummary>> listBoardThreads({
    required String boardId,
    required ThreadListSort sort,
    required int hours,
    bool unreadOnly = false,
    LlmCancelToken? cancelToken,
  });

  /// Pure-local Drift cache search over historical threads.
  Future<List<ThreadSummary>> searchForumCache({
    required String query,
    String? boardId,
    bool soldOnly = false,
    int limit = 15,
  });

  /// Pure-local reading footprint & reply-delta alerts for [dateKey].
  Future<
    ({
      List<DailyFootprint> reads,
      int activeSeconds,
      List<({ThreadSummary thread, int delta})> alerts,
    })
  >
  readingFootprint(String dateKey, {int minReplyDelta = 5});
}

/// Extracted link / embed item from Content IR (`TextRun.href` / `EmbedBlock.url`).
final class ThreadExtractedLink {
  const ThreadExtractedLink({
    required this.url,
    required this.title,
    required this.floor,
    required this.kind,
  });

  final String url;
  final String title;
  final int floor;
  final String kind;
}

/// Pure-local helper extracting external URLs and video embeds from Content IR.
List<ThreadExtractedLink> extractThreadLinks(
  List<Post> posts, {
  Map<String, int>? seqByPostId,
}) {
  final seen = <String>{};
  final out = <ThreadExtractedLink>[];

  void addLink(String url, String title, int floor, String kind) {
    final trimmed = url.trim();
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return;
    }
    if (seen.add(trimmed)) {
      out.add(
        ThreadExtractedLink(
          url: trimmed,
          title: title.trim().isEmpty
              ? extractWebDomain(trimmed)
              : title.trim(),
          floor: floor,
          kind: kind,
        ),
      );
    }
  }

  void visitBlocks(List<Block> blocks, int floor) {
    for (final b in blocks) {
      switch (b) {
        case TextBlock(:final inlines):
          for (final inline in inlines) {
            if (inline is TextRun &&
                inline.href != null &&
                inline.href!.isNotEmpty) {
              addLink(inline.href!, inline.text, floor, 'link');
            }
          }
        case EmbedBlock(:final url, :final title, :final platform, :final kind):
          final embedLabel = platform?.name ?? kind.name;
          addLink(url, title ?? embedLabel, floor, 'embed:$embedLabel');
        case QuoteBlock(:final blocks):
          visitBlocks(blocks, floor);
        default:
          break;
      }
    }
  }

  for (var i = 0; i < posts.length; i++) {
    final p = posts[i];
    final seq = seqByPostId?[p.id] ?? p.floor ?? (i + 1);
    visitBlocks(p.content.blocks, seq);
  }
  return out;
}

/// Builds the 9 pure-Dart Genkit tools with concurrency guards, per-session
/// call caps, shared [LlmCancelToken], and [AiCitationCollector] registration.
class DejavuAgentToolset {
  DejavuAgentToolset({
    required this.forum,
    required this.citations,
    required this.cancelToken,
    this.webSearchConfig = const AiWebSearchConfig(),
    ClientWebSearchEngine? webSearchEngine,
    ExternalUrlFetcher? urlFetcher,
    this.onFloorSequencesUpdated,
    Map<String, String> threadAliases = const <String, String>{},
    this.prompts = const PromptRegistry(),
    Map<AiPromptKey, PromptOverride> promptOverrides =
        const <AiPromptKey, PromptOverride>{},
  }) : _webSearchEngine = webSearchEngine ?? ClientWebSearchEngine(),
       _urlFetcher = urlFetcher ?? ExternalUrlFetcher(),
       _promptOverrides = promptOverrides,
       _threadAliases = <String, String>{
         for (final e in threadAliases.entries)
           _normalizeThreadAlias(e.key): e.value.trim(),
       };

  final AgentForumContext forum;
  final AiCitationCollector citations;
  final LlmCancelToken cancelToken;
  final AiWebSearchConfig webSearchConfig;
  final PromptRegistry prompts;
  final Map<AiPromptKey, PromptOverride> _promptOverrides;
  final ClientWebSearchEngine _webSearchEngine;
  final ExternalUrlFetcher _urlFetcher;
  final void Function(Map<int, String> postIdsBySequence)?
  onFloorSequencesUpdated;
  final Map<String, String> _threadAliases;

  static String _normalizeThreadAlias(String raw) => raw
      .trim()
      .replaceAll(RegExp(r'^\[|\]$'), '')
      .replaceFirst(RegExp(r'^#'), '')
      .trim()
      .toUpperCase();

  /// Resolves a `thread_id` argument that may be a real ID (`"3473854"`) or a
  /// prompt material alias (`"T4"` / `"[T4]"`). Returns an actionable error
  /// when a `[T#]` alias is unknown instead of firing a 404 network request.
  ({String? threadId, String? error}) _resolveThreadId(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return (threadId: null, error: '缺少 thread_id，请提供帖子 ID 或材料编号（如 T4）。');
    }
    final normalizedAlias = _normalizeThreadAlias(trimmed);
    final mapped = _threadAliases[normalizedAlias];
    if (mapped != null && mapped.isNotEmpty) {
      return (threadId: mapped, error: null);
    }
    final isBracketedCitation = RegExp(
      r'^\[T\d+\]$',
      caseSensitive: false,
    ).hasMatch(trimmed);
    final isUpperAlias = RegExp(r'^T\d+$').hasMatch(trimmed);
    if (isBracketedCitation || (_threadAliases.isNotEmpty && isUpperAlias)) {
      final hint = _threadAliases.isEmpty
          ? '当前上下文未提供 [$normalizedAlias] 映射，请先调用 list_board_threads 或 search_forum_cache 获取真实 thread_id。'
          : '未找到材料编号 [$normalizedAlias]，请使用材料中标注的真实 thread_id（如 thread_id=...）或有效材料编号。';
      return (threadId: null, error: hint);
    }
    final strippedTid = trimmed.replaceFirst(
      RegExp(r'^(tid=|thread_id=|#)', caseSensitive: false),
      '',
    );
    return (threadId: strippedTid.trim(), error: null);
  }

  /// Resolves a board argument that may be a canonical ID (`"2"`), a human
  /// board name (`"Discovery"` / `"Buy & Sell"`), or `"all"`.
  ({String? boardId, String? error}) _resolveBoardId(
    String raw, {
    required bool allowEmpty,
    bool allowAll = false,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return allowEmpty
          ? (boardId: null, error: null)
          : (
              boardId: forum.catalog.intelligenceBoardIds.firstOrNull ?? '',
              error: null,
            );
    }
    if (allowAll &&
        const <String>{'all', '全部', '*'}.contains(trimmed.toLowerCase())) {
      return (boardId: 'all', error: null);
    }
    final resolved = forum.catalog.resolveBoardId(trimmed);
    if (resolved != null) {
      return (boardId: resolved, error: null);
    }
    // Keep numeric / unknown IDs working when the catalog hasn't discovered a
    // subforum yet (e.g. fid=7 / fid=59), but reject obvious mistyped names.
    if (RegExp(r'^\d+$').hasMatch(trimmed)) {
      return (boardId: trimmed, error: null);
    }
    return (
      boardId: null,
      error:
          '未知版块「$trimmed」。可用版块：${_boardCatalogSummary()}（请传入数字 board_id 或上述版块名${allowAll ? '，或 "all"' : '，也可省略以搜索全部版块'}）。',
    );
  }

  String _boardCatalogSummary() {
    final boards = forum.catalog.boards.toList();
    if (boards.isEmpty) return '当前无已注册版块';
    return boards.map((b) => '${b.id}=${b.name}').join('、');
  }

  List<String> _boardIdExamples() => [
    for (final b in forum.catalog.boards) '${b.id} (${b.name})',
  ];

  int _activePeeks = 0;
  int _webSearchCalls = 0;
  static const int _maxConcurrentPeeks = 2;
  static const int _maxWebSearchCallsPerSession = 3;

  final Map<int, String> _seqToPostId = <int, String>{};
  final Map<String, int> _postIdToSeq = <String, int>{};

  void _syncSequenceMap() {
    if (_seqToPostId.isEmpty && forum.currentPostIdsBySequence.isNotEmpty) {
      _seqToPostId.addAll(forum.currentPostIdsBySequence);
      for (final e in _seqToPostId.entries) {
        _postIdToSeq[e.value] = e.key;
      }
    }
  }

  /// Tools assembled for Single-Thread Q&A (`ThreadQaService`).
  List<gk.Tool<dynamic, dynamic>> forThreadQa({required bool webEnabled}) => [
    readThreadFloorsTool(),
    searchThreadFloorsTool(),
    getThreadLinksTool(),
    searchForumCacheTool(),
    peekThreadTool(),
    if (webEnabled) fetchUrlTool(),
    if (webEnabled) webSearchTool(),
  ];

  /// Tools assembled for Single-Thread Summary (`ThreadSummaryService`) when
  /// long-thread / external link / trade cross-check assistance is enabled.
  List<gk.Tool<dynamic, dynamic>> forThreadSummary({
    required bool webEnabled,
    required bool includeForumCache,
  }) => [
    getThreadLinksTool(),
    if (includeForumCache) searchForumCacheTool(),
    if (webEnabled) fetchUrlTool(),
    if (webEnabled) webSearchTool(),
  ];

  /// Tools assembled for Intelligence Hub (Daily Recap / Watchlist / Broadsheet).
  List<gk.Tool<dynamic, dynamic>> forIntelligence({required bool webEnabled}) =>
      [
        listBoardThreadsTool(),
        getReadingFootprintTool(),
        searchForumCacheTool(),
        peekThreadTool(),
        if (webEnabled) webSearchTool(),
        if (webEnabled) fetchUrlTool(),
      ];

  /// All 9 registered tools (useful for testing & inspection).
  List<gk.Tool<dynamic, dynamic>> allTools() => [
    peekThreadTool(),
    readThreadFloorsTool(),
    searchThreadFloorsTool(),
    getThreadLinksTool(),
    listBoardThreadsTool(),
    searchForumCacheTool(),
    getReadingFootprintTool(),
    webSearchTool(),
    fetchUrlTool(),
  ];

  static SchemanticType<Map<String, dynamic>> _schemaFromMap(
    Map<String, Object?> jsonSchema,
  ) {
    return SchemanticType.from<Map<String, dynamic>>(
      jsonSchema: jsonSchema,
      parse: (json) => json is Map
          ? json.cast<String, dynamic>()
          : const <String, dynamic>{},
    );
  }

  ({String description, SchemanticType<Map<String, dynamic>> schema}) _toolSpec(
    AiPromptKey key,
    String fallbackDescription,
    Map<String, Object?> fallbackProperties, {
    List<String> required = const <String>[],
  }) {
    final def = prompts.forKey(key);
    final boardListText = _boardIdExamples().join('、');
    if (def != null && def.isToolSchema) {
      final assembled = prompts.assembleToolSpec(
        def,
        _promptOverrides[key],
        variables: <String, String>{'board_list': boardListText},
      );
      return (
        description: assembled.description.isNotEmpty
            ? assembled.description
            : fallbackDescription,
        schema: _schemaFromMap(assembled.schema),
      );
    }
    return (
      description: fallbackDescription,
      schema: _schemaFromMap(<String, Object?>{
        'type': 'object',
        'properties': fallbackProperties,
        if (required.isNotEmpty) 'required': required,
      }),
    );
  }

  // 1. peek_thread(thread_id, include_tail?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> peekThreadTool() {
    final spec = _toolSpec(
      AiPromptKey.toolPeekThread,
      '预窥帖子首楼（可选附带最新 3 楼），优先读本地缓存，截断 ≤ 600 字，产出 [T#] 引用证据。'
      '仅在材料缺少正文摘录或需核实最新楼层进展时调用；请直接传入材料中的 thread_id（如 3473854）或材料编号（如 T4）。',
      <String, Object?>{
        'thread_id': <String, Object?>{
          'type': 'string',
          'description':
              '目标帖子真实 thread_id（优先使用材料中标注的 thread_id=...，也兼容材料编号如 T4）',
        },
        'include_tail': <String, Object?>{
          'type': 'boolean',
          'description': '是否附带最新 3 楼进展（需要看楼内讨论进展时设为 true）',
        },
      },
      required: const <String>['thread_id'],
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'peek_thread',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        final rawThreadId = input['thread_id']?.toString() ?? '';
        final resolved = _resolveThreadId(rawThreadId);
        if (resolved.error != null || resolved.threadId == null) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'error': resolved.error ?? '缺少 thread_id',
            'summary': resolved.error ?? '缺少 thread_id',
          });
        }
        final threadId = resolved.threadId!;
        final includeTail = input['include_tail'] == true;
        while (_activePeeks >= _maxConcurrentPeeks) {
          cancelToken.throwIfCancelled();
          await Future<void>.delayed(const Duration(milliseconds: 30));
        }
        _activePeeks++;
        try {
          final ({ThreadSummary? meta, List<Post> posts, bool fromCache}) res;
          try {
            res = await forum.peekThread(
              threadId,
              includeTail: includeTail,
              cancelToken: cancelToken,
            );
          } catch (e) {
            if (e is LlmCancelledException) rethrow;
            return gk.ToolResult.response(<String, dynamic>{
              'ok': false,
              'thread_id': threadId,
              'error':
                  '无法读取帖子 #$threadId（$e）。请确认 thread_id 来自材料或 list_board_threads 返回结果，不要猜测 ID。',
              'summary': '无法读取帖子 #$threadId',
            });
          }
          final title = res.meta?.title ?? '帖子 #$threadId';
          final posts = res.posts;
          if (posts.isEmpty) {
            return gk.ToolResult.response(<String, dynamic>{
              'ok': false,
              'thread_id': threadId,
              'title': title,
              'from_cache': res.fromCache,
              'excerpt': '',
              'error': '帖子 #$threadId 暂无可用正文（未命中缓存或远端无有效楼层），请勿臆测楼内进展。',
              'summary': '未取到帖子 #$threadId 正文',
            });
          }
          final opText = _clipRunes(
            PostExcerptBuilder.build([posts.first]),
            420,
          );
          final tailPosts = includeTail && posts.length > 1
              ? posts.skip(posts.length > 4 ? posts.length - 3 : 1).toList()
              : const <Post>[];
          final tailText = [
            for (final p in tailPosts)
              '#${p.floor ?? '?'} ${p.authorName}: ${_clipRunes(p.content.plainText(), 90)}',
          ].join(' | ');
          final combined = _clipRunes(
            [opText, if (tailText.isNotEmpty) '最新进展：$tailText'].join(' '),
            600,
          );
          final boardLabel = res.meta != null
              ? forum.catalog.label(res.meta!.boardId)
              : '';
          final citation = citations.registerThread(
            threadId: threadId,
            title: title,
            excerpt: _clipRunes(combined, 180),
            meta: [
              if (boardLabel.isNotEmpty) boardLabel,
              if (res.meta != null) '${res.meta!.replyCount} 回复',
              if (res.fromCache) '本地缓存',
            ].join(' · '),
          );
          return gk.ToolResult.response(<String, dynamic>{
            'ok': true,
            'citation_key': '[${citation.key}]',
            'thread_id': threadId,
            'title': title,
            'board': boardLabel,
            'from_cache': res.fromCache,
            'excerpt': combined,
            'summary':
                '${res.fromCache ? "命中本地缓存" : "已拉取首楼"}，已登记 [${citation.key}]',
            'artifacts': <String>[title],
          });
        } finally {
          _activePeeks--;
        }
      },
    );
  }

  // 2. read_thread_floors(thread_id, page, author_only?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> readThreadFloorsTool() {
    final spec = _toolSpec(
      AiPromptKey.toolReadThreadFloors,
      '按页码（支持只看楼主）读取压缩后的帖子楼层，单次上限 30 楼，复用稳定楼层编号，产出 [#n] 证据。',
      <String, Object?>{
        'thread_id': <String, Object?>{'type': 'string'},
        'page': <String, Object?>{'type': 'integer', 'minimum': 1},
        'author_only': <String, Object?>{'type': 'boolean'},
      },
      required: const <String>['page'],
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'read_thread_floors',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        _syncSequenceMap();
        final rawThreadId = input['thread_id']?.toString() ?? '';
        final threadId = rawThreadId.trim().isNotEmpty
            ? (_resolveThreadId(rawThreadId).threadId ?? '')
            : (forum.currentThreadId ?? '');
        if (threadId.isEmpty) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'error': '缺少 thread_id',
          });
        }
        final page = ((input['page'] as num?)?.toInt() ?? 1).clamp(1, 500);
        final authorOnly = input['author_only'] == true;
        var posts = await forum.readThreadPage(
          threadId,
          page,
          cancelToken: cancelToken,
        );
        if (authorOnly && posts.isNotEmpty) {
          final opId =
              forum.currentThreadPosts.firstOrNull?.authorId ??
              posts.first.authorId;
          posts = posts.where((p) => p.authorId == opId).toList();
        }
        final capped = posts.take(30).toList();
        final compressed = PostCompressor.compress(
          capped,
          existingSeqByPostId: _postIdToSeq,
          reuseSequences: true,
        );
        _seqToPostId.addAll(compressed.postIdsBySequence);
        for (final e in compressed.postIdsBySequence.entries) {
          _postIdToSeq[e.value] = e.key;
        }
        onFloorSequencesUpdated?.call(
          Map<int, String>.unmodifiable(_seqToPostId),
        );
        for (var i = 0; i < capped.length; i++) {
          final p = capped[i];
          final seq = _postIdToSeq[p.id];
          if (seq != null) {
            citations.registerFloor(
              sequence: seq,
              postId: p.id,
              authorName: p.authorName,
              excerpt: _clipRunes(p.content.plainText(), 160),
              meta: '第 $page 页 · #${p.floor ?? seq} 楼',
              threadId: threadId,
            );
          }
        }
        return gk.ToolResult.response(<String, dynamic>{
          'thread_id': threadId,
          'page': page,
          'floor_count': capped.length,
          'content': compressed.joinUnits(),
          'summary': '已读取第 $page 页共 ${capped.length} 楼',
          'artifacts': <String>['第 $page 页 (${capped.length} 楼)'],
        });
      },
    );
  }

  // 3. search_thread_floors(thread_id, query, limit?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> searchThreadFloorsTool() {
    final spec = _toolSpec(
      AiPromptKey.toolSearchThreadFloors,
      '在当前帖已缓存楼层中纯本地关键词或作者检索（上限 12 条），解决超长帖截断漏楼问题，产出 [#n] 证据。',
      <String, Object?>{
        'thread_id': <String, Object?>{'type': 'string'},
        'query': <String, Object?>{'type': 'string'},
        'limit': <String, Object?>{
          'type': 'integer',
          'minimum': 1,
          'maximum': 12,
        },
      },
      required: const <String>['query'],
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'search_thread_floors',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        _syncSequenceMap();
        final query = input['query']?.toString().trim() ?? '';
        if (query.isEmpty) {
          return gk.ToolResult.response(<String, dynamic>{
            'matches': const <Object?>[],
          });
        }
        final limit = ((input['limit'] as num?)?.toInt() ?? 12).clamp(1, 12);
        final terms = query
            .toLowerCase()
            .split(RegExp(r'\s+'))
            .where((t) => t.isNotEmpty)
            .toList();
        final posts = forum.currentThreadPosts;
        final hits = <Post>[];
        for (final p in posts) {
          if (p.isDeleted) continue;
          final hay = '${p.authorName} ${p.content.plainText()}'.toLowerCase();
          if (terms.every(hay.contains)) {
            hits.add(p);
            if (hits.length >= limit) break;
          }
        }
        final compressed = PostCompressor.compress(
          hits,
          existingSeqByPostId: _postIdToSeq,
          reuseSequences: true,
        );
        _seqToPostId.addAll(compressed.postIdsBySequence);
        for (final e in compressed.postIdsBySequence.entries) {
          _postIdToSeq[e.value] = e.key;
        }
        onFloorSequencesUpdated?.call(
          Map<int, String>.unmodifiable(_seqToPostId),
        );
        final floorTags = <String>[];
        for (final p in hits) {
          final seq = _postIdToSeq[p.id];
          if (seq != null) {
            floorTags.add('#$seq ${p.authorName}');
            citations.registerFloor(
              sequence: seq,
              postId: p.id,
              authorName: p.authorName,
              excerpt: _clipRunes(p.content.plainText(), 160),
              meta: '本帖缓存检索命中 · #${p.floor ?? seq} 楼',
              threadId: forum.currentThreadId,
            );
          }
        }
        return gk.ToolResult.response(<String, dynamic>{
          'query': query,
          'hit_count': hits.length,
          'content': compressed.joinUnits(),
          'summary': hits.isEmpty ? '本帖缓存未命中「$query」' : '命中 ${hits.length} 条楼层',
          'artifacts': floorTags.take(4).toList(),
        });
      },
    );
  }

  // 4. get_thread_links(thread_id)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> getThreadLinksTool() {
    final spec = _toolSpec(
      AiPromptKey.toolGetThreadLinks,
      '纯本地从 Content IR 提取本帖所有外链与视频清单，供按需挑选后调用 fetch_url 直读。',
      <String, Object?>{
        'thread_id': <String, Object?>{'type': 'string'},
      },
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'get_thread_links',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        _syncSequenceMap();
        final links = extractThreadLinks(
          forum.currentThreadPosts,
          seqByPostId: _postIdToSeq,
        );
        return gk.ToolResult.response(<String, dynamic>{
          'count': links.length,
          'links': [
            for (final l in links.take(30))
              <String, dynamic>{
                'floor': l.floor,
                'kind': l.kind,
                'title': l.title,
                'url': l.url,
                'domain': extractWebDomain(l.url),
              },
          ],
          'summary': links.isEmpty
              ? '本帖未包含外链或视频'
              : '提取到 ${links.length} 条外链/视频',
          'artifacts': links
              .map((l) => extractWebDomain(l.url))
              .toSet()
              .take(4)
              .toList(),
        });
      },
    );
  }

  // 5. list_board_threads(board_id, sort, hours, unread_only?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> listBoardThreadsTool() {
    final boardListText = _boardIdExamples().join('、');
    final spec = _toolSpec(
      AiPromptKey.toolListBoardThreads,
      '按版块、排序与时间窗返回帖子目录元数据（不含正文，最多 40 条）。'
      '当上下文已给出足够候选目录时无需重复调用；如需补充某版块帖子，board_id 可填数字 ID、版块名或 "all"。'
      '${boardListText.isNotEmpty ? '当前可用版块：$boardListText。' : ''}',
      <String, Object?>{
        'board_id': <String, Object?>{
          'type': 'string',
          'description':
              '目标版块 ID、版块名称或 "all"${boardListText.isNotEmpty ? '（例如：$boardListText）' : ''}',
        },
        'sort': <String, Object?>{
          'type': 'string',
          'enum': ['replies', 'dateline', 'lastpost'],
          'description': '排序方式：replies=回复数、dateline=发帖时间、lastpost=最后回复',
        },
        'hours': <String, Object?>{
          'type': 'integer',
          'minimum': 1,
          'maximum': 168,
          'description': '回溯时间窗（小时，1–168）',
        },
        'unread_only': <String, Object?>{
          'type': 'boolean',
          'description': '是否仅返回未读或有新回复的帖子',
        },
      },
      required: const <String>['board_id'],
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'list_board_threads',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        final requestedBoard = input['board_id']?.toString() ?? '';
        final resolvedBoard = _resolveBoardId(
          requestedBoard,
          allowEmpty: false,
          allowAll: true,
        );
        if (resolvedBoard.error != null || resolvedBoard.boardId == null) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'count': 0,
            'threads': const <Object?>[],
            'error': resolvedBoard.error,
            'summary': '无效版块参数「${requestedBoard.trim()}」',
          });
        }
        final boardId = resolvedBoard.boardId!;
        final sortRaw = input['sort']?.toString() ?? 'replies';
        final sort = switch (sortRaw) {
          'dateline' => ThreadListSort.dateline,
          'lastpost' => ThreadListSort.lastPost,
          'replies' => ThreadListSort.replies,
          _ => ThreadListSort.replies,
        };
        final hours = ((input['hours'] as num?)?.toInt() ?? 24).clamp(1, 168);
        final unreadOnly = input['unread_only'] == true;
        final threads = await forum.listBoardThreads(
          boardId: boardId,
          sort: sort,
          hours: hours,
          unreadOnly: unreadOnly,
          cancelToken: cancelToken,
        );
        final capped = threads.take(40).toList();
        final boardName = boardId == 'all'
            ? '全部取材版块'
            : forum.catalog.label(boardId);
        return gk.ToolResult.response(<String, dynamic>{
          'ok': true,
          'board_id': boardId,
          'board_name': boardName,
          'count': capped.length,
          'threads': [
            for (final t in capped)
              <String, dynamic>{
                'thread_id': t.id,
                'board_id': t.boardId,
                'title': t.title,
                'author': t.authorName,
                'replies': t.replyCount,
                'views': t.viewCount,
                if (t.tradeSignal?.priceText != null)
                  'price': t.tradeSignal!.priceText,
                if (t.tradeSignal?.kind == TradeKind.sold) 'sold': true,
              },
          ],
          'summary': '$boardName 共 ${capped.length} 篇候选帖',
          'artifacts': <String>[boardName],
        });
      },
    );
  }

  // 6. search_forum_cache(query, board_id?, sold_only?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> searchForumCacheTool() {
    final boardListText = _boardIdExamples().join('、');
    final spec = _toolSpec(
      AiPromptKey.toolSearchForumCache,
      '纯本地 Drift 历史帖标题/作者关键词检索（支持 Buy & Sell 仅看已出成交价），产出 [T#] 证据。'
      '适合用 1–2 个核心词跨帖检索（如产品型号、主题词）；请勿粘贴整句长标题，也不要用于获取已知 thread_id 帖子的正文（读正文请直接调用 peek_thread）。'
      '${boardListText.isNotEmpty ? '可用版块：$boardListText（可省略以检索全站缓存）。' : ''}',
      <String, Object?>{
        'query': <String, Object?>{
          'type': 'string',
          'description': '简短检索关键词（建议 1–2 个词，多词按空格 AND 匹配标题或作者）',
        },
        'board_id': <String, Object?>{
          'type': 'string',
          'description':
              '可选版块 ID 或版块名称，省略则全站检索${boardListText.isNotEmpty ? '（例如：$boardListText）' : ''}',
        },
        'sold_only': <String, Object?>{
          'type': 'boolean',
          'description': '是否仅返回已出/已成交的交易帖',
        },
      },
      required: const <String>['query'],
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'search_forum_cache',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        final query = input['query']?.toString().trim() ?? '';
        if (query.isEmpty) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'count': 0,
            'results': const <Object?>[],
            'error': '缺少 query 关键词，请提供 1–2 个简短检索词。',
            'summary': '缺少检索关键词',
          });
        }
        final rawBoard = input['board_id']?.toString() ?? '';
        final resolvedBoard = _resolveBoardId(
          rawBoard,
          allowEmpty: true,
          allowAll: true,
        );
        if (resolvedBoard.error != null) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'query': query,
            'count': 0,
            'results': const <Object?>[],
            'error': resolvedBoard.error,
            'summary': '无效版块参数「${rawBoard.trim()}」',
          });
        }
        final boardId = resolvedBoard.boardId == 'all'
            ? null
            : resolvedBoard.boardId;
        final soldOnly = input['sold_only'] == true;
        final matches = await forum.searchForumCache(
          query: query,
          boardId: boardId,
          soldOnly: soldOnly,
        );
        final results = <Map<String, dynamic>>[];
        final artifacts = <String>[];
        for (final t in matches.take(12)) {
          final bLabel = forum.catalog.label(t.boardId);
          final price = t.tradeSignal?.priceText;
          final soldTag = t.tradeSignal?.kind == TradeKind.sold ? '已出' : null;
          final excerpt = [
            if (price != null) '标价 $price',
            ?soldTag,
            '作者 ${t.authorName}',
            '${t.replyCount} 回复',
          ].join(' · ');
          final cite = citations.registerThread(
            threadId: t.id,
            title: t.title,
            excerpt: excerpt,
            meta: '$bLabel · 本地历史缓存',
          );
          if (artifacts.length < 3) artifacts.add(t.title);
          results.add(<String, dynamic>{
            'citation_key': '[${cite.key}]',
            'thread_id': t.id,
            'board_id': t.boardId,
            'board': bLabel,
            'title': t.title,
            'replies': t.replyCount,
            'price': ?price,
            if (soldTag != null) 'sold': true,
          });
        }
        return gk.ToolResult.response(<String, dynamic>{
          'ok': true,
          'query': query,
          'board_id': ?boardId,
          'count': results.length,
          'results': results,
          if (results.isEmpty)
            'hint':
                '未命中时可缩短为 1 个核心词或省略 board_id 重试；若已知 thread_id，请直接调用 peek_thread。',
          'summary': results.isEmpty
              ? '本地历史缓存未找到「$query」'
              : '命中 ${results.length} 篇本地历史帖',
          'artifacts': artifacts,
        });
      },
    );
  }

  // 7. get_reading_footprint(date, min_reply_delta?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>>
  getReadingFootprintTool() {
    final spec = _toolSpec(
      AiPromptKey.toolGetReadingFootprint,
      '纯本地读取指定日期的阅读足迹、停留时长与回复增量达标的追更列表。'
      '若上下文已明确提供当前刊期日期的阅读足迹，则无需重复查询同一日期，仅在需要对照其他日期足迹时调用。',
      <String, Object?>{
        'date': <String, Object?>{
          'type': 'string',
          'description': '本地日期 YYYY-MM-DD（精确匹配目标日，不要自行减一天）',
        },
        'min_reply_delta': <String, Object?>{
          'type': 'integer',
          'minimum': 1,
          'description': '追更最小回复增量阈值（默认 5）',
        },
      },
      required: const <String>['date'],
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'get_reading_footprint',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        final date = input['date']?.toString().trim() ?? '';
        final minDelta = ((input['min_reply_delta'] as num?)?.toInt() ?? 5)
            .clamp(1, 500);
        final fp = await forum.readingFootprint(date, minReplyDelta: minDelta);
        return gk.ToolResult.response(<String, dynamic>{
          'date': date,
          'active_seconds': fp.activeSeconds,
          'read_count': fp.reads.length,
          'reads': [
            for (final r in fp.reads.take(30))
              <String, dynamic>{
                'thread_id': r.source.threadId,
                'board': forum.catalog.label(r.source.boardId),
                'title': r.source.title,
                'excerpt': _clipRunes(r.source.excerpt, 160),
              },
          ],
          'followup_alerts': [
            for (final a in fp.alerts.take(15))
              <String, dynamic>{
                'thread_id': a.thread.id,
                'title': a.thread.title,
                'delta_replies': a.delta,
              },
          ],
          'summary':
              '读取 $date 足迹 ${fp.reads.length} 篇、追更 ${fp.alerts.length} 篇',
          'artifacts': <String>['$date (${fp.reads.length} 篇)'],
        });
      },
    );
  }

  // 8. web_search(query, freshness?, max_results?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> webSearchTool() {
    final spec = _toolSpec(
      AiPromptKey.toolWebSearch,
      '端侧免 Key 联网检索工具，单次上限 5 条摘要（≤ 160 字/条）、单轮会话上限 3 次调用，产出 [W#] 证据。',
      <String, Object?>{
        'query': <String, Object?>{'type': 'string'},
        'freshness': <String, Object?>{
          'type': 'string',
          'enum': ['day', 'week', 'month', 'year'],
        },
        'max_results': <String, Object?>{
          'type': 'integer',
          'minimum': 1,
          'maximum': 5,
        },
      },
      required: const <String>['query'],
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'web_search',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        if (_webSearchCalls >= _maxWebSearchCallsPerSession) {
          return gk.ToolResult.response(<String, dynamic>{
            'results': const <Object?>[],
            'warning': '本轮会话联网检索已达 3 次上限，请基于已有证据作答。',
            'summary': '已达本轮 3 次联网检索上限',
          });
        }
        _webSearchCalls++;
        final query = input['query']?.toString().trim() ?? '';
        final freshness = input['freshness']?.toString();
        final maxResults = ((input['max_results'] as num?)?.toInt() ?? 5).clamp(
          1,
          5,
        );
        final resp = await _webSearchEngine.search(
          query,
          config: webSearchConfig,
          freshness: freshness,
          maxResults: maxResults,
          cancelToken: cancelToken,
        );
        final items = <Map<String, dynamic>>[];
        final domains = <String>[];
        for (final hit in resp.hits) {
          final cite = citations.registerWeb(
            url: hit.url,
            title: hit.title,
            excerpt: hit.snippet,
            meta: '端侧免 Key 检索 · ${hit.source}',
          );
          if (!domains.contains(hit.domain) && domains.length < 4) {
            domains.add(hit.domain);
          }
          items.add(<String, dynamic>{
            'id': cite.key,
            'citation_key': '[${cite.key}]',
            'title': hit.title,
            'url': hit.url,
            'domain': hit.domain,
            'snippet': hit.snippet,
          });
        }
        return gk.ToolResult.response(<String, dynamic>{
          'source': resp.usedSource,
          'results': items,
          if (resp.notes.isNotEmpty) 'notes': resp.notes,
          'summary': items.isEmpty
              ? '未检索到结果（${resp.notes.join('；')}）'
              : '通过 ${resp.usedSource} 检索到 ${items.length} 条结果',
          'artifacts': domains,
        });
      },
    );
  }

  // 9. fetch_url(url, focus_hint?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> fetchUrlTool() {
    final spec = _toolSpec(
      AiPromptKey.toolFetchUrl,
      '直读帖内外链或网页正文（受 SSRF 防护与大小限流保护），产出 [W#] 证据。',
      <String, Object?>{
        'url': <String, Object?>{'type': 'string'},
        'focus_hint': <String, Object?>{'type': 'string'},
      },
      required: const <String>['url'],
    );
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'fetch_url',
      description: spec.description,
      inputSchema: spec.schema,
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        final url = input['url']?.toString().trim() ?? '';
        final res = await _urlFetcher.fetch(
          url,
          allowJinaReader: webSearchConfig.allowJinaReader,
          cancelToken: cancelToken,
        );
        if (!res.ok) {
          return gk.ToolResult.response(<String, dynamic>{
            'ok': false,
            'url': url,
            'error': res.error ?? '读取失败',
            'summary': res.error ?? '外链无法读取',
            'artifacts': <String>[extractWebDomain(url)],
          });
        }
        final cite = citations.registerWeb(
          url: res.url,
          title: res.title,
          excerpt: res.excerpt,
          meta: res.via,
        );
        return gk.ToolResult.response(<String, dynamic>{
          'ok': true,
          'id': cite.key,
          'citation_key': '[${cite.key}]',
          'title': res.title,
          'url': res.url,
          'domain': res.domain,
          'via': res.via,
          'content': res.content,
          'summary': '已提取 ${res.domain} 正文 (${res.via})',
          'artifacts': <String>[res.domain],
        });
      },
    );
  }
}

extension _CheckCancel on LlmCancelToken {
  void throwIfCancelled() {
    if (isCancelled) throw const LlmCancelledException();
  }
}

String _clipRunes(String text, int maxRunes) {
  final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  final runes = clean.runes.toList();
  if (runes.length <= maxRunes) return clean;
  return '${String.fromCharCodes(runes.take(maxRunes))}…';
}
