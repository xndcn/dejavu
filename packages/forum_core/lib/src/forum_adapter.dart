import 'favorites.dart';
import 'models.dart';
import 'user_profile.dart';

typedef TransferProgressCallback = void Function(int received, int total);

sealed class PageLocator {
  const PageLocator();
}

final class PageNumber extends PageLocator {
  const PageNumber(this.page);

  final int page;

  @override
  bool operator ==(Object other) => other is PageNumber && other.page == page;

  @override
  int get hashCode => page.hashCode;
}

final class LastPage extends PageLocator {
  const LastPage();

  @override
  bool operator ==(Object other) => other is LastPage;

  @override
  int get hashCode => (LastPage).hashCode;
}

final class ContainingPost extends PageLocator {
  const ContainingPost(this.postId);

  final String postId;

  @override
  bool operator ==(Object other) =>
      other is ContainingPost && other.postId == postId;

  @override
  int get hashCode => postId.hashCode;
}

/// Forum-independent read & session contract.
abstract interface class ForumAdapter {
  String get siteId;
  String get displayName;
  Set<ForumCapability> get capabilities;

  Future<Session> login(LoginRequest request);
  Future<Session?> restoreSession();
  Future<void> logout();
  Stream<SessionState> get sessionChanges;

  Future<List<Board>> fetchBoards();
  Future<ThreadListPage> fetchThreadList(
    String boardId, {
    int page = 1,
    ThreadListMode mode = ThreadListMode.latest,
    ThreadListTimeQuery? timeQuery,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  });
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  });

  /// Canonical web URL for "Open in browser" fallbacks and sharing.
  Uri threadWebUri(String threadId, {String? postId});

  /// Optional static avatar URL for a given user ID (null if unsupported).
  Uri? avatarUri(String userId);

  Future<void> close();
}

/// Phase-2 write contract segregated cleanly from read-only MVP adapters.
final class ReplyRequest {
  const ReplyRequest({
    required this.threadId,
    required this.body,
    this.replyToPostId,
  });

  final String threadId;
  final String body;
  final String? replyToPostId;
}

final class CreateThreadRequest {
  const CreateThreadRequest({
    required this.boardId,
    required this.title,
    required this.body,
    this.typeId,
  });

  final String boardId;
  final String title;
  final String body;
  final String? typeId;
}

abstract interface class WritableForumAdapter implements ForumAdapter {
  Future<Post> createReply(ReplyRequest request);
  Future<ThreadSummary> createThread(CreateThreadRequest request);
}

/// Optional profile & authored-threads read contract for adapters that support member spaces.
abstract interface class UserProfileAdapter implements ForumAdapter {
  Future<UserProfile> fetchUserProfile(String userId);

  Future<UserThreadsPage> fetchUserThreads(String userId, {String? pagePath});

  Uri userProfileWebUri(String userId);
}

/// Parameters for remote forum keyword search.
final class ForumSearchQuery {
  const ForumSearchQuery({
    required this.keyword,
    this.boardId,
    this.days = 90,
    this.sort = ThreadListSort.lastPost,
    this.pagePath,
  });

  final String keyword;
  final String? boardId;
  final int days;
  final ThreadListSort sort;
  final String? pagePath;
}

/// Paginated remote keyword search response.
final class ForumSearchPage {
  const ForumSearchPage({
    required this.items,
    required this.totalCount,
    this.nextPagePath,
  });

  final List<ThreadSummary> items;
  final int totalCount;
  final String? nextPagePath;
}

/// Optional remote keyword search contract for adapters supporting forum-side search.
abstract interface class SearchForumAdapter implements ForumAdapter {
  Future<ForumSearchPage> searchThreads(
    ForumSearchQuery query, {
    ForumCancellation? cancellation,
  });
}

/// Optional remote thread favorites contract for adapters supporting
/// forum-side thread bookmarks (e.g., Discuz! 7.2 `my.php?item=favorites`).
abstract interface class FavoriteForumAdapter implements ForumAdapter {
  Future<FavoriteThreadsPage> fetchFavoriteThreads({
    int page = 1,
    String? pagePath,
    ForumCancellation? cancellation,
  });

  Future<void> addThreadFavorite(
    String threadId, {
    ForumCancellation? cancellation,
  });

  Future<void> removeThreadFavorite(
    String threadId, {
    String? favId,
    ForumCancellation? cancellation,
  });
}

abstract interface class ForumCancellation {
  bool get isCancelled;
  void Function() addListener(void Function() listener);
}
