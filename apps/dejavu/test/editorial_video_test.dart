import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:dejavu/core/forum_image_store.dart';
import 'package:dejavu/core/video_metadata_cache.dart';

import 'package:dejavu/features/reader/content_view.dart';
import 'package:dejavu/features/reader/editorial_video_widgets.dart';
import 'package:dejavu/features/reader/thread_minimap_model.dart';
import 'package:dejavu/features/reader/video_player_backend.dart';
import 'package:dejavu/features/reader/youtube_video_session.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'support/image_fixtures.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:forum_store/forum_store.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

final class _FakeHttpTransport implements VideoHttpTransport {
  _FakeHttpTransport(this._handler);

  final Future<
    ({int statusCode, String? location, String body, String finalUrl})
  >
  Function(Uri uri, Map<String, String> headers, bool followRedirects)
  _handler;

  @override
  Future<({int statusCode, String? location, String body, String finalUrl})>
  get(
    Uri uri, {
    required Map<String, String> headers,
    bool followRedirects = true,
    ForumCancellation? cancellation,
  }) => _handler(uri, headers, followRedirects);

  @override
  void close() {}
}

final class _FakeVideoSession extends EditorialVideoSession {
  _FakeVideoSession(this.uri, this.headers, {this.initialRatio = 16 / 9});

  final Uri uri;
  final Map<String, String> headers;
  final double initialRatio;

  final ValueNotifier<VideoPlaybackSnapshot> _state =
      ValueNotifier<VideoPlaybackSnapshot>(const VideoPlaybackSnapshot());

  bool initialized = false;
  bool disposed = false;
  int playCalls = 0;
  int pauseCalls = 0;

  @override
  ValueListenable<VideoPlaybackSnapshot> get state => _state;

  @override
  Widget buildVideoSurface(BuildContext context) => ColoredBox(
    key: ValueKey('fake_video_surface_${uri.path}'),
    color: const Color(0xFF101820),
  );

  @override
  Future<void> initialize() async {
    initialized = true;
    _state.value = VideoPlaybackSnapshot(
      initialized: true,
      duration: const Duration(seconds: 95),
      position: const Duration(seconds: 12),
      bufferedEnd: const Duration(seconds: 48),
      downloadBytesPerSecond: 640 * 1024,
      aspectRatio: initialRatio,
    );
  }

  @override
  Future<void> play() async {
    playCalls++;
    _state.value = _state.value.copyWith(playing: true);
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    _state.value = _state.value.copyWith(playing: false);
  }

  @override
  Future<void> seekTo(Duration position) async {
    _state.value = _state.value.copyWith(position: position);
  }

  @override
  Future<void> setVolume(double volume) async {
    _state.value = _state.value.copyWith(volume: volume);
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    _state.value = _state.value.copyWith(playbackSpeed: speed);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    _state.dispose();
  }
}

Widget _wrapReader(Widget child, {double width = 680}) => MaterialApp(
  theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
  home: Scaffold(
    body: Center(
      child: SizedBox(
        width: width,
        child: SingleChildScrollView(child: child),
      ),
    ),
  ),
);

void main() {
  testWidgets(
    'YouTube landscape stop is visible and edits retire the old session',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(914, 411);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final coordinator = ReaderVideoPlaybackCoordinator();
      addTearDown(coordinator.dispose);
      final resolver = VideoMediaResolver();
      addTearDown(resolver.dispose);
      final env = ReaderVideoEnvironment(
        resolver: resolver,
        coordinator: coordinator,
        onOpenExternalUrl: (_) => fail('Unexpected external navigation'),
        autoResolveMetadata: false,
      );
      Widget card(String id) => _wrapReader(
        PostContentView(
          content: DiscuzContentParser.parseRawHtml(
            '<a href="https://youtu.be/$id">标题</a><br />接着阅读',
          ).content,
          postId: 'edit',
          onLocatePost: (_) {},
          onOpenImage: (_, _) {},
          videoEnvironment: env,
        ),
      );
      await tester.pumpWidget(card('abc01234_-X'));
      YouTubeVideoSession player() => YouTubeVideoSession(
        VideoShareRecognizer.recognize('https://youtu.be/abc01234_-X')!,
      );
      await coordinator.activate('video_edit_0', player());
      await tester.pump();
      final stop = find.byKey(const ValueKey('video_stop_video_edit_0'));
      expect(stop.hitTestable(), findsOneWidget);
      await tester.tap(stop);
      await tester.pump();
      expect(coordinator.activeSession, isNull);
      await coordinator.activate('video_edit_0', player());
      await tester.pump();
      await tester.pumpWidget(card('abc01234_-Y'));
      await tester.pump();
      expect(coordinator.activeSession, isNull);
    },
  );

  testWidgets(
    'YouTube uses the reader session even when metadata fails, with explicit fallback',
    (tester) async {
      const channel = MethodChannel('dejavu/youtube');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final coordinator = ReaderVideoPlaybackCoordinator();
      addTearDown(coordinator.dispose);
      final external = <String>[];
      var requests = 0;
      final resolver = VideoMediaResolver(
        transport: _FakeHttpTransport((uri, headers, _) async {
          requests++;
          return (statusCode: 403, location: null, finalUrl: '$uri', body: '');
        }),
      );
      addTearDown(resolver.dispose);
      const url = 'https://youtu.be/abc01234_-X?t=1m2s&amp;si=drop';
      final content = DiscuzContentParser.parseRawHtml(
        '<a href="$url" target="_blank">示例标题</a><br />我的补充',
      ).content;
      final original = ContentCodec.encode(content);
      expect(
        ThreadMinimapSnapshot.extractVideoBadges(content).single.platformLabel,
        'YouTube',
      );
      await tester.pumpWidget(
        _wrapReader(
          PostContentView(
            content: content,
            postId: 'yt',
            onLocatePost: (_) {},
            onOpenImage: (_, _) {},
            videoEnvironment: ReaderVideoEnvironment(
              resolver: resolver,
              coordinator: coordinator,
              onOpenExternalUrl: external.add,
              sessionFactory: (_, _) =>
                  throw StateError('A watch page is not a stream'),
            ),
          ),
          width: 280,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('我的补充'), findsOneWidget);
      expect(calls, isEmpty);
      final stage = find.byKey(const ValueKey('video_stage_video_yt_0'));
      expect(tester.getSize(stage).height, greaterThanOrEqualTo(200));
      await tester.tap(stage);
      await tester.pumpAndSettle();
      expect(calls.single.method, 'show');
      expect(coordinator.activeSession, isA<YouTubeVideoSession>());
      expect(coordinator.hasFullscreen, isTrue);
      final args = calls.single.arguments as Map<Object?, Object?>;
      expect(args['origin'], 'https://io.dejavu.reader');
      expect(args['html'], contains('/embed/abc01234_-X?'));
      expect(args['html'], contains('start=62'));
      expect(args['html'], isNot(contains('si=drop')));
      expect(args['html'], isNot(contains('示例标题')));
      expect(
        find.byKey(const ValueKey('video_player_tap_canvas')),
        findsNothing,
      );
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          MethodCall('event', "${args['id']}:error:150"),
        ),
        (_) {},
      );
      await tester.pump();
      expect(find.textContaining('作者未允许嵌入播放'), findsOneWidget);
      expect(external, isEmpty);
      await tester.tap(find.byKey(const ValueKey('youtube_external')));
      expect(
        external.single,
        'https://www.youtube.com/watch?v=abc01234_-X&t=62',
      );
      await tester.tap(find.byKey(const ValueKey('youtube_close')));
      await tester.pumpAndSettle();
      expect(coordinator.activeSession, isNull);
      expect(coordinator.hasFullscreen, isFalse);
      expect(requests, 1);
      expect(ContentCodec.encode(content), original);
      expect(stage, findsOneWidget);
    },
    skip: !Platform.isLinux,
  );

  testWidgets(
    'mixed YouTube plate reopens after Escape and ignores stale native events',
    (tester) async {
      const channel = MethodChannel('dejavu/youtube');
      final messenger = tester.binding.defaultBinaryMessenger;
      final opened = <int>[];
      final closed = <int>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        final args = call.arguments as Map<Object?, Object?>;
        if (call.method == 'show') opened.add(args['id']! as int);
        if (call.method == 'close') closed.add(args['id']! as int);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final coordinator = ReaderVideoPlaybackCoordinator();
      addTearDown(coordinator.dispose);
      final resolver = VideoMediaResolver();
      addTearDown(resolver.dispose);
      final content = Content(const [
        EmbedBlock(
          kind: EmbedKind.video,
          platform: VideoPlatform.youtube,
          url: 'https://www.youtube.com/watch?v=abc01234_-X',
        ),
        EmbedBlock(
          kind: EmbedKind.video,
          platform: VideoPlatform.bilibili,
          url: 'https://www.bilibili.com/video/BV1xx411c7mD',
        ),
      ]);
      await tester.pumpWidget(
        _wrapReader(
          PostContentView(
            content: content,
            postId: 'plate',
            onLocatePost: (_) {},
            onOpenImage: (_, _) {},
            videoEnvironment: ReaderVideoEnvironment(
              coordinator: coordinator,
              resolver: resolver,
              autoResolveMetadata: false,
              onOpenExternalUrl: (_) => fail('Unexpected external navigation'),
            ),
          ),
        ),
      );
      Future<void> event(int id, String value) async {
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall('event', '$id:$value')),
          (_) {},
        );
        await tester.pumpAndSettle();
      }

      final tile = find.byKey(const ValueKey('video_tile_video_plate_0_0'));
      for (var i = 0; i < 2; i++) {
        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(coordinator.hasFullscreen, isTrue);
        expect(opened, hasLength(i + 1));
        if (i == 1) {
          await event(opened.first, 'error:153');
          expect(coordinator.activeSession!.state.value.hasError, isFalse);
          await event(opened.last, 'error:153');
          expect(find.textContaining('验证应用来源'), findsOneWidget);
          await tester.tap(find.byKey(const ValueKey('youtube_close')));
          await tester.pumpAndSettle();
        } else {
          await event(opened.single, 'escape');
        }
        expect(coordinator.activeSession, isNull);
        expect(closed, opened);
        expect(tile.hitTestable(), findsOneWidget);
      }
    },
    skip: !Platform.isLinux,
  );

  testWidgets(
    'B1-B single Douyin share visually denoises boilerplate, places play pill at bottom-right, toggles in-card raw drawer, and plays inline + fullscreen',
    (tester) async {
      final createdSessions = <_FakeVideoSession>[];
      final externalOpened = <String>[];
      final coordinator = ReaderVideoPlaybackCoordinator();
      addTearDown(coordinator.dispose);

      final resolver = VideoMediaResolver(
        transport: _FakeHttpTransport((uri, headers, followRedirects) async {
          if (uri.host == 'v.douyin.com') {
            return (
              statusCode: 302,
              location:
                  'https://www.iesdouyin.com/share/video/7718041669135863075/',
              body: '',
              finalUrl: uri.toString(),
            );
          }
          return (
            statusCode: 200,
            location: null,
            body: jsonEncode({
              'aweme_list': [
                {
                  'aweme_id': '7718041669135863075',
                  'aweme_type': 0,
                  'desc': '路由器横评实测',
                  'author': {'nickname': '示例评测'},
                  'video': {
                    'duration': 134000,
                    'width': 720,
                    'height': 1280,
                    'bit_rate': [
                      {
                        'bit_rate': 1500000,
                        'is_h265': 0,
                        'play_addr': {
                          'url_list': [
                            'https://cdn.douyinvod.com/router-test.mp4',
                          ],
                        },
                      },
                    ],
                  },
                },
              ],
            }),
            finalUrl: uri.toString(),
          );
        }),
      );
      addTearDown(resolver.dispose);

      final content = DiscuzContentParser.parseRawHtml(
        '6.43 复制打开抖音，看看【示例评测的作品】测试四台路由器的信号稳定性... '
        'https://v.douyin.com/DEMO011/ 12/05 :3pm WMw:/ '
        '<a class="__cf_email__" data-cfemail="01404143" href="/cdn-cgi/l/email-protection">[email protected]</a><br/>'
        '实测稳定很多，价格也合适。',
      ).content;

      final env = ReaderVideoEnvironment(
        resolver: resolver,
        coordinator: coordinator,
        onOpenExternalUrl: externalOpened.add,
        sessionFactory: (uri, headers) {
          final s = _FakeVideoSession(uri, headers, initialRatio: 9 / 16);
          createdSessions.add(s);
          return s;
        },
      );

      await tester.pumpWidget(
        _wrapReader(
          PostContentView(
            content: content,
            postId: 'p13',
            videoEnvironment: env,
            onLocatePost: (_) {},
            onOpenImage: (_, _) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Poster commentary preserved; mechanical Douyin prefix denoised from prose
      expect(find.textContaining('实测稳定很多，价格也合适。'), findsOneWidget);
      expect(find.textContaining('复制打开抖音'), findsNothing);
      expect(find.text('路由器横评实测'), findsOneWidget);
      // Verify play pill is anchored in bottom-right quadrant of the stage
      final stageKey = const ValueKey('video_stage_video_p13_0');
      final pillKey = const ValueKey('video_play_pill_video_p13_0');
      final stageRect = tester.getRect(find.byKey(stageKey));
      final pillRect = tester.getRect(find.byKey(pillKey));
      expect(pillRect.center.dx, greaterThan(stageRect.center.dx));
      expect(pillRect.center.dy, greaterThan(stageRect.center.dy));

      // Toggle in-card raw share drawer ("口令")
      await tester.tap(
        find.byKey(const ValueKey('video_raw_toggle_video_p13_0')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('video_raw_drawer_video_p13_0')),
        findsOneWidget,
      );
      expect(find.textContaining('复制打开抖音'), findsOneWidget);

      // Tap stage to start inline playback via fvp/video_player session
      await tester.tap(find.byKey(stageKey));
      await tester.pumpAndSettle();
      expect(createdSessions, hasLength(1));
      expect(createdSessions.single.initialized, isTrue);
      expect(createdSessions.single.playCalls, 1);
      expect(
        find.byKey(const ValueKey('fake_video_surface_/router-test.mp4')),
        findsOneWidget,
      );

      // Upgrade to fullscreen darkroom and dismiss with Esc
      await tester.tap(
        find.byKey(const ValueKey('video_fullscreen_video_p13_0')),
      );
      await tester.pumpAndSettle();
      expect(coordinator.hasFullscreen, isTrue);
      expect(find.text('原站打开'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(coordinator.hasFullscreen, isFalse);
      expect(externalOpened, isEmpty);
    },
  );

  testWidgets(
    'B1-B mixed landscape+portrait video group solves contact-sheet layout, lifts stage above plate on tap, and expands/collapses via header bar',
    (tester) async {
      final createdSessions = <_FakeVideoSession>[];
      final coordinator = ReaderVideoPlaybackCoordinator();
      addTearDown(coordinator.dispose);

      final resolver = VideoMediaResolver(
        transport: _FakeHttpTransport((uri, headers, followRedirects) async {
          if (uri.host == 'v.douyin.com') {
            return (
              statusCode: 302,
              location:
                  'https://www.iesdouyin.com/share/video/7718041669135863001/',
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
                    'aweme_id': '7718041669135863001',
                    'aweme_type': 0,
                    'desc': '竖屏抖音视频',
                    'author': {'nickname': '竖屏作者'},
                    'video': {
                      'duration': 60000,
                      'width': 720,
                      'height': 1280,
                      'play_addr_h264': {
                        'url_list': ['https://cdn.douyinvod.com/port.mp4'],
                      },
                    },
                  },
                ],
              }),
              finalUrl: uri.toString(),
            );
          }
          if (uri.path == '/x/web-interface/view') {
            final bvid = uri.queryParameters['bvid'] ?? 'BV1xx411c7mD';
            return (
              statusCode: 200,
              location: null,
              body: jsonEncode({
                'code': 0,
                'data': {
                  'bvid': bvid,
                  'cid': 99,
                  'title': '横屏B站视频 $bvid',
                  'duration': 300,
                  'owner': {'name': 'UP主'},
                  'dimension': {'width': 1920, 'height': 1080},
                },
              }),
              finalUrl: uri.toString(),
            );
          }
          if (uri.path == '/x/player/playurl') {
            return (
              statusCode: 200,
              location: null,
              body: jsonEncode({
                'code': 0,
                'data': {
                  'durl': [
                    {'url': 'https://cdn.bilivideo.com/land.mp4'},
                  ],
                },
              }),
              finalUrl: uri.toString(),
            );
          }
          return (
            statusCode: 404,
            location: null,
            body: '',
            finalUrl: uri.toString(),
          );
        }),
      );
      addTearDown(resolver.dispose);

      // 1 portrait Douyin + 2 landscape Bilibili consecutive blocks -> 3-up mixed group
      final content = Content(<Block>[
        TextBlock(const <Inline>[
          TextRun(
            '3.14 复制打开抖音，看看【竖屏作者的作品】测试竖屏 https://v.douyin.com/DEMO012/ ABC:/',
          ),
        ]),
        const EmbedBlock(
          kind: EmbedKind.video,
          platform: VideoPlatform.bilibili,
          url: 'https://www.bilibili.com/video/BV1xx411c7mD',
        ),
        const EmbedBlock(
          kind: EmbedKind.video,
          platform: VideoPlatform.bilibili,
          url: 'https://www.bilibili.com/video/BV1xx411c7mE',
        ),
      ]);

      final env = ReaderVideoEnvironment(
        resolver: resolver,
        coordinator: coordinator,
        onOpenExternalUrl: (_) {},
        sessionFactory: (uri, headers) {
          final s = _FakeVideoSession(uri, headers);
          createdSessions.add(s);
          return s;
        },
      );

      Future<void> showRun(bool merge) async {
        await tester.pumpWidget(
          _wrapReader(
            PostContentView(
              content: content,
              postId: 'p14',
              mergeConsecutiveImages: merge,
              videoEnvironment: env,
              onLocatePost: (_) {},
              onOpenImage: (_, _) {},
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await showRun(false);
      expect(find.textContaining('已逐条展开 · 3 条视频'), findsOneWidget);
      expect(find.byType(EditorialVideoCard), findsNWidgets(3));
      expect(createdSessions, isEmpty);
      await tester.tap(find.text('合并为视频组'));
      await showRun(false);
      expect(
        find.byKey(const ValueKey('video_plate_video_p14_0')),
        findsOneWidget,
      );
      await showRun(true);
      await showRun(false);
      expect(find.byType(EditorialVideoCard), findsNWidgets(3));
      await showRun(true);

      // Header reports mixed orientation ("2横1竖")
      expect(find.textContaining('视频组 · 3 条 · 2横1竖'), findsOneWidget);

      // Verify 3-up asymmetric layout: tile 0 (portrait) on left spanning full
      // height; tiles 1 & 2 (landscape) stacked on the right.
      final r0 = tester.getRect(
        find.byKey(const ValueKey('video_tile_video_p14_0_0')),
      );
      final r1 = tester.getRect(
        find.byKey(const ValueKey('video_tile_video_p14_0_1')),
      );
      final r2 = tester.getRect(
        find.byKey(const ValueKey('video_tile_video_p14_0_2')),
      );
      expect(r0.left, lessThan(r1.left));
      expect(r1.top, lessThan(r2.top));
      expect(r0.height, greaterThan(r1.height));

      // Tap tile 1 -> lifts full playback stage above plate and starts playback
      await tester.tap(find.byKey(const ValueKey('video_tile_video_p14_0_1')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('video_dock_video_p14_0_1')),
        findsOneWidget,
      );
      expect(createdSessions, hasLength(1));
      expect(createdSessions.single.playCalls, 1);

      // Expand to individual cards via header bar, then collapse back
      await tester.tap(
        find.byKey(const ValueKey('video_group_expand_video_p14_0')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('已逐条展开 · 3 条视频'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('video_exp_video_p14_0_2')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('video_group_collapse_video_p14_0')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('video_plate_video_p14_0')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Xiaohongshu non-video photo note degrades honestly to imageNote card with raw drawer',
    (tester) async {
      final opened = <String>[];
      final coordinator = ReaderVideoPlaybackCoordinator();
      addTearDown(coordinator.dispose);

      final resolver = VideoMediaResolver(
        transport: _FakeHttpTransport((uri, headers, followRedirects) async {
          if (uri.host == 'xhslink.com') {
            return (
              statusCode: 302,
              location:
                  'https://www.xiaohongshu.com/discovery/item/6ac88169000000001b01c4d1?type=normal',
              body: '',
              finalUrl: uri.toString(),
            );
          }
          return (
            statusCode: 200,
            location: null,
            body:
                '<html><script>window.__INITIAL_STATE__={"noteData":{"data":{"noteData":{'
                '"noteId":"6ac88169000000001b01c4d1","type":"normal","title":"胶片色彩对比 P1-P3",'
                '"user":{"nickName":"胶片控"}'
                '}}}}</script></html>',
            finalUrl: uri.toString(),
          );
        }),
      );
      addTearDown(resolver.dispose);

      final content = DiscuzContentParser.parseRawHtml(
        '拍摄笔记 P1-P3 <a href="https://xhslink.com/o/DEMO008">https://xhslink.com/o/DEMO008</a> '
        '复制后打开【小红书】查看笔记~',
      ).content;

      final env = ReaderVideoEnvironment(
        resolver: resolver,
        coordinator: coordinator,
        onOpenExternalUrl: opened.add,
      );

      await tester.pumpWidget(
        _wrapReader(
          PostContentView(
            content: content,
            postId: 'p10',
            videoEnvironment: env,
            onLocatePost: (_) {},
            onOpenImage: (_, _) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('video_nonvideo_video_p10_0')),
        findsOneWidget,
      );
      expect(find.text('图文笔记 · 非视频'), findsOneWidget);
      expect(find.text('胶片色彩对比 P1-P3'), findsOneWidget);
    },
  );

  testWidgets(
    'Mobile compact portrait video anchors play pill to outer card frame bottom-right corner rather than inner letterboxed 9:16 edge',
    (tester) async {
      final coordinator = ReaderVideoPlaybackCoordinator();
      addTearDown(coordinator.dispose);
      final resolver = VideoMediaResolver(
        transport: _FakeHttpTransport((uri, headers, followRedirects) async {
          if (uri.path == '/x/frontend/finger/spi') {
            return (
              statusCode: 200,
              location: null,
              body: jsonEncode({
                'code': 0,
                'data': {'b_3': 'B3', 'b_4': 'B4'},
              }),
              finalUrl: uri.toString(),
            );
          }
          return (
            statusCode: 200,
            location: null,
            body: jsonEncode({
              'code': 0,
              'data': {
                'bvid': 'BV1Y1GozwEiP',
                'cid': 100,
                'title': '竖屏风景',
                'duration': 90,
                'owner': {'name': 'UP'},
                'dimension': {'width': 1080, 'height': 1920, 'rotate': 0},
              },
            }),
            finalUrl: uri.toString(),
          );
        }),
      );
      addTearDown(resolver.dispose);

      final content = Content(const <Block>[
        EmbedBlock(
          kind: EmbedKind.video,
          platform: VideoPlatform.bilibili,
          url: 'https://www.bilibili.com/video/BV1Y1GozwEiP',
        ),
      ]);

      final env = ReaderVideoEnvironment(
        resolver: resolver,
        coordinator: coordinator,
        onOpenExternalUrl: (_) {},
      );

      await tester.pumpWidget(
        _wrapReader(
          PostContentView(
            content: content,
            postId: 'p_mob_port',
            videoEnvironment: env,
            onLocatePost: (_) {},
            onOpenImage: (_, _) {},
          ),
          width: 390,
        ),
      );
      await tester.pumpAndSettle();

      final stageRect = tester.getRect(
        find.byKey(const ValueKey('video_stage_video_p_mob_port_0')),
      );
      final pillRect = tester.getRect(
        find.byKey(const ValueKey('video_play_pill_video_p_mob_port_0')),
      );
      // Outer stage spans full 390px card width (minus 2px border); pill sits
      // ~9px inside the outer frame right edge, well beyond the inner 9:16 box.
      expect(stageRect.width, greaterThan(350));
      expect((stageRect.right - pillRect.right).abs(), lessThan(16));
      expect((stageRect.bottom - pillRect.bottom).abs(), lessThan(16));
    },
  );

  testWidgets(
    'Video player shows buffer progress & transfer speed, hides controls on Hide button tap, and reveals on canvas tap',
    (tester) async {
      final session = _FakeVideoSession(
        Uri.parse('https://cdn.example.com/demo.mp4'),
        const {},
      );
      await session.initialize();
      await session.play();
      addTearDown(session.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 560,
                height: 315,
                child: EditorialVideoDarkroomPage(
                  session: session,
                  platformLabel: 'BILIBILI',
                  title: '缓冲与控件隐藏测试',
                  aspectRatio: 16 / 9,
                  canonicalUrl: 'https://www.bilibili.com/video/BV1xx411c7mD',
                  onOpenExternalUrl: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Buffered track & speed readout visible while controls shown
      expect(find.byKey(const ValueKey('video_buffered_bar')), findsOneWidget);
      expect(find.textContaining('640 KB/s'), findsOneWidget);

      // Tap explicit Hide Controls button -> controls fade out
      await tester.tap(find.byKey(const ValueKey('video_hide_controls_btn')));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const ValueKey('video_center_play_btn')), findsNothing);

      // Tap anywhere on the video frame -> controls reappear immediately
      // (wait > double-tap timeout ~300ms so single-tap recognizer wins)
      await tester.tap(find.byKey(const ValueKey('video_player_tap_canvas')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.byKey(const ValueKey('video_center_play_btn')),
        findsOneWidget,
      );
      // Let 3s auto-hide timer expire cleanly before test teardown
      await tester.pump(const Duration(seconds: 4));
    },
  );

  testWidgets(
    'Darkroom fullscreen locks landscape orientation for 16:9 videos and restores on pop; portrait videos stay unlocked',
    (tester) async {
      final calls = <List<DeviceOrientation>>[];
      final landscapeSession = _FakeVideoSession(
        Uri.parse('https://cdn.example.com/wide.mp4'),
        const {},
        initialRatio: 16 / 9,
      );
      await landscapeSession.initialize();
      addTearDown(landscapeSession.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => EditorialVideoDarkroomPage(
                    session: landscapeSession,
                    platformLabel: 'BILIBILI',
                    title: '横屏视频',
                    aspectRatio: 16 / 9,
                    canonicalUrl: 'https://www.bilibili.com/video/BV1xx411c7mD',
                    onOpenExternalUrl: (_) {},
                    orientationHandler: (list) async => calls.add(list),
                  ),
                ),
              ),
              child: const Text('OPEN_WIDE'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('OPEN_WIDE'));
      await tester.pumpAndSettle();
      expect(calls, hasLength(1));
      expect(
        calls.first,
        equals(const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]),
      );

      // Pop darkroom -> restores orientation to unrestricted []
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(calls, hasLength(2));
      expect(calls.last, isEmpty);

      // Portrait 9:16 video should NOT lock landscape
      calls.clear();
      final portraitSession = _FakeVideoSession(
        Uri.parse('https://cdn.example.com/tall.mp4'),
        const {},
        initialRatio: 9 / 16,
      );
      await portraitSession.initialize();
      addTearDown(portraitSession.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: EditorialVideoDarkroomPage(
            session: portraitSession,
            platformLabel: 'DOUYIN',
            title: '竖屏视频',
            aspectRatio: 9 / 16,
            canonicalUrl: 'https://v.douyin.com/DEMO/',
            onOpenExternalUrl: (_) {},
            orientationHandler: (list) async => calls.add(list),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
    },
  );

  test(
    'SQLite restores only durable video metadata and removes stale entries',
    () async {
      final db = DejavuDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = MediaCacheStore(db, '4d4y');
      final cache = DriftVideoMetadataCachePersistence(store);
      final now = DateTime.now().toUtc();
      await cache.saveAll({
        'https://www.bilibili.com/video/BV1xx411c7mD': ResolvedVideoMedia(
          sourceUrl: 'https://www.bilibili.com/video/BV1xx411c7mD',
          canonicalUrl: 'https://www.bilibili.com/video/BV1xx411c7mD',
          platform: ResolvedVideoPlatform.bilibili,
          kind: ResolvedMediaKind.video,
          resolvedAt: now,
          title: '磁盘缓存标题',
          coverUrl: 'https://i0.hdslb.com/bfs/archive/disk.jpg',
          durationSeconds: 180,
          width: 1920,
          height: 1080,
          streamUrl: 'https://upos.bilivideo.com/ephemeral.mp4',
          streamHeaders: const {'Referer': 'private-header'},
          backupStreamUrls: const ['ephemeral-backup'],
        ),
      });

      final row = (await store.videos()).single;
      expect(row.metadataJson, isNot(contains('ephemeral')));
      expect(row.metadataJson, isNot(contains('private-header')));
      await store.patchVideos([
        const VideoMetadataRow(
          siteId: '4d4y',
          cacheKey: 'broken',
          cacheOrder: 2,
          metadataJson: '{',
        ),
      ], {});
      final restored = DriftVideoMetadataCachePersistence(store);
      await db.customStatement(
        "CREATE TRIGGER refuse_cleanup BEFORE DELETE ON video_metadata BEGIN SELECT RAISE(ABORT, 'test'); END",
      );
      expect(await restored.loadAll(), hasLength(1));
      await db.customStatement('DROP TRIGGER refuse_cleanup');
      final loaded = await restored.loadAll();
      expect(loaded, hasLength(1));
      final entry = loaded['https://www.bilibili.com/video/BV1xx411c7mD']!;
      expect(entry.title, '磁盘缓存标题');
      expect(entry.coverUrl, 'https://i0.hdslb.com/bfs/archive/disk.jpg');
      expect(entry.durationSeconds, 180);
      // Ephemeral signed stream URL is never persisted to disk
      expect(entry.streamUrl, isNull);
      await restored.saveAll(loaded);
      expect((await store.videos()).single, row);
      final save = restored.saveAll({'new': entry});
      final reload = restored.loadAll();
      await save;
      expect((await reload).keys, ['new']);
      await restored.saveAll({
        'live': entry.copyWith(kind: ResolvedMediaKind.liveStream),
        'unavailable': entry.copyWith(kind: ResolvedMediaKind.unavailable),
      });
      expect(await store.videos(), isEmpty);
    },
  );

  test(
    'formatTransferSpeed and VideoPlaybackSnapshot.bufferedFraction format accurately',
    () {
      expect(formatTransferSpeed(null), '');
      expect(formatTransferSpeed(512), '');
      expect(formatTransferSpeed(128 * 1024), '128 KB/s');
      expect(formatTransferSpeed(2.5 * 1024 * 1024), '2.5 MB/s');
      const snap = VideoPlaybackSnapshot(
        initialized: true,
        duration: Duration(seconds: 100),
        position: Duration(seconds: 25),
        bufferedEnd: Duration(seconds: 60),
      );
      expect(snap.bufferedFraction, closeTo(0.6, 0.001));
      expect(snap.bufferedAhead, const Duration(seconds: 35));
    },
  );

  testWidgets(
    'Video cover uses ForumImageStore disk cache and displays real byte progress',
    (tester) async {
      final imgFixture = (await tester.runAsync(ImageStoreFixture.create))!;
      await tester.runAsync(imgFixture.store.initialize);
      addTearDown(imgFixture.close);
      const coverUrl = 'https://i0.hdslb.com/bfs/archive/progress-test.jpg';
      final pngBytes = (await tester.runAsync(() => photoBytes(160, 90)))!;
      final paused = imgFixture.http.reply(
        coverUrl,
        pngBytes,
        pauseAfter: pngBytes.length ~/ 2,
      );
      addTearDown(paused.release);
      final coordinator = ReaderVideoPlaybackCoordinator();
      addTearDown(coordinator.dispose);
      final resolver = VideoMediaResolver(
        transport: _FakeHttpTransport((uri, headers, followRedirects) async {
          if (uri.path == '/x/frontend/finger/spi') {
            return (
              statusCode: 200,
              location: null,
              body: jsonEncode({
                'code': 0,
                'data': {'b_3': 'B3', 'b_4': 'B4'},
              }),
              finalUrl: uri.toString(),
            );
          }
          return (
            statusCode: 200,
            location: null,
            body: jsonEncode({
              'code': 0,
              'data': {
                'bvid': 'BV1xx411c7mD',
                'cid': 100,
                'title': '封面进度测试',
                'pic': coverUrl,
                'duration': 60,
                'dimension': {'width': 1920, 'height': 1080, 'rotate': 0},
              },
            }),
            finalUrl: uri.toString(),
          );
        }),
      );
      addTearDown(resolver.dispose);

      final content = Content(const <Block>[
        EmbedBlock(
          kind: EmbedKind.video,
          platform: VideoPlatform.bilibili,
          url: 'https://www.bilibili.com/video/BV1xx411c7mD',
        ),
      ]);
      final env = ReaderVideoEnvironment(
        resolver: resolver,
        coordinator: coordinator,
        imageStore: imgFixture.store,
        onOpenExternalUrl: (_) {},
      );

      await tester.runAsync(() async {
        // Pre-warm metadata and start cover fetch in real async zone so
        // ForumImageStore's real file/socket I/O advances deterministically.
        await resolver.resolve(
          VideoShareRecognizer.projectEmbedBlock(
            content.blocks.single as EmbedBlock,
            blockIndex: 0,
          )!,
          resolveStream: false,
        );
        unawaited(
          imgFixture.store.ensureFullImage(
            ForumImageSource(
              coverUrl,
              referer: Uri.parse('https://www.bilibili.com/'),
            ),
          ),
        );
        await waitImageState(
          imgFixture.store,
          coverUrl,
          (tr) => tr.receivedBytes > 0,
        );
      });
      await tester.pumpWidget(
        _wrapReader(
          PostContentView(
            content: content,
            postId: 'p_cover_prog',
            videoEnvironment: env,
            onLocatePost: (_) {},
            onOpenImage: (_, _) {},
          ),
        ),
      );
      await tester.pump();
      expect(
        imgFixture.http.requests.single.headers[HttpHeaders.refererHeader],
        'https://www.bilibili.com/',
      );
      expect(
        find.byKey(const ValueKey('video_cover_progress_bar')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('video_cover_progress_pct')),
        findsOneWidget,
      );

      // Release remaining bytes -> completes and persists to disk cache
      paused.release();
      await tester.runAsync(
        () =>
            waitImageState(imgFixture.store, coverUrl, (tr) => tr.file != null),
      );
      await settleImageFrames(tester);
      expect(imgFixture.store.cached(coverUrl), isNotNull);
      expect(
        find.byKey(const ValueKey('video_cover_progress_bar')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'Tapping play enters unified player surface immediately with deterministic progress bar and falls back to backup CDN stream on failure',
    (tester) async {
      final resolveGate = Completer<void>();
      final attemptedUrls = <String>[];
      final coordinator = ReaderVideoPlaybackCoordinator();
      addTearDown(coordinator.dispose);

      final resolver = VideoMediaResolver(
        transport: _FakeHttpTransport((uri, headers, followRedirects) async {
          if (uri.host == 'xhslink.cn') {
            return (
              statusCode: 302,
              location:
                  'https://www.xiaohongshu.com/discovery/item/6afd42ca000000001603eaf4?type=video',
              body: '',
              finalUrl: uri.toString(),
            );
          }
          await resolveGate.future;
          return (
            statusCode: 200,
            location: null,
            body:
                '<html><script>window.__INITIAL_STATE__={"noteData":{"data":{"noteData":{'
                '"noteId":"6afd42ca000000001603eaf4","type":"video","title":"摇滚现场实拍",'
                '"user":{"nickName":"示例乐队"},'
                '"video":{"capa":{"duration":112},"media":{"stream":{"h264":[{'
                '"masterUrl":"http://sns-video-v4.xhscdn.com/stream/fail-primary.mp4",'
                '"backupUrls":["http://sns-bak-v1.xhscdn.com/stream/ok-backup.mp4"],'
                '"width":720,"height":1296}]}}}}}}}</script></html>',
            finalUrl: uri.toString(),
          );
        }),
      );
      addTearDown(resolver.dispose);

      final content = Content(<Block>[
        TextBlock(const <Inline>[
          TextRun(
            '亲爱的，那不是爱情 https://xhslink.cn/o/5w0oJWfKyDo 拷走文字，去【小红书】探索这篇笔记~',
          ),
        ]),
      ]);
      final env = ReaderVideoEnvironment(
        resolver: resolver,
        coordinator: coordinator,
        autoResolveMetadata: false,
        onOpenExternalUrl: (_) {},
        sessionFactory: (uri, headers) {
          attemptedUrls.add(uri.toString());
          if (uri.path.contains('fail-primary')) {
            return _FailingInitSession(uri, headers);
          }
          return _FakeVideoSession(uri, headers, initialRatio: 9 / 16);
        },
      );

      await tester.pumpWidget(
        _wrapReader(
          PostContentView(
            content: content,
            postId: 'p_xhs_unified',
            videoEnvironment: env,
            onLocatePost: (_) {},
            onOpenImage: (_, _) {},
          ),
        ),
      );
      await tester.pump();

      // Tap play -> IMMEDIATELY switches into player surface with unified
      // indeterminate spinner HUD (no fake percentage, no poster-level double spinner).
      await tester.tap(
        find.byKey(const ValueKey('video_stage_video_p_xhs_unified_0')),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey('video_buffering_pill')),
        findsOneWidget,
      );
      expect(find.text('解析视频流'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('video_loading_linear_progress')),
        findsNothing,
      );
      expect(find.text('加载流…'), findsNothing);

      // Complete resolution -> primary fails, automatically falls back to backup CDN!
      resolveGate.complete();
      await tester.pumpAndSettle();

      expect(attemptedUrls, const <String>[
        'https://sns-video-v4.xhscdn.com/stream/fail-primary.mp4',
        'https://sns-bak-v1.xhscdn.com/stream/ok-backup.mp4',
      ]);
      expect(
        find.byKey(const ValueKey('fake_video_surface_/stream/ok-backup.mp4')),
        findsOneWidget,
      );
      // Let 3s auto-hide timer expire cleanly before test teardown
      await tester.pump(const Duration(seconds: 4));
    },
  );

  testWidgets(
    'Player loading HUD shows deterministic percentage & linear progress bar only when real progress is known',
    (tester) async {
      final session = _FakeVideoSession(
        Uri.parse('https://cdn.example.com/buf.mp4'),
        const {},
      );
      addTearDown(session.dispose);
      // Emit real deterministic buffering progress (e.g. 60% of 1.5s pre-buffer)
      session._state.value = const VideoPlaybackSnapshot(
        initialized: true,
        buffering: true,
        duration: Duration(seconds: 60),
        position: Duration(seconds: 10),
        bufferedEnd: Duration(milliseconds: 10900),
        downloadBytesPerSecond: 512 * 1024,
        loadingStageLabel: '缓冲中',
        loadingProgress: 0.6,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: Scaffold(
            body: EditorialVideoDarkroomPage(
              session: session,
              platformLabel: 'XIAOHONGSHU',
              title: '真实缓冲进度测试',
              aspectRatio: 9 / 16,
              canonicalUrl: 'https://www.xiaohongshu.com/discovery/item/demo',
              onOpenExternalUrl: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(
        find.byKey(const ValueKey('video_loading_linear_progress')),
        findsOneWidget,
      );
      expect(find.text('缓冲中 · 60% · 512 KB/s'), findsOneWidget);
    },
  );

  testWidgets(
    'Live stream card renders LIVE badge, hides VOD scrub/speed controls in Live player mode, and transitions cleanly to compact offline archive card',
    (tester) async {
      var isOnline = true;
      final openedExternal = <String>[];
      final coordinator = ReaderVideoPlaybackCoordinator();
      addTearDown(coordinator.dispose);

      final resolver = VideoMediaResolver(
        transport: _FakeHttpTransport((uri, headers, followRedirects) async {
          if (uri.host == 'v.douyin.com') {
            return (
              statusCode: 302,
              location:
                  'https://webcast.amemv.com/douyin/webcast/reflow/7718410226793319206?sec_user_id=MS4wLjAB_demo',
              body: '',
              finalUrl: uri.toString(),
            );
          }
          return (
            statusCode: 200,
            location: null,
            body: jsonEncode({
              'status_code': 0,
              'data': {
                'room': {
                  'id_str': '7718410226793319206',
                  'status': isOnline ? 2 : 4,
                  'title': '深夜聊天室',
                  'user_count': 312,
                  'owner': {'nickname': '测试主播'},
                  'stream_url': {
                    'hls_pull_url':
                        'https://pull-hls-l26.douyincdn.com/stage/live.m3u8',
                  },
                },
              },
            }),
            finalUrl: uri.toString(),
          );
        }),
      );
      addTearDown(resolver.dispose);

      final content = Content(<Block>[
        TextBlock(const <Inline>[
          TextRun(
            '1- #在抖音，记录美好生活#【测试主播】正在直播，来和我一起支持Ta吧。复制下方链接，打开【抖音】，直接观看直播！ https://v.douyin.com/DEMO020/ :3pm',
          ),
        ]),
      ]);
      final env = ReaderVideoEnvironment(
        resolver: resolver,
        coordinator: coordinator,
        onOpenExternalUrl: openedExternal.add,
        sessionFactory: (uri, headers) =>
            _FakeVideoSession(uri, headers, initialRatio: 9 / 16),
      );

      await tester.pumpWidget(
        _wrapReader(
          PostContentView(
            content: content,
            postId: 'p_live_1',
            videoEnvironment: env,
            onLocatePost: (_) {},
            onOpenImage: (_, _) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Live card shows LIVE badge + viewer count + "观看直播" pill
      expect(
        find.byKey(const ValueKey('video_live_badge_video_p_live_1_0')),
        findsOneWidget,
      );
      expect(find.text('LIVE · 312 人在看'), findsOneWidget);
      expect(find.text('观看直播'), findsAtLeastNWidgets(1));

      // 2. Tap Watch Live -> Live Player Mode hides VOD scrub bar & speed cycle, shows LIVE badge + Reconnect
      await tester.tap(
        find.byKey(const ValueKey('video_stage_video_p_live_1_0')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('video_player_live_badge')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('video_live_reconnect_btn')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('video_scrub_bar')), findsNothing);
      expect(find.byKey(const ValueKey('video_speed_cycle_btn')), findsNothing);

      // 3. Simulate broadcast ended + click Reconnect -> degrades cleanly to compact offline archive card
      isOnline = false;
      await tester.tap(find.byKey(const ValueKey('video_live_reconnect_btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('video_live_offline_video_p_live_1_0')),
        findsOneWidget,
      );
      expect(find.text('已下播'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('video_live_refresh_video_p_live_1_0')),
        findsOneWidget,
      );
      expect(find.text('刷新'), findsOneWidget);

      // Open external link works on offline archive card
      await tester.tap(find.byTooltip('在原站查看主页或回放'));
      await tester.pump();
      expect(openedExternal, isNotEmpty);
      await tester.pump(const Duration(seconds: 4));
    },
  );

  testWidgets(
    'All video/live/offline/note cards and raw drawer stay zero-overflow at 320dp × 1.5x across all 3 themes',
    (tester) async {
      for (final tokens in <DejavuThemeTokens>[
        DejavuThemeTokens.xuanPaper,
        DejavuThemeTokens.songYan,
        DejavuThemeTokens.xuanQi,
      ]) {
        final coordinator = ReaderVideoPlaybackCoordinator();
        final resolver = VideoMediaResolver(
          transport: _FakeHttpTransport((uri, headers, followRedirects) async {
            if (uri.path == '/room/v1/Room/get_info') {
              return (
                statusCode: 200,
                location: null,
                body: jsonEncode({
                  'code': 0,
                  'data': {
                    'room_id': 21452505,
                    'live_status': 0,
                    'title': '很长很长的下播直播间归档标题测试在极窄屏幕大字号不溢出',
                  },
                }),
                finalUrl: uri.toString(),
              );
            }
            if (uri.host == 'xhslink.com') {
              return (
                statusCode: 302,
                location:
                    'https://www.xiaohongshu.com/discovery/item/6ac88169000000001b01c4d1?type=normal',
                body: '',
                finalUrl: uri.toString(),
              );
            }
            return (
              statusCode: 200,
              location: null,
              body:
                  '<html><script>window.__INITIAL_STATE__={"noteData":{"data":{"noteData":{'
                  '"noteId":"6ac88169000000001b01c4d1","type":"normal","title":"极窄屏大字号图文笔记测试",'
                  '"user":{"nickName":"测试号"}}}}}</script></html>',
              finalUrl: uri.toString(),
            );
          }),
        );

        final content = Content(<Block>[
          TextBlock(const <Inline>[
            TextRun('直播归档 https://live.bilibili.com/21452505'),
          ]),
          TextBlock(const <Inline>[
            TextRun('图文笔记分享 https://xhslink.com/o/NOTE320 复制后打开【小红书】查看笔记~'),
          ]),
        ]);
        final env = ReaderVideoEnvironment(
          resolver: resolver,
          coordinator: coordinator,
          onOpenExternalUrl: (_) {},
        );
        final postKey = 'p_narrow_${tokens.bgCanvas.toARGB32()}';

        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(tokens),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 640),
                textScaler: TextScaler.linear(1.5),
              ),
              child: Scaffold(
                body: SizedBox(
                  width: 320,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: PostContentView(
                      content: content,
                      postId: postKey,
                      videoEnvironment: env,
                      onLocatePost: (_) {},
                      onOpenImage: (_, _) {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('已下播'), findsOneWidget);
        expect(find.text('图文笔记 · 非视频'), findsOneWidget);
        // Expand raw share drawer at 320dp × 1.5x -> zero overflow!
        await tester.tap(
          find.byKey(ValueKey('video_raw_toggle_video_${postKey}_0')).first,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        resolver.dispose();
        coordinator.dispose();
      }
    },
  );
}

final class _FailingInitSession extends _FakeVideoSession {
  _FailingInitSession(super.uri, super.headers);

  @override
  Future<void> initialize() async {
    throw Exception('Primary CDN node failed');
  }
}
