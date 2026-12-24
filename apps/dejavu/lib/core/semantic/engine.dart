import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:forum_store/forum_store.dart';
import 'package:onnxruntime_v2/onnxruntime_v2.dart';

import '../ocr/ort.dart';
import 'model.dart';
import 'tokenizer.dart';

typedef SemanticStats = ({Map<SemanticKind, int> counts, int bytes});

/// The model and the vector index behind one asynchronous interface.
abstract interface class SemanticEngine {
  Future<List<SemanticStamp>> outdated(List<SemanticStamp> stamps);
  Future<void> add(List<SemanticDocument> documents);
  Future<int> retain(SemanticKind kind, Set<String> refs);
  Future<SemanticStats> stats();
  Future<List<SemanticMatch>> search(
    String query, {
    Set<SemanticKind>? kinds,
    required int limit,
  });

  /// For each list of sentences, the index of the one closest to [query].
  Future<List<int>> closest(String query, List<List<String>> candidates);
  Future<void> clear();

  /// Releases the model and closes the index. The next call starts again.
  Future<void> close();
}

/// Runs everything in a worker isolate, so neither inference nor the
/// synchronous database can block a frame. The worker stops after [idleAfter]
/// without a call, which returns the model's memory.
class IsolateSemanticEngine implements SemanticEngine {
  IsolateSemanticEngine({
    required this.modelDirectory,
    required this.indexPath,
    this.threads = 2,
    this.idleAfter = const Duration(seconds: 90),
  });

  final String modelDirectory, indexPath;
  final int threads;
  final Duration idleAfter;

  Future<_Worker>? _worker;
  Future<void> _closing = Future.value();
  Timer? _idle;
  int _active = 0;

  Future<T> _call<T>(_Command<T> command) async {
    _idle?.cancel();
    _active++;
    try {
      final starting = _worker ??= _spawn();
      final _Worker worker;
      try {
        worker = await starting;
      } catch (_) {
        if (identical(_worker, starting)) _worker = null;
        rethrow;
      }
      try {
        return await worker.send(command);
      } on SemanticWorkerExit {
        if (identical(_worker, starting)) _worker = null;
        rethrow;
      }
    } finally {
      if (--_active == 0 && _worker != null) {
        _idle?.cancel();
        _idle = Timer(idleAfter, () => unawaited(close()));
      }
    }
  }

  /// Two workers never have the index open at the same time.
  Future<_Worker> _spawn() async {
    await _closing;
    return _Worker.spawn((
      model: modelDirectory,
      index: indexPath,
      threads: threads,
    ));
  }

  @override
  Future<List<SemanticStamp>> outdated(List<SemanticStamp> stamps) =>
      _call(_Outdated(stamps));
  @override
  Future<void> add(List<SemanticDocument> documents) => _call(_Add(documents));
  @override
  Future<int> retain(SemanticKind kind, Set<String> refs) =>
      _call(_Retain(kind, refs));
  @override
  Future<SemanticStats> stats() => _call(const _Stats());
  @override
  Future<List<SemanticMatch>> search(
    String query, {
    Set<SemanticKind>? kinds,
    required int limit,
  }) => _call(_Search(query, kinds, limit));
  @override
  Future<List<int>> closest(String query, List<List<String>> candidates) =>
      _call(_Closest(query, candidates));
  @override
  Future<void> clear() => _call(const _Clear());

  @override
  Future<void> close() async {
    _idle?.cancel();
    final worker = _worker;
    _worker = null;
    if (worker == null) return _closing;
    return _closing = () async {
      try {
        await (await worker).stop();
      } catch (_) {
        // It never started or has already exited.
      }
    }();
  }
}

/// The worker isolate ended before it answered.
class SemanticWorkerExit implements Exception {
  const SemanticWorkerExit(this.reason);
  final String reason;
  @override
  String toString() => '语义搜索线程已退出：$reason';
}

typedef _Setup = ({String model, String index, int threads});

class _Worker {
  _Worker._(this._events);

  static Future<_Worker> spawn(_Setup setup) async {
    final events = ReceivePort();
    final worker = _Worker._(events);
    events.listen(worker._receive);
    try {
      await Isolate.spawn(
        _main,
        (setup, events.sendPort),
        onError: events.sendPort,
        onExit: events.sendPort,
        debugName: 'dejavu-semantic-worker',
      );
      worker._commands = await worker._ready.future;
      return worker;
    } catch (_) {
      events.close();
      rethrow;
    }
  }

  final ReceivePort _events;
  final _ready = Completer<SendPort>();
  final _pending = <int, Completer<Object?>>{};
  final _exited = Completer<void>();
  late final SendPort _commands;
  int _nextId = 0;
  String _reason = '已关闭';

  Future<T> send<T>(_Command<T> command) async {
    if (_exited.isCompleted) throw SemanticWorkerExit(_reason);
    final id = _nextId++;
    final completer = _pending[id] = Completer<Object?>();
    _commands.send((id, command));
    return await completer.future as T;
  }

  Future<void> stop() {
    if (!_exited.isCompleted) _commands.send(null);
    return _exited.future;
  }

  void _receive(Object? event) {
    switch (event) {
      case SendPort():
        _ready.complete(event);
      case _Reply(:final id, :final value, :final error):
        final completer = _pending.remove(id);
        if (error == null) {
          completer?.complete(value);
        } else {
          completer?.completeError(Exception(error));
        }
      case [final Object? error, _]:
        _reason = '$error';
      case null:
        _events.close();
        final exit = SemanticWorkerExit(_reason);
        if (!_ready.isCompleted) _ready.completeError(exit);
        for (final completer in _pending.values) {
          completer.completeError(exit);
        }
        _pending.clear();
        _exited.complete();
    }
  }

  static Future<void> _main((_Setup, SendPort) start) async {
    final (setup, events) = start;
    final commands = ReceivePort();
    final state = _WorkerState(setup);
    events.send(commands.sendPort);
    // Commands run as they arrive. Indexing yields between passages, so a
    // search waits for one inference at most.
    final running = <Future<void>>{};
    await for (final message in commands) {
      if (message is! (int, _Command<Object?>)) break;
      final (id, command) = message;
      late final Future<void> task;
      task = () async {
        try {
          final value = await command.run(state);
          events.send(_Reply(id, value, null));
        } catch (error) {
          // A page can turn out broken long after the file was opened.
          if (SemanticIndexStore.isDamage(error)) state.resetIndex();
          events.send(_Reply(id, null, '$error'));
        }
      }().whenComplete(() => running.remove(task));
      running.add(task);
    }
    state.stopping = true;
    await Future.wait(running.toList());
    commands.close();
    await state.close();
  }
}

class _Reply {
  const _Reply(this.id, this.value, this.error);
  final int id;
  final Object? value;
  final String? error;
}

sealed class _Command<T> {
  const _Command();
  FutureOr<T> run(_WorkerState state);
}

class _Outdated extends _Command<List<SemanticStamp>> {
  const _Outdated(this.stamps);
  final List<SemanticStamp> stamps;
  @override
  List<SemanticStamp> run(_WorkerState state) => state.index.outdated(stamps);
}

class _Retain extends _Command<int> {
  const _Retain(this.kind, this.refs);
  final SemanticKind kind;
  final Set<String> refs;
  @override
  int run(_WorkerState state) => state.index.retain(kind, refs);
}

class _Stats extends _Command<SemanticStats> {
  const _Stats();
  @override
  SemanticStats run(_WorkerState state) =>
      (counts: state.index.counts(), bytes: state.index.bytes);
}

class _Clear extends _Command<void> {
  const _Clear();
  @override
  void run(_WorkerState state) => state.resetIndex();
}

class _Add extends _Command<void> {
  const _Add(this.documents);
  final List<SemanticDocument> documents;
  @override
  Future<void> run(_WorkerState state) async {
    final ready = <SemanticVectors>[];
    for (final document in documents) {
      final vectors = <Float32List>[];
      for (final passage in document.passages) {
        await Future<void>.delayed(Duration.zero);
        // Reported as a failure: these documents are not in the index.
        if (state.stopping) throw StateError('closing');
        vectors.add(state.embed(passage));
      }
      ready.add((key: document.key, stamp: document.stamp, vectors: vectors));
    }
    state.index.putAll(ready);
  }
}

class _Search extends _Command<List<SemanticMatch>> {
  const _Search(this.query, this.kinds, this.limit);
  final String query;
  final Set<SemanticKind>? kinds;
  final int limit;
  @override
  List<SemanticMatch> run(_WorkerState state) =>
      state.index.search(state.query(query), kinds: kinds, limit: limit);
}

class _Closest extends _Command<List<int>> {
  const _Closest(this.query, this.candidates);
  final String query;
  final List<List<String>> candidates;
  @override
  Future<List<int>> run(_WorkerState state) async {
    final turn = ++state.closestTurn;
    final target = state.query(query);
    final picks = <int>[];
    for (final sentences in candidates) {
      var best = 0;
      var top = double.negativeInfinity;
      for (final (i, sentence) in sentences.indexed) {
        await Future<void>.delayed(Duration.zero);
        // A newer request makes this one pointless.
        if (state.stopping || turn != state.closestTurn) return picks;
        final vector = state.embed(sentence);
        var score = 0.0;
        for (var k = 0; k < vector.length; k++) {
          score += vector[k] * target[k];
        }
        if (score > top) {
          top = score;
          best = i;
        }
      }
      picks.add(best);
    }
    return picks;
  }
}

/// Lives in the worker isolate. The model loads on first use: a pass that
/// finds nothing new only opens the index.
class _WorkerState {
  _WorkerState(this.setup);
  final _Setup setup;
  bool stopping = false;

  int closestTurn = 0;

  SemanticIndexStore get index => _index ??= SemanticIndexStore.open(
    setup.index,
    model: semanticModelId,
    dimensions: semanticDimensions,
  );
  SemanticIndexStore? _index;
  SemanticEncoder? _encoder;
  (String, Float32List)? _lastQuery;

  /// Starts again with an empty file, which also works for a broken one.
  void resetIndex() {
    _index?.close();
    _index = null;
    SemanticIndexStore.deleteFiles(setup.index);
  }

  Float32List embed(String text) => (_encoder ??= SemanticEncoder.open(
    setup.model,
    threads: setup.threads,
  )).embed(text);

  Float32List query(String text) {
    final last = _lastQuery;
    if (last != null && last.$1 == text) return last.$2;
    final vector = embed(text);
    _lastQuery = (text, vector);
    return vector;
  }

  Future<void> close() async {
    _index?.close();
    await _encoder?.close();
  }
}

/// Tokenizer and model session. Synchronous, for worker isolates.
class SemanticEncoder {
  SemanticEncoder._(this._tokenizer, this._session, this._options);

  factory SemanticEncoder.open(String directory, {int threads = 2}) {
    final tokenizer = WordPieceTokenizer.parse(
      File('$directory/$semanticVocabularyFile').readAsStringSync(),
    );
    final options = OcrSessionOptions(intraOpThreads: threads);
    try {
      return SemanticEncoder._(
        tokenizer,
        OrtTextEncoder(File('$directory/$semanticWeightsFile'), options),
        options,
      );
    } catch (_) {
      options.release();
      rethrow;
    }
  }

  final WordPieceTokenizer _tokenizer;
  final OrtTextEncoder _session;
  final OcrSessionOptions _options;

  /// The unit vector of [text].
  Float32List embed(String text) {
    final vector = _session.encode(_tokenizer.encode(text), semanticDimensions);
    var sum = 0.0;
    for (final value in vector) {
      sum += value * value;
    }
    if (sum == 0) return vector;
    final scale = 1 / math.sqrt(sum);
    for (var i = 0; i < vector.length; i++) {
      vector[i] *= scale;
    }
    return vector;
  }

  Future<void> close() async {
    await _session.close();
    _options.release();
    OrtEnv.instance.release();
  }
}
