import 'dart:io';

import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

void main() {
  test('YouTube accepts video destinations only and canonicalizes offsets', () {
    const id = 'abc01234_-X';
    for (final url in [
      'https://www.youtube.com/watch?v=$id&t=62s&si=drop',
      'http://youtu.be/$id#t=1m2s',
      'https://m.youtube.com/shorts/$id?t=62',
      'https://www.youtube-nocookie.com/embed/$id?start=62',
      'https://youtube.com/live/$id?t=1m2s',
    ]) {
      final share = VideoShareRecognizer.recognize(url)!;
      expect(share.kind, VideoShareKind.youtubeVideo);
      expect(share.uri.toString(), 'https://www.youtube.com/watch?v=$id&t=62');
    }
    for (final url in [
      'https://youtube.com.example.org/watch?v=$id',
      'https://unrelated.youtube.com/watch?v=$id',
      'https://evil.example@youtube.com/watch?v=$id',
      'https://youtube.com:8443/watch?v=$id',
      'https://youtube.com/playlist?list=$id',
      'https://youtube.com/watch?v=short',
      'https://youtu.be/abc01234_%22X',
      'https://youtu.be/$id/extra',
      'https://youtube.com/embed/$id/extra',
      'https://youtu.be/%FF',
      'https://youtube.com/watch?v=%FF',
      'https://youtu.be/$id?t=%FF',
    ]) {
      expect(VideoShareRecognizer.recognize(url), isNull, reason: url);
    }
    for (final bad in [
      'https://youtu.be/%FF',
      'https://youtube.com/watch?v=%FF',
    ]) {
      expect(VideoLinkRecognizer.recognize(bad), isNull);
      final post = DiscuzContentParser.parseRawHtml(
        '<a href="$bad">保留原文</a>',
      ).content;
      expect(post.plainText(), contains('保留原文'));
      expect(VideoShareRecognizer.scan(post), isEmpty);
    }
    const url = 'https://youtu.be/$id';
    final block = TextBlock(const [TextRun('一起看 $url，值得回看。')]);
    final projection = VideoShareRecognizer.projectTextBlock(
      block,
      blockIndex: 1,
    )!;
    expect(projection.remainingLines, ['一起看 $url，值得回看。']);
    expect(projection.shares.single.share.videoId, id);
    expect(
      VideoShareRecognizer.projectTextBlock(
        TextBlock(const [TextRun(url, href: 'https://example.org/')]),
        blockIndex: 2,
      ),
      isNull,
    );
    expect(
      VideoShareRecognizer.projectTextBlock(
        TextBlock(const [TextRun(url)]),
        blockIndex: 3,
      )!.strippedAll,
      isTrue,
    );
  });

  test('replay GBK shares without changing the stored content', () {
    final html = gbkCodec.decode(
      File('test/fixtures/d-video-shares.html').readAsBytesSync(),
    );
    final posts = DiscuzThreadPageParser.parse(
      PageGuard.inspect(html).document,
      threadId: '1',
    ).posts;
    expect(posts, hasLength(20));
    final results = <List<String>>[];
    for (final post in posts) {
      final content = post.content;
      final encoded = ContentCodec.encode(content);
      expect(content.validate(), isEmpty);
      final matches = VideoShareRecognizer.scan(content).toList();
      results.add([for (final m in matches) m.kind.name]);
      expect(ContentCodec.encode(content), encoded);
      expect(ContentCodec.decode(encoded), content);
      expect(
        VideoShareRecognizer.scan(
          DiscuzContentParser.parseRawHtml(post.rawHtml).content,
        ),
        matches,
      );
    }
    expect(results, [
      ['bilibiliVideo'], // 1
      ['bilibiliVideo'], // 2
      ['bilibiliShort'], // 3
      ['bilibiliShort'], // 4
      ['douyinShort'], // 5
      ['douyinShort'], // 6
      ['douyinShort'], // 7
      ['douyinShort'], // 8
      ['xiaohongshuNote'], // 9
      ['xiaohongshuNote'], // 10
      <String>[], // 11 (/m/ shop negative)
      ['douyinShort'], // 12 (抖音极速版前置口令)
      ['douyinShort'], // 13 (口令 + 换行评语 + 小尾巴)
      ['douyinShort', 'douyinShort', 'douyinShort'], // 14 (单楼 3 连发)
      ['douyinVideo'], // 15 (PC 完整链接带标题锚点)
      ['bilibiliVideo'], // 16 (http://bilibili.com 无 www)
      ['bilibiliVideo'], // 17 (残缺 BBCode 锚点)
      ['xiaohongshuNote'], // 18 (复制好文字，去【小红书】解锁完整内容~)
      ['xiaohongshuNote'], // 19 (存好这段口令，去【小红书】查看原文~)
      ['douyinShort'], // 20 (抖音直播分享口令 tid=3480521 脱敏变体)
    ]);

    // Existing post 6 prose preserved
    expect(posts[5].content.plainText(), contains('这个角度把风拍出来了'));
    expect(
      VideoShareRecognizer.scan(posts[5].content).single.uri.toString(),
      'https://v.douyin.com/DEMO004/',
    );
    // Post 16 http upgraded to https
    expect(
      VideoShareRecognizer.scan(posts[15].content).single.uri.toString(),
      'https://bilibili.com/video/BV1xx411c7mF/?p=1',
    );
    // Post 17 broken BBCode suffix cleaned
    expect(
      VideoShareRecognizer.scan(posts[16].content).single.videoId,
      'BV1xx411c7mG',
    );
  });

  test(
    'visual denoising strips mechanical share boilerplate and keeps commentary',
    () {
      final html = gbkCodec.decode(
        File('test/fixtures/d-video-shares.html').readAsBytesSync(),
      );
      final posts = DiscuzThreadPageParser.parse(
        PageGuard.inspect(html).document,
        threadId: '1',
      ).posts;

      // Post 3: commentary paragraph + Bilibili share paragraph
      final post3ShareBlock = posts[2].content.blocks[1] as TextBlock;
      final proj3 = VideoShareRecognizer.projectTextBlock(
        post3ShareBlock,
        blockIndex: 1,
      )!;
      expect(proj3.strippedAll, isTrue);
      expect(proj3.remainingLines, isEmpty);
      expect(proj3.shares.single.fallbackTitle, '【微距】风里的花，手持拍摄');
      expect(proj3.shares.single.rawShareText, contains('b23.tv/DEMO001'));

      // Post 12: 抖音极速版前置口令 + cfemail before text -> stripped cleanly
      final proj12 = VideoShareRecognizer.projectTextBlock(
        posts[11].content.blocks.first as TextBlock,
        blockIndex: 0,
      )!;
      expect(proj12.strippedAll, isTrue);
      expect(proj12.shares.single.fallbackAuthor, '示例新闻');
      expect(proj12.shares.single.fallbackTitle, '示例标题一# 精选计划...');
      expect(proj12.shares.single.rawShareText, contains('抖音极速版'));

      // Post 13: 抖音口令 + 换行评语 + 客户端小尾巴（<br/>\n 在 Discuz 解析器中分成两段：
      // 第 0 段为纯抖音口令，第 1 段为评语「实测稳定很多，价格也合适。」且小尾巴已抽至 clientTag）
      final p13Blocks = posts[12].content.blocks;
      expect(p13Blocks.length, greaterThanOrEqualTo(2));
      final proj13 = VideoShareRecognizer.projectTextBlock(
        p13Blocks[0] as TextBlock,
        blockIndex: 0,
      )!;
      expect(proj13.strippedAll, isTrue);
      expect(proj13.remainingLines, isEmpty);
      expect(proj13.shares.single.fallbackAuthor, '示例评测');
      expect(proj13.shares.single.fallbackTitle, contains('测试四台路由器'));
      expect(Content([p13Blocks[1]]).plainText().trim(), '实测稳定很多，价格也合适。');
      expect(posts[12].clientTag, 'Re:Source');
      // Post 14: 3 consecutive Douyin shares in separate paragraphs after intro
      final p14Blocks = posts[13].content.blocks;
      final p14Shares = <ProjectedVideoShare>[];
      for (var i = 0; i < p14Blocks.length; i++) {
        final b = p14Blocks[i];
        if (b is TextBlock) {
          final p = VideoShareRecognizer.projectTextBlock(b, blockIndex: i);
          if (p != null) {
            expect(p.strippedAll, isTrue);
            p14Shares.addAll(p.shares);
          }
        }
      }
      expect(p14Shares, hasLength(3));
      expect(p14Shares[0].fallbackTitle, contains('校园记录第一集'));
      expect(p14Shares[1].fallbackTitle, contains('校园记录第二集'));
      expect(p14Shares[2].fallbackTitle, contains('校园记录第三集'));

      // Post 17: broken BBCode anchor + commentary paragraph above
      final p17Blocks = posts[16].content.blocks;
      expect(Content([p17Blocks[0]]).plainText().trim(), '这个剪辑节奏很好');
      final proj17 = VideoShareRecognizer.projectTextBlock(
        p17Blocks[1] as TextBlock,
        blockIndex: 1,
      )!;
      expect(proj17.strippedAll, isTrue);
      expect(proj17.shares.single.share.videoId, 'BV1xx411c7mG');
      expect(proj17.shares.single.fallbackTitle, '示范动作拆解');

      // Post 9: multi-line Xiaohongshu share ("打开【小红书】查看笔记~" in trailing block or line)
      final proj9 = VideoShareRecognizer.projectTextBlock(
        posts[8].content.blocks[1] as TextBlock,
        blockIndex: 1,
      )!;
      expect(proj9.strippedAll, isTrue);
      expect(proj9.shares.single.fallbackTitle, '花园里的清晨');
      // Post 18 & 19: dynamic Xiaohongshu tails stripped
      final proj18 = VideoShareRecognizer.projectTextBlock(
        posts[17].content.blocks[1] as TextBlock,
        blockIndex: 1,
      )!;
      expect(proj18.strippedAll, isTrue);
      expect(proj18.shares.single.fallbackTitle, '充电器实测对比');

      final proj19 = VideoShareRecognizer.projectTextBlock(
        posts[18].content.blocks.first as TextBlock,
        blockIndex: 0,
      )!;
      expect(proj19.strippedAll, isTrue);
      expect(proj19.shares.single.fallbackTitle, '经典舞台模仿合集……');

      // Post 2: inline prose sentence mentioning URL keeps full prose intact
      final proj2 = VideoShareRecognizer.projectTextBlock(
        posts[1].content.blocks.first as TextBlock,
        blockIndex: 0,
      )!;
      expect(proj2.strippedAll, isFalse);
      expect(proj2.remainingLines.single, contains('另一个视角'));
      expect(proj2.remainingLines.single, contains('这段有慢放'));
    },
  );

  test('use the anchor target, keep link order, skip quotes and code', () {
    final content = DiscuzContentParser.parseRawHtml(
      '看看 https://b23.tv/example，'
      '<a href="https://www.douyin.com/video/7100000000000000000">抖音</a>'
      '<a href="https://example.org/">https://v.douyin.com/abc/</a>'
      '<div class="quote"><blockquote>https://b23.tv/quoted</blockquote></div>'
      '<div class="blockcode"><ol><li>https://b23.tv/code</li></ol></div>',
    ).content;
    expect(VideoShareRecognizer.scan(content).map((s) => s.kind), [
      VideoShareKind.bilibiliShort,
      VideoShareKind.douyinVideo,
    ]);
  });

  test('keep part and time, never infer a video from a share code', () {
    final b = VideoShareRecognizer.recognize(
      'https://m.bilibili.com/video/BV1xx411c7mD/?p=2&t=39',
    )!;
    expect(b.uri.queryParameters, {'p': '2', 't': '39'});
    expect(b.videoId, 'BV1xx411c7mD');
    expect(
      VideoShareRecognizer.recognize(
        'https://www.iesdouyin.com/share/video/7100000000000000000/',
      )?.videoId,
      '7100000000000000000',
    );
    for (final url in [
      'https://xhslink.com/o/DEMO007',
      'https://www.xiaohongshu.com/explore/0123456789abcdef01234567',
      'https://www.xiaohongshu.com/discovery/item/0123456789abcdef01234567?type=video',
      'https://v.douyin.com/DEMO006/',
      'https://b23.tv/DEMO001',
    ]) {
      final share = VideoShareRecognizer.recognize(url);
      expect(share, isNotNull, reason: url);
      expect(share!.videoId, isNull);
    }
  });

  test('reject profiles, shops, lookalikes and unrelated query parameters', () {
    for (final url in [
      'https://www.douyin.com/user/name',
      'https://www.douyin.com/note/7100000000000000000',
      'https://www.douyin.com/video/not-a-number',
      'https://b23.tv/',
      'https://www.bilibili.com/?q=BV1xx411c7mD',
      'https://b23.tv.example.org/a',
      'https://www.xiaohongshu.com/user/profile/0123456789abcdef01234567',
      'https://xhslink.com/m/DEMO009',
      'https://v.douyin.com:8080/abc/',
      'https://example.org@v.douyin.com/abc/',
      'javascript:alert(1)',
      '复制打开抖音，看看【示例】',
      'https://b23.tv/a/b',
    ]) {
      expect(VideoShareRecognizer.recognize(url), isNull, reason: url);
    }
  });

  test(
    'projectEmbedBlock handles bilibili, douyin, direct video and YouTube',
    () {
      final bili = VideoShareRecognizer.projectEmbedBlock(
        const EmbedBlock(
          kind: EmbedKind.video,
          platform: VideoPlatform.bilibili,
          url: 'https://www.bilibili.com/video/BV1xx411c7mD',
          title: 'Demo Title',
        ),
        blockIndex: 0,
      );
      expect(bili, isNotNull);
      expect(bili!.share.videoId, 'BV1xx411c7mD');
      expect(bili.fallbackTitle, 'Demo Title');

      final direct = VideoShareRecognizer.projectEmbedBlock(
        const EmbedBlock(
          kind: EmbedKind.video,
          platform: VideoPlatform.directVideo,
          url: 'https://cdn.example.org/demo.mp4',
          title: 'demo.mp4',
        ),
        blockIndex: 1,
      );
      expect(direct, isNotNull);
      expect(direct!.directStreamUrl, 'https://cdn.example.org/demo.mp4');

      final yt = VideoShareRecognizer.projectEmbedBlock(
        const EmbedBlock(
          kind: EmbedKind.video,
          platform: VideoPlatform.youtube,
          url: 'https://youtu.be/dQw4w9WgXcQ',
        ),
        blockIndex: 2,
      );
      expect(yt?.effectivePlatform, VideoPlatform.youtube);
    },
  );

  test(
    'recognizes Bilibili, Douyin, and Xiaohongshu live URLs & denoises live boilerplate',
    () {
      final biliLive = VideoShareRecognizer.recognize(
        'https://live.bilibili.com/21452505?from=search',
      )!;
      expect(biliLive.kind, VideoShareKind.bilibiliLive);
      expect(biliLive.videoId, '21452505');
      expect(biliLive.uri.toString(), 'https://live.bilibili.com/21452505');

      final dyWeb = VideoShareRecognizer.recognize(
        'https://live.douyin.com/80017709309?enter_from=share',
      )!;
      expect(dyWeb.kind, VideoShareKind.douyinLive);
      expect(dyWeb.videoId, '80017709309');

      final dyReflow = VideoShareRecognizer.recognize(
        'https://webcast.amemv.com/douyin/webcast/reflow/7718410226793319206?sec_user_id=MS4wLjAB_demo',
      )!;
      expect(dyReflow.kind, VideoShareKind.douyinLive);
      expect(dyReflow.videoId, '7718410226793319206');
      expect(dyReflow.uri.queryParameters['sec_user_id'], 'MS4wLjAB_demo');

      final xhsLive = VideoShareRecognizer.recognize(
        'https://www.xiaohongshu.com/livestream/569824912345678901?room_id=569824912345678901',
      )!;
      expect(xhsLive.kind, VideoShareKind.xiaohongshuLive);
      expect(xhsLive.videoId, '569824912345678901');

      // Douyin live share copywriting (tid=3480521 pattern) + user prefix commentary
      final content = DiscuzContentParser.parseRawHtml(
        '挺有意思的一场直播\n'
        '1- #在抖音，记录美好生活#【测试主播】正在直播，来和我一起支持Ta吧。复制下方链接，打开【抖音】，直接观看直播！ '
        '<a href="https://v.douyin.com/DEMO020/" target="_blank">https://v.douyin.com/DEMO020/</a> '
        '<a class="__cf_email__" data-cfemail="01404143" href="/cdn-cgi/l/email-protection">[email protected]</a> :3pm',
      ).content;
      final block = content.blocks.single as TextBlock;
      final proj = VideoShareRecognizer.projectTextBlock(block, blockIndex: 0)!;
      expect(proj.shares, hasLength(1));
      expect(proj.shares.single.fallbackAuthor, '测试主播');
      expect(proj.shares.single.fallbackTitle, '测试主播 的直播间');
      expect(proj.remainingLines, ['挺有意思的一场直播']);
      expect(proj.shares.single.rawShareText, contains('正在直播'));
    },
  );
}
