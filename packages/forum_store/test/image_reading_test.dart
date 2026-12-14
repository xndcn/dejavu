import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:test/test.dart';

const url = 'https://example.org/a.jpg';
StoredImageReading row({
  String site = '4d4y',
  String tid = '101',
  String ocr = 'AX9000',
}) => StoredImageReading(
  siteId: site,
  imageKey: forumImageKey(url),
  imageUrl: url,
  threadId: tid,
  postId: 'p1',
  floor: 7,
  imageIndex: 2,
  shortLabel: '铭牌',
  summaryText: '产品序列号',
  ocrText: ocr,
  detailLevel: 'standard',
  source: 'auto_tool',
  model: 'main',
  createdAtMs: 1,
  updatedAtMs: 2,
);

void main() {
  test(
    'v21 upgrade preserves posts, indexes images and repairs missing FTS',
    () async {
      final dir = await Directory.systemTemp.createTemp('dj-image-');
      final file = File('${dir.path}/state.sqlite');
      addTearDown(() => dir.delete(recursive: true));
      var db = DejavuDatabase(NativeDatabase(file));
      await db
          .into(db.threadMetaTable)
          .insert(
            ThreadMetaTableCompanion.insert(
              siteId: '4d4y',
              threadId: '101',
              boardId: '2',
              title: '测试主题',
              authorName: 'a',
              authorId: '1',
              createdDateMs: 1,
              lastPostAtMs: 2,
              lastPosterName: 'a',
              fetchedAtMs: 2,
            ),
          );
      await db
          .into(db.postCacheTable)
          .insert(
            PostCacheTableCompanion.insert(
              siteId: '4d4y',
              threadId: '101',
              postId: 'p1',
              sortKey: 7,
              floor: const Value(7),
              authorName: 'a',
              authorId: '1',
              postedAtMs: 2,
              rawHtml: '',
              contentJson: ContentCodec.encode(Content([])),
              plainText: const Value('原文'),
              parserVersion: 3,
              contentHash: 'h',
              fetchedAtMs: 2,
            ),
          );
      await db.customStatement('DROP TABLE ai_image_reading_fts');
      await db.customStatement('DROP TABLE ai_image_reading');
      await db.customStatement('PRAGMA user_version=21');
      await db.close();
      db = DejavuDatabase(NativeDatabase(file));
      expect((await db.select(db.postCacheTable).getSingle()).plainText, '原文');
      expect(db.schemaVersion, 24);
      expect(kProtectedTables, contains('ai_image_reading'));
      final store = DriftImageReadingStore(db);
      final key = forumImageKey('$url#fragment');
      expect(key, row().imageKey);
      await store.upsert(row(tid: '99'));
      await store.upsert(row());
      expect(await store.loadForThread('4d4y', '99'), isEmpty);
      expect((await store.loadByKeys('4d4y', [key]))[key]?.threadId, '101');
      expect(
        (await store.watchForThread('4d4y', '101').first).single.imageIndex,
        2,
      );
      await store.upsert(row(site: 'other', ocr: 'SECRET'));
      expect(await store.listRecent('4d4y'), hasLength(1));
      final search = UnifiedLocalSearchStore(db, siteId: '4d4y');
      for (final term in ['AX9000', '铭牌', '产品序', 'AX 铭']) {
        final hits = (await search.searchAll(term)).hits;
        expect(hits.single.category, LocalSearchCategory.ai);
        expect(hits.single.imageKey, key);
        expect(hits.single.metaLabel, contains('#7 楼图 2'));
        expect(hits.single.isAiChannel, isTrue);
      }
      expect(
        (await search.searchAll('铭牌', allowedBoardIds: {'6'})).hits,
        isEmpty,
      );
      expect((await search.searchAll('铭牌', boardId: '2')).hits, hasLength(1));
      expect(
        (await search.searchThreadCachedPages(
          '101',
          '9000',
        )).hits.single.imageIndex,
        2,
      );
      final sql = AgentSqlExecutor(
        db,
        siteId: '4d4y',
        catalog: siteBoardCatalog('4d4y'),
      );
      expect(
        (await sql.execute(
          'SELECT ocr_text FROM v_image_readings',
        )).rows.single.single,
        'AX9000',
      );
      expect((await sql.execute('SELECT * FROM ai_image_reading')).ok, isFalse);
      expect(
        (await sql.execute('SELECT * FROM main.ai_image_reading_fts')).ok,
        isFalse,
      );
      final result = await sql.execute(
        "SELECT ocr_text FROM ai_image_reading_fts WHERE ai_image_reading_fts MATCH 'AX9000'",
      );
      expect(result.ok, isTrue, reason: result.error);
      expect(result.rows.single.single, 'AX9000');
      expect(
        (await sql.execute('SELECT * FROM ai_image_reading_fts')).rows,
        hasLength(1),
      );
      await store.upsert(row(ocr: 'RX200'));
      expect((await search.searchAll('AX9000')).hits, isEmpty);
      expect((await search.searchAll('RX200')).hits, hasLength(1));
      await CacheEvictor(db).clearPostCache();
      await HistoryPruner(db).prune(DateTime.now());
      expect((await store.loadByKey('4d4y', key))?.ocrText, 'RX200');
      await db.customStatement('DROP TABLE main.ai_image_reading_fts');
      await db.close();
      db = DejavuDatabase(NativeDatabase(file));
      addTearDown(() => db.close());
      expect(
        (await UnifiedLocalSearchStore(
          db,
          siteId: '4d4y',
        ).searchAll('RX200')).hits,
        hasLength(1),
      );
      await DriftImageReadingStore(db).deleteByKey('4d4y', key);
      expect(
        (await UnifiedLocalSearchStore(
          db,
          siteId: '4d4y',
        ).searchAll('RX200')).hits,
        isEmpty,
      );
    },
  );
}
