import 'package:forum_core/forum_core.dart';
import 'package:html/dom.dart' as dom;

import 'dates.dart';

/// Parses `forumdisplay.php` HTML into [ThreadListPage].
abstract final class DiscuzThreadListParser {
  static final RegExp _fidPattern = RegExp(r'[?&]fid=(\d+)');
  static final RegExp _tidPattern = RegExp(r'(?:normal|stick)thread_(\d+)');
  static final RegExp _uidPattern = RegExp(r'[?&]uid=(\d+)');
  static final RegExp _pageNumPattern = RegExp(r'[?&]page=(\d+)');
  static final RegExp _digitsPattern = RegExp(r'(\d+)');
  static final RegExp _titleColorPattern = RegExp(
    r'(?:^|;)\s*color:\s*#([0-9a-f]{6})\b',
    caseSensitive: false,
  );

  static ThreadListPage parse(
    dom.Document document, {
    required String boardId,
    required int requestedPage,
    required ThreadListMode mode,
    bool isBuySellSection = false,
  }) {
    final subforums = _parseSubforums(document, boardId);
    final pagination = _parsePagination(document, requestedPage);

    final threads = <ThreadSummary>[];
    final tbodies = document.querySelectorAll('tbody');
    final hasSeparator = tbodies.any(_isSectionSeparator);
    var passedSeparator = !hasSeparator;

    for (final tbody in tbodies) {
      if (_isSectionSeparator(tbody)) {
        passedSeparator = true;
        continue;
      }
      final id = tbody.id;
      final tidMatch = _tidPattern.firstMatch(id);
      if (tidMatch == null) continue;
      final tid = tidMatch.group(1)!;

      final subjectCell = tbody.querySelector('th.subject');
      if (subjectCell == null) continue;

      final titleLink =
          subjectCell.querySelector('span[id^="thread_"] a') ??
          subjectCell.querySelector('a[href*="viewthread.php"]');
      final title = titleLink?.text.trim() ?? '';
      if (title.isEmpty) continue;

      final typeLink = subjectCell.querySelector('em a[href*="typeid="]');
      final typeLabel = _nonEmptyOrNull(typeLink?.text.trim());

      final hasImage =
          subjectCell.querySelector('img.attach[alt="图片附件"]') != null ||
          subjectCell.querySelector('img[src*="image_s.gif"]') != null;
      final isDigest =
          subjectCell.querySelector('img[alt^="精华"]') != null ||
          subjectCell.querySelector('img[src*="digest_"]') != null;

      final isSticky =
          id.startsWith('stickthread_') || (!passedSeparator && hasSeparator);

      final authorCell = tbody.querySelector('td.author');
      final authorLink = authorCell?.querySelector('cite a');
      final authorName = authorLink?.text.trim() ?? '匿名';
      final authorId =
          _uidPattern
              .firstMatch(authorLink?.attributes['href'] ?? '')
              ?.group(1) ??
          '0';
      final createdText = authorCell?.querySelector('em')?.text.trim() ?? '';
      final createdDate =
          DiscuzDates.tryParseDateOnly(createdText) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

      final numsCell = tbody.querySelector('td.nums');
      final replyCount = _parseInt(numsCell?.querySelector('strong')?.text);
      final viewCount = _parseInt(numsCell?.querySelector('em')?.text);

      final lastPostCell = tbody.querySelector('td.lastpost');
      final lastPosterName =
          lastPostCell?.querySelector('cite a')?.text.trim() ??
          lastPostCell?.querySelector('cite')?.text.trim() ??
          authorName;
      final lastPostText =
          lastPostCell?.querySelector('em a')?.text.trim() ??
          lastPostCell?.querySelector('em')?.text.trim() ??
          '';
      final lastPostAt =
          DiscuzDates.tryParseDateTime(lastPostText) ?? createdDate;

      final tradeSignal = isBuySellSection
          ? TradeSignalExtractor.extract(title)
          : null;

      threads.add(
        ThreadSummary(
          id: tid,
          boardId: boardId,
          title: title,
          typeLabel: typeLabel,
          authorName: authorName,
          authorId: authorId,
          createdDate: createdDate,
          replyCount: replyCount,
          viewCount: viewCount,
          lastPostAt: lastPostAt,
          lastPosterName: lastPosterName,
          isSticky: isSticky,
          hasImage: hasImage,
          hasAttachment:
              subjectCell.querySelector(
                'img[src*="attachicons/common.gif"]:not([alt="图片附件"]), '
                'img.attach[alt="附件"]:not([src*="image_s.gif"])',
              ) !=
              null,
          isDigest: isDigest,
          isRated: subjectCell.querySelector('img[src*="/agree.gif"]') != null,
          titleStyle: _parseTitleStyle(titleLink?.attributes['style']),
          tradeSignal: tradeSignal,
        ),
      );
    }

    return ThreadListPage(
      boardId: boardId,
      page: pagination.current,
      totalPages: pagination.total,
      threads: threads,
      subforums: subforums,
      mode: mode,
    );
  }

  static bool _isSectionSeparator(dom.Element tbody) {
    final text = tbody.text.trim();
    return tbody.id == 'separatorline' ||
        text == '版块主题' ||
        (tbody.classes.contains('separation') && text.contains('版块主题'));
  }

  static ThreadTitleStyle? _parseTitleStyle(String? css) {
    if (css == null) return null;
    final color = _titleColorPattern.firstMatch(css)?.group(1);
    final style = ThreadTitleStyle(
      color: color == null ? null : int.parse(color, radix: 16),
      bold: css.contains(RegExp(r'font-weight:\s*bold')),
      italic: css.contains(RegExp(r'font-style:\s*italic')),
      underline: css.contains(RegExp(r'text-decoration:\s*underline')),
    );
    return style == const ThreadTitleStyle() ? null : style;
  }

  static List<Board> _parseSubforums(dom.Document document, String parentId) {
    final subforums = <Board>[];
    final seen = <String>{};
    for (final anchor in document.querySelectorAll(
      '#subforum h2 a[href*="forumdisplay.php"]',
    )) {
      final fid = _fidPattern
          .firstMatch(anchor.attributes['href'] ?? '')
          ?.group(1);
      final name = anchor.text.trim();
      if (fid == null || name.isEmpty || !seen.add(fid)) continue;
      subforums.add(
        Board(id: fid, name: name, isSubforum: true, parentId: parentId),
      );
    }
    return subforums;
  }

  static ({int current, int total}) _parsePagination(
    dom.Document document,
    int fallbackPage,
  ) {
    final pagesDiv = document.querySelector('div.pages');
    if (pagesDiv == null) {
      return (current: fallbackPage, total: fallbackPage);
    }
    final currentText = pagesDiv.querySelector('strong')?.text.trim() ?? '';
    final current = int.tryParse(currentText) ?? fallbackPage;
    var maxPage = current;
    for (final anchor in pagesDiv.querySelectorAll('a')) {
      final hrefMatch = _pageNumPattern.firstMatch(
        anchor.attributes['href'] ?? '',
      );
      if (hrefMatch != null) {
        final p = int.tryParse(hrefMatch.group(1)!);
        if (p != null && p > maxPage) maxPage = p;
      }
      final digits = _digitsPattern.firstMatch(anchor.text.trim())?.group(1);
      if (digits != null) {
        final p = int.tryParse(digits);
        if (p != null && p > maxPage) maxPage = p;
      }
    }
    return (current: current, total: maxPage);
  }

  static int _parseInt(String? raw) {
    if (raw == null) return 0;
    final clean = raw.replaceAll(RegExp(r'[^0-9]'), '');
    return int.tryParse(clean) ?? 0;
  }

  static String? _nonEmptyOrNull(String? value) =>
      (value == null || value.isEmpty) ? null : value;
}
