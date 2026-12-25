import 'content.dart';
import 'trade_signal.dart';
import 'user_profile.dart';

enum ThreadListMode { latest, hot, digest }

enum SessionState { authenticated, expired, unauthenticated }

enum ForumCapability {
  passwordLogin,
  securityQuestion,
  subforums,
  hot,
  digest,
  userProfile,
  search,
  favorites,
  posting,
  editing,
  myActivity,
}

final class Board {
  const Board({
    required this.id,
    required this.name,
    this.subtitle,
    this.isSubforum = false,
    this.parentId,
  });

  final String id;
  final String name;
  final String? subtitle;
  final bool isSubforum;
  final String? parentId;

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    if (subtitle != null) 'subtitle': subtitle,
    if (isSubforum) 'isSubforum': true,
    if (parentId != null) 'parentId': parentId,
  };

  factory Board.fromJson(Map<String, Object?> json) => Board(
    id: json['id']! as String,
    name: json['name']! as String,
    subtitle: json['subtitle'] as String?,
    isSubforum: json['isSubforum'] as bool? ?? false,
    parentId: json['parentId'] as String?,
  );

  @override
  bool operator ==(Object other) =>
      other is Board &&
      other.id == id &&
      other.name == name &&
      other.subtitle == subtitle &&
      other.isSubforum == isSubforum &&
      other.parentId == parentId;

  @override
  int get hashCode => Object.hash(id, name, subtitle, isSubforum, parentId);
}

final class Session {
  const Session({
    required this.siteId,
    required this.userId,
    required this.username,
    required this.restoredAt,
  });

  final String siteId;
  final String userId;
  final String username;
  final DateTime restoredAt;

  @override
  bool operator ==(Object other) =>
      other is Session &&
      other.siteId == siteId &&
      other.userId == userId &&
      other.username == username &&
      other.restoredAt == restoredAt;

  @override
  int get hashCode => Object.hash(siteId, userId, username, restoredAt);
}

final class LoginRequest {
  const LoginRequest({
    required this.username,
    required this.password,
    this.questionId = 0,
    this.answer = '',
  });

  final String username;
  final String password;
  final int questionId;
  final String answer;
}

/// Title style a moderator applied to a thread ("设置高亮").
///
/// Discuz offers eight fixed colors with no published meaning, so callers
/// must not infer a category from [color].
final class ThreadTitleStyle {
  const ThreadTitleStyle({
    this.color,
    this.bold = false,
    this.italic = false,
    this.underline = false,
  });

  /// `0xRRGGBB` as printed by the forum, unadjusted for contrast.
  final int? color;
  final bool bold;
  final bool italic;
  final bool underline;

  Map<String, Object?> toJson() => <String, Object?>{
    if (color != null) 'color': color,
    if (bold) 'bold': true,
    if (italic) 'italic': true,
    if (underline) 'underline': true,
  };

  factory ThreadTitleStyle.fromJson(Map<String, Object?> json) =>
      ThreadTitleStyle(
        color: (json['color'] as num?)?.toInt(),
        bold: json['bold'] as bool? ?? false,
        italic: json['italic'] as bool? ?? false,
        underline: json['underline'] as bool? ?? false,
      );

  @override
  bool operator ==(Object other) =>
      other is ThreadTitleStyle &&
      other.color == color &&
      other.bold == bold &&
      other.italic == italic &&
      other.underline == underline;

  @override
  int get hashCode => Object.hash(color, bold, italic, underline);
}

final class ThreadSummary {
  const ThreadSummary({
    required this.id,
    required this.boardId,
    required this.title,
    required this.authorName,
    required this.authorId,
    required this.createdDate,
    required this.replyCount,
    required this.viewCount,
    required this.lastPostAt,
    required this.lastPosterName,
    this.typeLabel,
    this.isSticky = false,
    this.hasImage = false,
    this.hasAttachment = false,
    this.isDigest = false,
    this.isRated = false,
    this.titleStyle,
    this.tradeSignal,
  });

  final String id;
  final String boardId;
  final String title;
  final String? typeLabel;
  final String authorName;
  final String authorId;
  final DateTime createdDate;
  final int replyCount;
  final int viewCount;
  final DateTime lastPostAt;
  final String lastPosterName;
  final bool isSticky;
  final bool hasImage;
  final bool hasAttachment;
  final bool isDigest;

  /// The forum shows its "帖子被加分" icon on this thread.
  final bool isRated;
  final ThreadTitleStyle? titleStyle;
  final TradeSignal? tradeSignal;

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'boardId': boardId,
    'title': title,
    if (typeLabel != null) 'typeLabel': typeLabel,
    'authorName': authorName,
    'authorId': authorId,
    'createdDateMs': createdDate.toUtc().millisecondsSinceEpoch,
    'replyCount': replyCount,
    'viewCount': viewCount,
    'lastPostAtMs': lastPostAt.toUtc().millisecondsSinceEpoch,
    'lastPosterName': lastPosterName,
    if (isSticky) 'isSticky': true,
    if (hasImage) 'hasImage': true,
    if (hasAttachment) 'hasAttachment': true,
    if (isDigest) 'isDigest': true,
    if (isRated) 'isRated': true,
    if (titleStyle != null) 'titleStyle': titleStyle!.toJson(),
    if (tradeSignal != null) 'tradeSignal': tradeSignal!.toJson(),
  };

  factory ThreadSummary.fromJson(Map<String, Object?> json) {
    final rawTrade = json['tradeSignal'];
    final rawStyle = json['titleStyle'];
    return ThreadSummary(
      id: json['id']! as String,
      boardId: json['boardId']! as String,
      title: json['title']! as String,
      typeLabel: json['typeLabel'] as String?,
      authorName: json['authorName']! as String,
      authorId: json['authorId']! as String,
      createdDate: DateTime.fromMillisecondsSinceEpoch(
        (json['createdDateMs']! as num).toInt(),
        isUtc: true,
      ),
      replyCount: (json['replyCount']! as num).toInt(),
      viewCount: (json['viewCount']! as num).toInt(),
      lastPostAt: DateTime.fromMillisecondsSinceEpoch(
        (json['lastPostAtMs']! as num).toInt(),
        isUtc: true,
      ),
      lastPosterName: json['lastPosterName']! as String,
      isSticky: json['isSticky'] as bool? ?? false,
      hasImage: json['hasImage'] as bool? ?? false,
      hasAttachment: json['hasAttachment'] as bool? ?? false,
      isDigest: json['isDigest'] as bool? ?? false,
      isRated: json['isRated'] as bool? ?? false,
      titleStyle: rawStyle is Map<String, Object?>
          ? ThreadTitleStyle.fromJson(rawStyle)
          : null,
      tradeSignal: rawTrade is Map<String, Object?>
          ? TradeSignal.fromJson(rawTrade)
          : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ThreadSummary &&
      other.id == id &&
      other.boardId == boardId &&
      other.title == title &&
      other.typeLabel == typeLabel &&
      other.authorName == authorName &&
      other.authorId == authorId &&
      other.createdDate == createdDate &&
      other.replyCount == replyCount &&
      other.viewCount == viewCount &&
      other.lastPostAt == lastPostAt &&
      other.lastPosterName == lastPosterName &&
      other.isSticky == isSticky &&
      other.hasImage == hasImage &&
      other.hasAttachment == hasAttachment &&
      other.isDigest == isDigest &&
      other.isRated == isRated &&
      other.titleStyle == titleStyle &&
      other.tradeSignal == tradeSignal;

  @override
  int get hashCode => Object.hash(
    id,
    boardId,
    title,
    typeLabel,
    authorName,
    authorId,
    createdDate,
    replyCount,
    viewCount,
    lastPostAt,
    lastPosterName,
    isSticky,
    hasImage,
    hasAttachment,
    isDigest,
    isRated,
    titleStyle,
    tradeSignal,
  );
}

final class ThreadListPage {
  ThreadListPage({
    required this.boardId,
    required this.page,
    required this.totalPages,
    required List<ThreadSummary> threads,
    List<Board> subforums = const <Board>[],
    this.mode = ThreadListMode.latest,
  }) : threads = List<ThreadSummary>.unmodifiable(threads),
       subforums = List<Board>.unmodifiable(subforums);

  final String boardId;
  final int page;
  final int totalPages;
  final List<ThreadSummary> threads;
  final List<Board> subforums;
  final ThreadListMode mode;

  Map<String, Object?> toJson() => <String, Object?>{
    'boardId': boardId,
    'page': page,
    'totalPages': totalPages,
    'mode': mode.name,
    'threads': <Map<String, Object?>>[for (final t in threads) t.toJson()],
    'subforums': <Map<String, Object?>>[for (final b in subforums) b.toJson()],
  };

  factory ThreadListPage.fromJson(Map<String, Object?> json) {
    final modeName = json['mode'] as String?;
    var parsedMode = ThreadListMode.latest;
    if (modeName != null) {
      for (final value in ThreadListMode.values) {
        if (value.name == modeName) {
          parsedMode = value;
          break;
        }
      }
    }
    final rawThreads = (json['threads'] as List<Object?>?) ?? const <Object?>[];
    final rawSubforums =
        (json['subforums'] as List<Object?>?) ?? const <Object?>[];
    return ThreadListPage(
      boardId: json['boardId']! as String,
      page: (json['page']! as num).toInt(),
      totalPages: (json['totalPages']! as num).toInt(),
      mode: parsedMode,
      threads: <ThreadSummary>[
        for (final item in rawThreads)
          ThreadSummary.fromJson(item! as Map<String, Object?>),
      ],
      subforums: <Board>[
        for (final item in rawSubforums)
          Board.fromJson(item! as Map<String, Object?>),
      ],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ThreadListPage &&
      other.boardId == boardId &&
      other.page == page &&
      other.totalPages == totalPages &&
      other.mode == mode &&
      _listEq(threads, other.threads) &&
      _listEq(subforums, other.subforums);

  @override
  int get hashCode => Object.hash(
    boardId,
    page,
    totalPages,
    mode,
    Object.hashAll(threads),
    Object.hashAll(subforums),
  );
}

final class Post {
  const Post({
    required this.id,
    required this.sortKey,
    required this.authorName,
    required this.authorId,
    required this.postedAt,
    required this.content,
    required this.rawHtml,
    required this.contentHash,
    this.floor,
    this.editedAt,
    this.editNote,
    this.clientTag,
    this.clientTagUrl,
    this.changedAt,
    this.isDeleted = false,
    this.authorPreview,
    this.canEdit = false,
  });

  final String id;
  final int sortKey;
  final int? floor;
  final String authorName;
  final String authorId;
  final DateTime postedAt;
  final DateTime? editedAt;
  final String? editNote;
  final Content content;
  final String? clientTag;
  final String? clientTagUrl;
  final String rawHtml;
  final String contentHash;
  final DateTime? changedAt;
  final bool isDeleted;
  final AuthorPreview? authorPreview;
  final bool canEdit;

  Post copyWith({
    int? floor,
    Content? content,
    String? contentHash,
    DateTime? editedAt,
    String? editNote,
    String? clientTag,
    String? clientTagUrl,
    DateTime? changedAt,
    bool? isDeleted,
    AuthorPreview? authorPreview,
    bool? canEdit,
  }) {
    return Post(
      id: id,
      sortKey: sortKey,
      floor: floor ?? this.floor,
      authorName: authorName,
      authorId: authorId,
      postedAt: postedAt,
      editedAt: editedAt ?? this.editedAt,
      editNote: editNote ?? this.editNote,
      content: content ?? this.content,
      clientTag: clientTag ?? this.clientTag,
      clientTagUrl: clientTagUrl ?? this.clientTagUrl,
      rawHtml: rawHtml,
      contentHash: contentHash ?? this.contentHash,
      changedAt: changedAt ?? this.changedAt,
      isDeleted: isDeleted ?? this.isDeleted,
      authorPreview: authorPreview ?? this.authorPreview,
      canEdit: canEdit ?? this.canEdit,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Post &&
      other.id == id &&
      other.sortKey == sortKey &&
      other.floor == floor &&
      other.authorName == authorName &&
      other.authorId == authorId &&
      other.postedAt == postedAt &&
      other.editedAt == editedAt &&
      other.editNote == editNote &&
      other.content == content &&
      other.clientTag == clientTag &&
      other.clientTagUrl == clientTagUrl &&
      other.rawHtml == rawHtml &&
      other.contentHash == contentHash &&
      other.changedAt == changedAt &&
      other.isDeleted == isDeleted &&
      other.canEdit == canEdit;

  @override
  int get hashCode => Object.hash(
    id,
    sortKey,
    floor,
    authorName,
    authorId,
    postedAt,
    editedAt,
    editNote,
    content,
    clientTag,
    clientTagUrl,
    rawHtml,
    contentHash,
    changedAt,
    isDeleted,
    canEdit,
  );
}

final class ThreadPage {
  ThreadPage({
    required this.threadId,
    required this.title,
    required this.page,
    required this.totalPages,
    required List<Post> posts,
    this.boardId,
    this.typeLabel,
  }) : posts = List<Post>.unmodifiable(posts);

  final String threadId;
  final String title;
  final int page;
  final int totalPages;
  final List<Post> posts;
  final String? boardId;
  final String? typeLabel;

  @override
  bool operator ==(Object other) =>
      other is ThreadPage &&
      other.threadId == threadId &&
      other.title == title &&
      other.page == page &&
      other.totalPages == totalPages &&
      other.boardId == boardId &&
      other.typeLabel == typeLabel &&
      _listEq(posts, other.posts);

  @override
  int get hashCode => Object.hash(
    threadId,
    title,
    page,
    totalPages,
    boardId,
    typeLabel,
    Object.hashAll(posts),
  );
}

bool _listEq<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

enum ThreadListSort { lastPost, replies, dateline, views }

final class ThreadListTimeQuery {
  const ThreadListTimeQuery({
    required this.filterSeconds,
    this.sort = ThreadListSort.replies,
    this.page = 1,
  });
  final int filterSeconds;
  final ThreadListSort sort;
  final int page;
}
