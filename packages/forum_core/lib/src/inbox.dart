import 'content.dart';
import 'forum_adapter.dart';

/// Counters observed on an ordinary authenticated page. These are hints,
/// independent of the NEW flags in the conversation list.
typedef InboxHint = ({String owner, int messages, int replies});
typedef ConversationSummary = ({
  String uid,
  String name,
  String time,
  String preview,
  bool unread,
});
typedef ThreadNotice = ({
  String title,
  String threadId,
  String? postId,
  String author,
  String time,
  int? postedAtMs,
  bool isNew,
});

extension ThreadNoticeIdentity on ThreadNotice {
  ThreadNotice withNew(bool value) => (
    threadId: threadId,
    postId: postId,
    title: title,
    author: author,
    time: time,
    postedAtMs: postedAtMs,
    isNew: value,
  );

  // The forum removes NEW on the next visit. Neither NEW nor title edits
  // should create a second copy of a known post.
  String get noticeKey => postId == null ? _topicKey : 'p:$threadId:$postId';
  String get _topicKey => 't:$threadId:$time:$author';

  /// Up to 1.3.2 an answer to my own post was also saved without its pid.
  String? get duplicateKey => postId == null ? null : _topicKey;
}

typedef PrivateMessage = ({
  String id,
  String time,
  Content content,
  bool mine,
  bool unread,
});
typedef InboxPage<T> = ({List<T> items, bool hasMore});

/// Opaque, short-lived reply authorization. Never persist it with the draft.
abstract interface class PrivateReplyTarget {
  String get owner;
  String get uid;
}

typedef PrivateConversation = ({
  PrivateReplyTarget target,
  List<PrivateMessage> messages,
  bool hasMore,
});

abstract interface class InboxForumAdapter implements ForumAdapter {
  InboxHint? get latestInboxHint;
  Stream<InboxHint> get inboxHints;

  Future<InboxPage<ConversationSummary>> fetchConversations(
    String owner, {
    int page = 1,
    ForumCancellation? cancellation,
  });
  Future<InboxPage<ThreadNotice>> fetchThreadNotices(
    String owner, {
    int page = 1,
    ForumCancellation? cancellation,
  });
  Future<PrivateConversation> fetchConversation(
    String owner,
    String uid, {
    int page = 1,
    ForumCancellation? cancellation,
  });
  Future<PrivateMessage> sendPrivateMessage(
    PrivateReplyTarget target,
    String markdown, {
    ForumCancellation? cancellation,
  });
}
