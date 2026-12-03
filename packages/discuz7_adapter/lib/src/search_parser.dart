import 'package:forum_core/forum_core.dart';
import 'package:html/dom.dart' as dom;

import 'dates.dart';

/// Parses 4D4Y Discuz! 7.2 `search.php` keyword search responses into [ForumSearchPage].
///
/// Recognizes Discuz! 7.2 rate-limit cooldown notices (throwing [RateLimitedException]
/// with `retryAfter`) and empty-result notices (returning an empty [ForumSearchPage]).
abstract final class DiscuzSearchParser {
  static final RegExp _tidPattern = RegExp(r'[?&]tid=(\d+)');
  static final RegExp _fidPattern = RegExp(r'[?&]fid=(\d+)');
  static final RegExp _uidPattern = RegExp(r'[?&]uid=(\d+)');
  static final RegExp _digitsPattern = RegExp(r'(\d+)');
  static final RegExp _cooldownSecondsPattern = RegExp(r'(\d+)\s*秒(?:内|后|钟)');
  static final RegExp _cooldownHintPattern = RegExp(
    r'(?:秒内只能进行一次搜索|两次搜索(?:时间)?间隔|搜索(?:频率)?(?:过快|过于频繁)|稍后再(?:试|搜索))',
  );
  static final RegExp _emptyResultPattern = RegExp(
    r'(?:没有找到(?:匹配|相关|符合)|抱歉，没有找到|对不起，没有找到)',
  );
  static final RegExp _formhashInputPattern = RegExp(
    r'name=["\x27]?formhash["\x27]?\s+value=["\x27]?([0-9a-fA-F]{8})["\x27]?',
    caseSensitive: false,
  );
  static final RegExp _formhashQueryPattern = RegExp(
    r'formhash=([0-9a-fA-F]{8})',
    caseSensitive: false,
  );
  static final RegExp _metaRefreshSearchPattern = RegExp(
    r'url=([^"\x27>\s;]+search\.php[^"\x27>\s;]*|search\.php[^"\x27>\s;]*)',
    caseSensitive: false,
  );

  /// Extracts a Discuz! 7.2 `formhash` token from any HTML document if present.
  static String? extractFormhash(String html) {
    final inputMatch = _formhashInputPattern.firstMatch(html);
    if (inputMatch != null) return inputMatch.group(1);
    return _formhashQueryPattern.firstMatch(html)?.group(1);
  }

  /// Extracts an intermediate `search.php?searchid=...` redirect target when
  /// Discuz! 7.2 responds with an HTML meta-refresh or script redirect page.
  static String? extractRefreshTarget(dom.Document document) {
    for (final meta in document.querySelectorAll('meta[http-equiv]')) {
      final eq = (meta.attributes['http-equiv'] ?? '').toLowerCase();
      if (eq != 'refresh') continue;
      final content = meta.attributes['content'] ?? '';
      final match = _metaRefreshSearchPattern.firstMatch(content);
      if (match != null) {
        return match.group(1)?.replaceAll('&amp;', '&').trim();
      }
    }
    final link = document.querySelector(
      'div.alert_right a[href*="search.php?searchid="], '
      'div.showmessage a[href*="search.php?searchid="], '
      '#messagetext a[href*="search.php?searchid="]',
    );
    final href = link?.attributes['href']?.trim();
    if (href != null && href.isNotEmpty) {
      return href.replaceAll('&amp;', '&');
    }
    return null;
  }

  /// Inspects a parsed search response [document] for cooldown/empty alerts or
  /// `div.searchlist` thread rows.
  static ForumSearchPage parse(
    dom.Document document, {
    Set<String> buySellBoardIds = const <String>{},
  }) {
    final alertText = _extractAlertText(document);
    if (alertText != null && alertText.isNotEmpty) {
      if (_cooldownHintPattern.hasMatch(alertText)) {
        final secs =
            int.tryParse(
              _cooldownSecondsPattern.firstMatch(alertText)?.group(1) ?? '',
            ) ??
            30;
        final clampedSecs = secs.clamp(1, 300);
        throw RateLimitedException(
          '论坛搜索冷却中（$clampedSecs 秒内只能搜索一次），请稍后重试',
          Duration(seconds: clampedSecs),
        );
      }
      if (_emptyResultPattern.hasMatch(alertText)) {
        return const ForumSearchPage(items: <ThreadSummary>[], totalCount: 0);
      }
    }

    final searchList = document.querySelector('div.searchlist');
    if (searchList == null) {
      return const ForumSearchPage(items: <ThreadSummary>[], totalCount: 0);
    }

    final headingText =
        searchList.querySelector('div.itemtitle h1')?.text ?? '';
    final totalCount =
        int.tryParse(_digitsPattern.firstMatch(headingText)?.group(1) ?? '') ??
        0;

    final items = <ThreadSummary>[];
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
      final hasAttachment =
          subjectCell.querySelector(
            'img[src*="attachicons/common.gif"]:not([alt="图片附件"]), '
            'img.attach[alt="附件"]:not([src*="image_s.gif"])',
          ) !=
          null;

      final forumLink = row.querySelector('td.forum a[href*="forumdisplay"]');
      final boardId =
          _fidPattern
              .firstMatch(forumLink?.attributes['href'] ?? '')
              ?.group(1) ??
          '';

      final authorCell = row.querySelector('td.author');
      final authorLink = authorCell?.querySelector('cite a');
      final authorName =
          authorLink?.text.trim() ??
          authorCell?.querySelector('cite')?.text.trim() ??
          '';
      final authorId =
          _uidPattern
              .firstMatch(authorLink?.attributes['href'] ?? '')
              ?.group(1) ??
          '0';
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
        ThreadSummary(
          id: tid,
          boardId: boardId,
          title: title,
          authorName: authorName,
          authorId: authorId,
          createdDate: createdDate,
          replyCount: replyCount,
          viewCount: viewCount,
          lastPostAt: lastPostAt,
          lastPosterName: lastPosterName,
          isDigest: isDigest,
          hasImage: hasImage,
          hasAttachment: hasAttachment,
          tradeSignal: tradeSignal,
        ),
      );
    }

    String? nextHref;
    final pagesDiv = searchList.querySelector('div.pages');
    if (pagesDiv != null) {
      final nextAnchor = pagesDiv.querySelector('a.next');
      final href = nextAnchor?.attributes['href']?.trim();
      if (href != null && href.isNotEmpty) {
        nextHref = href.replaceAll('&amp;', '&');
      }
    }

    return ForumSearchPage(
      items: List<ThreadSummary>.unmodifiable(items),
      totalCount: totalCount > 0 ? totalCount : items.length,
      nextPagePath: nextHref,
    );
  }

  static String? _extractAlertText(dom.Document document) {
    final alert = document.querySelector(
      'div.alert_error, div.alert_info, #messagetext, .showmessage',
    );
    final text = alert?.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text == null || text.isEmpty) return null;
    return text;
  }
}
