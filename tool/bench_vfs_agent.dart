/// Offline & Live A/B Benchmark CLI comparing Dejavu's Legacy 17-Tool Agent
/// (`DejavuAgentToolset`) against Phase 1 VFS + Read-Only SQL + VirtualShell
/// (`DejavuVfsToolset`).
///
/// Usage:
///   # Zero-network offline dry-run (verifies SQLite views, VFS probes, schema tax):
///   dart run tool/bench_vfs_agent.dart --dry-run
///
///   # Live LLM A/B comparison against any OpenAI-compatible endpoint:
///   dart run tool/bench_vfs_agent.dart \
///     --base-url https://api.openai.com/v1 \
///     --model gpt-5.4 \
///     --api-key "$OPENAI_API_KEY" \
///     --out /tmp/dejavu_vfs_bench.md
library;

import 'dart:convert';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';

Future<void> main(List<String> args) async {
  final parsed = _parseArgs(args);
  if (parsed.help) {
    stdout.writeln(_usage);
    return;
  }

  final db = DejavuDatabase(NativeDatabase.memory());
  try {
    final corpus = await _seedSyntheticCorpus(db);
    final tasks = buildVfsBenchmarkTasks();
    final selectedTasks = parsed.filter == null
        ? tasks
        : tasks.where((t) => t.id.contains(parsed.filter!)).toList();

    final vfsForMeasure = ForumVfs(
      forum: corpus,
      citations: AiCitationCollector(),
    );
    final schemaTax = measureSchemaTax(vfs: vfsForMeasure, webEnabled: false);

    stdout.writeln('=== Dejavu VFS + SQL + Shell Phase 1 Benchmark ===');
    stdout.writeln(
      'Schema Tax (offline): Legacy ${schemaTax.legacyToolCount} tools '
      '(${schemaTax.legacySchemaTokens} tok) vs VFS ${schemaTax.vfsToolCount} tools '
      '(${schemaTax.vfsSchemaTokens} tok + /VFS.md ${schemaTax.vfsGuideTokens} tok) '
      '=> schema -${schemaTax.schemaReductionPercent.toStringAsFixed(1)}% '
      '(net ${schemaTax.netSavedTokensPerTurn} tok/turn)',
    );

    if (parsed.dryRun) {
      await _runOfflineDryRun(selectedTasks, corpus);
      return;
    }

    final baseUrl =
        parsed.baseUrl ?? Platform.environment['DEJAVU_BENCH_BASE_URL'] ?? '';
    final model =
        parsed.model ?? Platform.environment['DEJAVU_BENCH_MODEL'] ?? '';
    final apiKey =
        parsed.apiKey ?? Platform.environment['DEJAVU_BENCH_API_KEY'] ?? '';
    if (baseUrl.isEmpty || model.isEmpty || apiKey.isEmpty) {
      stderr.writeln(
        'error: live mode requires --base-url, --model, and --api-key '
        '(or DEJAVU_BENCH_BASE_URL / DEJAVU_BENCH_MODEL / DEJAVU_BENCH_API_KEY), '
        'or pass --dry-run for zero-token verification.',
      );
      exitCode = 2;
      return;
    }

    final provider = OpenAiCompatibleProvider(
      baseUrl: baseUrl,
      apiKey: apiKey,
      model: model,
    );
    final results = <VfsBenchmarkRunResult>[];
    for (final task in selectedTasks) {
      for (final arm in VfsBenchmarkArm.values) {
        stdout.write('Running ${task.id} [${arm.name}] ... ');
        final res = await runLiveBenchmarkTask(
          task: task,
          arm: arm,
          provider: provider,
          model: model,
          forum: corpus,
        );
        results.add(res);
        stdout.writeln(
          '${res.passed ? 'PASS' : 'FAIL'} '
          '(${res.matchedExpectations}/${res.totalExpectations}, '
          'cite=${res.citationValid ? 'ok' : 'bad'}, '
          '${res.totalTokens} tok, ${res.toolCalls} calls, ${res.elapsedMs}ms)',
        );
      }
    }

    final report = formatBenchmarkMarkdownReport(
      results: results,
      schemaTax: schemaTax,
      modelLabel: model,
    );
    stdout.writeln('\n$report');
    if (parsed.outPath != null) {
      await File(parsed.outPath!).writeAsString(report);
      stdout.writeln('Saved Markdown report to ${parsed.outPath}');
    }
    if (parsed.jsonOutPath != null) {
      await File(parsed.jsonOutPath!).writeAsString(
        const JsonEncoder.withIndent('  ').convert(<String, Object?>{
          'model': model,
          'schemaTax': <String, Object?>{
            'legacyTools': schemaTax.legacyToolCount,
            'vfsTools': schemaTax.vfsToolCount,
            'legacySchemaTokens': schemaTax.legacySchemaTokens,
            'vfsSchemaTokens': schemaTax.vfsSchemaTokens,
            'vfsGuideTokens': schemaTax.vfsGuideTokens,
            'netSavedTokensPerTurn': schemaTax.netSavedTokensPerTurn,
          },
          'results': <Object?>[for (final r in results) r.toJson()],
        }),
      );
      stdout.writeln('Saved JSON report to ${parsed.jsonOutPath}');
    }
  } finally {
    await db.close();
  }
}

Future<void> _runOfflineDryRun(
  List<VfsBenchmarkTask> tasks,
  _SyntheticBenchmarkForumContext corpus,
) async {
  stdout.writeln(
    '\nRunning offline deterministic dry-run across ${tasks.length} tasks...',
  );
  var passed = 0;
  for (final task in tasks) {
    final citations = AiCitationCollector();
    final toolset = DejavuVfsToolset(
      forum: corpus,
      citations: citations,
      cancelToken: LlmCancelToken(),
      focus: ForumVfsFocus(
        taskTitle: task.title,
        currentThreadId: task.focusThreadId,
        currentMemberId: task.focusMemberId,
      ),
    );
    final combined = StringBuffer();
    if (task.id == 'pk_03_remote_sync_multihop') {
      await corpus.peekThread('900999');
    }
    if (task.referenceSql != null) {
      final sqlRes = await corpus.executeReadOnlySql(task.referenceSql!);
      if (!sqlRes.ok) {
        stderr.writeln('FAIL ${task.id}: SQL error: ${sqlRes.error}');
        exitCode = 1;
        continue;
      }
      combined.writeln(sqlRes.toTsv());
    }
    if (task.referenceSh != null) {
      final shRes = await toolset.shell.execute(task.referenceSh!);
      if (!shRes.ok) {
        stderr.writeln('FAIL ${task.id}: sh error: ${shRes.stderr}');
        exitCode = 1;
        continue;
      }
      combined.writeln(shRes.stdout);
    }
    final text = combined.toString();
    final missing = <String>[
      for (final s in task.expectedSubstrings)
        if (!text.toLowerCase().contains(s.toLowerCase())) s,
      for (final tid in task.expectedThreadIds)
        if (!text.toLowerCase().contains(tid.toLowerCase())) tid,
    ];
    if (missing.isEmpty) {
      passed++;
      stdout.writeln(
        '  [PASS] ${task.id} (${task.category.label}) · citations=${citations.sources.length}',
      );
    } else {
      stderr.writeln('  [FAIL] ${task.id} missing=${missing.join(', ')}');
      exitCode = 1;
    }
  }
  stdout.writeln('\nDry-run summary: $passed/${tasks.length} tasks verified.');
}

// ---- Synthetic 4D4Y Benchmark Corpus over real Drift SQLite ----

Future<_SyntheticBenchmarkForumContext> _seedSyntheticCorpus(
  DejavuDatabase db,
) async {
  const siteId = '4d4y';
  final catalog = siteBoardCatalog(siteId);
  final now = DateTime.utc(2026, 12, 10, 12, 0);
  final nowMs = now.millisecondsSinceEpoch;

  Future<void> putThread({
    required String tid,
    required String fid,
    required String title,
    required String authorId,
    required String authorName,
    required int replies,
    required int views,
    required List<
      ({
        String pid,
        int floor,
        String uid,
        String author,
        String text,
        List<Block>? extraBlocks,
      })
    >
    posts,
    int? lastReadReplies,
    bool favorite = false,
  }) async {
    await db
        .into(db.threadMetaTable)
        .insert(
          ThreadMetaTableCompanion.insert(
            siteId: siteId,
            threadId: tid,
            boardId: fid,
            title: title,
            authorName: authorName,
            authorId: authorId,
            createdDateMs: nowMs - 86400 * 1000 * 3,
            replyCount: Value<int>(replies),
            viewCount: Value<int>(views),
            lastPostAtMs: nowMs - 3600 * 1000,
            lastPosterName: posts.isEmpty ? authorName : posts.last.author,
            fetchedAtMs: nowMs,
          ),
        );
    if (favorite) {
      await db
          .into(db.forumFavoriteThreadTable)
          .insert(
            ForumFavoriteThreadTableCompanion.insert(
              siteId: siteId,
              threadId: tid,
              title: title,
              boardId: fid,
              boardName: catalog.label(fid),
              replyCount: Value<int>(replies),
              lastPostAtMs: Value<int>(nowMs - 3600 * 1000),
              syncedAtMs: nowMs,
            ),
          );
    }
    if (lastReadReplies != null) {
      await db
          .into(db.readStateTable)
          .insert(
            ReadStateTableCompanion.insert(
              siteId: siteId,
              threadId: tid,
              lastOpenedAtMs: nowMs - 7200 * 1000,
              lastReadReplyCount: Value<int>(lastReadReplies),
            ),
          );
      await db
          .into(db.dailyReadLogTable)
          .insert(
            DailyReadLogTableCompanion.insert(
              siteId: siteId,
              dateKey: '2026-12-10',
              threadId: tid,
              firstOpenedAtMs: nowMs - 7200 * 1000,
              lastOpenedAtMs: nowMs - 7200 * 1000,
              lastReplyCountSeen: Value<int>(lastReadReplies),
            ),
          );
    }
    for (var i = 0; i < posts.length; i++) {
      final p = posts[i];
      final content = Content(<Block>[
        TextBlock(<Inline>[TextRun(p.text)]),
        ...?p.extraBlocks,
      ]);
      await db
          .into(db.postCacheTable)
          .insert(
            PostCacheTableCompanion.insert(
              siteId: siteId,
              postId: p.pid,
              threadId: tid,
              sortKey: i + 1,
              floor: Value<int>(p.floor),
              authorName: p.author,
              authorId: p.uid,
              postedAtMs: nowMs - (posts.length - i) * 600 * 1000,
              rawHtml: '<p>${p.text}</p>',
              contentJson: ContentCodec.encode(content),
              plainText: Value<String>(content.plainText()),
              parserVersion: 3,
              contentHash: 'h_${p.pid}',
              fetchedAtMs: nowMs,
            ),
          );
    }
  }

  // 1. Long NAS thread (900101): minority view, OP reversal, external links, favorite + unread delta, snapshots
  await putThread(
    tid: '900101',
    fid: '2',
    title: '家用 NAS 选购纠结：群晖 DS923+ 还是自组？',
    authorId: '10086',
    authorName: '老陈',
    replies: 52,
    views: 1800,
    favorite: true,
    lastReadReplies: 40,
    posts: [
      (
        pid: 'p101_1',
        floor: 1,
        uid: '10086',
        author: '老陈',
        text: '家里存摄影原片，原打算直接上群晖 DS923+ 省心，也参考了 TrueNAS 方案。',
        extraBlocks: <Block>[
          TextBlock(<Inline>[
            const TextRun('TrueNAS 官网', href: 'https://www.truenas.com/docs/'),
          ]),
        ],
      ),
      (
        pid: 'p101_2',
        floor: 2,
        uid: '10087',
        author: 'SilentFan',
        text: '反对盲目自组多盘位！老平台满载功耗超过 45W 且机箱共振噪音明显，放客厅绝对后悔。另外注意杂牌电源容易翻车烧硬盘。',
        extraBlocks: null,
      ),
      (
        pid: 'p101_3',
        floor: 3,
        uid: '10086',
        author: '老陈',
        text: '楼主更新：听完大家建议决定放弃 DS923+，改用低功耗 N100 四盘位小机箱配海韵电源，参考这份装机指南。',
        extraBlocks: <Block>[
          TextBlock(<Inline>[
            const TextRun(
              'NAS 装机清单',
              href: 'https://github.com/dejavu-bench/nas-guide',
            ),
          ]),
        ],
      ),
    ],
  );
  await db
      .into(db.threadStatSnapshotTable)
      .insert(
        ThreadStatSnapshotTableCompanion.insert(
          siteId: siteId,
          threadId: '900101',
          tsMs: nowMs - 7200 * 1000,
          replyCount: 12,
          viewCount: 500,
        ),
      );
  await db
      .into(db.threadStatSnapshotTable)
      .insert(
        ThreadStatSnapshotTableCompanion.insert(
          siteId: siteId,
          threadId: '900101',
          tsMs: nowMs - 600 * 1000,
          replyCount: 52,
          viewCount: 1800,
        ),
      );

  // 2. Router thread (900102)
  await putThread(
    tid: '900102',
    fid: '2',
    title: '千兆宽带 WiFi7 路由器推荐汇总',
    authorId: '10088',
    authorName: '网工小李',
    replies: 28,
    views: 920,
    posts: [
      (
        pid: 'p102_1',
        floor: 1,
        uid: '10088',
        author: '网工小李',
        text: '预算 500 到 1000，求稳不折腾。某品牌早期测试固件翻车断流严重，大家避坑。',
        extraBlocks: null,
      ),
      (
        pid: 'p102_2',
        floor: 2,
        uid: '10086',
        author: '老陈',
        text: '性价比选小米 BE6500 活动价 499 元；要可玩性和稳定 OpenWrt 选 GL-MT6000 约 880 元。',
        extraBlocks: null,
      ),
    ],
  );

  // 3. Photography thread (900103) for u_chen stance
  await putThread(
    tid: '900103',
    fid: '2',
    title: '索尼 35mm f1.4 GM 值得入二手吗？',
    authorId: '10086',
    authorName: '老陈',
    replies: 15,
    views: 640,
    posts: [
      (
        pid: 'p103_1',
        floor: 1,
        uid: '10086',
        author: '老陈',
        text: '玩摄影十年，我一直主张定焦镜头买成色好的二手 35mm，比全新省两千多，只要验好镜片无霉无灰就行。',
        extraBlocks: null,
      ),
    ],
  );

  // 4. Trade threads: 3 Mac Mini M4 listings (900201 sold 3650, 900202 open 4200 AC+, 900203 open 3899)
  await putThread(
    tid: '900201',
    fid: '6',
    title: '[已出] 出 Mac Mini M4 16+256 国行 3650',
    authorId: '20099',
    authorName: '诚心出机',
    replies: 14,
    views: 710,
    posts: [
      (
        pid: 'p201_1',
        floor: 1,
        uid: '20099',
        author: '诚心出机',
        text: '国行 Mac Mini M4 16+256，箱说全，明盘 3650 顺丰保价，芝麻信用极好，老坛友优先。',
        extraBlocks: null,
      ),
      (
        pid: 'p201_2',
        floor: 2,
        uid: '20099',
        author: '诚心出机',
        text: '更新：已出给坛友，封贴感谢！',
        extraBlocks: null,
      ),
    ],
  );
  await putThread(
    tid: '900202',
    fid: '6',
    title: '出 Mac Mini M4 16+512 带 AppleCare+ 明盘 4200',
    authorId: '20099',
    authorName: '诚心出机',
    replies: 9,
    views: 530,
    posts: [
      (
        pid: 'p202_1',
        floor: 1,
        uid: '20099',
        author: '诚心出机',
        text:
            '在售！自用 Mac Mini M4 16+512，带官方 AppleCare+ 到 2028 年，箱说全无暗病，4200 顺丰保价到付。',
        extraBlocks: null,
      ),
      (
        pid: 'p202_2',
        floor: 2,
        uid: '10086',
        author: '老陈',
        text: '帮顶，这位卖家之前出过摄影器材很靠谱，不过买二手 Mac 记得核对序列号和退干净激活锁。',
        extraBlocks: null,
      ),
    ],
  );
  await putThread(
    tid: '900203',
    fid: '6',
    title: '出 Mac Mini M4 24+256 准新 3899',
    authorId: '20100',
    authorName: '阿波',
    replies: 6,
    views: 410,
    posts: [
      (
        pid: 'p203_1',
        floor: 1,
        uid: '20100',
        author: '阿波',
        text: '在售，仅通电测试两天，3899 出，支持验机。',
        extraBlocks: null,
      ),
    ],
  );

  // Personal notes & highlights (for pk_01_highlights_pitfalls)
  await db
      .into(db.localPostNoteTable)
      .insert(
        LocalPostNoteTableCompanion.insert(
          siteId: siteId,
          threadId: '900202',
          postId: 'p202_2',
          floor: const Value<int>(2),
          boardId: '6',
          boardName: 'Buy & Sell',
          threadTitle: '出 Mac Mini M4 16+512 带 AppleCare+ 明盘 4200',
          authorId: '10086',
          authorName: '老陈',
          postedAtMs: nowMs - 1800 * 1000,
          savedAtMs: nowMs - 1200 * 1000,
          updatedAtMs: nowMs - 1200 * 1000,
          contentJson: '{}',
          contentHash: 'hn_202',
          plainText: '买二手 Mac 记得核对序列号和退干净激活锁。',
          noteText: const Value<String>('验机必查：序列号对包装盒 + 退出 Apple ID 激活锁'),
        ),
      );
  await db
      .into(db.localPostHighlightTable)
      .insert(
        LocalPostHighlightTableCompanion.insert(
          id: 'hl_m4_1',
          siteId: siteId,
          threadId: '900202',
          postId: 'p202_2',
          color: 'vermilion',
          blockIndex: 0,
          startOffset: 0,
          endOffset: 18,
          exactText: '核对序列号和退干净激活锁',
          noteText: const Value<String>('二手 Mac Mini 核心避坑点'),
          createdAtMs: nowMs - 1000 * 1000,
          updatedAtMs: nowMs - 1000 * 1000,
        ),
      );

  return _SyntheticBenchmarkForumContext(
    db: db,
    siteId: siteId,
    catalog: catalog,
  );
}

final class _SyntheticBenchmarkForumContext extends AgentForumContext {
  _SyntheticBenchmarkForumContext({
    required this.db,
    required this.siteId,
    required this.catalog,
  });

  final DejavuDatabase db;
  @override
  final String siteId;
  @override
  final BoardCatalog catalog;

  late final AgentSqlExecutor _sql = AgentSqlExecutor(
    db,
    siteId: siteId,
    catalog: catalog,
  );

  final Map<String, ({ThreadSummary meta, List<Post> posts})>
  _remoteOnly = <String, ({ThreadSummary meta, List<Post> posts})>{
    '900999': (
      meta: ThreadSummary(
        id: '900999',
        boardId: '2',
        title: '4K 27寸显示器折腾记：最终定案',
        authorName: '像素控',
        authorId: 'u_px',
        createdDate: DateTime.utc(2026, 12, 9),
        replyCount: 5,
        viewCount: 320,
        lastPostAt: DateTime.utc(2026, 12, 10),
        lastPosterName: '像素控',
      ),
      posts: <Post>[
        Post(
          id: 'p999_1',
          authorName: '像素控',
          authorId: 'u_px',
          postedAt: DateTime.utc(2026, 12, 9, 10),
          content: Content(<Block>[
            TextBlock(<Inline>[
              const TextRun(
                '对比了三款 27 寸 4K，最终下单 Dell U2725QE，实付 4299 元，IPS Black 对比度很满意。',
              ),
            ]),
          ]),
          rawHtml: '<p>Dell U2725QE 4299</p>',
          floor: 1,
          sortKey: 1,
          contentHash: 'h_999_1',
        ),
      ],
    ),
  };

  final Set<String> _syncedRemoteTids = <String>{};

  @override
  String? get currentThreadId => null;
  @override
  List<Post> get currentThreadPosts => const <Post>[];
  @override
  Map<int, String> get currentPostIdsBySequence => const <int, String>{};

  @override
  Future<AgentSqlResult> executeReadOnlySql(
    String sql, {
    int maxRows = 500,
    LlmCancelToken? cancelToken,
  }) => _sql.execute(sql, maxRows: maxRows, cancelToken: cancelToken);

  @override
  Future<ThreadSummary?> loadCachedThreadMeta(String threadId) async {
    if (_syncedRemoteTids.contains(threadId)) {
      return _remoteOnly[threadId]?.meta;
    }
    final row =
        await (db.select(db.threadMetaTable)..where(
              (t) => t.siteId.equals(siteId) & t.threadId.equals(threadId),
            ))
            .getSingleOrNull();
    if (row == null) return null;
    return ThreadSummary(
      id: row.threadId,
      boardId: row.boardId,
      title: row.title,
      authorName: row.authorName,
      authorId: row.authorId,
      createdDate: DateTime.fromMillisecondsSinceEpoch(
        row.createdDateMs,
        isUtc: true,
      ),
      replyCount: row.replyCount,
      viewCount: row.viewCount,
      lastPostAt: DateTime.fromMillisecondsSinceEpoch(
        row.lastPostAtMs,
        isUtc: true,
      ),
      lastPosterName: row.lastPosterName,
    );
  }

  @override
  Future<List<Post>> loadCachedThreadPosts(String threadId) async {
    if (_syncedRemoteTids.contains(threadId)) {
      return _remoteOnly[threadId]?.posts ?? const <Post>[];
    }
    final rows =
        await (db.select(db.postCacheTable)
              ..where(
                (t) =>
                    t.siteId.equals(siteId) &
                    t.threadId.equals(threadId) &
                    t.isDeleted.equals(false),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.sortKey)]))
            .get();
    return <Post>[
      for (final r in rows)
        Post(
          id: r.postId,
          authorName: r.authorName,
          authorId: r.authorId,
          postedAt: DateTime.fromMillisecondsSinceEpoch(
            r.postedAtMs,
            isUtc: true,
          ),
          content: ContentCodec.decode(r.contentJson),
          rawHtml: r.rawHtml,
          floor: r.floor,
          sortKey: r.sortKey,
          contentHash: r.contentHash,
        ),
    ];
  }

  @override
  Future<({ThreadSummary? meta, List<Post> posts, bool fromCache})> peekThread(
    String threadId, {
    bool includeTail = false,
    LlmCancelToken? cancelToken,
  }) async {
    final localPosts = await loadCachedThreadPosts(threadId);
    final localMeta = await loadCachedThreadMeta(threadId);
    if (localPosts.isNotEmpty) {
      return (meta: localMeta, posts: localPosts, fromCache: true);
    }
    final remote = _remoteOnly[threadId];
    if (remote != null) {
      _syncedRemoteTids.add(threadId);
      return (meta: remote.meta, posts: remote.posts, fromCache: false);
    }
    return (meta: localMeta, posts: const <Post>[], fromCache: true);
  }

  @override
  Future<List<Post>> readThreadPage(
    String threadId,
    int page, {
    LlmCancelToken? cancelToken,
  }) async => (await peekThread(threadId, cancelToken: cancelToken)).posts;

  @override
  Future<List<ThreadSummary>> listBoardThreads({
    required String boardId,
    required ThreadListSort sort,
    required int hours,
    bool unreadOnly = false,
    LlmCancelToken? cancelToken,
  }) async {
    final rows =
        await (db.select(db.threadMetaTable)..where((t) {
              var e = t.siteId.equals(siteId);
              if (boardId.isNotEmpty && boardId != 'all') {
                e = e & t.boardId.equals(boardId);
              }
              return e;
            }))
            .get();
    return <ThreadSummary>[
      for (final r in rows)
        ThreadSummary(
          id: r.threadId,
          boardId: r.boardId,
          title: r.title,
          authorName: r.authorName,
          authorId: r.authorId,
          createdDate: DateTime.fromMillisecondsSinceEpoch(
            r.createdDateMs,
            isUtc: true,
          ),
          replyCount: r.replyCount,
          viewCount: r.viewCount,
          lastPostAt: DateTime.fromMillisecondsSinceEpoch(
            r.lastPostAtMs,
            isUtc: true,
          ),
          lastPosterName: r.lastPosterName,
        ),
    ];
  }

  @override
  Future<List<ThreadSummary>> searchForumCache({
    required String query,
    String? boardId,
    bool soldOnly = false,
    int limit = 15,
  }) async {
    final all = await listBoardThreads(
      boardId: boardId ?? 'all',
      sort: ThreadListSort.lastPost,
      hours: 336,
    );
    final q = query.toLowerCase();
    return all
        .where((t) => t.title.toLowerCase().contains(q))
        .take(limit)
        .toList();
  }

  @override
  Future<
    ({
      List<DailyFootprint> reads,
      int activeSeconds,
      List<({ThreadSummary thread, int delta})> alerts,
    })
  >
  readingFootprint(String dateKey, {int minReplyDelta = 5}) async => (
    reads: const <DailyFootprint>[],
    activeSeconds: 0,
    alerts: const <({ThreadSummary thread, int delta})>[],
  );

  @override
  Future<AgentMemberActivityStats> getUserActivityStats(String userId) async {
    final posts = await getUserCachedPosts(userId, limit: 100);
    final byBoard = <String, List<AgentMemberCachedPost>>{};
    for (final p in posts) {
      byBoard.putIfAbsent(p.boardId, () => <AgentMemberCachedPost>[]).add(p);
    }
    return AgentMemberActivityStats(
      userId: userId,
      cachedTotalPosts: posts.length,
      distinctThreadCount: posts.map((p) => p.threadId).toSet().length,
      boardBreakdown: <AgentMemberBoardStat>[
        for (final e in byBoard.entries)
          AgentMemberBoardStat(
            boardId: e.key,
            boardName: catalog.label(e.key),
            totalPosts: e.value.length,
            starterOpCount: e.value.where((p) => p.floor == 1).length,
            replyCount: e.value.where((p) => p.floor != 1).length,
          ),
      ],
    );
  }

  @override
  Future<List<AgentMemberCachedPost>> getUserCachedPosts(
    String userId, {
    String role = 'all',
    String? boardId,
    String sort = 'diverse',
    int limit = 15,
    int offset = 0,
  }) async {
    final rows =
        await (db.select(db.postCacheTable)
              ..where(
                (t) => t.siteId.equals(siteId) & t.authorId.equals(userId),
              )
              ..limit(limit, offset: offset))
            .get();
    final out = <AgentMemberCachedPost>[];
    for (final r in rows) {
      final meta = await loadCachedThreadMeta(r.threadId);
      final fid = meta?.boardId ?? '2';
      out.add(
        AgentMemberCachedPost(
          postId: r.postId,
          threadId: r.threadId,
          boardId: fid,
          boardName: catalog.label(fid),
          threadTitle: meta?.title ?? '帖子 #${r.threadId}',
          floor: r.floor,
          role: r.floor == 1 ? 'starterOp' : 'otherReply',
          postedAt: DateTime.fromMillisecondsSinceEpoch(
            r.postedAtMs,
            isUtc: true,
          ),
          plainText: r.plainText,
          imageCount: 0,
          charCount: r.plainText.length,
        ),
      );
    }
    return out;
  }

  @override
  Future<List<AgentFavoriteThread>> loadFavoriteThreads({
    int limit = 200,
  }) async {
    final rows = await db.select(db.forumFavoriteThreadTable).get();
    return <AgentFavoriteThread>[
      for (final r in rows)
        AgentFavoriteThread(
          threadId: r.threadId,
          boardId: r.boardId,
          boardName: r.boardName,
          title: r.title,
          replyCount: r.replyCount,
        ),
    ];
  }

  @override
  Future<List<AgentLocalPostNote>> loadLocalPostNotes({
    String? threadId,
    int limit = 200,
  }) async {
    final rows =
        await (db.select(db.localPostNoteTable)..where((t) {
              var e = t.siteId.equals(siteId);
              if (threadId != null) e = e & t.threadId.equals(threadId);
              return e;
            }))
            .get();
    return <AgentLocalPostNote>[
      for (final r in rows)
        AgentLocalPostNote(
          postId: r.postId,
          threadId: r.threadId,
          boardId: r.boardId,
          boardName: r.boardName,
          threadTitle: r.threadTitle,
          authorId: r.authorId,
          authorName: r.authorName,
          plainText: r.plainText,
          noteText: r.noteText,
          explicitBookmark: r.explicitBookmark,
          savedAt: DateTime.fromMillisecondsSinceEpoch(
            r.savedAtMs,
            isUtc: true,
          ),
          floor: r.floor,
          isOp: r.isOp,
        ),
    ];
  }

  @override
  Future<List<AgentLocalPostHighlight>> loadLocalPostHighlights({
    String? threadId,
    int limit = 300,
  }) async {
    final rows =
        await (db.select(db.localPostHighlightTable)..where((t) {
              var e = t.siteId.equals(siteId);
              if (threadId != null) e = e & t.threadId.equals(threadId);
              return e;
            }))
            .get();
    return <AgentLocalPostHighlight>[
      for (final r in rows)
        AgentLocalPostHighlight(
          id: r.id,
          threadId: r.threadId,
          postId: r.postId,
          color: r.color,
          exactText: r.exactText,
          noteText: r.noteText,
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            r.createdAtMs,
            isUtc: true,
          ),
        ),
    ];
  }
}

const String _usage = '''
Usage: dart run tool/bench_vfs_agent.dart [options]

Options:
  --dry-run             Run zero-network offline corpus, SQL/sh probe & schema tax verification
  --base-url <url>      OpenAI-compatible API base URL (or DEJAVU_BENCH_BASE_URL)
  --model <name>        Model name (or DEJAVU_BENCH_MODEL)
  --api-key <key>       API key (or DEJAVU_BENCH_API_KEY)
  --filter <substr>     Run only benchmark tasks whose id contains <substr>
  --out <path>          Write Markdown comparison report to <path>
  --json-out <path>     Write raw JSON benchmark metrics to <path>
  -h, --help            Show this help message
''';

({
  bool help,
  bool dryRun,
  String? baseUrl,
  String? model,
  String? apiKey,
  String? filter,
  String? outPath,
  String? jsonOutPath,
})
_parseArgs(List<String> args) {
  var help = false;
  var dryRun = false;
  String? baseUrl;
  String? model;
  String? apiKey;
  String? filter;
  String? outPath;
  String? jsonOutPath;

  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '-h':
      case '--help':
        help = true;
      case '--dry-run':
        dryRun = true;
      case '--base-url':
        if (i + 1 < args.length) baseUrl = args[++i];
      case '--model':
        if (i + 1 < args.length) model = args[++i];
      case '--api-key':
        if (i + 1 < args.length) apiKey = args[++i];
      case '--filter':
        if (i + 1 < args.length) filter = args[++i];
      case '--out':
        if (i + 1 < args.length) outPath = args[++i];
      case '--json-out':
        if (i + 1 < args.length) jsonOutPath = args[++i];
    }
  }
  return (
    help: help,
    dryRun: dryRun,
    baseUrl: baseUrl,
    model: model,
    apiKey: apiKey,
    filter: filter,
    outPath: outPath,
    jsonOutPath: jsonOutPath,
  );
}
