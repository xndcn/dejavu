import 'trade_signal.dart';

/// Lightweight author snapshot extracted inline from a thread post (`viewthread.php`).
/// Enables zero-latency profile card preview before `space.php` network fetch finishes.
final class AuthorPreview {
  const AuthorPreview({
    required this.userId,
    required this.username,
    this.userGroup,
    this.rankLevel,
    this.isOnline = false,
    this.postCount,
    this.digestCount,
    this.credits,
    this.readAccess,
    this.onlineHours,
    this.registeredAt,
    this.lastVisitAt,
  });

  final String userId;
  final String username;
  final String? userGroup;
  final int? rankLevel;
  final bool isOnline;
  final int? postCount;
  final int? digestCount;
  final int? credits;
  final int? readAccess;
  final double? onlineHours;
  final DateTime? registeredAt;
  final DateTime? lastVisitAt;

  @override
  bool operator ==(Object other) =>
      other is AuthorPreview &&
      other.userId == userId &&
      other.username == username &&
      other.userGroup == userGroup &&
      other.rankLevel == rankLevel &&
      other.isOnline == isOnline &&
      other.postCount == postCount &&
      other.digestCount == digestCount &&
      other.credits == credits &&
      other.readAccess == readAccess &&
      other.onlineHours == onlineHours &&
      other.registeredAt == registeredAt &&
      other.lastVisitAt == lastVisitAt;

  @override
  int get hashCode => Object.hash(
    userId,
    username,
    userGroup,
    rankLevel,
    isOnline,
    postCount,
    digestCount,
    credits,
    readAccess,
    onlineHours,
    registeredAt,
    lastVisitAt,
  );
}

/// Complete forum user profile parsed from `space.php?uid=...`.
final class UserProfile {
  UserProfile({
    required this.userId,
    required this.username,
    required this.fetchedAt,
    this.avatarUrl,
    this.userGroup,
    this.postLevelTitle,
    this.rankLevel,
    this.gender,
    Map<String, String> bioFields = const <String, String>{},
    this.postCount = 0,
    this.postsPerDay,
    this.digestCount = 0,
    this.pageViews,
    this.readAccess,
    this.credits = 0,
    Map<String, int> extCredits = const <String, int>{},
    this.buyerCredit,
    this.sellerCredit,
    this.onlineHours,
    this.monthlyOnlineHours,
    this.upgradeRemainingHours,
    this.registeredAt,
    this.lastVisitAt,
    this.lastPostAt,
    this.threadsSearchPath,
    this.isOnline = false,
  }) : bioFields = Map<String, String>.unmodifiable(bioFields),
       extCredits = Map<String, int>.unmodifiable(extCredits);

  factory UserProfile.fromPreview(AuthorPreview preview, DateTime now) {
    return UserProfile(
      userId: preview.userId,
      username: preview.username,
      fetchedAt: now.toUtc(),
      postLevelTitle: preview.userGroup,
      rankLevel: preview.rankLevel,
      isOnline: preview.isOnline,
      postCount: preview.postCount ?? 0,
      digestCount: preview.digestCount ?? 0,
      credits: preview.credits ?? 0,
      readAccess: preview.readAccess,
      onlineHours: preview.onlineHours,
      registeredAt: preview.registeredAt,
      lastVisitAt: preview.lastVisitAt,
    );
  }

  factory UserProfile.fromJson(Map<String, Object?> json) {
    final bioRaw = json['bioFields'];
    final bioFields = <String, String>{};
    if (bioRaw is Map<Object?, Object?>) {
      for (final entry in bioRaw.entries) {
        if (entry.key is String && entry.value is String) {
          bioFields[entry.key! as String] = entry.value! as String;
        }
      }
    }
    final extRaw = json['extCredits'];
    final extCredits = <String, int>{};
    if (extRaw is Map<Object?, Object?>) {
      for (final entry in extRaw.entries) {
        if (entry.key is String && entry.value is num) {
          extCredits[entry.key! as String] = (entry.value! as num).toInt();
        }
      }
    }
    DateTime? parseMs(Object? v) => v is num
        ? DateTime.fromMillisecondsSinceEpoch(v.toInt(), isUtc: true)
        : null;

    return UserProfile(
      userId: json['userId'] as String? ?? '0',
      username: json['username'] as String? ?? '',
      fetchedAt:
          parseMs(json['fetchedAtMs']) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      avatarUrl: json['avatarUrl'] as String?,
      userGroup: json['userGroup'] as String?,
      postLevelTitle: json['postLevelTitle'] as String?,
      rankLevel: (json['rankLevel'] as num?)?.toInt(),
      gender: json['gender'] as String?,
      bioFields: bioFields,
      postCount: (json['postCount'] as num?)?.toInt() ?? 0,
      postsPerDay: (json['postsPerDay'] as num?)?.toDouble(),
      digestCount: (json['digestCount'] as num?)?.toInt() ?? 0,
      pageViews: (json['pageViews'] as num?)?.toInt(),
      readAccess: (json['readAccess'] as num?)?.toInt(),
      credits: (json['credits'] as num?)?.toInt() ?? 0,
      extCredits: extCredits,
      buyerCredit: (json['buyerCredit'] as num?)?.toInt(),
      sellerCredit: (json['sellerCredit'] as num?)?.toInt(),
      onlineHours: (json['onlineHours'] as num?)?.toDouble(),
      monthlyOnlineHours: (json['monthlyOnlineHours'] as num?)?.toDouble(),
      upgradeRemainingHours: (json['upgradeRemainingHours'] as num?)?.toInt(),
      registeredAt: parseMs(json['registeredAtMs']),
      lastVisitAt: parseMs(json['lastVisitAtMs']),
      lastPostAt: parseMs(json['lastPostAtMs']),
      threadsSearchPath: json['threadsSearchPath'] as String?,
      isOnline: json['isOnline'] as bool? ?? false,
    );
  }

  final String userId;
  final String username;
  final String? avatarUrl;
  final String? userGroup;
  final String? postLevelTitle;
  final int? rankLevel;
  final String? gender;
  final Map<String, String> bioFields;
  final int postCount;
  final double? postsPerDay;
  final int digestCount;
  final int? pageViews;
  final int? readAccess;
  final int credits;
  final Map<String, int> extCredits;
  final int? buyerCredit;
  final int? sellerCredit;
  final double? onlineHours;
  final double? monthlyOnlineHours;
  final int? upgradeRemainingHours;
  final DateTime? registeredAt;
  final DateTime? lastVisitAt;
  final DateTime? lastPostAt;
  final String? threadsSearchPath;
  final bool isOnline;
  final DateTime fetchedAt;

  /// Best display rank label preferring custom post-level title if meaningful.
  String? get displayTitle {
    if (postLevelTitle != null && postLevelTitle!.isNotEmpty) {
      return postLevelTitle;
    }
    return userGroup;
  }

  /// Tenure in completed years relative to [now], or null if registration date is unknown.
  int? tenureYears(DateTime now) {
    final reg = registeredAt;
    if (reg == null) return null;
    var years = now.year - reg.year;
    if (now.month < reg.month ||
        (now.month == reg.month && now.day < reg.day)) {
      years--;
    }
    return years < 0 ? 0 : years;
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'userId': userId,
    'username': username,
    'fetchedAtMs': fetchedAt.toUtc().millisecondsSinceEpoch,
    if (avatarUrl != null) 'avatarUrl': avatarUrl,
    if (userGroup != null) 'userGroup': userGroup,
    if (postLevelTitle != null) 'postLevelTitle': postLevelTitle,
    if (rankLevel != null) 'rankLevel': rankLevel,
    if (gender != null) 'gender': gender,
    if (bioFields.isNotEmpty) 'bioFields': bioFields,
    'postCount': postCount,
    if (postsPerDay != null) 'postsPerDay': postsPerDay,
    'digestCount': digestCount,
    if (pageViews != null) 'pageViews': pageViews,
    if (readAccess != null) 'readAccess': readAccess,
    'credits': credits,
    if (extCredits.isNotEmpty) 'extCredits': extCredits,
    if (buyerCredit != null) 'buyerCredit': buyerCredit,
    if (sellerCredit != null) 'sellerCredit': sellerCredit,
    if (onlineHours != null) 'onlineHours': onlineHours,
    if (monthlyOnlineHours != null) 'monthlyOnlineHours': monthlyOnlineHours,
    if (upgradeRemainingHours != null)
      'upgradeRemainingHours': upgradeRemainingHours,
    if (registeredAt != null)
      'registeredAtMs': registeredAt!.toUtc().millisecondsSinceEpoch,
    if (lastVisitAt != null)
      'lastVisitAtMs': lastVisitAt!.toUtc().millisecondsSinceEpoch,
    if (lastPostAt != null)
      'lastPostAtMs': lastPostAt!.toUtc().millisecondsSinceEpoch,
    if (threadsSearchPath != null) 'threadsSearchPath': threadsSearchPath,
    'isOnline': isOnline,
  };
}

/// Thread authored by a user as returned by `search.php?srchuid=...`.
final class UserThreadItem {
  const UserThreadItem({
    required this.threadId,
    required this.title,
    required this.boardId,
    required this.boardName,
    required this.authorId,
    required this.authorName,
    required this.createdDate,
    required this.replyCount,
    required this.viewCount,
    required this.lastPostAt,
    required this.lastPosterName,
    this.isDigest = false,
    this.hasImage = false,
    this.tradeSignal,
  });

  final String threadId;
  final String title;
  final String boardId;
  final String boardName;
  final String authorId;
  final String authorName;
  final DateTime createdDate;
  final int replyCount;
  final int viewCount;
  final DateTime lastPostAt;
  final String lastPosterName;
  final bool isDigest;
  final bool hasImage;
  final TradeSignal? tradeSignal;
}

/// Paginated list of threads authored by a forum member.
final class UserThreadsPage {
  UserThreadsPage({
    required this.userId,
    required this.page,
    required this.totalPages,
    required this.totalCount,
    required List<UserThreadItem> items,
    this.nextPagePath,
  }) : items = List<UserThreadItem>.unmodifiable(items);

  final String userId;
  final int page;
  final int totalPages;
  final int totalCount;
  final List<UserThreadItem> items;

  /// Relative server path for the next page (e.g. `search.php?searchid=415&...&page=2`).
  final String? nextPagePath;

  bool get hasMore => nextPagePath != null && page < totalPages;
}
