import 'dart:async';
import 'dart:math' as math;

import 'package:forum_core/forum_core.dart';

import 'request_scheduler.dart';

enum SubmissionStatus {
  /// The forum has it. Sending again would create a duplicate.
  found,

  /// The forum answered and does not list it. A slow server may still store it
  /// later, so look once more before sending it again.
  notFound,

  /// The check failed, or something similar exists. Let the user look.
  unknown,
}

final class SubmissionOutcome {
  const SubmissionOutcome(this.status, [this.result]);

  final SubmissionStatus status;

  /// Set only for [SubmissionStatus.found].
  final PostSubmitResult? result;
}

/// A reply or thread whose confirmation never arrived.
final class PendingSubmission {
  const PendingSubmission.reply({
    required String this.threadId,
    required this.body,
    this.since,
  }) : boardId = null,
       title = '',
       author = null;

  const PendingSubmission.thread({
    required String this.boardId,
    required this.title,
    this.author,
    this.since,
  }) : threadId = null,
       body = '';

  final String? threadId;
  final String? boardId;
  final String title;

  /// Name of the member who posts the thread.
  final String? author;

  /// Submitted BBCode, without the reply or quote prefix.
  final String body;

  /// Forum time when the form was opened. Older posts cannot be this one.
  final DateTime? since;

  bool get isReply => threadId != null;

  /// The hidden `posttime` field carries the forum's own clock, so a wrong
  /// device clock does not matter.
  static DateTime? formTime(String posttime) {
    final seconds = int.tryParse(posttime.trim());
    if (seconds == null || seconds <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
  }
}

/// Looks for an unconfirmed submission in the member's own posts or threads.
///
/// Those lists are newest first and include posts awaiting moderation, unlike
/// the last page of the thread, which also moves with reversed ordering.
final class SubmissionChecker {
  const SubmissionChecker({
    required this.adapter,
    required this.scheduler,
    this.recheckAfter = const [Duration(seconds: 3), Duration(seconds: 8)],
    this.limit = const Duration(seconds: 30),
  });

  final ForumAdapter adapter;
  final RequestScheduler scheduler;

  /// Pauses between looks. The forum may still be storing the post.
  final List<Duration> recheckAfter;
  final Duration limit;

  /// [once] asks a single time, right before sending the post again.
  Future<SubmissionOutcome> check(
    PendingSubmission pending, {
    bool once = false,
    ForumCancellation? cancellation,
  }) async {
    final source = adapter;
    if (source is! MyActivityForumAdapter) {
      return const SubmissionOutcome(SubmissionStatus.unknown);
    }
    final stop = _CheckCancellation();
    final detach = cancellation?.addListener(stop.cancel);
    try {
      return await _check(
        source,
        pending,
        stop,
        once ? const [] : recheckAfter,
      ).timeout(
        limit,
        onTimeout: () => const SubmissionOutcome(SubmissionStatus.unknown),
      );
    } finally {
      detach?.call();
      stop.cancel();
    }
  }

  Future<SubmissionOutcome> _check(
    MyActivityForumAdapter source,
    PendingSubmission pending,
    _CheckCancellation stop,
    List<Duration> pauses,
  ) async {
    var last = const SubmissionOutcome(SubmissionStatus.unknown);
    for (final pause in [Duration.zero, ...pauses]) {
      if (pause > Duration.zero) await Future<void>.delayed(pause);
      if (stop.isCancelled) {
        return const SubmissionOutcome(SubmissionStatus.unknown);
      }
      try {
        last = await scheduler.schedule(
          () async => pending.isReply
              ? matchReply(
                  pending,
                  (await source.fetchMyPosts(cancellation: stop)).items,
                )
              : matchThread(
                  pending,
                  (await source.fetchMyThreads(cancellation: stop)).items,
                ),
          cancellation: stop,
        );
      } on Exception {
        last = const SubmissionOutcome(SubmissionStatus.unknown);
      }
      if (last.status == SubmissionStatus.found) return last;
    }
    return last;
  }

  static SubmissionOutcome matchReply(
    PendingSubmission pending,
    List<MyPostEntry> posts,
  ) {
    // An unrecognised page also parses as an empty list.
    if (posts.isEmpty) return const SubmissionOutcome(SubmissionStatus.unknown);
    // The forum drops links and code together with their text.
    final bodies = [
      _plain(pending.body.replaceAll(_dropped, '')),
      _plain(pending.body),
    ];
    var similar = false;
    for (final post in posts) {
      if (post.threadId != pending.threadId) continue;
      final fresh = _isFresh(post.postedAt, pending.since);
      if (fresh == false) continue;
      if (fresh == true && _excerptMatches(post.excerpt, bodies)) {
        return SubmissionOutcome(
          SubmissionStatus.found,
          PostSubmitResult(
            threadId: post.threadId,
            postId: post.postId,
            boardId: post.boardId.isEmpty ? null : post.boardId,
            moderated: post.status == MyActivityStatus.pendingAudit,
          ),
        );
      }
      similar = similar || _excerptAlike(post.excerpt, bodies);
    }
    return SubmissionOutcome(
      similar ? SubmissionStatus.unknown : SubmissionStatus.notFound,
    );
  }

  static SubmissionOutcome matchThread(
    PendingSubmission pending,
    List<MyThreadEntry> threads,
  ) {
    if (threads.isEmpty) {
      return const SubmissionOutcome(SubmissionStatus.unknown);
    }
    final title = _squeeze(pending.title);
    final newest = threads
        .map((thread) => int.tryParse(thread.threadId) ?? 0)
        .reduce(math.max);
    var similar = false;
    for (final thread in threads) {
      if (thread.boardId.isNotEmpty && thread.boardId != pending.boardId) {
        continue;
      }
      final fresh = _isFresh(thread.lastPostAt, pending.since);
      if (fresh == false) continue;
      final found = _squeeze(thread.title);
      // Only the last reply is listed, so an older thread with this title and
      // a new reply looks fresh too. A new thread has the highest ID and
      // nobody else's reply yet.
      final poster = thread.lastPosterName;
      final untouched =
          poster.isEmpty || pending.author == null || poster == pending.author;
      if (fresh == true &&
          found == title &&
          untouched &&
          int.tryParse(thread.threadId) == newest) {
        return SubmissionOutcome(
          SubmissionStatus.found,
          PostSubmitResult(
            threadId: thread.threadId,
            boardId: thread.boardId.isEmpty ? pending.boardId : thread.boardId,
            moderated: thread.status == MyActivityStatus.pendingAudit,
          ),
        );
      }
      // The forum may mask some words in a title.
      similar = similar || _alike(found, title);
    }
    return SubmissionOutcome(
      similar ? SubmissionStatus.unknown : SubmissionStatus.notFound,
    );
  }

  /// Forum lists only show minutes. `null` means the time is unknown.
  static bool? _isFresh(DateTime? at, DateTime? since) {
    if (at == null || since == null) return null;
    final minute = since.millisecondsSinceEpoch ~/ 60000 * 60000;
    return at.millisecondsSinceEpoch >= minute;
  }

  /// The excerpt has no markup, may start with a "回复 name" line, and is cut
  /// at about 100 bytes.
  static bool _excerptMatches(String excerpt, List<String> bodies) {
    final trimmed = excerpt.trim();
    final cut = trimmed.endsWith('...');
    final shown = {
      _plain(trimmed),
      _plain(trimmed.replaceFirst(_replyLine, '')),
    };
    for (final body in bodies) {
      // Images or smilies only: nothing tells two such replies apart.
      if (body.isEmpty) continue;
      for (final text in shown) {
        if (text == body) return true;
        if (cut && text.length >= 6 && body.startsWith(text)) return true;
      }
    }
    return false;
  }

  /// The forum may mask some words, and image-only posts leave nothing to
  /// compare.
  static bool _excerptAlike(String excerpt, List<String> bodies) {
    final shown = _plain(excerpt.trim().replaceFirst(_replyLine, ''));
    return bodies.any(
      (body) =>
          shown.isEmpty ||
          body.isEmpty ||
          _alike(
            shown,
            body.substring(0, math.min(body.length, shown.length)),
          ) ||
          _alike(shown, body),
    );
  }

  static bool _alike(String a, String b) {
    final shorter = math.min(a.length, b.length);
    if (shorter == 0) return false;
    var same = 0;
    while (same < shorter && a[same] == b[same]) {
      same++;
    }
    var tail = 0;
    while (tail < shorter - same &&
        a[a.length - 1 - tail] == b[b.length - 1 - tail]) {
      tail++;
    }
    return (same + tail) * 2 >= math.max(a.length, b.length);
  }

  static String _squeeze(String text) =>
      text.replaceAll(RegExp(r'\s+'), ' ').trim();

  static final _replyLine = RegExp(r'^回复[^\S\n]+[^\n]*\n\s*');
  static final _dropped = RegExp(
    r'\[(url|email|code|free|table|tr|td|swf|flash|media|payto)\b[^\]]*\]'
    r'[\s\S]*?\[/\1\]',
    caseSensitive: false,
  );
  static final _hidden = RegExp(
    r'\[(quote|attach|attachimg|img)[^\]]*\][\s\S]*?\[/\1\]'
    r'|https?://[^\s\[\]]+|\[/?[a-z*]+[^\]]*\]|&#\d+;',
    caseSensitive: false,
  );
  static final _symbols = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  /// Letters and digits only: smilies, punctuation and markup differ between
  /// what was typed and what the list shows.
  static String _plain(String text) =>
      text.replaceAll(_hidden, '').replaceAll(_symbols, '').toLowerCase();
}

final class _CheckCancellation implements ForumCancellation {
  final _listeners = <void Function()>[];
  bool _cancelled = false;

  @override
  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }

  @override
  void Function() addListener(void Function() listener) {
    _listeners.add(listener);
    if (_cancelled) listener();
    return () => _listeners.remove(listener);
  }
}
