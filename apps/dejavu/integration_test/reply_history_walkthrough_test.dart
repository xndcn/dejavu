import 'dart:io';
import 'dart:ui' as ui;

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/support/notice_fixture.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final dir = Directory(
    Platform.isAndroid
        ? '/sdcard/Download/dejavu_replies_${DateTime.now().microsecondsSinceEpoch}'
        : const String.fromEnvironment(
            'NOTICE_OUT',
            defaultValue: '/tmp/dejavu-notices',
          ),
  );
  for (final unread in [1, 100]) {
    testWidgets('reply overview, history and target ($unread unread)', (
      tester,
    ) async {
      final fixture = NoticeFixture(
        unread: unread,
        total: unread == 1 ? 101 : 100,
      );
      addTearDown(fixture.dispose);
      await fixture.seed();
      final capture = GlobalKey();
      Future<void> snap(String name) async {
        await tester.pumpAndSettle();
        if (!const bool.fromEnvironment('NOTICE_CAPTURE')) return;
        await dir.create(recursive: true);
        debugPrint('NOTICE_OUT=${dir.path}');
        final boundary =
            capture.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await boundary.toImage(
          pixelRatio: Platform.isAndroid ? 2 : 1,
        );
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        await File(
          '${dir.path}/$unread-$name.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
      }

      await tester.pumpWidget(
        fixture.build(
          capture: capture,
          tokens: unread == 1
              ? DejavuThemeTokens.xuanPaper
              : DejavuThemeTokens.songYan,
        ),
      );
      await snap('index');
      await tester.tap(
        find.text(unread == 1 ? '查看 100 条已读回复' : '查看全部 100 条未读'),
      );
      await snap('history');
      expect(fixture.box.replies, unread);
      await tester.tap(find.byTooltip('下一页'));
      await tester.pumpAndSettle();
      expect(find.text('2 / 5'), findsOneWidget);
      expect(fixture.requests, 1);
      await tester.tap(find.byTooltip('返回提醒'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('reply-p:42:501')));
      expect(fixture.selection?.locator, const ContainingPost('501'));
      expect(fixture.box.replies, unread);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
