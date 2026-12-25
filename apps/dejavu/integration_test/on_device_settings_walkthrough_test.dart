// Opt-in dual-platform walkthrough for 「我的 → 端侧智能」方案 B.
// Only the model transfer is stubbed; the real SettingsPage, guide sheet,
// navigation rail/back bar and all themes are rendered on Linux and Android.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/ocr/models.dart' show OcrModelStore;
import 'package:dejavu/core/ocr_service.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/settings/settings_page.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _out = String.fromEnvironment('ON_DEVICE_WALK_OUT');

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

class _StagedModels extends OcrModelStore {
  _StagedModels(super.root);
  final installed = <OcrModel>{};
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
    gates.remove(model);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('on-device settings plan B dual-platform walkthrough', (
    tester,
  ) async {
    final capture = GlobalKey();
    final tmp = await Directory.systemTemp.createTemp('on-device-walk-');
    final outDir = Directory(
      _out.isEmpty ? '${Directory.systemTemp.path}/on_device_walk' : _out,
    );
    Future<void> settle([int ms = 320]) async {
      await tester.pump();
      await tester.pump(Duration(milliseconds: ms));
      await tester.pump();
    }

    Future<void> snap(String name) async {
      debugPrint('ON DEVICE WALK $name');
      await outDir.create(recursive: true);
      await tester.pump();
      final boundary =
          capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final shot = await boundary.toImage(
        pixelRatio: Platform.isAndroid ? 2 : 1,
      );
      final png = await shot.toByteData(format: ui.ImageByteFormat.png);
      shot.dispose();
      final bytes = png!.buffer.asUint8List();
      await File('${outDir.path}/$name.png').writeAsBytes(bytes);
      if (const bool.fromEnvironment('ON_DEVICE_WALK_B64') &&
          const {
            '01-guide',
            '04-hub',
            '05-detail-lite',
            '07-detail-high',
            '10-missing-tiny',
            '12-sample',
          }.contains(name)) {
        final b64 = base64Encode(bytes);
        for (var i = 0; i < b64.length; i += 700) {
          final end = math.min(i + 700, b64.length);
          debugPrint('ONDEVICE_SHOT $name $i ${b64.substring(i, end)}');
        }
      }
    }

    Future<void> until(bool Function() ready, String step) async {
      final watch = Stopwatch()..start();
      while (!ready()) {
        if (watch.elapsed > const Duration(seconds: 20)) {
          await snap('error-$step');
          fail('Timeout at $step');
        }
        await tester.pump(const Duration(milliseconds: 40));
      }
    }

    Finder key(String name) => find.byKey(Key(name));
    Future<void> reveal(Finder target) async {
      if (target.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          target,
          260,
          scrollable: find.byType(Scrollable).first,
          maxScrolls: 30,
        );
        await settle();
      }
      await tester.ensureVisible(target.first);
      await settle(120);
    }

    Future<void> tap(Finder target) async {
      await reveal(target);
      await tester.tap(target.first);
      await settle();
    }

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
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
    final deps = AppDependencies(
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
      avatarCache: AvatarDiskCache(tmp),
      prefs: prefs,
      secretStore: MemorySecretStore(),
      supportDirPath: tmp.path,
    );
    final store = _StagedModels(tmp);
    final service = OcrService(
      prefs,
      null,
      archive: LocalImageTextStore(db, '4d4y'),
      models: store,
    );
    await service.initialized;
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
        ocrServiceProvider.overrideWithValue(service),
      ],
    );
    addTearDown(() async {
      container.dispose();
      service.dispose();
      scheduler.close();
      await db.close();
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
    container.read(activeNavTabProvider.notifier).set(2);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: RepaintBoundary(
          key: capture,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(body: SettingsPage(onLoggedOut: () {})),
          ),
        ),
      ),
    );
    await until(
      () => key('on_device_guide_option_semantic').evaluate().isNotEmpty,
      'guide',
    );
    await settle(400);
    await snap('01-guide');
    // Only OCR models are staged here, so semantic search is left out.
    await tap(key('on_device_guide_option_semantic'));
    await snap('01-guide-ocr-only');

    // Pick lite explicitly (high is the default recommendation) to exercise
    // the Tiny-only path, then verify menu progress.
    await tap(key('on_device_guide_plan_lite'));
    await tap(key('on_device_guide_start'));
    await until(() => service.downloading == OcrModel.tiny, 'lite-progress');
    await settle();
    await snap('02-started');
    await reveal(key('me_menu_on_device'));
    await settle();
    await snap('02-menu-progress');
    store.finish(OcrModel.tiny);
    await until(() => service.enabled, 'lite-enabled');
    await reveal(key('me_menu_on_device'));
    await settle();
    await snap('03-menu-enabled');

    await tap(key('me_menu_on_device'));
    await until(() => key('device_hub').evaluate().isNotEmpty, 'hub');
    await settle();
    await snap('04-hub');

    await tap(key('device_open_ocr'));
    await until(() => key('ocr_plan_high').evaluate().isNotEmpty, 'detail');
    await settle();
    await snap('05-detail-lite');

    // Upgrade to high plan: Small downloads, Tiny is already installed.
    await tap(key('ocr_plan_high'));
    await until(() => service.downloading == OcrModel.small, 'high-progress');
    await settle();
    await snap('06-progress');
    store.finish(OcrModel.small);
    await until(
      () => service.selected == OcrModel.small && service.enabled,
      'high-enabled',
    );
    await settle();
    await snap('07-detail-high');

    await tap(key('ocr_models_toggle'));
    await settle();
    await snap('08-models');

    await tap(key('ocr_remove_tiny'));
    await until(
      () => key('ocr_confirm_remove').evaluate().isNotEmpty,
      'remove-confirm',
    );
    await settle();
    await snap('09-remove-confirm');
    await tap(key('ocr_confirm_remove'));
    await until(
      () => key('ocr_install_reader').evaluate().isNotEmpty,
      'missing-tiny',
    );
    await settle();
    await snap('10-missing-tiny');

    await tap(key('ocr_install_reader'));
    await until(() => service.downloading == OcrModel.tiny, 'refill-progress');
    store.finish(OcrModel.tiny);
    await until(() => service.readerEnabled, 'refilled');
    await settle();
    await snap('11-refilled');

    await tap(key('ocr_sample_toggle'));
    await settle();
    await snap('12-sample');
    debugPrint('ON DEVICE WALK OUT ${outDir.path}');
    if (const bool.fromEnvironment('ON_DEVICE_WALK_HOLD')) {
      final hold = Stopwatch()..start();
      while (hold.elapsed < const Duration(seconds: 25)) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await settle();
  }, timeout: const Timeout(Duration(minutes: 4)));
}
