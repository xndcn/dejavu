import 'dart:async';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/ocr/models.dart' show OcrModelStore;
import 'package:dejavu/core/ocr_service.dart';
import 'package:dejavu/core/semantic_service.dart';
import 'package:dejavu/features/settings/device_intelligence_panel.dart';
import 'package:dejavu/features/settings/on_device_settings.dart';
import 'package:dejavu/features/settings/settings_subpages.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_semantic_engine.dart';

/// Only replace the network transfer and native inference. Use the production
/// controller, preference writes, cancellation and document type.
class _LocalModels extends OcrModelStore {
  _LocalModels({Set<OcrModel>? installed})
    : installed = {...?installed},
      super(Directory.systemTemp);

  final Set<OcrModel> installed;
  final started = <OcrModel>[];
  final gates = <OcrModel, Completer<void>>{};

  @override
  Future<bool> verified(OcrModel model) async => installed.contains(model);

  @override
  Future<void> install(
    OcrModel model,
    CancelToken token,
    void Function(double) onProgress,
  ) async {
    started.add(model);
    onProgress(.42);
    final gate = gates.putIfAbsent(model, Completer<void>.new);
    await Future.any<void>([gate.future, token.whenCancel]);
  }

  void finish(OcrModel model) {
    final gate = gates.putIfAbsent(model, Completer<void>.new);
    if (!gate.isCompleted) gate.complete();
  }

  @override
  Future<void> remove(OcrModel model) async {
    installed.remove(model);
  }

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

typedef _Harness = ({
  ProviderContainer container,
  OcrService service,
  _LocalModels store,
  SharedPreferences prefs,
});

Future<_Harness> _harness({
  Set<OcrModel>? installed,
  Map<String, Object> prefs = const {},
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final shared = await SharedPreferences.getInstance();
  final store = _LocalModels(installed: installed);
  final db = DejavuDatabase(NativeDatabase.memory());
  final service = OcrService(
    shared,
    null,
    archive: LocalImageTextStore(db, '4d4y'),
    models: store,
    runner: store.run,
  );
  final semantic = SemanticService(
    shared,
    corpus: SemanticCorpus(db, '4d4y'),
    engine: FakeSemanticEngine(),
    models: FakeModelStore(),
  );
  final container = ProviderContainer(
    overrides: [
      ocrServiceProvider.overrideWithValue(service),
      semanticServiceProvider.overrideWithValue(semantic),
    ],
  );
  addTearDown(() {
    container.dispose();
    service.dispose();
    semantic.dispose();
    db.close();
  });
  await service.initialized;
  await semantic.initialized;
  return (container: container, service: service, store: store, prefs: shared);
}

Future<void> _pumpDetail(
  WidgetTester tester,
  _Harness h, {
  bool narrow = false,
}) async {
  await tester.binding.setSurfaceSize(
    narrow ? const Size(320, 680) : const Size(920, 960),
  );
  addTearDown(() => tester.binding.setSurfaceSize(null));
  if (narrow) {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: h.container,
      child: MaterialApp(
        theme: DejavuThemeFactory.materialTheme(
          narrow ? DejavuThemeTokens.songYan : DejavuThemeTokens.xuanPaper,
        ),
        home: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(16),
            child: OnDeviceSettingsPanel(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpHub(
  WidgetTester tester,
  _Harness h, {
  bool narrow = false,
  bool showHubHeader = true,
}) async {
  await tester.binding.setSurfaceSize(
    narrow ? const Size(320, 680) : const Size(920, 960),
  );
  addTearDown(() => tester.binding.setSurfaceSize(null));
  if (narrow) {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: h.container,
      child: MaterialApp(
        theme: DejavuThemeFactory.materialTheme(
          narrow ? DejavuThemeTokens.songYan : DejavuThemeTokens.xuanPaper,
        ),
        home: EditorialSettingsSubpageScaffold(
          title: '端侧智能',
          kicker: 'ON DEVICE',
          child: DeviceIntelligencePanel(
            showBreadcrumb: false,
            showHubHeader: showHubHeader,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await tester.pump();
}

void main() {
  testWidgets(
    'plan B chains Small and Tiny with one continuous progress stream',
    (tester) async {
      final h = await _harness();
      final progress = <double>[];
      h.service.addListener(() {
        if (h.service.downloading != null) progress.add(h.service.progress);
      });
      await _pumpDetail(tester, h);
      expect(find.byKey(const Key('ocr_test_sample')), findsNothing);
      expect(find.byKey(const Key('ocr_activate_small')), findsNothing);
      expect(find.text('离线识字方案'), findsOneWidget);
      expect(find.text('轻巧标准'), findsOneWidget);
      expect(find.text('高精增强'), findsOneWidget);
      expect(find.text('推荐起步'), findsOneWidget);

      await _tap(tester, find.byKey(const Key('ocr_plan_high')));
      await tester.pump();
      expect(h.store.started, [OcrModel.small]);
      expect(h.service.downloadingModels, [OcrModel.small, OcrModel.tiny]);
      expect(find.byKey(const Key('ocr_download_progress')), findsOneWidget);
      expect(find.textContaining('正在下载 Small · '), findsWidgets);
      final downloadBar = tester.getSize(
        find.descendant(
          of: find.byKey(const Key('ocr_download_progress')),
          matching: find.byType(AnimatedFractionallySizedBox),
        ),
      );
      expect(downloadBar.height, 2);
      expect(find.text('队列：Small → Tiny'), findsOneWidget);
      final firstProgress = h.service.progress;
      expect(firstProgress, greaterThan(0));
      expect(firstProgress, lessThan(.5));

      h.store.finish(OcrModel.small);
      await tester.pump();
      await tester.pump();
      expect(h.store.started, [OcrModel.small, OcrModel.tiny]);
      expect(h.service.downloading, OcrModel.tiny);
      expect(h.service.installed(OcrModel.small), isTrue);
      expect(h.service.installed(OcrModel.tiny), isFalse);
      expect(find.textContaining('正在下载 Tiny · '), findsWidgets);

      h.store.finish(OcrModel.tiny);
      await tester.pumpAndSettle();
      expect(h.service.enabled, isTrue);
      expect(h.service.selected, OcrModel.small);
      expect(h.service.readerEnabled, isTrue);
      expect(h.service.downloading, isNull);
      expect(find.byKey(const Key('ocr_download_progress')), findsNothing);
      expect(find.text('高精增强 (Small + Tiny)'), findsOneWidget);
      expect(find.text('当前使用'), findsOneWidget);
      for (var i = 1; i < progress.length; i++) {
        expect(progress[i], greaterThanOrEqualTo(progress[i - 1]));
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'cancelling mid-plan keeps the finished model without switching the gallery',
    (tester) async {
      final h = await _harness();
      await _pumpDetail(tester, h);
      await _tap(tester, find.byKey(const Key('ocr_plan_high')));
      await tester.pump();
      h.store.finish(OcrModel.small);
      await tester.pump();
      await tester.pump();
      expect(h.service.installed(OcrModel.small), isTrue);
      expect(h.service.downloading, OcrModel.tiny);
      await _tap(tester, find.byKey(const Key('ocr_cancel_download')));
      await tester.pumpAndSettle();
      expect(h.service.installed(OcrModel.small), isTrue);
      expect(h.service.installed(OcrModel.tiny), isFalse);
      expect(h.service.enabled, isFalse);
      expect(h.service.selected, isNull);
      expect(h.service.downloading, isNull);
      expect(find.text('高精增强 (Small)'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'cancelling during the first model never starts the second and does not enable',
    (tester) async {
      final h = await _harness();
      await _pumpDetail(tester, h);
      await _tap(tester, find.byKey(const Key('ocr_plan_high')));
      await tester.pump();
      expect(h.store.started, [OcrModel.small]);
      await _tap(tester, find.byKey(const Key('ocr_cancel_download')));
      await tester.pumpAndSettle();
      expect(h.store.started, [OcrModel.small]);
      expect(h.service.installed(OcrModel.small), isFalse);
      expect(h.service.installed(OcrModel.tiny), isFalse);
      expect(h.service.enabled, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'missing Tiny warns gently and one-tap fill keeps the gallery on Small',
    (tester) async {
      final h = await _harness(installed: {OcrModel.small});
      await h.service.activate(OcrModel.small);
      await _pumpDetail(tester, h);
      expect(find.text('需补充 Tiny'), findsOneWidget);
      expect(find.byKey(const Key('ocr_reader_missing_badge')), findsOneWidget);
      expect(find.byKey(const Key('ocr_install_reader')), findsOneWidget);
      expect(find.text('一键补齐 · 6.0 MiB'), findsOneWidget);
      expect(find.text('待补 6.0M'), findsOneWidget);
      expect(find.text('当前使用'), findsNothing);
      expect(h.service.readerEnabled, isFalse);
      await _tap(tester, find.byKey(const Key('ocr_install_reader')));
      await tester.pump();
      expect(h.store.started, [OcrModel.tiny]);
      h.store.finish(OcrModel.tiny);
      await tester.pumpAndSettle();
      expect(h.service.readerEnabled, isTrue);
      expect(h.service.selected, OcrModel.small);
      expect(h.service.enabled, isTrue);
      expect(find.byKey(const Key('ocr_install_reader')), findsNothing);
      expect(find.text('高精增强 (Small + Tiny)'), findsOneWidget);
      expect(find.text('当前使用'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'enabling silent reader on Small without Tiny confirms and keeps Small',
    (tester) async {
      final h = await _harness(installed: {OcrModel.small});
      await h.service.activate(OcrModel.small);
      await h.service.setAutoOcr(false);
      await _pumpDetail(tester, h);
      expect(find.byKey(const Key('ocr_reader_missing_badge')), findsNothing);
      await _tap(tester, find.byKey(const Key('ocr_auto_reader_switch')));
      await tester.pumpAndSettle();
      expect(find.text('开启正文静默识字？'), findsOneWidget);
      expect(find.textContaining('画廊仍保持 Small'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ocr_confirm_reader_tiny')));
      await tester.pump();
      await tester.pump();
      expect(h.store.started, [OcrModel.tiny]);
      h.store.finish(OcrModel.tiny);
      await tester.pumpAndSettle();
      expect(h.service.autoOcr, isTrue);
      expect(h.service.readerEnabled, isTrue);
      expect(h.service.selected, OcrModel.small);
      expect(find.byKey(const Key('ocr_reader_missing_badge')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'removing Tiny explains that silent reading pauses and keeps gallery Small',
    (tester) async {
      final h = await _harness(installed: {OcrModel.tiny, OcrModel.small});
      await h.service.activate(OcrModel.small);
      await _pumpDetail(tester, h);
      await _tap(tester, find.byKey(const Key('ocr_models_toggle')));
      await tester.pumpAndSettle();
      await _tap(tester, find.byKey(const Key('ocr_remove_tiny')));
      await tester.pumpAndSettle();
      expect(find.text('移除 Tiny 模型？'), findsOneWidget);
      expect(find.text('移除 Tiny 后，正文静默识字将暂停，画廊仍保持 Small。'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ocr_confirm_remove')));
      await tester.pumpAndSettle();
      expect(h.service.installed(OcrModel.tiny), isFalse);
      expect(h.service.enabled, isTrue);
      expect(h.service.selected, OcrModel.small);
      expect(h.service.autoOcr, isTrue);
      expect(h.service.readerEnabled, isFalse);
      expect(find.text('需补充 Tiny'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'removing the gallery model falls back to the other installed model',
    (tester) async {
      final h = await _harness(installed: {OcrModel.tiny, OcrModel.small});
      await h.service.activate(OcrModel.small);
      await _pumpDetail(tester, h);
      await _tap(tester, find.byKey(const Key('ocr_models_toggle')));
      await tester.pumpAndSettle();
      await _tap(tester, find.byKey(const Key('ocr_remove_small')));
      await tester.pumpAndSettle();
      expect(find.text('移除 Small 后，画廊将切换至已安装的 Tiny。'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ocr_confirm_remove')));
      await tester.pumpAndSettle();
      expect(h.service.installed(OcrModel.small), isFalse);
      expect(h.service.enabled, isTrue);
      expect(h.service.selected, OcrModel.tiny);
      expect(find.text('轻巧标准 (Tiny)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'collapsed management and sample sections expand; sample cancellation keeps previous text',
    (tester) async {
      final h = await _harness(installed: {OcrModel.tiny});
      await h.service.activate(OcrModel.tiny);
      await _pumpDetail(tester, h, narrow: true);
      expect(find.byKey(const Key('ocr_test_sample')), findsNothing);
      expect(find.byKey(const Key('ocr_activate_tiny')), findsNothing);
      expect(
        find.textContaining('PP-OCRv6 · 已占用 6.0 MiB · Tiny'),
        findsOneWidget,
      );
      final lite = tester.getRect(find.byKey(const Key('ocr_plan_lite')));
      final high = tester.getRect(find.byKey(const Key('ocr_plan_high')));
      expect(high.top, greaterThan(lite.bottom));
      expect(tester.takeException(), isNull);

      await _tap(tester, find.byKey(const Key('ocr_models_toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ocr_activate_small')), findsOneWidget);
      expect(find.text('正文使用中'), findsOneWidget);
      expect(find.text('画廊使用中'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _tap(tester, find.byKey(const Key('ocr_sample_toggle')));
      await tester.pumpAndSettle();
      final button = find.byKey(const Key('ocr_test_sample'));
      expect(button, findsOneWidget);
      expect(tester.takeException(), isNull);
      await _tap(tester, button);
      await tester.pump();
      expect(h.store.testedModel, OcrModel.tiny);
      expect(h.store.sample?.take(4), [137, 80, 78, 71]);
      expect(find.text('正在识别 · 75%'), findsOneWidget);
      h.store.pending.complete(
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
      expect(tester.takeException(), isNull);
      await _tap(tester, button);
      await tester.pump();
      await _tap(tester, find.text('取消测试'));
      await tester.pumpAndSettle();
      expect(h.store.token.isCancelled, isTrue);
      expect(find.text('周刊'), findsOneWidget);
      await _tap(tester, button);
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      expect(h.store.token.isCancelled, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'slow cancelled scan cannot clear a newer test or relabel its result',
    (tester) async {
      final h = await _harness(installed: {OcrModel.tiny});
      await h.service.activate(OcrModel.tiny);
      await _pumpDetail(tester, h);
      await _tap(tester, find.byKey(const Key('ocr_sample_toggle')));
      await tester.pumpAndSettle();
      final button = find.byKey(const Key('ocr_test_sample'));
      h.store.deferCancellation = true;
      await _tap(tester, button);
      await tester.pump();
      final first = h.store.pending;
      await _tap(tester, find.text('取消测试'));
      expect(h.store.token.isCancelled, isTrue);
      expect(tester.widget<EditorialButton>(button).onPressed, isNotNull);
      await _tap(tester, button);
      await tester.pump();
      first.completeError(const LlmCancelledException());
      await tester.pumpAndSettle();
      expect(find.text('正在识别 · 75%'), findsOneWidget);
      expect(h.store.pending, isNot(same(first)));
      h.store.pending.complete(
        const OcrDocument(width: 1, height: 1, lines: []),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('识别结果 · Tiny'), findsOneWidget);
      await h.service.disable();
      await tester.pumpAndSettle();
      expect(find.textContaining('识别结果'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'recommended high plan card uses real pending delta and auto-off wording',
    (tester) async {
      final h = await _harness(installed: {OcrModel.tiny});
      await _pumpDetail(tester, h);
      expect(find.text('推荐起步'), findsOneWidget);
      expect(find.text('轻量省空间'), findsOneWidget);
      expect(find.text('待补 35.7M'), findsNothing);
      expect(find.text('待补 29.7M'), findsNothing);
      expect(find.text('还需下载 29.7M'), findsOneWidget);
      expect(find.text('6.0 MiB · Tiny 单引擎全能'), findsOneWidget);
      expect(find.text('35.7 MiB · Small 画廊 + Tiny 正文'), findsOneWidget);
      await h.service.setAutoOcr(false);
      await tester.pumpAndSettle();
      expect(find.text('29.7 MiB · Small 画廊精识'), findsOneWidget);
      expect(find.text('还需下载 29.7M'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'model detail row downloads Tiny without changing a Small gallery',
    (tester) async {
      final h = await _harness(installed: {OcrModel.small});
      await h.service.activate(OcrModel.small);
      await _pumpDetail(tester, h);
      await _tap(tester, find.byKey(const Key('ocr_models_toggle')));
      await tester.pumpAndSettle();
      expect(find.text('画廊使用中'), findsOneWidget);
      final tinyDownload = find.byKey(const Key('ocr_activate_tiny'));
      expect(tinyDownload, findsOneWidget);
      expect(find.text('下载'), findsOneWidget);
      await _tap(tester, tinyDownload);
      await tester.pump();
      expect(h.store.started, [OcrModel.tiny]);
      h.store.finish(OcrModel.tiny);
      await tester.pumpAndSettle();
      expect(h.service.selected, OcrModel.small);
      expect(h.service.enabled, isTrue);
      expect(h.service.readerEnabled, isTrue);
      expect(h.service.installed(OcrModel.tiny), isTrue);
      expect(find.text('画廊使用中'), findsOneWidget);
      expect(find.text('正文使用中'), findsOneWidget);
      expect(tinyDownload, findsNothing);
      expect(find.byKey(const Key('ocr_remove_tiny')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'hub master switch with no models opens the slim guide sheet instead of jumping away',
    (tester) async {
      final h = await _harness();
      await _pumpHub(tester, h, narrow: true);
      expect(find.byKey(const Key('device_hub')), findsOneWidget);
      expect(find.text('未启用'), findsNWidgets(2), reason: '图片识字与语义搜索');
      expect(find.text('已支持能力'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const Key('device_status_badge'))).width,
        lessThan(200),
      );
      final switchCenter = tester.getCenter(
        find.byKey(const Key('device_ocr_switch')),
      );
      final chevronCenter = tester.getCenter(
        find.byKey(const Key('device_chevron_ocr')),
      );
      expect((switchCenter.dy - chevronCenter.dy).abs(), lessThan(1));
      expect(find.text('后续新增的其他本机端侧能力将统一在此处展示与管理。'), findsOneWidget);
      await _tap(tester, find.byKey(const Key('device_ocr_switch')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('on_device_guide_sample')), findsOneWidget);
      expect(find.text('后台开启 · 35.7 MiB'), findsOneWidget);
      expect(
        find.byKey(const Key('on_device_guide_settings_link')),
        findsNothing,
      );
      expect(h.service.downloading, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'mobile scaffold owns the hub title without repeating the header',
    (tester) async {
      final h = await _harness(installed: {OcrModel.tiny});
      await h.service.activate(OcrModel.tiny);
      await _pumpHub(tester, h, narrow: true, showHubHeader: false);
      expect(find.text('端侧智能'), findsOneWidget);
      expect(find.text('ON-DEVICE INTELLIGENCE'), findsNothing);
      expect(find.text('6.0 MiB 本机模型'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'hub switch disables and re-enables installed model without contradiction',
    (tester) async {
      final h = await _harness(installed: {OcrModel.tiny});
      await h.service.activate(OcrModel.tiny);
      await _pumpHub(tester, h, narrow: true);
      expect(find.text('轻巧标准 (Tiny)'), findsOneWidget);
      expect(find.text('6.0 MiB 本机模型'), findsOneWidget);
      await _tap(tester, find.byKey(const Key('device_ocr_switch')));
      await tester.pumpAndSettle();
      expect(h.service.enabled, isFalse);
      expect(find.text('已关闭 · 保留 6.0 MiB'), findsOneWidget);
      await _tap(tester, find.byKey(const Key('device_ocr_switch')));
      await tester.pumpAndSettle();
      expect(h.service.enabled, isTrue);
      expect(find.text('轻巧标准 (Tiny)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
