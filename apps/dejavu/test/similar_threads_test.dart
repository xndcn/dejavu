import 'dart:async';

import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/semantic/seed.dart';
import 'package:dejavu/core/semantic_service.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/feed/feed_row.dart';
import 'package:dejavu/features/reader/similar_threads_footer.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kSecondaryMouseButton;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_semantic_engine.dart';

const _threads = {
  'a': ('夏天晚上总是睡不着', ['凌晨两三点还瞪着天花板，有什么办法', '同意', '显示器支架夹不住桌子怎么办']),
  'b': ('换季晚上失眠', ['晚上总是醒着，后来停了咖啡，也不再午睡，最近好多了。', '睡前泡脚有用']),
  'c': ('显示器支架怎么挑选', ['桌子太薄夹不住，有推荐的吗']),
  'd': ('晚上睡不着就看书', ['短篇集最合适，看完一篇就能关灯']),
  'e': ('阳台种的番茄红了', ['今天摘了第一颗，酸得很']),
  'g': ('晚上总是睡不着，试试听雨声', ['雨声放一整夜，凌晨两三点不再醒']),
  'f': ('暂出', ['有变动再更新']),
};

class _Adapter implements ForumAdapter {
  final requested = <String>[];
  @override
  String get siteId => '4d4y';
  @override
  Set<ForumCapability> get capabilities => const {};
  @override
  Stream<SessionState> get sessionChanges => const Stream.empty();
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://example.invalid/$threadId/$postId');
  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    requested.add(threadId);
    return page(threadId);
  }

  static ThreadPage page(String id) {
    final (title, posts) = _threads[id]!;
    return ThreadPage(
      threadId: id,
      title: title,
      boardId: id == 'c' ? '6' : '2',
      page: 1,
      totalPages: 1,
      posts: [
        for (final (i, text) in posts.indexed)
          Post(
            id: '$id${i + 1}',
            sortKey: i + 1,
            floor: i + 1,
            authorName: '坛友',
            authorId: '${i + 1}',
            postedAt: DateTime.utc(2026, 12, 20, 10, i),
            rawHtml: '',
            contentHash: '$id$i',
            content: Content([
              TextBlock([TextRun(text)]),
            ]),
          ),
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

typedef _Harness = ({
  ProviderContainer container,
  FakeSemanticEngine engine,
  SemanticService service,
  _Adapter adapter,
  List<ThreadSelection> opened,
  List<(SemanticSeed, ReaderHistoryEntry?)> seeds,
  Future<void> Function(String threadId) open,
});

void main() {
  // The bundled fonts: their metrics decide where words sit in their boxes.
  setUpAll(() async {
    for (final (family, files) in [
      (DejavuFonts.sans, ['Inter-Regular.otf', 'Inter-SemiBold.otf']),
      (DejavuFonts.mono, ['JetBrainsMono-Regular.ttf']),
    ]) {
      final loader = FontLoader(family);
      for (final file in files) {
        loader.addFont(rootBundle.load('assets/fonts/$file'));
      }
      await loader.load();
    }
  });

  Future<_Harness> harness(
    WidgetTester tester, {
    bool enabled = true,
    bool wide = false,
    Size size = const Size(390, 800),
    double textScale = 1,
    DejavuThemeTokens tokens = DejavuThemeTokens.xuanPaper,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final adapter = _Adapter();
    final engine = FakeSemanticEngine();
    late final AppDependencies deps;
    late final SemanticService service;
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({
        if (enabled) 'semantic.enabled': true,
        'enabledRootBoardsBySite': '{"4d4y":["2","6"]}',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      final repository = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
      );
      for (final id in _threads.keys.where((id) => id != 'g')) {
        await repository.refreshThreadPage(id, const PageNumber(1));
      }
      adapter.requested.clear();
      deps = AppDependencies(
        adapter: adapter,
        database: db,
        scheduler: scheduler,
        repository: repository,
        prefetcher: Prefetcher(repository),
        summaryStore: DriftSummaryStore(db),
        hotRadarStore: DriftHotRadarStore(db),
        dailyDigestStore: DriftDailyDigestStore(db),
        usageLedger: DriftUsageLedger(db),
        cacheEvictor: CacheEvictor(db),
        historyPruner: HistoryPruner(db),
        avatarCache: AvatarDiskCache(null),
        prefs: prefs,
        secretStore: MemorySecretStore(),
      );
      service = SemanticService(
        prefs,
        corpus: SemanticCorpus(db, '4d4y'),
        engine: engine,
        models: FakeModelStore(installed: enabled),
        charging: () async => true,
        startDelay: Duration.zero,
        passInterval: const Duration(hours: 1),
      );
      await service.initialized;
      while (enabled &&
          (service.total == 0 || service.phase != SemanticPhase.ready)) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    final container = ProviderContainer(
      overrides: [
        appDependenciesProvider.overrideWithValue(deps),
        semanticServiceProvider.overrideWithValue(service),
        appSettingsProvider.overrideWith(
          () => AppSettingsController(
            prefs: deps.prefs,
            initialSecretStore: deps.secretStore,
          ),
        ),
      ],
    );
    final seeds = <(SemanticSeed, ReaderHistoryEntry?)>[];
    container.read(globalSearchLauncherProvider).openSimilar = (seed, {from}) =>
        seeds.add((seed, from));
    addTearDown(deps.database.close);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      container.dispose();
      service.dispose();
      deps.scheduler.close();
      await tester.pump(const Duration(milliseconds: 50));
    });
    final opened = <ThreadSelection>[];
    return (
      container: container,
      engine: engine,
      service: service,
      adapter: adapter,
      opened: opened,
      seeds: seeds,
      open: (String threadId) async {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: DejavuThemeFactory.materialTheme(tokens),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(textScale)),
                child: child!,
              ),
              home: Scaffold(
                body: ThreadReaderPane(
                  selection: ThreadSelection(
                    threadId: threadId,
                    locator: const PageNumber(1),
                    initialTitle: _threads[threadId]!.$1,
                    boardId: '2',
                  ),
                  isWide: wide,
                  onOpenThread: opened.add,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> settle(WidgetTester tester, [int rounds = 6]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 120));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
    }
    await tester.pump(const Duration(milliseconds: 300));
  }

  final toggle = find.byKey(const Key('similar_threads_toggle'));
  Finder row(String id) => find.byKey(Key('similar_thread_$id'));
  final rows = find.byWidgetPredicate(
    (w) =>
        w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith('similar_thread_'),
  );
  Future<void> tapToggle(WidgetTester tester) async {
    if (toggle.evaluate().isEmpty) {
      await tester.drag(
        find.byType(Scrollable).hitTestable().first,
        const Offset(0, -2000),
      );
      await tester.pump();
    }
    await tester.ensureVisible(toggle);
    await tester.pump();
    await tester.tap(toggle);
    await settle(tester);
  }

  testWidgets('three threads open below the last line on request', (
    tester,
  ) async {
    final h = await harness(tester);
    await h.open('a');
    await settle(tester);
    expect(find.text('全帖完\u00A0· 共\u00A01\u00A0页'), findsOneWidget);
    expect(toggle, findsOneWidget);
    expect(rows, findsNothing);
    expect(h.engine.seeds, isEmpty, reason: '读者没有点开就不计算');

    await tapToggle(tester);
    expect(rows, findsNWidgets(3));
    expect(row('a'), findsNothing, reason: '不列出正在读的主题');
    expect(find.text('按意思接近排列，未必都相关'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);
    expect(h.engine.seeds, hasLength(1));
    expect(h.engine.searches, isEmpty);
    expect(h.adapter.requested, isEmpty, reason: '不为相似主题请求论坛');

    await tapToggle(tester);
    expect(rows, findsNothing);
    await tapToggle(tester);
    expect(rows, findsNWidgets(3));
    expect(h.engine.seeds, hasLength(1), reason: '再次展开沿用结果');
    expect(tester.takeException(), isNull);
  });

  final pages = find.text('全帖完\u00A0· 共\u00A01\u00A0页');
  final all = find.byKey(const Key('similar_threads_all'));
  const note = '按意思接近排列，未必都相关';

  double baseline(WidgetTester tester, Finder text) {
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: text, matching: find.byType(RichText)),
    );
    return paragraph.localToGlobal(Offset.zero).dy +
        paragraph.getDryBaseline(
          paragraph.constraints,
          TextBaseline.alphabetic,
        )!;
  }

  for (final (name, size, wide) in [
    ('phone', const Size(390, 800), false),
    ('small phone', const Size(360, 640), false),
    ('desktop', const Size(1000, 800), true),
  ]) {
    testWidgets('the last line stays together in the middle on a $name', (
      tester,
    ) async {
      final h = await harness(tester, size: size, wide: wide);
      await h.open('a');
      await settle(tester);
      await tester.ensureVisible(toggle);
      await tester.pump();
      void centred(Finder first, Finder button) {
        final footer = tester.getRect(find.byType(SimilarThreadsFooter));
        final left = tester.getRect(first);
        // The button's own padding is not part of what is seen.
        final right = tester.getRect(button).right - 8;
        // The two styles differ in font and size, so boxes in line would
        // leave the words themselves uneven.
        final base = baseline(tester, first);
        final words = find.descendant(of: button, matching: find.byType(Text));
        expect(baseline(tester, words), closeTo(base, .1), reason: '两段字底边齐平');
        expect(
          tester.getRect(words).top,
          closeTo(tester.getRect(first).top, .01),
          reason: '行框相同，取整到像素后仍然齐平',
        );
        final icon = find.descendant(of: button, matching: find.byType(Icon));
        expect(
          base - tester.getCenter(icon).dy,
          closeTo(12.5 * .38, .1),
          reason: '箭头对准汉字中线',
        );
        expect(
          left.left - footer.left,
          closeTo(footer.right - right, 1),
          reason: '两侧留白相等',
        );
        expect(tester.getRect(button).left - left.right, lessThan(24));
      }

      centred(pages, toggle);
      await tapToggle(tester);
      expect(rows, findsNWidgets(3));
      centred(pages, toggle);
      centred(find.text(note), all);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('both buttons are clear of the minimap handle', (tester) async {
    final h = await harness(tester);
    await h.open('a');
    await settle(tester);
    final handle = find.byKey(const Key('reader_minimap_mobile_handle'));
    await tester.ensureVisible(toggle);
    await tester.pump();
    expect(handle, findsOneWidget);
    expect(
      tester.getRect(toggle).right,
      lessThanOrEqualTo(tester.getRect(handle).left),
    );
    await tester.tapAt(tester.getRect(toggle).centerRight - const Offset(2, 0));
    await settle(tester);
    expect(rows, findsNWidgets(3), reason: '点箭头也能展开');
    expect(
      tester.getRect(all).right,
      lessThanOrEqualTo(tester.getRect(handle).left),
    );
  });

  testWidgets('the whole list comes into view above the thumb dock', (
    tester,
  ) async {
    final h = await harness(tester, size: const Size(390, 700));
    await h.open('a');
    await settle(tester);
    final before = tester.getTopLeft(toggle).dy;
    await tapToggle(tester);
    final header = tester.getRect(toggle);
    final last = tester.getRect(rows.last);
    expect(header.top, greaterThanOrEqualTo(0));
    expect(last.bottom, lessThanOrEqualTo(700 - 68));
    expect(header.top, lessThanOrEqualTo(before));
    await tapToggle(tester);
    expect(tester.getTopLeft(toggle).dy, closeTo(before, 1));
  });

  testWidgets('no entry while the feature is off or a thread says nothing', (
    tester,
  ) async {
    final off = await harness(tester, enabled: false);
    await off.open('a');
    await settle(tester);
    expect(find.text('— 全帖完 · 共 1 页 —'), findsOneWidget);
    expect(toggle, findsNothing);
  });

  testWidgets('a thread without content has no entry', (tester) async {
    final h = await harness(tester);
    await h.open('f');
    await settle(tester);
    expect(find.text('— 全帖完 · 共 1 页 —'), findsOneWidget);
    expect(toggle, findsNothing);
    expect(find.byType(SimilarThreadsFooter), findsNothing);
  });

  testWidgets('a result opens as a peek at its floor', (tester) async {
    final h = await harness(tester);
    await h.open('a');
    await settle(tester);
    await tapToggle(tester);
    await tester.tap(row('b'));
    await settle(tester);
    expect(find.text('相似主题'), findsWidgets);
    final enter = find.byKey(const Key('thread_peek_enter_full_btn'));
    expect(enter, findsOneWidget);
    expect(h.opened, isEmpty);
    await tester.tap(enter);
    await settle(tester);
    expect(h.opened.single.threadId, 'b');
    expect(row('b'), findsOneWidget, reason: '返回时仍展开');
    expect(tester.takeException(), isNull);
  });

  testWidgets('results are not part of the words to select', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final h = await harness(tester, wide: true, size: const Size(900, 800));
    await h.open('a');
    await settle(tester);
    await tapToggle(tester);
    final row = tester.getRect(find.text('换季晚上失眠'));
    final drag = await tester.startGesture(
      row.centerLeft + const Offset(1, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await drag.moveTo(row.centerRight);
    await tester.pump();
    await drag.up();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tapAt(
      row.center,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await settle(tester, 2);
    expect(find.text('Copy'), findsNothing);
    expect(
      SelectionContainer.maybeOf(tester.element(find.text('换季晚上失眠'))),
      isNull,
    );
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('another thread starts closed, coming back stays open', (
    tester,
  ) async {
    final h = await harness(tester, wide: true, size: const Size(900, 800));
    await h.open('a');
    await settle(tester);
    await tapToggle(tester);
    await h.open('b');
    await settle(tester);
    expect(toggle, findsOneWidget);
    expect(rows, findsNothing);
    await h.open('a');
    await settle(tester);
    expect(rows, findsNWidgets(3));
    expect(h.engine.seeds, hasLength(1));
  });

  testWidgets('all similar and the floor menu open the search page', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final h = await harness(tester, wide: true, size: const Size(900, 900));
    await h.open('a');
    await settle(tester);
    await tapToggle(tester);
    await tester.tap(find.byKey(const Key('similar_threads_all')));
    final (seed, from) = h.seeds.single;
    expect(seed, isA<ThreadSeed>().having((s) => s.threadId, 'thread', 'a'));
    expect(from?.selection.threadId, 'a', reason: '桌面从结果能退回原帖');

    Future<void> menu(String post, String label) async {
      await tester.tap(
        find.byKey(ValueKey('floor_header_$post')),
        buttons: kSecondaryMouseButton,
      );
      await settle(tester, 2);
      await tester.tap(find.text(label));
      await settle(tester, 2);
    }

    await menu('a3', '找与本楼相似的帖子');
    expect(
      h.seeds.last.$1,
      isA<FloorSeed>()
          .having((s) => s.postId, 'post', 'a3')
          .having((s) => s.floor, 'floor', 3),
    );
    await menu('a1', '找相似的主题');
    expect(h.seeds.last.$1, isA<ThreadSeed>());
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets(
    'a feed row offers the search in its menu',
    (tester) async {
      var asked = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: Scaffold(
            body: EditorialFeedRow(
              thread: ThreadSummary(
                id: 'a',
                boardId: '2',
                title: '夏天晚上总是睡不着',
                authorName: '坛友',
                authorId: '1',
                createdDate: DateTime.utc(2026, 12, 20),
                lastPostAt: DateTime.utc(2026, 12, 20),
                lastPosterName: '坛友',
                replyCount: 3,
                viewCount: 9,
              ),
              readState: ThreadReadVisualState.neverRead,
              selected: false,
              hasAiSummary: false,
              avatarUri: null,
              avatarCache: AvatarDiskCache(null),
              onOpenThread: () {},
              onOpenReplies: () {},
              onPrefetchIntent: () {},
              onFindSimilar: () => asked++,
            ),
          ),
        ),
      );
      final row = find.byType(EditorialFeedRow);
      DejavuMotion.isDesktopPlatform()
          ? await tester.tap(row, buttons: kSecondaryMouseButton)
          : await tester.longPress(row);
      await tester.pumpAndSettle();
      final action = find.text('找相似的主题');
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(asked, 1);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.linux,
    }),
  );

  /// Holds a pass over a newly cached thread until the returned call.
  Future<Future<void> Function()> indexing(
    WidgetTester tester,
    _Harness h,
  ) async {
    final gate = Completer<void>();
    h.engine.beforeAdd = () => gate.future;
    await tester.runAsync(() async {
      final repository = h.container.read(forumRepositoryProvider);
      await repository.refreshThreadPage('g', const PageNumber(1));
      h.service.reconcileNow();
      while (h.service.phase != SemanticPhase.indexing) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    return () async {
      h.engine.beforeAdd = null;
      gate.complete();
      await tester.runAsync(() async {
        while (h.service.phase != SemanticPhase.ready) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      });
      await settle(tester);
    };
  }

  testWidgets('a list made too early is completed after the pass', (
    tester,
  ) async {
    final h = await harness(tester, wide: true, size: const Size(900, 900));
    await h.open('a');
    await settle(tester);
    final finish = await indexing(tester, h);
    await tapToggle(tester);
    expect(rows, findsNWidgets(3));
    expect(row('g'), findsNothing);
    // The pass ends while another thread is on screen.
    await h.open('b');
    await settle(tester);
    await finish();
    await h.open('a');
    await settle(tester);
    expect(row('g'), findsOneWidget);
    expect(h.engine.seeds, hasLength(2));
  });

  testWidgets('a pass that ends during the comparison is not missed', (
    tester,
  ) async {
    final h = await harness(tester, wide: true, size: const Size(900, 900));
    await h.open('a');
    await settle(tester);
    final finish = await indexing(tester, h);
    h.engine.hold = Completer();
    await tapToggle(tester);
    await finish();
    h.engine.hold!.complete();
    await settle(tester);
    expect(h.engine.seeds, hasLength(2));
    expect(row('g'), findsOneWidget);
  });

  testWidgets('late results leave a reader who went elsewhere alone', (
    tester,
  ) async {
    final h = await harness(tester, size: const Size(390, 420));
    await h.open('a');
    await settle(tester);
    h.engine.hold = Completer();
    await tapToggle(tester);
    await h.open('b');
    await settle(tester);
    await h.open('a');
    await settle(tester);
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).hitTestable().first)
        .position;
    position.jumpTo(0);
    await settle(tester, 2);
    h.engine.hold!.complete();
    await settle(tester);
    expect(position.pixels, 0);
  });

  testWidgets('two readers of one thread agree on what is open', (
    tester,
  ) async {
    final h = await harness(tester);
    await h.open('a');
    await settle(tester);
    final lower = tester.element(find.byType(ThreadReaderPane));
    unawaited(
      Navigator.of(lower).push<void>(
        MaterialPageRoute(
          builder: (_) => const Scaffold(
            body: ThreadReaderPane(
              selection: ThreadSelection(
                threadId: 'a',
                locator: PageNumber(1),
                boardId: '2',
              ),
              isWide: false,
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    await tapToggle(tester);
    Navigator.of(lower).pop();
    await settle(tester);
    expect(rows, findsNWidgets(3));
    expect(
      tester
          .widget<Opacity>(
            find.ancestor(of: rows.first, matching: find.byType(Opacity)).first,
          )
          .opacity,
      1,
    );
  });

  testWidgets('a board hidden meanwhile leaves the open list', (tester) async {
    final h = await harness(tester);
    await h.open('a');
    await settle(tester);
    await tapToggle(tester);
    expect(row('c'), findsOneWidget);
    await tester.runAsync(
      () => h.container
          .read(appSettingsProvider.notifier)
          .setBoardEnabled(
            '4d4y',
            '6',
            false,
            h.container.read(boardCatalogProvider),
          ),
    );
    await settle(tester);
    expect(row('c'), findsNothing);
    expect(rows, findsNWidgets(3));
  });

  testWidgets('a failure offers a retry', (tester) async {
    final h = await harness(tester);
    await h.open('a');
    await settle(tester);
    h.engine.failure = StateError('disk');
    await tapToggle(tester);
    expect(find.text('相似主题没有找完'), findsOneWidget);
    h.engine.failure = null;
    await tester.tap(find.byKey(const Key('similar_threads_retry')));
    await settle(tester);
    expect(rows, findsNWidgets(3));
  });

  testWidgets('placeholders hold the place while results are worked out', (
    tester,
  ) async {
    final h = await harness(tester);
    await h.open('a');
    await settle(tester);
    h.engine.hold = Completer();
    await tapToggle(tester);
    expect(find.text('正在比较本机缓存的主题…'), findsOneWidget);
    final height = tester.getSize(find.byType(SimilarThreadsFooter)).height;
    h.engine.hold!.complete();
    await settle(tester);
    expect(rows, findsNWidgets(3));
    final settled = tester.getSize(find.byType(SimilarThreadsFooter)).height;
    expect(settled, lessThanOrEqualTo(height), reason: '结果不会把页面撑长');
    expect(settled, greaterThan(height - 70), reason: '最多每行少一行摘要');
  });

  for (final tokens in [
    DejavuThemeTokens.xuanPaper,
    DejavuThemeTokens.songYan,
    DejavuThemeTokens.xuanQi,
  ]) {
    testWidgets('fits 320 px with large text on ${tokens.bgCanvas}', (
      tester,
    ) async {
      final h = await harness(
        tester,
        size: const Size(320, 640),
        textScale: 1.5,
        tokens: tokens,
      );
      await h.open('a');
      await settle(tester);
      await tapToggle(tester);
      expect(rows, findsNWidgets(3));
      // Too wide for one line: two, each in the middle.
      for (final (above, below) in [(pages, toggle), (find.text(note), all)]) {
        expect(
          tester.getRect(above).bottom,
          lessThanOrEqualTo(tester.getRect(below).top + 1),
        );
        expect(tester.getCenter(above).dx, closeTo(160, 1));
        expect(tester.getCenter(below).dx, closeTo(160, 1));
      }
      expect(tester.getSize(toggle).height, greaterThanOrEqualTo(44));
      final view = tester.getRect(find.byType(CustomScrollView));
      final footer = tester.getRect(find.byType(SimilarThreadsFooter));
      final header = footer.top - view.top;
      final end = tester.getRect(find.byKey(const Key('similar_threads_all')));
      expect(header, greaterThanOrEqualTo(-1));
      expect(
        header < 12 || end.bottom <= view.bottom - 60,
        isTrue,
        reason: '放不下时标题行到顶，不白白少滚：$header, $end in $view',
      );
      final facts = find.descendant(
        of: find.byType(SimilarThreadsFooter),
        matching: find.textContaining('· '),
      );
      expect(facts, findsNWidgets(4), reason: '页数一行，每条结果一行');
      for (final fact in facts.evaluate()) {
        final text = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.byWidget(fact.widget),
            matching: find.byType(RichText),
          ),
        );
        expect(text.didExceedMaxLines, isFalse, reason: '页数和楼层号要看得全');
      }
      expect(tester.takeException(), isNull);
    });
  }
}
