import 'dart:async';

import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/semantic_service.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/features/search/unified_search_sheet.dart';
import 'package:dejavu/features/settings/device_intelligence_panel.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_semantic_engine.dart';

class _Adapter implements ForumAdapter {
  @override
  String get siteId => '4d4y';
  @override
  Set<ForumCapability> get capabilities => const {};
  @override
  Stream<SessionState> get sessionChanges => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

typedef _Harness = ({
  AppDependencies deps,
  SemanticService service,
  FakeSemanticEngine engine,
  FakeModelStore models,
  List<ThreadSelection> opened,
});

void main() {
  /// Three threads. Only the first two are about sleep, and only in meaning.
  Future<_Harness> harness(
    WidgetTester tester, {
    bool enabled = true,
    bool dialog = false,
    double textScale = 1,
    Size size = const Size(360, 800),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late final _Harness h;
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({
        if (enabled) 'semantic.enabled': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final adapter = _Adapter();
      final posts = [
        ('1', '凌晨两三点还瞪着天花板', '说点别的。晚上总是醒着，后来停了咖啡。最近好多了。'),
        ('2', '换了遮光窗帘', '夜里终于能踏实睡到天亮了。'),
        ('3', '出一台红米手机', '成色很新，配件都在。'),
      ];
      for (final (id, title, text) in posts) {
        await db
            .into(db.threadMetaTable)
            .insert(
              ThreadMetaTableCompanion.insert(
                siteId: '4d4y',
                threadId: 't$id',
                boardId: '2',
                title: title,
                authorName: 'a',
                authorId: '1',
                createdDateMs: 1,
                lastPostAtMs: 1,
                lastPosterName: 'a',
                fetchedAtMs: 1,
              ),
            );
        await db
            .into(db.postCacheTable)
            .insert(
              PostCacheTableCompanion.insert(
                siteId: '4d4y',
                postId: id,
                threadId: 't$id',
                sortKey: 2,
                floor: const Value(2),
                authorName: 'a',
                authorId: '1',
                postedAtMs: 1,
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
      final engine = FakeSemanticEngine();
      final models = FakeModelStore(installed: enabled);
      final service = SemanticService(
        prefs,
        corpus: SemanticCorpus(db, '4d4y'),
        engine: engine,
        models: models,
        charging: () async => true,
        startDelay: Duration.zero,
      );
      await service.initialized;
      h = (
        deps: deps,
        service: service,
        engine: engine,
        models: models,
        opened: <ThreadSelection>[],
      );
      if (enabled) {
        while (engine.documents.length < 3 || service.remaining > 0) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      }
    });
    final container = ProviderContainer(
      overrides: [
        appDependenciesProvider.overrideWithValue(h.deps),
        semanticServiceProvider.overrideWithValue(h.service),
        appSettingsProvider.overrideWith(
          () => AppSettingsController(
            prefs: h.deps.prefs,
            initialSecretStore: MemorySecretStore(),
          ),
        ),
      ],
    );
    addTearDown(h.deps.database.close);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      h.service.dispose();
      container.dispose();
      await tester.pump(const Duration(milliseconds: 50));
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: UnifiedSearchSurface(
              isDialog: dialog,
              onOpenThread: h.opened.add,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return h;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 260));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
    }
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> search(WidgetTester tester, String query) async {
    await tester.enterText(
      find.byKey(const Key('unified_search_input')),
      query,
    );
    await settle(tester);
  }

  Finder hit(String id) => find.byKey(Key('search_hit_post_$id'));

  testWidgets('no literal match previews three similar results', (
    tester,
  ) async {
    final h = await harness(tester);
    await search(tester, '晚上睡不着');
    expect(find.textContaining('未找到「晚上睡不着」'), findsOneWidget);
    expect(find.text('这几条意思相近'), findsOneWidget);
    expect(hit('1'), findsOneWidget);
    expect(h.engine.searches, ['晚上睡不着']);

    await tester.tap(find.text('按相似查看 →'));
    await settle(tester);
    expect(find.text('按意思接近排列，未必都相关'), findsOneWidget);
    expect(find.textContaining('未找到'), findsNothing);
    expect(find.text('0 · 0ms'), findsNothing, reason: '排序没有命中总数');
    expect(h.engine.searches, hasLength(1), reason: '同一查询不重复推理');
    expect(tester.takeException(), isNull);
  });

  testWidgets('literal matches never start the model in exact mode', (
    tester,
  ) async {
    final h = await harness(tester);
    await search(tester, '红米');
    expect(hit('3'), findsNothing, reason: '正文没有该词，只有标题命中');
    expect(find.byKey(const Key('search_hit_thread_t3')), findsOneWidget);
    await search(tester, '配件');
    expect(hit('3'), findsOneWidget);
    expect(find.text('这几条意思相近'), findsNothing);
    expect(h.engine.searches, isEmpty);
  });

  testWidgets('similar mode puts literal hits first and marks the sentence', (
    tester,
  ) async {
    final h = await harness(tester);
    await search(tester, '晚上总是醒着');
    await tester.tap(find.text('相似'));
    await settle(tester);
    expect(find.textContaining('字面命中 · '), findsOneWidget);
    expect(
      tester.getTopLeft(hit('1')).dy,
      lessThan(tester.getTopLeft(hit('2')).dy),
    );
    expect(hit('1'), findsOneWidget, reason: '字面与相似结果不重复');
    expect(find.byKey(const Key('local_scope_thread')), findsNothing);

    await search(tester, '晚上睡不着');
    final excerpt = tester
        .widgetList<RichText>(
          find.descendant(of: hit('1'), matching: find.byType(RichText)),
        )
        .map((text) => text.text)
        .whereType<TextSpan>()
        .expand((span) => span.children ?? const <InlineSpan>[])
        .whereType<TextSpan>()
        .where((span) => span.style?.decoration == TextDecoration.underline);
    expect(excerpt.single.text, '晚上总是醒着，后来停了咖啡。');
    await tester.tap(hit('1'));
    await tester.pump();
    expect(h.opened.single.threadId, 't1');
    expect(h.opened.single.locator, const ContainingPost('1'));
  });

  testWidgets('arrow keys walk similar results on desktop', (tester) async {
    final h = await harness(tester, dialog: true, size: const Size(900, 800));
    await search(tester, '晚上睡不着');
    await tester.tap(find.text('相似'));
    await settle(tester);
    for (var i = 0; i < 2; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(h.opened, hasLength(1));
    expect(h.opened.single.threadId, 't2');
  });

  testWidgets('a failed search offers a retry', (tester) async {
    final h = await harness(tester);
    h.engine.failure = StateError('model');
    await search(tester, '晚上睡不着');
    await tester.tap(find.text('相似'));
    await settle(tester);
    expect(find.text('相似搜索没有完成'), findsOneWidget);
    h.engine.failure = null;
    await tester.tap(find.byKey(const Key('similar_retry')));
    await settle(tester);
    expect(hit('1'), findsOneWidget);
  });

  testWidgets('offers setup in place and fills in after enabling', (
    tester,
  ) async {
    final h = await harness(
      tester,
      enabled: false,
      size: const Size(320, 760),
      textScale: 1.5,
    );
    await search(tester, '晚上睡不着');
    expect(find.byKey(const Key('similar_setup_card')), findsOneWidget);
    expect(find.textContaining('23.0 MiB'), findsOneWidget);
    h.models.gate = Completer();
    await tester.ensureVisible(find.byKey(const Key('similar_enable')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('similar_enable')));
    await settle(tester);
    expect(find.textContaining('内容不会上传'), findsOneWidget);
    await tester.tap(find.byKey(const Key('semantic_confirm_enable')));
    await settle(tester);
    expect(find.text('正在下载模型 42%'), findsOneWidget);
    expect(tester.takeException(), isNull);
    h.models.gate!.complete();
    await settle(tester);
    await settle(tester);
    expect(hit('1'), findsOneWidget, reason: '整理完成后自动补上结果');
    expect(tester.takeException(), isNull);
  });

  testWidgets('results of an earlier query are not offered as new ones', (
    tester,
  ) async {
    final h = await harness(tester);
    await search(tester, '晚上睡不着');
    expect(hit('1'), findsOneWidget);
    h.engine.hold = Completer();
    await search(tester, '夜里很吵');
    expect(find.text('这几条意思相近'), findsNothing);
    h.engine.hold!.complete();
    await settle(tester);
    expect(find.text('这几条意思相近'), findsOneWidget);

    await tester.tap(find.text('相似'));
    await settle(tester);
    h.engine.hold = Completer();
    await search(tester, '晚上睡不着');
    await tester.tap(hit('1'), warnIfMissed: false);
    expect(h.opened, isEmpty, reason: '旧结果变淡且不可点');
    h.engine.hold!.complete();
    await settle(tester);
    await tester.tap(hit('1'));
    expect(h.opened, hasLength(1));
  });

  testWidgets('a short list fills in while the index grows', (tester) async {
    final h = await harness(tester);
    await search(tester, '晚上睡不着');
    await tester.tap(find.text('相似'));
    await settle(tester);
    final before = h.engine.searches.length;
    final hold = Completer<void>();
    h.engine.beforeAdd = () => hold.future;
    await tester.runAsync(() async {
      await h.service.rebuild();
      while (h.service.total == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      // Longer than the interval between two refreshes.
      await Future<void>.delayed(const Duration(milliseconds: 2100));
    });
    expect(h.service.phase, SemanticPhase.indexing);
    final started = h.engine.searches.length;
    await h.service.setOnlyCharging(true);
    await settle(tester);
    expect(started, greaterThanOrEqualTo(before));
    expect(h.engine.searches.length, greaterThan(started));
    await tester.runAsync(() async => hold.complete());
    await settle(tester);
  });

  testWidgets('settings show contents, pause, and remove after confirmation', (
    tester,
  ) async {
    final h = await harness(tester);
    final container = ProviderContainer(
      overrides: [
        appDependenciesProvider.overrideWithValue(h.deps),
        semanticServiceProvider.overrideWithValue(h.service),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
          home: const Scaffold(
            body: SingleChildScrollView(child: DeviceIntelligencePanel()),
          ),
        ),
      ),
    );
    await settle(tester);
    addTearDown(container.dispose);
    expect(find.text('已就绪'), findsOneWidget);
    await tester.tap(find.byKey(const Key('device_open_semantic')));
    await settle(tester);
    expect(find.byKey(const Key('device_detail_semantic')), findsOneWidget);
    expect(find.text('语义搜索'), findsNWidgets(2), reason: '面包屑与卡片标题');
    expect(find.text('23.0 MiB'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);

    await tester.tap(find.text('仅充电时'));
    await settle(tester);
    expect(h.service.onlyCharging, isTrue);

    await tester.ensureVisible(find.byKey(const Key('semantic_remove')));
    await tester.tap(find.byKey(const Key('semantic_remove')));
    await settle(tester);
    expect(find.textContaining('帖子、笔记和批注不受影响'), findsOneWidget);
    await tester.tap(find.byKey(const Key('semantic_confirm_remove')));
    await settle(tester);
    expect(h.service.installed, isFalse);
    expect(find.text('未启用'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
