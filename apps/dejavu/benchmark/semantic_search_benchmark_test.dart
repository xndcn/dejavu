// Quality and speed of on-device semantic search with the real model.
//
// Runs only when a downloaded model is available, so CI skips it. See
// docs/specs/semantic-search.md for the commands and recorded results.
//
//   DEJAVU_SEMANTIC_MODEL   directory with vocab.txt and model.onnx
//   DEJAVU_SEMANTIC_LABELS  private relevance labels (optional)
//   DEJAVU_SEMANTIC_SNAPSHOT  private forum snapshot (optional)
//   DEJAVU_SEMANTIC_RESULTS  file for ranked post ids, to extend the labels
//                            (optional, keep it outside the repository)
//
// The private part prints aggregate numbers only, never forum text.
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dejavu/core/debug/forum_snapshot/snapshot.dart';
import 'package:dejavu/core/semantic/engine.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';

final _env = Platform.environment;

double _mean(Iterable<num> values) =>
    values.isEmpty ? 0 : values.fold(0.0, (a, b) => a + b) / values.length;

String _ms(List<int> micros, double at) {
  final sorted = [...micros]..sort();
  return (sorted[((sorted.length - 1) * at).round()] / 1000).toStringAsFixed(1);
}

void _report(String stage, Map<String, Object> values) =>
    print('SEMANTIC BENCH ${jsonEncode({'stage': stage, ...values})}');

double _dcg(List<int> grades) {
  var sum = 0.0;
  for (final (i, grade) in grades.take(10).indexed) {
    sum += (math.pow(2, grade) - 1) / (math.log(i + 2) / math.ln2);
  }
  return sum;
}

void main() {
  final model = _env['DEJAVU_SEMANTIC_MODEL'];
  final skip = model == null ? '未设置 DEJAVU_SEMANTIC_MODEL' : null;
  late Directory root;
  late IsolateSemanticEngine engine;

  setUp(() {
    root = Directory.systemTemp.createTempSync('dejavu-semantic-bench-');
    engine = IsolateSemanticEngine(
      modelDirectory: model!,
      indexPath: '${root.path}/index.sqlite',
    );
  });
  tearDown(() async {
    await engine.close();
    root.deleteSync(recursive: true);
  });

  test('public paraphrases', skip: skip, () async {
    final suite =
        jsonDecode(
              File(
                '../../evals/suites/semantic/public.json',
              ).readAsStringSync(),
            )
            as Map<String, Object?>;
    final cases = (suite['cases']! as List).cast<Map<String, Object?>>();
    await engine.add([
      for (final row in cases)
        (
          key: (kind: SemanticKind.post, ref: row['id']! as String),
          stamp: 's',
          passages: [row['passage']! as String],
        ),
    ]);
    final ranks = <int>[];
    for (final row in cases) {
      final hits = await engine.search(row['query']! as String, limit: 40);
      ranks.add(hits.indexWhere((hit) => hit.key.ref == row['id']) + 1);
    }
    _report('public', {
      'queries': ranks.length,
      'recall@1': _mean(ranks.map((r) => r == 1 ? 1 : 0)),
      'recall@3': _mean(ranks.map((r) => r <= 3 ? 1 : 0)),
      'mrr': _mean(ranks.map((r) => 1 / r)),
    });
    expect(ranks, everyElement(greaterThan(0)));
    // Floors just below the recorded 0.83 and 0.97.
    expect(_mean(ranks.map((r) => r == 1 ? 1 : 0)), greaterThan(.8));
    expect(_mean(ranks.map((r) => r <= 3 ? 1 : 0)), greaterThan(.95));
  });

  final labels = _env['DEJAVU_SEMANTIC_LABELS'];
  final snapshot = _env['DEJAVU_SEMANTIC_SNAPSHOT'];
  test(
    'private labelled snapshot',
    skip: skip ?? (labels == null || snapshot == null ? '未提供私有标注与快照' : null),
    timeout: const Timeout(Duration(minutes: 5)),
    () async {
      final db = DejavuDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final forum = await ForumSnapshot.read(File(snapshot!));
      await _load(db, forum);
      final corpus = SemanticCorpus(db, '4d4y');

      final listing = Stopwatch()..start();
      final stale = <SemanticStamp>[
        await for (final page in corpus.stamps(SemanticKind.post))
          ...await engine.outdated(page),
      ];
      listing.stop();
      final indexing = Stopwatch()..start();
      for (var at = 0; at < stale.length; at += 8) {
        final end = math.min(at + 8, stale.length);
        await engine.add(await corpus.documents(stale.sublist(at, end)));
      }
      indexing.stop();
      final stats = await engine.stats();
      _report('index', {
        'listed': stale.length,
        'listMs': listing.elapsedMilliseconds,
        'indexed': stats.counts[SemanticKind.post] ?? 0,
        'seconds': indexing.elapsedMilliseconds / 1000,
        'mib': (stats.bytes / 1048576).toStringAsFixed(1),
      });

      final rows =
          ((jsonDecode(File(labels!).readAsStringSync())
                      as Map<String, Object?>)['rows']!
                  as List)
              .cast<Map<String, Object?>>();
      final searchTimes = <int>[], sentenceTimes = <int>[];
      final ranked = <Map<String, Object>>[];
      final threads = {
        for (final topic in forum.at(forum.lastInstant).values)
          for (final post in topic.posts) post.id: topic.summary.id,
      };
      final raw = _Quality(), shown = _Quality(), literal = _Quality();
      final exact = UnifiedLocalSearchStore(db, siteId: '4d4y');
      await engine.search('预热', limit: 1);
      for (final row in rows) {
        final query = row['q']! as String;
        final grades = {
          for (final item
              in (row['pool']! as List).cast<Map<String, Object?>>())
            item['pid']! as String: item['grade']! as int,
        };
        final clock = Stopwatch()..start();
        final matches = await engine.search(query, limit: semanticMatchWindow);
        final cards = await semanticCards(corpus, matches, limit: 20);
        searchTimes.add(clock.elapsedMicroseconds);
        clock.reset();
        await engine.closest(query, [
          for (final card in cards.take(8)) semanticSentences(card.passage),
        ]);
        sentenceTimes.add(clock.elapsedMicroseconds);
        final order = [for (final m in matches.take(10)) m.key.ref];
        final visible = [for (final c in cards.take(10)) c.hit.postId!];
        ranked.add({'q': query, 'ranking': order, 'cards': visible});
        if (!grades.values.any((grade) => grade > 0)) continue;
        raw.add(order, grades);
        final folded = _foldable(grades, threads);
        shown.add(visible, grades, ideal: folded);
        final hits = await exact.searchAll(
          query,
          category: LocalSearchCategory.post,
        );
        literal.add([for (final h in hits.hits) h.postId!], grades);
      }
      if (_env['DEJAVU_SEMANTIC_RESULTS'] case final path?) {
        File(path).writeAsStringSync(jsonEncode(ranked));
      }
      _report('quality/literal', literal.summary);
      _report('quality/ranking', raw.summary);
      _report('quality/cards', shown.summary);
      _report('latency', {
        'searchP50': _ms(searchTimes, .5),
        'searchP95': _ms(searchTimes, .95),
        'sentencesP50': _ms(sentenceTimes, .5),
        'sentencesP95': _ms(sentenceTimes, .95),
        'rssMiB': ProcessInfo.currentRss ~/ 1048576,
      });
      expect(raw.ndcg, greaterThan(.75));
      expect(shown.ndcg, greaterThan(.7));
    },
  );
}

/// Judgements that count when a thread fills at most [semanticHitsPerThread]
/// places, best first, so the ideal list obeys the same limit.
List<int> _foldable(Map<String, int> grades, Map<String, String> threads) {
  final best = grades.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final used = <String, int>{};
  return [
    for (final entry in best)
      if (used.update(
            threads[entry.key] ?? entry.key,
            (n) => n + 1,
            ifAbsent: () => 1,
          ) <=
          semanticHitsPerThread)
        entry.value,
  ];
}

class _Quality {
  final _first = <num>[], _top3 = <num>[], _p5 = <num>[], _ndcg = <double>[];
  final _unjudged = <num>[], _p5Limit = <num>[];

  void add(List<String> ranked, Map<String, int> judged, {List<int>? ideal}) {
    final grades = [for (final id in ranked.take(10)) judged[id] ?? 0];
    while (grades.length < 10) {
      grades.add(0);
    }
    final best =
        ideal ?? (judged.values.toList()..sort((a, b) => b.compareTo(a)));
    _first.add(grades.first > 0 ? 1 : 0);
    _top3.add(grades.take(3).contains(2) ? 1 : 0);
    _p5.add(_mean(grades.take(5).map((g) => g > 0 ? 1 : 0)));
    _ndcg.add(_dcg(grades) / _dcg(best));
    _p5Limit.add(math.min(5, best.where((g) => g > 0).length) / 5);
    _unjudged.add(
      _mean(ranked.take(10).map((id) => judged.containsKey(id) ? 0 : 1)),
    );
  }

  double get ndcg => _mean(_ndcg);

  Map<String, Object> get summary => {
    'queries': _ndcg.length,
    'firstRelevant': _mean(_first).toStringAsFixed(2),
    'usefulInTop3': _mean(_top3).toStringAsFixed(2),
    'p@5': _mean(_p5).toStringAsFixed(2),
    'p@5Limit': _mean(_p5Limit).toStringAsFixed(2),
    'ndcg@10': ndcg.toStringAsFixed(3),
    'unjudged@10': _mean(_unjudged).toStringAsFixed(2),
  };
}

Future<void> _load(DejavuDatabase db, ForumSnapshot forum) => db.batch((batch) {
  final latest = <String, Post>{};
  for (final topic in forum.at(forum.lastInstant).values) {
    final summary = topic.summary;
    batch.insert(
      db.threadMetaTable,
      ThreadMetaTableCompanion.insert(
        siteId: '4d4y',
        threadId: summary.id,
        boardId: summary.boardId,
        title: summary.title,
        authorName: summary.authorName,
        authorId: summary.authorId,
        createdDateMs: summary.createdDate.millisecondsSinceEpoch,
        lastPostAtMs: summary.lastPostAt.millisecondsSinceEpoch,
        lastPosterName: summary.lastPosterName,
        fetchedAtMs: 1,
      ),
    );
    for (final post in topic.posts) {
      if (latest.containsKey(post.id)) continue;
      latest[post.id] = post;
      batch.insert(
        db.postCacheTable,
        PostCacheTableCompanion.insert(
          siteId: '4d4y',
          postId: post.id,
          threadId: summary.id,
          sortKey: post.sortKey,
          floor: Value(post.floor),
          authorName: post.authorName,
          authorId: post.authorId,
          postedAtMs: post.postedAt.millisecondsSinceEpoch,
          rawHtml: '',
          contentJson: ContentCodec.encode(post.content),
          plainText: Value(post.content.plainText()),
          parserVersion: 1,
          contentHash: post.id,
          fetchedAtMs: 1,
        ),
      );
    }
  }
});
