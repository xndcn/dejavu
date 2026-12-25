// Opt-in walk of the less usual ways through 「相似主题」, on the simulated
// forum: a long thread while the index is still growing, selected words, a
// feed row, the keyboard, and switching the feature off.
//
// Next to the files [SnapshotApp] needs, SEMANTIC_APP_PORT serves
// index-part.sqlite, an index that lacks a few thousand floors.
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/semantic_service.dart';
import 'package:dejavu/features/feed/feed_row.dart';
import 'package:dejavu/features/reader/similar_threads_footer.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/snapshot_app.dart';

const _theme = String.fromEnvironment('SIMILAR_THEME');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('similar threads in unusual states', skip: semanticAppPort == 0, (
    tester,
  ) async {
    final app = await SnapshotApp.prepare(
      tester,
      index: 'index-part.sqlite',
      theme: _theme.isEmpty ? null : _theme,
    );
    final SnapshotApp(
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
    ThreadSelection reading() =>
        tester.widget<ThreadReaderPane>(readers.last).selection;
    Finder lists() => find
        .descendant(of: readers.last, matching: find.byType(Scrollable))
        .hitTestable();
    Future<void> press(
      LogicalKeyboardKey k, {
      LogicalKeyboardKey? with_,
    }) async {
      if (with_ != null) await tester.sendKeyDownEvent(with_);
      await tester.sendKeyEvent(k);
      if (with_ != null) await tester.sendKeyUpEvent(with_);
      await settle(300);
    }

    await launch();
    await until(() => find.byType(Scrollable).evaluate().length > 1, 'feed');
    await until(() => service().enabled, 'service');

    // A long thread, opened at its last page.
    final longest =
        (await app.deps.database
                .customSelect(
                  'SELECT thread_id, COUNT(*) AS n FROM post_cache '
                  'GROUP BY thread_id ORDER BY n DESC LIMIT 1',
                )
                .get())
            .single;
    final id = longest.read<String>('thread_id');
    final pages = (longest.read<int>('n') / 50).ceil();
    app.container.read(forumLinkNavigationHandleProvider).openThread!(
      ThreadSelection(threadId: id, locator: PageNumber(pages)),
    );
    await until(() => readers.evaluate().isNotEmpty, 'reader');
    await settle(1500);
    await until(() => shown(lists()), 'list');
    for (var i = 0; i < 60 && !shown(toggle); i++) {
      await tester.fling(lists().first, const Offset(0, -600), 6000);
      await settle(400);
    }
    expect(shown(toggle), isTrue);
    await tester.tap(toggle);
    await settle(500);
    await snap('e1-expanding');
    debugPrint(
      'EDGE WALK pages=$pages phase=${service().phase.name} '
      'remaining=${service().remaining}',
    );
    await until(() => rows.evaluate().isNotEmpty, 'while-indexing');
    await settle(900);
    await snap('e2-while-indexing');
    await until(
      () => service().statsKnown && service().phase == SemanticPhase.ready,
      'indexed',
      seconds: 300,
    );
    await settle(1500);
    await snap('e3-indexed');
    expect(rows, findsNWidgets(3));

    // Earlier pages are put in above without moving the open list.
    final at = tester.getTopLeft(toggle).dy;
    for (var i = 0; i < 6; i++) {
      await tester.fling(lists().first, const Offset(0, 500), 5000);
      await settle(500);
    }
    await snap('e4-scrolled-up');
    for (var i = 0; i < 60 && !shown(rows); i++) {
      await tester.fling(lists().first, const Offset(0, -600), 6000);
      await settle(400);
    }
    await settle(800);
    await snap('e5-down-again');
    expect(rows.evaluate(), isNotEmpty, reason: '滑回来仍展开');
    debugPrint(
      'EDGE WALK header before=${at.round()} '
      'after=${tester.getTopLeft(toggle).dy.round()}',
    );

    // Selected words.
    final han = RegExp(r'[\u4e00-\u9fff]{10}');
    Rect? words() {
      final height =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      final footer = tester
          .renderObjectList(
            find.descendant(
              of: find.byType(SimilarThreadsFooter),
              matching: find.byType(RichText),
            ),
          )
          .toSet();
      for (final paragraph in tester.renderObjectList<RenderParagraph>(
        find.descendant(of: readers.last, matching: find.byType(RichText)),
      )) {
        if (footer.contains(paragraph)) continue;
        final match = han.firstMatch(paragraph.text.toPlainText());
        if (match == null || !paragraph.attached) continue;
        final boxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: match.start, extentOffset: match.end),
        );
        if (boxes.isEmpty) continue;
        final box = boxes.first.toRect().shift(
          paragraph.localToGlobal(Offset.zero),
        );
        if (box.width > 60 &&
            box.height > 19 &&
            box.top > 170 &&
            box.bottom < height - 160) {
          return box;
        }
      }
      return null;
    }

    for (var i = 0; i < 20 && words() == null; i++) {
      await tester.drag(lists().first, const Offset(0, 260));
      await settle(400);
    }
    final box = words()!;
    if (Platform.isAndroid) {
      await tester.longPressAt(box.centerLeft + const Offset(20, 0));
    } else {
      final drag = await tester.startGesture(
        box.centerLeft + const Offset(1, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await drag.moveTo(box.centerRight - const Offset(1, 0));
      await tester.pump();
      await drag.up();
      await settle();
      await tester.tapAt(
        box.center,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
    }
    await until(
      () => key('highlight_toolbar_similar_btn').evaluate().isNotEmpty,
      'toolbar',
    );
    await settle();
    await snap('w1-toolbar');
    await tap(key('highlight_toolbar_similar_btn'), 'similar-words');
    await until(() => shown(hits), 'word-results');
    await settle(1200);
    await snap('w2-words');
    expect(find.textContaining('相似于 “'), findsOneWidget);
    expect(
      find.textContaining(RegExp('相似于 “.”')),
      findsNothing,
      reason: '长按选中的一个字按整句查找',
    );

    // The categories, and a result opened and left again.
    await tap(key('local_scope_note'), 'notes');
    await settle(900);
    await snap('w3-notes');
    await tap(key('local_scope_all'), 'everything');
    await until(() => shown(hits), 'all-again');
    if (Platform.isLinux) {
      await press(LogicalKeyboardKey.keyS, with_: LogicalKeyboardKey.altLeft);
      expect(shown(hits), isTrue, reason: '没有文字可以精确匹配');
      await press(LogicalKeyboardKey.arrowDown);
      await press(LogicalKeyboardKey.arrowDown);
      await snap('w4-keyboard');
      await press(LogicalKeyboardKey.enter);
    } else {
      await tester.tap(hits.hitTestable().first);
    }
    await until(
      () =>
          readers.evaluate().isNotEmpty &&
          !shown(hits) &&
          reading().threadId != id,
      'opened-result',
    );
    await settle(1500);
    await snap('w5-opened');
    if (Platform.isLinux) {
      await press(
        LogicalKeyboardKey.arrowLeft,
        with_: LogicalKeyboardKey.altLeft,
      );
    } else {
      await back();
      await until(() => shown(hits), 'search-kept');
      await snap('w6-search-kept');
      await back();
    }
    await until(
      () => readers.evaluate().isNotEmpty && reading().threadId == id,
      'back',
    );
    await settle(1200);
    await snap('w7-back');

    if (Platform.isLinux) {
      // The window narrows while results are open: the pane they came from
      // is gone, and a result still opens.
      for (var i = 0; i < 60 && !shown(toggle); i++) {
        await tester.fling(lists().first, const Offset(0, -600), 6000);
        await settle(400);
      }
      await tap(key('similar_threads_all'), 'all');
      await until(() => shown(hits), 'all-results');
      final wide = tester.view.physicalSize;
      tester.view.physicalSize = Size(
        600 * tester.view.devicePixelRatio,
        wide.height,
      );
      addTearDown(tester.view.reset);
      await settle(1200);
      await snap('n1-narrowed');
      await tester.tap(hits.hitTestable().first);
      await until(
        () => readers.evaluate().isNotEmpty && reading().threadId != id,
        'opened-narrow',
      );
      await settle(1500);
      await snap('n2-opened');
      await tester.binding.handlePopRoute();
      await settle(1200);
      tester.view.physicalSize = wide;
      await settle(1500);
      await snap('n3-wide-again');
    }

    // From a feed row.
    if (Platform.isAndroid) await back();
    final feed = find.byType(EditorialFeedRow).hitTestable();
    await until(() => shown(feed), 'feed-again');
    if (Platform.isAndroid) {
      await tester.longPress(feed.at(1));
    } else {
      await tester.tap(feed.at(1), buttons: kSecondaryMouseButton);
    }
    await settle(800);
    await snap('r1-row-menu');
    await tap(find.text('找相似的主题'), 'row-similar');
    await until(() => shown(hits), 'row-results');
    await settle(1200);
    await snap('r2-row');
    await back();
    await until(() => !shown(key('similar_seed_chip')), 'closed');

    // Switched off, the last line is what it was before the feature.
    app.container.read(forumLinkNavigationHandleProvider).openThread!(
      ThreadSelection(threadId: id, locator: PageNumber(pages)),
    );
    await settle(1500);
    await until(() => shown(lists()), 'list-again');
    for (var i = 0; i < 60 && !shown(toggle); i++) {
      await tester.fling(lists().first, const Offset(0, -600), 6000);
      await settle(400);
    }
    await service().disable();
    await settle(800);
    await snap('o1-off');
    expect(toggle, findsNothing);
    expect(rows, findsNothing);
    expect(find.textContaining('— 全帖完'), findsOneWidget);

    await settle(1500);
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(1000);
    expect(tester.takeException(), isNull);
  }, timeout: const Timeout(Duration(minutes: 12)));
}
