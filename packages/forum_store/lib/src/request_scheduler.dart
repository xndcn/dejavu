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
  }) {
    if (_closed) {
      return Future<T>.error(
        const RequestCancelledException('scheduler_closed'),
      );
    }
    final task = _ScheduledTask<T>(
      action: Zone.current.bindCallback(
        () => ForumRequestContext.run(action, priority: priority.name),
      ),
      scope: scope,
    );
    final detach = cancellation?.addListener(() {
      task.cancel();
      if (_userQueue.remove(task) || _prefetchQueue.remove(task)) _emit();
    });
    if (priority == RequestPriority.user) {
      _userQueue.addLast(task);
    } else {
      _prefetchQueue.addLast(task);
    }
    _pump();
    return detach == null
        ? task.completer.future
        : task.completer.future.whenComplete(detach);
  }

  /// Cancels all queued tasks belonging to [scope].
  void cancelScope(String scope) {
    _cancelFromQueue(_userQueue, scope);
    _cancelFromQueue(_prefetchQueue, scope);
    _emit();
  }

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
          await Future<void>.delayed(delay);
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

final class _ScheduledTask<T> {
  _ScheduledTask({required this.action, required this.scope});

  final Future<T> Function() action;
  final String? scope;
  final Completer<T> completer = Completer<T>();
  bool cancelled = false;

  Future<T> run() => action();

  void completeValue(dynamic value) {
    if (!completer.isCompleted) {
      completer.complete(value as T);
    }
  }

  void cancel() {
    cancelled = true;
    if (!completer.isCompleted) {
      completer.completeError(RequestCancelledException(scope));
    }
  }
}
