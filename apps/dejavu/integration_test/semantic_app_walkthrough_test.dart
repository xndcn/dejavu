// Opt-in walk of semantic search inside the complete app; see [SnapshotApp]
// for what SEMANTIC_APP_PORT serves.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dejavu/core/semantic_service.dart';
import 'package:dejavu/features/debug/debug_semantic_tab.dart';
import 'package:dejavu/features/debug/debug_widgets.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_store/forum_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/snapshot_app.dart';

const _query = '突然天旋地转头晕';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'semantic search in the complete app',
    skip: semanticAppPort == 0,
    (tester) async {
      final app = await SnapshotApp.prepare(tester);
      final SnapshotApp(
        :forum,
        :launch,
        :key,
        :shown,
        :settle,
        :snap,
        :until,
        :tap,
        :back,
        :service,
        :me,
        :boards,
        :home,
        :openSearch,
      ) = app;

      /// Worst frames while the feed is flung for about four seconds.
      Future<void> scroll(String label) async {
        final frames = <FrameTiming>[];
        void collect(List<FrameTiming> batch) => frames.addAll(batch);
        SchedulerBinding.instance.addTimingsCallback(collect);
        final list = find.byType(Scrollable).hitTestable().last;
        for (var i = 0; i < 6; i++) {
          await tester.fling(list, Offset(0, i.isEven ? -500 : 500), 1800);
          for (var k = 0; k < 40; k++) {
            await tester.pump(const Duration(milliseconds: 16));
          }
        }
        await settle(1100);
        SchedulerBinding.instance.removeTimingsCallback(collect);
        final build = [
          for (final f in frames) f.buildDuration.inMicroseconds / 1000,
        ]..sort();
        if (build.isEmpty) return;
        double at(double q) => build[((build.length - 1) * q).round()];
        debugPrint(
          'APP WALK frames $label n=${build.length} '
          'p50=${at(.5).toStringAsFixed(1)} p95=${at(.95).toStringAsFixed(1)} '
          'max=${build.last.toStringAsFixed(1)}ms',
        );
      }

      await launch();
      await until(() => find.byType(Scrollable).evaluate().length > 1, 'feed');
      await settle(1500);
      await snap('01-feed');
      await scroll('idle');

      // Settings: enable, watch progress, pause and continue.
      await tap(me, 'me');
      if (Platform.isAndroid) {
        // The entry is below the fold and not built yet.
        await tester.scrollUntilVisible(
          key('me_menu_on_device'),
          300,
          scrollable: find.byType(Scrollable).hitTestable().first,
        );
        await settle();
      }
      await tap(key('me_menu_on_device'), 'on-device');
      await snap('02-hub');
      await tap(key('device_open_semantic'), 'semantic');
      await snap('03-detail-off');
      await tap(key('semantic_switch'), 'switch');
      if (!semanticAppLocalModel) {
        await snap('04-sheet');
        await tap(key('semantic_confirm_enable'), 'confirm');
        await until(
          () => service().enabled || service().error != null,
          'download',
          seconds: 240,
        );
      }
      expect(service().error, isNull);
      final indexing = Stopwatch()..start();
      await until(
        () => service().total > 0 && service().progress > .02,
        'progress',
        seconds: 90,
      );
      await snap('05-indexing');
      await tap(key('semantic_pause'), 'pause');
      expect(service().phase, SemanticPhase.paused);
      final held = service().remaining;
      await settle(1500);
      expect(service().remaining, closeTo(held, 8));
      await snap('06-paused');
      await tap(key('semantic_pause'), 'continue');
      expect(service().phase, SemanticPhase.indexing);

      // The workbench can drop the model in the middle of a pass.
      await settle(1500);
      await service().releaseWorker();
      expect(service().error, isNull);
      final released = service().remaining;
      await until(() => service().remaining < released, 'after-release');

      // Reading goes on while the library is indexed.
      await home();
      await scroll('indexing');

      final hits = find.byWidgetPredicate((widget) {
        final value = widget.key;
        return value is ValueKey<String> &&
            value.value.startsWith('search_hit_post_');
      });
      await openSearch();
      await tester.enterText(key('unified_search_input'), _query);
      await until(() => shown(hits), 'preview', seconds: 60);
      await snap('07-preview-while-indexing');
      await tap(find.text('相似'), 'similar');
      await settle(1500);
      await snap('08-similar-while-indexing');

      if (Platform.isAndroid) {
        // The system may freeze a hidden app, so work must stop and resume.
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        await Future<void>.delayed(const Duration(milliseconds: 800));
        final before = service().remaining;
        await Future<void>.delayed(const Duration(seconds: 2));
        expect(service().remaining, before, reason: '后台不整理');
        for (final state in [
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        await settle();
      }
      await until(
        () => service().phase == SemanticPhase.ready,
        'indexed',
        seconds: 900,
      );
      final seconds = indexing.elapsed.inSeconds;
      // The final counts arrive just after the last batch.
      await settle(1500);
      expect(service().error, isNull);
      debugPrint(
        'APP WALK indexed posts=${service().counts[SemanticKind.post]} '
        'bytes=${service().indexBytes} seconds=$seconds',
      );
      await snap('09-similar-complete');

      final timings = <int>[];
      for (final query in ['晚上睡不着怎么办', '给老人换个什么手机', '汽车亏电换电池', _query]) {
        final clock = Stopwatch()..start();
        expect(await service().search(query, boardIds: {'2'}), isNotEmpty);
        timings.add(clock.elapsedMilliseconds);
      }
      debugPrint('APP WALK search ms=$timings max=${timings.reduce(math.max)}');

      // A result opens the reader at its floor.
      forum.opened.clear();
      final floor = tester
          .widgetList<Text>(
            find.descendant(
              of: hits.hitTestable().first,
              matching: find.byType(Text),
            ),
          )
          .map((text) => RegExp(r'#\d+').stringMatch(text.data ?? ''))
          .nonNulls
          .first;
      await tester.tap(hits.hitTestable().first);
      await until(
        () => find.byType(ThreadReaderPane).evaluate().isNotEmpty,
        'reader',
      );
      await settle(1800);
      await snap('10-reader');
      expect(
        find.descendant(
          of: find.byType(ThreadReaderPane),
          matching: find.text(floor).hitTestable(),
        ),
        findsWidgets,
        reason: '落在结果所在的楼层',
      );
      debugPrint('APP WALK opened requests=${forum.opened.length}');

      // Relaunch: the index is there without a new pass over the model. The
      // route outlives the app here, unlike in a new process.
      await home();
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(1000);
      await launch();
      await until(() => shown(boards), 'relaunch');
      await until(() => service().enabled, 'relaunched-service');
      await until(
        () => service().statsKnown && service().phase == SemanticPhase.ready,
        'relaunched-index',
        seconds: 120,
      );
      debugPrint('APP WALK relaunch remaining=${service().remaining}');
      await home();
      await openSearch();
      await tester.enterText(key('unified_search_input'), _query);
      await until(() => shown(hits), 'preview-relaunch', seconds: 30);
      await snap('11-relaunch-preview');
      if (Platform.isLinux) {
        // Keyboard only: choose the second preview and open it.
        forum.opened.clear();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await settle(100);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await settle(100);
        await snap('12-keyboard');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await until(
          () => find.byType(ThreadReaderPane).evaluate().isNotEmpty,
          'keyboard-open',
        );
      }
      // The developer workbench on the real library: health, one search taken
      // apart, a cold start, the benchmark, and an export without any words.
      await home();
      await tap(me, 'me-debug');
      if (Platform.isAndroid) {
        await tester.scrollUntilVisible(
          key('me_menu_debug'),
          300,
          scrollable: find.byType(Scrollable).hitTestable().first,
        );
        await settle();
      }
      await tap(key('me_menu_debug'), 'debug');
      await tap(find.text('Embedding 诊断'), 'debug-tab');
      await until(
        () => find.text('索引标识').evaluate().isNotEmpty,
        'debug-health',
      );
      await settle();
      await snap('13-debug-health');
      Future<void> show(Finder finder) async {
        await tester.ensureVisible(finder.first);
        await settle();
      }

      Finder field(String name) =>
          find.descendant(of: key(name), matching: find.byType(EditableText));
      final wanted = (await service().search(_query, boardIds: {'2'})).last.hit;
      await show(field('semantic_explain_query'));
      await tester.enterText(field('semantic_explain_query'), _query);
      await tester.enterText(field('semantic_explain_post'), wanted.postId!);
      await settle();
      final explaining = Stopwatch()..start();
      await tap(key('semantic_explain_run'), 'explain');
      await until(
        () =>
            find.textContaining('楼层 ${wanted.postId} 排第').evaluate().isNotEmpty,
        'explained',
      );
      debugPrint('APP WALK explain ms=${explaining.elapsedMilliseconds}');
      expect(find.textContaining('· 展示'), findsWidgets);
      await show(find.textContaining('楼层 ${wanted.postId} 排第'));
      await snap('14-debug-explain');

      await tap(find.text('释放模型'), 'release');
      await settle(1000);
      await service().search(_query, boardIds: {'2'});
      expect(service().diagnostics.searches.first.cold, isTrue);

      final benchmark = Stopwatch()..start();
      await tap(key('semantic_benchmark_run'), 'benchmark');
      await until(
        () => key('semantic_benchmark_copy').evaluate().isNotEmpty,
        'benchmarked',
        seconds: 400,
      );
      debugPrint('APP WALK benchmark seconds=${benchmark.elapsed.inSeconds}');
      await show(key('semantic_benchmark_run'));
      await snap('15-debug-benchmark');
      for (final row in tester.widgetList<DebugKvLedger>(
        find.byType(DebugKvLedger),
      )) {
        for (final entry in row.entries) {
          if (entry.label.contains(' · ')) {
            debugPrint('APP WALK bench ${entry.label}: ${entry.value}');
          }
        }
      }
      await show(find.text('最近检索'));
      await tap(find.textContaining('冷启动'), 'cold');
      await snap('16-debug-searches');
      await show(find.text('最近整理'));
      await snap('17-debug-passes');
      await tap(find.text('导出诊断包'), 'export');
      await until(
        () => find.text('脱敏诊断包 · JSON').evaluate().isNotEmpty,
        'bundle',
      );
      await snap('18-debug-export');
      await tap(find.text('关闭'), 'close-export');
      final json = jsonEncode(
        semanticDebugJson(service(), index: await service().inspectIndex()),
      );
      expect(json, isNot(contains(_query)));
      debugPrint('APP WALK diagnostics $json');

      // Let the last page finish its reads before the database closes.
      await settle(2000);
      // An animated smiley may still owe a frame, which the framework reports.
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(1000);
      expect(tester.takeException(), isNull);
    },
    timeout: const Timeout(Duration(minutes: 25)),
  );
}
