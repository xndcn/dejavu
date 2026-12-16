import 'dart:io';
import 'dart:typed_data';

import 'package:dejavu/core/providers.dart';
import 'package:dejavu/features/profile/inbox_page.dart';
import 'package:dejavu/features/profile/inbox_controller.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:dio/dio.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

class _FixtureHttp implements HttpClientAdapter {
  int count = 0;
  final files = [
    'prompt-home-reply',
    'notice-threads-new',
    'notice-threads-read',
    'notice-threads-empty',
  ];
  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    final name = files[count++];
    return ResponseBody.fromBytes(
      File(
        '../../packages/discuz7_adapter/test/fixtures/d-$name.html',
      ).readAsBytesSync(),
      200,
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  for (final width in [320.0, 1100.0]) {
    testWidgets('GBK through local history and actual inbox, width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final http = _FixtureHttp();
      final adapter = Discuz7Adapter(
        useIsolate: false,
        httpClientFactory: (jar, base) =>
            createDefaultDiscuzDio(jar, base)..httpClientAdapter = http,
      );
      final db = DejavuDatabase(NativeDatabase.memory());
      final scheduler = RequestScheduler(
        minSpacing: Duration.zero,
        maxSpacing: Duration.zero,
      );
      final repo = ForumRepository(
        adapter: adapter,
        db: db,
        scheduler: scheduler,
      );
      await tester.runAsync(adapter.restoreSession);
      final state = InboxState(repo, ComposeDraftStore(db), '1');
      ThreadSelection? selection;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [inboxProvider.overrideWith((ref) => state)],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(width == 320 ? 1.5 : 1)),
              child: child!,
            ),
            home: Scaffold(
              body: InboxPageView(openThread: (t) => selection = t),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(state.failed, isEmpty);
      expect(state.replies, 1);
      expect(http.count, 2);
      for (int i = 0; i < 3; i++) {
        if (i > 0) {
          await tester.tap(find.byTooltip('刷新提醒'));
          await tester.pumpAndSettle();
        }
        expect(state.failed, isEmpty);
        expect(
          find.text('周末带一台小相机去散步'),
          width < 724 ? findsOneWidget : findsNWidgets(2),
        );
        expect(find.text('river'), findsWidgets);
        expect(find.textContaining('取消提醒'), findsNothing);
        expect(state.noticeGroups.single.total, 1);
        expect(state.replies, 1);
        expect(find.text('1 未读'), findsOneWidget);
      }
      await tester.tap(
        find.byKey(ValueKey(width < 724 ? 'reply-topic-42' : 'reply-p:42:501')),
      );
      expect(selection?.threadId, '42');
      expect(selection?.locator, const ContainingPost('501'));
      expect(selection?.spotlightOnEnter, isTrue);
      expect(state.replies, 1);
      await state.threadDisplayed(selection!.threadId);
      await tester.pumpAndSettle();
      expect(state.replies, 0);
      expect(find.text('1 未读'), findsNothing);
      expect(
        find.text('周末带一台小相机去散步'),
        width < 724 ? findsOneWidget : findsNWidgets(2),
      );
      expect(http.count, 4);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        expect(
          (await repo.loadCachedThreadNotices('1')).items.single.postId,
          '501',
        );
        scheduler.close();
        await db.close();
        await adapter.close();
      });
    });
  }
}
