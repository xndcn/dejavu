import 'dart:io';

import 'package:discuz7_adapter/src/gbk.dart';
import 'package:discuz7_adapter/src/page_guard.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'package:test/test.dart';

String _load(String file) =>
    gbkCodec.decode(File('test/fixtures/d-$file').readAsBytesSync());

Document _page(String name) {
  final page = PageGuard.inspect(_load('$name.html'));
  expect(page.identity?.userId, '1');
  return page.document;
}

void main() {
  test('thread menu and NEW disappear before following the reply link', () {
    final home = _page('prompt-home-reply');
    expect(home.querySelector('#myprompt.new'), isNotNull);
    expect(home.querySelector('#prompt_threads')?.text, '帖子消息 (1)');
    final first = _page('notice-threads-new');
    expect(first.querySelector('#prompt_threads')?.text, '帖子消息 (1)');
    final row = first.querySelector('.feed .f_thread')!;
    expect(row.querySelector('img[alt=NEW]'), isNotNull);
    final target = row.querySelector('a[href*="findpost"]')!.attributes['href'];
    expect(row.querySelector('a.to')?.attributes['href'], target);
    expect(
      _page('prompt-home-cleared').querySelector('#prompt_threads')?.text,
      '帖子消息 (0)',
    );
    final read = _page('notice-threads-read');
    expect(read.querySelector('.f_thread img[alt=NEW]'), isNull);
    expect(read.querySelector('.f_thread a.to')?.attributes['href'], target);
  });

  test('the menu clears before individual messages are opened', () {
    final home = _page('prompt-home-new');
    expect(home.querySelector('#myprompt.new'), isNotNull);
    expect(home.querySelector('#prompt_pm')?.text, '私人消息 (2)');
    expect(home.querySelector('#prompt_threads')?.text, '帖子消息 (0)');
    expect(
      _page('pm-new').querySelectorAll('.pm_list img[alt=NEW]'),
      hasLength(2),
    );
    final cleared = _page('prompt-home-cleared');
    expect(cleared.querySelector('#myprompt.new'), isNull);
    expect(cleared.querySelector('#prompt_pm')?.text, '私人消息 (0)');
    final inbox = _page('pm-private');
    expect(inbox.querySelector('#prompt_pm')?.text, '私人消息 (0)');
    expect(inbox.querySelectorAll('.pm_list img[alt=NEW]'), hasLength(2));
    final after = _page('pm-private-after');
    expect(after.querySelector('#pm_201 img[alt=NEW]'), isNull);
    expect(after.querySelector('#pm_200 img[alt=NEW]'), isNotNull);
    expect(
      _page('notice-threads-empty').querySelector('.nodata')?.text,
      '暂无数据',
    );
  });

  test(
    'new and reply forms differ, self echo matches history even with NEW',
    () {
      final compose = _page('pm-compose');
      expect(
        compose.querySelector('#sendpmform [name=msgto]')?.attributes['value'],
        'river',
      );
      final view = _page('pm-view-unread');
      expect(view.querySelector('#pm_301 a[name=new]'), isNotNull);
      expect(
        view.querySelector('#pmform')?.attributes['action'],
        contains('&uid=2&'),
      );
      final xml = _load('pm-send.xml');
      final fragment = html.parseFragment(
        xml.split('<![CDATA[').last.split(']]>').first,
      );
      final echo = fragment.querySelector('li.self')!;
      expect(echo.id, 'pm_302');
      final sent = _page('pm-view-sent').querySelector('#pmlist li.self')!;
      expect(sent.id, echo.id);
      expect(sent.querySelector('img[alt=NEW]'), isNotNull);
      expect(
        sent.querySelector('.summary')?.text,
        echo.querySelector('.summary')?.text,
      );
    },
  );

  test(
    'PM toolbars insert image URLs and history preserves a literal strike tag',
    () {
      final history = _page('pm-rich');
      for (final form in [
        _page('pm-compose').querySelector('#sendpmform')!,
        history.querySelector('#pmform')!,
      ]) {
        expect(
          form.querySelector('.tb_img')?.attributes['onclick'],
          contains("'[img]', '[/img]'"),
        );
        expect(form.querySelector('input[type=file]'), isNull);
        for (final type in ['bold', 'link', 'quote', 'code', 'smilies']) {
          expect(form.querySelector('.tb_$type'), isNotNull);
        }
      }
      final body = history.querySelector('#pmlist li.self .summary')!;
      expect(body.querySelector('strong')?.text, '粗体');
      expect(body.querySelector('i')?.text, '斜体');
      expect(body.text, contains('[s]划线[/s]'));
      expect(body.querySelector('.quote blockquote')?.text, '引用');
      expect(body.querySelector('.blockcode code')?.text, 'A + B');
      expect(
        body.querySelector('a')?.attributes['href'],
        'https://example.invalid/',
      );
      expect(
        body.querySelector('img')?.attributes['src'],
        'https://example.invalid/mock.gif',
      );
      expect(
        history.querySelector('input[name=formhash]')?.attributes['value'],
        '00000000',
      );
    },
  );
}
