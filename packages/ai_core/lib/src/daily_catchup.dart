import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:forum_core/forum_core.dart';

import 'citations.dart';
import 'intelligence_source.dart' show localDateKey;
import 'reader_memory.dart';
import 'step_ledger.dart';

const kCatchupSnapshotLookback = Duration(days: 7);
const int kFollowLookbackDays = 7;
const int kCardMaxFloors = 40;
const int kCardHeadFloors = 8;
const int kCardTailFloors = 12;
const int kCardMiddleFloors = 20;
const int kCardHeadRunes = 200;
const int kCardTailRunes = 80;
const int kMinCandidates = 3;
const int kHighActivityRepliesThreshold = 30;
const int kMaxModelPickedCards = 10;
const int kMaxFollowCards = 8;
const int kMinCardFloors = 3;
const int kRecapMaxMissedToModel = 30;
const int kRecapMaxMissedExcerpts = 10;
const int kRecapMaxMissedExcerptFloors = 10;
const int kRecapNetworkLookbackDays = 7;
const int kBriefMaxHydratedThreads = 24;
const int kBriefCoreHydratedThreads = 12;
const int kBriefMaxFreshThreads = 5;
const int kBriefHydrateFollowCap = 6;
const int kBriefHydrateFreshQuota = 10;
const int kBriefHydrateReplyQuota = 8;
const int kBriefMaxCatalogCandidates = 120;
const int kBriefMaxLeadStories = 4;
const int kBriefMaxQuickScan = 6;
const int kBriefMaxSerendipity = 2;

/// Local-calendar catchup time window `[fromMs, toMs]` (strictly `(fromMs, toMs]` for activity).
final class CatchupWindow {
  const CatchupWindow({
    required this.dateKey,
    required this.fromMs,
    required this.toMs,
    required this.todayStartMs,
  });

  final String dateKey;
  final int fromMs;
  final int toMs;
  final int todayStartMs;

  bool get startsAtMidnight => fromMs <= todayStartMs;

  bool hasPriorPost(Iterable<Post> posts) => posts.any(
    (p) =>
        !p.isDeleted &&
        p.postedAt.millisecondsSinceEpoch > 0 &&
        p.postedAt.millisecondsSinceEpoch <= fromMs,
  );
}

/// Metadata for classifying one candidate without materializing post bodies.
/// A missing entry in a batch means no live cached posts.
final class CatchupCacheStats {
  const CatchupCacheStats({
    this.opMs,
    this.hasPriorPost = false,
    this.windowPostCount = 0,
  });

  final int? opMs;
  final bool hasPriorPost;
  final int windowPostCount;

  static CatchupCacheStats? fromPosts(
    Iterable<Post> posts,
    CatchupWindow window,
  ) {
    int? opMs;
    var prior = false;
    var count = 0;
    var found = false;
    for (final p in posts) {
      if (p.isDeleted) continue;
      found = true;
      final ms = p.postedAt.millisecondsSinceEpoch;
      if (ms <= 0) continue;
      if (p.floor == 1 && (opMs == null || ms < opMs)) opMs = ms;
      if (ms <= window.fromMs) {
        prior = true;
      } else if (ms <= window.toMs) {
        count++;
      }
    }
    return found
        ? CatchupCacheStats(
            opMs: opMs,
            hasPriorPost: prior,
            windowPostCount: count,
          )
        : null;
  }
}

/// Computes today's catchup window in local timezone:
/// `windowStart = max(todayStart, lastEditionToMs ?? todayStart)`
/// `windowEnd   = nowLocal`
CatchupWindow computeCatchupWindow({
  required DateTime nowLocal,
  int? lastEditionToMs,
}) {
  final local = nowLocal.toLocal();
  final todayStart = DateTime(local.year, local.month, local.day);
  final todayStartMs = todayStart.toUtc().millisecondsSinceEpoch;
  final nowMs = local.toUtc().millisecondsSinceEpoch;
  var fromMs = lastEditionToMs != null && lastEditionToMs > todayStartMs
      ? lastEditionToMs
      : todayStartMs;
  if (fromMs > nowMs) {
    fromMs = nowMs;
  }
  return CatchupWindow(
    dateKey: localDateKey(local),
    fromMs: fromMs,
    toMs: nowMs,
    todayStartMs: todayStartMs,
  );
}

/// Computes the exact local-calendar day window `(dayStartMs, dayEndMs]` for a `YYYY-MM-DD` key.
({int startMs, int endMs}) dayWindowMsForDateKey(String dateKey) {
  final parts = dateKey.split('-');
  if (parts.length != 3) {
    throw ArgumentError.value(dateKey, 'dateKey', 'Expected YYYY-MM-DD');
  }
  final y = int.parse(parts[0]);
  final m = int.parse(parts[1]);
  final d = int.parse(parts[2]);
  final start = DateTime(y, m, d);
  final end = DateTime(y, m, d + 1);
  return (
    startMs: start.toUtc().millisecondsSinceEpoch,
    endMs: end.toUtc().millisecondsSinceEpoch,
  );
}

/// Decision D6: thread has activity in `(window.fromMs, window.toMs]` and is not sticky.
/// Brand-new 0-reply threads created inside the window have `lastPostAt` in window and qualify.
bool isActiveInWindow(ThreadSummary thread, CatchupWindow window) {
  if (thread.isSticky) return false;
  final lastMs = thread.lastPostAt.toUtc().millisecondsSinceEpoch;
  return lastMs > window.fromMs && lastMs <= window.toMs;
}

/// Snapshot point `(tsMs, replyCount)` used for estimating window reply delta.
final class ThreadReplySnapshot {
  const ThreadReplySnapshot({required this.tsMs, required this.replyCount});

  final int tsMs;
  final int replyCount;
}

bool _isDateOnlyMidnight(DateTime utc) =>
    utc.microsecondsSinceEpoch % Duration.microsecondsPerDay == 0;

String catchupCreatedDateKey(DateTime createdDate) =>
    threadCreationDay(createdDate);

/// Shared by Stage 0 and the offline hub. Never infer OP time from a
/// sparse cache whose first visible post has no explicit floor number.
bool isNewCatchupThread({
  required ThreadSummary thread,
  required CatchupWindow window,
  required bool hasPriorPost,
  int? opMs,
  int? prevMaxTid,
  bool previouslyCovered = false,
  bool hasPriorSnapshot = false,
}) {
  final maxTid = window.startsAtMidnight ? null : prevMaxTid;
  return inferNewThread(
        thread: thread,
        firstPostInWindow: opMs != null && opMs > 0
            ? opMs > window.fromMs && opMs <= window.toMs
            : null,
        knownBefore: hasPriorPost || previouslyCovered || hasPriorSnapshot,
        fromDay: window.dateKey,
        throughDay: window.dateKey,
        previousMaxTid: maxTid,
      ) ??
      (maxTid == null &&
          catchupCreatedDateKey(thread.createdDate) == window.dateKey);
}

/// Estimates new replies in `(window.fromMs, window.toMs]` using the priority chain (§3.1):
/// 1. `replyCount` minus latest snapshot with `tsMs <= window.fromMs`
/// 2. Thread created in window -> `replyCount`. For date-only incremental
///    candidates, opt in only on previously synced boards and unreported tids.
/// 3. Cached posts with `postedAt ∈ (window.fromMs, window.toMs]`
/// 4. Otherwise `null` (never fabricate a number).
int? estimateWindowReplies({
  required ThreadSummary thread,
  required CatchupWindow window,
  List<ThreadReplySnapshot> snapshots = const <ThreadReplySnapshot>[],
  List<Post> cachedPosts = const <Post>[],
  DateTime? opPostedAt,
  bool assumeNewTodayWhenUnseen = false,
  bool? isNewInWindow,
  int? cachedWindowPostCount,
}) {
  // 1. Latest snapshot at or before window start
  ThreadReplySnapshot? baseline;
  for (final snap in snapshots) {
    if (snap.tsMs > 0 && snap.tsMs <= window.fromMs) {
      if (baseline == null || snap.tsMs > baseline.tsMs) {
        baseline = snap;
      }
    }
  }
  if (baseline != null) {
    final diff = thread.replyCount - baseline.replyCount;
    if (diff >= 0) return diff;
  }

  if (isNewInWindow == true) return thread.replyCount;
  if (isNewInWindow == null) {
    // 2. Thread created inside window
    final opMs = opPostedAt?.toUtc().millisecondsSinceEpoch;
    if (opMs != null && opMs > window.fromMs && opMs <= window.toMs) {
      return thread.replyCount;
    }
    final createdUtc = thread.createdDate.toUtc();
    final createdMs = createdUtc.millisecondsSinceEpoch;
    if (!_isDateOnlyMidnight(createdUtc)) {
      if (createdMs > window.fromMs && createdMs <= window.toMs) {
        return thread.replyCount;
      }
    } else if (localDateKey(createdUtc) == window.dateKey) {
      // Discuz 7.2 date-only createdDate is UTC midnight of the forum calendar day.
      if (window.startsAtMidnight ||
          (assumeNewTodayWhenUnseen &&
              baseline == null &&
              opMs == null &&
              !window.hasPriorPost(cachedPosts))) {
        return thread.replyCount;
      }
    }
  }
  // 3. Cached posts with postedAt in window
  if (cachedWindowPostCount != null) {
    return cachedWindowPostCount > 0 ? cachedWindowPostCount : null;
  }
  if (cachedPosts.isNotEmpty) {
    final inWindow = cachedPosts.where((p) {
      if (p.isDeleted) return false;
      final ms = p.postedAt.toUtc().millisecondsSinceEpoch;
      return ms > window.fromMs && ms <= window.toMs;
    }).length;
    if (inWindow > 0) return inWindow;
  }

  // 4. Unknown -> null
  return null;
}

/// Minimal read-state summary needed by pure-Dart follow & floor-range calculations.
final class ThreadReadCursor {
  const ThreadReadCursor({
    required this.lastOpenedAtMs,
    this.lastReadPostId,
    this.lastReadSortKey,
    this.lastReadReplyCount,
    this.lastTailPage,
    this.lastReadFloor,
    this.activeSeconds = 0,
    this.origin = ReadOrigin.feed,
    this.fullSeconds = '',
    this.interacted = false,
  });

  final int lastOpenedAtMs;
  final String? lastReadPostId;
  final int? lastReadSortKey;
  final int? lastReadReplyCount;
  final int? lastTailPage;
  final int? lastReadFloor;
  final int activeSeconds;
  final ReadOrigin origin;
  final String fullSeconds;
  final bool interacted;
  ReadIntent get intent => classifyRead(
    origin: origin,
    seconds: activeSeconds,
    fullSeconds: fullSeconds,
    interacted: interacted,
  );

  bool get isBounce => intent.bounce;

  bool _precedes(Post post) {
    if (lastReadSortKey != null) return post.sortKey > lastReadSortKey!;
    // A count-only cursor includes the OP. Opening time can precede posts
    // that were read during the same visit.
    final floor =
        lastReadFloor ??
        (lastReadReplyCount == null ? null : lastReadReplyCount! + 1);
    if (floor != null && post.floor != null) {
      return post.floor! > floor;
    }
    return post.postedAt.millisecondsSinceEpoch > lastOpenedAtMs;
  }

  bool hasNoUnreadTail(ThreadSummary thread, List<Post> cachedPosts) {
    final live = cachedPosts.where((p) => !p.isDeleted);
    // Even a sparse page can prove a remaining unread post. Ineligibility for
    // follow-up must never turn that positive evidence into READ.
    if (live.any(_precedes)) return false;
    if (live.length >= thread.replyCount + 1) return true;
    if (lastReadReplyCount != null) {
      return thread.replyCount <= lastReadReplyCount!;
    }
    if (lastReadFloor != null) {
      return thread.replyCount + 1 <= lastReadFloor!;
    }
    if (lastReadSortKey != null) {
      return false;
    }
    return lastOpenedAtMs >= thread.lastPostAt.millisecondsSinceEpoch;
  }
}

/// §3.3: Thread is in "following" (你在追的) iff:
/// - `read_state` exists with `lastOpenedAtMs` within recent 7 days of `window.toMs`
/// - Thread is active in `window`
/// - At least 1 new floor exists after read cursor and within `window`.
bool isFollowingCandidate({
  required ThreadSummary thread,
  required CatchupWindow window,
  required ThreadReadCursor? readCursor,
  List<Post> cachedPosts = const <Post>[],
  bool muted = false,
  int lookbackDays = kFollowLookbackDays,
}) {
  if (readCursor == null || muted || !readCursor.intent.canFollow) return false;
  if (!isActiveInWindow(thread, window)) return false;

  final lookbackMs = Duration(days: lookbackDays).inMilliseconds;
  final ageMs = window.toMs - readCursor.lastOpenedAtMs;
  if (ageMs < 0 || ageMs > lookbackMs) return false;
  // If cached posts are available, check directly for any post in window after read cursor.
  final livePosts = cachedPosts.where((p) => !p.isDeleted).toList();
  if (livePosts.isNotEmpty) {
    final hasNewInWindow = livePosts.any((p) {
      final ms = p.postedAt.toUtc().millisecondsSinceEpoch;
      if (ms <= window.fromMs || ms > window.toMs) return false;
      return readCursor._precedes(p);
    });
    if (hasNewInWindow) return true;
    // If cached posts already reach current replyCount + 1 and none matched, no new floor.
    if (livePosts.length >= thread.replyCount + 1) {
      return false;
    }
  }

  // Metadata-based check when tail posts are not yet cached.
  if (readCursor.lastReadReplyCount != null) {
    return thread.replyCount > readCursor.lastReadReplyCount!;
  }
  return thread.lastPostAt.toUtc().millisecondsSinceEpoch >
      readCursor.lastOpenedAtMs;
}

/// Computed inclusive floor range `[fromFloor, toFloor]` for a catchup card.
final class CardFloorRange {
  const CardFloorRange({required this.fromFloor, required this.toFloor});

  final int fromFloor;
  final int toFloor;

  int get count => toFloor - fromFloor + 1;

  @override
  bool operator ==(Object other) =>
      other is CardFloorRange &&
      other.fromFloor == fromFloor &&
      other.toFloor == toFloor;

  @override
  int get hashCode => Object.hash(fromFloor, toFloor);
}

/// §3.4:
/// `fromFloor = max(readCursorFloor + 1, prevCardToFloor + 1, firstWindowFloor)`
/// `toFloor   = highestKnownFloor`
/// Returns `null` if no valid floors remain (`fromFloor > toFloor`).
CardFloorRange? computeCardFloorRange({
  int? readCursorFloor,
  int? prevCardToFloor,
  required int firstWindowFloor,
  required int highestKnownFloor,
}) {
  final afterRead = readCursorFloor != null ? readCursorFloor + 1 : 1;
  final afterPrevCard = prevCardToFloor != null ? prevCardToFloor + 1 : 1;
  final fromFloor = math.max(
    math.max(afterRead, afterPrevCard),
    math.max(1, firstWindowFloor),
  );
  if (fromFloor > highestKnownFloor) return null;
  return CardFloorRange(fromFloor: fromFloor, toFloor: highestKnownFloor);
}

/// Resolves a 1-based floor number for each live post sorted by `sortKey`.
/// When [includeDeleted] is true, deleted posts are retained in the returned
/// list (used for floor invalidation checks so deleted floors are detected).
List<({int floor, Post post})> resolvePostFloors(
  List<Post> posts, {
  bool includeDeleted = false,
}) {
  final sorted =
      (includeDeleted
            ? posts.toList()
            : posts.where((p) => !p.isDeleted).toList())
        ..sort((a, b) => a.sortKey.compareTo(b.sortKey));
  final result = <({int floor, Post post})>[];
  var nextFloor = 1;
  for (final post in sorted) {
    final f = (post.floor != null && post.floor! >= 1)
        ? post.floor!
        : nextFloor;
    result.add((floor: f, post: post));
    nextFloor = math.max(nextFloor + 1, f + 1);
  }
  return result;
}

/// §3.4: Selects at most [maxFloors] (default 40) posts from [windowPosts] (already sorted by floor).
/// Keeps first 8 and last 12; from middle selects 20 ranked by quote-reference count then own text length,
/// then re-sorts ascending by floor.
List<({int floor, Post post})> selectCardFloors(
  List<({int floor, Post post})> windowPosts, {
  int maxFloors = kCardMaxFloors,
  int headCount = kCardHeadFloors,
  int tailCount = kCardTailFloors,
}) {
  if (windowPosts.length <= maxFloors) {
    return List<({int floor, Post post})>.of(windowPosts);
  }
  final sorted = List<({int floor, Post post})>.of(windowPosts)
    ..sort((a, b) => a.floor.compareTo(b.floor));

  final safeHead = math.min(headCount, sorted.length);
  final safeTail = math.min(tailCount, sorted.length - safeHead);
  final middleBudget = math.max(0, maxFloors - safeHead - safeTail);

  final head = sorted.sublist(0, safeHead);
  final tail = sorted.sublist(sorted.length - safeTail);
  final middle = sorted.sublist(safeHead, sorted.length - safeTail);

  // Count how many posts in the window quote each post (by postId or #floor).
  final floorByPostId = <String, int>{
    for (final entry in sorted) entry.post.id: entry.floor,
  };
  final quotedCounts = <int, int>{};
  for (final entry in sorted) {
    final citedFloors = <int>{};
    for (final block in entry.post.content.blocks) {
      if (block is QuoteBlock && block.postId != null) {
        final target = floorByPostId[block.postId!];
        if (target != null && target != entry.floor) {
          citedFloors.add(target);
        }
      } else if (block is TextBlock) {
        for (final inline in block.inlines) {
          if (inline is PostRefInline) {
            final target = floorByPostId[inline.postId];
            if (target != null && target != entry.floor) {
              citedFloors.add(target);
            }
          }
        }
      }
    }
    for (final f in citedFloors) {
      quotedCounts[f] = (quotedCounts[f] ?? 0) + 1;
    }
  }

  final rankedMiddle =
      List<({int floor, Post post, int quotes, int len})>.of(
        middle.map(
          (m) => (
            floor: m.floor,
            post: m.post,
            quotes: quotedCounts[m.floor] ?? 0,
            len: extractOwnPlainText(m.post).runes.length,
          ),
        ),
      )..sort((a, b) {
        final qCmp = b.quotes.compareTo(a.quotes);
        if (qCmp != 0) return qCmp;
        final lCmp = b.len.compareTo(a.len);
        if (lCmp != 0) return lCmp;
        return a.floor.compareTo(b.floor);
      });

  final selected = <({int floor, Post post})>[
    ...head,
    for (final m in rankedMiddle.take(middleBudget))
      (floor: m.floor, post: m.post),
    ...tail,
  ]..sort((a, b) => a.floor.compareTo(b.floor));

  return selected;
}

/// Extracts only the post author's OWN text (all [QuoteBlock]s removed).
/// Segments separated by quote blocks are joined with `\u0000` when [preserveQuoteBoundary]
/// is true so quote verification never falsely matches across a stripped quote block.
String extractOwnPlainText(Post post, {bool preserveQuoteBoundary = false}) {
  final sep = preserveQuoteBoundary ? '\u0000' : ' ';
  final segments = <String>[];
  final current = StringBuffer();

  void flush() {
    final s = current.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    if (s.isNotEmpty) segments.add(s);
    current.clear();
  }

  for (final block in post.content.blocks) {
    if (block is QuoteBlock) {
      flush();
      continue;
    }
    final text = _blockOwnText(block);
    if (text.isNotEmpty) {
      if (current.isNotEmpty) current.write(' ');
      current.write(text);
    }
  }
  flush();
  return segments.join(sep);
}

String _blockOwnText(Block block) {
  switch (block) {
    case QuoteBlock():
      return '';
    case TextBlock():
      final buf = StringBuffer();
      for (final inline in block.inlines) {
        switch (inline) {
          case TextRun(:final text):
            buf.write(text);
          case EmojiInline(:final code):
            buf.write(code);
          case PostRefInline(:final label):
            buf.write(label);
          case MentionInline(:final name):
            buf.write('@$name');
          case FallbackInline(:final text):
            buf.write(text);
        }
      }
      return buf.toString();
    case CodeBlock(:final code):
      return code;
    case ImageBlock():
      return '';
    case EmbedBlock():
      return '';
    case FileBlock(:final filename):
      return filename;
    case NoticeBlock(:final text):
      return text;
    case FallbackBlock(:final text):
      return text;
  }
}

/// Clips [text] to `head 200 runes + '…' + tail 80 runes` (§3.4).
String clipCatchupText(
  String text, {
  int headRunes = kCardHeadRunes,
  int tailRunes = kCardTailRunes,
}) {
  final normalized = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  final runes = normalized.runes.toList();
  if (runes.length <= headRunes + tailRunes) {
    return normalized;
  }
  final head = String.fromCharCodes(runes.take(headRunes)).trimRight();
  final tail = String.fromCharCodes(
    runes.skip(runes.length - tailRunes),
  ).trimLeft();
  return '$head…$tail';
}

/// Formats a post body for catchup card / recap LLM input (§3.4):
/// Replaces [QuoteBlock] with `〔引 #n〕` (when floor resolved) or `〔引〕`,
/// marks images as `〔图〕`, clips to head 200 + tail 80 runes.
String formatCatchupPostBody(
  Post post, {
  Map<String, int> floorByPostId = const <String, int>{},
  int headRunes = kCardHeadRunes,
  int tailRunes = kCardTailRunes,
}) {
  final parts = <String>[];
  for (final block in post.content.blocks) {
    switch (block) {
      case QuoteBlock(:final postId):
        final floor = postId != null ? floorByPostId[postId] : null;
        parts.add(floor != null ? '〔引 #$floor〕' : '〔引〕');
      case ImageBlock():
        parts.add('〔图〕');
      case EmbedBlock(:final kind):
        parts.add(kind == EmbedKind.video ? '〔视频〕' : '〔链接〕');
      case FileBlock(:final filename):
        parts.add('〔附件:$filename〕');
      default:
        final t = _blockOwnText(block).replaceAll(RegExp(r'\s+'), ' ').trim();
        if (t.isNotEmpty) parts.add(t);
    }
  }
  return clipCatchupText(
    parts.join(' '),
    headRunes: headRunes,
    tailRunes: tailRunes,
  );
}

/// Formats a single floor line for catchup card input (§3.4):
/// `#41 14:29：正文` or `#41 14:29【楼主】：正文` (no username to save tokens).
String formatCatchupFloorLine({
  required int floor,
  required Post post,
  String? opAuthorId,
  Map<String, int> floorByPostId = const <String, int>{},
}) {
  final line = formatCatchupFloorParts(
    floor: floor,
    post: post,
    opAuthorId: opAuthorId,
    floorByPostId: floorByPostId,
  );
  return '${line.prefix}${line.body}';
}

/// Keep the floor, time and author marker outside the reply text budget.
({String prefix, String body}) formatCatchupFloorParts({
  required int floor,
  required Post post,
  String? opAuthorId,
  Map<String, int> floorByPostId = const <String, int>{},
}) {
  final local = post.postedAt.toLocal();
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  final isOp =
      opAuthorId != null &&
      opAuthorId.isNotEmpty &&
      post.authorId == opAuthorId;
  final opTag = isOp ? '【楼主】' : '';
  final body = formatCatchupPostBody(post, floorByPostId: floorByPostId);
  return (prefix: '#$floor $hh:$mm$opTag：', body: body);
}

/// Computes deterministic sha256 cache key for a catchup card (§3.5):
/// `(siteId, threadId, fromFloor, toFloor, floorsDigest, promptHash)`.
String computeCardCacheKey({
  required String siteId,
  required String threadId,
  required int fromFloor,
  required int toFloor,
  required List<({int floor, String contentHash})> floorHashes,
  required String promptHash,
}) {
  final sorted = List<({int floor, String contentHash})>.of(floorHashes)
    ..sort((a, b) => a.floor.compareTo(b.floor));
  final floorsJoined = sorted
      .map((e) => '${e.floor}:${e.contentHash}')
      .join('|');
  final floorsDigest = sha256.convert(utf8.encode(floorsJoined)).toString();
  final keySource =
      '$siteId|$threadId|$fromFloor|$toFloor|$floorsDigest|$promptHash';
  return sha256.convert(utf8.encode(keySource)).toString().substring(0, 32);
}

/// Checks whether a persisted card's referenced floors were deleted or modified (§3.5).
bool isCardInvalidated(
  CatchupCard card,
  Map<int, ({String contentHash, bool isDeleted})> currentFloors,
) {
  if (card.status != 'ok') return false;
  if (card.floorContentHashes.isEmpty) return false;
  final referenced = <int>{
    for (final pt in card.points) ...pt.floors,
    for (final ps in card.positions) ...ps.floors,
    if (card.jumpToFloor != null) card.jumpToFloor!,
  };
  for (final f in referenced) {
    final recordedHash = card.floorContentHashes[f];
    if (recordedHash == null) continue;
    final current = currentFloors[f];
    if (current == null) continue;
    if (current.isDeleted || current.contentHash != recordedHash) {
      return true;
    }
  }
  return false;
}

// ============================================================================
// Pure-Dart Immutable Storage Models (§5)
// ============================================================================

/// Root catchup & recap payload persisted inside `LivingArtifactPayload.catchup`
/// (under `payload_json['catchup']`, zero Drift schema migration).
final class DailyCatchupPayload {
  const DailyCatchupPayload({
    this.schema = 1,
    this.seenUpToMs = 0,
    this.editions = const <CatchupEdition>[],
    this.recap,
    this.dismissedCardIds = const <String>{},
  });

  final int schema;
  final int seenUpToMs;

  /// Editions ordered ascending by [CatchupEdition.toMs].
  final List<CatchupEdition> editions;

  /// Frozen day recap (past dates only).
  final DayRecap? recap;

  /// Card IDs marked "已追平" by the user.
  final Set<String> dismissedCardIds;

  int? get lastEditionToMs => editions.isEmpty ? null : editions.last.toMs;

  bool get hasUnseenEditions => editions.any((e) => e.toMs > seenUpToMs);

  /// Finds the latest card generated for [threadId] across today's editions.
  CatchupCard? latestCardForThread(String threadId) {
    for (var i = editions.length - 1; i >= 0; i--) {
      final ed = editions[i];
      for (var j = ed.cards.length - 1; j >= 0; j--) {
        final c = ed.cards[j];
        if (c.threadId == threadId &&
            (c.status == 'ok' || c.status == 'zeroToken')) {
          return c;
        }
      }
    }
    return null;
  }

  /// Finds a cached card by [cacheKey] across existing editions.
  CatchupCard? findCardByCacheKey(String cacheKey) {
    for (var i = editions.length - 1; i >= 0; i--) {
      for (final c in editions[i].cards) {
        if (c.cacheKey == cacheKey && c.status == 'ok') {
          return c;
        }
      }
    }
    return null;
  }

  /// A quiet window (or one containing only low tids) cannot lower the mark.
  int? get maxObservedTid {
    int? result;
    for (final edition in editions) {
      final tid = edition.maxObservedTid ?? edition.inferredMaxTid;
      if (tid != null && (result == null || tid > result)) result = tid;
    }
    return result;
  }

  /// Generated stories across today's editions, independent of reader visits.
  Set<String> get cardSeenThreadIds => <String>{
    for (final ed in editions) ...<String>[
      for (final c in ed.cards)
        if (c.status == 'ok') c.threadId,
      if (ed.brief != null) ...<String>[
        for (final f in ed.brief!.followUpdates) f.threadId,
        for (final s in ed.brief!.leadStories) ...s.threadIds,
        for (final f in ed.brief!.freshThreads) ...f.threadIds,
        for (final q in ed.brief!.quickScan) q.threadId,
        for (final sr in ed.brief!.serendipity) ...sr.threadIds,
      ],
    ],
  };
  DailyCatchupPayload copyWith({
    int? schema,
    int? seenUpToMs,
    List<CatchupEdition>? editions,
    DayRecap? recap,
    bool clearRecap = false,
    Set<String>? dismissedCardIds,
  }) => DailyCatchupPayload(
    schema: schema ?? this.schema,
    seenUpToMs: seenUpToMs ?? this.seenUpToMs,
    editions: editions ?? this.editions,
    recap: clearRecap ? null : (recap ?? this.recap),
    dismissedCardIds: dismissedCardIds ?? this.dismissedCardIds,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'schema': schema,
    'seenUpToMs': seenUpToMs,
    if (editions.isNotEmpty)
      'editions': editions.map((e) => e.toJson()).toList(),
    if (recap != null) 'recap': recap!.toJson(),
    if (dismissedCardIds.isNotEmpty)
      'dismissedCardIds': dismissedCardIds.toList(),
  };

  factory DailyCatchupPayload.fromJson(Map<String, dynamic> json) {
    final parsedEditions =
        (json['editions'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map((m) => CatchupEdition.fromJson(m.cast<String, dynamic>()))
            .toList() ??
        const <CatchupEdition>[];
    return DailyCatchupPayload(
      schema: (json['schema'] as num?)?.toInt() ?? 1,
      seenUpToMs: (json['seenUpToMs'] as num?)?.toInt() ?? 0,
      editions: parsedEditions,
      recap: json['recap'] is Map
          ? DayRecap.fromJson((json['recap'] as Map).cast<String, dynamic>())
          : null,
      dismissedCardIds:
          (json['dismissedCardIds'] as List?)
              ?.map((e) => e.toString())
              .where((s) => s.isNotEmpty)
              .toSet() ??
          const <String>{},
    );
  }
}

final class CatchupEdition implements AiRunReceipt {
  const CatchupEdition({
    this.streamingActiveSection,
    required this.id,
    required this.fromMs,
    required this.toMs,
    required this.createdAtMs,
    required this.kind,
    this.partial = false,
    this.statusLine,
    this.topics = const <CatchupTopic>[],
    this.cards = const <CatchupCard>[],
    this.rest = const <CatchupRestRow>[],
    this.brief,
    this.triageFellBack = false,
    this.runId,
    this.model = '',
    this.syncedBoardIds = const <String>[],
    this.candidateCount = 0,
    this.cacheHits = 0,
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.steps = const <AiStepEntry>[],
    this.elapsedMs = 0,
    this.auditSummary = '',
    this.maxObservedTid,
    this.newThreadCount = 0,
    this.repliedThreadCount = 0,
    this.hydratedCount,
  });

  final int? hydratedCount;
  final int repliedThreadCount;
  final int newThreadCount;
  final int? maxObservedTid;
  final String id;
  final int fromMs;
  final int toMs;
  final int createdAtMs;

  /// `'brief'` | `'cards'` | `'quiet'`
  final String kind;
  final bool partial;

  /// Only populated in transient previews. Never serialized.
  final String? streamingActiveSection;
  final String? statusLine;
  final List<CatchupTopic> topics;
  final List<CatchupCard> cards;
  final List<CatchupRestRow> rest;
  final CatchupBriefEdition? brief;
  final bool triageFellBack;
  final String? runId;
  final String model;
  final List<String> syncedBoardIds;
  final int candidateCount;
  final int cacheHits;
  final int promptTokens;
  final int completionTokens;
  @override
  final List<AiStepEntry> steps;
  @override
  final int elapsedMs;
  @override
  final String auditSummary;
  bool get isQuiet => kind == 'quiet';
  bool get isBrief => brief != null;
  bool get hasActivityBreakdown => newThreadCount + repliedThreadCount > 0;

  int? get inferredMaxTid {
    int? result;
    for (final id in [
      for (final t in brief?.threadRefs.values ?? const <BriefThreadRef>[])
        t.threadId,
      for (final t in rest) t.threadId,
      for (final t in cards) t.threadId,
    ]) {
      final tid = int.tryParse(id);
      if (tid != null && tid > (result ?? 0)) result = tid;
    }
    return result;
  }

  CatchupEdition copyWith({
    bool clearMaxObservedTid = false,
    int? hydratedCount,
    int? repliedThreadCount,
    int? newThreadCount,
    int? maxObservedTid,
    String? id,
    int? fromMs,
    int? toMs,
    int? createdAtMs,
    String? kind,
    bool? partial,
    String? statusLine,
    bool clearStatusLine = false,
    List<CatchupTopic>? topics,
    List<CatchupCard>? cards,
    List<CatchupRestRow>? rest,
    CatchupBriefEdition? brief,
    bool clearBrief = false,
    bool? triageFellBack,
    String? runId,
    String? model,
    List<String>? syncedBoardIds,
    int? candidateCount,
    int? cacheHits,
    int? promptTokens,
    int? completionTokens,
    List<AiStepEntry>? steps,
    int? elapsedMs,
    String? auditSummary,
  }) => CatchupEdition(
    hydratedCount: hydratedCount ?? this.hydratedCount,
    repliedThreadCount: repliedThreadCount ?? this.repliedThreadCount,
    newThreadCount: newThreadCount ?? this.newThreadCount,
    maxObservedTid: clearMaxObservedTid
        ? null
        : maxObservedTid ?? this.maxObservedTid,
    id: id ?? this.id,
    fromMs: fromMs ?? this.fromMs,
    toMs: toMs ?? this.toMs,
    createdAtMs: createdAtMs ?? this.createdAtMs,
    kind: kind ?? this.kind,
    partial: partial ?? this.partial,
    statusLine: clearStatusLine ? null : (statusLine ?? this.statusLine),
    topics: topics ?? this.topics,
    cards: cards ?? this.cards,
    rest: rest ?? this.rest,
    brief: clearBrief ? null : (brief ?? this.brief),
    triageFellBack: triageFellBack ?? this.triageFellBack,
    runId: runId ?? this.runId,
    model: model ?? this.model,
    syncedBoardIds: syncedBoardIds ?? this.syncedBoardIds,
    candidateCount: candidateCount ?? this.candidateCount,
    cacheHits: cacheHits ?? this.cacheHits,
    promptTokens: promptTokens ?? this.promptTokens,
    completionTokens: completionTokens ?? this.completionTokens,
    steps: steps ?? this.steps,
    elapsedMs: elapsedMs ?? this.elapsedMs,
    auditSummary: auditSummary ?? this.auditSummary,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    if (hydratedCount != null) 'hydratedCount': hydratedCount,
    if (repliedThreadCount > 0) 'repliedThreadCount': repliedThreadCount,
    if (newThreadCount > 0) 'newThreadCount': newThreadCount,
    if (maxObservedTid != null) 'maxObservedTid': maxObservedTid,
    'id': id,
    'fromMs': fromMs,
    'toMs': toMs,
    'createdAtMs': createdAtMs,
    'kind': kind,
    if (partial) 'partial': partial,
    if (statusLine != null) 'statusLine': statusLine,
    if (topics.isNotEmpty) 'topics': topics.map((t) => t.toJson()).toList(),
    if (cards.isNotEmpty) 'cards': cards.map((c) => c.toJson()).toList(),
    if (rest.isNotEmpty) 'rest': rest.map((r) => r.toJson()).toList(),
    if (brief != null) 'brief': brief!.toJson(),
    if (triageFellBack) 'triageFellBack': triageFellBack,
    if (runId != null && runId!.isNotEmpty) 'runId': runId,
    if (model.isNotEmpty) 'model': model,
    if (syncedBoardIds.isNotEmpty) 'syncedBoardIds': syncedBoardIds,
    if (candidateCount > 0) 'candidateCount': candidateCount,
    if (cacheHits > 0) 'cacheHits': cacheHits,
    if (promptTokens > 0) 'promptTokens': promptTokens,
    if (completionTokens > 0) 'completionTokens': completionTokens,
    if (steps.isNotEmpty) 'steps': steps.map((s) => s.toJson()).toList(),
    if (elapsedMs > 0) 'elapsedMs': elapsedMs,
    if (auditSummary.isNotEmpty) 'auditSummary': auditSummary,
  };

  factory CatchupEdition.fromJson(Map<String, dynamic> json) => CatchupEdition(
    hydratedCount: int.tryParse(json['hydratedCount']?.toString() ?? ''),
    repliedThreadCount:
        int.tryParse(json['repliedThreadCount']?.toString() ?? '') ?? 0,
    newThreadCount: int.tryParse(json['newThreadCount']?.toString() ?? '') ?? 0,
    maxObservedTid: int.tryParse(json['maxObservedTid']?.toString() ?? ''),
    id: json['id']?.toString() ?? '',
    fromMs: (json['fromMs'] as num?)?.toInt() ?? 0,
    toMs: (json['toMs'] as num?)?.toInt() ?? 0,
    createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
    kind: json['kind']?.toString() ?? 'cards',
    partial: json['partial'] == true,
    statusLine: json['statusLine']?.toString(),
    topics:
        (json['topics'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map((m) => CatchupTopic.fromJson(m.cast<String, dynamic>()))
            .toList() ??
        const <CatchupTopic>[],
    cards:
        (json['cards'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map((m) => CatchupCard.fromJson(m.cast<String, dynamic>()))
            .toList() ??
        const <CatchupCard>[],
    rest:
        (json['rest'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map((m) => CatchupRestRow.fromJson(m.cast<String, dynamic>()))
            .toList() ??
        const <CatchupRestRow>[],
    brief: json['brief'] is Map
        ? CatchupBriefEdition.fromJson(
            (json['brief'] as Map).cast<String, dynamic>(),
          )
        : null,
    triageFellBack: json['triageFellBack'] == true,
    runId: json['runId']?.toString(),
    model: json['model']?.toString() ?? '',
    syncedBoardIds:
        (json['syncedBoardIds'] as List?)
            ?.map((e) => e.toString())
            .where((s) => s.isNotEmpty)
            .toList() ??
        const <String>[],
    candidateCount: (json['candidateCount'] as num?)?.toInt() ?? 0,
    cacheHits: (json['cacheHits'] as num?)?.toInt() ?? 0,
    promptTokens: (json['promptTokens'] as num?)?.toInt() ?? 0,
    completionTokens: (json['completionTokens'] as num?)?.toInt() ?? 0,
    steps: _decodeStepEntries(json['steps']),
    elapsedMs: (json['elapsedMs'] as num?)?.toInt() ?? 0,
    auditSummary: json['auditSummary']?.toString() ?? '',
  );
}

// ── Unified Editorial Brief Models (v6.0 Pyramid + Narrative + Serendipity) ──

/// Thread reference metadata resolved for inline `[T#]` / `[T#楼]` chips in a
/// [CatchupBriefEdition].
final class BriefThreadRef {
  const BriefThreadRef({
    required this.ref,
    required this.threadId,
    required this.boardId,
    required this.title,
    this.windowReplies,
    this.coveredMaxFloor,
    this.postIdByFloor = const <int, String>{},
    this.isNewInWindow = false,
    this.createdDateKey,
    this.totalReplies,
    this.authorName,
    this.lastPostAtMs,
    this.readCursorFloor,
    this.following = false,
  });

  final bool following;
  final int? readCursorFloor;
  final int? lastPostAtMs;
  final String? authorName;
  final int? totalReplies;
  final String? createdDateKey;
  final bool isNewInWindow;
  final String ref;
  final String threadId;
  final String boardId;
  final String title;
  final int? windowReplies;

  /// Highest floor number covered by this edition for [threadId], used by
  /// subsequent same-day incremental catchup runs to avoid re-feeding old floors.
  final int? coveredMaxFloor;
  final Map<int, String> postIdByFloor;

  Map<String, Object?> toJson() => <String, Object?>{
    if (following) 'following': following,
    if (readCursorFloor != null) 'readCursorFloor': readCursorFloor,
    if (lastPostAtMs != null) 'lastPostAtMs': lastPostAtMs,
    if (authorName != null) 'authorName': authorName,
    if (totalReplies != null) 'totalReplies': totalReplies,
    if (createdDateKey != null) 'createdDateKey': createdDateKey,
    if (isNewInWindow) 'isNewInWindow': isNewInWindow,
    'ref': ref,
    'threadId': threadId,
    'boardId': boardId,
    'title': title,
    if (windowReplies != null) 'windowReplies': windowReplies,
    if (coveredMaxFloor != null && coveredMaxFloor! > 0)
      'coveredMaxFloor': coveredMaxFloor,
    if (postIdByFloor.isNotEmpty)
      'postIdByFloor': <String, String>{
        for (final e in postIdByFloor.entries) '${e.key}': e.value,
      },
  };

  factory BriefThreadRef.fromJson(Map<String, dynamic> json) => BriefThreadRef(
    following: json['following'] == true,
    readCursorFloor: int.tryParse(json['readCursorFloor']?.toString() ?? ''),
    lastPostAtMs: int.tryParse(json['lastPostAtMs']?.toString() ?? ''),
    authorName: json['authorName']?.toString(),
    totalReplies: int.tryParse(json['totalReplies']?.toString() ?? ''),
    createdDateKey: json['createdDateKey']?.toString(),
    isNewInWindow: json['isNewInWindow'] == true,
    ref: json['ref']?.toString() ?? '',
    threadId: json['threadId']?.toString() ?? '',
    boardId: json['boardId']?.toString() ?? '',
    title: json['title']?.toString() ?? '',
    windowReplies: (json['windowReplies'] as num?)?.toInt(),
    coveredMaxFloor: (json['coveredMaxFloor'] as num?)?.toInt(),
    postIdByFloor: _decodeIntStringMap(json['postIdByFloor']),
  );
}

final class BriefFollowUpdate {
  const BriefFollowUpdate({
    required this.ref,
    required this.threadId,
    required this.boardId,
    required this.title,
    required this.update,
    required this.jumpFloor,
    this.jumpPostId,
    this.readCursorFloor,
    this.windowReplies = 0,
  });

  final String ref;
  final String threadId;
  final String boardId;
  final String title;
  final String update;
  final int jumpFloor;
  final String? jumpPostId;
  final int? readCursorFloor;
  final int windowReplies;

  Map<String, Object?> toJson() => <String, Object?>{
    'ref': ref,
    'threadId': threadId,
    'boardId': boardId,
    'title': title,
    'update': update,
    'jumpFloor': jumpFloor,
    if (jumpPostId != null && jumpPostId!.isNotEmpty) 'jumpPostId': jumpPostId,
    if (readCursorFloor != null) 'readCursorFloor': readCursorFloor,
    if (windowReplies > 0) 'windowReplies': windowReplies,
  };

  factory BriefFollowUpdate.fromJson(Map<String, dynamic> json) =>
      BriefFollowUpdate(
        ref: json['ref']?.toString() ?? '',
        threadId: json['threadId']?.toString() ?? '',
        boardId: json['boardId']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        update: json['update']?.toString() ?? '',
        jumpFloor: (json['jumpFloor'] as num?)?.toInt() ?? 1,
        jumpPostId: json['jumpPostId']?.toString(),
        readCursorFloor: (json['readCursorFloor'] as num?)?.toInt(),
        windowReplies: (json['windowReplies'] as num?)?.toInt() ?? 0,
      );
}

final class BriefLeadSide {
  const BriefLeadSide({required this.label, required this.view});

  final String label;
  final String view;

  Map<String, Object?> toJson() => <String, Object?>{
    'label': label,
    'view': view,
  };

  factory BriefLeadSide.fromJson(Map<String, dynamic> json) => BriefLeadSide(
    label: json['label']?.toString() ?? '',
    view: json['view']?.toString() ?? '',
  );
}

final class BriefLeadPick {
  const BriefLeadPick({
    required this.ref,
    required this.threadId,
    required this.boardId,
    required this.title,
    required this.label,
    required this.jumpFloor,
    this.jumpPostId,
  });

  final String ref;
  final String threadId;
  final String boardId;
  final String title;
  final String label;
  final int jumpFloor;
  final String? jumpPostId;

  Map<String, Object?> toJson() => <String, Object?>{
    'ref': ref,
    'threadId': threadId,
    'boardId': boardId,
    'title': title,
    'label': label,
    'jumpFloor': jumpFloor,
    if (jumpPostId != null && jumpPostId!.isNotEmpty) 'jumpPostId': jumpPostId,
  };

  factory BriefLeadPick.fromJson(Map<String, dynamic> json) => BriefLeadPick(
    ref: json['ref']?.toString() ?? '',
    threadId: json['threadId']?.toString() ?? '',
    boardId: json['boardId']?.toString() ?? '',
    title: json['title']?.toString() ?? '',
    label: json['label']?.toString() ?? '',
    jumpFloor: (json['jumpFloor'] as num?)?.toInt() ?? 1,
    jumpPostId: json['jumpPostId']?.toString(),
  );
}

final class BriefLeadStory {
  const BriefLeadStory({
    required this.headline,
    this.kicker = '',
    required this.tag,
    this.isUpdate = false,
    required this.threadRefs,
    required this.threadIds,
    required this.prose,
    this.takeaway = '',
    this.sides = const <BriefLeadSide>[],
    this.picks = const <BriefLeadPick>[],
  });

  final String headline;
  final String kicker;
  final String tag;

  /// Whether this lead story is a same-day follow-up (`update`) to an earlier
  /// edition's story with material new facts, reversals, or OP updates.
  final bool isUpdate;
  final List<String> threadRefs;
  final List<String> threadIds;
  final String prose;
  final String takeaway;
  final List<BriefLeadSide> sides;
  final List<BriefLeadPick> picks;

  Map<String, Object?> toJson() => <String, Object?>{
    'headline': headline,
    if (kicker.isNotEmpty) 'kicker': kicker,
    'tag': tag,
    if (isUpdate) 'isUpdate': true,
    'threadRefs': threadRefs,
    'threadIds': threadIds,
    'prose': prose,
    if (takeaway.isNotEmpty) 'takeaway': takeaway,
    if (sides.isNotEmpty) 'sides': sides.map((s) => s.toJson()).toList(),
    if (picks.isNotEmpty) 'picks': picks.map((p) => p.toJson()).toList(),
  };

  factory BriefLeadStory.fromJson(Map<String, dynamic> json) => BriefLeadStory(
    headline: json['headline']?.toString() ?? '',
    kicker: json['kicker']?.toString() ?? '',
    tag: json['tag']?.toString() ?? '议题聚合',
    isUpdate: json['isUpdate'] == true || json['is_update'] == true,
    threadRefs:
        (json['threadRefs'] as List?)
            ?.map((e) => e.toString())
            .where((s) => s.isNotEmpty)
            .toList() ??
        const <String>[],
    threadIds:
        (json['threadIds'] as List?)
            ?.map((e) => e.toString())
            .where((s) => s.isNotEmpty)
            .toList() ??
        const <String>[],
    prose: json['prose']?.toString() ?? '',
    takeaway: json['takeaway']?.toString() ?? '',
    sides:
        (json['sides'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map((m) => BriefLeadSide.fromJson(m.cast<String, dynamic>()))
            .toList() ??
        const <BriefLeadSide>[],
    picks:
        (json['picks'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map((m) => BriefLeadPick.fromJson(m.cast<String, dynamic>()))
            .toList() ??
        const <BriefLeadPick>[],
  );
}

/// Keep the original anchor for old archives and row taps. Secondary
/// destinations come from verified in-text citations, never model titles.
mixin BriefShortSources {
  String get ref;
  String get threadId;
  String get boardId;
  String get title;
  int get jumpFloor;
  String? get jumpPostId;
  List<BriefLeadPick> get related;

  Iterable<String> get threadIds sync* {
    yield threadId;
    for (final p in related) {
      yield p.threadId;
    }
  }

  Iterable<BriefLeadPick> get sources sync* {
    yield BriefLeadPick(
      ref: ref,
      threadId: threadId,
      boardId: boardId,
      title: title,
      label: title,
      jumpFloor: jumpFloor,
      jumpPostId: jumpPostId,
    );
    yield* related;
  }
}

List<BriefLeadPick> _relatedSources(Map<String, dynamic> json) =>
    (json['related'] as List?)
        ?.whereType<Map<String, dynamic>>()
        .map(BriefLeadPick.fromJson)
        .toList() ??
    const [];

final class BriefFreshThreadItem with BriefShortSources {
  const BriefFreshThreadItem({
    required this.ref,
    required this.threadId,
    required this.boardId,
    required this.title,
    required this.tag,
    required this.gist,
    this.jumpFloor = 1,
    this.replyCount = 0,
    this.related = const [],
    this.jumpPostId,
  });

  @override
  final List<BriefLeadPick> related;
  @override
  final String ref;
  @override
  final String threadId;
  @override
  final String boardId;
  @override
  final String title;
  final String tag;
  final String gist;
  @override
  final int jumpFloor;
  final int replyCount;
  @override
  final String? jumpPostId;

  Map<String, Object?> toJson() => <String, Object?>{
    if (related.isNotEmpty) 'related': related.map((p) => p.toJson()).toList(),
    'ref': ref,
    'threadId': threadId,
    'boardId': boardId,
    'title': title,
    'tag': tag,
    'gist': gist,
    'jumpFloor': jumpFloor,
    'replyCount': replyCount,
    if (jumpPostId != null && jumpPostId!.isNotEmpty) 'jumpPostId': jumpPostId,
  };

  factory BriefFreshThreadItem.fromJson(Map<String, dynamic> json) =>
      BriefFreshThreadItem(
        related: _relatedSources(json),
        ref: json['ref']?.toString() ?? '',
        threadId: json['threadId']?.toString() ?? '',
        boardId: json['boardId']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        tag: json['tag']?.toString() ?? '讨论',
        gist: json['gist']?.toString() ?? '',
        jumpFloor: (json['jumpFloor'] as num?)?.toInt() ?? 1,
        replyCount: (json['replyCount'] as num?)?.toInt() ?? 0,
        jumpPostId: json['jumpPostId']?.toString(),
      );
}

final class BriefQuickScanItem {
  const BriefQuickScanItem({
    required this.ref,
    required this.threadId,
    required this.boardId,
    required this.title,
    required this.tag,
    required this.oneLiner,
    required this.jumpFloor,
    this.jumpPostId,
  });

  final String ref;
  final String threadId;
  final String boardId;
  final String title;
  final String tag;
  final String oneLiner;
  final int jumpFloor;
  final String? jumpPostId;

  Map<String, Object?> toJson() => <String, Object?>{
    'ref': ref,
    'threadId': threadId,
    'boardId': boardId,
    'title': title,
    'tag': tag,
    'oneLiner': oneLiner,
    'jumpFloor': jumpFloor,
    if (jumpPostId != null && jumpPostId!.isNotEmpty) 'jumpPostId': jumpPostId,
  };

  factory BriefQuickScanItem.fromJson(Map<String, dynamic> json) =>
      BriefQuickScanItem(
        ref: json['ref']?.toString() ?? '',
        threadId: json['threadId']?.toString() ?? '',
        boardId: json['boardId']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        tag: json['tag']?.toString() ?? '讨论',
        oneLiner: json['oneLiner']?.toString() ?? '',
        jumpFloor: (json['jumpFloor'] as num?)?.toInt() ?? 1,
        jumpPostId: json['jumpPostId']?.toString(),
      );
}

final class BriefSerendipityItem with BriefShortSources {
  const BriefSerendipityItem({
    required this.ref,
    required this.threadId,
    required this.boardId,
    required this.title,
    required this.angle,
    required this.whyOutside,
    String? topic,
    required this.jumpFloor,
    this.related = const [],
    this.jumpPostId,
  }) : _topic = topic;
  final String? _topic;
  String get topic => shortReadTopic(_topic, title);
  @override
  final List<BriefLeadPick> related;
  @override
  final String ref;
  @override
  final String threadId;
  @override
  final String boardId;
  @override
  final String title;
  final String angle;
  final String whyOutside;
  @override
  final int jumpFloor;
  @override
  final String? jumpPostId;

  Map<String, Object?> toJson() => <String, Object?>{
    if (related.isNotEmpty) 'related': related.map((p) => p.toJson()).toList(),
    'ref': ref,
    'threadId': threadId,
    'boardId': boardId,
    'title': title,
    'angle': angle,
    'whyOutside': whyOutside,
    'topic': topic,
    'jumpFloor': jumpFloor,
    if (jumpPostId != null && jumpPostId!.isNotEmpty) 'jumpPostId': jumpPostId,
  };

  factory BriefSerendipityItem.fromJson(Map<String, dynamic> json) =>
      BriefSerendipityItem(
        related: _relatedSources(json),
        ref: json['ref']?.toString() ?? '',
        threadId: json['threadId']?.toString() ?? '',
        boardId: json['boardId']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        angle: json['angle']?.toString() ?? '',
        topic: json['topic']?.toString(),
        whyOutside: json['whyOutside']?.toString() ?? '',
        jumpFloor: (json['jumpFloor'] as num?)?.toInt() ?? 1,
        jumpPostId: json['jumpPostId']?.toString(),
      );
}

/// Structured hybrid front-page brief for a single catchup edition:
/// Pulse + Follow strip (with quiet follows) + Narrative Lead Stories +
/// Single-line Quick Scan + Serendipity ("破茧一隅").
final class CatchupBriefEdition {
  const CatchupBriefEdition({
    required this.pulse,
    this.isDelta = false,
    this.followUpdates = const <BriefFollowUpdate>[],
    this.quietFollowRefs = const <BriefThreadRef>[],
    this.leadStories = const <BriefLeadStory>[],
    this.freshThreads = const <BriefFreshThreadItem>[],
    this.quickScan = const <BriefQuickScanItem>[],
    this.serendipity = const <BriefSerendipityItem>[],
    this.threadRefs = const <String, BriefThreadRef>{},
    this.imageRefs = const <String, AiCitationSource>{},
    this.droppedClaims = 0,
    this.droppedReasons = const <String>[],
  });

  final String pulse;

  /// `false` for the first brief edition of the day ("今日气象"), `true` for
  /// subsequent same-day incremental catchup runs ("本窗变化" / delta triage).
  final bool isDelta;
  final List<BriefFollowUpdate> followUpdates;
  final List<BriefThreadRef> quietFollowRefs;
  final List<BriefLeadStory> leadStories;
  final List<BriefFreshThreadItem> freshThreads;
  final List<BriefQuickScanItem> quickScan;
  final List<BriefSerendipityItem> serendipity;
  final Map<String, BriefThreadRef> threadRefs;
  final Map<String, AiCitationSource> imageRefs;
  final int droppedClaims;
  final List<String> droppedReasons;

  int get scanCount => freshThreads.length + quickScan.length;

  /// Source registration alone does not mean a thread was featured.
  Map<String, String> get featuredByTid => {
    for (final item in quietFollowRefs) item.threadId: '追更',
    for (final item in serendipity)
      for (final id in item.threadIds) id: '破茧',
    for (final item in quickScan) item.threadId: '速览',
    for (final item in freshThreads)
      for (final id in item.threadIds) id: '新帖首发',
    for (final item in followUpdates) item.threadId: '追更',
    for (final story in leadStories)
      for (final tid in story.threadIds) tid: '头条深读',
  };

  Map<String, Object?> toJson() => <String, Object?>{
    'pulse': pulse,
    if (isDelta) 'isDelta': true,
    if (followUpdates.isNotEmpty)
      'followUpdates': followUpdates.map((e) => e.toJson()).toList(),
    if (quietFollowRefs.isNotEmpty)
      'quietFollowRefs': quietFollowRefs.map((e) => e.toJson()).toList(),
    if (leadStories.isNotEmpty)
      'leadStories': leadStories.map((e) => e.toJson()).toList(),
    if (freshThreads.isNotEmpty)
      'freshThreads': freshThreads.map((e) => e.toJson()).toList(),
    if (quickScan.isNotEmpty)
      'quickScan': quickScan.map((e) => e.toJson()).toList(),
    if (serendipity.isNotEmpty)
      'serendipity': serendipity.map((e) => e.toJson()).toList(),
    if (threadRefs.isNotEmpty)
      'threadRefs': <String, Object?>{
        for (final e in threadRefs.entries) e.key: e.value.toJson(),
      },
    if (imageRefs.isNotEmpty)
      'imageRefs': <String, Object?>{
        for (final e in imageRefs.entries) e.key: e.value.toJson(),
      },
    if (droppedClaims > 0) 'droppedClaims': droppedClaims,
    if (droppedReasons.isNotEmpty) 'droppedReasons': droppedReasons,
  };

  factory CatchupBriefEdition.fromJson(Map<String, dynamic> json) {
    final rawRefs = json['threadRefs'];
    final rawImages = json['imageRefs'];
    final parsedRefs = <String, BriefThreadRef>{};
    if (rawRefs is Map) {
      for (final e in rawRefs.entries) {
        if (e.value is Map) {
          parsedRefs[e.key.toString()] = BriefThreadRef.fromJson(
            (e.value as Map).cast<String, dynamic>(),
          );
        }
      }
    }
    return CatchupBriefEdition(
      pulse: json['pulse']?.toString() ?? '',
      isDelta: json['isDelta'] == true || json['is_delta'] == true,
      followUpdates:
          (json['followUpdates'] as List?)
              ?.whereType<Map<dynamic, dynamic>>()
              .map((m) => BriefFollowUpdate.fromJson(m.cast<String, dynamic>()))
              .toList() ??
          const <BriefFollowUpdate>[],
      quietFollowRefs:
          (json['quietFollowRefs'] as List?)
              ?.whereType<Map<dynamic, dynamic>>()
              .map((m) => BriefThreadRef.fromJson(m.cast<String, dynamic>()))
              .toList() ??
          const <BriefThreadRef>[],
      leadStories:
          (json['leadStories'] as List?)
              ?.whereType<Map<dynamic, dynamic>>()
              .map((m) => BriefLeadStory.fromJson(m.cast<String, dynamic>()))
              .toList() ??
          const <BriefLeadStory>[],
      freshThreads:
          (json['freshThreads'] is List ? json['freshThreads'] as List : null)
              ?.whereType<Map<dynamic, dynamic>>()
              .map(
                (m) => BriefFreshThreadItem.fromJson(m.cast<String, dynamic>()),
              )
              .take(kBriefMaxFreshThreads)
              .toList() ??
          const <BriefFreshThreadItem>[],
      quickScan:
          (json['quickScan'] as List?)
              ?.whereType<Map<dynamic, dynamic>>()
              .map(
                (m) => BriefQuickScanItem.fromJson(m.cast<String, dynamic>()),
              )
              .toList() ??
          const <BriefQuickScanItem>[],
      serendipity:
          (json['serendipity'] as List?)
              ?.whereType<Map<dynamic, dynamic>>()
              .map(
                (m) => BriefSerendipityItem.fromJson(m.cast<String, dynamic>()),
              )
              .toList() ??
          const <BriefSerendipityItem>[],
      threadRefs: parsedRefs,
      imageRefs: <String, AiCitationSource>{
        if (rawImages is Map)
          for (final e in rawImages.entries)
            if (e.value is Map)
              e.key.toString(): AiCitationSource.fromJson(
                (e.value as Map).cast<String, dynamic>(),
              ),
      },
      droppedClaims: (json['droppedClaims'] as num?)?.toInt() ?? 0,
      droppedReasons:
          (json['droppedReasons'] as List?)
              ?.map((e) => e.toString())
              .where((s) => s.isNotEmpty)
              .toList() ??
          const <String>[],
    );
  }
}

final class CatchupTopic {
  const CatchupTopic({
    required this.id,
    required this.headline,
    required this.reason,
    required this.threadIds,
  });

  final String id;
  final String headline;
  final String reason;
  final List<String> threadIds;

  CatchupTopic copyWith({
    String? id,
    String? headline,
    String? reason,
    List<String>? threadIds,
  }) => CatchupTopic(
    id: id ?? this.id,
    headline: headline ?? this.headline,
    reason: reason ?? this.reason,
    threadIds: threadIds ?? this.threadIds,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'headline': headline,
    'reason': reason,
    'threadIds': threadIds,
  };

  factory CatchupTopic.fromJson(Map<String, dynamic> json) => CatchupTopic(
    id: json['id']?.toString() ?? '',
    headline: json['headline']?.toString() ?? '',
    reason: json['reason']?.toString() ?? '',
    threadIds:
        (json['threadIds'] as List?)
            ?.map((e) => e.toString())
            .where((s) => s.isNotEmpty)
            .toList() ??
        const <String>[],
  );
}

final class CardPoint {
  const CardPoint({required this.text, required this.floors});

  final String text;
  final List<int> floors;

  CardPoint copyWith({String? text, List<int>? floors}) =>
      CardPoint(text: text ?? this.text, floors: floors ?? this.floors);

  Map<String, Object?> toJson() => <String, Object?>{
    'text': text,
    'floors': floors,
  };

  factory CardPoint.fromJson(Map<String, dynamic> json) {
    final rawFloors = (json['floors'] ?? json['refs']) as List?;
    return CardPoint(
      text: json['text']?.toString() ?? '',
      floors:
          rawFloors
              ?.map((e) => (e is num) ? e.toInt() : int.tryParse(e.toString()))
              .whereType<int>()
              .toList() ??
          const <int>[],
    );
  }
}

final class CardPosition {
  const CardPosition({
    required this.stance,
    required this.floors,
    required this.quote,
    this.minority = false,
  });

  final String stance;
  final List<int> floors;
  final String quote;
  final bool minority;

  CardPosition copyWith({
    String? stance,
    List<int>? floors,
    String? quote,
    bool? minority,
  }) => CardPosition(
    stance: stance ?? this.stance,
    floors: floors ?? this.floors,
    quote: quote ?? this.quote,
    minority: minority ?? this.minority,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'stance': stance,
    'floors': floors,
    'quote': quote,
    'minority': minority,
  };

  factory CardPosition.fromJson(Map<String, dynamic> json) {
    final rawFloors = (json['floors'] ?? json['refs']) as List?;
    return CardPosition(
      stance: json['stance']?.toString() ?? '',
      floors:
          rawFloors
              ?.map((e) => (e is num) ? e.toInt() : int.tryParse(e.toString()))
              .whereType<int>()
              .toList() ??
          const <int>[],
      quote: json['quote']?.toString() ?? '',
      minority: json['minority'] == true,
    );
  }
}

final class CatchupCard {
  const CatchupCard({
    required this.id,
    required this.threadId,
    required this.boardId,
    required this.title,
    required this.fromFloor,
    required this.toFloor,
    required this.windowReplies,
    this.following = false,
    this.readCursorFloor,
    this.cacheKey = '',
    this.status = 'ok',
    this.verdict,
    this.gist,
    this.turn,
    this.points = const <CardPoint>[],
    this.positions = const <CardPosition>[],
    this.jumpToFloor,
    this.postIdByFloor = const <int, String>{},
    this.droppedClaims = 0,
    this.droppedReasons = const <String>[],
    this.errorMessage,
    this.floorContentHashes = const <int, String>{},
    this.debugInputPreview,
    this.debugRawOutput,
  });

  static String cardId(String threadId, int fromFloor, int toFloor) =>
      '$threadId:$fromFloor-$toFloor';

  final String id;
  final String threadId;
  final String boardId;
  final String title;
  final int fromFloor;
  final int toFloor;
  final int windowReplies;
  final bool following;
  final int? readCursorFloor;
  final String cacheKey;

  /// `'ok'` | `'zeroToken'` | `'failed'` | `'invalidated'`
  final String status;

  /// `'substantive'` | `'minor'` | `'none'`
  final String? verdict;
  final String? gist;
  final String? turn;
  final List<CardPoint> points;
  final List<CardPosition> positions;
  final int? jumpToFloor;
  final Map<int, String> postIdByFloor;
  final int droppedClaims;
  final List<String> droppedReasons;
  final String? errorMessage;
  final Map<int, String> floorContentHashes;
  final String? debugInputPreview;
  final String? debugRawOutput;

  CatchupCard copyWith({
    String? id,
    String? threadId,
    String? boardId,
    String? title,
    int? fromFloor,
    int? toFloor,
    int? windowReplies,
    bool? following,
    int? readCursorFloor,
    String? cacheKey,
    String? status,
    String? verdict,
    String? gist,
    String? turn,
    bool clearTurn = false,
    List<CardPoint>? points,
    List<CardPosition>? positions,
    int? jumpToFloor,
    Map<int, String>? postIdByFloor,
    int? droppedClaims,
    List<String>? droppedReasons,
    String? errorMessage,
    bool clearErrorMessage = false,
    Map<int, String>? floorContentHashes,
    String? debugInputPreview,
    String? debugRawOutput,
  }) => CatchupCard(
    id: id ?? this.id,
    threadId: threadId ?? this.threadId,
    boardId: boardId ?? this.boardId,
    title: title ?? this.title,
    fromFloor: fromFloor ?? this.fromFloor,
    toFloor: toFloor ?? this.toFloor,
    windowReplies: windowReplies ?? this.windowReplies,
    following: following ?? this.following,
    readCursorFloor: readCursorFloor ?? this.readCursorFloor,
    cacheKey: cacheKey ?? this.cacheKey,
    status: status ?? this.status,
    verdict: verdict ?? this.verdict,
    gist: gist ?? this.gist,
    turn: clearTurn ? null : (turn ?? this.turn),
    points: points ?? this.points,
    positions: positions ?? this.positions,
    jumpToFloor: jumpToFloor ?? this.jumpToFloor,
    postIdByFloor: postIdByFloor ?? this.postIdByFloor,
    droppedClaims: droppedClaims ?? this.droppedClaims,
    droppedReasons: droppedReasons ?? this.droppedReasons,
    errorMessage: clearErrorMessage
        ? null
        : (errorMessage ?? this.errorMessage),
    floorContentHashes: floorContentHashes ?? this.floorContentHashes,
    debugInputPreview: debugInputPreview ?? this.debugInputPreview,
    debugRawOutput: debugRawOutput ?? this.debugRawOutput,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'threadId': threadId,
    'boardId': boardId,
    'title': title,
    'fromFloor': fromFloor,
    'toFloor': toFloor,
    'windowReplies': windowReplies,
    if (following) 'following': following,
    if (readCursorFloor != null) 'readCursorFloor': readCursorFloor,
    if (cacheKey.isNotEmpty) 'cacheKey': cacheKey,
    'status': status,
    if (verdict != null) 'verdict': verdict,
    if (gist != null) 'gist': gist,
    if (turn != null) 'turn': turn,
    if (points.isNotEmpty) 'points': points.map((p) => p.toJson()).toList(),
    if (positions.isNotEmpty)
      'positions': positions.map((p) => p.toJson()).toList(),
    if (jumpToFloor != null) 'jumpToFloor': jumpToFloor,
    if (postIdByFloor.isNotEmpty)
      'postIdByFloor': <String, String>{
        for (final e in postIdByFloor.entries) '${e.key}': e.value,
      },
    if (droppedClaims > 0) 'droppedClaims': droppedClaims,
    if (droppedReasons.isNotEmpty) 'droppedReasons': droppedReasons,
    if (errorMessage != null) 'errorMessage': errorMessage,
    if (floorContentHashes.isNotEmpty)
      'floorContentHashes': <String, String>{
        for (final e in floorContentHashes.entries) '${e.key}': e.value,
      },
    if (debugInputPreview != null) 'debugInputPreview': debugInputPreview,
    if (debugRawOutput != null) 'debugRawOutput': debugRawOutput,
  };

  factory CatchupCard.fromJson(Map<String, dynamic> json) => CatchupCard(
    id: json['id']?.toString() ?? '',
    threadId: json['threadId']?.toString() ?? '',
    boardId: json['boardId']?.toString() ?? '',
    title: json['title']?.toString() ?? '',
    fromFloor: (json['fromFloor'] as num?)?.toInt() ?? 1,
    toFloor: (json['toFloor'] as num?)?.toInt() ?? 1,
    windowReplies: (json['windowReplies'] as num?)?.toInt() ?? 0,
    following: json['following'] == true,
    readCursorFloor: (json['readCursorFloor'] as num?)?.toInt(),
    cacheKey: json['cacheKey']?.toString() ?? '',
    status: json['status']?.toString() ?? 'ok',
    verdict: json['verdict']?.toString(),
    gist: json['gist']?.toString(),
    turn: json['turn']?.toString(),
    points:
        (json['points'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map((m) => CardPoint.fromJson(m.cast<String, dynamic>()))
            .toList() ??
        const <CardPoint>[],
    positions:
        (json['positions'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map((m) => CardPosition.fromJson(m.cast<String, dynamic>()))
            .toList() ??
        const <CardPosition>[],
    jumpToFloor: (json['jumpToFloor'] as num?)?.toInt(),
    postIdByFloor: _decodeIntStringMap(json['postIdByFloor']),
    droppedClaims: (json['droppedClaims'] as num?)?.toInt() ?? 0,
    droppedReasons:
        (json['droppedReasons'] as List?)
            ?.map((e) => e.toString())
            .where((s) => s.isNotEmpty)
            .toList() ??
        const <String>[],
    errorMessage: json['errorMessage']?.toString(),
    floorContentHashes: _decodeIntStringMap(json['floorContentHashes']),
    debugInputPreview: json['debugInputPreview']?.toString(),
    debugRawOutput: json['debugRawOutput']?.toString(),
  );
}

final class CatchupRestRow {
  const CatchupRestRow({
    required this.threadId,
    required this.title,
    required this.boardId,
    this.windowReplies,
    required this.lastPostAtMs,
    this.following = false,
    this.readCursorFloor,
    this.isNewInWindow = false,
    this.createdDateKey,
    this.totalReplies,
    this.authorName,
  });

  final String? authorName;
  final int? totalReplies;
  final String? createdDateKey;
  final bool isNewInWindow;
  final String threadId;
  final String title;
  final String boardId;
  final int? windowReplies;
  final int lastPostAtMs;
  final bool following;
  final int? readCursorFloor;

  CatchupRestRow copyWith({
    String? authorName,
    int? totalReplies,
    String? createdDateKey,
    bool? isNewInWindow,
    String? threadId,
    String? title,
    String? boardId,
    int? windowReplies,
    bool clearWindowReplies = false,
    int? lastPostAtMs,
    bool? following,
    int? readCursorFloor,
  }) => CatchupRestRow(
    authorName: authorName ?? this.authorName,
    totalReplies: totalReplies ?? this.totalReplies,
    createdDateKey: createdDateKey ?? this.createdDateKey,
    isNewInWindow: isNewInWindow ?? this.isNewInWindow,
    threadId: threadId ?? this.threadId,
    title: title ?? this.title,
    boardId: boardId ?? this.boardId,
    windowReplies: clearWindowReplies
        ? null
        : (windowReplies ?? this.windowReplies),
    lastPostAtMs: lastPostAtMs ?? this.lastPostAtMs,
    following: following ?? this.following,
    readCursorFloor: readCursorFloor ?? this.readCursorFloor,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    if (authorName != null) 'authorName': authorName,
    if (totalReplies != null) 'totalReplies': totalReplies,
    if (createdDateKey != null) 'createdDateKey': createdDateKey,
    if (isNewInWindow) 'isNewInWindow': isNewInWindow,
    'threadId': threadId,
    'title': title,
    'boardId': boardId,
    if (windowReplies != null) 'windowReplies': windowReplies,
    'lastPostAtMs': lastPostAtMs,
    if (following) 'following': following,
    if (readCursorFloor != null) 'readCursorFloor': readCursorFloor,
  };

  factory CatchupRestRow.fromJson(Map<String, dynamic> json) => CatchupRestRow(
    authorName: json['authorName']?.toString(),
    totalReplies: int.tryParse(json['totalReplies']?.toString() ?? ''),
    createdDateKey: json['createdDateKey']?.toString(),
    isNewInWindow: json['isNewInWindow'] == true,
    threadId: (json['threadId'] ?? json['tid'])?.toString() ?? '',
    title: json['title']?.toString() ?? '',
    boardId: json['boardId']?.toString() ?? '',
    windowReplies: (json['windowReplies'] as num?)?.toInt(),
    lastPostAtMs:
        ((json['lastPostAtMs'] ?? json['lastPostAt']) as num?)?.toInt() ?? 0,
    following: json['following'] == true,
    readCursorFloor: (json['readCursorFloor'] as num?)?.toInt(),
  );
}

// ── DayRecap (Frozen Past-Day Recap) ─────────────────────────────────────────

final class RecapReadUpdate {
  const RecapReadUpdate({
    required this.ref,
    required this.threadId,
    required this.boardId,
    required this.title,
    required this.verdict,
    required this.after,
    this.badge = '',
    this.jumpToFloor,
    this.afterReplies = 0,
    this.readCursorFloor,
    this.postIdByFloor = const <int, String>{},
  });

  final String ref;
  final String threadId;
  final String boardId;
  final String title;

  /// `'substantive'` | `'minor'`
  final String verdict;
  final String after;

  /// Optional closure tag e.g. `'有结论'` | `'楼主更新'` | `'关键方案'`.
  final String badge;
  final int? jumpToFloor;
  final int afterReplies;
  final int? readCursorFloor;
  final Map<int, String> postIdByFloor;

  RecapReadUpdate copyWith({
    String? ref,
    String? threadId,
    String? boardId,
    String? title,
    String? verdict,
    String? after,
    String? badge,
    int? jumpToFloor,
    int? afterReplies,
    int? readCursorFloor,
    Map<int, String>? postIdByFloor,
  }) => RecapReadUpdate(
    ref: ref ?? this.ref,
    threadId: threadId ?? this.threadId,
    boardId: boardId ?? this.boardId,
    title: title ?? this.title,
    verdict: verdict ?? this.verdict,
    after: after ?? this.after,
    badge: badge ?? this.badge,
    jumpToFloor: jumpToFloor ?? this.jumpToFloor,
    afterReplies: afterReplies ?? this.afterReplies,
    readCursorFloor: readCursorFloor ?? this.readCursorFloor,
    postIdByFloor: postIdByFloor ?? this.postIdByFloor,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'ref': ref,
    'threadId': threadId,
    'boardId': boardId,
    'title': title,
    'verdict': verdict,
    'after': after,
    if (badge.isNotEmpty) 'badge': badge,
    if (jumpToFloor != null) 'jumpToFloor': jumpToFloor,
    if (afterReplies > 0) 'afterReplies': afterReplies,
    if (readCursorFloor != null) 'readCursorFloor': readCursorFloor,
    if (postIdByFloor.isNotEmpty)
      'postIdByFloor': <String, String>{
        for (final e in postIdByFloor.entries) '${e.key}': e.value,
      },
  };

  factory RecapReadUpdate.fromJson(Map<String, dynamic> json) =>
      RecapReadUpdate(
        ref: json['ref']?.toString() ?? '',
        threadId: json['threadId']?.toString() ?? '',
        boardId: json['boardId']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        verdict: json['verdict']?.toString() ?? 'minor',
        after: json['after']?.toString() ?? '',
        badge: json['badge']?.toString() ?? '',
        jumpToFloor: (json['jumpToFloor'] as num?)?.toInt(),
        afterReplies: (json['afterReplies'] as num?)?.toInt() ?? 0,
        readCursorFloor: (json['readCursorFloor'] as num?)?.toInt(),
        postIdByFloor: _decodeIntStringMap(json['postIdByFloor']),
      );
}

final class RecapQuietRead {
  const RecapQuietRead({
    this.ref = '',
    required this.threadId,
    required this.boardId,
    required this.title,
    this.afterReplies = 0,
    this.readCursorFloor,
    this.firstOpenedAtMs = 0,
    this.lastReadPostId,
  });

  final String ref;
  final String threadId;
  final String boardId;
  final String title;
  final int afterReplies;
  final int? readCursorFloor;
  final int firstOpenedAtMs;
  final String? lastReadPostId;

  RecapQuietRead copyWith({
    String? ref,
    String? threadId,
    String? boardId,
    String? title,
    int? afterReplies,
    int? readCursorFloor,
    int? firstOpenedAtMs,
    String? lastReadPostId,
  }) => RecapQuietRead(
    ref: ref ?? this.ref,
    threadId: threadId ?? this.threadId,
    boardId: boardId ?? this.boardId,
    title: title ?? this.title,
    afterReplies: afterReplies ?? this.afterReplies,
    readCursorFloor: readCursorFloor ?? this.readCursorFloor,
    firstOpenedAtMs: firstOpenedAtMs ?? this.firstOpenedAtMs,
    lastReadPostId: lastReadPostId ?? this.lastReadPostId,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    if (ref.isNotEmpty) 'ref': ref,
    'threadId': threadId,
    'boardId': boardId,
    'title': title,
    if (afterReplies > 0) 'afterReplies': afterReplies,
    if (readCursorFloor != null) 'readCursorFloor': readCursorFloor,
    if (firstOpenedAtMs > 0) 'firstOpenedAtMs': firstOpenedAtMs,
    if (lastReadPostId != null) 'lastReadPostId': lastReadPostId,
  };

  factory RecapQuietRead.fromJson(Map<String, dynamic> json) => RecapQuietRead(
    ref: json['ref']?.toString() ?? '',
    threadId: json['threadId']?.toString() ?? '',
    boardId: json['boardId']?.toString() ?? '',
    title: json['title']?.toString() ?? '',
    afterReplies: (json['afterReplies'] as num?)?.toInt() ?? 0,
    readCursorFloor: (json['readCursorFloor'] as num?)?.toInt(),
    firstOpenedAtMs: (json['firstOpenedAtMs'] as num?)?.toInt() ?? 0,
    lastReadPostId: json['lastReadPostId']?.toString(),
  );
}

final class RecapMissedItem {
  const RecapMissedItem({
    required this.ref,
    required this.threadId,
    required this.boardId,
    required this.title,
    this.replyCount = 0,
    this.dayReplies,
    required this.evidence,
    required this.why,
    required this.angle,
    this.cardSeen = false,
    this.slot = 'related',
    this.jumpToFloor,
    this.postIdByFloor = const <int, String>{},
  });

  final String ref;
  final String threadId;
  final String boardId;
  final String title;
  final int replyCount;
  final int? dayReplies;

  /// `'read'` | `'title_only'`
  final String evidence;
  final String why;
  final String angle;
  final bool cardSeen;

  /// `'related'` | `'serendipity'`
  final String slot;
  final int? jumpToFloor;
  final Map<int, String> postIdByFloor;

  bool get isSerendipity => slot == 'serendipity';

  RecapMissedItem copyWith({
    String? ref,
    String? threadId,
    String? boardId,
    String? title,
    int? replyCount,
    int? dayReplies,
    String? evidence,
    String? why,
    String? angle,
    bool? cardSeen,
    String? slot,
    int? jumpToFloor,
    Map<int, String>? postIdByFloor,
  }) => RecapMissedItem(
    ref: ref ?? this.ref,
    threadId: threadId ?? this.threadId,
    boardId: boardId ?? this.boardId,
    title: title ?? this.title,
    replyCount: replyCount ?? this.replyCount,
    dayReplies: dayReplies ?? this.dayReplies,
    evidence: evidence ?? this.evidence,
    why: why ?? this.why,
    angle: angle ?? this.angle,
    cardSeen: cardSeen ?? this.cardSeen,
    slot: slot ?? this.slot,
    jumpToFloor: jumpToFloor ?? this.jumpToFloor,
    postIdByFloor: postIdByFloor ?? this.postIdByFloor,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'ref': ref,
    'threadId': threadId,
    'boardId': boardId,
    'title': title,
    if (replyCount > 0) 'replyCount': replyCount,
    if (dayReplies != null) 'dayReplies': dayReplies,
    'evidence': evidence,
    'why': why,
    'angle': angle,
    if (cardSeen) 'cardSeen': cardSeen,
    if (slot != 'related') 'slot': slot,
    if (jumpToFloor != null) 'jumpToFloor': jumpToFloor,
    if (postIdByFloor.isNotEmpty)
      'postIdByFloor': <String, String>{
        for (final e in postIdByFloor.entries) '${e.key}': e.value,
      },
  };

  factory RecapMissedItem.fromJson(Map<String, dynamic> json) =>
      RecapMissedItem(
        ref: json['ref']?.toString() ?? '',
        threadId: json['threadId']?.toString() ?? '',
        boardId: json['boardId']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        replyCount: (json['replyCount'] as num?)?.toInt() ?? 0,
        dayReplies: (json['dayReplies'] as num?)?.toInt(),
        evidence: json['evidence']?.toString() ?? 'title_only',
        why: json['why']?.toString() ?? '',
        angle: json['angle']?.toString() ?? '',
        cardSeen: json['cardSeen'] == true,
        slot: json['slot']?.toString() ?? 'related',
        jumpToFloor: (json['jumpToFloor'] as num?)?.toInt(),
        postIdByFloor: _decodeIntStringMap(json['postIdByFloor']),
      );
}

final class RecapTomorrowItem {
  const RecapTomorrowItem({
    required this.ref,
    required this.threadId,
    this.boardId = '',
    required this.title,
    required this.text,
    this.jumpToFloor,
    this.postIdByFloor = const <int, String>{},
  });

  final String ref;
  final String threadId;
  final String boardId;
  final String title;
  final String text;
  final int? jumpToFloor;
  final Map<int, String> postIdByFloor;

  RecapTomorrowItem copyWith({
    String? ref,
    String? threadId,
    String? boardId,
    String? title,
    String? text,
    int? jumpToFloor,
    Map<int, String>? postIdByFloor,
  }) => RecapTomorrowItem(
    ref: ref ?? this.ref,
    threadId: threadId ?? this.threadId,
    boardId: boardId ?? this.boardId,
    title: title ?? this.title,
    text: text ?? this.text,
    jumpToFloor: jumpToFloor ?? this.jumpToFloor,
    postIdByFloor: postIdByFloor ?? this.postIdByFloor,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'ref': ref,
    'threadId': threadId,
    if (boardId.isNotEmpty) 'boardId': boardId,
    'title': title,
    'text': text,
    if (jumpToFloor != null) 'jumpToFloor': jumpToFloor,
    if (postIdByFloor.isNotEmpty)
      'postIdByFloor': <String, String>{
        for (final e in postIdByFloor.entries) '${e.key}': e.value,
      },
  };

  factory RecapTomorrowItem.fromJson(Map<String, dynamic> json) =>
      RecapTomorrowItem(
        ref: json['ref']?.toString() ?? '',
        threadId: json['threadId']?.toString() ?? '',
        boardId: json['boardId']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        text: json['text']?.toString() ?? '',
        jumpToFloor: (json['jumpToFloor'] as num?)?.toInt(),
        postIdByFloor: _decodeIntStringMap(json['postIdByFloor']),
      );
}

final class DayRecap implements AiRunReceipt {
  const DayRecap({
    required this.dayLine,
    this.journalTitle = '',
    this.journalProse = '',
    this.deepReadCount = 0,
    this.bouncedReadCount = 0,
    this.readUpdates = const <RecapReadUpdate>[],
    this.quietReads = const <RecapQuietRead>[],
    this.missed = const <RecapMissedItem>[],
    this.tomorrow = const <RecapTomorrowItem>[],
    this.dreamProposals = const <MemoryDreamProposal>[],
    required this.generatedAtMs,
    this.runId,
    this.model = '',
    this.totalReadCount = 0,
    this.activeSeconds = 0,
    this.hourlyReadCounts = const <int>[],
    this.footprintBoardIds = const <String>[],
    this.droppedClaims = 0,
    this.droppedReasons = const <String>[],
    this.steps = const <AiStepEntry>[],
    this.elapsedMs = 0,
    this.auditSummary = '',
  });

  final String dayLine;
  final String journalTitle;
  final String journalProse;
  final int deepReadCount;
  final int bouncedReadCount;
  final List<RecapReadUpdate> readUpdates;
  final List<RecapQuietRead> quietReads;
  final List<RecapMissedItem> missed;
  final List<RecapTomorrowItem> tomorrow;
  final List<MemoryDreamProposal> dreamProposals;
  final int generatedAtMs;
  final String? runId;
  final String model;
  final int totalReadCount;
  final int activeSeconds;
  final List<int> hourlyReadCounts;
  final List<String> footprintBoardIds;
  final int droppedClaims;
  final List<String> droppedReasons;
  @override
  final List<AiStepEntry> steps;
  @override
  final int elapsedMs;
  @override
  final String auditSummary;

  bool get hasJournal => journalProse.trim().isNotEmpty;

  DayRecap copyWith({
    String? dayLine,
    String? journalTitle,
    String? journalProse,
    int? deepReadCount,
    int? bouncedReadCount,
    List<RecapReadUpdate>? readUpdates,
    List<RecapQuietRead>? quietReads,
    List<RecapMissedItem>? missed,
    List<RecapTomorrowItem>? tomorrow,
    List<MemoryDreamProposal>? dreamProposals,
    int? generatedAtMs,
    String? runId,
    String? model,
    int? totalReadCount,
    int? activeSeconds,
    List<int>? hourlyReadCounts,
    List<String>? footprintBoardIds,
    int? droppedClaims,
    List<String>? droppedReasons,
    List<AiStepEntry>? steps,
    int? elapsedMs,
    String? auditSummary,
  }) => DayRecap(
    dayLine: dayLine ?? this.dayLine,
    journalTitle: journalTitle ?? this.journalTitle,
    journalProse: journalProse ?? this.journalProse,
    deepReadCount: deepReadCount ?? this.deepReadCount,
    bouncedReadCount: bouncedReadCount ?? this.bouncedReadCount,
    readUpdates: readUpdates ?? this.readUpdates,
    quietReads: quietReads ?? this.quietReads,
    missed: missed ?? this.missed,
    tomorrow: tomorrow ?? this.tomorrow,
    dreamProposals: dreamProposals ?? this.dreamProposals,
    generatedAtMs: generatedAtMs ?? this.generatedAtMs,
    runId: runId ?? this.runId,
    model: model ?? this.model,
    totalReadCount: totalReadCount ?? this.totalReadCount,
    activeSeconds: activeSeconds ?? this.activeSeconds,
    hourlyReadCounts: hourlyReadCounts ?? this.hourlyReadCounts,
    footprintBoardIds: footprintBoardIds ?? this.footprintBoardIds,
    droppedClaims: droppedClaims ?? this.droppedClaims,
    droppedReasons: droppedReasons ?? this.droppedReasons,
    steps: steps ?? this.steps,
    elapsedMs: elapsedMs ?? this.elapsedMs,
    auditSummary: auditSummary ?? this.auditSummary,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'dayLine': dayLine,
    if (journalTitle.isNotEmpty) 'journalTitle': journalTitle,
    if (journalProse.isNotEmpty) 'journalProse': journalProse,
    if (deepReadCount > 0) 'deepReadCount': deepReadCount,
    if (bouncedReadCount > 0) 'bouncedReadCount': bouncedReadCount,
    if (readUpdates.isNotEmpty)
      'readUpdates': readUpdates.map((u) => u.toJson()).toList(),
    if (quietReads.isNotEmpty)
      'quietReads': quietReads.map((q) => q.toJson()).toList(),
    if (missed.isNotEmpty) 'missed': missed.map((m) => m.toJson()).toList(),
    if (tomorrow.isNotEmpty)
      'tomorrow': tomorrow.map((t) => t.toJson()).toList(),
    if (dreamProposals.isNotEmpty)
      'dreamProposals': dreamProposals.map((p) => p.toJson()).toList(),
    'generatedAtMs': generatedAtMs,
    if (runId != null && runId!.isNotEmpty) 'runId': runId,
    if (model.isNotEmpty) 'model': model,
    if (totalReadCount > 0) 'totalReadCount': totalReadCount,
    if (activeSeconds > 0) 'activeSeconds': activeSeconds,
    if (hourlyReadCounts.isNotEmpty) 'hourlyReadCounts': hourlyReadCounts,
    if (footprintBoardIds.isNotEmpty) 'footprintBoardIds': footprintBoardIds,
    if (droppedClaims > 0) 'droppedClaims': droppedClaims,
    if (droppedReasons.isNotEmpty) 'droppedReasons': droppedReasons,
    if (steps.isNotEmpty) 'steps': steps.map((s) => s.toJson()).toList(),
    if (elapsedMs > 0) 'elapsedMs': elapsedMs,
    if (auditSummary.isNotEmpty) 'auditSummary': auditSummary,
  };

  factory DayRecap.fromJson(Map<String, dynamic> json) => DayRecap(
    dayLine: json['dayLine']?.toString() ?? '',
    journalTitle: json['journalTitle']?.toString() ?? '',
    journalProse: json['journalProse']?.toString() ?? '',
    deepReadCount: (json['deepReadCount'] as num?)?.toInt() ?? 0,
    bouncedReadCount: (json['bouncedReadCount'] as num?)?.toInt() ?? 0,
    readUpdates:
        (json['readUpdates'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map((m) => RecapReadUpdate.fromJson(m.cast<String, dynamic>()))
            .toList() ??
        const <RecapReadUpdate>[],
    quietReads:
        (json['quietReads'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map((m) => RecapQuietRead.fromJson(m.cast<String, dynamic>()))
            .toList() ??
        const <RecapQuietRead>[],
    missed:
        (json['missed'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map((m) => RecapMissedItem.fromJson(m.cast<String, dynamic>()))
            .toList() ??
        const <RecapMissedItem>[],
    tomorrow:
        (json['tomorrow'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map((m) => RecapTomorrowItem.fromJson(m.cast<String, dynamic>()))
            .toList() ??
        const <RecapTomorrowItem>[],
    dreamProposals:
        (json['dreamProposals'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map((m) => MemoryDreamProposal.fromJson(m.cast<String, dynamic>()))
            .toList() ??
        const <MemoryDreamProposal>[],
    generatedAtMs: (json['generatedAtMs'] as num?)?.toInt() ?? 0,
    runId: json['runId']?.toString(),
    model: json['model']?.toString() ?? '',
    totalReadCount: (json['totalReadCount'] as num?)?.toInt() ?? 0,
    activeSeconds: (json['activeSeconds'] as num?)?.toInt() ?? 0,
    hourlyReadCounts:
        (json['hourlyReadCounts'] as List?)
            ?.map((e) => (e is num) ? e.toInt() : int.tryParse(e.toString()))
            .whereType<int>()
            .toList() ??
        const <int>[],
    footprintBoardIds:
        (json['footprintBoardIds'] as List?)
            ?.map((e) => e.toString())
            .where((s) => s.isNotEmpty)
            .toList() ??
        const <String>[],
    droppedClaims: (json['droppedClaims'] as num?)?.toInt() ?? 0,
    droppedReasons:
        (json['droppedReasons'] as List?)
            ?.map((e) => e.toString())
            .where((s) => s.isNotEmpty)
            .toList() ??
        const <String>[],
    steps: _decodeStepEntries(json['steps']),
    elapsedMs: (json['elapsedMs'] as num?)?.toInt() ?? 0,
    auditSummary: json['auditSummary']?.toString() ?? '',
  );
}

Map<int, String> _decodeIntStringMap(Object? raw) {
  if (raw is! Map) return const <int, String>{};
  final out = <int, String>{};
  for (final e in raw.entries) {
    final k = int.tryParse(e.key.toString());
    if (k != null && e.value != null) {
      out[k] = e.value.toString();
    }
  }
  return out;
}

List<AiStepEntry> _decodeStepEntries(Object? raw) {
  if (raw is! List) return const <AiStepEntry>[];
  final out = <AiStepEntry>[];
  for (final item in raw) {
    if (item is Map) {
      out.add(AiStepEntry.fromJson(item.cast<String, dynamic>()));
    }
  }
  return out;
}
