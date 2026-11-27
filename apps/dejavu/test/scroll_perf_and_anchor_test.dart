import 'dart:io';

import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

class _MultiPageAdapter implements ForumAdapter {
  _MultiPageAdapter(this.pages);

  final Map<int, ThreadPage> pages;

  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{};
  @override
  Stream<SessionState> get sessionChanges => const Stream<SessionState>.empty();
  @override
  Future<Session> login(LoginRequest request) => throw UnimplementedError();
  @override
  Future<Session?> restoreSession() async => null;
  @override
  Future<void> logout() async {}
  @override
  Future<List<Board>> fetchBoards() async => const <Board>[];
  @override
  Future<ThreadListPage> fetchThreadList(
    String boardId, {
    int page = 1,
    ThreadListMode mode = ThreadListMode.latest,
    TransferProgressCallback? onProgress,
  }) => throw UnimplementedError();
  @override
  Future<ThreadPage> fetchThreadPage(String threadId, PageLocator at) async {
    return switch (at) {
      PageNumber(:final page) => pages[page] ?? pages.values.first,
      LastPage() => pages[pages.keys.reduce((a, b) => a > b ? a : b)]!,
      ContainingPost(:final postId) => pages.values.firstWhere(
        (p) => p.posts.any((post) => post.id == postId),
        orElse: () => pages.values.first,
      ),
    };
  }

  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

ThreadPage _buildSyntheticPage(int pageNum, int totalPages, int countPerPage) {
  final baseFloor = (pageNum - 1) * countPerPage + 1;
  final now = DateTime.utc(2026, 11, 27, 8, 0);
  final posts = List<Post>.generate(countPerPage, (i) {
    final floor = baseFloor + i;
    return Post(
      id: 'p_${pageNum}_$i',
      sortKey: floor,
      floor: floor,
      authorName: 'member_$floor',
      authorId: '$floor',
      postedAt: now.add(Duration(minutes: floor)),
      rawHtml: '<p>floor $floor</p>',
      contentHash: 'hash_$floor',
      content: Content(<Block>[
        TextBlock(<Inline>[
          TextRun(
            '第 $pageNum 页 · #$floor 楼讨论正文：测试长帖流畅滚动与前插页像素锚点稳定收敛机制。'
            '本段包含多行排印文本以模拟真实社区楼层高度变化。',
          ),
        ]),
        if (i % 5 == 0)
          const ImageBlock(
            url: 'https://example.com/photo.jpg',
            width: 800,
            height: 450,
          ),
        if (i % 7 == 0)
          const EmbedBlock(
            kind: EmbedKind.video,
            platform: VideoPlatform.bilibili,
            url: 'https://www.bilibili.com/video/BV1xx411c7mD',
            mediaId: 'BV1xx411c7mD',
          ),
      ]),
    );
  });

  return ThreadPage(
    threadId: 'perf_thread',
    boardId: '2',
    title: '150 楼长帖连续滚动与前插锚点性能基准',
    page: pageNum,
    totalPages: totalPages,
    posts: posts,
  );
}

void main() {
  testWidgets(
    'Prepending page 1 above anchored page 2 converges viewport anchor within <= 0.5px drift and handles 150-post fling smoothly',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('dejavu_perf_test_');

      final pages = <int, ThreadPage>{
        1: _buildSyntheticPage(1, 3, 50),
        2: _buildSyntheticPage(2, 3, 50),
        3: _buildSyntheticPage(3, 3, 50),
      };
      final adapter = _MultiPageAdapter(pages);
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

      await tester.binding.setSurfaceSize(const Size(960, 800));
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
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.paper),
            home: Scaffold(
              body: LayoutBuilder(
                builder: (context, constraints) => ThreadReaderPane(
                  selection: const ThreadSelection(
                    threadId: 'perf_thread',
                    locator: PageNumber(2),
                    initialTitle: '150 楼长帖连续滚动与前插锚点性能基准',
                    boardId: '2',
                  ),
                  isWide: constraints.maxWidth >= 760,
                  imageWidgetBuilder: (ctx, block, w, h) => ColoredBox(
                    color: const Color(0xFFCCCCCC),
                    child: SizedBox(width: w, height: h),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      await tester.pump();

      // Anchor on page 2 first floor (#51)
      final anchorFinder = find.textContaining('#51');
      expect(anchorFinder, findsWidgets);
      final beforeTop = tester.getTopLeft(anchorFinder.first).dy;

      // Trigger loading previous page (page 1)
      await tester.tap(find.text('加载上一页（第 1 页）'));
      for (var i = 0; i < 24; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (i == 1) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
        }
      }

      // Page 1 header indicator confirms pages 1–2 loaded while #51 stayed pinned!
      expect(find.text('第 1–2 / 3 页'), findsOneWidget);
      final afterTop = tester.getTopLeft(anchorFinder.first).dy;
      final driftPx = (afterTop - beforeTop).abs();
      expect(
        driftPx,
        lessThanOrEqualTo(0.5),
        reason: 'Prepend anchor drifted by ${driftPx.toStringAsFixed(2)}px',
      );

      // Move through several floors after the header is already shown.
      final canvas = find.byType(CustomScrollView);
      final controller = tester.widget<CustomScrollView>(canvas).controller!;
      final originalOffset = controller.offset;
      controller.jumpTo(originalOffset + 160);
      await tester.pump();
      final initialProgress = tester
          .widget<ReadingProgressHairline>(find.byType(ReadingProgressHairline))
          .progress;
      var canvasChanges = 0;
      for (var step = 1; step <= 30; step++) {
        final previous = tester.widget<CustomScrollView>(canvas);
        controller.jumpTo(originalOffset + 160 + step * 44);
        await tester.pump();
        if (!identical(tester.widget<CustomScrollView>(canvas), previous)) {
          canvasChanges++;
        }
      }
      expect(
        tester
            .widget<ReadingProgressHairline>(
              find.byType(ReadingProgressHairline),
            )
            .progress,
        greaterThan(initialProgress),
      );
      expect(
        canvasChanges,
        0,
        reason: 'Floor progress rebuilt the reading canvas',
      );

      // A single scrollbar jump must report the destination even with no further input.
      controller.jumpTo(controller.offset + 1400);
      await tester.pump();
      await tester.pump();
      final sliver = tester.widget<SuperSliverList>(
        find.byType(SuperSliverList),
      );
      final firstVisibleFloor = sliver.listController!.visibleRange!.$1 + 1;
      expect(find.text(' · $firstVisibleFloor 楼'), findsOneWidget);

      // On phones the stepper stays under the thumb during its own scroll.
      await tester.binding.setSurfaceSize(const Size(412, 840));
      await tester.pumpAndSettle();
      final stepper = find
          .byKey(const Key('mobile_floor_stepper'))
          .hitTestable();
      final topFloor = sliver.listController!.visibleRange!.$1;
      final originalCanvas = tester.widget<CustomScrollView>(canvas);
      for (var step = 1; step <= 2; step++) {
        await tester.tap(stepper);
        await tester.pumpAndSettle();
        expect(sliver.listController!.visibleRange!.$1, topFloor + step);
        expect(stepper, findsOneWidget);
      }
      await tester.longPress(stepper);
      await tester.pumpAndSettle();
      expect(sliver.listController!.visibleRange!.$1, topFloor + 1);

      // A manual scroll still hides and reveals the chrome without replacing
      // the sliver delegate and rebuilding the resident post content.
      await tester.drag(canvas, const Offset(0, -210));
      await tester.pumpAndSettle();
      expect(stepper, findsNothing);
      expect(find.byKey(const Key('reader_typography_button')), findsNothing);
      expect(tester.widget<CustomScrollView>(canvas), same(originalCanvas));
      await tester.drag(canvas, const Offset(0, 180));
      await tester.pumpAndSettle();
      expect(stepper, findsOneWidget);
      expect(tester.widget<CustomScrollView>(canvas), same(originalCanvas));

      // Fling rapidly down through page 2 -> triggers page 3 seamlessly with zero exceptions
      final scrollable = find.byType(CustomScrollView);
      for (var step = 0; step < 6; step++) {
        await tester.fling(scrollable, const Offset(0, -1800), 2500);
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
      }
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => db.close());
      await tester.binding.setSurfaceSize(null);
    },
  );
}
