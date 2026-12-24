import 'dart:io';
import 'dart:typed_data';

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
    expect(await engine.outdated([stamp('1'), stamp('9')]), [stamp('9')]);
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
      throwsA(isA<Exception>()),
    );
    expect((await engine.stats()).counts, isEmpty);
    expect(await engine.outdated([stamp('1')]), hasLength(1));
  });
}
