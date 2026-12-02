import 'dart:async';

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import 'interaction_primitives.dart';
import 'primitives.dart';
import 'tokens.dart';
import 'typography.dart';

/// Semantic voice for inline citation pills and evidence previews:
/// - [floor]: Studio Indigo (`#4338CA` / `#8A94FF`) — in-thread floor `[n]`
/// - [thread]: Editorial Vermilion (`#B83E28` / `#E46B53`) — related thread `[T#]`
/// - [web]: Editorial Teal (`#0F766E` / `#2DD4BF`) — web/external link `[W#]`
enum EditorialCitationVoice { floor, thread, web }

/// Pure UI view-model carrying citation evidence for inline pills, desktop
/// rich hover popovers, and the mobile evidence drawer pager.
@immutable
class EditorialCitationData {
  const EditorialCitationData({
    required this.key,
    required this.voice,
    required this.code,
    required this.title,
    this.contextLabel = '',
    this.excerpt = '',
    this.meta = '',
    this.primaryActionLabel = '',
    this.secondaryActionLabel,
    this.onPrimaryAction,
    this.onSecondaryAction,
  });

  /// Canonical key such as `'14'`, `'T3'`, `'W1'`.
  final String key;
  final EditorialCitationVoice voice;

  /// Monospace prefix shown inside the inline pill, e.g. `'#14'`, `'¶ T3'`, `'↗'`.
  final String code;

  /// Compact contextual suffix in the inline pill, e.g. `'老王'`, `'A7C2已出'`, `'dpreview.com'`.
  final String contextLabel;

  /// Full title / heading shown inside the desktop popover and mobile drawer.
  final String title;

  /// Verbatim evidence excerpt shown inside the subtle quote block.
  final String excerpt;

  /// Secondary metadata line (author · time · floor, or board · replies, or URL).
  final String meta;

  /// Label for the primary CTA (`定位到 #14 楼` / `打开原帖` / `在浏览器打开 ↗`).
  final String primaryActionLabel;

  /// Optional secondary CTA label (e.g. `追问此楼`).
  final String? secondaryActionLabel;

  final VoidCallback? onPrimaryAction;
  final VoidCallback? onSecondaryAction;

  String get defaultPrimaryLabel => switch (voice) {
    EditorialCitationVoice.floor => '定位到 $code 楼',
    EditorialCitationVoice.thread => '打开原帖',
    EditorialCitationVoice.web => '在浏览器打开 ↗',
  };

  String get kickerLabel => switch (voice) {
    EditorialCitationVoice.floor => '本帖楼层 · $code',
    EditorialCitationVoice.thread => '相关帖子 · $code',
    EditorialCitationVoice.web => '网页来源 · $key',
  };
}

/// Resolves semantic foreground/background/border colors for a citation voice.
(Color fg, Color softBg, Color border) resolveCitationColors(
  DejavuThemeTokens tokens,
  EditorialCitationVoice voice,
) {
  final (Color fg, Color soft) = switch (voice) {
    EditorialCitationVoice.floor => (tokens.accentAi, tokens.accentAiSoft),
    EditorialCitationVoice.thread => (
      tokens.accentEditorial,
      tokens.accentEditorialSoft,
    ),
    EditorialCitationVoice.web => (tokens.accentWeb, tokens.accentWebSoft),
  };
  return (fg, soft, fg.withValues(alpha: tokens.isDark ? 0.34 : 0.28));
}

/// Desktop rich hover preview card (`EditorialCitationPopover`) anchored to a
/// semantic inline citation pill.
///
/// - Opens after 150ms hover-in delay (or instant when reduced motion is on).
/// - Stays open when pointer moves from trigger onto the popover card.
/// - Closes after 160ms hover-out delay once pointer leaves both trigger & card.
/// - Automatically flips/clamps within viewport bounds to prevent edge clipping.
class EditorialCitationPopover extends StatefulWidget {
  const EditorialCitationPopover({
    required this.citation,
    required this.child,
    this.enabled = true,
    super.key,
  });

  final EditorialCitationData citation;
  final Widget child;
  final bool enabled;

  @override
  State<EditorialCitationPopover> createState() =>
      _EditorialCitationPopoverState();
}

class _EditorialCitationPopoverState extends State<EditorialCitationPopover> {
  final LayerLink _link = LayerLink();
  OverlayEntry? _entry;
  Timer? _openTimer;
  Timer? _closeTimer;
  bool _hoveringTrigger = false;
  bool _hoveringCard = false;

  void _onTriggerEnter() {
    if (!widget.enabled) return;
    _hoveringTrigger = true;
    _closeTimer?.cancel();
    if (_entry != null) return;
    _openTimer?.cancel();
    _openTimer = Timer(const Duration(milliseconds: 150), _showOverlay);
  }

  void _onTriggerExit() {
    _hoveringTrigger = false;
    _openTimer?.cancel();
    _scheduleClose();
  }

  void _onCardEnter() {
    _hoveringCard = true;
    _closeTimer?.cancel();
  }

  void _onCardExit() {
    _hoveringCard = false;
    _scheduleClose();
  }

  void _scheduleClose() {
    _closeTimer?.cancel();
    _closeTimer = Timer(const Duration(milliseconds: 160), () {
      if (!_hoveringTrigger && !_hoveringCard) {
        _removeOverlay();
      }
    });
  }

  void _showOverlay() {
    if (!mounted || _entry != null) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return;

    final triggerOffset = renderBox.localToGlobal(Offset.zero);
    final triggerSize = renderBox.size;
    final screen = MediaQuery.sizeOf(context);
    const cardMaxWidth = 340.0;
    const estCardHeight = 196.0;
    const margin = 12.0;

    final showBelow =
        triggerOffset.dy < estCardHeight + margin + 16 &&
        (screen.height - triggerOffset.dy - triggerSize.height) >
            triggerOffset.dy;

    final double idealLeft = triggerOffset.dx;
    final double clampedLeft = idealLeft.clamp(
      margin,
      (screen.width - cardMaxWidth - margin).clamp(margin, screen.width),
    );
    final double dxOffset = clampedLeft - triggerOffset.dx;

    _entry = OverlayEntry(
      builder: (overlayCtx) {
        return Positioned(
          width: cardMaxWidth.clamp(220.0, screen.width - margin * 2),
          child: CompositedTransformFollower(
            link: _link,
            showWhenUnlinked: false,
            targetAnchor: showBelow ? Alignment.bottomLeft : Alignment.topLeft,
            followerAnchor: showBelow
                ? Alignment.topLeft
                : Alignment.bottomLeft,
            offset: Offset(dxOffset, showBelow ? 6 : -6),
            child: MouseRegion(
              onEnter: (_) => _onCardEnter(),
              onExit: (_) => _onCardExit(),
              child: _CitationPopoverCard(
                citation: widget.citation,
                onDismiss: _removeOverlay,
              ),
            ),
          ),
        );
      },
    );
    overlay.insert(_entry!);
  }

  void _removeOverlay() {
    _openTimer?.cancel();
    _closeTimer?.cancel();
    _entry?.remove();
    _entry = null;
  }

  @override
  void didUpdateWidget(covariant EditorialCitationPopover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _entry != null) {
      _removeOverlay();
    } else if (_entry != null && oldWidget.citation != widget.citation) {
      _entry!.markNeedsBuild();
    }
  }

  @override
  void dispose() {
    _removeOverlay();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return CompositedTransformTarget(
      link: _link,
      child: MouseRegion(
        onEnter: (_) => _onTriggerEnter(),
        onExit: (_) => _onTriggerExit(),
        child: widget.child,
      ),
    );
  }
}

class _CitationPopoverCard extends StatelessWidget {
  const _CitationPopoverCard({required this.citation, required this.onDismiss});

  final EditorialCitationData citation;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final (fg, _, _) = resolveCitationColors(tokens, citation.voice);

    final primaryLabel = citation.primaryActionLabel.isNotEmpty
        ? citation.primaryActionLabel
        : citation.defaultPrimaryLabel;

    return Material(
      key: Key('citation_popover_${citation.key}'),
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: tokens.bgSurface,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
          border: Border.all(
            color: tokens.isDark ? tokens.borderStrong : tokens.borderHairline,
          ),
          boxShadow: tokens.isDark
              ? <BoxShadow>[
                  BoxShadow(
                    color: tokens.floatingShadowColor,
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ]
              : <BoxShadow>[
                  BoxShadow(
                    color: tokens.floatingShadowColor,
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
          child: Container(
            decoration: tokens.isDark
                ? BoxDecoration(
                    border: Border(
                      top: BorderSide(color: tokens.floatingTopHighlight),
                    ),
                  )
                : null,
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: fg,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      citation.kickerLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.metaMono.copyWith(
                        fontSize: 10.5,
                        color: fg,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (citation.meta.isNotEmpty) ...<Widget>[
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          citation.meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: type.metaMono.copyWith(
                            fontSize: 10.5,
                            color: tokens.inkTertiary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (citation.title.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    citation.title.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: type.uiLabel.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkPrimary,
                      height: 1.35,
                    ),
                  ),
                ],
                if (citation.excerpt.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
                      decoration: BoxDecoration(
                        color: tokens.bgSubtle,
                        border: Border(left: BorderSide(color: fg, width: 2.5)),
                      ),
                      child: Text(
                        citation.excerpt.trim(),
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: type.quoteBody.copyWith(
                          fontSize: 12,
                          color: tokens.inkSecondary,
                          height: 1.48,
                        ),
                      ),
                    ),
                  ),
                ],
                if (citation.onPrimaryAction != null ||
                    citation.onSecondaryAction != null) ...<Widget>[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.end,
                    children: <Widget>[
                      if (citation.onSecondaryAction != null &&
                          citation.secondaryActionLabel != null)
                        EditorialButton(
                          key: Key(
                            'citation_popover_secondary_${citation.key}',
                          ),
                          label: citation.secondaryActionLabel!,
                          compact: true,
                          variant: EditorialButtonVariant.subtle,
                          onPressed: () {
                            onDismiss();
                            citation.onSecondaryAction!.call();
                          },
                        ),
                      if (citation.onPrimaryAction != null)
                        EditorialButton(
                          key: Key('citation_popover_primary_${citation.key}'),
                          label: primaryLabel,
                          compact: true,
                          variant:
                              citation.voice == EditorialCitationVoice.thread
                              ? EditorialButtonVariant.primary
                              : EditorialButtonVariant.ai,
                          onPressed: () {
                            onDismiss();
                            citation.onPrimaryAction!.call();
                          },
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Mobile / touch evidence drawer with `‹ 1 / N ›` citation pager, allowing
/// readers to inspect every cited floor/thread/web source without losing their
/// scroll position in the AI answer.
class EditorialCitationEvidenceSheet extends StatefulWidget {
  const EditorialCitationEvidenceSheet({
    required this.citations,
    this.initialIndex = 0,
    super.key,
  });

  final List<EditorialCitationData> citations;
  final int initialIndex;

  @override
  State<EditorialCitationEvidenceSheet> createState() =>
      _EditorialCitationEvidenceSheetState();
}

class _EditorialCitationEvidenceSheetState
    extends State<EditorialCitationEvidenceSheet> {
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.citations.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, widget.citations.length - 1);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.citations.isEmpty) return const SizedBox.shrink();
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final current = widget.citations[_index];
    final (fg, soft, border) = resolveCitationColors(tokens, current.voice);
    final total = widget.citations.length;
    final primaryLabel = current.primaryActionLabel.isNotEmpty
        ? current.primaryActionLabel
        : current.defaultPrimaryLabel;

    return EditorialSheetContainer(
      padding: EdgeInsets.fromLTRB(
        20,
        10,
        20,
        20 + MediaQuery.paddingOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: tokens.borderStrong,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: soft,
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                    border: Border.all(color: border),
                  ),
                  child: Text(
                    current.kickerLabel,
                    style: type.metaMono.copyWith(
                      fontSize: 11,
                      color: fg,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Spacer(),
                if (total > 1)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      _PagerIconButton(
                        key: const Key('citation_sheet_prev'),
                        icon: FLucideIcons.chevronLeft,
                        tooltip: '上一处引用',
                        enabled: _index > 0,
                        onTap: () => setState(() => _index--),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          '${_index + 1} / $total',
                          key: const Key('citation_sheet_counter'),
                          style: type.metaMono.copyWith(
                            fontSize: 11.5,
                            color: tokens.inkSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      _PagerIconButton(
                        key: const Key('citation_sheet_next'),
                        icon: FLucideIcons.chevronRight,
                        tooltip: '下一处引用',
                        enabled: _index < total - 1,
                        onTap: () => setState(() => _index++),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (current.title.trim().isNotEmpty)
              Text(
                current.title.trim(),
                style: type.sectionHeading.copyWith(fontSize: 16, height: 1.35),
              ),
            if (current.meta.trim().isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                current.meta.trim(),
                style: type.metaMono.copyWith(
                  fontSize: 11.5,
                  color: tokens.inkTertiary,
                ),
              ),
            ],
            if (current.excerpt.trim().isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  decoration: BoxDecoration(
                    color: tokens.bgSubtle,
                    border: Border(left: BorderSide(color: fg, width: 2.5)),
                  ),
                  child: Text(
                    current.excerpt.trim(),
                    style: type.quoteBody.copyWith(
                      fontSize: 13.5,
                      color: tokens.inkPrimary,
                      height: 1.55,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                EditorialButton(
                  key: const Key('citation_sheet_dismiss'),
                  label: '收起继续读',
                  compact: true,
                  variant: EditorialButtonVariant.subtle,
                  onPressed: () => Navigator.of(context).pop(),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    if (current.onSecondaryAction != null &&
                        current.secondaryActionLabel != null)
                      EditorialButton(
                        key: const Key('citation_sheet_secondary'),
                        label: current.secondaryActionLabel!,
                        compact: true,
                        variant: EditorialButtonVariant.subtle,
                        onPressed: () {
                          Navigator.of(context).pop();
                          current.onSecondaryAction!.call();
                        },
                      ),
                    if (current.onPrimaryAction != null)
                      EditorialButton(
                        key: const Key('citation_sheet_primary'),
                        label: primaryLabel,
                        compact: true,
                        variant: current.voice == EditorialCitationVoice.thread
                            ? EditorialButtonVariant.primary
                            : EditorialButtonVariant.ai,
                        onPressed: () {
                          Navigator.of(context).pop();
                          current.onPrimaryAction!.call();
                        },
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PagerIconButton extends StatelessWidget {
  const _PagerIconButton({
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
        child: Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: tokens.bgSubtle,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
            border: Border.all(color: tokens.borderHairline),
          ),
          child: Icon(
            icon,
            size: 15,
            color: enabled
                ? tokens.inkPrimary
                : tokens.inkTertiary.withValues(alpha: 0.45),
          ),
        ),
      ),
    );
  }
}

/// Presents [EditorialCitationEvidenceSheet] as a modal bottom sheet.
Future<void> showEditorialCitationEvidenceSheet(
  BuildContext context, {
  required List<EditorialCitationData> citations,
  int initialIndex = 0,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => EditorialCitationEvidenceSheet(
      citations: citations,
      initialIndex: initialIndex,
    ),
  );
}
