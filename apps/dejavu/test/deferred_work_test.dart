import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dejavu/core/deferred_work.dart';

void main() {
  testWidgets('runWhenIdle waits for the frame and for animations to end', (
    tester,
  ) async {
    await tester.pumpWidget(const SizedBox());
    final controller = AnimationController(
      vsync: const TestVSync(),
      duration: const Duration(milliseconds: 300),
    );
    addTearDown(controller.dispose);
    var ran = 0;
    unawaited(controller.forward());
    final task = runWhenIdle(() => ran++);

    expect(ran, 0, reason: 'never before the next frame');
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 100));
    expect(ran, 0, reason: 'an active animation keeps the scheduler busy');
    expect(task.isPending, isTrue);

    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 16));
    expect(ran, 1);
    expect(task.isPending, isFalse);
  });

  testWidgets('a never-ending ticker cannot starve the task', (tester) async {
    await tester.pumpWidget(const SizedBox());
    final controller = AnimationController(
      vsync: const TestVSync(),
      duration: const Duration(milliseconds: 200),
    );
    addTearDown(controller.dispose);
    unawaited(controller.repeat());
    var ran = 0;
    runWhenIdle(() => ran++, maxDelay: const Duration(milliseconds: 500));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(ran, 0);
    await tester.pump(const Duration(milliseconds: 300));
    expect(ran, 1);
    controller.stop();
  });

  testWidgets('runNow runs once; cancel drops the task and its timer', (
    tester,
  ) async {
    await tester.pumpWidget(const SizedBox());
    var ran = 0;
    final urgent = runWhenIdle(() => ran++);
    urgent.runNow();
    urgent.runNow();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(ran, 1);

    final dropped = runWhenIdle(() => ran++);
    dropped.cancel();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(ran, 1);
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
  });

  testWidgets('IdleSlicer yields between slices and can finish now', (
    tester,
  ) async {
    await tester.pumpWidget(const SizedBox());
    var slices = 0;
    var done = 0;
    final slicer = IdleSlicer(() => ++slices >= 3, onDone: () => done++)
      ..start();
    expect(slices, 0, reason: 'slices never run inside start()');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    expect(slices, 3);
    expect(done, 1);
    expect(slicer.isRunning, isFalse);

    var rest = 0;
    final urgent = IdleSlicer(() => ++rest >= 5, onDone: () => done++)..start();
    urgent.finishNow();
    expect(rest, 5);
    expect(done, 2);

    var cancelled = 0;
    IdleSlicer(() => ++cancelled >= 5, onDone: () => done++)
      ..start()
      ..cancel();
    await tester.pump(const Duration(seconds: 1));
    expect(cancelled, 0);
    expect(done, 2);
  });
}
