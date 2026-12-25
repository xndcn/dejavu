import 'dart:async';

import 'package:dejavu/core/model_store.dart';
import 'package:dejavu/core/semantic/diagnostics.dart';
import 'package:dejavu/core/semantic/engine.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:forum_store/forum_store.dart';
import 'dart:io';

/// Keeps documents in memory and ranks them by shared characters.
class FakeSemanticEngine implements SemanticEngine {
  final documents = <SemanticKey, SemanticDocument>{};
  final searches = <String>[];

  /// Titles and floors of the threads compared so far.
  final seeds = <(String, SemanticGroup)>[];

  /// Searches wait for this, to look at the page meanwhile.
  Completer<void>? hold;

  /// Kinds listed so far, five per pass.
  int listings = 0;
  int closed = 0, cleared = 0;
  Object? failure;

  /// Called before each write, to hold indexing at a known point.
  Future<void> Function()? beforeAdd;

  /// Times the model was checked. [verifying] stands in for the check.
  int verified = 0;
  Future<void> Function()? verifying;

  @override
  Future<void> verify({SemanticCostSink? onCost}) async {
    verified++;
    await verifying?.call();
    onCost?.call(const SemanticCost(modelLoadMs: 1));
  }

  @override
  Future<SemanticBacklog> outdated(List<SemanticStamp> stamps) async {
    final stale = [
      for (final entry in stamps)
        if (documents[entry.key]?.stamp != entry.stamp) entry,
    ];
    return (
      stale: stale,
      changed: stale.where((e) => documents.containsKey(e.key)).length,
    );
  }

  @override
  Future<void> add(
    List<SemanticDocument> added, {
    SemanticCostSink? onCost,
  }) async {
    await beforeAdd?.call();
    if (failure case final error?) throw error;
    for (final document in added) {
      documents[document.key] = document;
    }
    onCost?.call(SemanticCost(embedMs: 1, passages: added.length));
  }

  @override
  Future<int> retain(SemanticKind kind, Set<String> refs) async {
    listings++;
    final before = documents.length;
    documents.removeWhere((k, _) => k.kind == kind && !refs.contains(k.ref));
    return before - documents.length;
  }

  @override
  Future<SemanticStats> stats() async => (
    counts: {
      for (final kind in SemanticKind.values)
        kind: documents.values
            .where((d) => d.key.kind == kind && d.passages.isNotEmpty)
            .length,
    },
    bytes: documents.length * 512,
  );

  static double _score(String a, String b) =>
      a.split('').toSet().intersection(b.split('').toSet()).length /
      (1 + b.length * .01);

  @override
  Future<List<SemanticMatch>> search(
    String query, {
    Set<SemanticKind>? kinds,
    required int limit,
    SemanticCostSink? onCost,
  }) async {
    searches.add(query);
    await hold?.future;
    if (failure case final error?) throw error;
    final found = <SemanticMatch>[
      for (final document in documents.values)
        if (document.passages.isNotEmpty &&
            (kinds == null || kinds.contains(document.key.kind)))
          (
            key: document.key,
            passage: 0,
            score: _score(query, document.passages.first),
          ),
    ]..sort((a, b) => b.score.compareTo(a.score));
    onCost?.call(const SemanticCost(embedMs: 2, scanMs: 1, passages: 1));
    return found.take(limit).toList();
  }

  @override
  Future<List<SemanticMatch>> related(
    String title,
    SemanticGroup seed,
    List<SemanticGroup> groups, {
    required int limit,
    SemanticCostSink? onCost,
  }) async {
    seeds.add((title, seed));
    await hold?.future;
    if (failure case final error?) throw error;
    final text = [
      title,
      for (final key in seed.members) ...?documents[key]?.passages,
    ].join();
    final found = <SemanticMatch>[
      for (final group in groups)
        if ([
              for (final key in group.members)
                if (documents[key]?.passages.firstOrNull case final passage?)
                  (key: key, passage: 0, score: _score(text, passage)),
            ]
            case final members when members.isNotEmpty)
          members.reduce((a, b) => b.score > a.score ? b : a),
    ]..sort((a, b) => b.score.compareTo(a.score));
    onCost?.call(const SemanticCost(scanMs: 1));
    return found.take(limit).toList();
  }

  @override
  Future<List<int>> closest(
    String query,
    List<List<String>> candidates,
  ) async => [
    for (final sentences in candidates)
      [for (var i = 0; i < sentences.length; i++) i].reduce(
        (a, b) =>
            _score(query, sentences[b]) > _score(query, sentences[a]) ? b : a,
      ),
  ];

  @override
  Future<void> clear() async {
    cleared++;
    documents.clear();
  }

  @override
  Future<SemanticIndexReport> inspect() async {
    Map<SemanticKind, int> count(bool Function(SemanticDocument) test) => {
      for (final kind in SemanticKind.values)
        kind: documents.values
            .where((d) => d.key.kind == kind && test(d))
            .length,
    };
    return (
      identity: 'fake|text0|int8x512',
      documents: count((d) => d.passages.isNotEmpty),
      skipped: count((d) => d.passages.isEmpty),
      vectors: count((d) => d.passages.isNotEmpty),
      longest: 1,
      bytes: documents.length * 512,
      freeBytes: 0,
      loaded: 0,
    );
  }

  @override
  Future<List<SemanticTokens>> tokenize(List<String> texts) async => [
    for (final text in texts) (pieces: text.split(''), unknown: 0, full: false),
  ];

  @override
  Future<void> close() async => closed++;
}

/// A model store without a network or files.
class FakeModelStore extends ModelStore {
  FakeModelStore({this.installed = false}) : super(Directory.systemTemp);
  bool installed;
  Completer<void>? gate;
  Object? failure;

  @override
  Future<bool> present(ModelBundle bundle) async => installed;

  @override
  Future<void> install(
    ModelBundle bundle,
    CancelToken token,
    void Function(double) onProgress,
  ) async {
    onProgress(.42);
    if (gate case final gate?) {
      await Future.any<void>([gate.future, token.whenCancel]);
    }
    if (failure case final error?) throw error;
    if (!token.isCancelled) installed = true;
  }

  @override
  Future<void> remove(ModelBundle bundle) async => installed = false;
}
