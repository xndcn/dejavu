import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:forum_store/forum_store.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

Float32List unit(List<double> values) {
  final length = math.sqrt(values.fold(0.0, (sum, v) => sum + v * v));
  return Float32List.fromList([for (final v in values) v / length]);
}

SemanticKey post(String ref) => (kind: SemanticKind.post, ref: ref);

void main() {
  late Directory root;
  late String path;
  late SemanticIndexStore store;

  SemanticIndexStore open({String model = 'm1'}) =>
      SemanticIndexStore.open(path, model: model, dimensions: 4);

  setUp(() {
    root = Directory.systemTemp.createTempSync('dejavu-semantic-');
    path = '${root.path}/index.sqlite';
    store = open();
  });
  tearDown(() {
    store.close();
    root.deleteSync(recursive: true);
  });

  test('ranks a document once, by its best passage', () {
    store
      ..put(post('a'), 's', [
        unit([0, 1, 0, 0]),
        unit([1, .1, 0, 0]),
      ])
      ..put(post('b'), 's', [
        unit([1, 1, 0, 0]),
      ])
      ..put(
        (kind: SemanticKind.note, ref: 'a'),
        's',
        [
          unit([0, 0, 0, 1]),
        ],
      );

    final hits = store.search(unit([1, 0, 0, 0]));
    expect(hits.map((h) => (h.key.kind.name, h.key.ref, h.passage)), [
      ('post', 'a', 1),
      ('post', 'b', 0),
      ('note', 'a', 0),
    ]);
    expect(hits.first.score, closeTo(.995, .005));
    expect(
      store.search(unit([1, 0, 0, 0]), kinds: {SemanticKind.note}),
      hasLength(1),
    );
    expect(store.search(unit([1, 0, 0, 0]), limit: 1).single.key.ref, 'a');
    expect(store.search(Float32List(4)), isEmpty);
  });

  test('writes after the first search are visible, also after reopening', () {
    store.put(post('a'), 's1', [
      unit([1, 0, 0, 0]),
    ]);
    expect(store.search(unit([0, 1, 0, 0])), hasLength(1));
    store
      ..put(post('b'), 's1', [
        unit([0, 1, 0, 0]),
      ])
      ..put(post('a'), 's2', [
        unit([0, .9, .1, 0]),
      ]);
    void check() => expect(
      store.search(unit([0, 1, 0, 0])).map((h) => h.key.ref),
      ['b', 'a'],
    );
    check();
    store.close();
    store = open();
    check();
  });

  test('reports only missing or changed documents, including empty ones', () {
    store
      ..put(post('a'), 's1', [
        unit([1, 0, 0, 0]),
      ])
      ..put(post('short'), 's1', const []);
    final (:stale, :changed) = store.outdated([
      (key: post('a'), stamp: 's1'),
      (key: post('short'), stamp: 's1'),
      (key: post('new'), stamp: 's1'),
      (key: (kind: SemanticKind.note, ref: 'a'), stamp: 's1'),
    ]);
    expect(stale.map((e) => '${e.key.kind.name}:${e.key.ref}'), [
      'post:new',
      'note:a',
    ]);
    expect(changed, 0);
    final edited = store.outdated([(key: post('a'), stamp: 's2')]);
    expect((edited.stale.length, edited.changed), (1, 1));
    expect(store.counts(), {SemanticKind.post: 1});
  });

  test('retain drops what the main database no longer has', () {
    store
      ..put(post('keep'), 's', [
        unit([1, 0, 0, 0]),
      ])
      ..put(post('gone'), 's', [
        unit([1, 0, 0, 0]),
      ])
      ..put(
        (kind: SemanticKind.note, ref: 'gone'),
        's',
        [
          unit([1, 0, 0, 0]),
        ],
      );
    expect(store.search(unit([1, 0, 0, 0])), hasLength(3));
    expect(store.retain(SemanticKind.post, {'keep'}), 1);
    expect(store.retain(SemanticKind.post, {'keep'}), 0);
    expect(store.search(unit([1, 0, 0, 0])), hasLength(2));
    expect(store.counts(), {SemanticKind.post: 1, SemanticKind.note: 1});
  });

  test('another model or a damaged file starts an empty index', () {
    store
      ..put(post('a'), 's', [
        unit([1, 0, 0, 0]),
      ])
      ..close();
    store = open(model: 'm2');
    expect(store.counts(), isEmpty);
    store
      ..put(post('a'), 's', [
        unit([1, 0, 0, 0]),
      ])
      ..close();
    SemanticIndexStore.deleteFiles(path);
    File(path).writeAsStringSync('not a database, just some text ' * 200);
    store = open(model: 'm2');
    expect(store.counts(), isEmpty);
  });

  test('a locked index is reported, not deleted', () {
    final path = '${root.path}/locked.sqlite';
    SemanticIndexStore.open(path, model: 'm', dimensions: 4)
      ..put(
        (kind: SemanticKind.post, ref: '1'),
        's',
        [
          Float32List.fromList([1, 0, 0, 0]),
        ],
      )
      ..close();
    final other = sqlite3.open(path)
      ..execute('PRAGMA locking_mode=EXCLUSIVE')
      ..execute("INSERT INTO meta VALUES('held','1')");
    expect(
      () => SemanticIndexStore.open(path, model: 'm', dimensions: 4),
      throwsA(isA<SqliteException>()),
    );
    other.close();
    final again = SemanticIndexStore.open(path, model: 'm', dimensions: 4);
    addTearDown(again.close);
    expect(again.counts(), {SemanticKind.post: 1});
  });

  test('a failed write leaves the previous document in place', () {
    store.put(post('a'), 's1', [
      unit([1, 0, 0, 0]),
    ]);
    expect(
      () => store.put(post('a'), 's2', [Float32List(3)]),
      throwsArgumentError,
    );
    expect(store.outdated([(key: post('a'), stamp: 's1')]).stale, isEmpty);
    expect(store.search(unit([1, 0, 0, 0])), hasLength(1));
  });

  test('quantisation keeps the nearest neighbours of random vectors', () {
    final random = math.Random(7);
    Float32List vector() =>
        unit([for (var i = 0; i < 64; i++) random.nextDouble() - .5]);
    double dot(List<double> a, List<double> b) {
      var sum = 0.0;
      for (var i = 0; i < a.length; i++) {
        sum += a[i] * b[i];
      }
      return sum;
    }

    final wide = SemanticIndexStore.open(
      '${root.path}/wide.sqlite',
      model: 'm',
      dimensions: 64,
    );
    addTearDown(wide.close);
    final vectors = [for (var i = 0; i < 1500; i++) vector()];
    for (final (i, v) in vectors.indexed) {
      wide.put(post('$i'), 's', [v]);
    }
    var kept = 0;
    for (var q = 0; q < 20; q++) {
      final query = vector();
      final exact = List.generate(vectors.length, (i) => i)
        ..sort(
          (a, b) => dot(vectors[b], query).compareTo(dot(vectors[a], query)),
        );
      final found = wide.search(query, limit: 10).map((h) => h.key.ref).toSet();
      kept += exact.take(10).where((i) => found.contains('$i')).length;
    }
    expect(kept / 200, greaterThan(.95));
  });

  test('a report describes the contents without any text', () {
    expect(store.inspect().documents, isEmpty);
    store
      ..put(post('a'), 's', [
        unit([1, 0, 0, 0]),
        unit([0, 1, 0, 0]),
      ])
      ..put(post('b'), 's', const [])
      ..put(
        (kind: SemanticKind.note, ref: 'a'),
        's',
        [
          unit([0, 0, 0, 1]),
        ],
      );
    final report = store.inspect();
    expect(report.identity, startsWith('m1|text$semanticTextVersion|int8x4'));
    expect(report.documents, {SemanticKind.post: 1, SemanticKind.note: 1});
    expect(report.skipped, {SemanticKind.post: 1, SemanticKind.note: 0});
    expect(report.vectors, {SemanticKind.post: 2, SemanticKind.note: 1});
    expect((report.longest, report.loaded, store.loaded), (2, 0, false));
    expect(report.bytes, store.bytes);
    store.load();
    expect((store.inspect().loaded, store.loaded), (3, true));
  });

  test('space left by deleted documents is reported', () {
    store.putAll([
      for (var i = 0; i < 4000; i++)
        (
          key: post('$i'),
          stamp: 's',
          vectors: [
            unit([1, 0, 0, 0]),
          ],
        ),
    ]);
    expect(store.inspect().freeBytes, 0);
    store.retain(SemanticKind.post, {'1'});
    expect(store.inspect().freeBytes, greaterThan(0));
  });

  group('related', () {
    SemanticGroup group(List<String> refs, {bool lead = true}) => (
      lead: lead ? post(refs.first) : null,
      members: [for (final ref in refs) post(ref)],
    );
    List<String> refs(List<SemanticMatch> found) => [
      for (final match in found) match.key.ref,
    ];

    test('compares whole threads and names the closest floor', () {
      store
        ..put(post('seed'), 's', [
          unit([1, 0, 0, 0]),
        ])
        ..put(post('a1'), 's', [
          unit([.8, .6, 0, 0]),
        ])
        ..put(post('a2'), 's', [
          unit([0, 1, 0, 0]),
          unit([1, .1, 0, 0]),
        ])
        ..put(post('b1'), 's', [
          unit([0, 0, 1, 0]),
        ]);
      final found = store.related(group(['seed']), [
        group(['b1']),
        group(['a1', 'a2']),
        group(['never-indexed']),
      ]);
      expect(found.map((m) => (m.key.ref, m.passage)), [('a2', 1), ('b1', 0)]);
      expect(
        store.related(group(['seed']), [
          group(['a1', 'a2']),
        ], limit: 0),
        isEmpty,
      );
    });

    test('a vague opening is explained by its replies', () {
      store
        ..put(post('seed'), 's', [
          unit([1, 0, 0, 0]),
        ])
        ..put(post('vague'), 's', [
          unit([0, 0, 0, 1]),
        ])
        ..put(post('reply'), 's', [
          unit([1, 0, 0, 0]),
        ])
        ..put(post('other'), 's', [
          unit([.3, 0, 1, 0]),
        ]);
      expect(
        refs(
          store.related(group(['seed']), [
            group(['other']),
            group(['vague', 'reply']),
          ]),
        ),
        ['reply', 'other'],
      );
    });

    test('a seed that is not indexed can bring its own vector', () {
      store
        ..put(post('a'), 's', [
          unit([1, 0, 0, 0]),
        ])
        ..put(post('b'), 's', [
          unit([0, 1, 0, 0]),
        ]);
      final others = [
        group(['a']),
        group(['b']),
      ];
      const nothing = (lead: null, members: <SemanticKey>[]);
      expect(store.related(nothing, others), isEmpty);
      expect(refs(store.related(nothing, others, lead: unit([.2, 1, 0, 0]))), [
        'b',
        'a',
      ]);
      expect(store.contains(post('a')), isTrue);
      expect(store.contains(post('c')), isFalse);
    });

    test('a thread close to everything does not lead every list', () {
      // The hub is slightly closer to the seed than the thread that belongs
      // to it, but just as close to a crowd of others.
      store
        ..put(post('seed'), 's', [
          unit([1, 0, 0, 0]),
        ])
        ..put(post('hub'), 's', [
          unit([.8, .6, 0, 0]),
        ])
        ..put(post('match'), 's', [
          unit([.78, 0, .63, 0]),
        ]);
      for (var i = 0; i < 12; i++) {
        store.put(post('crowd$i'), 's', [
          unit([.45, .89, 0, .01 * i]),
        ]);
      }
      final others = [
        for (final ref in [
          'hub',
          'match',
          for (var i = 0; i < 12; i++) 'crowd$i',
        ])
          group([ref]),
      ];
      expect(store.search(unit([1, 0, 0, 0])).map((m) => m.key.ref).take(3), [
        'seed',
        'hub',
        'match',
      ]);
      expect(refs(store.related(group(['seed']), others)).first, 'match');
    });
  });
}
