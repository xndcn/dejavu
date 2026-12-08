import 'dart:io';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:enough_convert/enough_convert.dart';
import 'package:forum_core/forum_core.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:test/test.dart';

Uint8List _loadFixture(String name) =>
    File('test/fixtures/$name').readAsBytesSync();

List<int> _gbk(String s) => const GbkCodec(allowInvalid: false).encode(s);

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

final class _ManualCancellation implements ForumCancellation {
  bool _cancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  @override
  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final fn in List<void Function()>.of(_listeners)) {
      fn();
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

void main() {
  group('DiscuzFavoritesParser on real scrubbed GBK fixture', () {
    test(
      'parses d-favorites-thread.html items, pagination, and nullable fields',
      () {
        final bytes = _loadFixture('d-favorites-thread.html');
        final html = const GbkCodec(allowInvalid: false).decode(bytes);
        final doc = html_parser.parse(html);

        final page = DiscuzFavoritesParser.parseList(doc, requestedPage: 1);
        expect(page.page, 1);
        expect(page.totalPages, 5);
        expect(page.nextPagePath, 'my.php?item=favorites&type=thread&page=2');
        expect(page.items, hasLength(75));

        final first = page.items.first;
        expect(first.threadId, '1879739');
        expect(first.favId, '1879739');
        expect(first.title, contains('知识需要管理'));
        expect(first.boardId, '2');
        expect(first.boardName, 'Discovery');
        expect(first.replyCount, 525);
        expect(first.lastPoster, '洋叶子');
        expect(first.lastPostAt, isNotNull);
        expect(first.favoritedAt, isNull);
      },
    );

    test('missing timestamps stay null and never fabricate 00:00', () {
      const html = '''
        <html><body>
        <div id="umenu"><a href="space.php?uid=1">testuser</a></div>
        <form action="my.php?item=favorites&type=thread" method="post">
          <input type="hidden" name="formhash" value="00000000" />
          <table class="datatable">
            <tr>
              <td><input type="checkbox" name="delete[]" value="999" /></td>
              <th><a href="viewthread.php?tid=999">无末回时间帖</a></th>
              <td class="forum"><a href="forumdisplay.php?fid=2">Discovery</a></td>
              <td class="nums">0</td>
              <td class="lastpost"><cite></cite><em></em></td>
            </tr>
          </table>
        </form>
        </body></html>
      ''';
      final page = DiscuzFavoritesParser.parseList(html_parser.parse(html));
      expect(page.items, hasLength(1));
      expect(page.items.single.threadId, '999');
      expect(page.items.single.lastPostAt, isNull);
      expect(page.items.single.lastPoster, isNull);
      expect(page.items.single.favoritedAt, isNull);
    });

    test('returns empty page when table.datatable is absent', () {
      const html =
          '<html><body><div class="alert_info">暂无收藏</div></body></html>';
      final page = DiscuzFavoritesParser.parseList(html_parser.parse(html));
      expect(page.items, isEmpty);
      expect(page.totalPages, 1);
      expect(page.nextPagePath, isNull);
    });
  });

  group('Discuz7Adapter FavoriteForumAdapter HTTP flows', () {
    Discuz7Adapter makeAdapter(
      Future<ResponseBody> Function(RequestOptions options) handler,
    ) {
      return Discuz7Adapter(
        baseUri: Uri.parse('https://www.4d4y.com/forum/'),
        cookieJar: CookieJar(),
        useIsolate: false,
        httpClientFactory: (jar, uri) {
          final dio = createDefaultDiscuzDio(jar, uri);
          dio.httpClientAdapter = _FakeHttpAdapter(handler);
          return dio;
        },
      );
    }

    test(
      'fetchFavoriteThreads parses gzipped GBK fixture and supports pagePath',
      () async {
        final seenUris = <Uri>[];
        final adapter = makeAdapter((req) async {
          seenUris.add(req.uri);
          expect(req.headers['user-agent'], kDiscuzDesktopUserAgent);
          return ResponseBody.fromBytes(
            gzip.encode(_loadFixture('d-favorites-thread.html')),
            200,
            headers: const {
              'content-encoding': ['gzip'],
            },
          );
        });
        addTearDown(adapter.close);

        expect(adapter.capabilities, contains(ForumCapability.favorites));
        final page1 = await adapter.fetchFavoriteThreads(page: 1);
        expect(page1.items, hasLength(75));
        expect(seenUris.last.queryParameters['item'], 'favorites');
        expect(seenUris.last.queryParameters['type'], 'thread');

        await adapter.fetchFavoriteThreads(
          page: 2,
          pagePath: 'my.php?item=favorites&type=thread&page=2',
        );
        expect(seenUris.last.queryParameters['page'], '2');

        await expectLater(
          adapter.fetchFavoriteThreads(page: 0),
          throwsArgumentError,
        );
      },
    );

    test(
      'fetchFavoriteThreads triggers AuthRequiredException on guest page',
      () async {
        final adapter = makeAdapter((req) async {
          return ResponseBody.fromBytes(_loadFixture('d-fid2-guest.html'), 200);
        });
        addTearDown(adapter.close);

        await expectLater(
          adapter.fetchFavoriteThreads(),
          throwsA(isA<AuthRequiredException>()),
        );
      },
    );

    test(
      'addThreadFavorite handles success, already-favorited, forbidden, auth expiry, and invalid tid',
      () async {
        var mode = 'ok';
        final adapter = makeAdapter((req) async {
          expect(req.uri.queryParameters['item'], 'favorites');
          expect(req.uri.queryParameters['inajax'], '1');
          return switch (mode) {
            'ok' => ResponseBody.fromBytes(
              _gbk(
                '<?xml version="1.0" encoding="gbk"?><root><![CDATA[此主题已成功添加到收藏夹]]></root>',
              ),
              200,
            ),
            'dup' => ResponseBody.fromBytes(
              _gbk(
                '<?xml version="1.0" encoding="gbk"?><root><![CDATA[您曾经收藏过这个主题<br /><a href="my.php?item=favorites&action=remove&tid=1879739">[不再收藏此主题]</a>]]></root>',
              ),
              200,
            ),
            'missing' => ResponseBody.fromBytes(
              _gbk(
                '<?xml version="1.0" encoding="gbk"?><root><![CDATA[指定的主题不存在或已被删除]]></root>',
              ),
              200,
            ),
            'auth' => ResponseBody.fromBytes(
              _gbk(
                '<?xml version="1.0" encoding="gbk"?><root><![CDATA[您无权进行当前操作，请先登录]]></root>',
              ),
              200,
            ),
            _ => ResponseBody.fromBytes(
              _gbk(
                '<?xml version="1.0" encoding="gbk"?><root><![CDATA[未知错误]]></root>',
              ),
              200,
            ),
          };
        });
        addTearDown(adapter.close);

        await adapter.addThreadFavorite('1879739');

        mode = 'dup';
        await adapter.addThreadFavorite('1879739');

        mode = 'missing';
        await expectLater(
          adapter.addThreadFavorite('1879739'),
          throwsA(isA<ForbiddenException>()),
        );

        mode = 'auth';
        await expectLater(
          adapter.addThreadFavorite('1879739'),
          throwsA(isA<AuthRequiredException>()),
        );

        mode = 'unknown';
        await expectLater(
          adapter.addThreadFavorite('1879739'),
          throwsA(isA<ParseException>()),
        );

        await expectLater(
          adapter.addThreadFavorite('abc'),
          throwsArgumentError,
        );
      },
    );

    test(
      'removeThreadFavorite supports AJAX remove, POST formhash fallback, retry on invalid formhash, and cancellation',
      () async {
        var ajaxOk = true;
        var firstPostFormhashExpired = false;
        var postCount = 0;

        final adapter = makeAdapter((req) async {
          if (req.method == 'GET' &&
              req.uri.queryParameters['action'] == 'remove') {
            if (ajaxOk) {
              return ResponseBody.fromBytes(
                _gbk(
                  '<?xml version="1.0" encoding="gbk"?><root><![CDATA[已取消收藏此主题]]></root>',
                ),
                200,
              );
            }
            return ResponseBody.fromBytes(
              _gbk(
                '<?xml version="1.0" encoding="gbk"?><root><![CDATA[未定义的行动]]></root>',
              ),
              200,
            );
          }
          if (req.method == 'GET' &&
              req.uri.queryParameters['type'] == 'thread') {
            return ResponseBody.fromBytes(
              _loadFixture('d-favorites-thread.html'),
              200,
            );
          }
          if (req.method == 'POST') {
            postCount++;
            final body = req.data is String ? req.data as String : '';
            expect(body, contains('formhash=00000000'));
            expect(body, contains('favsubmit=true'));
            if (firstPostFormhashExpired && postCount == 1) {
              return ResponseBody.fromBytes(
                _gbk('<div>您的请求来路不正确或表单验证串不符，无法提交</div>'),
                200,
              );
            }
            return ResponseBody.fromBytes(
              _gbk('<div class="alert_right">收藏夹已成功更新</div>'),
              200,
            );
          }
          return ResponseBody.fromBytes(_gbk('unexpected'), 500);
        });
        addTearDown(adapter.close);

        // 1. Direct AJAX removal
        await adapter.removeThreadFavorite('1879739');
        expect(postCount, 0);

        // 2. Fallback to form POST with formhash retry
        ajaxOk = false;
        firstPostFormhashExpired = true;
        await adapter.removeThreadFavorite('1879739', favId: '1879739');
        expect(postCount, 2);

        // 3. Cancellation check
        final token = _ManualCancellation()..cancel();
        await expectLater(
          adapter.removeThreadFavorite('1879739', cancellation: token),
          throwsA(isA<NetworkException>()),
        );
      },
    );
  });
}
