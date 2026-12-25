import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:forum_store/forum_store.dart';

/// Work done by the worker for one call. The rest of the elapsed time went to
/// waiting for the worker, the main database or the isolate boundary.
class SemanticCost {
  const SemanticCost({
    this.modelLoadMs = 0,
    this.indexLoadMs = 0,
    this.embedMs = 0,
    this.scanMs = 0,
    this.writeMs = 0,
    this.passages = 0,
    this.tokens = 0,
    this.truncated = 0,
  });

  /// Starting the tokenizer and the session, only after the worker rested.
  final double modelLoadMs;

  /// Reading every vector into memory, before the first search and again after
  /// a document was replaced or dropped.
  final double indexLoadMs;
  final double embedMs, scanMs, writeMs;

  /// Texts embedded, their tokens, and how many filled the whole window.
  final int passages, tokens, truncated;

  double get totalMs => modelLoadMs + indexLoadMs + embedMs + scanMs + writeMs;

  SemanticCost operator +(SemanticCost other) => SemanticCost(
    modelLoadMs: modelLoadMs + other.modelLoadMs,
    indexLoadMs: indexLoadMs + other.indexLoadMs,
    embedMs: embedMs + other.embedMs,
    scanMs: scanMs + other.scanMs,
    writeMs: writeMs + other.writeMs,
    passages: passages + other.passages,
    tokens: tokens + other.tokens,
    truncated: truncated + other.truncated,
  );

  Map<String, Object> toJson() => {
    'modelLoadMs': _round(modelLoadMs),
    'indexLoadMs': _round(indexLoadMs),
    'embedMs': _round(embedMs),
    'scanMs': _round(scanMs),
    'writeMs': _round(writeMs),
    'passages': passages,
    'tokens': tokens,
    'truncated': truncated,
  };
}

double _round(double value) => (value * 10).roundToDouble() / 10;

/// One search as the reader experienced it. Holds the length of the query,
/// never the query.
class SemanticSearchReport {
  const SemanticSearchReport({
    required this.time,
    required this.queryLength,
    required this.cost,
    this.matchMs = 0,
    this.cardsMs = 0,
    this.matches = 0,
    this.cards = 0,
    this.rounds = 1,
    this.error,
  });

  final DateTime time;
  final int queryLength;
  final SemanticCost cost;

  /// Until the worker answered, and turning matches into cards.
  final double matchMs, cardsMs;
  final int matches, cards;

  /// More than one when a small board needed a deeper look.
  final int rounds;
  final String? error;

  double get wallMs => matchMs + cardsMs;

  /// The same search with the work done before it.
  SemanticSearchReport after(
    SemanticCost cost, {
    required double matchMs,
    required double cardsMs,
  }) => SemanticSearchReport(
    time: time,
    queryLength: queryLength,
    cost: this.cost + cost,
    matchMs: this.matchMs + matchMs,
    cardsMs: this.cardsMs + cardsMs,
    matches: matches,
    cards: cards,
    rounds: rounds,
    error: error,
  );

  /// Time in front of the worker, most often behind an indexing inference.
  double get waitMs {
    final wait = matchMs - cost.totalMs;
    return wait < 0 ? 0 : wait;
  }

  bool get cold => cost.modelLoadMs > 0;

  Map<String, Object> toJson() => {
    'time': time.toUtc().toIso8601String(),
    'queryLength': queryLength,
    'wallMs': _round(wallMs),
    'waitMs': _round(waitMs),
    'cardsMs': _round(cardsMs),
    'matches': matches,
    'cards': cards,
    'rounds': rounds,
    'cost': cost.toJson(),
    'error': ?error,
  };
}

enum SemanticPassOutcome {
  complete('完成'),
  stopped('中止'),
  waiting('等待充电'),
  failed('失败');

  const SemanticPassOutcome(this.label);
  final String label;
}

/// Documents a pass has to embed: not in the index yet, or different there.
typedef SemanticStaleCount = ({int added, int changed});

/// One reconciliation of the index with the main database.
class SemanticPassReport {
  const SemanticPassReport({
    required this.time,
    required this.outcome,
    this.wallMs = 0,
    this.listMs = 0,
    this.readMs = 0,
    this.restMs = 0,
    this.listed = 0,
    this.removed = 0,
    this.done = 0,
    this.stale = const {},
    this.cost = const SemanticCost(),
    this.error,
  });

  final DateTime time;
  final SemanticPassOutcome outcome;

  /// [listMs] compares fingerprints, [readMs] loads text from the main
  /// database, [restMs] is the time left to the rest of the phone.
  final double wallMs, listMs, readMs, restMs;
  final int listed, removed, done;

  final Map<SemanticKind, SemanticStaleCount> stale;
  final SemanticCost cost;
  final String? error;

  int get staleTotal =>
      stale.values.fold(0, (sum, count) => sum + count.added + count.changed);
  bool get failed => outcome == SemanticPassOutcome.failed;

  SemanticPassReport copyWith({
    SemanticPassOutcome? outcome,
    double? wallMs,
    double? listMs,
    double? readMs,
    double? restMs,
    int? listed,
    int? removed,
    int? done,
    Map<SemanticKind, SemanticStaleCount>? stale,
    SemanticCost? cost,
    String? error,
  }) => SemanticPassReport(
    time: time,
    outcome: outcome ?? this.outcome,
    wallMs: wallMs ?? this.wallMs,
    listMs: listMs ?? this.listMs,
    readMs: readMs ?? this.readMs,
    restMs: restMs ?? this.restMs,
    listed: listed ?? this.listed,
    removed: removed ?? this.removed,
    done: done ?? this.done,
    stale: stale ?? this.stale,
    cost: cost ?? this.cost,
    error: error ?? this.error,
  );

  Map<String, Object> toJson() => {
    'time': time.toUtc().toIso8601String(),
    'outcome': outcome.name,
    'wallMs': _round(wallMs),
    'listMs': _round(listMs),
    'readMs': _round(readMs),
    'restMs': _round(restMs),
    'listed': listed,
    'removed': removed,
    'done': done,
    'stale': {
      for (final MapEntry(:key, value: (:added, :changed)) in stale.entries)
        key.name: {'added': added, 'changed': changed},
    },
    'cost': cost.toJson(),
    'error': ?error,
  };
}

/// The last searches and passes of this session, for the developer workbench
/// and the exported bundle. Counts and timings only.
class SemanticDiagnosticsLog extends ChangeNotifier {
  static const capacity = 30;
  final _searches = ListQueue<SemanticSearchReport>();
  final _passes = ListQueue<SemanticPassReport>();
  bool _disposed = false;

  /// Newest first.
  List<SemanticSearchReport> get searches => _searches.toList();
  List<SemanticPassReport> get passes => _passes.toList();

  void recordSearch(SemanticSearchReport report) => _add(_searches, report);
  void recordPass(SemanticPassReport report) => _add(_passes, report);

  void _add<T>(ListQueue<T> into, T report) {
    // Work in progress when the service closes still reports its end.
    if (_disposed) return;
    into.addFirst(report);
    if (into.length > capacity) into.removeLast();
    notifyListeners();
  }

  void clear() {
    _searches.clear();
    _passes.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Map<String, Object> toJson() => {
    'searches': [for (final report in _searches) report.toJson()],
    'passes': [for (final report in _passes) report.toJson()],
  };
}
