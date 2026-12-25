// Speed of the parts of on-device semantic search, with synthetic input only.
//
// The same stages run on a phone from 开发者工作台 › Embedding 诊断 › 本机基准.
// Without a model only the vector store and the main database are measured:
//
//   LD_LIBRARY_PATH=build/linux/x64/debug/bundle/lib \
//   DEJAVU_SEMANTIC_MODEL=<directory with vocab.txt and model.onnx> \
//   flutter test benchmark/semantic_engine_benchmark_test.dart
//
// Tests run in JIT mode; compare numbers from one mode only.
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dejavu/core/semantic/benchmark.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';

const _posts = 50000, _perThread = 25;

void _report(SemanticBenchmarkResult result) =>
    print('SEMANTIC ENGINE ${jsonEncode(result.toJson())}');

double _elapsedMs(Stopwatch clock) => clock.elapsedMicroseconds / 1000;

void main() {
  test('engine stages', timeout: const Timeout(Duration(minutes: 5)), () async {
    final benchmark = SemanticBenchmark(
      modelDirectory: Platform.environment['DEJAVU_SEMANTIC_MODEL'],
      cases: parseSemanticSuite(File(semanticSuiteAsset).readAsStringSync()),
      vectorCounts: const [10000, 50000, 200000],
    );
    var stages = 0;
    await for (final results in benchmark.run()) {
      stages++;
      results.forEach(_report);
    }
    expect(stages, benchmark.stages);
  });

  test(
    'main database of $_posts floors',
    timeout: const Timeout(Duration(minutes: 5)),
    () async {
      final root = Directory.systemTemp.createTempSync('dejavu-semantic-db-');
      final db = DejavuDatabase(
        NativeDatabase.createInBackground(File('${root.path}/main.sqlite')),
      );
      addTearDown(() async {
        await db.close();
        root.deleteSync(recursive: true);
      });
      await _fill(db);
      final corpus = SemanticCorpus(db, 's');

      // What every pass costs, even when nothing changed.
      final pages = <double>[];
      final stamps = <SemanticStamp>[];
      final all = Stopwatch()..start(), page = Stopwatch()..start();
      await for (final next in corpus.stamps(SemanticKind.post)) {
        pages.add(_elapsedMs(page));
        stamps.addAll(next);
        page.reset();
      }
      _report(
        SemanticBenchmarkResult(
          SemanticBenchmarkGroup.library,
          '枚举 ${stamps.length} 楼',
          {
            '总 ms': _elapsedMs(all),
            '页数': pages.length,
            '最慢一页 ms': pages.reduce(math.max),
          },
        ),
      );
      expect(stamps, hasLength(_posts));

      final random = math.Random(7);
      List<SemanticKey> pick(int count) => [
        for (var i = 0; i < count; i++)
          stamps[random.nextInt(stamps.length)].key,
      ];
      Future<void> sample(
        String name,
        Future<void> Function() body, {
        int rounds = 30,
      }) async {
        await body();
        final samples = <double>[];
        for (var i = 0; i < rounds; i++) {
          final clock = Stopwatch()..start();
          await body();
          samples.add(_elapsedMs(clock));
        }
        _report(
          SemanticBenchmarkResult(SemanticBenchmarkGroup.library, name, {
            'p50 ms': percentile(samples, .5),
            'p95 ms': percentile(samples, .95),
          }),
        );
      }

      await sample('读 8 条正文', () async {
        await corpus.documents([
          for (final key in pick(8)) (key: key, stamp: ''),
        ]);
      });
      await sample('取 20 张卡片', () async {
        final cards = await semanticCards(corpus, [
          for (final (i, key) in pick(60).indexed)
            (key: key, passage: 0, score: 1 - i / 100),
        ], limit: 20);
        expect(cards, isNotEmpty);
      });

      // What one tap on 「相似主题」 costs with a library of this size.
      await sample('按主题归组', () async {
        expect(await corpus.threads(), hasLength(_posts ~/ _perThread));
      }, rounds: 10);
      final index = SemanticIndexStore.open(
        '${root.path}/index.sqlite',
        model: 'random',
        dimensions: 512,
      );
      addTearDown(index.close);
      index.putAll([
        for (final entry in stamps)
          (
            key: entry.key,
            stamp: entry.stamp,
            vectors: [
              Float32List.fromList([
                for (var i = 0; i < 512; i++) random.nextDouble() - .5,
              ]),
            ],
          ),
      ]);
      index.load();
      final threads = (await corpus.threads()).values.toList();
      await sample('比较 ${threads.length} 个主题', () async {
        final found = index.related(threads.first, threads.sublist(1));
        expect(found, hasLength(20));
      }, rounds: 10);
    },
  );
}

Future<void> _fill(DejavuDatabase db) => db.batch((batch) {
  final random = math.Random(3);
  const words = ['续航', '车位', '拿铁', '镜头', '签证', '装修', '跑步', '耳机', '房贷', '露营'];
  for (var i = 0; i < _posts; i++) {
    final text = List.generate(
      40,
      (_) => words[random.nextInt(words.length)],
    ).join('，');
    final thread = '${i ~/ _perThread}';
    if (i % _perThread == 0) {
      batch.insert(
        db.threadMetaTable,
        ThreadMetaTableCompanion.insert(
          siteId: 's',
          threadId: thread,
          boardId: '2',
          title: '合成主题 $thread',
          authorName: 'a',
          authorId: '1',
          createdDateMs: 1,
          lastPostAtMs: 1,
          lastPosterName: 'a',
          fetchedAtMs: 1,
        ),
      );
    }
    batch.insert(
      db.postCacheTable,
      PostCacheTableCompanion.insert(
        siteId: 's',
        postId: '$i',
        threadId: thread,
        sortKey: i,
        floor: Value(i % _perThread + 1),
        authorName: 'a',
        authorId: '1',
        postedAtMs: i,
        rawHtml: '',
        contentJson: ContentCodec.encode(
          Content([
            TextBlock([TextRun('$i $text')]),
          ]),
        ),
        plainText: Value('$i $text'),
        parserVersion: 1,
        contentHash: '$i',
        fetchedAtMs: 1,
      ),
    );
  }
});
