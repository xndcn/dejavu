import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

import '../ai_studio/ai_trajectory.dart';

/// Maps a [HighlightColor] from `forum_core` to `dejavu_ui`'s [EditorialHighlightSlot].
EditorialHighlightSlot highlightColorToSlot(HighlightColor color) =>
    switch (color) {
      HighlightColor.c1 => EditorialHighlightSlot.c1,
      HighlightColor.c2 => EditorialHighlightSlot.c2,
      HighlightColor.c3 => EditorialHighlightSlot.c3,
      HighlightColor.c4 => EditorialHighlightSlot.c4,
    };

/// Resolves the pure brush stroke color strictly from `DejavuThemeTokens`.
Color resolveHighlightBrushColor(
  DejavuThemeTokens tokens,
  HighlightColor color,
) => EditorialHighlightStyle.brushColor(tokens, highlightColorToSlot(color));

/// Resolves the WCAG AAA resting (`~0.075–0.078`) or expanded (`0.16`) wash color.
Color resolveHighlightWashColor(
  DejavuThemeTokens tokens,
  HighlightColor color, {
  bool expanded = false,
}) => EditorialHighlightStyle.washColor(
  tokens,
  highlightColorToSlot(color),
  expanded: expanded,
);

/// Traditional Chinese pigment name for a11y tooltips/Semantics (zero business semantics).
String resolveHighlightTraditionalName(
  DejavuThemeTokens tokens,
  HighlightColor color,
) => EditorialHighlightStyle.traditionalColorName(
  tokens,
  highlightColorToSlot(color),
);

/// Deterministic local unique ID generator for highlights (no external uuid dep needed).
int _highlightIdCounter = 0;

String generateLocalHighlightId(String postId) {
  _highlightIdCounter = (_highlightIdCounter + 1) & 0xFFFF;
  final ts = DateTime.now().toUtc().microsecondsSinceEpoch.toRadixString(36);
  final seq = _highlightIdCounter.toRadixString(36);
  return 'hl_${postId}_${ts}_$seq';
}

/// Exact selection hit captured directly from a paragraph's [SelectionListener]
/// inside Flutter's native selection tree — eliminates substring-search guessing
/// so common characters (like "的"/"是") in later posts or repeated words inside
/// the same paragraph always anchor to the exact selected offset.
final class ExactBlockHighlightSelection extends ResolvedHighlightSelection {
  const ExactBlockHighlightSelection({
    required this.postId,
    required super.blockIndex,
    required super.startOffset,
    required super.endOffset,
    required super.exactText,
    required super.prefix,
    required super.suffix,
  });

  final String postId;
}

/// Lightweight per-SelectionArea registry that tracks exact active paragraph
/// selections reported by [PostContentView]'s `SelectionListener`s.
final class HighlightSelectionTracker {
  final Map<(String postId, int blockIndex), ExactBlockHighlightSelection>
  _active = <(String, int), ExactBlockHighlightSelection>{};

  void reportBlockSelection(
    String postId,
    int blockIndex,
    ExactBlockHighlightSelection? selection,
  ) {
    final key = (postId, blockIndex);
    if (selection == null) {
      _active.remove(key);
    } else {
      _active[key] = selection;
    }
  }

  void clearBlock(String postId, int blockIndex) {
    _active.remove((postId, blockIndex));
  }

  void clearAll() {
    _active.clear();
  }

  /// Returns the primary active selection (earliest block when selection spans
  /// multiple blocks in a post, or the exact single-block selection).
  ExactBlockHighlightSelection? get primarySelection {
    if (_active.isEmpty) return null;
    final sorted = _active.values.toList()
      ..sort((a, b) {
        final p = a.postId.compareTo(b.postId);
        if (p != 0) return p;
        return a.blockIndex.compareTo(b.blockIndex);
      });
    return sorted.first;
  }

  /// Returns the primary selection strictly scoped to [postId], if any.
  ExactBlockHighlightSelection? primarySelectionForPost(String postId) {
    ExactBlockHighlightSelection? best;
    for (final s in _active.values) {
      if (s.postId != postId) continue;
      if (best == null || s.blockIndex < best.blockIndex) {
        best = s;
      }
    }
    return best;
  }
}

/// Maps a Flutter [RenderParagraph] selection range `[rawStart, rawEnd)` (where
/// inline [WidgetSpan]s occupy `\uFFFC` placeholder code units, such as emojis)
/// back to exact character offsets inside the canonical [textBlockRawPlainText]
/// string.
///
/// Each entry in [spanOffsetMap] is a `(renderStart, renderEnd, canonicalStart,
/// canonicalEnd)` segment built alongside the rendered [InlineSpan] list.
typedef HighlightRenderSpanSegment = ({
  int renderStart,
  int renderEnd,
  int canonicalStart,
  int canonicalEnd,
});

/// Translates a paragraph's rendered selection `[rawStart, rawEnd)` into an
/// [ExactBlockHighlightSelection] with trimmed whitespace bounds and 32-char
/// W3C `TextQuoteSelector` prefix/suffix context.
ExactBlockHighlightSelection? mapRenderSelectionToCanonicalBlock({
  required String postId,
  required int blockIndex,
  required String canonicalBlockText,
  required List<HighlightRenderSpanSegment> segments,
  required int rawStart,
  required int rawEnd,
}) {
  final lo = rawStart < rawEnd ? rawStart : rawEnd;
  final hi = rawStart < rawEnd ? rawEnd : rawStart;
  if (hi <= lo || canonicalBlockText.isEmpty) return null;

  int? cStart;
  int? cEnd;
  for (final seg in segments) {
    if (seg.renderEnd <= lo || seg.renderStart >= hi) continue;
    if (seg.canonicalEnd <= seg.canonicalStart) continue;
    final segCanonLen = seg.canonicalEnd - seg.canonicalStart;
    final segRenderLen = seg.renderEnd - seg.renderStart;
    final int mappedStart;
    final int mappedEnd;
    if (segRenderLen == segCanonLen) {
      mappedStart =
          seg.canonicalStart + (lo - seg.renderStart).clamp(0, segCanonLen);
      mappedEnd =
          seg.canonicalStart + (hi - seg.renderStart).clamp(0, segCanonLen);
    } else {
      // Atomic WidgetSpan mapping (if a WidgetSpan represents a canonical span):
      // selecting the placeholder maps cleanly to its canonical bounds.
      mappedStart = seg.canonicalStart;
      mappedEnd = seg.canonicalEnd;
    }
    if (mappedEnd <= mappedStart) continue;
    cStart = cStart == null
        ? mappedStart
        : (mappedStart < cStart ? mappedStart : cStart);
    cEnd = cEnd == null ? mappedEnd : (mappedEnd > cEnd ? mappedEnd : cEnd);
  }

  if (cStart == null || cEnd == null || cEnd <= cStart) return null;
  var start = cStart.clamp(0, canonicalBlockText.length);
  var end = cEnd.clamp(start, canonicalBlockText.length);
  // Trim leading/trailing whitespace while keeping exact offsets aligned.
  while (start < end && canonicalBlockText[start].trim().isEmpty) {
    start++;
  }
  while (end > start && canonicalBlockText[end - 1].trim().isEmpty) {
    end--;
  }
  if (end <= start) return null;

  final exact = canonicalBlockText.substring(start, end);
  final ctx = extractHighlightQuoteContext(canonicalBlockText, start, end);
  return ExactBlockHighlightSelection(
    postId: postId,
    blockIndex: blockIndex,
    startOffset: start,
    endOffset: end,
    exactText: exact,
    prefix: ctx.prefix,
    suffix: ctx.suffix,
  );
}

/// Extracted block-level selection target resolved from a [Content] post and
/// the user's selected plain-text snippet (fallback when exact listener bounds
/// are unavailable).
final class ResolvedHighlightSelection {
  const ResolvedHighlightSelection({
    required this.blockIndex,
    required this.startOffset,
    required this.endOffset,
    required this.exactText,
    required this.prefix,
    required this.suffix,
  });

  final int blockIndex;
  final int startOffset;
  final int endOffset;
  final String exactText;
  final String prefix;
  final String suffix;
}

/// Resolves a selected plain-text string against a post's [Content] blocks.
/// Prefers an exact single-block match; if the selection spans multiple
/// paragraphs, gracefully splits on line breaks and anchors on the first
/// non-empty paragraph match (never crashes or produces out-of-bounds offsets).
ResolvedHighlightSelection? resolveHighlightSelectionInContent(
  Content content,
  String rawSelectedText,
) {
  final normalized = rawSelectedText.replaceAll('\r\n', '\n').trim();
  if (normalized.isEmpty) return null;

  // Candidate snippets: full selection first, then individual non-empty lines
  // for cross-paragraph selections.
  final candidates = <String>[
    normalized,
    ...normalized
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty),
  ];

  for (final snippet in candidates) {
    for (var i = 0; i < content.blocks.length; i++) {
      final block = content.blocks[i];
      if (block is! TextBlock) continue;
      final blockText = textBlockRawPlainText(block);
      final idx = blockText.indexOf(snippet);
      if (idx >= 0) {
        final end = idx + snippet.length;
        final ctx = extractHighlightQuoteContext(blockText, idx, end);
        return ResolvedHighlightSelection(
          blockIndex: i,
          startOffset: idx,
          endOffset: end,
          exactText: snippet,
          prefix: ctx.prefix,
          suffix: ctx.suffix,
        );
      }
    }
  }
  return null;
}

/// Compact single-line editorial floating toolbar shown next to a text
/// selection (`[4 pure color dots] | [批注] [复制]` + optional `[引用] [找相似]`).
class HighlightSelectionFloatingBar extends StatelessWidget {
  const HighlightSelectionFloatingBar({
    super.key,
    required this.activeColor,
    required this.onPickColor,
    required this.onAnnotate,
    this.onExplainAi,
    required this.onCopy,
    this.onQuote,
    this.onFindSimilar,
  });

  final HighlightColor activeColor;
  final ValueChanged<HighlightColor> onPickColor;
  final VoidCallback onAnnotate;
  final VoidCallback? onExplainAi;
  final VoidCallback onCopy;
  final VoidCallback? onQuote;
  final VoidCallback? onFindSimilar;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final maxToolbarW = (MediaQuery.sizeOf(context).width - 24).clamp(
      200.0,
      420.0,
    );

    return Material(
      type: MaterialType.transparency,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxToolbarW),
        child: Container(
          key: const Key('highlight_selection_toolbar'),
          decoration: BoxDecoration(
            color: tokens.bgSurface,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
            border: Border.all(
              color: tokens.isDark ? tokens.borderStrong : tokens.borderSubtle,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: tokens.floatingShadowColor,
                blurRadius: tokens.isDark ? 18 : 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
            child: Stack(
              children: <Widget>[
                if (tokens.isDark)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: 1,
                    child: ColoredBox(color: tokens.floatingTopHighlight),
                  ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        for (final color in HighlightColor.values)
                          _HighlightColorDotButton(
                            key: Key('highlight_toolbar_dot_${color.key}'),
                            color: color,
                            selected: color == activeColor,
                            onTap: () => onPickColor(color),
                          ),
                        Container(
                          width: 1,
                          height: 16,
                          margin: const EdgeInsets.symmetric(horizontal: 6),
                          color: tokens.borderSubtle,
                        ),
                        if (onExplainAi != null)
                          _AiPill(
                            key: const Key('highlight_toolbar_ai_explain_btn'),
                            label: '解读',
                            icon: FLucideIcons.sparkles,
                            onTap: onExplainAi!,
                          ),
                        _ToolbarTextButton(
                          key: const Key('highlight_toolbar_annotate_btn'),
                          icon: FLucideIcons.penLine,
                          label: '批注',
                          tokens: tokens,
                          type: type,
                          onTap: onAnnotate,
                        ),
                        const SizedBox(width: 2),
                        _ToolbarTextButton(
                          key: const Key('highlight_toolbar_copy_btn'),
                          icon: FLucideIcons.copy,
                          label: '复制',
                          tokens: tokens,
                          type: type,
                          onTap: onCopy,
                        ),
                        if (onQuote != null) ...<Widget>[
                          const SizedBox(width: 2),
                          _ToolbarTextButton(
                            key: const Key('highlight_toolbar_quote_btn'),
                            icon: FLucideIcons.quote,
                            label: '引用',
                            tokens: tokens,
                            type: type,
                            onTap: onQuote!,
                          ),
                        ],
                        if (onFindSimilar != null) ...<Widget>[
                          const SizedBox(width: 2),
                          _ToolbarTextButton(
                            key: const Key('highlight_toolbar_similar_btn'),
                            icon: FLucideIcons.textSearch,
                            label: '找相似',
                            tokens: tokens,
                            type: type,
                            onTap: onFindSimilar!,
                          ),
                        ],
                      ],
                    ),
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

/// Compact inline action strip shown when tapping a pure highlight (without note):
/// `[4 color dots | 批注 | 复制 | 移除]`.
class HighlightQuickActionStrip extends StatelessWidget {
  const HighlightQuickActionStrip({
    super.key,
    required this.highlight,
    required this.onChangeColor,
    required this.onAnnotate,
    this.onExplainAi,
    required this.onCopy,
    required this.onDelete,
    required this.onClose,
  });

  final LocalPostHighlight highlight;
  final ValueChanged<HighlightColor> onChangeColor;
  final VoidCallback onAnnotate;
  final VoidCallback? onExplainAi;
  final VoidCallback onCopy;
  final VoidCallback onDelete;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return Container(
      key: Key('highlight_quick_bar_${highlight.id}'),
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(
          color: tokens.isDark ? tokens.borderStrong : tokens.borderSubtle,
        ),
        boxShadow: tokens.isDark
            ? null
            : <BoxShadow>[
                BoxShadow(
                  color: tokens.floatingShadowColor,
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        child: Stack(
          children: <Widget>[
            if (tokens.isDark)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 1,
                child: ColoredBox(color: tokens.floatingTopHighlight),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        for (final color in HighlightColor.values)
                          _HighlightColorDotButton(
                            key: Key(
                              'highlight_quick_dot_${highlight.id}_${color.key}',
                            ),
                            color: color,
                            selected: color == highlight.color,
                            onTap: () => onChangeColor(color),
                          ),
                      ],
                    ),
                    Container(
                      width: 1,
                      height: 14,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      color: tokens.borderSubtle,
                    ),
                    if (onExplainAi != null)
                      _AiPill(
                        key: Key('highlight_quick_ai_explain_${highlight.id}'),
                        label: '解读',
                        icon: FLucideIcons.sparkles,
                        onTap: onExplainAi!,
                      ),
                    _ToolbarTextButton(
                      key: Key('highlight_quick_annotate_${highlight.id}'),
                      icon: FLucideIcons.penLine,
                      label: '批注',
                      tokens: tokens,
                      type: type,
                      onTap: onAnnotate,
                    ),
                    _ToolbarTextButton(
                      key: Key('highlight_quick_copy_${highlight.id}'),
                      icon: FLucideIcons.copy,
                      label: '复制',
                      tokens: tokens,
                      type: type,
                      onTap: onCopy,
                    ),
                    _ToolbarTextButton(
                      key: Key('highlight_quick_delete_${highlight.id}'),
                      icon: FLucideIcons.trash2,
                      label: '移除',
                      tokens: tokens,
                      type: type,
                      colorOverride: tokens.semanticDanger,
                      onTap: onDelete,
                    ),
                    IconButton(
                      key: Key('highlight_quick_close_${highlight.id}'),
                      tooltip: '收起',
                      onPressed: onClose,
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 26,
                        minHeight: 26,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        FLucideIcons.x,
                        size: 13,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// N5 resting single-line hairline peek strip shown beneath paragraphs that
/// contain annotated highlights when `ReaderInlineNoteDisplayMode.peek` is enabled.
class HighlightInlinePeekStrip extends StatelessWidget {
  const HighlightInlinePeekStrip({
    super.key,
    required this.highlight,
    required this.onTap,
  });

  final LocalPostHighlight highlight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final brush = resolveHighlightBrushColor(tokens, highlight.color);

    return InkWell(
      key: Key('highlight_n5_peek_${highlight.id}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
      child: Padding(
        padding: const EdgeInsets.only(top: 5, bottom: 1),
        child: Row(
          children: <Widget>[
            if (highlight.isAi)
              Icon(FLucideIcons.sparkles, size: 11, color: tokens.accentAi)
            else
              Container(
                width: 13,
                height: 1.8,
                decoration: BoxDecoration(
                  color: brush,
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                highlight.noteText.replaceAll(RegExp(r'\s+'), ' ').trim(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.uiLabel.copyWith(
                  fontSize: 12,
                  height: 1.35,
                  fontWeight: FontWeight.w400,
                  color: tokens.inkMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A2 in-place expandable paragraph-below annotation drawer (zero modal overlay).
class HighlightInlineAnnotationDrawer extends StatefulWidget {
  const HighlightInlineAnnotationDrawer({
    super.key,
    required this.highlight,
    required this.startInEditMode,
    this.stream,
    this.onMode,
    this.onEscalate,

    required this.onChangeColor,
    required this.onSaveNote,
    required this.onCopyWithNote,
    required this.onDelete,
    required this.onCollapse,
  });

  final LocalPostHighlight highlight;
  static bool cancelFocusedEdit() {
    final editor = FocusManager.instance.primaryFocus?.context
        ?.findAncestorStateOfType<_HighlightInlineAnnotationDrawerState>();
    if (editor == null || !editor._editing) return false;
    editor._cancelEdit();
    return true;
  }

  final bool startInEditMode;
  final HighlightStream? stream;
  final ValueChanged<SelectionExplainMode>? onMode;
  final VoidCallback? onEscalate;
  final ValueChanged<HighlightColor> onChangeColor;
  final Future<void> Function(String noteText) onSaveNote;
  final VoidCallback onCopyWithNote;
  final VoidCallback onDelete;
  final VoidCallback onCollapse;

  @override
  State<HighlightInlineAnnotationDrawer> createState() =>
      _HighlightInlineAnnotationDrawerState();
}

class _HighlightInlineAnnotationDrawerState
    extends State<HighlightInlineAnnotationDrawer>
    with WidgetsBindingObserver {
  late bool _editing;
  late TextEditingController _ctrl;
  final FocusNode _focusNode = FocusNode();
  bool _saving = false;
  double _lastViewInsetBottom = 0;
  Timer? _ensureVisibleTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _focusNode.addListener(_onFocusChange);
    _editing =
        widget.startInEditMode ||
        (!widget.highlight.isAi && !widget.highlight.hasNote);
    _ctrl = TextEditingController(text: widget.highlight.noteText);
    if (_editing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _focusNode.requestFocus();
          _scheduleEnsureDrawerVisible();
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant HighlightInlineAnnotationDrawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.stream != null) {
      _editing = false;
      _ctrl.clear();
    } else if (oldWidget.highlight.id != widget.highlight.id) {
      _editing =
          widget.startInEditMode ||
          (!widget.highlight.isAi && !widget.highlight.hasNote);
      _ctrl.text = widget.highlight.noteText;
      if (_editing) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _focusNode.requestFocus();
            _scheduleEnsureDrawerVisible();
          }
        });
      }
    } else if (oldWidget.highlight.noteText != widget.highlight.noteText &&
        !_editing) {
      _ctrl.text = widget.highlight.noteText;
    } else if (!oldWidget.startInEditMode && widget.startInEditMode) {
      _editing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _focusNode.requestFocus();
          _scheduleEnsureDrawerVisible();
        }
      });
    }
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    if (!_editing || !_focusNode.hasFocus || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_editing || !_focusNode.hasFocus) return;
      final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
      if (bottomInset > 0 && (bottomInset - _lastViewInsetBottom).abs() > 1) {
        _lastViewInsetBottom = bottomInset;
        _ensureDrawerVisible();
      } else if (bottomInset == 0) {
        _lastViewInsetBottom = 0;
      }
    });
  }

  void _onFocusChange() {
    if (_focusNode.hasFocus && _editing) {
      _scheduleEnsureDrawerVisible();
    }
  }

  void _scheduleEnsureDrawerVisible() {
    _ensureVisibleTimer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editing) _ensureDrawerVisible();
    });
    // Re-run once after soft keyboard animation settles (~280ms on mobile IME)
    // so the entire drawer (including the bottom Save/Cancel row) clears the IME.
    _ensureVisibleTimer = Timer(const Duration(milliseconds: 280), () {
      if (mounted && _editing && _focusNode.hasFocus) {
        _ensureDrawerVisible();
      }
    });
  }

  void _ensureDrawerVisible() {
    if (!mounted) return;
    final ro = context.findRenderObject();
    if (ro == null || !ro.attached) return;
    final scrollable = Scrollable.maybeOf(context);
    if (scrollable == null) return;
    final isMobile = !DejavuMotion.isDesktopPlatform();
    unawaited(
      Scrollable.ensureVisible(
        context,
        // On mobile with IME open, position the drawer in the upper-middle of
        // the remaining visible viewport so both the input field and the bottom
        // Save/Cancel buttons remain clearly above the keyboard.
        alignment: isMobile ? 0.35 : 0.85,
        alignmentPolicy: ScrollPositionAlignmentPolicy.explicit,
        duration: DejavuMotion.micro(context),
        curve: DejavuMotion.standardCurve,
      ),
    );
  }

  @override
  void dispose() {
    _ensureVisibleTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _focusNode.removeListener(_onFocusChange);
    _ctrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _cancelEdit() {
    if (!widget.highlight.hasNote) {
      widget.onCollapse();
      return;
    }
    _focusNode.unfocus();
    setState(() {
      _editing = false;
      _ctrl.text = widget.highlight.noteText;
    });
  }

  Future<void> _save() async {
    if (_saving || (widget.highlight.isAi && _ctrl.text.trim().isEmpty)) return;
    setState(() => _saving = true);
    final trimmed = _ctrl.text.trim();
    try {
      await widget.onSaveNote(trimmed);
      if (!mounted) return;
      if (trimmed.isEmpty) {
        widget.onCollapse();
      } else {
        setState(() => _editing = false);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final hl = widget.highlight;
    final brush = resolveHighlightBrushColor(tokens, hl.color);
    final excerpt = hl.exactText.replaceAll(RegExp(r'\s+'), ' ').trim();

    return Container(
      key: Key('highlight_a2_drawer_${hl.id}'),
      margin: const EdgeInsets.only(top: 7),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(
          color: tokens.isDark ? tokens.borderStrong : tokens.borderSubtle,
        ),
        boxShadow: tokens.isDark
            ? null
            : <BoxShadow>[
                BoxShadow(
                  color: tokens.floatingShadowColor,
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        child: Stack(
          children: <Widget>[
            if (tokens.isDark)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 1,
                child: ColoredBox(color: tokens.floatingTopHighlight),
              ),
            // Left color hairline accent
            Positioned(
              top: 0,
              bottom: 0,
              left: 0,
              width: 2.5,
              child: hl.isAi
                  ? CustomPaint(
                      painter: AiHighlightRule(tokens.accentAi, width: 2.5),
                    )
                  : ColoredBox(color: brush),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (hl.isAi)
                    Row(
                      children: [
                        const AiHighlightLabel(),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '「$excerpt」',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type.uiLabel.copyWith(
                              fontSize: 11.5,
                              color: tokens.inkMuted,
                            ),
                          ),
                        ),
                        IconButton(
                          key: Key('highlight_drawer_collapse_${hl.id}'),
                          tooltip: '收起',
                          visualDensity: VisualDensity.compact,
                          onPressed: widget.onCollapse,
                          icon: Icon(
                            FLucideIcons.x,
                            size: 14,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ],
                    )
                  else
                    // Top row: color dot + truncated quote echo + 4 color dots + edit + collapse
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: <Widget>[
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 300),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: brush,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  excerpt,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: type.uiLabel.copyWith(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    color: tokens.inkMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            for (final color in HighlightColor.values)
                              _HighlightColorDotButton(
                                key: Key(
                                  'highlight_drawer_dot_${hl.id}_${color.key}',
                                ),
                                color: color,
                                selected: color == hl.color,
                                size: 13,
                                onTap: () => widget.onChangeColor(color),
                              ),
                            const SizedBox(width: 6),
                            if (!_editing)
                              _ToolbarTextButton(
                                key: Key('highlight_drawer_edit_${hl.id}'),
                                icon: FLucideIcons.penLine,
                                label: '编辑',
                                tokens: tokens,
                                type: type,
                                onTap: () {
                                  setState(() => _editing = true);
                                  WidgetsBinding.instance.addPostFrameCallback((
                                    _,
                                  ) {
                                    if (mounted) _focusNode.requestFocus();
                                  });
                                },
                              ),
                            _ToolbarTextButton(
                              key: Key('highlight_drawer_collapse_${hl.id}'),
                              icon: FLucideIcons.chevronUp,
                              label: '收起',
                              tokens: tokens,
                              type: type,
                              onTap: widget.onCollapse,
                            ),
                          ],
                        ),
                      ],
                    ),
                  const SizedBox(height: 8),

                  if (_editing)
                    CallbackShortcuts(
                      bindings: <ShortcutActivator, VoidCallback>{
                        const SingleActivator(
                          LogicalKeyboardKey.enter,
                          control: true,
                        ): _save,
                        const SingleActivator(
                          LogicalKeyboardKey.enter,
                          meta: true,
                        ): _save,
                        const SingleActivator(LogicalKeyboardKey.escape):
                            _cancelEdit,
                      },
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          TextField(
                            key: Key('highlight_drawer_input_${hl.id}'),
                            controller: _ctrl,
                            focusNode: _focusNode,
                            minLines: 2,
                            maxLines: 5,
                            scrollPadding: const EdgeInsets.fromLTRB(
                              20,
                              20,
                              20,
                              96,
                            ),
                            style: type.readingBody.copyWith(
                              fontSize: 13.5,
                              height: 1.5,
                              color: tokens.inkPrimary,
                            ),
                            decoration: InputDecoration(
                              hintText: hl.isAi
                                  ? '编辑解读或补充想法（Ctrl+Enter 保存）'
                                  : '写一句批注…（Ctrl+Enter 保存，清空保存仅删批注保留划线）',
                              hintStyle: type.uiLabel.copyWith(
                                fontSize: 12,
                                color: tokens.inkMuted,
                              ),
                              filled: true,
                              fillColor: tokens.bgSubtle,
                              contentPadding: const EdgeInsets.all(10),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(
                                  DejavuThemeTokens.rSm,
                                ),
                                borderSide: BorderSide(
                                  color: tokens.borderSubtle,
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(
                                  DejavuThemeTokens.rSm,
                                ),
                                borderSide: BorderSide(color: brush),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 6,
                            children: <Widget>[
                              EditorialButton(
                                key: Key('highlight_drawer_delete_${hl.id}'),
                                label: '移除划线',
                                variant: EditorialButtonVariant.ghost,
                                compact: true,
                                onPressed: _saving ? null : widget.onDelete,
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  EditorialButton(
                                    label: '取消',
                                    variant: EditorialButtonVariant.ghost,
                                    compact: true,
                                    onPressed: _saving ? null : _cancelEdit,
                                  ),
                                  const SizedBox(width: 6),
                                  ValueListenableBuilder<TextEditingValue>(
                                    valueListenable: _ctrl,
                                    builder: (_, value, _) => EditorialButton(
                                      key: Key(
                                        'highlight_drawer_save_${hl.id}',
                                      ),
                                      label: '保存',
                                      variant: hl.isAi
                                          ? EditorialButtonVariant.ai
                                          : EditorialButtonVariant.primary,
                                      compact: true,
                                      onPressed:
                                          _saving ||
                                              (hl.isAi &&
                                                  value.text.trim().isEmpty)
                                          ? null
                                          : _save,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    )
                  else if (hl.isAi)
                    _aiBody(tokens, type)
                  else ...<Widget>[
                    Text(
                      hl.noteText,
                      key: Key('highlight_drawer_note_body_${hl.id}'),
                      style: type.uiLabel.copyWith(
                        fontSize: 13.5,
                        height: 1.52,
                        fontWeight: FontWeight.w400,
                        color: tokens.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: <Widget>[
                        Text(
                          _formatHighlightTime(hl.updatedAt),
                          style: type.metaMono.copyWith(
                            fontSize: 10.5,
                            color: tokens.inkMuted,
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            _ToolbarTextButton(
                              key: Key('highlight_drawer_copy_${hl.id}'),
                              icon: FLucideIcons.copy,
                              label: '复制',
                              tokens: tokens,
                              type: type,
                              onTap: widget.onCopyWithNote,
                            ),
                            const SizedBox(width: 4),
                            _ToolbarTextButton(
                              key: Key('highlight_drawer_delete_${hl.id}'),
                              icon: FLucideIcons.trash2,
                              label: '移除划线',
                              tokens: tokens,
                              type: type,
                              colorOverride: tokens.semanticDanger,
                              onTap: widget.onDelete,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _aiBody(DejavuThemeTokens tokens, DejavuTypography type) {
    final hl = widget.highlight;
    final live = widget.stream;
    final active =
        SelectionExplainMode.values
            .where((m) => m.name == hl.aiMode)
            .firstOrNull ??
        SelectionExplainMode.explain;
    final body = type.uiLabel.copyWith(
      fontSize: 13.5,
      height: 1.52,
      fontWeight: FontWeight.w400,
      color: tokens.inkPrimary,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 4,
          runSpacing: 5,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final mode in SelectionExplainMode.values)
              _AiPill(
                key: Key('highlight_mode_${mode.name}_${hl.id}'),
                label: mode.label,
                active: active == mode,
                onTap: widget.onMode == null || active == mode
                    ? null
                    : () => widget.onMode!(mode),
              ),
            if (live != null) inlineAiStage(live.stage),
          ],
        ),
        const SizedBox(height: 8),
        if (live != null) ...[
          ValueListenableBuilder<String>(
            valueListenable: live.text,
            builder: (_, text, _) =>
                Text.rich(_aiNote(text, type), style: body),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: _ToolbarTextButton(
              key: Key('highlight_stop_${hl.id}'),
              icon: FLucideIcons.square,
              label: '停止',
              tokens: tokens,
              type: type,
              colorOverride: tokens.accentAi,
              onTap: live.stop,
            ),
          ),
          const EditorialAiHairline(phase: EditorialAiProgressPhase.streaming),
        ] else ...[
          Text.rich(
            _aiNote(hl.noteText, type),
            key: Key('highlight_drawer_note_body_${hl.id}'),
            style: body,
          ),
          const SizedBox(height: 8),
          OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.end,
            overflowSpacing: 5,
            children: [
              Wrap(
                children: [
                  _ToolbarTextButton(
                    key: Key('highlight_drawer_edit_${hl.id}'),
                    icon: FLucideIcons.penLine,
                    label: '编辑',
                    tokens: tokens,
                    type: type,
                    onTap: () {
                      setState(() => _editing = true);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _focusNode.requestFocus();
                      });
                    },
                  ),
                  _ToolbarTextButton(
                    key: Key('highlight_drawer_copy_${hl.id}'),
                    icon: FLucideIcons.copy,
                    label: '复制',
                    tokens: tokens,
                    type: type,
                    onTap: widget.onCopyWithNote,
                  ),
                  _ToolbarTextButton(
                    key: Key('highlight_drawer_delete_${hl.id}'),
                    icon: FLucideIcons.trash2,
                    label: '移除',
                    tokens: tokens,
                    type: type,
                    colorOverride: tokens.semanticDanger,
                    onTap: widget.onDelete,
                  ),
                ],
              ),
              if (widget.onEscalate != null)
                _AiPill(
                  key: Key('highlight_studio_${hl.id}'),
                  label: '深挖 → AI 工作室',
                  onTap: widget.onEscalate,
                ),
            ],
          ),
        ],
      ],
    );
  }

  static String _formatHighlightTime(DateTime dt) {
    final l = dt.toLocal();
    String p2(int n) => n.toString().padLeft(2, '0');
    return '${l.year}-${p2(l.month)}-${p2(l.day)} ${p2(l.hour)}:${p2(l.minute)}';
  }
}

/// Quiet fallback collapsible card rendered at the bottom of a floor when a
/// live edit moved or removed the original highlighted text so re-anchoring
/// returned [HighlightAnchorStatus.unanchored]. Never discards user notes.
class UnanchoredHighlightsFallbackCard extends StatefulWidget {
  const UnanchoredHighlightsFallbackCard({
    super.key,
    required this.highlights,
    required this.onChangeColor,
    required this.onSaveNote,
    required this.onDelete,
  });

  final List<LocalPostHighlight> highlights;
  final void Function(LocalPostHighlight hl, HighlightColor color)
  onChangeColor;
  final Future<void> Function(LocalPostHighlight hl, String noteText)
  onSaveNote;
  final ValueChanged<LocalPostHighlight> onDelete;

  @override
  State<UnanchoredHighlightsFallbackCard> createState() =>
      _UnanchoredHighlightsFallbackCardState();
}

class _UnanchoredHighlightsFallbackCardState
    extends State<UnanchoredHighlightsFallbackCard> {
  bool _expanded = false;
  String? _editingId;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return Container(
      key: const Key('unanchored_highlights_card'),
      margin: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(
        color: tokens.bgSubtle,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(
                children: <Widget>[
                  Icon(
                    FLucideIcons.archive,
                    size: 12.5,
                    color: tokens.inkMuted,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '原快照划线 (${widget.highlights.length}) · 原楼已修改，保留离线摘录',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.metaMono.copyWith(
                        fontSize: 11,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ),
                  Icon(
                    _expanded
                        ? FLucideIcons.chevronUp
                        : FLucideIcons.chevronDown,
                    size: 13,
                    color: tokens.inkMuted,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (final hl in widget.highlights) ...<Widget>[
                    const SizedBox(height: 6),
                    if (_editingId == hl.id)
                      HighlightInlineAnnotationDrawer(
                        highlight: hl,
                        startInEditMode: true,
                        onChangeColor: (c) => widget.onChangeColor(hl, c),
                        onSaveNote: (text) async {
                          await widget.onSaveNote(hl, text);
                          if (mounted) setState(() => _editingId = null);
                        },
                        onCopyWithNote: () {
                          final txt = hl.hasNote
                              ? '${hl.exactText}\n\n${hl.noteText}'
                              : hl.exactText;
                          unawaited(
                            Clipboard.setData(ClipboardData(text: txt)),
                          );
                        },
                        onDelete: () => widget.onDelete(hl),
                        onCollapse: () => setState(() => _editingId = null),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                        decoration: BoxDecoration(
                          color: tokens.bgSurface,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rXs,
                          ),
                          border: Border(
                            left: BorderSide(
                              color: resolveHighlightBrushColor(
                                tokens,
                                hl.color,
                              ),
                              width: 2.5,
                            ),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              hl.exactText,
                              style: type.readingBody.copyWith(
                                fontSize: 13,
                                height: 1.45,
                              ),
                            ),
                            if (hl.hasNote) ...<Widget>[
                              const SizedBox(height: 4),
                              Text(
                                hl.noteText,
                                style: type.uiLabel.copyWith(
                                  fontSize: 12,
                                  color: tokens.inkSecondary,
                                ),
                              ),
                            ],
                            const SizedBox(height: 4),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: <Widget>[
                                _ToolbarTextButton(
                                  icon: FLucideIcons.penLine,
                                  label: '编辑',
                                  tokens: tokens,
                                  type: type,
                                  onTap: () =>
                                      setState(() => _editingId = hl.id),
                                ),
                                const SizedBox(width: 4),
                                _ToolbarTextButton(
                                  icon: FLucideIcons.trash2,
                                  label: '移除',
                                  tokens: tokens,
                                  type: type,
                                  colorOverride: tokens.semanticDanger,
                                  onTap: () => widget.onDelete(hl),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _HighlightColorDotButton extends StatelessWidget {
  const _HighlightColorDotButton({
    super.key,
    required this.color,
    required this.selected,
    required this.onTap,
    this.size = 16,
  });

  final HighlightColor color;
  final bool selected;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final brush = resolveHighlightBrushColor(tokens, color);
    final label = resolveHighlightTraditionalName(tokens, color);

    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: brush,
                shape: BoxShape.circle,
                border: selected
                    ? Border.all(color: tokens.inkPrimary, width: 1.5)
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ToolbarTextButton extends StatelessWidget {
  const _ToolbarTextButton({
    super.key,
    required this.icon,
    required this.label,
    required this.tokens,
    required this.type,
    required this.onTap,
    this.colorOverride,
  });

  final IconData icon;
  final String label;
  final DejavuThemeTokens tokens;
  final DejavuTypography type;
  final VoidCallback onTap;
  final Color? colorOverride;

  @override
  Widget build(BuildContext context) {
    final fg = colorOverride ?? tokens.inkSecondary;
    return InkWell(
      onTap: onTap,
      hoverColor: fg == tokens.semanticDanger
          ? tokens.softTint(tokens.semanticDanger)
          : null,
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 12.5, color: fg),
            const SizedBox(width: 4),
            Text(
              label,
              style: type.uiLabel.copyWith(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

typedef HighlightStream = ({
  ValueNotifier<String> text,
  AiStageProgress stage,
  VoidCallback stop,
});

class AiHighlightRule extends CustomPainter {
  const AiHighlightRule(this.color, {this.width = 2});
  final Color color;
  final double width;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (double y = 0; y < size.height; y += 8) {
      canvas.drawRect(
        Rect.fromLTWH(0, y, width, (size.height - y).clamp(0, 5)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(AiHighlightRule oldDelegate) =>
      oldDelegate.color != color || oldDelegate.width != width;
}

class AiHighlightLabel extends StatelessWidget {
  const AiHighlightLabel({super.key});
  @override
  Widget build(BuildContext context) {
    final color = DejavuThemeTokens.of(context).accentAi;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(FLucideIcons.sparkles, size: 11, color: color),
        const SizedBox(width: 4),
        Text(
          'AI 划线批注',
          style: DejavuTypography.of(
            context,
          ).metaMono.copyWith(fontSize: 11, color: color),
        ),
      ],
    );
  }
}

class _AiPill extends StatelessWidget {
  const _AiPill({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.active,
  });
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool? active;
  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    final emphasized = active ?? true;
    final radius = BorderRadius.circular(DejavuThemeTokens.rPill);
    return Semantics(
      button: true,
      selected: active,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: radius,
            color: emphasized ? t.accentAiSoft : null,
            border: emphasized ? Border.all(color: t.accentAiBorder) : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 12, color: t.accentAi),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  label,
                  style: DejavuTypography.of(context).uiLabel.copyWith(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: emphasized ? t.accentAi : t.inkSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

TextSpan _aiNote(String text, DejavuTypography type) {
  final spans = <InlineSpan>[];
  final pattern = RegExp(r'\*\*([^*\n]+)\*\*|`([^`\n]+)`');
  var offset = 0;
  for (final match in pattern.allMatches(text)) {
    spans.add(TextSpan(text: text.substring(offset, match.start)));
    spans.add(
      TextSpan(
        text: match[1] ?? match[2],
        style: match[1] != null
            ? const TextStyle(fontWeight: FontWeight.w700)
            : TextStyle(
                fontFamily: type.metaMono.fontFamily,
                fontFamilyFallback: type.metaMono.fontFamilyFallback,
              ),
      ),
    );
    offset = match.end;
  }
  spans.add(TextSpan(text: text.substring(offset)));
  return TextSpan(children: spans);
}
