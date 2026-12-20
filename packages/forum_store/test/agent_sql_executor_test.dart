import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:test/test.dart';

class _PausedRead extends DejavuDatabase {
  _PausedRead(super.e);
  final reading = Completer<void>();
  final resume = Completer<void>();

  @override
  Future<void> customStatement(String statement, [List<dynamic>? args]) async {
    await super.customStatement(statement, args);
    if (statement == 'PRAGMA query_only = ON') {
      reading.complete();
      await resume.future;
    }
  }
}

void main() {
  for (final background in [false, true]) {
    test(
      'a concurrent AI draft write never inherits Agent query_only (background=$background)',
      () async {
        final dir = await Directory.systemTemp.createTemp('agent-concurrency-');
        addTearDown(() => dir.delete(recursive: true));
        final db = _PausedRead(
          background
              ? NativeDatabase.createInBackground(File('${dir.path}/agent.db'))
              : NativeDatabase.memory(),
        );
        addTearDown(db.close);
        final executor = AgentSqlExecutor(
          db,
          siteId: '4d4y',
          catalog: siteBoardCatalog('4d4y'),
        );
        final query = executor.execute('SELECT count(*) FROM v_posts');
        await db.reading.future;
        final store = AiRuntimeStore(db, '4d4y');
        final write = store.saveDrafts({'id': '{}'});
        final check = expectLater(write, completes);
        await Future<void>.delayed(Duration.zero);
        db.resume.complete();
        expect((await query).ok, isTrue);
        await check;
        expect((await db.select(db.aiTaskDraftTable).getSingle()).taskId, 'id');
      },
    );
  }

  group('AgentSqlExecutor static safety validator', () {
    test('allows SELECT and WITH queries on semantic views and CTEs', () {
      expect(
        AgentSqlExecutor.validateSql(
          'SELECT tid, title FROM v_threads WHERE board_id = \'6\' ORDER BY created_ms DESC;',
        ).isValid,
        isTrue,
      );
      expect(
        AgentSqlExecutor.validateSql(
          'WITH m4 AS (SELECT tid, title FROM v_threads WHERE title LIKE \'%DROP%\') '
          'SELECT m4.tid, n.note_text FROM m4 LEFT JOIN v_notes n ON n.tid = m4.tid',
        ).isValid,
        isTrue,
      );
      expect(
        AgentSqlExecutor.validateSql(
          'SELECT p.tid, p.plain_text FROM post_cache_fts f JOIN v_posts p ON p.rowid = f.rowid '
          'WHERE post_cache_fts MATCH \'"Mac"\'',
        ).isValid,
        isTrue,
      );
    });

    test(
      'blocks writes, PRAGMA, multi-statements, system catalogs, and private physical tables',
      () {
        final blocked = <String>[
          'DELETE FROM v_threads',
          'INSERT INTO v_threads VALUES (1)',
          'UPDATE v_threads SET title = \'x\'',
          'DROP VIEW v_threads',
          'PRAGMA table_info(post_cache)',
          'SELECT * FROM v_threads; DROP TABLE post_cache',
          'SELECT * FROM sqlite_master',
          'SELECT * FROM compose_draft',
          'SELECT * FROM llm_usage_log',
          'SELECT * FROM ai_prompt_override',
          'SELECT * FROM post_cache',
          'SELECT * FROM unknown_table',
          'SELECT * FROM main.post_cache_fts',
          "SELECT * FROM 'post_cache'",
        ];
        for (final sql in blocked) {
          final v = AgentSqlExecutor.validateSql(sql);
          expect(v.isValid, isFalse, reason: 'Expected blocked SQL: $sql');
        }
      },
    );
  });

  group('AgentSqlExecutor live SQLite semantic views', () {
    late DejavuDatabase db;
    late AgentSqlExecutor executor;

    setUp(() async {
      db = DejavuDatabase(NativeDatabase.memory());
      executor = AgentSqlExecutor(
        db,
        siteId: '4d4y',
        catalog: siteBoardCatalog('4d4y'),
        maxCellChars: 80,
      );
      final nowMs = DateTime.utc(2026, 12, 10, 12).millisecondsSinceEpoch;

      // Active site data
      await db
          .into(db.threadMetaTable)
          .insert(
            ThreadMetaTableCompanion.insert(
              siteId: '4d4y',
              threadId: '501',
              boardId: '6',
              title: '出 Mac Mini M4 3800',
              authorName: 'Alice',
              authorId: 'u1',
              createdDateMs: nowMs - 86400000,
              replyCount: const Value<int>(15),
              viewCount: const Value<int>(300),
              lastPostAtMs: nowMs,
              lastPosterName: 'Bob',
              fetchedAtMs: nowMs,
            ),
          );
      // Other site data (must be isolated!)
      await db
          .into(db.threadMetaTable)
          .insert(
            ThreadMetaTableCompanion.insert(
              siteId: 'other_site',
              threadId: '999',
              boardId: '2',
              title: 'SECRET OTHER SITE THREAD',
              authorName: 'Eve',
              authorId: 'u9',
              createdDateMs: nowMs,
              lastPostAtMs: nowMs,
              lastPosterName: 'Eve',
              fetchedAtMs: nowMs,
            ),
          );
      await db
          .into(db.postCacheTable)
          .insert(
            PostCacheTableCompanion.insert(
              siteId: '4d4y',
              postId: 'p501_1',
              threadId: '501',
              sortKey: 1,
              floor: const Value<int>(1),
              authorName: 'Alice',
              authorId: 'u1',
              postedAtMs: nowMs - 80000000,
              rawHtml: '<b>raw html hidden</b>',
              contentJson: '{}',
              plainText: Value<String>('国行箱说全 ${'A' * 120}'),
              parserVersion: 3,
              contentHash: 'h1',
              fetchedAtMs: nowMs,
            ),
          );
      await db
          .into(db.forumFavoriteThreadTable)
          .insert(
            ForumFavoriteThreadTableCompanion.insert(
              siteId: '4d4y',
              threadId: '501',
              title: '出 Mac Mini M4 3800',
              boardId: '6',
              boardName: 'Buy & Sell',
              replyCount: const Value<int>(15),
              syncedAtMs: nowMs,
            ),
          );
      await db
          .into(db.readStateTable)
          .insert(
            ReadStateTableCompanion.insert(
              siteId: '4d4y',
              threadId: '501',
              lastOpenedAtMs: nowMs - 10000,
              lastReadReplyCount: const Value<int>(10),
            ),
          );
      await db
          .into(db.localPostNoteTable)
          .insert(
            LocalPostNoteTableCompanion.insert(
              siteId: '4d4y',
              threadId: '501',
              postId: 'p501_1',
              floor: const Value<int>(1),
              boardId: '6',
              boardName: 'Buy & Sell',
              threadTitle: '出 Mac Mini M4 3800',
              authorId: 'u1',
              authorName: 'Alice',
              postedAtMs: nowMs,
              savedAtMs: nowMs,
              updatedAtMs: nowMs,
              contentJson: '{}',
              contentHash: 'hn',
              plainText: '国行箱说全',
              noteText: const Value<String>('值得关注'),
            ),
          );
      await db
          .into(db.localPostHighlightTable)
          .insert(
            LocalPostHighlightTableCompanion.insert(
              id: 'hl_1',
              siteId: '4d4y',
              threadId: '501',
              postId: 'p501_1',
              color: 'vermilion',
              blockIndex: 0,
              startOffset: 0,
              endOffset: 5,
              exactText: '国行箱说全',
              noteText: const Value<String>('重点'),
              createdAtMs: nowMs,
              updatedAtMs: nowMs,
            ),
          );
      await db
          .into(db.composeDraftTable)
          .insert(
            ComposeDraftTableCompanion.insert(
              id: 'draft_secret',
              siteId: '4d4y',
              kind: 'reply',
              boardId: '6',
              markdownBody: const Value<String>('PRIVATE DRAFT'),
              createdAtMs: nowMs,
              updatedAtMs: nowMs,
            ),
          );
    });

    tearDown(() => db.close());

    test(
      'unjoined FTS follows each scope without shadowing application search',
      () async {
        const q =
            "SELECT rowid FROM post_cache_fts WHERE post_cache_fts MATCH '国行箱'";
        final results = await Future.wait([
          for (final ids in <Set<String>?>[
            {'2'},
            {'6'},
            {},
            null,
          ])
            executor.execute(q, allowedBoardIds: ids),
        ]);
        expect(results.every((r) => r.ok), true);
        expect(results.map((r) => r.rows.length), [0, 1, 0, 1]);
        expect(
          (await executor.execute('SELECT missing FROM post_cache_fts')).ok,
          false,
        );
        expect(
          await db
              .customSelect(
                "SELECT name FROM sqlite_temp_master WHERE name='post_cache_fts'",
              )
              .get(),
          isEmpty,
        );
        expect(await db.customSelect(q).get(), hasLength(1));
      },
    );

    test(
      'queries v_threads, v_posts, v_favorites, v_notes, v_highlights with site isolation & cell clipping',
      () async {
        final tRes = await executor.execute(
          'SELECT tid, board_name, is_favorite, unread_reply_delta, cached_posts FROM v_threads',
        );
        expect(tRes.ok, isTrue);
        expect(tRes.rows, hasLength(1));
        expect(tRes.rows.first[0], '501');
        expect(tRes.rows.first[1], 'Buy & Sell');
        expect(tRes.rows.first[2], 1);
        expect(tRes.rows.first[3], 5);
        expect(tRes.rows.first[4], 1);

        final pRes = await executor.execute(
          'SELECT post_id, plain_text FROM v_posts WHERE tid = \'501\'',
        );
        expect(pRes.ok, isTrue);
        expect(pRes.rows, hasLength(1));
        final clipped = pRes.rows.first[1] as String;
        expect(clipped.length, lessThanOrEqualTo(81));
        expect(clipped, endsWith('…'));

        final nRes = await executor.execute(
          'SELECT tid, note_text FROM v_notes',
        );
        expect(nRes.ok, isTrue);
        expect(nRes.rows.first[1], '值得关注');

        final hRes = await executor.execute(
          'SELECT tid, exact_text, color FROM v_highlights',
        );
        expect(hRes.ok, isTrue);
        expect(hRes.rows.first[1], '国行箱说全');

        final draftDenied = await executor.execute(
          'SELECT * FROM compose_draft',
        );
        expect(draftDenied.ok, isFalse);
        expect(draftDenied.error, contains('compose_draft'));

        // Verify DB remains writable for normal app operations after PRAGMA query_only reset.
        await db
            .into(db.threadStatSnapshotTable)
            .insert(
              ThreadStatSnapshotTableCompanion.insert(
                siteId: '4d4y',
                threadId: '501',
                tsMs: 123456,
                replyCount: 15,
                viewCount: 300,
              ),
            );
        final snapRes = await executor.execute(
          'SELECT tid, reply_count FROM v_thread_snapshots',
        );
        expect(snapRes.ok, isTrue);
        expect(snapRes.rows, hasLength(1));
      },
    );

    test(
      'daily archive projects both short columns with original titles',
      () async {
        final refs = {
          for (var i = 1; i <= 4; i++)
            'T$i': BriefThreadInputMeta(
              ref: 'T$i',
              threadId: 't$i',
              boardId: '2',
              title: '题目$i',
              following: false,
              isNewInWindow: i <= 2,
              validFloors: {1, 2},
              postIdByFloor: {2: 'p$i'},
            ),
        };
        final brief = validateDailyBriefOutput(
          threadsByRef: refs,
          rawText:
              '{"pulse":"今日","fresh_threads":[{"ref":"T1","threads":["T1","T2"],"gist":"首发[T1#1]与[T2#2]"}],"serendipity":[{"ref":"T3","threads":["T3","T4"],"angle":"破茧[T3#1]和[T4#2]"}]}',
        ).brief!;
        final store = DriftLivingArtifactStore(db);
        await store.save(
          LivingArtifact(
            siteId: '4d4y',
            id: 'daily:2026-12-10',
            dateKey: '2026-12-10',
            title: '日报',
            kind: LivingArtifactKind.daily,
            createdAtMs: 2,
            updatedAtMs: 2,
            payload: LivingArtifactPayload(
              catchup: DailyCatchupPayload(
                editions: [
                  CatchupEdition(
                    id: 'ed',
                    fromMs: 1,
                    toMs: 2,
                    kind: 'brief',
                    createdAtMs: 2,
                    brief: brief,
                  ),
                ],
              ),
            ),
          ),
        );
        final saved = await store.loadDaily('4d4y', '2026-12-10');
        final archived = saved!.payload.catchup!.editions.single.brief!;
        expect(archived.freshThreads.single.related.single.jumpPostId, 'p2');
        expect(archived.serendipity.single.related.single.jumpPostId, 'p4');
        final text = (await executor.loadLivingArtifacts(
          kind: 'daily',
        )).single.markdownBody;
        for (var i = 1; i <= 4; i++) {
          expect(text, contains('[T$i] 题目$i'));
        }
        expect(text, contains('首发[T1#1]与[T2#2]'));
        expect(text, contains('破茧[T3#1]和[T4#2]'));
      },
    );

    test(
      'serializes concurrent execute() calls safely and extracts LivingArtifactPayload summaryMd & timelineEntries.markdown',
      () async {
        final nowMs = DateTime.utc(2026, 12, 10, 12, 0).millisecondsSinceEpoch;
        await db
            .into(db.aiLivingArtifactTable)
            .insert(
              AiLivingArtifactTableCompanion.insert(
                siteId: '4d4y',
                id: 'dossier:mac',
                kind: 'dossier',
                title: 'Mac Mini 专题',
                brief: const Value<String>('研究价格与避坑'),
                payloadJson: const Value<String>(
                  '{"summaryMd":"核心研判：M4 性价比突出。","consensusMd":"16G 起步","minorityMd":"低配够用"}',
                ),
                createdAtMs: nowMs,
                updatedAtMs: nowMs,
              ),
            );
        await db
            .into(db.aiLivingArtifactTable)
            .insert(
              AiLivingArtifactTableCompanion.insert(
                siteId: '4d4y',
                id: 'daily:2026-12-10',
                kind: 'daily',
                title: '2026-12-10 社区日报',
                brief: const Value<String>('今日增量'),
                payloadJson: const Value<String>(
                  '{"timelineEntries":[{"windowLabel":"午间","markdown":"### [新爆热帖] 测试条目"}]}',
                ),
                createdAtMs: nowMs,
                updatedAtMs: nowMs,
              ),
            );
        await db
            .into(db.aiLivingArtifactTable)
            .insert(
              AiLivingArtifactTableCompanion.insert(
                siteId: '4d4y',
                id: ReaderMemoryProfile.artifactId,
                kind: 'readerMemory',
                title: '阅读记忆档案',
                brief: const Value<String>('关注本地软件与硬件'),
                payloadJson: Value<String>(
                  jsonEncode(
                    const LivingArtifactPayload(
                      readerMemory: ReaderMemoryProfile(
                        summaryLine: '关注本地软件与硬件',
                        revision: MemoryRevision(
                          1,
                          ['s1'],
                          [],
                          ReaderMemoryProfile(summaryLine: '历史撤销数据'),
                        ),
                        pinnedInterests: <String>['静音 4 盘位 NAS'],
                        stableInterests: <MemoryStableInterest>[
                          MemoryStableInterest(
                            id: 's1',
                            topic: '离线阅读器',
                            why: '多次深读并划线',
                            confidence: 'high',
                            evidence: <String>['深读 5 分钟'],
                          ),
                        ],
                      ),
                    ).toJson(),
                  ),
                ),
                createdAtMs: nowMs,
                updatedAtMs: nowMs,
              ),
            );

        final otherExec = AgentSqlExecutor(
          db,
          siteId: '4d4y',
          catalog: siteBoardCatalog('4d4y'),
        );
        // Run 6 concurrent SQL queries across two executor instances on the same DB.
        final results = await Future.wait<AgentSqlResult>([
          for (var i = 0; i < 6; i++)
            (i.isEven ? executor : otherExec).execute(
              'SELECT tid, title FROM v_threads',
            ),
        ]);
        for (final r in results) {
          expect(r.ok, isTrue, reason: r.error);
          expect(r.rows, hasLength(1));
        }

        // Verify /memory/ extraction reads real LivingArtifactPayload fields
        final dossiers = await executor.loadLivingArtifacts(kind: 'dossier');
        expect(dossiers, hasLength(1));
        expect(dossiers.single.markdownBody, contains('核心研判：M4 性价比突出'));
        expect(dossiers.single.markdownBody, contains('## 主流共识'));
        expect(dossiers.single.markdownBody, contains('## 少数派与反方亲历'));

        final dailies = await executor.loadLivingArtifacts(kind: 'daily');
        expect(dailies, hasLength(1));
        expect(dailies.single.markdownBody, contains('### [新爆热帖] 测试条目'));

        final memories = await executor.loadLivingArtifacts(
          id: ReaderMemoryProfile.artifactId,
          limit: 1,
        );
        expect(memories, hasLength(1));
        expect(memories.single.markdownBody, isNot(contains('历史撤销数据')));
        final projection = await executor.execute(
          "SELECT body_excerpt FROM v_artifacts WHERE kind = 'readerMemory'",
        );
        expect(projection.rows.single.single, '关注本地软件与硬件');
        expect(memories.single.markdownBody, contains('## 置顶偏好'));
        expect(memories.single.markdownBody, contains('静音 4 盘位 NAS'));
        expect(memories.single.markdownBody, contains('## 长期稳定关注'));
        expect(memories.single.markdownBody, contains('深读 5 分钟'));
      },
    );

    test(
      'v_artifacts filters single and multi-board JSON board_scope accurately',
      () async {
        final nowMs = DateTime.utc(2026, 12, 10, 12).millisecondsSinceEpoch;
        Future<void> putArtifact(String id, String boardScope) => db
            .into(db.aiLivingArtifactTable)
            .insert(
              AiLivingArtifactTableCompanion.insert(
                siteId: '4d4y',
                id: id,
                kind: 'daily',
                title: id,
                boardScope: Value<String>(boardScope),
                createdAtMs: nowMs,
                updatedAtMs: nowMs,
              ),
            );
        await putArtifact('a_single_allowed', BoardScope.only(['6']).encode());
        await putArtifact('a_single_hidden', BoardScope.only(['2']).encode());
        await putArtifact('a_all', const BoardScope.all().encode());
        await putArtifact(
          'a_multi_allowed',
          BoardScope.only(['6', '63']).encode(),
        );
        await putArtifact(
          'a_multi_mixed',
          BoardScope.only(['2', '6']).encode(),
        );
        await putArtifact('a_empty_arr', BoardScope.only(const []).encode());
        await putArtifact('a_non_string_arr', '[6]');
        await putArtifact('a_malformed', '[not-json');

        final scoped = await executor.execute(
          'SELECT id FROM v_artifacts ORDER BY id',
          allowedBoardIds: const {'6', '63'},
        );
        expect(scoped.ok, isTrue, reason: scoped.error);
        expect(
          scoped.rows.map((r) => r.single).toList(),
          equals(<String>['a_multi_allowed', 'a_single_allowed']),
        );

        final emptyScope = await executor.execute(
          'SELECT id FROM v_artifacts',
          allowedBoardIds: const <String>{},
        );
        expect(emptyScope.ok, isTrue, reason: emptyScope.error);
        expect(emptyScope.rows, isEmpty);

        final unrestricted = await executor.execute(
          'SELECT id FROM v_artifacts',
        );
        expect(unrestricted.ok, isTrue, reason: unrestricted.error);
        expect(unrestricted.rows, hasLength(8));
      },
    );
  });
}
