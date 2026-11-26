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
          rawHtml: rawHtmlBuffer.toString(),
          contentHash: contentHash,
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
}
