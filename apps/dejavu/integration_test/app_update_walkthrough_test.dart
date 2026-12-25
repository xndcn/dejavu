import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/app_update/app_update.dart';
import 'package:dejavu/core/app_update/platform.dart';
import 'package:dejavu/core/app_update/update_service.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/profile/inbox_controller.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support/update_fixture.dart';

class _Forum implements InboxForumAdapter {
  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => {};
  @override
  Stream<SessionState> get sessionChanges => const Stream.empty();
  @override
  Future<Session> restoreSession() async => Session(
    siteId: siteId,
    userId: '1',
    username: '读者',
    restoredAt: DateTime.now(),
  );
  @override
  Future<List<Board>> fetchBoards() async => [];
  @override
  Uri? avatarUri(String userId) => null;
  @override
  InboxHint get latestInboxHint =>
      (owner: '1', messages: 0, replies: 1, systems: 0);
  @override
  Stream<InboxHint> get inboxHints => const Stream.empty();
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
    mode: mode,
    threads: [],
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('workspace to release, no network or real profile', (
    tester,
  ) async {
    const captureDir = String.fromEnvironment('UPDATE_CAPTURE');
    final android = Platform.isAndroid;
    final root = await Directory.systemTemp.createTemp('update-walk-');
    final db = DejavuDatabase(NativeDatabase.memory());
    final scheduler = RequestScheduler();
    final forum = _Forum();
    final repo = ForumRepository(adapter: forum, db: db, scheduler: scheduler);
    SharedPreferences.setMockInitialValues({
      'themePreference': android ? 'xuanQi' : 'xuanPaper',
      'session_user_id': '1',
      'session_username': '读者',
      'session_site_id': '4d4y',
      'dejavu.ai.notif_permission_requested': true,
    });
    final prefs = await SharedPreferences.getInstance();
    final deps = AppDependencies(
      adapter: forum,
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
      avatarCache: AvatarDiskCache(root),
      prefs: prefs,
      secretStore: MemorySecretStore(),
      supportDirPath: root.path,
    );
    addTearDown(() async {
      scheduler.close();
      deps.disposeImages();
      await db.close();
      await root.delete(recursive: true);
    });
    final http = ReleaseHttp();
    http.data['body'] =
        '## 阅读与排版\n* 修复长帖返回时的楼层偏移。\n* 支持从 `GitHub Releases` 检查更新。\n* 优化窄屏下的阅读排版。';
    final bytes = Uint8List(2800000);
    http.data['assets'] = [
      {
        'name': apkName,
        'size': bytes.length,
        'digest': 'sha256:${sha256.convert(bytes)}',
      },
    ];
    final installer = TestInstaller();
    // Only enabled on a disposable emulator with a separately staged, same-key
    // debug APK. Ordinary integration runs never ask the OS to install a file.
    const stagedHash = String.fromEnvironment('UPDATE_TEST_APK_SHA256');
    final native = android && stagedHash.isNotEmpty;
    if (android) {
      final abis = await const UpdatePlatform().getSupportedAbis();
      expect(abis, isNotEmpty);
      debugPrint('UPDATE ABI $abis');
    }
    final update = AppUpdate(
      prefs: prefs,
      service: UpdateService(
        dio: Dio()..httpClientAdapter = http,
        cacheDir: native ? getApplicationCacheDirectory : () async => root,
        currentVersion: '1.0.0',
      ),
      platform: native
          ? const UpdatePlatform()
          : android
          ? installer
          : null,
    );
    final capture = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appUpdateProvider.overrideWith((_) => update),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
        child: RepaintBoundary(
          key: capture,
          child: const DejavuApp(
            initialLocation: '/',
            enableWindowControls: false,
            startUpdates: true,
          ),
        ),
      ),
    );
    final c = ProviderScope.containerOf(capture.currentContext!, listen: false);
    Finder key(String name) => find.byKey(Key(name));
    Future<void> waitFor(bool Function() ready, String name) async {
      for (var i = 0; i < 150; i++) {
        if (ready()) return;
        await tester.pump(const Duration(milliseconds: 100));
      }
      fail('Timeout $name: ${update.phase} ${update.error}');
    }

    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
    }

    Future<void> tap(Finder finder) async {
      await waitFor(() => finder.evaluate().isNotEmpty, finder.toString());
      if (finder.hitTestable().evaluate().isEmpty) {
        await tester.ensureVisible(finder.first);
        await settle();
      }
      await tester.tap(finder.hitTestable().first);
      await settle();
    }

    Future<void> snap(String name) async {
      await settle();
      debugPrint('UPDATE $name ${update.phase}');
      if (captureDir.isEmpty) return;
      final dir = android
          ? Directory(
              '${(await getApplicationSupportDirectory()).path}/update-shots',
            )
          : Directory(captureDir);
      await dir.create(recursive: true);
      final image =
          await (capture.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: android ? 2 : 1);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      await File(
        '${dir.path}/$name.png',
      ).writeAsBytes(png!.buffer.asUint8List());
    }

    await waitFor(
      () => update.badge != null && c.read(inboxProvider).total > 0,
      'idle check',
    );
    expect(http.requests, hasLength(1));
    await settle();
    final placement = android ? 'mobile_nav' : 'desktop_rail';
    final badge = key('${placement}_update_badge');
    expect(
      tester.getRect(key('${placement}_me_dot')).right,
      lessThan(tester.getRect(badge).left),
    );
    await tap(
      android ? find.text('我的') : find.byTooltip('我的档案与偏好设置 · 发现新版本 v1.1.0'),
    );
    await snap('01-dossier');
    await tap(key('update_capsule'));
    await snap('02-release');
    expect(find.text('本地存储'), findsOneWidget);
    expect(find.text('临时安装包缓存'), android ? findsOneWidget : findsNothing);
    await tap(find.text('展开完整说明 (3 项)'));
    await snap('03-expanded');
    await tap(find.text('收起说明'));
    await tap(find.text('忽略此版本'));
    expect(badge, findsNothing);
    await snap('04-skipped');
    await tap(find.text('查看 v1.1.0'));
    http.code = 304;
    await tap(find.text('检查更新'));
    await waitFor(() => !update.busy, '304');
    expect(http.requests.last.headers['If-None-Match'], '"abc"');
    expect(update.error, isNull);
    if (android) {
      final stream = StreamController<Uint8List>();
      http.stream = stream.stream;
      stream.add(Uint8List.sublistView(bytes, 0, 1400000));
      await tap(find.textContaining('下载并安装'));
      await waitFor(() => update.fraction == .5, 'progress');
      await snap('05-downloading');
      await tap(find.text('取消下载'));
      await stream.close();
      await waitFor(() => !update.busy, 'cancel');
      expect(await update.service.inspectUpdateCacheBytes(), 0);
      http.stream = null;
      http.bytes = bytes..[0] = 1;
      await tap(find.textContaining('下载并安装'));
      await waitFor(
        () => update.phase == UpdatePhase.verifyFailed,
        'hash mismatch',
      );
      await snap('06-rejected');
      expect(await update.service.inspectUpdateCacheBytes(), 0);
      if (native) {
        final source = File(
          '${(await getApplicationSupportDirectory()).path}/staged.apk',
        );
        expect(
          (await sha256.bind(source.openRead()).single).toString(),
          stagedHash,
        );
        http.data['assets'] = [
          {
            'name': apkName,
            'size': await source.length(),
            'digest': 'sha256:$stagedHash',
          },
        ];
        http.code = 200;
        await tap(find.text('检查更新'));
        await waitFor(() => !update.busy, 'staged update');
        http.stream = source.openRead().map(Uint8List.fromList);
        await tap(find.textContaining('下载并安装'));
        for (var i = 0; i < 900 && update.busy; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await snap('07-permission');
        expect(
          update.phase,
          UpdatePhase.permissionRequired,
          reason: update.error,
        );
        await tap(find.text('前往系统设置授权'));
        // Grant in Android settings, return, and cancel the first confirmation.
        for (var i = 0; i < 1800 && update.phase != UpdatePhase.ready; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(update.phase, UpdatePhase.ready, reason: update.error);
        expect(update.error, isNull);
        expect(
          http.requests.where((r) => r.uri.path.endsWith('.apk')),
          hasLength(3),
        );
        await snap('08-ready');
        // Exercise the OS bridge separately with bytes that no longer match.
        final altered = File(
          '${(await getApplicationCacheDirectory()).path}/updates/changed.apk',
        );
        await altered.writeAsBytes([1, 2, 3, 4]);
        try {
          expect(
            await const UpdatePlatform().installApk(altered.path, stagedHash),
            'verifyFailed',
          );
          debugPrint('UPDATE native rejected mismatched bytes');
        } finally {
          await altered.delete();
        }
        await tap(find.text('立即安装 v1.1.0'));
        // On success Android replaces this process. Check versionCode and
        // private data externally. Cancelling again finishes in-process.
        for (var i = 0; i < 1200 && update.busy; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(update.phase, anyOf(UpdatePhase.ready, UpdatePhase.latest));
        expect(update.error, isNull);
        return;
      }
      http.bytes = bytes..[0] = 0;
      await tap(find.text('重新下载'));
      await waitFor(
        () => update.phase == UpdatePhase.permissionRequired,
        'permission',
      );
      await snap('07-permission');
      await tap(find.text('前往系统设置授权'));
      installer.allowed = true;
      await update.onResume();
      expect(installer.installs, hasLength(1));
      await snap('08-ready');
      await tap(find.text('清理'));
      await waitFor(() => update.cacheBytes == 0, 'cleanup');
      expect(update.phase, UpdatePhase.available);
    } else {
      expect(find.textContaining('下载并安装'), findsNothing);
      if (captureDir.isNotEmpty) {
        await tap(find.text('复制链接'));
        expect(
          (await Clipboard.getData(Clipboard.kTextPlain))?.text,
          update.release!.htmlUrl.toString(),
        );
      }
    }
    http.code = 200;
    http.data = updateJson(tag: 'v1.0.0');
    await tap(find.text('检查更新'));
    await waitFor(() => update.phase == UpdatePhase.latest, 'latest');
    await snap('09-current');
    expect(key('update_capsule'), findsNothing);
    expect(badge, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
