// Opt-in walk of 「相似主题」 in the complete app on the simulated forum; see
// [SnapshotApp] for what SEMANTIC_APP_PORT serves. index.sqlite, built by
// benchmark/related_threads_benchmark_test.dart, is needed as well.
//
// SIMILAR_THREADS names the threads to read, separated by commas. Without it
// the walk takes the three longest ones that have their opening post.
import 'dart:io';

import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/semantic_service.dart';
import 'package:dejavu/features/reader/similar_threads_footer.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/snapshot_app.dart';

const _threads = String.fromEnvironment('SIMILAR_THREADS');
const _theme = String.fromEnvironment('SIMILAR_THEME');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'similar threads in the complete app',
    skip: semanticAppPort == 0,
    (tester) async {
      final app = await SnapshotApp.prepare(
        tester,
        index: 'index.sqlite',
        theme: _theme.isEmpty ? null : _theme,
      );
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
      ) = app;
      Finder keyed(String prefix) => find.byWidgetPredicate((widget) {
        final value = widget.key;
        return value is ValueKey<String> && value.value.startsWith(prefix);
      });
      final toggle = key('similar_threads_toggle');
      final rows = keyed('similar_thread_');
      final hits = keyed('search_hit_post_');
      final readers = find.byType(ThreadReaderPane);

      await launch();
      await until(() => find.byType(Scrollable).evaluate().length > 1, 'feed');
      await until(() => service().enabled, 'service');
      await until(
        () => service().statsKnown && service().phase == SemanticPhase.ready,
        'indexed',
        seconds: 60,
      );
      debugPrint('SIMILAR WALK remaining=${service().remaining}');

      final ids = _threads.isNotEmpty
          ? _threads.split(',')
          : [
              for (final row
                  in await app.deps.database
                      .customSelect(
                        'SELECT thread_id FROM post_cache GROUP BY thread_id '
                        'HAVING MIN(floor)=1 '
                        'ORDER BY COUNT(*) DESC LIMIT 3',
                      )
                      .get())
                row.read<String>('thread_id'),
            ];

      Future<void> read(String id) async {
        app.container.read(forumLinkNavigationHandleProvider).openThread!(
          ThreadSelection(threadId: id, locator: const PageNumber(1)),
        );
        await until(
          () =>
              readers.evaluate().isNotEmpty &&
              tester
                      .widget<ThreadReaderPane>(readers.last)
                      .selection
                      .threadId ==
                  id,
          'reader',
        );
        await settle(1500);
      }

      Future<void> toEnd() async {
        // An open list may be taller than the page and push its header out.
        bool atEnd() => shown(toggle) || shown(key('similar_threads_all'));
        final lists = find
            .descendant(of: readers.last, matching: find.byType(Scrollable))
            .hitTestable();
        await until(() => shown(lists), 'list');
        final list = lists.first;
        for (var i = 0; i < 80 && !atEnd(); i++) {
          await tester.fling(list, const Offset(0, -600), 6000);
          await settle(500);
        }
        // Come to rest at the very end, where the last line is read.
        await tester.fling(list, const Offset(0, -600), 6000);
        await settle(1200);
        expect(atEnd(), isTrue);
      }

      for (final (i, id) in ids.indexed) {
        await read(id);
        await toEnd();
        expect(rows, findsNothing);
        await snap('s$i-1-closed');
        final before = tester.getTopLeft(toggle).dy;
        final clock = Stopwatch()..start();
        await tester.tap(toggle);
        await until(() => rows.evaluate().isNotEmpty, 'results');
        final ms = clock.elapsedMilliseconds;
        await settle(900);
        await snap('s$i-2-open');
        final header = tester.getRect(find.byType(SimilarThreadsFooter));
        final end = tester.getRect(key('similar_threads_all'));
        final height =
            tester.view.physicalSize.height / tester.view.devicePixelRatio;
        debugPrint(
          'SIMILAR WALK thread=$i rows=${rows.evaluate().length} ms=$ms '
          'header=${header.top.round()} end=${end.bottom.round()} '
          'height=${height.round()}',
        );
        expect(header.top, greaterThanOrEqualTo(0), reason: '标题行不滚出顶部');
        // A list taller than the page starts at the top instead.
        final safeTop = tester.view.padding.top / tester.view.devicePixelRatio;
        if (header.top > safeTop + 12) {
          expect(shown(key('similar_threads_all')), isTrue);
          expect(rows.hitTestable(), findsNWidgets(3));
        } else {
          expect(rows, findsNWidgets(3));
        }
        if (i > 0) {
          await tester.tap(toggle);
          await settle(900);
          await snap('s$i-3-shut');
          expect(rows, findsNothing);
          expect(
            tester.getTopLeft(toggle).dy,
            closeTo(before, 32),
            reason: '回到原处，标题条出现时差它的高度',
          );
        }
        if (!shown(find.byTooltip('版块浏览 (1 / 2)')) && i < ids.length - 1) {
          await back();
        }
      }

      // Peek, enter the thread and come back to the open list.
      await read(ids.first);
      await toEnd();
      await until(() => rows.evaluate().isNotEmpty, 'still-open');
      await settle(600);
      forum.opened.clear();
      await tester.tap(rows.hitTestable().first);
      await until(
        () => key('thread_peek_enter_full_btn').evaluate().isNotEmpty,
        'peek',
      );
      await settle(1200);
      await snap('p1-peek');
      await tap(key('thread_peek_enter_full_btn'), 'enter');
      await settle(1500);
      expect(
        tester.widget<ThreadReaderPane>(readers.last).selection.threadId,
        isNot(ids.first),
      );
      await snap('p2-entered');
      if (Platform.isAndroid) {
        await back();
      } else {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await settle();
      }
      await settle(1500);
      expect(
        tester.widget<ThreadReaderPane>(readers.last).selection.threadId,
        ids.first,
      );
      await snap('p3-back');
      debugPrint(
        'SIMILAR WALK back open=${rows.evaluate().isNotEmpty} '
        'visible=${shown(rows)}',
      );

      // The rest is on the search page, seeded with this thread.
      if (!shown(key('similar_threads_all'))) await toEnd();
      await tap(key('similar_threads_all'), 'all');
      await until(() => shown(hits), 'seeded');
      await settle(1200);
      await snap('a1-all');
      expect(key('similar_seed_chip'), findsOneWidget);
      debugPrint('SIMILAR WALK all=${hits.evaluate().length}+');
      await tap(key('similar_seed_remove'), 'remove');
      await until(() => shown(key('unified_search_input')), 'input');
      await snap('a2-removed');
      await back();
      await until(() => !shown(key('unified_search_input')), 'search-closed');

      // One floor as the seed. On a short screen the list fills the page.
      final headers = keyed('floor_header_').hitTestable();
      for (var i = 0; i < 4 && headers.evaluate().isEmpty; i++) {
        await tester.drag(
          find.byType(CustomScrollView).last,
          const Offset(0, 200),
        );
        await settle(400);
      }
      await until(() => headers.evaluate().isNotEmpty, 'floor');
      if (Platform.isAndroid) {
        await tester.longPress(headers.last);
      } else {
        await tester.tap(headers.last, buttons: kSecondaryMouseButton);
      }
      await settle(800);
      await snap('f1-menu');
      await tap(find.text('找与本楼相似的帖子'), 'floor-similar');
      await until(() => shown(hits), 'floor-seeded');
      await settle(1200);
      await snap('f2-floor');
      expect(find.textContaining('相似于 #'), findsOneWidget);

      await settle(2000);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(1000);
      expect(tester.takeException(), isNull);
    },
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
