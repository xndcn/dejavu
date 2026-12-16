import 'package:dejavu/features/profile/reply_notices.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import 'support/notice_fixture.dart';

void main() {
  Future<void> mount(
    WidgetTester tester,
    NoticeFixture fixture,
    double width, {
    double scale = 1,
    DejavuThemeTokens tokens = DejavuThemeTokens.xuanPaper,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(fixture.dispose);
    await fixture.seed();
    await tester.pumpWidget(fixture.build(tokens: tokens, scale: scale));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Finder key(String k) => find.byKey(ValueKey(k));

  for (final (width, scale, theme) in [
    (320.0, 1.5, DejavuThemeTokens.xuanQi),
    (390.0, 1.0, DejavuThemeTokens.xuanPaper),
    (724.0, 1.5, DejavuThemeTokens.songYan),
    (1100.0, 1.0, DejavuThemeTokens.xuanPaper),
  ]) {
    testWidgets(
      'one new plus 100 read, bounded preview and local history at $width',
      (tester) async {
        final fixture = NoticeFixture();
        await mount(tester, fixture, width, scale: scale, tokens: theme);
        expect(fixture.requests, 1);
        expect(find.byType(ReplyTimelineEntry), findsOneWidget);
        expect(find.text('1 未读'), findsOneWidget);
        final next = key('reply-topic-43');
        final y = tester.getTopLeft(next).dy;
        expect(y, lessThan(560));
        await tap(tester, find.text('查看 100 条已读回复'));
        expect(find.text('1–20 / 100'), findsOneWidget);
        expect(find.text('1 / 5'), findsOneWidget);
        expect(next, width < 724 ? findsNothing : findsOneWidget);
        await tap(tester, find.byTooltip('下一页'));
        expect(find.text('21–40 / 100'), findsOneWidget);
        await tap(tester, key('notice-sort'));
        expect(find.text('最早优先'), findsOneWidget);
        await tester.enterText(key('notice-search'), '老码头');
        await tester.pump(const Duration(milliseconds: 240));
        await tester.pumpAndSettle();
        expect(find.textContaining('老码头'), findsWidgets);
        await tap(tester, find.byTooltip('清空搜索'));
        await tap(tester, key('notice-filter-unread'));
        expect(find.text('1–1 / 1'), findsOneWidget);
        await tap(tester, key('notice-filter-all'));
        expect(find.text('1–20 / 101'), findsOneWidget);
        expect(fixture.box.replies, 1);
        await tap(tester, find.byTooltip('返回提醒'));
        expect(tester.getTopLeft(next).dy, closeTo(y, 0.5));
        await tap(tester, key('reply-p:42:501'));
        expect(fixture.selection?.locator, const ContainingPost('501'));
        expect(fixture.box.replies, 1);
        await fixture.box.threadDisplayed('42');
        await tester.pumpAndSettle();
        expect(find.text('查看全部 101 条回复'), findsOneWidget);
        expect(fixture.box.replies, 0);
        expect(fixture.requests, 1);
      },
    );
  }

  testWidgets(
    'switch previews in a short viewport without losing the selected row',
    (tester) async {
      final fixture = NoticeFixture(unread: 8, total: 108);
      await mount(tester, fixture, 390);
      await tester.binding.setSurfaceSize(const Size(390, 550));
      await tester.pumpAndSettle();
      final list = key('reply-topic-list');
      await tester.drag(list, const Offset(0, -240));
      await tester.pumpAndSettle();
      await tap(tester, key('reply-topic-43'));
      expect(
        tester.getTopLeft(key('reply-topic-43')).dy,
        greaterThanOrEqualTo(tester.getTopLeft(list).dy - 0.5),
      );
      expect(
        tester.getBottomLeft(key('reply-p:43:799')).dy,
        lessThanOrEqualTo(tester.getBottomLeft(list).dy + 0.5),
      );
      expect(fixture.box.replies, 8);
      await tap(tester, key('reply-topic-43'));
      expect(find.byType(ReplyTimelineEntry), findsNothing);
      expect(fixture.requests, 1);
    },
  );

  testWidgets(
    'short history keeps scope, search, paging and return reachable',
    (tester) async {
      final fixture = NoticeFixture();
      await mount(tester, fixture, 390, scale: 1.5);
      await tap(tester, find.text('查看 100 条已读回复'));
      for (final size in [const Size(780, 320), const Size(320, 320)]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tap(tester, key('notice-filter-unread'));
        expect(find.text('1–1 / 1'), findsOneWidget);
        await tap(tester, key('notice-filter-read'));
        await tap(tester, find.byTooltip('下一页'));
        expect(find.text('2 / 5'), findsOneWidget);
        await tap(tester, find.byTooltip('上一页'));
        expect(key('notice-search').hitTestable(), findsOneWidget);
        expect(find.byTooltip('返回提醒').hitTestable(), findsOneWidget);
      }
      expect(fixture.box.replies, 1);
      expect(fixture.requests, 1);
    },
  );

  testWidgets(
    'IME commits with unchanged text run search only after composition',
    (tester) async {
      final fixture = NoticeFixture();
      await mount(tester, fixture, 390);
      await tap(tester, find.text('查看 100 条已读回复'));
      await tester.showKeyboard(key('notice-search'));
      const text = '老码头';
      const selection = TextSelection.collapsed(offset: text.length);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: text,
          selection: selection,
          composing: TextRange(start: 0, end: text.length),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(find.text('1–20 / 100'), findsOneWidget);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(text: text, selection: selection),
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(fixture.box.history?.query, text);
      expect(find.text('1–20 / 100'), findsNothing);
      expect(fixture.requests, 1);
    },
  );

  testWidgets(
    'history returns to the same reply when a read changes page boundaries',
    (tester) async {
      final fixture = NoticeFixture();
      await mount(tester, fixture, 390);
      await tap(tester, find.text('查看 100 条已读回复'));
      final row = key('history-p:42:481');
      final scroll = find.descendant(
        of: key('notice-history-rows'),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(row, 300, scrollable: scroll);
      await tester.pumpAndSettle();
      await tap(tester, row);
      await fixture.box.threadDisplayed('42');
      await tester.pumpAndSettle();
      expect(find.text('2 / 6'), findsOneWidget);
      expect(row.hitTestable(), findsOneWidget);
      expect(fixture.box.replies, 0);
    },
  );

  testWidgets(
    'an offline refresh drops evicted previews but keeps the notice',
    (tester) async {
      final fixture = NoticeFixture(offline: true);
      await mount(tester, fixture, 390);
      expect(find.textContaining('带定焦'), findsOneWidget);
      await CacheEvictor(fixture.db).clearPostCache();
      await tap(tester, find.byTooltip('刷新提醒'));
      expect(find.textContaining('带定焦'), findsNothing);
      expect(find.text('仅提醒'), findsOneWidget);
      expect(fixture.box.replies, 1);
      expect(fixture.requests, 2);
    },
  );

  testWidgets(
    'a compact keyboard does not clip the history or background topic list',
    (tester) async {
      final fixture = NoticeFixture();
      await mount(tester, fixture, 320, scale: 1.5);
      await tap(tester, find.text('查看 100 条已读回复'));
      await tester.showKeyboard(key('notice-search'));
      await tester.binding.setSurfaceSize(const Size(320, 140));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(key('notice-search').hitTestable(), findsOneWidget);
      await tester.binding.setSurfaceSize(const Size(320, 620));
      await tester.pumpAndSettle();
      expect(find.text('1 / 5'), findsOneWidget);
    },
  );

  for (final scale in [1.0, 1.5]) {
    testWidgets(
      '100 unread stays bounded at scale $scale, anchor follows read transition',
      (tester) async {
        final fixture = NoticeFixture(unread: 100, total: 100);
        await mount(tester, fixture, 320, scale: scale);
        expect(
          find.byType(ReplyTimelineEntry),
          findsNWidgets(scale == 1 ? 2 : 1),
        );
        await tap(tester, find.text('查看全部 100 条未读'));
        await tap(tester, find.byTooltip('下一页'));
        await tap(tester, key('history-p:42:481'));
        expect(fixture.selection?.locator, const ContainingPost('481'));
        await fixture.box.threadDisplayed('42');
        await tester.pumpAndSettle();
        expect(find.text('21–40 / 100'), findsOneWidget);
        expect(find.text('100 未读'), findsNothing);
        expect(fixture.requests, 1);
      },
    );
  }

  testWidgets(
    'privacy, filter, direct uncached target, offline preview, page jump',
    (tester) async {
      final fixture = NoticeFixture(offline: true, unread: 8, total: 108);
      await mount(tester, fixture, 390);
      expect(find.text('刷新失败，保留原记录'), findsOneWidget);
      await tap(tester, find.byTooltip('只看新回复'));
      expect(key('reply-topic-43'), findsNothing);
      expect(find.text('查看 100 条已读回复'), findsNothing);
      await tap(tester, find.byTooltip('全部回复'));
      await tap(tester, find.byTooltip('提醒选项'));
      await tap(tester, find.text('隐藏消息预览'));
      expect(find.text('river'), findsNothing);
      expect(find.textContaining('带定焦'), findsNothing);
      await tap(tester, find.text('查看 100 条已读回复'));
      await tap(tester, key('notice-jump-page'));
      await tap(tester, find.text('末页'));
      expect(find.text('81–100 / 100'), findsOneWidget);
      expect(fixture.box.replies, 8);
      await tap(tester, find.byTooltip('返回提醒'));
      await tap(tester, key('reply-topic-44'));
      expect(fixture.selection?.locator, const ContainingPost('801'));
      expect(fixture.requests, 1);
    },
  );
}
