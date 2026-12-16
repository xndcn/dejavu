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
  String text,
});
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
