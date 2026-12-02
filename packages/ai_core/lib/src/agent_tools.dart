import 'dart:async';

import 'package:forum_core/forum_core.dart';
import 'package:genkit/lite.dart' as gk;
import 'package:schemantic/schemantic.dart';

import 'citations.dart';
import 'intelligence_source.dart';
import 'llm_provider.dart';
import 'post_compressor.dart';
import 'post_excerpt_builder.dart';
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
  }) : _webSearchEngine = webSearchEngine ?? ClientWebSearchEngine(),
       _urlFetcher = urlFetcher ?? ExternalUrlFetcher();

  final AgentForumContext forum;
  final AiCitationCollector citations;
  final LlmCancelToken cancelToken;
  final AiWebSearchConfig webSearchConfig;
  final ClientWebSearchEngine _webSearchEngine;
  final ExternalUrlFetcher _urlFetcher;
  final void Function(Map<int, String> postIdsBySequence)?
  onFloorSequencesUpdated;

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

  static SchemanticType<Map<String, dynamic>> _objectSchema(
    Map<String, Object?> properties, {
    List<String> required = const <String>[],
  }) {
    return SchemanticType.from<Map<String, dynamic>>(
      jsonSchema: <String, Object?>{
        'type': 'object',
        'properties': properties,
        if (required.isNotEmpty) 'required': required,
      },
      parse: (json) => json is Map
          ? json.cast<String, dynamic>()
          : const <String, dynamic>{},
    );
  }

  // 1. peek_thread(thread_id, include_tail?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> peekThreadTool() {
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'peek_thread',
      description: '轻量预窥帖子首楼（可选附带最新 3 楼），优先读本地缓存，截断 ≤ 600 字，产出 [T#] 引用证据。',
      inputSchema: _objectSchema(
        <String, Object?>{
          'thread_id': <String, Object?>{
            'type': 'string',
            'description': '目标帖子 ID',
          },
          'include_tail': <String, Object?>{
            'type': 'boolean',
            'description': '是否附带最新 3 楼进展',
          },
        },
        required: const <String>['thread_id'],
      ),
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        final threadId = input['thread_id']?.toString().trim() ?? '';
        if (threadId.isEmpty) {
          return gk.ToolResult.response(<String, dynamic>{
            'error': '缺少 thread_id',
          });
        }
        final includeTail = input['include_tail'] == true;
        while (_activePeeks >= _maxConcurrentPeeks) {
          cancelToken.throwIfCancelled();
          await Future<void>.delayed(const Duration(milliseconds: 30));
        }
        _activePeeks++;
        try {
          final res = await forum.peekThread(
            threadId,
            includeTail: includeTail,
            cancelToken: cancelToken,
          );
          final title = res.meta?.title ?? '帖子 #$threadId';
          final posts = res.posts;
          final opText = posts.isNotEmpty
              ? _clipRunes(PostExcerptBuilder.build([posts.first]), 420)
              : '';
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
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'read_thread_floors',
      description: '按页码（支持只看楼主）读取压缩后的帖子楼层，单次上限 30 楼，复用稳定楼层编号，产出 [#n] 证据。',
      inputSchema: _objectSchema(
        <String, Object?>{
          'thread_id': <String, Object?>{'type': 'string'},
          'page': <String, Object?>{'type': 'integer', 'minimum': 1},
          'author_only': <String, Object?>{'type': 'boolean'},
        },
        required: const <String>['page'],
      ),
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        _syncSequenceMap();
        final threadId =
            input['thread_id']?.toString().trim().isNotEmpty == true
            ? input['thread_id']!.toString().trim()
            : (forum.currentThreadId ?? '');
        if (threadId.isEmpty) {
          return gk.ToolResult.response(<String, dynamic>{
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
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'search_thread_floors',
      description: '在当前帖已缓存楼层中纯本地关键词或作者检索（上限 12 条），解决超长帖截断漏楼问题，产出 [#n] 证据。',
      inputSchema: _objectSchema(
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
      ),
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
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'get_thread_links',
      description: '纯本地从 Content IR 提取本帖所有外链与视频清单，供按需挑选后调用 fetch_url 直读。',
      inputSchema: _objectSchema(<String, Object?>{
        'thread_id': <String, Object?>{'type': 'string'},
      }),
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
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'list_board_threads',
      description: '按版块、排序与时间窗返回帖子目录元数据（不含正文，最多 40 条），遵守站点取材版块配置。',
      inputSchema: _objectSchema(
        <String, Object?>{
          'board_id': <String, Object?>{'type': 'string'},
          'sort': <String, Object?>{
            'type': 'string',
            'enum': ['replies', 'dateline', 'lastpost'],
          },
          'hours': <String, Object?>{
            'type': 'integer',
            'minimum': 1,
            'maximum': 168,
          },
          'unread_only': <String, Object?>{'type': 'boolean'},
        },
        required: const <String>['board_id'],
      ),
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        final requestedBoard = input['board_id']?.toString().trim() ?? '';
        final allowed = forum.catalog.intelligenceBoardIds;
        final boardId = requestedBoard.isNotEmpty
            ? requestedBoard
            : (allowed.firstOrNull ?? '');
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
        return gk.ToolResult.response(<String, dynamic>{
          'board_id': boardId,
          'board_name': forum.catalog.label(boardId),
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
          'summary': '${forum.catalog.label(boardId)} 共 ${capped.length} 篇候选帖',
          'artifacts': <String>[forum.catalog.label(boardId)],
        });
      },
    );
  }

  // 6. search_forum_cache(query, board_id?, sold_only?)
  gk.Tool<Map<String, dynamic>, Map<String, dynamic>> searchForumCacheTool() {
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'search_forum_cache',
      description:
          '纯本地 Drift 历史帖检索（支持 Buy & Sell 仅看已出成交价），赋能估价与跨帖对比，产出 [T#] 证据。',
      inputSchema: _objectSchema(
        <String, Object?>{
          'query': <String, Object?>{'type': 'string'},
          'board_id': <String, Object?>{'type': 'string'},
          'sold_only': <String, Object?>{'type': 'boolean'},
        },
        required: const <String>['query'],
      ),
      fn: (input, ctx) async {
        cancelToken.throwIfCancelled();
        final query = input['query']?.toString().trim() ?? '';
        final boardId = input['board_id']?.toString().trim();
        final soldOnly = input['sold_only'] == true;
        final matches = await forum.searchForumCache(
          query: query,
          boardId: (boardId != null && boardId.isNotEmpty) ? boardId : null,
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
            'board': bLabel,
            'title': t.title,
            'replies': t.replyCount,
            'price': ?price,
            if (soldTag != null) 'sold': true,
          });
        }
        return gk.ToolResult.response(<String, dynamic>{
          'query': query,
          'count': results.length,
          'results': results,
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
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'get_reading_footprint',
      description: '纯本地读取指定日期的阅读足迹、停留时长与回复增量达标的追更列表。',
      inputSchema: _objectSchema(
        <String, Object?>{
          'date': <String, Object?>{
            'type': 'string',
            'description': '本地日期 YYYY-MM-DD',
          },
          'min_reply_delta': <String, Object?>{'type': 'integer', 'minimum': 1},
        },
        required: const <String>['date'],
      ),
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
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'web_search',
      description:
          '端侧免 Key 联网检索工具，单次上限 5 条摘要（≤ 160 字/条）、单轮会话上限 3 次调用，产出 [W#] 证据。',
      inputSchema: _objectSchema(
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
      ),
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
    return gk.Tool<Map<String, dynamic>, Map<String, dynamic>>(
      name: 'fetch_url',
      description: '直读帖内外链或网页正文（受 SSRF 防护与大小限流保护），产出 [W#] 证据。',
      inputSchema: _objectSchema(
        <String, Object?>{
          'url': <String, Object?>{'type': 'string'},
          'focus_hint': <String, Object?>{'type': 'string'},
        },
        required: const <String>['url'],
      ),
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
