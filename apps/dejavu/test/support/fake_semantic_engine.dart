import 'dart:async';

import 'package:dejavu/core/model_store.dart';
import 'package:dejavu/core/semantic/engine.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:forum_store/forum_store.dart';
import 'dart:io';

/// Keeps documents in memory and ranks them by shared characters.
class FakeSemanticEngine implements SemanticEngine {
  final documents = <SemanticKey, SemanticDocument>{};
  final searches = <String>[];

  /// Searches wait for this, to look at the page meanwhile.
  Completer<void>? hold;

  /// Kinds listed so far, five per pass.
  int listings = 0;
  int closed = 0, cleared = 0;
  Object? failure;

  /// Called before each write, to hold indexing at a known point.
  Future<void> Function()? beforeAdd;

  @override
  Future<List<SemanticStamp>> outdated(List<SemanticStamp> stamps) async => [
    for (final entry in stamps)
      if (documents[entry.key]?.stamp != entry.stamp) entry,
  ];

  @override
  Future<void> add(List<SemanticDocument> added) async {
    await beforeAdd?.call();
    if (failure case final error?) throw error;
    for (final document in added) {
      documents[document.key] = document;
    }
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
