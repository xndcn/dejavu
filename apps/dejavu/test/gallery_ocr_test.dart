import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:dejavu/core/forum_image_store.dart';
import 'package:dejavu/core/ocr_service.dart';
import 'package:dejavu/features/gallery/image_gallery_page.dart';
import 'package:dejavu/features/gallery/image_progress.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'support/image_fixtures.dart';

const _items = [
  GalleryImageItem(url: 'https://example.invalid/1', heroTag: 'first'),
  GalleryImageItem(url: 'https://example.invalid/2', heroTag: 'second'),
];

const _doc = OcrDocument(
  width: 800,
  height: 600,
  lines: [
    OcrLine(
      original: '未完成',
      rect: Rect.fromLTRB(200, 180, 620, 220),
      edges: [200, 340, 480, 620],
    ),
    OcrLine(
      original: '2😀X',
      rect: Rect.fromLTRB(200, 240, 350, 280),
      edges: [200, 250, 300, 350],
    ),
  ],
);

class _Ocr extends ChangeNotifier implements OcrService {
  final states = <String, ValueNotifier<OcrState>>{};
  final reads = <String>[];
  @override
  bool enabled = true;
  @override
  bool get shouldShowGuidePrompt => false;
  @override
  OcrModel? selected = OcrModel.tiny;
  @override
  ValueNotifier<OcrState> watch(String url) =>
      states.putIfAbsent(url, () => ValueNotifier(const OcrState()));
  @override
  Future<OcrDocument?> recognize(
    String url,
    CachedForumImage image, {
    bool force = false,
    OcrOrigin? origin,
  }) async {
    reads.add(url);
    watch(url).value = const OcrState(progress: .4);
    return null;
  }

  @override
  Future<void> restore(String url) async {
    watch(url).value = OcrState(
      document: watch(url).value.document!.edit(null),
    );
  }

  void toggle(bool value) {
    enabled = value;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<ImageStoreFixture> _open(
  WidgetTester tester,
  _Ocr ocr, {
  int width = 800,
  int height = 600,
}) async {
  final fixture = (await tester.runAsync(() async {
    final f = await ImageStoreFixture.create();
    await f.store.ready;
    final bytes = await photoBytes(width, height);
    for (final item in _items) {
      f.http.reply(item.url, bytes);
      final file = await f.store.ensureFullImage(item.source);
      await warmPhoto(f.store.provider(file!));
    }
    return f;
  }))!;
  addTearDown(fixture.close);
  addTearDown(ocr.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [ocrServiceProvider.overrideWithValue(ocr)],
      child: MaterialApp(
        theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => ImageGalleryPage.open(
                context,
                items: _items,
                store: fixture.store,
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('打开'));
  await settleImageFrames(tester);
  await tester.pumpAndSettle();
  return fixture;
}

void main() {
  testWidgets(
    'Double tap zooms a tall width-fitted photo and dragging to the edge scrolls even with a large handle offset',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 890);
      addTearDown(tester.view.reset);
      final ocr = _Ocr();
      await _open(tester, ocr, width: 400, height: 870);
      ocr.watch(_items.first.url).value = const OcrState(
        document: OcrDocument(
          width: 400,
          height: 870,
          lines: [
            OcrLine(
              original: '文字',
              rect: Rect.fromLTRB(160, 415, 240, 455),
              edges: [160, 200, 240],
            ),
            OcrLine(
              original: '下一行',
              rect: Rect.fromLTRB(160, 600, 280, 640),
              edges: [160, 200, 240, 280],
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('适应宽'), findsNothing);
      const center = Offset(200, 445);
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 95));
      await tester.tapAt(center);
      await tester.pumpAndSettle();
      await tester.longPressAt(const Offset(170, 445));
      await tester.pumpAndSettle();
      final start = find.byKey(const Key('ocr_start'));
      final end = find.byKey(const Key('ocr_end'));
      final origin = tester.getCenter(start);
      expect(origin.dx, closeTo(112, 2));
      final drag = await tester.startGesture(tester.getCenter(end));
      await drag.moveTo(const Offset(200, 886));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await drag.up();
      await tester.pumpAndSettle();
      expect(tester.getCenter(start).dy, lessThan(origin.dy - 20));
      expect(tester.getCenter(end).dy, greaterThan(750));
      expect(ocr.reads, [_items.first.url]);
    },
  );

  testWidgets(
    'One-pixel mouse drag selects instead of paging. A second pointer cancels the long press deadline',
    (tester) async {
      final ocr = _Ocr();
      await _open(tester, ocr);
      ocr.watch(_items.first.url).value = const OcrState(document: _doc);
      await tester.pumpAndSettle();
      final mouse = await tester.startGesture(
        const Offset(325, 200),
        kind: PointerDeviceKind.mouse,
      );
      for (var i = 1; i <= 30; i++) {
        await mouse.moveTo(Offset(325 + i.toDouble(), 200));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await mouse.up();
      await mouse.removePointer();
      await tester.pumpAndSettle();
      final start = find.byKey(const Key('ocr_start')),
          end = find.byKey(const Key('ocr_end'));
      expect(start, findsOneWidget);
      final originalEnd = tester.getCenter(end);
      expect(originalEnd.dx, closeTo(480, 1));
      await tester.dragFrom(const Offset(620, 300), const Offset(0, 200));
      await tester.pumpAndSettle();
      expect(tester.getCenter(end), originalEnd);

      final a = await tester.startGesture(const Offset(300, 250));
      final b = await tester.startGesture(const Offset(500, 250));
      await tester.pump(const Duration(milliseconds: 620));
      expect(tester.getCenter(end), originalEnd);
      for (var i = 1; i <= 12; i++) {
        await a.moveTo(Offset(300 - 9.0 * i, 250));
        await b.moveTo(Offset(500 + 9.0 * i, 250));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await b.up();
      await a.up();
      await tester.pumpAndSettle();
      expect(tester.getCenter(end).dx, greaterThan(510));
      expect(ocr.reads, [_items.first.url]);
    },
  );
  testWidgets(
    'Correcting an icon prefix retains the original digit positions',
    (tester) async {
      final ocr = _Ocr();
      await _open(tester, ocr);
      ocr.watch(_items.first.url).value = const OcrState(
        document: OcrDocument(
          width: 800,
          height: 600,
          lines: [
            OcrLine(
              original: '2340',
              correction: '340',
              rect: Rect.fromLTRB(100, 190, 300, 210),
              edges: [100, 150, 200, 250, 300],
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.longPressAt(const Offset(115, 200));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ocr_start')), findsNothing);
      await tester.longPressAt(const Offset(193, 200));
      await tester.pumpAndSettle();
      expect(tester.getCenter(find.byKey(const Key('ocr_start'))).dx, 150);
      expect(tester.getCenter(find.byKey(const Key('ocr_end'))).dx, 200);
    },
  );

  testWidgets(
    'opening a preview does not notify the reader during route build',
    (tester) async {
      const item = GalleryImageItem(
        url: 'https://forum.test/original.png',
        thumbUrl: 'https://forum.test/preview.png',
        heroTag: 'preview',
      );
      final fixture = (await tester.runAsync(() async {
        final f = await ImageStoreFixture.create();
        f.http.reply(item.thumbUrl!, await photoBytes(80, 60));
        await f.store.ensureThumbnail(item.source);
        f.http.reply(item.url, await photoBytes(320, 240), pauseAfter: 8);
        return f;
      }))!;
      addTearDown(fixture.close);
      final transfer = fixture.store.watch(item.url);
      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: transfer,
              builder: (context, state, _) => GestureDetector(
                onTap: () => ImageGalleryPage.open(
                  context,
                  items: const [item],
                  store: fixture.store,
                ),
                child: Text(state.phase.name),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('idle'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      expect(transfer.value.pending, isTrue);
      expect(find.byType(ImageGalleryPage), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      fixture.store.cancel(item.url);
    },
  );

  testWidgets('A partial original and a decoded thumbnail never start OCR', (
    tester,
  ) async {
    const item = GalleryImageItem(
      url: 'https://forum.test/original.png',
      heroTag: 'thumbnail',
      thumbUrl: 'https://forum.test/thumbnail.png',
    );
    final ocr = _Ocr();
    late ImageResponseFixture response;
    final fixture = (await tester.runAsync(() async {
      final f = await ImageStoreFixture.create();
      await f.store.ready;
      f.http.reply(item.thumbUrl!, await photoBytes(80, 60));
      final preview = await f.store.ensureThumbnail(item.source);
      await warmPhoto(f.store.previewProvider(preview!));
      final bytes = await photoBytes(800, 600);
      response = f.http.reply(item.url, bytes, pauseAfter: bytes.length ~/ 2);
      unawaited(f.store.ensureFullImage(item.source));
      await waitImageState(f.store, item.url, (s) => s.receivedBytes > 0);
      return f;
    }))!;
    addTearDown(fixture.close);
    addTearDown(ocr.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [ocrServiceProvider.overrideWithValue(ocr)],
        child: MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
          home: ImageGalleryPage(items: const [item], store: fixture.store),
        ),
      ),
    );
    await settleImageFrames(tester);
    await tester.pumpAndSettle();
    expect(ocr.reads, isEmpty);
    expect(
      tester
          .widget<ImageProgress>(find.byKey(const Key('gallery_progress_ring')))
          .fraction,
      closeTo(.5, .01),
    );
    await tester.runAsync(() async {
      response.release();
      final loaded = await waitImageState(
        fixture.store,
        item.url,
        (s) => s.image != null,
      );
      await warmPhoto(fixture.store.provider(loaded.image!));
    });
    await settleImageFrames(tester);
    await tester.pumpAndSettle();
    expect(ocr.reads, [item.url]);
    expect(fixture.http.requests, hasLength(2));
    expect(find.textContaining('识别文字 40%'), findsOneWidget);
  });
  testWidgets(
    'The current original hands the image indicator over to OCR, independently of AI',
    (tester) async {
      final ocr = _Ocr();
      final fixture = await _open(tester, ocr);
      final first = _items.first.url;
      expect(ocr.reads, [first]);
      expect(find.textContaining('识别文字 40%'), findsOneWidget);
      final ring = tester.widget<ImageProgress>(
        find.byKey(const Key('gallery_progress_ring')),
      );
      expect(ring.fraction, .4);
      expect(ring.complete, isFalse);
      await tester.tapAt(const Offset(400, 300));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      final progress = tester.widget<ImageProgress>(
        find.byKey(const Key('gallery_immersive_progress')),
      );
      expect(progress.animating, isTrue);
      expect(progress.fraction, .4);
      await tester.tapAt(const Offset(400, 300));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      ocr.watch(first).value = const OcrState(document: _doc);
      await tester.pumpAndSettle();
      await tester.tap(find.text('文字'));
      await tester.pumpAndSettle();
      expect(find.text(_doc.text), findsOneWidget);
      final fixed = _doc.edit({1: '已完成！'});
      ocr.watch(first).value = OcrState(document: fixed);
      await tester.pumpAndSettle();
      expect(find.text(fixed.text), findsOneWidget);
      await tester.tap(find.text('看原文'));
      await tester.pumpAndSettle();
      expect(find.text(_doc.text), findsOneWidget);
      await tester.tap(find.text('恢复原文'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认恢复'));
      await tester.pumpAndSettle();
      expect(ocr.watch(first).value.document!.corrected, isFalse);
      expect(find.text('看校对'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(ImageGalleryPage), findsOneWidget);
      expect(find.text(_doc.text), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(ocr.reads, [first, _items.last.url]);
      ocr.watch(_items.last.url).value = const OcrState(error: '识别错误');
      await tester.pumpAndSettle();
      await tester.tap(find.text('文字'));
      await tester.pumpAndSettle();
      expect(find.text('识别错误'), findsOneWidget);
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(ocr.reads, [first, _items.last.url, _items.last.url]);
      expect(fixture.http.requests, hasLength(2));
    },
  );

  testWidgets(
    'Only enabled and visible originals participate; drag across lines, copy, back and zoom',
    (tester) async {
      final ocr = _Ocr()..toggle(false);
      await _open(tester, ocr);
      expect(ocr.reads, isEmpty);
      expect(find.text('文字'), findsNothing);
      ocr.toggle(true);
      await tester.pumpAndSettle();
      expect(ocr.reads, [_items.first.url]);
      ocr.watch(_items.first.url).value = const OcrState(document: _doc);
      await tester.pumpAndSettle();
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied =
                (call.arguments as Map<Object?, Object?>)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.longPressAt(const Offset(270, 200));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ocr_end')), findsOneWidget);
      final drag = await tester.startGesture(
        tester.getCenter(find.byKey(const Key('ocr_end'))),
      );
      for (var i = 0; i < 10; i++) {
        await drag.moveBy(const Offset(-6.5, 6));
        await tester.pump();
      }
      await drag.up();
      await tester.pumpAndSettle();
      await tester.tap(find.text('复制'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(copied, '未完成2😀');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(ImageGalleryPage), findsOneWidget);
      expect(find.byKey(const Key('ocr_end')), findsNothing);
      final mouse = await tester.startGesture(
        const Offset(555, 200),
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveTo(const Offset(410, 200));
      await tester.pump();
      await mouse.moveTo(const Offset(275, 200));
      await mouse.up();
      await mouse.removePointer();
      await tester.pumpAndSettle();
      await tester.tap(find.text('复制'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(copied, '未完成');
      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      await tester.pumpAndSettle();
      expect(
        tester.getCenter(find.byKey(const Key('ocr_end'))).dx,
        closeTo(675, 2),
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(ImageGalleryPage), findsOneWidget);
      expect(find.text('图 1 / 2'), findsOneWidget);
      expect(ocr.reads, [_items.first.url]);
    },
  );
}
