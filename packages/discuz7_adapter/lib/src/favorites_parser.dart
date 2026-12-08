import 'package:forum_core/forum_core.dart';
import 'package:html/dom.dart' as dom;

import 'dates.dart';

/// Parses 4D4Y Discuz! 7.2 `my.php?item=favorites&type=thread` responses and
/// favorite add/remove AJAX or HTML feedback pages.
abstract final class DiscuzFavoritesParser {
  static final RegExp _tidPattern = RegExp(r'[?&]tid=(\d+)');
  static final RegExp _fidPattern = RegExp(r'[?&]fid=(\d+)');
  static final RegExp _pagePattern = RegExp(r'[?&]page=(\d+)');
  static final RegExp _digitsPattern = RegExp(r'(\d+)');
  static final RegExp _cdataPattern = RegExp(
    r'<!\[CDATA\[(.*?)\]\]>',
    dotAll: true,
  );
  static final RegExp _htmlTagPattern = RegExp(r'<[^>]+>');

  static const _addSuccessHints = <String>[
    '成功收藏',
    '已经成功收藏',
    '此主题已成功添加到收藏夹',
    '您曾经收藏过这个主题',
    '已收藏',
  ];

  static const _removeSuccessHints = <String>[
    '已取消收藏',
    '取消收藏成功',
    '不再收藏',
    '收藏夹已成功更新',
    '已从收藏夹中移除',
    '成功删除',
    '没有收藏',
  ];

  static const _authHints = <String>[
    '您无权进行当前操作',
    '未登录',
    '请先登录',
    '您还未登录',
    '需要先登录',
    'logging.php?action=login',
  ];

  static const _formhashInvalidHints = <String>[
    '您的请求来路不正确',
    '表单验证失败',
    '无法提交',
    '来路不正确或表单验证串不符',
  ];

  /// Parses the logged-in `my.php?item=favorites&type=thread` HTML document.
  static FavoriteThreadsPage parseList(
    dom.Document document, {
    int requestedPage = 1,
  }) {
    final form =
        document.querySelector('form[action*="item=favorites"]') ??
        document.querySelector('form[action*="my.php"]');
    final table =
        form?.querySelector('table.datatable') ??
        document.querySelector('table.datatable');

    if (table == null) {
      return FavoriteThreadsPage(
        items: const <FavoriteThreadEntry>[],
        page: requestedPage,
        totalPages: requestedPage,
      );
    }

    final items = <FavoriteThreadEntry>[];
    for (final row in table.querySelectorAll('tr')) {
      final titleLink = row.querySelector('th a[href*="viewthread.php"]');
      if (titleLink == null) continue;

      final href = titleLink.attributes['href'] ?? '';
      final threadId = _tidPattern.firstMatch(href)?.group(1);
      if (threadId == null || threadId.isEmpty) continue;

      final title = titleLink.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (title.isEmpty) continue;

      final deleteCheckbox = row.querySelector('input[name="delete[]"]');
      final favId = deleteCheckbox?.attributes['value']?.trim();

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

      final numsText = row.querySelector('td.nums')?.text.trim() ?? '';
      final replyCount =
          int.tryParse(_digitsPattern.firstMatch(numsText)?.group(1) ?? '') ??
          0;

      final lastPostCell = row.querySelector('td.lastpost');
      final lastPosterRaw =
          (lastPostCell?.querySelector('cite a')?.text ??
                  lastPostCell?.querySelector('cite')?.text ??
                  '')
              .trim();
      final lastPoster = lastPosterRaw.isEmpty ? null : lastPosterRaw;

      final lastPostTimeRaw =
          (lastPostCell?.querySelector('em a')?.text ??
                  lastPostCell?.querySelector('em')?.text ??
                  '')
              .trim();
      // Never fabricate timestamps: leave null when missing or unparseable.
      final lastPostAt = lastPostTimeRaw.isEmpty
          ? null
          : (DiscuzDates.tryParseDateTime(lastPostTimeRaw) ??
                DiscuzDates.tryParseDateOnly(lastPostTimeRaw));

      items.add(
        FavoriteThreadEntry(
          threadId: threadId,
          favId: (favId == null || favId.isEmpty) ? null : favId,
          title: title,
          boardId: boardId,
          boardName: boardName,
          replyCount: replyCount,
          lastPostAt: lastPostAt,
          lastPoster: lastPoster,
        ),
      );
    }

    var currentPage = requestedPage < 1 ? 1 : requestedPage;
    var totalPages = currentPage;
    String? nextPagePath;

    final pagesDiv =
        form?.querySelector('div.pages') ?? document.querySelector('div.pages');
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
        final classes = anchor.classes;
        if (classes.contains('next') && nextPagePath == null) {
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

    return FavoriteThreadsPage(
      items: items,
      page: currentPage,
      totalPages: totalPages,
      nextPagePath: nextPagePath,
    );
  }

  /// Extracts normalized message text from either Discuz AJAX XML (`<root><![CDATA[...]]></root>`)
  /// or a regular HTML alert page.
  static String extractMutationMessage(String rawHtmlOrXml) {
    final cdata = _cdataPattern.firstMatch(rawHtmlOrXml)?.group(1);
    final source = cdata ?? rawHtmlOrXml;
    return source
        .replaceAll(_htmlTagPattern, ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Validates the raw response of `addThreadFavorite` (`my.php?item=favorites&tid=...&inajax=1`).
  ///
  /// Throws [AuthRequiredException], [ChallengeRequiredException], or [ParseException]
  /// when the server rejects the operation.
  static void verifyAddResponse(String rawHtmlOrXml) {
    _checkCommonMutationGuards(rawHtmlOrXml);
    final msg = extractMutationMessage(rawHtmlOrXml);
    for (final hint in _addSuccessHints) {
      if (msg.contains(hint) || rawHtmlOrXml.contains(hint)) {
        return;
      }
    }
    if (msg.contains('不存在') || msg.contains('已删除')) {
      throw ForbiddenException(msg.length > 100 ? msg.substring(0, 100) : msg);
    }
    throw ParseException(
      msg.isEmpty
          ? '收藏主题失败：未收到站点确认信息'
          : '收藏主题失败：${msg.length > 100 ? '${msg.substring(0, 100)}…' : msg}',
    );
  }

  /// Validates the raw response of `removeThreadFavorite`.
  ///
  /// Returns `true` when confirmed removed; returns `false` when `formhash`
  /// validation failed so callers can refresh `formhash` and retry once.
  static bool verifyRemoveResponse(
    String rawHtmlOrXml, {
    required String threadId,
  }) {
    _checkCommonMutationGuards(rawHtmlOrXml);
    final msg = extractMutationMessage(rawHtmlOrXml);
    for (final hint in _formhashInvalidHints) {
      if (msg.contains(hint) || rawHtmlOrXml.contains(hint)) {
        return false;
      }
    }
    for (final hint in _removeSuccessHints) {
      if (msg.contains(hint) || rawHtmlOrXml.contains(hint)) {
        return true;
      }
    }
    // POST to `my.php?item=favorites&type=thread` may redirect directly back to
    // the updated favorites list HTML where the deleted tid is no longer present.
    if (rawHtmlOrXml.contains('table') &&
        rawHtmlOrXml.contains('datatable') &&
        rawHtmlOrXml.contains('item=favorites')) {
      final stillPresent = rawHtmlOrXml.contains(
        'name="delete[]" value="$threadId"',
      );
      if (!stillPresent) {
        return true;
      }
    }
    throw ParseException(
      msg.isEmpty
          ? '取消收藏失败：未收到站点确认信息'
          : '取消收藏失败：${msg.length > 100 ? '${msg.substring(0, 100)}…' : msg}',
    );
  }

  static void _checkCommonMutationGuards(String rawHtmlOrXml) {
    for (final hint in _authHints) {
      if (rawHtmlOrXml.contains(hint)) {
        throw const AuthRequiredException('登录状态已失效，请重新登录后再操作收藏');
      }
    }
  }
}
