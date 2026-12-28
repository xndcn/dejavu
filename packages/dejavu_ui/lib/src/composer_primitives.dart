import 'dart:async';
import 'dart:io';

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import 'markdown_highlight_controller.dart';
import 'tokens.dart';
import 'typography.dart';

/// Structured target bar above the compose text field:
/// toggles `回复 #N` ↔ `引用 #N` cleanly without polluting the Markdown body,
/// and unfolds an inline-editable `2.5px accentPrimary` quote excerpt card
/// when in quote mode.
class EditorialReplyTargetBar extends StatefulWidget {
  const EditorialReplyTargetBar({
    required this.authorName,
    required this.isQuote,
    required this.onModeChanged,
    required this.onClear,
    super.key,
    this.floor,
    this.excerpt = '',
    this.onExcerptChanged,
  });

  final String authorName;
  final int? floor;
  final bool isQuote;
  final String excerpt;
  final ValueChanged<bool> onModeChanged;
  final ValueChanged<String>? onExcerptChanged;
  final VoidCallback onClear;

  @override
  State<EditorialReplyTargetBar> createState() =>
      _EditorialReplyTargetBarState();
}

class _EditorialReplyTargetBarState extends State<EditorialReplyTargetBar> {
  bool _editingExcerpt = false;
  late final TextEditingController _excerptController;

  @override
  void initState() {
    super.initState();
    _excerptController = TextEditingController(text: widget.excerpt);
  }

  @override
  void didUpdateWidget(covariant EditorialReplyTargetBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_editingExcerpt && widget.excerpt != _excerptController.text) {
      _excerptController.text = widget.excerpt;
    }
    if (!widget.isQuote && _editingExcerpt) {
      _editingExcerpt = false;
    }
  }

  @override
  void dispose() {
    _excerptController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final floorLabel = widget.floor != null ? '#${widget.floor}' : '';

    return Container(
      decoration: BoxDecoration(
        color: tokens.bgSubtle.withValues(alpha: tokens.isDark ? 0.65 : 0.72),
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: tokens.borderSubtle),
      ),
      padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              // Mode toggle pill: 回复 ↔ 引用
              DecoratedBox(
                decoration: BoxDecoration(
                  color: tokens.bgSurface,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                  border: Border.all(color: tokens.borderSubtle),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    _ModeChip(
                      label: '回复',
                      selected: !widget.isQuote,
                      onTap: () => widget.onModeChanged(false),
                    ),
                    _ModeChip(
                      label: '引用',
                      selected: widget.isQuote,
                      onTap: () => widget.onModeChanged(true),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: <InlineSpan>[
                      if (floorLabel.isNotEmpty)
                        TextSpan(
                          text: '$floorLabel ',
                          style: type.metaMono.copyWith(
                            color: tokens.accentPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      TextSpan(
                        text: widget.authorName,
                        style: type.uiLabel.copyWith(
                          color: tokens.inkPrimary,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Semantics(
                button: true,
                label: '取消回复指定楼层',
                child: Tooltip(
                  message: '改为直接回复主题',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                    onTap: widget.onClear,
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(
                        FLucideIcons.x,
                        size: 14,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          AnimatedSize(
            duration: reduce ? Duration.zero : DejavuMotion.standard(context),
            curve: DejavuMotion.standardCurve,
            alignment: Alignment.topLeft,
            child: widget.isQuote
                ? Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rXs,
                      ),
                      child: Container(
                        decoration: BoxDecoration(
                          color: tokens.bgSurface,
                          border: Border(
                            left: BorderSide(
                              color: tokens.accentPrimary,
                              width: 2.5,
                            ),
                            top: BorderSide(color: tokens.borderSubtle),
                            right: BorderSide(color: tokens.borderSubtle),
                            bottom: BorderSide(color: tokens.borderSubtle),
                          ),
                        ),
                        padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
                        child: _editingExcerpt
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  TextField(
                                    controller: _excerptController,
                                    minLines: 1,
                                    maxLines: 3,
                                    style: type.quoteBody.copyWith(
                                      color: tokens.inkSecondary,
                                      fontSize: 13,
                                    ),
                                    decoration: InputDecoration(
                                      isDense: true,
                                      border: InputBorder.none,
                                      hintText: '可裁剪引文摘录…',
                                      hintStyle: type.quoteBody.copyWith(
                                        color: tokens.inkMuted,
                                        fontSize: 13,
                                      ),
                                    ),
                                    onChanged: widget.onExcerptChanged,
                                  ),
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(
                                        DejavuThemeTokens.rXs,
                                      ),
                                      onTap: () => setState(
                                        () => _editingExcerpt = false,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        child: Text(
                                          '完成裁剪',
                                          style: type.uiLabel.copyWith(
                                            fontSize: 11.5,
                                            color: tokens.accentPrimary,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : InkWell(
                                onTap: widget.onExcerptChanged != null
                                    ? () =>
                                          setState(() => _editingExcerpt = true)
                                    : null,
                                child: Row(
                                  children: <Widget>[
                                    Expanded(
                                      child: Text(
                                        widget.excerpt.trim().isEmpty
                                            ? '点击编辑引文摘录…'
                                            : widget.excerpt.trim(),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: type.quoteBody.copyWith(
                                          color: widget.excerpt.trim().isEmpty
                                              ? tokens.inkMuted
                                              : tokens.inkSecondary,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                    if (widget.onExcerptChanged !=
                                        null) ...<Widget>[
                                      const SizedBox(width: 6),
                                      Icon(
                                        FLucideIcons.pencil,
                                        size: 12,
                                        color: tokens.inkMuted,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs - 1),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: selected ? tokens.accentPrimarySoft : Colors.transparent,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs - 1),
        ),
        child: Text(
          label,
          style: type.uiLabel.copyWith(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? tokens.accentPrimary : tokens.inkSecondary,
          ),
        ),
      ),
    );
  }
}

/// Composer view mode for [EditorialComposerToolbar].
enum ComposerViewMode { write, preview, split }

/// T1 adaptive single-row formatting toolbar:
/// - In compact mode (`expandedFormat == false`), shows a restrained `Aa` toggle
///   + image pick button on the left and view mode + window actions on the right.
/// - In expanded/full mode (or when `Aa` is toggled), unfolds the complete 1.5px
///   Lucide Markdown formatting strip with horizontal scrolling for narrow widths.
class EditorialComposerToolbar extends StatelessWidget {
  const EditorialComposerToolbar({
    required this.viewMode,
    required this.onViewModeChanged,
    required this.onFormatAction,
    required this.onPickImage,
    super.key,
    this.compact = true,
    this.showFormatting = false,
    this.onToggleFormatting,
    this.allowSplit = false,
    this.canAttach = true,
    this.privateMessage = false,
    this.attachmentCount = 0,
    this.aiActive = false,
    this.aiAvailable = true,
    this.onToggleAi,
    this.smiliesActive = false,
    this.onToggleSmilies,
    this.trailingActions = const <Widget>[],
  });

  final ComposerViewMode viewMode;
  final ValueChanged<ComposerViewMode> onViewModeChanged;
  final ValueChanged<MarkdownFormatAction> onFormatAction;
  final VoidCallback? onPickImage;
  final bool compact;
  final bool showFormatting;
  final VoidCallback? onToggleFormatting;
  final bool allowSplit;
  final bool canAttach;
  final bool privateMessage;
  final int attachmentCount;
  final bool aiActive, aiAvailable;
  final VoidCallback? onToggleAi;
  final bool smiliesActive;

  /// Shows the smiley button when set.
  final VoidCallback? onToggleSmilies;
  final List<Widget> trailingActions;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final showFullStrip = !compact || showFormatting;

    final formatButtons = <Widget>[
      _ToolbarIconButton(
        icon: FLucideIcons.bold,
        tooltip: '粗体 (Ctrl+B)',
        onTap: () => onFormatAction(MarkdownFormatAction.bold),
      ),
      _ToolbarIconButton(
        icon: FLucideIcons.italic,
        tooltip: '斜体 (Ctrl+I)',
        onTap: () => onFormatAction(MarkdownFormatAction.italic),
      ),
      if (!privateMessage)
        _ToolbarIconButton(
          icon: FLucideIcons.strikethrough,
          tooltip: '删除线',
          onTap: () => onFormatAction(MarkdownFormatAction.strike),
        ),
      if (!privateMessage)
        _ToolbarIconButton(
          icon: FLucideIcons.heading2,
          tooltip: '小节标题',
          onTap: () => onFormatAction(MarkdownFormatAction.heading),
        ),
      _ToolbarIconButton(
        icon: FLucideIcons.quote,
        tooltip: '引用块',
        onTap: () => onFormatAction(MarkdownFormatAction.quote),
      ),
      if (!privateMessage)
        _ToolbarIconButton(
          icon: FLucideIcons.code,
          tooltip: '行内代码 (Ctrl+E)',
          onTap: () => onFormatAction(MarkdownFormatAction.inlineCode),
        ),
      _ToolbarIconButton(
        icon: FLucideIcons.squareCode,
        tooltip: '代码块',
        onTap: () => onFormatAction(MarkdownFormatAction.codeBlock),
      ),
      if (!privateMessage)
        _ToolbarIconButton(
          icon: FLucideIcons.list,
          tooltip: '无序列表',
          onTap: () => onFormatAction(MarkdownFormatAction.bulletList),
        ),
      if (!privateMessage)
        _ToolbarIconButton(
          icon: FLucideIcons.listOrdered,
          tooltip: '有序列表',
          onTap: () => onFormatAction(MarkdownFormatAction.orderedList),
        ),
      _ToolbarIconButton(
        icon: FLucideIcons.link,
        tooltip: '插入链接 (Ctrl+K)',
        onTap: () => onFormatAction(MarkdownFormatAction.link),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final small = compact || constraints.maxWidth < 520;
        final tight = constraints.maxWidth < 410;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (compact && onToggleFormatting != null)
                                _ToolbarTextIconButton(
                                  label: 'Aa',
                                  active: showFormatting,
                                  tooltip: showFormatting ? '收起格式条' : '展开格式条',
                                  onTap: onToggleFormatting!,
                                ),
                              if (!compact) ...formatButtons,
                            ],
                          ),
                        ),
                      ),
                      if (canAttach)
                        _ToolbarIconButton(
                          icon: FLucideIcons.imagePlus,
                          tooltip: '添加配图',
                          badge: attachmentCount > 0 && !tight
                              ? '$attachmentCount'
                              : null,
                          onTap: onPickImage,
                        ),
                      if (onToggleSmilies != null)
                        _ToolbarIconButton(
                          key: const Key('composer_toolbar_smilies_btn'),
                          icon: FLucideIcons.smile,
                          tooltip: '表情',
                          active: smiliesActive,
                          onTap: onToggleSmilies,
                        ),
                      if (onToggleAi != null) ...[
                        Container(
                          width: 1,
                          height: 16,
                          color: tokens.borderSubtle,
                          margin: EdgeInsets.symmetric(
                            horizontal: tight ? 3 : 6,
                          ),
                        ),
                        Tooltip(
                          message: '书写坞 AI 助手 (Ctrl+J)',
                          child: Semantics(
                            button: true,
                            selected: aiActive,
                            child: InkWell(
                              key: const Key('composer_toolbar_ai_btn'),
                              onTap: aiAvailable ? onToggleAi : null,
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rPill,
                              ),
                              child: Container(
                                height: 28,
                                padding: EdgeInsets.symmetric(
                                  horizontal: small ? 6 : 9,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.accentAiSoft,
                                  borderRadius: BorderRadius.circular(
                                    DejavuThemeTokens.rPill,
                                  ),
                                  border: Border.all(
                                    color: aiActive
                                        ? tokens.accentAi
                                        : tokens.accentAiBorder,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      FLucideIcons.sparkles,
                                      size: 14,
                                      color: tokens.accentAi,
                                    ),
                                    if (!small) ...[
                                      const SizedBox(width: 5),
                                      Text(
                                        'AI',
                                        style: type.uiLabel.copyWith(
                                          fontSize: 12,
                                          color: tokens.accentAi,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * (tight ? .32 : .41),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child:
                        // Write | Preview (| Split) segmented toggle
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: tokens.bgSubtle,
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rXs,
                            ),
                            border: Border.all(color: tokens.borderSubtle),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              _ViewModeButton(
                                label: '撰写',
                                selected: viewMode == ComposerViewMode.write,
                                onTap: () =>
                                    onViewModeChanged(ComposerViewMode.write),
                              ),
                              _ViewModeButton(
                                label: '预览',
                                selected: viewMode == ComposerViewMode.preview,
                                onTap: () =>
                                    onViewModeChanged(ComposerViewMode.preview),
                              ),
                              if (allowSplit)
                                _ViewModeButton(
                                  label: '分栏',
                                  selected: viewMode == ComposerViewMode.split,
                                  onTap: () =>
                                      onViewModeChanged(ComposerViewMode.split),
                                ),
                            ],
                          ),
                        ),
                  ),
                ),
                if (trailingActions.isNotEmpty) ...<Widget>[
                  const SizedBox(width: 4),
                  ...trailingActions,
                ],
              ],
            ),
            if (compact && showFullStrip)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        ...formatButtons,
                        const SizedBox(width: 4),
                        Text(
                          'Markdown',
                          style: type.microCaps.copyWith(
                            color: tokens.inkMuted,
                            fontSize: 9.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ViewModeButton extends StatelessWidget {
  const _ViewModeButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs - 1),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? tokens.bgSurface : Colors.transparent,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs - 1),
        ),
        child: Text(
          label,
          style: type.uiLabel.copyWith(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? tokens.inkPrimary : tokens.inkSecondary,
          ),
        ),
      ),
    );
  }
}

class _ToolbarTextIconButton extends StatelessWidget {
  const _ToolbarTextIconButton({
    required this.label,
    required this.active,
    required this.tooltip,
    required this.onTap,
  });

  final String label;
  final bool active;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: active ? tokens.accentPrimarySoft : Colors.transparent,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
            border: active
                ? Border.all(color: tokens.accentPrimaryBorder)
                : null,
          ),
          child: Text(
            label,
            style: type.uiLabel.copyWith(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: active ? tokens.accentPrimary : tokens.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _ToolbarIconButton extends StatelessWidget {
  const _ToolbarIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.badge,
    this.active = false,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final String? badge;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          foregroundDecoration: active
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                  border: Border.all(color: tokens.accentPrimaryBorder),
                )
              : null,
          decoration: BoxDecoration(
            color: active ? tokens.accentPrimarySoft : null,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                icon,
                size: 16,
                color: active
                    ? tokens.accentPrimary
                    : onTap == null
                    ? tokens.inkMuted
                    : tokens.inkSecondary,
              ),
              if (badge != null) ...<Widget>[
                const SizedBox(width: 3),
                Text(
                  badge!,
                  style: type.metaMono.copyWith(
                    fontSize: 10.5,
                    color: tokens.accentPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// View model for a single attachment tile in [EditorialAttachmentStrip].
final class EditorialAttachmentItem {
  const EditorialAttachmentItem({
    required this.localId,
    required this.filePath,
    required this.filename,
    required this.sizeLabel,
    required this.insertedInBody,
    this.optimized = false,
    this.exifStripped = false,
    this.queued = false,
    this.uploading = false,
    this.uploaded = false,
    this.failed = false,
    this.progress = 0,
    this.errorText,
  });

  final String localId;
  final String filePath;
  final String filename;
  final String sizeLabel;
  final bool insertedInBody;
  final bool optimized;
  final bool exifStripped;

  /// Waiting for an earlier image of the same submission.
  final bool queued;
  final bool uploading;
  final bool uploaded;
  final bool failed;
  final double progress;
  final String? errorText;
}

/// Horizontal staged image attachment strip with 2px `accentPrimary` progress
/// hairlines, EXIF/compression badges, inline insert toggle, and a restrained
/// `压缩·去EXIF` ⇄ `原图直传` preprocessing switch.
class EditorialAttachmentStrip extends StatefulWidget {
  const EditorialAttachmentStrip({
    required this.items,
    required this.optimizeEnabled,
    required this.onToggleOptimize,
    required this.onInsertOrRemoveInline,
    required this.onRemove,
    super.key,
    this.onRetryUpload,
    this.dimInDarkMode = true,
  });

  final List<EditorialAttachmentItem> items;
  final bool optimizeEnabled;
  final ValueChanged<bool> onToggleOptimize;
  final ValueChanged<String> onInsertOrRemoveInline;
  final ValueChanged<String> onRemove;
  final ValueChanged<String>? onRetryUpload;
  final bool dimInDarkMode;

  @override
  State<EditorialAttachmentStrip> createState() =>
      _EditorialAttachmentStripState();
}

class _EditorialAttachmentStripState extends State<EditorialAttachmentStrip> {
  static const double _tileExtent = 176 + 8;

  final ScrollController _scroll = ScrollController();

  @override
  void didUpdateWidget(EditorialAttachmentStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    int active(List<EditorialAttachmentItem> items) =>
        items.indexWhere((item) => item.uploading || item.failed);
    final index = active(widget.items);
    if (index < 0 || index == active(oldWidget.items)) return;
    // Bring the image being sent (or the one that failed) into view.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final target = (index * _tileExtent - 48).clamp(
        0.0,
        _scroll.position.maxScrollExtent,
      );
      if (MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(target);
      } else {
        unawaited(
          _scroll.animateTo(
            target,
            duration: DejavuMotion.standard(context),
            curve: DejavuMotion.standardCurve,
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final EditorialAttachmentStrip(
      :items,
      :optimizeEnabled,
      :onToggleOptimize,
      :onInsertOrRemoveInline,
      :onRemove,
      :onRetryUpload,
      :dimInDarkMode,
    ) = widget;
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                items.isEmpty
                    ? '附件图片'
                    : '已选 ${items.length} 张配图 · 未插入正文的图将自动附于帖尾',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.metaMono.copyWith(
                  fontSize: 11,
                  color: tokens.inkMuted,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: optimizeEnabled
                  ? '已开启：自动转 JPG、超 8MB 智能压缩并移除 EXIF 隐私信息'
                  : '原图直传：保留原始文件（需 ≤ 8MB 且为 jpg/png/gif/bmp）',
              child: InkWell(
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
                onTap: () => onToggleOptimize(!optimizeEnabled),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: optimizeEnabled
                        ? tokens.semanticPositiveSoft
                        : tokens.bgSubtle,
                    borderRadius: BorderRadius.circular(
                      DejavuThemeTokens.rPill,
                    ),
                    border: Border.all(
                      color: optimizeEnabled
                          ? tokens.semanticPositiveBorder
                          : tokens.borderSubtle,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        optimizeEnabled
                            ? FLucideIcons.shieldCheck
                            : FLucideIcons.image,
                        size: 11.5,
                        color: optimizeEnabled
                            ? tokens.semanticPositive
                            : tokens.inkSecondary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        optimizeEnabled ? '压缩·去EXIF' : '原图直传',
                        style: type.uiLabel.copyWith(
                          fontSize: 11,
                          color: optimizeEnabled
                              ? tokens.semanticPositive
                              : tokens.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        if (items.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          SizedBox(
            height: 86,
            child: ListView.separated(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) => _AttachmentTile(
                item: items[index],
                dimInDarkMode: dimInDarkMode,
                onInsertOrRemoveInline: () =>
                    onInsertOrRemoveInline(items[index].localId),
                onRemove: () => onRemove(items[index].localId),
                onRetry: onRetryUpload == null
                    ? null
                    : () => onRetryUpload(items[index].localId),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _AttachmentTile extends StatelessWidget {
  const _AttachmentTile({
    required this.item,
    required this.dimInDarkMode,
    required this.onInsertOrRemoveInline,
    required this.onRemove,
    this.onRetry,
  });

  final EditorialAttachmentItem item;
  final bool dimInDarkMode;
  final VoidCallback onInsertOrRemoveInline;
  final VoidCallback onRemove;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final file = File(item.filePath);
    final hasFile = item.filePath.isNotEmpty && file.existsSync();

    Widget thumb = hasFile
        ? Image.file(
            file,
            width: 58,
            height: 58,
            fit: BoxFit.cover,
            cacheWidth: 160,
            errorBuilder: (_, _, _) => _ThumbPlaceholder(tokens: tokens),
          )
        : _ThumbPlaceholder(tokens: tokens);

    if (tokens.isDark && dimInDarkMode) {
      thumb = ColorFiltered(
        colorFilter: DejavuThemeTokens.darkPhotoFilter,
        child: thumb,
      );
    }

    return Container(
      width: 176,
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(
          color: item.failed
              ? tokens.semanticDangerBorder
              : item.insertedInBody
              ? tokens.accentPrimaryBorder
              : tokens.borderSubtle,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        child: Stack(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(6),
              child: Row(
                children: <Widget>[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                    child: SizedBox(width: 58, height: 58, child: thumb),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                item.sizeLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.metaMono.copyWith(
                                  fontSize: 10.5,
                                  color: tokens.inkPrimary,
                                ),
                              ),
                            ),
                            InkWell(
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rXs,
                              ),
                              onTap: onRemove,
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: Icon(
                                  FLucideIcons.x,
                                  size: 13,
                                  color: tokens.inkMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          item.failed
                              ? (item.errorText ?? '上传失败')
                              : item.uploading
                              // Fully sent, but the forum has not answered.
                              ? item.progress >= 1
                                    ? '等论坛处理'
                                    : '上传中 ${(item.progress * 100).floor()}%'
                              : item.uploaded
                              ? '已上传'
                              : item.queued
                              ? '排队中'
                              : item.exifStripped
                              ? '去EXIF${item.optimized ? '·已压缩' : ''}'
                              : '原图',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.metaMono.copyWith(
                            fontSize: 10,
                            color: item.failed
                                ? tokens.semanticDanger
                                : item.uploaded
                                ? tokens.semanticPositive
                                : tokens.inkMuted,
                          ),
                        ),
                        if (item.failed && onRetry != null)
                          InkWell(
                            onTap: onRetry,
                            child: Text(
                              '点击重试',
                              style: type.uiLabel.copyWith(
                                fontSize: 11,
                                color: tokens.accentPrimary,
                              ),
                            ),
                          )
                        else
                          InkWell(
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rXs,
                            ),
                            onTap: onInsertOrRemoveInline,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: item.insertedInBody
                                    ? tokens.accentPrimarySoft
                                    : tokens.bgSubtle,
                                borderRadius: BorderRadius.circular(
                                  DejavuThemeTokens.rXs,
                                ),
                              ),
                              child: Text(
                                item.insertedInBody ? '已在正文' : '+ 插正文',
                                style: type.uiLabel.copyWith(
                                  fontSize: 10.5,
                                  color: item.insertedInBody
                                      ? tokens.accentPrimary
                                      : tokens.inkSecondary,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (item.uploading || item.failed)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 2,
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: item.failed
                      ? 1.0
                      : item.progress.clamp(0.08, 1.0),
                  child: ColoredBox(
                    color: item.failed
                        ? tokens.semanticDanger
                        : tokens.accentPrimary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ThumbPlaceholder extends StatelessWidget {
  const _ThumbPlaceholder({required this.tokens});

  final DejavuThemeTokens tokens;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: tokens.bgSubtle,
      child: Center(
        child: Icon(FLucideIcons.image, size: 18, color: tokens.inkMuted),
      ),
    );
  }
}
