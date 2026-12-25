// Opt-in native walk of semantic search: settings, download, indexing and
// both search modes with the real model. Every document is synthetic.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/model_store.dart';
import 'package:dejavu/core/power_state.dart';
import 'package:dejavu/core/process_exit.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/semantic/model.dart';
import 'package:dejavu/core/semantic_service.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/debug/debug_semantic_tab.dart';
import 'package:dejavu/features/search/unified_search_sheet.dart';
import 'package:dejavu/features/settings/device_intelligence_panel.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Loopback port serving vocab.txt and model.onnx. 0 downloads from upstream.
const _port = int.fromEnvironment('SEMANTIC_WALK_PORT');
const _out = String.fromEnvironment('SEMANTIC_WALK_OUT');

const _posts = [
  ('凌晨两三点还瞪着天花板', '说点别的。最近总是凌晨醒来，后来停了咖啡，睡前泡脚半小时，好转不少。窗外的车声倒是没什么影响。'),
  ('换了遮光窗帘', '卧室终于全黑了，夜里能一觉睡到天亮，比吃褪黑素管用。'),
  ('出一台轻薄本', '成色很新，配件都在，满电出门能用到下午四点多。'),
  ('头梁夹得太紧', '连续听两个小时耳廓就开始发酸，换了羊皮耳套才好一些。'),
  ('周末去哪里走走', '山脚有个湖，环湖步道五公里，带孩子刚好走完一圈。'),
  ('老爸的新手机', '给他买了 iPhone 17e，字体调到最大。把 WeChat 和常用的几个联系人放在桌面上，他自己就能打视频了。'),
  ('阳台漏水', '楼上做了防水以后就没再渗过，物业一开始还推给开发商。'),
  ('跑步膝盖疼', '先停两周，换双缓震好的鞋，再把步频提上去，不要一上来就冲距离。'),
  ('路由器放哪里好', '挪到客厅中间以后，卧室的信号从一格变成三格。'),
  ('自己做面包', '发酵时间不够，烤出来像砖头，第二次放在烤箱里加一碗热水就好了。'),
  ('电动车过冬', '气温降到零下以后续航掉了三成，早上提前预热会好一点。'),
  ('旧照片整理', '全部扫描以后存两份，一份放移动硬盘，一份放在父母家。'),
];

class _Forum implements ForumAdapter {
  @override
  String get siteId => '4d4y';
  @override
  Set<ForumCapability> get capabilities => const {};
  @override
  Stream<SessionState> get sessionChanges => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

typedef _Stage = ({Widget page, Size size, DejavuThemeTokens theme});

Future<void> _seed(DejavuDatabase db) => db.batch((batch) {
  for (final (i, (title, text)) in _posts.indexed) {
    batch
      ..insert(
        db.threadMetaTable,
        ThreadMetaTableCompanion.insert(
          siteId: '4d4y',
          threadId: 't$i',
          boardId: '2',
          title: title,
          authorName: '松间客',
          authorId: '8',
          createdDateMs: 1781600000000,
          lastPostAtMs: 1781600000000,
          lastPosterName: '松间客',
          fetchedAtMs: 1,
        ),
      )
      ..insert(
        db.postCacheTable,
        PostCacheTableCompanion.insert(
          siteId: '4d4y',
          postId: '$i',
          threadId: 't$i',
          sortKey: 1,
          floor: const Value(1),
          authorName: '松间客',
          authorId: '8',
          postedAtMs: 1781600000000,
          rawHtml: '',
          contentJson: ContentCodec.encode(
            Content([
              TextBlock([TextRun(text)]),
            ]),
          ),
          plainText: Value(text),
          parserVersion: 1,
          contentHash: 'h',
          fetchedAtMs: 1,
        ),
      );
  }
});

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('native semantic search from setup to removal', (tester) async {
    final capture = GlobalKey();
    const phone = Size(390, 760), desk = Size(780, 680);
    Future<void> settle([int ms = 400]) async {
      await tester.pump();
      await tester.pump(Duration(milliseconds: ms));
      await tester.pump();
    }

    Future<void> snap(String name) async {
      debugPrint('SEMANTIC WALK $name');
      if (_out.isEmpty) return;
      await Directory(_out).create(recursive: true);
      final boundary =
          capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final shot = await boundary.toImage(pixelRatio: 1.5);
      final png = await shot.toByteData(format: ui.ImageByteFormat.png);
      shot.dispose();
      await File('$_out/$name.png').writeAsBytes(png!.buffer.asUint8List());
    }

    Future<void> until(bool Function() ready, String step) async {
      final watch = Stopwatch()..start();
      while (!ready()) {
        if (watch.elapsed > const Duration(seconds: 45)) {
          await snap('error-$step');
          fail('Timeout at $step');
        }
        await tester.pump(const Duration(milliseconds: 30));
      }
      await settle();
    }

    Finder key(String name) => find.byKey(Key(name));
    bool shown(Finder finder) => finder.evaluate().isNotEmpty;
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target.first);
      await settle(100);
      await tester.tap(target.first);
      await settle();
    }

    SharedPreferences.setMockInitialValues({'aiEnabled': false});
    final prefs = await SharedPreferences.getInstance();
    final db = DejavuDatabase(NativeDatabase.memory());
    await _seed(db);
    final temp = await Directory.systemTemp.createTemp('semantic-walk-');
    final adapter = _Forum();
    final scheduler = RequestScheduler();
    final repository = ForumRepository(
      adapter: adapter,
      db: db,
      scheduler: scheduler,
    );
    final deps = AppDependencies(
      adapter: adapter,
      database: db,
      scheduler: scheduler,
      repository: repository,
      prefetcher: Prefetcher(repository),
      summaryStore: DriftSummaryStore(db),
      hotRadarStore: DriftHotRadarStore(db),
      dailyDigestStore: DriftDailyDigestStore(db),
      usageLedger: DriftUsageLedger(db),
      cacheEvictor: CacheEvictor(db),
      historyPruner: HistoryPruner(db),
      avatarCache: AvatarDiskCache(null),
      prefs: prefs,
      secretStore: MemorySecretStore(),
    );
    final client = Dio();
    if (_port > 0) {
      client.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final file = semanticModel.files.firstWhere(
              (f) => options.path == f.url || options.path == f.mirror,
            );
            handler.next(
              options..path = 'http://127.0.0.1:$_port/${file.name}',
            );
          },
        ),
      );
    }
    final service = SemanticService(
      prefs,
      corpus: SemanticCorpus(db, '4d4y'),
      models: ModelStore(temp, client: client),
      startDelay: Duration.zero,
    );
    final container = ProviderContainer(
      overrides: [
        appDependenciesProvider.overrideWithValue(deps),
        semanticServiceProvider.overrideWithValue(service),
        appSettingsProvider.overrideWith(
          () => AppSettingsController(
            prefs: prefs,
            initialSecretStore: deps.secretStore,
          ),
        ),
      ],
    );
    ThreadSelection? opened;
    const settings = SingleChildScrollView(
      padding: EdgeInsets.all(16),
      child: DeviceIntelligencePanel(),
    );
    Widget search({required bool dialog}) => UnifiedSearchSurface(
      key: ValueKey(dialog),
      isDialog: dialog,
      onOpenThread: (selection) => opened = selection,
    );
    final stage = ValueNotifier<_Stage>((
      page: settings,
      size: phone,
      theme: DejavuThemeTokens.xuanPaper,
    ));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      service.dispose();
      container.dispose();
      scheduler.close();
      stage.dispose();
      await db.close();
      await temp.delete(recursive: true);
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: ValueListenableBuilder<_Stage>(
          valueListenable: stage,
          builder: (context, now, _) => Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: capture,
              child: SizedBox.fromSize(
                size: now.size,
                child: MediaQuery(
                  data: MediaQueryData(size: now.size),
                  child: MaterialApp(
                    // Opening a hit pops the search route with its page.
                    key: ObjectKey(now.page),
                    debugShowCheckedModeBanner: false,
                    theme: DejavuThemeFactory.materialTheme(now.theme),
                    home: Scaffold(body: now.page),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await service.initialized;
    await settle();
    debugPrint('SEMANTIC WALK charging=${await deviceCharging()}');
    await snap('01-hub-off');

    // Search explains the setup before anything is installed.
    Future<void> type(String text) async {
      await tester.enterText(key('unified_search_input'), text);
      await settle(600);
    }

    stage.value = (
      page: search(dialog: false),
      size: phone,
      theme: DejavuThemeTokens.xuanPaper,
    );
    await settle();
    await type('晚上睡不着');
    await until(() => shown(key('similar_setup_card')), 'setup');
    await snap('02-setup');
    await tap(key('similar_enable'));
    await until(() => shown(key('on_device_guide_start')), 'sheet');
    await snap('03-sheet');
    final clock = Stopwatch()..start();
    await tester.tap(key('on_device_guide_start'));
    await until(() => service.enabled || service.error != null, 'download');
    expect(service.error, isNull);
    debugPrint('SEMANTIC WALK installed ${clock.elapsedMilliseconds}ms');
    await until(
      () => service.phase == SemanticPhase.ready || service.error != null,
      'index',
    );
    expect(service.error, isNull);
    expect(service.counts[SemanticKind.post], _posts.length);
    debugPrint('SEMANTIC WALK indexed ${clock.elapsedMilliseconds}ms');

    // The open page fills in by itself, then the switch shows the full list.
    final first = key('search_hit_post_0');
    await until(() => shown(first), 'preview');
    await snap('04-preview');
    await tap(find.text('相似'));
    await until(
      () => shown(find.text('按意思接近排列，未必都相关')) && shown(first),
      'similar',
    );
    await settle(900);
    await snap('05-similar');
    expect(
      tester.getTopLeft(first).dy,
      lessThan(tester.getTopLeft(key('search_hit_post_7')).dy),
      reason: '失眠的帖子排在膝盖疼前面',
    );

    for (final (name, theme) in [
      ('06-desk-xuan', DejavuThemeTokens.xuanPaper),
      ('07-desk-song', DejavuThemeTokens.songYan),
      ('08-desk-qi', DejavuThemeTokens.xuanQi),
    ]) {
      stage.value = (page: search(dialog: true), size: desk, theme: theme);
      await settle();
      await type('给老人换个什么手机');
      if (!shown(find.text('按意思接近排列，未必都相关'))) {
        await tap(find.text('相似'));
      }
      await until(() => shown(key('search_hit_post_5')), name);
      await settle(900);
      await snap(name);
    }
    await tap(key('search_hit_post_5'));
    expect(opened?.threadId, 't5');

    // The developer tab takes the same search apart and measures this device.
    // Not constant, so that each stage starts at the top.
    Widget workbench() => SingleChildScrollView(
      key: UniqueKey(),
      padding: const EdgeInsets.all(16),
      child: const DebugSemanticTab(),
    );
    stage.value = (
      page: workbench(),
      size: phone,
      theme: DejavuThemeTokens.xuanPaper,
    );
    await until(() => shown(find.text('索引标识')), 'debug');
    await snap('12-debug-health');
    Finder field(String name) =>
        find.descendant(of: key(name), matching: find.byType(EditableText));
    await tester.enterText(field('semantic_explain_query'), '给老人换个什么手机');
    await tester.enterText(field('semantic_explain_post'), '5');
    await settle();
    await tap(key('semantic_explain_run'));
    await until(() => shown(find.textContaining('楼层 5 排第')), 'explain');
    await snap('13-debug-explain');
    await tap(find.byKey(const ValueKey('semantic_verdict_post_5')));
    await snap('14-debug-verdict');
    await tap(key('semantic_benchmark_run'));
    await until(() => shown(key('semantic_benchmark_copy')), 'benchmark');
    await tester.ensureVisible(find.text('本机基准'));
    await settle();
    await snap('15-debug-benchmark');
    await tester.ensureVisible(find.text('最近整理'));
    await tap(find.textContaining('完成 · 更新'));
    await snap('16-debug-logs');
    expect(service.diagnostics.searches, isNotEmpty);
    stage.value = (
      page: workbench(),
      size: const Size(960, 860),
      theme: DejavuThemeTokens.xuanQi,
    );
    await until(() => shown(find.text('索引标识')), 'debug-desk');
    await snap('17-debug-desk');
    await tester.ensureVisible(find.text('最近检索'));
    await settle();
    await snap('18-debug-desk-logs');

    stage.value = (
      page: settings,
      size: phone,
      theme: DejavuThemeTokens.songYan,
    );
    await settle();
    await snap('09-hub-on');
    await tap(key('device_open_semantic'));
    await snap('10-detail');
    debugPrint('SEMANTIC WALK charging=${await deviceCharging()}');

    // The real model passed its check. Pretend that it killed the process.
    const probe = 'semantic.probe.$semanticModelId';
    final passed = prefs.getString(probe)!;
    expect(passed, startsWith('ok|'));
    await service.releaseWorker();
    await prefs.setString(probe, '${passed.replaceFirst('ok|', 'run|')}|1|0');
    final next = SemanticService(
      prefs,
      corpus: SemanticCorpus(db, '4d4y'),
      models: ModelStore(temp, client: client),
      previousExit: (_) async => ProcessExit.crash,
      startDelay: Duration.zero,
    );
    addTearDown(next.dispose);
    await next.initialized;
    expect(next.phase, SemanticPhase.off);
    for (final (name, page) in [
      ('19-crash-detail', settings as Widget),
      ('20-crash-search', search(dialog: false)),
    ]) {
      stage.value = (
        page: ProviderScope(
          overrides: [semanticServiceProvider.overrideWithValue(next)],
          child: page,
        ),
        size: phone,
        theme: DejavuThemeTokens.xuanPaper,
      );
      await settle();
      if (name == '20-crash-search') await type('晚上睡不着');
      await until(() => shown(find.textContaining('已自动关闭')), name);
      await snap(name);
    }
    await next.enable();
    await until(() => next.phase == SemanticPhase.ready, 'retry');
    expect(next.error, isNull);
    expect(await next.search('失眠'), isNotEmpty);
    expect(prefs.getString(probe), passed);
    await next.releaseWorker();
    stage.value = (
      page: settings,
      size: phone,
      theme: DejavuThemeTokens.songYan,
    );
    await settle();
    await tap(key('semantic_remove'));
    await snap('11-remove');
    await tap(key('semantic_confirm_remove'));
    await until(() => !service.installed, 'removed');
    expect(await File('${temp.path}/index.sqlite').exists(), isFalse);
    expect(tester.takeException(), isNull);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
