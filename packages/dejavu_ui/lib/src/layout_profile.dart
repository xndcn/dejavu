import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Two-dimensional device form factor combining platform family, shortest side,
/// orientation, and viewport width breakpoints.
enum DejavuFormFactor {
  /// Touch phone in portrait (`!isDesktop && shortestSide < 600 && width <= height`).
  phonePortrait,

  /// Touch phone in landscape (`!isDesktop && shortestSide < 600 && width > height`).
  phoneLandscape,

  /// Touch tablet / unfolded foldable in medium width (`!isDesktop && shortestSide >= 600 && width < 1200`).
  tabletMedium,

  /// Touch tablet / unfolded foldable in expanded width (`!isDesktop && shortestSide >= 600 && width >= 1200`).
  tabletExpanded,

  /// Desktop window in compact width (`isDesktop && width < 760`).
  desktopCompact,

  /// Desktop window in medium width (`isDesktop && 760 <= width < 1200`).
  desktopMedium,

  /// Desktop window in expanded width (`isDesktop && width >= 1200`).
  desktopExpanded,
}

/// Semantic 2D layout profile replacing raw `width >= 760` checks across the app.
@immutable
class DejavuLayoutProfile {
  const DejavuLayoutProfile({required this.size, required this.platform});

  /// Shortest side threshold separating phones from tablets / unfolded foldables.
  static const double tabletShortestSide = 600;

  /// Minimum width required for phone landscape dual-pane Master-Detail.
  static const double phoneLandscapeDualPaneMinWidth = 640;

  /// Viewport height below which short-viewport adaptations engage.
  static const double shortViewportHeight = 520;

  /// Resolves the current layout profile from [MediaQuery.sizeOf] and
  /// [Theme.of] platform (honoring widget-test overrides).
  factory DejavuLayoutProfile.of(BuildContext context) {
    return DejavuLayoutProfile(
      size: MediaQuery.sizeOf(context),
      platform: Theme.of(context).platform,
    );
  }

  /// Resolves a profile from explicit [size] and optional [platform].
  factory DejavuLayoutProfile.fromSize(Size size, {TargetPlatform? platform}) {
    return DejavuLayoutProfile(
      size: size,
      platform: platform ?? defaultTargetPlatform,
    );
  }

  final Size size;
  final TargetPlatform platform;

  double get width => size.width;
  double get height => size.height;
  double get shortestSide => size.shortestSide;

  /// Whether the current platform is a desktop OS (Linux / macOS / Windows).
  bool get isDesktopPlatform => DejavuMotion.isDesktopPlatform(platform);

  /// Resolved 2D form factor.
  DejavuFormFactor get formFactor {
    if (isDesktopPlatform) {
      if (width < DejavuThemeTokens.mediumBreakpoint) {
        return DejavuFormFactor.desktopCompact;
      }
      if (width < DejavuThemeTokens.expandedBreakpoint) {
        return DejavuFormFactor.desktopMedium;
      }
      return DejavuFormFactor.desktopExpanded;
    }
    if (shortestSide >= tabletShortestSide) {
      return width < DejavuThemeTokens.expandedBreakpoint
          ? DejavuFormFactor.tabletMedium
          : DejavuFormFactor.tabletExpanded;
    }
    return width > height
        ? DejavuFormFactor.phoneLandscape
        : DejavuFormFactor.phonePortrait;
  }

  /// Custom frameless desktop title bar is shown strictly on desktop medium/expanded.
  bool get showDesktopTitleBar =>
      isDesktopPlatform && width >= DejavuThemeTokens.mediumBreakpoint;

  /// Keyboard shortcut keycaps and hints are shown only on desktop platforms.
  bool get showKeyboardHints => isDesktopPlatform;

  bool get isPhonePortrait => formFactor == DejavuFormFactor.phonePortrait;
  bool get isPhoneLandscape => formFactor == DejavuFormFactor.phoneLandscape;
  bool get isTablet => !isDesktopPlatform && shortestSide >= tabletShortestSide;

  /// Touch device in wide orientation (phone landscape or tablet/foldable).
  bool get isTouchWide =>
      !isDesktopPlatform &&
      (isPhoneLandscape || shortestSide >= tabletShortestSide);

  /// Whether the workspace uses side-by-side Master-Detail panes.
  /// Ultra-small landscape viewports (`< 640dp`) gracefully fall back to single-pane.
  bool get usesMasterDetail => isDesktopPlatform
      ? width >= DejavuThemeTokens.mediumBreakpoint
      : (isPhoneLandscape && width >= phoneLandscapeDualPaneMinWidth) ||
            shortestSide >= tabletShortestSide;

  /// Whether the workspace can dock a permanent 3rd AI pane alongside Master-Detail.
  bool get usesThreePaneDock =>
      width >= DejavuThemeTokens.expandedBreakpoint &&
      (isDesktopPlatform || shortestSide >= tabletShortestSide);

  /// Whether vertical height is scarce (e.g. phone landscape or shallow desktop window).
  bool get isShortViewport => height < shortViewportHeight;

  /// Whether auxiliary panels (AI studio, Aa, thread peek, member dossier)
  /// present as right-hand slide-over reference drawers.
  bool get usesSideDrawerPanels => usesMasterDetail || isPhoneLandscape;

  /// Whether heavy modal workflows (composer, unified search, note editor)
  /// should present as full-screen compact touch pages instead of centered dialogs.
  bool get prefersFullscreenCompactModals =>
      !isDesktopPlatform &&
      (isShortViewport || width < DejavuThemeTokens.mediumBreakpoint);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DejavuLayoutProfile &&
          other.size == size &&
          other.platform == platform;

  @override
  int get hashCode => Object.hash(size, platform);

  @override
  String toString() =>
      'DejavuLayoutProfile(size: $size, platform: $platform, formFactor: $formFactor)';
}
