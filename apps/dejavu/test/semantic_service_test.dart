import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dejavu/core/power_state.dart';
import 'package:dejavu/core/process_exit.dart';
import 'package:dejavu/core/semantic/diagnostics.dart';
import 'package:dejavu/core/semantic/engine.dart';
import 'package:dejavu/core/semantic/explain.dart';
import 'package:dejavu/core/semantic/model.dart';
import 'package:dejavu/core/semantic/seed.dart';
import 'package:dejavu/core/semantic_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_semantic_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DejavuDatabase db;
  late FakeSemanticEngine engine;
  late FakeModelStore models;
  late SharedPreferences prefs;
  SemanticService? owned;
  var charging = true;

  Future<void> post(
    String id,
    String text, {
    String hash = 'h',
    String? thread,
    int? floor,
  }) => db
      .into(db.postCacheTable)
      .insertOnConflictUpdate(
        PostCacheTableCompanion.insert(
          siteId: 's',
          postId: id,
          threadId: thread ?? 't$id',
          floor: Value(floor),
          sortKey: 1,
          authorName: 'a',
          authorId: '1',
          postedAtMs: 1,
          rawHtml: '',
          contentJson: ContentCodec.encode(
            Content([
              TextBlock([TextRun(text)]),
            ]),
          ),
          plainText: Value(text),
          parserVersion: 1,
          contentHash: hash,
          fetchedAtMs: 1,
        ),
      );

  Future<SemanticService> start({
    Map<String, Object> saved = const {},
    bool installed = false,
    Duration passInterval = Duration.zero,
    ProcessExit exit = ProcessExit.crash,
  }) async {
    SharedPreferences.setMockInitialValues(saved);
    prefs = await SharedPreferences.getInstance();
    models = FakeModelStore(installed: installed);
    final created = owned = SemanticService(
      prefs,
      corpus: SemanticCorpus(db, 's'),
      models: models,
      engine: engine,
      charging: () async => charging,
      previousExit: (_) async => exit,
      startDelay: const Duration(milliseconds: 1),
      settleDelay: const Duration(milliseconds: 5),
      powerCheckInterval: const Duration(milliseconds: 10),
      passInterval: passInterval,
    );
    await created.initialized;
    return created;
  }

  Future<void> until(bool Function() test, [String? reason]) async {
    final clock = Stopwatch()..start();
    while (!test()) {
      if (clock.elapsed > const Duration(seconds: 5)) {
        fail(reason ?? 'timed out');
      }
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
  }

  Future<void> settled() =>
      until(() => owned!.phase == SemanticPhase.ready && owned!.total > 0);

  setUp(() {
    db = DejavuDatabase(NativeDatabase.memory());
    engine = FakeSemanticEngine();
    charging = true;
  });
  tearDown(() async {
    owned?.dispose();
    owned = null;
    await db.close();
  });

  test('nothing runs until the reader turns it on', () async {
    await post('1', '夏天晚上总是睡不着怎么办');
    final s = await start(installed: true);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(s.phase, SemanticPhase.off);
    expect(engine.documents, isEmpty);
    expect(await s.search('失眠'), isEmpty);
    expect(engine.searches, isEmpty);
  });

  test('the guide is offered once, and not after a decision', () async {
    final fresh = await start();
    expect(fresh.shouldShowGuidePrompt, isTrue);
    await fresh.markGuidePromptSeen();
    expect(fresh.shouldShowGuidePrompt, isFalse);
    expect(prefs.getBool('semantic.guidePromptSeen'), isTrue);
    fresh.dispose();

    for (final (saved, installed) in [
      (<String, Object>{'semantic.guidePromptSeen': true}, false),
      (<String, Object>{'semantic.enabled': false}, false),
      (<String, Object>{'semantic.enabled': true}, false),
      (<String, Object>{}, true),
    ]) {
      final s = await start(saved: saved, installed: installed);
      expect(s.shouldShowGuidePrompt, isFalse, reason: '$saved $installed');
      s.dispose();
    }

    // Also when the download was started elsewhere and then given up.
    final elsewhere = await start();
    models.gate = Completer();
    final enabling = elsewhere.enable();
    await until(() => elsewhere.downloading);
    elsewhere.cancelDownload();
    await enabling;
    expect(elsewhere.shouldShowGuidePrompt, isFalse);
  });

  test('cached floors are counted, or left out when that fails', () async {
    await post('1', '夏天晚上总是睡不着怎么办');
    final s = await start();
    expect(await s.cachedFloors(), 1);
    await db.customStatement('DROP TABLE post_cache');
    expect(await s.cachedFloors(), isNull);
  });

  test('enabling downloads, indexes and finds content', () async {
    await post('1', '夏天晚上总是睡不着怎么办');
    await post('2', '显示器支架应该怎么挑选');
    final s = await start();
    models.gate = Completer();
    final enabling = s.enable();
    await until(() => s.downloading);
    expect(s.phase, SemanticPhase.downloading);
    expect(s.downloadProgress, .42);
    models.gate!.complete();
    await enabling;
    expect(s.phase, SemanticPhase.indexing, reason: '还没清点完，不能报已就绪');
    await settled();
    expect(s.counts[SemanticKind.post], 2);
    expect(prefs.getBool('semantic.enabled'), isTrue);
    final found = await s.search('晚上睡不着', limit: 1);
    expect(found.single.hit.postId, '1');
  });

  test('a cancelled or failed download leaves it off', () async {
    final s = await start();
    models.gate = Completer();
    final enabling = s.enable();
    await until(() => s.downloading);
    s.cancelDownload();
    await enabling;
    expect((s.phase, s.error), (SemanticPhase.off, null));
    models
      ..gate = null
      ..failure = const FileSystemException('full');
    await s.enable();
    expect(s.phase, SemanticPhase.off);
    expect(s.error, contains('下载或校验失败'));
  });

  test('new, edited and evicted posts reach the index', () async {
    await post('1', '第一条足够长的正文内容');
    final s = await start(saved: {'semantic.enabled': true}, installed: true);
    await settled();
    await post('2', '第二条足够长的正文内容');
    await post('1', '第一条改过以后的正文内容', hash: 'h2');
    await until(
      () =>
          engine.documents.length == 2 &&
          engine.documents.values.any((d) => d.passages.single.contains('改过')),
    );
    await db.delete(db.postCacheTable).go();
    await until(() => engine.documents.isEmpty, '淘汰的帖子应离开索引');
    expect(s.error, isNull);
  });

  test('pausing stops between batches and resuming finishes', () async {
    for (var i = 0; i < 40; i++) {
      await post('$i', '第 $i 条足够长的正文内容');
    }
    final s = await start(saved: {'semantic.enabled': true}, installed: true);
    var batches = 0;
    final reached = Completer<void>();
    engine.beforeAdd = () async {
      if (++batches == 2) reached.complete();
      // The first batch outlasts the interval between progress reports.
      await Future<void>.delayed(
        Duration(milliseconds: batches == 1 ? 260 : 3),
      );
    };
    await reached.future;
    expect(s.counts[SemanticKind.post], 8, reason: '整理途中计数也要跟上');
    await s.setPaused(true);
    await until(() => engine.documents.length == 16);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(engine.documents, hasLength(16));
    expect(s.phase, SemanticPhase.paused);
    expect(s.progress, inInclusiveRange(.1, .9));
    expect(prefs.getBool('semantic.paused'), isTrue);
    expect(await s.search('正文'), isNotEmpty, reason: '暂停时仍可搜索已整理的部分');
    await s.setPaused(false);
    await until(() => engine.documents.length == 40);
    await settled();
  });

  test('resuming in the middle of a batch does not wait its turn', () async {
    await post('1', '第一条足够长的正文内容');
    final s = await start(
      saved: {'semantic.enabled': true},
      installed: true,
      passInterval: const Duration(minutes: 1),
    );
    await settled();
    final reached = Completer<void>(), batch = Completer<void>();
    engine.beforeAdd = () async {
      if (reached.isCompleted) return;
      reached.complete();
      await batch.future;
    };
    for (var i = 2; i < 12; i++) {
      await post('$i', '第 $i 条足够长的正文内容');
    }
    await s.search('正文');
    await reached.future;
    await s.setPaused(true);
    await s.setPaused(false);
    batch.complete();
    await until(() => engine.documents.length == 11);
    await settled();
  });

  test('a search that finds the index damaged has it built again', () async {
    await post('1', '第一条足够长的正文内容');
    final s = await start(
      saved: {'semantic.enabled': true},
      installed: true,
      passInterval: const Duration(minutes: 1),
    );
    await settled();
    engine.documents.clear();
    engine.failure = const SemanticIndexReset('malformed');
    await expectLater(s.search('正文'), throwsA(isA<SemanticIndexReset>()));
    expect(s.phase, isNot(SemanticPhase.ready), reason: '索引已清空，不能说已就绪');
    engine.failure = null;
    await settled();
    expect(await s.search('正文'), isNotEmpty);
  });

  test('waits for a charger when asked to', () async {
    await post('1', '第一条足够长的正文内容');
    charging = false;
    final s = await start(
      saved: {'semantic.enabled': true, 'semantic.onlyCharging': true},
      installed: true,
    );
    await s.setPaused(true);
    await s.setPaused(false);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(engine.documents, isEmpty);
    charging = true;
    await settled();
    expect(engine.documents, hasLength(1));
  });

  test('turning off keeps data, removing deletes it', () async {
    await post('1', '第一条足够长的正文内容');
    final s = await start(saved: {'semantic.enabled': true}, installed: true);
    await settled();
    await s.disable();
    expect((s.phase, s.installed), (SemanticPhase.off, true));
    expect(engine.closed, 1);
    expect(engine.documents, isNotEmpty);
    await post('2', '关闭以后的新内容不再整理');
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(engine.documents, hasLength(1));
    await s.enable();
    await until(() => engine.documents.length == 2);
    await s.remove();
    expect((s.installed, s.indexBytes), (false, 0));
    expect(s.counts, isEmpty);
  });

  test('rebuilding starts over', () async {
    await post('1', '第一条足够长的正文内容');
    final s = await start(saved: {'semantic.enabled': true}, installed: true);
    await settled();
    await s.rebuild();
    expect(engine.cleared, 1);
    expect(s.phase, SemanticPhase.indexing);
    await until(() => engine.documents.length == 1);
    await settled();
  });

  test('a pause survives a restart and is never called finished', () async {
    await post('1', '第一条足够长的正文内容');
    final s = await start(
      saved: {'semantic.enabled': true, 'semantic.paused': true},
      installed: true,
    );
    expect(s.phase, SemanticPhase.paused);
    await s.setPaused(false);
    await settled();
    await s.setPaused(true);
    await s.rebuild();
    expect((s.phase, s.total), (SemanticPhase.paused, 0));
    expect(engine.documents, isEmpty);
  });

  test('waits for power only while there is work', () async {
    await post('1', '第一条足够长的正文内容');
    final s = await start(
      saved: {'semantic.enabled': true, 'semantic.onlyCharging': true},
      installed: true,
    );
    await settled();
    charging = false;
    await post('2', '第二条足够长的正文内容');
    await until(() => s.phase == SemanticPhase.waiting);
    expect((s.total, s.remaining), (2, 1));
    final listed = engine.listings;
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(engine.listings, listed, reason: '等电源时不再反复清点');
    charging = true;
    await until(() => engine.documents.length == 2);
  });

  test('turning on during removal installs again', () async {
    for (var i = 0; i < 20; i++) {
      await post('$i', '第 $i 条足够长的正文内容');
    }
    final s = await start(saved: {'semantic.enabled': true}, installed: true);
    final reached = Completer<void>(), hold = Completer<void>();
    engine.beforeAdd = () async {
      if (!reached.isCompleted) reached.complete();
      await hold.future;
    };
    await reached.future;
    final removing = s.remove();
    await Future<void>.delayed(Duration.zero);
    expect(s.installed, isFalse, reason: '再次启用须重新确认下载');
    final enabling = s.enable();
    hold.complete();
    await Future.wait([removing, enabling]);
    expect((s.enabled, models.installed), (true, true));
    await until(() => engine.documents.length == 20);
    await settled();
  });

  test('a small board is found below many better matches', () async {
    await db.batch((batch) {
      for (final (thread, board) in [('big', '9'), ('small', '2')]) {
        batch.insert(
          db.threadMetaTable,
          ThreadMetaTableCompanion.insert(
            siteId: 's',
            threadId: thread,
            boardId: board,
            title: '',
            authorName: 'a',
            authorId: '1',
            createdDateMs: 1,
            lastPostAtMs: 1,
            lastPosterName: 'a',
            fetchedAtMs: 1,
          ),
        );
      }
      for (var i = 0; i <= semanticMatchWindow; i++) {
        final text = i == 0 ? '显示器支架应该怎么挑选' : '晚上睡不着应该怎么办呢';
        batch.insert(
          db.postCacheTable,
          PostCacheTableCompanion.insert(
            siteId: 's',
            postId: '$i',
            threadId: i == 0 ? 'small' : 'big',
            sortKey: i,
            authorName: 'a',
            authorId: '1',
            postedAtMs: 1,
            rawHtml: '',
            contentJson: ContentCodec.encode(
              Content([
                TextBlock([TextRun(text)]),
              ]),
            ),
            parserVersion: 1,
            contentHash: 'h',
            fetchedAtMs: 1,
          ),
        );
      }
    });
    final s = await start(saved: {'semantic.enabled': true}, installed: true);
    await settled();
    final cards = await s.search('晚上睡不着怎么办', boardIds: {'2'});
    expect(cards.single.hit.postId, '0');
  });

  test('a failure is reported and the next change retries', () async {
    await post('1', '第一条足够长的正文内容');
    engine.failure = StateError('broken');
    final s = await start(saved: {'semantic.enabled': true}, installed: true);
    await until(() => s.error != null);
    expect(s.phase, SemanticPhase.failed);
    engine.failure = null;
    s.retry();
    await settled();
    expect(s.error, isNull);
    engine.failure = StateError('broken');
    await post('3', '第三条足够长的正文内容');
    await until(() => s.phase == SemanticPhase.failed);
    engine.failure = null;
    await post('2', '第二条足够长的正文内容');
    await until(() => engine.documents.length == 3);
    await until(() => s.error == null);
  });

  test(
    'reading does not repeat the pass, a search brings it forward',
    () async {
      await post('1', '第一条足够长的正文内容');
      final s = await start(
        saved: {'semantic.enabled': true},
        installed: true,
        passInterval: const Duration(minutes: 1),
      );
      expect(s.phase, SemanticPhase.indexing, reason: '清点之前不能说已就绪');
      await settled();
      final listed = engine.listings;
      for (var i = 2; i < 6; i++) {
        await post('$i', '第 $i 条足够长的正文内容');
        await Future<void>.delayed(const Duration(milliseconds: 15));
      }
      expect(engine.listings, listed);
      await s.search('正文');
      await until(() => engine.documents.length == 5);
    },
  );

  test('a hidden app stops indexing and a shown one goes on', () async {
    for (var i = 0; i < 40; i++) {
      await post('$i', '第 $i 条足够长的正文内容');
    }
    final s = await start(saved: {'semantic.enabled': true}, installed: true);
    final reached = Completer<void>();
    engine.beforeAdd = () async {
      if (!reached.isCompleted) reached.complete();
      await Future<void>.delayed(const Duration(milliseconds: 3));
    };
    await reached.future;
    s.foreground = false;
    await Future<void>.delayed(const Duration(milliseconds: 60));
    final held = engine.documents.length;
    expect(held, lessThan(40));
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(engine.documents, hasLength(held));
    s.foreground = true;
    await until(() => engine.documents.length == 40);
    await settled();
  });

  test('a missing model file is reported instead of failing later', () async {
    final s = await start(saved: {'semantic.enabled': true});
    expect(s.enabled, isFalse);
    expect(s.error, contains('重新下载'));
  });

  group('a native crash', () {
    const marker = 'semantic.probe.$semanticModelId';
    const on = {'semantic.enabled': true};
    Map<String, Object> stored() => {
      for (final key in prefs.getKeys()) key: prefs.get(key)!,
    };

    /// The process dies in the check; only preferences survive.
    Future<Map<String, Object>> crash({
      Map<String, Object> saved = on,
      ProcessExit exit = ProcessExit.crash,
    }) async {
      engine.verifying = () => Completer<void>().future;
      final s = await start(saved: saved, installed: true, exit: exit);
      if (saved['semantic.paused'] == true) {
        unawaited(s.search('睡不着'));
      }
      await until(() => engine.verified == 1);
      final left = stored();
      expect(left[marker], startsWith('run|'));
      s.dispose();
      engine = FakeSemanticEngine();
      return left;
    }

    test('while indexing turns the feature off on the next launch', () async {
      await post('1', '夏天晚上总是睡不着怎么办');
      final left = await crash();
      final s = await start(saved: left, installed: true);
      expect(s.phase, SemanticPhase.off);
      expect(s.installed, isTrue);
      expect(s.error, contains('已自动关闭'));
      expect(prefs.getBool('semantic.enabled'), isFalse);
      expect(prefs.getString(marker), isNull);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(await s.search('失眠'), isEmpty);
      expect(engine.verified, 0);

      // Turning it back on is an explicit retry.
      await s.enable();
      expect(s.error, isNull);
      await settled();
      expect(engine.verified, 1);
      expect(prefs.getString(marker), startsWith('ok|'));
    });

    test('is told apart from swiping the app away', () async {
      await post('1', '夏天晚上总是睡不着怎么办');
      final left = await crash();
      final s = await start(
        saved: left,
        installed: true,
        exit: ProcessExit.harmless,
      );
      expect(s.error, isNull);
      await settled();
      expect(engine.verified, 1);
      expect(prefs.getString(marker), startsWith('ok|'));
    });

    test('without a record is assumed the second time', () async {
      await post('1', '夏天晚上总是睡不着怎么办');
      var left = await crash();
      left = await crash(saved: left, exit: ProcessExit.unknown);
      final s = await start(
        saved: left,
        installed: true,
        exit: ProcessExit.unknown,
      );
      expect(s.phase, SemanticPhase.off);
      expect(s.error, contains('已自动关闭'));
    });

    test('while searching counts as well', () async {
      await post('1', '夏天晚上总是睡不着怎么办');
      final left = await crash(saved: {...on, 'semantic.paused': true});
      final s = await start(saved: left, installed: true);
      expect(s.phase, SemanticPhase.off);
      expect(s.error, contains('已自动关闭'));
    });

    test('says nothing when the reader had switched it off since', () async {
      await post('1', '夏天晚上总是睡不着怎么办');
      final left = await crash();
      final s = await start(
        saved: {...left, 'semantic.enabled': false},
        installed: true,
      );
      expect(s.error, isNull);
      expect(prefs.getString(marker), isNull);
    });

    test('is no longer expected after one success', () async {
      await post('1', '夏天晚上总是睡不着怎么办');
      final s = await start(saved: on, installed: true);
      await settled();
      await s.search('失眠');
      expect(engine.verified, 1);
      final left = stored();
      s.dispose();
      engine = FakeSemanticEngine();
      final next = await start(saved: left, installed: true);
      await settled();
      expect(next.error, isNull);
      expect(engine.verified, 0);
    });

    test('is not assumed after an ordinary error', () async {
      await post('1', '夏天晚上总是睡不着怎么办');
      engine.verifying = () async => throw StateError('damaged model');
      final s = await start(saved: on, installed: true);
      await until(() => s.phase == SemanticPhase.failed);
      expect(engine.documents, isEmpty);
      expect(prefs.getString(marker), isNull);
      expect(prefs.getBool('semantic.enabled'), isTrue);
    });

    test('is checked before threads are compared', () async {
      await post('1', '夏天晚上总是睡不着怎么办。换了枕头也没有用处。', thread: 't');
      final s = await start(
        saved: {...on, 'semantic.paused': true},
        installed: true,
      );
      await s.related(const ThreadSeed(threadId: 't', title: '睡不着'));
      expect(engine.verified, 1);
      expect(prefs.getString(marker), startsWith('ok|'));
    });

    test('is not ruled out by content without any text', () async {
      await post('1', '好');
      await start(saved: on, installed: true);
      await settled();
      expect(engine.documents, hasLength(1));
      expect(engine.verified, 0);
      expect(prefs.getString(marker), isNull);
    });

    test('switching off during the check leaves the engine alone', () async {
      await post('1', '夏天晚上总是睡不着怎么办');
      final gate = Completer<void>();
      engine.verifying = () => gate.future;
      final s = await start(saved: on, installed: true);
      await until(() => engine.verified == 1);
      final search = expectLater(s.search('失眠'), throwsStateError);
      final off = s.disable();
      gate.complete();
      await (off, search).wait;
      expect(engine.documents, isEmpty);
      expect(engine.searches, isEmpty);
      expect(s.error, isNull);
    });
  });

  test('points out the closest sentence of longer cards only', () async {
    await post('1', '先说别的事情。晚上睡不着就少喝咖啡。');
    await post('2', '只有一句话的回帖内容');
    final s = await start(saved: {'semantic.enabled': true}, installed: true);
    await settled();
    final cards = await s.search('晚上睡不着');
    expect(await s.closestSentences('晚上睡不着', cards), {'post_1': '晚上睡不着就少喝咖啡。'});
  });

  group('related', () {
    List<String> threads(SemanticRelated found) => [
      for (final card in found.cards) card.hit.threadId!,
    ];
    const seed = ThreadSeed(threadId: 'a', title: '睡不着');

    test('compares whole threads without the one being read', () async {
      await post('1', '夏天晚上总是睡不着怎么办', thread: 'a', floor: 1);
      await post('2', '停了咖啡晚上就睡着了', thread: 'a', floor: 2);
      await post('3', '显示器支架应该怎么挑选', thread: 'b', floor: 1);
      await post('4', '晚上总是醒着睡不着', thread: 'c', floor: 1);
      await post('5', '晚上睡不着就起来看书', thread: 'c', floor: 2);
      final s = await start(saved: {'semantic.enabled': true}, installed: true);
      await settled();
      final found = await s.related(seed);
      expect(threads(found), ['c', 'b'], reason: '每个主题一条，没有分数线');
      expect(found.wholeThread, isFalse);
      expect(engine.searches, isEmpty, reason: '用已存的向量，不推理');
      expect(engine.seeds.single.$2.lead?.ref, '1');
      expect(s.diagnostics.searches.single.cards, 2);
      expect((await s.related(seed, limit: 1)).cards, hasLength(1));
    });

    test('a thread opened just now is indexed first', () async {
      await post('3', '晚上总是醒着睡不着', thread: 'b', floor: 1);
      final s = await start(
        saved: {'semantic.enabled': true},
        installed: true,
        passInterval: const Duration(hours: 1),
      );
      await settled();
      final listings = engine.listings;
      await post('1', '夏天晚上总是睡不着怎么办', thread: 'a', floor: 1);
      engine.failure = null;
      final found = await s.related(seed);
      expect(threads(found), ['b']);
      expect(
        engine.documents.keys.map((key) => key.ref),
        contains('1'),
        reason: '不等下一次整理',
      );
      expect(engine.listings, greaterThanOrEqualTo(listings));
    });

    test('a thread known from a list is compared by its title', () async {
      await post('3', '晚上总是醒着睡不着', thread: 'b', floor: 1);
      final s = await start(saved: {'semantic.enabled': true}, installed: true);
      await settled();
      final found = await s.related(
        const ThreadSeed(threadId: 'never-opened', title: '睡不着怎么办'),
      );
      expect(threads(found), ['b']);
      expect(found.text, '睡不着怎么办');
      expect(engine.seeds.single.$1, '睡不着怎么办');
    });

    test('a floor searches by its words, a short one by its thread', () async {
      await post('1', '夏天晚上总是睡不着怎么办', thread: 'a', floor: 1);
      await post('2', '显示器支架夹不住桌子', thread: 'a', floor: 2);
      await post('3', '同意', thread: 'a', floor: 3);
      await post('4', '显示器支架应该怎么挑选', thread: 'b', floor: 1);
      final s = await start(saved: {'semantic.enabled': true}, installed: true);
      await settled();
      FloorSeed floor(String id) =>
          FloorSeed(threadId: 'a', title: '睡不着', postId: id);
      final long = await s.related(floor('2'));
      expect(threads(long), ['b']);
      expect(long.wholeThread, false);
      expect(engine.searches, ['显示器支架夹不住桌子']);
      final short = await s.related(floor('3'));
      expect(threads(short), ['b']);
      expect(short.wholeThread, true);
      expect(engine.searches, hasLength(1));
      final words = await s.related(
        const TextSeed(threadId: 'a', title: '', text: ' 支架 '),
      );
      expect(threads(words), ['b']);
      expect(words.text, '支架');
    });

    test('notes and favorites take part, except those of the seed', () async {
      await post('1', '夏天晚上总是睡不着怎么办', thread: 'a', floor: 1);
      for (final (id, title) in [('a', '睡不着'), ('z', '换季晚上睡不着')]) {
        await db
            .into(db.forumFavoriteThreadTable)
            .insert(
              ForumFavoriteThreadTableCompanion.insert(
                siteId: 's',
                threadId: id,
                title: title,
                boardId: '2',
                boardName: 'b',
                syncedAtMs: 1,
              ),
            );
      }
      final s = await start(saved: {'semantic.enabled': true}, installed: true);
      await settled();
      expect(threads(await s.related(seed)), ['z']);
      expect(
        (await s.related(seed, category: LocalSearchCategory.post)).cards,
        isEmpty,
      );
    });

    test('a cached favorite is listed once, as its thread', () async {
      await post('1', '夏天晚上总是睡不着怎么办', thread: 'a', floor: 1);
      await post('2', '换季', thread: 'b', floor: 1);
      await post('3', '夏天晚上总是睡不着就看书', thread: 'b', floor: 2);
      await db
          .into(db.forumFavoriteThreadTable)
          .insert(
            ForumFavoriteThreadTableCompanion.insert(
              siteId: 's',
              threadId: 'b',
              title: '晚上睡不着',
              boardId: '2',
              boardName: 'b',
              syncedAtMs: 1,
            ),
          );
      final s = await start(saved: {'semantic.enabled': true}, installed: true);
      await settled();
      expect(threads(await s.related(seed)), ['b']);
      expect(
        threads(await s.related(seed, category: LocalSearchCategory.favorite)),
        ['b'],
      );
    });

    test('one selected character stands for its sentence', () {
      const text = '1，写留言能不能固定？看完可以直接写。看完就好';
      expect(selectedWords('留', text, 3), '1，写留言能不能固定？');
      expect(selectedWords('看', text, 11), '看完可以直接写。');
      expect(selectedWords('看', text, 19), '看完就好');
      expect(selectedWords('留言', text, 3), '留言');
      expect(selectedWords('留', '', 0), '留');
    });

    test('nothing happens while the feature is off', () async {
      await post('1', '夏天晚上总是睡不着怎么办', thread: 'a', floor: 1);
      final s = await start(installed: true);
      expect((await s.related(seed)).cards, isEmpty);
      expect(engine.documents, isEmpty);
      expect(engine.seeds, isEmpty);
    });

    test('a failure is recorded and reported', () async {
      await post('1', '夏天晚上总是睡不着怎么办', thread: 'a', floor: 1);
      final s = await start(saved: {'semantic.enabled': true}, installed: true);
      await settled();
      engine.failure = StateError('disk');
      await expectLater(s.related(seed), throwsStateError);
      expect(s.diagnostics.searches.single.error, contains('disk'));
    });
  });

  test('reads the charger state from Linux power supplies', () async {
    final root = await Directory.systemTemp.createTemp('dejavu-power-');
    addTearDown(() => root.delete(recursive: true));
    Future<void> supply(String name, Map<String, String> files) async {
      final dir = await Directory('${root.path}/$name').create();
      for (final MapEntry(:key, :value) in files.entries) {
        await File('${dir.path}/$key').writeAsString('$value\n');
      }
    }

    expect(await linuxCharging(Directory('${root.path}/none')), isTrue);
    await supply('hid', {'type': 'Battery', 'scope': 'Device'});
    expect(await linuxCharging(root), isTrue, reason: '台式机只有鼠标电池');
    await supply('BAT0', {'type': 'Battery'});
    await supply('AC', {'type': 'Mains', 'online': '0'});
    expect(await linuxCharging(root), isFalse);
    await supply('AC', {'online': '1'});
    expect(await linuxCharging(root), isTrue);
  });

  group('diagnostics', () {
    test('explain a pass and a search without keeping the words', () async {
      await post('1', '电动车冬天续航打折严重');
      await post('2', '好');
      final service = await start();
      await service.enable();
      await settled();
      await until(() => service.diagnostics.passes.isNotEmpty);
      final pass = service.diagnostics.passes.last;
      expect(pass.outcome, SemanticPassOutcome.complete);
      expect(pass.listed, 2);
      expect(pass.stale[SemanticKind.post], (added: 2, changed: 0));
      expect(pass.done, 2);
      expect(pass.cost.passages, greaterThan(0));

      expect(await service.search('冬天续航'), hasLength(1));
      final search = service.diagnostics.searches.single;
      expect(search.queryLength, 4);
      expect((search.matches, search.cards, search.rounds), (1, 1, 1));
      expect(search.cost.embedMs, 2);
      expect(jsonEncode(service.diagnostics.toJson()), isNot(contains('续航')));

      await service.measureSearch('冬天续航');
      expect(service.diagnostics.searches, hasLength(1), reason: '基准不留记录');
      service.diagnostics.clear();
      expect(service.diagnostics.passes, isEmpty);
    });

    test('tell new content from changed content', () async {
      await post('1', '电动车冬天续航打折严重');
      final service = await start();
      await service.enable();
      await settled();
      await until(() => service.diagnostics.passes.isNotEmpty);
      await db.transaction(() async {
        await post('1', '电动车冬天续航打折严重，补充一句', hash: 'edited');
        await post('2', '周末去郊外露营看星星');
      });
      await until(() => engine.documents.length == 2);
      await until(() => service.diagnostics.passes.length > 1);
      final pass = service.diagnostics.passes.first;
      expect(pass.stale, {SemanticKind.post: (added: 1, changed: 1)});
      expect(pass.staleTotal, 2);
      expect(pass.toJson()['stale'], {
        'post': {'added': 1, 'changed': 1},
      });
    });

    test('record failures', () async {
      await post('1', '电动车冬天续航打折严重');
      final service = await start();
      await service.enable();
      await settled();
      engine.failure = StateError('模型坏了');
      await expectLater(service.search('续航'), throwsStateError);
      expect(service.diagnostics.searches.first.error, contains('模型坏了'));
      await post('2', '另一条足够长的正文内容');
      await until(() => service.diagnostics.passes.first.failed);
      expect(service.diagnostics.passes.first.error, contains('模型坏了'));
    });

    test('releasing the model lets a running pass go on later', () async {
      for (var i = 0; i < 24; i++) {
        await post('$i', '第 $i 条足够长的正文内容');
      }
      final gate = Completer<void>();
      engine.beforeAdd = () => gate.future;
      final service = await start();
      unawaited(service.enable());
      await until(() => service.phase == SemanticPhase.indexing);
      await until(() => service.remaining == 24);
      final released = service.releaseWorker();
      expect(engine.closed, 0, reason: '等手上这批做完');
      gate.complete();
      await released;
      expect(engine.closed, 1);
      expect(service.error, isNull);
      await settled();
      expect(engine.documents, hasLength(24));
      expect(service.diagnostics.passes.any((p) => p.failed), isFalse);
    });

    test('a pass started by hand clears an earlier failure', () async {
      await post('1', '第一条足够长的正文内容');
      engine.failure = StateError('broken');
      final service = await start();
      await service.enable();
      await until(() => service.phase == SemanticPhase.failed);
      engine.failure = null;
      service.reconcileNow();
      await settled();
      expect(service.error, isNull);
    });

    test('a later pass by itself clears an earlier failure', () async {
      await post('1', '第一条足够长的正文内容');
      engine.failure = StateError('broken');
      final service = await start();
      await service.enable();
      await until(() => service.phase == SemanticPhase.failed);
      engine.failure = null;
      await post('2', '第二条足够长的正文内容');
      await settled();
    });

    test('nothing starts the engine again once it is off', () async {
      await post('1', '电动车冬天续航打折严重');
      final service = await start();
      await service.enable();
      await settled();
      await service.disable();
      await expectLater(service.measureSearch('续航'), throwsStateError);
      expect(engine.searches, isEmpty);
    });

    test('a pass cut off by closing the service ends quietly', () async {
      await post('1', '电动车冬天续航打折严重');
      final gate = Completer<void>();
      var adding = false;
      engine.beforeAdd = () {
        adding = true;
        return gate.future;
      };
      final service = await start();
      unawaited(service.enable());
      await until(() => adding);
      owned = null;
      service.dispose();
      gate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });

    test('a floor below the visible list is not called shown', () async {
      for (var i = 0; i < 6; i++) {
        await post('$i', '冬天续航${'无关文字' * (i + 1)}结尾');
      }
      final service = await start();
      await service.enable();
      await settled();
      final result = await service.explain('冬天续航', postId: '5', limit: 3);
      expect(result.verdicts, hasLength(3));
      expect(result.wanted!.presence, SemanticPresence.beyond);
      expect((result.wanted!.rank, result.wanted!.verdict), (6, null));
      await service.setPaused(true);
      await (db.delete(
        db.postCacheTable,
      )..where((row) => row.postId.equals('5'))).go();
      final hidden = await service.explain('冬天续航', postId: '5', limit: 3);
      expect(hidden.wanted!.verdict!.fate, SemanticFate.unavailable);
    });

    test('keep only the latest records', () {
      final log = SemanticDiagnosticsLog();
      addTearDown(log.dispose);
      for (var i = 0; i < 40; i++) {
        log.recordSearch(
          SemanticSearchReport(
            time: DateTime(2026),
            queryLength: i,
            cost: const SemanticCost(),
          ),
        );
      }
      expect(log.searches, hasLength(SemanticDiagnosticsLog.capacity));
      expect(log.searches.first.queryLength, 39);
    });

    test('tell where a floor ranks or why it is missing', () async {
      await post('1', '电动车冬天续航打折严重');
      await post('2', '周末去郊外露营看星星');
      await post('3', '好');
      final service = await start();
      expect(await service.inspectIndex(), isNull);
      await service.enable();
      await settled();
      Future<SemanticPlacement> place(String id) async =>
          (await service.explain('冬天续航', postId: id)).wanted!;
      final last = await place('2');
      expect((last.presence, last.rank), (SemanticPresence.ranked, 2));
      expect(last.verdict!.fate, SemanticFate.shown);
      expect((await place('3')).presence, SemanticPresence.tooShort);
      expect((await place('9')).presence, SemanticPresence.absent);
      await service.setPaused(true);
      await post('4', '暂停以后才读到的一条正文');
      expect((await place('4')).presence, SemanticPresence.pending);
      final result = await service.explain('冬天续航');
      expect(result.scores, hasLength(2));
      expect(result.wanted, isNull);
      expect(service.diagnostics.searches, isEmpty);
    });
  });
}
