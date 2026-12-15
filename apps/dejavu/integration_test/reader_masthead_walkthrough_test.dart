import 'dart:io';
import 'dart:ui' as ui;

import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/reader/thread_minimap_scrubber.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

const _title = '沿着河堤去看旧书店，聊聊这座城里值得慢慢走的街道';
const _perPage = 12;

class _WalkthroughForum implements FavoriteForumAdapter {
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
    username: '读者',
    restoredAt: DateTime.utc(2026, 11, 27),
  );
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
  }) async => ThreadListPage(
    boardId: boardId,
    page: page,
    totalPages: 1,
    threads: <ThreadSummary>[
      ThreadSummary(
        id: '101',
        boardId: boardId,
        title: _title,
        authorName: '林间',
        authorId: '1',
        createdDate: DateTime.utc(2026, 11, 27),
        replyCount: _perPage * 4 - 1,
        viewCount: 100,
        lastPostAt: DateTime.utc(2026, 11, 27, 9, 0),
        lastPosterName: '知秋',
      ),
    ],
  );
  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    const authors = ['林间', '清茶与书', '散步时喜欢看老房子的读者', '知秋'];
    const replies = [
      '出发前没特意查地图，顺着有树荫的那一侧慢慢走。过了第二座桥，远远就能看见书店的蓝色门头。',
      '我也喜欢这段路。小巷里还有家修表铺，柜台上摆着十几只钟，每到整点就一起响。',
      '上次去的时候在窗边坐了一下午，翻到一本旧地图册。河边那排梧桐树，四十年前照片里就已经很高了。',
      '从书店出来往北拐，能看到老邮局的钟楼。傍晚逆光的时候，这个角度很漂亮。',
    ];
    final page = switch (at) {
      PageNumber(:final page) => page,
      LastPage() => 4,
      ContainingPost(:final postId) => (int.parse(postId) - 1) ~/ _perPage + 1,
    };
    return ThreadPage(
      threadId: threadId,
      boardId: '2',
      title: _title,
      page: page,
      totalPages: 4,
      posts: <Post>[
        for (
          var floor = (page - 1) * _perPage + 1;
          floor <= page * _perPage;
          floor++
        )
          Post(
            id: '$floor',
            sortKey: floor,
            floor: floor,
            authorName: authors[(floor - 1) % authors.length],
            authorId: '${(floor - 1) % authors.length + 1}',
            postedAt: DateTime.utc(2026, 11, 27, 8, floor),
            rawHtml: '<p>${replies[(floor - 1) % replies.length]}</p>',
            contentHash: 'h$floor',
            content: Content([
              TextBlock([TextRun(replies[(floor - 1) % replies.length])]),
              if (floor % 3 == 1)
                TextBlock(const [TextRun('一路上没有赶时间，回过神来，天已经快黑了。')]),
            ]),
          ),
      ],
    );
  }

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

  testWidgets('Reader masthead follows a four-page thread across native layouts', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'themePreference': 'xuanPaper'});
    final prefs = await SharedPreferences.getInstance();
    final db = DejavuDatabase(NativeDatabase.memory());
    final tmp = Directory.systemTemp.createTempSync('dejavu_e2e_');
    final adapter = _WalkthroughForum();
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
      supportDirPath: tmp.path,
    );
    final capture = GlobalKey();
    final android = Platform.isAndroid;
    final out = Directory(
      android
          ? '/sdcard/Download/dejavu_masthead_${DateTime.now().microsecondsSinceEpoch}'
          : const String.fromEnvironment(
              'MASTHEAD_OUT',
              defaultValue: '/tmp/dejavu_masthead',
            ),
    );
    addTearDown(() async {
      if (android) await SystemChrome.setPreferredOrientations([]);
      scheduler.close();
      deps.disposeImages();
      await db.close();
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
        child: RepaintBoundary(
          key: capture,
          child: const DejavuApp(enableWindowControls: false),
        ),
      ),
    );

    Future<void> settle() async {
      await tester.pump();
      await tester.pumpAndSettle(const Duration(milliseconds: 60));
    }

    Finder key(String name) => find.byKey(Key(name));
    Future<void> tap(String name) async {
      await tester.tap(key(name));
      await settle();
    }

    final reader = find.byType(ThreadReaderPane);
    Finder inside(Type type) =>
        find.descendant(of: reader, matching: find.byType(type));
    final canvas = inside(CustomScrollView);
    ScrollController scroll() =>
        tester.widget<CustomScrollView>(canvas).controller!;
    final toolbar = key('reader_header_toolbar');
    final ribbon = key('reader_header_title_ribbon');
    final progress = inside(ReadingProgressHairline);
    final page = key('reader_page_scrubber_trigger');
    ThreadMinimapOverlay minimap() =>
        tester.widget(inside(ThreadMinimapOverlay));
    Future<void> snap(String name) async {
      await settle();
      final size = tester.getSize(reader);
      final ratio =
          MediaQuery.textScalerOf(tester.element(reader)).scale(14) / 14;
      final height =
          tester.getTopLeft(canvas).dy - tester.getTopLeft(reader).dy;
      debugPrint(
        'READER $name size=$size font=$ratio top=$height page=${minimap().currentPage} inset=${minimap().mobileTopInset} scroll=${scroll().offset}',
      );
      if (!const bool.fromEnvironment('MASTHEAD_CAPTURE')) return;
      await out.create(recursive: true);
      debugPrint('MASTHEAD_CAPTURE_DIR=${out.path}');
      final boundary =
          capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final shot = await boundary.toImage(pixelRatio: android ? 2 : 1);
      final data = await shot.toByteData(format: ui.ImageByteFormat.png);
      shot.dispose();
      await File(
        '${out.path}/$name.png',
      ).writeAsBytes(data!.buffer.asUint8List());
    }

    void check(int current, {bool title = true, bool landscape = false}) {
      expect(
        find.descendant(of: page, matching: find.text('第 $current / 4 页')),
        findsOneWidget,
      );
      expect(minimap().currentPage, current);
      expect(tester.getSize(toolbar).height, landscape ? 42 : 44);
      expect(ribbon, title ? findsOneWidget : findsNothing);
      if (title) {
        expect(
          find.descendant(of: ribbon, matching: find.text(_title)),
          findsOneWidget,
        );
        expect(tester.getSize(ribbon).width, tester.getSize(toolbar).width);
        expect(tester.getBottomLeft(toolbar).dy, tester.getTopLeft(ribbon).dy);
      }
      expect(
        tester.getBottomLeft(title ? ribbon : toolbar).dy,
        closeTo(tester.getTopLeft(progress).dy, .01),
      );
      expect(
        tester.getBottomLeft(progress).dy,
        closeTo(tester.getTopLeft(canvas).dy, .01),
      );
      if (android) {
        expect(
          minimap().mobileTopInset,
          closeTo(
            tester.getBottomLeft(progress).dy - tester.getTopLeft(reader).dy,
            .5,
          ),
        );
      }
      expect(tester.takeException(), isNull);
    }

    await settle();
    await tap('feed_101');
    await snap('01-open');
    check(1, title: false);
    final scope = ProviderScope.containerOf(
      tester.element(reader),
      listen: false,
    );
    final list = tester
        .widget<SuperSliverList>(inside(SuperSliverList))
        .listController!;
    // Allow sliver estimates to settle before crossing the loading threshold.
    for (var i = 0; i < 5 && list.numberOfItems == _perPage; i++) {
      scroll().jumpTo(scroll().position.maxScrollExtent - 60);
      await settle();
    }
    expect(list.numberOfItems, _perPage * 2);
    final original = tester.widget<CustomScrollView>(canvas);
    Future<void> position(int index) async {
      list.jumpToItem(index: index, scrollController: scroll(), alignment: 0);
      await settle();
      scroll().jumpTo(scroll().offset + 24);
      await settle();
    }

    await position(_perPage + 1);
    await snap('02-page-two');
    check(2);
    expect(key('pinned_floor_header_14'), findsOneWidget);
    expect(tester.widget<CustomScrollView>(canvas), same(original));
    await tester.drag(canvas, const Offset(0, -155));
    await snap('03-reading');
    if (android) {
      expect(toolbar, findsNothing);
      expect(
        tester.getBottomLeft(progress).dy - tester.getTopLeft(progress).dy,
        2,
      );
    }
    for (var i = 0; i < 10 && minimap().currentPage != 1; i++) {
      await tester.drag(canvas, const Offset(0, 240));
      await settle();
    }
    await snap('04-back-to-one');
    expect(scroll().offset, greaterThan(130));
    check(1);
    expect(tester.widget<CustomScrollView>(canvas), same(original));
    final top = scroll().offset;
    await tap('reader_header_title_ribbon');
    expect(scroll().offset, top);
    await tap('reader_page_scrubber_trigger');
    expect(find.text('已加载第 1–2 页'), findsOneWidget);
    expect(find.text('跳至第 1 页'), findsOneWidget);
    await snap('05-scrubber');
    await tester.tap(find.text('跳至第 1 页'));
    await settle();
    expect(scroll().offset, lessThan(130));
    check(1, title: false);
    await tap('reader_typography_button');
    expect(key('aa_drawer_tab_control'), findsOneWidget);
    await snap('06-typography');
    if (android) {
      await tester.binding.handlePopRoute();
    } else {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    }
    await settle();
    final pageLeft = tester.getTopLeft(page).dx;
    await tap('reader_view_filter_button');
    await tap('reader_view_filter_option_op');
    await snap('07-op');
    expect(tester.getTopLeft(page).dx, pageLeft);
    expect(key('reader_view_filter_clear_btn'), findsOneWidget);
    await tap('reader_view_filter_clear_btn');
    await position(2);
    await tester.tap(key('floor_avatar_3').hitTestable().first);
    await settle();
    await tap('member_dossier_only_author');
    await snap('08-author');
    check(1, title: scroll().offset > 130);
    if (android) {
      final next = find.text('加载下一页（第 2 页）');
      expect(next.hitTestable(), findsOneWidget);
      expect(
        tester.getBottomLeft(next).dy,
        lessThan(tester.getTopLeft(key('mobile_floor_stepper')).dy),
      );
    }
    await tap('reader_view_filter_clear_btn');
    check(1);
    await tap('reader_find_toggle_btn');
    expect(key('reader_find_input'), findsOneWidget);
    await snap('09-find');
    if (android) {
      final bodyTop = tester.getTopLeft(canvas).dy;
      expect(
        minimap().mobileTopInset,
        closeTo(bodyTop - tester.getTopLeft(reader).dy, .5),
      );
      // Pin the actual minimap while the close button is at its right edge.
      await tester.drag(canvas, const Offset(0, 64));
      await tester.pump(const Duration(milliseconds: 100));
      await tap('reader_minimap_mobile_handle');
      await snap('09-minimap');
      expect(
        tester.getTopLeft(key('reader_minimap_track')).dy,
        greaterThanOrEqualTo(bodyTop),
      );
      await tester.tapAt(tester.getCenter(canvas));
      await settle();
    }
    await tap('reader_find_close_btn');
    check(1);

    for (final theme in [
      DejavuThemePreference.songYan,
      DejavuThemePreference.xuanQi,
    ]) {
      await scope
          .read(appSettingsProvider.notifier)
          .updateAppearance(themePreference: theme);
      await settle();
      await position(4);
      await snap('10-${theme.name}');
      check(1);
    }
    if (android) {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      await settle();
      expect(
        DejavuLayoutProfile.of(tester.element(reader)).isPhoneLandscape,
        isTrue,
      );
      scroll().jumpTo(280);
      await snap('11-landscape');
      check(1, title: false, landscape: true);
      await tap('reader_focus_expand_btn');
      await snap('12-focus');
      check(1, title: false, landscape: true);
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 1000));
      await snap('13-portrait');
      expect(
        DejavuLayoutProfile.of(tester.element(reader)).isPhoneLandscape,
        isFalse,
      );
    } else {
      await tap('reader_ai_button');
      await snap('11-desktop-studio');
      check(1);
      expect(key('reader_find_toggle_btn').hitTestable(), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await settle();
  });
}
