import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

void main() {
  group('DiscuzForumLinkParser', () {
    test(
      'parses thread URLs across 4d4y, bare host, legacy hi-pda, and relative paths',
      () {
        final t1 = DiscuzForumLinkParser.parse(
          'https://www.4d4y.com/forum/viewthread.php?tid=3475706',
        );
        expect(t1, isA<ThreadLinkTarget>());
        final th1 = t1! as ThreadLinkTarget;
        expect(th1.threadId, '3475706');
        expect(th1.postId, isNull);
        expect(th1.page, isNull);
        expect(th1.lastPage, isFalse);

        final t2 = DiscuzForumLinkParser.parse(
          'https://www.hi-pda.com/forum/viewthread.php?tid=2628017&amp;extra=page%3D1&amp;page=2#pid74923819',
        );
        expect(t2, isA<ThreadLinkTarget>());
        final th2 = t2! as ThreadLinkTarget;
        expect(th2.threadId, '2628017');
        expect(th2.page, 2);
        expect(th2.postId, '74923819');
        expect(th2.canonicalUri.host, 'www.4d4y.com');

        final t3 = DiscuzForumLinkParser.parse(
          '4d4y.com/forum/viewthread.php?tid=3480137&authorid=88102',
        );
        expect(t3, isA<ThreadLinkTarget>());
        final th3 = t3! as ThreadLinkTarget;
        expect(th3.threadId, '3480137');
        expect(th3.authorId, '88102');

        final t4 = DiscuzForumLinkParser.parse(
          'viewthread.php?tid=3480137&page=3',
        );
        expect(t4, isA<ThreadLinkTarget>());
        expect((t4! as ThreadLinkTarget).page, 3);
      },
    );

    test(
      'parses redirect.php, gotopost.php, and pseudo-static thread/forum URLs',
      () {
        final findpostWithTid = DiscuzForumLinkParser.parse(
          'https://www.4d4y.com/forum/redirect.php?goto=findpost&ptid=3480137&pid=75013197',
        );
        expect(findpostWithTid, isA<ThreadLinkTarget>());
        final fp = findpostWithTid! as ThreadLinkTarget;
        expect(fp.threadId, '3480137');
        expect(fp.postId, '75013197');
        final findpostNoTid = DiscuzForumLinkParser.parse(
          'https://www.4d4y.com/forum/redirect.php?goto=findpost&pid=75013197',
        );
        expect(findpostNoTid, isA<PostOnlyLinkTarget>());
        expect((findpostNoTid! as PostOnlyLinkTarget).postId, '75013197');

        final gotopost = DiscuzForumLinkParser.parse(
          'https://www.4d4y.com/forum/gotopost.php?pid=74923819',
        );
        expect(gotopost, isA<PostOnlyLinkTarget>());
        expect((gotopost! as PostOnlyLinkTarget).postId, '74923819');

        final lastPost = DiscuzForumLinkParser.parse(
          'https://www.4d4y.com/forum/redirect.php?tid=3475706&goto=lastpost',
        );
        expect(lastPost, isA<ThreadLinkTarget>());
        expect((lastPost! as ThreadLinkTarget).lastPage, isTrue);

        final staticThread = DiscuzForumLinkParser.parse(
          'https://www.4d4y.com/forum/thread-3475706-2-1.html#pid74923819',
        );
        expect(staticThread, isA<ThreadLinkTarget>());
        final st = staticThread! as ThreadLinkTarget;
        expect(st.threadId, '3475706');
        expect(st.page, 2);
        expect(st.postId, '74923819');

        final staticForum = DiscuzForumLinkParser.parse(
          'https://www.4d4y.com/forum/forum-6-3.html',
        );
        expect(staticForum, isA<BoardLinkTarget>());
        final sf = staticForum! as BoardLinkTarget;
        expect(sf.boardId, '6');
        expect(sf.page, 3);
      },
    );

    test(
      'parses board and member space links and rejects unsupported or external URLs',
      () {
        final board = DiscuzForumLinkParser.parse(
          'https://www.4d4y.com/forum/forumdisplay.php?fid=6&filter=digest',
        );
        expect(board, isA<BoardLinkTarget>());
        final b = board! as BoardLinkTarget;
        expect(b.boardId, '6');
        expect(b.mode, 'digest');
        final member = DiscuzForumLinkParser.parse(
          'https://www.4d4y.com/forum/space.php?uid=160489',
        );
        expect(member, isA<MemberLinkTarget>());
        expect((member! as MemberLinkTarget).userId, '160489');

        final memberByName = DiscuzForumLinkParser.parse(
          'https://www.4d4y.com/forum/space.php?username=yasool',
        );
        expect(memberByName, isA<MemberLinkTarget>());
        expect((memberByName! as MemberLinkTarget).username, 'yasool');

        // Reject external sites, unsupported forum pages, and normal text queries.
        expect(
          DiscuzForumLinkParser.parse('https://github.com/flutter/flutter'),
          isNull,
        );
        expect(
          DiscuzForumLinkParser.parse('https://www.4d4y.com/forum/pm.php'),
          isNull,
        );
        expect(
          DiscuzForumLinkParser.parse(
            'https://www.4d4y.com/forum/attachment.php?aid=123',
          ),
          isNull,
        );
        expect(DiscuzForumLinkParser.parse('追觅 吸尘器'), isNull);
        expect(DiscuzForumLinkParser.parse(''), isNull);
        // Single-character quote/bracket runs (e.g. trailing ` "` after a link)
        // must return null rather than throwing RangeError in substring.
        expect(DiscuzForumLinkParser.parse('"'), isNull);
        expect(DiscuzForumLinkParser.parse(' "'), isNull);
        expect(DiscuzForumLinkParser.parse("'"), isNull);
        expect(DiscuzForumLinkParser.parse('""'), isNull);
        expect(DiscuzForumLinkParser.parse("''"), isNull);
        expect(DiscuzForumLinkParser.parse('<>'), isNull);
        expect(DiscuzForumLinkParser.parse('<'), isNull);
        expect(DiscuzForumLinkParser.parse('>'), isNull);
      },
    );

    test(
      'tolerates GBK query params, trailing punctuation, relative ./ paths, and parseLoose share text',
      () {
        final gbkUrl = DiscuzForumLinkParser.parse(
          'https://www.4d4y.com/forum/viewthread.php?tid=3480137&extra=%D5%C5%C8%FD&page=2#post_75013197',
        );
        expect(gbkUrl, isA<ThreadLinkTarget>());
        final gt = gbkUrl! as ThreadLinkTarget;
        expect(gt.threadId, '3480137');
        expect(gt.page, 2);
        expect(gt.postId, '75013197');

        final relDot = DiscuzForumLinkParser.parse(
          './viewthread.php?tid=3475706。',
        );
        expect(relDot, isA<ThreadLinkTarget>());
        expect((relDot! as ThreadLinkTarget).threadId, '3475706');

        final newPost = DiscuzForumLinkParser.parse(
          'https://www.4d4y.com/forum/redirect.php?tid=3475706&goto=newpost',
        );
        expect(newPost, isA<ThreadLinkTarget>());
        expect((newPost! as ThreadLinkTarget).lastPage, isTrue);

        final shareText = DiscuzForumLinkParser.parseLoose(
          '快看这个帖：有哪些让你好感度差的品牌？ https://www.4d4y.com/forum/viewthread.php?tid=3475706。',
        );
        expect(shareText, isA<ThreadLinkTarget>());
        expect((shareText! as ThreadLinkTarget).threadId, '3475706');
      },
    );
  });
  group('DiscuzContentParser trailing clientTag & clientTagUrl', () {
    test(
      'extracts font[size=1], a>font[size=1], font[style=9px], and known bare client tails with URL',
      () {
        // 1. font[size=1] wrapping anchor (Re:Source)
        final p1 = DiscuzContentParser.parseRawHtml(
          '<td id="postmessage_1">好个鬼&nbsp;&nbsp;<font size="1">'
          '<a href="https://www.4d4y.com/forum/viewthread.php?tid=3419373" target="_blank">Re:Source</a>'
          '</font></td>',
        );
        expect(p1.clientTag, 'Re:Source');
        expect(
          p1.clientTagUrl,
          'https://www.4d4y.com/forum/viewthread.php?tid=3419373',
        );
        expect(p1.content.plainText(), '好个鬼');

        // 2. anchor wrapping font[size=1] (每日地板 / HiPDA·NG)
        final p2 = DiscuzContentParser.parseRawHtml(
          '<td id="postmessage_2">肯定爆雷&nbsp;&nbsp;'
          '<a href="https://www.4d4y.com/forum/viewthread.php?tid=2849673" target="_blank">'
          '<font size="1">每日地板</font></a></td>',
        );
        expect(p2.clientTag, '每日地板');
        expect(
          p2.clientTagUrl,
          'https://www.4d4y.com/forum/viewthread.php?tid=2849673',
        );
        expect(p2.content.plainText(), '肯定爆雷');

        // 3. font[style="font-size: 9px"] wrapping anchor (Dis iOS)
        final p3 = DiscuzContentParser.parseRawHtml(
          '<td id="postmessage_3">模型很强&nbsp;&nbsp;'
          '<font style="font-size: 9px">'
          '<a href="https://www.4d4y.com/forum/viewthread.php?tid=3470745" target="_blank">'
          '<font color="#999999">Dis iOS</font></a></font></td>',
        );
        expect(p3.clientTag, 'Dis iOS');
        expect(
          p3.clientTagUrl,
          'https://www.4d4y.com/forum/viewthread.php?tid=3470745',
        );
        expect(p3.content.plainText(), '模型很强');

        // 4. Bare known client tail without font[size=1] (HarmonyOS Fly~)
        final p4 = DiscuzContentParser.parseRawHtml(
          '<td id="postmessage_4">没什么值得买的<br><br>'
          '<a href="https://www.4d4y.com/forum/viewthread.php?tid=3422395" target="_blank">HarmonyOS Fly~</a></td>',
        );
        expect(p4.clientTag, 'HarmonyOS Fly~');
        expect(
          p4.clientTagUrl,
          'https://www.4d4y.com/forum/viewthread.php?tid=3422395',
        );
        expect(p4.content.plainText(), '没什么值得买的');

        // 5. Real thread citation (tid=3475706) MUST remain in body content, NOT stripped as clientTag!
        final p5 = DiscuzContentParser.parseRawHtml(
          '<td id="postmessage_5">幸存者偏差<br><br>'
          '<a href="https://www.4d4y.com/forum/viewthread.php?tid=3475706" target="_blank">'
          'https://www.4d4y.com/forum/viewthread.php?tid=3475706</a></td>',
        );
        expect(p5.clientTag, isNull);
        expect(p5.clientTagUrl, isNull);
        expect(
          p5.content.plainText(),
          contains('https://www.4d4y.com/forum/viewthread.php?tid=3475706'),
        );

        // 6. Nested color font + span tiny font + external client tail link
        final p6 = DiscuzContentParser.parseRawHtml(
          '<td id="postmessage_6">测试正文<br>'
          '<font color="#999"><font size="1"><a href="https://www.4d4y.com/forum/viewthread.php?tid=3419373">NestedTail</a></font></font></td>',
        );
        expect(p6.clientTag, 'NestedTail');
        expect(
          p6.clientTagUrl,
          'https://www.4d4y.com/forum/viewthread.php?tid=3419373',
        );

        final p7 = DiscuzContentParser.parseRawHtml(
          '<td id="postmessage_7">外链尾巴<br>'
          '<a href="https://apps.apple.com/app/id123"><font size="1">iPhone 客户端</font></a></td>',
        );
        expect(p7.clientTag, 'iPhone 客户端');
        expect(p7.clientTagUrl, 'https://apps.apple.com/app/id123');

        final p8 = DiscuzContentParser.parseRawHtml(
          '<td id="postmessage_8">span 尾巴<br>'
          '<span style="font-size: 9px"><a href="https://www.4d4y.com/forum/viewthread.php?tid=3477742">Tanzi</a></span></td>',
        );
        expect(p8.clientTag, 'Tanzi');
        expect(
          p8.clientTagUrl,
          'https://www.4d4y.com/forum/viewthread.php?tid=3477742',
        );
      },
    );
  });
}
