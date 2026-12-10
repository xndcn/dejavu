/// Typed in-app destination parsed from a site-owned forum URL.
///
/// Pure Dart value hierarchy shared between protocol adapters, search/command
/// entrypoints, AI panels, and the reader canvas.
sealed class ForumLinkTarget {
  const ForumLinkTarget({required this.canonicalUri});

  /// Normalized HTTPS/HTTP URI representing this target on the active site.
  final Uri canonicalUri;
}

/// Points to a forum thread, optionally pinned to a post, page, last page, or
/// author-only filter.
final class ThreadLinkTarget extends ForumLinkTarget {
  const ThreadLinkTarget({
    required super.canonicalUri,
    required this.threadId,
    this.postId,
    this.page,
    this.lastPage = false,
    this.authorId,
  });

  final String threadId;
  final String? postId;
  final int? page;
  final bool lastPage;
  final String? authorId;

  @override
  bool operator ==(Object other) =>
      other is ThreadLinkTarget &&
      other.canonicalUri == canonicalUri &&
      other.threadId == threadId &&
      other.postId == postId &&
      other.page == page &&
      other.lastPage == lastPage &&
      other.authorId == authorId;

  @override
  int get hashCode =>
      Object.hash(canonicalUri, threadId, postId, page, lastPage, authorId);
}

/// Points to a specific post whose thread ID is unknown until resolved via
/// `gotopost.php?pid=...` or `redirect.php?goto=findpost&pid=...`.
final class PostOnlyLinkTarget extends ForumLinkTarget {
  const PostOnlyLinkTarget({required super.canonicalUri, required this.postId});

  final String postId;

  @override
  bool operator ==(Object other) =>
      other is PostOnlyLinkTarget &&
      other.canonicalUri == canonicalUri &&
      other.postId == postId;

  @override
  int get hashCode => Object.hash(canonicalUri, postId);
}

/// Points to a forum board / subforum listing.
final class BoardLinkTarget extends ForumLinkTarget {
  const BoardLinkTarget({
    required super.canonicalUri,
    required this.boardId,
    this.mode,
    this.page,
  });

  final String boardId;
  final String? mode;
  final int? page;

  @override
  bool operator ==(Object other) =>
      other is BoardLinkTarget &&
      other.canonicalUri == canonicalUri &&
      other.boardId == boardId &&
      other.mode == mode &&
      other.page == page;

  @override
  int get hashCode => Object.hash(canonicalUri, boardId, mode, page);
}

/// Points to a member profile (`space.php?uid=...` or `space.php?username=...`).
final class MemberLinkTarget extends ForumLinkTarget {
  const MemberLinkTarget({
    required super.canonicalUri,
    this.userId,
    this.username,
  }) : assert(userId != null || username != null);

  final String? userId;
  final String? username;

  @override
  bool operator ==(Object other) =>
      other is MemberLinkTarget &&
      other.canonicalUri == canonicalUri &&
      other.userId == userId &&
      other.username == username;

  @override
  int get hashCode => Object.hash(canonicalUri, userId, username);
}

/// Optional adapter capability for resolving arbitrary URLs into typed
/// [ForumLinkTarget] destinations belonging to this site.
abstract interface class ForumLinkResolver {
  ForumLinkTarget? resolveForumLink(String rawUrl);
}
