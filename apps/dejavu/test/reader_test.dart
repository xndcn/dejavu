import 'dart:async';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/gallery/image_gallery_page.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:dejavu/features/reader/reader_sheets.dart';
import 'package:dejavu/features/reader/content_view.dart';
import 'package:extended_image/extended_image.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ReaderStubAdapter implements ForumAdapter {
  _ReaderStubAdapter(this.pages);

  final Map<int, ThreadPage> pages;
  final List<PageLocator> requestedLocators = <PageLocator>[];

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
    ThreadListTimeQuery? timeQuery,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) async => ThreadListPage(
    boardId: boardId,
    page: page,
    totalPages: 1,
    threads: const <ThreadSummary>[],
  );

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    requestedLocators.add(at);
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
  Uri threadWebUri(String threadId, {String? postId}) => Uri.parse(
    postId == null
        ? 'https://www.4d4y.com/forum/viewthread.php?tid=$threadId'
        : 'https://www.4d4y.com/forum/redirect.php?goto=findpost&ptid=$threadId&pid=$postId',
  );

  @override
  Uri? avatarUri(String userId) => null;

  @override
  Future<void> close() async {}
}

void main() {
  testWidgets('page scrubber actions fit at 320dp with large text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 720);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    int? selected;
    await tester.pumpWidget(
      MaterialApp(
        theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.obsidian),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showHapticPageScrubberSheet(
                context,
                currentPage: 2,
                totalPages: 2,
                floorRange: (_) => '#21 – #40 楼',
                onJumpToPage: (page) => selected = page,
                onJumpToLastPage: () => selected = 2,
              ),
              child: const Text('页码'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('页码'));
    await tester.pumpAndSettle();
    for (final label in ['首楼 1#', '末页', '跳至第 2 页']) {
      final button = find.widgetWithText(EditorialButton, label);
      expect(button.hitTestable(), findsOneWidget);
      expect(tester.getRect(button).right, lessThanOrEqualTo(320));
    }
    await tester.tap(find.text('跳至第 2 页'));
    await tester.pumpAndSettle();
    expect(selected, 2);
  });

  testWidgets(
    'Loaded gallery images keep horizontal paging and vertical dismissal',
    (tester) async {
      const photos = [
        GalleryImageItem(url: 'https://example.invalid/one', heroTag: 'one'),
        GalleryImageItem(url: 'https://example.invalid/two', heroTag: 'two'),
      ];
      for (final item in photos) {
        final bitmap = await tester.runAsync(
          () => createTestImage(width: 600, height: 400),
        );
        final provider = ExtendedImage.network(item.url, cache: true).image;
        final key = await provider.obtainKey(ImageConfiguration.empty);
        PaintingBinding.instance.imageCache.putIfAbsent(
          key,
          () => OneFrameImageStreamCompleter(
            Future.value(ImageInfo(image: bitmap!)),
          ),
        );
        addTearDown(() => PaintingBinding.instance.imageCache.evict(key));
      }
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => ImageGalleryPage.open(context, items: photos),
                child: Hero(
                  tag: photos.first.heroTag,
                  child: const Text('打开画廊'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开画廊'));
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate((w) => w is ExtendedImageGesture),
        findsWidgets,
      );
      final swipe = await tester.startGesture(
        const Offset(640, 300),
        kind: PointerDeviceKind.mouse,
      );
      for (var i = 1; i <= 20; i++) {
        await swipe.moveBy(
          const Offset(-28, 0),
          timeStamp: Duration(milliseconds: 30 * i),
        );
        await tester.pump(const Duration(milliseconds: 30));
      }
      await swipe.up();
      await swipe.removePointer();
      await tester.pumpAndSettle();
      expect(find.text('图 2 / 2'), findsOneWidget);
      Future<void> doubleTapImage() async {
        await tester.tapAt(const Offset(400, 300));
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tapAt(const Offset(400, 300));
        await tester.pumpAndSettle();
      }

      double currentScale() => tester
          .state<ExtendedImageGestureState>(
            find
                .byWidgetPredicate((w) => w is ExtendedImageGesture)
                .hitTestable()
                .first,
          )
          .gestureDetails!
          .totalScale!;

      await doubleTapImage();
      expect(currentScale(), greaterThan(1));
      await tester.dragFrom(const Offset(400, 220), const Offset(0, 180));
      await tester.pumpAndSettle();
      expect(find.text('图 2 / 2'), findsOneWidget);
      await doubleTapImage();
      expect(currentScale(), closeTo(1, 0.01));
      final drag = await tester.startGesture(const Offset(400, 220));
      for (var i = 1; i <= 12; i++) {
        await drag.moveBy(
          const Offset(0, 18),
          timeStamp: Duration(milliseconds: i * 40),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      await drag.up();
      await tester.pumpAndSettle();
      expect(find.byType(ImageGalleryPage), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets('Aa controls scroll on a short 320dp screen at 1.5x', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 400);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: MemorySecretStore(),
            ),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showEditorialTypographySheet(context),
                child: const Text('Aa'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Aa'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('收紧'));
    for (final height in ['1.66×', '1.61×', '1.55×']) {
      await tester.tap(find.text('收紧'));
      await tester.pumpAndSettle();
      expect(find.text(height), findsOneWidget);
    }
    await tester.ensureVisible(find.text('现代无衬线'));
    expect(find.text('现代无衬线').hitTestable(), findsOneWidget);
    for (final label in ['衬线杂志体', '现代无衬线']) {
      final paragraph = tester.renderObject<RenderParagraph>(find.text(label));
      expect(paragraph.didExceedMaxLines, isFalse);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'only overflowing outer quote bodies fold at their scaled height',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 840);
      addTearDown(tester.view.reset);
      String? located, opened, copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final content = Content([
        QuoteBlock([
          TextBlock(const [TextRun('短引文')]),
        ]),
        QuoteBlock(
          [
            QuoteBlock([
              TextBlock([TextRun(List.filled(8, '一行').join('\n'))]),
            ]),
            TextBlock(const [
              TextRun('引用内链接', href: 'https://example.org/article'),
            ]),
            const ImageBlock(url: 'quote-photo', width: 200, height: 120),
          ],
          authorName: '作者',
          postId: 'original',
        ),
      ]);
      for (final scale in [1.0, 1.5]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.paper),
            home: MediaQuery(
              data: MediaQueryData(
                textScaler: TextScaler.linear(scale),
                disableAnimations: true,
              ),
              child: Scaffold(
                body: SingleChildScrollView(
                  child: SelectionArea(
                    child: PostContentView(
                      content: content,
                      postId: 'reply',
                      onLocatePost: (id) => located = id,
                      onOpenUrl: (url) => opened = url,
                      onOpenImage: (tag, _) => opened = tag,
                      imageWidgetBuilder: (_, _, _, _) => const ColoredBox(
                        key: Key('quote_photo'),
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final toggle = find.text('展开完整引用');
        expect(toggle, findsOneWidget);
        final header = find.text('定位原楼');
        final top = tester.getTopLeft(header).dy;
        await tester.tap(header);
        expect(located, 'original');
        final body = find
            .byWidgetPredicate((w) => w is PostContentView && w.isInsideQuote)
            .at(1);
        final toggleRow = find
            .ancestor(of: toggle, matching: find.byType(InkWell))
            .first;
        expect(
          tester.getTopLeft(toggleRow).dy - tester.getTopLeft(body).dy,
          closeTo(4.5 * 14 * 1.58 * scale, .1),
        );
        expect(
          find.byKey(const Key('quote_photo')).hitTestable(),
          findsNothing,
        );
        await tester.tap(toggle);
        await tester.pump();
        expect(find.text('收起引用'), findsOneWidget);
        expect(tester.getTopLeft(header).dy, top);
        final selection = tester.state<SelectableRegionState>(
          find.byType(SelectableRegion),
        );
        selection.selectAll(SelectionChangedCause.keyboard);
        selection.contextMenuButtonItems
            .firstWhere((item) => item.type == ContextMenuButtonType.copy)
            .onPressed!();
        await tester.pump();
        expect(copied, contains('引用内链接'));
        selection.clearSelection();
        final link = find.text('引用内链接', findRichText: true);
        await tester.tapAt(tester.getTopLeft(link).translate(10, 12));
        expect(opened, 'https://example.org/article');
        await tester.tap(find.byKey(const Key('quote_photo')));
        expect(opened, 'img_reply_0');
        await tester.ensureVisible(find.text('收起引用'));
        await tester.tap(find.text('收起引用'));
        await tester.pump();
        expect(toggle, findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'collapsing from the tail of a long quote keeps the action in view',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 440));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final content = Content([
        QuoteBlock([
          TextBlock([TextRun(List.filled(48, '引文').join('\n'))]),
        ], authorName: '原作者'),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  const SizedBox(height: 400),
                  PostContentView(
                    content: content,
                    postId: 'reply',
                    onLocatePost: (_) {},
                    onOpenImage: (_, _) {},
                  ),
                  const SizedBox(height: 1800),
                ],
              ),
            ),
          ),
        ),
      );
      final expand = find.text('展开完整引用');
      await tester.ensureVisible(expand);
      await tester.tap(expand);
      await tester.pumpAndSettle();
      final collapse = find.text('收起引用');
      await Scrollable.ensureVisible(tester.element(collapse), alignment: .5);
      await tester.pumpAndSettle();
      final footerY = tester.getCenter(collapse).dy;
      await tester.tap(collapse);
      await tester.pumpAndSettle();
      expect(expand.hitTestable(), findsOneWidget);
      expect(tester.getCenter(expand).dy, closeTo(footerY, 1));
    },
  );

  testWidgets(
    'near-threshold quote follows rhythm and animates only on toggle',
    (tester) async {
      Future<void> show(DejavuReadingRhythm rhythm) => tester.pumpWidget(
        MaterialApp(
          themeAnimationDuration: Duration.zero,
          theme: DejavuThemeFactory.materialTheme(
            DejavuThemeTokens.obsidian,
            readingRhythm: rhythm,
          ),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: PostContentView(
                content: Content([
                  QuoteBlock(const [
                    ImageBlock(url: 'photo', width: 200, height: 120),
                  ]),
                ]),
                postId: 'reply',
                onLocatePost: (_) {},
                onOpenImage: (_, _) {},
                imageWidgetBuilder: (_, _, _, _) =>
                    const ColoredBox(color: Colors.white),
              ),
            ),
          ),
        ),
      );
      final expand = find.text('展开完整引用');
      await show(DejavuReadingRhythm.standard);
      expect(expand, findsNothing); // 120px is within the 22px tolerance.
      await show(DejavuReadingRhythm.compact);
      expect(expand, findsOneWidget);
      final footer = find.ancestor(of: expand, matching: find.byType(InkWell));
      final collapsed = tester.getTopLeft(footer).dy;
      await tester.tap(expand);
      await tester.pump();
      final close = find.ancestor(
        of: find.text('收起引用'),
        matching: find.byType(InkWell),
      );
      await tester.pump(const Duration(milliseconds: 80));
      final mid = tester.getTopLeft(close).dy;
      await tester.pumpAndSettle();
      expect(mid, greaterThan(collapsed));
      expect(mid, lessThan(tester.getTopLeft(close).dy));
    },
  );

  testWidgets(
    'dark inline photos dim only decoded pixels in single and paired slots',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final content = Content([
        const ImageBlock(
          url: 'https://example.invalid/single',
          width: 128,
          height: 800,
        ),
        TextBlock(const [TextRun('双图')]),
        const ImageBlock(url: 'https://example.invalid/left'),
        const ImageBlock(url: 'https://example.invalid/right'),
        const ImageBlock(url: 'https://example.invalid/pending'),
      ]);
      Future<void> show(DejavuThemeTokens tokens, bool dim) =>
          tester.pumpWidget(
            MaterialApp(
              theme: DejavuThemeFactory.materialTheme(tokens),
              themeAnimationDuration: Duration.zero,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: SizedBox(
                    width: 520,
                    child: PostContentView(
                      content: content,
                      postId: 'photos',
                      onLocatePost: (_) {},
                      dimImagesInDarkMode: dim,
                      onOpenImage: (_, _) {},
                    ),
                  ),
                ),
              ),
            ),
          );
      // Control decoded, pending and failed states of the real image providers.
      final pending = Completer<ImageInfo>();
      for (final (index, block) in content.collectImages().indexed) {
        final bitmap = await tester.runAsync(
          () => createTestImage(width: 16, height: 16),
        );
        final provider = ExtendedImage.network(
          block.url,
          cache: true,
          cacheWidth: index == 0 ? 160 : 256,
        ).image;
        final key = await provider.obtainKey(ImageConfiguration.empty);
        PaintingBinding.instance.imageCache.putIfAbsent(
          key,
          () => OneFrameImageStreamCompleter(
            index == 3
                ? pending.future
                : Future.value(ImageInfo(image: bitmap!)),
          ),
        );
        addTearDown(() => PaintingBinding.instance.imageCache.evict(key));
      }
      for (final (tokens, dim, count) in [
        (DejavuThemeTokens.obsidian, true, 3),
        (DejavuThemeTokens.obsidian, false, 0),
        (DejavuThemeTokens.paper, true, 0),
      ]) {
        await show(tokens, dim);
        await tester.pump();
        if (!pending.isCompleted) {
          final skeleton = find.byType(EditorialPulseSkeleton);
          expect(skeleton, findsOneWidget);
          expect(
            find.ancestor(of: skeleton, matching: find.byType(ColorFiltered)),
            findsNothing,
          );
          pending.completeError(StateError('failed image fixture'));
          await tester.pump();
        }
        final failure = find.text('图片加载失败 · 点击在画廊重试');
        expect(failure, findsOneWidget);
        expect(
          find.ancestor(of: failure, matching: find.byType(ColorFiltered)),
          findsNothing,
        );
        final filters = find.descendant(
          of: find.byType(PostContentView),
          matching: find.byType(ColorFiltered),
        );
        expect(filters, findsNWidgets(count));
        expect(
          find.ancestor(of: find.text('长图 · 点击展开'), matching: filters),
          findsNothing,
        );
      }
    },
  );

  testWidgets('Inline image resize reuses decode sizes at the current DPR', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final widths = <int>{};
    for (var width = 481; width <= 500; width++) {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: width.toDouble(),
              child: PostContentView(
                content: Content(const [
                  ImageBlock(
                    url: 'https://example.invalid/preview.jpg',
                    width: 1200,
                    height: 800,
                  ),
                ]),
                postId: 'probe',
                onLocatePost: (_) {},
                onOpenImage: (_, _) {},
              ),
            ),
          ),
        ),
      );
      final image = tester.widget<ExtendedImage>(find.byType(ExtendedImage));
      final decodeWidth = (image.image as ExtendedResizeImage).width!;
      expect(
        tester.getSize(find.byType(ClipRRect).first).width,
        width.toDouble(),
      );
      expect(decodeWidth, greaterThanOrEqualTo(width));
      widths.add(decodeWidth);
    }
    expect(widths.length, 1);
  });

  testWidgets(
    'ThreadReaderPane renders all 8 IR blocks, clamps tall images, opens gallery, locates quotes, and adjusts Aa typography',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final db = DejavuDatabase(NativeDatabase.memory());
      final tmp = Directory.systemTemp.createTempSync('dejavu_reader_test_');
      final now = DateTime.utc(2026, 11, 26, 10, 0);

      final page1 = ThreadPage(
        threadId: '9001',
        boardId: '2',
        typeLabel: '数码',
        title: '实测 ThinkPad 与双模键盘深度评测',
        page: 1,
        totalPages: 2,
        posts: <Post>[
          Post(
            id: 'p1',
            sortKey: 1,
            floor: 1,
            authorName: 'alice',
            authorId: '101',
            postedAt: now,
            rawHtml: '<p>op</p>',
            contentHash: 'h1',
            clientTag: '来自 Linux 客户端',
            content: Content(<Block>[
              TextBlock(const <Inline>[
                TextRun('深度开箱评测', marks: Marks.bold),
              ], heading: 2),
              TextBlock(const <Inline>[
                TextRun('高亮文字测试', color: 0xFFFFFF00),
                TextRun(' 与内联 '),
                EmojiInline(code: 'smile'),
                TextRun(' 及 '),
                MentionInline(userId: '102', name: 'bob'),
              ]),
              const ImageBlock(
                url: 'https://example.com/tall-screenshot.jpg',
                width: 600,
                height: 2000,
              ),
              const EmbedBlock(
                kind: EmbedKind.video,
                platform: VideoPlatform.bilibili,
                url: 'https://www.bilibili.com/video/BV1xx411c7mD',
                mediaId: 'BV1xx411c7mD',
                title: '评测演示视频',
              ),
              const CodeBlock(
                language: 'dart',
                code: 'void main() => print("dejavu");',
              ),
              const FileBlock(
                attachmentId: 'a1',
                filename: 'benchmark.csv',
                sizeBytes: 2048,
              ),
              const NoticeBlock(kind: NoticeKind.system, text: '作者已开启仅回复可见提示'),
              const FallbackBlock(source: 'table', text: '旧版复杂表格降级内容'),
            ]),
          ),
          Post(
            id: 'p2',
            sortKey: 2,
            floor: 2,
            authorName: 'bob',
            authorId: '102',
            postedAt: now.add(const Duration(minutes: 5)),
            editNote: '本帖最后由 bob 于 2026-11-26 编辑',
            rawHtml: '<p>reply</p>',
            contentHash: 'h2',
            content: Content(<Block>[
              QuoteBlock(
                <Block>[
                  TextBlock(const <Inline>[TextRun('原楼引用正文')]),
                ],
                authorName: 'alice',
                postId: 'p1',
              ),
              TextBlock(const <Inline>[
                PostRefInline(postId: 'p1', label: '#1', authorName: 'alice'),
                TextRun(' 写得太详细了！'),
              ]),
            ]),
          ),
          Post(
            id: 'p3',
            sortKey: 3,
            floor: 3,
            authorName: 'charlie',
            authorId: '103',
            postedAt: now.add(const Duration(minutes: 10)),
            rawHtml: '',
            contentHash: 'h3',
            isDeleted: true,
            content: Content(const <Block>[]),
          ),
        ],
      );

      final page2 = ThreadPage(
        threadId: '9001',
        boardId: '2',
        title: '实测 ThinkPad 与双模键盘深度评测',
        page: 2,
        totalPages: 2,
        posts: <Post>[
          Post(
            id: 'p4',
            sortKey: 4,
            floor: 51,
            authorName: 'dave',
            authorId: '104',
            postedAt: now.add(const Duration(minutes: 30)),
            rawHtml: '<p>p2</p>',
            contentHash: 'h4',
            content: Content(<Block>[
              TextBlock(const <Inline>[TextRun('第二页沙发楼层内容')]),
            ]),
          ),
        ],
      );

      final adapter = _ReaderStubAdapter(<int, ThreadPage>{1: page1, 2: page2});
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

      final container = ProviderContainer(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
      );

      var galleryBuilds = 0;
      await tester.binding.setSurfaceSize(const Size(1024, 900));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Consumer(
            builder: (context, ref, home) {
              final settings = ref.watch(appSettingsProvider);
              return MaterialApp(
                theme: DejavuThemeFactory.materialTheme(
                  settings.themePreference == DejavuThemePreference.obsidian
                      ? DejavuThemeTokens.obsidian
                      : DejavuThemeTokens.paper,
                  readingRhythm: settings.readingRhythm,
                  bodyFontSize: settings.bodyFontSize,
                ),
                home: home,
              );
            },
            child: Scaffold(
              body: ThreadReaderPane(
                selection: const ThreadSelection(
                  threadId: '9001',
                  locator: PageNumber(1),
                  initialTitle: '实测 ThinkPad 与双模键盘深度评测',
                  boardId: '2',
                ),
                isWide: true,
                onOpenAiSummary: () {},
                imageWidgetBuilder: (ctx, block, w, h) => ColoredBox(
                  key: const Key('mock_inline_image'),
                  color: const Color(0xFF445566),
                  child: SizedBox(width: w, height: h),
                ),
                galleryImageBuilder: (ctx, item) {
                  galleryBuilds++;
                  return const ColoredBox(
                    key: Key('mock_gallery_image'),
                    color: Color(0xFF223344),
                    child: SizedBox(width: 300, height: 300),
                  );
                },
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Verify OP hero + tall image clamp + video card + code + file + notice + fallback
      expect(find.text('实测 ThinkPad 与双模键盘深度评测'), findsOneWidget);
      expect(find.text('长图 · 点击展开'), findsOneWidget);
      expect(find.text('BILIBILI'), findsOneWidget);
      expect(find.text('BV1xx411c7mD'), findsOneWidget);
      expect(find.text('benchmark.csv'), findsOneWidget);
      expect(find.text('旧版复杂表格降级内容'), findsOneWidget);

      // Tap tall image -> opens ImageGalleryPage with counter, Esc closes it.
      await tester.tap(find.byKey(const Key('mock_inline_image')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(ImageGalleryPage), findsOneWidget);
      expect(find.text('图 1 / 1'), findsOneWidget);
      final photo = find.byKey(const Key('mock_gallery_image'));
      final origin = tester.getCenter(photo);
      final drag = await tester.startGesture(origin);
      await drag.moveBy(const Offset(0, 24));
      await tester.pump();
      final before = galleryBuilds;
      for (var step = 0; step < 12; step++) {
        await drag.moveBy(
          const Offset(0, 3),
          timeStamp: Duration(milliseconds: step * 40 + 40),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(tester.getCenter(photo).dy, greaterThan(origin.dy));
      expect(galleryBuilds - before, 0);
      await drag.up();
      await tester.pumpAndSettle();
      expect(tester.getCenter(photo), origin);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(ImageGalleryPage), findsNothing);

      // Open Aa live typography studio sheet and switch to Obsidian Ink + font stepper
      await tester.tap(find.byKey(const Key('reader_typography_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('排印与阅读画布'), findsOneWidget);
      expect(find.text('衬线杂志体'), findsOneWidget);
      await tester.tap(find.text('暗夜墨'));
      await tester.pump();
      expect(
        container.read(appSettingsProvider).themePreference,
        DejavuThemePreference.obsidian,
      );
      await tester.tap(find.text('A+'));
      await tester.pump();
      expect(container.read(appSettingsProvider).bodyFontSize, 16.0);
      await tester.tap(find.text('放宽'));
      await tester.pumpAndSettle();
      expect(find.text('1.78×'), findsOneWidget);
      expect(find.text('暗色模式柔和降低图片亮度'), findsNothing);
      final content = find.byWidgetPredicate(
        (w) => w is PostContentView && w.postId == 'p1',
      );
      final rich = tester.widget<Text>(
        find.byWidgetPredicate(
          (w) =>
              w is Text &&
              (w.textSpan?.toPlainText().startsWith('高亮文字测试') ?? false),
        ),
      );
      expect(rich.textSpan!.style!.height, 1.78);
      final blocks = tester.widget<Column>(
        find.descendant(of: content, matching: find.byType(Column)).first,
      );
      expect((blocks.children[1] as SizedBox).height, 16);
      final padding = tester.widgetList<Padding>(
        find.ancestor(of: content, matching: find.byType(Padding)),
      );
      expect(
        padding.map((w) => w.padding),
        contains(const EdgeInsets.fromLTRB(20, 8, 20, 26)),
      );
      Navigator.of(tester.element(find.text('排印与阅读画布'))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final inline = find.byKey(const Key('mock_inline_image'));
      Finder filtersAbove(Finder image) =>
          find.ancestor(of: image, matching: find.byType(ColorFiltered));
      expect(filtersAbove(inline), findsOneWidget);
      await tester.tap(inline);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      final galleryBlend = find.ancestor(
        of: photo,
        matching: find.byType(FadeTransition),
      );
      expect(
        tester
            .widgetList<FadeTransition>(galleryBlend)
            .any((w) => w.opacity.value > 0 && w.opacity.value < 1),
        isTrue,
      );
      expect(filtersAbove(photo), findsNothing);
      await tester.pumpAndSettle();
      expect(photo, findsOneWidget);
      expect(filtersAbove(photo), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(filtersAbove(inline), findsOneWidget);
      await container
          .read(appSettingsProvider.notifier)
          .updateAppearance(dimImagesInDarkMode: false);
      await tester.pumpAndSettle();
      expect(filtersAbove(inline), findsNothing);

      // Toggle 1-tap OP-only (只看楼主) filter -> hides bob's reply, restores on second tap
      await tester.tap(find.byKey(const Key('reader_op_only_button')));
      await tester.pumpAndSettle();
      expect(find.text('bob'), findsNothing);
      await tester.tap(find.byKey(const Key('reader_op_only_button')));
      await tester.pumpAndSettle();

      // Verify loadAllPosts loads page 2 via ReaderKeyboardHandle and renders book folio divider
      final all = await tester.runAsync(
        () => container.read(readerKeyboardHandleProvider).loadAllPosts!(),
      );
      expect(all?.posts.length, 4);
      expect(all?.posts.last.id, 'p4');

      // Locate floor p4 via AI citation -> triggers Jump-Back context pill (`返回 #1 楼`)
      await container.read(readerKeyboardHandleProvider).locatePost!(
        'p4',
        isAiCitation: true,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const Key('reader_jump_back_pill')), findsOneWidget);
      expect(find.text('返回 #1 楼'), findsOneWidget);

      // Tap Jump-Back pill -> returns to #1 and clears pill
      await tester.tap(find.byKey(const Key('reader_jump_back_pill')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const Key('reader_jump_back_pill')), findsNothing);

      // Open Haptic Page Scrubber sheet
      await tester.tap(find.byKey(const Key('reader_page_scrubber_trigger')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('快速跳页'), findsOneWidget);
      Navigator.of(tester.element(find.text('快速跳页'))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Clean shutdown
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => db.close());
      container.dispose();
      await tester.binding.setSurfaceSize(null);
    },
  );

  testWidgets('DejavuApp wires GoRouter and theme bridge cleanly', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final db = DejavuDatabase(NativeDatabase.memory());
    final tmp = Directory.systemTemp.createTempSync('dejavu_app_test_');
    final adapter = _ReaderStubAdapter(<int, ThreadPage>{});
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
        child: const DejavuApp(
          initialLocation: '/login?expired=1',
          enableWindowControls: false,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('DÉJÀ VU'), findsOneWidget);
    expect(find.textContaining('登录状态已过期'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(() => db.close());
  });
}
