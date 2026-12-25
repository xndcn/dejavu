import 'dart:async';
import 'dart:io';

import 'package:dejavu/core/inference_crash_guard.dart';
import 'package:dejavu/core/ocr/models.dart';
import 'package:dejavu/core/ocr_service.dart';
import 'package:dejavu/core/process_exit.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_store/forum_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Installed extends OcrModelStore {
  _Installed(super.root);
  @override
  Future<bool> verified(OcrModel model) async => true;
}

/// Lets a real-time idle task (up to 1.2 s) run.
Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const env = '1.0|os';
  const key = 'ocr.probe.small';
  late SharedPreferences prefs;

  Future<void> restart(Map<String, Object> values) async {
    SharedPreferences.setMockInitialValues(values);
    prefs = await SharedPreferences.getInstance();
  }

  setUp(() => restart({}));

  Map<String, Object> stored() => {
    for (final key in prefs.getKeys()) key: prefs.get(key)!,
  };

  group('InferenceCrashGuard', () {
    /// The process [id], to which the system reports [exit] of earlier ones.
    InferenceCrashGuard guard({
      int id = 1,
      ProcessExit exit = ProcessExit.unknown,
      String feature = 'ocr',
    }) => InferenceCrashGuard(
      prefs,
      feature,
      environment: env,
      processId: id,
      exit: (process) async => process == id - 1 ? exit : ProcessExit.unknown,
    );

    /// Process [id] ends during inference; only preferences survive.
    Future<void> die({int id = 1}) async {
      unawaited(guard(id: id).run('small', () => Completer<void>().future));
      await Future<void>.delayed(Duration.zero);
      await restart(stored());
    }

    test('marks the run before inference and trusts it afterwards', () async {
      final seen = <String?>[];
      Future<int> infer() async {
        seen.add(prefs.getString(key));
        return 7;
      }

      expect(await guard().run('small', infer), 7);
      expect(await guard(id: 2).crashed(), isFalse);
      await guard(id: 2).run('small', infer);
      expect(seen, ['run|$env|1|0', 'ok|$env']);
    });

    test('a recorded crash counts at once, until cleared', () async {
      await die();
      final next = guard(id: 2, exit: ProcessExit.crash);
      expect(await next.crashed(), isTrue);
      // The switch may fail to save; the answer must not be lost.
      expect(await next.crashed(), isTrue);
      await next.clear();
      expect(await next.crashed(), isFalse);
      expect(prefs.getString(key), isNull);
    });

    test('swiping the app away never counts', () async {
      for (var id = 1; id < 6; id++) {
        await die(id: id);
        final next = guard(id: id + 1, exit: ProcessExit.harmless);
        expect(await next.crashed(), isFalse);
        expect(prefs.getString(key), isNull);
      }
    });

    test('without a record only the second time in a row counts', () async {
      await die();
      expect(await guard(id: 2).crashed(), isFalse);
      // Nothing ran in this launch, which proves nothing.
      expect(await guard(id: 3).crashed(), isFalse);
      await die(id: 4);
      expect(await guard(id: 5).crashed(), isTrue);
      expect(await guard(id: 5).crashed(), isTrue);
    });

    test('a success in between starts the count again', () async {
      await die();
      final next = guard(id: 2);
      await next.crashed();
      await next.run('small', () async {});
      expect(prefs.getString(key), 'ok|$env');
    });

    test('a swipe or an error in between keeps the count', () async {
      await die();
      expect(await guard(id: 2).crashed(), isFalse);
      await expectLater(
        guard(id: 2).run('small', () async => throw StateError('bad')),
        throwsStateError,
      );
      await die(id: 2);
      final swiped = guard(id: 3, exit: ProcessExit.harmless);
      expect(await swiped.crashed(), isFalse);
      await die(id: 3);
      expect(await guard(id: 4).crashed(), isTrue);
    });

    test('a Dart error is not a crash and does not build trust', () async {
      await expectLater(
        guard().run<void>(
          'small',
          () async => throw const FormatException('bad image'),
        ),
        throwsFormatException,
      );
      expect(prefs.getString(key), isNull);
    });

    test('unproven models run one at a time, so one gets the blame', () async {
      final gate = Completer<void>();
      var semantic = 0;
      final first = guard().run('small', () => gate.future);
      final failing = expectLater(
        guard().run('tiny', () async => throw StateError('bad')),
        throwsStateError,
      );
      final other = guard(
        feature: 'semantic',
      ).run('bge', () async => semantic++);
      await Future<void>.delayed(Duration.zero);
      expect(semantic, 0);
      expect(prefs.getKeys(), {key});
      gate.complete();
      await (first, failing, other).wait;
      expect(semantic, 1);
      expect(stored(), {key: 'ok|$env', 'semantic.probe.bge': 'ok|$env'});
    });

    test('waiting for the same model does not check it twice', () async {
      final seen = <String?>[];
      Future<void> infer() async => seen.add(prefs.getString(key));
      await (guard().run('small', infer), guard().run('small', infer)).wait;
      expect(seen, ['run|$env|1|0', 'ok|$env']);
    });

    test('an app or OS update retries and checks again', () async {
      await restart({
        key: 'run|0.9|os|1|1',
        'ocr.probe.tiny': 'ok|0.9|os',
        'ocr.probe.old': 'again|0.9|os|1',
      });
      expect(await guard(exit: ProcessExit.crash).crashed(), isFalse);
      String? during;
      for (final model in ['tiny', 'old']) {
        await guard().run(model, () async {
          during = prefs.getString('ocr.probe.$model');
        });
        expect(during, 'run|$env|1|0');
      }
    });

    test('a crash of one feature leaves the others alone', () async {
      await die();
      final marker = prefs.getString(key);
      final semantic = guard(
        id: 2,
        exit: ProcessExit.crash,
        feature: 'semantic',
      );
      expect(await semantic.crashed(), isFalse);
      await semantic.clear();
      expect(prefs.getString(key), marker);
    });
  });

  test('reads the exit records of Android', () {
    ProcessExit exit(int reason, [int status = 0]) =>
        androidProcessExit(reason, status);
    // Native crash, and death by SIGILL or SIGSEGV.
    for (final record in [exit(5, 4), exit(2, 4), exit(2, 11)]) {
      expect(record, ProcessExit.crash);
    }
    // Swiped away or force stopped, own exit, and an update.
    for (final record in [exit(10), exit(1), exit(16)]) {
      expect(record, ProcessExit.harmless);
    }
    // SIGKILL, low memory, ANR, other, and a reason of a future version.
    for (final record in [exit(2, 9), exit(3), exit(6), exit(13), exit(99)]) {
      expect(record, ProcessExit.unknown);
    }
  });

  group('OcrService', () {
    late Directory dir;
    late DejavuDatabase database;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('ocr-guard');
      addTearDown(() => dir.delete(recursive: true));
      database = DejavuDatabase(NativeDatabase.memory());
      addTearDown(database.close);
    });

    OcrService create(
      OcrPrewarm prewarm, {
      ProcessExit exit = ProcessExit.unknown,
    }) {
      final service = OcrService(
        prefs,
        dir,
        models: _Installed(dir),
        archive: LocalImageTextStore(database, '4d4y'),
        runner: (_, _, _, _, _, _) async => throw StateError('unused'),
        prewarm: prewarm,
        previousExit: (_) async => exit,
      );
      addTearDown(service.dispose);
      return service;
    }

    test(
      'a prewarm that killed the process disables OCR on next launch',
      () async {
        await restart({'ocr.choice': 'on:small'});
        var warmed = 0;
        final first = create((_, _) {
          warmed++;
          return Completer<void>().future;
        });
        await first.initialized;
        expect(first.enabled, isTrue);
        await _until(() => warmed == 1);
        expect(warmed, 1);

        // The process dies here; only preferences survive.
        await restart(stored());
        final second = create(
          (_, _) async => warmed++,
          exit: ProcessExit.crash,
        );
        await second.initialized;
        expect(second.enabled, isFalse);
        expect(second.selected, OcrModel.small);
        expect(second.error, contains('已自动关闭'));
        expect(prefs.getString('ocr.choice'), 'off:small');
        await Future<void>.delayed(const Duration(milliseconds: 1300));
        expect(warmed, 1);

        // Turning it back on is an explicit retry.
        await second.activate(OcrModel.small);
        expect(second.enabled, isTrue);
        expect(second.error, isNull);
        await _until(() => warmed == 2);
        expect(warmed, 2);
      },
    );

    test('swiping the app away during a prewarm keeps OCR on', () async {
      await restart({'ocr.choice': 'on:small'});
      var warmed = 0;
      final first = create((_, _) {
        warmed++;
        return Completer<void>().future;
      });
      await _until(() => warmed == 1);
      expect(first.enabled, isTrue);

      await restart(stored());
      final second = create(
        (_, _) async => warmed++,
        exit: ProcessExit.harmless,
      );
      await second.initialized;
      expect(second.enabled, isTrue);
      expect(second.error, isNull);
      await _until(() => prefs.getString(key)?.startsWith('ok|') == true);
      expect(warmed, 2);
    });

    test('a completed prewarm keeps OCR on across launches', () async {
      await restart({'ocr.choice': 'on:small'});
      var warmed = 0;
      final first = create((_, _) async => warmed++);
      await first.initialized;
      await _until(() => prefs.getString(key)?.startsWith('ok|') == true);
      final second = create((_, _) async => warmed++);
      await second.initialized;
      expect(second.enabled, isTrue);
      expect(second.error, isNull);
    });
  });
}
