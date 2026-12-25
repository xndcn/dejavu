import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';

import '../../core/compose_image_processor.dart';
import 'composer_send_status.dart';

final class ComposeCancellation implements ForumCancellation {
  bool _cancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  @override
  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final l in List<void Function()>.from(_listeners)) {
      l();
    }
  }

  @override
  void Function() addListener(void Function() listener) {
    _listeners.add(listener);
    if (_cancelled) listener();
    return () => _listeners.remove(listener);
  }
}

sealed class PostOutcome {
  const PostOutcome();
}

/// The forum has the post, and its draft is gone.
final class PostConfirmed extends PostOutcome {
  const PostConfirmed(this.result);
  final PostSubmitResult result;
}

/// No answer, and the forum does not show the post (or could not be asked).
final class PostUnconfirmed extends PostOutcome {
  const PostUnconfirmed({required this.absent, required this.stopped});

  /// The forum answered and does not list the post yet. A slow server may
  /// still store it, so this is no proof.
  final bool absent;

  /// The user ended the wait.
  final bool stopped;
}

final class PostFailed extends PostOutcome {
  const PostFailed(this.error);
  final Object error;
}

/// What was sent, for the cleanup once the forum has it.
@immutable
final class SentPost {
  const SentPost({
    required this.draft,
    required this.editedPostId,
    required this.firstPost,
    required this.rawBbcode,
    required this.bbcode,
    required this.localToAid,
    required this.sentAt,
  });

  /// Exactly what the composer showed when the post left.
  final ComposeDraft draft;
  final String? editedPostId;

  /// The post carries the thread title.
  final bool firstPost;

  /// Edited as BBCode, so there is no Markdown source to keep.
  final bool rawBbcode;
  final String bbcode;
  final Map<String, String> localToAid;
  final DateTime sentAt;
}

typedef PostDeliveryStores = ({
  ComposeDraftStore drafts,
  ComposeImageProcessor images,
  MyActivityStore activity,
  LivingArtifactStore artifacts,
});

/// One post, from the moment its request leaves until its fate is known.
///
/// It belongs to no composer: closing one neither stops the post nor loses the
/// answer, and a composer opened for the same draft picks it up again instead
/// of offering to send it twice.
final class PostDelivery {
  PostDelivery({
    required this.sent,
    required this.cancellation,
    required this.stores,
    required Future<PostSubmitResult> Function() send,
    SubmissionChecker? checker,
    PendingSubmission? pending,
    this.previous,
  }) : _send = send,
       _checker = checker,
       _pending = pending;

  final SentPost sent;
  final ComposeCancellation cancellation;
  final PostDeliveryStores stores;
  final Future<PostSubmitResult> Function() _send;

  /// Absent for edits: saving one again does not duplicate anything.
  final SubmissionChecker? _checker;
  final PendingSubmission? _pending;

  /// An earlier attempt at the same text that was never confirmed.
  final PostDelivery? previous;

  DateTime? get since => _pending?.since;

  final stage = ValueNotifier<ComposerSendStage>(ComposerSendStage.posting);
  void Function(PostOutcome outcome)? _onSettled;

  /// A composer is showing this post, so nobody else needs to report it.
  bool attended = false;
  bool _settled = false;
  late Future<PostOutcome> _outcome;

  bool get settled => _settled;
  Future<PostOutcome> get outcome => _outcome;

  bool sameText(ComposeDraft? draft) =>
      draft != null &&
      draft.subject.trim() == sent.draft.subject.trim() &&
      draft.markdownBody.trim() == sent.draft.markdownBody.trim();

  void _start() => _outcome = _run(_deliver);

  /// Looks for an unconfirmed post again. [once] keeps it to a single request
  /// just before sending it again.
  Future<PostOutcome> recheck({bool once = false}) =>
      _outcome = _run(() => _check(once: once));

  Future<PostOutcome> _run(Future<PostOutcome> Function() work) async {
    _settled = false;
    PostOutcome outcome;
    try {
      outcome = await work();
    } catch (error) {
      outcome = PostFailed(error);
    }
    if (outcome is PostConfirmed) await _cleanUp(outcome.result);
    _settled = true;
    _onSettled?.call(outcome);
    return outcome;
  }

  Future<PostOutcome> _deliver() async {
    stage.value = ComposerSendStage.posting;
    try {
      return PostConfirmed(await _send());
    } on NetworkException catch (error) {
      if (!error.mayHaveSucceeded || _checker == null) rethrow;
    } on ParseException {
      // An unreadable answer says nothing about the post either.
      if (_checker == null) rethrow;
    }
    return _check(stopped: cancellation.isCancelled);
  }

  Future<PostOutcome> _check({bool stopped = false, bool once = false}) async {
    stage.value = ComposerSendStage.checking;
    final found = await _checker!.check(_pending!, once: once);
    return switch (found.result) {
      final result? => PostConfirmed(result),
      null => PostUnconfirmed(
        absent: found.status == SubmissionStatus.notFound,
        stopped: stopped,
      ),
    };
  }

  /// The forum has the post, so nothing here may turn it into a failure that
  /// invites sending it again.
  Future<void> _cleanUp(PostSubmitResult result) async {
    final draft = sent.draft;
    if (draft.kind == ComposeDraftKind.reply) {
      final tid = draft.threadId ?? result.threadId;
      final now = sent.sentAt.millisecondsSinceEpoch;
      await _quietly(
        () => stores.artifacts.editMemory(
          draft.siteId,
          now,
          (p) => p.muted(tid, now) ? p.setMuted(tid, '', now, false) : p,
        ),
      );
    }
    await _quietly(() => _saveAuthoredSource(result));
    await _quietly(() => stores.drafts.deleteDraft(draft.id));
    // File cleanup never delays the answer.
    unawaited(_quietly(() => stores.images.cleanupDraftFiles(draft.id)));
  }

  static Future<void> _quietly(Future<void> Function() work) async {
    try {
      await work();
    } catch (error) {
      debugPrint('Local cleanup after a post failed: ${error.runtimeType}');
    }
  }

  /// Keeps the Markdown source for later edits and updates "my posts".
  Future<void> _saveAuthoredSource(PostSubmitResult result) async {
    final store = stores.activity;
    final siteId = sent.draft.siteId;
    final threadId = sent.draft.threadId ?? '';
    final subject = sent.draft.subject.trim();
    final edited = sent.editedPostId;
    final postId = edited ?? result.postId ?? '';
    if (postId.isNotEmpty) {
      if (sent.rawBbcode) {
        // A stale Markdown source would undo this BBCode edit next time.
        await store.deleteAuthoredSource(siteId, postId);
      } else {
        var markdown = sent.draft.markdownBody.trim();
        for (final MapEntry(:key, :value) in sent.localToAid.entries) {
          markdown = markdown.replaceAll('attach:$key', 'attach:$value');
        }
        await store.saveAuthoredSource(
          siteId: siteId,
          postId: postId,
          threadId: result.threadId.isNotEmpty ? result.threadId : threadId,
          subject: sent.firstPost ? subject : '',
          markdownBody: markdown,
          bbcodeHash: MyActivityStore.normalizeAndHashBbcode(sent.bbcode),
        );
      }
    }
    if (edited == null) return;
    if (sent.firstPost) {
      if (subject.isEmpty || threadId.isEmpty) return;
      await store.updateMirroredThreadTitle(siteId, threadId, subject);
    } else if (edited.isNotEmpty) {
      final excerpt = sent.bbcode
          .replaceAll(RegExp(r'\[/?[^\]]+\]'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      await store.updateMirroredPostExcerpt(
        siteId,
        edited,
        excerpt.length > 100 ? '${excerpt.substring(0, 100)}…' : excerpt,
      );
    }
  }
}

/// Posts that are under way or still unconfirmed, by draft.
final class PostDeliveries {
  final _byDraft = <String, PostDelivery>{};
  final _unattended =
      StreamController<
        ({PostDelivery delivery, PostOutcome outcome})
      >.broadcast(sync: true);

  /// Outcomes that arrive while no composer shows the post.
  Stream<({PostDelivery delivery, PostOutcome outcome})> get unattended =>
      _unattended.stream;

  PostDelivery? operator [](String draftId) => _byDraft[draftId];

  /// The latest new thread for a board. Each new thread has its own draft ID.
  PostDelivery? newThread(String siteId, String boardId) => _byDraft.values
      .where(
        (delivery) =>
            delivery.sent.draft.kind == ComposeDraftKind.newThread &&
            delivery.sent.draft.siteId == siteId &&
            delivery.sent.draft.boardId == boardId,
      )
      .lastOrNull;

  void start(PostDelivery delivery) {
    _byDraft[delivery.sent.draft.id] = delivery;
    delivery
      .._onSettled = ((outcome) {
        if (outcome is PostConfirmed) forget(delivery);
        if (!delivery.attended && !_unattended.isClosed) {
          _unattended.add((delivery: delivery, outcome: outcome));
        }
      })
      .._start();
  }

  void forget(PostDelivery? delivery) {
    if (delivery == null) return;
    final id = delivery.sent.draft.id;
    if (identical(_byDraft[id], delivery)) _byDraft.remove(id);
  }

  /// [delivery] did not reach the forum; an earlier attempt still may have.
  void dropFailed(PostDelivery delivery) {
    final id = delivery.sent.draft.id;
    if (!identical(_byDraft[id], delivery)) return;
    final previous = delivery.previous;
    previous == null ? _byDraft.remove(id) : _byDraft[id] = previous;
  }

  void dispose() => unawaited(_unattended.close());
}

final postDeliveriesProvider = Provider<PostDeliveries>((ref) {
  final deliveries = PostDeliveries();
  ref.onDispose(deliveries.dispose);
  return deliveries;
});
