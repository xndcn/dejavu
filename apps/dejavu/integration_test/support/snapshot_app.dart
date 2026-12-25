import 'dart:io';
import 'dart:ui' as ui;

import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/app_update/app_update.dart';
import 'package:dejavu/core/app_update/update_service.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/build_info.dart';
import 'package:dejavu/core/model_store.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/semantic/model.dart';
import 'package:dejavu/core/semantic_service.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dio/dio.dart'
    show CancelToken, Dio, DioException, InterceptorsWrapper;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../test/support/snapshot_library.dart';
import '../../tool/simulated_forum/simulated_forum.dart';

/// Serves snapshot.json.gz. With [semanticAppLocalModel] the same port also
/// has vocab.txt and model.onnx, otherwise the model comes from upstream.
const semanticAppPort = int.fromEnvironment('SEMANTIC_APP_PORT');
const semanticAppLocalModel = bool.fromEnvironment('SEMANTIC_APP_LOCAL_MODEL');
const _out = String.fromEnvironment('SEMANTIC_APP_OUT');

/// The simulated forum with a signed-in reader.
class SnapshotForum implements SearchForumAdapter, UserProfileAdapter {
  SnapshotForum(this._remote);
  final SimulatedRemote _remote;
  final opened = <(String, PageLocator)>[];

  @override
  String get siteId => _remote.siteId;
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => _remote.capabilities;
  @override
  Stream<SessionState> get sessionChanges => const Stream.empty();
  @override
  Future<Session> restoreSession() async => Session(
    siteId: siteId,
    userId: '1',
    username: '读者',
    restoredAt: DateTime.now().toUtc(),
  );
  @override
  Future<List<Board>> fetchBoards() async => const [];
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://example.invalid/$threadId');
  @override
  Future<void> close() async {}
  @override
  Future<ThreadListPage> fetchThreadList(
    String boardId, {
    int page = 1,
    ThreadListMode mode = ThreadListMode.latest,
    ThreadListTimeQuery? timeQuery,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) => _remote.fetchThreadList(boardId, page: page, mode: mode);
  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) {
    opened.add((threadId, at));
    return _remote.fetchThreadPage(threadId, at, cancellation: cancellation);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The complete app on the private snapshot: production service wiring, a
/// database file and about 9,000 floors. Real text stays on this machine, so
/// callers print only counts and timings.
class SnapshotApp {
  SnapshotApp._(this.tester, this.root, this.forum, this.deps, this._offline);

  final WidgetTester tester;
  final Directory root;
  final SnapshotForum forum;
  final AppDependencies deps;
  final Dio _offline;
  GlobalKey _capture = GlobalKey();
  late ProviderContainer container;

  /// Prepares the database. With [index] the feature starts switched on and
  /// that file, built earlier from the same snapshot, is served as well.
  /// The first-run guide would cover other walks, so it only comes with
  /// [guide].
  static Future<SnapshotApp> prepare(
    WidgetTester tester, {
    String? index,
    String? theme,
    bool guide = false,
  }) async {
    final root = await Directory.systemTemp.createTemp('semantic-app-');
    final http = Dio();
    final offline = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) =>
              handler.reject(DioException(requestOptions: options)),
        ),
      );
    Future<File> fetch(String name) async {
      final file = File('${root.path}/$name');
      await http.download('http://127.0.0.1:$semanticAppPort/$name', file.path);
      return file;
    }

    final snapshot = await ForumSnapshot.read(await fetch('snapshot.json.gz'));
    if (semanticAppLocalModel) {
      final client = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) => handler.next(
              options
                ..path =
                    'http://127.0.0.1:$semanticAppPort/${options.path.endsWith('.txt') ? 'vocab.txt' : 'model.onnx'}',
            ),
          ),
        );
      final models = ModelStore(
        Directory('${root.path}/semantic-v1'),
        client: client,
      );
      await models.install(semanticModel, CancelToken(), (_) {});
      models.close();
    }
    if (index != null) {
      await http.download(
        'http://127.0.0.1:$semanticAppPort/$index',
        '${root.path}/semantic-v1/index.sqlite',
      );
    }

    SharedPreferences.setMockInitialValues({
      'themePreference': theme ?? (Platform.isAndroid ? 'xuanQi' : 'xuanPaper'),
      if (index != null) 'semantic.enabled': true,
      'enabledRootBoardsBySite': '{"4d4y":["2"]}',
      'session_user_id': '1',
      'session_username': '读者',
      'session_site_id': '4d4y',
      'aiEnabled': false,
      if (!guide) ...{
        'ocr.guidePromptSeen': true,
        'semantic.guidePromptSeen': true,
      },
      'dejavu.ai.notif_permission_requested': true,
    });
    final prefs = await SharedPreferences.getInstance();
    final forum = SnapshotForum(SimulatedRemote(snapshot));
    final db = DejavuDatabase(
      NativeDatabase.createInBackground(File('${root.path}/dejavu.sqlite')),
    );
    await cacheSnapshot(db, snapshot);
    final scheduler = RequestScheduler(
      minSpacing: Duration.zero,
      maxSpacing: Duration.zero,
    );
    final repository = ForumRepository(
      adapter: forum,
      db: db,
      scheduler: scheduler,
    );
    final deps = AppDependencies(
      adapter: forum,
      database: db,
      scheduler: scheduler,
      repository: repository,
      prefetcher: Prefetcher(repository),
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

    final app = SnapshotApp._(tester, root, forum, deps, offline);
    addTearDown(app._close);
    return app;
  }

  Future<void> launch() async {
    // The same key would carry the old app over into the new scope.
    _capture = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          // The release check would ask GitHub.
          appUpdateProvider.overrideWith(
            (ref) => AppUpdate(
              prefs: deps.prefs,
              service: UpdateService(
                currentVersion: AppBuildInfo.semanticVersion,
                cacheDir: () async => root,
                dio: _offline,
              ),
            ),
          ),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: deps.prefs,
              initialSecretStore: deps.secretStore,
            ),
          ),
        ],
        child: RepaintBoundary(
          key: _capture,
          child: const DejavuApp(
            startUpdates: true,
            enableWindowControls: false,
          ),
        ),
      ),
    );
    container = ProviderScope.containerOf(
      _capture.currentContext!,
      listen: false,
    );
  }

  Future<void> _close() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 500));
    deps.scheduler.close();
    deps.disposeImages();
    await deps.database.close();
    await root.delete(recursive: true);
  }

  Finder key(String name) => find.byKey(ValueKey(name));
  bool shown(Finder finder) => finder.hitTestable().evaluate().isNotEmpty;
  Future<void> settle([int ms = 450]) async {
    await tester.pump();
    await tester.pump(Duration(milliseconds: ms));
    await tester.pump();
  }

  Future<void> snap(String name) async {
    debugPrint('APP WALK $name');
    // On Android the script takes a screenshot when it reads this line.
    if (_out.isEmpty) return settle(2000);
    await Directory(_out).create(recursive: true);
    final boundary =
        _capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final shot = await boundary.toImage();
    final png = await shot.toByteData(format: ui.ImageByteFormat.png);
    shot.dispose();
    await File('$_out/$name.png').writeAsBytes(png!.buffer.asUint8List());
  }

  Future<void> until(
    bool Function() ready,
    String step, {
    int seconds = 30,
  }) async {
    final clock = Stopwatch()..start();
    while (!ready()) {
      if (clock.elapsed.inSeconds > seconds) {
        await snap('error-$step');
        fail('Timeout at $step');
      }
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> tap(Finder target, String step) async {
    await until(() => target.evaluate().isNotEmpty, step);
    if (!shown(target)) {
      await tester.ensureVisible(target.first);
      await settle();
    }
    await tester.tap(target.hitTestable().first);
    await settle();
  }

  Future<void> back() async {
    Platform.isAndroid
        ? await tester.binding.handlePopRoute()
        : await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle();
  }

  SemanticService service() => container.read(semanticServiceProvider);

  /// The tooltip says more while there is something new.
  Finder get me => Platform.isAndroid
      ? find.text('我的')
      : find.byTooltip(RegExp('^我的档案与偏好设置'));
  Finder get boards =>
      Platform.isAndroid ? find.text('版块') : find.byTooltip('版块浏览 (1 / 2)');

  Future<void> home() async {
    for (var i = 0; i < 4 && !shown(boards); i++) {
      await back();
    }
    await tap(boards, 'boards');
  }

  Future<void> openSearch() async {
    if (Platform.isAndroid) {
      await tap(key('feed_search_anchor_btn'), 'search');
    } else {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await settle();
    }
    await until(() => shown(key('unified_search_input')), 'search-page');
  }
}
