import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/discuz_reparser.dart';
import 'package:dejavu/core/forum_image_store.dart';
import 'package:dejavu/core/network_policy_monitor.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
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

class _MinimapVideoWalkthroughTransport implements VideoHttpTransport {
  @override
  Future<({int statusCode, String? location, String body, String finalUrl})>
  get(
    Uri uri, {
    required Map<String, String> headers,
    bool followRedirects = true,
    ForumCancellation? cancellation,
  }) async {
    return (statusCode: 200, location: null, body: '', finalUrl: '$uri');
  }

  @override
  void close() {}
}

class _MinimapVideoWalkthroughResolver extends VideoMediaResolver {
  _MinimapVideoWalkthroughResolver(this._seeded)
    : super(transport: _MinimapVideoWalkthroughTransport());

  final Map<String, ResolvedVideoMedia> _seeded;

  @override
  ResolvedVideoMedia? peekCached(String sourceUrl) =>
      _seeded[sourceUrl] ?? super.peekCached(sourceUrl);

  @override
  Future<ResolvedVideoMedia> resolve(
    ProjectedVideoShare share, {
    bool resolveStream = false,
    bool forceRefresh = false,
    ForumCancellation? cancellation,
  }) async {
    final hit = _seeded[share.cacheKey];
    if (hit != null) return hit;
    return ResolvedVideoMedia(
      sourceUrl: share.cacheKey,
      canonicalUrl: share.share.uri.toString(),
      platform: ResolvedVideoPlatform.bilibili,
      kind: ResolvedMediaKind.video,
      resolvedAt: DateTime.now(),
      title: share.fallbackTitle ?? '测试视频',
      durationSeconds: 185,
    );
  }
}

class _MinimapVideoAdapter implements ForumAdapter {
  _MinimapVideoAdapter({required this.now});

  final DateTime now;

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

  Post _makePost({
    required int floor,
    required String authorId,
    required String authorName,
    required List<Block> blocks,
  }) => Post(
    id: 'p_mv_$floor',
    sortKey: floor * 10,
    floor: floor,
    authorName: authorName,
    authorId: authorId,
    postedAt: now.subtract(Duration(minutes: (30 - floor) * 12)).toUtc(),
    content: Content(blocks),
    rawHtml: '<p>floor $floor</p>',
    contentHash: 'h_mv_$floor',
  );

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    final posts = <Post>[
      _makePost(
        floor: 1,
        authorId: 'op_uid',
        authorName: '暗房楼主',
        blocks: <Block>[
          TextBlock(const <Inline>[
            TextRun(
              '这是一篇带有多个视频分享、现场直播与图文混排的长讨论帖，用于双端视觉验收 Minimap 方案 A 微缩画框与双入口视频筛选体验。',
            ),
          ]),
        ],
      ),
      _makePost(
        floor: 2,
        authorId: 'u2',
        authorName: '胶片玩家',
        blocks: <Block>[
          TextBlock(const <Inline>[TextRun('纯文字讨论楼层，补充几句前期曝光参数与显影温度记录。')]),
        ],
      ),
      _makePost(
        floor: 3,
        authorId: 'u3',
        authorName: '器材评测',
        blocks: <Block>[
          TextBlock(const <Inline>[
            TextRun(
              '实测对比视频在这\n6.43 复制打开抖音，看看【晓春哥的作品】百款设备实测 https://v.douyin.com/WALK001/ 05/19',
            ),
          ]),
        ],
      ),
      _makePost(
        floor: 4,
        authorId: 'u4',
        authorName: '风景摄影',
        blocks: <Block>[
          TextBlock(const <Inline>[TextRun('附上两张现场实拍样张。')]),
          const ImageBlock(url: 'https://example.com/photo_4a.jpg'),
          const ImageBlock(url: 'https://example.com/photo_4b.jpg'),
        ],
      ),
      _makePost(
        floor: 5,
        authorId: 'u5',
        authorName: '现场转播',
        blocks: <Block>[
          TextBlock(const <Inline>[
            TextRun('暗房实操直播中，欢迎来聊 https://live.bilibili.com/21452505'),
          ]),
        ],
      ),
      _makePost(
        floor: 6,
        authorId: 'u6',
        authorName: '路人甲',
        blocks: <Block>[
          TextBlock(const <Inline>[TextRun('感谢分享，收藏慢慢看。')]),
        ],
      ),
      _makePost(
        floor: 7,
        authorId: 'u7',
        authorName: '多机位剪辑',
        blocks: <Block>[
          TextBlock(const <Inline>[
            TextRun(
              '两段横竖屏对比实拍：\nhttps://www.bilibili.com/video/BV1xx411c7mD\nhttps://v.douyin.com/WALK002/',
            ),
          ]),
          const ImageBlock(url: 'https://example.com/photo_7a.jpg'),
        ],
      ),
      _makePost(
        floor: 8,
        authorId: 'u8',
        authorName: '小红书图集',
        blocks: <Block>[
          TextBlock(const <Inline>[
            TextRun('胶片调色图文笔记 https://xhslink.com/o/WALKIMG 复制后打开【小红书】查看笔记~'),
          ]),
        ],
      ),
      _makePost(
        floor: 9,
        authorId: 'op_uid',
        authorName: '暗房楼主',
        blocks: <Block>[
          TextBlock(const <Inline>[TextRun('补充总结：大家优先看 #3、#5 和 #7 楼的视频实测。')]),
        ],
      ),
      _makePost(
        floor: 10,
        authorId: 'u10',
        authorName: '已停播间',
        blocks: <Block>[
          TextBlock(const <Inline>[
            TextRun('昨晚的回放房间链接 https://live.bilibili.com/99887766'),
          ]),
        ],
      ),
    ];
    return ThreadPage(
      threadId: threadId,
      boardId: '2',
      title: 'Minimap × 视频联动双端走查验收帖',
      page: 1,
      totalPages: 1,
      posts: posts,
    );
  }

  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Dual-platform Minimap × Video Linkage Walkthrough', (
    tester,
  ) async {
    final captureKey = GlobalKey();
    final isAndroid = Platform.isAndroid;
    final outDir = Directory(
      isAndroid
          ? '/sdcard/Download/dejavu_minimap_video_walkthrough'
          : '/tmp/dejavu_minimap_video_walkthrough_linux',
    );
    try {
      if (!outDir.existsSync()) outDir.createSync(recursive: true);
    } catch (_) {}

    Future<void> settle([int ms = 300]) async {
      await tester.pump();
      await tester.pump(Duration(milliseconds: ms));
      await tester.pump();
    }

    Future<void> snap(String name) async {
      await settle(250);
      if (isAndroid) {
        debugPrint('MINIMAP_VIDEO_CHECKPOINT:$name');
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
            debugPrint('MINIMAP_VIDEO_SAVED:${f.path}');
          }
        }
      } catch (e) {
        debugPrint('MINIMAP_VIDEO_SNAP_ERR:$name:$e');
      }
    }

    final now = DateTime(2026, 12, 13, 18, 0);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'themePreference': 'xuanPaper',
    });
    final prefs = await SharedPreferences.getInstance();
    final tmp = Directory.systemTemp.createTempSync('dejavu_mv_wt_');
    final db = DejavuDatabase(NativeDatabase.memory());
    final adapter = _MinimapVideoAdapter(now: now);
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
    final imageStore = ForumImageStore(
      tmp,
      forumBase: Uri.parse('https://www.4d4y.com/forum/'),
    );
    final resolver = _MinimapVideoWalkthroughResolver(<
      String,
      ResolvedVideoMedia
    >{
      'https://v.douyin.com/WALK001/': ResolvedVideoMedia(
        sourceUrl: 'https://v.douyin.com/WALK001/',
        canonicalUrl: 'https://www.douyin.com/video/7718041669135863075',
        platform: ResolvedVideoPlatform.douyin,
        kind: ResolvedMediaKind.video,
        resolvedAt: now,
        title: '百款路由器深度实测',
        durationSeconds: 185,
        width: 1080,
        height: 1920,
      ),
      'https://live.bilibili.com/21452505': ResolvedVideoMedia(
        sourceUrl: 'https://live.bilibili.com/21452505',
        canonicalUrl: 'https://live.bilibili.com/21452505',
        platform: ResolvedVideoPlatform.bilibili,
        kind: ResolvedMediaKind.liveStream,
        resolvedAt: now,
        title: '暗房实操现场直播',
        liveViewerCount: 1280,
        width: 1920,
        height: 1080,
      ),
      'https://www.bilibili.com/video/BV1xx411c7mD': ResolvedVideoMedia(
        sourceUrl: 'https://www.bilibili.com/video/BV1xx411c7mD',
        canonicalUrl: 'https://www.bilibili.com/video/BV1xx411c7mD',
        platform: ResolvedVideoPlatform.bilibili,
        kind: ResolvedMediaKind.video,
        resolvedAt: now,
        title: '横屏样片对比',
        durationSeconds: 245,
        width: 1920,
        height: 1080,
      ),
      'https://v.douyin.com/WALK002/': ResolvedVideoMedia(
        sourceUrl: 'https://v.douyin.com/WALK002/',
        canonicalUrl: 'https://www.douyin.com/video/7718041669135863099',
        platform: ResolvedVideoPlatform.douyin,
        kind: ResolvedMediaKind.video,
        resolvedAt: now,
        title: '竖屏补充片段',
        durationSeconds: 62,
        width: 1080,
        height: 1920,
      ),
      'https://xhslink.com/o/WALKIMG': ResolvedVideoMedia(
        sourceUrl: 'https://xhslink.com/o/WALKIMG',
        canonicalUrl:
            'https://www.xiaohongshu.com/discovery/item/6ac88169000000001b01c4d9',
        platform: ResolvedVideoPlatform.xiaohongshu,
        kind: ResolvedMediaKind.imageNote,
        resolvedAt: now,
        title: '胶片调色纯图文笔记',
      ),
      'https://live.bilibili.com/99887766': ResolvedVideoMedia(
        sourceUrl: 'https://live.bilibili.com/99887766',
        canonicalUrl: 'https://live.bilibili.com/99887766',
        platform: ResolvedVideoPlatform.bilibili,
        kind: ResolvedMediaKind.liveOffline,
        resolvedAt: now,
        title: '昨晚暗房夜谈直播间',
      ),
    });

    final page1 = await repo.refreshThreadPage('t_mv_wt', const PageNumber(1));

    // Seed one bookmark on #1 so the minimap bookmark footer + directory are also visible.
    final collectionsStore = CollectionsStore(db: db, adapter: adapter);
    await collectionsStore.savePostNote(
      threadId: 't_mv_wt',
      threadTitle: 'Minimap × 视频联动双端走查验收帖',
      boardId: '2',
      boardName: 'Discovery',
      page: 1,
      isOp: true,
      post: page1.posts.first,
      noteText: '主楼目录索引',
    );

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
      avatarCache: AvatarDiskCache(null),
      prefs: prefs,
      secretStore: MemorySecretStore(),
      networkPolicy: network,
      imageStore: imageStore,
      videoMediaResolver: resolver,
      collectionsStore: collectionsStore,
    );

    final container = ProviderContainer(
      overrides: <dynamic>[
        appDependenciesProvider.overrideWithValue(deps),
        profileStatsStoreProvider.overrideWithValue(ProfileStatsStore(db)),
        appSettingsProvider.overrideWith(
          () => AppSettingsController(
            prefs: prefs,
            initialSecretStore: deps.secretStore,
          ),
        ),
      ].cast(),
    );

    try {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Consumer(
            builder: (context, ref, _) {
              final pref = ref.watch(appSettingsProvider).themePreference;
              final tokens = switch (pref) {
                DejavuThemePreference.songYan => DejavuThemeTokens.songYan,
                DejavuThemePreference.xuanQi => DejavuThemeTokens.xuanQi,
                _ => DejavuThemeTokens.xuanPaper,
              };
              final isWide =
                  MediaQuery.sizeOf(context).width >=
                  DejavuThemeTokens.mediumBreakpoint;
              return MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: DejavuThemeFactory.materialTheme(tokens),
                home: RepaintBoundary(
                  key: captureKey,
                  child: Scaffold(
                    body: ThreadReaderPane(
                      selection: const ThreadSelection(
                        threadId: 't_mv_wt',
                        boardId: '2',
                        initialTitle: 'Minimap × 视频联动双端走查验收帖',
                        replyCount: 9,
                        locator: PageNumber(1),
                      ),
                      isWide: isWide,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await settle(700);

      // 1. Default view (xuanPaper): on desktop minimap is always open; on mobile tap handle to pin open.
      if (isAndroid) {
        final handle = find.byKey(const Key('reader_minimap_mobile_handle'));
        if (handle.evaluate().isEmpty) {
          await tester.drag(
            find.byType(CustomScrollView).first,
            const Offset(0, -120),
          );
          await settle(300);
        }
        if (handle.evaluate().isNotEmpty) {
          await tester.tap(handle);
          await settle(350);
        }
      }
      expect(find.byKey(const Key('reader_minimap_track')), findsOneWidget);
      await snap('01_minimap_video_xuan_paper');

      // 2. Open Minimap directory and toggle video-focus dimming + inspect banner.
      final dirBtn = find.byKey(const Key('minimap_bookmark_dir_btn'));
      expect(dirBtn, findsOneWidget);
      await tester.tap(dirBtn);
      await settle(300);
      expect(
        find.byKey(const Key('minimap_directory_focus_video_btn')),
        findsOneWidget,
      );
      await snap('02_minimap_directory_open');

      await tester.tap(
        find.byKey(const Key('minimap_directory_focus_video_btn')),
      );
      await settle(350);
      expect(
        find.byKey(const Key('reader_video_focus_banner')),
        findsOneWidget,
      );
      await snap('03_video_focus_dimming');

      // Clear video focus banner via button
      await tester.tap(find.byKey(const Key('reader_video_focus_clear')));
      await settle(250);
      expect(find.byKey(const Key('reader_video_focus_banner')), findsNothing);

      // 3. Switch to songYan dark theme & open top view filter menu -> select 仅看视频楼层
      await container
          .read(appSettingsProvider.notifier)
          .updateAppearance(themePreference: DejavuThemePreference.songYan);
      await settle(300);

      if (isAndroid) {
        // Dismiss mobile pinned minimap first if open so header button is clear
        final track = find.byKey(const Key('reader_minimap_track'));
        if (track.evaluate().isNotEmpty) {
          await tester.tapAt(const Offset(40, 260));
          await settle(250);
        }
      }

      await tester.tap(find.byKey(const Key('reader_view_filter_button')));
      await settle(300);
      expect(
        find.byKey(const Key('reader_view_filter_option_video')),
        findsOneWidget,
      );
      await snap('04_view_filter_menu_songyan');

      await tester.tap(
        find.byKey(const Key('reader_view_filter_option_video')),
      );
      await settle(350);
      // 4 video/live floors: #3 (Douyin VOD), #5 (Bili Live), #7 (Bili+Douyin VOD), #10 (Bili Live Offline); #8 XHS photo note excluded!
      expect(find.text('仅看视频楼层（4 楼）'), findsOneWidget);
      await snap('05_video_only_filtered_songyan');

      // 4. Slow magnifier / scrub preview check on desktop (hover/drag track to show slow card with video/live chip)
      await tester.tap(find.byKey(const Key('reader_view_filter_clear_btn')));
      await settle(300);
      if (!isAndroid) {
        final trackRect = tester.getRect(
          find.byKey(const Key('reader_minimap_track')),
        );
        // Drag down to ~#5 (live floor) and pull left to activate slow magnifier card
        final drag = await tester.startGesture(
          Offset(trackRect.center.dx, trackRect.top + trackRect.height * 0.48),
        );
        await settle(150);
        await drag.moveTo(
          Offset(
            trackRect.center.dx - 55,
            trackRect.top + trackRect.height * 0.48,
          ),
        );
        await settle(300);
        await snap('06_slow_card_live_chip_songyan');
        await drag.up();
        await settle(250);
      } else {
        // On mobile: open handle and drag left into slow mode over #3/#5
        final handle = find.byKey(const Key('reader_minimap_mobile_handle'));
        if (handle.evaluate().isEmpty) {
          await tester.drag(
            find.byType(CustomScrollView).first,
            const Offset(0, -120),
          );
          await settle(300);
        }
        if (handle.evaluate().isNotEmpty) {
          await tester.tap(handle);
          await settle(300);
        }
        final trackRect = tester.getRect(
          find.byKey(const Key('reader_minimap_track')),
        );
        final drag = await tester.startGesture(
          Offset(trackRect.center.dx, trackRect.top + trackRect.height * 0.48),
        );
        await settle(180);
        await drag.moveTo(
          Offset(
            trackRect.center.dx - 44,
            trackRect.top + trackRect.height * 0.48,
          ),
        );
        await settle(300);
        await snap('06_slow_card_live_chip_songyan');
        await drag.up();
        await settle(250);
      }
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(100);
      network.dispose();
      scheduler.close();
      container.dispose();
      await db.close();
      try {
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      } catch (_) {}
    }
  });
}
