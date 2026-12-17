import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/ai_task_orchestrator.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/forum_image_store.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/core/video_metadata_cache.dart';
import 'package:dejavu/features/ai_studio/ai_task_companion_widgets.dart';
import 'package:dejavu/features/reader/editorial_video_widgets.dart';
import 'package:dejavu/features/reader/video_player_backend.dart';
import 'package:dejavu/features/settings/model_price_panel.dart';
import 'package:dejavu/features/settings/settings_subpages.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:dio/dio.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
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

class _Offline implements ForumAdapter {
  @override
  String get siteId => '4d4y';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _cover = 'https://example.invalid/cover.png';
const _video = 'https://www.bilibili.com/video/BV1xx411c7mD';
const _endpoint = 'https://api.example.invalid/v1';

ModelsDevCatalog _catalog(int price) => ModelsDevCatalog.fromJson({
  'sample': {
    'api': _endpoint,
    'models': {
      for (var i = 0; i < 4096; i++)
        'sample-$i': {
          'cost': {'input': price, 'output': 12, 'cache_read': .5},
        },
    },
  },
}, syncedAtMs: DateTime.utc(2026, 12, price).millisecondsSinceEpoch);

/// Report wall time and the largest interval between event-loop ticks; these
/// diagnostics are never device-independent assertions.
Future<void> _measure(String label, Future<void> Function() work) async {
  final sw = Stopwatch()..start();
  var last = 0, max = 0;
  void sample() {
    final now = sw.elapsedMicroseconds;
    if (now - last > max) max = now - last;
    last = now;
  }

  final timer = Timer.periodic(
    const Duration(milliseconds: 2),
    (_) => sample(),
  );
  try {
    await work();
  } finally {
    sample();
    timer.cancel();
    debugPrint(
      'SQL_TIME $label totalUs=${sw.elapsedMicroseconds} maxGapUs=$max',
    );
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'offline SQLite reopen, cover reuse, task recovery and cache clearing',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'llmBaseUrl': _endpoint,
        'llmModel': 'sample-1',
      });
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('dejavu-sqlite-walk-');
      addTearDown(() => dir.delete(recursive: true));
      final photoDir = Directory('${dir.path}/post_images');
      final path = File('${dir.path}/review.sqlite');
      DejavuDatabase open() =>
          DejavuDatabase(NativeDatabase.createInBackground(path));
      final adapter = _Offline();
      final site = adapter.siteId;
      final http = ImageHttpFixture();
      final dio = Dio()..httpClientAdapter = http;
      addTearDown(() => dio.close(force: true));
      final capture = GlobalKey();
      Future<void> pump([int ms = 330]) async {
        await tester.pump();
        await tester.pump(Duration(milliseconds: ms));
        await tester.pump();
      }

      Future<void> waitFor(bool Function() ready) async {
        for (var i = 0; i < 120; i++) {
          if (ready()) return;
          await pump(100);
        }
        fail('SQLite walkthrough did not reach the expected state');
      }

      Future<void> snap(String name) async {
        if (!const bool.fromEnvironment('SQLITE_CAPTURE')) return;
        await pump();
        final boundary =
            capture.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final shot = await boundary.toImage(
          pixelRatio: Platform.isAndroid ? 2 : 1,
        );
        final bytes = await shot.toByteData(format: ui.ImageByteFormat.png);
        shot.dispose();
        final folder = Platform.isAndroid
            ? Directory.systemTemp.path
            : const String.fromEnvironment('SQLITE_OUT', defaultValue: '/tmp');
        await File(
          '$folder/sqlite-$name.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
      }

      final db = open();
      final media = MediaCacheStore(db, site);
      final ai = AiRuntimeStore(db, site);
      final bytes = Uint8List.sublistView(
        await rootBundle.load('assets/images/ocr_sample.png'),
      );
      http.reply(_cover, bytes);
      final writer = ForumImageStore(photoDir, indexStore: media, dio: dio);
      await writer.ensureFullImage(const ForumImageSource(_cover));
      await writer.enforceCap();
      writer.dispose();
      expect(http.requests, hasLength(1));
      await media.patchImages([
        for (var i = 0; i < 2047; i++)
          ImageIndexRow(
            siteId: site,
            imageKey: 'layout-$i',
            width: 80,
            height: 40,
            mimeExt: 'png',
            animated: false,
            thumbnail: false,
            layoutOrder: i + 2,
          ),
      ], {});
      final cache = DriftVideoMetadataCachePersistence(media);
      final entries = <String, ResolvedVideoMedia>{};
      for (var i = 0; i < 240; i++) {
        final url = i == 0 ? _video : 'https://example.invalid/v$i';
        entries[url] = ResolvedVideoMedia(
          sourceUrl: url,
          canonicalUrl: url,
          platform: ResolvedVideoPlatform.bilibili,
          kind: ResolvedMediaKind.video,
          resolvedAt: DateTime.now(),
          title: '长图选字与文字识别',
          durationSeconds: 125,
          coverUrl: _cover,
          width: 1280,
          height: 720,
          streamUrl: 'https://example.invalid/temporary',
        );
      }
      await cache.saveAll(entries);
      final prices = _catalog(3);
      ProviderContainer settingsScope() => ProviderContainer(
        overrides: [
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: MemorySecretStore(),
              supportDirPath: dir.path,
            ),
          ),
        ],
      );
      final writerScope = settingsScope();
      await _measure(
        'catalog-write',
        () =>
            writerScope.read(appSettingsProvider.notifier).saveCatalog(prices),
      );
      writerScope.dispose();
      await ai.saveDrafts({
        'global_qa': jsonEncode({
          'id': 'global_qa',
          'kind': 'globalQa',
          'title': '长图识别的准确率如何？',
          'shortTitle': 'AI 搜索',
          'targetRoute': {'searchArtifactId': 'qa:test'},
          'completedSteps': 5,
          'totalSteps': 12,
          'headline': '核对回复',
          'replay': {'question': '长图识别的准确率如何？', 'searchArtifactId': 'qa:test'},
        }),
      });
      await db.close();

      final reopened = open();
      final persistence = MediaCacheStore(reopened, site);
      final images = ForumImageStore(
        photoDir,
        indexStore: persistence,
        dio: dio,
      );
      final video = VideoMediaResolver(
        persistence: DriftVideoMetadataCachePersistence(persistence),
      );
      final scheduler = RequestScheduler();
      final repo = ForumRepository(
        adapter: adapter,
        db: reopened,
        scheduler: scheduler,
      );
      final deps = AppDependencies(
        adapter: adapter,
        database: reopened,
        scheduler: scheduler,
        repository: repo,
        prefetcher: Prefetcher(repo),
        summaryStore: DriftSummaryStore(reopened),
        hotRadarStore: DriftHotRadarStore(reopened),
        dailyDigestStore: DriftDailyDigestStore(reopened),
        usageLedger: DriftUsageLedger(reopened),
        cacheEvictor: CacheEvictor(reopened),
        historyPruner: HistoryPruner(reopened),
        avatarCache: AvatarDiskCache(dir),
        prefs: prefs,
        secretStore: MemorySecretStore(),
        imageStore: images,
        videoMediaResolver: video,
      );
      final nextCatalog = _catalog(6);
      await _measure('reopen', () async {
        await (deps.aiRuntimeStore.initialize(), video.initialize()).wait;
      });
      final scope = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
              supportDirPath: dir.path,
            ),
          ),
          modelsDevClientProvider.overrideWithValue(
            (_, _) async => nextCatalog,
          ),
        ],
      );
      final coordinator = ReaderVideoPlaybackCoordinator();
      final body = ValueNotifier<Widget>(const SizedBox.shrink());
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: scope,
          child: RepaintBoundary(
            key: capture,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: DejavuThemeFactory.materialTheme(
                DejavuThemeTokens.xuanPaper,
              ),
              home: ValueListenableBuilder<Widget>(
                valueListenable: body,
                builder: (_, child, _) => child,
              ),
            ),
          ),
        ),
      );
      Future<void> show(
        String title,
        Widget child, {
        bool scroll = true,
      }) async {
        body.value = EditorialSettingsSubpageScaffold(
          title: title,
          kicker: 'DÉJÀVU',
          scrollable: scroll,
          child: child,
        );
        await pump();
      }

      expect(
        scope.read(appSettingsProvider).activeModelPricing!.inputPerMillion,
        3,
      );
      final orch = scope.read(aiTaskOrchestratorProvider.notifier);
      await show(
        '任务队列',
        AiTaskQueuePanel(onNavigateTask: (_) {}, onClose: () {}),
        scroll: false,
      );
      expect(find.textContaining('5/12'), findsOneWidget);
      await snap('queue');
      await orch.onAppBackgrounded();
      await orch.onAppResumed();
      final draft =
          (await reopened.select(reopened.aiTaskDraftTable).getSingle())
              .draftJson;
      final recovered = AiManagedTask.fromInterruptedDraftJson(
        jsonDecode(draft) as Map<String, dynamic>,
      );
      debugPrint('SQL_DRAFT ${recovered.currentStepHeadline}');
      expect(recovered.stepRatioLabel, '5/12');
      await tester.tap(find.text('丢弃'));
      await pump();
      await deps.aiRuntimeStore.flushed;
      expect(await reopened.select(reopened.aiTaskDraftTable).get(), isEmpty);
      await _measure('image-index', images.initialize);
      expect(images.cached(_cover), isNotNull);
      final share = VideoShareRecognizer.projectEmbedBlock(
        const EmbedBlock(
          kind: EmbedKind.video,
          platform: VideoPlatform.bilibili,
          url: _video,
        ),
        blockIndex: 0,
      )!;
      expect(video.peekCached(share.cacheKey)?.streamUrl, isNull);
      expect(video.peekCached(share.cacheKey)?.durationSeconds, 125);
      await show(
        '视频封面',
        EditorialVideoCard(
          share: share,
          playerKey: 'video',
          environment: ReaderVideoEnvironment(
            resolver: video,
            coordinator: coordinator,
            imageStore: images,
            onOpenExternalUrl: (_) {},
          ),
          dimImagesInDarkMode: false,
        ),
      );
      await pump(650);
      expect(http.requests, hasLength(1));
      await snap('cover');
      await show(
        '模型价格',
        const ModelPricePanel(
          endpoint: _endpoint,
          model: 'sample-1',
          providerId: 'sample',
        ),
      );
      await snap('prices');
      await tester.tap(find.text('更新价格目录'));
      await waitFor(
        () =>
            scope
                .read(appSettingsProvider)
                .activeModelPricing
                ?.inputPerMillion ==
            6,
      );
      await snap('updated');
      await show('应用与账号', StorageAccountSettingsPanel(onLoggedOut: () {}));
      await waitFor(() => find.textContaining('· 1 张').evaluate().isNotEmpty);
      await snap('storage');
      final clear = find.byKey(const Key('clear_image_cache'));
      Future<void> confirmClear() async {
        await tester.ensureVisible(clear);
        await tester.tap(clear);
        await pump();
        await tester.tap(find.text('确认执行'));
      }

      await reopened.customStatement(
        "CREATE TRIGGER refuse_clear BEFORE DELETE ON image_cache_index BEGIN SELECT RAISE(ABORT, 'test'); END",
      );
      await confirmClear();
      await waitFor(
        () => find.textContaining('图片缓存清理失败').evaluate().isNotEmpty,
      );
      expect((await images.inspectStats()).fileCount, 1);
      expect(await persistence.images(), hasLength(2048));
      await snap('clear-failed');
      await reopened.customStatement('DROP TRIGGER refuse_clear');
      await confirmClear();
      await waitFor(() => find.text('已清空图片缓存').evaluate().isNotEmpty);
      await snap('cleared');
      expect(await persistence.images(), isEmpty);
      expect((await images.inspectStats()).fileCount, 0);
      expect(http.requests, hasLength(1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      scope.dispose();
      coordinator.dispose();
      body.dispose();
      deps.disposeImages();
      scheduler.close();
      await reopened.close();
      final verify = open();
      final check = AiRuntimeStore(verify, site);
      await check.initialize();
      final readerScope = settingsScope();
      expect(
        readerScope
            .read(appSettingsProvider)
            .activeModelPricing!
            .inputPerMillion,
        6,
      );
      final catalog = await readerScope
          .read(appSettingsProvider.notifier)
          .readPriceCatalog();
      expect(catalog!.entries.length, 4096);
      expect(catalog.match(modelId: 'sample-1')!.inputPerMillion, 6);
      readerScope.dispose();
      expect(check.drafts, isEmpty);
      expect(await MediaCacheStore(verify, site).images(), isEmpty);
      expect(await MediaCacheStore(verify, site).videos(), hasLength(240));
      await verify.close();
      debugPrint('SQL_DONE');
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
