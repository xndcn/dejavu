import 'package:forum_core/forum_core.dart';
import 'package:html/dom.dart' as dom;

import 'dates.dart';

/// Parses 4D4Y Discuz! 7.2 `space.php?uid=...` HTML into [UserProfile].
abstract final class DiscuzUserProfileParser {
  static final RegExp _uidParenPattern = RegExp(r'UID:\s*(\d+)');
  static final RegExp _intPattern = RegExp(r'-?\d+');
  static final RegExp _doublePattern = RegExp(r'\d+(?:\.\d+)?');
  static final RegExp _rankPattern = RegExp(r'Rank:\s*(\d+)');
  static final RegExp _upgradePattern = RegExp(r'升级剩余时间\s*(\d+)\s*小时');
  static final RegExp _buyerCreditPattern = RegExp(r'买家信用评价[:：]\s*(-?\d+)');
  static final RegExp _sellerCreditPattern = RegExp(r'卖家信用评价[:：]\s*(-?\d+)');
  static final RegExp _extCreditPattern = RegExp(
    r'([\u4e00-\u9fa5A-Za-z]+)\s*[:：]\s*(-?\d+)',
  );

  static UserProfile parse(
    dom.Document document, {
    required String requestedUserId,
    Uri? baseUri,
    DateTime? now,
  }) {
    final content = document.querySelector('div#profilecontent');
    if (content == null) {
      throw const ParseException('无法解析个人空间资料页');
    }

    final username =
        content.querySelector('div.itemtitle h1')?.text.trim() ?? '';
    if (username.isEmpty) {
      throw const ParseException('个人空间缺少用户名');
    }

    final itemTitleText = content.querySelector('div.itemtitle')?.text ?? '';
    final uid =
        _uidParenPattern.firstMatch(itemTitleText)?.group(1) ?? requestedUserId;

    String? gender;
    final bioFields = <String, String>{};
    final baseProfile = content.querySelector('div#baseprofile');
    if (baseProfile != null) {
      for (final row in baseProfile.querySelectorAll('tr')) {
        final th = row.querySelector('th')?.text.trim() ?? '';
        final td = row.querySelector('td')?.text.trim() ?? '';
        final key = th.replaceAll(RegExp(r'[:：\s]+$'), '').trim();
        final value = td.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (key.isEmpty || value.isEmpty) continue;
        if (key == '性别') {
          gender = value;
        } else {
          bioFields[key] = value;
        }
      }
    }

    String? userGroup;
    int? rankLevel;
    var credits = 0;
    final extCredits = <String, int>{};
    int? buyerCredit;
    int? sellerCredit;

    final children = content.children;
    for (var i = 0; i < children.length; i++) {
      final el = children[i];
      if (el.localName == 'h3') {
        final text = el.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (text.startsWith('用户组')) {
          final groupAnchor = el.querySelector('a')?.text.trim();
          userGroup = (groupAnchor != null && groupAnchor.isNotEmpty)
              ? groupAnchor
              : text.replaceFirst(RegExp(r'^用户组[:：]\s*'), '').trim();
          final rankAlt = el.querySelector('img')?.attributes['alt'] ?? '';
          rankLevel ??= int.tryParse(
            _rankPattern.firstMatch(rankAlt)?.group(1) ?? '',
          );
        } else if (text.startsWith('积分')) {
          final m = _intPattern.firstMatch(text);
          if (m != null) credits = int.tryParse(m.group(0)!) ?? 0;
          if (i + 1 < children.length && children[i + 1].localName == 'p') {
            final pText = children[i + 1].text;
            for (final match in _extCreditPattern.allMatches(pText)) {
              final k = match.group(1)!.trim();
              final v = int.tryParse(match.group(2)!);
              if (k.isNotEmpty && v != null) {
                extCredits[k] = v;
              }
            }
          }
        } else if (text.startsWith('信用评价')) {
          if (i + 1 < children.length && children[i + 1].localName == 'p') {
            final pText = children[i + 1].text;
            buyerCredit = int.tryParse(
              _buyerCreditPattern.firstMatch(pText)?.group(1) ?? '',
            );
            sellerCredit = int.tryParse(
              _sellerCreditPattern.firstMatch(pText)?.group(1) ?? '',
            );
          }
        }
      }
    }

    String? postLevelTitle;
    int? readAccess;
    var postCount = 0;
    double? postsPerDay;
    var digestCount = 0;
    int? pageViews;
    DateTime? registeredAt;
    DateTime? lastVisitAt;
    DateTime? lastPostAt;

    for (final li in content.querySelectorAll('ul.commonlist li')) {
      final raw = li.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (raw.startsWith('注册日期')) {
        registeredAt = DiscuzDates.tryParseDateOnly(raw);
      } else if (raw.startsWith('上次访问') && !raw.contains('IP')) {
        lastVisitAt =
            DiscuzDates.tryParseDateTime(raw) ??
            DiscuzDates.tryParseDateOnly(raw);
      } else if (raw.startsWith('最后发表')) {
        lastPostAt =
            DiscuzDates.tryParseDateTime(raw) ??
            DiscuzDates.tryParseDateOnly(raw);
      } else if (raw.startsWith('发帖数级别')) {
        final cleaned = raw.replaceFirst(RegExp(r'^发帖数级别[:：]\s*'), '').trim();
        if (cleaned.isNotEmpty) postLevelTitle = cleaned;
        final imgAlt = li.querySelector('img')?.attributes['alt'] ?? '';
        final r = int.tryParse(_rankPattern.firstMatch(imgAlt)?.group(1) ?? '');
        if (r != null) rankLevel = r;
      } else if (raw.startsWith('阅读权限')) {
        readAccess = int.tryParse(_intPattern.firstMatch(raw)?.group(0) ?? '');
      } else if (raw.startsWith('帖子')) {
        postCount =
            int.tryParse(_intPattern.firstMatch(raw)?.group(0) ?? '') ?? 0;
      } else if (raw.startsWith('平均每日发帖')) {
        postsPerDay = double.tryParse(
          _doublePattern.firstMatch(raw)?.group(0) ?? '',
        );
      } else if (raw.startsWith('精华')) {
        digestCount =
            int.tryParse(_intPattern.firstMatch(raw)?.group(0) ?? '') ?? 0;
      } else if (raw.startsWith('页面访问量')) {
        pageViews = int.tryParse(_intPattern.firstMatch(raw)?.group(0) ?? '');
      }
    }

    double? onlineHours;
    double? monthlyOnlineHours;
    int? upgradeRemainingHours;
    for (final p in content.querySelectorAll('p')) {
      final text = p.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (!text.startsWith('在线时间')) continue;
      final ems = p.querySelectorAll('em');
      if (ems.isNotEmpty) {
        onlineHours = double.tryParse(ems[0].text.trim());
      }
      if (ems.length >= 2) {
        monthlyOnlineHours = double.tryParse(ems[1].text.trim());
      }
      upgradeRemainingHours = int.tryParse(
        _upgradePattern.firstMatch(text)?.group(1) ?? '',
      );
      break;
    }

    String? avatarUrl;
    final avatarImg = document.querySelector('div.profile_side div.avatar img');
    final rawSrc = avatarImg?.attributes['src']?.trim();
    if (rawSrc != null && rawSrc.isNotEmpty && !rawSrc.contains('noavatar')) {
      avatarUrl = baseUri != null ? baseUri.resolve(rawSrc).toString() : rawSrc;
    }

    final searchLink = document.querySelector(
      'ul#profile_act li.searchpost a[href]',
    );
    final threadsSearchPath = searchLink?.attributes['href']?.trim();

    return UserProfile(
      userId: uid,
      username: username,
      fetchedAt: (now ?? DateTime.now()).toUtc(),
      avatarUrl: avatarUrl,
      userGroup: userGroup,
      postLevelTitle: postLevelTitle,
      rankLevel: rankLevel,
      gender: gender,
      bioFields: bioFields,
      postCount: postCount,
      postsPerDay: postsPerDay,
      digestCount: digestCount,
      pageViews: pageViews,
      readAccess: readAccess,
      credits: credits,
      extCredits: extCredits,
      buyerCredit: buyerCredit,
      sellerCredit: sellerCredit,
      onlineHours: onlineHours,
      monthlyOnlineHours: monthlyOnlineHours,
      upgradeRemainingHours: upgradeRemainingHours,
      registeredAt: registeredAt,
      lastVisitAt: lastVisitAt,
      lastPostAt: lastPostAt,
      threadsSearchPath: threadsSearchPath,
    );
  }
}
