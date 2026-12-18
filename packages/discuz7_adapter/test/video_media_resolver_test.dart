import 'dart:async';
import 'dart:convert';

import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

final class _FakeVideoTransport
    implements VideoHttpTransport, VideoHttpPostTransport {
  _FakeVideoTransport(this._handler, {this.postHandler});

  final Future<
    ({int statusCode, String? location, String body, String finalUrl})
  >
  Function(Uri uri, Map<String, String> headers, bool followRedirects)
  _handler;

  final Future<
    ({
      int statusCode,
      String? location,
      String body,
      String finalUrl,
      List<String> setCookies,
    })
  >
  Function(Uri uri, Map<String, String> headers, Object? body)?
  postHandler;

  final List<Uri> requestedUris = <Uri>[];
  final List<Uri> postedUris = <Uri>[];
  bool closed = false;

  @override
  Future<({int statusCode, String? location, String body, String finalUrl})>
  get(
    Uri uri, {
    required Map<String, String> headers,
    bool followRedirects = true,
    ForumCancellation? cancellation,
  }) async {
    if (cancellation?.isCancelled ?? false) {
      throw const VideoResolutionCancelledException();
    }
    requestedUris.add(uri);
    final res = await _handler(uri, headers, followRedirects);
    if (cancellation?.isCancelled ?? false) {
      throw const VideoResolutionCancelledException();
    }
    return res;
  }

  @override
  Future<
    ({
      int statusCode,
      String? location,
      String body,
      String finalUrl,
      List<String> setCookies,
    })
  >
  post(
    Uri uri, {
    required Map<String, String> headers,
    Object? body,
    ForumCancellation? cancellation,
  }) async {
    if (cancellation?.isCancelled ?? false) {
      throw const VideoResolutionCancelledException();
    }
    postedUris.add(uri);
    final handler = postHandler;
    if (handler == null) {
      return (
        statusCode: 200,
        location: null,
        body: '{}',
        finalUrl: uri.toString(),
        setCookies: const <String>[],
      );
    }
    return handler(uri, headers, body);
  }

  @override
  void close() {
    closed = true;
  }
}

void main() {
  test(
    'YouTube shares one oEmbed request, no HTML, cookies or stream',
    () async {
      final transport = _FakeVideoTransport((uri, headers, redirects) async {
        expect(uri.host, 'www.youtube.com');
        expect(uri.path, '/oembed');
        expect(
          uri.queryParameters['url'],
          'https://www.youtube.com/watch?v=abc01234_-X',
        );
        expect(headers.containsKey('Cookie'), isFalse);
        expect(redirects, isFalse);
        return (
          statusCode: 200,
          location: null,
          finalUrl: '$uri',
          body: jsonEncode({
            'type': 'video',
            'title': '标题',
            'author_name': '作者',
            'html': '<iframe src="https://example.org"></iframe>',
            'thumbnail_url': 'http://localhost/private',
          }),
        );
      });
      final resolver = VideoMediaResolver(transport: transport);
      addTearDown(resolver.dispose);
      final share = ProjectedVideoShare(
        share: VideoShareRecognizer.recognize(
          'https://youtu.be/abc01234_-X?t=1m&si=tracking',
        )!,
        sourceBlockIndex: 0,
      );
      final cancelled = VideoCancellationToken();
      final first = resolver.resolve(share, cancellation: cancelled);
      final second = resolver.resolve(share, resolveStream: true);
      cancelled.cancel();
      await expectLater(
        first,
        throwsA(isA<VideoResolutionCancelledException>()),
      );
      final media = await second;
      expect(media.platform, ResolvedVideoPlatform.youtube);
      expect(media.title, '标题');
      expect(media.author, '作者');
      expect(
        media.coverUrl,
        'https://i.ytimg.com/vi/abc01234_-X/hqdefault.jpg',
      );
      expect(media.canonicalUrl, endsWith('&t=60'));
      expect(media.candidateStreamUrls, isEmpty);
      expect(jsonEncode(media.toMetadataJson()), isNot(contains('iframe')));
      expect(await resolver.resolve(share), same(media));
      expect(transport.requestedUris, hasLength(1));
    },
  );

  test(
    'Bilibili b23 short link resolves lightweight metadata first, then MP4 stream on play',
    () async {
      final transport = _FakeVideoTransport((
        uri,
        headers,
        followRedirects,
      ) async {
        if (uri.host == 'b23.tv') {
          expect(followRedirects, isFalse);
          return (
            statusCode: 302,
            location: 'https://www.bilibili.com/video/BV1xrC7znEcM?p=2',
            body: '',
            finalUrl: uri.toString(),
          );
        }
        if (uri.path == '/x/frontend/finger/spi') {
          return (
            statusCode: 200,
            location: null,
            body: jsonEncode({
              'code': 0,
              'data': {'b_3': 'TEST-BUVID3', 'b_4': 'TEST-BUVID4'},
            }),
            finalUrl: uri.toString(),
          );
        }
        if (uri.path == '/x/web-interface/view') {
          expect(uri.queryParameters['bvid'], 'BV1xrC7znEcM');
          return (
            statusCode: 200,
            location: null,
            body: jsonEncode({
              'code': 0,
              'data': {
                'bvid': 'BV1xrC7znEcM',
                'cid': 1001,
                'title': '中国县城观察',
                'duration': 615,
                'pic': 'http://i2.hdslb.com/bfs/archive/demo.jpg',
                'owner': {'name': '大象放映室'},
                'dimension': {'width': 1920, 'height': 1080},
                'pages': [
                  {'page': 1, 'cid': 1001},
                  {'page': 2, 'cid': 1002},
                ],
              },
            }),
            finalUrl: uri.toString(),
          );
        }
        if (uri.path == '/x/player/playurl') {
          expect(uri.queryParameters['cid'], '1002');
          return (
            statusCode: 200,
            location: null,
            body: jsonEncode({
              'code': 0,
              'data': {
                'durl': [
                  {'url': 'https://cdn.bilivideo.com/demo-p2.mp4'},
                ],
              },
            }),
            finalUrl: uri.toString(),
          );
        }
        fail('Unexpected URI: $uri');
      });

      final resolver = VideoMediaResolver(transport: transport);
      final share = ProjectedVideoShare(
        share: VideoShareRecognizer.recognize('https://b23.tv/DEMO001')!,
        sourceBlockIndex: 0,
      );

      // 1. Metadata-only pass does NOT hit playurl
      final meta = await resolver.resolve(share, resolveStream: false);
      expect(meta.kind, ResolvedMediaKind.video);
      expect(meta.platform, ResolvedVideoPlatform.bilibili);
      expect(meta.title, '中国县城观察');
      expect(meta.author, '大象放映室');
      expect(meta.coverUrl, 'https://i2.hdslb.com/bfs/archive/demo.jpg');
      expect(meta.durationSeconds, 615);
      expect(meta.aspectRatio, closeTo(16 / 9, 0.01));
      expect(meta.streamUrl, isNull);
      expect(
        transport.requestedUris.any((u) => u.path.contains('playurl')),
        isFalse,
      );

      // 2. Play pass resolves stream with Referer header
      final playable = await resolver.resolve(share, resolveStream: true);
      expect(playable.isPlayableVideo, isTrue);
      expect(playable.streamUrl, 'https://cdn.bilivideo.com/demo-p2.mp4');
      expect(playable.streamHeaders['Referer'], 'https://www.bilibili.com/');

      // 3. Cached fresh hit requires zero extra requests
      final reqCount = transport.requestedUris.length;
      final cached = await resolver.resolve(share, resolveStream: true);
      expect(cached.streamUrl, playable.streamUrl);
      expect(transport.requestedUris.length, reqCount);

      resolver.dispose();
      expect(transport.closed, isTrue);
    },
  );

  test(
    'Bilibili falls back to m.bilibili.com SSR when view API is rate-limited and never caches unavailable failures',
    () async {
      var viewHits = 0;
      final transport = _FakeVideoTransport((
        uri,
        headers,
        followRedirects,
      ) async {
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
        if (uri.path == '/x/web-interface/view') {
          viewHits++;
          return (
            statusCode: 412,
            location: null,
            body: '{"code":-412}',
            finalUrl: uri.toString(),
          );
        }
        if (uri.host == 'm.bilibili.com') {
          return (
            statusCode: 200,
            location: null,
            body:
                '<html><script>window.__INITIAL_STATE__={"video":{'
                '"viewInfo":{"bvid":"BV1BQHa6VEJA","cid":1234,"title":"SSR兜底标题",'
                '"duration":245,"pic":"http://i2.hdslb.com/bfs/archive/ssr.jpg",'
                '"owner":{"name":"UP"},"dimension":{"width":1080,"height":1920,"rotate":0}},'
                '"playUrlInfo":[{"url":"https://upos.bilivideo.com/ssr.mp4"}]'
                '}};</script></html>',
            finalUrl: uri.toString(),
          );
        }
        fail('Unexpected URI: $uri');
      });
      final resolver = VideoMediaResolver(transport: transport);
      final share = ProjectedVideoShare(
        share: VideoShareRecognizer.recognize(
          'https://www.bilibili.com/video/BV1BQHa6VEJA/',
        )!,
        sourceBlockIndex: 0,
      );
      final media = await resolver.resolve(share, resolveStream: true);
      expect(viewHits, 1);
      expect(media.kind, ResolvedMediaKind.video);
      expect(media.title, 'SSR兜底标题');
      expect(media.coverUrl, 'https://i2.hdslb.com/bfs/archive/ssr.jpg');
      expect(media.streamUrl, 'https://upos.bilivideo.com/ssr.mp4');
      expect(media.aspectRatio, closeTo(9 / 16, 0.01));
      resolver.dispose();
    },
  );

  test('Xiaohongshu xhslink.cn short domain resolves video stream', () async {
    final transport = _FakeVideoTransport((
      uri,
      headers,
      followRedirects,
    ) async {
      if (uri.host == 'xhslink.cn' && uri.path == '/o/1UMMe4bjtOf') {
        expect(followRedirects, isFalse);
        return (
          statusCode: 302,
          location:
              'https://www.xiaohongshu.com/discovery/item/6adaff7f000000002403e925?type=video',
          body: '',
          finalUrl: uri.toString(),
        );
      }
      return (
        statusCode: 200,
        location: null,
        body:
            '<html><script>window.__INITIAL_STATE__={"noteData":{"data":{"noteData":{'
            '"noteId":"6adaff7f000000002403e925","type":"video","title":"尼泊尔航线",'
            '"user":{"nickName":"8P"},'
            '"imageList":[{"url":"http://sns-webpic-qc.xhscdn.com/c.jpg","width":1080,"height":1920}],'
            '"video":{"capa":{"duration":19},"media":{"stream":{"h264":[{"masterUrl":"http://sns-video-v4.xhscdn.com/v.mp4"}]}}}'
            '}}}}</script></html>',
        finalUrl: uri.toString(),
      );
    });
    final resolver = VideoMediaResolver(transport: transport);
    final share = ProjectedVideoShare(
      share: VideoShareRecognizer.recognize(
        'https://xhslink.cn/o/1UMMe4bjtOf',
      )!,
      sourceBlockIndex: 0,
    );
    final media = await resolver.resolve(share, resolveStream: true);
    expect(media.kind, ResolvedMediaKind.video);
    expect(media.platform, ResolvedVideoPlatform.xiaohongshu);
    expect(media.title, '尼泊尔航线');
    expect(media.streamUrl, 'https://sns-video-v4.xhscdn.com/v.mp4');
    resolver.dispose();
  });

  test(
    'Douyin short link resolves H.264 stream with dewatermarking and backup host fallback',
    () async {
      final transport = _FakeVideoTransport((
        uri,
        headers,
        followRedirects,
      ) async {
        if (uri.host == 'v.douyin.com') {
          return (
            statusCode: 302,
            location:
                'https://www.iesdouyin.com/share/video/7718041669135863075/?from_ssr=1',
            body: '',
            finalUrl: uri.toString(),
          );
        }
        if (uri.host == 'api5-normal-c-hl.amemv.com') {
          // Simulate primary host empty list -> must fail over to backup host
          return (
            statusCode: 200,
            location: null,
            body: '{}',
            finalUrl: uri.toString(),
          );
        }
        if (uri.host == 'aweme.snssdk.com') {
          return (
            statusCode: 200,
            location: null,
            body: jsonEncode({
              'aweme_list': [
                {
                  'aweme_id': '7718041669135863075',
                  'aweme_type': 0,
                  'desc': '测试路由器 #评测',
                  'author': {'nickname': '晓春哥XCG'},
                  'video': {
                    'duration': 33200,
                    'width': 720,
                    'height': 1280,
                    'origin_cover': {
                      'url_list': ['https://p3.douyinpic.com/cover.jpeg'],
                    },
                    'bit_rate': [
                      {
                        'bit_rate': 2500000,
                        'is_h265': 1,
                        'play_addr': {
                          'url_list': ['https://v.douyinvod.com/h265.mp4'],
                        },
                      },
                      {
                        'bit_rate': 1800000,
                        'is_h265': 0,
                        'play_addr': {
                          'url_list': [
                            'https://aweme.snssdk.com/aweme/v1/playwm/?video_id=1&ratio=720p',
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
        }
        fail('Unexpected URI: $uri');
      });

      final resolver = VideoMediaResolver(transport: transport);
      final share = ProjectedVideoShare(
        share: VideoShareRecognizer.recognize('https://v.douyin.com/DEMO004/')!,
        sourceBlockIndex: 0,
      );

      final media = await resolver.resolve(share, resolveStream: true);
      expect(media.platform, ResolvedVideoPlatform.douyin);
      expect(media.kind, ResolvedMediaKind.video);
      expect(media.title, '测试路由器 #评测');
      expect(media.author, '晓春哥XCG');
      expect(media.durationSeconds, 33);
      expect(media.aspectRatio, closeTo(9 / 16, 0.01));
      expect(
        media.streamUrl,
        'https://aweme.snssdk.com/aweme/v1/play/?video_id=1&ratio=1080p',
      );
      expect(
        media.canonicalUrl,
        'https://www.douyin.com/video/7718041669135863075',
      );
    },
  );

  test(
    'Douyin image album degrades honestly to imageNote instead of broken video',
    () async {
      final transport = _FakeVideoTransport((
        uri,
        headers,
        followRedirects,
      ) async {
        if (uri.host == 'v.douyin.com') {
          return (
            statusCode: 302,
            location:
                'https://www.iesdouyin.com/share/slides/7718041669135863099/',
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
                'aweme_id': '7718041669135863099',
                'aweme_type': 68,
                'desc': '花园图集',
                'author': {'nickname': '摄影师'},
                'images': [
                  {
                    'url_list': [
                      'https://p.douyinpic.com/wm.jpg',
                      'https://p.douyinpic.com/clean.jpg',
                    ],
                  },
                ],
              },
            ],
          }),
          finalUrl: uri.toString(),
        );
      });

      final resolver = VideoMediaResolver(transport: transport);
      final share = ProjectedVideoShare(
        share: VideoShareRecognizer.recognize('https://v.douyin.com/DEMO006/')!,
        sourceBlockIndex: 0,
      );
      final media = await resolver.resolve(share);
      expect(media.kind, ResolvedMediaKind.imageNote);
      expect(media.isPlayableVideo, isFalse);
      expect(media.coverUrl, 'https://p.douyinpic.com/clean.jpg');
    },
  );

  test(
    'Xiaohongshu distinguishes video notes and normal photo notes via __INITIAL_STATE__',
    () async {
      final transport = _FakeVideoTransport((
        uri,
        headers,
        followRedirects,
      ) async {
        if (uri.host == 'xhslink.com' && uri.path == '/o/DEMO007') {
          return (
            statusCode: 302,
            location:
                'https://www.xiaohongshu.com/discovery/item/6ac88169000000001b01c4d0?type=video&xsec_token=abc',
            body: '',
            finalUrl: uri.toString(),
          );
        }
        if (uri.host == 'xhslink.com' && uri.path == '/o/DEMO008') {
          return (
            statusCode: 302,
            location:
                'https://www.xiaohongshu.com/discovery/item/6ac88169000000001b01c4d1?type=normal',
            body: '',
            finalUrl: uri.toString(),
          );
        }
        if (uri.path.endsWith('c4d0')) {
          return (
            statusCode: 200,
            location: null,
            body:
                '<html><script>window.__INITIAL_STATE__={"noteData":{"data":{"noteData":{'
                '"noteId":"6ac88169000000001b01c4d0","type":"video","title":"智驾实测",'
                '"user":{"nickName":"实测君","unused":undefined},'
                '"imageList":[{"url":"http://sns-webpic.xhscdn.com/cover.jpg","width":720,"height":1280}],'
                '"video":{"capa":{"duration":59},"media":{"stream":{"h264":[{"masterUrl":"http://sns-video.xhscdn.com/demo.mp4"}]}}}'
                '}}}}</script></html>',
            finalUrl: uri.toString(),
          );
        }
        return (
          statusCode: 200,
          location: null,
          body:
              '<html><script>window.__INITIAL_STATE__={"noteData":{"data":{"noteData":{'
              '"noteId":"6ac88169000000001b01c4d1","type":"normal","title":"胶片对比 P1-P3",'
              '"user":{"nickName":"胶片控"},'
              '"imageList":[{"url":"https://sns-webpic.xhscdn.com/photo.jpg","width":1080,"height":1440}]'
              '}}}}</script></html>',
          finalUrl: uri.toString(),
        );
      });

      final resolver = VideoMediaResolver(transport: transport);

      final vidShare = ProjectedVideoShare(
        share: VideoShareRecognizer.recognize('https://xhslink.com/o/DEMO007')!,
        sourceBlockIndex: 0,
      );
      final video = await resolver.resolve(vidShare, resolveStream: true);
      expect(video.platform, ResolvedVideoPlatform.xiaohongshu);
      expect(video.kind, ResolvedMediaKind.video);
      expect(video.isPlayableVideo, isTrue);
      expect(video.streamUrl, 'https://sns-video.xhscdn.com/demo.mp4');
      expect(video.coverUrl, 'https://sns-webpic.xhscdn.com/cover.jpg');
      expect(video.durationSeconds, 59);
      expect(video.aspectRatio, closeTo(9 / 16, 0.01));

      final imgShare = ProjectedVideoShare(
        share: VideoShareRecognizer.recognize('https://xhslink.com/o/DEMO008')!,
        sourceBlockIndex: 1,
      );
      final note = await resolver.resolve(imgShare);
      expect(note.kind, ResolvedMediaKind.imageNote);
      expect(note.isPlayableVideo, isFalse);
      expect(note.title, '胶片对比 P1-P3');
    },
  );

  test(
    'directVideo resolves immediately and cancellation aborts cleanly',
    () async {
      final transport = _FakeVideoTransport((
        uri,
        headers,
        followRedirects,
      ) async {
        return (
          statusCode: 200,
          location: null,
          body: '{}',
          finalUrl: uri.toString(),
        );
      });
      final resolver = VideoMediaResolver(transport: transport);

      final directShare = VideoShareRecognizer.projectEmbedBlock(
        const EmbedBlock(
          kind: EmbedKind.video,
          platform: VideoPlatform.directVideo,
          url: 'https://cdn.example.org/clip.mp4',
          title: 'clip.mp4',
        ),
        blockIndex: 0,
      )!;
      final direct = await resolver.resolve(directShare, resolveStream: true);
      expect(direct.isPlayableVideo, isTrue);
      expect(direct.streamUrl, 'https://cdn.example.org/clip.mp4');
      expect(transport.requestedUris, isEmpty);

      final cancel = VideoCancellationToken()..cancel();
      final biliShare = ProjectedVideoShare(
        share: VideoShareRecognizer.recognize('https://b23.tv/DEMO001')!,
        sourceBlockIndex: 1,
      );
      await expectLater(
        resolver.resolve(biliShare, cancellation: cancel),
        throwsA(isA<VideoResolutionCancelledException>()),
      );
    },
  );

  test(
    'Xiaohongshu retries alternate UA/cookie on login-wall 404 and extracts video from og:video fallback',
    () async {
      var attempts = 0;
      final transport = _FakeVideoTransport((
        uri,
        headers,
        followRedirects,
      ) async {
        if (uri.host == 'xhslink.cn') {
          return (
            statusCode: 302,
            location:
                'https://www.xiaohongshu.com/discovery/item/6adaff7f000000002403e925?xsec_token=ABC&xsec_source=pc_share',
            body: '',
            finalUrl: uri.toString(),
          );
        }
        attempts++;
        // First attempt hits XHS login gate / sec wall; second attempt returns SSR HTML with og:video
        if (attempts == 1) {
          return (
            statusCode: 200,
            location: null,
            body: '<html><title>登录 - 小红书</title></html>',
            finalUrl: 'https://www.xiaohongshu.com/404?source=404/sec_MswJeHmf',
          );
        }
        return (
          statusCode: 200,
          location: null,
          body:
              '<html><head>'
              '<meta property="og:title" content="坐国航CA437实拍 - 小红书">'
              '<meta property="og:image" content="http://sns-img-bd.xhscdn.com/cover.jpg">'
              '<meta property="og:video" content="https://sns-video-bd.xhscdn.com/stream/demo.mp4">'
              '</head></html>',
          finalUrl: uri.toString(),
        );
      });
      final resolver = VideoMediaResolver(transport: transport);
      final share = ProjectedVideoShare(
        share: VideoShareRecognizer.recognize(
          'https://xhslink.cn/o/1UMMe4bjTof',
        )!,
        sourceBlockIndex: 0,
      );
      final resolved = await resolver.resolve(share, resolveStream: true);
      expect(attempts, greaterThanOrEqualTo(2));
      expect(resolved.kind, ResolvedMediaKind.video);
      expect(resolved.title, '坐国航CA437实拍');
      expect(resolved.coverUrl, 'https://sns-img-bd.xhscdn.com/cover.jpg');
      expect(
        resolved.streamUrl,
        'https://sns-video-bd.xhscdn.com/stream/demo.mp4',
      );
      resolver.dispose();
    },
  );

  test(
    'VideoMediaResolver persists resolved metadata across restarts and strips ephemeral streams',
    () async {
      final backingStore = <String, ResolvedVideoMedia>{};
      final persistence = _InMemoryMetadataPersistence(backingStore);
      var networkCalls = 0;
      final transport = _FakeVideoTransport((
        uri,
        headers,
        followRedirects,
      ) async {
        networkCalls++;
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
              'cid': 99,
              'title': '持久缓存测试视频',
              'pic': 'http://i0.hdslb.com/bfs/archive/cached.jpg',
              'duration': 75,
              'owner': {'name': '测试UP'},
              'dimension': {'width': 1920, 'height': 1080, 'rotate': 0},
            },
          }),
          finalUrl: uri.toString(),
        );
      });

      final share = ProjectedVideoShare(
        share: VideoShareRecognizer.recognize(
          'https://www.bilibili.com/video/BV1xx411c7mD',
        )!,
        sourceBlockIndex: 0,
      );

      // Session 1: resolves over network and saves on dispose
      final first = VideoMediaResolver(
        transport: transport,
        persistence: persistence,
      );
      await first.initialize();
      final r1 = await first.resolve(share, resolveStream: false);
      expect(r1.title, '持久缓存测试视频');
      expect(networkCalls, greaterThan(0));
      first.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(backingStore, isNotEmpty);

      // Session 2: cold restart loads metadata from persistence with zero network calls
      final callsBeforeRestart = networkCalls;
      final second = VideoMediaResolver(
        transport: transport,
        persistence: persistence,
      );
      await second.initialize();
      final r2 = await second.resolve(share, resolveStream: false);
      expect(r2.title, '持久缓存测试视频');
      expect(r2.coverUrl, 'https://i0.hdslb.com/bfs/archive/cached.jpg');
      expect(r2.streamUrl, isNull);
      expect(networkCalls, callsBeforeRestart);
      second.dispose();
    },
  );

  test(
    'Xiaohongshu collects backupStreamUrls, Referer header, and handles 拷走文字 share tail',
    () async {
      final content = DiscuzContentParser.parseRawHtml(
        '亲爱的，那不是爱情 【摇滚现场】《亲爱的那不是爱情... '
        '<a href="https://xhslink.cn/o/5w0oJWfKyDo" target="_blank">'
        'https://xhslink.cn/o/5w0oJWfKyDo</a> 拷走文字，去【小红书】探索这篇笔记~',
      ).content;
      final proj = VideoShareRecognizer.projectTextBlock(
        content.blocks.single as TextBlock,
        blockIndex: 0,
      )!;
      expect(proj.strippedAll, isTrue);
      expect(proj.remainingLines, isEmpty);
      expect(proj.shares.single.fallbackTitle, contains('亲爱的，那不是爱情'));

      final transport = _FakeVideoTransport((
        uri,
        headers,
        followRedirects,
      ) async {
        if (uri.host == 'xhslink.cn') {
          return (
            statusCode: 302,
            location:
                'https://www.xiaohongshu.com/discovery/item/6afd42ca000000001603eaf4?type=video&xsec_token=XYZ',
            body: '',
            finalUrl: uri.toString(),
          );
        }
        return (
          statusCode: 200,
          location: null,
          body:
              '<html><script>window.__INITIAL_STATE__={"noteData":{"data":{"noteData":{'
              '"noteId":"6afd42ca000000001603eaf4","type":"video","title":"亲爱的，那不是爱情",'
              '"user":{"nickName":"摇滚现场"},'
              '"imageList":[{"url":"http://sns-webpic-qc.xhscdn.com/cover.jpg","width":1068,"height":1424}],'
              '"video":{"capa":{"duration":112},"media":{"stream":{"h264":[{'
              '"masterUrl":"http://sns-video-v4.xhscdn.com/stream/primary.mp4",'
              '"backupUrls":["http://sns-bak-v1.xhscdn.com/stream/bak1.mp4","http://sns-bak-v6.xhscdn.com/stream/bak2.mp4"],'
              '"width":720,"height":1296}]}}}}}}}</script></html>',
          finalUrl: uri.toString(),
        );
      });
      final resolver = VideoMediaResolver(transport: transport);
      final resolved = await resolver.resolve(
        proj.shares.single,
        resolveStream: true,
      );
      expect(resolved.isPlayableVideo, isTrue);
      expect(resolved.candidateStreamUrls, const <String>[
        'https://sns-video-v4.xhscdn.com/stream/primary.mp4',
        'https://sns-bak-v1.xhscdn.com/stream/bak1.mp4',
        'https://sns-bak-v6.xhscdn.com/stream/bak2.mp4',
      ]);
      expect(resolved.streamHeaders['Referer'], 'https://www.xiaohongshu.com/');
      resolver.dispose();
    },
  );

  test(
    'Douyin short link landing on webcast reflow resolves liveStream & liveOffline with 30s TTL and zero disk persistence',
    () async {
      var roomStatus = 2; // 2 = live, 4 = ended
      var reflowCalls = 0;
      final transport = _FakeVideoTransport((
        uri,
        headers,
        followRedirects,
      ) async {
        if (uri.host == 'v.douyin.com') {
          expect(followRedirects, isFalse);
          return (
            statusCode: 302,
            location:
                'https://webcast.amemv.com/douyin/webcast/reflow/7718410226793319206?sec_user_id=MS4wLjAB_demo&utm_source=copy',
            body: '',
            finalUrl: uri.toString(),
          );
        }
        if (uri.path == '/webcast/room/reflow/info/') {
          reflowCalls++;
          expect(uri.queryParameters['room_id'], '7718410226793319206');
          expect(uri.queryParameters['sec_user_id'], 'MS4wLjAB_demo');
          return (
            statusCode: 200,
            location: null,
            body: jsonEncode({
              'status_code': 0,
              'data': {
                'room': {
                  'id_str': '7718410226793319206',
                  'status': roomStatus,
                  'title': '深夜聊天室',
                  'user_count': 428,
                  'owner': {'nickname': '测试主播'},
                  'cover': {
                    'url_list': ['https://p3-webcast.douyinpic.com/cover.jpg'],
                  },
                  'stream_url': {
                    'hls_pull_url':
                        'http://pull-hls-l26.douyincdn.com/stage/stream-demo.m3u8',
                    'flv_pull_url': {
                      'FULL_HD1':
                          'http://pull-flv-l26.douyincdn.com/stage/stream-demo.flv',
                    },
                    'live_core_sdk_data': {
                      'pull_data': {
                        'stream_data': jsonEncode({
                          'data': {
                            'origin': {
                              'main': {
                                'hls':
                                    'https://pull-hls-l26.douyincdn.com/stage/origin.m3u8',
                                'flv':
                                    'https://pull-flv-l26.douyincdn.com/stage/origin.flv',
                              },
                            },
                          },
                        }),
                      },
                    },
                  },
                },
              },
            }),
            finalUrl: uri.toString(),
          );
        }
        return (statusCode: 404, location: null, body: '', finalUrl: '$uri');
      });

      final saved = <String, ResolvedVideoMedia>{};
      final persistence = _InMemoryMetadataPersistence(saved);
      var now = DateTime.utc(2026, 12, 13, 10, 0, 0);
      final resolver = VideoMediaResolver(
        transport: transport,
        persistence: persistence,
        clock: () => now,
      );
      final share = ProjectedVideoShare(
        share: VideoShareRecognizer.recognize('https://v.douyin.com/DEMO020/')!,
        sourceBlockIndex: 0,
      );

      final live = await resolver.resolve(share, resolveStream: true);
      expect(live.platform, ResolvedVideoPlatform.douyin);
      expect(live.kind, ResolvedMediaKind.liveStream);
      expect(live.isLiveStream, isTrue);
      expect(live.isPlayableVideo, isTrue);
      expect(live.title, '深夜聊天室');
      expect(live.author, '测试主播');
      expect(live.liveViewerCount, 428);
      expect(
        live.streamUrl,
        'https://pull-hls-l26.douyincdn.com/stage/stream-demo.m3u8',
      );
      expect(live.backupStreamUrls, isNotEmpty);
      expect(live.candidateStreamUrls.first, endsWith('.m3u8'));

      // Within 30s TTL -> cached in memory without new network call
      now = now.add(const Duration(seconds: 15));
      final cached = await resolver.resolve(share, resolveStream: true);
      expect(cached.kind, ResolvedMediaKind.liveStream);
      expect(reflowCalls, 1);

      // After 30s TTL -> refreshes room status and transitions to liveOffline
      roomStatus = 4;
      now = now.add(const Duration(seconds: 20));
      final offline = await resolver.resolve(share, resolveStream: false);
      expect(offline.kind, ResolvedMediaKind.liveOffline);
      expect(offline.isPlayableVideo, isFalse);
      expect(offline.streamUrl, isNull);
      expect(reflowCalls, 2);

      // Dispose persists only durable VOD metadata, never ephemeral live status
      resolver.dispose();
      expect(saved, isEmpty);
    },
  );

  test(
    'Bilibili live room resolves online HLS/FLV streams via get_info + getRoomPlayInfo and offline room cleanly',
    () async {
      final transport = _FakeVideoTransport((
        uri,
        headers,
        followRedirects,
      ) async {
        if (uri.path == '/room/v1/Room/get_info') {
          final id = uri.queryParameters['room_id'];
          if (id == '666') {
            return (
              statusCode: 200,
              location: null,
              body: jsonEncode({
                'code': 0,
                'data': {
                  'room_id': 666001,
                  'uid': 1001,
                  'live_status': 1,
                  'title': '星际争霸实况',
                  'online': 12800,
                  'user_cover': 'http://i0.hdslb.com/bfs/live/cover666.jpg',
                },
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
                'room_id': 21452505,
                'uid': 2002,
                'live_status': 0,
                'title': '晚间选秀赛',
                'online': 0,
                'user_cover': 'https://i0.hdslb.com/bfs/live/offline.jpg',
              },
            }),
            finalUrl: uri.toString(),
          );
        }
        if (uri.path == '/live_user/v1/Master/info') {
          return (
            statusCode: 200,
            location: null,
            body: jsonEncode({
              'code': 0,
              'data': {
                'info': {'uname': '黄旭东'},
              },
            }),
            finalUrl: uri.toString(),
          );
        }
        if (uri.path == '/xlive/web-room/v2/index/getRoomPlayInfo') {
          expect(uri.queryParameters['room_id'], '666001');
          return (
            statusCode: 200,
            location: null,
            body: jsonEncode({
              'code': 0,
              'data': {
                'live_status': 1,
                'playurl_info': {
                  'playurl': {
                    'stream': [
                      {
                        'protocol_name': 'http_hls',
                        'format': [
                          {
                            'format_name': 'fmp4',
                            'codec': [
                              {
                                'codec_name': 'avc',
                                'base_url': '/live-bvc/avc/index.m3u8',
                                'url_info': [
                                  {
                                    'host': 'https://d1.bilivideo.com',
                                    'extra': '?token=abc',
                                  },
                                ],
                              },
                            ],
                          },
                        ],
                      },
                      {
                        'protocol_name': 'http_stream',
                        'format': [
                          {
                            'format_name': 'flv',
                            'codec': [
                              {
                                'codec_name': 'avc',
                                'base_url': '/live-bvc/avc/stream.flv',
                                'url_info': [
                                  {
                                    'host': 'https://d2.bilivideo.com',
                                    'extra': '?token=def',
                                  },
                                ],
                              },
                            ],
                          },
                        ],
                      },
                    ],
                  },
                },
              },
            }),
            finalUrl: uri.toString(),
          );
        }
        return (statusCode: 404, location: null, body: '', finalUrl: '$uri');
      });

      final resolver = VideoMediaResolver(transport: transport);
      final onlineShare = ProjectedVideoShare(
        share: VideoShareRecognizer.recognize('https://live.bilibili.com/666')!,
        sourceBlockIndex: 0,
      );
      final online = await resolver.resolve(onlineShare, resolveStream: true);
      expect(online.platform, ResolvedVideoPlatform.bilibili);
      expect(online.kind, ResolvedMediaKind.liveStream);
      expect(online.title, '星际争霸实况');
      expect(online.author, '黄旭东');
      expect(online.liveViewerCount, 12800);
      expect(
        online.streamUrl,
        'https://d1.bilivideo.com/live-bvc/avc/index.m3u8?token=abc',
      );
      expect(
        online.backupStreamUrls,
        contains('https://d2.bilivideo.com/live-bvc/avc/stream.flv?token=def'),
      );
      expect(
        online.streamHeaders['Referer'],
        'https://live.bilibili.com/666001',
      );

      final offlineShare = ProjectedVideoShare(
        share: VideoShareRecognizer.recognize(
          'https://live.bilibili.com/21452505',
        )!,
        sourceBlockIndex: 1,
      );
      final offline = await resolver.resolve(offlineShare, resolveStream: true);
      expect(offline.kind, ResolvedMediaKind.liveOffline);
      expect(offline.isPlayableVideo, isFalse);
      expect(offline.title, '晚间选秀赛');
      expect(offline.coverUrl, 'https://i0.hdslb.com/bfs/live/offline.jpg');
      resolver.dispose();
    },
  );

  test(
    'Xiaohongshu livestream rejects recommendation-polluted nextRoomInfo & paid rooms while playing valid public rooms',
    () async {
      final transport = _FakeVideoTransport((
        uri,
        headers,
        followRedirects,
      ) async {
        if (uri.path.endsWith('/569824910001')) {
          // Offline room whose SSR contains unrelated nextRoomInfo recommendation
          return (
            statusCode: 200,
            location: null,
            body:
                '<html><script>window.__INITIAL_STATE__={"liveStream":{'
                '"roomData":{"roomInfo":{"roomId":"569824910001","roomTitle":"已结束的手工直播","status":3,"monetizeType":0,'
                '"hostInfo":{"nickname":"手工老师"},"roomCover":"https://ci.xiaohongshu.com/c1.jpg"},'
                '"nextRoomInfo":{"roomId":"569824999999","roomTitle":"推荐的陌生主播","status":2,'
                '"pullConfig":{"hlsUrl":"https://live-hls.xhscdn.com/live/569824999999.m3u8"}}}}}</script></html>',
            finalUrl: uri.toString(),
          );
        }
        if (uri.path.endsWith('/569824910002')) {
          // Paid/restricted room (monetizeType != 0)
          return (
            statusCode: 200,
            location: null,
            body:
                '<html><script>window.__INITIAL_STATE__={"liveStream":{'
                '"roomData":{"roomInfo":{"roomId":"569824910002","roomTitle":"付费课程直播","status":2,"monetizeType":1,'
                '"hostInfo":{"nickname":"讲师"}}}}}</script></html>',
            finalUrl: uri.toString(),
          );
        }
        // Valid public live room 569824910003
        return (
          statusCode: 200,
          location: null,
          body:
              '<html><script>window.__INITIAL_STATE__={"liveStream":{'
              '"roomData":{"roomInfo":{"roomId":"569824910003","roomTitle":"周末咖啡拉花","status":2,"monetizeType":0,'
              '"onlineCount":89,"hostInfo":{"nickname":"咖啡师"},'
              '"roomCover":"https://ci.xiaohongshu.com/coffee.jpg",'
              '"pullConfig":{"hlsUrl":"http://live-hls.xhscdn.com/live/569824910003.m3u8",'
              '"flvUrl":"http://live-flv.xhscdn.com/live/569824910003.flv"}}}}}</script></html>',
          finalUrl: uri.toString(),
        );
      });
      final resolver = VideoMediaResolver(transport: transport);

      final ended = await resolver.resolve(
        ProjectedVideoShare(
          share: VideoShareRecognizer.recognize(
            'https://www.xiaohongshu.com/livestream/569824910001',
          )!,
          sourceBlockIndex: 0,
        ),
        resolveStream: true,
      );
      expect(ended.kind, ResolvedMediaKind.liveOffline);
      expect(ended.streamUrl, isNull);
      expect(ended.title, '已结束的手工直播');

      final paid = await resolver.resolve(
        ProjectedVideoShare(
          share: VideoShareRecognizer.recognize(
            'https://www.xiaohongshu.com/livestream/569824910002',
          )!,
          sourceBlockIndex: 1,
        ),
        resolveStream: true,
      );
      expect(paid.kind, ResolvedMediaKind.unavailable);
      expect(paid.noteReason, contains('付费'));

      final publicLive = await resolver.resolve(
        ProjectedVideoShare(
          share: VideoShareRecognizer.recognize(
            'https://www.xiaohongshu.com/livestream/569824910003',
          )!,
          sourceBlockIndex: 2,
        ),
        resolveStream: true,
      );
      expect(publicLive.kind, ResolvedMediaKind.liveStream);
      expect(publicLive.isPlayableVideo, isTrue);
      expect(
        publicLive.streamUrl,
        'https://live-hls.xhscdn.com/live/569824910003.m3u8',
      );
      expect(publicLive.liveViewerCount, 89);
      resolver.dispose();
    },
  );

  test(
    'shared in-flight cancellation never aborts other active callers and forceRefresh bypasses in-flight cache',
    () async {
      final gate1 = Completer<void>();
      var calls = 0;
      final transport = _FakeVideoTransport((
        uri,
        headers,
        followRedirects,
      ) async {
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
        calls++;
        final thisCall = calls;
        if (thisCall == 1) {
          await gate1.future;
        }
        return (
          statusCode: 200,
          location: null,
          body: jsonEncode({
            'code': 0,
            'data': {
              'bvid': 'BV1xx411c7mD',
              'cid': 100,
              'title': '并发标题 #$thisCall',
              'duration': 42,
              'dimension': {'width': 1920, 'height': 1080, 'rotate': 0},
            },
          }),
          finalUrl: uri.toString(),
        );
      });
      final resolver = VideoMediaResolver(transport: transport);
      final share = ProjectedVideoShare(
        share: VideoShareRecognizer.recognize(
          'https://www.bilibili.com/video/BV1xx411c7mD',
        )!,
        sourceBlockIndex: 0,
      );

      final cancelA = VideoCancellationToken();
      final cancelB = VideoCancellationToken();
      final fA = resolver.resolve(share, cancellation: cancelA);
      final fB = resolver.resolve(share, cancellation: cancelB);
      final expectCancelA = expectLater(
        fA,
        throwsA(isA<VideoResolutionCancelledException>()),
      );
      // Cancel caller A while caller B is still active -> shared HTTP must continue!
      cancelA.cancel();
      await expectCancelA;

      // Meanwhile forceRefresh starts a fresh request without joining the gated one.
      final fresh = await resolver.resolve(share, forceRefresh: true);
      expect(fresh.title, '并发标题 #2');

      gate1.complete();
      final resB = await fB;
      expect(resB.title, '并发标题 #1');
      expect(calls, 2);
      resolver.dispose();
    },
  );

  test(
    'Bilibili playurl normalizes http:// to https:// and collects backup_url nodes',
    () async {
      final transport = _FakeVideoTransport((
        uri,
        headers,
        followRedirects,
      ) async {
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
        if (uri.path == '/x/web-interface/view') {
          return (
            statusCode: 200,
            location: null,
            body: jsonEncode({
              'code': 0,
              'data': {
                'bvid': 'BV1xx411c7mZ',
                'cid': 999,
                'title': 'HTTPS 规范化测试',
                'pic': 'http://i0.hdslb.com/bfs/archive/test.jpg',
                'duration': 30,
              },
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
              'durl': [
                {
                  'url': 'http://upos-sz-mirrorcos.bilivideo.com/main.mp4',
                  'backup_url': [
                    'http://upos-sz-mirrorhw.bilivideo.com/bak1.mp4',
                    'https://upos-sz-mirrorali.bilivideo.com/bak2.mp4',
                  ],
                },
              ],
            },
          }),
          finalUrl: uri.toString(),
        );
      });
      final resolver = VideoMediaResolver(transport: transport);
      final share = ProjectedVideoShare(
        share: VideoShareRecognizer.recognize(
          'https://www.bilibili.com/video/BV1xx411c7mZ',
        )!,
        sourceBlockIndex: 0,
      );
      final media = await resolver.resolve(share, resolveStream: true);
      expect(media.coverUrl, 'https://i0.hdslb.com/bfs/archive/test.jpg');
      expect(
        media.streamUrl,
        'https://upos-sz-mirrorcos.bilivideo.com/main.mp4',
      );
      expect(media.backupStreamUrls, const <String>[
        'https://upos-sz-mirrorhw.bilivideo.com/bak1.mp4',
        'https://upos-sz-mirrorali.bilivideo.com/bak2.mp4',
      ]);
      resolver.dispose();
    },
  );

  test(
    'addCacheListener notifies subscribers on cache writes and supports unsubscribe',
    () async {
      final transport = _FakeVideoTransport((
        uri,
        headers,
        followRedirects,
      ) async {
        if (uri.path.contains('/web-interface/view')) {
          return (
            statusCode: 200,
            location: null,
            body: jsonEncode({
              'code': 0,
              'data': {
                'bvid': 'BV1xx411c7mA',
                'cid': 999,
                'title': '监听缓存标题',
                'pic': 'https://i0.hdslb.com/bfs/archive/listen.jpg',
                'duration': 77,
                'owner': {'name': 'Tester'},
                'dimension': {'width': 1920, 'height': 1080},
              },
            }),
            finalUrl: uri.toString(),
          );
        }
        return (statusCode: 200, location: null, body: '', finalUrl: '$uri');
      });
      final resolver = VideoMediaResolver(transport: transport);
      final seen = <String>[];
      final unsub = resolver.addCacheListener((key, media) {
        seen.add('$key:${media.title}');
      });
      final share = ProjectedVideoShare(
        share: VideoShareRecognizer.recognize(
          'https://www.bilibili.com/video/BV1xx411c7mA',
        )!,
        sourceBlockIndex: 0,
      );
      await resolver.resolve(share, resolveStream: false);
      expect(seen, <String>[
        'https://www.bilibili.com/video/BV1xx411c7mA:监听缓存标题',
      ]);
      unsub();
      await resolver.resolve(share, resolveStream: false, forceRefresh: true);
      expect(seen, hasLength(1));
      resolver.dispose();
    },
  );

  test(
    'Douyin falls back to ttwid-authenticated iesdouyin _ROUTER_DATA SSR when feed omits aweme_id',
    () async {
      var ttwidCalls = 0;
      final transport = _FakeVideoTransport(
        (uri, headers, followRedirects) async {
          if (uri.host == 'v.douyin.com') {
            return (
              statusCode: 302,
              location:
                  'https://www.iesdouyin.com/share/video/7718417764307000232/?region=CN',
              body: '',
              finalUrl: uri.toString(),
            );
          }
          if (uri.path == '/aweme/v1/feed/') {
            return (
              statusCode: 200,
              location: null,
              body: jsonEncode({
                'status_code': 0,
                'aweme_list': [
                  {'aweme_id': '9999999999999999999'},
                ],
              }),
              finalUrl: uri.toString(),
            );
          }
          if (uri.host == 'www.iesdouyin.com' &&
              uri.path == '/share/video/7718417764307000232/') {
            final cookie = headers['Cookie'] ?? '';
            if (!cookie.contains('ttwid=1%7CTEST_TTWID')) {
              return (
                statusCode: 200,
                location: null,
                body:
                    '<html><script>window._ROUTER_DATA = {"loaderData":{"video_(id)/page":{"renderInSSR":1}}}</script></html>',
                finalUrl: uri.toString(),
              );
            }
            final routerPayload = jsonEncode({
              'loaderData': {
                'video_(id)/page': {
                  'videoInfoRes': {
                    'item_list': [
                      {
                        'aweme_id': '7718417764307000232',
                        'desc': '和 @可乐 一起 #合拍',
                        'author': {'nickname': '傅平'},
                        'video': {
                          'duration': 21534,
                          'width': 1080,
                          'height': 1920,
                          'cover': {
                            'url_list': [
                              'https://p11-sign.douyinpic.com/tos-cn-p-0015/cover.webp',
                            ],
                          },
                          'play_addr': {
                            'uri': 'v0d00fg10000dcel79nog65irq88iuug',
                            'url_list': [
                              'https://aweme.snssdk.com/aweme/v1/playwm/?video_id=v0d00fg10000dcel79nog65irq88iuug&ratio=720p&logo_name=aweme_diversion_search&line=0',
                            ],
                          },
                        },
                      },
                    ],
                  },
                },
              },
            });
            return (
              statusCode: 200,
              location: null,
              body:
                  '<html><script>window._ROUTER_DATA = $routerPayload</script></html>',
              finalUrl: uri.toString(),
            );
          }
          return (statusCode: 404, location: null, body: '', finalUrl: '$uri');
        },
        postHandler: (uri, headers, body) async {
          if (uri.host == 'ttwid.bytedance.com') {
            ttwidCalls++;
            return (
              statusCode: 200,
              location: null,
              body: '{"status_code":0,"message":"union register success"}',
              finalUrl: uri.toString(),
              setCookies: const <String>[
                'ttwid=1%7CTEST_TTWID; Path=/; Domain=bytedance.com; HttpOnly',
              ],
            );
          }
          return (
            statusCode: 404,
            location: null,
            body: '',
            finalUrl: '$uri',
            setCookies: const <String>[],
          );
        },
      );
      final resolver = VideoMediaResolver(transport: transport);
      final share = ProjectedVideoShare(
        share: VideoShareRecognizer.recognize(
          'https://v.douyin.com/oTrw5mA4bCA/',
        )!,
        sourceBlockIndex: 0,
      );
      final media = await resolver.resolve(share, resolveStream: true);
      expect(ttwidCalls, 1);
      expect(media.kind, ResolvedMediaKind.video);
      expect(media.title, '和 @可乐 一起 #合拍');
      expect(media.author, '傅平');
      expect(
        media.coverUrl,
        'https://p11-sign.douyinpic.com/tos-cn-p-0015/cover.webp',
      );
      expect(media.durationSeconds, 22);
      expect(media.width, 1080);
      expect(media.height, 1920);
      expect(media.streamUrl, isNotNull);
      expect(media.streamUrl, contains('/play/'));
      expect(media.streamUrl, isNot(contains('logo_name')));
      expect(media.streamUrl, contains('ratio=1080p'));
      expect(
        media.backupStreamUrls.any((u) => u.contains('ratio=720p')),
        isTrue,
      );
      resolver.dispose();
    },
  );

  test(
    'Bilibili WBI signing matches official bilibili-API-collect test vector and signs /x/player/wbi/playurl',
    () async {
      final mixinKey = VideoMediaResolver.computeBilibiliWbiMixinKey(
        '7cd084941338484aae1ad9425b84077c',
        '4932caff0ff746eab6f01bf08b70ac45',
      );
      expect(mixinKey, 'ea1db124af3c7062474693fa704f4ff8');
      final signed = VideoMediaResolver.signBilibiliWbiParams(
        {'foo': '114', 'bar': '514', 'zab': '1919810'},
        mixinKey: mixinKey!,
        now: DateTime.fromMillisecondsSinceEpoch(
          1702204169 * 1000,
          isUtc: true,
        ),
      );
      expect(signed['wts'], '1702204169');
      expect(signed['w_rid'], '8f6f2b5b3d485fe1886cec6a0be8c5d4');

      Uri? wbiPlayUri;
      final transport = _FakeVideoTransport((
        uri,
        headers,
        followRedirects,
      ) async {
        if (uri.path == '/x/frontend/finger/spi') {
          return (
            statusCode: 200,
            location: null,
            body: jsonEncode({
              'code': 0,
              'data': {'b_3': 'B3_TEST', 'b_4': 'B4_TEST'},
            }),
            finalUrl: '$uri',
          );
        }
        if (uri.path == '/x/web-interface/view') {
          return (
            statusCode: 200,
            location: null,
            body: jsonEncode({
              'code': 0,
              'data': {
                'bvid': 'BV1xx411c7mW',
                'cid': 62131,
                'title': 'WBI 测试视频',
                'pic': 'http://i0.hdslb.com/bfs/archive/wbi.jpg',
                'duration': 60,
                'owner': {'name': 'UP主'},
                'dimension': {'width': 1920, 'height': 1080},
              },
            }),
            finalUrl: '$uri',
          );
        }
        if (uri.path == '/x/web-interface/nav') {
          return (
            statusCode: 200,
            location: null,
            body: jsonEncode({
              'code': -101,
              'data': {
                'isLogin': false,
                'wbi_img': {
                  'img_url':
                      'https://i0.hdslb.com/bfs/wbi/7cd084941338484aae1ad9425b84077c.png',
                  'sub_url':
                      'https://i0.hdslb.com/bfs/wbi/4932caff0ff746eab6f01bf08b70ac45.png',
                },
              },
            }),
            finalUrl: '$uri',
          );
        }
        if (uri.path == '/x/player/wbi/playurl') {
          wbiPlayUri = uri;
          return (
            statusCode: 200,
            location: null,
            body: jsonEncode({
              'code': 0,
              'data': {
                'durl': [
                  {
                    'url': 'https://upos-wbi.bilivideo.com/stream.mp4',
                    'backup_url': ['https://upos-bak.bilivideo.com/stream.mp4'],
                  },
                ],
              },
            }),
            finalUrl: '$uri',
          );
        }
        return (statusCode: 404, location: null, body: '', finalUrl: '$uri');
      });
      final resolver = VideoMediaResolver(
        transport: transport,
        clock: () =>
            DateTime.fromMillisecondsSinceEpoch(1702204169 * 1000, isUtc: true),
      );
      final share = ProjectedVideoShare(
        share: VideoShareRecognizer.recognize(
          'https://www.bilibili.com/video/BV1xx411c7mW',
        )!,
        sourceBlockIndex: 0,
      );
      final media = await resolver.resolve(share, resolveStream: true);
      expect(wbiPlayUri, isNotNull);
      expect(wbiPlayUri!.queryParameters['w_rid'], isNotEmpty);
      expect(wbiPlayUri!.queryParameters['wts'], '1702204169');
      expect(media.streamUrl, 'https://upos-wbi.bilivideo.com/stream.mp4');
      resolver.dispose();
    },
  );

  test(
    'Xiaohongshu warms up /explore and falls back to desktop UA + urlPre cover when mobile shell lacks noteData',
    () async {
      var warmedUp = false;
      final transport = _FakeVideoTransport((
        uri,
        headers,
        followRedirects,
      ) async {
        final ua = headers['User-Agent'] ?? '';
        if (uri.path == '/explore') {
          warmedUp = true;
          return (
            statusCode: 200,
            location: null,
            body: '<html></html>',
            finalUrl: '$uri',
          );
        }
        if (ua == VideoMediaResolver.desktopUserAgent) {
          final state = jsonEncode({
            'note': {
              'noteDetailMap': {
                '674051740000000007027a15': {
                  'note': {
                    'noteId': '674051740000000007027a15',
                    'type': 'video',
                    'title': '桌面兜底视频',
                    'user': {'nickname': '小红薯'},
                    'imageList': [
                      {
                        'urlPre':
                            'http://sns-webpic-qc.xhscdn.com/fallback_pre.jpg',
                        'width': 720,
                        'height': 1280,
                      },
                    ],
                    'video': {
                      'capa': {'duration': 28},
                      'media': {
                        'stream': {
                          'h264': [
                            {
                              'masterUrl':
                                  'https://sns-video-bd.xhscdn.com/desktop_fallback.mp4',
                            },
                          ],
                        },
                      },
                    },
                  },
                },
              },
            },
          });
          return (
            statusCode: 200,
            location: null,
            body:
                '<html><script>window.__INITIAL_STATE__=$state</script></html>',
            finalUrl: '$uri',
          );
        }
        return (
          statusCode: 200,
          location: null,
          body: '<html><script>window.__INITIAL_STATE__={}</script></html>',
          finalUrl: '$uri',
        );
      });
      final resolver = VideoMediaResolver(transport: transport);
      final share = ProjectedVideoShare(
        share: VideoShareRecognizer.recognize(
          'https://www.xiaohongshu.com/explore/674051740000000007027a15?xsec_token=TEST',
        )!,
        sourceBlockIndex: 0,
      );
      final media = await resolver.resolve(share, resolveStream: true);
      expect(warmedUp, isTrue);
      expect(media.kind, ResolvedMediaKind.video);
      expect(media.title, '桌面兜底视频');
      expect(
        media.coverUrl,
        'https://sns-webpic-qc.xhscdn.com/fallback_pre.jpg',
      );
      expect(
        media.streamUrl,
        'https://sns-video-bd.xhscdn.com/desktop_fallback.mp4',
      );
      resolver.dispose();
    },
  );
}

final class _InMemoryMetadataPersistence
    implements VideoMetadataCachePersistence {
  _InMemoryMetadataPersistence(this.store);

  final Map<String, ResolvedVideoMedia> store;

  @override
  Future<Map<String, ResolvedVideoMedia>> loadAll() async =>
      Map<String, ResolvedVideoMedia>.of(store);

  @override
  Future<void> saveAll(Map<String, ResolvedVideoMedia> entries) async {
    store
      ..clear()
      ..addAll({
        for (final e in entries.entries)
          if (e.value.kind != ResolvedMediaKind.unavailable)
            e.key: ResolvedVideoMedia.fromMetadataJson(
              e.value.toMetadataJson(),
            )!,
      });
  }
}
