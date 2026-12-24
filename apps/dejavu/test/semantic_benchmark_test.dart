import 'dart:io';

import 'package:dejavu/core/semantic/benchmark.dart';
import 'package:dejavu/core/semantic/diagnostics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the bundled suite has unique, complete cases', () {
    final cases = parseSemanticSuite(
      File(semanticSuiteAsset).readAsStringSync(),
    );
    expect(cases.length, greaterThan(20));
    expect({for (final row in cases) row.id}, hasLength(cases.length));
    for (final (:id, :query, :passage) in cases) {
      expect(query.trim(), isNotEmpty, reason: id);
      expect(passage.trim(), isNotEmpty, reason: id);
    }
  });

  test('metrics count missing answers against the score', () {
    const ranks = [1, 2, 0, 4];
    expect(recallAt(ranks, 1), .25);
    expect(recallAt(ranks, 3), .5);
    expect(meanReciprocalRank(ranks), (1 + .5 + .25) / 4);
    expect(percentile([3, 1, 2], .5), 2);
    expect(
      (recallAt([], 1), meanReciprocalRank([]), percentile([], .5)),
      (0, 0, 0),
    );
  });

  test('measures the store without a model, one stage per size', () async {
    const benchmark = SemanticBenchmark(vectorCounts: [20, 40], runs: 2);
    final stages = await benchmark.run().toList();
    expect(stages, hasLength(benchmark.stages));
    final results = stages.expand((stage) => stage).toList();
    expect(results.map((r) => r.group).toSet(), {SemanticBenchmarkGroup.store});
    expect(results.first.name, contains('20 条'));
    expect(results.first.metrics.keys, containsAll(['p50 ms', 'p95 ms']));
    expect(results.first.summary, matches(RegExp(r'^p50 [\d.]+ ms · ')));
    expect(results.first.toJson()['group'], 'store');
  });

  test('stops after the current stage', () async {
    const benchmark = SemanticBenchmark(vectorCounts: [20, 40], runs: 1);
    expect(await benchmark.run().take(1).toList(), hasLength(1));
  });

  test('library timings leave out the warm-up', () async {
    final asked = <String>[];
    final result = await benchmarkLibrary(
      const [
        (id: '1', query: '甲', passage: ''),
        (id: '2', query: '乙', passage: ''),
      ],
      (query) async {
        asked.add(query);
        return SemanticSearchReport(
          time: DateTime(2026),
          queryLength: 1,
          matchMs: asked.length == 1 ? 900 : 10,
          cardsMs: 5,
          cost: const SemanticCost(embedMs: 4, scanMs: 3),
        );
      },
    );
    expect(asked, hasLength(3));
    expect(result.metrics['p95 ms'], 15);
    expect(result.metrics['取卡 p50 ms'], 5);
  });
}
