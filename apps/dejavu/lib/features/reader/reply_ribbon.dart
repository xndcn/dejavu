import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

Iterable<TextBlock> leadingReplyBlocks(Content content) =>
    content.blocks.takeWhile(isReplyBlock).cast<TextBlock>();

bool isReplyBlock(Block block) =>
    block is TextBlock &&
    block.list == null &&
    block.heading == 0 &&
    block.inlines.isNotEmpty &&
    block.inlines.every((inline) => inline is PostRefInline);

final _floorLabel = RegExp(r'^(?:回复\s*)?(?:#\s*(\d+)|(\d+)\s*#)$');
final _excerptWhitespace = RegExp(r'\s+');

String replyFloorLabel(String label, {int? floor, bool preserveText = false}) {
  if (floor != null && !preserveText) return '#$floor';
  final match = _floorLabel.firstMatch(label.trim());
  return match == null
      ? label
      : '#${floor ?? match.group(1) ?? match.group(2)}';
}

/// The heading toggles the preview. The trailing action always navigates.
class ReplyRibbon extends StatefulWidget {
  const ReplyRibbon({
    required this.reference,
    required this.target,
    required this.isAdjacent,
    required this.onLocate,
    required this.buildPreview,
    super.key,
  });

  final PostRefInline reference;
  final Post? target;
  final bool isAdjacent;
  final VoidCallback? onLocate;
  final Widget Function(Post) buildPreview;

  @override
  State<ReplyRibbon> createState() => _ReplyRibbonState();
}

class _ReplyRibbonState extends State<ReplyRibbon> {
  bool _hovered = false;
  bool _expanded = false;

  void _toggle() => setState(() => _expanded = !_expanded);

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : DejavuMotion.standard(context);
    final minHeight = DejavuMotion.isDesktopPlatform() ? 30.0 : 44.0;
    final target = widget.target;
    final deleted = target?.isDeleted ?? false;
    final canExpand = target != null && !deleted && !target.content.isEmpty;
    final expanded = _expanded && canExpand;
    final active = _hovered || expanded;
    final headingAction = canExpand ? _toggle : widget.onLocate;

    final label = replyFloorLabel(widget.reference.label, floor: target?.floor);
    final author = target?.authorName ?? widget.reference.authorName;
    final meta = type.metaMono.copyWith(fontWeight: FontWeight.w600);
    final authorStyle = type.uiLabel.copyWith(
      fontSize: 12.5,
      color: tokens.inkSecondary,
      fontWeight: FontWeight.w500,
    );
    final excerptColor = adaptForumColor(
      tokens.inkTertiary,
      tokens.bgSubtle,
      minContrast: 4.5,
    );
    final excerpt = deleted
        ? '该楼层已删除'
        : widget.isAdjacent || expanded
        ? ''
        : target?.content
                  .plainText()
                  .replaceAll(_excerptWhitespace, ' ')
                  .trim() ??
              '';

    final body = expanded
        ? Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: widget.buildPreview(target),
          )
        : excerpt.isNotEmpty
        ? GestureDetector(
            excludeFromSemantics: true,
            behavior: HitTestBehavior.opaque,
            onTap: headingAction,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(27, 0, 8, 6),
              child: Text(
                excerpt,
                style: type.uiLabel.copyWith(
                  fontSize: 12.5,
                  color: excerptColor,
                  fontWeight: FontWeight.w400,
                  fontStyle: deleted ? FontStyle.italic : FontStyle.normal,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
        : const SizedBox.shrink();

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: duration,
        curve: DejavuMotion.standardCurve,
        decoration: BoxDecoration(
          color: active
              ? tokens.bgSubtle
              : tokens.bgSubtle.withValues(alpha: 0),
          border: Border(
            left: BorderSide(
              color: active ? tokens.accentEditorial : tokens.borderStrong,
              width: 2,
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    button: headingAction != null,
                    expanded: canExpand ? expanded : null,
                    child: _action(
                      tokens,
                      onTap: headingAction,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: minHeight),
                        child: Padding(
                          padding: const EdgeInsetsDirectional.only(start: 8),
                          child: Row(
                            children: [
                              Icon(
                                FLucideIcons.cornerDownRight,
                                size: 13,
                                color: tokens.inkSecondary,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text.rich(
                                  TextSpan(
                                    children: [
                                      if (label != '引用')
                                        const TextSpan(text: '回复 '),
                                      TextSpan(
                                        text: label,
                                        style: meta.copyWith(
                                          color: tokens.accentEditorial,
                                        ),
                                      ),
                                      if (author != null && author.isNotEmpty)
                                        TextSpan(text: '  $author'),
                                    ],
                                  ),
                                  style: authorStyle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (widget.onLocate != null)
                  _action(
                    tokens,
                    onTap: widget.onLocate,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: 44,
                        minHeight: minHeight,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              target == null ? '跳转' : '定位',
                              style: meta.copyWith(
                                color: active
                                    ? tokens.accentEditorial
                                    : tokens.inkSecondary,
                              ),
                            ),
                            const SizedBox(width: 3),
                            Icon(
                              FLucideIcons.arrowUpRight,
                              size: 12,
                              color: active
                                  ? tokens.accentEditorial
                                  : tokens.inkSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (duration == Duration.zero)
              body
            else
              AnimatedSize(
                alignment: Alignment.topCenter,
                duration: duration,
                curve: DejavuMotion.standardCurve,
                child: body,
              ),
          ],
        ),
      ),
    );
  }

  Widget _action(
    DejavuThemeTokens tokens, {
    required VoidCallback? onTap,
    required Widget child,
  }) {
    return InkWell(
      onTap: onTap,
      splashFactory: NoSplash.splashFactory,
      overlayColor: WidgetStateProperty.resolveWith(
        (states) => tokens.accentEditorialSoft.withValues(
          alpha: states.contains(WidgetState.focused)
              ? tokens.accentEditorialSoft.a
              : 0,
        ),
      ),
      child: child,
    );
  }
}
