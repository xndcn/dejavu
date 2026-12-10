import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

import 'ai_studio_ui_bridge.dart';

/// Right-hand (desktop) or modal bottom sheet (compact) Sources Drawer grouping
/// sources into cited vs. discovered groups (or origin groups: 你已读过的原帖 /
/// AI 自主翻读与新发现 / 联网核实来源), with instant local keyword filtering
/// when a session accumulates many sources (e.g. 10–100+).
class IntelligenceSourcesDrawer extends StatefulWidget {
  const IntelligenceSourcesDrawer({
    required this.sources,
    required this.focusedSourceKey,
    required this.onToggleFocus,
    required this.onOpenSource,
    required this.onClose,
    this.isSheet = false,
    this.citedKeys,
    this.subtitle,
    super.key,
  });

  final List<ArtifactSourceEntry> sources;
  final String? focusedSourceKey;
  final ValueChanged<String> onToggleFocus;
  final ValueChanged<ArtifactSourceEntry> onOpenSource;
  final VoidCallback onClose;
  final bool isSheet;

  /// Optional set of citation keys (`T1`, `P2`, `W1`, ...) actually referenced
  /// in the rendered answer. When non-empty and a subset of [sources], cited
  /// sources are surfaced first and the remaining scanned sources are placed in
  /// a collapsible secondary section so 50–100+ source sessions stay scannable.
  final Set<String>? citedKeys;
  final String? subtitle;

  @override
  State<IntelligenceSourcesDrawer> createState() =>
      _IntelligenceSourcesDrawerState();
}

class _IntelligenceSourcesDrawerState extends State<IntelligenceSourcesDrawer> {
  final TextEditingController _filterCtrl = TextEditingController();
  bool _showUncited = false;

  @override
  void dispose() {
    _filterCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final sources = widget.sources;
    final query = _filterCtrl.text.trim().toLowerCase();
    final filtered = query.isEmpty
        ? sources
        : sources
              .where(
                (s) =>
                    s.key.toLowerCase().contains(query) ||
                    s.title.toLowerCase().contains(query) ||
                    s.excerpt.toLowerCase().contains(query) ||
                    s.meta.toLowerCase().contains(query),
              )
              .toList();

    final citedSet = widget.citedKeys;
    final splitByCited =
        query.isEmpty &&
        citedSet != null &&
        citedSet.isNotEmpty &&
        sources.any((s) => citedSet.contains(s.key)) &&
        sources.any((s) => !citedSet.contains(s.key));

    final citedSources = splitByCited
        ? filtered.where((s) => citedSet.contains(s.key)).toList()
        : const <ArtifactSourceEntry>[];
    final uncitedSources = splitByCited
        ? filtered.where((s) => !citedSet.contains(s.key)).toList()
        : const <ArtifactSourceEntry>[];

    final userRead = filtered
        .where((s) => s.origin == ArtifactSourceOrigin.userRead)
        .toList();
    final discovered = filtered
        .where((s) => s.origin == ArtifactSourceOrigin.agentDiscovered)
        .toList();
    final web = filtered
        .where((s) => s.origin == ArtifactSourceOrigin.web)
        .toList();

    Color accentForOrigin(ArtifactSourceOrigin origin) => switch (origin) {
      ArtifactSourceOrigin.userRead => tokens.accentPrimary,
      ArtifactSourceOrigin.agentDiscovered => tokens.accentAi,
      ArtifactSourceOrigin.web => tokens.semanticPositive,
    };

    final showFilterBox = sources.length >= 10;
    final filterBox = showFilterBox
        ? Padding(
            padding: EdgeInsets.fromLTRB(
              widget.isSheet ? 0 : 12,
              widget.isSheet ? 0 : 8,
              widget.isSheet ? 0 : 12,
              6,
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
              decoration: BoxDecoration(
                color: tokens.bgSubtle,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                border: Border.all(color: tokens.borderSubtle),
              ),
              child: Row(
                children: <Widget>[
                  Icon(FLucideIcons.search, size: 13, color: tokens.inkMuted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      key: const Key('sources_drawer_filter_input'),
                      controller: _filterCtrl,
                      onChanged: (_) => setState(() {}),
                      style: type.uiLabel.copyWith(fontSize: 12),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(vertical: 6),
                        hintText: '筛选来源标题或编号（如 T14）…',
                        hintStyle: type.uiLabel.copyWith(
                          fontSize: 11.5,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                  ),
                  if (query.isNotEmpty)
                    InkWell(
                      onTap: () {
                        _filterCtrl.clear();
                        setState(() {});
                      },
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rPill,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Icon(
                          FLucideIcons.x,
                          size: 13,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          )
        : null;

    final Widget listBody;
    if (sources.isEmpty) {
      listBody = Padding(
        padding: const EdgeInsets.all(20),
        child: Text(
          '当前档案尚未收录引用来源。运行增量更新或发起追问后，所有溯源原帖与外链将在此集中归档。',
          style: type.quoteBody.copyWith(color: tokens.inkMuted),
        ),
      );
    } else if (filtered.isEmpty) {
      listBody = Padding(
        padding: const EdgeInsets.all(20),
        child: Text(
          '未找到匹配「${_filterCtrl.text.trim()}」的来源',
          style: type.quoteBody.copyWith(color: tokens.inkMuted),
        ),
      );
    } else {
      listBody = ListView(
        padding: EdgeInsets.fromLTRB(
          widget.isSheet ? 0 : 12,
          6,
          widget.isSheet ? 0 : 12,
          18,
        ),
        shrinkWrap: widget.isSheet,
        children: <Widget>[
          if (splitByCited) ...<Widget>[
            _SourceGroupSection(
              label: '正文已引用',
              accent: tokens.accentAi,
              items: citedSources,
              focusedSourceKey: widget.focusedSourceKey,
              onToggleFocus: widget.onToggleFocus,
              onOpenSource: widget.onOpenSource,
              accentResolver: (s) => accentForOrigin(s.origin),
            ),
            if (uncitedSources.isNotEmpty) ...<Widget>[
              InkWell(
                key: const Key('sources_drawer_toggle_uncited_btn'),
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                onTap: () => setState(() => _showUncited = !_showUncited),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: tokens.bgSubtle,
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                    border: Border.all(color: tokens.borderSubtle),
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          '检索过程收录 · ${uncitedSources.length} 条',
                          style: type.metaMono.copyWith(
                            fontSize: 11,
                            color: tokens.inkSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        _showUncited ? '收起' : '展开',
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          color: tokens.inkMuted,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        _showUncited
                            ? FLucideIcons.chevronUp
                            : FLucideIcons.chevronDown,
                        size: 13,
                        color: tokens.inkMuted,
                      ),
                    ],
                  ),
                ),
              ),
              if (_showUncited)
                for (final src in uncitedSources)
                  _SourceCard(
                    source: src,
                    accent: accentForOrigin(src.origin),
                    focused: widget.focusedSourceKey == src.key,
                    onTap: () => widget.onToggleFocus(src.key),
                    onOpen: () => widget.onOpenSource(src),
                  ),
            ],
          ] else ...<Widget>[
            if (userRead.isNotEmpty)
              _SourceGroupSection(
                label: '你已读过的原帖',
                accent: tokens.accentPrimary,
                items: userRead,
                focusedSourceKey: widget.focusedSourceKey,
                onToggleFocus: widget.onToggleFocus,
                onOpenSource: widget.onOpenSource,
              ),
            if (discovered.isNotEmpty)
              _SourceGroupSection(
                label: 'AI 自主翻读与新发现',
                accent: tokens.accentAi,
                items: discovered,
                focusedSourceKey: widget.focusedSourceKey,
                onToggleFocus: widget.onToggleFocus,
                onOpenSource: widget.onOpenSource,
              ),
            if (web.isNotEmpty)
              _SourceGroupSection(
                label: '联网核实来源',
                accent: tokens.semanticPositive,
                items: web,
                focusedSourceKey: widget.focusedSourceKey,
                onToggleFocus: widget.onToggleFocus,
                onOpenSource: widget.onOpenSource,
              ),
          ],
        ],
      );
    }

    final resolvedSubtitle =
        widget.subtitle ??
        (widget.isSheet ? '轻点任意来源可双向高亮正文对应条目' : '点选来源双向聚焦正文');

    if (widget.isSheet) {
      final maxSheetBodyH = (MediaQuery.sizeOf(context).height * 0.68).clamp(
        220.0,
        560.0,
      );
      return EditorialSheetContainer(
        title: '来源索引（${sources.length}）',
        subtitle: resolvedSubtitle,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxSheetBodyH),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                ?filterBox,
                Flexible(child: listBody),
              ],
            ),
          ),
        ),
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
                        resolvedSubtitle,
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
                  onPressed: widget.onClose,
                  icon: Icon(FLucideIcons.x, size: 15, color: tokens.inkMuted),
                ),
              ],
            ),
          ),
          ?filterBox,
          Expanded(child: listBody),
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
    this.accentResolver,
  });

  final String label;
  final Color accent;
  final List<ArtifactSourceEntry> items;
  final String? focusedSourceKey;
  final ValueChanged<String> onToggleFocus;
  final ValueChanged<ArtifactSourceEntry> onOpenSource;
  final Color Function(ArtifactSourceEntry src)? accentResolver;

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
              accent: accentResolver?.call(src) ?? accent,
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

/// Two-row auto-growing editorial composer dock dedicated exclusively to
/// Daily Chronicle follow-up Q&A, with a subtle context footer and a link to
/// global AI Search, plus the unified M1 reasoning-effort split send button.
class IntelligenceComposerDock extends StatefulWidget {
  const IntelligenceComposerDock({
    required this.controller,
    required this.focusNode,
    required this.reasoningEffort,
    required this.onReasoningEffortChanged,
    required this.isRunning,
    required this.onSubmit,
    required this.onStop,
    this.contextLabel = '✦ 追问本期日报',
    this.onOpenAiSearch,
    this.isEffortLocalOverride = false,
    this.suggestedFollowups = const <String>[],
    this.onTapFollowup,
    this.canAskCurrent = true,
    this.reserveMobileNavClearance = false,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final LlmReasoningEffort reasoningEffort;
  final ValueChanged<LlmReasoningEffort> onReasoningEffortChanged;
  final bool isEffortLocalOverride;
  final bool isRunning;
  final VoidCallback onSubmit;
  final VoidCallback onStop;
  final String contextLabel;
  final VoidCallback? onOpenAiSearch;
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
    final canSend = hasText && widget.canAskCurrent;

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
                          if (!widget.isRunning && canSend) {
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
                          hintText: widget.canAskCurrent
                              ? '围绕本期日报继续追问原帖细节或反方观点…'
                              : '生成本期日报后可在此追问细节，或去 AI 搜索查全站…',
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
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: <Widget>[
                              Text(
                                widget.contextLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.metaMono.copyWith(
                                  fontSize: 11,
                                  color: widget.canAskCurrent
                                      ? tokens.inkSecondary
                                      : tokens.inkMuted,
                                ),
                              ),
                              if (widget.onOpenAiSearch != null)
                                InkWell(
                                  key: const Key('composer_goto_ai_search_btn'),
                                  onTap: widget.onOpenAiSearch,
                                  borderRadius: BorderRadius.circular(
                                    DejavuThemeTokens.rXs,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 3,
                                      vertical: 1,
                                    ),
                                    child: Text(
                                      '查全站？去 AI 搜索 ↗',
                                      style: type.metaMono.copyWith(
                                        fontSize: 11,
                                        color: tokens.accentAi,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        AiEffortSplitSendButton(
                          selected: widget.reasoningEffort,
                          isLocalOverride: widget.isEffortLocalOverride,
                          onEffortChanged: widget.onReasoningEffortChanged,
                          canSend: canSend,
                          generating: widget.isRunning,
                          effortKey: const Key('hub_composer_effort_selector'),
                          sendKey: const Key('composer_send_btn'),
                          stopKey: const Key('composer_stop_btn'),
                          onSend: widget.onSubmit,
                          onStop: widget.onStop,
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
