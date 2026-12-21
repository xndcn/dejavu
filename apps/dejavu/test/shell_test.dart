import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dejavu/core/adaptive_shell.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/app_update/app_update.dart';
import 'package:dejavu/features/profile/inbox_controller.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/update_fixture.dart';

class _StubAdapter implements ForumAdapter {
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
  }) => throw UnimplementedError();
  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) => throw UnimplementedError();
  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

Future<AppDependencies> _makeDeps(Directory tmpDir) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();
  final db = DejavuDatabase(NativeDatabase.memory());
  final adapter = _StubAdapter();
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
  return AppDependencies(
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
    avatarCache: AvatarDiskCache(tmpDir),
    prefs: prefs,
    secretStore: MemorySecretStore(),
    supportDirPath: tmpDir.path,
  );
}

void main() {
  test(
    'AvatarDiskCache caches bytes atomically and DiscuzIsolateReparser reparses raw HTML',
    () async {
      final tmp = Directory.systemTemp.createTempSync('dejavu_avatar_test_');
      try {
        var fetches = 0;
        final cache = AvatarDiskCache(
          tmp,
          maxTotalBytes: 4,
          fetcher: (uri) async {
            fetches++;
            return Uint8List.fromList(<int>[1, 2, 3, 4]);
          },
        );
        final uri = Uri.parse('https://www.4d4y.com/avatar.jpg');
        final first = await cache.load('100', uri);
        final second = await cache.load('100', uri);
        expect(first, <int>[1, 2, 3, 4]);
        expect(second, <int>[1, 2, 3, 4]);
        expect(fetches, 1);

        final old = File('${tmp.path}/100.jpg');
        await old.setLastModified(DateTime.utc(2000));
        final recent = File('${tmp.path}/200.jpg');
        await recent.writeAsBytes([5, 6, 7, 8]);
        final partial = File('${tmp.path}/300.jpg.download');
        await partial.writeAsBytes([9]);
        final trim = cache.enforceCap();
        expect(identical(trim, cache.enforceCap()), isTrue);
        await trim;
        expect(await old.exists(), isFalse);
        expect(await recent.exists(), isTrue);
        expect(await partial.exists(), isTrue);

        const reparser = DiscuzIsolateReparser(useIsolate: false);
        final reparsed = await reparser.reparse(
          '<td id="postmessage_1">Hello</td>',
        );
        expect(reparsed.content.plainText(), 'Hello');
        expect(reparsed.contentHash, isNotEmpty);
      } finally {
        tmp.deleteSync(recursive: true);
      }
    },
  );

  testWidgets(
    'AdaptiveWorkspaceShell switches cleanly between Compact Mobile and Expanded Desktop 3-Pane',
    (tester) async {
      final tmp = Directory.systemTemp.createTempSync('dejavu_shell_test_');
      final deps = await _makeDeps(tmp);
      addTearDown(() async {
        deps.scheduler.close();
        await deps.database.close();
        tmp.deleteSync(recursive: true);
      });

      var feedBuilds = 0;
      Widget wrap(Size size) {
        return ProviderScope(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: deps.prefs,
                initialSecretStore: deps.secretStore,
                supportDirPath: deps.supportDirPath,
              ),
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              final settings = ref.watch(appSettingsProvider);
              final tokens =
                  settings.themePreference == DejavuThemePreference.xuanQi
                  ? DejavuThemeTokens.xuanQi
                  : DejavuThemeTokens.xuanPaper;
              return MediaQuery(
                data: MediaQueryData(size: size),
                child: MaterialApp(
                  theme: DejavuThemeFactory.materialTheme(tokens),
                  home: FTheme(
                    data: DejavuThemeFactory.foruiTheme(
                      tokens,
                      isTouch: size.width < 760,
                    ),
                    child: AdaptiveWorkspaceShell(
                      enableWindowControls: false,
                      feedBuilder: (_, isWide) {
                        feedBuilds++;
                        return Text(isWide ? 'FEED_WIDE' : 'FEED_MOBILE');
                      },
                      readerBuilder: (_, sel) => Text('READER:${sel.threadId}'),
                      aiSidePaneBuilder: (_, sel) =>
                          Text('AI_PANE:${sel.threadId}'),
                      intelligenceHubBuilder: (_) =>
                          const Text('INTELLIGENCE_HUB'),
                      settingsBuilder: (_) => const Text('SETTINGS_VIEW'),
                      onOpenCommandPalette: () {},
                      onMobileOpenThread: (_) {},
                    ),
                  ),
                ),
              );
            },
          ),
        );
      }

      // 1) Compact Mobile (< 760px)
      await tester.binding.setSurfaceSize(const Size(412, 840));
      await tester.pumpWidget(wrap(const Size(412, 840)));
      await tester.pumpAndSettle();
      expect(find.text('FEED_MOBILE'), findsOneWidget);
      expect(find.text('情报'), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.text('FEED_MOBILE')),
      );
      final inbox = container.read(inboxProvider);
      inbox.unread.add('1');
      inbox.touch();
      final updates = container.read(appUpdateProvider);
      await deps.prefs.setString(
        'appUpdateCachedReleaseJson',
        jsonEncode(updateJson(tag: newerTag)),
      );
      final mobileBadge = find.byKey(const Key('mobile_nav_update_badge'));
      expect(mobileBadge, findsNothing);
      await updates.initialize();
      await tester.pumpAndSettle();
      void expectBadges(String placement) {
        final arrow = find.byKey(Key('${placement}_update_badge'));
        final dot = find.byKey(Key('${placement}_me_dot'));
        expect(tester.getSize(arrow), const Size.square(13));
        expect(
          tester
              .widget<Icon>(
                find.descendant(
                  of: arrow,
                  matching: find.byIcon(FLucideIcons.arrowUp),
                ),
              )
              .size,
          8.5,
        );
        expect(tester.getRect(dot).right, lessThan(tester.getRect(arrow).left));
        expect(find.bySemanticsLabel(RegExp('发现新版本 $newerTag')), findsWidgets);
        expect(find.bySemanticsLabel(RegExp('有未读提醒')), findsWidgets);
      }

      expectBadges('mobile_nav');
      final label = find.text('我的');
      final avatar = find.byIcon(FLucideIcons.user);
      final bounds = tester.getRect(mobileBadge);
      expect(bounds.topRight, tester.getTopRight(avatar) + const Offset(5, -5));
      expect(bounds.right, lessThan(tester.getTopLeft(label).dx));
      final navTarget = find
          .ancestor(of: label, matching: find.byType(InkWell))
          .first;
      expect(tester.getRect(navTarget).contains(bounds.topRight), isTrue);
      await updates.skip();
      await tester.pumpAndSettle();
      expect(mobileBadge, findsNothing);
      expect(find.byKey(const Key('mobile_nav_me_dot')), findsOneWidget);
      await updates.reveal();
      await tester.pumpAndSettle();
      final buildsBeforeScroll = feedBuilds;
      for (final hidden in [true, false]) {
        container.read(mobileChromeHiddenProvider.notifier).set(hidden);
        await tester.pumpAndSettle();
        expect(
          find.text('情报').hitTestable(),
          hidden ? findsNothing : findsOneWidget,
        );
        expect(feedBuilds, buildsBeforeScroll);
      }
      await tester.tap(find.text('情报'));
      await tester.pumpAndSettle();
      expect(find.text('INTELLIGENCE_HUB'), findsOneWidget);
      await tester.tap(find.text('版块'));
      await tester.pumpAndSettle();
      expect(find.text('FEED_MOBILE'), findsOneWidget);

      // 2) Expanded Desktop (>= 1200px) shows TitleBar + Master Feed + Idle Editorial Cover
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      await tester.pumpWidget(wrap(const Size(1440, 900)));
      await tester.pumpAndSettle();
      expect(find.text('FEED_WIDE'), findsOneWidget);
      expect(find.text('DÉJÀ VU'), findsWidgets);
      expect(find.text('进入情报中心'), findsOneWidget);

      expectBadges('desktop_rail');
      expect(find.byTooltip('我的档案与偏好设置 · 发现新版本 $newerTag'), findsOneWidget);
      await updates.skip();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('desktop_rail_update_badge')), findsNothing);
      final initialBuilds = feedBuilds;
      for (var step = 1; step <= 20; step++) {
        await tester.binding.setSurfaceSize(Size(1440 - step * 4, 900));
        await tester.pump();
      }
      expect(
        feedBuilds - initialBuilds,
        0,
        reason: 'Resize rebuilt the feed within the expanded layout',
      );

      // Pointer updates can arrive together between frames. Only commit on release.
      final feed = find.text('FEED_WIDE');
      final originalWidth = tester.getSize(feed).width;
      final divider = tester.getTopRight(feed) + const Offset(3, 30);
      final drag = await tester.startGesture(divider);
      await drag.moveBy(const Offset(20, 0));
      await tester.pump();
      final firstWidth = tester.getSize(feed).width;
      await drag.moveBy(const Offset(8, 0));
      await drag.moveBy(const Offset(12, 0));
      await tester.pump();
      expect(tester.getSize(feed).width, firstWidth + 20);
      expect(deps.prefs.getDouble('masterPaneWidth'), isNull);
      final committed = tester.getSize(feed).width;
      await drag.up();
      await tester.pumpAndSettle();
      expect(deps.prefs.getDouble('masterPaneWidth'), committed);
      expect(deps.prefs.getDouble('aiPaneWidth'), isNull);
      expect(committed, greaterThan(originalWidth));

      // 3) Minimum Desktop size (800x540) renders cleanly with zero RenderFlex overflow
      await tester.binding.setSurfaceSize(const Size(800, 540));
      await tester.pumpWidget(wrap(const Size(800, 540)));
      await tester.pumpAndSettle();
      expect(find.text('FEED_WIDE'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.binding.setSurfaceSize(null);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'showEditorialAdaptiveSheet renders elevated Dialog on desktop and BottomSheet on mobile',
    (tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1.0;

      // Desktop (>= 760px) -> Dialog
      tester.view.physicalSize = const Size(1200, 800);
      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () {
                  showEditorialAdaptiveSheet<void>(
                    context: context,
                    builder: (_, isDialog) => EditorialSheetContainer(
                      isDialog: isDialog,
                      title: '排印测试',
                      child: Text(isDialog ? 'DIALOG_MODE' : 'SHEET_MODE'),
                    ),
                  );
                },
                child: const Text('OPEN_ADAPTIVE'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('OPEN_ADAPTIVE'));
      await tester.pumpAndSettle();
      expect(find.text('DIALOG_MODE'), findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);
      Navigator.of(tester.element(find.text('DIALOG_MODE'))).pop();
      await tester.pumpAndSettle();

      // Mobile (< 760px) -> BottomSheet
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey<String>('mobile_adaptive_app'),
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () {
                  showEditorialAdaptiveSheet<void>(
                    context: context,
                    builder: (_, isDialog) => EditorialSheetContainer(
                      isDialog: isDialog,
                      title: '排印测试',
                      child: Text(isDialog ? 'DIALOG_MODE' : 'SHEET_MODE'),
                    ),
                  );
                },
                child: const Text('OPEN_ADAPTIVE'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('OPEN_ADAPTIVE'));
      await tester.pumpAndSettle();
      expect(find.text('SHEET_MODE'), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
    },
  );
}
