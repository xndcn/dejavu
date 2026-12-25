// Quality and speed of「相似主题」with the real model, through the same service
// the reader uses. Runs only when a downloaded model is available.
// See docs/specs/semantic-search.md for the commands and recorded results.
//
//   DEJAVU_SEMANTIC_MODEL    directory with vocab.txt and model.onnx
//   DEJAVU_SEMANTIC_SNAPSHOT private forum snapshot (optional)
//   DEJAVU_SEMANTIC_RELATED  private labels for it: which threads are related
//   DEJAVU_SEMANTIC_INDEX    directory that keeps the private index between
//                            runs (optional)
//   DEJAVU_SEMANTIC_RESULTS  file for the listed titles that no label covers
//                            (optional, keep it outside the repository)
//
// The private part prints aggregate numbers only, never forum text.
// ignore_for_file: avoid_print, invalid_use_of_visible_for_testing_member
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dejavu/core/debug/forum_snapshot/snapshot.dart';
import 'package:dejavu/core/semantic/benchmark.dart';
import 'package:dejavu/core/semantic/engine.dart';
import 'package:dejavu/core/semantic/seed.dart';
import 'package:dejavu/core/semantic_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support/fake_semantic_engine.dart';
import '../test/support/snapshot_library.dart';

final _env = Platform.environment;

/// What the end of a thread shows.
const _shown = 3;

void _report(String stage, Map<String, Object> values) =>
    print('RELATED BENCH ${jsonEncode({'stage': stage, ...values})}');

/// Collects the first three results of each seed.
class _Score {
  final _hit1 = <num>[], _hit3 = <num>[], _precision = <num>[];
  final _limit = <num>[], _unjudged = <num>[];

  void add(List<String> listed, Set<String> related, [Set<String>? judged]) {
    final top = listed.take(_shown).toList();
    _hit1.add(top.isNotEmpty && related.contains(top.first) ? 1 : 0);
    _hit3.add(top.any(related.contains) ? 1 : 0);
    _precision.add(top.where(related.contains).length / _shown);
    _limit.add(math.min(_shown, related.length) / _shown);
    if (judged != null) {
      _unjudged.add(
        top.where((id) => !judged.contains(id) && !related.contains(id)).length,
      );
    }
  }

  static double _mean(List<num> of) =>
      of.isEmpty ? 0 : of.fold(0.0, (a, b) => a + b) / of.length;
  double get hit1 => _mean(_hit1);
  double get hit3 => _mean(_hit3);
  double get precision => _mean(_precision);

  Map<String, Object> get summary => {
    'seeds': _hit1.length,
    'hit@1': hit1.toStringAsFixed(2),
    'hit@3': hit3.toStringAsFixed(2),
    'p@3': precision.toStringAsFixed(2),
    'p@3Limit': _mean(_limit).toStringAsFixed(2),
    if (_unjudged.isNotEmpty)
      'unjudged': _unjudged.fold<num>(0, (a, b) => a + b),
  };
}

/// How often one thread turns up in the lists of different seeds.
int _mostListed(Iterable<List<String>> lists) {
  final counts = <String, int>{};
  for (final id in lists.expand((list) => list.take(_shown))) {
    counts[id] = (counts[id] ?? 0) + 1;
  }
  return counts.values.fold(0, math.max);
}

List<String> _threads(List<SemanticHit> cards) =>
    {for (final card in cards) card.hit.threadId!}.toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final model = _env['DEJAVU_SEMANTIC_MODEL'];
  final skip = model == null ? '未设置 DEJAVU_SEMANTIC_MODEL' : null;
  late Directory root;
  late DejavuDatabase db;
  late SemanticCorpus corpus;
  late SemanticService service;

  setUp(() {
    root = Directory.systemTemp.createTempSync('dejavu-related-bench-');
    db = DejavuDatabase(NativeDatabase.memory());
  });
  tearDown(() async {
    service.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await db.close();
    root.deleteSync(recursive: true);
  });

  Future<void> start(String siteId, String directory) async {
    SharedPreferences.setMockInitialValues({'semantic.enabled': true});
    corpus = SemanticCorpus(db, siteId);
    service = SemanticService(
      await SharedPreferences.getInstance(),
      corpus: corpus,
      models: FakeModelStore(installed: true),
      engine: IsolateSemanticEngine(
        modelDirectory: model!,
        indexPath: '$directory/index.sqlite',
      ),
      charging: () async => true,
      startDelay: Duration.zero,
    );
    final clock = Stopwatch()..start();
    while (service.phase != SemanticPhase.ready || service.total == 0) {
      if (service.phase == SemanticPhase.failed) fail('整理失败');
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    _report('index', {
      'documents': service.total,
      'seconds': clock.elapsedMilliseconds / 1000,
    });
  }

  /// The passage search a reader could do by hand with the same text.
  Future<List<String>> bySearch(String threadId) async => _threads(
    (await service.measureSearch(
      (await corpus.thread(threadId))!.text,
      category: LocalSearchCategory.post,
      excludeThread: threadId,
      limit: _shown * semanticHitsPerThread,
    )).$1,
  );
  Future<List<String>> byThread(String threadId, String title) async =>
      _threads(
        (await service.related(
          ThreadSeed(threadId: threadId, title: title),
          category: LocalSearchCategory.post,
          limit: _shown,
        )).cards,
      );

  test('public synthetic threads', skip: skip, () async {
    final suite =
        jsonDecode(File('benchmark/related_threads.json').readAsStringSync())
            as Map<String, Object?>;
    final rows = (suite['threads']! as List).cast<Map<String, Object?>>();
    for (final row in rows) {
      await _store(db, row);
    }
    await start('public', root.path);
    final topics = {
      for (final row in rows) row['id']! as String: row['topic'] as String?,
    };
    Set<String> about(String topic, String except) => {
      for (final MapEntry(:key, :value) in topics.entries)
        if (value == topic && key != except) key,
    };
    final search = _Score(), related = _Score();
    final searched = <List<String>>[], listed = <List<String>>[];
    for (final row in rows) {
      final id = row['id']! as String;
      final one = await bySearch(id);
      final other = await byThread(id, row['title']! as String);
      searched.add(one);
      listed.add(other);
      if (topics[id] case final topic?) {
        search.add(one, about(topic, id));
        related.add(other, about(topic, id));
      }
    }
    _report('public/search', {
      ...search.summary,
      'mostListed': _mostListed(searched),
    });
    _report('public/related', {
      ...related.summary,
      'mostListed': _mostListed(listed),
    });

    Future<List<String>> list(SemanticSeed seed) async => _threads(
      (await service.related(
        seed,
        category: LocalSearchCategory.post,
        limit: _shown * semanticHitsPerThread,
      )).cards,
    );
    Future<List<String>> find(String thread, String text) =>
        list(TextSeed(threadId: thread, title: '', text: text));

    // Floors that left the subject of their thread.
    final titled = _Score(), plain = _Score(), shipped = _Score();
    for (final row in (suite['floors']! as List).cast<Map<String, Object?>>()) {
      final thread = row['thread']! as String;
      final floor = row['floor']! as int;
      final wanted = about(row['topic']! as String, thread);
      final title = rows.firstWhere((r) => r['id'] == thread)['title']!;
      final posts = rows.firstWhere((r) => r['id'] == thread)['posts']! as List;
      final body = posts[floor - 1] as String;
      titled.add(await find(thread, '$title\n$body'), wanted);
      plain.add(await find(thread, body), wanted);
      shipped.add(
        await list(
          FloorSeed(
            threadId: thread,
            title: '$title',
            postId: '$thread-$floor',
          ),
        ),
        wanted,
      );
    }
    // Ordinary replies stay on the subject. The shorter they are, the more
    // they need the title to say what it is.
    for (final (name, fits) in [
      ('short', (int runes) => runes < 25),
      ('long', (int runes) => runes >= 25),
    ]) {
      final titled = _Score(), plain = _Score();
      for (final row in rows) {
        final id = row['id']! as String;
        final topic = topics[id];
        if (topic == null) continue;
        final posts = (row['posts']! as List).cast<String>();
        for (final (i, body) in posts.indexed) {
          final strayed = (suite['floors']! as List)
              .cast<Map<String, Object?>>()
              .any((f) => f['thread'] == id && f['floor'] == i + 1);
          if (i == 0 || strayed || !fits(body.runes.length)) continue;
          if (body.runes.length < semanticMinimumRunes) continue;
          titled.add(
            await find(id, '${row['title']}\n$body'),
            about(topic, id),
          );
          plain.add(await find(id, body), about(topic, id));
        }
      }
      _report('public/reply/$name/withTitle', titled.summary);
      _report('public/reply/$name/wordsOnly', plain.summary);
    }
    _report('public/floor/withTitle', titled.summary);
    _report('public/floor/wordsOnly', plain.summary);
    _report('public/floor/shipped', shipped.summary);
    // Floors just below the recorded 0.93, 1.00 and 1.00.
    expect(related.hit1, greaterThan(.85));
    expect(related.hit3, greaterThan(.95));
    expect(shipped.hit3, greaterThan(.9));
  });

  final snapshot = _env['DEJAVU_SEMANTIC_SNAPSHOT'];
  final labels = _env['DEJAVU_SEMANTIC_RELATED'];
  test(
    'private labelled snapshot',
    skip: skip ?? (labels == null || snapshot == null ? '未提供私有标注与快照' : null),
    timeout: const Timeout(Duration(minutes: 5)),
    () async {
      final forum = await ForumSnapshot.read(File(snapshot!));
      await cacheSnapshot(db, forum);
      await start('4d4y', _env['DEJAVU_SEMANTIC_INDEX'] ?? root.path);
      final titles = {
        for (final topic in forum.at(forum.lastInstant).values)
          topic.summary.id: topic.summary.title,
      };
      final search = _Score(), related = _Score();
      final unjudged = <Map<String, Object>>[];
      final seeds =
          ((jsonDecode(File(labels!).readAsStringSync())
                      as Map<String, Object?>)['seeds']!
                  as List)
              .cast<Map<String, Object?>>();
      for (final row in seeds) {
        final id = row['thread']! as String;
        final wanted = (row['related']! as List).cast<String>().toSet();
        final judged = (row['judged']! as List).cast<String>().toSet();
        final one = await bySearch(id);
        final other = await byThread(id, titles[id]!);
        final unknown = [
          for (final item in other)
            if (!judged.contains(item) && !wanted.contains(item)) item,
        ];
        if (unknown.isNotEmpty) {
          unjudged.add({
            'thread': id,
            'title': titles[id]!,
            'listed': {for (final item in unknown) item: titles[item]!},
          });
        }
        // Nothing in the library is related, so no list can be right.
        if (wanted.isEmpty) continue;
        search.add(one, wanted, judged);
        related.add(other, wanted, judged);
      }
      if (_env['DEJAVU_SEMANTIC_RESULTS'] case final path?) {
        File(path).writeAsStringSync(jsonEncode(unjudged));
      }
      _report('private/search', search.summary);
      _report('private/related', related.summary);
      // Just below the recorded 0.92.
      expect(related.hit3, greaterThan(.85));

      // Every thread once: how lists overlap, and how long one takes.
      final times = <double>[];
      final lists = <List<String>>[];
      final sample = titles.entries.take(300);
      for (final MapEntry(key: id, value: title) in sample) {
        final clock = Stopwatch()..start();
        lists.add(await byThread(id, title));
        times.add(clock.elapsedMicroseconds / 1000);
      }
      _report('private/related', {
        'threads': titles.length,
        'sampled': lists.length,
        'mostListed': _mostListed(lists),
        'p50': percentile(times, .5).toStringAsFixed(1),
        'p95': percentile(times, .95).toStringAsFixed(1),
      });
      _report('private/search', {
        'mostListed': _mostListed([
          for (final MapEntry(key: id) in sample) await bySearch(id),
        ]),
      });
    },
  );
}

Future<void> _store(DejavuDatabase db, Map<String, Object?> row) async {
  final id = row['id']! as String;
  final posts = (row['posts']! as List).cast<String>();
  await db
      .into(db.threadMetaTable)
      .insert(
        ThreadMetaTableCompanion.insert(
          siteId: 'public',
          threadId: id,
          boardId: '2',
          title: row['title']! as String,
          authorName: 'a',
          authorId: '1',
          createdDateMs: 1,
          lastPostAtMs: 1,
          lastPosterName: 'a',
          fetchedAtMs: 1,
        ),
      );
  for (final (i, text) in posts.indexed) {
    await db
        .into(db.postCacheTable)
        .insert(
          PostCacheTableCompanion.insert(
            siteId: 'public',
            postId: '$id-${i + 1}',
            threadId: id,
            sortKey: i + 1,
            floor: Value(i + 1),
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
            contentHash: 'h',
            fetchedAtMs: 1,
          ),
        );
  }
}
