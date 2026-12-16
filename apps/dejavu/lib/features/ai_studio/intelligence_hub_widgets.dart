import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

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

/// Docked evidence strip pinned directly above the bottom composer dock when
/// clicking any inline citation chip `[¶ T#]` / `[#n]` / `[↗ domain]`.
class DockedEvidenceBar extends StatelessWidget {
  const DockedEvidenceBar({
    required this.citation,
    this.excerptOverride,
    required this.onClose,
    super.key,
  });

  final EditorialCitationData citation;

  /// An empty override suppresses the topic excerpt on an unverified floor.
  final String? excerptOverride;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final (fg, soft, border) = resolveCitationColors(tokens, citation.voice);
    final excerpt = (excerptOverride ?? citation.excerpt).trim();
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
              LayoutBuilder(
                builder: (context, constraints) {
                  final kicker = Container(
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
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.metaMono.copyWith(
                        fontSize: 10.5,
                        color: fg,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  );
                  final title = Expanded(
                    child: Text(
                      citation.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.uiLabel.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  );
                  final action = citation.onPrimaryAction == null
                      ? null
                      : EditorialButton(
                          label: primaryLabel,
                          compact: true,
                          variant:
                              citation.voice == EditorialCitationVoice.thread
                              ? EditorialButtonVariant.primary
                              : EditorialButtonVariant.ai,
                          onPressed: citation.onPrimaryAction,
                        );
                  final close = IconButton(
                    key: const Key('docked_evidence_close_btn'),
                    tooltip: '关闭证据坞',
                    visualDensity: VisualDensity.compact,
                    onPressed: onClose,
                    icon: Icon(
                      FLucideIcons.x,
                      size: 15,
                      color: tokens.inkMuted,
                    ),
                  );
                  final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
                  if (constraints.maxWidth < 410 * scale) {
                    return Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: kicker,
                              ),
                            ),
                            close,
                          ],
                        ),
                        Row(
                          children: [
                            title,
                            if (action != null) ...[
                              const SizedBox(width: 8),
                              action,
                            ],
                          ],
                        ),
                      ],
                    );
                  }
                  return Row(
                    children: [
                      kicker,
                      const SizedBox(width: 8),
                      title,
                      ?action,
                      const SizedBox(width: 4),
                      close,
                    ],
                  );
                },
              ),
              if (excerpt.isNotEmpty) ...<Widget>[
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
                      excerpt,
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
