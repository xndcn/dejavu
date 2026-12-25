import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';

import 'semantic_text.dart';

/// One ranked document. [passage] is the position of its best vector; see
/// [semanticPassageOf].
typedef SemanticMatch = ({SemanticKey key, int passage, double score});

/// A document ready to be stored, with one unit vector per passage.
typedef SemanticVectors = ({
  SemanticKey key,
  String stamp,
  List<Float32List> vectors,
});

/// Documents to embed, in the order given, and how many of them replace an
/// older version. The others are not in the index yet.
typedef SemanticBacklog = ({List<SemanticStamp> stale, int changed});

/// What the index holds, for diagnostics. Never contains text.
typedef SemanticIndexReport = ({
  String identity,

  /// Documents with at least one vector.
  Map<SemanticKind, int> documents,

  /// Documents considered but too short or empty to embed.
  Map<SemanticKind, int> skipped,
  Map<SemanticKind, int> vectors,

  /// Vectors of the document with the most of them.
  int longest,
  int bytes,

  /// Part of [bytes] left behind by deleted rows. New rows reuse it.
  int freeBytes,

  /// Vectors held in memory, or 0 before the first search.
  int loaded,
});

/// Documents compared as one thing, such as the cached floors of a thread.
/// [lead] states the subject best and is also one of the [members].
typedef SemanticGroup = ({SemanticKey? lead, List<SemanticKey> members});

typedef _Slot = ({int document, int passage});

/// The vector database, separate from the main Drift database so the user can
/// delete or rebuild it without touching any reading data.
///
/// Every call is synchronous. Open it in a worker isolate only. It stores
/// vectors, document keys and fingerprints, never the source text.
class SemanticIndexStore {
  SemanticIndexStore._(this._db, this.dimensions);

  /// Opens the index at [path], discarding an existing one that was built by
  /// another [model], text version or vector size.
  factory SemanticIndexStore.open(
    String path, {
    required String model,
    int dimensions = 512,
  }) {
    final identity = '$model|text$semanticTextVersion|int8x$dimensions';
    Database open() {
      final db = sqlite3.open(path);
      try {
        db
          // A worker that is closing may still hold the file for a moment.
          ..execute('PRAGMA busy_timeout=3000')
          ..execute('PRAGMA journal_mode=WAL')
          ..execute('PRAGMA synchronous=NORMAL')
          ..execute(_schema);
        final rows = db.select("SELECT value FROM meta WHERE key='identity'");
        if (rows.isEmpty || rows.first.columnAt(0) != identity) {
          db
            ..execute('BEGIN')
            ..execute('DELETE FROM passage')
            ..execute('DELETE FROM document')
            ..execute("INSERT OR REPLACE INTO meta VALUES('identity',?)", [
              identity,
            ])
            ..execute('COMMIT');
        }
        return db;
      } on SqliteException {
        db.close();
        rethrow;
      }
    }

    try {
      return SemanticIndexStore._(open(), dimensions);
    } on SqliteException catch (error) {
      // A locked file, a full disk or an I/O error says nothing about the
      // contents. Only a damaged index is rebuilt.
      if (!isDamage(error)) rethrow;
      deleteFiles(path);
      return SemanticIndexStore._(open(), dimensions);
    }
  }

  /// Whether [error] means the file itself is broken: SQLITE_CORRUPT or
  /// SQLITE_NOTADB.
  static bool isDamage(Object error) =>
      error is SqliteException && const {11, 26}.contains(error.resultCode);

  static const _schema = '''
CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS document(
  id INTEGER PRIMARY KEY, kind TEXT NOT NULL, ref TEXT NOT NULL,
  stamp TEXT NOT NULL, passages INTEGER NOT NULL, UNIQUE(kind, ref));
CREATE TABLE IF NOT EXISTS passage(
  document INTEGER NOT NULL, position INTEGER NOT NULL, vector BLOB NOT NULL,
  PRIMARY KEY(document, position)) WITHOUT ROWID;
''';

  static void deleteFiles(String path) {
    for (final suffix in const ['', '-wal', '-shm']) {
      final file = File('$path$suffix');
      if (file.existsSync()) file.deleteSync();
    }
  }

  final Database _db;
  final int dimensions;
  _Matrix? _matrix;

  void close() => _db.close();

  /// The entries of [stamps] whose document is missing or outdated.
  SemanticBacklog outdated(Iterable<SemanticStamp> stamps) {
    final find = _db.prepare(
      'SELECT stamp FROM document WHERE kind=? AND ref=?',
    );
    final stale = <SemanticStamp>[];
    var changed = 0;
    try {
      for (final entry in stamps) {
        final known = find
            .select([entry.key.kind.name, entry.key.ref])
            .firstOrNull
            ?.columnAt(0);
        if (known == entry.stamp) continue;
        stale.add(entry);
        if (known != null) changed++;
      }
      return (stale: stale, changed: changed);
    } finally {
      find.close();
    }
  }

  /// Replaces one document. [vectors] holds one unit vector per passage.
  void put(SemanticKey key, String stamp, List<Float32List> vectors) =>
      putAll([(key: key, stamp: stamp, vectors: vectors)]);

  /// Replaces several documents in one transaction. A commit costs about half
  /// as much as an inference, so callers write in batches.
  void putAll(List<SemanticVectors> documents) {
    final added = <(SemanticKey, _Slot, Int8List)>[];
    var replaced = false;
    _transaction(() {
      for (final (:key, :stamp, :vectors) in documents) {
        replaced = _delete(key) || replaced;
        _db.execute(
          'INSERT INTO document(kind,ref,stamp,passages) VALUES(?,?,?,?)',
          [key.kind.name, key.ref, stamp, vectors.length],
        );
        final id = _db.lastInsertRowId;
        for (final (position, vector) in vectors.indexed) {
          if (vector.length != dimensions) {
            throw ArgumentError.value(vector.length, 'vector length');
          }
          final packed = quantizeVector(vector);
          _db.execute('INSERT INTO passage VALUES(?,?,?)', [
            id,
            position,
            Uint8List.sublistView(packed),
          ]);
          added.add((key, (document: id, passage: position), packed));
        }
      }
    });
    if (replaced) {
      _matrix = null;
    } else {
      for (final (key, slot, vector) in added) {
        _matrix?.add(key, slot, vector);
      }
    }
  }

  /// Drops every document of [kind] that is not in [refs]. Call it with the
  /// complete list from the main database, so evicted posts leave the index.
  int retain(SemanticKind kind, Set<String> refs) {
    final gone = [
      for (final row in _db.select('SELECT ref FROM document WHERE kind=?', [
        kind.name,
      ]))
        if (!refs.contains(row.columnAt(0))) row.columnAt(0) as String,
    ];
    if (gone.isEmpty) return 0;
    _transaction(() {
      for (final ref in gone) {
        _delete((kind: kind, ref: ref));
      }
    });
    _matrix = null;
    return gone.length;
  }

  /// Documents that can appear in results, per kind.
  Map<SemanticKind, int> counts() {
    final rows = _db.select(
      'SELECT kind,COUNT(*) FROM document WHERE passages>0 GROUP BY kind',
    );
    final found = {
      for (final row in rows) row.columnAt(0) as String: row.columnAt(1) as int,
    };
    return {for (final kind in SemanticKind.values) kind: ?found[kind.name]};
  }

  /// Space taken by the index, including rows still in the write-ahead log.
  int get bytes => _pragma('page_count') * _pragma('page_size');

  int _pragma(String name) =>
      _db.select('PRAGMA $name').first.columnAt(0) as int;

  SemanticIndexReport inspect() {
    final kinds = SemanticKind.values.asNameMap();
    final documents = <SemanticKind, int>{};
    final skipped = <SemanticKind, int>{};
    final vectors = <SemanticKind, int>{};
    var longest = 0;
    for (final row in _db.select(
      'SELECT kind,SUM(passages>0),SUM(passages=0),SUM(passages),'
      'MAX(passages) FROM document GROUP BY kind',
    )) {
      final kind = kinds[row.columnAt(0)];
      if (kind == null) continue;
      documents[kind] = row.columnAt(1) as int;
      skipped[kind] = row.columnAt(2) as int;
      vectors[kind] = row.columnAt(3) as int;
      longest = math.max(longest, row.columnAt(4) as int);
    }
    return (
      identity:
          _db
                  .select("SELECT value FROM meta WHERE key='identity'")
                  .firstOrNull
                  ?.columnAt(0)
              as String? ??
          '',
      documents: documents,
      skipped: skipped,
      vectors: vectors,
      longest: longest,
      bytes: bytes,
      freeBytes: _pragma('freelist_count') * _pragma('page_size'),
      loaded: _matrix?.length ?? 0,
    );
  }

  /// Reads every vector into memory. The first search does it when needed.
  void load() => _matrix ??= _load();
  bool get loaded => _matrix != null;

  /// Documents ordered by cosine similarity to the unit vector [query], each
  /// scored by its best passage. Scores only order results: relevant and
  /// unrelated matches overlap, so no threshold is applied.
  List<SemanticMatch> search(
    Float32List query, {
    Set<SemanticKind>? kinds,
    int limit = 100,
  }) => (_matrix ??= _load()).search(quantizeVector(query), kinds, limit);

  bool contains(SemanticKey key) =>
      (_matrix ??= _load())._first.containsKey(key);

  /// Groups ordered by how close they are to [seed], each reported by its
  /// passage closest to it. [lead] stands in for a seed whose own lead is not
  /// indexed. Scores only order results, as in [search].
  List<SemanticMatch> related(
    SemanticGroup seed,
    List<SemanticGroup> groups, {
    Float32List? lead,
    int limit = 20,
  }) => (_matrix ??= _load()).related(seed, groups, lead, limit);

  _Matrix _load() {
    final matrix = _Matrix(dimensions);
    final rows = _db.select(
      'SELECT d.id,d.kind,d.ref,p.position,p.vector FROM document d '
      'JOIN passage p ON p.document=d.id ORDER BY d.id,p.position',
    );
    final kinds = SemanticKind.values.asNameMap();
    for (final row in rows) {
      final kind = kinds[row.columnAt(1)];
      final blob = row.columnAt(4) as Uint8List;
      if (kind == null || blob.length != dimensions) continue;
      matrix.add(
        (kind: kind, ref: row.columnAt(2) as String),
        (document: row.columnAt(0) as int, passage: row.columnAt(3) as int),
        Int8List.sublistView(blob),
      );
    }
    return matrix;
  }

  bool _delete(SemanticKey key) {
    final rows = _db.select('SELECT id FROM document WHERE kind=? AND ref=?', [
      key.kind.name,
      key.ref,
    ]);
    if (rows.isEmpty) return false;
    final id = rows.first.columnAt(0);
    _db
      ..execute('DELETE FROM passage WHERE document=?', [id])
      ..execute('DELETE FROM document WHERE id=?', [id]);
    return true;
  }

  void _transaction(void Function() body) {
    _db.execute('BEGIN IMMEDIATE');
    try {
      body();
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      _matrix = null;
      rethrow;
    }
  }
}

/// Scales each vector by its own largest component. The lost length is
/// restored when scoring, which keeps 98.5% of the exact top ten.
Int8List quantizeVector(Float32List vector) {
  var peak = 0.0;
  for (final value in vector) {
    peak = math.max(peak, value.abs());
  }
  final out = Int8List(vector.length);
  if (peak == 0) return out;
  final scale = 127 / peak;
  for (var i = 0; i < out.length; i++) {
    out[i] = (vector[i] * scale).round();
  }
  return out;
}

double _inverseLength(Int8List vector) {
  var sum = 0;
  for (final value in vector) {
    sum += value * value;
  }
  return sum == 0 ? 0 : 1 / math.sqrt(sum);
}

/// All vectors in one contiguous buffer. Passages of a document are adjacent.
class _Matrix {
  _Matrix(this._dimensions) : _data = Int8List(_dimensions * 1024);

  final int _dimensions;
  Int8List _data;
  final _keys = <SemanticKey>[];
  final _slots = <_Slot>[];
  final _inverse = <double>[];

  /// The first row of each document; the others follow it.
  final _first = <SemanticKey, int>{};

  int get length => _keys.length;

  void add(SemanticKey key, _Slot slot, Int8List vector) {
    final offset = _keys.length * _dimensions;
    if (offset + _dimensions > _data.length) {
      _data = Int8List(_data.length * 2)..setAll(0, _data);
    }
    _data.setAll(offset, vector);
    _first.putIfAbsent(key, () => _keys.length);
    _keys.add(key);
    _slots.add(slot);
    _inverse.add(_inverseLength(vector));
  }

  List<SemanticMatch> search(
    Int8List query,
    Set<SemanticKind>? kinds,
    int limit,
  ) {
    final length = _inverseLength(query);
    if (limit <= 0 || length == 0) return const [];
    // One entry per document: the row and score of its best passage.
    final rows = <int>[];
    final scores = <double>[];
    int? document;
    for (var row = 0; row < _keys.length; row++) {
      if (kinds != null && !kinds.contains(_keys[row].kind)) continue;
      final offset = row * _dimensions;
      var dot = 0;
      for (var i = 0; i < _dimensions; i++) {
        dot += query[i] * _data[offset + i];
      }
      final score = dot * _inverse[row] * length;
      if (_slots[row].document != document) {
        document = _slots[row].document;
        rows.add(row);
        scores.add(score);
      } else if (score > scores.last) {
        rows.last = row;
        scores.last = score;
      }
    }
    var picked = List<int>.generate(rows.length, (i) => i);
    if (limit < picked.length) {
      final sorted = Float64List.fromList(scores)..sort();
      final threshold = sorted[sorted.length - limit];
      picked = [
        for (final i in picked)
          if (scores[i] >= threshold) i,
      ];
    }
    picked.sort((a, b) {
      final order = scores[b].compareTo(scores[a]);
      return order == 0 ? rows[a].compareTo(rows[b]) : order;
    });
    return [
      for (final i in picked.take(limit))
        (
          key: _keys[rows[i]],
          passage: _slots[rows[i]].passage,
          score: scores[i],
        ),
    ];
  }

  Iterable<int> _rows(SemanticKey key) sync* {
    final first = _first[key];
    if (first == null) return;
    for (
      var row = first;
      row < _keys.length && _slots[row].document == _slots[first].document;
      row++
    ) {
      yield row;
    }
  }

  void _addRow(Float32List sum, int row) {
    final offset = row * _dimensions;
    final scale = _inverse[row];
    for (var i = 0; i < _dimensions; i++) {
      sum[i] += _data[offset + i] * scale;
    }
  }

  /// Half the lead, half the average of all passages: a thread is about its
  /// subject, but a vague opening is explained by the replies. Null when
  /// nothing of the group is indexed.
  Float32List? _center(SemanticGroup group, [Float32List? lead]) {
    final head = Float32List(_dimensions);
    final body = Float32List(_dimensions);
    if (lead != null) {
      head.setAll(0, lead);
    } else if (group.lead case final key?) {
      if (_first[key] case final row?) _addRow(head, row);
    }
    for (final key in group.members) {
      for (final row in _rows(key)) {
        _addRow(body, row);
      }
    }
    final parts = [_unit(head), _unit(body)].nonNulls.toList();
    if (parts.isEmpty) return null;
    final sum = Float32List.fromList(parts.first);
    for (final part in parts.skip(1)) {
      for (var i = 0; i < sum.length; i++) {
        sum[i] += part[i];
      }
    }
    return _unit(sum);
  }

  List<SemanticMatch> related(
    SemanticGroup seed,
    List<SemanticGroup> groups,
    Float32List? lead,
    int limit,
  ) {
    final target = _center(seed, lead);
    if (target == null || limit <= 0) return const [];
    final known = <SemanticGroup>[];
    final centers = <Float32List>[];
    for (final group in groups) {
      final center = _center(group);
      if (center == null) continue;
      known.add(group);
      centers.add(center);
    }
    final near = [for (final center in centers) _dot(target, center)];
    List<int> best(List<int> of, double Function(int) score, int count) {
      final ranked = [for (final i in of) (i, score(i))]
        ..sort((a, b) {
          final order = b.$2.compareTo(a.$2);
          return order == 0 ? a.$1.compareTo(b.$1) : order;
        });
      return [for (final (i, _) in ranked.take(count)) i];
    }

    // A few vague threads are close to everything. Counting how close a
    // candidate is to its own neighbours keeps them out of every list.
    final everyone = List.generate(centers.length, (i) => i);
    final candidates = best(everyone, (i) => near[i], limit + _spare);
    final crowd = <int, double>{
      for (final i in candidates)
        i: _crowding([
          near[i],
          for (final j in everyone)
            if (j != i) _dot(centers[i], centers[j]),
        ]),
    };
    double corrected(int i) => 2 * near[i] - crowd[i]!;
    return [
      for (final i in best(candidates, corrected, limit))
        _closestPassage(known[i], target, corrected(i)),
    ];
  }

  /// Candidates beyond the limit whose order may still change.
  static const _spare = 40;
  static const _neighbours = 10;

  static double _crowding(List<double> scores) {
    scores.sort((a, b) => b.compareTo(a));
    final top = scores.take(_neighbours);
    return top.fold(0.0, (sum, score) => sum + score) / top.length;
  }

  SemanticMatch _closestPassage(
    SemanticGroup group,
    Float32List target,
    double score,
  ) {
    int? pick;
    var top = double.negativeInfinity;
    for (final key in {?group.lead, ...group.members}) {
      for (final row in _rows(key)) {
        final offset = row * _dimensions;
        var dot = 0.0;
        for (var i = 0; i < _dimensions; i++) {
          dot += target[i] * _data[offset + i];
        }
        dot *= _inverse[row];
        if (dot > top) {
          top = dot;
          pick = row;
        }
      }
    }
    return (key: _keys[pick!], passage: _slots[pick].passage, score: score);
  }
}

double _dot(Float32List a, Float32List b) {
  final lanes = Float32x4List.sublistView(a);
  final others = Float32x4List.sublistView(b);
  var sum = Float32x4.zero();
  for (var i = 0; i < lanes.length; i++) {
    sum += lanes[i] * others[i];
  }
  return sum.x + sum.y + sum.z + sum.w;
}

/// [vector] at length one, or null when it is zero.
Float32List? _unit(Float32List vector) {
  var sum = 0.0;
  for (final value in vector) {
    sum += value * value;
  }
  if (sum == 0) return null;
  final scale = 1 / math.sqrt(sum);
  return Float32List.fromList([for (final value in vector) value * scale]);
}
