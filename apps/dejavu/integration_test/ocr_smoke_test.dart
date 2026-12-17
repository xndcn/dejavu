// Opt-in network + native packaging smoke test, independent of forum login.
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/ocr_service.dart';
import 'package:dejavu/features/gallery/image_gallery_page.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:drift/native.dart';
import 'package:forum_store/forum_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support/image_fixtures.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Install verified models, recognize sample offline and select in gallery',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final temp = await Directory.systemTemp.createTemp('dejavu-ocr-');
      addTearDown(() => temp.delete(recursive: true));
      final db = DejavuDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final service = OcrService(
        prefs,
        temp,
        archive: LocalImageTextStore(db, '4d4y'),
      );
      addTearDown(service.dispose);
      final sample = Uint8List.sublistView(
        await rootBundle.load('assets/images/ocr_sample.png'),
      );
      final fixture = await ImageStoreFixture.create();
      addTearDown(fixture.dispose);
      const item = GalleryImageItem(
        url: 'https://example.invalid/ocr.png',
        heroTag: 'ocr',
      );
      fixture.http.reply(item.url, sample);
      for (final model in OcrModel.values) {
        await service.activate(model);
        expect(service.error, isNull);
        expect(service.selected, model);
        final doc = await service.test(
          sample,
          onProgress: (_) {},
          cancelToken: LlmCancelToken(),
        );
        expect(doc.text, contains('图书馆的夜读计划'));
        expect(doc.text, contains('120'));
        expect(doc.text, contains('307'));
      }
      await tester.pumpWidget(
        ProviderScope(
          overrides: [ocrServiceProvider.overrideWithValue(service)],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => ImageGalleryPage.open(
                    context,
                    items: const [item],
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
      final watch = service.watch(item.url);
      for (
        var i = 0;
        i < 240 && watch.value.document == null && watch.value.error == null;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(watch.value.error, isNull);
      final doc = watch.value.document!;
      await tester.pumpAndSettle();
      expect(fixture.http.requests, hasLength(1));
      final box = doc.lines.firstWhere((l) => l.text.contains('图书馆的夜读计划')).rect;
      final screen = tester.getRect(find.byType(ImageGalleryPage));
      final scale = screen.width / doc.width < screen.height / doc.height
          ? screen.width / doc.width
          : screen.height / doc.height;
      final at =
          screen.center +
          (box.center - Offset(doc.width / 2, doc.height / 2)) * scale;
      await tester.longPressAt(at);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ocr_end')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('文字'));
      await tester.pumpAndSettle();
      expect(find.text(doc.text), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: !const bool.fromEnvironment('DEJAVU_LIVE_OCR'),
    timeout: const Timeout(Duration(minutes: 6)),
  );
}
