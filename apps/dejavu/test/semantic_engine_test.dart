import 'dart:io';
import 'dart:typed_data';

import 'package:dejavu/core/semantic/diagnostics.dart';
import 'package:dejavu/core/semantic/engine.dart';
import 'package:dejavu/core/semantic/model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_store/forum_store.dart';

/// The real worker isolate and index file. Nothing here needs the model.
void main() {
  late Directory root;
  late String path;
  late IsolateSemanticEngine engine;
  SemanticStamp stamp(String ref) =>
      (key: (kind: SemanticKind.post, ref: ref), stamp: 's');

  IsolateSemanticEngine open({Duration idle = const Duration(seconds: 90)}) =>
      IsolateSemanticEngine(
        modelDirectory: '${root.path}/none',
        indexPath: path,
        idleAfter: idle,
      );

  void fill(int documents) {
    final store = SemanticIndexStore.open(path, model: semanticModelId);
    store.putAll([
      for (var i = 0; i < documents; i++)
        (
          key: stamp('$i').key,
          stamp: 's',
          vectors: [Float32List(semanticDimensions)..[i % 512] = 1],
        ),
    ]);
    store.close();
  }

  setUp(() {
    root = Directory.systemTemp.createTempSync('semantic-engine-');
    path = '${root.path}/index.sqlite';
    engine = open();
  });
  tearDown(() async {
    await engine.close();
    root.deleteSync(recursive: true);
  });

  test('a worker that stopped comes back with the same index', () async {
    fill(3);
    engine = open(idle: const Duration(milliseconds: 20));
    final found = await engine.outdated([stamp('1'), stamp('9')]);
    expect(found.stale, [stamp('9')]);
    expect(found.changed, 0);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect((await engine.stats()).counts, {SemanticKind.post: 3});
    final closing = engine.close();
    expect(await engine.retain(SemanticKind.post, {'0'}), 2);
    await closing;
    expect((await engine.stats()).counts, {SemanticKind.post: 1});
  });

  test('a missing model fails the call, not the worker', () async {
    fill(1);
    await expectLater(
      engine.search('任意内容', limit: 5),
      throwsA(isA<Exception>()),
    );
    expect((await engine.stats()).counts, {SemanticKind.post: 1});
  });

  test('clearing starts with a new file', () async {
    fill(200);
    final before = (await engine.stats()).bytes;
    await engine.clear();
    final after = await engine.stats();
    expect(after.counts, isEmpty);
    expect(after.bytes, lessThan(before));
  });

  test('damage found after opening empties the index', () async {
    fill(400);
    final file = File(path).openSync(mode: FileMode.append);
    // Keep the header, the schema and meta readable.
    final size = file.lengthSync();
    file
      ..setPositionSync(5 * 4096)
      ..writeFromSync(List.filled(size - 5 * 4096, 0x5a))
      ..closeSync();
    await expectLater(
      engine.retain(SemanticKind.post, {}),
      throwsA(isA<SemanticIndexReset>()),
    );
    expect((await engine.stats()).counts, isEmpty);
    expect((await engine.outdated([stamp('1')])).stale, hasLength(1));
  });

  test('reports what a call cost and what the file holds', () async {
    fill(4);
    final costs = <SemanticCost>[];
    await engine.add([
      (key: stamp('short').key, stamp: 's', passages: const []),
    ], onCost: costs.add);
    expect(costs.single.passages, 0);
    expect(costs.single.modelLoadMs, 0, reason: '没有正文就不启动模型');
    final report = await engine.inspect();
    expect(report.identity, contains(semanticModelId));
    expect(report.documents[SemanticKind.post], 4);
    expect(report.skipped[SemanticKind.post], 1);
    expect(report.vectors[SemanticKind.post], 4);
    expect(report.loaded, 0, reason: '检查索引不把向量读进内存');
  });

  test('shows how a query was split without a session', () async {
    File('${root.path}/none/vocab.txt')
      ..createSync(recursive: true)
      ..writeAsStringSync('[PAD]\n[UNK]\n[CLS]\n[SEP]\n空\n调\n');
    final [known, long] = await engine.tokenize(['空调坏', '空' * 400]);
    expect(known.pieces, ['[CLS]', '空', '调', '[UNK]', '[SEP]']);
    expect(known.unknown, 1);
    expect(known.full, isFalse);
    expect(long.full, isTrue);
  });

  test('compares threads by stored vectors, without a model', () async {
    final store = SemanticIndexStore.open(path, model: semanticModelId);
    Float32List vector(double x, double y) => Float32List(semanticDimensions)
      ..[0] = x
      ..[1] = y;
    store.putAll([
      (key: stamp('a').key, stamp: 's', vectors: [vector(1, 0)]),
      (key: stamp('near').key, stamp: 's', vectors: [vector(.9, .1)]),
      (key: stamp('far').key, stamp: 's', vectors: [vector(0, 1)]),
    ]);
    store.close();
    SemanticGroup group(String ref) =>
        (lead: stamp(ref).key, members: [stamp(ref).key]);
    final costs = <SemanticCost>[];
    final found = await engine.related(
      '标题',
      group('a'),
      [group('far'), group('near')],
      limit: 5,
      onCost: costs.add,
    );
    expect([for (final match in found) match.key.ref], ['near', 'far']);
    expect(costs.fold<double>(0, (sum, c) => sum + c.modelLoadMs), 0);
    // An opening post that is not indexed is replaced by the title.
    await expectLater(
      engine.related(
        '标题',
        (lead: null, members: const []),
        [group('near')],
        limit: 5,
      ),
      throwsA(isA<Exception>()),
    );
  });
}
