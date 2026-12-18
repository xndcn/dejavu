import 'compose.dart';
import 'my_activity.dart';
import 'favorites.dart';
import 'models.dart';
import 'trade_signal.dart';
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

/// Optional capability when the authenticated landing page also contains a feed.
/// A valid identity does not imply that the server returned a usable list.
typedef RestoredEntry = ({Session session, ThreadListPage? page});

abstract interface class EntryForumAdapter implements ForumAdapter {
  Future<RestoredEntry?> restoreSessionWithPage(String boardId);
  Future<RestoredEntry> loginWithPage(LoginRequest request, String boardId);
}

/// Write contract for adapters that support posting replies, threads, and image uploads.
final class ReplyRequest {
  const ReplyRequest({
    required this.threadId,
    required this.body,
    this.boardId,
    this.replyToPostId,
    this.target,
    this.targetMode = ReplyTargetMode.reply,
    this.formSpec,
    this.attachmentDescriptions = const <String, String>{},
    this.options = const ComposeOptions(),
    this.subject = '',
  });

  final String threadId;
  final String? boardId;
  final String body;
  final String? replyToPostId;
  final ComposeTarget? target;
  final ReplyTargetMode targetMode;
  final ComposeFormSpec? formSpec;

  /// Map of uploaded remote `aid` -> optional description submitted via `attachnew[aid][description]`.
  final Map<String, String> attachmentDescriptions;
  final ComposeOptions options;
  final String subject;
}

final class CreateThreadRequest {
  const CreateThreadRequest({
    required this.boardId,
    required this.title,
    required this.body,
    this.typeId,
    this.formSpec,
    this.attachmentDescriptions = const <String, String>{},
    this.options = const ComposeOptions(),
  });

  final String boardId;
  final String title;
  final String body;
  final String? typeId;
  final ComposeFormSpec? formSpec;

  /// Map of uploaded remote `aid` -> optional description submitted via `attachnew[aid][description]`.
  final Map<String, String> attachmentDescriptions;
  final ComposeOptions options;
}

abstract interface class WritableForumAdapter implements ForumAdapter {
  Future<ComposeFormSpec> prepareNewThread(
    String boardId, {
    ForumCancellation? cancellation,
  });

  Future<ComposeFormSpec> prepareReply(
    String threadId, {
    String? boardId,
    String? targetPostId,
    ReplyTargetMode? mode,
    ForumCancellation? cancellation,
  });

  Future<UploadedAttachment> uploadImage(
    UploadImageRequest request, {
    TransferProgressCallback? onProgress,
    ForumCancellation? cancellation,
  });

  Future<PostSubmitResult> createReply(
    ReplyRequest request, {
    ForumCancellation? cancellation,
  });

  Future<PostSubmitResult> createThread(
    CreateThreadRequest request, {
    ForumCancellation? cancellation,
  });
}

/// Request payload for editing or deleting an existing post (`post.php?action=edit`).
final class EditPostRequest {
  const EditPostRequest({
    required this.boardId,
    required this.threadId,
    required this.postId,
    required this.body,
    this.page = 1,
    this.subject = '',
    this.typeId,
    this.formSpec,
    this.attachmentDescriptions = const <String, String>{},
    this.deleteAttachmentIds = const <String>[],
    this.options = const ComposeOptions(),
    this.deletePost = false,
  });

  final String boardId;
  final String threadId;
  final String postId;
  final int page;
  final String subject;
  final String? typeId;
  final String body;
  final ComposeFormSpec? formSpec;

  /// Newly uploaded or updated attachment descriptions submitted via `attachnew[aid][description]`.
  final Map<String, String> attachmentDescriptions;

  /// Existing server attachment `aid`s marked for deletion via `attachdel[]`.
  final List<String> deleteAttachmentIds;

  final ComposeOptions options;

  /// When `true`, submits `delete=1` (subject to server permission).
  final bool deletePost;
}

/// Optional write extension for adapters that support editing/deleting existing posts.
abstract interface class EditableForumAdapter implements WritableForumAdapter {
  Future<ComposeFormSpec> prepareEditPost({
    required String threadId,
    required String postId,
    String? boardId,
    int page = 1,
    ForumCancellation? cancellation,
  });

  Future<PostSubmitResult> editPost(
    EditPostRequest request, {
    ForumCancellation? cancellation,
  });
}

/// Optional read contract for fetching the logged-in user's own authored
/// threads and replies (`my.php?item=threads` / `my.php?item=posts`).
abstract interface class MyActivityForumAdapter implements ForumAdapter {
  Future<MyThreadsPage> fetchMyThreads({
    int page = 1,
    String? pagePath,
    ForumCancellation? cancellation,
  });

  Future<MyPostsPage> fetchMyPosts({
    int page = 1,
    String? pagePath,
    ForumCancellation? cancellation,
  });
}

/// Optional profile & authored-threads read contract for adapters that support member spaces.
abstract interface class UserProfileAdapter implements ForumAdapter {
  Future<UserProfile> fetchUserProfile(String userId);

  Future<UserThreadsPage> fetchUserThreads(
    String userId, {
    String? pagePath,
    ForumCancellation? cancellation,
  });

  Uri userProfileWebUri(String userId);
}

/// Remote search target mode supported by Discuz! 7.2 `search.php`.
enum ForumSearchType { title, fulltext }

/// Thread filter mode for remote search (`srchfilter`).
enum ForumSearchFilter { all, digest, top }

/// Parameters for remote forum keyword search.
final class ForumSearchQuery {
  const ForumSearchQuery({
    required this.keyword,
    this.boardId,
    this.days = 0,
    this.sort = ThreadListSort.lastPost,
    this.searchType = ForumSearchType.title,
    this.filter = ForumSearchFilter.all,
    this.authorName,
    this.pagePath,
  });

  final String keyword;
  final String? boardId;

  /// Rolling windows offered by the 4D4Y search form, including all history.
  static const supportedDays = [0, 1, 2, 7, 30, 90, 180, 365];

  /// Rolling search window in days. Zero searches all available history.
  final int days;
  final ThreadListSort sort;
  final ForumSearchType searchType;
  final ForumSearchFilter filter;
  final String? authorName;
  final String? pagePath;
}

/// A full-text post hit returned by remote forum search (e.g. Discuz! 7.2
/// `search.php?srchtype=fulltext` `div.sp_list` cards linking to `gotopost.php?pid=...`).
final class ForumSearchPostHit {
  const ForumSearchPostHit({
    required this.postId,
    required this.title,
    required this.snippet,
    required this.boardId,
    required this.boardName,
    required this.authorName,
    required this.authorId,
    required this.replyCount,
    required this.viewCount,
    required this.lastPostAt,
    this.threadId,
    this.tradeSignal,
  });

  final String postId;
  final String? threadId;
  final String title;
  final String snippet;
  final String boardId;
  final String boardName;
  final String authorName;
  final String authorId;
  final int replyCount;
  final int viewCount;
  final DateTime lastPostAt;
  final TradeSignal? tradeSignal;
}

/// Paginated remote keyword search response.
final class ForumSearchPage {
  const ForumSearchPage({
    required this.items,
    required this.totalCount,
    this.postHits = const <ForumSearchPostHit>[],
    this.searchType = ForumSearchType.title,
    this.nextPagePath,
  });

  final List<ThreadSummary> items;
  final List<ForumSearchPostHit> postHits;
  final ForumSearchType searchType;
  final int totalCount;
  final String? nextPagePath;

  bool get isEmpty => items.isEmpty && postHits.isEmpty;
}

/// Optional remote keyword search contract for adapters supporting forum-side search.
abstract interface class SearchForumAdapter implements ForumAdapter {
  Future<ForumSearchPage> searchThreads(
    ForumSearchQuery query, {
    ForumCancellation? cancellation,
  });

  /// Resolves a post ID (e.g., from full-text search `gotopost.php?pid=...`)
  /// into its owning thread ID and optional page number.
  Future<({String threadId, int? page})?> resolvePostLocation(
    String postId, {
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
