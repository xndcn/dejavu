import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/forum_image_store.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/gallery/image_gallery_page.dart';
import 'package:dejavu/features/reader/post_image.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Generates a rich, multi-band vertical editorial PNG with crisp band
/// numbers, horizon stripes, and high-contrast light/dark sections so real
/// screenshots clearly prove:
/// 1) forward parallax scroll reveals lower bands while scrolling down,
/// 2) the 3px right-edge optical micro-gauge stays legible over both bright
///    and dark bands, and
/// 3) expanding unfolds smoothly back to Band 01 with zero jump.
Future<List<int>> _generateBandedTallPng({
  required int width,
  required int height,
  required int bands,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final w = width.toDouble();
  final h = height.toDouble();
  final bandH = h / bands;

  const palette = <Color>[
    Color(
      0xFFF6F2E9,
    ), // bright paper top band (tests gauge legibility on light)
    Color(0xFF2B303A), // dark slate band
    Color(0xFFEBE4D6), // warm cream band
    Color(0xFF3A2D28), // warm espresso band
    Color(0xFFDCE5EA), // cool mist band
    Color(0xFF1F2A26), // deep pine band
    Color(0xFFF3E6D8), // apricot paper band
    Color(0xFF262333), // obsidian twilight band
  ];
  const accents = <Color>[
    Color(0xFFB44026),
    Color(0xFFE29546),
    Color(0xFF2F4E8C),
    Color(0xFFF07E66),
    Color(0xFF1F6B48),
    Color(0xFF74C792),
    Color(0xFF96580B),
    Color(0xFF9DA9FF),
  ];

  for (var i = 0; i < bands; i++) {
    final y = i * bandH;
    final bg = palette[i % palette.length];
    final ac = accents[i % accents.length];
    final isLight = bg.computeLuminance() > 0.45;
    final ink = isLight ? const Color(0xFF26211C) : const Color(0xFFECE8E1);

    canvas.drawRect(ui.Rect.fromLTWH(0, y, w, bandH), ui.Paint()..color = bg);
    // Left vertical accent spine inside each band
    canvas.drawRect(
      ui.Rect.fromLTWH(24, y + 20, 6, bandH - 40),
      ui.Paint()..color = ac,
    );
    // Top border hairline
    canvas.drawLine(
      ui.Offset(0, y),
      ui.Offset(w, y),
      ui.Paint()
        ..color = ink.withValues(alpha: 0.25)
        ..strokeWidth = 2,
    );
    // Geometric visual markers so every band looks distinct in screenshots
    canvas.drawCircle(
      ui.Offset(w - 76, y + bandH * 0.5),
      28,
      ui.Paint()..color = ac.withValues(alpha: 0.28),
    );
    canvas.drawCircle(
      ui.Offset(w - 76, y + bandH * 0.5),
      13,
      ui.Paint()..color = ac,
    );

    final pb =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              fontSize: 28,
              fontWeight: ui.FontWeight.w700,
              maxLines: 2,
            ),
          )
          ..pushStyle(ui.TextStyle(color: ink))
          ..addText(
            'BAND ${'${i + 1}'.padLeft(2, '0')} / ${'$bands'.padLeft(2, '0')}\n',
          )
          ..pushStyle(
            ui.TextStyle(
              color: ink.withValues(alpha: 0.72),
              fontSize: 16,
              fontWeight: ui.FontWeight.w400,
            ),
          )
          ..addText('Dejavu Tall Image Parallax Check · ${width}x$height');
    final paragraph = pb.build()
      ..layout(ui.ParagraphConstraints(width: w - 140));
    canvas.drawParagraph(paragraph, ui.Offset(48, y + bandH * 0.26));
  }

  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return bytes!.buffer.asUint8List();
}

class _MemoryImageHttpAdapter implements HttpClientAdapter {
  _MemoryImageHttpAdapter(this.payloads);
  final Map<String, List<int>> payloads;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final data = payloads[options.uri.toString()];
    if (data == null) {
      return ResponseBody.fromString('not found', 404);
    }
    return ResponseBody.fromBytes(
      data,
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['image/png'],
        Headers.contentLengthHeader: <String>['${data.length}'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _TallParallaxWalkthroughAdapter implements ForumAdapter {
  _TallParallaxWalkthroughAdapter({
    required this.chatUrl,
    required this.comicUrl,
    required this.thumbUrl,
  });

  final String chatUrl;
  final String comicUrl;
  final String thumbUrl;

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
    restoredAt: DateTime.utc(2026, 12, 12),
  );

  @override
  Future<Session?> restoreSession() async => Session(
    siteId: '4d4y',
    userId: '1',
    username: 'dx3906',
    restoredAt: DateTime.utc(2026, 12, 12),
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
        id: '90001',
        boardId: boardId,
        title: '折叠长图与光学微标尺视差双端走查样本',
        authorName: '林深见鹿',
        authorId: '10',
        createdDate: DateTime.utc(2026, 12, 12),
        replyCount: 4,
        viewCount: 320,
        lastPostAt: DateTime.utc(2026, 12, 12, 14, 30),
        lastPosterName: '陈墨',
      ),
    ],
  );

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    final now = DateTime.utc(2026, 12, 12, 14, 0);
    return ThreadPage(
      threadId: threadId,
      boardId: '2',
      title: '折叠长图与光学微标尺视差双端走查样本',
      page: 1,
      totalPages: 1,
      posts: <Post>[
        Post(
          id: '90001_1',
          sortKey: 1,
          floor: 1,
          authorName: '林深见鹿',
          authorId: '10',
          postedAt: now,
          rawHtml: '<p>op</p>',
          contentHash: 'h1',
          content: Content(<Block>[
            TextBlock(const <Inline>[
              TextRun(
                '前文导语段落：用于把下方第一张折叠长图自然置于视口中下部，方便验证进屏起点（BAND 01）与向下滚动经过视口时的正向窥视视差推进。',
              ),
            ]),
            TextBlock(const <Inline>[
              TextRun(
                '第二段导语补充：正文阅读测度严格锁定 680px，折叠态长图底栏应只显示纯净「展开长图」胶囊（不含 m.n× 倍数数字），右缘附 3px 光学取景微标尺。',
              ),
            ]),
            ImageBlock(
              url: chatUrl,
              thumbUrl: thumbUrl,
              width: 600,
              height: 1800,
            ),
            TextBlock(const <Inline>[
              TextRun('长图下方衔接段落：确认收起与展开均不会压盖文字，同时为长图完全滚过视口上方提供充足滚动行程。'),
            ]),
          ]),
        ),
        Post(
          id: '90001_2',
          sortKey: 2,
          floor: 2,
          authorName: '陈墨',
          authorId: '11',
          postedAt: now.add(const Duration(minutes: 12)),
          rawHtml: '<p>f2</p>',
          contentHash: 'h2',
          content: Content(<Block>[
            TextBlock(const <Inline>[
              TextRun('二楼补充一张 5× 超长条漫（600×3000），测试视差行程随视口高度封顶与微标尺极短滑块表现：'),
            ]),
            ImageBlock(url: comicUrl, width: 600, height: 3000),
            TextBlock(const <Inline>[
              TextRun('条漫后记：用于提供底部滚动空间，让二楼长图也能完整穿越视口。'),
            ]),
          ]),
        ),
        Post(
          id: '90001_3',
          sortKey: 3,
          floor: 3,
          authorName: '阿白',
          authorId: '12',
          postedAt: now.add(const Duration(minutes: 25)),
          rawHtml: '<p>f3</p>',
          contentHash: 'h3',
          content: Content(<Block>[
            for (var i = 0; i < 6; i++)
              TextBlock(<Inline>[
                TextRun('三楼补充讨论第 ${i + 1} 段：确保阅读画布有足够页尾空间供视差滑行完整复核。'),
              ]),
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

  testWidgets('Dual-platform Tall Image Parallax & Optical Rail Walkthrough', (
    tester,
  ) async {
    final captureKey = GlobalKey();
    final isAndroid = Platform.isAndroid;
    final outDir = Directory(
      isAndroid
          ? '/sdcard/Download/dejavu_tall_parallax_android'
          : '/tmp/dejavu_tall_parallax_linux',
    );
    try {
      if (!outDir.existsSync()) outDir.createSync(recursive: true);
    } catch (_) {}

    Future<void> settle([int ms = 350]) async {
      await tester.pump();
      await tester.pump(Duration(milliseconds: ms));
      await tester.pump();
    }

    Future<void> snap(String name) async {
      await settle(250);
      try {
        final ro = captureKey.currentContext?.findRenderObject();
        if (ro is RenderRepaintBoundary) {
          final img = await ro.toImage(pixelRatio: isAndroid ? 1.5 : 1.0);
          final data = await img.toByteData(format: ui.ImageByteFormat.png);
          img.dispose();
          if (data != null) {
            final f = File('${outDir.path}/$name.png');
            await f.writeAsBytes(data.buffer.asUint8List());
            debugPrint('TALL_WT_SAVED:${f.path}');
          }
        }
      } catch (e) {
        debugPrint('TALL_WT_SNAP_ERR:$name:$e');
      }
    }

    const chatUrl = 'https://www.4d4y.com/forum/attachments/tall_chat.png';
    const thumbUrl = 'https://www.4d4y.com/forum/attachments/tall_chat_t.png';
    const comicUrl = 'https://www.4d4y.com/forum/attachments/tall_comic.png';

    final chatPng = await _generateBandedTallPng(
      width: 600,
      height: 1800,
      bands: 6,
    );
    final thumbPng = await _generateBandedTallPng(
      width: 300,
      height: 900,
      bands: 6,
    );
    final comicPng = await _generateBandedTallPng(
      width: 600,
      height: 3000,
      bands: 8,
    );

    final dio = Dio()
      ..httpClientAdapter = _MemoryImageHttpAdapter(<String, List<int>>{
        chatUrl: chatPng,
        thumbUrl: thumbPng,
        comicUrl: comicPng,
      });

    SharedPreferences.setMockInitialValues(<String, Object>{
      'themePreference': 'xuanPaper',
      'resumeReadingPosition': false,
      'autoFullImageMode':
          'never', // keep thumbnail + "加载原图" badge visible on 1st image!
    });
    final prefs = await SharedPreferences.getInstance();
    final tmp = Directory.systemTemp.createTempSync('dejavu_tall_wt_');
    final db = DejavuDatabase(NativeDatabase.memory());
    final adapter = _TallParallaxWalkthroughAdapter(
      chatUrl: chatUrl,
      comicUrl: comicUrl,
      thumbUrl: thumbUrl,
    );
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
    final network = NetworkPolicyMonitor(
      check: () async => const <ConnectivityResult>[ConnectivityResult.wifi],
      changes: const Stream<List<ConnectivityResult>>.empty(),
    )..start();
    await network.refresh();

    final imageStore = ForumImageStore(
      tmp,
      forumBase: Uri.parse('https://www.4d4y.com/forum/'),
      dio: dio,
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
      imageStore: imageStore,
      networkPolicy: network,
      prefs: prefs,
      secretStore: MemorySecretStore(),
      supportDirPath: tmp.path,
    );

    late AppSettingsController settingsController;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(() {
            settingsController = AppSettingsController(
              prefs: prefs,
              initialSecretStore: MemorySecretStore(),
            );
            return settingsController;
          }),
        ],
        child: RepaintBoundary(
          key: captureKey,
          child: const DejavuApp(enableWindowControls: false),
        ),
      ),
    );
    await settle(600);

    // Open thread
    await tester.tap(find.textContaining('折叠长图与光学微标尺视差双端走查样本').first);
    await settle(900);
    // Allow thumbnail + full image decode frames to settle
    for (var i = 0; i < 6; i++) {
      await settle(200);
    }

    // 1. Verify clean badge ("展开长图", zero "×" multiplier) + optical rail
    expect(find.text('展开长图'), findsAtLeastNWidgets(1));
    expect(find.textContaining('展开长图 ·'), findsNothing);
    expect(
      find.byKey(const Key('reader_tall_image_aperture_rail')),
      findsAtLeastNWidgets(1),
    );

    final firstPostImage = find.byType(PostImage).first;
    final firstSlot = find
        .descendant(of: firstPostImage, matching: find.byType(ClipRRect))
        .first;
    final firstFlow = find.descendant(
      of: firstPostImage,
      matching: find.byKey(const Key('reader_tall_image_parallax_flow')),
    );
    final firstInner = find
        .descendant(of: firstFlow, matching: find.byType(Image))
        .first;
    final deltaTop =
        tester.getTopLeft(firstInner).dy - tester.getTopLeft(firstSlot).dy;
    debugPrint('TALL_WT_DELTA_TOP:$deltaTop');
    expect(deltaTop, closeTo(0, 0.5));
    await snap('01_xuanPaper_collapsed_top');

    // 2. Scroll down smoothly so first tall image traverses viewport -> forward peek
    final scrollView = find.byType(CustomScrollView).last;
    await tester.drag(scrollView, const Offset(0, -280));
    await settle(400);
    final deltaMid =
        tester.getTopLeft(firstInner).dy - tester.getTopLeft(firstSlot).dy;
    debugPrint('TALL_WT_DELTA_MID:$deltaMid');
    expect(deltaMid, lessThan(deltaTop - 10));
    await snap('02_xuanPaper_parallax_mid');

    // 2b. Scrub the right-edge breathing rail downward to browse deep into the
    // tall image (tests live accent thumb + % whisper readout + Mode B handoff)
    final firstScrubber = find.descendant(
      of: firstPostImage,
      matching: find.byKey(const Key('reader_tall_image_rail_scrubber')),
    );
    expect(firstScrubber, findsOneWidget);
    final scrubRect = tester.getRect(firstScrubber);
    final scrubGesture = await tester.startGesture(
      Offset(scrubRect.center.dx, scrubRect.top + 30),
    );
    await scrubGesture.moveBy(const Offset(0, 220));
    await settle(220);
    final deltaScrubbing =
        tester.getTopLeft(firstInner).dy - tester.getTopLeft(firstSlot).dy;
    debugPrint('TALL_WT_DELTA_SCRUB:$deltaScrubbing');
    expect(deltaScrubbing, lessThan(deltaMid - 200));
    await snap('02b_xuanPaper_rail_scrubbing_active');
    await scrubGesture.up();
    await settle(250);
    // Mode B incremental handoff: continuing to scroll down smoothly extends
    // from the scrubbed position instead of snapping back.
    await tester.drag(scrollView, const Offset(0, -60));
    await settle(250);
    final deltaAfterHandoff =
        tester.getTopLeft(firstInner).dy - tester.getTopLeft(firstSlot).dy;
    debugPrint('TALL_WT_DELTA_HANDOFF:$deltaAfterHandoff');
    expect(deltaAfterHandoff, lessThan(deltaScrubbing));

    // Verify no overlap between "展开长图" and "加载原图" if both visible
    final expandBtn = find
        .descendant(of: firstPostImage, matching: find.text('展开长图'))
        .first;
    final loadOrig = find.descendant(
      of: firstPostImage,
      matching: find.text('加载原图'),
    );
    if (loadOrig.evaluate().isNotEmpty) {
      expect(
        tester.getRect(expandBtn).overlaps(tester.getRect(loadOrig.first)),
        isFalse,
      );
    }
    final tapPoint = tester.getTopLeft(firstSlot) + const Offset(80, 120);
    await tester.tapAt(tapPoint);
    await settle(500);
    expect(find.byType(ImageGalleryPage), findsOneWidget);
    await snap('03_gallery_after_parallax_tap');
    Navigator.of(tester.element(find.byType(ImageGalleryPage))).pop();
    await settle(500);
    expect(find.byType(ImageGalleryPage), findsNothing);

    // 4. Tap "展开长图" -> smoothly unfolds to full height (1800 scaled by width)
    await tester.tap(expandBtn);
    await settle(500);
    final expandedSlotHeight = tester.getSize(firstSlot).height;
    final expandedDelta =
        tester.getTopLeft(firstInner).dy - tester.getTopLeft(firstSlot).dy;
    debugPrint(
      'TALL_WT_EXPANDED:height=$expandedSlotHeight,delta=$expandedDelta',
    );
    expect(expandedSlotHeight, greaterThan(PostImage.maxInlineHeight + 200));
    expect(expandedDelta, closeTo(0, 1.0));
    await snap('04_xuanPaper_expanded');

    // Scroll to footer (keep clear of sticky floor header at top) and collapse
    await tester.scrollUntilVisible(
      find.text('收起长图'),
      320,
      scrollable: find.descendant(
        of: scrollView,
        matching: find.byType(Scrollable),
      ),
    );
    await tester.drag(scrollView, const Offset(0, 140));
    await settle(250);
    await tester.tap(find.text('收起长图'));
    await settle(500);
    expect(tester.getSize(firstSlot).height, closeTo(480, 0.5));
    // 5. Switch to Song Yan (warm dark) and scroll to 5x comic strip in floor #2
    await settingsController.updateAppearance(
      themePreference: DejavuThemePreference.songYan,
    );
    await settle(350);
    await tester.drag(scrollView, const Offset(0, -520));
    await settle(500);
    for (var i = 0; i < 4; i++) {
      await settle(150);
    }
    await snap('05_songYan_5x_comic_parallax');

    // 6. Switch to Xuan Qi (obsidian dark) and capture
    await settingsController.updateAppearance(
      themePreference: DejavuThemePreference.xuanQi,
    );
    await settle(350);
    await snap('06_xuanQi_5x_comic_parallax_deep');

    // 7. On Android, also verify larger reading font size has zero overflow.
    if (isAndroid) {
      await settingsController.updateAppearance(
        themePreference: DejavuThemePreference.xuanPaper,
        bodyFontSize: 18.0,
      );
      await settle(350);
      await tester.drag(scrollView, const Offset(0, 620));
      await settle(350);
      await snap('07_android_large_type_check');
    }

    expect(tester.takeException(), isNull);
    await db.close();
    scheduler.close();
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });
}
