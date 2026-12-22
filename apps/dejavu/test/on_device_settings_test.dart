import 'dart:async';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/ocr/models.dart' show OcrModelStore;
import 'package:dejavu/core/ocr_service.dart';
import 'package:dejavu/features/settings/device_intelligence_panel.dart';
import 'package:dejavu/features/settings/settings_subpages.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/services.dart';
import 'package:drift/native.dart';
import 'package:forum_store/forum_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Only replace the network transfer and native inference. Use the production
/// controller, preference writes, cancellation and document type.
class _LocalModels extends OcrModelStore {
  _LocalModels() : super(Directory.systemTemp);
  late Completer<void> transfer;

  @override
  Future<bool> verified(OcrModel model) async => false;

  @override
  Future<void> install(
    OcrModel model,
    CancelToken token,
    void Function(double) onProgress,
  ) async {
    onProgress(.42);
    transfer = Completer<void>();
    await Future.any<void>([transfer.future, token.whenCancel]);
  }

  @override
  Future<void> remove(OcrModel model) async {}

  Uint8List? sample;
  OcrModel? testedModel;
  late LlmCancelToken token;
  late Completer<OcrDocument> pending;
  bool deferCancellation = false;

  Future<OcrDocument> run(
    Directory dir,
    OcrModel model,
    Uint8List bytes,
    bool avif,
    void Function(double) onProgress,
    LlmCancelToken cancelToken,
  ) {
    sample = bytes;
    testedModel = model;
    token = cancelToken;
    onProgress(.75);
    pending = Completer<OcrDocument>();
    if (!deferCancellation) {
      cancelToken.addListener(
        () => pending.completeError(const LlmCancelledException()),
      );
    }
    return pending.future;
  }
}

Future<(OcrService, _LocalModels)> _panel(
  WidgetTester tester, {
  bool narrow = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final store = _LocalModels();
  final db = DejavuDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  final service = OcrService(
    prefs,
    null,
    archive: LocalImageTextStore(db, '4d4y'),
    models: store,
    runner: store.run,
  );
  addTearDown(service.dispose);
  await tester.binding.setSurfaceSize(
    narrow ? const Size(320, 680) : const Size(920, 960),
  );
  addTearDown(() => tester.binding.setSurfaceSize(null));
  if (narrow) {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [ocrServiceProvider.overrideWithValue(service)],
      child: MaterialApp(
        theme: DejavuThemeFactory.materialTheme(
          narrow ? DejavuThemeTokens.songYan : DejavuThemeTokens.xuanPaper,
        ),
        home: const EditorialSettingsSubpageScaffold(
          title: '端侧智能',
          kicker: 'ON DEVICE',
          child: DeviceIntelligencePanel(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(find.byType(EditorialSwitch), findsOneWidget);
  expect(find.byKey(const Key('device_ocr_switch')), findsOneWidget);
  expect(find.byKey(const Key('ocr_test_sample')), findsNothing);
  expect(find.text('未启用'), findsOneWidget);
  await _tap(tester, find.byKey(const Key('device_ocr_switch')));
  await tester.pumpAndSettle();
  expect(service.downloading, isNull);
  expect(service.enabled, isFalse);
  expect(find.byKey(const Key('device_detail_ocr')), findsOneWidget);
  return (service, store);
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await tester.pump();
}

void main() {
  testWidgets(
    'installing Tiny for automatic OCR keeps the selected gallery model',
    (tester) async {
      final (service, store) = await _panel(tester, narrow: true);
      final toggle = find.byKey(const Key('ocr_auto_reader_switch'));
      expect(tester.widget<EditorialSwitch>(toggle).value, isTrue);
      await _tap(tester, find.byKey(const Key('ocr_activate_small')));
      store.transfer.complete();
      await tester.pumpAndSettle();
      expect(service.readerEnabled, isFalse);
      final install = find.byKey(const Key('ocr_install_reader'));
      expect(find.text('下载并切换'), findsOneWidget);
      await _tap(tester, install);
      store.transfer.complete();
      await tester.pumpAndSettle();
      expect(service.readerEnabled, isTrue);
      expect(service.selected, OcrModel.small);
      expect(install, findsNothing);
      expect(find.text('正文使用中'), findsOneWidget);
      expect(find.text('画廊使用中'), findsOneWidget);
      expect(find.text('用于画廊'), findsOneWidget);
      await _tap(tester, toggle);
      await tester.pumpAndSettle();
      expect(find.text('正文使用中'), findsNothing);
      expect(service.readerEnabled, isFalse);
      expect(service.enabled, isTrue);
      expect(service.selected, OcrModel.small);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a slow cancelled scan cannot clear a newer test or relabel its result',
    (tester) async {
      final (service, store) = await _panel(tester);
      final button = find.byKey(const Key('ocr_test_sample'));
      await _tap(tester, find.byKey(const Key('ocr_activate_tiny')));
      store.transfer.complete();
      await tester.pumpAndSettle();
      store.deferCancellation = true;
      await _tap(tester, button);
      await tester.pump();
      final first = store.pending;
      await _tap(tester, find.text('取消测试'));
      expect(store.token.isCancelled, isTrue);
      expect(tester.widget<EditorialButton>(button).onPressed, isNotNull);
      await _tap(tester, button);
      await tester.pump();
      first.completeError(const LlmCancelledException());
      await tester.pumpAndSettle();
      expect(find.text('正在识别 · 75%'), findsOneWidget);
      expect(store.pending, isNot(same(first)));
      store.pending.complete(const OcrDocument(width: 1, height: 1, lines: []));
      await tester.pumpAndSettle();
      expect(find.textContaining('识别结果 · Tiny'), findsOneWidget);
      await service.disable();
      await tester.pumpAndSettle();
      expect(find.textContaining('识别结果'), findsNothing);
    },
  );

  testWidgets(
    'offline OCR at 320dp 1.5x can cancel, change model, disable and remove',
    (tester) async {
      final (service, store) = await _panel(tester, narrow: true);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('device_hub')), findsOneWidget);
      await _tap(tester, find.byKey(const Key('device_open_ocr')));
      expect(find.text('下载并启用'), findsNWidgets(2));
      final tiny = find.byKey(const Key('ocr_activate_tiny'));
      final small = find.byKey(const Key('ocr_activate_small'));
      await _tap(tester, tiny);
      expect(find.text('正在下载 · 42%'), findsOneWidget);
      await _tap(tester, find.text('取消下载'));
      expect(service.installed(OcrModel.tiny), isFalse);
      expect(service.enabled, isFalse);

      await _tap(tester, tiny);
      store.transfer.complete();
      await tester.pumpAndSettle();
      expect(service.enabled, isTrue);
      expect(service.selected, OcrModel.tiny);
      await _tap(tester, small);
      expect(service.selected, OcrModel.tiny);
      store.transfer.complete();
      await tester.pumpAndSettle();
      expect(service.selected, OcrModel.small);
      await _tap(tester, find.byKey(const Key('device_back')));
      final toggle = find.byKey(const Key('device_ocr_switch'));
      await _tap(tester, toggle);
      await tester.pumpAndSettle();
      expect(service.enabled, isFalse);
      expect(service.installed(OcrModel.small), isTrue);
      await _tap(tester, toggle);
      await tester.pumpAndSettle();
      expect(service.enabled, isTrue);
      expect(service.selected, OcrModel.small);
      expect(find.byKey(const Key('device_hub')), findsOneWidget);
      await _tap(tester, find.byKey(const Key('device_open_ocr')));
      await _tap(tester, find.byTooltip('移除 Small 模型'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('移除模型'));
      await tester.pumpAndSettle();
      expect(service.installed(OcrModel.small), isFalse);
      expect(service.enabled, isFalse);
      await _tap(tester, tiny);
      await tester.pumpAndSettle();
      expect(service.selected, OcrModel.tiny);
      expect(service.downloading, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'sample runs the selected local engine, cancellation preserves previous text',
    (tester) async {
      final (_, store) = await _panel(tester);
      final button = find.byKey(const Key('ocr_test_sample'));
      expect(tester.widget<EditorialButton>(button).onPressed, isNull);
      await _tap(tester, find.byKey(const Key('ocr_activate_tiny')));
      store.transfer.complete();
      await tester.pumpAndSettle();
      await _tap(tester, button);
      await tester.pump();
      expect(store.testedModel, OcrModel.tiny);
      expect(store.sample?.take(4), [137, 80, 78, 71]);
      expect(find.text('正在识别 · 75%'), findsOneWidget);
      store.pending.complete(
        const OcrDocument(
          width: 1120,
          height: 508,
          lines: [
            OcrLine(
              original: '周刊',
              rect: Rect.fromLTRB(256, 39, 338, 78),
              edges: [256, 297, 338],
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('周刊'), findsOneWidget);
      await _tap(tester, button);
      await tester.pump();
      await _tap(tester, find.text('取消测试'));
      await tester.pumpAndSettle();
      expect(store.token.isCancelled, isTrue);
      expect(find.text('周刊'), findsOneWidget);
      await _tap(tester, button);
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      expect(store.token.isCancelled, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
