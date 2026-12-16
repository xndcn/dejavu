import 'dart:async';

import 'package:flutter/scheduler.dart';

/// Handle to work deferred with [runWhenIdle].
///
/// Implements "idle until urgent": the task normally waits for an idle
/// moment, but [runNow] runs it at once when the user needs the result
/// before then. A task runs at most once.
final class IdleTask {
  IdleTask._(this._task);

  void Function()? _task;
  Timer? _deadline;
  Timer? _soon;

  /// Whether the task has neither run nor been cancelled.
  bool get isPending => _task != null;

  /// Drops the task. Safe to call more than once.
  void cancel() {
    _task = null;
    _deadline?.cancel();
    _deadline = null;
    _soon?.cancel();
    _soon = null;
  }

  void _runSoon() => _soon ??= Timer(Duration.zero, runNow);

  /// Runs the task now if it is still pending.
  void runNow() {
    final task = _task;
    cancel();
    task?.call();
  }
}

/// Runs [task] after the current frame, once the scheduler is idle.
///
/// "Idle" means a frame ended with no transient frame callbacks registered
/// for the next one, so a route transition, scroll fling or ticker finishes
/// first. The check runs once per frame; the task then runs in its own
/// event-loop turn, after that frame's work. A continuous ticker (a shimmer,
/// a looping animation) could keep the scheduler busy forever, so [maxDelay]
/// bounds the wait.
///
/// Deliberately not `SchedulerBinding.scheduleTask(…, Priority.idle)`: while
/// the strategy rejects a low-priority task, the binding re-arms `Timer.run`
/// on every event-loop turn. That spins a core for the whole animation, and
/// under `FakeAsync` in widget tests it never terminates.
///
/// Callers own the handle: cancel it in `dispose` so no timer outlives the
/// widget.
IdleTask runWhenIdle(
  void Function() task, {
  Duration maxDelay = const Duration(milliseconds: 1200),
  String debugLabel = 'idle task',
}) {
  final handle = IdleTask._(task);
  handle._deadline = Timer(maxDelay, handle.runNow);
  final scheduler = SchedulerBinding.instance;
  void checkAfterFrame(Duration _) {
    if (!handle.isPending) return;
    if (scheduler.transientCallbackCount == 0) {
      handle._runSoon();
    } else {
      // An animation is running, so another frame is already scheduled.
      scheduler.addPostFrameCallback(checkAfterFrame, debugLabel: debugLabel);
    }
  }

  final alreadyIdle =
      scheduler.schedulerPhase == SchedulerPhase.idle &&
      !scheduler.hasScheduledFrame &&
      scheduler.transientCallbackCount == 0;
  if (alreadyIdle) {
    // No frame is coming to wait for; the UI is idle now.
    handle._runSoon();
  } else {
    scheduler.addPostFrameCallback(checkAfterFrame, debugLabel: debugLabel);
  }
  return handle;
}

/// Splits a long job into slices that each run in their own idle moment.
///
/// [slice] does a bounded amount of work and returns `true` when the job is
/// finished. Between slices the event loop is free to build and raster
/// frames, so a large job never produces one long frame.
final class IdleSlicer {
  IdleSlicer(
    this._slice, {
    required this.onDone,
    this.maxDelay = const Duration(milliseconds: 60),
    this.debugLabel = 'idle slice',
  });

  final bool Function() _slice;
  final void Function() onDone;

  /// Upper bound on the wait before each slice. Keeps a busy scheduler from
  /// starving the job.
  final Duration maxDelay;
  final String debugLabel;

  IdleTask? _next;
  bool _stopped = false;

  bool get isRunning => !_stopped && _next != null;

  void start() {
    if (_stopped || _next != null) return;
    _schedule();
  }

  void _schedule() {
    _next = runWhenIdle(_run, maxDelay: maxDelay, debugLabel: debugLabel);
  }

  void _run() {
    _next = null;
    if (_stopped) return;
    if (_slice()) {
      _stopped = true;
      onDone();
    } else {
      _schedule();
    }
  }

  /// Finishes all remaining slices synchronously (the urgent path).
  void finishNow() {
    if (_stopped) return;
    _next?.cancel();
    _next = null;
    while (!_slice()) {}
    _stopped = true;
    onDone();
  }

  void cancel() {
    _stopped = true;
    _next?.cancel();
    _next = null;
  }
}
