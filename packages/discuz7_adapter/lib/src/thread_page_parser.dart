import 'package:forum_core/forum_core.dart';
import 'package:html/dom.dart' as dom;

import 'content_hash.dart';
import 'content_parser.dart';
import 'dates.dart';

/// Parses `viewthread.php` HTML into [ThreadPage].
abstract final class DiscuzThreadPageParser {
  static final RegExp _pidDivPattern = RegExp(r'^post_(\d+)$');
  static final RegExp _uidPattern = RegExp(r'[?&]uid=(\d+)');
  static final RegExp _fidPattern = RegExp(r'[?&]fid=(\d+)');
  static final RegExp _pageNumPattern = RegExp(r'[?&]page=(\d+)');
  static final RegExp _digitsPattern = RegExp(r'(\d+)');

  static ThreadPage parse(
    dom.Document document, {
    required String threadId,
    Uri? baseUri,
  }) {
    final resolvedBase = baseUri ?? DiscuzContentParser.defaultBaseUri;
    final title = _extractTitle(document);
    final boardId = _extractBoardId(document);
    final typeLabel = _extractTypeLabel(document);
    final pagination = _parsePagination(document);

    final posts = <Post>[];
    final postDivs = document.querySelectorAll('div[id^="post_"]');
    for (final postDiv in postDivs) {
      final pidMatch = _pidDivPattern.firstMatch(postDiv.id);
      if (pidMatch == null) continue;
      final pid = pidMatch.group(1)!;
      final sortKey = int.tryParse(pid);
      if (sortKey == null) continue;

      final table = postDiv.querySelector('table#pid$pid') ?? postDiv;

      final authorLink = table.querySelector(
        'td.postauthor div.postinfo a[href*="space.php?uid="]',
      );
      final authorName =
          authorLink?.text.trim() ??
          table.querySelector('td.postauthor div.postinfo')?.text.trim() ??
          '匿名';
      final authorId =
          _uidPattern
              .firstMatch(authorLink?.attributes['href'] ?? '')
              ?.group(1) ??
          '0';

      final floorText = table.querySelector('a#postnum$pid')?.text.trim() ?? '';
      final floor = int.tryParse(
        _digitsPattern.firstMatch(floorText)?.group(1) ?? '',
      );

      final postOnText =
          table.querySelector('em#authorposton$pid')?.text.trim() ?? '';
      final postedAt =
          DiscuzDates.tryParseDateTime(postOnText) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

      final postMessage = table.querySelector('td#postmessage_$pid');
      final msgFix = table.querySelector('div.t_msgfontfix');
      final attachList =
          msgFix?.querySelector('div.postattachlist') ??
          table.querySelector('div.postattachlist');
      final locked = table.querySelector('div.locked');

      final rawHtmlBuffer = StringBuffer();
      if (postMessage != null) {
        rawHtmlBuffer.write(postMessage.outerHtml);
      } else if (locked != null) {
        rawHtmlBuffer.write(locked.outerHtml);
      }
      if (attachList != null) {
        rawHtmlBuffer.write(attachList.outerHtml);
      }

      final parsed = DiscuzContentParser.parseElements(
        postMessage: postMessage,
        attachList: attachList,
        lockedElement: locked,
        baseUri: resolvedBase,
      );

      final contentHash = computePostContentHash(
        parsed.content,
        editedAt: parsed.editedAt,
        clientTag: parsed.clientTag,
      );

      final authorPreview = _extractAuthorPreview(
        table,
        authorId: authorId,
        authorName: authorName,
      );
      final canEdit =
          table.querySelector('a.editpost[href*="action=edit"]') != null;

      posts.add(
        Post(
          id: pid,
          sortKey: sortKey,
          floor: floor,
          authorName: authorName,
          authorId: authorId,
          postedAt: postedAt,
          editedAt: parsed.editedAt,
          editNote: parsed.editNote,
          content: parsed.content,
          clientTag: parsed.clientTag,
          clientTagUrl: parsed.clientTagUrl,
          rawHtml: rawHtmlBuffer.toString(),
          contentHash: contentHash,
          authorPreview: authorPreview,
          canEdit: canEdit,
        ),
      );
    }

    if (posts.isEmpty) {
      throw ParseException(
        '帖子页面未包含任何楼层',
        snippet: document.body?.text.trim().substring(
          0,
          (document.body?.text.trim().length ?? 0).clamp(0, 200),
        ),
      );
    }

    return ThreadPage(
      threadId: threadId,
      title: title,
      page: pagination.current,
      totalPages: pagination.total,
      posts: posts,
      boardId: boardId,
      typeLabel: typeLabel,
    );
  }

  static String _extractTitle(dom.Document document) {
    final nav = document.querySelector('div#nav');
    if (nav != null) {
      final raw = nav.text.replaceAll('\r', '').replaceAll('\n', ' ').trim();
      final segments = raw
          .split('»')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      if (segments.isNotEmpty) {
        return segments.last;
      }
    }
    final h1 = document.querySelector('h1');
    if (h1 != null) {
      final clone = h1.clone(true);
      for (final a in clone.querySelectorAll('a[href*="typeid="]')) {
        a.remove();
      }
      final cleaned = clone.text
          .replaceAll(RegExp(r'^\s*\[\s*\]\s*'), '')
          .trim();
      if (cleaned.isNotEmpty) return cleaned;
    }
    final docTitle = document.querySelector('title')?.text.trim() ?? '';
    return docTitle.split(' - ').first.trim();
  }

  static String? _extractBoardId(dom.Document document) {
    final links = document.querySelectorAll(
      'div#nav a[href*="forumdisplay.php"]',
    );
    if (links.isEmpty) return null;
    return _fidPattern
        .firstMatch(links.last.attributes['href'] ?? '')
        ?.group(1);
  }

  static String? _extractTypeLabel(dom.Document document) {
    final link = document.querySelector('h1 a[href*="typeid="]');
    final text = link?.text.trim();
    return (text == null || text.isEmpty) ? null : text;
  }

  static ({int current, int total}) _parsePagination(dom.Document document) {
    final pagesDiv = document.querySelector('div.pages');
    if (pagesDiv == null) return (current: 1, total: 1);
    final current =
        int.tryParse(pagesDiv.querySelector('strong')?.text.trim() ?? '') ?? 1;
    var maxPage = current;
    for (final anchor in pagesDiv.querySelectorAll('a')) {
      final hrefPage = int.tryParse(
        _pageNumPattern.firstMatch(anchor.attributes['href'] ?? '')?.group(1) ??
            '',
      );
      if (hrefPage != null && hrefPage > maxPage) maxPage = hrefPage;
      final textPage = int.tryParse(
        _digitsPattern.firstMatch(anchor.text.trim())?.group(1) ?? '',
      );
      if (textPage != null && textPage > maxPage) maxPage = textPage;
    }
    return (current: current, total: maxPage);
  }

  static final RegExp _rankPattern = RegExp(r'Rank:\s*(\d+)');
  static final RegExp _doublePattern = RegExp(r'\d+(?:\.\d+)?');

  static AuthorPreview? _extractAuthorPreview(
    dom.Element table, {
    required String authorId,
    required String authorName,
  }) {
    final authorCell = table.querySelector('td.postauthor');
    if (authorCell == null || authorId == '0') return null;

    final isOnline =
        authorCell.querySelector('div.popuserinfo')?.text.contains('当前在线') ??
        false;
    final userGroup = authorCell
        .querySelector('a[href*="grouppermission"]')
        ?.text
        .trim();
    final rankAlt =
        authorCell.querySelector('img[alt^="Rank:"]')?.attributes['alt'] ?? '';
    final rankLevel = int.tryParse(
      _rankPattern.firstMatch(rankAlt)?.group(1) ?? '',
    );

    int? postCount;
    int? digestCount;
    int? credits;
    int? readAccess;
    double? onlineHours;
    DateTime? registeredAt;
    DateTime? lastVisitAt;

    for (final dl in authorCell.querySelectorAll('dl')) {
      final children = dl.children;
      for (var i = 0; i + 1 < children.length; i++) {
        if (children[i].localName != 'dt' ||
            children[i + 1].localName != 'dd') {
          continue;
        }
        final key = children[i].text.trim();
        final value = children[i + 1].text
            .replaceAll('\u00A0', ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        switch (key) {
          case '帖子':
            postCount = int.tryParse(
              _digitsPattern.firstMatch(value)?.group(1) ?? '',
            );
          case '精华':
            digestCount = int.tryParse(
              _digitsPattern.firstMatch(value)?.group(1) ?? '',
            );
          case '积分':
            credits = int.tryParse(
              RegExp(r'-?\d+').firstMatch(value)?.group(0) ?? '',
            );
          case '阅读权限':
            readAccess = int.tryParse(
              _digitsPattern.firstMatch(value)?.group(1) ?? '',
            );
          case '在线时间':
            onlineHours = double.tryParse(
              _doublePattern.firstMatch(value)?.group(0) ?? '',
            );
          case '注册时间':
            registeredAt = DiscuzDates.tryParseDateOnly(value);
          case '最后登录':
            lastVisitAt =
                DiscuzDates.tryParseDateTime(value) ??
                DiscuzDates.tryParseDateOnly(value);
        }
      }
    }

    return AuthorPreview(
      userId: authorId,
      username: authorName,
      userGroup: (userGroup != null && userGroup.isNotEmpty) ? userGroup : null,
      rankLevel: rankLevel,
      isOnline: isOnline,
      postCount: postCount,
      digestCount: digestCount,
      credits: credits,
      readAccess: readAccess,
      onlineHours: onlineHours,
      registeredAt: registeredAt,
      lastVisitAt: lastVisitAt,
    );
  }
}
