/// Forum-independent models for the logged-in user's own authored threads and
/// replies (`my.php?item=threads` & `my.php?item=posts`).
library;

/// Normalized publication status reported by forum activity lists.
enum MyActivityStatus {
  common,
  closed,
  pendingAudit,
  recycleBin,
  unknown;

  static MyActivityStatus parse(String? raw) {
    final trimmed = (raw ?? '').trim().toLowerCase();
    return switch (trimmed) {
      'common' || '正常' => MyActivityStatus.common,
      'close' || 'closed' || '关闭' => MyActivityStatus.closed,
      'aduit' || 'audit' || '待审核' || '审核中' => MyActivityStatus.pendingAudit,
      'recyclebin' || '回收站' => MyActivityStatus.recycleBin,
      _ => MyActivityStatus.unknown,
    };
  }

  /// Wire key accepted by Discuz! 7.2 `my.php?item=threads&filter=...`.
  String get discuzFilterValue => switch (this) {
    MyActivityStatus.common => 'common',
    MyActivityStatus.closed => 'close',
    MyActivityStatus.pendingAudit => 'aduit',
    MyActivityStatus.recycleBin => 'recyclebin',
    MyActivityStatus.unknown => '',
  };

  String get displayLabel => switch (this) {
    MyActivityStatus.common => '正常',
    MyActivityStatus.closed => '已关闭',
    MyActivityStatus.pendingAudit => '待审核',
    MyActivityStatus.recycleBin => '回收站',
    MyActivityStatus.unknown => '未知',
  };

  String get storageKey => switch (this) {
    MyActivityStatus.common => 'common',
    MyActivityStatus.closed => 'closed',
    MyActivityStatus.pendingAudit => 'pendingAudit',
    MyActivityStatus.recycleBin => 'recycleBin',
    MyActivityStatus.unknown => 'unknown',
  };

  static MyActivityStatus fromStorageKey(String? raw) => switch (raw) {
    'common' => MyActivityStatus.common,
    'closed' => MyActivityStatus.closed,
    'pendingAudit' => MyActivityStatus.pendingAudit,
    'recycleBin' => MyActivityStatus.recycleBin,
    _ => MyActivityStatus.unknown,
  };
}

/// A single thread authored by the current logged-in user (`my.php?item=threads`).
final class MyThreadEntry {
  const MyThreadEntry({
    required this.threadId,
    required this.title,
    required this.boardId,
    required this.boardName,
    this.status = MyActivityStatus.common,
    this.statusLabel = '正常',
    this.lastPosterName = '',
    this.lastPostAt,
    this.isLocked = false,
  });

  final String threadId;
  final String title;
  final String boardId;
  final String boardName;
  final MyActivityStatus status;
  final String statusLabel;
  final String lastPosterName;
  final DateTime? lastPostAt;
  final bool isLocked;

  @override
  bool operator ==(Object other) =>
      other is MyThreadEntry &&
      other.threadId == threadId &&
      other.title == title &&
      other.boardId == boardId &&
      other.boardName == boardName &&
      other.status == status &&
      other.statusLabel == statusLabel &&
      other.lastPosterName == lastPosterName &&
      other.lastPostAt == lastPostAt &&
      other.isLocked == isLocked;

  @override
  int get hashCode => Object.hash(
    threadId,
    title,
    boardId,
    boardName,
    status,
    statusLabel,
    lastPosterName,
    lastPostAt,
    isLocked,
  );
}

/// Paginated response for the current user's authored threads.
final class MyThreadsPage {
  MyThreadsPage({
    required List<MyThreadEntry> items,
    this.page = 1,
    this.totalPages = 1,
    this.nextPagePath,
    this.totalCount,
  }) : items = List<MyThreadEntry>.unmodifiable(items);

  final List<MyThreadEntry> items;
  final int page;
  final int totalPages;
  final String? nextPagePath;
  final int? totalCount;

  @override
  bool operator ==(Object other) {
    if (other is! MyThreadsPage) return false;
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

/// A single reply post authored by the current logged-in user (`my.php?item=posts`).
final class MyPostEntry {
  const MyPostEntry({
    required this.postId,
    required this.threadId,
    required this.threadTitle,
    required this.boardId,
    required this.boardName,
    this.excerpt = '',
    this.status = MyActivityStatus.common,
    this.statusLabel = '正常',
    this.postedAt,
    this.isLocked = false,
  });

  final String postId;
  final String threadId;
  final String threadTitle;
  final String boardId;
  final String boardName;
  final String excerpt;
  final MyActivityStatus status;
  final String statusLabel;
  final DateTime? postedAt;
  final bool isLocked;

  @override
  bool operator ==(Object other) =>
      other is MyPostEntry &&
      other.postId == postId &&
      other.threadId == threadId &&
      other.threadTitle == threadTitle &&
      other.boardId == boardId &&
      other.boardName == boardName &&
      other.excerpt == excerpt &&
      other.status == status &&
      other.statusLabel == statusLabel &&
      other.postedAt == postedAt &&
      other.isLocked == isLocked;

  @override
  int get hashCode => Object.hash(
    postId,
    threadId,
    threadTitle,
    boardId,
    boardName,
    excerpt,
    status,
    statusLabel,
    postedAt,
    isLocked,
  );
}

/// Paginated response for the current user's reply posts.
final class MyPostsPage {
  MyPostsPage({
    required List<MyPostEntry> items,
    this.page = 1,
    this.totalPages = 1,
    this.nextPagePath,
    this.totalCount,
  }) : items = List<MyPostEntry>.unmodifiable(items);

  final List<MyPostEntry> items;
  final int page;
  final int totalPages;
  final String? nextPagePath;
  final int? totalCount;

  @override
  bool operator ==(Object other) {
    if (other is! MyPostsPage) return false;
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
