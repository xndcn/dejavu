import 'content.dart';

/// Lifecycle status of the live forum post corresponding to a local snapshot.
enum LocalPostNoteLiveStatus {
  /// Live post matches the saved snapshot or has not diverged.
  ok,

  /// Live post content hash changed after snapshot creation.
  edited,

  /// Live post was deleted on the forum; snapshot remains preserved locally.
  deleted;

  static LocalPostNoteLiveStatus parse(String? raw) {
    return switch (raw) {
      'edited' => LocalPostNoteLiveStatus.edited,
      'deleted' => LocalPostNoteLiveStatus.deleted,
      _ => LocalPostNoteLiveStatus.ok,
    };
  }
}

/// A single thread favorited remotely on the forum (`my.php?item=favorites`).
final class FavoriteThreadEntry {
  const FavoriteThreadEntry({
    required this.threadId,
    required this.title,
    required this.boardId,
    required this.boardName,
    required this.replyCount,
    this.favId,
    this.lastPostAt,
    this.lastPoster,
    this.favoritedAt,
  });

  final String threadId;
  final String? favId;
  final String title;
  final String boardId;
  final String boardName;
  final int replyCount;
  final DateTime? lastPostAt;
  final String? lastPoster;
  final DateTime? favoritedAt;

  @override
  bool operator ==(Object other) =>
      other is FavoriteThreadEntry &&
      other.threadId == threadId &&
      other.favId == favId &&
      other.title == title &&
      other.boardId == boardId &&
      other.boardName == boardName &&
      other.replyCount == replyCount &&
      other.lastPostAt == lastPostAt &&
      other.lastPoster == lastPoster &&
      other.favoritedAt == favoritedAt;

  @override
  int get hashCode => Object.hash(
    threadId,
    favId,
    title,
    boardId,
    boardName,
    replyCount,
    lastPostAt,
    lastPoster,
    favoritedAt,
  );
}

/// Paginated remote favorite threads response.
final class FavoriteThreadsPage {
  FavoriteThreadsPage({
    required List<FavoriteThreadEntry> items,
    this.page = 1,
    this.totalPages = 1,
    this.nextPagePath,
    this.totalCount,
  }) : items = List<FavoriteThreadEntry>.unmodifiable(items);

  final List<FavoriteThreadEntry> items;
  final int page;
  final int totalPages;
  final String? nextPagePath;
  final int? totalCount;

  @override
  bool operator ==(Object other) {
    if (other is! FavoriteThreadsPage) return false;
    if (other.page != page ||
        other.totalPages != totalPages ||
        other.nextPagePath != nextPagePath ||
        other.totalCount != totalCount ||
        other.items.length != items.length) {
      return false;
    }
    for (var i = 0; i < items.length; i++) {
      if (items[i] != other.items[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    page,
    totalPages,
    nextPagePath,
    totalCount,
    Object.hashAll(items),
  );
}

/// Permanent local snapshot of a single forum post with an optional L1 note.
final class LocalPostNote {
  const LocalPostNote({
    required this.siteId,
    required this.threadId,
    required this.postId,
    required this.boardId,
    required this.boardName,
    required this.threadTitle,
    required this.authorId,
    required this.authorName,
    required this.isOp,
    required this.postedAt,
    required this.savedAt,
    required this.updatedAt,
    required this.content,
    required this.plainText,
    required this.contentHash,
    this.floor,
    this.page,
    this.noteText = '',
    this.explicitBookmark = true,
    this.imageCount = 0,
    this.coverImageUrl,
    this.clientTag,
    this.liveStatus = LocalPostNoteLiveStatus.ok,
    this.liveEditedAt,
    this.livePreviewDiff,
    this.rawHtml = '',
    this.parserVersion = 0,
  });
  final String siteId;
  final String threadId;
  final String postId;
  final int? floor;
  final int? page;
  final String boardId;
  final String boardName;
  final String threadTitle;
  final String authorId;
  final String authorName;
  final bool isOp;
  final DateTime postedAt;
  final DateTime savedAt;
  final DateTime updatedAt;
  final Content content;
  final String plainText;
  final String contentHash;
  final String noteText;
  final bool explicitBookmark;
  final int imageCount;
  final String? coverImageUrl;
  final String? clientTag;
  final LocalPostNoteLiveStatus liveStatus;
  final DateTime? liveEditedAt;
  final String? livePreviewDiff;
  final String rawHtml;
  final int parserVersion;

  bool get hasNote => noteText.trim().isNotEmpty;

  LocalPostNote copyWith({
    int? floor,
    int? page,
    String? boardId,
    String? boardName,
    String? threadTitle,
    String? authorId,
    String? authorName,
    bool? isOp,
    DateTime? postedAt,
    DateTime? savedAt,
    DateTime? updatedAt,
    Content? content,
    String? plainText,
    String? contentHash,
    String? noteText,
    bool? explicitBookmark,
    int? imageCount,
    String? coverImageUrl,
    bool clearCoverImageUrl = false,
    String? clientTag,
    bool clearClientTag = false,
    LocalPostNoteLiveStatus? liveStatus,
    DateTime? liveEditedAt,
    String? livePreviewDiff,
    String? rawHtml,
    int? parserVersion,
  }) {
    return LocalPostNote(
      siteId: siteId,
      threadId: threadId,
      postId: postId,
      floor: floor ?? this.floor,
      page: page ?? this.page,
      boardId: boardId ?? this.boardId,
      boardName: boardName ?? this.boardName,
      threadTitle: threadTitle ?? this.threadTitle,
      authorId: authorId ?? this.authorId,
      authorName: authorName ?? this.authorName,
      isOp: isOp ?? this.isOp,
      postedAt: postedAt ?? this.postedAt,
      savedAt: savedAt ?? this.savedAt,
      updatedAt: updatedAt ?? this.updatedAt,
      content: content ?? this.content,
      plainText: plainText ?? this.plainText,
      contentHash: contentHash ?? this.contentHash,
      noteText: noteText ?? this.noteText,
      explicitBookmark: explicitBookmark ?? this.explicitBookmark,
      imageCount: imageCount ?? this.imageCount,
      coverImageUrl: clearCoverImageUrl
          ? null
          : (coverImageUrl ?? this.coverImageUrl),
      clientTag: clearClientTag ? null : (clientTag ?? this.clientTag),
      liveStatus: liveStatus ?? this.liveStatus,
      liveEditedAt: liveEditedAt ?? this.liveEditedAt,
      livePreviewDiff: livePreviewDiff ?? this.livePreviewDiff,
      rawHtml: rawHtml ?? this.rawHtml,
      parserVersion: parserVersion ?? this.parserVersion,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LocalPostNote &&
      other.siteId == siteId &&
      other.threadId == threadId &&
      other.postId == postId &&
      other.floor == floor &&
      other.page == page &&
      other.boardId == boardId &&
      other.boardName == boardName &&
      other.threadTitle == threadTitle &&
      other.authorId == authorId &&
      other.authorName == authorName &&
      other.isOp == isOp &&
      other.postedAt == postedAt &&
      other.savedAt == savedAt &&
      other.updatedAt == updatedAt &&
      other.content == content &&
      other.plainText == plainText &&
      other.contentHash == contentHash &&
      other.noteText == noteText &&
      other.explicitBookmark == explicitBookmark &&
      other.imageCount == imageCount &&
      other.coverImageUrl == coverImageUrl &&
      other.clientTag == clientTag &&
      other.liveStatus == liveStatus &&
      other.liveEditedAt == liveEditedAt &&
      other.livePreviewDiff == livePreviewDiff &&
      other.rawHtml == rawHtml &&
      other.parserVersion == parserVersion;

  @override
  int get hashCode => Object.hashAll(<Object?>[
    siteId,
    threadId,
    postId,
    floor,
    page,
    boardId,
    boardName,
    threadTitle,
    authorId,
    authorName,
    isOp,
    postedAt,
    savedAt,
    updatedAt,
    content,
    plainText,
    contentHash,
    noteText,
    explicitBookmark,
    imageCount,
    coverImageUrl,
    clientTag,
    liveStatus,
    liveEditedAt,
    livePreviewDiff,
    rawHtml,
    parserVersion,
  ]);
}
