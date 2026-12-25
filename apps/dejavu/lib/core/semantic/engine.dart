import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:forum_store/forum_store.dart';
import 'package:onnxruntime_v2/onnxruntime_v2.dart';

import '../ocr/ort.dart';
import 'diagnostics.dart';
import 'model.dart';
import 'tokenizer.dart';

typedef SemanticStats = ({Map<SemanticKind, int> counts, int bytes});

/// How the model reads one text. [full] means it filled the whole window, so
/// its end was probably cut off.
typedef SemanticTokens = ({List<String> pieces, int unknown, bool full});

typedef SemanticCostSink = void Function(SemanticCost cost);

/// The model and the vector index behind one asynchronous interface. Calls
/// report their cost once they succeed.
abstract interface class SemanticEngine {
  /// Loads the model and runs it on a short and on a full window, to find out
  /// whether this processor can run it at all.
  Future<void> verify({SemanticCostSink? onCost});
  Future<SemanticBacklog> outdated(List<SemanticStamp> stamps);
  Future<void> add(
    List<SemanticDocument> documents, {
    SemanticCostSink? onCost,
  });
  Future<int> retain(SemanticKind kind, Set<String> refs);
  Future<SemanticStats> stats();
  Future<List<SemanticMatch>> search(
    String query, {
    Set<SemanticKind>? kinds,
    required int limit,
    SemanticCostSink? onCost,
  });

  /// The groups most like [seed]; see [SemanticIndexStore.related]. The model
  /// reads [title] only when the seed's opening post is not indexed.
  Future<List<SemanticMatch>> related(
    String title,
    SemanticGroup seed,
    List<SemanticGroup> groups, {
    required int limit,
    SemanticCostSink? onCost,
  });

  /// For each list of sentences, the index of the one closest to [query].
  Future<List<int>> closest(String query, List<List<String>> candidates);
  Future<void> clear();

  /// Diagnostics for the developer workbench.
  Future<SemanticIndexReport> inspect();
  Future<List<SemanticTokens>> tokenize(List<String> texts);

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

  Future<T> _call<T>(_Command<T> command, [SemanticCostSink? onCost]) async {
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
        return await worker.send(command, onCost);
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
  Future<void> verify({SemanticCostSink? onCost}) =>
      _call(const _Verify(), onCost);
  @override
  Future<SemanticBacklog> outdated(List<SemanticStamp> stamps) =>
      _call(_Outdated(stamps));
  @override
  Future<void> add(
    List<SemanticDocument> documents, {
    SemanticCostSink? onCost,
  }) => _call(_Add(documents), onCost);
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
    SemanticCostSink? onCost,
  }) => _call(_Search(query, kinds, limit), onCost);
  @override
  Future<List<SemanticMatch>> related(
    String title,
    SemanticGroup seed,
    List<SemanticGroup> groups, {
    required int limit,
    SemanticCostSink? onCost,
  }) => _call(_Related(title, seed, groups, limit), onCost);
  @override
  Future<List<int>> closest(String query, List<List<String>> candidates) =>
      _call(_Closest(query, candidates));
  @override
  Future<void> clear() => _call(const _Clear());
  @override
  Future<SemanticIndexReport> inspect() => _call(const _Inspect());
  @override
  Future<List<SemanticTokens>> tokenize(List<String> texts) =>
      _call(_Tokenize(texts));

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

/// The index turned out damaged and was emptied. Everything has to be embedded
/// again.
class SemanticIndexReset implements Exception {
  const SemanticIndexReset(this.reason);
  final String reason;
  @override
  String toString() => '语义搜索索引已损坏并清空：$reason';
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
  final _pending = <int, Completer<(Object?, SemanticCost)>>{};
  final _exited = Completer<void>();
  late final SendPort _commands;
  int _nextId = 0;
  String _reason = '已关闭';

  Future<T> send<T>(_Command<T> command, SemanticCostSink? onCost) async {
    if (_exited.isCompleted) throw SemanticWorkerExit(_reason);
    final id = _nextId++;
    final completer = _pending[id] = Completer<(Object?, SemanticCost)>();
    _commands.send((id, command));
    final (value, cost) = await completer.future;
    onCost?.call(cost);
    return value as T;
  }

  Future<void> stop() {
    if (!_exited.isCompleted) _commands.send(null);
    return _exited.future;
  }

  void _receive(Object? event) {
    switch (event) {
      case SendPort():
        _ready.complete(event);
      case _Reply(:final id, :final value, :final cost, :final error):
        final completer = _pending.remove(id);
        if (error == null) {
          completer?.complete((value, cost));
        } else {
          completer?.completeError(
            event.reset ? SemanticIndexReset(error) : Exception(error),
          );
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
        final meter = _Meter();
        try {
          final value = await command.run(state, meter);
          events.send(_Reply(id, value, meter.cost, null));
        } catch (error) {
          // A page can turn out broken long after the file was opened.
          final damaged = SemanticIndexStore.isDamage(error);
          if (damaged) state.resetIndex();
          events.send(_Reply(id, null, meter.cost, '$error', reset: damaged));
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
  const _Reply(
    this.id,
    this.value,
    this.cost,
    this.error, {
    this.reset = false,
  });
  final int id;
  final Object? value;
  final SemanticCost cost;
  final String? error;
  final bool reset;
}

/// Adds up the cost of one command while others may run in between.
class _Meter {
  SemanticCost cost = const SemanticCost();

  T time<T>(SemanticCost Function(double ms) as, T Function() body) {
    final clock = Stopwatch()..start();
    final value = body();
    cost += as(clock.elapsedMicroseconds / 1000);
    return value;
  }
}

sealed class _Command<T> {
  const _Command();
  FutureOr<T> run(_WorkerState state, _Meter meter);
}

class _Verify extends _Command<void> {
  const _Verify();
  @override
  void run(_WorkerState state, _Meter meter) {
    state.embed('自检', meter);
    state.embed('自检' * state.tokenizer.maxLength, meter);
  }
}

class _Outdated extends _Command<SemanticBacklog> {
  const _Outdated(this.stamps);
  final List<SemanticStamp> stamps;
  @override
  SemanticBacklog run(_WorkerState state, _Meter meter) =>
      state.index.outdated(stamps);
}

class _Retain extends _Command<int> {
  const _Retain(this.kind, this.refs);
  final SemanticKind kind;
  final Set<String> refs;
  @override
  int run(_WorkerState state, _Meter meter) => state.index.retain(kind, refs);
}

class _Stats extends _Command<SemanticStats> {
  const _Stats();
  @override
  SemanticStats run(_WorkerState state, _Meter meter) =>
      (counts: state.index.counts(), bytes: state.index.bytes);
}

class _Clear extends _Command<void> {
  const _Clear();
  @override
  void run(_WorkerState state, _Meter meter) => state.resetIndex();
}

class _Add extends _Command<void> {
  const _Add(this.documents);
  final List<SemanticDocument> documents;
  @override
  Future<void> run(_WorkerState state, _Meter meter) async {
    final ready = <SemanticVectors>[];
    for (final document in documents) {
      final vectors = <Float32List>[];
      for (final passage in document.passages) {
        await Future<void>.delayed(Duration.zero);
        // Reported as a failure: these documents are not in the index.
        if (state.stopping) throw StateError('closing');
        vectors.add(state.embed(passage, meter));
      }
      ready.add((key: document.key, stamp: document.stamp, vectors: vectors));
    }
    final index = state.index;
    meter.time((ms) => SemanticCost(writeMs: ms), () => index.putAll(ready));
  }
}

class _Search extends _Command<List<SemanticMatch>> {
  const _Search(this.query, this.kinds, this.limit);
  final String query;
  final Set<SemanticKind>? kinds;
  final int limit;
  @override
  List<SemanticMatch> run(_WorkerState state, _Meter meter) {
    final target = state.query(query, meter);
    final index = state.loadedIndex(meter);
    return meter.time(
      (ms) => SemanticCost(scanMs: ms),
      () => index.search(target, kinds: kinds, limit: limit),
    );
  }
}

class _Related extends _Command<List<SemanticMatch>> {
  const _Related(this.title, this.seed, this.groups, this.limit);
  final String title;
  final SemanticGroup seed;
  final List<SemanticGroup> groups;
  final int limit;
  @override
  List<SemanticMatch> run(_WorkerState state, _Meter meter) {
    final index = state.loadedIndex(meter);
    final known = seed.lead != null && index.contains(seed.lead!);
    final lead = known || title.trim().isEmpty
        ? null
        : state.embed(title, meter);
    return meter.time(
      (ms) => SemanticCost(scanMs: ms),
      () => index.related(seed, groups, lead: lead, limit: limit),
    );
  }
}

class _Inspect extends _Command<SemanticIndexReport> {
  const _Inspect();
  @override
  SemanticIndexReport run(_WorkerState state, _Meter meter) =>
      state.index.inspect();
}

class _Tokenize extends _Command<List<SemanticTokens>> {
  const _Tokenize(this.texts);
  final List<String> texts;
  @override
  List<SemanticTokens> run(_WorkerState state, _Meter meter) => [
    for (final text in texts)
      if (state.tokenizer.encode(text) case final ids)
        (
          pieces: state.tokenizer.pieces(ids),
          unknown: ids.where((id) => id == state.tokenizer.unknown).length,
          full: ids.length == state.tokenizer.maxLength,
        ),
  ];
}

class _Closest extends _Command<List<int>> {
  const _Closest(this.query, this.candidates);
  final String query;
  final List<List<String>> candidates;
  @override
  Future<List<int>> run(_WorkerState state, _Meter meter) async {
    final turn = ++state.closestTurn;
    final target = state.query(query, meter);
    final picks = <int>[];
    for (final sentences in candidates) {
      var best = 0;
      var top = double.negativeInfinity;
      for (final (i, sentence) in sentences.indexed) {
        await Future<void>.delayed(Duration.zero);
        // A newer request makes this one pointless.
        if (state.stopping || turn != state.closestTurn) return picks;
        final vector = state.embed(sentence, meter);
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

  /// The index with every vector in memory.
  SemanticIndexStore loadedIndex(_Meter meter) {
    final index = this.index;
    if (!index.loaded) {
      meter.time((ms) => SemanticCost(indexLoadMs: ms), index.load);
    }
    return index;
  }

  SemanticEncoder? _encoder;
  (String, Float32List)? _lastQuery;

  /// Starts again with an empty file, which also works for a broken one.
  void resetIndex() {
    _index?.close();
    _index = null;
    SemanticIndexStore.deleteFiles(setup.index);
  }

  late final tokenizer = SemanticEncoder.readTokenizer(setup.model);

  Float32List embed(String text, _Meter meter) {
    final encoder = _encoder ??= meter.time<SemanticEncoder>(
      (ms) => SemanticCost(modelLoadMs: ms),
      () => SemanticEncoder.open(
        setup.model,
        threads: setup.threads,
        tokenizer: tokenizer,
      ),
    );
    var tokens = 0;
    return meter.time(
      (ms) => SemanticCost(
        embedMs: ms,
        passages: 1,
        tokens: tokens,
        truncated: tokens == tokenizer.maxLength ? 1 : 0,
      ),
      () {
        final ids = tokenizer.encode(text);
        tokens = ids.length;
        return encoder.embedTokens(ids);
      },
    );
  }

  Float32List query(String text, _Meter meter) {
    final last = _lastQuery;
    if (last != null && last.$1 == text) return last.$2;
    final vector = embed(text, meter);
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
  SemanticEncoder._(this.tokenizer, this._session, this._options);

  factory SemanticEncoder.open(
    String directory, {
    int threads = 2,
    WordPieceTokenizer? tokenizer,
  }) {
    final options = OcrSessionOptions(intraOpThreads: threads);
    try {
      return SemanticEncoder._(
        tokenizer ?? readTokenizer(directory),
        OrtTextEncoder(File('$directory/$semanticWeightsFile'), options),
        options,
      );
    } catch (_) {
      options.release();
      rethrow;
    }
  }

  static WordPieceTokenizer readTokenizer(String directory) =>
      WordPieceTokenizer.parse(
        File('$directory/$semanticVocabularyFile').readAsStringSync(),
      );

  final WordPieceTokenizer tokenizer;
  final OrtTextEncoder _session;
  final OcrSessionOptions _options;

  /// The unit vector of [text].
  Float32List embed(String text) => embedTokens(tokenizer.encode(text));

  Float32List embedTokens(List<int> ids) {
    final vector = _session.encode(ids, semanticDimensions);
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
