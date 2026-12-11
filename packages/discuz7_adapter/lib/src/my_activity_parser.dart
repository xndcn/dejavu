import 'package:forum_core/forum_core.dart';
import 'package:html/dom.dart' as dom;

import 'dates.dart';

/// Parses 4D4Y Discuz! 7.2 `my.php?item=threads` and `my.php?item=posts` pages.
abstract final class DiscuzMyActivityParser {
  static final RegExp _tidPattern = RegExp(r'[?&]tid=(\d+)');
  static final RegExp _ptidPattern = RegExp(r'[?&]ptid=(\d+)');
  static final RegExp _pidPattern = RegExp(r'[?&]pid=(\d+)');
  static final RegExp _fidPattern = RegExp(r'[?&]fid=(\d+)');
  static final RegExp _pagePattern = RegExp(r'[?&]page=(\d+)');

  /// Parses `my.php?item=threads` into a [MyThreadsPage].
  static MyThreadsPage parseThreads(
    dom.Document document, {
    int requestedPage = 1,
  }) {
    final table = document.querySelector('table.datatable');
    if (table == null) {
      return MyThreadsPage(
        items: const <MyThreadEntry>[],
        page: requestedPage < 1 ? 1 : requestedPage,
        totalPages: requestedPage < 1 ? 1 : requestedPage,
      );
    }

    final items = <MyThreadEntry>[];
    final rows = table.querySelectorAll('tbody tr');
    for (final row in rows) {
      if (row.querySelector('p.nodata') != null) continue;
      final subjectCell = row.querySelector('th');
      if (subjectCell == null) continue;
      final titleLink = subjectCell.querySelector('a[href*="viewthread.php"]');
      final folderLink = row.querySelector(
        'td.folder a[href*="viewthread.php"]',
      );
      final href =
          titleLink?.attributes['href'] ?? folderLink?.attributes['href'] ?? '';
      final tid = _tidPattern.firstMatch(href)?.group(1);
      if (tid == null || tid.isEmpty) continue;

      final title = (titleLink?.text ?? subjectCell.text)
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (title.isEmpty) continue;

      final forumLink = row.querySelector('td.forum a[href*="forumdisplay"]');
      final boardId =
          _fidPattern
              .firstMatch(forumLink?.attributes['href'] ?? '')
              ?.group(1) ??
          '';
      final boardName =
          (forumLink?.text ?? row.querySelector('td.forum')?.text ?? '')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();

      final statusRaw = row.querySelector('td.nums')?.text.trim() ?? '';
      final status = MyActivityStatus.parse(statusRaw);
      final statusLabel = statusRaw.isNotEmpty
          ? statusRaw
          : status.displayLabel;

      final folderImgSrc =
          row.querySelector('td.folder img')?.attributes['src'] ?? '';
      final isLocked =
          folderImgSrc.contains('folder_lock') ||
          status == MyActivityStatus.closed;

      final lastPostCell = row.querySelector('td.lastpost');
      final lastPosterName =
          (lastPostCell?.querySelector('cite a')?.text ??
                  lastPostCell?.querySelector('cite')?.text ??
                  '')
              .trim();
      final lastPostRaw =
          (lastPostCell?.querySelector('em a')?.text ??
                  lastPostCell?.querySelector('em')?.text ??
                  '')
              .trim();
      // Never fabricate timestamps when missing or unparseable.
      final lastPostAt = lastPostRaw.isEmpty
          ? null
          : (DiscuzDates.tryParseDateTime(lastPostRaw) ??
                DiscuzDates.tryParseDateOnly(lastPostRaw));

      items.add(
        MyThreadEntry(
          threadId: tid,
          title: title,
          boardId: boardId,
          boardName: boardName,
          status: status,
          statusLabel: statusLabel,
          lastPosterName: lastPosterName,
          lastPostAt: lastPostAt,
          isLocked: isLocked,
        ),
      );
    }

    final paging = _parsePagination(document, requestedPage: requestedPage);
    return MyThreadsPage(
      items: items,
      page: paging.page,
      totalPages: paging.totalPages,
      nextPagePath: paging.nextPagePath,
    );
  }

  /// Parses `my.php?item=posts` into a [MyPostsPage].
  ///
  /// Discuz! 7.2 renders each reply as a pair of consecutive `<tr>` elements:
  /// row 1 has the thread link (`redirect.php?goto=findpost&pid=...&ptid=...`),
  /// forum, status, and post timestamp; row 2 has `<th colspan="4" class="lighttxt">`
  /// containing the server-truncated excerpt.
  static MyPostsPage parsePosts(
    dom.Document document, {
    int requestedPage = 1,
  }) {
    final table = document.querySelector('table.datatable');
    if (table == null) {
      return MyPostsPage(
        items: const <MyPostEntry>[],
        page: requestedPage < 1 ? 1 : requestedPage,
        totalPages: requestedPage < 1 ? 1 : requestedPage,
      );
    }

    final items = <MyPostEntry>[];
    final rows = table.querySelectorAll('tbody tr');
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      if (row.querySelector('p.nodata') != null) continue;

      final subjectCell = row.querySelector('th:not(.lighttxt)');
      if (subjectCell == null) continue;
      final postLink =
          subjectCell.querySelector('a[href*="findpost"], a[href*="pid="]') ??
          row.querySelector(
            'td.folder a[href*="findpost"], td.folder a[href*="pid="]',
          );
      if (postLink == null) continue;

      final href = (postLink.attributes['href'] ?? '').replaceAll('&amp;', '&');
      final pid = _pidPattern.firstMatch(href)?.group(1);
      final tid =
          _ptidPattern.firstMatch(href)?.group(1) ??
          _tidPattern.firstMatch(href)?.group(1);
      if (pid == null || pid.isEmpty || tid == null || tid.isEmpty) continue;

      final threadTitle = postLink.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (threadTitle.isEmpty) continue;

      final forumLink = row.querySelector('td.forum a[href*="forumdisplay"]');
      final boardId =
          _fidPattern
              .firstMatch(forumLink?.attributes['href'] ?? '')
              ?.group(1) ??
          '';
      final boardName =
          (forumLink?.text ?? row.querySelector('td.forum')?.text ?? '')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();

      final statusRaw = row.querySelector('td.nums')?.text.trim() ?? '';
      final status = MyActivityStatus.parse(statusRaw);
      final statusLabel = statusRaw.isNotEmpty
          ? statusRaw
          : status.displayLabel;

      final folderImgSrc =
          row.querySelector('td.folder img')?.attributes['src'] ?? '';
      final isLocked =
          folderImgSrc.contains('folder_lock') ||
          status == MyActivityStatus.closed;

      final postedAtRaw = (row.querySelector('td.lastpost em')?.text ?? '')
          .trim();
      final postedAt = postedAtRaw.isEmpty
          ? null
          : (DiscuzDates.tryParseDateTime(postedAtRaw) ??
                DiscuzDates.tryParseDateOnly(postedAtRaw));

      // Pair with immediately following excerpt row if present.
      var excerpt = '';
      if (i + 1 < rows.length) {
        final nextExcerptCell = rows[i + 1].querySelector('th.lighttxt');
        if (nextExcerptCell != null) {
          excerpt = nextExcerptCell.text
              .replaceAll('\r\n', '\n')
              .replaceAll('\r', '\n')
              .trim();
          i++;
        }
      }

      items.add(
        MyPostEntry(
          postId: pid,
          threadId: tid,
          threadTitle: threadTitle,
          boardId: boardId,
          boardName: boardName,
          excerpt: excerpt,
          status: status,
          statusLabel: statusLabel,
          postedAt: postedAt,
          isLocked: isLocked,
        ),
      );
    }

    final paging = _parsePagination(document, requestedPage: requestedPage);
    return MyPostsPage(
      items: items,
      page: paging.page,
      totalPages: paging.totalPages,
      nextPagePath: paging.nextPagePath,
    );
  }

  static ({int page, int totalPages, String? nextPagePath}) _parsePagination(
    dom.Document document, {
    required int requestedPage,
  }) {
    var currentPage = requestedPage < 1 ? 1 : requestedPage;
    var totalPages = currentPage;
    String? nextPagePath;

    final pagesDiv = document.querySelector('div.pages');
    if (pagesDiv != null) {
      final strongPage = int.tryParse(
        pagesDiv.querySelector('strong')?.text.trim() ?? '',
      );
      if (strongPage != null && strongPage >= 1) {
        currentPage = strongPage;
        if (currentPage > totalPages) totalPages = currentPage;
      }
      for (final anchor in pagesDiv.querySelectorAll('a')) {
        final anchorHref = anchor.attributes['href']?.trim() ?? '';
        if (anchorHref.isEmpty) continue;
        final normalizedHref = anchorHref.replaceAll('&amp;', '&');
        if (anchor.classes.contains('next') && nextPagePath == null) {
          nextPagePath = normalizedHref;
        }
        final pageFromHref = int.tryParse(
          _pagePattern.firstMatch(normalizedHref)?.group(1) ?? '',
        );
        if (pageFromHref != null && pageFromHref > totalPages) {
          totalPages = pageFromHref;
        }
        final pageFromText = int.tryParse(
          anchor.text.replaceAll(RegExp(r'[^0-9]'), ''),
        );
        if (pageFromText != null && pageFromText > totalPages) {
          totalPages = pageFromText;
        }
      }
    }
    return (
      page: currentPage,
      totalPages: totalPages,
      nextPagePath: nextPagePath,
    );
  }
}
