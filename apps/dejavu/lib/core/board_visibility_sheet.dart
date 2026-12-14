import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

import 'providers.dart';

/// Shared board visibility & ordering manager used by:
/// - Feed Tier 1 right-hand popover (desktop) / bottom sheet (mobile)
/// - Command Palette ("管理可见版块与默认首版")
/// - Settings → 外观与阅读排印 → 行为、微图与扩展 ("版块显示与顺序")
///
/// Desktop anchored popovers register in the active popover slot so global
/// `Esc` closes the popover first and single-key shortcuts stay silent while
/// the popover is open.
abstract final class BoardVisibilityManager {
  static VoidCallback? _activeDismiss;

  static bool get hasActivePopover => _activeDismiss != null;

  static void registerActivePopover(VoidCallback? dismiss) {
    _activeDismiss = dismiss;
  }

  static void clearActivePopover(VoidCallback? target) {
    if (target == null || identical(_activeDismiss, target)) {
      _activeDismiss = null;
    }
  }

  static bool dismissActivePopover() {
    final dismiss = _activeDismiss;
    if (dismiss == null) return false;
    _activeDismiss = null;
    dismiss();
    return true;
  }

  /// Opens the adaptive board visibility manager:
  /// - Desktop (`isWide` and [anchorRect] provided): anchored 320px popover
  ///   with transparent barrier, dark 1px top highlight / light paper shadow,
  ///   and global `Esc` registry hook.
  /// - Mobile or unanchored calls (e.g. Command Palette): `showEditorialAdaptiveSheet`
  ///   wrapped in `EditorialSheetContainer`.
  static Future<void> open(
    BuildContext context, {
    Rect? anchorRect,
    EditorialPopoverHorizontalAlign align =
        EditorialPopoverHorizontalAlign.right,
  }) async {
    final profile = DejavuLayoutProfile.of(context);
    final isWide =
        profile.usesMasterDetail && !profile.prefersFullscreenCompactModals;
    if (isWide && anchorRect != null) {
      dismissActivePopover();
      VoidCallback? registeredClose;
      await showEditorialAnchoredPopover<void>(
        context: context,
        anchorRect: anchorRect,
        width: 320,
        margin: 12,
        gap: 6,
        align: align,
        barrierLabel: '关闭版块显示与顺序',
        surfaceKey: const Key('board_visibility_popover'),
        padding: const EdgeInsets.all(14),
        builder: (popCtx, close) {
          registeredClose = close;
          _activeDismiss = close;
          return const _BoardVisibilityPopoverBody();
        },
      ).whenComplete(() {
        clearActivePopover(registeredClose);
      });
      return;
    }

    await showEditorialAdaptiveSheet<void>(
      context: context,
      builder: (sheetCtx, _) => const EditorialSheetContainer(
        title: '版块显示与顺序',
        padding: EdgeInsets.fromLTRB(16, 4, 16, 18),
        child: SingleChildScrollView(
          child: BoardVisibilityPanel(compact: false),
        ),
      ),
    );
  }
}

class _BoardVisibilityPopoverBody extends StatelessWidget {
  const _BoardVisibilityPopoverBody();

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(
              FLucideIcons.slidersHorizontal,
              size: 14,
              color: tokens.accentPrimary,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                '版块显示与顺序',
                style: type.uiLabel.copyWith(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.inkPrimary,
                ),
              ),
            ),
            Tooltip(
              message: '关闭 (Esc)',
              child: InkWell(
                key: const Key('board_visibility_popover_close'),
                onTap: BoardVisibilityManager.dismissActivePopover,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(FLucideIcons.x, size: 14, color: tokens.inkMuted),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const BoardVisibilityPanel(compact: true),
      ],
    );
  }
}

/// Reusable board visibility & ordering panel mounted inside the popover,
/// mobile bottom sheet, and Settings → 行为、微图与扩展.
class BoardVisibilityPanel extends ConsumerStatefulWidget {
  const BoardVisibilityPanel({this.compact = false, super.key});

  final bool compact;

  @override
  ConsumerState<BoardVisibilityPanel> createState() =>
      _BoardVisibilityPanelState();
}

class _BoardVisibilityPanelState extends ConsumerState<BoardVisibilityPanel> {
  String? _minOneNotice;
  Timer? _noticeTimer;

  @override
  void dispose() {
    _noticeTimer?.cancel();
    super.dispose();
  }

  void _showMinOneHint() {
    unawaited(HapticFeedback.heavyImpact());
    _noticeTimer?.cancel();
    setState(() => _minOneNotice = '至少保留一个可见版块');
    _noticeTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _minOneNotice = null);
    });
  }

  Future<void> _toggleBoard(
    String siteId,
    BoardCatalog catalog,
    Board board,
    bool nextEnabled,
  ) async {
    final ok = await ref
        .read(appSettingsProvider.notifier)
        .setBoardEnabled(siteId, board.id, nextEnabled, catalog);
    if (!ok) {
      _showMinOneHint();
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    if (_minOneNotice != null && mounted) {
      setState(() => _minOneNotice = null);
    }
  }

  Future<void> _moveEnabledBoard(
    String siteId,
    BoardCatalog catalog,
    List<String> enabledIds,
    int index,
    int delta,
  ) async {
    final target = index + delta;
    if (target < 0 || target >= enabledIds.length) return;
    final next = List<String>.of(enabledIds);
    final moved = next.removeAt(index);
    next.insert(target, moved);
    unawaited(HapticFeedback.selectionClick());
    await ref
        .read(appSettingsProvider.notifier)
        .reorderEnabledBoards(siteId, next, catalog);
  }

  String _boardSummary(BoardCatalog catalog, Board board) {
    final subs = catalog.children(board.id).map((b) => b.name).toList();
    if (subs.isNotEmpty) {
      final preview = subs.take(3).join(' · ');
      final more = subs.length > 3 ? ' 等 ${subs.length} 个子版' : '';
      return board.subtitle != null && board.subtitle!.isNotEmpty
          ? '${board.subtitle} · $preview$more'
          : '含子版：$preview$more';
    }
    return board.subtitle?.isNotEmpty == true
        ? board.subtitle!
        : '根版块 · fid=${board.id}';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final catalog = ref.watch(boardCatalogProvider);
    final siteId = catalog.siteId;
    final visibleBoards = ref.watch(visibleRootBoardsProvider);
    final visibleIds = <String>[for (final b in visibleBoards) b.id];
    final visibleSet = visibleIds.toSet();
    final hiddenBoards = <Board>[
      for (final b in catalog.roots)
        if (!visibleSet.contains(b.id)) b,
    ];
    final orderedAll = <Board>[...visibleBoards, ...hiddenBoards];
    final canDisable = visibleIds.length > 1;
    final canReorder = visibleIds.length >= 2;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '首位为冷启动默认首版 · 至少保留 1 个版块',
          style: type.metaMono.copyWith(fontSize: 11, color: tokens.inkMuted),
        ),
        if (_minOneNotice != null) ...<Widget>[
          const SizedBox(height: 8),
          Container(
            key: const Key('board_visibility_min_one_notice'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: tokens.semanticWarningSoft,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(color: tokens.semanticWarningBorder),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  FLucideIcons.info,
                  size: 13,
                  color: tokens.semanticWarning,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _minOneNotice!,
                    style: type.uiLabel.copyWith(
                      fontSize: 11.5,
                      color: tokens.semanticWarning,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),
        for (var i = 0; i < orderedAll.length; i++) ...<Widget>[
          if (i > 0) Divider(height: 1, color: tokens.borderSubtle),
          _BoardVisibilityRow(
            board: orderedAll[i],
            subtitle: _boardSummary(catalog, orderedAll[i]),
            enabled: visibleSet.contains(orderedAll[i].id),
            isPrimaryDefault:
                visibleIds.isNotEmpty && visibleIds.first == orderedAll[i].id,
            canDisable: canDisable,
            canMoveUp:
                canReorder &&
                visibleSet.contains(orderedAll[i].id) &&
                visibleIds.indexOf(orderedAll[i].id) > 0,
            canMoveDown:
                canReorder &&
                visibleSet.contains(orderedAll[i].id) &&
                visibleIds.indexOf(orderedAll[i].id) < visibleIds.length - 1,
            compact: widget.compact,
            onMoveUp: () => unawaited(
              _moveEnabledBoard(
                siteId,
                catalog,
                visibleIds,
                visibleIds.indexOf(orderedAll[i].id),
                -1,
              ),
            ),
            onMoveDown: () => unawaited(
              _moveEnabledBoard(
                siteId,
                catalog,
                visibleIds,
                visibleIds.indexOf(orderedAll[i].id),
                1,
              ),
            ),
            onToggle: (next) =>
                unawaited(_toggleBoard(siteId, catalog, orderedAll[i], next)),
            onBlockedDisableTap: _showMinOneHint,
          ),
        ],
        const SizedBox(height: 10),
        Text(
          '隐藏后将从报头、AI 日报同步与默认搜索中隐退；点到站内直达链接仍可安全速览。',
          style: type.metaMono.copyWith(
            fontSize: 10.5,
            height: 1.45,
            color: tokens.inkMuted,
          ),
        ),
      ],
    );
  }
}

class _BoardVisibilityRow extends StatelessWidget {
  const _BoardVisibilityRow({
    required this.board,
    required this.subtitle,
    required this.enabled,
    required this.isPrimaryDefault,
    required this.canDisable,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.compact,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onToggle,
    required this.onBlockedDisableTap,
  });

  final Board board;
  final String subtitle;
  final bool enabled;
  final bool isPrimaryDefault;
  final bool canDisable;
  final bool canMoveUp;
  final bool canMoveDown;
  final bool compact;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final ValueChanged<bool> onToggle;
  final VoidCallback onBlockedDisableTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final isLockedLast = enabled && !canDisable;

    Widget moveButton({
      required Key key,
      required IconData icon,
      required String tooltip,
      required bool active,
      required VoidCallback onTap,
    }) {
      return Tooltip(
        message: tooltip,
        child: InkWell(
          key: key,
          onTap: active ? onTap : null,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          child: SizedBox(
            width: compact ? 36 : 42,
            height: compact ? 36 : 42,
            child: Center(
              child: Icon(
                icon,
                size: 14,
                color: active
                    ? tokens.inkSecondary
                    : tokens.inkMuted.withValues(alpha: 0.35),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      key: ValueKey<String>('board_visibility_row_${board.id}'),
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      board.name,
                      style: type.uiLabel.copyWith(
                        fontSize: 13.5,
                        fontWeight: enabled ? FontWeight.w600 : FontWeight.w400,
                        color: enabled ? tokens.inkPrimary : tokens.inkMuted,
                      ),
                    ),
                    if (isPrimaryDefault)
                      Container(
                        key: ValueKey<String>(
                          'board_primary_badge_${board.id}',
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5.5,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.accentPrimarySoft,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rXs,
                          ),
                          border: Border.all(color: tokens.accentPrimaryBorder),
                        ),
                        child: Text(
                          '默认首版',
                          style: type.metaMono.copyWith(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: tokens.accentPrimary,
                          ),
                        ),
                      )
                    else if (!enabled)
                      Container(
                        key: ValueKey<String>('board_hidden_badge_${board.id}'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5.5,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.bgSubtle,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rXs,
                          ),
                          border: Border.all(color: tokens.borderSubtle),
                        ),
                        child: Text(
                          '已隐藏',
                          style: type.metaMono.copyWith(
                            fontSize: 10,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    color: enabled ? tokens.inkSecondary : tokens.inkMuted,
                  ),
                ),
              ],
            ),
          ),
          if (enabled && (canMoveUp || canMoveDown)) ...<Widget>[
            const SizedBox(width: 4),
            if (canMoveUp)
              moveButton(
                key: ValueKey<String>('board_move_up_${board.id}'),
                icon: FLucideIcons.arrowUp,
                tooltip: '上移（首位为默认首版）',
                active: true,
                onTap: onMoveUp,
              ),
            if (canMoveDown)
              moveButton(
                key: ValueKey<String>('board_move_down_${board.id}'),
                icon: FLucideIcons.arrowDown,
                tooltip: '下移',
                active: true,
                onTap: onMoveDown,
              ),
          ],
          const SizedBox(width: 6),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: isLockedLast ? onBlockedDisableTap : null,
            child: EditorialSwitch(
              key: ValueKey<String>('board_visibility_switch_${board.id}'),
              value: enabled,
              activeColor: tokens.accentPrimary,
              onChanged: isLockedLast ? null : onToggle,
            ),
          ),
        ],
      ),
    );
  }
}
