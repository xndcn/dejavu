import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

/// Top-right fixed search anchor icon button used consistently across all top
/// bars (Feed, Intelligence Hub, Settings/Me, Reader, Collections, Footprint).
class EditorialSearchAnchorButton extends StatelessWidget {
  const EditorialSearchAnchorButton({
    required this.onPressed,
    this.active = false,
    this.hasActiveQuery = false,
    this.tooltip = '搜索',
    this.semanticsLabel,
    this.buttonKey,
    super.key,
  });

  final VoidCallback onPressed;
  final bool active;
  final bool hasActiveQuery;
  final String tooltip;
  final String? semanticsLabel;
  final Key? buttonKey;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final highlighted = active || hasActiveQuery;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: semanticsLabel ?? tooltip,
        child: Material(
          color: highlighted ? tokens.accentPrimarySoft : tokens.bgSubtle,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          child: InkWell(
            key: buttonKey,
            onTap: () {
              HapticFeedback.selectionClick();
              onPressed();
            },
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                    border: Border.all(
                      color: highlighted
                          ? tokens.accentPrimaryBorder
                          : tokens.borderSubtle,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    FLucideIcons.search,
                    size: 15,
                    color: highlighted
                        ? tokens.accentPrimary
                        : tokens.inkPrimary,
                  ),
                ),
                if (!active && hasActiveQuery)
                  Positioned(
                    top: -2,
                    right: -2,
                    child: Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: tokens.accentPrimary,
                        shape: BoxShape.circle,
                        border: Border.all(color: tokens.bgSurface, width: 1.2),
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

/// Shared on-demand contextual find / filter bar used identically across
/// ThreadReaderPane ("本帖"), CollectionsPage ("收藏/笔记"), and
/// FootprintPage ("足迹/草稿").
///
/// Features:
/// - Compact scope badge + dense input + clear button
/// - Optional prev/next match steppers (for ThreadReaderPane)
/// - Optional trailing "全站搜 ↗" promotion CTA carrying the current query into
///   the global dual-track search sheet
/// - Optional collapsed reminder strip when hidden with an active filter query
class EditorialContextualFindBar extends StatelessWidget {
  const EditorialContextualFindBar({
    required this.scopeLabel,
    required this.controller,
    required this.focusNode,
    required this.query,
    required this.hintText,
    required this.onChanged,
    required this.onClear,
    required this.onClose,
    this.statusText,
    this.secondaryNotice,
    this.onPreviousMatch,
    this.onNextMatch,
    this.onPromoteToGlobalSearch,
    this.onSubmitted,
    this.fieldKey,
    this.clearKey,
    this.closeKey,
    this.promoteKey,
    super.key,
  });

  final String scopeLabel;
  final TextEditingController controller;
  final FocusNode focusNode;
  final String query;
  final String hintText;
  final String? statusText;
  final String? secondaryNotice;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final VoidCallback onClose;
  final VoidCallback? onPreviousMatch;
  final VoidCallback? onNextMatch;
  final VoidCallback? onPromoteToGlobalSearch;
  final ValueChanged<String>? onSubmitted;
  final Key? fieldKey;
  final Key? clearKey;
  final Key? closeKey;
  final Key? promoteKey;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final hasSteppers = onPreviousMatch != null && onNextMatch != null;
    final hasQuery = query.trim().isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(bottom: BorderSide(color: tokens.borderStrong)),
      ),
      padding: const EdgeInsets.fromLTRB(10, 7, 8, 7),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(12) / 12.0;
          final compactRow = constraints.maxWidth / scale < 340;
          final showInlineScopeTag = constraints.maxWidth / scale >= 280;

          Widget buildPromoteButton() {
            return Tooltip(
              message: '携带当前词前往全站统一搜索',
              child: Material(
                color: tokens.accentPrimarySoft,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
                child: InkWell(
                  key: promoteKey,
                  onTap: onPromoteToGlobalSearch,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rPill,
                      ),
                      border: Border.all(color: tokens.accentPrimaryBorder),
                    ),
                    child: Text(
                      '全站搜 ↗',
                      style: type.uiLabel.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: tokens.accentPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 34),
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      decoration: BoxDecoration(
                        color: tokens.bgSubtle,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rSm,
                        ),
                        border: Border.all(color: tokens.borderStrong),
                      ),
                      child: Row(
                        children: <Widget>[
                          if (showInlineScopeTag) ...<Widget>[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5.5,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.accentPrimarySoft,
                                borderRadius: BorderRadius.circular(
                                  DejavuThemeTokens.rXs,
                                ),
                                border: Border.all(
                                  color: tokens.accentPrimaryBorder,
                                ),
                              ),
                              child: Text(
                                scopeLabel,
                                style: type.metaMono.copyWith(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.accentPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          Expanded(
                            child: CallbackShortcuts(
                              bindings: <ShortcutActivator, VoidCallback>{
                                const SingleActivator(
                                  LogicalKeyboardKey.enter,
                                  shift: true,
                                ): ?onPreviousMatch,
                              },
                              child: TextField(
                                key: fieldKey,
                                controller: controller,
                                focusNode: focusNode,
                                onChanged: onChanged,
                                onSubmitted: onSubmitted,
                                textInputAction: TextInputAction.search,
                                style: type.uiLabel.copyWith(
                                  fontSize: 13,
                                  color: tokens.inkPrimary,
                                ),
                                decoration: InputDecoration(
                                  isDense: true,
                                  hintText: hintText,
                                  hintStyle: type.uiLabel.copyWith(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w400,
                                    color: tokens.inkMuted,
                                  ),
                                  border: InputBorder.none,
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 7,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (hasQuery)
                            InkWell(
                              key: clearKey,
                              onTap: onClear,
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rPill,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(4),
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
                  ),
                  if (!compactRow &&
                      statusText != null &&
                      statusText!.isNotEmpty) ...<Widget>[
                    const SizedBox(width: 6),
                    Text(
                      statusText!,
                      style: type.metaMono.copyWith(
                        fontSize: 11,
                        color: tokens.inkMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  if (!compactRow && hasSteppers) ...<Widget>[
                    const SizedBox(width: 2),
                    IconButton(
                      tooltip: '上一处 (Shift+Enter)',
                      onPressed: onPreviousMatch,
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(
                        width: 28,
                        height: 28,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        FLucideIcons.chevronUp,
                        size: 15,
                        color: tokens.inkSecondary,
                      ),
                    ),
                    IconButton(
                      tooltip: '下一处 (Enter)',
                      onPressed: onNextMatch,
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(
                        width: 28,
                        height: 28,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        FLucideIcons.chevronDown,
                        size: 15,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ],
                  if (!compactRow &&
                      onPromoteToGlobalSearch != null) ...<Widget>[
                    const SizedBox(width: 4),
                    buildPromoteButton(),
                  ],
                  const SizedBox(width: 2),
                  IconButton(
                    key: closeKey,
                    tooltip: '收起查找条 (Esc)',
                    onPressed: onClose,
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints.tightFor(
                      width: 28,
                      height: 28,
                    ),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      FLucideIcons.x,
                      size: 14,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ],
              ),
              if (compactRow &&
                  ((statusText != null && statusText!.isNotEmpty) ||
                      hasSteppers ||
                      onPromoteToGlobalSearch != null)) ...<Widget>[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    if (!showInlineScopeTag)
                      Text(
                        scopeLabel,
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: tokens.accentPrimary,
                        ),
                      ),
                    if (statusText != null && statusText!.isNotEmpty)
                      Text(
                        statusText!,
                        style: type.metaMono.copyWith(
                          fontSize: 11,
                          color: tokens.inkMuted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    if (hasSteppers) ...<Widget>[
                      IconButton(
                        tooltip: '上一处 (Shift+Enter)',
                        onPressed: onPreviousMatch,
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints.tightFor(
                          width: 28,
                          height: 28,
                        ),
                        padding: EdgeInsets.zero,
                        icon: Icon(
                          FLucideIcons.chevronUp,
                          size: 15,
                          color: tokens.inkSecondary,
                        ),
                      ),
                      IconButton(
                        tooltip: '下一处 (Enter)',
                        onPressed: onNextMatch,
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints.tightFor(
                          width: 28,
                          height: 28,
                        ),
                        padding: EdgeInsets.zero,
                        icon: Icon(
                          FLucideIcons.chevronDown,
                          size: 15,
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ],
                    if (onPromoteToGlobalSearch != null) buildPromoteButton(),
                  ],
                ),
              ],
              if (secondaryNotice != null &&
                  secondaryNotice!.isNotEmpty) ...<Widget>[
                const SizedBox(height: 5),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Text(
                    secondaryNotice!,
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: tokens.inkMuted,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Compact reminder strip displayed below the top bar when a contextual find
/// bar is collapsed while an active filter query is still narrowing the list.
class EditorialActiveFilterReminderStrip extends StatelessWidget {
  const EditorialActiveFilterReminderStrip({
    required this.scopeLabel,
    required this.query,
    required this.resultSummary,
    required this.onEdit,
    required this.onClear,
    this.onPromoteToGlobalSearch,
    super.key,
  });

  final String scopeLabel;
  final String query;
  final String resultSummary;
  final VoidCallback onEdit;
  final VoidCallback onClear;
  final VoidCallback? onPromoteToGlobalSearch;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: tokens.accentPrimarySoft,
        border: Border(bottom: BorderSide(color: tokens.accentPrimaryBorder)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: GestureDetector(
              onTap: onEdit,
              behavior: HitTestBehavior.opaque,
              child: Text(
                '已筛选$scopeLabel：「$query」· $resultSummary',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.uiLabel.copyWith(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.accentPrimary,
                ),
              ),
            ),
          ),
          if (onPromoteToGlobalSearch != null) ...<Widget>[
            const SizedBox(width: 6),
            InkWell(
              onTap: onPromoteToGlobalSearch,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Text(
                  '全站搜 ↗',
                  style: type.uiLabel.copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: tokens.accentPrimary,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(width: 4),
          InkWell(
            onTap: onEdit,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text(
                '编辑',
                style: type.uiLabel.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: tokens.accentPrimary,
                ),
              ),
            ),
          ),
          InkWell(
            onTap: onClear,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text(
                '清除',
                style: type.uiLabel.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: tokens.inkSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Builds a highlighted [TextSpan] coloring every case-insensitive match of
/// [query] terms in `accentPrimary` (or `accentAi` when [isAiChannel] is true).
/// Show it in an [EditorialRuledText].
TextSpan buildHighlightedSearchSpan(
  String text,
  String query, {
  required TextStyle baseStyle,
  required DejavuThemeTokens tokens,
  bool isAiChannel = false,
}) {
  final terms = query
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();
  if (terms.isEmpty || text.isEmpty) {
    return TextSpan(text: text, style: baseStyle);
  }
  final lower = text.toLowerCase();
  final spans = <TextSpan>[];
  final hlColor = isAiChannel ? tokens.accentAi : tokens.accentPrimary;
  final hlBg = isAiChannel ? tokens.accentAiSoft : tokens.accentPrimarySoft;
  final hlStyle = baseStyle.copyWith(
    color: hlColor,
    fontWeight: FontWeight.w700,
  );

  var cursor = 0;
  while (cursor < text.length) {
    var bestIdx = -1;
    var bestLen = 0;
    for (final term in terms) {
      final idx = lower.indexOf(term, cursor);
      if (idx != -1 &&
          (bestIdx == -1 ||
              idx < bestIdx ||
              (idx == bestIdx && term.length > bestLen))) {
        bestIdx = idx;
        bestLen = term.length;
      }
    }
    if (bestIdx == -1 || bestLen == 0) {
      spans.add(TextSpan(text: text.substring(cursor), style: baseStyle));
      break;
    }
    if (bestIdx > cursor) {
      spans.add(
        TextSpan(text: text.substring(cursor, bestIdx), style: baseStyle),
      );
    }
    spans.add(
      RuledTextSpan(
        text: text.substring(bestIdx, bestIdx + bestLen),
        style: hlStyle,
        rule: EditorialTextRule(wash: hlBg),
      ),
    );
    cursor = bestIdx + bestLen;
  }
  return TextSpan(children: spans, style: baseStyle);
}
