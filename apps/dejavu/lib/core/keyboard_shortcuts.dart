import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../features/ai_studio/ai_task_companion_widgets.dart';
import '../features/ai_studio/intelligence_hub_page.dart';
import '../features/feed/feed_page.dart';
import '../features/feedback/quick_feedback_popover.dart';
import '../features/profile/inbox_controller.dart';
import '../features/reader/highlight_widgets.dart';
import '../features/reader/thread_reader_pane.dart';
import '../features/settings/device_intelligence_panel.dart';
import '../features/settings/model_autocomplete_field.dart';
import '../features/settings/model_price_panel.dart';
import 'board_visibility_sheet.dart';
import 'providers.dart';

/// Returns true if an [EditableText] currently owns primary keyboard focus.
/// Single-key shortcuts MUST stay silent when this returns true.
bool isEditableTextFocused() {
  final primary = FocusManager.instance.primaryFocus;
  final ctx = primary?.context;
  if (ctx == null) return false;
  if (ctx.widget is EditableText) return true;
  return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
}

/// Global focus-safe desktop keyboard shortcut coordinator (`Ctrl+K`, `?`, `1/2/3`,
/// `j/k`, `Enter/o`, `Space/Shift+Space`, `[/]`, `g g`/`Shift+G`, `s`, `r`, `u`, `t`, `Esc`).
///
/// Strictly respects modal layering (`hasModalOverlay`) and workspace scoping
/// (`isOnWorkspace`) so `Esc` peels back Gallery → Modals/Palette/Cheatsheet →
/// AI Side Pane → Feed focus without ever leaking single-key shortcuts behind modals.
class DejavuKeyboardShortcutsLayer extends ConsumerStatefulWidget {
  const DejavuKeyboardShortcutsLayer({
    required this.child,
    required this.onOpenCommandPalette,
    this.onOpenUnifiedSearch,
    super.key,
    this.onOpenShortcutsCheatsheet,
    this.hasModalOverlay,
    this.onDismissModal,
    this.isCheatsheetOpen,
    this.isOnWorkspace,
    this.exitAuthorFeed,
    this.hudRouteIsCurrent,
  });

  final Widget child;
  final VoidCallback onOpenCommandPalette;
  final VoidCallback? onOpenUnifiedSearch;
  final VoidCallback? onOpenShortcutsCheatsheet;
  final bool Function()? hasModalOverlay;
  final VoidCallback? onDismissModal;
  final bool Function()? isCheatsheetOpen;
  final bool Function()? isOnWorkspace;
  final bool Function()? exitAuthorFeed, hudRouteIsCurrent;

  @override
  ConsumerState<DejavuKeyboardShortcutsLayer> createState() =>
      _DejavuKeyboardShortcutsLayerState();
}

class _DejavuKeyboardShortcutsLayerState
    extends ConsumerState<DejavuKeyboardShortcutsLayer> {
  DateTime? _lastGKeyAt;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    super.dispose();
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return false;

    final key = event.logicalKey;
    final ctrlOrMeta =
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final onWorkspace = widget.isOnWorkspace?.call() ?? true;
    final modalOpen = widget.hasModalOverlay?.call() ?? false;

    // Ctrl+K / Meta+K toggles Command Palette on workspace unless a fullscreen
    // modal (e.g. image gallery / video darkroom) is open above it.
    if (onWorkspace &&
        !modalOpen &&
        ctrlOrMeta &&
        key == LogicalKeyboardKey.keyK) {
      widget.onOpenCommandPalette();
      return true;
    }

    // Ctrl+Shift+F / Meta+Shift+F opens/toggles Unified Search unless a
    // fullscreen modal is open above it.
    if (!modalOpen &&
        ctrlOrMeta &&
        shift &&
        key == LogicalKeyboardKey.keyF &&
        widget.onOpenUnifiedSearch != null) {
      widget.onOpenUnifiedSearch!();
      return true;
    }
    // Ctrl+F / Meta+F (without Shift) opens contextual in-page find bar on
    // Reader, Collections, or Footprint; falls back to Unified Search otherwise.
    if (ctrlOrMeta && !shift && key == LogicalKeyboardKey.keyF && !modalOpen) {
      final activeTab = ref.read(activeNavTabProvider);
      final onReader =
          !onWorkspace ||
          (activeTab == 0 && ref.read(selectedThreadProvider) != null);
      if (onReader) {
        final openReaderFind = ref
            .read(readerKeyboardHandleProvider)
            .openFindBar;
        if (openReaderFind != null) {
          openReaderFind();
          return true;
        }
      }
      if (onWorkspace &&
          activeTab == 2 &&
          (ref.read(meWorkspaceSectionProvider) ==
                  MeWorkspaceSection.collections ||
              ref.read(meWorkspaceSectionProvider) ==
                  MeWorkspaceSection.activity ||
              ref.read(meWorkspaceSectionProvider) ==
                  MeWorkspaceSection.footprint)) {
        final openArchiveFind = ref
            .read(collectionsKeyboardHandleProvider)
            .openFindBar;
        if (openArchiveFind != null) {
          openArchiveFind();
          return true;
        }
      }
      if (widget.onOpenUnifiedSearch != null) {
        widget.onOpenUnifiedSearch!();
        return true;
      }
    }

    // Alt+Left navigates back through the desktop reader cross-thread history stack
    // only when actively viewing a thread in the primary reader tab with no overlays.
    if (HardwareKeyboard.instance.isAltPressed &&
        !ctrlOrMeta &&
        !shift &&
        key == LogicalKeyboardKey.arrowLeft &&
        !modalOpen &&
        onWorkspace &&
        !EditorialEffortSelector.hasActivePopover &&
        !DesktopTitleBarAiPill.hasActivePopover &&
        !BoardVisibilityManager.hasActivePopover &&
        !QuickFeedbackManager.hasActivePopover &&
        !IntelligenceHubPage.hasActiveArchivePopover &&
        !isEditableTextFocused() &&
        ref.read(activeNavTabProvider) == 0 &&
        ref.read(selectedThreadProvider) != null &&
        ref.read(readerHistoryStackProvider).isNotEmpty) {
      ref
          .read(forumLinkNavigationHandleProvider)
          .navigateBackInReaderHistory
          ?.call();
      return true;
    }
    // Esc strict peel-back order:
    // 1. Floating popovers (Effort / Desktop AI Queue) -> Minimap scrub -> HUD -> Modal -> Input unfocus -> Hub -> AI Pane -> Thread.
    if (key == LogicalKeyboardKey.escape) {
      if (IntelligenceHubPage.dismissActiveArchivePopover()) {
        return true;
      }
      if (QuickFeedbackManager.dismissActivePopover()) {
        return true;
      }
      if (BoardVisibilityManager.dismissActivePopover()) {
        return true;
      }
      if (DesktopTitleBarAiPill.dismissActivePopover()) {
        return true;
      }
      if (EditorialEffortSelector.dismissActivePopover()) {
        return true;
      }
      if (ModelAutocompleteField.dismissActivePopover()) {
        return true;
      }
      if (ref.read(readerKeyboardHandleProvider).cancelMinimapScrub?.call() ??
          false) {
        return true;
      }
      if ((widget.hudRouteIsCurrent?.call() ?? !modalOpen) &&
          ref.read(hudExpandedProvider) &&
          ref.read(appSettingsProvider).debugHudEnabled) {
        ref.read(hudExpandedProvider.notifier).set(false);
        return true;
      }
      if (HighlightInlineAnnotationDrawer.cancelFocusedEdit()) return true;
      if (!isEditableTextFocused() && PricingEscape.dismissTop()) return true;
      if (modalOpen) {
        if (ref
                .read(unifiedSearchKeyboardHandleProvider)
                .handleEscape
                ?.call() ??
            false) {
          return true;
        }
        if (widget.onDismissModal != null) {
          widget.onDismissModal!();
          return true;
        }
        return false;
      }
      if (isEditableTextFocused()) {
        FocusManager.instance.primaryFocus?.unfocus();
        if (ref
                .read(readerKeyboardHandleProvider)
                .handleComposerEscape
                ?.call() ??
            false) {
          return true;
        }
        return true;
      }
      if (ref.read(activeNavTabProvider) == 2 &&
          ref.read(meWorkspaceSectionProvider) == MeWorkspaceSection.onDevice) {
        final back = ref.read(deviceNavigationProvider).back;
        if (back != null) {
          back();
          return true;
        }
      }
      if (ref.read(activeNavTabProvider) == 2 &&
          ref.read(meWorkspaceSectionProvider) == MeWorkspaceSection.alerts) {
        final action = ref.read(inboxProvider).closeConversation;
        if (action != null) {
          action();
        } else {
          ref
              .read(meWorkspaceSectionProvider.notifier)
              .set(MeWorkspaceSection.overview);
        }
        return true;
      }
      if (ref.read(readerKeyboardHandleProvider).handleComposerEscape?.call() ??
          false) {
        return true;
      }
      if (ref
              .read(readerKeyboardHandleProvider)
              .handleHighlightEscape
              ?.call() ??
          false) {
        return true;
      }
      if (ref.read(readerKeyboardHandleProvider).handleFindBarEscape?.call() ??
          false) {
        return true;
      }
      if (ref.read(readerKeyboardHandleProvider).handleVideoEscape?.call() ??
          false) {
        return true;
      }
      if (ref.read(activeNavTabProvider) == 1 &&
          (ref
                  .read(intelligenceHubKeyboardHandleProvider)
                  .handleEscape
                  ?.call() ??
              false)) {
        return true;
      }
      if (ref.read(activeNavTabProvider) == 2 &&
          (ref.read(meWorkspaceSectionProvider) ==
                  MeWorkspaceSection.collections ||
              ref.read(meWorkspaceSectionProvider) ==
                  MeWorkspaceSection.activity ||
              ref.read(meWorkspaceSectionProvider) ==
                  MeWorkspaceSection.footprint) &&
          (ref.read(collectionsKeyboardHandleProvider).handleEscape?.call() ??
              false)) {
        return true;
      }
      if (onWorkspace &&
          ref.read(activeNavTabProvider) == 0 &&
          (ref.read(feedKeyboardHandleProvider).closeGistPeek?.call() ??
              false)) {
        return true;
      }
      if (ref.read(aiSidePaneOpenProvider)) {
        ref.read(aiSidePaneOpenProvider.notifier).set(false);
        return true;
      }
      if (onWorkspace && (widget.exitAuthorFeed?.call() ?? false)) {
        return true;
      }
      if (onWorkspace && ref.read(selectedThreadProvider) != null) {
        ref.read(readerHistoryStackProvider.notifier).clear();
        ref.read(selectedThreadProvider.notifier).select(null);
        return true;
      }
    }

    // Focus-safety iron rule: NEVER intercept single-key shortcuts while typing!
    if (isEditableTextFocused() ||
        ctrlOrMeta ||
        HardwareKeyboard.instance.isAltPressed) {
      return false;
    }

    // `?` toggles the Shortcuts Cheatsheet open or closed when no other modal/popover is open.
    if (onWorkspace &&
        !EditorialEffortSelector.hasActivePopover &&
        !DesktopTitleBarAiPill.hasActivePopover &&
        !BoardVisibilityManager.hasActivePopover &&
        !QuickFeedbackManager.hasActivePopover &&
        !IntelligenceHubPage.hasActiveArchivePopover &&
        !ModelAutocompleteField.hasActivePopover &&
        (key == LogicalKeyboardKey.question ||
            (shift && key == LogicalKeyboardKey.slash))) {
      if (!modalOpen || (widget.isCheatsheetOpen?.call() ?? false)) {
        widget.onOpenShortcutsCheatsheet?.call();
        return true;
      }
      return false;
    }

    // Never fire background workspace shortcuts while a modal/gallery/popover/login is on top!
    if (!onWorkspace ||
        modalOpen ||
        EditorialEffortSelector.hasActivePopover ||
        DesktopTitleBarAiPill.hasActivePopover ||
        BoardVisibilityManager.hasActivePopover ||
        QuickFeedbackManager.hasActivePopover ||
        IntelligenceHubPage.hasActiveArchivePopover ||
        ModelAutocompleteField.hasActivePopover) {
      return false;
    }

    // `/` single-key opens Unified Search when no text input is focused.
    if (key == LogicalKeyboardKey.slash &&
        !shift &&
        widget.onOpenUnifiedSearch != null) {
      widget.onOpenUnifiedSearch!();
      return true;
    }

    final feed = ref.read(feedKeyboardHandleProvider);
    final reader = ref.read(readerKeyboardHandleProvider);
    final activeTab = ref.read(activeNavTabProvider);

    if (key == LogicalKeyboardKey.digit1 ||
        key == LogicalKeyboardKey.digit2 ||
        key == LogicalKeyboardKey.digit3 ||
        key == LogicalKeyboardKey.digit4) {
      final digit = switch (key) {
        LogicalKeyboardKey.digit1 => 1,
        LogicalKeyboardKey.digit2 => 2,
        LogicalKeyboardKey.digit3 => 3,
        _ => 4,
      };
      if (reader.handleSelectionHighlightShortcut?.call(digit) ?? false) {
        return true;
      }
      if (digit == 1 || digit == 2) {
        final roots = ref.read(visibleRootBoardsProvider);
        final index = digit - 1;
        if (index >= roots.length) return false;
        openWorkspaceBoard(ref, roots[index].id);
        return true;
      }
      if (digit == 3) {
        ref.read(activeNavTabProvider.notifier).set(1);
        return true;
      }
      return false;
    }
    if (key == LogicalKeyboardKey.keyT) {
      final isDark = DejavuThemeTokens.of(context).isDark;
      ref
          .read(appSettingsProvider.notifier)
          .toggleThemeQuick(currentlyDark: isDark);
      return true;
    }
    if (key == LogicalKeyboardKey.keyV && activeTab == 0 && !shift) {
      unawaited(ref.read(appSettingsProvider.notifier).toggleFeedGistEnabled());
      return true;
    }
    if (key == LogicalKeyboardKey.keyU && activeTab == 0) {
      final toggle = feed.toggleUnread;
      if (toggle != null) {
        toggle();
      } else {
        ref.read(unreadOnlyProvider.notifier).toggle();
      }
      return true;
    }
    if (key == LogicalKeyboardKey.keyS &&
        activeTab == 0 &&
        ref.read(selectedThreadProvider) != null) {
      ref.read(aiSidePaneOpenProvider.notifier).toggle();
      return true;
    }
    if (key == LogicalKeyboardKey.keyR && activeTab == 0) {
      if (shift && ref.read(selectedThreadProvider) != null) {
        reader.openReplyComposer?.call();
        return true;
      }
      feed.refresh?.call();
      reader.refresh?.call();
      return true;
    }
    if (activeTab == 1) {
      final hub = ref.read(intelligenceHubKeyboardHandleProvider);
      if (key == LogicalKeyboardKey.keyR && !shift) {
        hub.triggerCatchup?.call();
        return true;
      }
      if (key == LogicalKeyboardKey.keyJ ||
          key == LogicalKeyboardKey.arrowDown) {
        hub.moveNextCard?.call();
        return true;
      }
      if (key == LogicalKeyboardKey.keyK || key == LogicalKeyboardKey.arrowUp) {
        hub.movePrevCard?.call();
        return true;
      }
      if (key == LogicalKeyboardKey.enter) {
        hub.openFocusedCard?.call();
        return true;
      }
      if (key == LogicalKeyboardKey.keyE && !shift) {
        hub.dismissFocusedCard?.call();
        return true;
      }
    }
    if (key == LogicalKeyboardKey.keyN && shift && activeTab == 0) {
      feed.openNewThread?.call();
      return true;
    }
    if ((key == LogicalKeyboardKey.keyJ ||
            key == LogicalKeyboardKey.arrowDown) &&
        activeTab == 0) {
      feed.moveNext?.call();
      return true;
    }
    if ((key == LogicalKeyboardKey.keyK || key == LogicalKeyboardKey.arrowUp) &&
        activeTab == 0) {
      feed.movePrevious?.call();
      return true;
    }
    if ((key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.keyO) &&
        activeTab == 0) {
      feed.openHighlighted?.call();
      return true;
    }
    if (key == LogicalKeyboardKey.space && activeTab == 0) {
      if (shift) {
        reader.scrollPageUp?.call();
      } else {
        reader.scrollPageDown?.call();
      }
      return true;
    }
    if (key == LogicalKeyboardKey.bracketRight && activeTab == 0) {
      reader.nextFloor?.call();
      return true;
    }
    if (key == LogicalKeyboardKey.bracketLeft && activeTab == 0) {
      reader.previousFloor?.call();
      return true;
    }
    if (key == LogicalKeyboardKey.keyG && activeTab == 0) {
      if (shift) {
        _lastGKeyAt = null;
        reader.jumpLastPage?.call();
        return true;
      }
      final now = DateTime.now();
      if (_lastGKeyAt != null &&
          now.difference(_lastGKeyAt!) <= const Duration(milliseconds: 500)) {
        _lastGKeyAt = null;
        reader.jumpFirstFloor?.call();
        return true;
      }
      _lastGKeyAt = now;
      return true;
    }

    return false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
