import 'dart:async';
import 'dart:math' as math;

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/semantic_service.dart';
import '../feed/feed_row.dart';
import '../search/similar_search.dart';
import '../search/similar_threads.dart';

/// The last line of a thread: 「全帖完」 at the left, 「相似主题」 at the right.
/// The list opens below this line, which then serves as its header.
class SimilarThreadsFooter extends ConsumerStatefulWidget {
  const SimilarThreadsFooter({
    required this.threadId,
    required this.title,
    required this.endLabel,
    required this.onOpen,
    required this.onShowAll,
    required this.bottomInset,
    super.key,
  });

  final String threadId, title, endLabel;
  final ValueChanged<SimilarThread> onOpen;
  final VoidCallback onShowAll;

  /// The part of the viewport covered by the reader's own controls.
  final double bottomInset;

  @override
  ConsumerState<SimilarThreadsFooter> createState() =>
      _SimilarThreadsFooterState();
}

class _SimilarThreadsFooterState extends ConsumerState<SimilarThreadsFooter>
    with SingleTickerProviderStateMixin {
  late final AnimationController _open;
  late final SemanticService _service;
  late SimilarThreadsController _similar;
  late SemanticPhase _phase;
  StreamSubscription<Map<String, ReadProgress>>? _readSub;
  Map<String, ReadProgress> _progress = const {};
  List<String> _watched = const [];

  /// Whether the list was opened here and the page still follows it. A reader
  /// who scrolls away, or comes back later, is left where they are.
  bool _following = false;

  /// Offsets the last reveal went from and to; later results may extend it.
  ({double from, double to})? _reveal;

  @override
  void initState() {
    super.initState();
    _service = ref.read(semanticServiceProvider)..addListener(_onService);
    _phase = _service.phase;
    _open = AnimationController(vsync: this);
    _attach();
  }

  @override
  void didUpdateWidget(SimilarThreadsFooter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.threadId == widget.threadId) return;
    _similar.removeListener(_onSimilar);
    _attach();
  }

  void _attach() {
    _similar = ref.read(similarThreadsProvider).of(widget.threadId)
      ..addListener(_onSimilar);
    _following = false;
    _reveal = null;
    _open.value = _similar.expanded ? 1 : 0;
    _watchProgress();
    // Boards or the index may have changed since the list was made. Other
    // readers of this thread listen too, so not while the tree is building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _similar.showBoards(_boardIds());
      if (_phase == SemanticPhase.ready) _similar.indexCompleted();
    });
  }

  Set<String> _boardIds() => boardIdsUnder(
    ref.read(boardCatalogProvider),
    ref.read(visibleRootBoardIdsProvider),
  );

  @override
  void dispose() {
    _service.removeListener(_onService);
    _similar.removeListener(_onSimilar);
    unawaited(_readSub?.cancel());
    _open.dispose();
    super.dispose();
  }

  void _onService() {
    final phase = _service.phase;
    if (phase == SemanticPhase.ready && phase != _phase) {
      _similar.indexCompleted();
    }
    _phase = phase;
    if (mounted) setState(() {});
  }

  void _onSimilar() {
    if (!mounted) return;
    _watchProgress();
    _syncOpen();
    setState(() {});
    if (_similar.expanded && _following) _revealAfterLayout();
  }

  void _watchProgress() {
    final ids = [
      for (final thread in _similar.threads ?? const <SimilarThread>[])
        thread.card.hit.threadId!,
    ];
    if (ids.join('|') == _watched.join('|')) return;
    _watched = ids;
    unawaited(_readSub?.cancel());
    _readSub = ref.read(forumRepositoryProvider).watchReadStates(ids).listen((
      states,
    ) {
      if (mounted) setState(() => _progress = states);
    });
  }

  /// The same thread may be open twice, so the animation follows the shared
  /// state rather than the tap.
  void _syncOpen() {
    final opening =
        _open.status == AnimationStatus.forward || _open.isCompleted;
    if (_similar.expanded == opening) return;
    _open.duration = DejavuMotion.standard(context);
    unawaited(_similar.expanded ? _open.forward() : _open.reverse());
  }

  void _toggle() {
    unawaited(HapticFeedback.selectionClick());
    _following = !_similar.expanded;
    _reveal = null;
    _similar.toggle(title: widget.title, boardIds: _boardIds());
  }

  /// Brings the whole list into view, but never pushes its header out.
  void _revealAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_similar.expanded || !_following) return;
      final box = context.findRenderObject();
      final position = Scrollable.maybeOf(context)?.position;
      if (box is! RenderBox || !box.hasSize || position == null) return;
      final at = position.pixels;
      final last = _reveal;
      if (last != null &&
          (position.userScrollDirection != ScrollDirection.idle ||
              at < last.from - 1 ||
              at > last.to + 1)) {
        _following = false;
        return;
      }
      final viewport = RenderAbstractViewport.of(box);
      final target = math
          .min(
            viewport.getOffsetToReveal(box, 0).offset,
            viewport.getOffsetToReveal(box, 1).offset + widget.bottomInset,
          )
          .clamp(position.minScrollExtent, position.maxScrollExtent);
      if (target <= at + 1) return;
      _reveal = (from: last?.from ?? at, to: target);
      if (MediaQuery.disableAnimationsOf(context)) {
        position.jumpTo(target);
        return;
      }
      unawaited(
        position.animateTo(
          target,
          duration: DejavuMotion.standard(context),
          curve: DejavuMotion.standardCurve,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    ref.listen(visibleRootBoardIdsProvider, (_, _) {
      _similar.showBoards(_boardIds());
    });
    if (!_service.enabled) {
      return Center(
        child: Text(
          '— ${widget.endLabel} —',
          style: type.metaMono.copyWith(color: tokens.inkMuted),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(tokens, type),
        AnimatedBuilder(
          animation: _open,
          builder: (context, child) {
            if (_open.isDismissed && !_similar.expanded) {
              return const SizedBox.shrink();
            }
            final shown = DejavuMotion.standardCurve.transform(_open.value);
            // Opening takes the full height at once, so the scroll target is
            // known. Closing shrinks, and the page settles with it.
            return ClipRect(
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: _similar.expanded ? 1 : shown,
                child: Opacity(
                  opacity: shown,
                  child: Transform.translate(
                    offset: Offset(0, (1 - shown) * 8),
                    child: child,
                  ),
                ),
              ),
            );
          },
          child: _buildList(tokens, type),
        ),
      ],
    );
  }

  Widget _buildHeader(DejavuThemeTokens tokens, DejavuTypography type) {
    final expanded = _similar.expanded;
    final color = expanded ? tokens.accentPrimary : tokens.inkSecondary;
    return Row(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => Row(
              children: [
                // The line takes what the label leaves.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: math.max(0, box.maxWidth - 12),
                  ),
                  child: Text(
                    _unbroken(widget.endLabel),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: type.metaMono.copyWith(color: tokens.inkMuted),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Container(height: 1, color: tokens.borderSubtle),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 4),
        Semantics(
          button: true,
          expanded: expanded,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: const Key('similar_threads_toggle'),
              onTap: _toggle,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '相似主题',
                        softWrap: false,
                        style: type.uiLabel.copyWith(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: color,
                        ),
                      ),
                      const SizedBox(width: 4),
                      AnimatedRotation(
                        turns: expanded ? .5 : 0,
                        duration: DejavuMotion.standard(context),
                        curve: DejavuMotion.standardCurve,
                        child: Icon(
                          FLucideIcons.chevronDown,
                          size: 14,
                          color: color,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildList(DejavuThemeTokens tokens, DejavuTypography type) {
    final threads = _similar.threads;
    final note = type.uiLabel.copyWith(fontSize: 11.5, color: tokens.inkMuted);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SimilarProgressLine(service: _service),
          if (_similar.failed && threads == null)
            _message(
              '相似主题没有找完',
              note,
              action: EditorialButton(
                key: const Key('similar_threads_retry'),
                label: '重试',
                compact: true,
                variant: EditorialButtonVariant.subtle,
                onPressed: _similar.retry,
              ),
            )
          else if (threads == null)
            for (var i = 0; i < similarThreadLimit; i++) const _Placeholder()
          else if (threads.isEmpty)
            _message('本机还没有可以比较的主题', note)
          else
            for (final thread in threads)
              _ThreadRow(
                thread: thread,
                progress: _progress[thread.card.hit.threadId],
                sentence: _similar.sentenceFor(thread.card.hit),
                onTap: () => widget.onOpen(thread),
              ),
          Row(
            children: [
              Expanded(
                child: Text(
                  threads == null && _similar.loading
                      ? '正在比较本机缓存的主题…'
                      : '按意思接近排列，未必都相关',
                  style: note,
                ),
              ),
              Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: const Key('similar_threads_all'),
                  onTap: widget.onShowAll,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '全部相似',
                            softWrap: false,
                            style: type.uiLabel.copyWith(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.accentPrimary,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            FLucideIcons.chevronRight,
                            size: 14,
                            color: tokens.accentPrimary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _message(String text, TextStyle style, {Widget? action}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 18),
    child: Column(
      children: [
        Text(text, style: style),
        if (action != null) ...[const SizedBox(height: 8), action],
      ],
    ),
  );
}

/// [text] breaking only after a 「·」, so large text wraps between facts and
/// neither the page count nor the floor number is cut off.
String _unbroken(String text) =>
    text.replaceAll(' ', '\u00A0').replaceAll('·\u00A0', '· ');

const _rowPadding = EdgeInsets.fromLTRB(14, 11, 8, 11);

BoxDecoration _rowDivider(DejavuThemeTokens tokens) => BoxDecoration(
  border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
);

/// As tall as a row with a title of one line and an excerpt of two.
class _Placeholder extends StatelessWidget {
  const _Placeholder();

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final type = DejavuTypography.of(context);
    double line(TextStyle style, double height) =>
        scaler.scale(style.fontSize!) * height;
    Widget bar(double height, double width) => SizedBox(
      height: height,
      child: Align(
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: width,
          child: const EditorialPulseSkeleton(height: 11),
        ),
      ),
    );
    return Container(
      padding: _rowPadding,
      decoration: _rowDivider(DejavuThemeTokens.of(context)),
      child: Column(
        children: [
          bar(line(type.feedTitle, type.feedTitle.height ?? 1.4), .55),
          const SizedBox(height: 4),
          bar(scaler.scale(_excerptSize) * _excerptHeight, .95),
          bar(scaler.scale(_excerptSize) * _excerptHeight, .7),
          const SizedBox(height: 6),
          bar(line(type.metaMono, type.metaMono.height ?? 1.4), .3),
        ],
      ),
    );
  }
}

const _excerptSize = 12.5, _excerptHeight = 1.6;

class _ThreadRow extends ConsumerWidget {
  const _ThreadRow({
    required this.thread,
    required this.progress,
    required this.sentence,
    required this.onTap,
  });

  final SimilarThread thread;
  final ReadProgress? progress;
  final String? sentence;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final hit = thread.card.hit;
    final summary = thread.summary;
    final state = readVisualStateAt(
      summary?.lastPostAt.millisecondsSinceEpoch ?? 0,
      progress,
    );
    final read = state == ThreadReadVisualState.caughtUp;
    final board = hit.boardId.isEmpty
        ? null
        : ref.watch(boardCatalogProvider).label(hit.boardId);
    final posted = DateTime.fromMillisecondsSinceEpoch(
      hit.timestampMs,
      isUtc: true,
    );
    return Semantics(
      label: switch (state) {
        ThreadReadVisualState.neverRead => '未读帖子',
        ThreadReadVisualState.hasNewReplies => '有新回复',
        ThreadReadVisualState.caughtUp => null,
      },
      child: Container(
        decoration: _rowDivider(tokens),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: Key('similar_thread_${hit.threadId}'),
            onTap: onTap,
            child: Stack(
              children: [
                Padding(
                  padding: _rowPadding,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              hit.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: type.feedTitle.copyWith(
                                fontWeight: switch (state) {
                                  ThreadReadVisualState.caughtUp =>
                                    FontWeight.w400,
                                  ThreadReadVisualState.hasNewReplies =>
                                    FontWeight.w500,
                                  ThreadReadVisualState.neverRead =>
                                    FontWeight.w600,
                                },
                                color: read
                                    ? tokens.inkSecondary
                                    : tokens.inkPrimary,
                              ),
                            ),
                            if (hit.snippet.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              EditorialRuledText(
                                maxLines: 2,
                                similarExcerptSpan(
                                  thread.card,
                                  sentence,
                                  baseStyle: type.uiLabel.copyWith(
                                    fontSize: _excerptSize,
                                    fontWeight: FontWeight.w400,
                                    color: tokens.inkSecondary,
                                    height: _excerptHeight,
                                  ),
                                  tokens: tokens,
                                ),
                              ),
                            ],
                            const SizedBox(height: 6),
                            Text(
                              _unbroken(
                                [
                                  ?board,
                                  formatLastPostTime(posted),
                                  if (hit.floor case final floor?) '#$floor',
                                ].join(' · '),
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: type.metaMono.copyWith(
                                fontSize: 10.5,
                                color: tokens.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (summary != null) ...[
                        const SizedBox(width: 12),
                        FeedReplyBadge(
                          count: summary.replyCount,
                          readState: state,
                        ),
                      ],
                    ],
                  ),
                ),
                if (!read)
                  Positioned(
                    left: 0,
                    top: 12,
                    bottom: 12,
                    width: 3,
                    child: ColoredBox(
                      color: state == ThreadReadVisualState.neverRead
                          ? tokens.accentPrimary
                          : tokens.inkSecondary,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
