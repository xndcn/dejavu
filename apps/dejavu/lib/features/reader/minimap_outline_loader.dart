import 'dart:async';

import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:flutter/foundation.dart';
import 'package:forum_core/forum_core.dart';

import '../../core/deferred_work.dart';
import 'thread_minimap_model.dart';

/// Reads a whole thread's cached floors for the minimap.
typedef MinimapOutlineSource =
    Future<Map<int, List<Post>>> Function(String threadId);

/// Loads every cached floor of the open thread for the minimap, off the
/// reader's critical path.
///
/// The visible page always comes first:
/// 1. [schedule] waits for an idle moment after the page has painted (see
///    [runWhenIdle]), so the full-thread read never queues ahead of the page
///    on the database connection or competes with the route transition.
/// 2. The read itself ([MinimapOutlineSource], normally
///    `ForumRepository.loadCachedThreadOutline`) skips `raw_html` and decodes
///    in a background isolate.
/// 3. Per-floor minimap analysis is warmed into [analysis] in short idle
///    slices ([IdleSlicer]), so the snapshot build that follows only runs
///    the cheap layout pass.
/// 4. [onReady] receives the pages. It is the caller's only state change.
///
/// [urgent] skips the idle wait when the user asks for something that needs
/// the outline now, such as in-thread find.
final class MinimapOutlineLoader {
  MinimapOutlineLoader({
    required MinimapOutlineSource source,
    required this.analysis,
    required this.peekResolvedVideo,
    required this.onReady,
    @visibleForTesting this.idleMaxDelay = const Duration(milliseconds: 1200),
  }) : _source = source;

  final MinimapOutlineSource _source;
  final MinimapAnalysisCache analysis;

  /// Reads cached video metadata at warm time. Zero network I/O.
  final ResolvedVideoMedia? Function(String sourceUrl)? Function()
  peekResolvedVideo;
  final void Function(String threadId, Map<int, List<Post>> pages) onReady;
  final Duration idleMaxDelay;

  String? _threadId;
  int _generation = 0;
  IdleTask? _wait;
  IdleSlicer? _warm;
  bool _loading = false;

  /// The thread whose outline is scheduled, loading or loaded.
  String? get threadId => _threadId;

  /// Whether work for [threadId] is still waiting, reading or warming.
  bool get isBusy =>
      (_wait?.isPending ?? false) || _loading || (_warm?.isRunning ?? false);

  /// Loads [threadId] once the UI is idle. Does nothing when that thread is
  /// already scheduled or loaded.
  void schedule(String threadId) {
    if (_threadId == threadId) return;
    reset();
    _threadId = threadId;
    final generation = _generation;
    _wait = runWhenIdle(
      () => unawaited(_load(threadId, generation)),
      maxDelay: idleMaxDelay,
      debugLabel: 'minimap outline',
    );
  }

  /// Starts loading [threadId] now instead of waiting for an idle moment.
  void urgent(String threadId) {
    schedule(threadId);
    _wait?.runNow();
  }

  Future<void> _load(String threadId, int generation) async {
    _loading = true;
    final Map<int, List<Post>> pages;
    try {
      pages = await _source(threadId);
    } catch (error) {
      // The minimap still shows mounted pages, so a failed overview read
      // is not worth interrupting the reader for.
      debugPrint('minimap outline read failed for $threadId: $error');
      return;
    } finally {
      _loading = false;
    }
    if (generation != _generation || pages.isEmpty) return;
    final posts = <Post>[for (final page in pages.values) ...page];
    final peek = peekResolvedVideo();
    var next = 0;
    _warm = IdleSlicer(
      () {
        next = analysis.warm(posts, peek, start: next);
        return next >= posts.length;
      },
      onDone: () {
        _warm = null;
        if (generation == _generation) onReady(threadId, pages);
      },
      debugLabel: 'minimap warm',
    )..start();
  }

  /// Drops pending work. The next [schedule] starts over.
  void reset() {
    _generation++;
    _threadId = null;
    _wait?.cancel();
    _wait = null;
    _warm?.cancel();
    _warm = null;
  }

  void dispose() => reset();
}
