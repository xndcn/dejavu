import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dejavu/core/forum_image_regions.dart';
import 'package:dejavu/core/forum_image_store.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/features/gallery/image_gallery_page.dart';
import 'package:dejavu/features/reader/post_image.dart';
import 'package:dejavu/features/reader/tall_image_detail.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:image/image.dart' as im;
import 'package:material_ui/material_ui.dart';

import 'support/image_fixtures.dart';

/// Horizontal lines, two pixels dark and two pixels light. They merge into
/// flat grey as soon as the picture is decoded below its own resolution.
Uint8List _linedPng(int width, int height) {
  final image = im.Image(width: width, height: height);
  for (final pixel in image) {
    final value = pixel.y % 4 < 2 ? 0 : 255;
    pixel.setRgb(value, value, value);
  }
  return im.encodePng(image);
}

/// Red encodes the source row, so a crop proves which rows it holds.
Uint8List _rowPng(int width, int height) {
  final image = im.Image(width: width, height: height);
  for (final pixel in image) {
    pixel.setRgb(pixel.y * 255 ~/ (height - 1), 0, 0);
  }
  return im.encodePng(image);
}

/// Black two-pixel lines on a transparent background.
Uint8List _clearLinedPng(int width, int height) {
  final image = im.Image(width: width, height: height, numChannels: 4);
  for (final pixel in image) {
    pixel.setRgba(0, 0, 0, pixel.y % 4 < 2 ? 255 : 0);
  }
  return im.encodePng(image);
}

void main() {
  late GlobalKey capture;
  late ScrollController scroll;

  /// Dark-to-light changes down 120 rows of the painted slot. The picture has
  /// 60. A reduced decode loses lines, though aliasing can keep its contrast.
  late ImageStoreFixture fixture;

  Future<int> lineEdges(WidgetTester tester) async => (await tester.runAsync(
    () async {
      final boundary =
          capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final data = (await image.toByteData())!;
      final width = image.width;
      image.dispose();
      bool light(int y) => data.getUint8((y * width + 60) * 4) > 127;
      return [
        for (var y = 60; y < 180; y++)
          if (light(y) != light(y + 1)) y,
      ].length;
    },
  ))!;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await settleImageFrames(tester);
      final detail = find.byType(TallImageDetail);
      if (detail.evaluate().isEmpty) continue;
      if (tester.state<TallImageDetailState>(detail).settled) break;
    }
    await tester.pump();
  }

  Future<void> pumpImage(
    WidgetTester tester, {
    required Uint8List bytes,
    required int width,
    required int height,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 700);
    addTearDown(tester.view.reset);
    const source = ForumImageSource('https://cdn.test/strip.png');
    fixture = await createImageFixture(tester);
    final network = NetworkPolicyMonitor(changes: const Stream.empty());
    addTearDown(network.dispose);
    capture = GlobalKey();
    scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.runAsync(() async {
      fixture.http.reply(source.fullUrl, bytes);
      expect(await fixture.store.ensureFullImage(source), isNotNull);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
        home: RepaintBoundary(
          key: capture,
          child: Scaffold(
            body: SingleChildScrollView(
              controller: scroll,
              child: Column(
                children: [
                  SizedBox(
                    width: 300,
                    child: PostImage(
                      key: const ValueKey('strip'),
                      block: ImageBlock(
                        url: source.fullUrl,
                        width: width,
                        height: height,
                      ),
                      heroTag: 'strip',
                      postId: 'p1',
                      onTap: () {},
                      dimImagesInDarkMode: false,
                      environment: testImageEnvironment(fixture, network),
                    ),
                  ),
                  const SizedBox(height: 2000),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  testWidgets('a long strip keeps its own resolution, collapsed and expanded', (
    tester,
  ) async {
    await pumpImage(
      tester,
      bytes: _linedPng(300, 9000),
      width: 300,
      height: 9000,
    );
    expect(find.text('展开长图'), findsOneWidget);
    expect(await lineEdges(tester), 60);

    await tester.tap(find.text('展开长图'));
    await tester.pumpAndSettle();
    scroll.jumpTo(6000);
    await settle(tester);
    expect(await lineEdges(tester), 60);

    // Only strips near the viewport stay in memory.
    final state = tester.state<TallImageDetailState>(
      find.byType(TallImageDetail),
    );
    expect(state.loadedRows.length, lessThan(5));
    expect(state.loadedRows, isNot(contains(0)));

    // Scrolled away entirely, the strips are released.
    scroll.jumpTo(9900);
    await settle(tester);
    expect(state.loadedRows, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a transparent strip hides the blurry overview below it', (
    tester,
  ) async {
    await pumpImage(
      tester,
      bytes: _clearLinedPng(300, 9000),
      width: 300,
      height: 9000,
    );
    final lightest = (await tester.runAsync(() async {
      final boundary =
          capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final data = (await image.toByteData())!;
      final width = image.width;
      image.dispose();
      return [
        for (var y = 60; y < 180; y++) data.getUint8((y * width + 60) * 4),
      ].reduce((a, b) => a > b ? a : b);
    }))!;
    final paper = DejavuThemeTokens.xuanPaper.bgSubtle;
    expect(lightest, closeTo((paper.r * 255).round(), 1));
    expect(await lineEdges(tester), 60);
  });

  testWidgets('a strip that failed is tried again on the next visit', (
    tester,
  ) async {
    await pumpImage(
      tester,
      bytes: _linedPng(300, 9000),
      width: 300,
      height: 9000,
    );
    final state = tester.state<TallImageDetailState>(
      find.byType(TallImageDetail),
    );
    final file = state.widget.image.file;
    final bytes = file.readAsBytesSync();
    scroll.jumpTo(1500);
    await settle(tester);
    expect(state.loadedRows, isEmpty);

    // The same length, or the store would notice and download it again.
    file.writeAsBytesSync(Uint8List(bytes.length));
    scroll.jumpTo(0);
    await settle(tester);
    expect(state.loadedRows, isEmpty);

    scroll.jumpTo(1500);
    await settle(tester);
    file.writeAsBytesSync(bytes);
    scroll.jumpTo(0);
    await settle(tester);
    expect(state.loadedRows, contains(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the gallery keeps the shape of a picture beyond one texture', (
    tester,
  ) async {
    await pumpImage(
      tester,
      bytes: _linedPng(300, 9000),
      width: 300,
      height: 9000,
    );
    await tester.runAsync(() async {
      final cached = fixture.store.bestCached(
        const ForumImageSource('https://cdn.test/strip.png'),
      )!;
      await warmPhoto(fixture.store.provider(cached, height: 4096));
    });
    unawaited(
      ImageGalleryPage.open(
        capture.currentContext!,
        items: const [
          GalleryImageItem(url: 'https://cdn.test/strip.png', heroTag: 'other'),
        ],
        store: fixture.store,
      ),
    );
    await settleImageFrames(tester);
    await tester.pumpAndSettle();
    final gallery = find.byType(ImageGalleryPage);
    final raw = tester.widget<ExtendedRawImage>(
      find.descendant(of: gallery, matching: find.byType(ExtendedRawImage)),
    );
    expect(raw.image!.height, 4096);
    expect(raw.image!.height / raw.image!.width, closeTo(30, .3));
    final detail = find.descendant(
      of: gallery,
      matching: find.byType(TallImageDetail),
    );
    expect(detail, findsNothing);

    await tester.tapAt(const Offset(200, 350));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(const Offset(200, 350));
    await tester.pumpAndSettle();
    expect(detail, findsOneWidget);
    final state = tester.state<TallImageDetailState>(detail);
    for (var i = 0; i < 20; i++) {
      await settleImageFrames(tester);
      if (state.settled && state.loadedRows.isNotEmpty) break;
    }
    expect(state.loadedRows, contains(4096));
    expect(state.loadedRows.length, lessThan(5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a moderately long picture needs no strips', (tester) async {
    await pumpImage(
      tester,
      bytes: _linedPng(300, 1500),
      width: 300,
      height: 1500,
    );
    expect(find.byType(TallImageDetail), findsNothing);
    expect(await lineEdges(tester), 60);
  });

  test('sampling never drops below the pixels the slot can show', () {
    int? sample(int width, num target, {int height = 60000}) =>
        ForumImageRegions.sampleFor(
          CachedForumImage(
            File('x'),
            1,
            ForumImageInfo((width: width, height: height), 'jpg', false),
          ),
          target,
        );
    expect(sample(1080, 1080), 1);
    expect(sample(1080, 2048), 1);
    expect(sample(2100, 1088), 1);
    expect(sample(2176, 1088), 2);
    expect(sample(5000, 1088), 4);
    expect(sample(1080, 1080, height: 4000), isNull);
  });

  testWidgets('regions hold exactly the requested rows', (tester) async {
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('dejavu-region-');
      try {
        final file = File('${dir.path}/rows.image');
        await file.writeAsBytes(_rowPng(40, 256));
        final cached = CachedForumImage(
          file,
          await file.length(),
          const ForumImageInfo((width: 40, height: 256), 'png', false),
        );
        for (final sample in [1, 2]) {
          final region = await ForumImageRegions(
            cached,
          ).decode(128, 192, sample: sample);
          expect((region.width, region.height), (40 ~/ sample, 64 ~/ sample));
          final data = (await region.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          expect(data.getUint8(0), closeTo(128, 2));
          expect(data.getUint8(data.lengthInBytes - 4), closeTo(191, 2));
          region.dispose();
        }
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });
}
