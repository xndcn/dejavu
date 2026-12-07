import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/board_scope_picker.dart';
import 'ai_studio_ui_bridge.dart';

/// Right-hand (desktop) or modal bottom sheet (compact) Sources Drawer grouping
/// sources into: 你已读过的原帖 / AI 自主翻读与新发现 / 联网核实来源.
/// Clicking any source toggles bidirectional prose highlighting (`focusedSourceKey`).
class IntelligenceSourcesDrawer extends StatelessWidget {
  const IntelligenceSourcesDrawer({
    required this.sources,
    required this.focusedSourceKey,
    required this.onToggleFocus,
    required this.onOpenSource,
    required this.onClose,
    this.isSheet = false,
    super.key,
  });

  final List<ArtifactSourceEntry> sources;
  final String? focusedSourceKey;
  final ValueChanged<String> onToggleFocus;
  final ValueChanged<ArtifactSourceEntry> onOpenSource;
  final VoidCallback onClose;
  final bool isSheet;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    final userRead = sources
        .where((s) => s.origin == ArtifactSourceOrigin.userRead)
        .toList();
    final discovered = sources
        .where((s) => s.origin == ArtifactSourceOrigin.agentDiscovered)
        .toList();
    final web = sources
        .where((s) => s.origin == ArtifactSourceOrigin.web)
        .toList();

    final body = sources.isEmpty
        ? Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              '当前档案尚未收录引用来源。运行增量更新或发起追问后，所有溯源原帖与外链将在此集中归档。',
              style: type.quoteBody.copyWith(color: tokens.inkMuted),
            ),
          )
        : ListView(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 18),
            shrinkWrap: isSheet,
            children: <Widget>[
              if (userRead.isNotEmpty)
                _SourceGroupSection(
                  label: '你已读过的原帖',
                  accent: tokens.accentPrimary,
                  items: userRead,
                  focusedSourceKey: focusedSourceKey,
                  onToggleFocus: onToggleFocus,
                  onOpenSource: onOpenSource,
                ),
              if (discovered.isNotEmpty)
                _SourceGroupSection(
                  label: 'AI 自主翻读与新发现',
                  accent: tokens.accentAi,
                  items: discovered,
                  focusedSourceKey: focusedSourceKey,
                  onToggleFocus: onToggleFocus,
                  onOpenSource: onOpenSource,
                ),
              if (web.isNotEmpty)
                _SourceGroupSection(
                  label: '联网核实来源',
                  accent: tokens.semanticPositive,
                  items: web,
                  focusedSourceKey: focusedSourceKey,
                  onToggleFocus: onToggleFocus,
                  onOpenSource: onOpenSource,
                ),
            ],
          );

    if (isSheet) {
      return EditorialSheetContainer(
        title: '来源索引（${sources.length}）',
        subtitle: '轻点任意来源可双向高亮正文对应条目',
        child: Flexible(child: body),
      );
    }

    return Container(
      key: const Key('intelligence_sources_drawer'),
      width: 276,
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(left: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.fromLTRB(14, 11, 8, 10),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
            ),
            child: Row(
              children: <Widget>[
                Icon(FLucideIcons.bookOpen, size: 14, color: tokens.accentAi),
                const SizedBox(width: 7),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '来源 (${sources.length})',
                        style: type.uiLabel.copyWith(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        '点选来源双向聚焦正文',
                        style: type.metaMono.copyWith(
                          fontSize: 10,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const Key('sources_drawer_close_btn'),
                  tooltip: '折叠来源抽屉',
                  visualDensity: VisualDensity.compact,
                  onPressed: onClose,
                  icon: Icon(FLucideIcons.x, size: 15, color: tokens.inkMuted),
                ),
              ],
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

class _SourceGroupSection extends StatelessWidget {
  const _SourceGroupSection({
    required this.label,
    required this.accent,
    required this.items,
    required this.focusedSourceKey,
    required this.onToggleFocus,
    required this.onOpenSource,
  });

  final String label;
  final Color accent;
  final List<ArtifactSourceEntry> items;
  final String? focusedSourceKey;
  final ValueChanged<String> onToggleFocus;
  final ValueChanged<ArtifactSourceEntry> onOpenSource;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 7),
            child: Row(
              children: <Widget>[
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '$label · ${items.length}',
                    style: type.microCaps.copyWith(color: tokens.inkSecondary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          for (final src in items)
            _SourceCard(
              source: src,
              accent: accent,
              focused: focusedSourceKey == src.key,
              onTap: () => onToggleFocus(src.key),
              onOpen: () => onOpenSource(src),
            ),
        ],
      ),
    );
  }
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({
    required this.source,
    required this.accent,
    required this.focused,
    required this.onTap,
    required this.onOpen,
  });

  final ArtifactSourceEntry source;
  final Color accent;
  final bool focused;
  final VoidCallback onTap;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final codePrefix = source.origin == ArtifactSourceOrigin.web
        ? '↗ ${source.key}'
        : '¶ ${source.key}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: focused ? tokens.accentAiSoft : tokens.bgCanvas,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          side: BorderSide(
            color: focused ? tokens.accentAi : tokens.borderSubtle,
            width: focused ? 1.2 : 1,
          ),
        ),
        child: InkWell(
          key: Key('source_card_${source.key}'),
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.softTint(accent),
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rXs,
                        ),
                        border: Border.all(color: tokens.softBorder(accent)),
                      ),
                      child: Text(
                        codePrefix,
                        style: type.metaMono.copyWith(
                          fontSize: 10,
                          color: accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (source.meta.isNotEmpty) ...<Widget>[
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          source.meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.metaMono.copyWith(
                            fontSize: 10,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ),
                    ] else
                      const Spacer(),
                    InkWell(
                      onTap: onOpen,
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Icon(
                          FLucideIcons.arrowUpRight,
                          size: 13,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  source.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: type.uiLabel.copyWith(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                    height: 1.35,
                  ),
                ),
                if (source.excerpt.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 3),
                  Text(
                    source.excerpt,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: type.quoteBody.copyWith(
                      fontSize: 11.5,
                      color: tokens.inkSecondary,
                      height: 1.4,
                    ),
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

/// Persistent single-line anti-disorientation banner shown above prose whenever
/// a source is focused (stays visible even after collapsing the drawer).
class SourceFocusBanner extends StatelessWidget {
  const SourceFocusBanner({
    required this.source,
    required this.onPreview,
    required this.onClear,
    super.key,
  });

  final ArtifactSourceEntry source;
  final VoidCallback onPreview;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final code = source.origin == ArtifactSourceOrigin.web
        ? '↗ ${source.key}'
        : '¶ ${source.key}';
    return Container(
      key: const Key('source_focus_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: tokens.accentAiSoft,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: tokens.accentAiBorder),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final singleLine = constraints.maxWidth >= 420;
          final titleRow = Row(
            mainAxisSize: singleLine ? MainAxisSize.max : MainAxisSize.min,
            children: <Widget>[
              Icon(FLucideIcons.focus, size: 13.5, color: tokens.accentAi),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  '正在聚焦 [$code] ${source.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.uiLabel.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
            ],
          );
          final actions = Wrap(
            spacing: 6,
            runSpacing: 4,
            children: <Widget>[
              EditorialButton(
                key: const Key('source_focus_preview_btn'),
                label: '预览摘录',
                compact: true,
                variant: EditorialButtonVariant.subtle,
                onPressed: onPreview,
              ),
              EditorialButton(
                key: const Key('source_focus_clear_btn'),
                label: '清除聚焦',
                icon: FLucideIcons.x,
                compact: true,
                variant: EditorialButtonVariant.ai,
                onPressed: onClear,
              ),
            ],
          );
          if (singleLine) {
            return Row(
              children: <Widget>[
                Expanded(child: titleRow),
                const SizedBox(width: 8),
                actions,
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[titleRow, const SizedBox(height: 6), actions],
          );
        },
      ),
    );
  }
}

/// Docked evidence strip pinned directly above the bottom composer dock when
/// clicking any inline citation chip `[¶ T#]` / `[#n]` / `[↗ domain]`.
class DockedEvidenceBar extends StatelessWidget {
  const DockedEvidenceBar({
    required this.citation,
    required this.onClose,
    super.key,
  });

  final EditorialCitationData citation;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final (fg, soft, border) = resolveCitationColors(tokens, citation.voice);
    final primaryLabel = citation.primaryActionLabel.isNotEmpty
        ? citation.primaryActionLabel
        : citation.defaultPrimaryLabel;

    return Container(
      key: const Key('docked_evidence_bar'),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(
          top: BorderSide(
            color: tokens.isDark
                ? tokens.floatingTopHighlight
                : tokens.borderSubtle,
          ),
          bottom: BorderSide(color: tokens.borderSubtle),
        ),
        boxShadow: tokens.isDark
            ? null
            : <BoxShadow>[
                BoxShadow(
                  color: tokens.floatingShadowColor,
                  blurRadius: 10,
                  offset: const Offset(0, -3),
                ),
              ],
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: DejavuThemeTokens.maxReadingWidth,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: soft,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rXs,
                      ),
                      border: Border.all(color: border),
                    ),
                    child: Text(
                      citation.kickerLabel,
                      style: type.metaMono.copyWith(
                        fontSize: 10.5,
                        color: fg,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      citation.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.uiLabel.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (citation.onPrimaryAction != null)
                    EditorialButton(
                      label: primaryLabel,
                      compact: true,
                      variant: citation.voice == EditorialCitationVoice.thread
                          ? EditorialButtonVariant.primary
                          : EditorialButtonVariant.ai,
                      onPressed: citation.onPrimaryAction,
                    ),
                  const SizedBox(width: 4),
                  IconButton(
                    key: const Key('docked_evidence_close_btn'),
                    tooltip: '关闭证据坞',
                    visualDensity: VisualDensity.compact,
                    onPressed: onClose,
                    icon: Icon(
                      FLucideIcons.x,
                      size: 15,
                      color: tokens.inkMuted,
                    ),
                  ),
                ],
              ),
              if (citation.excerpt.trim().isNotEmpty) ...<Widget>[
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                    decoration: BoxDecoration(
                      color: tokens.bgSubtle,
                      border: Border(left: BorderSide(color: fg, width: 2.5)),
                    ),
                    child: Text(
                      citation.excerpt.trim(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: type.quoteBody.copyWith(
                        fontSize: 12,
                        color: tokens.inkSecondary,
                        height: 1.45,
                      ),
                    ),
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

/// Two-row auto-growing editorial composer dock (matching Thread Studio v4.2)
/// supporting "续问当前档案 / 全站随手问", reasoning-effort selector, suggested
/// followups, Enter-to-send / Shift+Enter newline, and morphing Send/Stop button.
class IntelligenceComposerDock extends StatefulWidget {
  const IntelligenceComposerDock({
    required this.controller,
    required this.focusNode,
    required this.globalAskMode,
    required this.onToggleGlobalMode,
    required this.reasoningEffort,
    required this.onReasoningEffortChanged,
    required this.isRunning,
    required this.onSubmit,
    required this.onStop,
    this.isEffortLocalOverride = false,
    this.suggestedFollowups = const <String>[],
    this.onTapFollowup,
    this.canAskCurrent = true,
    this.reserveMobileNavClearance = false,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool globalAskMode;
  final ValueChanged<bool> onToggleGlobalMode;
  final LlmReasoningEffort reasoningEffort;
  final ValueChanged<LlmReasoningEffort> onReasoningEffortChanged;
  final bool isEffortLocalOverride;
  final bool isRunning;
  final VoidCallback onSubmit;
  final VoidCallback onStop;
  final List<String> suggestedFollowups;
  final ValueChanged<String>? onTapFollowup;
  final bool canAskCurrent;
  final bool reserveMobileNavClearance;

  @override
  State<IntelligenceComposerDock> createState() =>
      _IntelligenceComposerDockState();
}

class _IntelligenceComposerDockState extends State<IntelligenceComposerDock> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTextChanged);
  }

  @override
  void didUpdateWidget(covariant IntelligenceComposerDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    super.dispose();
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final hasText = widget.controller.text.trim().isNotEmpty;

    final navClearance = widget.reserveMobileNavClearance ? 68.0 : 0.0;

    return Container(
      key: const Key('intelligence_composer_dock'),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(top: BorderSide(color: tokens.borderSubtle)),
      ),
      padding: EdgeInsets.fromLTRB(
        14,
        8,
        14,
        8 + MediaQuery.paddingOf(context).bottom + navClearance,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: DejavuThemeTokens.maxReadingWidth,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (!keyboardOpen &&
                  !widget.isRunning &&
                  widget.suggestedFollowups.isNotEmpty &&
                  widget.onTapFollowup != null) ...<Widget>[
                Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      for (final q in widget.suggestedFollowups.take(3))
                        InkWell(
                          onTap: () => widget.onTapFollowup!(q),
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rPill,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.bgSubtle,
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rPill,
                              ),
                              border: Border.all(color: tokens.borderSubtle),
                            ),
                            child: Text(
                              q,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: type.uiLabel.copyWith(
                                fontSize: 11.5,
                                color: tokens.inkSecondary,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              Container(
                decoration: BoxDecoration(
                  color: tokens.bgSubtle,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
                  border: Border.all(
                    color: widget.focusNode.hasFocus
                        ? tokens.accentAi
                        : tokens.borderStrong,
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Focus(
                      onKeyEvent: (node, event) {
                        if (event is KeyDownEvent &&
                            event.logicalKey == LogicalKeyboardKey.enter &&
                            !HardwareKeyboard.instance.isShiftPressed &&
                            !HardwareKeyboard.instance.isControlPressed &&
                            !HardwareKeyboard.instance.isMetaPressed) {
                          if (!widget.isRunning && hasText) {
                            widget.onSubmit();
                            return KeyEventResult.handled;
                          }
                        }
                        return KeyEventResult.ignored;
                      },
                      child: TextField(
                        key: const Key('intelligence_composer_input'),
                        controller: widget.controller,
                        focusNode: widget.focusNode,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.newline,
                        style: type.uiLabel.copyWith(
                          fontSize: 13.5,
                          height: 1.45,
                        ),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 2,
                          ),
                          hintText: widget.globalAskMode
                              ? '向全社区发问，AI 将自主搜帖翻楼核验…'
                              : '围绕当前档案继续追问细节或反方观点…',
                          hintStyle: type.uiLabel.copyWith(
                            fontSize: 13,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: <Widget>[
                              _ModeChip(
                                key: const Key('composer_mode_current'),
                                label: '续问当前档案',
                                active:
                                    !widget.globalAskMode &&
                                    widget.canAskCurrent,
                                enabled: widget.canAskCurrent,
                                onTap: () => widget.onToggleGlobalMode(false),
                              ),
                              _ModeChip(
                                key: const Key('composer_mode_global'),
                                label: '全站随手问',
                                active:
                                    widget.globalAskMode ||
                                    !widget.canAskCurrent,
                                enabled: true,
                                onTap: () => widget.onToggleGlobalMode(true),
                              ),
                              AiEffortSelectorChip(
                                key: const Key('hub_composer_effort_selector'),
                                selected: widget.reasoningEffort,
                                isLocalOverride: widget.isEffortLocalOverride,
                                prefixLabel: '思考',
                                compact: true,
                                enabled: !widget.isRunning,
                                onChanged: widget.onReasoningEffortChanged,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 140),
                          child: widget.isRunning
                              ? InkWell(
                                  key: const Key('composer_stop_btn'),
                                  onTap: widget.onStop,
                                  borderRadius: BorderRadius.circular(
                                    DejavuThemeTokens.rPill,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: tokens.semanticDanger,
                                      borderRadius: BorderRadius.circular(
                                        DejavuThemeTokens.rPill,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        Icon(
                                          FLucideIcons.square,
                                          size: 11,
                                          color: tokens.inkOnAccent,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          '停止',
                                          style: type.uiLabel.copyWith(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: tokens.inkOnAccent,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : InkWell(
                                  key: const Key('composer_send_btn'),
                                  onTap: hasText ? widget.onSubmit : null,
                                  borderRadius: BorderRadius.circular(
                                    DejavuThemeTokens.rPill,
                                  ),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 140),
                                    width: 30,
                                    height: 30,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: hasText
                                          ? tokens.accentAi
                                          : tokens.bgSurface,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: hasText
                                            ? tokens.accentAi
                                            : tokens.borderSubtle,
                                      ),
                                    ),
                                    child: Icon(
                                      FLucideIcons.arrowUp,
                                      size: 15,
                                      color: hasText
                                          ? tokens.inkOnAccent
                                          : tokens.inkMuted,
                                    ),
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.label,
    required this.active,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool active;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: active ? tokens.accentAiSoft : tokens.bgSurface,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
          border: Border.all(
            color: active ? tokens.accentAiBorder : tokens.borderSubtle,
          ),
        ),
        child: Text(
          label,
          style: type.uiLabel.copyWith(
            fontSize: 11,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            color: !enabled
                ? tokens.inkMuted.withValues(alpha: 0.5)
                : active
                ? tokens.accentAi
                : tokens.inkSecondary,
          ),
        ),
      ),
    );
  }
}

/// Result returned when the user submits the "新建专题研究 / 问社区" adaptive sheet.
final class NewDossierSheetRequest {
  const NewDossierSheetRequest({
    required this.title,
    required this.brief,
    required this.pinned,
    required this.boardScope,
    required this.reasoningEffort,
    this.isGlobalQuestion = false,
  });

  final String title;
  final String brief;
  final bool pinned;
  final BoardScope boardScope;
  final LlmReasoningEffort reasoningEffort;
  final bool isGlobalQuestion;
}

/// Adaptive sheet for launching a brand-new Living Dossier research mission
/// (one-off or pinned continuous tracking) or firing a Global Forum question.
Future<NewDossierSheetRequest?> showNewDossierResearchSheet(
  BuildContext context, {
  required BoardCatalog catalog,
  required LlmReasoningEffort initialReasoningEffort,
  List<String> inspirationPrompts = const <String>[],
  String initialTitle = '',
  String initialBrief = '',
  bool startAsGlobalQuestion = false,
}) {
  return showEditorialAdaptiveSheet<NewDossierSheetRequest>(
    context: context,
    desktopMaxWidth: 540,
    builder: (ctx, isDialog) => _NewDossierResearchSheetBody(
      catalog: catalog,
      isDialog: isDialog,
      initialReasoningEffort: initialReasoningEffort,
      inspirationPrompts: inspirationPrompts,
      initialTitle: initialTitle,
      initialBrief: initialBrief,
      startAsGlobalQuestion: startAsGlobalQuestion,
    ),
  );
}

class _NewDossierResearchSheetBody extends StatefulWidget {
  const _NewDossierResearchSheetBody({
    required this.catalog,
    required this.isDialog,
    required this.initialReasoningEffort,
    required this.inspirationPrompts,
    required this.initialTitle,
    required this.initialBrief,
    required this.startAsGlobalQuestion,
  });

  final BoardCatalog catalog;
  final bool isDialog;
  final LlmReasoningEffort initialReasoningEffort;
  final List<String> inspirationPrompts;
  final String initialTitle;
  final String initialBrief;
  final bool startAsGlobalQuestion;

  @override
  State<_NewDossierResearchSheetBody> createState() =>
      _NewDossierResearchSheetBodyState();
}

class _NewDossierResearchSheetBodyState
    extends State<_NewDossierResearchSheetBody> {
  late final TextEditingController _titleCtrl = TextEditingController(
    text: widget.initialTitle,
  );
  late final TextEditingController _briefCtrl = TextEditingController(
    text: widget.initialBrief,
  );
  late bool _isGlobal = widget.startAsGlobalQuestion;
  bool _pinned = false;
  BoardScope _scope = const BoardScope.all();
  late LlmReasoningEffort _effort = widget.initialReasoningEffort;
  bool _effortModified = false;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _briefCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final brief = _briefCtrl.text.trim();
    if (brief.isEmpty) return;
    final title = _titleCtrl.text.trim().isEmpty
        ? (brief.length > 18 ? '${brief.substring(0, 18)}…' : brief)
        : _titleCtrl.text.trim();
    Navigator.of(context).pop(
      NewDossierSheetRequest(
        title: title,
        brief: brief,
        pinned: !_isGlobal && _pinned,
        boardScope: _scope,
        reasoningEffort: _effort,
        isGlobalQuestion: _isGlobal,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: widget.isDialog ? 0 : bottomInset),
      child: EditorialSheetContainer(
        title: _isGlobal ? '全站随手问' : '新建专题研究',
        subtitle: _isGlobal
            ? 'AI 自主搜帖翻楼与查本地记忆，回答可一键升格为专题档案'
            : '用自然语言描述研究目标，AI 将自主跨帖深挖并梳理正反方亲历',
        isDialog: widget.isDialog,
        child: Flexible(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    EditorialButton(
                      key: const Key('sheet_tab_dossier'),
                      label: '深度专题研究',
                      compact: true,
                      variant: !_isGlobal
                          ? EditorialButtonVariant.ai
                          : EditorialButtonVariant.subtle,
                      onPressed: () => setState(() => _isGlobal = false),
                    ),
                    EditorialButton(
                      key: const Key('sheet_tab_global_ask'),
                      label: '全站随手问',
                      compact: true,
                      variant: _isGlobal
                          ? EditorialButtonVariant.ai
                          : EditorialButtonVariant.subtle,
                      onPressed: () => setState(() => _isGlobal = true),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (!_isGlobal) ...<Widget>[
                  TextField(
                    key: const Key('new_dossier_title_input'),
                    controller: _titleCtrl,
                    style: type.uiLabel.copyWith(fontSize: 13.5),
                    decoration: InputDecoration(
                      labelText: '专题标题（可选，缺省自动提炼）',
                      labelStyle: type.uiLabel.copyWith(
                        fontSize: 12.5,
                        color: tokens.inkSecondary,
                      ),
                      filled: true,
                      fillColor: tokens.bgSubtle,
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rSm,
                        ),
                        borderSide: BorderSide(color: tokens.borderSubtle),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rSm,
                        ),
                        borderSide: BorderSide(color: tokens.borderSubtle),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rSm,
                        ),
                        borderSide: BorderSide(
                          color: tokens.accentAi,
                          width: 1.2,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                TextField(
                  key: const Key('new_dossier_brief_input'),
                  controller: _briefCtrl,
                  minLines: 3,
                  maxLines: 5,
                  onChanged: (_) => setState(() {}),
                  style: type.uiLabel.copyWith(fontSize: 13.5, height: 1.5),
                  decoration: InputDecoration(
                    labelText: _isGlobal ? '输入你想问全论坛的问题' : '研究意图 / 关注描述',
                    labelStyle: type.uiLabel.copyWith(
                      fontSize: 12.5,
                      color: tokens.inkSecondary,
                    ),
                    hintText: _isGlobal
                        ? '例如：最近大家对 Mac Mini M4 二手行情和静音表现怎么评价？'
                        : '例如：调研近三个月社区对 NAS 静音硬盘的真实故障率、温度对比与二手成交价。',
                    hintStyle: type.uiLabel.copyWith(
                      fontSize: 12.5,
                      color: tokens.inkMuted,
                    ),
                    filled: true,
                    fillColor: tokens.bgSubtle,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rSm,
                      ),
                      borderSide: BorderSide(color: tokens.borderSubtle),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rSm,
                      ),
                      borderSide: BorderSide(color: tokens.borderSubtle),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rSm,
                      ),
                      borderSide: BorderSide(
                        color: tokens.accentAi,
                        width: 1.2,
                      ),
                    ),
                  ),
                ),
                if (widget.inspirationPrompts.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  Text('基于近期热帖的灵感起步', style: type.microCaps),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      for (final idea in widget.inspirationPrompts.take(3))
                        InkWell(
                          onTap: () => setState(() {
                            _briefCtrl.text = idea;
                          }),
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rPill,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.bgSubtle,
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rPill,
                              ),
                              border: Border.all(color: tokens.borderSubtle),
                            ),
                            child: Text(
                              idea,
                              style: type.uiLabel.copyWith(
                                fontSize: 11.5,
                                color: tokens.inkSecondary,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                if (!_isGlobal) ...<Widget>[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      EditorialButton(
                        key: const Key('new_dossier_mode_once'),
                        label: '一次性深度调研',
                        compact: true,
                        variant: !_pinned
                            ? EditorialButtonVariant.ai
                            : EditorialButtonVariant.subtle,
                        onPressed: () => setState(() => _pinned = false),
                      ),
                      EditorialButton(
                        key: const Key('new_dossier_mode_pinned'),
                        label: '★ 持续追踪（联动日报）',
                        compact: true,
                        variant: _pinned
                            ? EditorialButtonVariant.ai
                            : EditorialButtonVariant.subtle,
                        onPressed: () => setState(() => _pinned = true),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  BoardScopePicker(
                    catalog: widget.catalog,
                    scope: _scope,
                    onChanged: (next) => setState(() => _scope = next),
                  ),
                ],
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    AiEffortSelectorChip(
                      key: const Key('new_dossier_effort_selector'),
                      selected: _effort,
                      isLocalOverride: _effortModified,
                      prefixLabel: '思考',
                      onChanged: (next) => setState(() {
                        _effort = next;
                        _effortModified = true;
                      }),
                    ),
                    EditorialButton(
                      key: const Key('new_dossier_submit_btn'),
                      label: _isGlobal ? '立即向全站发问' : '开始自主研究',
                      icon: FLucideIcons.sparkles,
                      variant: EditorialButtonVariant.ai,
                      onPressed: _briefCtrl.text.trim().isEmpty
                          ? null
                          : _submit,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Zero-token collapsible strip at the bottom of each Daily Chronicle delta
/// entry showing ALL scanned threads in that window, with instant board/bucket
/// filtering, subtle `accentAi` badge for AI-featured threads, and one-tap
/// navigation into the Dejavu reader.
class DeltaScannedCatalogStrip extends StatefulWidget {
  const DeltaScannedCatalogStrip({
    required this.entryId,
    required this.entries,
    required this.catalog,
    required this.onOpenThread,
    super.key,
  });

  final String entryId;
  final List<DeltaCatalogEntry> entries;
  final BoardCatalog catalog;
  final void Function(DeltaCatalogEntry entry) onOpenThread;

  @override
  State<DeltaScannedCatalogStrip> createState() =>
      _DeltaScannedCatalogStripState();
}

class _DeltaScannedCatalogStripState extends State<DeltaScannedCatalogStrip> {
  bool _expanded = false;
  String _bucketFilter =
      'all'; // all | newThread | surging | updatedRead | unfeatured
  String _boardFilter = 'all';

  @override
  Widget build(BuildContext context) {
    final items = widget.entries;
    if (items.isEmpty) return const SizedBox.shrink();

    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final featuredCount = items.where((e) => e.featured).length;
    final boardIds = <String>{
      for (final e in items)
        if (e.boardId.isNotEmpty) e.boardId,
    }.toList();

    final filtered = items.where((e) {
      if (_boardFilter != 'all' && e.boardId != _boardFilter) return false;
      return switch (_bucketFilter) {
        'newThread' => e.bucket == 'newThread',
        'surging' => e.bucket == 'surging',
        'updatedRead' => e.bucket == 'updatedRead',
        'unfeatured' => !e.featured,
        _ => true,
      };
    }).toList();

    final unfeaturedCount = items.length - featuredCount;

    return Container(
      key: Key('delta_catalog_strip_${widget.entryId}'),
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          InkWell(
            key: Key('delta_catalog_toggle_${widget.entryId}'),
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            onTap: () {
              unawaited(HapticFeedback.selectionClick());
              setState(() => _expanded = !_expanded);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Row(
                children: <Widget>[
                  Icon(
                    FLucideIcons.list,
                    size: 13.5,
                    color: tokens.accentPrimary,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      '同期新帖全览 · 共 ${items.length} 篇（AI 精选 $featuredCount 篇）',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: type.uiLabel.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _expanded ? '收起' : '展开',
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: tokens.inkMuted,
                    ),
                  ),
                  const SizedBox(width: 3),
                  Icon(
                    _expanded
                        ? FLucideIcons.chevronUp
                        : FLucideIcons.chevronDown,
                    size: 14,
                    color: tokens.inkMuted,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded) ...<Widget>[
            Divider(height: 1, color: tokens.borderSubtle),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 9, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      _CatalogFilterChip(
                        key: Key('catalog_filter_all_${widget.entryId}'),
                        label: '全部 (${items.length})',
                        selected: _bucketFilter == 'all',
                        onTap: () => setState(() => _bucketFilter = 'all'),
                      ),
                      _CatalogFilterChip(
                        key: Key('catalog_filter_new_${widget.entryId}'),
                        label:
                            '真·新帖 (${items.where((e) => e.bucket == 'newThread').length})',
                        selected: _bucketFilter == 'newThread',
                        onTap: () =>
                            setState(() => _bucketFilter = 'newThread'),
                      ),
                      _CatalogFilterChip(
                        key: Key('catalog_filter_surging_${widget.entryId}'),
                        label:
                            '飙升 (${items.where((e) => e.bucket == 'surging').length})',
                        selected: _bucketFilter == 'surging',
                        onTap: () => setState(() => _bucketFilter = 'surging'),
                      ),
                      _CatalogFilterChip(
                        key: Key('catalog_filter_read_${widget.entryId}'),
                        label:
                            '已读追更 (${items.where((e) => e.bucket == 'updatedRead').length})',
                        selected: _bucketFilter == 'updatedRead',
                        onTap: () =>
                            setState(() => _bucketFilter = 'updatedRead'),
                      ),
                      _CatalogFilterChip(
                        key: Key('catalog_filter_unfeatured_${widget.entryId}'),
                        label: '未入选遗珠 ($unfeaturedCount)',
                        selected: _bucketFilter == 'unfeatured',
                        onTap: () =>
                            setState(() => _bucketFilter = 'unfeatured'),
                      ),
                    ],
                  ),
                  if (boardIds.length > 1) ...<Widget>[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: <Widget>[
                        _CatalogFilterChip(
                          label: '全版块',
                          selected: _boardFilter == 'all',
                          subtle: true,
                          onTap: () => setState(() => _boardFilter = 'all'),
                        ),
                        for (final bid in boardIds)
                          _CatalogFilterChip(
                            label: widget.catalog.label(bid),
                            selected: _boardFilter == bid,
                            subtle: true,
                            onTap: () => setState(() => _boardFilter = bid),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            Divider(height: 1, color: tokens.borderSubtle),
            if (filtered.isEmpty)
              Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  '当前筛选条件下暂无条目。',
                  style: type.quoteBody.copyWith(
                    fontSize: 12,
                    color: tokens.inkMuted,
                  ),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 340),
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: tokens.borderSubtle),
                  itemBuilder: (ctx, i) {
                    final item = filtered[i];
                    return _CatalogThreadRow(
                      entry: item,
                      boardLabel: item.boardId.isEmpty
                          ? '论坛'
                          : widget.catalog.label(item.boardId),
                      onTap: () => widget.onOpenThread(item),
                    );
                  },
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _CatalogFilterChip extends StatelessWidget {
  const _CatalogFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.subtle = false,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool subtle;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final accent = subtle ? tokens.inkPrimary : tokens.accentPrimary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
        decoration: BoxDecoration(
          color: selected ? tokens.softTint(accent) : tokens.bgSubtle,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
          border: Border.all(
            color: selected ? tokens.softBorder(accent) : tokens.borderSubtle,
          ),
        ),
        child: Text(
          label,
          style: type.metaMono.copyWith(
            fontSize: 10.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? accent : tokens.inkSecondary,
          ),
        ),
      ),
    );
  }
}

class _CatalogThreadRow extends StatelessWidget {
  const _CatalogThreadRow({
    required this.entry,
    required this.boardLabel,
    required this.onTap,
  });

  final DeltaCatalogEntry entry;
  final String boardLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final bucketText = switch (entry.bucket) {
      'surging' =>
        entry.repliesPerHour != null
            ? '飙升 ${entry.repliesPerHour!.toStringAsFixed(1)}/h'
            : '飙升',
      'updatedRead' =>
        entry.deltaReplies != null ? '+${entry.deltaReplies}新回' : '追更',
      _ => '新',
    };

    return InkWell(
      key: Key('catalog_row_${entry.threadId}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Text(
                    entry.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: type.uiLabel.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkPrimary,
                      height: 1.35,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  FLucideIcons.arrowUpRight,
                  size: 13,
                  color: tokens.inkMuted,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.bgSubtle,
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                    border: Border.all(color: tokens.borderSubtle),
                  ),
                  child: Text(
                    boardLabel,
                    style: type.metaMono.copyWith(
                      fontSize: 10,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ),
                Text(
                  bucketText,
                  style: type.metaMono.copyWith(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: entry.bucket == 'newThread'
                        ? tokens.accentPrimary
                        : tokens.inkSecondary,
                  ),
                ),
                Text(
                  '${entry.replyCount}回/${entry.viewCount}阅',
                  style: type.metaMono.copyWith(
                    fontSize: 10,
                    color: tokens.inkMuted,
                  ),
                ),
                if (entry.priceText != null && entry.priceText!.isNotEmpty)
                  Text(
                    entry.priceText!,
                    style: type.metaMono.copyWith(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: tokens.semanticPositive,
                    ),
                  ),
                if (entry.featured)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.accentAiSoft,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rXs,
                      ),
                      border: Border.all(color: tokens.accentAiBorder),
                    ),
                    child: Text(
                      'AI 已精选',
                      style: type.metaMono.copyWith(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.accentAi,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
