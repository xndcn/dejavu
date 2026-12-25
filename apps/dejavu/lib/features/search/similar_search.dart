import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/foundation.dart' show listEquals, setEquals;
import 'package:forui/forui.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/semantic/seed.dart';
import '../../core/semantic_service.dart';
import '../settings/semantic_status.dart';

/// How local search compares a query with the cache.
enum LocalSearchMode { exact, similar }

/// Literal hits placed above similar ones. The full list is one tap away.
const literalHitsInSimilar = 5;

/// Cards previewed when literal search finds nothing.
const similarPreviewCount = 3;

/// Results of one search.
const similarResultLimit = 20;

/// Leading cards whose closest sentence is worked out.
const similarSentenceCards = 8;

/// How often a shorter list is repeated while the index is being built.
const similarRefreshInterval = Duration(seconds: 2);

/// Runs similarity searches for one search page. It keeps the previous cards
/// until new ones arrive, then adds the closest sentences.
class SimilarSearchController extends ChangeNotifier {
  SimilarSearchController(this._service);

  /// Each run is one inference, so typing settles longer than for SQL.
  static const _debounce = Duration(milliseconds: 220);

  final SemanticService _service;
  Timer? _timer;
  int _generation = 0;
  bool _disposed = false;
  String _query = '';
  SemanticSeed? _seed;
  ({
    String query,
    SemanticSeed? seed,
    LocalSearchCategory category,
    Set<String>? boardIds,
  })?
  _answered;
  LocalSearchCategory _category = LocalSearchCategory.all;
  Set<String>? _boardIds;
  List<String> _literalIds = const [];
  List<SemanticHit> _cards = const [];
  Map<String, String> _sentences = const {};
  bool _loading = false, _failed = false, _searched = false;
  bool _wholeThread = false;

  List<SemanticHit> get cards => _cards;
  bool get loading => _loading;
  bool get failed => _failed;

  /// Whether [cards] belong to this request rather than to an earlier one.
  bool answers(
    String query,
    LocalSearchCategory category,
    Set<String>? boardIds, {
    SemanticSeed? seed,
  }) =>
      _answered?.query == query &&
      _answered?.seed == seed &&
      _answered?.category == category &&
      setEquals(_answered?.boardIds, boardIds);

  /// Whether [cards] answer a finished search rather than none at all.
  bool get searched => _searched;

  /// Whether the seed was too short, so its whole thread was used.
  bool get wholeThread => _wholeThread;

  /// The sentence of [hit] closest to the query, once known.
  String? sentenceFor(UnifiedLocalHit hit) => _sentences[hit.id];

  /// Searches unless the same request is already answered or running. With a
  /// [seed] the results are like it, and [query] is empty.
  /// [refresh] repeats it, for example after more content was indexed.
  void update({
    required String query,
    required LocalSearchCategory category,
    required Set<String>? boardIds,
    required List<UnifiedLocalHit> literal,
    SemanticSeed? seed,
    bool refresh = false,
  }) {
    final ids = [for (final hit in literal) hit.id];
    final same =
        query == _query &&
        seed == _seed &&
        category == _category &&
        setEquals(boardIds, _boardIds) &&
        listEquals(ids, _literalIds);
    if (same && !refresh && !_failed) return;
    if (!_service.enabled) return;
    _query = query;
    _seed = seed;
    _category = category;
    _boardIds = boardIds;
    _literalIds = ids;
    final run = ++_generation;
    _timer?.cancel();
    _loading = true;
    // Only typing needs to settle first.
    _timer = Timer(
      seed == null ? _debounce : Duration.zero,
      () => unawaited(_search(run, literal)),
    );
    _notify();
  }

  void clear() {
    if (_query.isEmpty && _seed == null && _cards.isEmpty) return;
    _generation++;
    _timer?.cancel();
    _query = '';
    _seed = null;
    _wholeThread = false;
    _answered = null;
    _cards = const [];
    _sentences = const {};
    _loading = _failed = _searched = false;
    _notify();
  }

  Future<void> _search(int run, List<UnifiedLocalHit> literal) async {
    bool current() => run == _generation && !_disposed;
    final query = _query;
    final seed = _seed;
    final request = (
      query: query,
      seed: seed,
      category: _category,
      boardIds: _boardIds,
    );
    final String text;
    try {
      final SemanticRelated found = seed == null
          ? (
              cards: await _service.search(
                query,
                category: _category,
                boardIds: _boardIds,
                literal: literal,
                limit: similarResultLimit,
              ),
              text: query,
              wholeThread: false,
            )
          : await _service.related(
              seed,
              category: _category,
              boardIds: _boardIds,
              limit: similarResultLimit,
            );
      if (!current()) return;
      final cards = found.cards;
      text = found.text;
      _wholeThread = found.wholeThread;
      // A repeated search leaves the emphasis of unchanged cards alone.
      final shown = _answered?.query == query && _answered?.seed == seed
          ? {for (final card in _cards) card.hit.id: card.passage}
          : const <String, String>{};
      _sentences = {
        for (final card in cards)
          if (shown[card.hit.id] == card.passage)
            card.hit.id: ?_sentences[card.hit.id],
      };
      _cards = cards;
      _answered = request;
      _loading = _failed = false;
      _searched = true;
      _notify();
    } catch (_) {
      if (!current()) return;
      _cards = const [];
      _answered = request;
      _loading = false;
      _failed = _searched = true;
      _notify();
      return;
    }
    try {
      final sentences = await _service.closestSentences(text, [
        for (final card in _cards.take(similarSentenceCards))
          if (!_sentences.containsKey(card.hit.id)) card,
      ]);
      if (!current() || sentences.isEmpty) return;
      _sentences = {..._sentences, ...sentences};
      _notify();
    } catch (_) {
      // The cards are complete without an emphasised sentence.
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

/// 「精确 | 相似」, fixed at the right of the category chips.
class LocalSearchModeSwitch extends StatelessWidget {
  const LocalSearchModeSwitch({
    required this.mode,
    required this.onChanged,
    this.exactAvailable = true,
    super.key,
  });
  final LocalSearchMode mode;
  final ValueChanged<LocalSearchMode> onChanged;

  /// False while results are like a thread, which has no words to match.
  final bool exactAvailable;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.textScalerOf(context).scale(12) * 7.5;
    return SizedBox(
      width: width,
      child: EditorialSegmentedControl<LocalSearchMode>(
        key: const Key('local_search_mode'),
        compact: true,
        segments: [
          EditorialSegment(
            value: LocalSearchMode.exact,
            label: '精确',
            enabled: exactAvailable,
          ),
          const EditorialSegment(value: LocalSearchMode.similar, label: '相似'),
        ],
        selected: mode,
        onChanged: onChanged,
      ),
    );
  }
}

/// 「相似于 …」 in the search box, removable to search by words again.
class SimilarSeedChip extends StatelessWidget {
  const SimilarSeedChip({
    required this.seed,
    required this.onRemove,
    super.key,
  });
  final SemanticSeed seed;
  final VoidCallback onRemove;

  static String describe(SemanticSeed seed) => switch (seed) {
    ThreadSeed(:final title) => title,
    FloorSeed(:final title, :final floor) =>
      floor == null ? title : '#$floor 楼 · $title',
    TextSeed(:final text) => '“${text.trim().replaceAll(RegExp(r'\s+'), ' ')}”',
  };

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final label = '相似于 ${describe(seed)}';
    return Container(
      key: const Key('similar_seed_chip'),
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.only(left: 8),
      decoration: BoxDecoration(
        color: tokens.accentPrimarySoft,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
        border: Border.all(color: tokens.accentPrimaryBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: Tooltip(
              message: label,
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.uiLabel.copyWith(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.inkPrimary,
                ),
              ),
            ),
          ),
          IconButton(
            key: const Key('similar_seed_remove'),
            tooltip: '改为按文字搜索',
            onPressed: onRemove,
            visualDensity: VisualDensity.compact,
            iconSize: 14,
            icon: Icon(FLucideIcons.x, color: tokens.inkSecondary),
          ),
        ],
      ),
    );
  }
}

/// Offers the feature where its results would appear.
class SimilarSetupCard extends StatelessWidget {
  const SimilarSetupCard({
    required this.service,
    required this.onEnable,
    super.key,
  });
  final SemanticService service;
  final VoidCallback onEnable;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final size = service.installed
        ? '模型已在本机，不需要重新下载。'
        : '模型 ${formatMiB(service.modelBytes)}，只在本机运行。';
    return DejavuSurface(
      key: const Key('similar_setup_card'),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('按意思再找一遍', style: type.feedTitle),
          const SizedBox(height: 4),
          Text(
            '启用语义搜索后，这里会列出说法不同、意思接近的帖子和笔记。$size',
            style: type.uiLabel.copyWith(
              color: tokens.inkSecondary,
              height: 1.6,
            ),
          ),
          if (service.error case final message?) ...[
            const SizedBox(height: 4),
            Text(
              message,
              style: type.uiLabel.copyWith(color: tokens.semanticDanger),
            ),
          ],
          const SizedBox(height: 10),
          EditorialButton(
            key: const Key('similar_enable'),
            label: '启用语义搜索',
            icon: FLucideIcons.textSearch,
            compact: true,
            variant: EditorialButtonVariant.ai,
            onPressed: onEnable,
          ),
        ],
      ),
    );
  }
}

/// Says why similar results may still be incomplete. Empty when they are not.
class SimilarProgressLine extends StatelessWidget {
  const SimilarProgressLine({required this.service, this.onRefresh, super.key});
  final SemanticService service;

  /// Set when the list below is full and so no longer follows the progress.
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final done = semanticPercent(service.progress);
    final (String? text, double? progress) = switch (service.phase) {
      SemanticPhase.downloading => (
        '正在下载模型 ${semanticPercent(service.downloadProgress)}%',
        service.downloadProgress,
      ),
      SemanticPhase.indexing when service.total == 0 => ('正在清点本机内容', null),
      SemanticPhase.indexing => (
        onRefresh == null ? '已整理 $done%，相似结果会继续补全' : '已整理 $done%，可能有更接近的内容',
        service.progress,
      ),
      SemanticPhase.paused when service.total == 0 => ('整理已暂停，新内容暂时搜不到', 0),
      SemanticPhase.paused => ('整理已暂停，只比较已整理的 $done%', service.progress),
      SemanticPhase.waiting => ('接上电源后继续整理，目前已整理 $done%', service.progress),
      SemanticPhase.failed => (service.error, null),
      SemanticPhase.off || SemanticPhase.ready => (null, null),
    };
    if (text == null) return const SizedBox.shrink();
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Padding(
      key: const Key('similar_progress'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  text,
                  style: type.uiLabel.copyWith(
                    fontSize: 11.5,
                    color: tokens.inkSecondary,
                  ),
                ),
              ),
              if (service.phase == SemanticPhase.indexing && onRefresh != null)
                InkWell(
                  key: const Key('similar_refresh'),
                  onTap: onRefresh,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 2, 6),
                    child: Text(
                      '更新结果',
                      style: type.uiLabel.copyWith(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.accentPrimary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (service.phase == SemanticPhase.failed)
            Align(
              alignment: Alignment.centerLeft,
              child: EditorialButton(
                key: const Key('similar_index_retry'),
                label: '重试',
                compact: true,
                variant: EditorialButtonVariant.subtle,
                onPressed: service.retry,
              ),
            )
          else
            EditorialAiHairline(
              phase: EditorialAiProgressPhase.tooling,
              determinateProgress: progress,
            ),
        ],
      ),
    );
  }
}

/// The excerpt of a similar result. Once the closest [sentence] is known the
/// excerpt starts near it and underlines it.
TextSpan similarExcerptSpan(
  SemanticHit card,
  String? sentence, {
  required TextStyle baseStyle,
  required DejavuThemeTokens tokens,
}) {
  final text = card.passage.replaceAll('\n', ' ');
  final target = sentence?.replaceAll('\n', ' ');
  final at = target == null ? -1 : text.indexOf(target);
  if (at < 0) return TextSpan(text: card.hit.snippet, style: baseStyle);
  const lead = 24;
  var start = at > lead ? at - lead : 0;
  // Do not cut a surrogate pair in half.
  if (start > 0 && (text.codeUnitAt(start) & 0xfc00) == 0xdc00) start--;
  return TextSpan(
    style: baseStyle,
    children: [
      TextSpan(text: '${start > 0 ? '…' : ''}${text.substring(start, at)}'),
      RuledTextSpan(
        text: target!,
        style: baseStyle.copyWith(color: tokens.inkPrimary),
        rule: EditorialTextRule(
          color: card.hit.isAiChannel ? tokens.accentAi : tokens.accentPrimary,
        ),
      ),
      TextSpan(text: text.substring(at + target.length)),
    ],
  );
}
