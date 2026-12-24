import 'dart:async';
import 'dart:convert';

import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/semantic/benchmark.dart';
import 'package:dejavu/core/semantic_service.dart';
import 'package:dejavu/features/debug/debug_semantic_benchmark.dart';
import 'package:dejavu/features/debug/debug_semantic_tab.dart';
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

void main() {
  late SemanticService service;
  late FakeSemanticEngine engine;

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    DejavuThemeTokens theme = DejavuThemeTokens.xuanPaper,
  }) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late DejavuDatabase db;
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({'semantic.enabled': true});
      db = DejavuDatabase(NativeDatabase.memory());
      for (final (id, text) in const [
        ('1', '电动车冬天续航打折严重，充电也慢。'),
        ('2', '周末去郊外露营看星星。'),
        ('3', '好'),
      ]) {
        await db
            .into(db.threadMetaTable)
            .insert(
              ThreadMetaTableCompanion.insert(
                siteId: 's',
                threadId: 't$id',
                boardId: '2',
                title: '主题 $id',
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
                siteId: 's',
                postId: id,
                threadId: 't$id',
                sortKey: 1,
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
      engine = FakeSemanticEngine();
      service = SemanticService(
        await SharedPreferences.getInstance(),
        corpus: SemanticCorpus(db, 's'),
        engine: engine,
        models: FakeModelStore(installed: true),
        charging: () async => true,
        startDelay: Duration.zero,
      );
      await service.initialized;
      while (service.diagnostics.passes.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    addTearDown(db.close);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      service.dispose();
      await tester.pump(const Duration(milliseconds: 50));
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          semanticServiceProvider.overrideWithValue(service),
          boardCatalogProvider.overrideWithValue(
            BoardCatalog('s', const [Board(id: '2', name: '讨论')]),
          ),
          visibleRootBoardIdsProvider.overrideWithValue(const ['2']),
        ],
        child: MaterialApp(
          theme: DejavuThemeFactory.materialTheme(theme),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    );
  }

  Future<void> until(WidgetTester tester, bool Function() ready) async {
    // Real isolates may be slow on a busy machine.
    final clock = Stopwatch()..start();
    while (clock.elapsed < const Duration(seconds: 20)) {
      await tester.pump(const Duration(milliseconds: 60));
      if (ready()) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    fail('timed out');
  }

  bool shown(Finder finder) => finder.evaluate().isNotEmpty;

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    // Scrolling to a focused field ignores taps until it settles.
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(finder);
    await tester.pump();
  }

  Future<String> copied(WidgetTester tester, Finder button) async {
    String? text;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        text = (call.arguments as Map<Object?, Object?>)['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tap(tester, button);
    await until(tester, () => text != null);
    return text!;
  }

  for (final theme in [DejavuThemeTokens.xuanPaper, DejavuThemeTokens.xuanQi]) {
    testWidgets(
      'health, anatomy and timings fit 320px in ${theme.isDark ? 'Ink' : 'Paper'}',
      (tester) async {
        await pump(tester, const DebugSemanticTab(), theme: theme);
        await until(tester, () => shown(find.text('已收录')));
        expect(find.text('帖子正文'), findsOneWidget);
        expect(find.text('跳过 1 条短内容'), findsOneWidget);
        expect(find.textContaining('完成 · 更新 3 / 3'), findsOneWidget);

        final query = find.descendant(
          of: find.byKey(const Key('semantic_explain_query')),
          matching: find.byType(EditableText),
        );
        final wanted = find.descendant(
          of: find.byKey(const Key('semantic_explain_post')),
          matching: find.byType(EditableText),
        );
        final run = find.byKey(const Key('semantic_explain_run'));
        await tester.enterText(query, '冬天续航');
        await tester.enterText(wanted, '1');
        expect(tester.testTextInput.isVisible, isTrue);
        await tap(tester, run);
        expect(tester.testTextInput.isVisible, isFalse, reason: '键盘不挡结果');
        await until(tester, () => shown(find.textContaining('· 展示')));
        expect(find.text('冬 天 续 航'), findsOneWidget);
        expect(find.text('看到第 2 名为止 · 展示 2 条'), findsOneWidget);
        await tester.enterText(wanted, '3');
        await tap(tester, run);
        await until(tester, () => shown(find.textContaining('正文太短')));
        await tap(
          tester,
          find.byKey(const ValueKey('semantic_verdict_post_1')),
        );
        await tester.pump(const Duration(milliseconds: 300));

        await tester.runAsync(() => service.search('冬天续航'));
        await until(tester, () => shown(find.text('最近检索')));
        final json = await copied(tester, find.text('复制诊断 JSON'));
        final report = jsonDecode(json) as Map<String, Object?>;
        expect(report['index'], containsPair('longest', 1));
        expect(json, isNot(contains('续航')));

        await tap(tester, find.textContaining('完成 · 更新 3 / 3'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('待更新 · 帖子正文'), findsOneWidget);
        expect(find.text('新增 3 · 有变化 0'), findsOneWidget);

        // Both rebuild the report while the page is open.
        await tap(tester, find.text('刷新'));
        await tap(tester, find.text('立即整理'));
        await until(tester, () => service.diagnostics.passes.length > 1);
        await tap(tester, find.text('释放模型'));
        await until(tester, () => engine.closed == 1);
        expect(tester.takeException(), isNull);

        engine.failure = StateError('模型坏了');
        await tap(tester, run);
        await until(tester, () => shown(find.textContaining('模型坏了')));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('the benchmark ends with the library and can be copied', (
    tester,
  ) async {
    final started = Completer<void>();
    await pump(
      tester,
      Builder(
        builder: (context) => DebugSemanticBenchmarkCard(
          service: service,
          benchmark: ({modelDirectory, cases = const []}) {
            started.complete();
            expect(cases, isNotEmpty);
            return const SemanticBenchmark(vectorCounts: [20], runs: 1);
          },
        ),
      ),
    );
    await tap(tester, find.byKey(const Key('semantic_benchmark_run')));
    await until(tester, () => started.isCompleted);
    await until(
      tester,
      () => shown(find.byKey(const Key('semantic_benchmark_copy'))),
    );
    expect(find.textContaining('20 条 · 检索'), findsOneWidget);
    expect(find.textContaining('本机资料库 · 完整检索'), findsOneWidget);
    expect(service.diagnostics.searches, isEmpty);
    final json = await copied(
      tester,
      find.byKey(const Key('semantic_benchmark_copy')),
    );
    expect((jsonDecode(json) as Map)['results'], hasLength(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('stopping keeps finished stages', (tester) async {
    await pump(
      tester,
      Builder(
        builder: (context) => DebugSemanticBenchmarkCard(
          service: service,
          benchmark: ({modelDirectory, cases = const []}) =>
              const SemanticBenchmark(vectorCounts: [20, 2000, 2000], runs: 1),
        ),
      ),
    );
    final button = find.byKey(const Key('semantic_benchmark_run'));
    await tap(tester, button);
    await until(tester, () => shown(find.text('1 / 4')));
    await tap(tester, button);
    expect(find.text('正在停止…'), findsOneWidget);
    await until(tester, () => shown(find.text('运行基准')));
    expect(find.textContaining('20 条 · 检索'), findsOneWidget);
    expect(find.textContaining('本机资料库 · '), findsNothing);
  });

  testWidgets('a stage that fails after stopping frees the button', (
    tester,
  ) async {
    await pump(
      tester,
      Builder(
        builder: (context) => DebugSemanticBenchmarkCard(
          service: service,
          benchmark: ({modelDirectory, cases = const []}) => _Failing(),
        ),
      ),
    );
    final button = find.byKey(const Key('semantic_benchmark_run'));
    await tap(tester, button);
    await until(tester, () => shown(find.text('停止')));
    await tap(tester, button);
    await until(tester, () => shown(find.text('运行基准')));
    expect(find.textContaining('磁盘已满'), findsOneWidget);

    // Leaving the page while a stage fails is quiet as well.
    await tap(tester, button);
    await until(tester, () => shown(find.text('停止')));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
  });
}

class _Failing extends SemanticBenchmark {
  @override
  int get stages => 1;
  @override
  Stream<List<SemanticBenchmarkResult>> run() async* {
    await Future<void>.delayed(const Duration(seconds: 2));
    throw StateError('磁盘已满');
  }
}
