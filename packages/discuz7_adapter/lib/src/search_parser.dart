import 'package:forum_core/forum_core.dart';
import 'package:html/dom.dart' as dom;

import 'dates.dart';

/// Parses 4D4Y Discuz! 7.2 `search.php` keyword search responses into [ForumSearchPage].
///
/// Recognizes Discuz! 7.2 rate-limit cooldown notices (throwing [RateLimitedException]
/// with `retryAfter`) and empty-result notices (returning an empty [ForumSearchPage]).
abstract final class DiscuzSearchParser {
  static final RegExp _tidPattern = RegExp(r'[?&]tid=(\d+)');
  static final RegExp _pidPattern = RegExp(r'[?&]pid=(\d+)');
  static final RegExp _pagePattern = RegExp(r'[?&]page=(\d+)');
  static final RegExp _fidPattern = RegExp(r'[?&]fid=(\d+)');
  static final RegExp _uidPattern = RegExp(r'[?&]uid=(\d+)');
  static final RegExp _digitsPattern = RegExp(r'(\d+)');
  static final RegExp _totalCountPattern = RegExp(r'相关主题\s*(\d+)\s*个');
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
  static final RegExp _viewsCountPattern = RegExp(r'查看[:：]\s*(\d+)');
  static final RegExp _repliesCountPattern = RegExp(r'回复[:：]\s*(\d+)');
  static final RegExp _lastPostPattern = RegExp(
    r'最后发表[:：]\s*(\d{4}-\d{1,2}-\d{1,2}(?:\s+\d{1,2}:\d{2})?)',
  );

  /// Extracts a Discuz! 7.2 `formhash` token from any HTML document if present.
  static String? extractFormhash(String html) {
    final inputMatch = _formhashInputPattern.firstMatch(html);
    if (inputMatch != null) return inputMatch.group(1);
    return _formhashQueryPattern.firstMatch(html)?.group(1);
  }

  /// Parses `viewthread.php?tid=3480056&page=1#pid75011133` from a
  /// `gotopost.php?pid=...` redirect `Location` header or final URI.
  static ({String threadId, int? page})? parsePostLocation(String location) {
    final tid = _tidPattern.firstMatch(location)?.group(1);
    if (tid == null || tid.isEmpty) return null;
    final page = int.tryParse(
      _pagePattern.firstMatch(location)?.group(1) ?? '',
    );
    return (threadId: tid, page: page);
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

  /// Inspects a parsed search response [document] for cooldown/empty alerts,
  /// `div.sp_list` full-text post cards, or `div.searchlist` thread rows.
  static ForumSearchPage parse(
    dom.Document document, {
    Set<String> buySellBoardIds = const <String>{},
    ForumSearchType searchType = ForumSearchType.title,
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
        return ForumSearchPage(
          items: const <ThreadSummary>[],
          totalCount: 0,
          searchType: searchType,
        );
      }
    }

    final searchList = document.querySelector('div.searchlist');
    if (searchList == null) {
      return ForumSearchPage(
        items: const <ThreadSummary>[],
        totalCount: 0,
        searchType: searchType,
      );
    }

    final headingText =
        searchList.querySelector('div.itemtitle h1')?.text ?? '';
    final totalCount =
        int.tryParse(
          _totalCountPattern.firstMatch(headingText)?.group(1) ?? '',
        ) ??
        int.tryParse(_digitsPattern.firstMatch(headingText)?.group(1) ?? '') ??
        0;

    String? nextHref;
    final pagesDiv = searchList.querySelector('div.pages');
    if (pagesDiv != null) {
      final nextAnchor = pagesDiv.querySelector('a.next');
      final href = nextAnchor?.attributes['href']?.trim();
      if (href != null && href.isNotEmpty) {
        nextHref = href.replaceAll('&amp;', '&');
      }
    }

    // 1. Full-text search (`srchtype=fulltext`) renders `div.sp_list` post cards.
    final spLists = searchList.querySelectorAll('div.sp_list');
    if (spLists.isNotEmpty) {
      final postHits = <ForumSearchPostHit>[];
      for (final card in spLists) {
        final titleLink = card.querySelector(
          'div.sp_title a[href*="gotopost.php"], div.sp_title a[href*="viewthread.php"]',
        );
        if (titleLink == null) continue;
        final href = titleLink.attributes['href'] ?? '';
        final pid = _pidPattern.firstMatch(href)?.group(1);
        final tid = _tidPattern.firstMatch(href)?.group(1);
        if ((pid == null || pid.isEmpty) && (tid == null || tid.isEmpty)) {
          continue;
        }
        final title = titleLink.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (title.isEmpty) continue;

        final snippet =
            card
                .querySelector('div.sp_content')
                ?.text
                .replaceAll(RegExp(r'\s+'), ' ')
                .trim() ??
            '';

        final metaDiv = card.querySelector('div.sp_theard');
        final forumLink = metaDiv?.querySelector('a[href*="forumdisplay"]');
        final boardId =
            _fidPattern
                .firstMatch(forumLink?.attributes['href'] ?? '')
                ?.group(1) ??
            '';
        final boardName = forumLink?.text.trim() ?? '';

        final authorLink = metaDiv?.querySelector('a[href*="space.php"]');
        final authorName = authorLink?.text.trim() ?? '';
        final authorId =
            _uidPattern
                .firstMatch(authorLink?.attributes['href'] ?? '')
                ?.group(1) ??
            '0';

        final metaText = metaDiv?.text ?? '';
        final viewCount =
            int.tryParse(
              _viewsCountPattern.firstMatch(metaText)?.group(1) ?? '',
            ) ??
            0;
        final replyCount =
            int.tryParse(
              _repliesCountPattern.firstMatch(metaText)?.group(1) ?? '',
            ) ??
            0;
        final lastPostRaw =
            _lastPostPattern.firstMatch(metaText)?.group(1) ?? '';
        final lastPostAt =
            DiscuzDates.tryParseDateTime(lastPostRaw) ??
            DiscuzDates.tryParseDateOnly(lastPostRaw) ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

        final tradeSignal = buySellBoardIds.contains(boardId)
            ? TradeSignalExtractor.extract(title)
            : null;

        postHits.add(
          ForumSearchPostHit(
            postId: pid ?? tid!,
            threadId: tid,
            title: title,
            snippet: snippet,
            boardId: boardId,
            boardName: boardName,
            authorName: authorName,
            authorId: authorId,
            replyCount: replyCount,
            viewCount: viewCount,
            lastPostAt: lastPostAt,
            tradeSignal: tradeSignal,
          ),
        );
      }
      return ForumSearchPage(
        items: const <ThreadSummary>[],
        postHits: List<ForumSearchPostHit>.unmodifiable(postHits),
        searchType: ForumSearchType.fulltext,
        totalCount: totalCount > 0 ? totalCount : postHits.length,
        nextPagePath: nextHref,
      );
    }

    // 2. Title / author search renders `table.datatable tbody tr` thread rows.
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

    return ForumSearchPage(
      items: List<ThreadSummary>.unmodifiable(items),
      searchType: searchType,
      totalCount: items.isEmpty
          ? 0
          : (totalCount > 0 ? totalCount : items.length),
      nextPagePath: items.isEmpty ? null : nextHref,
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
