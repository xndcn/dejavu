import 'dart:io';
import 'dart:ui' as ui;

import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/feed/feed_page.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Forum implements ForumAdapter {
  final start = DateTime.now().toUtc();
  final calls = <String>[];
  int added = 0;
  int extraReplies = 0;

  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const {};
  @override
  Stream<SessionState> get sessionChanges => const Stream.empty();
  @override
  Future<Session> restoreSession() async => Session(
    siteId: siteId,
    userId: '1',
    username: 'reader',
    restoredAt: start,
  );
  @override
  Future<Session> login(LoginRequest request) => restoreSession();
  @override
  Future<void> logout() async {}
  @override
  Future<List<Board>> fetchBoards() async => const [
    Board(id: '2', name: 'Discovery'),
    Board(id: '6', name: 'Buy & Sell'),
  ];
  @override
  Future<ThreadListPage> fetchThreadList(
    String boardId, {
    int page = 1,
    ThreadListMode mode = ThreadListMode.latest,
    ThreadListTimeQuery? timeQuery,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) async {
    calls.add('$boardId/$page/${ForumRequestContext.isRevalidation}');
    final extra = boardId == '2' ? added : 0;
    const titles = [
      '周末去山里走走，有哪些轻装路线？',
      '书房的灯终于换好了',
      '分享几张昨晚拍到的月亮',
      '旧电脑改家用服务器的功耗记录',
      '通勤骑行如何收纳雨具',
      '最近读完的一本好书',
      '手磨咖啡，聊聊不同的水温',
      '在阳台种了一季薄荷',
    ];
    return ThreadListPage(
      boardId: boardId,
      page: page,
      totalPages: 1,
      threads: [
        for (var i = -extra; i < 24; i++)
          ThreadSummary(
            id: '${int.parse(boardId) * 1000 - i}',
            boardId: boardId,
            title: i == -2
                ? '昨天的散步路线有了新建议'
                : i < 0
                ? '新帖 ${-i} · 城市漫步随手拍'
                : '${titles[i % titles.length]} · ${i + 1}',
            authorName: ['东山', '林间', '老船长', '知秋'][i % 4],
            authorId: '${i % 4 + 1}',
            createdDate: i == -2
                ? start.subtract(const Duration(days: 1))
                : i < 0
                ? start
                : start.subtract(const Duration(hours: 2)),
            replyCount: i == 0 ? 20 + extraReplies : 20 + i,
            viewCount: 180 + i,
            lastPostAt: start.subtract(Duration(minutes: i)),
            lastPosterName: '山风',
          ),
      ],
    );
  }

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async => ThreadPage(
    threadId: threadId,
    boardId: '2',
    title: '散步',
    page: 1,
    totalPages: 1,
    posts: const [],
  );
  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://example.invalid/$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Latest return checks preserve the displayed and committed page', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'enabledRootBoardsBySite': '{"4d4y":["2","6"]}',
    });
    final prefs = await SharedPreferences.getInstance();
    final db = DejavuDatabase(NativeDatabase.memory());
    final dir = Directory.systemTemp.createTempSync('feed_return_');
    final forum = _Forum();
    var now = forum.start;
    final scheduler = RequestScheduler(
      minSpacing: Duration.zero,
      maxSpacing: Duration.zero,
    );
    final repo = ForumRepository(
      adapter: forum,
      db: db,
      scheduler: scheduler,
      reparser: const DiscuzIsolateReparser(useIsolate: false),
      clock: () => now,
    );
    final deps = AppDependencies(
      adapter: forum,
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
      avatarCache: AvatarDiskCache(dir),
      prefs: prefs,
      secretStore: MemorySecretStore(),
      supportDirPath: dir.path,
    );
    final states = <AppLifecycleState>[];
    final listener = AppLifecycleListener(
      onStateChange: (state) {
        states.add(state);
        debugPrint('FEED lifecycle $state');
      },
    );
    addTearDown(() async {
      listener.dispose();
      scheduler.close();
      deps.disposeImages();
      await db.close();
      await dir.delete(recursive: true);
    });
    final capture = GlobalKey();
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
        child: RepaintBoundary(
          key: capture,
          child: const DejavuApp(enableWindowControls: false),
        ),
      ),
    );
    final out = Directory(
      Platform.isAndroid
          ? '/sdcard/Download/dejavu_feed_${DateTime.now().microsecondsSinceEpoch}'
          : const String.fromEnvironment(
              'FEED_OUT',
              defaultValue: '/tmp/dejavu_feed',
            ),
    );
    final pill = find.byKey(const Key('feed_new_posts_pill'));
    Finder update(String label) => find.descendant(
      of: pill,
      matching: find.byWidgetPredicate(
        (w) => w is Text && w.semanticsLabel == label,
      ),
    );
    final pane = find.byType(EditorialFeedPane);
    ScrollController scroll() => tester
        .widget<ListView>(
          find.descendant(of: pane, matching: find.byType(ListView)).first,
        )
        .controller!;
    Future<void> settle() async {
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
    }

    Future<void> snap(String name) async {
      await settle();
      debugPrint('FEED $name ${forum.calls} offset=${scroll().offset}');
      if (!const bool.fromEnvironment('FEED_CAPTURE')) return;
      await out.create(recursive: true);
      debugPrint('FEED_CAPTURE_DIR=${out.path}');
      final boundary =
          capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(
        pixelRatio: Platform.isAndroid ? 2 : 1,
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      await File(
        '${out.path}/$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
    }

    Future<void> board(String title) async {
      await tester.tap(find.text(title).first);
      await settle();
    }

    await snap('01-initial');
    expect(forum.calls, ['2/1/false']);
    await board('Buy & Sell');
    now = now.add(const Duration(seconds: 60));
    await board('Discovery');
    expect(forum.calls, ['2/1/false', '6/1/false']);
    await board('Buy & Sell');
    forum.added = 1;
    now = now.add(const Duration(milliseconds: 1));
    await board('Discovery');
    await snap('02-return');
    expect(forum.calls, ['2/1/false', '6/1/false', '2/1/true']);
    expect(update('1 个新主题 · 点击更新'), findsOneWidget);
    expect(find.textContaining('新帖 1 ·'), findsNothing);
    scroll().jumpTo(280);
    await settle();
    forum.added = 12;
    forum.extraReplies = 5;
    now = now.add(const Duration(seconds: 61));
    states.clear();
    if (const bool.fromEnvironment('FEED_NATIVE_RESUME')) {
      debugPrint('FEED_WAIT_FOR_NATIVE_RESUME');
      for (
        var i = 0;
        i < 200 && !states.contains(AppLifecycleState.resumed);
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(
        states,
        containsAllInOrder([
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]),
      );
    } else {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    await snap('03-resume');
    expect(forum.calls, ['2/1/false', '6/1/false', '2/1/true', '2/1/true']);
    expect(scroll().offset, closeTo(280, 0.5));
    expect((await repo.watchThreadList('2').first).threads.first.id, '2000');
    // Five same-minute replies count once. Topic 2002 predates the
    // displayed page despite its higher ID, so it is the second revival.
    expect(update('11 个新主题 · 2 帖有新回复 · 点击更新'), findsOneWidget);
    scroll().jumpTo(0);
    await snap('03-inline');
    expect(update('11 个新主题 · 2 帖有新回复 · 点击更新'), findsOneWidget);
    scroll().jumpTo(280);
    await settle();
    await tester.tap(pill);
    await snap('04-accepted');
    expect(scroll().offset, closeTo(0, 0.5));
    expect(find.textContaining('新帖 12 ·'), findsOneWidget);
    expect(pill, findsNothing);
    expect((await repo.watchThreadList('2').first).threads.first.id, '2012');
    // A new check must compare against the accepted page, not the initial one.
    await board('Buy & Sell');
    forum.extraReplies = 9;
    now = now.add(const Duration(seconds: 61));
    final callsBefore = forum.calls.length;
    await board('Discovery');
    await snap('05-replies');
    expect(forum.calls.skip(callsBefore), ['2/1/true']);
    expect(update('1 帖有新回复 · 点击更新'), findsOneWidget);
    final close = find.descendant(of: pill, matching: find.byTooltip('关闭提示'));
    expect(tester.getSize(close), const Size.square(40));
    await tester.tap(close);
    await settle();
    expect(pill, findsNothing);

    // The next stale check can offer the same uncommitted replies again.
    await board('Buy & Sell');
    now = now.add(const Duration(seconds: 61));
    await board('Discovery');
    scroll().jumpTo(280);
    await settle();
    expect(update('1 帖有新回复 · 点击更新'), findsOneWidget);
    expect(tester.getSize(close), const Size.square(40));
    await tester.tap(close);
    await snap('06-dismissed');
    expect(pill, findsNothing);
    expect(scroll().offset, closeTo(280, 0.5));
    final committed = await repo.watchThreadList('2').first;
    expect(committed.threads.firstWhere((t) => t.id == '2000').replyCount, 25);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
