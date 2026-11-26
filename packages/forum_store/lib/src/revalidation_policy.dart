/// Revalidation TTL rules (strict `>` comparison on boundaries).
final class RevalidationPolicy {
  const RevalidationPolicy({
    this.listFirstPageTtl = const Duration(seconds: 60),
    this.threadLastPageTtl = const Duration(minutes: 10),
    this.threadOtherPageTtl = const Duration(hours: 24),
  });

  final Duration listFirstPageTtl;
  final Duration threadLastPageTtl;
  final Duration threadOtherPageTtl;

  bool shouldRevalidateListPage({
    required int page,
    required DateTime? cachedAt,
    required DateTime now,
    required bool force,
    required bool missingSubforumNavigation,
  }) {
    if (force || cachedAt == null) return true;
    if (page == 1 && missingSubforumNavigation) return true;
    if (page > 1) return false;
    return now.difference(cachedAt) > listFirstPageTtl;
  }

  bool shouldRevalidateThreadPage({
    required bool isLastPage,
    required DateTime? cachedAt,
    required DateTime now,
    required bool force,
    int? listReplyCount,
    int? cachedLastFloor,
    DateTime? listLastPostAt,
    DateTime? cachedLastPostAt,
  }) {
    if (force || cachedAt == null) return true;
    if (isLastPage) {
      if (listReplyCount != null &&
          cachedLastFloor != null &&
          listReplyCount > cachedLastFloor - 1) {
        return true;
      }
      if (listLastPostAt != null &&
          cachedLastPostAt != null &&
          listLastPostAt.isAfter(cachedLastPostAt)) {
        return true;
      }
      return now.difference(cachedAt) > threadLastPageTtl;
    }
    return now.difference(cachedAt) > threadOtherPageTtl;
  }
}
