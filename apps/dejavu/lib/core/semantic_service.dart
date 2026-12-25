import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forum_store/forum_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'deferred_work.dart';
import 'inference_crash_guard.dart';
import 'model_store.dart';
import 'power_state.dart';
import 'process_exit.dart';
import 'providers.dart';
import 'semantic/diagnostics.dart';
import 'semantic/engine.dart';
import 'semantic/explain.dart';
import 'semantic/model.dart';
import 'semantic/seed.dart';

final semanticServiceProvider = Provider<SemanticService>((ref) {
  final deps = ref.watch(appDependenciesProvider);
  final root = deps.supportDirPath;
  final service = SemanticService(
    deps.prefs,
    corpus: SemanticCorpus(deps.database, deps.adapter.siteId),
    models: root == null ? null : ModelStore(Directory('$root/semantic-v1')),
  );
  // Android may freeze the process at any moment once it is hidden.
  final lifecycle = Platform.isAndroid
      ? AppLifecycleListener(
          onHide: () => service.foreground = false,
          onShow: () => service.foreground = true,
        )
      : null;
  ref.onDispose(() {
    lifecycle?.dispose();
    service.dispose();
  });
  return service;
});

/// What a status line should say about semantic search.
enum SemanticPhase {
  off,
  downloading,
  indexing,
  paused,
  waiting,
  failed,
  ready,
}

/// Downloads the embedding model, keeps the vector index in step with the
/// local database and answers similarity searches.
class SemanticService extends ChangeNotifier {
  SemanticService(
    this._prefs, {
    required this.corpus,
    ModelStore? models,
    SemanticEngine? engine,
    Future<bool> Function() charging = deviceCharging,
    ProcessExitLookup previousExit = previousProcessExit,
    this.startDelay = const Duration(seconds: 6),
    this.settleDelay = const Duration(seconds: 10),
    this.powerCheckInterval = const Duration(minutes: 3),
    this.passInterval = const Duration(minutes: 3),
  }) : _models = models,
       _charging = charging,
       _guard = InferenceCrashGuard(_prefs, 'semantic', exit: previousExit) {
    _enabled = _prefs.getBool(_enabledKey) ?? false;
    _paused = _prefs.getBool(_pausedKey) ?? false;
    _onlyCharging = _prefs.getBool(_chargingKey) ?? false;
    // A stored switch, even an off one, means the reader already decided.
    _guidePromptSeen =
        (_prefs.getBool(_guidePromptSeenKey) ?? false) ||
        _prefs.containsKey(_enabledKey);
    _engine =
        engine ??
        (models == null
            ? null
            : IsolateSemanticEngine(
                modelDirectory: models.directory(semanticModel).path,
                indexPath: _indexPath!,
              ));
    initialized = _init();
  }

  static const _enabledKey = 'semantic.enabled';
  static const _pausedKey = 'semantic.paused';
  static const _chargingKey = 'semantic.onlyCharging';
  static const _guidePromptSeenKey = 'semantic.guidePromptSeen';

  /// Documents per round trip. Small enough that a pause takes effect at once.
  static const _batch = 8;
  static const _sentenceCards = 8;

  /// Floors of the thread on screen embedded at once before comparing it.
  static const _seedFloors = 40;
  static const _notifyInterval = Duration(milliseconds: 250);

  /// Notes and titles are few and personal, so they become searchable first.
  static const _order = [
    SemanticKind.note,
    SemanticKind.favorite,
    SemanticKind.ai,
    SemanticKind.post,
    SemanticKind.image,
  ];

  final SharedPreferences _prefs;
  final SemanticCorpus corpus;
  final ModelStore? _models;
  final Future<bool> Function() _charging;
  final Duration startDelay, settleDelay, powerCheckInterval;

  /// Least time between a complete pass and the next. Reading rewrites cached
  /// rows all the time, and every pass lists the whole library. A search does
  /// not wait for it.
  final Duration passInterval;
  final InferenceCrashGuard _guard;
  late final SemanticEngine? _engine;
  late final Future<void> initialized;

  /// Counts and timings of this session, for the developer workbench.
  final diagnostics = SemanticDiagnosticsLog();

  StreamSubscription<Object?>? _changes;
  Timer? _timer;
  IdleTask? _idle;
  CancelToken? _download;
  Future<void>? _pass, _removal;
  Stopwatch? _sincePass;

  /// The delay asked for while a pass was still ending.
  Duration? _next;
  int _run = 0;
  bool _disposed = false,
      _ready = false,
      _installed = false,
      _again = false,
      _foreground = true,
      _waiting = false,
      _failed = false,
      _dirty = false,
          // No pass has counted the work since launch, enabling or clearing.
          _unsurveyed =
          false,
      _statsKnown = false;
  late bool _enabled, _paused, _onlyCharging, _guidePromptSeen;
  double _downloadProgress = 0;
  int _total = 0, _remaining = 0, _bytes = 0;
  Map<SemanticKind, int> _counts = const {};
  String? _error;

  String? get _indexPath =>
      _models == null ? null : '${_models.root.path}/index.sqlite';

  bool get ready => _ready;
  bool get installed => _installed;
  bool get enabled => _enabled && _installed;
  bool get downloading => _download != null;
  double get downloadProgress => _downloadProgress;
  bool get paused => _paused;
  bool get onlyCharging => _onlyCharging;
  String? get error => _error;

  /// Whether the first-run guide should introduce semantic search. False until
  /// the model on disk was looked for, so the navigation dot never flashes.
  bool get shouldShowGuidePrompt =>
      _ready && !_guidePromptSeen && !_installed && _models != null;

  Future<void> markGuidePromptSeen() async {
    if (_disposed || _guidePromptSeen) return;
    _guidePromptSeen = true;
    _notify();
    await _save({_guidePromptSeenKey: true});
  }

  /// Floors in the local cache, or null when they cannot be counted. Only the
  /// guide uses it, and it reads as well without the number.
  Future<int?> cachedFloors() async {
    try {
      return await corpus.cachedFloors();
    } on Exception {
      return null;
    }
  }

  int get modelBytes => semanticModel.bytes;
  int get indexBytes => _bytes;
  Map<SemanticKind, int> get counts => _counts;

  /// False until the first pass after launch has opened the index.
  bool get statsKnown => _statsKnown;

  /// Documents examined and still to do in the current or last pass.
  int get total => _total;
  int get remaining => _remaining;
  double get progress => _total == 0 ? 0 : (_total - _remaining) / _total;

  SemanticPhase get phase => switch (this) {
    _ when downloading => SemanticPhase.downloading,
    _ when !enabled => SemanticPhase.off,
    // While paused nothing is counted, so nothing can be called complete.
    _ when _paused => SemanticPhase.paused,
    _ when _failed => SemanticPhase.failed,
    _ when _remaining == 0 && !_unsurveyed => SemanticPhase.ready,
    _ when _waiting => SemanticPhase.waiting,
    _ => SemanticPhase.indexing,
  };

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _init() async {
    // Before the model is looked for: until then nothing can reach it.
    try {
      if (await _guard.crashed()) {
        // The switch first: without the marker a stored "on" would try again.
        if (_enabled) {
          _enabled = false;
          _error = '上次运行模型时应用意外退出，已自动关闭，可重新开启重试';
          await _save({_enabledKey: false});
        }
        await _guard.clear();
      }
    } on Exception {
      // The marker stays, so the next launch looks at it again.
    }
    try {
      _installed = await _models?.present(semanticModel) ?? false;
      if (_enabled && !_installed && _models != null) {
        _error = '模型文件缺失，请重新下载';
      }
    } on FileSystemException {
      _error = '读取模型失败，请重新下载';
    }
    if (_disposed) return;
    _ready = true;
    _unsurveyed = enabled;
    if (enabled) _start(startDelay);
    _notify();
  }

  /// Switching off closes the worker; another call would start it again.
  SemanticEngine get _open => enabled ? _engine! : throw StateError('语义搜索未启用');

  /// The engine, once its model is known to run on this device. The check and
  /// not the real work is guarded, so that the reader closing the app is
  /// mistaken for a crash as rarely as possible.
  Future<SemanticEngine> _model([SemanticCostSink? onCost]) async {
    if (!_guard.trusts(semanticModelId)) {
      await _guard.run(semanticModelId, () => _open.verify(onCost: onCost));
    }
    return _open;
  }

  /// Indexes [documents], and starts the model only if they have any text.
  Future<void> _add(
    List<SemanticDocument> documents,
    SemanticCostSink onCost,
  ) async {
    var checking = const SemanticCost();
    final engine = documents.any((d) => d.passages.isNotEmpty)
        ? await _model((cost) => checking += cost)
        : _open;
    await engine.add(documents, onCost: (cost) => onCost(checking + cost));
  }

  // Settings -----------------------------------------------------------------

  /// Turns the feature on, downloading the model first when needed.
  Future<void> enable() async {
    await initialized;
    await _removal;
    final models = _models;
    if (_disposed || downloading) return;
    unawaited(markGuidePromptSeen());
    if (models == null) {
      _error = '本机存储目录不可用';
      return _notify();
    }
    _error = null;
    if (!_installed) {
      final token = _download = CancelToken();
      _downloadProgress = 0;
      _notify();
      try {
        await models.install(semanticModel, token, (value) {
          if (value - _downloadProgress < .005 && value < 1) return;
          _downloadProgress = value;
          _notify();
        });
        _installed = !token.isCancelled;
      } catch (_) {
        if (!token.isCancelled) _error = '下载或校验失败，请检查网络和可用空间后重试';
      } finally {
        _download = null;
      }
      if (_disposed) return;
      if (!_installed) return _notify();
    }
    _enabled = true;
    _paused = false;
    _unsurveyed = true;
    _start(Duration.zero);
    _notify();
    await _save({_enabledKey: true, _pausedKey: false});
  }

  void cancelDownload() => _download?.cancel();

  /// Stops all work but keeps the model and the index.
  Future<void> disable() async {
    await initialized;
    cancelDownload();
    unawaited(markGuidePromptSeen());
    _enabled = false;
    _error = null;
    _failed = false;
    _stop();
    _notify();
    await _save({_enabledKey: false});
    await _pass;
    if (!_enabled) await _engine?.close();
  }

  /// Turns the feature off and deletes everything it stored.
  Future<void> remove() =>
      _removal ??= _remove().whenComplete(() => _removal = null);

  Future<void> _remove() async {
    await initialized;
    // Turning it on again from here is a new installation, after this ends.
    _installed = false;
    await disable();
    try {
      await _models?.remove(semanticModel);
      if (_indexPath case final path?) SemanticIndexStore.deleteFiles(path);
      _counts = const {};
      _total = _remaining = _bytes = 0;
    } on FileSystemException {
      _error = '未能完全移除，请重试';
      _installed = await _models?.present(semanticModel) ?? false;
    }
    _notify();
  }

  Future<void> setPaused(bool value) async {
    if (_paused == value) return;
    _paused = value;
    value ? _stop(listen: true) : _start(Duration.zero);
    _notify();
    await _save({_pausedKey: value});
  }

  /// Runs again after a failed pass.
  void retry() {
    if (!_failed) return;
    _unsurveyed = true;
    _start(Duration.zero);
    _notify();
  }

  Future<void> setOnlyCharging(bool value) async {
    if (_onlyCharging == value) return;
    _onlyCharging = value;
    if (enabled && !_paused) _start(Duration.zero);
    _notify();
    await _save({_chargingKey: value});
  }

  /// Discards every vector and embeds the whole library again.
  Future<void> rebuild() async {
    if (!enabled) return;
    _stop(listen: true);
    await _pass;
    try {
      await _engine!.clear();
      _counts = const {};
      _total = _remaining = 0;
      _unsurveyed = true;
      _error = null;
    } catch (_) {
      _error = '未能清空索引，请重试';
    }
    _start(Duration.zero);
    _notify();
  }

  Future<void> _save(Map<String, bool> values) async {
    for (final MapEntry(:key, :value) in values.entries) {
      if (await _prefs.setBool(key, value)) continue;
      _error = '未能保存设置';
      _notify();
    }
  }

  set foreground(bool value) {
    if (_foreground == value) return;
    _foreground = value;
    if (!enabled || _paused) return;
    value ? _start(startDelay) : _stop(listen: true);
  }

  // Indexing -----------------------------------------------------------------

  /// Listens for changes and schedules a pass after [delay].
  void _start(Duration delay) {
    if (_disposed || !enabled) return;
    if (_failed) _error = null;
    _failed = false;
    _changes ??= corpus.db
        .tableUpdates()
        .where((all) => all.any((e) => SemanticCorpus.tables.contains(e.table)))
        .listen((_) => _changed());
    _schedule(delay);
  }

  void _changed() {
    _dirty = true;
    if (_pass != null) {
      _again = true;
      return;
    }
    final since = _sincePass?.elapsed;
    final rest = since == null ? Duration.zero : passInterval - since;
    _schedule(rest > settleDelay ? rest : settleDelay);
  }

  void _stop({bool listen = false}) {
    _run++;
    _again = false;
    _next = null;
    _waiting = false;
    _timer?.cancel();
    _timer = null;
    _idle?.cancel();
    if (listen) return;
    unawaited(_changes?.cancel());
    _changes = null;
  }

  bool get _allowed => !_disposed && enabled && !_paused && _foreground;

  /// The first change in a burst sets the time. Later ones do not push it
  /// back, so continuous reading cannot postpone indexing for ever.
  void _schedule(Duration delay) {
    if (!_allowed) return;
    if (_pass != null) {
      if (_next case final next? when next <= delay) return;
      _next = delay;
      return;
    }
    if (_timer != null && delay > Duration.zero) return;
    _timer?.cancel();
    _timer = Timer(delay, () {
      _timer = null;
      _idle = runWhenIdle(() {
        if (!_allowed || _pass != null) return;
        final pass = _pass = _index(++_run);
        unawaited(
          pass.whenComplete(() {
            _pass = null;
            final again = _again, next = _next;
            _again = false;
            _next = null;
            // Resuming, enabling or searching does not wait like a change.
            if (next != null) {
              _schedule(next);
            } else if (again) {
              _changed();
            }
            _notify();
          }),
        );
      }, debugLabel: 'semantic index');
    });
  }

  /// One complete reconciliation. Listing 50,000 posts takes about half a
  /// second in the database isolate, in short queries, so there is no separate
  /// incremental path that could miss an edit, a rename or an eviction.
  Future<void> _index(int run) async {
    final wall = Stopwatch()..start();
    var report = SemanticPassReport(
      time: DateTime.now(),
      outcome: SemanticPassOutcome.stopped,
    );
    try {
      await _reconcile(run, (update) => report = update(report));
    } catch (error) {
      report = report.copyWith(
        outcome: SemanticPassOutcome.failed,
        error: '$error',
      );
      if (run != _run || !_allowed) return;
      _error = '整理中断，请检查可用空间后重试';
      _failed = true;
      _sincePass = null;
    } finally {
      // Waiting for a charger repeats every few minutes and does nothing.
      if (report.listed > 0 || report.failed) {
        diagnostics.recordPass(
          report.copyWith(wallMs: wall.elapsedMicroseconds / 1000),
        );
      }
    }
  }

  Future<void> _reconcile(
    int run,
    void Function(SemanticPassReport Function(SemanticPassReport)) note,
  ) async {
    bool current() => run == _run && _allowed;
    final engine = _engine!;
    // Still without a charger: do not even list the library.
    if (_waiting && !await _powered(current)) return;
    _dirty = false;
    final clock = Stopwatch()..start();
    double lap() {
      final elapsed = clock.elapsedMicroseconds / 1000;
      clock.reset();
      return elapsed;
    }

    final stale = <SemanticStamp>[];
    var total = 0;
    for (final kind in _order) {
      final refs = <String>{};
      final before = stale.length;
      var changed = 0;
      await for (final page in corpus.stamps(kind)) {
        if (!current()) return;
        refs.addAll([for (final entry in page) entry.key.ref]);
        final found = await engine.outdated(page);
        stale.addAll(found.stale);
        changed += found.changed;
      }
      if (!current()) return;
      final removed = await engine.retain(kind, refs);
      total += refs.length;
      note(
        (report) => report.copyWith(
          listMs: report.listMs + lap(),
          listed: total,
          removed: report.removed + removed,
          stale: {
            ...report.stale,
            if (stale.length > before)
              kind: (added: stale.length - before - changed, changed: changed),
          },
        ),
      );
    }
    _total = total;
    _remaining = stale.length;
    _unsurveyed = false;
    if (stale.isEmpty) _waiting = false;
    await _refreshStats();
    _notify();

    final sinceNotice = Stopwatch()..start();
    for (var at = 0; at < stale.length; at += _batch) {
      if (!current()) return;
      if (!await _powered(current)) {
        if (_waiting) {
          note((r) => r.copyWith(outcome: SemanticPassOutcome.waiting));
        }
        return;
      }
      final end = (at + _batch).clamp(0, stale.length);
      final batch = Stopwatch()..start();
      lap();
      final documents = await corpus.documents(stale.sublist(at, end));
      final readMs = lap();
      if (!current()) return;
      await _add(
        documents,
        (cost) => note(
          (r) => r.copyWith(
            readMs: r.readMs + readMs,
            cost: r.cost + cost,
            done: end,
          ),
        ),
      );
      if (!current()) return;
      _remaining = stale.length - end;
      if (sinceNotice.elapsed > _notifyInterval) {
        sinceNotice.reset();
        await _refreshStats();
        _notify();
      }
      // Leave half of the time to the rest of the phone.
      if (Platform.isAndroid) {
        lap();
        await Future<void>.delayed(batch.elapsed);
        note((r) => r.copyWith(restMs: r.restMs + lap()));
      }
    }
    if (stale.isNotEmpty) await _refreshStats();
    _error = null;
    _failed = false;
    _sincePass = Stopwatch()..start();
    note((r) => r.copyWith(outcome: SemanticPassOutcome.complete));
  }

  Future<void> _refreshStats() async {
    final stats = await _engine!.stats();
    _counts = stats.counts;
    _bytes = stats.bytes;
    _statsKnown = true;
  }

  Future<bool> _powered(bool Function() current) async {
    final charged = !_onlyCharging || await _charging();
    if (!current()) return false;
    if (_waiting == charged) {
      _waiting = !charged;
      _notify();
    }
    if (!charged) {
      _again = false;
      _next = null;
      _timer?.cancel();
      _timer = Timer(powerCheckInterval, () {
        _timer = null;
        _schedule(Duration.zero);
      });
    }
    return charged;
  }

  // Search -------------------------------------------------------------------

  /// Items closest in meaning to [query]. [literal] hits are left out.
  Future<List<SemanticHit>> search(
    String query, {
    LocalSearchCategory category = LocalSearchCategory.all,
    Set<String>? boardIds,
    Iterable<UnifiedLocalHit> literal = const [],
    int limit = 20,
  }) async {
    if (!enabled || query.trim().isEmpty) return const [];
    return _recorded(
      query.trim().runes.length,
      () => measureSearch(
        query,
        category: category,
        boardIds: boardIds,
        literal: literal,
        limit: limit,
      ),
    );
  }

  Future<T> _recorded<T>(
    int queryLength,
    Future<(T, SemanticSearchReport)> Function() run,
  ) async {
    if (_dirty) _schedule(Duration.zero);
    final time = DateTime.now();
    try {
      final (value, report) = await run();
      diagnostics.recordSearch(report);
      return value;
    } catch (error) {
      diagnostics.recordSearch(
        SemanticSearchReport(
          time: time,
          queryLength: queryLength,
          cost: const SemanticCost(),
          error: '$error',
        ),
      );
      if (error is SemanticIndexReset) _startOver();
      rethrow;
    }
  }

  /// The index was found damaged and is empty now.
  void _startOver() {
    _counts = const {};
    _total = _remaining = 0;
    _unsurveyed = true;
    _start(Duration.zero);
    _notify();
  }

  /// [search] with its timings, which are returned instead of recorded.
  Future<(List<SemanticHit>, SemanticSearchReport)> measureSearch(
    String query, {
    LocalSearchCategory category = LocalSearchCategory.all,
    Set<String>? boardIds,
    Iterable<UnifiedLocalHit> literal = const [],
    String? excludeThread,
    int limit = 20,
  }) async {
    // A benchmark can outlast the switch; do not start the model again.
    if (!enabled) throw StateError('语义搜索未启用');
    final text = query.trim();
    return _measure(
      text,
      (window, onCost) async => (await _model(onCost)).search(
        text,
        kinds: semanticKindsFor(category),
        limit: window,
        onCost: onCost,
      ),
      window: semanticMatchWindow,
      boardIds: boardIds,
      literal: literal,
      excludeThread: excludeThread,
      limit: limit,
    );
  }

  /// Ranks with [rank] and turns the best matches into cards.
  Future<(List<SemanticHit>, SemanticSearchReport)> _measure(
    String text,
    Future<List<SemanticMatch>> Function(int window, SemanticCostSink) rank, {
    required int window,
    required Set<String>? boardIds,
    required int limit,
    Iterable<UnifiedLocalHit> literal = const [],
    String? excludeThread,
  }) async {
    final time = DateTime.now();
    var cost = const SemanticCost();
    var matchMs = 0.0, cardsMs = 0.0;
    // Boards are unknown to the index. When few of the best matches belong to
    // the chosen ones, look further down before giving up.
    for (var round = 1; ; window *= 8, round++) {
      final clock = Stopwatch()..start();
      final matches = await rank(window, (more) => cost += more);
      matchMs += clock.elapsedMicroseconds / 1000;
      clock.reset();
      final cards = await semanticCards(
        corpus,
        matches,
        limit: limit,
        boardIds: boardIds,
        literal: literal,
        excludeThread: excludeThread,
      );
      cardsMs += clock.elapsedMicroseconds / 1000;
      if (cards.length < limit && matches.length == window) continue;
      return (
        cards,
        SemanticSearchReport(
          time: time,
          queryLength: text.runes.length,
          cost: cost,
          matchMs: matchMs,
          cardsMs: cardsMs,
          matches: matches.length,
          cards: cards.length,
          rounds: round,
        ),
      );
    }
  }

  /// Items most like [seed], none of them from its own thread.
  Future<SemanticRelated> related(
    SemanticSeed seed, {
    LocalSearchCategory category = LocalSearchCategory.all,
    Set<String>? boardIds,
    int limit = 20,
  }) async {
    if (!enabled) {
      return (cards: const <SemanticHit>[], text: '', wholeThread: false);
    }
    final text = switch (seed) {
      TextSeed(:final text) => text.trim(),
      FloorSeed(:final postId) => await corpus.floor(postId),
      ThreadSeed() => null,
    };
    if (text != null) {
      final cards = await _recorded(
        text.runes.length,
        () => measureSearch(
          text,
          category: category,
          boardIds: boardIds,
          excludeThread: seed.threadId,
          limit: limit,
        ),
      );
      return (cards: cards, text: text, wholeThread: false);
    }
    final SemanticThread thread =
        await corpus.thread(seed.threadId) ??
        (
          title: seed.title,
          text: seed.title,
          group: (lead: null, members: const []),
          stamps: const [],
        );
    final cards = await _recorded(
      thread.text.runes.length,
      () => _measureThread(
        seed.threadId,
        thread,
        category: category,
        boardIds: boardIds,
        limit: limit,
      ),
    );
    return (cards: cards, text: thread.text, wholeThread: seed is FloorSeed);
  }

  Future<(List<SemanticHit>, SemanticSearchReport)> _measureThread(
    String threadId,
    SemanticThread thread, {
    required LocalSearchCategory category,
    required Set<String>? boardIds,
    required int limit,
  }) async {
    var indexing = const SemanticCost();
    final clock = Stopwatch()..start();
    // The thread on screen was cached moments ago, and the next pass may be
    // minutes away.
    final missing = (await _open.outdated(thread.stamps)).stale;
    if (missing.isNotEmpty) {
      final documents = await corpus.documents(
        missing.take(_seedFloors).toList(),
      );
      await _add(documents, (cost) => indexing += cost);
    }
    final indexMs = clock.elapsedMicroseconds / 1000;
    clock.reset();
    final groups = await _groups(category, boardIds, except: threadId);
    final readMs = clock.elapsedMicroseconds / 1000;
    final (cards, report) = await _measure(
      thread.text,
      (window, onCost) async => (await _model(onCost)).related(
        thread.title,
        thread.group,
        groups,
        limit: window,
        onCost: onCost,
      ),
      // One match per thread already, so few of them are dropped.
      window: limit * 2,
      boardIds: boardIds,
      excludeThread: threadId,
      limit: limit,
    );
    return (cards, report.after(indexing, matchMs: indexMs, cardsMs: readMs));
  }

  /// Threads, and every other document as a group of its own. Recognised
  /// image text belongs to a thread but often says something else, so it does
  /// not take part.
  Future<List<SemanticGroup>> _groups(
    LocalSearchCategory category,
    Set<String>? boardIds, {
    required String except,
  }) async {
    final kinds = semanticKindsFor(category) ?? SemanticKind.values.toSet();
    final threads = kinds.contains(SemanticKind.post)
        ? await corpus.threads(boardIds: boardIds)
        : const <String, SemanticGroup>{};
    return [
      for (final MapEntry(:key, :value) in threads.entries)
        if (key != except) value,
      for (final kind in kinds)
        if (kind != SemanticKind.post && kind != SemanticKind.image)
          await for (final page in corpus.stamps(kind))
            for (final entry in page)
              // A favorite with cached floors is there as a thread already.
              if (kind != SemanticKind.favorite ||
                  !threads.containsKey(entry.key.ref))
                (lead: entry.key, members: [entry.key]),
    ];
  }

  /// The sentence closest to [query] for the leading [cards], by hit id.
  /// Slower than the search itself, so callers show the cards first.
  Future<Map<String, String>> closestSentences(
    String query,
    List<SemanticHit> cards,
  ) async {
    final candidates = {
      for (final card in cards.take(_sentenceCards))
        if (semanticSentences(card.passage) case final sentences
            when sentences.length > 1)
          card.hit.id: sentences,
    };
    if (!enabled || candidates.isEmpty) return const {};
    final engine = await _model();
    final picks = await engine.closest(
      query.trim(),
      candidates.values.toList(),
    );
    return {
      for (final (i, MapEntry(:key, :value)) in candidates.entries.indexed)
        if (i < picks.length) key: value[picks[i]],
    };
  }

  // Developer workbench ------------------------------------------------------

  /// Null while the feature is off, so that looking never creates an index.
  Future<SemanticIndexReport?> inspectIndex() async =>
      enabled ? _engine!.inspect() : null;

  /// The model files, once installed.
  Directory? get modelDirectory =>
      _installed ? _models?.directory(semanticModel) : null;

  /// Drops the model and the vectors from memory. The next search is a cold
  /// start. A running pass stops first and continues shortly afterwards.
  Future<void> releaseWorker() async {
    final pass = _pass;
    if (pass != null) _stop(listen: true);
    await pass;
    await _engine?.close();
    if (pass != null) _start(settleDelay);
  }

  /// Compares the whole library with the index now instead of after
  /// [passInterval], also after a failure.
  void reconcileNow() {
    _start(Duration.zero);
    _notify();
  }

  Future<SemanticExplanation> explain(
    String query, {
    Set<String>? boardIds,
    String? postId,
    int limit = 20,
  }) async {
    return explainSemanticSearch(
      await _model(),
      corpus,
      query,
      boardIds: boardIds,
      postId: postId,
      limit: limit,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    diagnostics.dispose();
    cancelDownload();
    _stop();
    unawaited(_engine?.close());
    _models?.close();
    super.dispose();
  }
}
