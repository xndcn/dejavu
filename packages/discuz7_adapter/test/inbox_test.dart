import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:forum_core/forum_core.dart';

import 'package:test/test.dart';

Uint8List _fixtureBytes(String name) =>
    File('test/fixtures/$name').readAsBytesSync();

String _fixtureHtml(String name) => decodeGbkResponse(_fixtureBytes(name));

class _StubHttpClientAdapter implements HttpClientAdapter {
  _StubHttpClientAdapter(this.handler);

  final Future<ResponseBody> Function(
    RequestOptions options,
    Uint8List? bodyBytes,
  )
  handler;

  final List<RequestOptions> requests = <RequestOptions>[];
  final List<Uint8List> requestBodies = <Uint8List>[];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final chunks = <int>[];
    if (requestStream != null) {
      await for (final chunk in requestStream) {
        chunks.addAll(chunk);
      }
    }
    final bytes = Uint8List.fromList(chunks);
    requestBodies.add(bytes);
    return handler(options, bytes);
  }
}

class _Observer implements DiscuzNetworkObserver {
  final traces = <DiscuzHttpTrace>[];
  @override
  void onTrace(DiscuzHttpTrace trace) => traces.add(trace);
}

void main() {
  late Discuz7Adapter forum;
  late _StubHttpClientAdapter http;
  late _Observer observer;
  final replies = <List<int>>[];
  void reply(String file) => replies.add(_fixtureBytes('d-$file.html'));
  setUp(() {
    replies.clear();
    observer = _Observer();
    http = _StubHttpClientAdapter(
      (_, _) async => ResponseBody.fromBytes(replies.removeAt(0), 200),
    );
    forum = Discuz7Adapter(
      networkObserver: observer,
      httpClientFactory: (jar, base) =>
          createDefaultDiscuzDio(jar, base)..httpClientAdapter = http,
    );
  });
  tearDown(() async => forum.close());

  test(
    'opening thread notices consumes NEW but keeps the same target',
    () async {
      reply('prompt-home-reply');
      await forum.restoreSession();
      expect(forum.latestInboxHint, (
        owner: '1',
        messages: 0,
        replies: 1,
        systems: 0,
      ));
      reply('notice-threads-new');
      final first = (await forum.fetchThreadNotices('1')).items.single;
      expect(first.author, 'river');
      expect(first.title, '周末带一台小相机去散步');
      expect(first.time, '2026-12-16 09:42');
      expect(
        first.postedAtMs,
        DateTime.utc(2026, 12, 16, 1, 42).millisecondsSinceEpoch,
      );
      expect(first.isNew, isTrue);
      expect(first.threadId, '42');
      expect(first.postId, '501');
      expect(forum.latestInboxHint?.replies, 0);
      reply('prompt-home-cleared');
      await forum.restoreSession();
      expect(forum.latestInboxHint?.replies, 0);
      reply('notice-threads-read');
      final second = (await forum.fetchThreadNotices('1')).items.single;
      expect(second.isNew, isFalse);
      expect(second.noticeKey, first.noticeKey);
      expect(http.requests, hasLength(4));
      expect(observer.traces, hasLength(2));
    },
  );

  test('system notice count is passive until the list is opened', () async {
    reply('prompt-fid2-system');
    await forum.restoreSession();
    expect(forum.latestInboxHint, (
      owner: '1',
      messages: 0,
      replies: 0,
      systems: 1,
    ));
    expect(http.requests, hasLength(1));
    reply('notice-system-new');
    final page = await forum.fetchSystemNotices('1');
    expect(page.unread, 1);
    final notice = page.items.single;
    expect(http.requests.last.uri.queryParameters['filter'], 'systempm');
    expect(notice.message, '您的主题 周末带一台小相机去散步 被 harbor 设置高亮');
    expect(notice.title, '周末带一台小相机去散步');
    expect(notice.threadId, '42');
    expect(notice.actor, 'harbor');
    expect(notice.action, '设置高亮');
    expect(notice.reason, isEmpty);
    expect(
      notice.postedAtMs,
      DateTime.utc(2026, 12, 23, 11, 8).millisecondsSinceEpoch,
    );
    // The page still renders the count from before this GET.
    expect(forum.latestInboxHint?.systems, 0);
    expect(observer.traces, hasLength(1));
  });

  test('system notices keep reasons and rows without a thread link', () async {
    replies.add(
      gbkCodec.encode(
        _fixtureHtml('d-notice-system-new.html')
            .replaceFirst('<ins></ins>', '<ins>内容不错</ins>')
            .replaceFirst(
              '<ul class="feed">',
              '<ul class="feed"><li class="s_clear"><div class="f_other">'
                  '您的积分已调整 <em>2026-12-24 08:00</em></div></li>',
            ),
      ),
    );
    final items = (await forum.fetchSystemNotices('1')).items;
    expect(items, hasLength(2));
    expect(items.first.message, '您的积分已调整');
    expect(items.first.threadId, isNull);
    expect(items.last.reason, '内容不错');
    reply('notice-threads-empty');
    expect((await forum.fetchSystemNotices('1')).items, isEmpty);
    reply('prompt-home-new');
    await expectLater(
      forum.fetchSystemNotices('1'),
      throwsA(isA<ParseException>()),
    );
    reply('notice-system-new');
    await expectLater(
      forum.fetchSystemNotices('7'),
      throwsA(isA<AuthRequiredException>()),
    );
  });

  test('a reply or quote of my post is one notice with its own pid', () async {
    reply('notice-all');
    final items = (await forum.fetchThreadNotices('1')).items;
    expect(items.map((n) => (n.author, n.postId, n.title, n.time)), [
      ('river', '501', '周末带一台小相机去散步', '2026-12-25 11:49'),
      ('lake', '502', '周末带一台小相机去散步', '2026-12-23 19:14'),
    ]);

    // A followed-topic row on the same page must not hide those two.
    final followed = RegExp(
      r'<li class="s_clear"><div class="f_thread">.*?</li>',
      dotAll: true,
    ).firstMatch(_fixtureHtml('d-notice-threads-new.html'))![0]!;
    replies.add(
      gbkCodec.encode(
        _fixtureHtml('d-notice-all.html').replaceFirst(
          '<ul class="feed">',
          '<ul class="feed">${followed.replaceAll('pid=501', 'pid=503')}',
        ),
      ),
    );
    final mixed = (await forum.fetchThreadNotices('1')).items;
    expect(mixed.map((n) => n.postId), ['503', '501', '502']);
    expect(mixed.map((n) => n.isNew), [true, false, false]);
  });

  test(
    'ordinary HTML provides passive hints, opening list does not open chats',
    () async {
      reply('prompt-home-new');
      final hint = forum.inboxHints.first;
      await forum.restoreSession();
      expect(await hint, (owner: '1', messages: 2, replies: 0, systems: 0));
      expect(http.requests, hasLength(1));
      reply('pm-private');
      final rows = await forum.fetchConversations('1');
      expect(rows.items.where((item) => item.unread).map((item) => item.uid), [
        '2',
        '3',
      ]);
      expect(rows.items.first.preview, '收到，周六见。');
      expect(forum.latestInboxHint?.messages, 0);
      reply('pm-view-unread');
      final chat = await forum.fetchConversation('1', '2');
      expect(chat.messages.single.unread, isTrue);
      expect(chat.messages.single.id, '301');
      expect(chat.messages.single.time, '2026-12-16 10:10');
      reply('pm-private-after');
      final after = await forum.fetchConversations('1');
      expect(after.items.where((item) => item.unread).map((item) => item.uid), [
        '3',
      ]);
      expect(http.requests, hasLength(4));
      expect(observer.traces, hasLength(1));
      await expectLater(forum.debugProbe('pm.php?uid=3'), throwsArgumentError);
      await forum.logout();
      expect(forum.latestInboxHint, isNull);
    },
  );

  test(
    'same recipient, GBK Markdown, AJAX receipt and history use the same ID',
    () async {
      reply('pm-view-unread');
      final chat = await forum.fetchConversation('1', '2');
      replies.add(_fixtureBytes('d-pm-send.xml'));
      const md = '**粗体** ![图片](https://example.invalid/mock.gif)';
      final result = await forum.sendPrivateMessage(chat.target, md);
      expect(result.id, '302');
      expect(result.mine, isTrue);
      expect(result.unread, isFalse);
      expect(http.requests.last.method, 'POST');
      expect(http.requests.last.uri.queryParameters['uid'], '2');
      expect(http.requests.last.uri.queryParameters['inajax'], '1');
      expect(
        String.fromCharCodes(http.requestBodies.last),
        encodeGbkFormBody({
          'formhash': '00000000',
          'handlekey': 'pmreply',
          'lastdaterange': '2026-12-16',
          'message': '[b]粗体[/b] [img]https://example.invalid/mock.gif[/img]',
        }, preserveBmpEntities: true),
      );
      reply('pm-view-sent');
      expect(
        (await forum.fetchConversation('1', '2')).messages.last.id,
        result.id,
      );
      reply('pm-rich');
      final rich = (await forum.fetchConversation('1', '2')).messages.last;
      expect(rich.content.plainText(), contains('粗体'));
      expect(
        rich.content.blocks.whereType<ImageBlock>().single.url,
        'https://example.invalid/mock.gif',
      );
      expect(observer.traces, isEmpty);
      await expectLater(
        forum.sendPrivateMessage(chat.target, '![图](attach:id)'),
        throwsFormatException,
      );
      reply('pm-view-sent');
      await expectLater(
        forum.sendPrivateMessage(chat.target, 'hello'),
        throwsA(isA<ParseException>()),
      );
      expect(http.requests.where((r) => r.method == 'POST'), hasLength(2));
    },
  );

  test(
    'reject wrong owner, mismatched target, malformed notices and self',
    () async {
      reply('pm-view-unread');
      await expectLater(
        forum.fetchConversation('1', '3'),
        throwsA(isA<ParseException>()),
      );
      await expectLater(forum.fetchConversation('1', '1'), throwsArgumentError);
      reply('pm-private');
      await expectLater(
        forum.fetchConversations('7'),
        throwsA(isA<AuthRequiredException>()),
      );
      reply('notice-threads-empty');
      expect((await forum.fetchThreadNotices('1')).items, isEmpty);
      reply('prompt-home-new');
      await expectLater(
        forum.fetchThreadNotices('1'),
        throwsA(isA<ParseException>()),
      );
      final synthetic = _fixtureHtml('d-notice-threads-empty.html').replaceFirst(
        '<p class="nodata">暂无数据</p>',
        '<p><a href="redirect.php?goto=findpost&amp;ptid=42&amp;pid=21">新回复</a></p>',
      );
      replies.add(gbkCodec.encode(synthetic));
      final notice = (await forum.fetchThreadNotices('1')).items.single;
      expect(notice.threadId, '42');
      expect(notice.postId, '21');
    },
  );
}
