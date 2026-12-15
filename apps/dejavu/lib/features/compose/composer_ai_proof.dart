import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:material_ui/material_ui.dart';

/// A projection of the captured draft. Editor text and undo history are never
/// used to stage a suggestion. Only the selected range participates in LCS.
class ComposerProof {
  ComposerProof(this.revision)
    : segments = computeEditorialInlineDiff(
        revision.original,
        revision.revised,
      );

  final ComposerRevision revision;
  final List<EditorialDiffSegment> segments;

  int get changeCount {
    var changes = 0;
    var editing = false;
    for (final segment in segments) {
      final changed = segment.kind != EditorialDiffKind.equal;
      if (changed && !editing) changes++;
      editing = changed;
    }
    return changes;
  }
}

/// Keep the live field mounted under the proof so closing the proof restores
/// the original scroll position, focus node, selection and undo controller.
class ComposerProofView extends StatefulWidget {
  const ComposerProofView({
    super.key,
    required this.proof,
    required this.clean,
    required this.style,
    required this.padding,
  });

  final ComposerProof proof;
  final bool clean;
  final TextStyle style;
  final EdgeInsets padding;

  @override
  State<ComposerProofView> createState() => _ComposerProofViewState();
}

class _ComposerProofViewState extends State<ComposerProofView> {
  final _scroll = ScrollController();
  final _paragraph = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealChange());
  }

  @override
  void didUpdateWidget(ComposerProofView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.proof != widget.proof) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _revealChange());
    }
  }

  void _revealChange() {
    if (!mounted || !_scroll.hasClients) return;
    final text = _paragraph.currentContext?.findRenderObject();
    if (text is! RenderParagraph) return;
    final proof = widget.proof;
    var offset = proof.revision.input.start;
    if (proof.segments.first.kind == EditorialDiffKind.equal) {
      offset += proof.segments.first.text.length;
    }
    final caret = text.getOffsetForCaret(
      TextPosition(offset: offset),
      Rect.zero,
    );
    final position = _scroll.position;
    final lineHeight =
        MediaQuery.textScalerOf(context).scale(widget.style.fontSize!) *
        (widget.style.height ?? 1.72);
    if (caret.dy + widget.padding.vertical + lineHeight >
        position.viewportDimension) {
      _scroll.jumpTo(
        (caret.dy - position.viewportDimension * .25).clamp(
          0.0,
          position.maxScrollExtent,
        ),
      );
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    final proof = widget.proof;
    final revision = proof.revision;
    final input = revision.input;
    return SingleChildScrollView(
      controller: _scroll,
      key: const Key('composer_ai_proof_viewport'),
      child: Padding(
        key: Key(widget.clean ? 'composer_ai_clean' : 'composer_ai_diff'),
        padding: widget.padding,
        child: Semantics(
          label: widget.clean ? '净稿预览，尚未采纳' : '校样预览，尚未采纳',
          child: Text.rich(
            key: _paragraph,
            TextSpan(
              children: [
                if (input.hasSelection)
                  TextSpan(text: input.body.substring(0, input.start)),
                if (widget.clean)
                  TextSpan(text: revision.revised)
                else
                  for (final part in proof.segments)
                    TextSpan(
                      text: part.text,
                      style: switch (part.kind) {
                        EditorialDiffKind.equal => null,
                        EditorialDiffKind.delete => TextStyle(
                          color: t.semanticDanger,
                          backgroundColor: t.semanticDangerSoft,
                          decoration: TextDecoration.lineThrough,
                          decorationColor: t.semanticDanger,
                        ),
                        EditorialDiffKind.insert => TextStyle(
                          color: t.semanticPositive,
                          backgroundColor: t.semanticPositiveSoft,
                        ),
                      },
                    ),
                if (input.hasSelection)
                  TextSpan(text: input.body.substring(input.end)),
              ],
            ),
            style: widget.style,
          ),
        ),
      ),
    );
  }
}
