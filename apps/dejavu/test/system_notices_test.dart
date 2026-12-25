import 'dart:async';

import 'package:dejavu/core/providers.dart';
import 'package:dejavu/features/profile/inbox_controller.dart';
import 'package:dejavu/features/profile/inbox_page.dart';
import 'package:dejavu/features/profile/system_notices.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

const _title = '周末带一台小相机去散步，顺便聊聊最近的几卷胶片';

class _Forum implements InboxForumAdapter {
  _Forum({this.unread = 1, this.rows = const []});
  final int unread;
  List<SystemNotice> rows;
  int requests = 0;
  bool fail = false;
  final db = DejavuDatabase(NativeDatabase.memory());
  late final repo = ForumRepository(
    adapter: this,
    db: db,
    scheduler: RequestScheduler(
      minSpacing: Duration.zero,
      maxSpacing: Duration.zero,
    ),
  );
  late final box = InboxState(repo, ComposeDraftStore(db), '1');
  ThreadSelection? selection;
  @override
  String get siteId => '4d4y';
  @override
  InboxHint get latestInboxHint =>
      (owner: '1', messages: 0, replies: 0, systems: unread);
  @override
  Stream<InboxHint> get inboxHints => hints.stream;
  final hints = StreamController<InboxHint>.broadcast(sync: true);
  @override
  Future<InboxPage<ConversationSummary>> fetchConversations(
    String owner, {
    int page = 1,
    ForumCancellation? cancellation,
  }) async => (
    items: [
      for (final (uid, name, time) in [
        ('2', 'river', '今天 00:01'),
        ('3', 'lake', '2026-12-01 09:15'),
      ])
        (uid: uid, name: name, time: time, preview: '早', unread: false),
    ],
    hasMore: false,
  );
  @override
  Future<SystemNoticePage> fetchSystemNotices(
    String owner, {
    int page = 1,
    ForumCancellation? cancellation,
  }) async {
    requests++;
    if (fail) throw const NetworkException();
    return (items: rows, hasMore: false, unread: 0);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _highlight = (
  message: '您的主题 $_title 被 harbor 设置高亮',
  title: _title as String?,
  threadId: '42' as String?,
  actor: 'harbor',
  action: '设置高亮',
  reason: '内容不错',
  time: '2026-12-23 19:08',
  postedAtMs: DateTime.utc(2026, 12, 23, 11, 8).millisecondsSinceEpoch as int?,
);
const SystemNotice _plain = (
  message: '您的积分已调整',
  title: null,
  threadId: null,
  actor: '',
  action: '',
  reason: '',
  time: '2026-12-22 08:00',
  postedAtMs: 1,
);

void main() {
  Future<void> mount(
    WidgetTester tester,
    _Forum forum,
    double width, {
    double scale = 1,
    DejavuThemeTokens tokens = DejavuThemeTokens.xuanPaper,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(() async {
      forum.repo.scheduler.close();
      await forum.db.close();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [inboxProvider.overrideWith((_) => forum.box)],
        child: MaterialApp(
          theme: DejavuThemeFactory.materialTheme(tokens),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: InboxPageView(
              onBack: width < 724 ? () {} : null,
              openThread: (value) => forum.selection = value,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  testWidgets('desktop returns from the thread to the open notices', (
    tester,
  ) async {
    final forum = _Forum(rows: [_highlight]);
    await mount(tester, forum, 1100);
    await tester.tap(find.byKey(const ValueKey('chat-system')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_title));
    expect(forum.box.resumeSystem, isTrue);
    InboxPageView page() => InboxPageView(
      key: UniqueKey(),
      openThread: (value) => forum.selection = value,
    );
    Future<void> show() async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [inboxProvider.overrideWith((_) => forum.box)],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(body: page()),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show();
    expect(find.text('论坛通知，不能回复'), findsOneWidget);
    expect(forum.requests, 1);
    expect(forum.box.resumeSystem, isFalse);
    forum.box.closeConversation!();
    await tester.pumpAndSettle();
    expect(find.text('论坛通知，不能回复'), findsNothing);
  });

  double top(WidgetTester tester, String id) =>
      tester.getTopLeft(find.byKey(ValueKey('chat-$id'))).dy;
  final row = find.byKey(const ValueKey('chat-system'));

  for (final (width, scale, tokens) in [
    (320.0, 1.5, DejavuThemeTokens.songYan),
    (390.0, 1.0, DejavuThemeTokens.xuanPaper),
    (1100.0, 1.0, DejavuThemeTokens.xuanQi),
  ]) {
    testWidgets('unread first, read on open, then by time at $width', (
      tester,
    ) async {
      final forum = _Forum(rows: [_highlight, _plain]);
      await mount(tester, forum, width, scale: scale, tokens: tokens);
      final split = width >= 724;
      // Lands on messages without a rule of its own.
      expect(find.byTooltip('只看未读'), findsOneWidget);
      expect(find.text('主题被设置高亮：$_title'), findsOneWidget);
      expect(find.text('1 个未读会话'), findsOneWidget);
      expect(top(tester, 'system'), lessThan(top(tester, '2')));

      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('论坛通知，不能回复'), findsOneWidget);
      expect(find.text('主题被设置高亮'), findsOneWidget);
      expect(find.text('理由 内容不错'), findsOneWidget);
      expect(find.text(_plain.message), findsOneWidget);
      expect(forum.box.systems, 0);
      expect(forum.requests, 1);
      if (split) {
        // The row must not slide away under the pointer.
        expect(top(tester, 'system'), lessThan(top(tester, '2')));
      } else {
        expect(row.hitTestable(), findsNothing);
      }

      await tester.tap(find.text(_title));
      expect(forum.selection?.threadId, '42');
      expect(forum.selection?.locator, const PageNumber(1));

      if (split) {
        forum.box.closeConversation!();
      } else {
        await tester.tap(find.byTooltip('返回消息'));
      }
      await tester.pumpAndSettle();
      expect(top(tester, 'system'), greaterThan(top(tester, '2')));
      expect(top(tester, 'system'), lessThan(top(tester, '3')));
      expect(find.text('0 个未读会话'), findsOneWidget);
      await tester.tap(find.byTooltip('只看未读'));
      await tester.pumpAndSettle();
      expect(row, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('resizing keeps the marks of the open notices', (tester) async {
    final forum = _Forum(rows: [_highlight]);
    await mount(tester, forum, 1100);
    await tester.tap(row);
    await tester.pumpAndSettle();
    Color? mark() =>
        tester.widget<Text>(find.text(_highlight.time)).style?.color;
    expect(mark(), DejavuThemeTokens.xuanPaper.accentPrimary);
    await tester.binding.setSurfaceSize(const Size(600, 780));
    await tester.pumpAndSettle();
    expect(find.byTooltip('返回消息'), findsOneWidget);
    expect(mark(), DejavuThemeTokens.xuanPaper.accentPrimary);
    expect(forum.requests, 1);
  });

  testWidgets('a notice arriving under the reader waits for the return', (
    tester,
  ) async {
    final forum = _Forum(rows: [_plain]);
    await mount(tester, forum, 390);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(forum.requests, 1);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('帖')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    forum.rows = [_highlight, _plain];
    forum.hints.add((owner: '1', messages: 0, replies: 0, systems: 1));
    await tester.pumpAndSettle();
    expect(forum.requests, 1);
    expect(forum.box.systems, 1);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);
    expect(forum.requests, 2);
    expect(forum.box.systems, 0);

    forum.fail = true;
    forum.hints.add((owner: '1', messages: 0, replies: 0, systems: 1));
    await tester.pumpAndSettle();
    forum.box.touch();
    await tester.pumpAndSettle();
    expect(forum.requests, 3);
    expect(find.text('刷新失败，保留原记录'), findsOneWidget);
  });

  testWidgets('no row without notices, preview follows privacy', (
    tester,
  ) async {
    final forum = _Forum(unread: 0);
    await mount(tester, forum, 390);
    expect(forum.requests, 1);
    expect(row, findsNothing);
    await forum.repo.saveSystemNotices('1', [_highlight]);
    await forum.box.load(true);
    await tester.pumpAndSettle();
    expect(row, findsOneWidget);
    expect(find.textContaining(_title), findsOneWidget);
    forum.box.togglePrivacy();
    await tester.pumpAndSettle();
    expect(find.textContaining(_title), findsNothing);
  });

  testWidgets('a failed fetch keeps the count and offers a retry', (
    tester,
  ) async {
    final forum = _Forum(rows: [_highlight])..fail = true;
    await mount(tester, forum, 390);
    expect(find.text('1 条新消息'), findsOneWidget);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('加载失败'), findsOneWidget);
    expect(forum.box.systems, 1);
    forum.fail = false;
    await tester.tap(find.text('重新加载'));
    await tester.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);
    expect(forum.box.systems, 0);
  });

  test('only the known sentence is shortened', () {
    expect(systemHeadline(_highlight), '主题被设置高亮');
    expect(systemHeadline(_plain), _plain.message);
  });
}
