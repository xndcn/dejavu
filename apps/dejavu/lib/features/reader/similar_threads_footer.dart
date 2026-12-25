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

/// The last line of a thread: 「全帖完」 and 「相似主题」 together in the middle,
/// away from both edges and from the minimap handle at the right one.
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
    return _CentredLine(
      ruled: true,
      text: _unbroken(widget.endLabel),
      textStyle: type.metaMono.copyWith(
        fontSize: _CentredLine.textSize,
        color: tokens.inkMuted,
      ),
      button: _LineButton(
        key: const Key('similar_threads_toggle'),
        label: '相似主题',
        color: color,
        expanded: expanded,
        icon: AnimatedRotation(
          turns: expanded ? .5 : 0,
          duration: DejavuMotion.standard(context),
          curve: DejavuMotion.standardCurve,
          child: Icon(
            FLucideIcons.chevronDown,
            size: _LineButton.iconSize,
            color: color,
          ),
        ),
        onTap: _toggle,
      ),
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
          _CentredLine(
            text: threads == null && _similar.loading
                ? '正在比较本机缓存的主题…'
                : '按意思接近排列，未必都相关',
            textStyle: note.copyWith(fontSize: _CentredLine.textSize),
            button: _LineButton(
              key: const Key('similar_threads_all'),
              label: '全部相似',
              color: tokens.accentPrimary,
              icon: Icon(
                FLucideIcons.chevronRight,
                size: _LineButton.iconSize,
                color: tokens.accentPrimary,
              ),
              onTap: widget.onShowAll,
            ),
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

/// A quiet [text] and the [button] that belongs to it, side by side in the
/// middle, or one above the other where a line is too short for both.
class _CentredLine extends StatelessWidget {
  const _CentredLine({
    required this.text,
    required this.textStyle,
    required this.button,
    this.ruled = false,
  });

  final String text;
  final TextStyle textStyle;
  final _LineButton button;

  /// Whether short rules close the line on both sides.
  final bool ruled;

  /// Close enough to the button's 12.5 for the characters to be equally tall
  /// on a screen of one pixel per point.
  static const textSize = 12.0;
  static const _rule = 22.0, _gap = 12.0, _dot = 3.0;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    Widget rule() => _OnText(
      style: _LineButton.styleOf(context),
      child: Container(width: _rule, height: 1, color: tokens.borderStrong),
    );
    // The button is padded, so its side takes that much less.
    const beside = _gap - _LineButton.padding;
    const ruledExtras = 2 * _rule + 2 * _gap + _dot + 2 * beside;
    const plainExtras = _LineButton.padding + beside;
    final label = Text(
      text,
      textAlign: TextAlign.center,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      strutStyle: _LineButton.strutOf(context),
      style: textStyle,
    );
    final needed =
        _widthOf(context, text, textStyle) +
        _widthOf(context, button.label, _LineButton.styleOf(context)) +
        _LineButton.chrome +
        (ruled ? ruledExtras : plainExtras);
    return LayoutBuilder(
      builder: (context, box) {
        if (needed.ceil() > box.maxWidth) {
          return Column(
            children: [
              Padding(padding: const EdgeInsets.only(top: 10), child: label),
              button,
            ],
          );
        }
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          // The two texts differ in font and size: centred boxes would leave
          // the words uneven. They share a strut as well, because each text is
          // snapped to whole pixels by its own box.
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            if (ruled) ...[
              rule(),
              const SizedBox(width: _gap),
            ] else
              const SizedBox(width: _LineButton.padding),
            Flexible(child: label),
            if (ruled) ...[
              const SizedBox(width: _gap),
              _OnText(
                style: _LineButton.styleOf(context),
                child: Container(
                  width: _dot,
                  height: _dot,
                  decoration: BoxDecoration(
                    color: tokens.borderStrong,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ],
            const SizedBox(width: beside),
            button,
            if (ruled) ...[const SizedBox(width: beside), rule()],
          ],
        );
      },
    );
  }

  /// As wide as a [Text] with this style would be on one line.
  static double _widthOf(BuildContext context, String text, TextStyle style) {
    var merged = DefaultTextStyle.of(context).style.merge(style);
    if (MediaQuery.boldTextOf(context)) {
      merged = merged.copyWith(fontWeight: FontWeight.bold);
    }
    final painter = TextPainter(
      text: TextSpan(text: text, style: merged),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }
}

class _LineButton extends StatelessWidget {
  const _LineButton({
    required this.label,
    required this.color,
    required this.icon,
    required this.onTap,
    this.expanded,
    super.key,
  });

  final String label;
  final Color color;
  final Widget icon;
  final VoidCallback onTap;
  final bool? expanded;

  static const padding = 8.0, iconSize = 14.0, _iconGap = 4.0;

  /// What the button adds to the width of its label.
  static const double chrome = 2 * padding + _iconGap + iconSize;

  static TextStyle styleOf(BuildContext context) => DejavuTypography.of(
    context,
  ).uiLabel.copyWith(fontSize: 12.5, fontWeight: FontWeight.w600);

  /// The line box shared with the text beside the button.
  static StrutStyle strutOf(BuildContext context) =>
      StrutStyle.fromTextStyle(styleOf(context), forceStrutHeight: true);

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    expanded: expanded,
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: padding),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    label,
                    softWrap: false,
                    strutStyle: strutOf(context),
                    style: styleOf(context).copyWith(color: color),
                  ),
                  const SizedBox(width: _iconGap),
                  _OnText(style: styleOf(context), child: icon),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Gives [child] a baseline, so that in a row aligned by baselines its middle
/// is level with the middle of Chinese characters in [style].
class _OnText extends SingleChildRenderObjectWidget {
  const _OnText({required this.style, required Widget super.child});

  final TextStyle style;

  /// Where the middle of a Chinese character is above the baseline, in ems.
  static const _middle = .38;

  double _lift(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(style.fontSize!) * _middle;

  @override
  _RenderOnText createRenderObject(BuildContext context) =>
      _RenderOnText(_lift(context));

  @override
  void updateRenderObject(BuildContext context, _RenderOnText renderObject) =>
      renderObject.lift = _lift(context);
}

class _RenderOnText extends RenderProxyBox {
  _RenderOnText(this._lift);

  double _lift;
  set lift(double value) {
    if (value == _lift) return;
    _lift = value;
    markNeedsLayout();
  }

  @override
  double computeDistanceToActualBaseline(TextBaseline baseline) =>
      size.height / 2 + _lift;

  @override
  double computeDryBaseline(
    BoxConstraints constraints,
    TextBaseline baseline,
  ) => getDryLayout(constraints).height / 2 + _lift;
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
