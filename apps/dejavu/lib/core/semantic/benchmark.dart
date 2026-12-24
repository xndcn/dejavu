import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:forum_store/forum_store.dart';

import 'diagnostics.dart';
import 'engine.dart';
import 'model.dart';

/// A synthetic question whose answer shares no keyword with it.
typedef SemanticCase = ({String id, String query, String passage});

/// The public suite, also bundled so that a phone can run it.
const semanticSuiteAsset = 'assets/semantic/public.json';

List<SemanticCase> parseSemanticSuite(String json) => [
  for (final row
      in ((jsonDecode(json) as Map<String, Object?>)['cases']! as List)
          .cast<Map<String, Object?>>())
    (
      id: row['id']! as String,
      query: row['query']! as String,
      passage: row['passage']! as String,
    ),
];

enum SemanticBenchmarkGroup {
  inference('模型推理'),
  store('向量库'),
  quality('公开题'),
  library('本机资料库');

  const SemanticBenchmarkGroup(this.label);
  final String label;
}

/// One measured line. [metrics] keys end in their unit, after a space.
class SemanticBenchmarkResult {
  const SemanticBenchmarkResult(this.group, this.name, this.metrics);
  final SemanticBenchmarkGroup group;
  final String name;
  final Map<String, num> metrics;

  String get summary => [
    for (final MapEntry(:key, :value) in metrics.entries)
      if (key.split(' ') case [...final name, final unit] when name.isNotEmpty)
        '${name.join(' ')} ${_short(value)} $unit'
      else
        '$key ${_short(value)}',
  ].join(' · ');

  static String _short(num value) => value is int || value >= 1000
      ? '${value.round()}'
      : value.toStringAsFixed(value < 10 ? 2 : 1);

  Map<String, Object> toJson() => {
    'group': group.name,
    'name': name,
    'metrics': metrics,
  };
}

/// The share of [ranks] (1 = first, 0 = missing) within the first [n].
double recallAt(Iterable<int> ranks, int n) => ranks.isEmpty
    ? 0
    : ranks.where((rank) => rank > 0 && rank <= n).length / ranks.length;

double meanReciprocalRank(Iterable<int> ranks) => ranks.isEmpty
    ? 0
    : ranks.fold(0.0, (sum, rank) => sum + (rank == 0 ? 0 : 1 / rank)) /
          ranks.length;

/// The value below which [fraction] of [samples] lie, by nearest rank.
double percentile(List<double> samples, double fraction) {
  if (samples.isEmpty) return 0;
  final sorted = [...samples]..sort();
  return sorted[((sorted.length - 1) * fraction).round()];
}

/// Speed and quality of the engine on this device, with synthetic input only.
///
/// Every stage runs in an isolate of its own and cleans up after itself.
/// Cancelling the stream stops after the current stage.
class SemanticBenchmark {
  const SemanticBenchmark({
    this.modelDirectory,
    this.cases = const [],
    this.threads = const [1, 2, 4],
    this.tokenLengths = const [16, 64, 128, 256],
    this.vectorCounts = const [10000, 50000],
    this.runs = 20,
  });

  /// Without a model only the vector store is measured.
  final String? modelDirectory;
  final List<SemanticCase> cases;
  final List<int> threads, tokenLengths, vectorCounts;
  final int runs;

  int get stages =>
      vectorCounts.length +
      (modelDirectory == null ? 0 : threads.length + (cases.isEmpty ? 0 : 1));

  /// Emits the results of one stage at a time.
  Stream<List<SemanticBenchmarkResult>> run() async* {
    if (modelDirectory case final model?) {
      for (final count in threads) {
        yield await _runInference(model, count, tokenLengths, runs);
      }
      if (cases.isNotEmpty) yield await _runQuality(model, cases);
    }
    for (final count in vectorCounts) {
      yield await _runStore(count, runs);
    }
  }
}

/// Times complete searches of the reader's own library, main database
/// included. [search] is `SemanticService.measureSearch`.
Future<SemanticBenchmarkResult> benchmarkLibrary(
  List<SemanticCase> cases,
  Future<SemanticSearchReport> Function(String query) search,
) async {
  await search('预热');
  final reports = [for (final row in cases) await search(row.query)];
  double at(double fraction, double Function(SemanticSearchReport) part) =>
      percentile([for (final report in reports) part(report)], fraction);
  return SemanticBenchmarkResult(
    SemanticBenchmarkGroup.library,
    '完整检索 ${reports.length} 次',
    {
      'p50 ms': at(.5, (r) => r.wallMs),
      'p95 ms': at(.95, (r) => r.wallMs),
      '推理 p50 ms': at(.5, (r) => r.cost.embedMs),
      '扫描 p50 ms': at(.5, (r) => r.cost.scanMs),
      '取卡 p50 ms': at(.5, (r) => r.cardsMs),
    },
  );
}

typedef _Results = List<SemanticBenchmarkResult>;

Future<_Results> _inIsolate(Future<_Results> Function(String root) stage) =>
    Isolate.run(() async {
      final root = Directory.systemTemp.createTempSync(
        'dejavu-semantic-bench-',
      );
      try {
        return await stage(root.path);
      } finally {
        root.deleteSync(recursive: true);
      }
    });

// Top-level, so that no closure sent to an isolate holds on to the stream.
Future<_Results> _runInference(
  String model,
  int threads,
  List<int> lengths,
  int runs,
) => _inIsolate((_) => _inference(model, threads, lengths, runs));

Future<_Results> _runQuality(String model, List<SemanticCase> cases) =>
    _inIsolate((root) => _quality(model, root, cases));

Future<_Results> _runStore(int count, int runs) =>
    _inIsolate((root) => _store(root, count, runs));

double _ms(void Function() body) {
  final clock = Stopwatch()..start();
  body();
  return clock.elapsedMicroseconds / 1000;
}

const _warmUp = 3;

List<double> _samples(int runs, void Function() body) {
  for (var i = 0; i < _warmUp; i++) {
    body();
  }
  return [for (var i = 0; i < runs; i++) _ms(body)];
}

Map<String, num> _spread(List<double> samples) => {
  'p50 ms': percentile(samples, .5),
  'p95 ms': percentile(samples, .95),
};

Future<_Results> _inference(
  String model,
  int threads,
  List<int> lengths,
  int runs,
) async {
  late final SemanticEncoder encoder;
  final loadMs = _ms(
    () => encoder = SemanticEncoder.open(model, threads: threads),
  );
  try {
    final text = '楼主说这台车冬天续航只剩六成，充电也慢了不少。' * 40;
    final all = encoder.tokenizer.encode(text);
    final firstMs = _ms(() => encoder.embed('第一次推理'));
    return [
      SemanticBenchmarkResult(
        SemanticBenchmarkGroup.inference,
        '$threads 线程 · 载入',
        {'载入 ms': loadMs, '首次推理 ms': firstMs},
      ),
      for (final length in lengths)
        if ([...all.take(length - 1), all.last] case final ids)
          if (_samples(runs, () => encoder.embedTokens(ids)) case final samples)
            SemanticBenchmarkResult(
              SemanticBenchmarkGroup.inference,
              '$threads 线程 · $length token',
              {
                ..._spread(samples),
                'token/s':
                    length * 1000 / math.max(percentile(samples, .5), .001),
              },
            ),
    ];
  } finally {
    await encoder.close();
  }
}

/// Also shows that this processor's int8 kernels rank like the desktop's.
Future<_Results> _quality(
  String model,
  String root,
  List<SemanticCase> cases,
) async {
  final encoder = SemanticEncoder.open(model);
  final index = SemanticIndexStore.open(
    '$root/index.sqlite',
    model: semanticModelId,
  );
  try {
    index.putAll([
      for (final (:id, :passage, query: _) in cases)
        (
          key: (kind: SemanticKind.post, ref: id),
          stamp: 's',
          vectors: [encoder.embed(passage)],
        ),
    ]);
    final ranks = [
      for (final (:id, :query, passage: _) in cases)
        index
                .search(encoder.embed(query), limit: cases.length)
                .indexWhere((match) => match.key.ref == id) +
            1,
    ];
    return [
      SemanticBenchmarkResult(
        SemanticBenchmarkGroup.quality,
        '${cases.length} 道换说法的题',
        {
          'R@1': recallAt(ranks, 1),
          'R@3': recallAt(ranks, 3),
          'MRR': meanReciprocalRank(ranks),
        },
      ),
    ];
  } finally {
    index.close();
    await encoder.close();
  }
}

/// One vector per document, written the way indexing does and then searched.
Future<_Results> _store(String root, int count, int runs) async {
  const batch = 8, timedBatches = 100;
  final random = math.Random(7);
  Float32List vector() {
    final out = Float32List(semanticDimensions);
    for (var i = 0; i < out.length; i++) {
      out[i] = random.nextDouble() - .5;
    }
    return out;
  }

  List<SemanticVectors> documents(int from, int to) => [
    for (var i = from; i < to; i++)
      (
        key: (kind: SemanticKind.post, ref: '$i'),
        stamp: 's',
        vectors: [vector()],
      ),
  ];

  SemanticIndexStore open() =>
      SemanticIndexStore.open('$root/index.sqlite', model: semanticModelId);
  final writer = open();
  final writes = <double>[];
  var at = 0;
  while (at < count) {
    final timed = writes.length < timedBatches;
    final end = math.min(at + (timed ? batch : 1000), count);
    final next = documents(at, end);
    final ms = _ms(() => writer.putAll(next));
    if (timed) writes.add(ms);
    at = end;
  }
  writer.close();

  final index = open();
  try {
    final loadMs = _ms(index.load);
    final query = vector();
    return [
      SemanticBenchmarkResult(SemanticBenchmarkGroup.store, '$count 条 · 检索', {
        ..._spread(
          _samples(runs, () => index.search(query, limit: semanticMatchWindow)),
        ),
        '读入 ms': loadMs,
      }),
      SemanticBenchmarkResult(
        SemanticBenchmarkGroup.store,
        '$count 条 · 每批写入 $batch 条',
        {..._spread(writes), '文件 MiB': index.bytes / 1048576},
      ),
    ];
  } finally {
    index.close();
  }
}
