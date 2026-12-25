// Opt-in native reader, search and gallery walk. Only the forum and model
// transport are fixtures. Both model manifests are verified by OcrModelStore.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/core/ocr/engine.dart';
import 'package:dejavu/core/ocr/models.dart';
import 'package:dejavu/core/ocr_service.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/gallery/image_gallery_page.dart';
import 'package:dejavu/features/gallery/image_progress.dart';
import 'package:dejavu/features/reader/post_image.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:dejavu/features/search/unified_search_sheet.dart';
import 'package:dejavu/features/settings/device_intelligence_panel.dart';
import 'package:dejavu/features/settings/settings_subpages.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support/image_fixtures.dart';

const _port = int.fromEnvironment('OCR_WALK_PORT');
const _out = String.fromEnvironment('OCR_WALK_OUT');
const _title = '周末有人一起去夜读吗？';
String _url(String id) => 'https://forum.test/$id.png';

class _Forum implements ForumAdapter {
  @override
  String get siteId => '4d4y';
  @override
  Set<ForumCapability> get capabilities => {};
  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://forum.test/thread/$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) async => ThreadPage(
    threadId: threadId,
    boardId: '2',
    title: _title,
    page: 1,
    totalPages: 1,
    posts: [
      Post(
        id: '${threadId}01',
        sortKey: 1,
        floor: 1,
        authorName: '松间客',
        authorId: '8',
        postedAt: DateTime(2026, 12, 18, 16, 40),
        rawHtml: '',
        contentHash: threadId,
        content: Content([
          TextBlock(const [TextRun('这是活动通知，报名时间和地点都在图里。')]),
          ImageBlock(
            url: _url(threadId),
            thumbUrl: _url('thumb-$threadId'),
            width: 1120,
            height: 508,
          ),
        ]),
      ),
    ],
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<Uint8List> _thumbnail(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes, targetWidth: 650);
  final image = (await codec.getNextFrame()).image;
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  codec.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'native reader OCR, search and gallery promotion',
    (tester) async {
      final capture = GlobalKey();
      final nav = GlobalKey<NavigatorState>();
      Future<void> settle([int ms = 300]) async {
        await tester.pump();
        await tester.pump(Duration(milliseconds: ms));
        await tester.pump();
      }

      Future<void> snap(String name) async {
        debugPrint('OCR WALK $name');
        if (_out.isEmpty) return;
        await Directory(_out).create(recursive: true);
        await tester.pump();
        final boundary =
            capture.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final shot = await boundary.toImage(
          pixelRatio: Platform.isAndroid ? 2 : 1,
        );
        final png = await shot.toByteData(format: ui.ImageByteFormat.png);
        shot.dispose();
        await File('$_out/$name.png').writeAsBytes(png!.buffer.asUint8List());
      }

      Future<void> until(bool Function() ready, String step) async {
        final watch = Stopwatch()..start();
        while (!ready()) {
          if (watch.elapsed > const Duration(seconds: 35)) {
            await snap('error-$step');
            fail('Timeout at $step');
          }
          await tester.pump(const Duration(milliseconds: 30));
        }
      }

      Finder key(String name) => find.byKey(Key(name));
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target.first);
        await settle(100);
        await tester.tap(target.first);
        await settle();
      }

      SharedPreferences.setMockInitialValues({
        'autoFullImageMode': 'off',
        'aiEnabled': false,
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final temp = await Directory.systemTemp.createTemp('reader-ocr-');
      final fixture = await ImageStoreFixture.create();
      final sample = Uint8List.sublistView(
        await rootBundle.load('assets/images/ocr_sample.png'),
      );
      final preview = await _thumbnail(sample);
      for (final id in ['11', '12']) {
        fixture.http.reply(_url(id), sample);
        fixture.http.reply(_url('thumb-$id'), preview);
      }
      final adapter = _Forum();
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      final repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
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
        avatarCache: AvatarDiskCache(temp),
        imageStore: fixture.store,
        networkPolicy: NetworkPolicyMonitor(changes: const Stream.empty()),
        prefs: prefs,
        secretStore: MemorySecretStore(),
      );
      final client = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              for (final m in OcrModel.values) {
                for (final asset in m.assets) {
                  if (options.path == asset.url(m) ||
                      options.path == asset.mirror(m)) {
                    options.path =
                        'http://127.0.0.1:$_port/${m.name}/${asset.role}.${asset.ext}';
                    handler.next(options);
                    return;
                  }
                }
              }
              throw StateError('Unexpected model request');
            },
          ),
        );
      final calls = <(OcrModel, int)>[];
      final warmed = <OcrModel>[];
      final service = OcrService(
        prefs,
        temp,
        models: OcrModelStore(temp, client: client),
        archive: LocalImageTextStore(db, '4d4y'),
        runner: (dir, model, bytes, avif, progress, token) async {
          calls.add((model, bytes.length));
          debugPrint('OCR RUN ${model.name} bytes=${bytes.length}');
          final doc = await runOcr(dir, model, bytes, avif, progress, token);
          final timing = doc.timing;
          debugPrint(
            'OCR DONE ${model.name} provider=${timing?.provider} '
            'available=${timing?.availableProviders.join(',')} '
            'reused=${timing?.sessionReused} total=${timing?.totalMs.round()}ms '
            'det=${timing?.detModelMs.round()}ms rec=${timing?.recModelMs.round()}ms',
          );
          return doc;
        },
        // Enabling OCR runs this on its own, before any image is recognized.
        prewarm: (dir, model) async {
          await warmUpOcr(dir, model);
          warmed.add(model);
          debugPrint('OCR WARM ${model.name}');
        },
      );
      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          ocrServiceProvider.overrideWithValue(service),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
      );
      addTearDown(() async {
        container.dispose();
        service.dispose();
        scheduler.close();
        deps.networkPolicy.dispose();
        await fixture.dispose();
        await db.close();
        await temp.delete(recursive: true);
      });
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: RepaintBoundary(
            key: capture,
            child: MaterialApp(
              navigatorKey: nav,
              debugShowCheckedModeBanner: false,
              theme: DejavuThemeFactory.materialTheme(
                DejavuThemeTokens.xuanPaper,
              ),
              home: const EditorialSettingsSubpageScaffold(
                title: '端侧智能',
                kicker: 'ON DEVICE',
                child: DeviceIntelligencePanel(),
              ),
            ),
          ),
        ),
      );
      await until(
        () => key('device_open_ocr').evaluate().isNotEmpty,
        'settings',
      );
      expect(service.autoOcr, isTrue);
      await tap(key('device_open_ocr'));
      await until(
        () => key('ocr_plan_high').evaluate().isNotEmpty,
        'ocr-detail',
      );
      // Install Small alone first: turn silent reading off, choose the high plan.
      await tap(key('ocr_auto_reader_switch'));
      await until(() => !service.autoOcr, 'auto-off');
      await tap(key('ocr_plan_high'));
      await until(() => service.enabled || service.error != null, 'small');
      expect(service.error, isNull);
      expect(service.selected, OcrModel.small);
      await tester.ensureVisible(find.text('图片识字').first);
      await settle();
      await snap('01-small');
      // Turning silent reading on with Small selected asks to add Tiny only.
      await tap(key('ocr_auto_reader_switch'));
      await until(
        () => key('ocr_confirm_reader_tiny').evaluate().isNotEmpty,
        'reader-confirm',
      );
      await tap(key('ocr_confirm_reader_tiny'));
      await until(() => service.readerEnabled || service.error != null, 'tiny');
      expect(service.error, isNull);
      expect(service.selected, OcrModel.small);
      await tester.ensureVisible(find.text('图片识字').first);
      await settle();
      await snap('02-enabled');
      await tap(key('ocr_auto_reader_switch'));
      await until(() => !service.autoOcr, 'reader-off');
      expect(service.readerEnabled, isFalse);
      expect(service.enabled, isTrue);
      await tap(key('ocr_auto_reader_switch'));
      await until(() => service.autoOcr, 'reader-on');
      expect(service.readerEnabled, isTrue);
      final search = UnifiedLocalSearchStore(db, siteId: '4d4y');

      Future<void> openReader(String id) async {
        unawaited(
          nav.currentState!.push<void>(
            MaterialPageRoute(
              builder: (_) => Scaffold(
                body: SafeArea(
                  child: ThreadReaderPane(
                    isWide: Platform.isLinux,
                    selection: ThreadSelection(
                      threadId: id,
                      initialTitle: _title,
                      boardId: '2',
                      locator: const PageNumber(1),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await until(
          () => key('reader_ocr_progress').evaluate().isNotEmpty,
          'reader-$id',
        );
        final progress = key('reader_ocr_progress');
        await until(
          () =>
              progress.evaluate().isEmpty ||
              (tester.widget<ImageProgress>(progress).fraction ?? 0) >= .35,
          'progress-$id',
        );
        if (progress.evaluate().isNotEmpty) await snap('03-progress-$id');
        await until(
          () => key('reader_ocr_progress').evaluate().isEmpty,
          'indexed-$id',
        );
        await settle();
        await snap('04-reader-$id');
      }

      Future<void> check(String id, OcrModel model, bool thumb) async {
        final row = (await db.select(db.localImageSourceTable).get())
            .singleWhere((s) => s.threadId == id);
        expect(row.model, model.archiveId);
        expect(row.thumbnail, thumb);
        expect(row.imageKey, forumImageKey(_url(id)));
        expect(
          (await search.searchThreadCachedPages(
            id,
            '图书馆',
          )).hits.single.isLocalImageText,
          isTrue,
        );
        debugPrint(
          'OCR SEARCH tid=$id model=${row.model} thumb=${row.thumbnail}',
        );
      }

      Future<void> global(String label) async {
        ThreadSelection? hit;
        unawaited(
          nav.currentState!.push(
            UnifiedSearchSurface.createRoute(
              tester.element(find.byType(PostImage)),
              onOpenThread: (v) => hit = v,
              launchArgs: const UnifiedSearchLaunchArgs(initialQuery: '图书馆'),
            ),
          ),
        );
        final result = key('search_hit_ocr_1101_${forumImageKey(_url('11'))}');
        await until(() => result.evaluate().isNotEmpty, 'global-$label');
        await settle(450);
        await snap('05-search-$label');
        expect(
          find.descendant(of: result, matching: find.byType(Image)),
          findsOneWidget,
        );
        await tap(result);
        expect(hit?.locator, const ContainingPost('1101'));
        expect(hit?.spotlightIsAi, isFalse);
      }

      Future<void> gallery(String id, OcrModel model) async {
        await tap(find.byType(PostImage));
        await until(
          () => service.watch(_url(id)).value.document != null,
          'gallery-$id',
        );
        await settle(500);
        await tap(find.text('文字'));
        await until(
          () => find
              .textContaining('图书馆', findRichText: true)
              .evaluate()
              .isNotEmpty,
          'text-$id',
        );
        await snap('06-gallery-$id');
        await check(id, model, false);
        await tester.binding.handlePopRoute();
        await settle();
        if (find.byType(ImageGalleryPage).evaluate().isNotEmpty) {
          await tester.binding.handlePopRoute();
          await settle(500);
        }
        await until(
          () => find.byType(PostImage).evaluate().isNotEmpty,
          'return-$id',
        );
      }

      await openReader('11');
      expect(fixture.http.requests.map((r) => r.uri.toString()), [
        _url('thumb-11'),
      ]);
      expect(calls, [(OcrModel.tiny, preview.length)]);
      await check('11', OcrModel.tiny, true);
      await tap(key('reader_find_toggle_btn'));
      await tester.enterText(key('reader_find_input'), '图书馆');
      await until(
        () => find.textContaining('图片文字 · 1/1').evaluate().isNotEmpty,
        'in-thread',
      );
      await settle();
      await snap('05-in-thread');
      await tap(key('reader_find_close_btn'));
      await settle();
      await global('preview');
      await gallery('11', OcrModel.small);
      await global('original');
      await gallery('11', OcrModel.small);
      expect(calls, [
        (OcrModel.tiny, preview.length),
        (OcrModel.small, sample.length),
      ]);
      expect(fixture.http.requests, hasLength(2));
      await check('11', OcrModel.small, false);
      nav.currentState!.pop();
      await settle(550);
      await tap(key('ocr_plan_lite'));
      await until(
        () => service.selected == OcrModel.tiny && service.enabled,
        'switch-tiny',
      );
      await container
          .read(appSettingsProvider.notifier)
          .updateAppearance(autoFullImageMode: AutoFullImageMode.always);
      await openReader('12');
      await check('12', OcrModel.tiny, false);
      await gallery('12', OcrModel.tiny);
      expect(calls, [
        (OcrModel.tiny, preview.length),
        (OcrModel.small, sample.length),
        (OcrModel.tiny, sample.length),
      ]);
      expect(
        fixture.http.requests.where((r) => r.uri.toString() == _url('12')),
        hasLength(1),
      );
      final runtime = await inspectOcrRuntime();
      debugPrint('OCR RUNTIME ${runtime.ortVersion}');
      // Keep in step with android/app/build.gradle.kts.
      if (Platform.isAndroid) expect(runtime.ortVersion, '1.28.0');
      expect(warmed, contains(OcrModel.small));
      for (final model in OcrModel.values) {
        expect(prefs.getString('ocr.probe.${model.name}'), startsWith('ok|'));
      }
      final probe = await service.diagnose(sample, source: 'walk');
      expect(probe.timing?.sessionReused, isTrue);
      expect(service.diagnostics.latest?.source, 'walk');
      debugPrint(
        'OCR REUSE provider=${probe.timing?.provider} '
        'reused=${probe.timing?.sessionReused} '
        'total=${probe.timing?.totalMs.round()}ms',
      );
      debugPrint(
        'OCR PASS calls=$calls requests=${fixture.http.requests.length}',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await settle();
    },
    skip: _port == 0,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
