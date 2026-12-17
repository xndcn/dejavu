import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dejavu/core/app.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/forum_image_store.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/core/video_metadata_cache.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Generates an in-memory crisp editorial poster PNG served from a local HTTP
/// server so Linux & Android integration walkthroughs render real covers with
/// zero external network flakiness.
Future<List<int>> _makePosterPng({
  required int width,
  required int height,
  required Color bg,
  required Color accent,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final w = width.toDouble();
  final h = height.toDouble();
  canvas.drawRect(ui.Rect.fromLTWH(0, 0, w, h), ui.Paint()..color = bg);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, h * 0.62, w, h * 0.38),
    ui.Paint()..color = accent.withValues(alpha: 0.28),
  );
  canvas.drawCircle(
    ui.Offset(w * 0.5, h * 0.44),
    (w < h ? w : h) * 0.2,
    ui.Paint()..color = accent.withValues(alpha: 0.45),
  );
  final pic = recorder.endRecording();
  final img = await pic.toImage(width, height);
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return bytes!.buffer.asUint8List();
}

final class _WalkthroughVideoTransport implements VideoHttpTransport {
  _WalkthroughVideoTransport({
    required this.coverBaseUrl,
    required this.liveOnline,
  });

  final String coverBaseUrl;
  bool Function() liveOnline;

  @override
  Future<({int statusCode, String? location, String body, String finalUrl})>
  get(
    Uri uri, {
    required Map<String, String> headers,
    bool followRedirects = true,
    ForumCancellation? cancellation,
  }) async {
    if (uri.host == 'v.douyin.com' && uri.path.contains('LIVE01')) {
      return (
        statusCode: 302,
        location:
            'https://webcast.amemv.com/douyin/webcast/reflow/7718410226793319206?sec_user_id=MS4wLjAB_wt',
        body: '',
        finalUrl: uri.toString(),
      );
    }
    if (uri.path == '/webcast/room/reflow/info/') {
      return (
        statusCode: 200,
        location: null,
        body: jsonEncode({
          'status_code': 0,
          'data': {
            'room': {
              'id_str': '7718410226793319206',
              'status': liveOnline() ? 2 : 4,
              'title': '晚间音乐现场直播',
              'user_count': 428,
              'owner': {'nickname': '银闪闪'},
              'cover': {
                'url_list': ['$coverBaseUrl/live.png'],
              },
              'stream_url': {
                'hls_pull_url': 'https://example.invalid/live.m3u8',
              },
            },
          },
        }),
        finalUrl: uri.toString(),
      );
    }
    if (uri.host == 'v.douyin.com' && uri.path.contains('VOD01')) {
      return (
        statusCode: 302,
        location: 'https://www.iesdouyin.com/share/video/7718041669135863075/',
        body: '',
        finalUrl: uri.toString(),
      );
    }
    if (uri.path == '/aweme/v1/feed/') {
      return (
        statusCode: 200,
        location: null,
        body: jsonEncode({
          'aweme_list': [
            {
              'aweme_id': '7718041669135863075',
              'aweme_type': 0,
              'desc': '百万测试设备实测 Wi-Fi 7 路由器横评',
              'author': {'nickname': '晓春哥XCG'},
              'video': {
                'duration': 85000,
                'width': 720,
                'height': 1280,
                'origin_cover': {
                  'url_list': ['$coverBaseUrl/portrait.png'],
                },
                'play_addr': {
                  'url_list': ['https://example.invalid/vod.mp4'],
                },
              },
            },
          ],
        }),
        finalUrl: uri.toString(),
      );
    }
    if (uri.path == '/x/frontend/finger/spi') {
      return (
        statusCode: 200,
        location: null,
        body: jsonEncode({
          'code': 0,
          'data': {'b_3': 'WT3', 'b_4': 'WT4'},
        }),
        finalUrl: uri.toString(),
      );
    }
    if (uri.path == '/x/web-interface/view') {
      return (
        statusCode: 200,
        location: null,
        body: jsonEncode({
          'code': 0,
          'data': {
            'bvid': 'BV1xx411c7mD',
            'cid': 10001,
            'title': '手工胶片冲扫全流程实录',
            'owner': {'name': '暗房笔记'},
            'pic': '$coverBaseUrl/landscape.png',
            'duration': 214,
            'dimension': {'width': 1920, 'height': 1080, 'rotate': 0},
          },
        }),
        finalUrl: uri.toString(),
      );
    }
    if (uri.host == 'xhslink.com' && uri.path.contains('NOTE01')) {
      return (
        statusCode: 302,
        location:
            'https://www.xiaohongshu.com/discovery/item/6ac88169000000001b01c4d1?type=normal',
        body: '',
        finalUrl: uri.toString(),
      );
    }
    if (uri.path.contains('6ac88169000000001b01c4d1')) {
      return (
        statusCode: 200,
        location: null,
        body:
            '<html><script>window.__INITIAL_STATE__={"noteData":{"data":{"noteData":{'
            '"noteId":"6ac88169000000001b01c4d1","type":"normal","title":"胶片直出色彩对比 P1-P3",'
            '"user":{"nickName":"胶片控"},'
            '"imageList":[{"url":"$coverBaseUrl/note.png","width":1080,"height":1440}]'
            '}}}}</script></html>',
        finalUrl: uri.toString(),
      );
    }
    if (uri.host == 'api.live.bilibili.com' &&
        uri.path == '/room/v1/Room/get_info') {
      return (
        statusCode: 200,
        location: null,
        body: jsonEncode({
          'code': 0,
          'data': {
            'room_id': 21452505,
            'uid': 1001,
            'live_status': 0,
            'title': '金铲铲比赛选秀夜',
            'online': 0,
            'user_cover': '$coverBaseUrl/offline.png',
          },
        }),
        finalUrl: uri.toString(),
      );
    }
    if (uri.host == 'api.live.bilibili.com' &&
        uri.path == '/live_user/v1/Master/info') {
      return (
        statusCode: 200,
        location: null,
        body: jsonEncode({
          'code': 0,
          'data': {
            'info': {'uname': '赛事官方'},
          },
        }),
        finalUrl: uri.toString(),
      );
    }
    return (statusCode: 404, location: null, body: '', finalUrl: '$uri');
  }

  @override
  void close() {}
}

class _VideoWalkthroughAdapter implements ForumAdapter {
  _VideoWalkthroughAdapter() {
    final now = DateTime.utc(2026, 12, 13, 12, 0);
    _threads = <ThreadSummary>[
      ThreadSummary(
        id: '3480521',
        boardId: '2',
        title: '双端验收：B站/抖音/小红书点播与直播合集',
        authorName: 'editor_op',
        authorId: '10',
        createdDate: DateTime.utc(2026, 12, 13),
        replyCount: 5,
        viewCount: 1200,
        lastPostAt: now,
        lastPosterName: 'viewer_b',
      ),
    ];
    _page = ThreadPage(
      threadId: '3480521',
      boardId: '2',
      title: '双端验收：B站/抖音/小红书点播与直播合集',
      page: 1,
      totalPages: 1,
      posts: <Post>[
        Post(
          id: 'p1',
          sortKey: 1,
          floor: 1,
          authorName: 'editor_op',
          authorId: '10',
          postedAt: now.subtract(const Duration(minutes: 20)),
          rawHtml: '<p>live</p>',
          contentHash: 'h1',
          content: Content(<Block>[
            TextBlock(const <Inline>[
              TextRun(
                '今晚现场真不错\n'
                '1- #在抖音，记录美好生活#【银闪闪】正在直播，来和我一起支持Ta吧。复制下方链接，打开【抖音】，直接观看直播！ https://v.douyin.com/LIVE01/ :3pm',
              ),
            ]),
          ]),
        ),
        Post(
          id: 'p2',
          sortKey: 2,
          floor: 2,
          authorName: 'viewer_a',
          authorId: '11',
          postedAt: now.subtract(const Duration(minutes: 15)),
          rawHtml: '<p>offline</p>',
          contentHash: 'h2',
          content: Content(<Block>[
            TextBlock(const <Inline>[
              TextRun('昨晚比赛回放地址 https://live.bilibili.com/21452505'),
            ]),
          ]),
        ),
        Post(
          id: 'p3',
          sortKey: 3,
          floor: 3,
          authorName: 'viewer_b',
          authorId: '12',
          postedAt: now.subtract(const Duration(minutes: 10)),
          rawHtml: '<p>mixed</p>',
          contentHash: 'h3',
          content: Content(<Block>[
            TextBlock(const <Inline>[TextRun('横竖混排对比一下：')]),
            const EmbedBlock(
              kind: EmbedKind.video,
              platform: VideoPlatform.bilibili,
              url: 'https://www.bilibili.com/video/BV1xx411c7mD',
            ),
            TextBlock(const <Inline>[
              TextRun(
                '6.43 复制打开抖音，看看【晓春哥XCG的作品】实测路由器 https://v.douyin.com/VOD01/ 05/19',
              ),
            ]),
          ]),
        ),
        Post(
          id: 'p4',
          sortKey: 4,
          floor: 4,
          authorName: 'viewer_c',
          authorId: '13',
          postedAt: now.subtract(const Duration(minutes: 5)),
          rawHtml: '<p>note</p>',
          contentHash: 'h4',
          content: Content(<Block>[
            TextBlock(const <Inline>[
              TextRun('胶片直出色彩对比 https://xhslink.com/o/NOTE01 复制后打开【小红书】查看笔记~'),
            ]),
          ]),
        ),
      ],
    );
  }

  late final List<ThreadSummary> _threads;
  late final ThreadPage _page;

  @override
  String get siteId => '4d4y';

  @override
  String get displayName => '4D4Y';

  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{};

  @override
  Stream<SessionState> get sessionChanges => const Stream<SessionState>.empty();

  @override
  Future<Session?> restoreSession() async => Session(
    siteId: '4d4y',
    userId: '10',
    username: 'editor_op',
    restoredAt: DateTime.utc(2026, 12, 13),
  );

  @override
  Future<Session> login(LoginRequest request) async => Session(
    siteId: '4d4y',
    userId: '10',
    username: request.username,
    restoredAt: DateTime.utc(2026, 12, 13),
  );

  @override
  Future<void> logout() async {}

  @override
  Future<List<Board>> fetchBoards() async => const <Board>[
    Board(id: '2', name: 'Discovery'),
  ];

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
    threads: _threads,
  );

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async => _page;

  @override
  Uri threadWebUri(String threadId, {String? postId}) => Uri.parse(
    postId == null
        ? 'https://www.4d4y.com/forum/viewthread.php?tid=$threadId'
        : 'https://www.4d4y.com/forum/redirect.php?goto=findpost&ptid=$threadId&pid=$postId',
  );

  @override
  Uri? avatarUri(String userId) => null;

  @override
  Future<void> close() async {}
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Dual-platform Video & Live Playback Walkthrough', (
    tester,
  ) async {
    final captureKey = GlobalKey();
    final isAndroid = Platform.isAndroid;
    final outDir = Directory(
      isAndroid
          ? '/sdcard/Download/dejavu_video_walkthrough'
          : '/tmp/dejavu_video_walkthrough_linux',
    );
    try {
      if (!outDir.existsSync()) outDir.createSync(recursive: true);
    } catch (_) {}

    // Local cover server so both Linux & Android decode real cached images.
    final livePng = await _makePosterPng(
      width: 360,
      height: 640,
      bg: const Color(0xFF1A171C),
      accent: const Color(0xFFE0654A),
    );
    final portraitPng = await _makePosterPng(
      width: 360,
      height: 640,
      bg: const Color(0xFF1C2430),
      accent: const Color(0xFF5FA3D0),
    );
    final landscapePng = await _makePosterPng(
      width: 640,
      height: 360,
      bg: const Color(0xFF231E18),
      accent: const Color(0xFFD18E42),
    );
    final notePng = await _makePosterPng(
      width: 320,
      height: 420,
      bg: const Color(0xFF262B24),
      accent: const Color(0xFF6BA676),
    );
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    unawaited(() async {
      await for (final req in server) {
        final bytes = switch (req.uri.path) {
          '/live.png' => livePng,
          '/portrait.png' => portraitPng,
          '/landscape.png' => landscapePng,
          _ => notePng,
        };
        req.response.headers.contentType = ContentType('image', 'png');
        req.response.contentLength = bytes.length;
        req.response.add(bytes);
        await req.response.close();
      }
    }());
    final coverBase = 'http://127.0.0.1:${server.port}';

    Future<void> settle([int ms = 350]) async {
      await tester.pump();
      await tester.pump(Duration(milliseconds: ms));
      await tester.pump();
    }

    Future<void> snap(String name) async {
      await settle(250);
      if (isAndroid) {
        debugPrint('VIDEO_WALKTHROUGH_CHECKPOINT:$name');
        await Future<void>.delayed(const Duration(milliseconds: 900));
        return;
      }
      try {
        final ro = captureKey.currentContext?.findRenderObject();
        if (ro is RenderRepaintBoundary) {
          final img = await ro.toImage(pixelRatio: 1.0);
          final data = await img.toByteData(format: ui.ImageByteFormat.png);
          img.dispose();
          if (data != null) {
            final f = File('${outDir.path}/$name.png');
            await f.writeAsBytes(data.buffer.asUint8List());
            debugPrint('VIDEO_WALKTHROUGH_SAVED:${f.path}');
          }
        }
      } catch (e) {
        debugPrint('VIDEO_WALKTHROUGH_SNAP_ERR:$name:$e');
      }
    }

    const isLiveOnline = true;
    SharedPreferences.setMockInitialValues(<String, Object>{
      'themePreference': 'xuanPaper',
    });
    final prefs = await SharedPreferences.getInstance();
    final tmp = Directory.systemTemp.createTempSync('dejavu_video_wt_');
    final db = DejavuDatabase(NativeDatabase.memory());
    final adapter = _VideoWalkthroughAdapter();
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
    final network = NetworkPolicyMonitor(
      check: () async => const <ConnectivityResult>[ConnectivityResult.wifi],
      changes: const Stream<List<ConnectivityResult>>.empty(),
    )..start();
    await network.refresh();
    final media = MediaCacheStore(db, adapter.siteId);
    final imageStore = ForumImageStore(
      tmp,
      indexStore: media,
      forumBase: Uri.parse('https://www.4d4y.com/forum/'),
    );
    await imageStore.initialize();
    final videoResolver = VideoMediaResolver(
      transport: _WalkthroughVideoTransport(
        coverBaseUrl: coverBase,
        liveOnline: () => isLiveOnline,
      ),
      persistence: DriftVideoMetadataCachePersistence(media),
    );
    await videoResolver.initialize();

    final deps = AppDependencies(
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
      avatarCache: AvatarDiskCache(tmp),
      imageStore: imageStore,
      videoMediaResolver: videoResolver,
      networkPolicy: network,
      prefs: prefs,
      secretStore: MemorySecretStore(),
      supportDirPath: tmp.path,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDependenciesProvider.overrideWithValue(deps),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: MemorySecretStore(),
            ),
          ),
        ],
        child: RepaintBoundary(
          key: captureKey,
          child: const DejavuApp(enableWindowControls: false),
        ),
      ),
    );
    await settle(600);

    // 1. Open video & live showcase thread
    await tester.tap(find.textContaining('双端验收：B站/抖音/小红书点播与直播合集').first);
    await settle(900);

    // Verify Floor #1: denoised commentary + LIVE badge + Watch Live
    expect(find.text('今晚现场真不错'), findsOneWidget);
    expect(find.text('LIVE · 428 人在看'), findsOneWidget);
    expect(find.text('观看直播'), findsAtLeastNWidgets(1));
    await snap('01_live_card_xuan_paper');

    // Toggle raw share drawer inside Floor #1
    await tester.tap(find.byKey(const ValueKey('video_raw_toggle_video_p1_0')));
    await settle(300);
    expect(find.textContaining('正在直播，来和我一起支持Ta吧'), findsOneWidget);
    await snap('02_live_raw_drawer');
    await tester.tap(find.byKey(const ValueKey('video_raw_toggle_video_p1_0')));
    await settle(250);

    // Scroll down through Floor #2 (offline Bilibili live), Floor #3 (mixed plate), Floor #4 (XHS note)
    final readerScroll = find
        .ancestor(of: find.text('今晚现场真不错'), matching: find.byType(Scrollable))
        .first;
    await tester.drag(readerScroll, const Offset(0, -420));
    await settle(700);
    expect(find.text('已下播'), findsOneWidget);
    expect(find.text('金铲铲比赛选秀夜'), findsOneWidget);
    await snap('03_offline_and_mixed_plate');

    final readerScroll2 = find
        .ancestor(of: find.text('金铲铲比赛选秀夜'), matching: find.byType(Scrollable))
        .first;
    await tester.drag(readerScroll2, const Offset(0, -520));
    await settle(700);
    if (find.text('图文笔记 · 非视频').evaluate().isEmpty) {
      final readerScroll3 = find
          .ancestor(
            of: find.textContaining('视频组'),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.drag(readerScroll3, const Offset(0, -520));
      await settle(700);
    }
    expect(find.text('图文笔记 · 非视频'), findsOneWidget);
    await snap('04_mixed_plate_and_note');

    // Verify zero uncaught layout/framework exceptions
    expect(tester.takeException(), isNull);

    await server.close(force: true);
    videoResolver.dispose();
    imageStore.dispose();
    await db.close();
    scheduler.close();
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });
}
