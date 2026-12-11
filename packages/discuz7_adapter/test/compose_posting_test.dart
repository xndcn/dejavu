import 'dart:io';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:forum_core/forum_core.dart';
import 'package:html/parser.dart' as html_parser;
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

class _SimpleCancellation implements ForumCancellation {
  bool _cancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  @override
  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final l in List<void Function()>.from(_listeners)) {
      l();
    }
  }

  @override
  void Function() addListener(void Function() listener) {
    _listeners.add(listener);
    if (_cancelled) listener();
    return () => _listeners.remove(listener);
  }
}

void main() {
  group('GBK compatibility and BMP entity encoding', () {
    test('distinguishes BMP non-GBK symbols from astral 4-byte emoji', () {
      final report = inspectGbkCompatibility('正常中文 Hello ⬆️ ☀️ 😂 🚀 😂');
      expect(report.hasBmpNonGbk, isTrue);
      expect(report.bmpNonGbkChars, contains('\u2B06'));
      expect(report.hasAstralEmoji, isTrue);
      expect(report.astralChars, equals(<String>['😂', '🚀']));
      expect(report.astralCount, 2);

      expect(canEncodeRuneInGbk('中'.runes.first), isTrue);
      expect(canEncodeRuneInGbk(0x2B06), isFalse);
      expect(canEncodeRuneInGbk(0x1F602), isFalse);
    });

    test('stripAstralEmoji removes 4-byte emoji and orphan ZWJ', () {
      expect(stripAstralEmoji('太好笑了😂👍'), '太好笑了');
      expect(stripAstralEmoji('太好笑了😂', replacement: ':lol:'), '太好笑了:lol:');
      expect(stripAstralEmoji('顶部⬆️保留'), '顶部⬆️保留');
    });

    test(
      'encodeGbkFormComponentPreservingBmpEntities preserves BMP as &#num;',
      () {
        final encoded = encodeGbkFormComponentPreservingBmpEntities('中文 ⬆️');
        // '中文' in GBK is D6 D0 CE C4, space is '+', U+2B06 is &#11014; (%26%2311014%3B)
        expect(encoded, contains('%D6%D0%CE%C4'));
        expect(encoded, contains('%26%2311014%3B'));
        expect(encoded, isNot(contains('%3F')));
      },
    );

    test('encodeGbkFormBody supports preserveBmpEntities flag', () {
      final body = encodeGbkFormBody(const <String, String>{
        'message': '上箭头⬆️',
      }, preserveBmpEntities: true);
      expect(body, contains('message='));
      expect(body, contains('%26%2311014%3B'));
    });
  });

  group('MarkdownComposeCompiler (E1+ single-source dual output)', () {
    test('compiles full CommonMark + GFM to valid Content IR and BBCode', () {
      const md = '''
# 一级标题

## 二级标题

### 三级标题

普通段落包含 **粗体**、*斜体*、~~删除线~~、`inline_code` 与 [官网](https://example.com/a)。

> 引用一句话

```dart
void main() {
  print('hi');
}
```

- 无序项一
- 无序项二

1. 有序项一
2. 有序项二

---

| 型号 | 价格 |
| --- | --- |
| X1 | 4800 |

https://www.bilibili.com/video/BV1xx411c7mD

![外部图](https://img.example.com/pic.jpg)

![本地配图](attach:att-1)
''';

      const att1 = ComposeAttachment(
        localId: 'att-1',
        filePath: '/tmp/shot1.jpg',
        filename: 'shot1.jpg',
        sizeBytes: 204800,
        width: 1200,
        height: 800,
      );
      const att2 = ComposeAttachment(
        localId: 'att-2',
        filePath: '/tmp/shot2.jpg',
        filename: 'shot2.jpg',
        sizeBytes: 102400,
        width: 800,
        height: 600,
      );

      final preview = MarkdownComposeCompiler.compileToContent(
        md,
        attachments: const <ComposeAttachment>[att1, att2],
        threadId: '3479930',
      );
      expect(preview.content.validate(), isEmpty);
      expect(preview.referencedAttachmentIds, equals(<String>{'att-1'}));

      // Verify headings, quote, code, video embed, inline image, and tail image.
      final blocks = preview.content.blocks;
      expect(
        blocks.whereType<TextBlock>().where((b) => b.heading > 0).length,
        3,
      );
      expect(blocks.whereType<QuoteBlock>().length, 1);
      final code = blocks.whereType<CodeBlock>().single;
      expect(code.language, 'dart');
      expect(code.code, contains("print('hi')"));
      final embed = blocks.whereType<EmbedBlock>().single;
      expect(embed.platform, VideoPlatform.bilibili);
      expect(embed.mediaId, 'BV1xx411c7mD');

      // Inline external image + inline attach:att-1 + unreferenced tail att-2.
      final images = blocks.whereType<ImageBlock>().toList();
      expect(images.length, 3);
      expect(images[0].url, 'https://img.example.com/pic.jpg');
      expect(images[1].attachmentId, 'att-1');
      expect(images[2].attachmentId, 'att-2');

      // Compile same Markdown to Discuz! 7.2 BBCode.
      final compiled = MarkdownComposeCompiler.compileToBbcode(
        md,
        localIdToAid: const <String, String>{'att-1': '99001'},
      );
      expect(compiled.referencedAttachmentIds, equals(<String>{'att-1'}));
      expect(compiled.unresolvedAttachmentIds, isEmpty);
      expect(compiled.bbcode, contains('[size=5][b]一级标题[/b][/size]'));
      expect(compiled.bbcode, contains('[size=4][b]二级标题[/b][/size]'));
      expect(compiled.bbcode, contains('[size=3][b]三级标题[/b][/size]'));
      expect(compiled.bbcode, contains('[b]粗体[/b]'));
      expect(compiled.bbcode, contains('[i]斜体[/i]'));
      expect(compiled.bbcode, contains('[s]删除线[/s]'));
      // Inline code MUST remain verbatim backticks, no [font=monospace].
      expect(compiled.bbcode, contains('`inline_code`'));
      expect(compiled.bbcode, isNot(contains('[font=')));
      expect(compiled.bbcode, contains('[url=https://example.com/a]官网[/url]'));
      expect(compiled.bbcode, contains('[quote]引用一句话[/quote]'));
      expect(compiled.bbcode, contains('[code]\nvoid main()'));
      expect(compiled.bbcode, contains('[list]\n[*]无序项一'));
      expect(compiled.bbcode, contains('[list=1]\n[*]有序项一'));
      expect(compiled.bbcode, contains('[hr]'));
      expect(
        compiled.bbcode,
        contains('[table][tr][td][b]型号[/b][/td][td][b]价格[/b][/td][/tr]'),
      );
      expect(
        compiled.bbcode,
        contains('[img]https://img.example.com/pic.jpg[/img]'),
      );
      expect(compiled.bbcode, contains('[attachimg]99001[/attachimg]'));

      expect(
        MarkdownComposeCompiler.extractReferencedAttachmentIds(md),
        equals(<String>{'att-1'}),
      );
    });

    test(
      'injects reply ribbon or quote block in preview and preserves quote footer',
      () {
        const target = ComposeTarget(
          postId: '75008004',
          floor: 1,
          authorName: 'DTHY',
          authorId: '547409',
          timeText: '2026-12-8 22:02',
          excerpt: '看起来很好玩的样子',
        );

        final replyPreview = MarkdownComposeCompiler.compileToContent(
          '同意你的观点',
          target: target,
          mode: ReplyTargetMode.reply,
          threadId: '3479930',
        );
        expect(replyPreview.content.validate(), isEmpty);
        final firstReplyBlock = replyPreview.content.blocks.first as TextBlock;
        expect(firstReplyBlock.inlines.single, isA<PostRefInline>());
        final ref = firstReplyBlock.inlines.single as PostRefInline;
        expect(ref.postId, '75008004');
        expect(ref.label, '1#');
        expect(ref.authorName, 'DTHY');

        final quotePreview = MarkdownComposeCompiler.compileToContent(
          '确实好玩',
          target: target,
          mode: ReplyTargetMode.quote,
          threadId: '3479930',
        );
        expect(quotePreview.content.validate(), isEmpty);
        final firstQuoteBlock = quotePreview.content.blocks.first as QuoteBlock;
        expect(firstQuoteBlock.postId, '75008004');
        expect(firstQuoteBlock.authorName, 'DTHY');

        // Replacing quote excerpt preserves Discuz! back.gif footer verbatim.
        const serverTrim =
            '[quote]原长文段落一\n原长文段落二\n'
            '[size=2][color=#999999]DTHY 发表于 2026-12-8 22:02[/color] '
            '[url=https://www.4d4y.com/forum/redirect.php?goto=findpost&pid=75008004&ptid=3479930]'
            '[img]https://www.4d4y.com/forum/images/common/back.gif[/img][/url][/size][/quote]\n\n';
        final prefix = MarkdownComposeCompiler.buildNoticePrefix(
          mode: ReplyTargetMode.quote,
          serverNoticeTrimStr: serverTrim,
          target: target.copyWith(excerpt: '精简摘录'),
        );
        expect(prefix, contains('[quote]精简摘录\n[size=2][color=#999999]DTHY'));
        expect(prefix, contains('back.gif[/img][/url][/size][/quote]'));
        expect(prefix, isNot(contains('原长文段落一')));
      },
    );

    test('tracks unresolved attach:<localId> when aid map lacks entry', () {
      final compiled = MarkdownComposeCompiler.compileToBbcode(
        '见图 ![a](attach:missing-1)',
      );
      expect(compiled.referencedAttachmentIds, equals(<String>{'missing-1'}));
      expect(compiled.unresolvedAttachmentIds, equals(<String>{'missing-1'}));
      expect(compiled.bbcode, isNot(contains('attachimg')));
    });
  });

  group('DiscuzPostFormParser on 6 real scrubbed GBK fixtures', () {
    test('parses d-post-newthread-fid2.html (Discovery optional types)', () {
      final doc = html_parser.parse(_fixtureHtml('d-post-newthread-fid2.html'));
      final spec = DiscuzPostFormParser.parseForm(doc);
      expect(spec.formhash, '00000000');
      expect(spec.posttime, '1796779583');
      expect(spec.boardId, '2');
      expect(spec.minChars, 5);
      expect(spec.maxChars, 100000);
      expect(spec.typeRequired, isFalse);
      expect(spec.availableTypes.length, 15);
      expect(
        spec.availableTypes.first,
        const BoardThreadType(id: '9', name: '聚会'),
      );
      expect(spec.allowAttach, isTrue);
      expect(spec.canUploadImages, isTrue);
      expect(spec.uploadUid, '1');
      expect(spec.uploadHash, '00000000000000000000000000000000');
      expect(spec.maxAttachBytes, 8 * 1024 * 1024);
      expect(
        spec.allowedImageExtensions,
        equals(<String>['jpg', 'jpeg', 'gif', 'png', 'bmp']),
      );
      expect(spec.requiresVerification, isFalse);
      expect(spec.defaultWatchReplies, isTrue);
    });

    test('parses d-post-newthread-fid6.html (Buy & Sell required types)', () {
      final doc = html_parser.parse(_fixtureHtml('d-post-newthread-fid6.html'));
      final spec = DiscuzPostFormParser.parseForm(doc);
      expect(spec.boardId, '6');
      expect(spec.typeRequired, isTrue);
      expect(spec.availableTypes.length, 9);
      expect(
        spec.availableTypes.first,
        const BoardThreadType(id: '1', name: '手机'),
      );
      expect(spec.canUploadImages, isTrue);
    });

    test('parses d-post-reply-3479930.html (plain reply)', () {
      final doc = html_parser.parse(_fixtureHtml('d-post-reply-3479930.html'));
      final spec = DiscuzPostFormParser.parseForm(doc);
      expect(spec.boardId, '2');
      expect(spec.threadId, '3479930');
      expect(spec.noticeAuthor, isNull);
      expect(spec.noticeTrimStr, isNull);
      expect(spec.canUploadImages, isTrue);
    });

    test('parses d-post-reppost-3479930.html (reply to specific floor)', () {
      final doc = html_parser.parse(
        _fixtureHtml('d-post-reppost-3479930.html'),
      );
      final spec = DiscuzPostFormParser.parseForm(doc);
      expect(spec.noticeAuthor, 'r|547409|[i]DTHY[/i]');
      expect(spec.noticeTrimStr, contains('pid=75008004'));
      expect(spec.noticeAuthorMsg, '看起来很好玩的样子，也不贵。');
      expect(spec.prefilledMessage, contains('[b]回复'));
    });

    test('parses d-post-repquote-3479930.html (quote specific floor)', () {
      final doc = html_parser.parse(
        _fixtureHtml('d-post-repquote-3479930.html'),
      );
      final spec = DiscuzPostFormParser.parseForm(doc);
      expect(spec.noticeAuthor, 'q|547409|DTHY');
      expect(spec.noticeTrimStr, contains('[quote]看起来很好玩的样子'));
      expect(spec.noticeTrimStr, contains('back.gif'));
      expect(spec.noticeAuthorMsg, '看起来很好玩的样子，也不贵。');
    });

    test(
      'parses d-thread-3479930.html cleanly through DiscuzThreadPageParser',
      () {
        final doc = html_parser.parse(_fixtureHtml('d-thread-3479930.html'));
        final page = DiscuzThreadPageParser.parse(doc, threadId: '3479930');
        expect(page.posts, isNotEmpty);
        for (final post in page.posts) {
          expect(post.content.validate(), isEmpty);
        }
      },
    );

    test(
      'parses live-captured d-swfupload-image-ok.txt and d-thread-3479930-after-reply.html',
      () {
        final uploadRaw = _fixtureHtml('d-swfupload-image-ok.txt');
        final uploaded = DiscuzPostFormParser.parseUploadResponse(uploadRaw);
        expect(uploaded.aid, '6185227');
        expect(uploaded.isImage, isTrue);

        final doc = html_parser.parse(
          _fixtureHtml('d-thread-3479930-after-reply.html'),
        );
        final page = DiscuzThreadPageParser.parse(doc, threadId: '3479930');
        expect(page.posts, isNotEmpty);
        for (final post in page.posts) {
          expect(post.content.validate(), isEmpty);
        }
        final posted = page.posts.firstWhere((p) => p.id == '75011019');
        expect(posted.floor, 23);
        expect(posted.authorName, 'testuser');
        expect(posted.content.plainText(), contains('美丽小废物'));
        expect(posted.content.collectImages(), hasLength(1));
      },
    );

    test('parses swfupload responses (5-part, 4-part, bare aid, errors)', () {
      final r5 = DiscuzPostFormParser.parseUploadResponse(
        'DISCUZUPLOAD|1|0|123456|1',
      );
      expect(r5.aid, '123456');
      expect(r5.isImage, isTrue);

      final r4 = DiscuzPostFormParser.parseUploadResponse(
        'DISCUZUPLOAD|0|654321|1',
      );
      expect(r4.aid, '654321');

      final bare = DiscuzPostFormParser.parseUploadResponse('778899');
      expect(bare.aid, '778899');

      expect(
        () => DiscuzPostFormParser.parseUploadResponse('DISCUZUPLOAD|1|3|0|0'),
        throwsA(isA<ForbiddenException>()),
      );
      expect(
        () => DiscuzPostFormParser.parseUploadResponse(''),
        throwsA(isA<ParseException>()),
      );
    });
  });

  group('Discuz7Adapter WritableForumAdapter mock HTTP flows', () {
    Discuz7Adapter createAdapter(_StubHttpClientAdapter stub) {
      return Discuz7Adapter(
        cookieJar: CookieJar(),
        useIsolate: false,
        httpClientFactory: (jar, baseUri) {
          final dio = createDefaultDiscuzDio(jar, baseUri);
          dio.httpClientAdapter = stub;
          return dio;
        },
      );
    }

    test(
      'prepareNewThread + uploadImage + createThread (302 redirect)',
      () async {
        final stub = _StubHttpClientAdapter((options, bodyBytes) async {
          final uri = options.uri.toString();
          if (options.method == 'GET' && uri.contains('action=newthread')) {
            return ResponseBody.fromBytes(
              _fixtureBytes('d-post-newthread-fid6.html'),
              200,
              headers: <String, List<String>>{
                'content-type': <String>['text/html; charset=gbk'],
              },
            );
          }
          if (options.method == 'POST' && uri.contains('action=swfupload')) {
            return ResponseBody.fromBytes(
              gbkCodec.encode('DISCUZUPLOAD|1|0|88001|1'),
              200,
            );
          }
          if (options.method == 'POST' && uri.contains('topicsubmit=yes')) {
            return ResponseBody.fromBytes(
              const <int>[],
              302,
              headers: <String, List<String>>{
                'location': <String>['viewthread.php?tid=3490001&extra='],
              },
            );
          }
          return ResponseBody.fromString('unexpected: $uri', 404);
        });

        final adapter = createAdapter(stub);
        expect(adapter.capabilities, contains(ForumCapability.posting));

        final spec = await adapter.prepareNewThread('6');
        expect(spec.typeRequired, isTrue);

        final uploaded = await adapter.uploadImage(
          UploadImageRequest(
            filename: 'photo.jpg',
            bytes: const <int>[0xFF, 0xD8, 0xFF, 0xE0],
            uploadUid: spec.uploadUid!,
            uploadHash: spec.uploadHash!,
          ),
        );
        expect(uploaded.aid, '88001');

        // Missing required typeId should fail locally before POSTing.
        await expectLater(
          () => adapter.createThread(
            CreateThreadRequest(
              boardId: '6',
              title: '[出] ThinkPad X1',
              body: '成色不错',
              formSpec: spec,
            ),
          ),
          throwsA(isA<ForbiddenException>()),
        );

        final result = await adapter.createThread(
          CreateThreadRequest(
            boardId: '6',
            title: '[出] ThinkPad X1',
            body: '成色不错\n\n[attachimg]88001[/attachimg]',
            typeId: '3',
            formSpec: spec,
            attachmentDescriptions: const <String, String>{'88001': '正面图'},
            options: const ComposeOptions(
              useSignature: true,
              watchReplies: true,
            ),
          ),
        );
        expect(result.threadId, '3490001');
        expect(result.boardId, '6');

        final postBody = String.fromCharCodes(stub.requestBodies.last);
        expect(postBody, contains('wysiwyg=0'));
        expect(postBody, contains('typeid=3'));
        expect(postBody, contains('usesig=1'));
        expect(postBody, contains('attention_add=1'));
        expect(postBody, contains('attachnew%5B88001%5D%5Bdescription%5D='));
        await adapter.close();
      },
    );

    test(
      'prepareReply (quote) + createReply preserves trimmed quote + handles cooldown',
      () async {
        var submitCount = 0;
        final stub = _StubHttpClientAdapter((options, bodyBytes) async {
          final uri = options.uri.toString();
          if (options.method == 'GET' && uri.contains('repquote=75008004')) {
            return ResponseBody.fromBytes(
              _fixtureBytes('d-post-repquote-3479930.html'),
              200,
            );
          }
          if (options.method == 'POST' && uri.contains('replysubmit=yes')) {
            submitCount++;
            if (submitCount == 1) {
              const cooldownHtml =
                  '<html><body><div id="umenu"><a href="space.php?uid=1">testuser</a></div>'
                  '<div class="alert_error"><p>对不起，您两次发表间隔少于 15 秒，请不要灌水！</p></div>'
                  '</body></html>';
              return ResponseBody.fromBytes(gbkCodec.encode(cooldownHtml), 200);
            }
            const okHtml =
                '<html><head>'
                '<meta http-equiv="refresh" content="3;url=viewthread.php?tid=3479930&page=2#pid75009999" />'
                '</head><body><div id="umenu"><a href="space.php?uid=1">testuser</a></div>'
                '<div class="alert_right"><p>非常感谢，您的回复已经发布，现在将转入主题页。</p></div>'
                '</body></html>';
            return ResponseBody.fromBytes(gbkCodec.encode(okHtml), 200);
          }
          return ResponseBody.fromString('not found', 404);
        });

        final adapter = createAdapter(stub);
        final spec = await adapter.prepareReply(
          '3479930',
          boardId: '2',
          targetPostId: '75008004',
          mode: ReplyTargetMode.quote,
        );
        expect(spec.noticeAuthor, 'q|547409|DTHY');

        const target = ComposeTarget(
          postId: '75008004',
          floor: 1,
          authorName: 'DTHY',
          excerpt: '很好玩',
        );

        // 1st attempt hits cooldown -> RateLimitedException(15s)
        await expectLater(
          () => adapter.createReply(
            ReplyRequest(
              threadId: '3479930',
              boardId: '2',
              body: '顶一下⬆️',
              target: target,
              targetMode: ReplyTargetMode.quote,
              formSpec: spec,
            ),
          ),
          throwsA(
            isA<RateLimitedException>().having(
              (e) => e.retryAfter,
              'retryAfter',
              const Duration(seconds: 15),
            ),
          ),
        );

        // 2nd attempt succeeds via meta-refresh page
        final res = await adapter.createReply(
          ReplyRequest(
            threadId: '3479930',
            boardId: '2',
            body: '顶一下⬆️',
            target: target,
            targetMode: ReplyTargetMode.quote,
            formSpec: spec,
          ),
        );
        expect(res.threadId, '3479930');
        expect(res.postId, '75009999');
        expect(res.page, 2);

        // Verify submitted body used BMP entity encoding for ⬆️ and preserved quote footer.
        final postBody = String.fromCharCodes(stub.requestBodies.last);
        expect(postBody, contains('%26%2311014%3B'));
        expect(postBody, contains('back.gif'));
        await adapter.close();
      },
    );

    test('blocks when seccodecheck or secqaacheck is enabled', () async {
      final guardedHtml = _fixtureHtml('d-post-newthread-fid2.html')
          .replaceFirst(
            "seccodecheck = parseInt('')",
            "seccodecheck = parseInt('1')",
          );
      final stub = _StubHttpClientAdapter((options, bodyBytes) async {
        return ResponseBody.fromBytes(gbkCodec.encode(guardedHtml), 200);
      });
      final adapter = createAdapter(stub);
      await expectLater(
        () => adapter.prepareNewThread('2'),
        throwsA(isA<ChallengeRequiredException>()),
      );
      await adapter.close();
    });

    test('propagates ForumCancellation cleanly', () async {
      final stub = _StubHttpClientAdapter((options, bodyBytes) async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        return ResponseBody.fromBytes(
          _fixtureBytes('d-post-reply-3479930.html'),
          200,
        );
      });
      final adapter = createAdapter(stub);
      final cancel = _SimpleCancellation()..cancel();
      await expectLater(
        () => adapter.prepareReply('3479930', cancellation: cancel),
        throwsA(isA<NetworkException>()),
      );
      await adapter.close();
    });
  });

  group('My Activity (my.php?item=threads/posts) & Edit Post Fixtures', () {
    test('parses real scrubbed d-my-threads.html fixture', () {
      final doc = html_parser.parse(_fixtureHtml('d-my-threads.html'));
      final page = DiscuzMyActivityParser.parseThreads(doc);
      expect(page.page, 1);
      expect(page.totalPages, 1);
      expect(page.items.length, 2);
      expect(page.items.first.threadId, '1743897');
      expect(page.items.first.title, contains('众筹'));
      expect(page.items.first.boardId, '67');
      expect(page.items.first.boardName, '历史遗迹');
      expect(page.items.first.status, MyActivityStatus.common);
      expect(page.items.first.lastPosterName, 'gree黑豆');
      expect(page.items.first.lastPostAt, isNotNull);
      expect(page.items.last.threadId, '1283395');
    });

    test(
      'parses real scrubbed d-my-posts.html fixture (58 dual-row posts)',
      () {
        final doc = html_parser.parse(_fixtureHtml('d-my-posts.html'));
        final page = DiscuzMyActivityParser.parsePosts(doc);
        expect(page.page, 1);
        expect(page.items.length, 58);
        final first = page.items.first;
        expect(first.postId, '75011019');
        expect(first.threadId, '3479930');
        expect(first.threadTitle, contains('AI PASSPORT'));
        expect(first.boardId, '2');
        expect(first.boardName, 'Discovery');
        expect(first.excerpt, '美丽小废物');
        expect(first.status, MyActivityStatus.common);
        expect(first.postedAt, isNotNull);
      },
    );

    test(
      'parses real scrubbed d-post-edit-reply-3479930.html edit form & existing image',
      () {
        final doc = html_parser.parse(
          _fixtureHtml('d-post-edit-reply-3479930.html'),
        );
        final spec = DiscuzPostFormParser.parseForm(doc);
        expect(spec.formhash, '00000000');
        expect(spec.boardId, '2');
        expect(spec.threadId, '3479930');
        expect(spec.postId, '75011019');
        expect(spec.page, 1);
        expect(spec.isFirstPost, isFalse);
        expect(spec.canDelete, isTrue);
        expect(spec.prefilledMessage, contains('美丽小废物'));
        expect(
          spec.prefilledMessage,
          contains('[attachimg]6185227[/attachimg]'),
        );
        expect(spec.existingAttachments.length, 1);
        final att = spec.existingAttachments.single;
        expect(att.aid, '6185227');
        expect(att.filename, 'Smug_AI_Passport_Sticker.jpg');
        expect(att.isImage, isTrue);
        expect(att.thumbnailUrl, contains('attachments/'));
      },
    );

    test(
      'thread_page_parser sets Post.canEdit from a.editpost in real fixture',
      () {
        final doc = html_parser.parse(
          _fixtureHtml('d-thread-3479930-after-reply.html'),
        );
        final page = DiscuzThreadPageParser.parse(doc, threadId: '3479930');
        final ownPost = page.posts.firstWhere((p) => p.id == '75011019');
        final otherPost = page.posts.firstWhere((p) => p.id != '75011019');
        expect(ownPost.canEdit, isTrue);
        expect(otherPost.canEdit, isFalse);
      },
    );

    test(
      'Discuz7Adapter prepareEditPost, editPost (attachdel[] + attachnew), deletePost, and fetchMyThreads/Posts',
      () async {
        final stub = _StubHttpClientAdapter((options, bodyBytes) async {
          final path = options.uri.toString();
          if (path.contains('my.php?item=threads')) {
            return ResponseBody.fromBytes(
              _fixtureBytes('d-my-threads.html'),
              200,
            );
          }
          if (path.contains('my.php?item=posts')) {
            return ResponseBody.fromBytes(
              _fixtureBytes('d-my-posts.html'),
              200,
            );
          }
          if (options.method == 'GET' && path.contains('action=edit')) {
            return ResponseBody.fromBytes(
              _fixtureBytes('d-post-edit-reply-3479930.html'),
              200,
            );
          }
          if (options.method == 'POST' && path.contains('editsubmit=yes')) {
            final body = String.fromCharCodes(bodyBytes ?? Uint8List(0));
            if (body.contains('delete=1')) {
              return ResponseBody.fromString(
                '',
                302,
                headers: <String, List<String>>{
                  'location': <String>['forumdisplay.php?fid=2'],
                },
              );
            }
            return ResponseBody.fromString(
              '',
              302,
              headers: <String, List<String>>{
                'location': <String>[
                  'viewthread.php?tid=3479930&page=1&extra=#pid75011019',
                ],
              },
            );
          }
          return ResponseBody.fromString('not found', 404);
        });

        final adapter = Discuz7Adapter(
          useIsolate: false,
          cookieJar: CookieJar(),
          httpClientFactory: (jar, base) =>
              Dio(BaseOptions(baseUrl: base.toString()))
                ..httpClientAdapter = stub,
        );
        expect(adapter.capabilities, contains(ForumCapability.editing));
        expect(adapter.capabilities, contains(ForumCapability.myActivity));

        final myThreads = await adapter.fetchMyThreads();
        expect(myThreads.items.length, 2);
        final myPosts = await adapter.fetchMyPosts();
        expect(myPosts.items.length, 58);

        final spec = await adapter.prepareEditPost(
          threadId: '3479930',
          postId: '75011019',
          boardId: '2',
        );
        expect(spec.existingAttachments.single.aid, '6185227');

        final edited = await adapter.editPost(
          EditPostRequest(
            boardId: '2',
            threadId: '3479930',
            postId: '75011019',
            body: '修改后的正文内容',
            formSpec: spec,
            deleteAttachmentIds: const <String>['6185227', '6185228'],
            attachmentDescriptions: const <String, String>{'6190001': '新配图'},
          ),
        );
        expect(edited.threadId, '3479930');
        expect(edited.postId, '75011019');
        expect(edited.deleted, isFalse);
        final editBody = String.fromCharCodes(stub.requestBodies.last);
        expect(editBody, contains('attachdel%5B%5D=6185227'));
        expect(editBody, contains('attachdel%5B%5D=6185228'));
        expect(editBody, contains('attachnew%5B6190001%5D%5Bdescription%5D='));

        final deleted = await adapter.editPost(
          EditPostRequest(
            boardId: '2',
            threadId: '3479930',
            postId: '75011019',
            body: '修改后的正文内容',
            formSpec: spec,
            deletePost: true,
          ),
        );
        expect(deleted.deleted, isTrue);
        await adapter.close();
      },
    );

    test(
      'authoritative JS var isfirstpost=0 overrides non-empty reply subject',
      () {
        const html = '''
<html><body>
<form id="postform" method="post" action="post.php?action=edit&amp;extra=&amp;editsubmit=yes&amp;mod=">
<input type="hidden" name="formhash" value="abcd1234" />
<input type="hidden" name="posttime" value="1765400000" />
<input type="hidden" name="fid" value="2" />
<input type="hidden" name="tid" value="3479930" />
<input type="hidden" name="pid" value="75011019" />
<input name="subject" id="subject" value="Re: 某个回帖小标题" />
<textarea name="message" id="e_textarea">回复内容测试</textarea>
</form>
<script type="text/javascript">var isfirstpost = 0;</script>
</body></html>''';
        final spec = DiscuzPostFormParser.parseForm(html_parser.parse(html));
        expect(spec.isFirstPost, isFalse);
        expect(spec.initialSubject, 'Re: 某个回帖小标题');

        final opHtml = html.replaceFirst(
          'var isfirstpost = 0;',
          "var isfirstpost = parseInt('1');",
        );
        final opSpec = DiscuzPostFormParser.parseForm(
          html_parser.parse(opHtml),
        );
        expect(opSpec.isFirstPost, isTrue);
      },
    );
  });
}
