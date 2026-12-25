import 'dart:io';

import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FlowStubAdapter implements ForumAdapter {
  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{};
  @override
  Stream<SessionState> get sessionChanges => const Stream<SessionState>.empty();
  @override
  Future<Session> login(LoginRequest request) async => Session(
    siteId: '4d4y',
    userId: '1',
    username: request.username,
    restoredAt: DateTime.utc(2026, 11, 27),
  );
  @override
  Future<Session?> restoreSession() async => Session(
    siteId: '4d4y',
    userId: '1',
    username: 'dx3906',
    restoredAt: DateTime.utc(2026, 11, 27),
  );
  @override
  Future<void> logout() async {}
  @override
  Future<List<Board>> fetchBoards() async => const <Board>[];
  @override
  Future<ThreadListPage> fetchThreadList(
    String boardId, {
    int page = 1,
    ThreadListMode mode = ThreadListMode.latest,
    ThreadListTimeQuery? timeQuery,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) async => ThreadListPage(
    boardId: boardId,
    page: page,
    totalPages: 1,
    threads: <ThreadSummary>[
      ThreadSummary(
        id: 'flow_101',
        boardId: boardId,
        title: '端到端流程验证帖子',
        authorName: 'member_1',
        authorId: '1',
        createdDate: DateTime.utc(2026, 11, 27),
        replyCount: 39,
        viewCount: 100,
        lastPostAt: DateTime.utc(2026, 11, 27, 9, 0),
        lastPosterName: 'bob',
      ),
    ],
  );
  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    const perPage = 20;
    final page = switch (at) {
      PageNumber(:final page) => page,
      LastPage() => 2,
      ContainingPost(:final postId) => (int.parse(postId) - 1) ~/ perPage + 1,
    };
    return ThreadPage(
      threadId: threadId,
      boardId: '2',
      title: '端到端流程验证帖子',
      page: page,
      totalPages: 2,
      posts: <Post>[
        for (
          var floor = (page - 1) * perPage + 1;
          floor <= page * perPage;
          floor++
        )
          Post(
            id: '$floor',
            sortKey: floor,
            floor: floor,
            authorName: floor == 26 ? 'member_1' : 'member_$floor',
            authorId: floor == 26 ? '1' : '$floor',
            postedAt: DateTime.utc(2026, 11, 27, 8, floor),
            rawHtml: '<p>楼层 $floor 的正文</p>',
            contentHash: 'h$floor',
            content: Content([
              for (var line = 0; line <= floor % 4; line++)
                TextBlock([TextRun('楼层 $floor 的正文 · $line')]),
            ]),
          ),
      ],
    );
  }

  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Thread list opens the bookmark, newest or first new reply', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'ocr.guidePromptSeen': true,
      'semantic.guidePromptSeen': true,
    });
    final prefs = await SharedPreferences.getInstance();
    final db = DejavuDatabase(NativeDatabase.memory());
    final tmp = Directory.systemTemp.createTempSync('dejavu_e2e_');
    final adapter = _FlowStubAdapter();
    final scheduler = RequestScheduler(
      minSpacing: Duration.zero,
      maxSpacing: Duration.zero,
    );
    final caughtUpAt = DateTime.utc(2026, 11, 27, 12);
    var now = caughtUpAt;
    final repo = ForumRepository(
      adapter: adapter,
      db: db,
      scheduler: scheduler,
      reparser: const DiscuzIsolateReparser(useIsolate: false),
      clock: () => now,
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
      avatarCache: AvatarDiskCache(tmp),
      prefs: prefs,
      secretStore: MemorySecretStore(),
    );
    addTearDown(() {
      scheduler.close();
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
        child: const DejavuApp(enableWindowControls: false),
      ),
    );

    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
    }
    await tester.pump();

    expect(find.text('端到端流程验证帖子'), findsOneWidget);
    await tester.tap(find.text('端到端流程验证帖子'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
    }
    await tester.pump();

    expect(find.text('楼层 1 的正文 · 0'), findsOneWidget);
    expect(find.textContaining('上次读到这里'), findsNothing);
    final reader = find.byType(ThreadReaderPane);
    final canvas = find.descendant(
      of: reader,
      matching: find.byType(CustomScrollView),
    );
    ScrollController controller() =>
        tester.widget<CustomScrollView>(canvas).controller!;
    final wide = tester.widget<ThreadReaderPane>(reader).isWide;
    Future<void> scrollToFloor(int floor, double step) async {
      await tester.scrollUntilVisible(
        find.byKey(ValueKey('floor_header_$floor')),
        step,
        scrollable: find
            .descendant(of: canvas, matching: find.byType(Scrollable))
            .first,
      );
      await tester.pumpAndSettle();
      final headerTop = tester
          .getTopLeft(find.byKey(ValueKey('floor_header_$floor')))
          .dy;
      final viewportTop = tester.getTopLeft(canvas).dy;
      controller().jumpTo(controller().offset + (headerTop - viewportTop) + 12);
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey('pinned_floor_header_$floor')),
        findsOneWidget,
      );
    }

    Future<void> leaveReader() async {
      if (wide) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      } else {
        await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();
      expect(reader, findsNothing);
    }

    Future<void> reopenAt(int floor) async {
      await leaveReader();
      final saved = await repo.loadReadProgress('flow_101');
      expect(saved?.lastReadPostId, '$floor');
      expect(saved?.lastReadSortKey, floor);

      await tester.tap(find.text('端到端流程验证帖子').first);
      await tester.pumpAndSettle();
      final mark = find.byKey(ValueKey('last_read_$floor'));
      expect(mark, findsOneWidget);
      final markerOffset =
          tester.getTopLeft(mark).dy - tester.getTopLeft(canvas).dy;
      expect(
        markerOffset,
        closeTo(0, 0.5),
        reason: 'start of resumed floor $floor',
      );
      expect(
        tester.getTopLeft(find.byKey(ValueKey('floor_header_$floor'))).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(mark).dy - 0.5),
      );
    }

    final scope = ProviderScope.containerOf(
      tester.element(reader),
      listen: false,
    );
    Future<String?> savedFloor() async {
      await scope.read(activeReadFlusherProvider).flushNow();
      return (await repo.loadReadProgress('flow_101'))?.lastReadPostId;
    }

    final filter = find.byKey(const Key('reader_view_filter_button'));
    final scrubber = find.byKey(const Key('reader_page_scrubber_trigger'));
    await scrollToFloor(12, 300);
    if (!wide && filter.hitTestable().evaluate().isEmpty) {
      controller().jumpTo(controller().offset + 70);
      await tester.pumpAndSettle();
      await tester.drag(canvas, const Offset(0, 56));
      await tester.pumpAndSettle();
    }
    final header12 = find.byKey(const ValueKey('floor_header_12'));
    final originalTop =
        tester.getTopLeft(header12).dy - tester.getTopLeft(canvas).dy;
    expect(await savedFloor(), '12');
    await tester.tap(filter);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reader_view_filter_option_op')));
    await tester.pumpAndSettle();
    expect(find.text('楼层 12 的正文 · 0'), findsNothing);
    expect(await savedFloor(), '12');
    await tester.tap(find.byKey(const Key('reader_view_filter_clear_btn')));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(header12).dy - tester.getTopLeft(canvas).dy,
      closeTo(originalTop, 0.5),
    );
    expect(await savedFloor(), '12');

    await tester.tap(scrubber);
    await tester.pumpAndSettle();
    final ruler = find.byType(EditorialRulerSlider);
    await tester.tapAt(tester.getTopRight(ruler) + const Offset(-4, 12));
    await tester.pumpAndSettle();
    expect(find.textContaining('#21 – #40 楼'), findsOneWidget);
    expect(find.text('跳至第 2 页').hitTestable(), findsOneWidget);
    await tester.tap(find.text('末页'));
    await tester.pumpAndSettle();
    expect(find.text('楼层 21 的正文 · 0').hitTestable(), findsOneWidget);
    expect(await savedFloor(), '21');

    await scrollToFloor(32, 380);
    await reopenAt(32);
    await reopenAt(32); // Return immediately, without scrolling.
    for (var cycle = 0; cycle < 3; cycle++) {
      final before = controller().offset;
      if (wide) {
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: tester.getCenter(canvas),
            scrollDelta: const Offset(0, 12),
          ),
        );
      } else {
        await tester.drag(canvas, const Offset(0, -36));
      }
      await tester.pumpAndSettle();
      expect(controller().offset, greaterThan(before));
      await reopenAt(32);
    }
    await scrollToFloor(27, -280);
    await reopenAt(27);
    await scrollToFloor(21, -280);
    await reopenAt(21);
    controller().jumpTo(controller().offset + 12);
    await tester.pumpAndSettle();
    await reopenAt(21);

    expect(find.text('上次读到这里 · 第 2 页'), findsOneWidget);
    await leaveReader();

    await tester.tap(wide ? find.byTooltip('我的档案与偏好设置') : find.text('我的'));
    await tester.pumpAndSettle();
    final appearance = find.byKey(const Key('me_menu_appearance'));
    if (appearance.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        appearance,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
    } else {
      await tester.ensureVisible(appearance);
      await tester.pumpAndSettle();
    }
    await tester.tap(appearance);
    await tester.pumpAndSettle();
    final behaviorTab = find.descendant(
      of: find.byKey(const Key('appearance_subtab_control')),
      matching: find.text('行为、微图与扩展'),
    );
    await tester.tap(behaviorTab);
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('resume_reading_switch'));
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(prefs.getBool('resumeReadingPosition'), isFalse);
    if (!wide) {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    await tester.tap(wide ? find.byTooltip('版块浏览 (1 / 2)') : find.text('版块'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('端到端流程验证帖子').first);
    await tester.pumpAndSettle();
    expect(
      tester.widget<ThreadReaderPane>(reader).selection.locator,
      isA<PageNumber>(),
    );
    expect(find.text('楼层 1 的正文 · 0').hitTestable(), findsOneWidget);
    await scrollToFloor(19, 380);
    expect(find.text('上次读到这里 · 第 2 页'), findsOneWidget);
    expect(find.byKey(const ValueKey('last_read_19')), findsNothing);
    await leaveReader();
    expect((await repo.loadReadProgress('flow_101'))?.lastReadPostId, '19');

    await tester.tap(wide ? find.byTooltip('我的档案与偏好设置') : find.text('我的'));
    await tester.pumpAndSettle();
    if (wide) {
      final footprintMenu = find.byKey(const Key('me_menu_footprint'));
      await tester.ensureVisible(footprintMenu);
      await tester.pumpAndSettle();
      await tester.tap(footprintMenu);
      await tester.pumpAndSettle();
    } else {
      final footprintCard = find.byKey(const Key('me_asset_card_footprint'));
      if (footprintCard.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          footprintCard,
          -300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
      } else {
        await tester.ensureVisible(footprintCard);
        await tester.pumpAndSettle();
      }
      await tester.tap(footprintCard);
      await tester.pumpAndSettle();
    }
    final recentThread = find.byKey(
      const ValueKey<String>('footprint_row_flow_101'),
    );
    await tester.ensureVisible(recentThread);
    await tester.pumpAndSettle();
    await tester.tap(recentThread);
    await tester.pumpAndSettle();
    expect(
      tester.widget<ThreadReaderPane>(reader).selection.locator,
      const PageNumber(1),
    );
    expect(find.text('楼层 1 的正文 · 0').hitTestable(), findsOneWidget);
    await scrollToFloor(18, 380);
    expect(find.byKey(const ValueKey('last_read_19')), findsOneWidget);
    await leaveReader();
    if (!wide) {
      // Pop back from FootprintPage to "我的" overview so bottom nav pill reappears.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    await tester.tap(wide ? find.byTooltip('版块浏览 (1 / 2)') : find.text('版块'));
    await tester.pumpAndSettle();
    expect(scope.read(activeNavTabProvider), 0);
    final replyAction = find.byKey(
      const ValueKey('feed_open_replies_flow_101'),
    );
    expect(replyAction.hitTestable(), findsOneWidget);
    await tester.tap(replyAction);
    await tester.pumpAndSettle();
    expect(
      tester.widget<ThreadReaderPane>(reader).selection.openReplies,
      isTrue,
    );
    expect(find.text('楼层 40 的正文 · 0').hitTestable(), findsOneWidget);
    expect(await savedFloor(), '40');

    await tester.tap(scrubber);
    await tester.pumpAndSettle();
    await tester.tap(find.text('末页'));
    await tester.pumpAndSettle();
    expect(find.text('楼层 21 的正文 · 0').hitTestable(), findsOneWidget);

    final header21 = find.byKey(const ValueKey('floor_header_21'));
    expect(
      find.descendant(of: header21, matching: find.text('楼主')),
      findsNothing,
    );
    await tester.tap(filter);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reader_view_filter_option_op')));
    await tester.pumpAndSettle();
    expect(find.text('楼层 21 的正文 · 0'), findsNothing);
    expect(find.text('楼层 22 的正文 · 0'), findsNothing);
    expect(find.text('楼层 26 的正文 · 0').hitTestable(), findsOneWidget);
    await tester.tap(find.byKey(const Key('reader_view_filter_clear_btn')));
    await tester.pumpAndSettle();
    expect(await savedFloor(), '21');

    // Toggle theme via global 'T' shortcut
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.pump(const Duration(milliseconds: 200));

    await leaveReader();
    now = DateTime.utc(2026, 11, 27, 8, 18);
    await repo.saveReadProgress(
      threadId: 'flow_101',
      lastReadPostId: '16',
      lastReadSortKey: 16,
      lastReadReplyCount: 17,
    );
    now = caughtUpAt;
    await tester.pumpAndSettle();
    expect(tester.widget<Semantics>(replyAction).properties.label, '跳到第一条新回复');
    await tester.tap(replyAction);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('new_replies_19')).hitTestable(),
      findsOneWidget,
    );
    expect(await savedFloor(), '19');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(() => db.close());
  });
}
