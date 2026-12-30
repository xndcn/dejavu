import 'dart:async';
import 'dart:collection';
import 'dart:math';

import 'package:forum_core/forum_core.dart';

typedef SchedulerSnapshot = ({
  int activeCount,
  int maxConcurrent,
  int userQueueLength,
  int prefetchQueueLength,
  int rateLimitBackoffCount,
  DateTime? lastLaunchAt,
});

enum RequestPriority { user, prefetch }

final class RequestCancelledException implements Exception {
  const RequestCancelledException([this.scope]);

  final String? scope;

  @override
  String toString() => scope == null
      ? 'RequestCancelledException'
      : 'RequestCancelledException(scope: $scope)';
}

/// Lets a coalesced request raise its queued prefetch task to user priority.
///
/// A running task is never pre-empted. Promotion only moves a task that is
/// still waiting in the prefetch queue to the tail of the user queue.
final class RequestPromotion {
  void Function()? _apply;
  bool _requested = false;

  bool get isRequested => _requested;

  void promote() {
    if (_requested) return;
    _requested = true;
    _apply?.call();
  }
}

/// Coordinates forum HTTP requests with concurrency limits, jitter, priority,
/// scope cancellation, and exponential backoff on [RateLimitedException].
class RequestScheduler {
  RequestScheduler({
    this.maxConcurrent = 2,
    this.minSpacing = const Duration(milliseconds: 100),
    this.maxSpacing = const Duration(milliseconds: 300),
    this.maxRateLimitRetries = 3,
    this.baseBackoff = const Duration(seconds: 1),
    Random? random,
  }) : _random = random ?? Random();

  final int maxConcurrent;
  final Duration minSpacing;
  final Duration maxSpacing;
  final int maxRateLimitRetries;
  final Duration baseBackoff;
  final Random _random;

  final Queue<_ScheduledTask<dynamic>> _userQueue =
      Queue<_ScheduledTask<dynamic>>();
  final Queue<_ScheduledTask<dynamic>> _prefetchQueue =
      Queue<_ScheduledTask<dynamic>>();

  int _activeCount = 0;
  DateTime? _lastLaunchAt;
  int _backoffs = 0;
  final _changes = StreamController<SchedulerSnapshot>.broadcast();
  Stream<SchedulerSnapshot> get snapshots => _changes.stream;
  SchedulerSnapshot get snapshot => (
    activeCount: _activeCount,
    maxConcurrent: maxConcurrent,
    userQueueLength: _userQueue.length,
    prefetchQueueLength: _prefetchQueue.length,
    rateLimitBackoffCount: _backoffs,
    lastLaunchAt: _lastLaunchAt,
  );
  void _emit() {
    if (_changes.hasListener && !_changes.isClosed) _changes.add(snapshot);
  }

  bool _closed = false;

  Future<T> schedule<T>(
    Future<T> Function() action, {
    RequestPriority priority = RequestPriority.user,
    String? scope,
    ForumCancellation? cancellation,
    RequestPromotion? promotion,
  }) {
    if (_closed) {
      return Future<T>.error(
        const RequestCancelledException('scheduler_closed'),
      );
    }
    final effective = promotion?.isRequested == true
        ? RequestPriority.user
        : priority;
    late final _ScheduledTask<T> task;
    task = _ScheduledTask<T>(
      action: Zone.current.bindCallback(
        () => ForumRequestContext.run(action, priority: task.priority.name),
      ),
      scope: scope,
      priority: effective,
      onRateLimited: ForumRequestContext.onRateLimited,
    );
    final detach = cancellation?.addListener(() {
      task.cancel();
      if (_userQueue.remove(task) || _prefetchQueue.remove(task)) _emit();
    });
    if (effective == RequestPriority.user) {
      _userQueue.addLast(task);
    } else {
      _prefetchQueue.addLast(task);
      promotion?._apply = () {
        if (!_prefetchQueue.remove(task)) return;
        task.priority = RequestPriority.user;
        _userQueue.addLast(task);
        _pump();
      };
    }
    _pump();
    return detach == null
        ? task.completer.future
        : task.completer.future.whenComplete(detach);
  }

  final Map<String, Set<void Function()>> _scopeListeners =
      <String, Set<void Function()>>{};

  /// Cancels all queued tasks belonging to [scope].
  ///
  /// Coalesced callers that observe [scopeSignal] leave a shared request that
  /// has not been dispatched yet. Running requests are never aborted by scope.
  void cancelScope(String scope) {
    _cancelFromQueue(_userQueue, scope);
    _cancelFromQueue(_prefetchQueue, scope);
    final listeners = _scopeListeners.remove(scope);
    if (listeners != null) {
      for (final listener in List.of(listeners)) {
        listener();
      }
    }
    _emit();
  }

  /// Fires once on the next [cancelScope] for [scope].
  ForumCancellation scopeSignal(String scope) => _ScopeSignal(this, scope);

  void _cancelFromQueue(Queue<_ScheduledTask<dynamic>> queue, String scope) {
    final retained = <_ScheduledTask<dynamic>>[];
    while (queue.isNotEmpty) {
      final task = queue.removeFirst();
      if (task.scope == scope) {
        task.cancel();
      } else {
        retained.add(task);
      }
    }
    queue.addAll(retained);
  }

  void close() {
    _closed = true;
    while (_userQueue.isNotEmpty) {
      _userQueue.removeFirst().cancel();
    }
    while (_prefetchQueue.isNotEmpty) {
      _prefetchQueue.removeFirst().cancel();
    }
    _emit();
    unawaited(_changes.close());
  }

  void _pump() {
    while (!_closed && _activeCount < maxConcurrent) {
      final next = _userQueue.isNotEmpty
          ? _userQueue.removeFirst()
          : _prefetchQueue.isNotEmpty
          ? _prefetchQueue.removeFirst()
          : null;
      if (next == null) break;
      if (next.cancelled) continue;
      _activeCount++;
      unawaited(_execute(next));
    }
    _emit();
  }

  Future<void> _execute(_ScheduledTask<dynamic> task) async {
    try {
      await _waitForSpacingSlot();
      if (task.cancelled || _closed) {
        task.cancel();
        return;
      }

      var attempt = 0;
      while (true) {
        if (task.cancelled || _closed) {
          task.cancel();
          return;
        }
        try {
          _lastLaunchAt = DateTime.now();
          _emit();
          final result = await task.run();
          if (!task.completer.isCompleted) {
            task.completeValue(result);
          }
          return;
        } on RateLimitedException catch (error, stackTrace) {
          if (attempt >= maxRateLimitRetries || task.cancelled || _closed) {
            if (!task.completer.isCompleted) {
              task.completer.completeError(error, stackTrace);
            }
            return;
          }
          final delay = error.retryAfter ?? baseBackoff * (1 << attempt);
          attempt++;
          _backoffs++;
          _emit();
          task.onRateLimited?.call(delay);
          await task.pause(delay);
        } catch (error, stackTrace) {
          if (!task.completer.isCompleted) {
            task.completer.completeError(error, stackTrace);
          }
          return;
        }
      }
    } finally {
      _activeCount--;
      _pump();
    }
  }

  Future<void> _waitForSpacingSlot() async {
    final minMs = minSpacing.inMilliseconds;
    final maxMs = maxSpacing.inMilliseconds;
    if (maxMs <= 0) return;

    final spacingMs = minMs >= maxMs
        ? minMs
        : minMs + _random.nextInt(maxMs - minMs + 1);
    final now = DateTime.now();
    if (_lastLaunchAt != null) {
      final elapsed = now.difference(_lastLaunchAt!).inMilliseconds;
      final remaining = spacingMs - elapsed;
      if (remaining > 0) {
        await Future<void>.delayed(Duration(milliseconds: remaining));
      }
    }
    _lastLaunchAt = DateTime.now();
  }
}

final class _ScopeSignal implements ForumCancellation {
  _ScopeSignal(this._scheduler, this._scope);

  final RequestScheduler _scheduler;
  final String _scope;
  bool _cancelled = false;

  @override
  bool get isCancelled => _cancelled;

  @override
  void Function() addListener(void Function() listener) {
    if (_cancelled) {
      scheduleMicrotask(listener);
      return () {};
    }
    void fire() {
      _cancelled = true;
      listener();
    }

    final listeners = _scheduler._scopeListeners.putIfAbsent(
      _scope,
      () => <void Function()>{},
    )..add(fire);
    return () {
      listeners.remove(fire);
      if (listeners.isEmpty &&
          identical(_scheduler._scopeListeners[_scope], listeners)) {
        _scheduler._scopeListeners.remove(_scope);
      }
    };
  }
}

final class _ScheduledTask<T> {
  _ScheduledTask({
    required this.action,
    required this.scope,
    required this.priority,
    this.onRateLimited,
  });

  final Future<T> Function() action;
  final String? scope;
  final void Function(Duration wait)? onRateLimited;
  RequestPriority priority;
  final Completer<T> completer = Completer<T>();
  bool cancelled = false;
  void Function()? _wake;

  Future<T> run() => action();

  /// Waits for [delay], or until [cancel] frees the slot.
  Future<void> pause(Duration delay) async {
    if (cancelled) return;
    final done = Completer<void>();
    final timer = Timer(delay, done.complete);
    _wake = () {
      timer.cancel();
      if (!done.isCompleted) done.complete();
    };
    await done.future;
    _wake = null;
  }

  void completeValue(dynamic value) {
    if (!completer.isCompleted) {
      completer.complete(value as T);
    }
  }

  void cancel() {
    cancelled = true;
    _wake?.call();
    if (!completer.isCompleted) {
      completer.completeError(RequestCancelledException(scope));
    }
  }
}
