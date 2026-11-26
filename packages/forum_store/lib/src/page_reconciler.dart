import 'package:forum_core/forum_core.dart';

final class CachedPostSnapshot {
  const CachedPostSnapshot({
    required this.postId,
    required this.sortKey,
    required this.contentHash,
    required this.changedAt,
    required this.isDeleted,
  });

  final String postId;
  final int sortKey;
  final String contentHash;
  final DateTime? changedAt;
  final bool isDeleted;
}

final class ReconciledPost {
  const ReconciledPost({required this.post, required this.changedAt});

  final Post post;
  final DateTime? changedAt;
}

final class PageReconciliation {
  const PageReconciliation({
    required this.postsToUpsert,
    required this.deletedPostIds,
    required this.firstSortKey,
    required this.lastSortKey,
  });

  final List<ReconciledPost> postsToUpsert;
  final List<String> deletedPostIds;
  final int firstSortKey;
  final int lastSortKey;
}

/// Pure edit & deletion reconciler operating on monotonic `sortKey` bounds.
abstract final class PageReconciler {
  static PageReconciliation reconcile({
    required List<Post> freshPosts,
    required List<CachedPostSnapshot> existingInThread,
    required DateTime now,
  }) {
    if (freshPosts.isEmpty) {
      throw ArgumentError.value(freshPosts, 'freshPosts', 'must not be empty');
    }

    final existingById = <String, CachedPostSnapshot>{
      for (final item in existingInThread) item.postId: item,
    };

    var lo = freshPosts.first.sortKey;
    var hi = freshPosts.first.sortKey;
    final freshIds = <String>{};
    final upserts = <ReconciledPost>[];

    for (final post in freshPosts) {
      if (post.sortKey < lo) lo = post.sortKey;
      if (post.sortKey > hi) hi = post.sortKey;
      freshIds.add(post.id);

      final prev = existingById[post.id];
      DateTime? changedAt = prev?.changedAt;
      if (prev != null && prev.contentHash != post.contentHash) {
        changedAt = now;
      }
      upserts.add(
        ReconciledPost(
          post: post.copyWith(changedAt: changedAt, isDeleted: false),
          changedAt: changedAt,
        ),
      );
    }

    // Only posts strictly within (lo, hi) missing from this page are confirmed deleted.
    // Boundary and outside posts may merely have shifted to adjacent pages.
    final deletedIds = <String>[];
    for (final prev in existingInThread) {
      if (prev.sortKey > lo &&
          prev.sortKey < hi &&
          !freshIds.contains(prev.postId) &&
          !prev.isDeleted) {
        deletedIds.add(prev.postId);
      }
    }

    return PageReconciliation(
      postsToUpsert: List<ReconciledPost>.unmodifiable(upserts),
      deletedPostIds: List<String>.unmodifiable(deletedIds),
      firstSortKey: lo,
      lastSortKey: hi,
    );
  }
}
