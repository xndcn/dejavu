import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';

import '../../core/providers.dart';
import '../../core/semantic/seed.dart';
import '../../core/semantic_service.dart';

/// Threads listed at the end of a thread. The search page has the rest.
const similarThreadLimit = 3;

/// [summary] is missing for a thread cached without its list entry.
typedef SimilarThread = ({SemanticHit card, ThreadSummary? summary});

/// Similar threads of one thread. Nothing is compared until the reader opens
/// the list; afterwards it stays open for as long as the app remembers it.
class SimilarThreadsController extends ChangeNotifier {
  SimilarThreadsController(this._service, this._repository, this.threadId);

  final SemanticService _service;
  final ForumRepository _repository;
  final String threadId;

  int _run = 0;
  String _title = '';
  Set<String> _boardIds = const {};
  bool _expanded = false, _loading = false, _failed = false;

  /// The index was still growing when [threads] were picked.
  bool _partial = false;
  List<SimilarThread>? _threads;
  Map<String, String> _sentences = const {};

  bool get expanded => _expanded;
  bool get loading => _loading;
  bool get failed => _failed;

  /// Null until the first comparison ends.
  List<SimilarThread>? get threads => _threads;
  String? sentenceFor(UnifiedLocalHit hit) => _sentences[hit.id];

  void toggle({required String title, required Set<String> boardIds}) {
    _expanded = !_expanded;
    _title = title;
    _setBoards(boardIds);
    if (_expanded && !_loading && (_threads == null || _partial)) {
      unawaited(_load());
    } else {
      notifyListeners();
    }
  }

  /// Drops what was found in other boards, and looks again if it was on show.
  void showBoards(Set<String> boardIds) {
    if (!_expanded || !_setBoards(boardIds)) return;
    unawaited(_load());
  }

  bool _setBoards(Set<String> boardIds) {
    if (setEquals(boardIds, _boardIds)) return false;
    _boardIds = boardIds;
    _threads = null;
    // A comparison still running looks at the old boards.
    _run++;
    _loading = false;
    return true;
  }

  void retry() => unawaited(_load());

  /// Call when the index is complete, to replace what was picked too early.
  void indexCompleted() {
    if (_expanded && _partial && !_loading) unawaited(_load());
  }

  bool get _indexed => _service.phase == SemanticPhase.ready;

  Future<void> _load() async {
    final run = ++_run;
    _loading = true;
    _failed = false;
    notifyListeners();
    final SemanticRelated found;
    try {
      final partial = !_indexed;
      found = await _service.related(
        ThreadSeed(threadId: threadId, title: _title),
        category: LocalSearchCategory.post,
        boardIds: _boardIds,
        limit: similarThreadLimit,
      );
      final threads = [
        for (final card in found.cards)
          (
            card: card,
            summary: await _repository.cachedThread(card.hit.threadId!),
          ),
      ];
      if (run != _run) return;
      _threads = threads;
      _partial = partial;
    } catch (_) {
      if (run != _run) return;
      _failed = true;
      return;
    } finally {
      if (run == _run) {
        _loading = false;
        notifyListeners();
      }
    }
    try {
      final sentences = await _service.closestSentences(
        found.text,
        found.cards,
      );
      if (run != _run) return;
      if (sentences.isNotEmpty) {
        _sentences = sentences;
        notifyListeners();
      }
    } catch (_) {
      // The list is complete without an emphasised sentence.
    }
    // The pass may have ended while this comparison was under way.
    if (run == _run && _indexed) indexCompleted();
  }
}

/// The lists of recently read threads, so that coming back finds them as they
/// were left.
class SimilarThreadsMemory {
  SimilarThreadsMemory(this._create);
  static const _capacity = 20;

  final SimilarThreadsController Function(String threadId) _create;
  final _recent = <String, SimilarThreadsController>{};

  SimilarThreadsController of(String threadId) {
    final controller = _recent.remove(threadId) ?? _create(threadId);
    _recent[threadId] = controller;
    if (_recent.length > _capacity) _recent.remove(_recent.keys.first);
    return controller;
  }
}

final similarThreadsProvider = Provider<SimilarThreadsMemory>((ref) {
  final service = ref.watch(semanticServiceProvider);
  final repository = ref.watch(forumRepositoryProvider);
  return SimilarThreadsMemory(
    (threadId) => SimilarThreadsController(service, repository, threadId),
  );
});
