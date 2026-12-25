import 'dart:async';
import 'dart:io';

import 'package:dejavu/core/ocr/crash_guard.dart';
import 'package:dejavu/core/ocr/models.dart';
import 'package:dejavu/core/ocr_service.dart';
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

  group('OcrCrashGuard', () {
    test(
      'marks the run before inference and trusts it once it returns',
      () async {
        final guard = OcrCrashGuard(prefs, environment: env);
        final seen = <String?>[];
        Future<int> infer() async {
          seen.add(prefs.getString(key));
          return 7;
        }

        expect(await guard.run(OcrModel.small, infer), 7);
        expect(guard.crashed, isFalse);
        await guard.run(OcrModel.small, infer);
        expect(seen, ['run|$env', 'ok|$env']);
      },
    );

    test('a run that never returned counts as a crash until cleared', () async {
      unawaited(
        OcrCrashGuard(
          prefs,
          environment: env,
        ).run(OcrModel.small, () => Completer<void>().future),
      );
      await Future<void>.delayed(Duration.zero);
      final next = OcrCrashGuard(prefs, environment: env);
      expect(next.crashed, isTrue);
      await next.clear();
      expect(next.crashed, isFalse);
      expect(prefs.getString(key), isNull);
    });

    test('a Dart error is not a crash and does not build trust', () async {
      final guard = OcrCrashGuard(prefs, environment: env);
      await expectLater(
        guard.run<void>(
          OcrModel.small,
          () async => throw const FormatException('bad image'),
        ),
        throwsFormatException,
      );
      expect(prefs.getString(key), isNull);
    });

    test('one failure keeps the marker while another run is active', () async {
      final guard = OcrCrashGuard(prefs, environment: env);
      final active = Completer<void>();
      final pending = guard.run(OcrModel.small, () => active.future);
      await expectLater(
        guard.run<void>(
          OcrModel.small,
          () async => throw const FormatException('bad image'),
        ),
        throwsFormatException,
      );
      expect(prefs.getString(key), 'run|$env');
      active.complete();
      await pending;
      expect(prefs.getString(key), 'ok|$env');
    });

    test('an app or OS update retries and checks again', () async {
      await restart({key: 'run|0.9|os', 'ocr.probe.tiny': 'ok|0.9|os'});
      final guard = OcrCrashGuard(prefs, environment: env);
      expect(guard.crashed, isFalse);
      String? during;
      await guard.run(OcrModel.tiny, () async {
        during = prefs.getString('ocr.probe.tiny');
      });
      expect(during, 'run|$env');
    });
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

    OcrService create(OcrPrewarm prewarm) {
      final service = OcrService(
        prefs,
        dir,
        models: _Installed(dir),
        archive: LocalImageTextStore(database, '4d4y'),
        runner: (_, _, _, _, _, _) async => throw StateError('unused'),
        prewarm: prewarm,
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
        final second = create((_, _) async => warmed++);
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
