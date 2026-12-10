import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:test/test.dart';

void main() {
  late DejavuDatabase db;
  late UnifiedLocalSearchStore searchStore;

  setUp(() async {
    db = DejavuDatabase(NativeDatabase.memory());
    searchStore = UnifiedLocalSearchStore(db, siteId: '4d4y');
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> seedAllSixSources() async {
    final now = DateTime.utc(2026, 12, 10, 8, 0).millisecondsSinceEpoch;
    final content1 = Content(<Block>[
      TextBlock(<Inline>[
        const TextRun('半自动意式咖啡机配平刀磨豆机，定时预热 HomeKit 插座真香，预算 5000 内足够。'),
      ]),
    ]);
    final content2 = Content(<Block>[
      TextBlock(<Inline>[const TextRun('买一台入门咖啡机只需要 2000，关键看磨豆机。')]),
    ]);
    await db
        .into(db.threadMetaTable)
        .insert(
          ThreadMetaTableCompanion.insert(
            siteId: '4d4y',
            threadId: '3479812',
            boardId: '2',
            title: '家里换了半自动意式咖啡机三个月真实体验',
            authorName: 'roast_lab',
            authorId: '101',
            createdDateMs: now - 86400000,
            replyCount: const Value<int>(128),
            viewCount: const Value<int>(4100),
            lastPostAtMs: now - 1000,
            lastPosterName: 'bean_hunter',
            totalPages: const Value<int?>(3),
            fetchedAtMs: now,
          ),
        );
    await db
        .into(db.threadMetaTable)
        .insert(
          ThreadMetaTableCompanion.insert(
            siteId: '4d4y',
            threadId: '3480056',
            boardId: '6',
            title: '出一部红米手机',
            authorName: 'seller_a',
            authorId: '202',
            createdDateMs: now - 3600000,
            replyCount: const Value<int>(5),
            viewCount: const Value<int>(90),
            lastPostAtMs: now - 500,
            lastPosterName: 'buyer_b',
            totalPages: const Value<int?>(1),
            fetchedAtMs: now,
          ),
        );

    // 1. post_cache: one with plainText populated, one legacy empty plainText to test lazy backfill
    await db
        .into(db.postCacheTable)
        .insert(
          PostCacheTableCompanion.insert(
            siteId: '4d4y',
            postId: '75010001',
            threadId: '3479812',
            sortKey: 1,
            floor: const Value<int?>(1),
            authorName: 'roast_lab',
            authorId: '101',
            postedAtMs: now - 86400000,
            rawHtml: '<p>raw1</p>',
            contentJson: ContentCodec.encode(content1),
            plainText: Value<String>(content1.plainText()),
            parserVersion: 3,
            contentHash: 'h1',
            fetchedAtMs: now,
          ),
        );
    await db
        .into(db.postCacheTable)
        .insert(
          PostCacheTableCompanion.insert(
            siteId: '4d4y',
            postId: '75010099',
            threadId: '3479812',
            sortKey: 51,
            floor: const Value<int?>(51),
            authorName: 'bean_hunter',
            authorId: '102',
            postedAtMs: now - 3600000,
            rawHtml: '<p>raw2</p>',
            contentJson: ContentCodec.encode(content2),
            // Intentionally empty plainText to exercise lazy backfill from contentJson
            plainText: const Value<String>(''),
            parserVersion: 3,
            contentHash: 'h2',
            fetchedAtMs: now,
          ),
        );
    await db
        .into(db.threadPageTable)
        .insert(
          ThreadPageTableCompanion.insert(
            siteId: '4d4y',
            threadId: '3479812',
            page: 1,
            firstSortKey: 1,
            lastSortKey: 50,
            postCount: 1,
            fetchedAtMs: now,
          ),
        );
    await db
        .into(db.threadPageTable)
        .insert(
          ThreadPageTableCompanion.insert(
            siteId: '4d4y',
            threadId: '3479812',
            page: 2,
            firstSortKey: 51,
            lastSortKey: 100,
            postCount: 1,
            fetchedAtMs: now + 1,
          ),
        );

    // 3. local_post_note + local_post_highlight
    await db
        .into(db.localPostNoteTable)
        .insert(
          LocalPostNoteTableCompanion.insert(
            siteId: '4d4y',
            threadId: '3479812',
            postId: '75010001',
            floor: const Value<int?>(1),
            page: const Value<int?>(1),
            boardId: '2',
            boardName: 'Discovery',
            threadTitle: '家里换了半自动意式咖啡机三个月真实体验',
            authorId: '101',
            authorName: 'roast_lab',
            postedAtMs: now - 86400000,
            savedAtMs: now - 10000,
            updatedAtMs: now - 5000,
            contentJson: ContentCodec.encode(content1),
            contentHash: 'h1',
            plainText: content1.plainText(),
            noteText: const Value<String>('顺手配一个 HomeKit 定时插座'),
          ),
        );
    await db
        .into(db.localPostHighlightTable)
        .insert(
          LocalPostHighlightTableCompanion.insert(
            id: 'hl_1',
            siteId: '4d4y',
            threadId: '3479812',
            postId: '75010001',
            color: 'c1',
            blockIndex: 0,
            startOffset: 0,
            endOffset: 10,
            exactText: '半自动意式咖啡机',
            noteText: const Value<String>('预算控制'),
            createdAtMs: now - 4000,
            updatedAtMs: now - 4000,
          ),
        );

    // 4. forum_favorite_thread
    await db
        .into(db.forumFavoriteThreadTable)
        .insert(
          ForumFavoriteThreadTableCompanion.insert(
            siteId: '4d4y',
            threadId: '3479812',
            title: '家里换了半自动意式咖啡机三个月真实体验',
            boardId: '2',
            boardName: 'Discovery',
            replyCount: const Value<int>(128),
            lastPostAtMs: Value<int?>(now - 1000),
            syncedAtMs: now,
          ),
        );

    // 5. read_state (footprint)
    await db
        .into(db.readStateTable)
        .insert(
          ReadStateTableCompanion.insert(
            siteId: '4d4y',
            threadId: '3479812',
            lastReadPostId: const Value<String?>('75010001'),
            lastReadSortKey: const Value<int?>(1),
            lastOpenedAtMs: now - 2000,
            lastReadReplyCount: const Value<int?>(114),
          ),
        );

    // 6. ai_summary + ai_living_artifact
    await db
        .into(db.aiSummaryTable)
        .insert(
          AiSummaryTableCompanion.insert(
            siteId: '4d4y',
            threadId: '3479812',
            coveredUntilSortKey: 51,
            coveredPostCount: 2,
            summaryMd: '总结：咖啡机预算优先给磨豆机，HomeKit 定时插座很实用。',
            postIdsBySequenceJson: '["75010001"]',
            model: 'gpt-4o-mini',
            promptVersion: 1,
            createdAtMs: now - 3000,
          ),
        );
    // Active AI Search history session (`adHocQa`) IS indexed.
    await db
        .into(db.aiLivingArtifactTable)
        .insert(
          AiLivingArtifactTableCompanion.insert(
            siteId: '4d4y',
            id: 'qa:coffee',
            kind: 'adHocQa',
            title: '家用咖啡机与豆单 AI 搜索',
            brief: const Value<String>('查询社区对半自动咖啡机的讨论。'),
            payloadJson: const Value<String>('{"summaryMd":"意式咖啡机选购要点"}'),
            createdAtMs: now - 5000,
            updatedAtMs: now - 1500,
          ),
        );
    // Legacy `dossier` row must be excluded from local AI search results.
    await db
        .into(db.aiLivingArtifactTable)
        .insert(
          AiLivingArtifactTableCompanion.insert(
            siteId: '4d4y',
            id: 'dossier:legacy_coffee',
            kind: 'dossier',
            title: '旧版咖啡机专题',
            brief: const Value<String>('旧版咖啡机专题'),
            payloadJson: const Value<String>('{"summaryMd":"旧版咖啡机"}'),
            createdAtMs: now - 6000,
            updatedAtMs: now - 2500,
          ),
        );
  }

  test(
    'searches all 6 local categories with FTS5 trigram and lazy plain_text backfill',
    () async {
      await seedAllSixSources();

      final res = await searchStore.searchAll('咖啡机');
      expect(res.countFor(LocalSearchCategory.post), 2);
      expect(res.countFor(LocalSearchCategory.thread), 1);
      expect(res.countFor(LocalSearchCategory.note), 1);
      expect(res.countFor(LocalSearchCategory.favorite), 1);
      expect(res.countFor(LocalSearchCategory.footprint), 1);
      expect(res.countFor(LocalSearchCategory.ai), 2);
      expect(res.countFor(LocalSearchCategory.all), 8);

      // Category filter keeps full counts map while narrowing returned hits.
      final notesOnly = await searchStore.searchAll(
        '咖啡机',
        category: LocalSearchCategory.note,
      );
      expect(notesOnly.hits.length, 1);
      expect(notesOnly.hits.first.noteExcerpt, contains('HomeKit'));
      expect(notesOnly.countFor(LocalSearchCategory.post), 2);

      // Short 1-2 char CJK terms work via hybrid fallback (trigram alone skips <3 chars).
      final shortRes = await searchStore.searchAll('咖啡');
      expect(shortRes.countFor(LocalSearchCategory.post), 2);

      // Board filter narrows to matching board.
      final board6 = await searchStore.searchAll('出', boardId: '6');
      expect(board6.countFor(LocalSearchCategory.thread), 1);
      expect(board6.hits.first.threadId, '3480056');
    },
  );

  test(
    'searchThreadCachedPages spans all cached pages and reports uncached boundary',
    () async {
      await seedAllSixSources();

      final res = await searchStore.searchThreadCachedPages('3479812', '咖啡机');
      expect(res.cachedPagesCount, 2);
      expect(res.totalPages, 3);
      expect(res.hasUncachedPages, isTrue);
      expect(res.hits.length, 2);
      expect(res.hits.first.page, 1);
      expect(res.hits.first.floor, 1);
      expect(res.hits.last.page, 2);
      expect(res.hits.last.floor, 51);
    },
  );

  test(
    'FTS5 triggers stay synchronized on post_cache deletion / cache eviction',
    () async {
      await seedAllSixSources();
      final before = await searchStore.searchAll('磨豆机');
      expect(before.countFor(LocalSearchCategory.post), 2);

      // Clear evictable post_cache; FTS triggers must remove stale post hits while preserving notes/AI.
      await CacheEvictor(db).clearPostCache();
      final after = await searchStore.searchAll('磨豆机');
      expect(after.countFor(LocalSearchCategory.post), 0);
      expect(after.countFor(LocalSearchCategory.ai), 1);
    },
  );

  test(
    'loadRecentLocal returns recent footprint hits for zero-query state',
    () async {
      await seedAllSixSources();
      final recent = await searchStore.loadRecentLocal();
      expect(recent.length, 1);
      expect(recent.first.threadId, '3479812');
    },
  );
}
