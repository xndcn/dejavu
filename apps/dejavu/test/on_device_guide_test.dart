import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dejavu/core/adaptive_shell.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/app_update/app_update.dart';
import 'package:dejavu/core/device_guide.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/ocr/models.dart' show OcrModelStore;
import 'package:dejavu/core/ocr_service.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/semantic_service.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/profile/inbox_controller.dart';
import 'package:dejavu/features/settings/device_intelligence_panel.dart';
import 'package:dejavu/features/settings/settings_page.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_semantic_engine.dart';
import 'support/update_fixture.dart';

class _StubAdapter implements ForumAdapter {
  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{};
  @override
  Stream<SessionState> get sessionChanges => const Stream<SessionState>.empty();
  @override
  Future<Session> login(LoginRequest request) => throw UnimplementedError();
  @override
  Future<Session?> restoreSession() async => null;
  @override
  Future<void> logout() async {}
  @override
  Future<List<Board>> fetchBoards() async => const <Board>[];
  @override
  Future<ThreadListPage> fetchThreadList(
    String boardId, {
    int page = 1,
    ThreadListMode mode = ThreadListMode.latest,
    ThreadListTimeQuery? timeQuery,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) => throw UnimplementedError();
  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) => throw UnimplementedError();
  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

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
}

class _GuideOcr extends ChangeNotifier implements OcrService {
  bool _guide = true;
  @override
  bool get ready => true;
  @override
  bool get shouldShowGuidePrompt => _guide;
  void setGuide(bool value) {
    _guide = value;
    notifyListeners();
  }

  @override
  Future<void> markGuidePromptSeen() async => setGuide(false);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _GuideSemantic extends ChangeNotifier implements SemanticService {
  bool _guide = false;
  @override
  bool ready = true;
  @override
  bool get shouldShowGuidePrompt => _guide;
  void setGuide(bool value) {
    _guide = value;
    notifyListeners();
  }

  @override
  Future<void> markGuidePromptSeen() async => setGuide(false);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<AppDependencies> _makeDeps(
  Directory tmpDir,
  SharedPreferences prefs,
) async {
  final db = DejavuDatabase(NativeDatabase.memory());
  final adapter = _StubAdapter();
  final scheduler = RequestScheduler(
    minSpacing: Duration.zero,
    maxSpacing: Duration.zero,
  );
  final repo = ForumRepository(
    adapter: adapter,
    db: db,
    scheduler: scheduler,
    reparser: const DiscuzIsolateReparser(useIsolate: false),
  );
  return AppDependencies(
    adapter: adapter,
    database: db,
    scheduler: scheduler,
    repository: repo,
    prefetcher: Prefetcher(repo),
    summaryStore: DriftSummaryStore(db),
    hotRadarStore: DriftHotRadarStore(db),
    dailyDigestStore: DriftDailyDigestStore(db),
    usageLedger: DriftUsageLedger(db),
    cacheEvictor: CacheEvictor(db),
    historyPruner: HistoryPruner(db),
    avatarCache: AvatarDiskCache(tmpDir),
    prefs: prefs,
    secretStore: MemorySecretStore(),
    supportDirPath: tmpDir.path,
  );
}

typedef _GuideHarness = ({
  ProviderContainer container,
  OcrService service,
  _LocalModels store,
  SemanticService semantic,
  FakeModelStore semanticModels,
  AppDependencies deps,
  SharedPreferences prefs,
  Directory tmp,
});

Future<_GuideHarness> _settingsHarness({
  Map<String, Object> prefs = const {},
  Set<OcrModel>? installed,
  bool activateTiny = false,
  // Most cases are about image OCR alone.
  bool semanticSeen = true,
  int floors = 0,
}) async {
  final tmp = Directory.systemTemp.createTempSync('dejavu_guide_test_');
  SharedPreferences.setMockInitialValues({
    if (semanticSeen) 'semantic.guidePromptSeen': true,
    ...prefs,
  });
  final shared = await SharedPreferences.getInstance();
  final deps = await _makeDeps(tmp, shared);
  final store = _LocalModels(installed: installed);
  final service = OcrService(
    shared,
    null,
    archive: LocalImageTextStore(deps.database, '4d4y'),
    models: store,
  );
  await service.initialized;
  if (activateTiny) {
    await service.activate(OcrModel.tiny);
  }
  await deps.database.batch(
    (b) => b.insertAll(deps.database.postCacheTable, [
      for (var i = 0; i < floors; i++)
        PostCacheTableCompanion.insert(
          siteId: '4d4y',
          postId: '$i',
          threadId: 't',
          sortKey: i,
          authorName: 'a',
          authorId: '1',
          postedAtMs: 1,
          rawHtml: '',
          contentJson: '{}',
          parserVersion: 1,
          contentHash: 'h',
          fetchedAtMs: 1,
        ),
    ]),
  );
  final semanticModels = FakeModelStore()..gate = Completer<void>();
  final semantic = SemanticService(
    shared,
    corpus: SemanticCorpus(deps.database, '4d4y'),
    engine: FakeSemanticEngine(),
    models: semanticModels,
  );
  await semantic.initialized;
  final container = ProviderContainer(
    overrides: [
      appDependenciesProvider.overrideWithValue(deps),
      semanticServiceProvider.overrideWithValue(semantic),
      appSettingsProvider.overrideWith(
        () => AppSettingsController(
          prefs: shared,
          initialSecretStore: deps.secretStore,
          supportDirPath: tmp.path,
        ),
      ),
      ocrServiceProvider.overrideWithValue(service),
    ],
  );
  addTearDown(() async {
    container.dispose();
    service.dispose();
    semantic.dispose();
    deps.scheduler.close();
    await deps.database.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });
  return (
    container: container,
    service: service,
    store: store,
    semantic: semantic,
    semanticModels: semanticModels,
    deps: deps,
    prefs: shared,
    tmp: tmp,
  );
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 40)),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpSettings(
  WidgetTester tester,
  _GuideHarness h, {
  Size size = const Size(1100, 900),
  bool toMeTab = true,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  if (toMeTab) {
    h.container.read(activeNavTabProvider.notifier).set(2);
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: h.container,
      child: MaterialApp(
        theme: DejavuThemeFactory.materialTheme(
          DejavuThemeTokens.xuanPaper,
        ).copyWith(platform: TargetPlatform.linux),
        // Like the shell, which keeps only the page of the active tab.
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => ref.watch(activeNavTabProvider) == 2
                ? SettingsPage(onLoggedOut: () {})
                : const SizedBox.shrink(),
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
}

void main() {
  testWidgets(
    'first entry to Me shows a 316px guide sheet; later entries never show it again',
    (tester) async {
      final h = await _settingsHarness();
      await _pumpSettings(tester, h);
      expect(find.byKey(const Key('on_device_guide_sample')), findsOneWidget);
      expect(find.text('端侧智能 · 图片识字'), findsOneWidget);
      expect(find.text('帖子图片也能选字与搜索'), findsOneWidget);
      expect(find.text('城市阅读周刊'), findsOneWidget);
      expect(find.textContaining('22:30', findRichText: true), findsWidgets);
      expect(find.textContaining('Room 307', findRichText: true), findsWidgets);
      expect(find.text('长按选字'), findsOneWidget);
      expect(find.text('搜「Room 307」命中'), findsOneWidget);
      expect(find.text('轻巧标准'), findsOneWidget);
      expect(find.text('高精增强'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('on_device_guide_plan_high')),
          matching: find.text('推荐'),
        ),
        findsOneWidget,
      );
      expect(find.text('6.0 MiB · Tiny'), findsOneWidget);
      expect(find.text('35.7 MiB · 双模型'), findsOneWidget);
      expect(find.text('画廊 + 正文静默'), findsOneWidget);
      expect(find.text('高精画廊 + 正文静默'), findsOneWidget);
      expect(find.text('后台开启 · 35.7 MiB'), findsOneWidget);
      expect(find.text('本机离线 · 不上传图片'), findsOneWidget);
      expect(find.text('端侧设置 →'), findsOneWidget);
      final sheet = find.byType(EditorialSheetContainer);
      expect(sheet, findsOneWidget);
      expect(tester.getSize(sheet).width, 316);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const Key('on_device_guide_plan_lite')));
      await tester.pump();
      expect(find.text('后台开启 · 6.0 MiB'), findsOneWidget);
      await tester.tap(find.byKey(const Key('on_device_guide_plan_high')));
      await tester.pump();
      expect(find.text('后台开启 · 35.7 MiB'), findsOneWidget);
      await tester.tap(find.byKey(const Key('on_device_guide_later')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('on_device_guide_sample')), findsNothing);
      expect(h.service.shouldShowGuidePrompt, isFalse);
      expect(h.service.downloading, isNull);

      h.container.read(activeNavTabProvider.notifier).set(0);
      await tester.pumpAndSettle();
      h.container.read(activeNavTabProvider.notifier).set(2);
      await _settle(tester);
      expect(find.byKey(const Key('on_device_guide_sample')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'background start from guide updates the menu row and its determinate progress',
    (tester) async {
      final h = await _settingsHarness();
      await _pumpSettings(tester, h);
      await tester.tap(find.byKey(const Key('on_device_guide_plan_lite')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('on_device_guide_start')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('on_device_guide_sample')), findsNothing);
      expect(h.store.started, [OcrModel.tiny]);
      expect(h.service.downloading, OcrModel.tiny);
      expect(find.text('正在后台下载 Tiny · 42%'), findsOneWidget);
      expect(
        find.byKey(const Key('me_menu_on_device_progress')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      h.store.finish(OcrModel.tiny);
      await _settle(tester);
      expect(h.service.enabled, isTrue);
      expect(h.service.selected, OcrModel.tiny);
      expect(find.text('图片识字已开 · 轻巧标准 (Tiny)'), findsOneWidget);
      expect(find.byKey(const Key('me_menu_on_device_progress')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('guide settings link opens the OCR detail page', (tester) async {
    final h = await _settingsHarness();
    await _pumpSettings(tester, h);
    await tester.tap(find.byKey(const Key('on_device_guide_settings_link')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('on_device_guide_sample')), findsNothing);
    expect(
      h.container.read(meWorkspaceSectionProvider),
      MeWorkspaceSection.onDevice,
    );
    expect(h.container.read(devicePageProvider), DevicePage.ocr);
    expect(find.byKey(const Key('device_detail_ocr')), findsOneWidget);
    expect(find.byKey(const Key('device_back')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('old users who disabled OCR never see the guide', (tester) async {
    final off = await _settingsHarness(prefs: {'ocr.choice': 'off:tiny'});
    await _pumpSettings(tester, off);
    expect(find.byKey(const Key('on_device_guide_sample')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('already enabled users never see the guide', (tester) async {
    final enabled = await _settingsHarness(
      installed: {OcrModel.tiny},
      activateTiny: true,
    );
    await _pumpSettings(tester, enabled);
    expect(find.byKey(const Key('on_device_guide_sample')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop guide sheet dismisses from the backdrop', (
    tester,
  ) async {
    final h = await _settingsHarness();
    await _pumpSettings(tester, h);
    expect(find.byKey(const Key('on_device_guide_sample')), findsOneWidget);
    await tester.tapAt(const Offset(24, 24));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('on_device_guide_sample')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'mobile guide sheet fills the width and dismisses from the backdrop',
    (tester) async {
      final h = await _settingsHarness();
      await _pumpSettings(tester, h, size: const Size(390, 844));
      expect(find.byKey(const Key('on_device_guide_sample')), findsOneWidget);
      final sheet = find.byType(EditorialSheetContainer);
      expect(tester.getSize(sheet).width, 390);
      await tester.tapAt(const Offset(195, 24));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('on_device_guide_sample')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'guide sheet scrolls cleanly at 320x568 1.5x with zero overflow',
    (tester) async {
      final h = await _settingsHarness();
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pumpSettings(tester, h, size: const Size(320, 568));
      expect(find.byKey(const Key('on_device_guide_sample')), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(
        find.descendant(
          of: find.byType(EditorialSheetContainer),
          matching: find.byType(SingleChildScrollView),
        ),
        findsOneWidget,
      );
      await tester.ensureVisible(
        find.byKey(const Key('on_device_guide_later')),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('on_device_guide_later')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('on_device_guide_sample')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'choosing high plan in the guide enables silent reading and downloads both models',
    (tester) async {
      final h = await _settingsHarness(prefs: {'ocr.autoReader': false});
      await _pumpSettings(tester, h);
      expect(h.service.autoOcr, isFalse);
      await tester.tap(find.byKey(const Key('on_device_guide_start')));
      await tester.pumpAndSettle();
      expect(h.service.autoOcr, isTrue);
      expect(h.store.started, [OcrModel.small]);
      expect(h.service.downloadingModels, [OcrModel.small, OcrModel.tiny]);
      h.store.finish(OcrModel.small);
      await tester.pump();
      await tester.pump();
      expect(h.store.started, [OcrModel.small, OcrModel.tiny]);
      h.store.finish(OcrModel.tiny);
      await _settle(tester);
      expect(h.service.enabled, isTrue);
      expect(h.service.selected, OcrModel.small);
      expect(h.service.readerEnabled, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  Finder key(String name) => find.byKey(Key(name));

  Future<void> toOverviewAgain(WidgetTester tester, _GuideHarness h) async {
    h.container.read(activeNavTabProvider.notifier).set(0);
    await tester.pumpAndSettle();
    h.container.read(activeNavTabProvider.notifier).set(2);
    await _settle(tester);
  }

  testWidgets('a new installation gets one guide with both abilities on', (
    tester,
  ) async {
    final h = await _settingsHarness(semanticSeen: false);
    await _pumpSettings(tester, h, size: const Size(390, 844));
    expect(find.text('图里的字、忘了的话，都能搜到'), findsOneWidget);
    expect(find.text('后台开启两项 · 58.7 MiB'), findsOneWidget);
    expect(find.textContaining('层楼'), findsNothing, reason: '没有历史就不写数量');
    expect(h.container.read(deviceGuideProvider).pending, isFalse);

    await tester.tap(key('on_device_guide_plan_lite'));
    await tester.pump();
    expect(find.text('后台开启两项 · 29.0 MiB'), findsOneWidget);
    await tester.tap(key('on_device_guide_plan_high'));
    await tester.pump();

    await tester.tap(key('on_device_guide_start'));
    await tester.pumpAndSettle();
    expect(h.store.started, [OcrModel.small]);
    expect(h.semantic.downloading, isTrue);
    expect(find.text('已在后台下载，不影响浏览'), findsOneWidget);
    h.container.read(activeNavTabProvider.notifier).set(0);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPage), findsNothing);
    await tester.tap(find.text('查看进度'));
    await tester.pumpAndSettle();
    expect(h.container.read(activeNavTabProvider), 2);
    expect(key('device_hub'), findsOneWidget);
    expect(find.text('正在下载 42%'), findsOneWidget);

    h.semanticModels.gate!.complete();
    h.store.finish(OcrModel.small);
    await _settle(tester);
    h.store.finish(OcrModel.tiny);
    await _settle(tester);
    expect(h.semantic.enabled, isTrue);
    expect(h.service.enabled, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await h.semantic.setPaused(true);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('either ability can be left out of the combined guide', (
    tester,
  ) async {
    final h = await _settingsHarness(semanticSeen: false);
    await _pumpSettings(tester, h);
    expect(tester.getSize(find.byType(EditorialSheetContainer)).width, 316);
    await tester.tap(key('on_device_guide_option_semantic'));
    await tester.pump();
    expect(find.text('后台开启 · 35.7 MiB'), findsOneWidget);
    await tester.tap(find.text('图片识字').last);
    await tester.pump();
    expect(find.text('至少选一项'), findsOneWidget);
    expect(key('on_device_guide_plan_lite'), findsNothing);
    await tester.tap(key('on_device_guide_start'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(EditorialSheetContainer), findsOneWidget);
    await tester.tap(key('on_device_guide_option_semantic'));
    await tester.pump();
    await tester.tap(key('on_device_guide_start'));
    await tester.pumpAndSettle();
    expect(h.store.started, isEmpty);
    expect(h.semantic.downloading, isTrue);
    h.semantic.cancelDownload();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('dismissing the combined guide settles both for good', (
    tester,
  ) async {
    final h = await _settingsHarness(semanticSeen: false);
    await _pumpSettings(tester, h);
    await tester.tap(key('on_device_guide_later'));
    await tester.pumpAndSettle();
    await toOverviewAgain(tester, h);
    expect(find.byType(EditorialSheetContainer), findsNothing);
    expect(h.prefs.getBool('ocr.guidePromptSeen'), isTrue);
    expect(h.prefs.getBool('semantic.guidePromptSeen'), isTrue);
  });

  for (final (name, prefs, installed, tail) in [
    (
      'OCR in use',
      <String, Object>{'ocr.guidePromptSeen': true},
      {OcrModel.tiny},
      '，图片里认出的文字也一起收录。',
    ),
    (
      'OCR put off',
      <String, Object>{'ocr.guidePromptSeen': true},
      <OcrModel>{},
      '。',
    ),
    (
      'OCR turned off',
      <String, Object>{'ocr.choice': 'off:tiny'},
      <OcrModel>{},
      '。',
    ),
  ]) {
    testWidgets('an upgrade with $name introduces semantic search only', (
      tester,
    ) async {
      final h = await _settingsHarness(
        semanticSeen: false,
        prefs: prefs,
        installed: installed,
        activateTiny: installed.isNotEmpty,
        floors: 1234,
      );
      await _pumpSettings(tester, h, size: const Size(390, 844));
      expect(find.text('忘了原话，也能找到'), findsOneWidget);
      expect(find.text('会在空闲时整理本机缓存的约 1,200 层楼$tail'), findsOneWidget);
      expect(find.text('后台开启 · 23.0 MiB'), findsOneWidget);
      expect(key('on_device_guide_sample'), findsNothing);

      // The sample moves to similar search once, then obeys the reader.
      EditorialSegmentedControl<bool> mode() =>
          tester.widget(key('on_device_guide_semantic_mode'));
      expect(mode().selected, isFalse);
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();
      expect(mode().selected, isTrue);
      await tester.tap(find.text('精确'));
      await tester.pumpAndSettle();
      expect(mode().selected, isFalse);

      await tester.tap(key('on_device_guide_settings_link'));
      await tester.pumpAndSettle();
      expect(key('device_detail_semantic'), findsOneWidget);
      expect(h.container.read(deviceGuideProvider).pending, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('an upgrade that saw no guide gets both, with the history', (
    tester,
  ) async {
    final h = await _settingsHarness(semanticSeen: false, floors: 1000);
    await _pumpSettings(tester, h);
    expect(find.text('后台开启两项 · 58.7 MiB'), findsOneWidget);
    expect(find.textContaining('约 1,000 层楼'), findsOneWidget);
  });

  testWidgets('semantic search enabled elsewhere leaves only image OCR', (
    tester,
  ) async {
    final h = await _settingsHarness(
      semanticSeen: false,
      prefs: {'semantic.enabled': true},
    );
    await _pumpSettings(tester, h);
    expect(find.text('帖子图片也能选字与搜索'), findsOneWidget);
  });

  testWidgets('the switch reuses the card, which then stays away', (
    tester,
  ) async {
    final h = await _settingsHarness(
      semanticSeen: false,
      prefs: {'ocr.guidePromptSeen': true},
    );
    h.container
        .read(meWorkspaceSectionProvider.notifier)
        .set(MeWorkspaceSection.onDevice);
    await _pumpSettings(tester, h);
    expect(find.byType(EditorialSheetContainer), findsNothing);
    // Impatient taps while a busy database delays the count open one card.
    final busy = Completer<void>();
    final writing = h.deps.database.transaction(() => busy.future);
    await tester.tap(key('device_semantic_switch'));
    await tester.tap(key('device_semantic_switch'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(EditorialSheetContainer), findsNothing);
    // It does not wait for ever either.
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.text('忘了原话，也能找到'), findsOneWidget);
    expect(key('on_device_guide_settings_link'), findsNothing);
    busy.complete();
    await writing;
    await tester.tap(key('on_device_guide_later'));
    await tester.pumpAndSettle();
    expect(find.byType(EditorialSheetContainer), findsNothing);
    expect(h.semantic.downloading, isFalse);
    h.container
        .read(meWorkspaceSectionProvider.notifier)
        .set(MeWorkspaceSection.overview);
    await _settle(tester);
    expect(find.byType(EditorialSheetContainer), findsNothing);
  });

  for (final ocrSeen in [false, true]) {
    testWidgets('guide with semantic search fits 320x568 at 1.5x ($ocrSeen)', (
      tester,
    ) async {
      final h = await _settingsHarness(
        semanticSeen: false,
        prefs: {'ocr.guidePromptSeen': ocrSeen},
        floors: 1500,
      );
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pumpSettings(tester, h, size: const Size(320, 568));
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(key('on_device_guide_later'));
      await tester.pumpAndSettle();
      await tester.tap(key('on_device_guide_later'));
      await tester.pumpAndSettle();
      expect(find.byType(EditorialSheetContainer), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'mobile on-device uses one app bar back target and desktop keeps the breadcrumb',
    (tester) async {
      final h = await _settingsHarness(prefs: {'ocr.choice': 'off:tiny'});
      h.container
          .read(meWorkspaceSectionProvider.notifier)
          .set(MeWorkspaceSection.onDevice);
      await _pumpSettings(tester, h, size: const Size(412, 915));
      expect(find.text('端侧智能'), findsWidgets);
      expect(find.text('ON DEVICE'), findsOneWidget);
      expect(find.byKey(const Key('device_back')), findsNothing);
      await tester.tap(find.byKey(const Key('device_open_ocr')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('device_detail_ocr')), findsOneWidget);
      expect(find.byKey(const Key('device_back')), findsNothing);
      expect(find.text('ON DEVICE · 图片识字'), findsOneWidget);
      expect(find.text('图片识字'), findsWidgets);
      await tester.tap(find.byIcon(FLucideIcons.arrowLeft));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('device_hub')), findsOneWidget);
      expect(find.text('ON DEVICE'), findsOneWidget);
      await tester.tap(find.byKey(const Key('device_open_ocr')));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('device_hub')), findsOneWidget);
      await tester.tap(find.byIcon(FLucideIcons.arrowLeft));
      await tester.pumpAndSettle();
      expect(
        h.container.read(meWorkspaceSectionProvider),
        MeWorkspaceSection.overview,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'My nav attention dot respects community priority, guide voice, update badge and clearing',
    (tester) async {
      final tmp = Directory.systemTemp.createTempSync('dejavu_nav_guide_');
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final deps = await _makeDeps(tmp, prefs);
      final ocr = _GuideOcr();
      final semantic = _GuideSemantic();
      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
              supportDirPath: tmp.path,
            ),
          ),
          ocrServiceProvider.overrideWithValue(ocr),
          semanticServiceProvider.overrideWithValue(semantic),
        ],
      );
      addTearDown(() async {
        container.dispose();
        ocr.dispose();
        semantic.dispose();
        deps.scheduler.close();
        await deps.database.close();
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      Widget wrap(Size size, TargetPlatform platform) {
        return UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ).copyWith(platform: platform),
            home: FTheme(
              data: DejavuThemeFactory.foruiTheme(
                DejavuThemeTokens.xuanPaper,
                isTouch: size.width < 760,
              ),
              child: AdaptiveWorkspaceShell(
                enableWindowControls: false,
                feedBuilder: (_, _) => const Text('FEED'),
                readerBuilder: (_, _) => const Text('READER'),
                aiSidePaneBuilder: (_, _) => const Text('AI'),
                intelligenceHubBuilder: (_) => const Text('HUB'),
                settingsBuilder: (_) => const Text('ME'),
                onOpenCommandPalette: () {},
                onMobileOpenThread: (_) {},
              ),
            ),
          ),
        );
      }

      await tester.binding.setSurfaceSize(const Size(412, 840));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        wrap(const Size(412, 840), TargetPlatform.android),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('mobile_nav_guide_dot')), findsOneWidget);
      expect(find.byKey(const Key('mobile_nav_me_dot')), findsNothing);

      final inbox = container.read(inboxProvider);
      inbox.unread.add('1');
      inbox.touch();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('mobile_nav_me_dot')), findsOneWidget);
      expect(find.byKey(const Key('mobile_nav_guide_dot')), findsNothing);

      ocr.setGuide(false);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('mobile_nav_me_dot')), findsOneWidget);
      expect(find.byKey(const Key('mobile_nav_guide_dot')), findsNothing);

      inbox.unread.clear();
      inbox.touch();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('mobile_nav_me_dot')), findsNothing);
      expect(find.byKey(const Key('mobile_nav_guide_dot')), findsNothing);

      ocr.setGuide(true);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('mobile_nav_guide_dot')), findsOneWidget);
      final updates = container.read(appUpdateProvider);
      await prefs.setString(
        'appUpdateCachedReleaseJson',
        jsonEncode(updateJson(tag: newerTag)),
      );
      await updates.initialize();
      await tester.pumpAndSettle();
      final arrow = find.byKey(const Key('mobile_nav_update_badge'));
      expect(arrow, findsOneWidget);
      expect(
        tester.getRect(find.byKey(const Key('mobile_nav_guide_dot'))).right,
        lessThan(tester.getRect(arrow).left),
      );
      await updates.skip();
      await tester.pumpAndSettle();
      await ocr.markGuidePromptSeen();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('mobile_nav_guide_dot')), findsNothing);

      // Readers who settled OCR long ago get the dot for semantic search.
      semantic.setGuide(true);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('mobile_nav_guide_dot')), findsOneWidget);
      semantic
        ..ready = false
        ..setGuide(true);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('mobile_nav_guide_dot')), findsNothing);
      semantic.ready = true;
      await semantic.markGuidePromptSeen();
      await tester.pumpAndSettle();

      // Touch rail (phone landscape) uses the same accentAi guide dot.
      ocr.setGuide(true);
      await tester.binding.setSurfaceSize(const Size(900, 420));
      await tester.pumpWidget(
        wrap(const Size(900, 420), TargetPlatform.android),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('touch_rail_guide_dot')), findsOneWidget);
      expect(find.byKey(const Key('touch_rail_me_dot')), findsNothing);

      // Desktop rail keeps the guide dot and appends the tooltip hint.
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      await tester.pumpWidget(
        wrap(const Size(1440, 900), TargetPlatform.linux),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('desktop_rail_guide_dot')), findsOneWidget);
      expect(find.byTooltip('我的档案与偏好设置 · 可开启端侧智能'), findsOneWidget);
      await ocr.markGuidePromptSeen();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('desktop_rail_guide_dot')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
