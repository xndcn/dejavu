import 'dart:convert';
import 'dart:io';

import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:forum_core/forum_core.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:test/test.dart';

String _token(int id, String salt) =>
    base64Url.encode(utf8.encode('$id|hash|time|$salt'));

void main() {
  test('inline attachments retain their location, sizes and metadata', () {
    final parsed = DiscuzContentParser.parseRawHtml('''
    <td id="postmessage_42">开头
    <img src="https://img02.4d4y.com/forum/images/attachicons/zip.gif">
    <span id="attach_6181004"><a href="attachment.php?aid=${_token(6181004, 'one')}"><strong>ImagusReborn.zip</strong></a></span> (1.73 MB) 紧邻正文
    <div class="t_attach" id="attach_6181004_menu" style="display: none">下载次数: 2<br>
      <div class="t_smallfont">2026-11-29 11:54</div><p>更新说明</p>
    </div>
    <img id="aimg_111" src="/forum/attachments/screenshot.jpg">
    <span id="attach_111" style="display: none"><img src="/forum/images/default/attachimg.gif"></span>
    <div class="t_attach" id="aimg_111_menu">附图悬浮信息</div>
    <img src="/forum/images/attachicons/binary.gif">
    <span id="attach_other"><a href="attachment.php?aid=${_token(6181005, 'two')}">symbols.zip</a></span>&nbsp;(99.52 KB)
    <div class="t_attach" id="attach_other_menu">下载次数:0<br><div class="t_smallfont">2026-11-29 11:55</div></div>
    <img src="/forum/images/attachicons/unknown.gif">
    <span id="attach_6181006"><a href="attachment.php?aid=opaque">extras.zip</a></span> (343.22 KB)
    <div class="t_attach" id="attach_6181006_menu">下载次数：8<br><div class="t_smallfont">2026-11-29 11:56</div></div>
    <p>保留独立的 (8 KB) 正文</p>
    </td>
    <div class="postattachlist">
    <dl class="t_attachlist"><dt><a id="aid6181004" href="attachment.php?aid=other">ImagusReborn.zip</a></dt></dl>
    </div>''');
    final blocks = parsed.content.blocks;
    expect(blocks.map((b) => b.runtimeType), [
      TextBlock,
      FileBlock,
      TextBlock,
      ImageBlock,
      FileBlock,
      FileBlock,
      TextBlock,
    ]);
    final files = blocks.whereType<FileBlock>().toList();
    expect(files.map((file) => file.attachmentId), [
      '6181004',
      '6181005',
      '6181006',
    ]);
    expect(files.map((file) => file.filename), [
      'ImagusReborn.zip',
      'symbols.zip',
      'extras.zip',
    ]);
    expect(files.map((file) => file.sizeBytes), [
      (1.73 * 1024 * 1024).round(),
      (99.52 * 1024).round(),
      (343.22 * 1024).round(),
    ]);
    expect(files.map((file) => file.downloadCount), [2, 0, 8]);
    expect(files.map((file) => file.uploadedAt), [
      DateTime.utc(2026, 11, 29, 3, 54),
      DateTime.utc(2026, 11, 29, 3, 55),
      DateTime.utc(2026, 11, 29, 3, 56),
    ]);
    expect(files.first.description, '更新说明');
    expect(
      files.first.downloadUrl,
      startsWith('https://www.4d4y.com/forum/attachment.php?aid='),
    );
    expect(
      blocks.whereType<ImageBlock>().single.url,
      endsWith('/screenshot.jpg'),
    );
    final text = parsed.content.plainText();
    expect(text, contains('紧邻正文'));
    expect(text, contains('保留独立的 (8 KB) 正文'));
    expect(text, isNot(contains('(99.52 KB)')));
    expect(text, isNot(contains('附图悬浮信息')));
    expect(parsed.content.validate(), isEmpty);
  });

  test(
    'footer files and modern images deduplicate and hash stable metadata',
    () {
      Content parse(String salt, int count, {String description = '固件说明'}) =>
          DiscuzContentParser.parseRawHtml('''
      <span id="attach_44"><a href="attachment.php?aid=${_token(44, salt)}">scanned.AVIF</a></span> (40 KB)
      <div class="postattachlist">
        <dl class="t_attachlist"><dt><a id="aid44" href="attachment.php?aid=${_token(44, salt)}">scanned.AVIF</a></dt></dl>
        <dl class="t_attachlist"><dt><img src="images/attachicons/image.gif"><a id="aid45" href="attachment.php?aid=${_token(45, salt)}">1000048688.webp</a> <em>(10 KB)</em></dt></dl>
        <dl class="t_attachlist"><dt><img src="images/attachicons/binary.gif"><a id="aid46" href="attachment.php?aid=${_token(46, salt)}">firmware.bin</a> <em>(512 KB)</em></dt>
          <dd><p> </p><p>$description</p></dd></dl>
        <div class="attach_popup" id="aid46_menu"><div><p>下载次数:$count</p><p>2026-11-29 11:50</p></div></div>
        <dl class="t_attachlist"><dt><a href="attachment.php?aid=${_token(47, salt)}">manual.pdf</a> <em>(500 B)</em></dt></dl>
      </div>''').content;
      final original = parse('one', 1);
      expect(
        original.blocks.whereType<ImageBlock>().map((b) => b.attachmentId),
        ['44', '45'],
      );
      final files = original.blocks.whereType<FileBlock>().toList();
      expect(files.map((file) => file.attachmentId), ['46', '47']);
      expect(files.first.description, '固件说明');
      expect(files.first.sizeBytes, 512 * 1024);
      expect(files.first.uploadedAt, DateTime.utc(2026, 11, 29, 3, 50));
      expect(files.first.downloadCount, 1);
      expect(files.last.sizeBytes, 500);
      final fresh = parse('two', 9);
      expect(fresh, isNot(original));
      expect(computePostContentHash(fresh), computePostContentHash(original));
      expect(
        computePostContentHash(Content([QuoteBlock(fresh.blocks)])),
        computePostContentHash(Content([QuoteBlock(original.blocks)])),
      );
      expect(
        computePostContentHash(parse('two', 9, description: '新说明')),
        isNot(computePostContentHash(original)),
      );
    },
  );

  test('footer lookup matches detached popup metadata by the decoded aid', () {
    final page = DiscuzContentParser.parseRawHtml('''
    <div class="postattachlist">
      <dl class="t_attachlist">
        <dt><a href="attachment.php?aid=${_token(42, 'signed')}">archive.zip</a></dt>
        <dd><em>(12 KB)</em></dd>
      </dl>
      <div class="attach_popup" id="aid42_menu">
        <p>下载次数:3</p><p>2026-11-29 11:54</p><p>样本说明</p>
      </div>
    </div>''');
    final file = page.content.blocks.whereType<FileBlock>().single;
    expect(file.attachmentId, '42');
    expect(file.sizeBytes, 12 * 1024);
    expect(file.downloadCount, 3);
    expect(file.uploadedAt, DateTime.utc(2026, 11, 29, 3, 54));
    expect(file.description, '样本说明');
  });

  test('real footer attachment without a filename stays downloadable', () {
    final page = DiscuzThreadPageParser.parse(
      html_parser.parse(
        decodeGbkResponse(
          File(
            'test/fixtures/d-thread-3481045-unnamed-attachment.html',
          ).readAsBytesSync(),
        ),
      ),
      threadId: '3481045',
    );
    final post = page.posts.single;
    expect(post.floor, 32);
    expect(post.content.plainText(), contains('deepseek排查报告，能下载吗'));
    final file = post.content.blocks.last as FileBlock;
    expect(file.attachmentId, '6190923');
    expect(file.filename, '未命名附件');
    expect(file.sizeBytes, (7.69 * 1024).round());
    expect(file.downloadCount, 0);
    expect(file.uploadedAt, DateTime.utc(2026, 12, 25, 3, 49));
    expect(file.description, isNull);
    expect(
      file.downloadUrl,
      'https://www.4d4y.com/forum/attachment.php?aid=SCRUBBED',
    );
    expect(post.content.validate(), isEmpty);
    // Cached posts recover through the same raw HTML.
    expect(
      DiscuzContentParser.parseRawHtml(post.rawHtml).content,
      post.content,
    );
  });

  test('inline attachment without a filename keeps its place and size', () {
    final blocks = DiscuzContentParser.parseRawHtml('''
    <td id="postmessage_42">开头
    <span id="attach_51"><a href="attachment.php?aid=${_token(51, 'one')}"> </a></span> (2 KB) 结尾
    </td>''').content.blocks;
    expect(blocks.map((b) => b.runtimeType), [TextBlock, FileBlock, TextBlock]);
    final file = blocks[1] as FileBlock;
    expect(file.attachmentId, '51');
    expect(file.filename, '未命名附件');
    expect(file.sizeBytes, 2048);
  });

  test('board and author search parse independent image and file markers', () {
    const icons = [
      '<img class="attach" alt="图片附件" src="/images/attachicons/image_s.gif">',
      '<img src="/images/attachicons/common.gif">',
      '<img class="attach" alt="附件"><img src="/images/attachicons/image_s.gif">',
      '',
    ];
    String row(int n, String icons) =>
        '<tr><th class="subject"><a href="viewthread.php?tid=$n">主题 $n</a>$icons</th></tr>';
    final board = html_parser.parse(
      '<table>${[for (final (index, marks) in icons.indexed) '<tbody id="normalthread_${index + 1}">${row(index + 1, marks)}</tbody>'].join()}</table>',
    );
    final threads = DiscuzThreadListParser.parse(
      board,
      boardId: '2',
      requestedPage: 1,
      mode: ThreadListMode.latest,
    ).threads;
    final author = html_parser.parse(
      '<div class="searchlist"><table class="datatable"><tbody>${[for (final (index, marks) in icons.indexed) row(index + 1, marks)].join()}</tbody></table></div>',
    );
    final topics = DiscuzUserThreadsParser.parse(author, userId: '1').items;
    const expected = [
      (true, false),
      (false, true),
      (true, true),
      (false, false),
    ];
    expect(
      threads.map((item) => (item.hasImage, item.hasAttachment)),
      expected,
    );
    expect(topics.map((item) => (item.hasImage, item.hasAttachment)), expected);
  });
}
