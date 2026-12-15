import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/forum_image_store.dart';
import 'package:dejavu/core/image_save_service.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/gallery/image_gallery_page.dart';
import 'package:dejavu/features/reader/content_view.dart';
import 'package:dejavu/features/reader/post_image.dart';
import 'package:dejavu/features/reader/thread_minimap_scrubber.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forui/forui.dart' show FLucideIcons;
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

import 'support/image_fixtures.dart';

class _MultiPageAdapter implements FavoriteForumAdapter {
  _MultiPageAdapter(this.pages);

  final Map<int, ThreadPage> pages;

  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const {ForumCapability.favorites};
  @override
  Future<FavoriteThreadsPage> fetchFavoriteThreads({
    int page = 1,
    String? pagePath,
    ForumCancellation? cancellation,
  }) async =>
      FavoriteThreadsPage(items: const [], page: page, totalPages: page);
  @override
  Future<void> addThreadFavorite(
    String threadId, {
    ForumCancellation? cancellation,
  }) async {}
  @override
  Future<void> removeThreadFavorite(
    String threadId, {
    String? favId,
    ForumCancellation? cancellation,
  }) async {}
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
    ThreadListTimeQuery? timeQuery,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) => throw UnimplementedError();
  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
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

const _longAuthor = '来自远方的读者与他的超长用户名';
const _longTitle = '一篇横跨四页的长帖，回滚后仍能看清完整的阅读坐标';

ThreadPage _buildSyntheticPage(
  int pageNum,
  int totalPages,
  int countPerPage, {
  bool withMedia = true,
}) {
  final baseFloor = (pageNum - 1) * countPerPage + 1;
  final now = DateTime.utc(2026, 11, 27, 8, 0);
  final posts = List<Post>.generate(countPerPage, (i) {
    final floor = baseFloor + i;
    return Post(
      id: 'p_${pageNum}_$i',
      sortKey: floor,
      floor: floor,
      authorName: floor == 2 ? _longAuthor : 'member_$floor',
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
        if (withMedia && i % 5 == 0)
          const ImageBlock(
            url: 'https://example.com/photo.jpg',
            width: 800,
            height: 450,
          ),
        if (withMedia && i % 7 == 0)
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
    title: _longTitle,
    page: pageNum,
    totalPages: totalPages,
    posts: posts,
  );
}

Future<DejavuDatabase> _pumpPagedReader(
  WidgetTester tester,
  Map<int, ThreadPage> pages, {
  required Size size,
  int initialPage = 1,
  double scale = 1,
  bool reduceMotion = false,
  DejavuThemeTokens tokens = DejavuThemeTokens.xuanPaper,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();
  final db = DejavuDatabase(NativeDatabase.memory());
  final tmp = Directory.systemTemp.createTempSync('dejavu_perf_test_');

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

  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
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
      child: Consumer(
        builder: (context, ref, home) {
          final settings = ref.watch(appSettingsProvider);
          return MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              settings.themePreference == DejavuThemePreference.xuanQi
                  ? DejavuThemeTokens.xuanQi
                  : tokens,
              bodyFontSize: settings.bodyFontSize,
              readingRhythm: settings.readingRhythm,
            ),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: reduceMotion,
                textScaler: TextScaler.linear(scale),
              ),
              child: child!,
            ),
            home: home,
          );
        },
        child: Scaffold(
          body: LayoutBuilder(
            builder: (context, constraints) => ThreadReaderPane(
              onBack: () {},
              onOpenAiSummary: () {},
              selection: ThreadSelection(
                threadId: 'perf_thread',
                locator: PageNumber(initialPage),
                initialTitle: pages[initialPage]!.title,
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

  return db;
}

Future<void> _closePagedReader(WidgetTester tester, DejavuDatabase db) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 50));
  await tester.runAsync(db.close);
}

Map<int, ThreadPage> _fourPages() => {
  for (var n = 1; n <= 4; n++)
    n: _buildSyntheticPage(n, 4, 12, withMedia: false),
};

void main() {
  final masthead = find.byKey(const Key('reader_masthead'));
  final toolbar = find.byKey(const Key('reader_header_toolbar'));
  final ribbon = find.byKey(const Key('reader_header_title_ribbon'));
  final scrubber = find.byKey(const Key('reader_page_scrubber_trigger'));
  final canvas = find.byType(CustomScrollView);
  final progress = find.byType(ReadingProgressHairline);

  testWidgets(
    'Masthead follows pages 1–2–1 after auto-loading without replacing the canvas',
    (tester) async {
      final db = await _pumpPagedReader(
        tester,
        _fourPages(),
        size: const Size(390, 800),
      );
      await tester.pumpAndSettle();
      final controller = tester.widget<CustomScrollView>(canvas).controller!;
      final list = tester
          .widget<SuperSliverList>(find.byType(SuperSliverList))
          .listController!;
      ThreadMinimapOverlay minimap() =>
          tester.widget(find.byType(ThreadMinimapOverlay));
      void checkPage(int page) {
        expect(
          find.descendant(of: scrubber, matching: find.text('第 $page / 4 页')),
          findsOneWidget,
        );
        expect(minimap().currentPage, page);
      }

      void checkInset() {
        expect(
          minimap().mobileTopInset,
          closeTo(tester.getBottomLeft(progress).dy, .01),
        );
      }

      expect(ribbon, findsNothing);
      expect(tester.getSize(toolbar).height, 44);
      checkPage(1);
      checkInset();

      // Cross the 200px auto-load threshold, then use only resident pages.
      controller.jumpTo(controller.position.maxScrollExtent - 50);
      await tester.pumpAndSettle();
      expect(list.numberOfItems, 24);
      checkPage(1);
      final original = tester.widget<CustomScrollView>(canvas);
      final before = tester.widget<ReadingProgressHairline>(progress).progress;
      list.jumpToItem(index: 14, scrollController: controller, alignment: 0);
      await tester.pumpAndSettle();
      checkPage(2);
      expect(
        tester.widget<ReadingProgressHairline>(progress).progress,
        greaterThan(before),
      );
      expect(tester.widget<CustomScrollView>(canvas), same(original));

      // Hide both tiers, then scroll back across the page boundary to reveal them.
      await tester.drag(canvas, const Offset(0, -180));
      await tester.pumpAndSettle();
      expect(masthead, findsNothing);
      expect(tester.getTopLeft(canvas).dy, 2);
      list.jumpToItem(index: 8, scrollController: controller, alignment: 0);
      await tester.pumpAndSettle();
      await tester.drag(canvas, const Offset(0, 110));
      await tester.pumpAndSettle();
      expect(controller.offset, greaterThan(130));
      checkPage(1);
      checkInset();
      expect(find.textContaining('1–2'), findsNothing);
      expect(tester.widget<CustomScrollView>(canvas), same(original));
      expect(tester.getSize(toolbar).height, 44);
      expect(tester.getSize(ribbon).width, 390);
      expect(tester.getSize(ribbon).height, inInclusiveRange(27, 30));
      expect(tester.getTopLeft(ribbon).dy, tester.getBottomLeft(toolbar).dy);
      expect(tester.getBottomLeft(ribbon).dy, tester.getTopLeft(progress).dy);
      expect(
        find.descendant(
          of: masthead,
          matching: find.textContaining(RegExp('楼|#')),
        ),
        findsNothing,
      );
      expect(
        find.descendant(of: masthead, matching: find.byType(Wrap)),
        findsNothing,
      );
      expect(
        find.descendant(of: ribbon, matching: find.byTooltip(_longTitle)),
        findsOneWidget,
      );
      final title = tester.widget<Text>(
        find.descendant(of: ribbon, matching: find.text(_longTitle)),
      );
      expect(title.maxLines, 1);
      expect(title.overflow, TextOverflow.ellipsis);
      final offset = controller.offset;
      await tester.tap(ribbon);
      await tester.pumpAndSettle();
      expect(controller.offset, offset);

      controller.jumpTo(0);
      await tester.pumpAndSettle();
      expect(ribbon, findsNothing);
      checkInset();
      final top = tester.getTopLeft(canvas).dy;
      controller.jumpTo(180);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.getTopLeft(canvas).dy, greaterThan(top));
      expect(
        tester.getTopLeft(canvas).dy,
        lessThan(tester.getBottomLeft(ribbon).dy + 2),
      );
      await tester.pumpAndSettle();
      checkInset();
      expect(tester.widget<CustomScrollView>(canvas), same(original));

      await tester.tap(find.byKey(const Key('reader_find_toggle_btn')));
      await tester.pumpAndSettle();
      expect(
        minimap().mobileTopInset,
        closeTo(tester.getTopLeft(canvas).dy, .01),
      );
      await tester.tap(find.byKey(const Key('reader_find_close_btn')));
      await tester.pumpAndSettle();
      checkInset();
      await tester.tap(scrubber);
      await tester.pumpAndSettle();
      expect(find.text('已加载第 1–2 页'), findsOneWidget);
      expect(find.text('跳至第 1 页'), findsOneWidget);
      expect(find.text('#1 – #12 楼'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _closePagedReader(tester, db);
    },
  );

  for (final tokens in DejavuThemeTokens.builtInThemes) {
    testWidgets(
      'Masthead fits 320dp at 1.5x for all, OP and long author in ${tokens.bgCanvas}',
      (tester) async {
        final db = await _pumpPagedReader(
          tester,
          _fourPages(),
          size: const Size(320, 900),
          tokens: tokens,
          scale: 1.5,
          reduceMotion: true,
        );
        await tester.pumpAndSettle();
        final controller = tester.widget<CustomScrollView>(canvas).controller!;
        final filter = find.byKey(const Key('reader_view_filter_button'));
        final clear = find.byKey(const Key('reader_view_filter_clear_btn'));
        final search = find.byKey(const Key('reader_find_toggle_btn'));
        final pageLabel = find.text('第 1 / 4 页');
        void checkToolbar() {
          expect(tester.getSize(toolbar).height, 44);
          expect(tester.getRect(search).right, 310);
          expect(tester.getSize(filter).shortestSide, greaterThanOrEqualTo(32));
          expect(
            find.byKey(const Key('reader_thread_favorite_btn')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('reader_typography_button')),
            findsOneWidget,
          );
          expect(find.byTooltip('返回'), findsOneWidget);
          final text = tester.widget<Text>(pageLabel);
          expect(text.maxLines, 1);
          expect(text.style!.fontSize, 11.5);
          expect(text.style!.color, tokens.inkSecondary);
          final chevron = find.descendant(
            of: scrubber,
            matching: find.byIcon(FLucideIcons.chevronsUpDown),
          );
          expect(tester.widget<Icon>(chevron).color, tokens.inkMuted);
          expect(
            tester.getTopLeft(chevron).dx - tester.getTopRight(pageLabel).dx,
            closeTo(3, .1),
          );
          expect(tester.takeException(), isNull);
        }

        checkToolbar();
        expect(
          find.descendant(
            of: filter,
            matching: find.byIcon(FLucideIcons.listFilter),
          ),
          findsOneWidget,
        );
        controller.jumpTo(180);
        await tester.pump();
        expect(
          tester.getBottomLeft(ribbon).dy + 2,
          tester.getTopLeft(canvas).dy,
        );
        final title = tester.widget<Text>(
          find.descendant(of: ribbon, matching: find.text(_longTitle)),
        );
        expect(title.style!.color, tokens.inkPrimary);
        expect(
          contrastRatio(tokens.inkPrimary, tokens.bgSurface),
          greaterThanOrEqualTo(7),
        );
        for (final ink in [tokens.inkSecondary, tokens.inkMuted]) {
          expect(
            contrastRatio(ink, tokens.bgSurface),
            greaterThanOrEqualTo(4.5),
          );
        }
        checkToolbar();
        // A shorter filtered list can correct the offset during layout,
        // without issuing any user scroll notifications.
        await tester.tap(filter);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('reader_view_filter_option_op')));
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: filter, matching: find.text('楼主')),
          findsOneWidget,
        );
        checkToolbar();
        expect(controller.offset, 0);
        expect(ribbon, findsNothing);
        await tester.tap(clear);
        await tester.pumpAndSettle();
        expect(controller.offset, closeTo(180, .5));
        expect(ribbon, findsOneWidget);
        final avatar = find.byKey(const Key('floor_avatar_p_1_1'));
        await tester.ensureVisible(avatar);
        await tester.pumpAndSettle();
        await tester.tap(avatar.hitTestable().first);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('member_dossier_only_author')));
        await tester.pumpAndSettle();
        expect(find.byTooltip('只看 $_longAuthor'), findsOneWidget);
        expect(clear, findsOneWidget);
        checkToolbar();
        await _closePagedReader(tester, db);
      },
    );
  }

  testWidgets('Last page footer clears the visible thumb dock and safe area', (
    tester,
  ) async {
    tester.view.padding = const FakeViewPadding(bottom: 24);
    final db = await _pumpPagedReader(
      tester,
      _fourPages(),
      size: const Size(320, 720),
      scale: 1.5,
      initialPage: 4,
    );
    await tester.pumpAndSettle();
    final scroll = tester.widget<CustomScrollView>(canvas).controller!;
    for (var i = 0; i < 4; i++) {
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      if (scroll.position.extentAfter < .5) break;
    }
    expect(scroll.position.extentAfter, lessThan(.5));
    expect(
      tester.getBottomLeft(find.text('— 全帖完 · 共 4 页 —')).dy,
      lessThanOrEqualTo(
        tester.getTopLeft(find.byType(BottomChromeScrim)).dy + .5,
      ),
    );
    expect(tester.getSize(toolbar).height, 44);
    await _closePagedReader(tester, db);
  });

  testWidgets('Masthead stays on one 42px line on a landscape phone', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final db = await _pumpPagedReader(
      tester,
      _fourPages(),
      size: const Size(800, 360),
    );
    await tester.pumpAndSettle();
    expect(
      DejavuLayoutProfile.of(tester.element(canvas)).isPhoneLandscape,
      isTrue,
    );
    final controller = tester.widget<CustomScrollView>(canvas).controller!;
    controller.jumpTo(240);
    await tester.pumpAndSettle();
    expect(ribbon, findsNothing);
    expect(tester.getSize(masthead).height, 42);
    expect(tester.getTopLeft(canvas).dy, 44);
    expect(find.text('第 1 / 4 页'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _closePagedReader(tester, db);
  });

  testWidgets(
    'Prepending page 1 above anchored page 2 converges viewport anchor within <= 0.5px drift and handles 150-post fling smoothly',
    (tester) async {
      final pages = <int, ThreadPage>{
        1: _buildSyntheticPage(1, 3, 50),
        2: _buildSyntheticPage(2, 3, 50),
        3: _buildSyntheticPage(3, 3, 50),
      };
      final db = await _pumpPagedReader(
        tester,
        pages,
        size: const Size(960, 800),
        initialPage: 2,
      );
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

      // The divider preceding #51 is part of the second page.
      expect(find.text('第 2 / 3 页'), findsOneWidget);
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
      final anchoredCanvas = tester.widget<CustomScrollView>(canvas);
      controller.jumpTo(originalOffset - 80);
      await tester.pumpAndSettle();
      expect(find.text('第 1 / 3 页'), findsOneWidget);
      expect(tester.widget<CustomScrollView>(canvas), same(anchoredCanvas));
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
      expect(find.text(' · $firstVisibleFloor 楼'), findsNothing);
      expect(find.text('第 2 / 3 页'), findsOneWidget);

      final post = pages.values
          .expand((page) => page.posts)
          .firstWhere((post) => post.floor == firstVisibleFloor);
      final header = find.byKey(ValueKey('floor_header_${post.id}'));
      final pinned = find.byKey(ValueKey('pinned_floor_header_${post.id}'));
      expect(
        find.descendant(of: pinned, matching: find.text('#$firstVisibleFloor')),
        findsOneWidget,
      );
      final anchorY = tester.getTopLeft(header).dy;
      await tester.tap(find.byKey(const Key('reader_typography_button')));
      await tester.pumpAndSettle();
      for (final target in [
        find.byKey(const Key('aa_rhythm_loosen_button')),
        find.byKey(const Key('aa_rhythm_loosen_button')),
        find.byKey(const Key('aa_font_inc_button')),
        find.byKey(const Key('aa_rhythm_tighten_button')),
      ]) {
        await tester.tap(target);
        await tester.pump();
        for (var frame = 0; frame < 16; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(tester.getTopLeft(header).dy, closeTo(anchorY, .5));
        }
      }
      await tester.tap(find.byKey(const Key('aa_theme_xuanQi')));
      await tester.pump();
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final byline = find.byKey(ValueKey('pinned_floor_header_${post.id}'));
      final surface = tester.widget<AnimatedContainer>(
        find
            .descendant(of: byline, matching: find.byType(AnimatedContainer))
            .first,
      );
      expect(
        (surface.decoration! as BoxDecoration).color,
        DejavuThemeTokens.xuanQi.bgCanvas,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // Near the start of a thread, reflow above the anchor can be less than
      // half a pixel per frame. It must not accumulate across multiple stops.
      final previousOffset = controller.offset;
      sliver.listController!.jumpToItem(
        index: 1,
        scrollController: controller,
        alignment: 0,
      );
      await tester.pumpAndSettle();
      controller.jumpTo(controller.offset + 4);
      await tester.pumpAndSettle();
      final secondFloor = find.byKey(
        ValueKey('floor_header_${pages[1]!.posts[1].id}'),
      );
      expect(find.text('第 1 / 3 页'), findsOneWidget);
      final beforeReflow = tester.getTopLeft(secondFloor).dy;
      final settings = ProviderScope.containerOf(
        tester.element(canvas),
      ).read(appSettingsProvider.notifier);
      for (final rhythm in DejavuReadingRhythm.values) {
        await settings.updateAppearance(readingRhythm: rhythm);
        await tester.pump();
        for (var frame = 0; frame < 30; frame++) {
          await tester.pump(const Duration(milliseconds: 8));
          expect(tester.getTopLeft(secondFloor).dy, closeTo(beforeReflow, .5));
        }
      }
      controller.jumpTo(
        previousOffset.clamp(0, controller.position.maxScrollExtent),
      );
      await tester.pumpAndSettle();

      // On phones the stepper stays under the thumb during its own scroll.
      tester.view.physicalSize = const Size(412, 840);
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

      await _closePagedReader(tester, db);
    },
  );

  testWidgets(
    'Floor metadata header sticks to reading viewport top while scrolling within its floor, blocks hit-through, and scrolls out with the floor',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('dejavu_sticky_test_');
      final now = DateTime.utc(2026, 11, 27, 8, 0);

      List<Block> longBody(
        String label, {
        bool withTopImage = false,
      }) => <Block>[
        if (withTopImage)
          const ImageBlock(
            url: 'https://example.com/sticky-probe.jpg',
            width: 800,
            height: 360,
          ),
        for (var i = 0; i < 18; i++)
          TextBlock(<Inline>[
            TextRun(
              '$label 第 ${i + 1} 段长文内容：用于验证阅读滚动过程中作者、发帖时间与楼层号信息紧贴顶部固定，并在滚出该楼层时随底边平滑顶出。',
            ),
          ]),
      ];

      final page = ThreadPage(
        threadId: 'sticky_thread',
        boardId: '2',
        title: '长楼层吸顶元信息行为验证帖',
        page: 1,
        totalPages: 1,
        posts: <Post>[
          Post(
            id: 'sp1',
            sortKey: 1,
            floor: 1,
            authorName: 'alice_op',
            authorId: '1',
            postedAt: now,
            rawHtml: '<p>op</p>',
            contentHash: 'sh1',
            content: Content(longBody('首楼', withTopImage: true)),
          ),
          Post(
            id: 'sp2',
            sortKey: 2,
            floor: 2,
            authorName: 'bob_reply',
            authorId: '2',
            postedAt: now.add(const Duration(minutes: 5)),
            rawHtml: '<p>reply2</p>',
            contentHash: 'sh2',
            content: Content(longBody('二楼')),
          ),
          Post(
            id: 'sp3',
            sortKey: 3,
            floor: 3,
            authorName: 'carol_reply',
            authorId: '3',
            postedAt: now.add(const Duration(minutes: 10)),
            rawHtml: '<p>reply3</p>',
            contentHash: 'sh3',
            content: Content(longBody('三楼')),
          ),
        ],
      );

      final adapter = _MultiPageAdapter(<int, ThreadPage>{1: page});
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

      // Seed a cached AI summary so `_InlineAiBriefCard` sits between #1 and #2.
      await deps.summaryStore.save(
        StoredSummary(
          siteId: '4d4y',
          threadId: 'sticky_thread',
          coveredUntilSortKey: 3,
          coveredPostCount: 3,
          summaryMd: '## 脉络速览\n首楼与二楼围绕吸顶无缝衔接展开详细评测。',
          postIdsBySequence: const <int, String>{1: 'sp1', 2: 'sp2', 3: 'sp3'},
          mode: SummaryMode.standard,
          model: 'test-model',
          promptVersion: 2,
          createdAt: now,
        ),
      );

      await tester.binding.setSurfaceSize(const Size(960, 720));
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
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: LayoutBuilder(
                builder: (context, constraints) => ThreadReaderPane(
                  selection: const ThreadSelection(
                    threadId: 'sticky_thread',
                    locator: PageNumber(1),
                    initialTitle: '长楼层吸顶元信息行为验证帖',
                    boardId: '2',
                    replyCount: 20,
                  ),
                  isWide: constraints.maxWidth >= 760,
                  onOpenAiSummary: () {},
                  imageWidgetBuilder: (ctx, block, w, h) => ColoredBox(
                    key: const Key('sticky_probe_image'),
                    color: const Color(0xFF445566),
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

      final canvasFinder = find.byType(CustomScrollView);
      final controller = tester
          .widget<CustomScrollView>(canvasFinder)
          .controller!;
      final originalCanvas = tester.widget<CustomScrollView>(canvasFinder);
      final viewportTop = tester.getTopLeft(canvasFinder).dy;

      final header1 = find.byKey(const ValueKey<String>('floor_header_sp1'));
      final header2 = find.byKey(const ValueKey<String>('floor_header_sp2'));
      final header3 = find.byKey(const ValueKey<String>('floor_header_sp3'));
      final pinned1 = find.byKey(
        const ValueKey<String>('pinned_floor_header_sp1'),
      );
      final pinned2 = find.byKey(
        const ValueKey<String>('pinned_floor_header_sp2'),
      );
      expect(header1, findsOneWidget);
      expect(pinned1, findsNothing);

      final initialHeader1Top = tester.getTopLeft(header1).dy;
      final header1Height = tester.getSize(header1).height;
      // Before scrolling, OP header rests below the hero masthead/title.
      expect(initialHeader1Top, greaterThan(viewportTop + 40));

      // Scroll past the OP masthead so the inline image slides under the pinned OP header.
      final pinScrollOffset = initialHeader1Top - viewportTop + 80;
      controller.jumpTo(pinScrollOffset);
      await tester.pump();
      expect(pinned1, findsOneWidget);
      expect(tester.getTopLeft(pinned1).dy, closeTo(viewportTop, 0.01));
      expect(
        tester.widget<CustomScrollView>(canvasFinder),
        same(originalCanvas),
      );
      final pinned1Widget = tester.widget(pinned1);

      // Tapping the pinned header must NOT pass through to the inline image underneath.
      await tester.tapAt(tester.getCenter(pinned1));
      await tester.pump();
      expect(find.byType(ImageGalleryPage), findsNothing);

      // Scrolling further within floor #1 keeps #1 pinned at exact y=0 with zero rebuilds.
      controller.jumpTo(pinScrollOffset + 180);
      await tester.pump();
      expect(tester.getTopLeft(pinned1).dy, closeTo(viewportTop, 0.01));
      expect(tester.widget(pinned1), same(pinned1Widget));
      expect(
        tester.widget<CustomScrollView>(canvasFinder),
        same(originalCanvas),
      );

      // Scroll down through floor #1 + inline AI brief card until floor #2 enters; #1 stays pinned.
      while (header2.evaluate().isEmpty) {
        controller.jumpTo(controller.offset + 240);
        await tester.pump();
        if (header2.evaluate().isEmpty ||
            tester.getTopLeft(header2).dy > viewportTop + header1Height + 4) {
          expect(tester.getTopLeft(pinned1).dy, closeTo(viewportTop, 0.01));
        }
      }
      expect(find.byKey(const Key('reader_inline_ai_brief')), findsOneWidget);

      // Right before #2 touches #1's bottom edge, #1 must STILL be pinned at viewportTop.
      final justBeforeTouch =
          controller.offset +
          (tester.getTopLeft(header2).dy - viewportTop) -
          header1Height -
          4;
      controller.jumpTo(justBeforeTouch);
      await tester.pump();
      expect(tester.getTopLeft(pinned1).dy, closeTo(viewportTop, 0.01));

      // Mid push-out: #2 pushes #1 upward edge-to-edge with zero gap.
      final pushOutScroll = justBeforeTouch + 4 + header1Height / 2;
      controller.jumpTo(pushOutScroll);
      await tester.pump();
      expect(tester.getTopLeft(pinned1).dy, lessThan(viewportTop - 4));
      expect(
        tester.getBottomLeft(pinned1).dy,
        closeTo(tester.getTopLeft(header2).dy, 0.5),
      );

      // The exact moment #1 finishes exiting, #2 is already locked at viewportTop synchronously.
      final handoffScroll = pushOutScroll + header1Height / 2;
      controller.jumpTo(handoffScroll);
      await tester.pump();
      expect(pinned1, findsNothing);
      expect(pinned2, findsOneWidget);
      expect(tester.getTopLeft(pinned2).dy, closeTo(viewportTop, 0.01));

      // Scroll through floor #2 until floor #3 enters and verify zero-gap push-out for normal floors too.
      final header2Height = tester.getSize(pinned2).height;
      while (header3.evaluate().isEmpty) {
        controller.jumpTo(controller.offset + 240);
        await tester.pump();
        if (header3.evaluate().isEmpty ||
            tester.getTopLeft(header3).dy > viewportTop + header2Height + 4) {
          expect(tester.getTopLeft(pinned2).dy, closeTo(viewportTop, 0.01));
        }
      }
      final midPush2To3 =
          controller.offset +
          (tester.getTopLeft(header3).dy - viewportTop) -
          header2Height / 2;
      controller.jumpTo(midPush2To3);
      await tester.pump();
      expect(
        tester.getBottomLeft(pinned2).dy,
        closeTo(tester.getTopLeft(header3).dy, 0.5),
      );

      // Scroll back into floor #2 and verify mobile chrome hide keeps #2 pinned flush to top.
      controller.jumpTo(handoffScroll + 160);
      await tester.pump();
      expect(tester.getTopLeft(pinned2).dy, closeTo(viewportTop, 0.01));

      // On compact mobile, hiding the top bar via manual scroll keeps the active
      // floor header pinned flush to the top of the reading canvas.
      await tester.binding.setSurfaceSize(const Size(412, 840));
      await tester.pumpAndSettle();
      await tester.drag(canvasFinder, const Offset(0, -240));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('reader_typography_button')), findsNothing);
      final mobileViewportTop = tester.getTopLeft(canvasFinder).dy;
      expect(tester.getTopLeft(pinned2).dy, closeTo(mobileViewportTop, 0.01));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => db.close());
      await tester.binding.setSurfaceSize(null);
    },
  );

  testWidgets(
    'Multi-image group decoded above viewport re-segments and preserves below-viewport scroll anchor',
    (tester) async {
      final fixture = (await tester.runAsync(ImageStoreFixture.create))!;
      addTearDown(fixture.close);
      final network = NetworkPolicyMonitor(changes: const Stream.empty());
      addTearDown(network.dispose);
      final ReaderImageEnvironment environment = (
        store: fixture.store,
        saver: ImageSaveService(fixture.store),
        network: network,
        mode: AutoFullImageMode.off,
        referer: null,
      );
      final controller = ScrollController();
      addTearDown(controller.dispose);

      const url1 = 'https://cdn.test/group_anchor_1.png';
      const url2 = 'https://cdn.test/group_anchor_2.png';
      const url3 = 'https://cdn.test/group_anchor_3.png';

      late ImageResponseFixture reply2;
      await tester.runAsync(() async {
        fixture.http.reply(url1, await photoBytes(400, 300));
        // Middle image decodes as ultra-tall (150x600, h/w = 4.0 > 2.1),
        // triggering re-segmentation from a 3-up plate into 3 standalone blocks.
        reply2 = fixture.http.reply(
          url2,
          await photoBytes(150, 600),
          pauseAfter: 30,
        );
        fixture.http.reply(url3, await photoBytes(400, 300));
        await fixture.store.ensureFullImage(const ForumImageSource(url1));
        await fixture.store.ensureFullImage(const ForumImageSource(url3));
      });

      await tester.runAsync(
        () => tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                controller: controller,
                child: Column(
                  children: [
                    const SizedBox(height: 160),
                    SizedBox(
                      width: 360,
                      child: PostContentView(
                        content: Content(const <Block>[
                          ImageBlock(url: url1),
                          ImageBlock(url: url2),
                          ImageBlock(url: url3),
                        ]),
                        postId: 'group_anchor',
                        imageEnvironment: environment,
                        onLocatePost: (_) {},
                        onOpenImage: (_, _) {},
                      ),
                    ),
                    const SizedBox(
                      key: Key('after_group_anchor'),
                      height: 1400,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Scroll down so the entire multi-image group sits above viewport top.
      controller.jumpTo(720);
      await tester.pump();
      final anchor = find.byKey(const Key('after_group_anchor'));
      final beforeDy = tester.getTopLeft(anchor).dy;

      // Finish downloading middle ultra-tall image while group is above viewport.
      await tester.runAsync(() async {
        reply2.release();
        await waitImageState(fixture.store, url2, (s) => s.image != null);
      });
      await settleImageFrames(tester);

      // The re-segmented run grew significantly taller, so scroll offset must
      // compensate and keep the below-viewport content pinned in place.
      expect(controller.offset, greaterThan(720));
      expect(tester.getTopLeft(anchor).dy, closeTo(beforeDy, 1.0));
    },
  );
}
