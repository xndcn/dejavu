// Opt-in walk of the first-run guide inside the complete app, with a library of
// about 9,000 floors and the real model downloads; see [SnapshotApp] for what
// SEMANTIC_APP_PORT serves. Leave SEMANTIC_APP_LOCAL_MODEL off.
import 'dart:io';

import 'package:dejavu/core/device_guide.dart';
import 'package:dejavu/core/ocr_service.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/semantic_service.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/snapshot_app.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'first-run guide in the complete app',
    skip: semanticAppPort == 0,
    (tester) async {
      final app = await SnapshotApp.prepare(tester, guide: true);
      final SnapshotApp(
        :launch,
        :key,
        :shown,
        :settle,
        :snap,
        :until,
        :tap,
        :service,
        :me,
        :boards,
      ) = app;
      final prefs = app.deps.prefs;
      final sheet = find.byType(EditorialSheetContainer);
      OcrService ocr() => app.container.read(ocrServiceProvider);

      /// Starts the app again as a reader who has seen [seen].
      Future<void> restart({required Set<String> seen}) async {
        for (final name in ['ocr', 'semantic']) {
          for (final entry in [
            '$name.guidePromptSeen',
            '$name.enabled',
            '$name.choice',
          ]) {
            await prefs.remove(entry);
          }
          if (seen.contains(name)) {
            await prefs.setBool('$name.guidePromptSeen', true);
          }
        }
        await launch();
        await until(() => shown(boards), 'launch');
        await until(() => ocr().ready && service().ready, 'services');
        await settle(1200);
        expect(sheet, findsNothing, reason: '不在「我的」页就不弹');
      }

      Future<void> openGuide() async {
        await tap(me, 'me');
        await until(() => shown(key('on_device_guide_start')), 'guide');
        await settle();
      }

      // An upgrade that already settled image OCR.
      await restart(seen: {'ocr'});
      expect(app.container.read(deviceGuideProvider).value, (
        ocr: false,
        semantic: true,
      ));
      await snap('01-upgrade-dot');
      await openGuide();
      expect(key('on_device_guide_option_ocr'), findsNothing);
      expect(find.textContaining('约 9,200 层楼'), findsOneWidget);
      await until(
        () => tester
            .widget<EditorialSegmentedControl<bool>>(
              key('on_device_guide_semantic_mode'),
            )
            .selected,
        'similar',
      );
      await settle(600);
      await snap('02-upgrade-guide');
      await tap(key('on_device_guide_later'), 'later');
      await tap(boards, 'boards');
      await tap(me, 'me-again');
      await settle(1200);
      expect(sheet, findsNothing, reason: '「稍后」之后不再自动弹出');

      // Neither seen. The confirmation is answered while reading a thread.
      await restart(seen: const {});
      await openGuide();
      expect(find.textContaining('约 9,200 层楼'), findsOneWidget);
      await snap('03-both-guide');
      await tap(key('on_device_guide_option_ocr'), 'without-ocr');
      await tap(key('on_device_guide_start'), 'start-semantic');
      await until(() => service().downloading, 'downloading');
      await tap(boards, 'boards-toast');
      final thread = await app.deps.database
          .customSelect('SELECT thread_id FROM post_cache LIMIT 1')
          .getSingle();
      app.container.read(forumLinkNavigationHandleProvider).openThread!(
        ThreadSelection(
          threadId: thread.read<String>('thread_id'),
          locator: const PageNumber(1),
        ),
      );
      await until(
        () => find.byType(ThreadReaderPane).evaluate().isNotEmpty,
        'reader',
      );
      await settle();
      await tap(find.text('查看进度'), 'progress-from-reader');
      await until(() => shown(key('device_hub')), 'hub-from-reader');
      expect(ocr().downloading, isNull);
      await snap('04-hub-from-reader');
      service().cancelDownload();
      await until(() => !service().downloading, 'cancelled');
      await settle();
      await snap('05-cancelled');

      // Both, downloaded for real.
      await service().remove();
      app.container
          .read(meWorkspaceSectionProvider.notifier)
          .set(MeWorkspaceSection.overview);
      await restart(seen: const {});
      await openGuide();
      final clock = Stopwatch()..start();
      await tap(key('on_device_guide_start'), 'start-both');
      await until(() => shown(find.text('查看进度')), 'toast');
      await tap(find.text('查看进度'), 'progress');
      await until(() => shown(key('device_hub')), 'hub');
      await snap('06-hub-downloading');
      await until(
        () => service().enabled || service().error != null,
        'semantic-model',
        seconds: 300,
      );
      expect(service().error, isNull);
      debugPrint('APP WALK semantic after ${clock.elapsed.inSeconds}s');
      await until(
        () => ocr().enabled && ocr().downloading == null,
        'ocr-models',
        seconds: 300,
      );
      debugPrint('APP WALK ocr after ${clock.elapsed.inSeconds}s');
      await until(() => service().total > 0, 'indexing', seconds: 60);
      await settle();
      await snap('07-hub-enabled');
      await service().setPaused(true);
      expect(service().phase, SemanticPhase.paused);
      expect(tester.takeException(), isNull);
      debugPrint('APP WALK platform ${Platform.operatingSystem}');
    },
    timeout: const Timeout(Duration(minutes: 14)),
  );
}
