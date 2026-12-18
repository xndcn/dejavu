import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:test/test.dart';

import 'image_reading_test.dart' show row, url;

LocalImageTextRow sample(
  String text, {
  String hash = 'pixelHash',
  String? edit,
  String? revision,
}) => LocalImageTextRow(
  siteId: '4d4y',
  imageHash: hash,
  model: 'tiny-v1',
  revision: revision ?? text,
  originalText: text,
  correctedText: edit,
  ocrText: edit ?? text,
  metadataJson: '{"test":"metadata-only"}',
  updatedAtMs: 1,
);
OcrOrigin source([String pid = 'p1']) =>
    (url: url, threadId: '101', postId: pid, floor: 7, imageIndex: 2);

void main() {
  test(
    'an obsolete Tiny model revision cannot satisfy a new original scan',
    () async {
      final db = DejavuDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = LocalImageTextStore(db, '4d4y');
      await store.save(sample('旧版识别'), [source()]);
      Future<bool> refresh([LocalImageTextRow? row]) => store.bindReader(
        source(),
        'pixelHash',
        'tiny-v2',
        thumbnail: false,
        preferredOriginalModel: 'small-v1',
        current: () => true,
        recognized: row,
      );
      expect(await refresh(), isFalse);
      final search = UnifiedLocalSearchStore(db, siteId: '4d4y');
      expect((await search.searchAll('旧版识别')).hits, hasLength(1));
      expect(await refresh(sample('新版识别').copyWith(model: 'tiny-v2')), isTrue);
      expect(await refresh(), isTrue);
      expect((await search.searchAll('旧版识别')).hits, isEmpty);
      expect((await search.searchAll('新版识别')).hits, hasLength(1));
    },
  );

  test(
    'v32 originals survive migration, late previews and empty gallery results',
    () async {
      final dir = await Directory.systemTemp.createTemp('dj-v32-ocr');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/db');
      var db = DejavuDatabase(NativeDatabase(file));
      final original = sample('原图文字', hash: 'full').copyWith(model: 'small-v1');
      await LocalImageTextStore(db, '4d4y').save(original, [source()]);
      await db.customStatement(
        'ALTER TABLE local_image_source DROP COLUMN thumbnail',
      );
      await db.customStatement('PRAGMA user_version=32');
      await db.close();
      db = DejavuDatabase(NativeDatabase(file));
      addTearDown(db.close);
      final store = LocalImageTextStore(db, '4d4y');
      final search = UnifiedLocalSearchStore(db, siteId: '4d4y');
      final preview = sample('误识文字', hash: 'thumb');
      Future<bool> reader(
        LocalImageTextRow row, {
        bool thumbnail = true,
        bool publish = true,
      }) => store.bindReader(
        source('p2'),
        row.imageHash,
        row.model,
        thumbnail: thumbnail,
        preferredOriginalModel: 'small-v1',
        current: () => true,
        recognized: publish ? row : null,
      );
      expect(
        (await db.select(db.localImageSourceTable).getSingle()).thumbnail,
        isFalse,
      );
      expect(await reader(preview), isTrue);
      expect(
        await reader(sample('降级', hash: 'full'), thumbnail: false),
        isTrue,
      );
      expect((await search.searchAll('原图文字')).hits, hasLength(2));
      expect((await search.searchAll('误识文字')).hits, isEmpty);
      expect(await db.select(db.localImageTextTable).get(), hasLength(1));
      final changed = sample('图片已换', hash: 'new');
      expect(await reader(changed, thumbnail: false, publish: false), isFalse);
      expect(await reader(changed, thumbnail: false), isTrue);
      expect((await search.searchAll('图片已换')).hits, hasLength(2));
      await store.save(sample('', hash: 'new').copyWith(model: 'small-v1'), [
        source(),
      ]);
      expect(await reader(preview), isTrue);
      expect((await search.searchAll('图片已换')).hits, isEmpty);
      expect((await search.searchAll('误识文字')).hits, isEmpty);
    },
  );

  test(
    'v30 text-only entries remain searchable until reconciled with full geometry',
    () async {
      final dir = await Directory.systemTemp.createTemp('dj-v30');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/db');
      var db = DejavuDatabase(NativeDatabase(file));
      await db.customStatement('DROP TABLE local_image_text_fts');
      await db.customStatement('DROP TABLE local_image_text');
      await db.customStatement('DROP TABLE local_image_source');
      await db.customStatement(
        'CREATE TABLE local_image_text(site_id TEXT,image_key TEXT,image_url TEXT,thread_id TEXT,post_id TEXT,floor INTEGER,image_index INTEGER,ocr_text TEXT,updated_at_ms INTEGER,PRIMARY KEY(site_id,image_key,post_id))',
      );
      await db.customStatement(
        "CREATE VIRTUAL TABLE local_image_text_fts USING fts5(ocr_text,content='local_image_text',content_rowid='rowid',tokenize='trigram')",
      );
      await db.customStatement(
        'CREATE TRIGGER local_image_text_fts_ai AFTER INSERT ON local_image_text BEGIN INSERT INTO local_image_text_fts(rowid,ocr_text) VALUES (new.rowid,new.ocr_text); END',
      );
      for (final pid in ['p1', 'p2']) {
        await db.customStatement(
          'INSERT INTO local_image_text VALUES (?,?,?,?,?,?,?,?,?)',
          ['4d4y', forumImageKey(url), url, '101', pid, 7, 2, '旧版文字', 1],
        );
      }
      await db.customStatement('PRAGMA user_version=30');
      await db.close();
      db = DejavuDatabase(NativeDatabase(file));
      addTearDown(() => db.close());
      final search = UnifiedLocalSearchStore(db, siteId: '4d4y');
      expect((await search.searchAll('旧版文字')).hits, hasLength(2));
      final store = LocalImageTextStore(db, '4d4y');
      await store.save(sample('原文', edit: '旧版文字'), [source()]);
      final row = await db.select(db.localImageTextTable).getSingle();
      expect(row.originalText, '原文');
      expect(row.correctedText, '旧版文字');
      expect(row.ocrText, '旧版文字');
      expect((await search.searchAll('metadata-only')).hits, isEmpty);
      expect(
        await store.save(sample('原文', edit: '正确答案', revision: 'r2'), [
          source(),
        ], expectedRevision: 'stale'),
        isFalse,
      );
      expect(
        await store.save(sample('原文', edit: '正确答案', revision: 'r2'), [
          source(),
        ], expectedRevision: row.revision),
        isTrue,
      );
      expect((await search.searchAll('旧版文字')).hits, isEmpty);
      expect((await search.searchAll('正确答案')).hits, hasLength(2));
      var checks = 0;
      expect(
        await store.save(sample('回滚事务'), [
          source(),
        ], current: () => ++checks < 2),
        isFalse,
      );
      expect((await search.searchAll('正确答案')).hits, hasLength(2));
      expect((await search.searchAll('回滚事务')).hits, isEmpty);
      await store.save(sample('原文', revision: 'r3'), [source()]);
      expect((await search.searchAll('正确答案')).hits, isEmpty);
      expect((await search.searchAll('原文')).hits, hasLength(2));
    },
  );

  test(
    'v29 upgrade, offline OCR, scope, corrections, fallback, FTS repair',
    () async {
      final dir = await Directory.systemTemp.createTemp('dj-local-text');
      final file = File('${dir.path}/cache.sqlite');
      addTearDown(() => dir.delete(recursive: true));
      var db = DejavuDatabase(NativeDatabase(file));
      await db
          .into(db.threadMetaTable)
          .insert(
            ThreadMetaTableCompanion.insert(
              siteId: '4d4y',
              threadId: '101',
              boardId: '2',
              title: '论坛图片',
              authorName: '作者',
              authorId: '1',
              createdDateMs: 1,
              lastPostAtMs: 2,
              lastPosterName: '作者',
              fetchedAtMs: 3,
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
              authorName: '作者',
              authorId: '1',
              postedAtMs: 1,
              rawHtml: '',
              contentJson: ContentCodec.encode(
                Content([
                  const ImageBlock(url: 'https://example.org/other'),
                  const ImageBlock(url: url),
                ]),
              ),
              plainText: const Value('原文'),
              parserVersion: 3,
              contentHash: 'h',
              fetchedAtMs: 4,
            ),
          );
      await db.customStatement('DROP TABLE local_image_text_fts');
      await db.customStatement('DROP TABLE local_image_text');
      await db.customStatement('DROP TABLE local_image_source');
      await db.customStatement('PRAGMA user_version=29');
      await db.close();
      db = DejavuDatabase(NativeDatabase(file));
      final store = LocalImageTextStore(db, '4d4y');
      final key = forumImageKey(url);
      final search = UnifiedLocalSearchStore(db, siteId: '4d4y');
      await store.save(sample('每周 7×24小时监控 ABC123'), [source()]);
      final (global, within) = await (
        search.searchAll('ABC123'),
        search.searchThreadCachedPages('101', '监控'),
      ).wait;
      final hit = global.hits.single;
      expect(hit.category, LocalSearchCategory.post);
      expect(hit.isAiChannel, isFalse);
      expect(hit.metaLabel, '图片文字 · #7 楼图 2');
      expect(hit.postId, 'p1');
      expect(within.hits.single.imageIndex, 2);
      expect(within.hits.single.isLocalImageText, isTrue);
      expect(
        (await db.select(db.localImageSourceTable).getSingle()).imageKey,
        key,
      );
      expect(
        (await search.searchAll('监控 abc123', boardId: '2')).hits,
        hasLength(1),
      );
      expect(
        (await search.searchAll('小时监控', allowedBoardIds: {'6'})).hits,
        isEmpty,
      );
      expect((await search.searchAll('ABC123', boardId: '6')).hits, isEmpty);
      expect(
        (await UnifiedLocalSearchStore(
          db,
          siteId: 'other',
        ).searchAll('ABC123')).hits,
        isEmpty,
      );
      expect(await DriftImageReadingStore(db).loadByKey('4d4y', key), isNull);
      await DriftImageReadingStore(db).upsert(row(ocr: 'ABC123'));
      expect((await search.searchAll('ABC123')).hits, hasLength(1));
      Future<bool> save(String text, {String id = 'p1'}) =>
          store.save(sample(text), [source(id)]);
      await save('编号 XYZ789');
      expect((await search.searchAll('ABC123')).hits, isEmpty);
      expect((await search.searchAll('铭牌')).hits.single.isAiChannel, isTrue);
      final stamp = (await search.searchAll('XYZ789')).hits.single.timestampMs;
      await save('编号 XYZ789');
      expect((await search.searchAll('XYZ789')).hits.single.timestampMs, stamp);
      await save('编号 XYZ789', id: 'p2');
      await save('更新后的编号');
      expect((await search.searchAll('更新后的编号')).hits, hasLength(2));
      expect((await search.searchAll('XYZ789')).hits, isEmpty);
      expect(
        (await search.searchThreadCachedPages('101', '更新')).hits,
        hasLength(1),
      );
      for (final table in [
        'local_image_text',
        'local_image_source',
        'local_image_text_fts',
        'local_image_text_fts_data',
      ]) {
        expect(
          AgentSqlExecutor.validateSql("SELECT * FROM '$table'").isValid,
          isFalse,
        );
      }
      await db.customStatement('UPDATE post_cache SET is_deleted=1');
      expect((await search.searchAll('更新后的编号')).hits.single.postId, 'p2');
      await db.customStatement('DROP TABLE local_image_text_fts');
      expect((await search.searchAll('更新后的编号')).hits.single.postId, 'p2');
      await db.close();
      db = DejavuDatabase(NativeDatabase(file));
      addTearDown(() => db.close());
      final fresh = UnifiedLocalSearchStore(db, siteId: '4d4y');
      expect((await fresh.searchAll('更新后的编号')).hits.single.postId, 'p2');
      await LocalImageTextStore(db, '4d4y').save(sample(''), [source()]);
      expect((await fresh.searchAll('更新后的编号')).hits, isEmpty);
    },
  );
}
