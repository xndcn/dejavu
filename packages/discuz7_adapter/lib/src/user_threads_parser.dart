import 'package:forum_core/forum_core.dart';
import 'package:html/dom.dart' as dom;

import 'dates.dart';

/// Parses 4D4Y Discuz! 7.2 `search.php?srchuid=...` results into [UserThreadsPage].
abstract final class DiscuzUserThreadsParser {
  static final RegExp _tidPattern = RegExp(r'[?&]tid=(\d+)');
  static final RegExp _fidPattern = RegExp(r'[?&]fid=(\d+)');
  static final RegExp _uidPattern = RegExp(r'[?&]uid=(\d+)');
  static final RegExp _pagePattern = RegExp(r'[?&]page=(\d+)');
  static final RegExp _digitsPattern = RegExp(r'(\d+)');

  static UserThreadsPage parse(
    dom.Document document, {
    required String userId,
    Set<String> buySellBoardIds = const <String>{'6', '63'},
  }) {
    final searchList = document.querySelector('div.searchlist');
    if (searchList == null) {
      return UserThreadsPage(
        userId: userId,
        page: 1,
        totalPages: 1,
        totalCount: 0,
        items: const <UserThreadItem>[],
      );
    }

    final headingText =
        searchList.querySelector('div.itemtitle h1')?.text ?? '';
    final totalCount =
        int.tryParse(_digitsPattern.firstMatch(headingText)?.group(1) ?? '') ??
        0;

    final items = <UserThreadItem>[];
    for (final row in searchList.querySelectorAll('table.datatable tbody tr')) {
      final subjectCell = row.querySelector('th.subject');
      if (subjectCell == null) continue;
      final titleLink = subjectCell.querySelector('a[href*="viewthread.php"]');
      if (titleLink == null) continue;

      final tid = _tidPattern
          .firstMatch(titleLink.attributes['href'] ?? '')
          ?.group(1);
      if (tid == null || tid.isEmpty) continue;
      final title = titleLink.text.trim();
      if (title.isEmpty) continue;

      final isDigest = subjectCell.querySelector('img[alt*="精华"]') != null;
      final hasImage =
          subjectCell.querySelector(
            'img[alt="图片附件"], img[src*="image_s.gif"]',
          ) !=
          null;

      final forumLink = row.querySelector('td.forum a[href*="forumdisplay"]');
      final boardId =
          _fidPattern
              .firstMatch(forumLink?.attributes['href'] ?? '')
              ?.group(1) ??
          '';
      final boardName =
          forumLink?.text.trim() ??
          row.querySelector('td.forum')?.text.trim() ??
          '';

      final authorCell = row.querySelector('td.author');
      final authorLink = authorCell?.querySelector('cite a');
      final authorName = authorLink?.text.trim() ?? '';
      final authorId =
          _uidPattern
              .firstMatch(authorLink?.attributes['href'] ?? '')
              ?.group(1) ??
          userId;
      final createdRaw = authorCell?.querySelector('em')?.text.trim() ?? '';
      final createdDate =
          DiscuzDates.tryParseDateOnly(createdRaw) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

      final numsCell = row.querySelector('td.nums');
      final replyCount =
          int.tryParse(numsCell?.querySelector('strong')?.text.trim() ?? '') ??
          0;
      final viewCount =
          int.tryParse(numsCell?.querySelector('em')?.text.trim() ?? '') ?? 0;

      final lastPostCell = row.querySelector('td.lastpost');
      final lastPosterName =
          lastPostCell?.querySelector('cite a')?.text.trim() ??
          lastPostCell?.querySelector('cite')?.text.trim() ??
          '';
      final lastPostRaw = lastPostCell?.querySelector('em')?.text.trim() ?? '';
      final lastPostAt =
          DiscuzDates.tryParseDateTime(lastPostRaw) ??
          DiscuzDates.tryParseDateOnly(lastPostRaw) ??
          createdDate;

      final tradeSignal = buySellBoardIds.contains(boardId)
          ? TradeSignalExtractor.extract(title)
          : null;

      items.add(
        UserThreadItem(
          threadId: tid,
          title: title,
          boardId: boardId,
          boardName: boardName,
          authorId: authorId,
          authorName: authorName,
          createdDate: createdDate,
          replyCount: replyCount,
          viewCount: viewCount,
          lastPostAt: lastPostAt,
          lastPosterName: lastPosterName,
          isDigest: isDigest,
          hasImage: hasImage,
          hasAttachment:
              subjectCell.querySelector(
                'img[src*="attachicons/common.gif"]:not([alt="图片附件"]), '
                'img.attach[alt="附件"]:not([src*="image_s.gif"])',
              ) !=
              null,
          tradeSignal: tradeSignal,
        ),
      );
    }

    final pagination = _parsePagination(searchList);

    return UserThreadsPage(
      userId: userId,
      page: pagination.current,
      totalPages: pagination.total,
      totalCount: totalCount > 0 ? totalCount : items.length,
      items: items,
      nextPagePath: pagination.nextHref,
    );
  }

  static ({int current, int total, String? nextHref}) _parsePagination(
    dom.Element scope,
  ) {
    final pagesDiv = scope.querySelector('div.pages');
    if (pagesDiv == null) {
      return (current: 1, total: 1, nextHref: null);
    }
    final current =
        int.tryParse(pagesDiv.querySelector('strong')?.text.trim() ?? '') ?? 1;
    var maxPage = current;
    String? nextHref;
    for (final anchor in pagesDiv.querySelectorAll('a')) {
      final href = anchor.attributes['href']?.trim() ?? '';
      final hrefPage = int.tryParse(
        _pagePattern.firstMatch(href)?.group(1) ?? '',
      );
      if (hrefPage != null && hrefPage > maxPage) maxPage = hrefPage;
      final textPage = int.tryParse(
        _digitsPattern.firstMatch(anchor.text.trim())?.group(1) ?? '',
      );
      if (textPage != null && textPage > maxPage) maxPage = textPage;
      if (anchor.classes.contains('next') && href.isNotEmpty) {
        nextHref = href;
      }
    }
    return (current: current, total: maxPage, nextHref: nextHref);
  }
}
