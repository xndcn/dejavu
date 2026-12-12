import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

/// Shared compact search bar used across Collections ("收藏") and Reading
/// Footprint ("阅读足迹") so both archive workspaces speak the exact same visual
/// language.
class EditorialArchiveSearchBar extends StatelessWidget {
  const EditorialArchiveSearchBar({
    required this.controller,
    required this.query,
    required this.hintText,
    required this.onChanged,
    required this.onClear,
    this.focusNode,
    this.fieldKey,
    this.clearKey,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String query;
  final String hintText;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final Key? fieldKey;
  final Key? clearKey;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Container(
      color: tokens.bgSurface,
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: TextField(
        key: fieldKey,
        controller: controller,
        focusNode: focusNode,
        onChanged: onChanged,
        style: type.uiLabel.copyWith(fontSize: 13.5, color: tokens.inkPrimary),
        decoration: InputDecoration(
          isDense: true,
          hintText: hintText,
          hintStyle: type.uiLabel.copyWith(
            fontSize: 12.5,
            fontWeight: FontWeight.w400,
            color: tokens.inkMuted,
          ),
          prefixIcon: Icon(
            FLucideIcons.search,
            size: 15,
            color: tokens.inkMuted,
          ),
          suffixIcon: query.isNotEmpty
              ? IconButton(
                  key: clearKey,
                  tooltip: '清空搜索',
                  onPressed: onClear,
                  icon: Icon(FLucideIcons.x, size: 14, color: tokens.inkMuted),
                  visualDensity: VisualDensity.compact,
                )
              : null,
          filled: true,
          fillColor: tokens.bgSubtle,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 8,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            borderSide: BorderSide(color: tokens.borderSubtle),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            borderSide: BorderSide(color: tokens.borderSubtle),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            borderSide: BorderSide(color: tokens.borderStrong),
          ),
        ),
      ),
    );
  }
}

/// Shared compact dropdown trigger pill for archive toolbars (e.g. `全部筛选 ▾`).
class EditorialToolbarDropdownButton extends StatelessWidget {
  const EditorialToolbarDropdownButton({
    super.key,
    required this.anchorKey,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final GlobalKey anchorKey;
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: anchorKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
          decoration: BoxDecoration(
            color: active ? tokens.accentPrimarySoft : tokens.bgSurface,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
            border: Border.all(
              color: active ? tokens.accentPrimaryBorder : tokens.borderSubtle,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                icon,
                size: 12,
                color: active ? tokens.accentPrimary : tokens.inkSecondary,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 140),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.uiLabel.copyWith(
                      fontSize: 12,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      color: active
                          ? tokens.accentPrimary
                          : tokens.inkSecondary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 3),
              Icon(
                FLucideIcons.chevronDown,
                size: 12,
                color: active ? tokens.accentPrimary : tokens.inkMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shared compact two-option segmented toggle styled identically to the
/// Notes tab `归册 | 时间` control, reused for Favorites (`收藏序 | 末回序`)
/// and Footprint (`最近读 | 末回序`).
class EditorialDualSegmentToggle<T> extends StatelessWidget {
  const EditorialDualSegmentToggle({
    super.key,
    required this.value,
    required this.firstValue,
    required this.firstLabel,
    required this.firstKey,
    required this.secondValue,
    required this.secondLabel,
    required this.secondKey,
    required this.onChanged,
  });

  final T value;
  final T firstValue;
  final String firstLabel;
  final Key firstKey;
  final T secondValue;
  final String secondLabel;
  final Key secondKey;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    Widget item(T target, String label, Key key) {
      final active = value == target;
      return Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: key,
          onTap: () => onChanged(target),
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4.5),
            decoration: BoxDecoration(
              color: active ? tokens.bgSurface : Colors.transparent,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
            ),
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: type.uiLabel.copyWith(
                fontSize: 11.5,
                fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                color: active ? tokens.inkPrimary : tokens.inkMuted,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: tokens.bgSubtle,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          item(firstValue, firstLabel, firstKey),
          item(secondValue, secondLabel, secondKey),
        ],
      ),
    );
  }
}

/// Shared filter menu body (status options + populated source boards with
/// monospace counts + reset button) used by Favorites, Notes, and Footprint.
class EditorialArchiveFilterMenuBody extends StatelessWidget {
  const EditorialArchiveFilterMenuBody({
    super.key,
    required this.sectionTitle,
    required this.statusOptions,
    required this.boardCounts,
    required this.selectedBoardId,
    required this.onSelectBoard,
    required this.hasActiveFilters,
    required this.onReset,
    this.isBoardHidden,
    this.resetButtonKey = const Key('collections_filter_reset_btn'),
    this.allBoardsKey = const Key('collections_filter_board_all'),
    this.boardKeyPrefix = 'collections_filter_board_',
  });
  final String sectionTitle;
  final List<({Key key, String label, bool selected, VoidCallback onTap})>
  statusOptions;
  final List<BoardCollectionCount> boardCounts;
  final String? selectedBoardId;
  final ValueChanged<String?> onSelectBoard;
  final bool hasActiveFilters;
  final VoidCallback onReset;
  final bool Function(String boardId)? isBoardHidden;
  final Key resetButtonKey;
  final Key allBoardsKey;
  final String boardKeyPrefix;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    Widget buildRadioRow({
      Key? key,
      required String label,
      String? secondaryTag,
      String? trailingCount,
      required bool selected,
      required VoidCallback onTap,
    }) {
      return InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6.5),
          decoration: BoxDecoration(
            color: selected ? tokens.accentPrimarySoft : Colors.transparent,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.uiLabel.copyWith(
                          fontSize: 12.5,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: selected
                              ? tokens.accentPrimary
                              : tokens.inkPrimary,
                        ),
                      ),
                    ),
                    if (secondaryTag != null) ...<Widget>[
                      const SizedBox(width: 6),
                      Text(
                        secondaryTag,
                        style: type.metaMono.copyWith(
                          fontSize: 10,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailingCount != null) ...<Widget>[
                const SizedBox(width: 8),
                Text(
                  trailingCount,
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    color: selected ? tokens.accentPrimary : tokens.inkMuted,
                  ),
                ),
              ],
              if (selected) ...<Widget>[
                const SizedBox(width: 6),
                Icon(
                  FLucideIcons.check,
                  size: 13.5,
                  color: tokens.accentPrimary,
                ),
              ],
            ],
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
              child: Text(
                sectionTitle,
                style: type.microCaps.copyWith(
                  fontSize: 10.5,
                  color: tokens.inkMuted,
                ),
              ),
            ),
            TextButton(
              key: resetButtonKey,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                minimumSize: const Size(0, 24),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: hasActiveFilters ? onReset : null,
              child: Text(
                '重置',
                style: type.uiLabel.copyWith(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: hasActiveFilters
                      ? tokens.accentPrimary
                      : tokens.inkMuted.withValues(alpha: 0.45),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        for (final opt in statusOptions)
          buildRadioRow(
            key: opt.key,
            label: opt.label,
            selected: opt.selected,
            onTap: opt.onTap,
          ),
        if (boardCounts.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Divider(height: 1, color: tokens.borderSubtle),
          const SizedBox(height: 8),
          Text(
            '来源版块',
            style: type.microCaps.copyWith(
              fontSize: 10.5,
              color: tokens.inkMuted,
            ),
          ),
          const SizedBox(height: 4),
          buildRadioRow(
            key: allBoardsKey,
            label: '全部版块',
            selected: selectedBoardId == null,
            onTap: () => onSelectBoard(null),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 200),
            child: ListView(
              shrinkWrap: true,
              children: <Widget>[
                for (final b in boardCounts)
                  buildRadioRow(
                    key: ValueKey<String>('$boardKeyPrefix${b.boardId}'),
                    label: b.boardName,
                    secondaryTag: (isBoardHidden?.call(b.boardId) ?? false)
                        ? '已隐藏'
                        : null,
                    trailingCount: '${b.count}',
                    selected: selectedBoardId == b.boardId,
                    onTap: () => onSelectBoard(
                      selectedBoardId == b.boardId ? null : b.boardId,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
