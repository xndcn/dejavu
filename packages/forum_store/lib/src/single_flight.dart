import 'dart:async';

import 'package:forum_core/forum_core.dart';

import 'request_scheduler.dart';

/// Handed to the leader of a flight so its scheduled request inherits the
/// combined demand of every caller sharing it.
final class FlightContext {
  FlightContext._();

  final _FlightCancellation _cancellation = _FlightCancellation();
  final RequestPromotion promotion = RequestPromotion();
  bool _dispatched = false;

  /// Fires only after every caller of the flight has left.
  ForumCancellation get cancellation => _cancellation;

  bool get isDispatched => _dispatched;

  /// Call when the network request actually leaves the queue. Later callers
  /// that need a response newer than their own request start a new flight.
  void markDispatched() => _dispatched = true;
}

/// Keyed in-flight request coalescing (cf. Go `x/sync/singleflight`,
/// TanStack Query request deduplication).
///
/// Unlike a plain promise cache, callers are reference counted:
/// - each caller may leave via its own [ForumCancellation] and gets a
///   [RequestCancelledException] immediately, without aborting the others;
/// - the shared work is cancelled only when the last caller has left;
/// - a user-priority caller promotes a queued prefetch leader;
/// - `joinDispatched: false` callers never receive a response whose request
///   was sent before they asked (forced refresh after posting, pull-to-refresh).
final class SingleFlight<K, V> {
  final Map<K, _Flight<V>> _flights = <K, _Flight<V>>{};

  int get length => _flights.length;

  bool isInFlight(K key) => _flights.containsKey(key);

  Future<V> run(
    K key,
    Future<V> Function(FlightContext context) work, {
    RequestPriority priority = RequestPriority.user,
    ForumCancellation? cancellation,
    ForumCancellation? queuedCancellation,
    bool joinDispatched = true,
  }) {
    if (cancellation?.isCancelled == true) {
      return Future<V>.error(const RequestCancelledException());
    }
    var flight = _flights[key];
    if (flight != null && !joinDispatched && flight.context.isDispatched) {
      // The older flight keeps serving its own callers.
      flight = null;
    }
    if (flight == null) {
      flight = _Flight<V>();
      _flights[key] = flight;
      _launch(key, flight, work);
    }
    return _join(key, flight, priority, cancellation, queuedCancellation);
  }

  /// Raises a queued flight for [key] to user priority without joining it.
  /// Returns whether a flight was found. A running request is unaffected.
  bool promote(K key) {
    final flight = _flights[key];
    if (flight == null) return false;
    flight.context.promotion.promote();
    return true;
  }

  /// Joins the flight already running for [key], or returns null when there
  /// is none (or, with [joinDispatched] false, when it was already sent).
  /// Never starts work. Used to share an equivalent request under another key.
  Future<V>? tryJoin(
    K key, {
    RequestPriority priority = RequestPriority.user,
    ForumCancellation? cancellation,
    ForumCancellation? queuedCancellation,
    bool joinDispatched = true,
  }) {
    final flight = _flights[key];
    if (flight == null) return null;
    if (!joinDispatched && flight.context.isDispatched) return null;
    if (cancellation?.isCancelled == true) {
      return Future<V>.error(const RequestCancelledException());
    }
    return _join(key, flight, priority, cancellation, queuedCancellation);
  }

  void _launch(
    K key,
    _Flight<V> flight,
    Future<V> Function(FlightContext context) work,
  ) {
    Future<V> started;
    try {
      started = work(flight.context);
    } catch (error, stackTrace) {
      started = Future<V>.error(error, stackTrace);
    }
    started.then(
      (value) {
        _settle(key, flight);
        for (final joiner in flight.drain()) {
          joiner.complete(value);
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        _settle(key, flight);
        for (final joiner in flight.drain()) {
          joiner.fail(error, stackTrace);
        }
      },
    );
  }

  Future<V> _join(
    K key,
    _Flight<V> flight,
    RequestPriority priority,
    ForumCancellation? cancellation,
    ForumCancellation? queuedCancellation,
  ) {
    final joiner = _Joiner<V>();
    flight.joiners.add(joiner);
    if (priority == RequestPriority.user) flight.context.promotion.promote();
    void leave() => _leave(key, flight, joiner);
    final detachCancel = cancellation?.addListener(leave);
    if (detachCancel != null) joiner.detachers.add(detachCancel);
    final detachQueued = queuedCancellation?.addListener(() {
      if (!flight.context.isDispatched) leave();
    });
    if (detachQueued != null) joiner.detachers.add(detachQueued);
    return joiner.completer.future;
  }

  void _leave(K key, _Flight<V> flight, _Joiner<V> joiner) {
    if (!flight.joiners.remove(joiner)) return;
    joiner.fail(const RequestCancelledException(), StackTrace.current);
    if (flight.joiners.isNotEmpty || flight.settled) return;
    // Nobody waits any more. New callers must not join a cancelled flight.
    _settle(key, flight);
    flight.context._cancellation.cancel();
  }

  void _settle(K key, _Flight<V> flight) {
    flight.settled = true;
    if (identical(_flights[key], flight)) _flights.remove(key);
  }
}

final class _Flight<V> {
  final FlightContext context = FlightContext._();
  final Set<_Joiner<V>> joiners = <_Joiner<V>>{};
  bool settled = false;

  List<_Joiner<V>> drain() {
    final all = joiners.toList(growable: false);
    joiners.clear();
    return all;
  }
}

final class _Joiner<V> {
  final Completer<V> completer = Completer<V>();
  final List<void Function()> detachers = <void Function()>[];

  void complete(V value) {
    _detach();
    if (!completer.isCompleted) completer.complete(value);
  }

  void fail(Object error, StackTrace stackTrace) {
    _detach();
    if (!completer.isCompleted) completer.completeError(error, stackTrace);
  }

  void _detach() {
    for (final detach in detachers) {
      detach();
    }
    detachers.clear();
  }
}

final class _FlightCancellation implements ForumCancellation {
  final List<void Function()> _listeners = <void Function()>[];
  bool _cancelled = false;

  @override
  bool get isCancelled => _cancelled;

  @override
  void Function() addListener(void Function() listener) {
    if (_cancelled) {
      scheduleMicrotask(listener);
      return () {};
    }
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final listener in List.of(_listeners)) {
      listener();
    }
    _listeners.clear();
  }
}
