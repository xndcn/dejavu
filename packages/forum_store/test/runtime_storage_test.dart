import 'dart:io';

import 'package:drift/native.dart';
import 'package:forum_store/forum_store.dart';
import 'package:test/test.dart';

const _tables = ['image_cache_index', 'video_metadata', 'ai_task_draft'];

ImageIndexRow _image(String site, String key, int order) => ImageIndexRow(
  siteId: site,
  imageKey: key,
  width: 50,
  height: 80,
  mimeExt: 'png',
  animated: false,
  thumbnail: true,
  fileBytes: 123,
  layoutOrder: order,
);

void main() {
  test('v31 upgrade, dual-site restart, and draft ordering', () async {
    final temp = await Directory.systemTemp.createTemp('dejavu-runtime-');
    addTearDown(() => temp.delete(recursive: true));
    final file = File('${temp.path}/app.sqlite');
    var db = DejavuDatabase(NativeDatabase(file));
    addTearDown(() => db.close());
    for (final name in _tables) {
      await db.customStatement('DROP TABLE $name');
      expect(
        AgentSqlExecutor.validateSql('SELECT * FROM $name').isValid,
        isFalse,
      );
      expect(
        AgentSqlExecutor.validateSql("SELECT * FROM '$name'").isValid,
        isFalse,
      );
    }
    await db.customStatement(
      "INSERT INTO read_state(site_id,thread_id,last_opened_at_ms) VALUES ('a','t',42)",
    );
    await db.customStatement('PRAGMA user_version=31');
    await db.close();
    db = DejavuDatabase(NativeDatabase(file));
    expect((await db.select(db.readStateTable).getSingle()).lastOpenedAtMs, 42);
    final ai = AiRuntimeStore(db, 'a');
    await ai.initialize();
    expect(
      await db
          .customSelect(
            "SELECT 1 FROM sqlite_master WHERE name='model_price_catalog'",
          )
          .get(),
      isEmpty,
    );
    await Future.wait([
      ai.saveDrafts({'task': 'first', 'dismissed': 'temporary'}),
      ai.saveDrafts({'task': 'second'}),
      ai.saveDrafts({'task': 'last'}),
    ]);
    await AiRuntimeStore(db, 'b').saveDrafts({'task': 'other site'});
    for (final site in ['a', 'b']) {
      final media = MediaCacheStore(db, site);
      await media.patchImages([_image(site, 'a', 2), _image(site, 'b', 1)], {});
      await media.patchVideos([
        for (final i in [2, 1])
          VideoMetadataRow(
            siteId: site,
            cacheKey: '$i',
            cacheOrder: i,
            metadataJson: '{}',
          ),
      ], {});
    }
    await db.close();
    db = DejavuDatabase(NativeDatabase(file));
    final restored = AiRuntimeStore(db, 'a');
    await restored.initialize();
    expect(restored.drafts, {'task': 'last'});
    await restored.saveDrafts({});
    final other = AiRuntimeStore(db, 'b');
    await other.initialize();
    expect(other.drafts, {'task': 'other site'});
    final media = MediaCacheStore(db, 'a');
    expect((await media.images()).map((r) => r.imageKey), ['b', 'a']);
    expect((await media.videos()).map((r) => r.cacheKey), ['1', '2']);
    await media.patchImages([], {'b'});
    await media.patchVideos([], {'1'});
    expect((await media.images()).single.imageKey, 'a');
    expect((await media.videos()).single.cacheKey, '2');
    await media.clearImages();
    expect(await media.images(), isEmpty);
    expect(await MediaCacheStore(db, 'b').images(), hasLength(2));
    expect(await MediaCacheStore(db, 'b').videos(), hasLength(2));
    await expectLater(
      media.patchImages([_image('b', 'z', 3)], {}),
      throwsArgumentError,
    );
    await expectLater(
      media.patchVideos(await MediaCacheStore(db, 'b').videos(), {}),
      throwsArgumentError,
    );
  });

  test(
    'a failed update rolls back deletions and leaves recoverable values intact',
    () async {
      final db = DejavuDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = AiRuntimeStore(db, 'a');
      await store.saveDrafts({'old': 'old'});
      await db.customStatement(
        "CREATE TRIGGER fail_ai_task_draft BEFORE INSERT ON ai_task_draft BEGIN SELECT RAISE(ABORT, 'test'); END",
      );
      await expectLater(
        store.saveDrafts({'new': 'new'}),
        throwsA(isA<Exception>()),
      );
      final replay = AiRuntimeStore(db, 'a');
      await replay.initialize();
      expect(replay.drafts, {'old': 'old'});
      await db.customStatement('DROP TRIGGER fail_ai_task_draft');
      await store.saveDrafts({'new': 'new'});
      expect((await db.select(db.aiTaskDraftTable).getSingle()).taskId, 'new');
    },
  );
}
