import 'package:forum_core/forum_core.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

import 'content_parser.dart';
import 'dates.dart';
import 'page_guard.dart';

final class DiscuzReplyTarget implements PrivateReplyTarget {
  const DiscuzReplyTarget(this.owner, this.uid, this.hash, this.date);
  @override
  final String owner;
  @override
  final String uid;
  final String hash;
  final String date;
}

abstract final class InboxParser {
  static InboxHint? hint(Document doc, String? owner) {
    if (owner == null) return null;
    final menu = doc.getElementById('myprompt_menu');
    if (menu == null) return null;
    int? count(String id) => int.tryParse(
      RegExp(r'\((\d+)\)').firstMatch(menu.querySelector(id)?.text ?? '')?[1] ??
          '',
    );
    final messages = count('#prompt_pm');
    final replies = count('#prompt_threads');
    if (messages == null || replies == null) return null;
    return (
      owner: owner,
      messages: messages,
      replies: replies,
      systems: count('#prompt_systempm') ?? 0,
    );
  }

  static void _check(Document doc, String owner) {
    if (PageGuard.identityFromDocument(doc)?.userId != owner) {
      throw const AuthRequiredException('账号已变更，请重新登录');
    }
  }

  static String? _id(String? s) =>
      s != null && RegExp(r'^[1-9]\d*$').hasMatch(s) ? s : null;
  static Uri? _link(Element? element) =>
      Uri.tryParse(element?.attributes['href'] ?? '');
  static String _time(Element row) {
    final cite = row.querySelector('.cite')?.clone(true);
    cite?.querySelector('cite')?.remove();
    return cite?.text.trim() ?? '';
  }

  static bool _new(Element row) =>
      row.querySelector('.cite img[alt="NEW"]') != null;
  static bool _more(Document doc, int page) => doc
      .querySelectorAll('.pages a')
      .any(
        (a) =>
            (int.tryParse(_link(a)?.queryParameters['page'] ?? '') ?? 0) > page,
      );
  static InboxPage<ConversationSummary> conversations(
    Document doc,
    String owner,
    int page,
  ) {
    _check(doc, owner);
    final items = <ConversationSummary>[];
    for (final row in doc.querySelectorAll('#pmform .pm_list li[id^="pm_"]')) {
      final uid = _id(_link(row.querySelector('a.to'))?.queryParameters['uid']);
      final name = row.querySelector('.cite cite')?.text.trim() ?? '';
      if (uid == null || uid == owner || name.isEmpty) continue;
      items.add((
        uid: uid,
        name: name,
        preview: row.querySelector('.summary')?.text.trim() ?? '',
        time: _time(row),
        unread: _new(row),
      ));
    }
    if (items.isEmpty && doc.querySelector('.content .nodata') == null) {
      throw const ParseException('未能识别私信列表');
    }
    return (items: items, hasMore: _more(doc, page));
  }

  /// Followed topics are `.f_thread`. Answers to and quotes of my own posts
  /// are `.f_reply` and `.f_quote`, where the title has no pid and only the
  /// trailing view link does. Every row is one notice.
  static InboxPage<ThreadNotice> notices(Document doc, String owner, int page) {
    _check(doc, owner);
    final feed = doc.querySelectorAll(_feedRows);
    final rows = feed.isEmpty
        ? {
            for (final a in doc.querySelectorAll('.content a[href]'))
              if (_threadLink(a) != null) ?a.parent,
          }
        : feed.where((row) => !row.classes.contains('f_manage'));
    final items = <ThreadNotice>[];
    final seen = <String>{};
    for (final row in rows) {
      final links = [
        for (final a in row.querySelectorAll('a[href]'))
          if (_threadLink(a) case final target?) (a: a, target: target),
      ];
      if (links.isEmpty) continue;
      final topic = links.first;
      final exact = links
          .where(
            (l) => l.target.pid != null && l.target.tid == topic.target.tid,
          )
          .firstOrNull;
      final title = topic.a.text.trim();
      final time = row.querySelector('em')?.text.trim() ?? '';
      final ThreadNotice item = (
        title: title.isEmpty ? '查看主题' : title,
        threadId: topic.target.tid,
        postId: exact?.target.pid,
        author: row.querySelector(_userLink)?.text.trim() ?? '',
        time: time,
        postedAtMs: DiscuzDates.tryParseDateTime(time)?.millisecondsSinceEpoch,
        isNew: row.querySelector('img[alt="NEW"]') != null,
      );
      if (seen.add(item.noticeKey)) items.add(item);
    }
    if (items.isEmpty && doc.querySelector('.content .nodata') == null) {
      throw const ParseException('未能识别帖子提醒');
    }
    return (items: items, hasMore: _more(doc, page));
  }

  static SystemNoticePage systemNotices(Document doc, String owner, int page) {
    _check(doc, owner);
    final items = <SystemNotice>[];
    for (final row in doc.querySelectorAll(_feedRows)) {
      final time = row.querySelector('em')?.text.trim() ?? '';
      final reason = _plain(row.querySelector('fieldset')?.text ?? '');
      final body = row.clone(true);
      for (final extra in body.querySelectorAll('em, fieldset, dfn, script')) {
        extra.remove();
      }
      final message = _plain(body.text);
      if (message.isEmpty) continue;
      final topic = body
          .querySelectorAll('a[href]')
          .where((a) => _threadLink(a) != null)
          .firstOrNull;
      final user = body.querySelector(_userLink);
      final actor = _plain(user?.text ?? '');
      final after = user == null || user.parent != body
          ? ''
          : body.nodes
                .skip(body.nodes.indexOf(user) + 1)
                .map((node) => node.text ?? '')
                .join();
      items.add((
        message: message,
        title: topic == null ? null : _plain(topic.text),
        threadId: topic == null ? null : _threadLink(topic)!.tid,
        actor: actor,
        action: _plain(after),
        reason: reason,
        time: time,
        postedAtMs: DiscuzDates.tryParseDateTime(time)?.millisecondsSinceEpoch,
      ));
    }
    if (items.isEmpty && doc.querySelector('.content .nodata') == null) {
      throw const ParseException('未能识别系统消息');
    }
    return (
      items: items,
      hasMore: _more(doc, page),
      unread: hint(doc, owner)?.systems ?? 0,
    );
  }

  static const _feedRows = '.content .feed > li > div';
  static const _userLink = 'a[href*="space.php?"]';
  static String _plain(String text) =>
      text.replaceAll(RegExp(r'\s+'), ' ').trim();

  static ({String tid, String? pid})? _threadLink(Element a) {
    final uri = _link(a);
    if (uri == null ||
        uri.pathSegments.isEmpty ||
        (uri.hasScheme && !{'http', 'https'}.contains(uri.scheme)) ||
        (uri.hasAuthority && uri.host != 'www.4d4y.com') ||
        !{'viewthread.php', 'redirect.php'}.contains(uri.pathSegments.last)) {
      return null;
    }
    final q = uri.queryParameters;
    final tid = _id(q['tid'] ?? q['ptid']);
    return tid == null ? null : (tid: tid, pid: _id(q['pid']));
  }

  static PrivateMessage _message(Element row) {
    final id = _id(row.id.substring(3));
    final body = row.querySelector('.summary');
    if (id == null || body == null) throw const ParseException('私信内容不完整');
    final mine = row.classes.contains('self');
    final content = DiscuzContentParser.parseElements(
      postMessage: body,
      attachList: null,
      lockedElement: null,
    ).content;
    return (
      id: id,
      time: _time(row),
      content: content,
      mine: mine,
      unread: !mine && _new(row),
    );
  }

  static PrivateConversation conversation(
    Document doc,
    String owner,
    String uid,
    int page,
  ) {
    _check(doc, owner);
    final form = doc.querySelector('#pmlist #pmform');
    final action = Uri.tryParse(form?.attributes['action'] ?? '');
    String field(String name) =>
        form?.querySelector('input[name="$name"]')?.attributes['value'] ?? '';
    final hash = field('formhash');
    if (action?.queryParameters['uid'] != uid ||
        action?.queryParameters['action'] != 'send' ||
        field('handlekey') != 'pmreply' ||
        !RegExp(r'^[a-fA-F0-9]{8}$').hasMatch(hash)) {
      throw const ParseException('无法确认私信收件人或回复表单');
    }
    return (
      target: DiscuzReplyTarget(owner, uid, hash, field('lastdaterange')),
      messages: doc
          .querySelectorAll('#pmlist li[id^="pm_"]')
          .map(_message)
          .toList(),
      hasMore: _more(doc, page),
    );
  }

  static PrivateMessage receipt(String xml) {
    final start = xml.indexOf('<![CDATA[');
    final end = xml.lastIndexOf(']]>');
    if (start >= 0 && end > start + 9) {
      final root = html.parseFragment(xml.substring(start + 9, end));
      final row = root.querySelector('li.self[id^="pm_"]');
      if (row != null &&
          root
              .querySelectorAll('script')
              .any((s) => s.text.contains('appendpmnode('))) {
        return _message(row);
      }
    }
    throw const ParseException('未确认发送结果，请刷新会话核对');
  }
}
