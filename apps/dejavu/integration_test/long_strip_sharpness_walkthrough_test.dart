import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dejavu/core/forum_image_store.dart';
import 'package:dejavu/core/image_save_service.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/core/ocr/decode.dart';
import 'package:dejavu/core/ocr_service.dart';
import 'package:dejavu/features/gallery/image_gallery_page.dart';
import 'package:dejavu/features/reader/post_image.dart';
import 'package:dejavu/features/reader/tall_image_detail.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:dio/dio.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:image/image.dart' as im;
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

const _width = 1080, _height = 16950;

/// A phone-style strip about 15.7 times as tall as it is wide, with fine text
/// and hairlines that vanish when it is decoded too small.
Uint8List _strip() {
  final image = im.Image(width: _width, height: _height);
  im.fill(image, color: im.ColorRgb8(238, 238, 238));
  for (var y = 0; y < _height; y += 150) {
    im.drawString(
      image,
      'ROW $y  The quick brown spider jumps over 1998 lazy webs',
      font: im.arial24,
      x: 40,
      y: y + 20,
      color: im.ColorRgb8(30, 30, 30),
    );
    for (var line = 0; line < 40; line += 4) {
      im.fillRect(
        image,
        x1: 40,
        y1: y + 80 + line,
        x2: 1000,
        y2: y + 81 + line,
        color: im.ColorRgb8(180, 30, 40),
      );
    }
  }
  return im.encodeJpg(image, quality: 90);
}

/// Dark text on nothing, as exported by some chat and note apps.
Uint8List _transparentStrip() {
  final image = im.Image(width: _width, height: 9000, numChannels: 4);
  for (var y = 0; y < image.height; y += 150) {
    im.drawString(
      image,
      'CLEAR $y  The quick brown spider jumps over 1998 webs',
      font: im.arial24,
      x: 40,
      y: y + 20,
      color: im.ColorRgba8(20, 20, 20, 255),
    );
  }
  return im.encodePng(image, level: 1);
}

class _Payload implements HttpClientAdapter {
  _Payload(this.strip, this.transparent);
  final Uint8List strip, transparent;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final bytes = options.uri.path.endsWith('clear.png') ? transparent : strip;
    return ResponseBody.fromBytes(
      bytes,
      200,
      headers: {
        Headers.contentLengthHeader: ['${bytes.length}'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _NoOcr extends ChangeNotifier implements OcrService {
  final _state = ValueNotifier(const OcrState());

  @override
  bool get enabled => false;
  @override
  bool get shouldShowGuidePrompt => false;
  @override
  OcrModel? get selected => null;
  @override
  ValueNotifier<OcrState> watch(String url) => _state;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('A very long picture stays sharp in the reader', (tester) async {
    final out = Directory(
      Platform.isAndroid
          ? '/sdcard/Download/dejavu_long_strip'
          : '/tmp/dejavu_long_strip',
    );
    try {
      out.createSync(recursive: true);
    } on FileSystemException catch (error) {
      debugPrint('STRIP_WT_DIR:$error');
    }
    final tmp = Directory.systemTemp.createTempSync('dejavu_strip_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final (strip, transparent) = await (
      Isolate.run(_strip),
      Isolate.run(_transparentStrip),
    ).wait;
    final dio = Dio()..httpClientAdapter = _Payload(strip, transparent);
    final store = ForumImageStore(tmp, dio: dio);
    addTearDown(store.dispose);
    final network = NetworkPolicyMonitor(
      check: () async => const [ConnectivityResult.wifi],
      changes: const Stream.empty(),
    );
    addTearDown(network.dispose);
    const source = ForumImageSource('https://cdn.test/strip.jpg');
    const clear = ForumImageSource('https://cdn.test/clear.png');
    final cached = (await store.ensureFullImage(source))!;
    await store.ensureFullImage(clear);

    // Recognition must never read a picture squashed to the texture limit.
    final pixels = await decodePlatformPixels(strip);
    debugPrint('STRIP_WT_OCR:${pixels?.width}x${pixels?.height}');
    expect(pixels == null || pixels.height == _height, isTrue);

    if (Platform.isAndroid) {
      // Prove the native path answers, since Dart would hide its failure.
      final region = await const MethodChannel('dejavu/image_region')
          .invokeMapMethod<String, Object?>('decode', {
            'path': cached.file.path,
            'width': _width,
            'height': _height,
            'top': _height - 200,
            'bottom': _height,
            'sample': 1,
          });
      expect((region!['width'], region['height']), (_width, 200));
      debugPrint('STRIP_WT_NATIVE:ok');
    }

    final capture = GlobalKey();
    final navigator = GlobalKey<NavigatorState>();
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    Widget photo(ForumImageSource image, String tag) => PostImage(
      key: ValueKey(tag),
      block: ImageBlock(url: image.fullUrl),
      heroTag: tag,
      postId: 'p1',
      onTap: () => unawaited(
        ImageGalleryPage.open(
          navigator.currentContext!,
          items: [GalleryImageItem(url: image.fullUrl, heroTag: tag)],
          store: store,
        ),
      ),
      dimImagesInDarkMode: true,
      environment: (
        store: store,
        saver: ImageSaveService(store),
        network: network,
        mode: AutoFullImageMode.always,
        referer: null,
      ),
    );
    Future<void> show(DejavuThemeTokens theme, Widget child) =>
        tester.pumpWidget(
          ProviderScope(
            overrides: [ocrServiceProvider.overrideWithValue(_NoOcr())],
            child: RepaintBoundary(
              key: capture,
              child: MaterialApp(
                navigatorKey: navigator,
                theme: DejavuThemeFactory.materialTheme(theme),
                home: Scaffold(
                  body: SingleChildScrollView(
                    controller: scroll,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 680),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 60, 16, 1200),
                          child: child,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

    Future<void> snap(String label) async {
      final boundary =
          capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(
        pixelRatio: tester.view.devicePixelRatio,
      );
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      await File(
        '${out.path}/$label.png',
      ).writeAsBytes(png!.buffer.asUint8List());
      debugPrint('STRIP_WT_SAVED:$label');
    }

    /// Waits until strips cover the view, then records the frame.
    Future<void> sharpen(String label, Finder scope) async {
      final detail = find.descendant(
        of: scope,
        matching: find.byType(TallImageDetail),
      );
      final watch = Stopwatch()..start();
      TallImageDetailState? state;
      while (watch.elapsed < const Duration(seconds: 20)) {
        await tester.pump(const Duration(milliseconds: 16));
        if (detail.evaluate().isEmpty) continue;
        state = tester.state<TallImageDetailState>(detail);
        if (state.settled && state.loadedRows.isNotEmpty) break;
      }
      final rows = [...?state?.loadedRows]..sort();
      debugPrint('STRIP_WT_$label:${watch.elapsedMilliseconds}ms $rows');
      expect(rows, isNotEmpty);
      expect(rows.length, lessThan(9));
      await tester.pump(const Duration(milliseconds: 250));
      await snap(label);
    }

    final reader = find.byType(PostImage);
    await show(DejavuThemeTokens.xuanQi, photo(source, 'strip'));
    await sharpen('01_collapsed', reader);

    final rail = tester.getRect(
      find.byKey(const Key('reader_tall_image_rail_scrubber')),
    );
    final scrub = await tester.startGesture(
      Offset(rail.center.dx, rail.top + 10),
    );
    await scrub.moveBy(Offset(0, rail.height * .5));
    await tester.pump();
    await scrub.up();
    await sharpen('02_scrubbed', reader);

    await tester.tap(find.text('展开长图'));
    await tester.pumpAndSettle();
    await tester.flingFrom(
      tester.getCenter(find.byType(Scaffold).first),
      const Offset(0, -400),
      6000,
    );
    await tester.pumpAndSettle();
    await sharpen('03_expanded_fling', reader);

    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getTopLeft(reader) + const Offset(80, 120));
    await tester.pumpAndSettle();
    final gallery = find.byType(ImageGalleryPage);
    expect(gallery, findsOneWidget);
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final raw = tester
        .widgetList<ExtendedRawImage>(
          find.descendant(of: gallery, matching: find.byType(ExtendedRawImage)),
        )
        .first
        .image!;
    debugPrint('STRIP_WT_GALLERY:${raw.width}x${raw.height}');
    expect(raw.height / raw.width, closeTo(_height / _width, .2));
    await snap('04_gallery_fit');

    final centre = tester.getCenter(gallery);
    await tester.tapAt(centre);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(centre);
    await tester.pumpAndSettle();
    await sharpen('05_gallery_zoomed', gallery);
    Rect picture() => tester
        .widget<TallImageDetail>(
          find.descendant(of: gallery, matching: find.byType(TallImageDetail)),
        )
        .picture!;
    final before = picture();
    // Many small moves, like a finger. A two-step drag is spent on the slop.
    await tester.timedDragFrom(
      centre,
      const Offset(0, -300),
      const Duration(milliseconds: 400),
    );
    await tester.pumpAndSettle();
    debugPrint('STRIP_WT_PAN:${picture().top - before.top}');
    expect(picture().top, lessThan(before.top - 150));
    await sharpen('06_gallery_panned', gallery);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();

    await show(DejavuThemeTokens.xuanPaper, photo(clear, 'clear'));
    await sharpen('07_transparent_paper', reader);
    expect(tester.takeException(), isNull);
  });
}
