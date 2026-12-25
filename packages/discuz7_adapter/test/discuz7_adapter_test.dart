import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:forum_core/forum_core.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:test/test.dart';

Uint8List _loadFixture(String name) =>
    File('test/fixtures/$name').readAsBytesSync();

class _FakeHttpAdapter implements HttpClientAdapter {
  _FakeHttpAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}

class _TraceSink implements DiscuzNetworkObserver, DiagnosticRecording {
  @override
  bool get recording => true;
  @override
  String redactKnownSecrets(String text) =>
      text.replaceAll('plain-custom-key', DiagnosticText.marker);
  final events = <DiscuzHttpTrace>[];
  @override
  void onTrace(DiscuzHttpTrace trace) => events.add(trace);
}

void main() {
  test('forum requests carry RFC 9218 priority by scheduler context', () async {
    final seen = <String?>[];
    final adapter = Discuz7Adapter(
      baseUri: Uri.parse('https://example.test/forum/'),
      httpClientFactory: (jar, uri) {
        final dio = createDefaultDiscuzDio(jar, uri);
        dio.httpClientAdapter = _FakeHttpAdapter((req) async {
          seen.add(
            req.headers.entries
                .firstWhere((e) => e.key.toLowerCase() == 'priority')
                .value
                .toString(),
          );
          return ResponseBody.fromBytes(
            gzip.encode(_loadFixture('d-fid2.html')),
            200,
            headers: {
              'content-encoding': ['gzip'],
            },
          );
        });
        return dio;
      },
    );
    addTearDown(adapter.close);
    await adapter.restoreSession();
    await ForumRequestContext.run(
      () => adapter.restoreSession(),
      priority: 'prefetch',
    );
    expect(seen, ['u=1', 'u=5']);
  });

  test(
    'same-origin GET probes use the isolate, mask credentials and refuse external redirects',
    () async {
      final sink = _TraceSink(),
          jar = CookieJar(),
          base = Uri.parse('https://example.test/forum/');
      await jar.saveFromResponse(base, [
        Cookie('cdb_auth', 'a9f2-private-81c4')
          ..secure = true
          ..httpOnly = true
          ..path = '/',
      ]);
      var requests = 0;
      final adapter = Discuz7Adapter(
        baseUri: base,
        cookieJar: jar,
        networkObserver: sink,
        networkType: () => HttpNetwork.mobile,
        httpClientFactory: (jar, uri) {
          final dio = createDefaultDiscuzDio(jar, uri);
          dio.httpClientAdapter = _FakeHttpAdapter((req) async {
            requests++;
            expect(req.headers['priority'], 'u=7');
            expect(req.followRedirects, isFalse);
            expect(req.headers['cookie'], contains('private'));
            if (req.uri.path.endsWith('redirect.php')) {
              return ResponseBody.fromString(
                '',
                302,
                headers: {
                  'location': ['https://other.test/'],
                  'set-cookie': ['foreign=secret'],
                },
              );
            }
            if (req.uri.path.endsWith('bad.php')) {
              return ResponseBody.fromString(
                'slow down sk-test plain-custom-key',
                429,
              );
            }
            return ResponseBody.fromBytes(
              gzip.encode(_loadFixture('d-fid2.html')),
              200,
              headers: {
                'content-encoding': ['gzip'],
                'accept-ranges': ['bytes'],
                'etag': ['"never-print"'],
                'set-cookie': ['session=never-print'],
              },
            );
          });
          return dio;
        },
      );
      addTearDown(adapter.close);
      for (final path in [
        'https://other.test/',
        '//other.test/',
        'https://example.test:444/forum/',
        'http://example.test/',
        'https://a@example.test/',
      ]) {
        await expectLater(adapter.debugProbe(path), throwsArgumentError);
      }
      expect(requests, 0);
      final result = await adapter.debugProbe(
        'forumdisplay.php?fid=2&formhash=secret',
      );
      expect(result.summary, contains('帖'));
      expect(result.threadCount, greaterThan(0));
      final event = sink.events.single;
      expect(event.isDebugProbe, isTrue);
      expect(event.redactedCurl, contains('cdb_auth [REDACTED]'));
      expect(event.redactedCurl, isNot(contains('private')));
      expect(event.decodedBytes, greaterThan(event.compressedBytes));
      final metadata = (await adapter.inspectCookies()).single;
      expect(metadata.secure, isTrue);
      expect(metadata.maskedPreview, 'a9f2••••81c4');
      expect(metadata.valueLength, 17);
      final transport =
          event.toJson(details: false)['transport']! as Map<String, Object?>;
      expect(transport['network'], 'mobile');
      expect(transport['response'], containsPair('etagKind', 'strong'));
      expect(transport['response'], containsPair('acceptRanges', 'bytes'));
      expect(transport['receivedBytes'], event.compressedBytes);
      expect(transport['connectTimeoutMs'], 10000);
      expect(transport['receiveTimeoutMs'], 20000);
      expect(transport, isNot(contains('tcpMs')));
      final text = jsonEncode(event.toJson());
      for (final secret in ['private', 'never-print', 'formhash=secret']) {
        expect(text, isNot(contains(secret)));
      }
      expect(utf8.encode(event.htmlSnippet).length, lessThanOrEqualTo(65536));
      await adapter.debugProbe('redirect.php');
      expect(requests, 2);
      expect(sink.events.last.statusCode, 302);
      expect(
        await jar.loadForRequest(Uri.parse('https://other.test/')),
        isEmpty,
      );
      await expectLater(
        adapter.debugProbe('bad.php'),
        throwsA(isA<RateLimitedException>()),
      );
      expect(sink.events.last.statusCode, 429);
      expect(sink.events.last.htmlSnippet, contains('slow down'));
      expect(sink.events.last.htmlSnippet, isNot(contains('sk-test')));
      expect(sink.events.last.htmlSnippet, isNot(contains('plain-custom-key')));
      expect(
        redactSensitiveHeaders({
          'Authorization': 'Basic private',
          'x-api-key': 'private',
          'Cookie': 'a=123; b=456',
          'Set-Cookie': ['c=v; HttpOnly'],
        }).values.join(' '),
        '[REDACTED] [REDACTED] a [REDACTED]; b [REDACTED] c [REDACTED]',
      );
    },
  );
  group('GBK, Dates, VideoLinkRecognizer, ContentHash', () {
    test('decodes raw GBK and single-pass gzip GBK responses', () {
      const text = '欢迎来到 4D4Y 论坛 Discovery & Buy Sell';
      final gbkBytes = gbkCodec.encode(text);
      expect(decodeGbkResponse(gbkBytes), text);

      final gz = gzip.encode(gbkBytes);
      expect(isGzipBytes(gz), isTrue);
      expect(decodeGbkResponse(gz, contentEncoding: 'gzip'), text);

      final form = encodeGbkFormBody(<String, String>{
        'username': '测试 用户',
        'q': 'a-b_c.d~1',
      });
      expect(form, contains('username='));
      expect(form, contains('q=a-b_c.d~1'));
    });

    test('parses unpadded Discuz dates and returns null for time-only', () {
      final dt = DiscuzDates.tryParseDateTime('发表于 2022-6-3 9:05');
      expect(dt, DateTime.utc(2022, 6, 3, 1, 5));
      expect(DiscuzDates.tryParseDateTime('20:56'), isNull);
      expect(
        DiscuzDates.tryParseDateOnly('2026-11-26'),
        DateTime.utc(2026, 11, 26),
      );
    });

    test('recognizes Bilibili, YouTube, Douyin, and direct video links', () {
      final yt = VideoLinkRecognizer.recognize(
        'https://youtu.be/dQw4w9WgXcQ?t=10',
        title: 'Classic Clip',
      );
      expect(yt?.platform, VideoPlatform.youtube);
      expect(yt?.mediaId, 'dQw4w9WgXcQ');
      expect(
        yt?.thumbnailUrl,
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
      );
      expect(yt?.title, 'Classic Clip');

      final ytShorts = VideoLinkRecognizer.recognize(
        'https://www.youtube.com/shorts/abcdefghijk',
      );
      expect(ytShorts?.platform, VideoPlatform.youtube);
      expect(ytShorts?.mediaId, 'abcdefghijk');

      final bili = VideoLinkRecognizer.recognize(
        'https://www.bilibili.com/video/BV1xx411c7mD/?p=1',
      );
      expect(bili?.platform, VideoPlatform.bilibili);
      expect(bili?.mediaId, 'BV1xx411c7mD');

      final b23 = VideoLinkRecognizer.recognize('https://b23.tv/abc123');
      expect(b23?.platform, VideoPlatform.bilibili);

      final dy = VideoLinkRecognizer.recognize(
        'https://v.douyin.com/iRNBho6u/',
      );
      expect(dy?.platform, VideoPlatform.douyin);

      final mp4 = VideoLinkRecognizer.recognize(
        'https://cdn.example.com/demo/clip.mp4',
      );
      expect(mp4?.platform, VideoPlatform.directVideo);
      expect(mp4?.title, 'clip.mp4');

      expect(
        VideoLinkRecognizer.recognize('https://www.4d4y.com/forum/'),
        isNull,
      );
      expect(VideoLinkRecognizer.recognize('javascript:void(0)'), isNull);
    });

    test('computes stable content hash and decodes cfemail', () {
      final content = Content(<Block>[
        TextBlock(<Inline>[const TextRun('Hello 4D4Y')]),
      ]);
      final h1 = computePostContentHash(content, clientTag: 'iOS');
      final h2 = computePostContentHash(content, clientTag: 'iOS');
      final h3 = computePostContentHash(content, clientTag: 'Android');
      expect(h1, equals(h2));
      expect(h1, isNot(equals(h3)));

      // Encode "test@4d4y.com" with XOR key 0x42.
      const plain = 'test@4d4y.com';
      final hex = StringBuffer('42');
      for (final c in plain.codeUnits) {
        hex.write((c ^ 0x42).toRadixString(16).padLeft(2, '0'));
      }
      expect(DiscuzContentParser.decodeCfEmail(hex.toString()), plain);
    });
  });

  group('Real 20 Scrubbed GBK Fixtures Regression', () {
    const listFixtures =
        <({String file, String fid, ThreadListMode mode, bool isBs})>[
          (
            file: 'd-fid2.html',
            fid: '2',
            mode: ThreadListMode.latest,
            isBs: false,
          ),
          (
            file: 'd-fid2-hot.html',
            fid: '2',
            mode: ThreadListMode.hot,
            isBs: false,
          ),
          (
            file: 'd-fid2-digest.html',
            fid: '2',
            mode: ThreadListMode.digest,
            isBs: false,
          ),
          (
            file: 'd-fid6.html',
            fid: '6',
            mode: ThreadListMode.latest,
            isBs: true,
          ),
          (
            file: 'd-fid63.html',
            fid: '63',
            mode: ThreadListMode.latest,
            isBs: true,
          ),
          (
            file: 'd-fid64.html',
            fid: '64',
            mode: ThreadListMode.latest,
            isBs: false,
          ),
          (
            file: 'd-fid70.html',
            fid: '70',
            mode: ThreadListMode.latest,
            isBs: false,
          ),
        ];

    for (final spec in listFixtures) {
      test('parses real list fixture ${spec.file}', () {
        final html = decodeGbkResponse(_loadFixture(spec.file));
        final inspected = PageGuard.inspect(html, requireAuth: true);
        expect(inspected.identity?.username, 'testuser');
        expect(inspected.identity?.userId, '1');

        final page = DiscuzThreadListParser.parse(
          inspected.document,
          boardId: spec.fid,
          requestedPage: 1,
          mode: spec.mode,
          isBuySellSection: spec.isBs,
        );
        expect(page.threads.length, greaterThanOrEqualTo(70));
        expect(page.totalPages, greaterThanOrEqualTo(1));
        for (final thread in page.threads) {
          expect(thread.id, isNotEmpty);
          expect(thread.title, isNotEmpty);
        }
        if (spec.file == 'd-fid2.html') {
          expect(
            page.threads.where((t) => t.isSticky).length,
            greaterThanOrEqualTo(1),
          );
          expect(page.subforums, isNotEmpty);
        }
        if (spec.file == 'd-fid6.html') {
          expect(page.subforums.any((b) => b.id == '63'), isTrue);
          expect(page.threads.any((t) => t.tradeSignal != null), isTrue);
        }
      });
    }

    test('thread lists keep ratings and moderator title styles', () {
      ThreadListPage parse(String file, {String fid = '2'}) =>
          DiscuzThreadListParser.parse(
            PageGuard.inspect(
              decodeGbkResponse(_loadFixture(file)),
              requireAuth: true,
            ).document,
            boardId: fid,
            requestedPage: 1,
            mode: ThreadListMode.latest,
          );
      ThreadSummary byId(ThreadListPage page, String id) =>
          page.threads.singleWhere((t) => t.id == id);

      final page = parse('d-fid2-rated.html');
      expect(page.threads, hasLength(75));
      expect(page.threads.where((t) => t.isRated), hasLength(10));
      expect(page.threads.where((t) => t.isDigest), hasLength(5));
      expect(page.threads.where((t) => t.titleStyle != null), hasLength(6));

      const green = ThreadTitleStyle(color: 0x3C9D40, bold: true);
      final all = byId(page, '3471467');
      expect((all.isRated, all.isDigest, all.titleStyle), (true, true, green));
      // Color without bold, bold color without a rating, rating alone.
      expect(
        byId(page, '3481542').titleStyle,
        const ThreadTitleStyle(color: 0x3C9D40),
      );
      expect(byId(page, '3480968').isRated, isFalse);
      expect(byId(page, '3480968').titleStyle, green);
      expect(byId(page, '3482271').isRated, isTrue);
      expect(byId(page, '3482271').titleStyle, isNull);
      expect(
        byId(page, '2602293').titleStyle,
        const ThreadTitleStyle(color: 0xEE1B2E, bold: true),
      );

      expect(
        parse(
          'd-fid70.html',
          fid: '70',
        ).threads.map((t) => t.titleStyle).nonNulls,
        [const ThreadTitleStyle(bold: true)],
      );
      expect(
        parse('d-fid2-digest.html').threads.where((t) => t.isRated),
        hasLength(59),
      );
    });

    test('title styles read italic and underline, and ignore other CSS', () {
      ThreadTitleStyle? parse(String css) => DiscuzThreadListParser.parse(
        html_parser.parse(
          '<table><tbody id="normalthread_1"><tr><th class="subject">'
          '<span id="thread_1"><a href="viewthread.php?tid=1" style="$css">'
          'T</a></span></th></tr></tbody></table>',
        ),
        boardId: '2',
        requestedPage: 1,
        mode: ThreadListMode.latest,
      ).threads.single.titleStyle;

      expect(
        parse('font-style: italic;text-decoration: underline;color: #2b65b7'),
        const ThreadTitleStyle(color: 0x2B65B7, italic: true, underline: true),
      );
      expect(parse(''), isNull);
      expect(parse('background-color: #EE1B2E; color: red'), isNull);
    });

    test('d-fid2-guest.html triggers AuthRequiredException', () {
      final html = decodeGbkResponse(_loadFixture('d-fid2-guest.html'));
      expect(
        () => PageGuard.inspect(html, requireAuth: true),
        throwsA(isA<AuthRequiredException>()),
      );
    });

    const threadFixtures = <({String file, String tid, int minPosts})>[
      (file: 'd-thread-3477894.html', tid: '3477894', minPosts: 30),
      (file: 'd-thread-3477742-p1.html', tid: '3477742', minPosts: 45),
      (file: 'd-lastpost-2602293.html', tid: '2602293', minPosts: 1),
      (file: 'd-thread-3075777.html', tid: '3075777', minPosts: 1),
      (file: 'd-thread-3259384.html', tid: '3259384', minPosts: 1),
      (file: 'd-thread-3477930.html', tid: '3477930', minPosts: 15),
      (file: 'd-thread-3477811.html', tid: '3477811', minPosts: 40),
      (file: 'd-thread-3477540.html', tid: '3477540', minPosts: 20),
      (file: 'd-thread-3477299.html', tid: '3477299', minPosts: 20),
      (file: 'd-thread-3477968.html', tid: '3477968', minPosts: 5),
    ];
    const replyCounts = <String, int>{
      'd-thread-3259384.html': 7,
      'd-thread-3477299.html': 2,
      'd-thread-3477540.html': 2,
      'd-thread-3477742-p1.html': 11,
      'd-thread-3477811.html': 2,
      'd-thread-3477894.html': 3,
      'd-thread-3477930.html': 1,
      'd-thread-3477968.html': 1,
    };

    for (final spec in threadFixtures) {
      test('parses real thread fixture ${spec.file} with valid canonical IR', () {
        final html = decodeGbkResponse(_loadFixture(spec.file));
        final inspected = PageGuard.inspect(html, requireAuth: true);
        final page = DiscuzThreadPageParser.parse(
          inspected.document,
          threadId: spec.tid,
        );
        expect(page.title, isNotEmpty);
        expect(page.posts.length, greaterThanOrEqualTo(spec.minPosts));

        var prevSortKey = -1;
        var replies = 0;
        for (final post in page.posts) {
          expect(post.sortKey, greaterThan(prevSortKey));
          prevSortKey = post.sortKey;
          final issues = post.content.validate();
          expect(
            issues,
            isEmpty,
            reason:
                'Canonical IR violation in ${spec.file} pid=${post.id}: $issues',
          );
          final encoded = ContentCodec.encode(post.content);
          expect(ContentCodec.decode(encoded), equals(post.content));

          // Re-parsing rawHtml must reproduce identical canonical Content.
          final reparsed = DiscuzContentParser.parseRawHtml(post.rawHtml);
          expect(reparsed.content.validate(), isEmpty);

          final message = inspected.document.getElementById(
            'postmessage_${post.id}',
          );
          if (message == null) continue;
          for (final anchor in message.querySelectorAll('strong > a')) {
            final header = anchor.parent!;
            if (!header.text.trimLeft().startsWith('回复 ')) continue;
            final params = Uri.parse(
              anchor.attributes['href']!,
            ).queryParameters;
            if (params['goto'] != 'findpost') continue;
            final expected = PostRefInline(
              postId: params['pid']!,
              label: anchor.text.trim(),
              authorName: header.querySelector('i')!.text.trim(),
              threadId: params['ptid'],
            );
            for (final content in [post.content, reparsed.content]) {
              final head = content.blocks.first as TextBlock;
              expect(head.inlines, [
                expected,
              ], reason: '${spec.file} ${post.id}');
            }
            replies++;
          }
        }
        expect(replies, replyCounts[spec.file] ?? 0);

        if (spec.file == 'd-thread-3477894.html') {
          final totalImages = page.posts.fold<int>(
            0,
            (sum, p) => sum + p.content.collectImages().length,
          );
          expect(totalImages, greaterThanOrEqualTo(8));
          expect(page.posts.any((p) => p.clientTag != null), isTrue);
        }
        if (spec.file == 'd-thread-3477968.html') {
          final files = page.posts
              .expand((post) => post.content.blocks)
              .whereType<FileBlock>();
          final firmware = files.singleWhere(
            (file) => file.attachmentId == '6179657',
          );
          expect(firmware.filename, endsWith('_1SX.bin'));
          expect(firmware.sizeBytes, 512 * 1024);
          expect(firmware.downloadCount, 0);
          expect(firmware.uploadedAt, DateTime.utc(2026, 11, 24, 16, 24));

          expect(
            page.posts.any((p) => p.content.blocks.any((b) => b is CodeBlock)),
            isTrue,
          );
        }
        if (spec.file == 'd-lastpost-2602293.html') {
          expect(
            page.posts.any(
              (p) => p.content.blocks.any(
                (b) => b is NoticeBlock && b.kind == NoticeKind.blocked,
              ),
            ),
            isTrue,
          );
        }
        if (spec.file == 'd-thread-3075777.html') {
          expect(
            page.posts.any(
              (p) => p.content.blocks.any(
                (b) => b is FallbackBlock && b.source == 'table',
              ),
            ),
            isTrue,
          );
        }
      });
    }

    test('reparses edited and legacy reply headers as separate blocks', () {
      final parsed = DiscuzContentParser.parseRawHtml('''
<td id="postmessage_7"><i class="pstatus">本帖最后由 alice 于 2026-11-26 10:20 编辑</i>
<br>&nbsp;<strong>回复 <a href="redirect.php?goto=findpost&amp;pid=10">2#</a> <i>甲</i> </strong>
<br>&nbsp;<strong><a href="redirect.php?goto=findpost&amp;pid=20">3#</a></strong> <i>乙</i>
<br><br><strong>回复 <a href="redirect.php?goto=findpost&amp;pid=30">4#</a> </strong>&nbsp;
正文第一行<br>正文第二行</td>''');
      expect(DiscuzContentParser.currentParserVersion, 5);
      expect(parsed.editNote, contains('最后由 alice'));
      expect(parsed.editedAt, isNotNull);
      expect(parsed.content.blocks, [
        TextBlock(const [
          PostRefInline(postId: '10', label: '2#', authorName: '甲'),
        ]),
        TextBlock(const [
          PostRefInline(postId: '20', label: '3#', authorName: '乙'),
        ]),
        TextBlock(const [PostRefInline(postId: '30', label: '4#')]),
        TextBlock(const [TextRun('正文第一行\n正文第二行')]),
      ]);
      expect(parsed.content.plainText(), '2# 甲\n\n3# 乙\n\n4#\n\n正文第一行\n正文第二行');
    });

    test('keeps inline and quoted findpost links scoped to the forum', () {
      final content = DiscuzContentParser.parseRawHtml('''
同意 <a href="https://4d4y.com/forum/redirect.php?pid=10&amp;ptid=20&amp;goto=findpost">2#</a> 说的。
<a href="https://example.org/forum/redirect.php?goto=findpost&amp;pid=99">外站</a>
<a href="redirect.php?goto=lastpost&amp;pid=88">末页</a>
<a href="redirect.php?goto=findpost&amp;pid=77x">无效楼号</a>
<div class="quote"><blockquote>另见 <a href="redirect.php?goto=findpost&amp;pid=30&amp;ptid=40">这个回复</a>
<br><font color="#999">甲 发表于 2026-11-26 09:00</font>
<a href="redirect.php?goto=findpost&amp;pid=50&amp;ptid=60"><img src="images/common/back.gif"></a>
</blockquote></div>''').content;
      final body = content.blocks.first as TextBlock;
      expect(body.inlines.whereType<PostRefInline>(), const [
        PostRefInline(postId: '10', label: '2#', threadId: '20'),
      ]);
      expect(
        body.inlines
            .whereType<TextRun>()
            .where((run) => run.href != null)
            .map((run) => run.text),
        ['外站', '末页', '无效楼号'],
      );
      final quote = content.blocks.last as QuoteBlock;
      expect(quote.postId, '50');
      expect(quote.threadId, '60');
      final quoted = quote.blocks.single as TextBlock;
      expect(
        quoted.inlines.last,
        const PostRefInline(postId: '30', label: '这个回复', threadId: '40'),
      );
      expect(ContentCodec.decode(ContentCodec.encode(content)), content);
    });

    test('promotes standalone video links in post HTML to EmbedBlock', () {
      const raw =
          '<td id="postmessage_1">看看这个视频<br><br>'
          '<a href="https://www.bilibili.com/video/BV1xx411c7mD">实测演示</a><br><br>'
          'https://youtu.be/dQw4w9WgXcQ</td>';
      final parsed = DiscuzContentParser.parseRawHtml(raw);
      expect(parsed.content.validate(), isEmpty);
      final embeds = parsed.content.blocks.whereType<EmbedBlock>().toList();
      expect(embeds.length, 2);
      expect(embeds[0].platform, VideoPlatform.bilibili);
      expect(embeds[0].title, '实测演示');
      expect(embeds[1].platform, VideoPlatform.youtube);
      expect(
        embeds[1].thumbnailUrl,
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
      );
    });
  });

  group('Discuz7Adapter HTTP flows', () {
    late _TraceSink sink;
    setUp(() => sink = _TraceSink());
    Discuz7Adapter makeAdapter(
      Future<ResponseBody> Function(RequestOptions options) handler,
    ) {
      return Discuz7Adapter(
        networkObserver: sink,
        cookieJar: CookieJar(),
        useIsolate: true,
        httpClientFactory: (jar, baseUri) {
          final dio = Dio(BaseOptions(baseUrl: baseUri.toString()));
          dio.httpClientAdapter = _FakeHttpAdapter(handler);
          return dio;
        },
      );
    }

    test(
      'a logged-out probe keeps the HTTP result without parsing a login form as a thread',
      () async {
        final adapter = makeAdapter(
          (options) async => ResponseBody.fromString(
            '<div id="umenu"><a href="logging.php?action=login">Login</a></div>'
            '<form action="logging.php?action=login"></form>',
            200,
          ),
        );
        addTearDown(adapter.close);
        for (final path in [
          'viewthread.php?tid=1',
          'forumdisplay.php?fid=2',
          'space.php?uid=1',
        ]) {
          final result = await adapter.debugProbe(path);
          expect(result.statusCode, 200);
          expect(result.pageGuardSummary, 'authRequired');
          expect(result.summary, contains('登录'));
          expect(result.postCount, isNull);
          expect(result.threadCount, isNull);
          expect(sink.events.last.errorMessage, isNull);
        }
      },
    );

    test('a probe never populates the business formhash cache', () async {
      final requests = <String>[];
      final adapter = makeAdapter((options) async {
        requests.add(options.method);
        if (requests.length == 1) {
          return ResponseBody.fromString(
            '<input name="formhash" value="1234abcd">',
            200,
          );
        }
        return ResponseBody.fromString('rate limited', 429);
      });
      addTearDown(adapter.close);
      await adapter.debugProbe('search.php');
      await expectLater(
        adapter.searchThreads(const ForumSearchQuery(keyword: 'read')),
        throwsA(isA<RateLimitedException>()),
      );
      expect(requests, ['GET', 'GET']);
    });

    test(
      'forum failures retain safe timeout details without a second request',
      () async {
        var calls = 0;
        final adapter = makeAdapter((options) async {
          calls++;
          throw DioException.connectionTimeout(
            requestOptions: options,
            timeout: const Duration(seconds: 10),
          );
        });
        addTearDown(adapter.close);
        await expectLater(
          adapter.debugProbe('forumdisplay.php?fid=2'),
          throwsA(isA<NetworkException>()),
        );
        expect(calls, 1);
        final trace = sink.events.single;
        expect(trace.timing?.phase, 'connect');
        expect(trace.timing?.toJson()['result'], 'connectionTimeout');
        expect(trace.errorMessage, 'connectionTimeout');
      },
    );

    for (final kind in [
      HttpTimeoutKind.bodyStall,
      HttpTimeoutKind.firstChunk,
    ]) {
      test('page GET retries once after a ${kind.name} timeout', () async {
        var calls = 0;
        final adapter = makeAdapter((options) async {
          calls++;
          if (calls == 1) {
            throw DioException.receiveTimeout(
              requestOptions: options,
              timeout: const Duration(seconds: 2),
              error: HttpTimeout(kind),
            );
          }
          return ResponseBody.fromBytes(
            _loadFixture('d-thread-3477894.html'),
            200,
          );
        });
        addTearDown(adapter.close);
        final page = await adapter.fetchThreadPage(
          '3477894',
          const PageNumber(1),
        );
        expect(page.posts, isNotEmpty);
        expect(calls, 2);
        expect(sink.events, hasLength(2));
        expect(sink.events.first.errorMessage, 'timeout.${kind.name}');
        expect(sink.events.first.timing?.toJson()['timeoutKind'], kind.name);
        expect(sink.events.last.errorMessage, isNull);
      });
    }

    test('a second page body stall fails without a third request', () async {
      var calls = 0;
      final adapter = makeAdapter((options) async {
        calls++;
        throw DioException.receiveTimeout(
          requestOptions: options,
          timeout: const Duration(seconds: 2),
          error: const HttpTimeout(HttpTimeoutKind.bodyStall),
        );
      });
      addTearDown(adapter.close);
      await expectLater(
        adapter.fetchThreadPage('3477894', const PageNumber(1)),
        throwsA(isA<NetworkException>()),
      );
      expect(calls, 2);
      expect(sink.events, hasLength(2));
      expect(
        sink.events.map((event) => event.errorMessage),
        everyElement('timeout.bodyStall'),
      );
    });

    test('non-stall timeouts are not retried for page GET', () async {
      var calls = 0;
      final adapter = makeAdapter((options) async {
        calls++;
        throw DioException.receiveTimeout(
          requestOptions: options,
          timeout: const Duration(seconds: 2),
          error: const HttpTimeout(HttpTimeoutKind.overall),
        );
      });
      addTearDown(adapter.close);
      await expectLater(
        adapter.fetchThreadPage('3477894', const PageNumber(1)),
        throwsA(isA<NetworkException>()),
      );
      expect(calls, 1);
      expect(sink.events, hasLength(1));
      expect(sink.events.single.errorMessage, 'timeout.overall');
    });

    test('failed page responses keep received status and headers', () async {
      var calls = 0;
      final adapter = makeAdapter((options) async {
        calls++;
        if (calls == 1) {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.receiveTimeout,
            error: const HttpTimeout(HttpTimeoutKind.bodyStall),
            response: Response<Object?>(
              requestOptions: options,
              statusCode: 200,
              headers: Headers.fromMap({
                'cf-cache-status': ['DYNAMIC'],
                'set-cookie': ['private=secret'],
              }),
            ),
          );
        }
        return ResponseBody.fromBytes(
          _loadFixture('d-thread-3477894.html'),
          200,
        );
      });
      addTearDown(adapter.close);
      final page = await adapter.fetchThreadPage(
        '3477894',
        const PageNumber(1),
      );
      expect(page.posts, isNotEmpty);
      expect(calls, 2);
      final failed = sink.events.first;
      expect(failed.statusCode, 200);
      expect(failed.redactedResponseHeaders['cf-cache-status'], isNotEmpty);
      expect(jsonEncode(failed.toJson()), isNot(contains('private=secret')));
    });

    test(
      'one authenticated board response supplies identity and latest page',
      () async {
        var requests = 0;
        final adapter = makeAdapter((options) async {
          requests++;
          expect(options.uri.queryParameters, {'fid': '6', 'page': '1'});
          return ResponseBody.fromBytes(_loadFixture('d-fid6.html'), 200);
        });
        addTearDown(adapter.close);
        final result = (await adapter.restoreSessionWithPage('6'))!;
        expect(result.session.userId, isNotEmpty);
        expect(result.page!.boardId, '6');
        expect(result.page!.threads, isNotEmpty);
        expect(requests, 1);
        expect(sink.events, hasLength(1));
      },
    );

    test('guest HTML is never handed to the feed', () async {
      final adapter = makeAdapter(
        (_) async =>
            ResponseBody.fromBytes(_loadFixture('d-fid2-guest.html'), 200),
      );
      addTearDown(adapter.close);
      expect(await adapter.restoreSessionWithPage('2'), isNull);
    });

    test(
      'login, restoreSession, fetchBoards, fetchThreadList, fetchThreadPage, logout',
      () async {
        final adapter = makeAdapter((options) async {
          final uri = options.uri.toString();
          if (uri.contains('logging.php?action=login') &&
              options.method == 'GET') {
            return ResponseBody.fromBytes(_loadFixture('logging.html'), 200);
          }
          if (uri.contains('loginsubmit=yes') && options.method == 'POST') {
            return ResponseBody.fromBytes(
              _loadFixture('login-result.html'),
              200,
            );
          }
          if (uri.contains('forumdisplay.php') && uri.contains('fid=2')) {
            return ResponseBody.fromBytes(_loadFixture('d-fid2.html'), 200);
          }
          if (uri.contains('forumdisplay.php') && uri.contains('fid=6')) {
            return ResponseBody.fromBytes(_loadFixture('d-fid6.html'), 200);
          }
          if (uri.contains('redirect.php') && uri.contains('goto=findpost')) {
            return ResponseBody.fromBytes(
              const <int>[],
              302,
              headers: <String, List<String>>{
                'location': <String>[
                  'viewthread.php?tid=3477894&page=1#pid74962396',
                ],
              },
            );
          }
          if (uri.contains('redirect.php') && uri.contains('goto=lastpost')) {
            return ResponseBody.fromBytes(
              _loadFixture('d-lastpost-2602293.html'),
              200,
            );
          }
          if (uri.contains('viewthread.php')) {
            return ResponseBody.fromBytes(
              _loadFixture('d-thread-3477894.html'),
              200,
            );
          }
          return ResponseBody.fromBytes(utf8.encode('not found'), 404);
        });

        final boards = await adapter.fetchBoards();
        expect(boards.length, 2);
        expect(boards[0].id, '2');
        expect(boards[1].id, '6');

        final session = await adapter.login(
          const LoginRequest(username: 'testuser', password: 'secret'),
        );
        final login = sink.events.singleWhere((e) => e.method == 'POST');
        expect(login.htmlSnippet, '[REDACTED]');
        expect(jsonEncode(login.toJson()), isNot(contains('secret')));
        expect(session.username, 'testuser');
        expect(session.userId, '1');

        final list = await adapter.fetchThreadList('2', page: 1);
        expect(list.threads, isNotEmpty);

        final page1 = await adapter.fetchThreadPage(
          '3477894',
          const PageNumber(1),
        );
        expect(page1.posts, isNotEmpty);

        final last = await adapter.fetchThreadPage('2602293', const LastPage());
        expect(last.posts, isNotEmpty);

        final located = await adapter.fetchThreadPage(
          '3477894',
          const ContainingPost('74962396'),
        );
        expect(located.posts, isNotEmpty);

        expect(
          adapter.avatarUri('12345').toString(),
          'https://www.4d4y.com/forum/uc_server/data/avatar/000/01/23/45_avatar_big.jpg',
        );
        expect(adapter.avatarUri('abc'), isNull);
        expect(
          adapter.threadWebUri('100', postId: '200').toString(),
          contains('findpost'),
        );
        expect(
          adapter.threadWebUri('100').toString(),
          'https://www.4d4y.com/forum/viewthread.php?tid=100',
        );

        await adapter.logout();
        await adapter.close();
      },
    );

    test(
      'maps 401, 429, 403, Cloudflare challenge, and emits expired once',
      () async {
        var mode = 'guest';
        final adapter = makeAdapter((options) async {
          return switch (mode) {
            'guest' => ResponseBody.fromBytes(
              _loadFixture('d-fid2-guest.html'),
              200,
            ),
            '429' => ResponseBody.fromBytes(const <int>[], 429),
            '403' => ResponseBody.fromBytes(const <int>[], 403),
            'cf' => ResponseBody.fromBytes(
              utf8.encode(
                '<html><script>window._cf_chl_opt={}</script></html>',
              ),
              403,
            ),
            '500' => ResponseBody.fromBytes(utf8.encode('server error'), 500),
            _ => ResponseBody.fromBytes(const <int>[], 401),
          };
        });

        final events = <SessionState>[];
        final sub = adapter.sessionChanges.listen(events.add);

        await expectLater(
          () => adapter.fetchThreadList('2'),
          throwsA(isA<AuthRequiredException>()),
        );
        await expectLater(
          () => adapter.fetchThreadList('2'),
          throwsA(isA<AuthRequiredException>()),
        );
        await Future<void>.delayed(Duration.zero);
        expect(events, <SessionState>[SessionState.expired]);

        mode = '429';
        await expectLater(
          () => adapter.fetchThreadList('2'),
          throwsA(isA<RateLimitedException>()),
        );

        mode = '403';
        await expectLater(
          () => adapter.fetchThreadList('2'),
          throwsA(isA<ForbiddenException>()),
        );

        mode = 'cf';
        await expectLater(
          () => adapter.fetchThreadList('2'),
          throwsA(isA<ChallengeRequiredException>()),
        );

        mode = '500';
        await expectLater(
          () => adapter.fetchThreadList('2'),
          throwsA(isA<NetworkException>()),
        );

        expect(
          () => adapter.fetchThreadList('99999'),
          throwsA(isA<ForbiddenException>()),
        );
        expect(
          () => adapter.fetchThreadList('2', page: 0),
          throwsArgumentError,
        );

        await sub.cancel();
        await adapter.close();
      },
    );

    test(
      'covers edge HTML structures, CSS styles, attachments, login failures, and cookie storage',
      () async {
        const richRaw = '''
<td id="postmessage_99">
  <i class="pstatus">本帖最后由 alice 于 2026-11-26 10:20 编辑</i>
  <p style="text-align: center"><font color="#f00" size="5">大字</font>
  <span style="font-size: 10pt; color: rgb(10, 20, 30)">小字</span>
  <b>粗</b><i>斜</i><u>下</u><s>删</s><code>行内</code><sup>上</sup><sub>下</sub></p>
  <div class="quote"><blockquote>
    <div class="quote"><blockquote>
      <div class="quote"><blockquote>深层引用展平</blockquote></div>
    </blockquote></div>
    <font color="#999999">bob 发表于 2026-11-26 09:00</font>
    <a href="redirect.php?goto=findpost&amp;pid=10">查看</a>
  </blockquote></div>
  <ul><li>一级<ul><li>二级</li></ul></li></ul>
  <ol><li>有序一</li></ol>
  <a href="http://bad url">非法链接文字</a>
  <font size="1">Sent from Dejavu</font>
</td>
<div class="postattachlist">
  <dl class="t_attachlist">
    <dt><a href="attachment.php?aid=SCRUBBED">manual.pdf</a></dt>
    <dd><em>(1.5 MB)</em></dd>
  </dl>
  <dl class="t_attachlist">
    <dt><a href="attachment.php?aid=SCRUBBED">notes.txt</a></dt>
    <dd><em>(512 B)</em></dd>
  </dl>
  <dl class="t_attachlist">
    <dt><a href="attachment.php?aid=SCRUBBED">archive.zip</a></dt>
    <dd><em>(2.0 KB)</em></dd>
  </dl>
</div>''';

        final parsed = DiscuzContentParser.parseRawHtml(richRaw);
        expect(parsed.content.validate(), isEmpty);
        expect(parsed.editedAt, isNotNull);
        expect(parsed.clientTag, 'Sent from Dejavu');
        expect(parsed.content.blocks.whereType<FileBlock>().length, 3);
        expect(parsed.content.blocks.whereType<QuoteBlock>().length, 1);

        final tempDir = Directory.systemTemp.createTempSync(
          'dejavu_cookie_test_',
        );
        try {
          final storage = RestrictedFileStorage(tempDir.path);
          await storage.init(true, false);
          await storage.write('test_cookie', 'val=1');
          final jar = PersistCookieJar(storage: storage);
          final dio = createDefaultDiscuzDio(
            jar,
            Uri.parse('https://www.4d4y.com/forum/'),
          );
          expect(
            dio.options.headers[HttpHeaders.userAgentHeader],
            kDiscuzDesktopUserAgent,
          );
          dio.close(force: true);
        } finally {
          tempDir.deleteSync(recursive: true);
        }

        var phase = 'missing_formhash';
        final adapter = makeAdapter((options) async {
          final uri = options.uri.toString();
          if (phase == 'missing_formhash') {
            return ResponseBody.fromBytes(
              utf8.encode('<html>no form</html>'),
              200,
            );
          }
          if (uri.contains('logging.php?action=login') &&
              options.method == 'GET') {
            return ResponseBody.fromBytes(_loadFixture('logging.html'), 200);
          }
          if (uri.contains('loginsubmit=yes')) {
            return ResponseBody.fromBytes(
              gbkCodec.encode('<root><![CDATA[密码错误，请重试]]></root>'),
              200,
            );
          }
          if (uri.contains('filter=172800')) {
            expect(options.uri.path, endsWith('forumdisplay.php'));
            expect(options.uri.queryParameters, {
              'fid': '2',
              'filter': '172800',
              'orderby': 'replies',
              'page': '1',
            });
            return ResponseBody.fromBytes(_loadFixture('d-fid2-hot.html'), 200);
          }
          if (uri.contains('orderby=heats')) {
            return ResponseBody.fromBytes(_loadFixture('d-fid2-hot.html'), 200);
          }
          if (uri.contains('filter=digest')) {
            return ResponseBody.fromBytes(
              _loadFixture('d-fid2-digest.html'),
              200,
            );
          }
          if (uri.contains('viewthread.php')) {
            return ResponseBody.fromBytes(
              utf8.encode('<html><body>empty</body></html>'),
              200,
            );
          }
          return ResponseBody.fromBytes(
            utf8.encode('logging.php?action=login'),
            500,
          );
        });

        await expectLater(
          () => adapter.login(const LoginRequest(username: 'u', password: 'p')),
          throwsA(isA<ParseException>()),
        );

        phase = 'bad_login';
        await expectLater(
          () => adapter.login(const LoginRequest(username: 'u', password: 'p')),
          throwsA(isA<AuthRequiredException>()),
        );

        expect(await adapter.restoreSession(), isNull);
        final hot = await adapter.fetchThreadList(
          '2',
          mode: ThreadListMode.hot,
        );
        expect(hot.mode, ThreadListMode.hot);
        final filtered = await adapter.fetchThreadList(
          '2',
          timeQuery: const ThreadListTimeQuery(filterSeconds: 172800),
        );
        expect(filtered.threads.map((t) => t.id), hot.threads.map((t) => t.id));
        final digest = await adapter.fetchThreadList(
          '2',
          mode: ThreadListMode.digest,
        );
        expect(digest.mode, ThreadListMode.digest);

        await expectLater(
          () => adapter.fetchThreadPage('1', const PageNumber(1)),
          throwsA(isA<ParseException>()),
        );

        await adapter.close();
      },
    );

    test(
      'recognizes the real Cloudflare challenge fixture and imports only clearance cookies',
      () async {
        final html = File(
          'test/fixtures/cloudflare-challenge.html',
        ).readAsStringSync();
        expect(PageGuard.isCloudflareChallenge(html), isTrue);
        expect(
          () => DiscuzLoginFormParser.parse(html),
          throwsA(isA<ChallengeRequiredException>()),
        );

        final adapter = Discuz7Adapter(
          cookieJar: CookieJar(),
          baseUri: Uri.parse('https://www.4d4y.com/forum/'),
        );
        addTearDown(adapter.close);
        await adapter.importChallengeCookies(<String, String>{
          'cf_clearance': 'clearance-token',
          '__cf_bm': 'bm-token',
          'cdb_auth': 'must-not-import',
          'cdb_sid': 'must-not-import',
        });
        final cookies = await adapter.inspectCookies();
        expect(
          cookies.map((cookie) => cookie.name),
          containsAll(<String>['cf_clearance', '__cf_bm']),
        );
        expect(cookies.any((cookie) => cookie.name == 'cdb_auth'), isFalse);
        expect(cookies.any((cookie) => cookie.name == 'cdb_sid'), isFalse);
        final clearance = cookies.firstWhere(
          (cookie) => cookie.name == 'cf_clearance',
        );
        expect(clearance.secure, isTrue);
        expect(clearance.httpOnly, isTrue);
        expect(clearance.domain, 'www.4d4y.com');
        expect(
          adapter.challengeWebUri,
          Uri.parse('https://www.4d4y.com/forum/'),
        );
      },
    );

    test(
      'login form parses security questions and submits the chosen question id',
      () async {
        var loggingGets = 0;
        String? posted;
        final adapter = makeAdapter((options) async {
          if (options.method == 'GET') {
            if (options.uri.path.endsWith('logging.php')) {
              loggingGets++;
              expect(options.uri.queryParameters['action'], 'login');
              return ResponseBody.fromBytes(_loadFixture('logging.html'), 200);
            }
            return ResponseBody.fromBytes(_loadFixture('d-fid2.html'), 200);
          }
          posted = options.data as String;
          return ResponseBody.fromBytes(_loadFixture('login-result.html'), 200);
        });
        addTearDown(adapter.close);

        final form = await adapter.fetchLoginForm();
        expect(form.formhash, '00000000');
        expect(form.sid, isEmpty);
        expect(form.captchaRequired, isFalse);
        expect(
          form.questions.first,
          const SecurityQuestion(id: 0, label: '安全提问'),
        );
        expect(form.selectableQuestions.length, 7);
        expect(
          form.selectableQuestions.last,
          const SecurityQuestion(id: 7, label: '驾驶执照的最后四位数字'),
        );

        final session = await adapter.login(
          const LoginRequest(
            username: 'dx3906',
            password: '123456',
            questionId: 7,
            answer: '0000',
          ),
        );
        expect(session.userId, '1');
        expect(loggingGets, 1);
        expect(posted, contains('questionid=7'));
        expect(posted, contains('answer=0000'));
        expect(posted, contains('formhash=00000000'));
      },
    );

    test('login failure, captcha page and strike map to typed errors', () async {
      var mode = 'failed';
      final adapter = makeAdapter((options) async {
        if (options.method == 'GET') {
          if (mode == 'captcha_page') {
            return ResponseBody.fromBytes(
              _loadFixture('login-seccode.xml'),
              200,
            );
          }
          if (mode == 'cf') {
            return ResponseBody.fromString(
              '<html><script>window._cf_chl_opt = {}</script></html>',
              403,
            );
          }
          return ResponseBody.fromBytes(_loadFixture('logging.html'), 200);
        }
        return switch (mode) {
          'failed' => ResponseBody.fromBytes(
            _loadFixture('login-failed.xml'),
            200,
          ),
          'strike' => ResponseBody.fromBytes(
            gbkCodec.encode(
              '<?xml version="1.0" encoding="gbk"?><root><![CDATA[登录失败次数过多，请15分钟后再试]]></root>',
            ),
            200,
          ),
          'captcha_error' => ResponseBody.fromBytes(
            gbkCodec.encode(
              '<?xml version="1.0" encoding="gbk"?><root><![CDATA[验证码输入错误，请重新填写。]]></root>',
            ),
            200,
          ),
          _ => ResponseBody.fromBytes(_loadFixture('login-result.html'), 200),
        };
      });
      addTearDown(adapter.close);

      await expectLater(
        () => adapter.login(const LoginRequest(username: 'u', password: 'p')),
        throwsA(
          isA<AuthRequiredException>().having(
            (error) => error.message,
            'message',
            contains('还可以尝试 4 次'),
          ),
        ),
      );

      mode = 'captcha_page';
      final captchaForm = await adapter.fetchLoginForm();
      expect(captchaForm.captchaRequired, isTrue);
      await expectLater(
        () => adapter.login(const LoginRequest(username: 'u', password: 'p')),
        throwsA(isA<ChallengeRequiredException>()),
      );

      mode = 'cf';
      await expectLater(
        adapter.fetchLoginForm(),
        throwsA(isA<ChallengeRequiredException>()),
      );

      mode = 'strike';
      await expectLater(
        () => adapter.login(const LoginRequest(username: 'u', password: 'p')),
        throwsA(isA<RateLimitedException>()),
      );

      mode = 'captcha_error';
      await expectLater(
        () => adapter.login(const LoginRequest(username: 'u', password: 'p')),
        throwsA(isA<ChallengeRequiredException>()),
      );
    });

    test(
      'parses real space.php profiles, search.php user threads, and viewthread author previews',
      () async {
        // 1. AuthorPreview from real d-thread-3259384.html
        final threadHtml = decodeGbkResponse(
          _loadFixture('d-thread-3259384.html'),
        );
        final threadDoc = PageGuard.inspect(threadHtml).document;
        final threadPage = DiscuzThreadPageParser.parse(
          threadDoc,
          threadId: '3259384',
        );
        final firstAuthor = threadPage.posts.first.authorPreview;
        expect(firstAuthor, isNotNull);
        expect(firstAuthor!.userId, '141634');
        expect(firstAuthor.username, 'hummer1114');
        expect(firstAuthor.userGroup, '西方失落～');
        expect(firstAuthor.rankLevel, 7);
        expect(firstAuthor.isOnline, isTrue);
        expect(firstAuthor.postCount, 36527);
        expect(firstAuthor.digestCount, 1);
        expect(firstAuthor.readAccess, 10);
        expect(firstAuthor.onlineHours, 14544);
        expect(firstAuthor.registeredAt, DateTime.utc(2005, 1, 25));

        // 2. Real self & public space.php fixtures + search.php user threads via Discuz7Adapter
        final adapter = makeAdapter((options) async {
          final uri = options.uri.toString();
          if (uri.contains('space.php') &&
              options.uri.queryParameters['uid'] == '1') {
            return ResponseBody.fromBytes(
              _loadFixture('d-space-self.html'),
              200,
            );
          }
          if (uri.contains('space.php') &&
              options.uri.queryParameters['uid'] == '141634') {
            return ResponseBody.fromBytes(
              _loadFixture('d-space-141634.html'),
              200,
            );
          }
          if (uri.contains('search.php')) {
            return ResponseBody.fromBytes(
              _loadFixture('d-user-threads-141634.html'),
              200,
            );
          }
          return ResponseBody.fromBytes(const <int>[], 404);
        });

        expect(
          adapter.capabilities.contains(ForumCapability.userProfile),
          isTrue,
        );
        expect(
          adapter.userProfileWebUri('141634').toString(),
          'https://www.4d4y.com/forum/space.php?uid=141634',
        );

        final selfProfile = await adapter.fetchUserProfile('1');
        expect(selfProfile.userId, '1');
        expect(selfProfile.username, 'testuser');
        expect(selfProfile.userGroup, '初级会员');
        expect(selfProfile.postLevelTitle, '刚开始');
        expect(selfProfile.postCount, 57);
        expect(selfProfile.postsPerDay, 0.01);
        expect(selfProfile.pageViews, 4200);
        expect(selfProfile.readAccess, 10);
        expect(selfProfile.onlineHours, 224.17);
        expect(selfProfile.monthlyOnlineHours, 13.33);
        expect(selfProfile.upgradeRemainingHours, 16);
        expect(selfProfile.extCredits['威望'], 0);
        expect(selfProfile.extCredits['金钱'], 0);
        expect(selfProfile.buyerCredit, 0);
        expect(selfProfile.sellerCredit, 0);
        expect(selfProfile.registeredAt, DateTime.utc(2012, 7, 23));

        final otherProfile = await adapter.fetchUserProfile('141634');
        expect(otherProfile.userId, '141634');
        expect(otherProfile.username, 'hummer1114');
        expect(otherProfile.postLevelTitle, '西方失落～');
        expect(otherProfile.rankLevel, 7);
        expect(otherProfile.postCount, 36534);
        expect(otherProfile.digestCount, 1);
        expect(otherProfile.pageViews, 295143);
        expect(otherProfile.onlineHours, 14547.5);
        expect(otherProfile.monthlyOnlineHours, 11.5);
        expect(
          otherProfile.threadsSearchPath,
          contains('search.php?srchuid=141634'),
        );

        final threadsPage = await adapter.fetchUserThreads('141634');
        expect(threadsPage.userId, '141634');
        expect(threadsPage.page, 1);
        expect(threadsPage.totalPages, 14);
        expect(threadsPage.items, isNotEmpty);
        expect(threadsPage.items.first.threadId, '3259384');
        expect(threadsPage.items.first.title, '苏州旅游汇总');
        expect(threadsPage.items.first.boardId, '2');
        expect(threadsPage.items.first.boardName, 'Discovery');
        expect(threadsPage.items.first.isDigest, isTrue);
        expect(threadsPage.items.first.hasImage, isTrue);
        expect(threadsPage.hasMore, isTrue);
        expect(threadsPage.nextPagePath, contains('searchid=415'));

        expect(() => adapter.fetchUserProfile('0'), throwsArgumentError);
        expect(() => adapter.fetchUserThreads('abc'), throwsArgumentError);
        await expectLater(
          adapter.fetchUserThreads(
            '141634',
            cancellation: _TestCancellation()..cancel(),
          ),
          throwsA(isA<NetworkException>()),
        );

        await adapter.close();
      },
    );

    test(
      'keyword result fixtures follow the server link to distinct rows',
      () async {
        final calls = <String>[];
        final adapter = makeAdapter((options) async {
          calls.add(options.method);
          if (options.method == 'POST') {
            expect(options.data, contains('formhash=00000000'));
          }
          final fixture = options.method == 'POST'
              ? 'd-search-results-p1.html'
              : options.uri.queryParameters['page'] == '2'
              ? 'd-search-results-p2.html'
              : 'd-search-form.html';
          return ResponseBody.fromBytes(_loadFixture(fixture), 200);
        });
        addTearDown(adapter.close);
        final first = await adapter.searchThreads(
          const ForumSearchQuery(keyword: '键盘'),
        );
        expect(first.items.map((t) => t.id), ['101', '102']);
        expect(first.nextPagePath, contains('page=2'));
        final next = await adapter.searchThreads(
          ForumSearchQuery(keyword: '键盘', pagePath: first.nextPagePath),
        );
        expect(next.items.map((t) => t.id), ['201', '202']);
        expect(calls, ['GET', 'POST', 'GET']);
      },
    );

    test(
      'searchThreads encodes GBK query, parses results, handles cooldown, empty results, refresh and cancellation',
      () async {
        String? capturedPostBody;
        var searchFormFetched = 0;
        var followedRefresh = 0;

        final adapter = makeAdapter((options) async {
          final uri = options.uri.toString();
          if (uri.contains('search.php') && options.method == 'GET') {
            if (uri.contains('searchid=999')) {
              followedRefresh++;
              return ResponseBody.fromBytes(
                _loadFixture('d-user-threads-141634.html'),
                200,
              );
            }
            if (uri.contains('searchid=415')) {
              return ResponseBody.fromBytes(
                _loadFixture('d-user-threads-141634.html'),
                200,
              );
            }
            searchFormFetched++;
            const formHtml =
                '<html><body><div id="umenu"><a href="space.php?uid=1">testuser</a></div>'
                '<form action="search.php"><input type="hidden" name="formhash" value="00000000" /></form></body></html>';
            return ResponseBody.fromBytes(gbkCodec.encode(formHtml), 200);
          }
          if (uri.contains('search.php') && options.method == 'POST') {
            capturedPostBody = options.data?.toString();
            final body = capturedPostBody ?? '';
            if (body.contains(encodeGbkFormComponent('冷却测试'))) {
              const cooldownHtml =
                  '<html><body><div id="umenu"><a href="space.php?uid=1">testuser</a></div>'
                  '<div class="alert_error"><p>对不起，您在 20 秒内只能进行一次搜索。</p></div></body></html>';
              return ResponseBody.fromBytes(gbkCodec.encode(cooldownHtml), 200);
            }
            if (body.contains(encodeGbkFormComponent('无结果词'))) {
              const emptyHtml =
                  '<html><body><div id="umenu"><a href="space.php?uid=1">testuser</a></div>'
                  '<div class="alert_info"><p>对不起，没有找到匹配结果。</p></div></body></html>';
              return ResponseBody.fromBytes(gbkCodec.encode(emptyHtml), 200);
            }
            if (body.contains(encodeGbkFormComponent('跳转测试'))) {
              const refreshHtml =
                  '<html><head><meta http-equiv="refresh" content="0;url=search.php?searchid=999&amp;orderby=lastpost" /></head>'
                  '<body><div id="umenu"><a href="space.php?uid=1">testuser</a></div>'
                  '<div class="alert_right"><p>搜索完成</p></div></body></html>';
              return ResponseBody.fromBytes(gbkCodec.encode(refreshHtml), 200);
            }
            return ResponseBody.fromBytes(
              _loadFixture('d-user-threads-141634.html'),
              200,
            );
          }
          return ResponseBody.fromBytes(const <int>[], 404);
        });
        addTearDown(adapter.close);

        expect(adapter.capabilities.contains(ForumCapability.search), isTrue);

        // Empty query returns empty page with zero requests.
        final blank = await adapter.searchThreads(
          const ForumSearchQuery(keyword: '   '),
        );
        expect(blank.items, isEmpty);
        expect(searchFormFetched, 0);

        // Normal GBK keyword search fetches formhash once and submits GBK body.
        final res = await adapter.searchThreads(
          const ForumSearchQuery(
            keyword: '苏州旅游',
            boardId: '2',
            days: 30,
            sort: ThreadListSort.replies,
          ),
        );
        expect(searchFormFetched, 1);
        expect(capturedPostBody, contains('formhash=00000000'));
        expect(
          capturedPostBody,
          contains('srchtxt=${encodeGbkFormComponent('苏州旅游')}'),
        );
        expect(capturedPostBody, contains('srchfid%5B%5D=2'));
        expect(capturedPostBody, contains('srchfrom=${30 * 86400}'));
        expect(capturedPostBody, contains('orderby=replies'));
        expect(res.items, isNotEmpty);
        expect(res.items.first.id, '3259384');
        expect(res.items.first.title, '苏州旅游汇总');
        expect(res.nextPagePath, contains('searchid=415'));

        // Follow-up pagination uses pagePath directly without re-POSTing.
        final page2 = await adapter.searchThreads(
          ForumSearchQuery(keyword: '苏州旅游', pagePath: res.nextPagePath),
        );
        expect(page2.items, isNotEmpty);
        expect(searchFormFetched, 1);

        // Meta refresh redirect target is automatically followed.
        final redirected = await adapter.searchThreads(
          const ForumSearchQuery(keyword: '跳转测试'),
        );
        expect(followedRefresh, 1);
        expect(redirected.items, isNotEmpty);

        // Cooldown notice maps to typed RateLimitedException with retryAfter.
        await expectLater(
          adapter.searchThreads(const ForumSearchQuery(keyword: '冷却测试')),
          throwsA(
            isA<RateLimitedException>().having(
              (e) => e.retryAfter,
              'retryAfter',
              const Duration(seconds: 20),
            ),
          ),
        );

        // Empty result notice returns clean empty ForumSearchPage.
        final empty = await adapter.searchThreads(
          const ForumSearchQuery(keyword: '无结果词'),
        );
        expect(empty.items, isEmpty);
        expect(empty.totalCount, 0);

        // Pre-cancelled ForumCancellation aborts immediately.
        final cancelled = _TestCancellation()..cancel();
        await expectLater(
          adapter.searchThreads(
            const ForumSearchQuery(keyword: '苏州旅游'),
            cancellation: cancelled,
          ),
          throwsA(isA<NetworkException>()),
        );
      },
    );

    test(
      'parses all 5 real scrubbed 4D4Y search.php fixtures and resolves gotopost.php?pid',
      () async {
        String? capturedBody;
        final adapter = makeAdapter((options) async {
          final uri = options.uri.toString();
          if (uri.contains('gotopost.php')) {
            return ResponseBody.fromBytes(
              const <int>[],
              301,
              headers: <String, List<String>>{
                'location': <String>[
                  'viewthread.php?tid=3480056&page=2#pid75011133',
                ],
              },
            );
          }
          if (uri.contains('search.php') && options.method == 'GET') {
            if (uri.contains('srchtype=fulltext')) {
              return ResponseBody.fromBytes(
                _loadFixture('d-search-fulltext-cn.html'),
                200,
              );
            }
            if (uri.contains('srchfid%5B0%5D=6')) {
              return ResponseBody.fromBytes(
                _loadFixture('d-search-fid6-cn.html'),
                200,
              );
            }
            if (uri.contains('zzzxqjv')) {
              return ResponseBody.fromBytes(
                _loadFixture('d-search-empty.html'),
                200,
              );
            }
            if (uri.contains('srchtxt=Apple')) {
              return ResponseBody.fromBytes(
                _loadFixture('d-search-title-results.html'),
                200,
              );
            }
            return ResponseBody.fromBytes(
              _loadFixture('d-search-form.html'),
              200,
            );
          }
          if (uri.contains('search.php') && options.method == 'POST') {
            capturedBody = options.data?.toString() ?? '';
            // Real 4D4Y Discuz! 7.2 responds to POST search.php with HTTP 302
            // + empty body + Location: search.php?srchtxt=...&srchtype=...
            // Dart HttpClient does NOT auto-follow POST 302, so the adapter
            // MUST manually follow Location via GET.
            if (capturedBody!.contains('srchtype=fulltext')) {
              return ResponseBody.fromBytes(
                const <int>[],
                302,
                headers: const <String, List<String>>{
                  'location': <String>[
                    'search.php?srchtxt=%BF%A7%B7%C8%BB%FA&srchtype=fulltext&searchsubmit=true&srchfid%5B0%5D=all',
                  ],
                },
              );
            }
            if (capturedBody!.contains('srchfid%5B%5D=6')) {
              return ResponseBody.fromBytes(
                const <int>[],
                302,
                headers: const <String, List<String>>{
                  'location': <String>[
                    'search.php?srchtxt=%B3%F6&srchtype=title&searchsubmit=true&srchfid%5B0%5D=6',
                  ],
                },
              );
            }
            if (capturedBody!.contains('zzzxqjv')) {
              return ResponseBody.fromBytes(
                const <int>[],
                302,
                headers: const <String, List<String>>{
                  'location': <String>[
                    'search.php?srchtxt=zzzxqjv&srchtype=title&searchsubmit=true&srchfid%5B0%5D=all',
                  ],
                },
              );
            }
            return ResponseBody.fromBytes(
              const <int>[],
              302,
              headers: const <String, List<String>>{
                'location': <String>[
                  'search.php?srchtxt=Apple&srchtype=title&searchsubmit=true&srchfid%5B0%5D=all',
                ],
              },
            );
          }
          return ResponseBody.fromBytes(const <int>[], 404);
        });
        addTearDown(adapter.close);

        // 1. Real title search ("Apple")
        final titlePage = await adapter.searchThreads(
          const ForumSearchQuery(keyword: 'Apple'),
        );
        expect(capturedBody, contains('srchfrom=0'));
        expect(titlePage.searchType, ForumSearchType.title);
        expect(titlePage.items.length, 48);
        expect(titlePage.totalCount, 8585);
        expect(titlePage.nextPagePath, contains('page=2'));
        expect(capturedBody, contains('srchfid%5B%5D=all'));

        // 2. Real Buy & Sell GBK Chinese + srchfid[]=6
        final bsPage = await adapter.searchThreads(
          const ForumSearchQuery(
            keyword: '出',
            boardId: '6',
            days: 30,
            filter: ForumSearchFilter.digest,
            authorName: 'testauthor',
          ),
        );
        expect(capturedBody, contains('srchfid%5B%5D=6'));
        expect(capturedBody, contains('srchfilter=digest'));
        expect(capturedBody, contains('srchuname=testauthor'));
        expect(bsPage.items.length, 50);
        expect(bsPage.totalCount, 359);
        expect(bsPage.items.every((t) => t.boardId == '6'), isTrue);

        // 3. Real full-text search (`srchtype=fulltext`, `div.sp_list`)
        final ftPage = await adapter.searchThreads(
          const ForumSearchQuery(
            keyword: '咖啡机',
            searchType: ForumSearchType.fulltext,
            days: 7,
          ),
        );
        expect(capturedBody, contains('srchtype=fulltext'));
        expect(capturedBody, contains('srchfrom=${7 * 86400}'));
        expect(ftPage.searchType, ForumSearchType.fulltext);
        expect(ftPage.items, isEmpty);
        expect(ftPage.postHits.length, 50);
        expect(ftPage.totalCount, 8936);
        expect(ftPage.nextPagePath, contains('srchtype=fulltext'));
        final firstHit = ftPage.postHits.first;
        expect(firstHit.postId, isNotEmpty);
        expect(firstHit.title, isNotEmpty);
        expect(firstHit.snippet, isNotEmpty);
        expect(firstHit.boardId, isNotEmpty);

        // 4. Real empty result page
        final emptyPage = await adapter.searchThreads(
          const ForumSearchQuery(keyword: 'zzzxqjv', days: 0),
        );
        expect(emptyPage.isEmpty, isTrue);
        expect(emptyPage.totalCount, 0);
        expect(emptyPage.nextPagePath, isNull);

        // 5. gotopost.php?pid=... redirect resolution
        final resolved = await adapter.resolvePostLocation('75011133');
        expect(resolved, isNotNull);
        expect(resolved!.threadId, '3480056');
        expect(resolved.page, 2);
      },
    );
  });
}

final class _TestCancellation implements ForumCancellation {
  bool _cancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  @override
  bool get isCancelled => _cancelled;

  void cancel() {
    _cancelled = true;
    for (final l in List<void Function()>.of(_listeners)) {
      l();
    }
  }

  @override
  void Function() addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return () {};
    }
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }
}
