import 'content.dart';
import 'forum_adapter.dart';

/// Counters observed on an ordinary authenticated page. These are hints,
/// independent of the NEW flags in the conversation list.
typedef InboxHint = ({String owner, int messages, int replies, int systems});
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

/// A moderation or account notice. Only highlighting has been captured, so
/// [message] keeps the forum's full wording and the other parts are optional.
/// The forum shows no NEW marker on these rows. Unread state has to come from
/// [InboxHint.systems] or [SystemNoticePage.unread].
typedef SystemNotice = ({
  String message,
  String? title,
  String? threadId,
  String actor,
  String action,
  String reason,
  String time,
  int? postedAtMs,
});

/// [unread] is the count printed on the page itself. Fetching it already
/// cleared that count on the forum, so it is reported only here.
typedef SystemNoticePage = ({
  List<SystemNotice> items,
  bool hasMore,
  int unread,
});

extension SystemNoticeIdentity on SystemNotice {
  // The wording is frozen when the event happens, including the old title.
  String get noticeKey => '$time:$message';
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
  Future<SystemNoticePage> fetchSystemNotices(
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
