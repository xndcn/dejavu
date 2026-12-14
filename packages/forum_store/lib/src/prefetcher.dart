import 'dart:async';

import 'package:forum_core/forum_core.dart';

import 'forum_repository.dart';
import 'request_scheduler.dart';

/// Unified production prefetch coordinator with in-flight deduplication and scope cancellation.
class Prefetcher {
  Prefetcher(this._repository);

  final ForumRepository _repository;
  final Map<String, Future<void>> _inFlight = <String, Future<void>>{};

  final _changes = StreamController<List<String>>.broadcast();
  Stream<List<String>> get inFlightChanges => _changes.stream;
  void _emit() {
    if (_changes.hasListener) _changes.add(inFlightKeys);
  }

  List<String> get inFlightKeys => List.unmodifiable(_inFlight.keys);

  Future<void> prefetchThreadListPage(
    String boardId, {
    required int page,
    ThreadListMode mode = ThreadListMode.latest,
    String? scope,
  }) {
    final key = 'list:$boardId:${mode.name}:$page';
    return _dedupe(key, () async {
      await _repository.refreshThreadList(
        boardId,
        page: page,
        mode: mode,
        priority: RequestPriority.prefetch,
        scope: scope,
      );
    });
  }

  Future<void> prefetchThreadPage(
    String threadId,
    PageLocator locator, {
    bool reuseFresh = false,
    String? scope,
  }) {
    final locatorKey = switch (locator) {
      PageNumber(:final page) => 'p:$page',
      LastPage() => 'last',
      ContainingPost(:final postId) => 'post:$postId',
    };
    final key = 'thread:$threadId:$locatorKey';
    return _dedupe(key, () async {
      if (reuseFresh) {
        // A dismissed feed menu can immediately restore mouse hover. Avoid
        // downloading the page that its action just populated.
        await _repository
            .watchThreadPage(
              threadId,
              locator,
              priority: RequestPriority.prefetch,
              scope: scope,
            )
            .drain<void>();
        return;
      }
      await _repository.refreshThreadPage(
        threadId,
        locator,
        priority: RequestPriority.prefetch,
        scope: scope,
      );
    });
  }

  /// Prefetches the user's landing page for [threadId] (last read floor if present, else page 1).
  Future<void> prefetchThreadIntent(String threadId, {String? scope}) async {
    final progress = await _repository.loadReadProgress(threadId);
    final locator = progress?.lastReadPostId != null
        ? ContainingPost(progress!.lastReadPostId!)
        : const PageNumber(1);
    await prefetchThreadPage(threadId, locator, scope: scope);
  }

  void cancelScope(String scope) => _repository.scheduler.cancelScope(scope);

  Future<void> _dedupe(String key, Future<void> Function() work) {
    final existing = _inFlight[key];
    if (existing != null) return existing;
    final future = work()
        .catchError((Object _) {
          // Prefetch failures are intentionally silent.
        })
        .whenComplete(() {
          _inFlight.remove(key);
          _emit();
        });
    _inFlight[key] = future;
    _emit();
    return future;
  }
}
