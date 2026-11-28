import 'dart:io';

import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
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
        authorName: 'alice',
        authorId: '10',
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
            authorName: 'member_$floor',
            authorId: '$floor',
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

  testWidgets('Thread list resumes the last visible floor', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final db = DejavuDatabase(NativeDatabase.memory());
    final tmp = Directory.systemTemp.createTempSync('dejavu_e2e_');
    final adapter = _FlowStubAdapter();
    final scheduler = RequestScheduler(
      minSpacing: Duration.zero,
      maxSpacing: Duration.zero,
    );
    final repo = ForumRepository(
      adapter: adapter,
      db: db,
      scheduler: scheduler,
      reparser: const DiscuzIsolateReparser(useIsolate: false),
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

    Future<void> reopenAt(int floor) async {
      if (wide) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      } else {
        await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();
      expect(reader, findsNothing);
      final saved = await repo.loadReadProgress('flow_101');
      expect(saved?.lastReadPostId, '$floor');
      expect(saved?.lastReadSortKey, floor);

      await tester.tap(find.text('端到端流程验证帖子').first);
      await tester.pumpAndSettle();
      final header = find.byKey(ValueKey('floor_header_$floor'));
      expect(header, findsOneWidget);
      final headerOffset =
          tester.getTopLeft(header).dy - tester.getTopLeft(canvas).dy;
      expect(
        headerOffset,
        closeTo(0, 0.5),
        reason: 'top of resumed floor $floor',
      );
    }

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

    // Toggle theme via global 'T' shortcut
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.pump(const Duration(milliseconds: 200));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(() => db.close());
  });
}
