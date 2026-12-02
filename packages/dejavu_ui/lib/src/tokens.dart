import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// User theme preference supporting system auto-mapping and three traditional
/// Chinese pigment palettes:
/// - [xuanPaper]: 素宣 (Light · warm xuan paper & vermilion seal)
/// - [songYan]: 松烟 (Dark · warm pine-soot ink & amber candlelight)
/// - [xuanQi]: 玄漆 (Dark · Han black lacquer & coral cinnabar)
enum DejavuThemePreference { system, xuanPaper, songYan, xuanQi }

/// Single source of truth for Dejavu's 15-Token semantic color architecture
/// across three traditional Chinese palettes (`xuanPaper`, `songYan`, `xuanQi`).
///
/// Currently consolidates to 15 semantic [Color] tokens (plus [brightness]) as
/// a lean baseline (not a hard cap; adding new tokens requires owner review).
/// Soft fills, fine borders, and darkroom/elevation optical physics are derived
/// uniformly rather than stored as separate fields.
@immutable
class DejavuThemeTokens extends ThemeExtension<DejavuThemeTokens> {
  const DejavuThemeTokens({
    required this.brightness,
    required this.bgCanvas,
    required this.bgSurface,
    required this.bgSubtle,
    required this.bgActive,
    required this.borderSubtle,
    required this.borderStrong,
    required this.inkPrimary,
    required this.inkSecondary,
    required this.inkMuted,
    required this.inkOnAccent,
    required this.accentPrimary,
    required this.accentAi,
    required this.semanticPositive,
    required this.semanticWarning,
    required this.semanticDanger,
  });

  final Brightness brightness;

  // 1–4. Paper & Surface Elevation Ladder
  final Color bgCanvas;
  final Color bgSurface;
  final Color bgSubtle;
  final Color bgActive;

  // 5–6. Architectural Hairlines & Structural Rules
  final Color borderSubtle;
  final Color borderStrong;

  // 7–10. Ink Hierarchy
  final Color inkPrimary;
  final Color inkSecondary;
  final Color inkMuted;
  final Color inkOnAccent;

  // 11–12. Two-Voice Theme Accents
  final Color accentPrimary;
  final Color accentAi;

  // 13–15. Functional Semantics
  final Color semanticPositive;
  final Color semanticWarning;
  final Color semanticDanger;

  bool get isDark => brightness == Brightness.dark;

  // ── Derived Soft Fills & Hairline Borders (optical rules, not stored tokens) ──

  /// Derives a translucent soft surface fill for any semantic accent color
  /// (`11%` in light themes, `15%` in dark themes).
  Color softTint(Color color) => color.withValues(alpha: isDark ? 0.15 : 0.11);

  /// Derives a fine tinted border color for stamps, badges, and citation chips
  /// (`28%` in light themes, `34%` in dark themes).
  Color softBorder(Color color) =>
      color.withValues(alpha: isDark ? 0.34 : 0.28);

  Color get accentPrimarySoft => softTint(accentPrimary);
  Color get accentPrimaryBorder => softBorder(accentPrimary);

  Color get accentAiSoft => softTint(accentAi);
  Color get accentAiBorder => softBorder(accentAi);

  Color get semanticPositiveSoft => softTint(semanticPositive);
  Color get semanticPositiveBorder => softBorder(semanticPositive);

  Color get semanticWarningSoft => softTint(semanticWarning);
  Color get semanticWarningBorder => softBorder(semanticWarning);

  Color get semanticDangerSoft => softTint(semanticDanger);
  Color get semanticDangerBorder => softBorder(semanticDanger);

  // ── Optical Physics & Darkroom Constants (derived, not stored tokens) ──

  /// Fullscreen image gallery darkroom scrim.
  Color get scrimGallery =>
      isDark ? const Color(0xFA070709) : const Color(0xF5070709);

  /// 1px top specular micro-highlight for elevated dark surfaces (`#FFFFFF @ 8%`).
  Color get floatingTopHighlight =>
      isDark ? const Color(0x14FFFFFF) : const Color(0x00FFFFFF);

  /// Ambient paper drop shadow (light) or deep elevation shadow (dark).
  Color get floatingShadowColor =>
      isDark ? const Color(0x40000000) : const Color(0x0D26211C);

  /// Darkroom overlay ink & backdrop standardized on [xuanQi].
  Color get photoOverlayInk => xuanQi.inkPrimary;
  Color get photoOverlayBackground => xuanQi.bgCanvas.withValues(alpha: 0.72);
  Color get photoProgressTrack => const Color(0x47000000);

  /// Softens decoded reader photos on dark canvases, preserving alpha.
  static const double darkPhotoBrightness = 0.82;

  // dart format off
  static const darkPhotoFilter = ColorFilter.matrix([
    darkPhotoBrightness, 0, 0, 0, 0,
    0, darkPhotoBrightness, 0, 0, 0,
    0, 0, darkPhotoBrightness, 0, 0,
    0, 0, 0, 1, 0,
  ]);
  // dart format on

  /// Optimal editorial measure for long-form reading comfort.
  static const double maxReadingWidth = 680;

  /// Responsive layout breakpoints.
  static const double mediumBreakpoint = 760;
  static const double expandedBreakpoint = 1200;

  /// Precision architectural radii.
  static const double rXs = 4;
  static const double rSm = 8;
  static const double rMd = 12;
  static const double rLg = 18;
  static const double rPill = 999;

  /// 素宣 — Light theme inspired by fine xuan paper, vermilion seal paste, and mineral huaqing blue.
  static const DejavuThemeTokens xuanPaper = DejavuThemeTokens(
    brightness: Brightness.light,
    bgCanvas: Color(0xFFF5F0E6),
    bgSurface: Color(0xFFFAF7F0),
    bgSubtle: Color(0xFFEAE3D4),
    bgActive: Color(0xFFDFD6C3),
    borderSubtle: Color(0xFFDCD2BF),
    borderStrong: Color(0xFFC2B59D),
    inkPrimary: Color(0xFF26211C),
    inkSecondary: Color(0xFF595146),
    inkMuted: Color(0xFF70675B),
    inkOnAccent: Color(0xFFFAF7F0),
    accentPrimary: Color(0xFFB44026),
    accentAi: Color(0xFF2F4E8C),
    semanticPositive: Color(0xFF1F6B48),
    semanticWarning: Color(0xFF96580B),
    semanticDanger: Color(0xFF9E1F3A),
  );

  /// 松烟 — Warm low-blue-light dark theme inspired by pine-soot ink, candlelight amber, and celadon teal.
  static const DejavuThemeTokens songYan = DejavuThemeTokens(
    brightness: Brightness.dark,
    bgCanvas: Color(0xFF151311),
    bgSurface: Color(0xFF1C1916),
    bgSubtle: Color(0xFF26221D),
    bgActive: Color(0xFF322C25),
    borderSubtle: Color(0xFF302B25),
    borderStrong: Color(0xFF4A4238),
    inkPrimary: Color(0xFFEAE1D3),
    inkSecondary: Color(0xFFC1B5A5),
    inkMuted: Color(0xFFA19686),
    inkOnAccent: Color(0xFF15120F),
    accentPrimary: Color(0xFFE29546),
    accentAi: Color(0xFF7CC3D4),
    semanticPositive: Color(0xFF74C792),
    semanticWarning: Color(0xFFECD665),
    semanticDanger: Color(0xFFF57D84),
  );

  /// 玄漆 — OLED dark theme inspired by Han black lacquer, coral cinnabar, and cloisonne star blue.
  static const DejavuThemeTokens xuanQi = DejavuThemeTokens(
    brightness: Brightness.dark,
    bgCanvas: Color(0xFF0E0E12),
    bgSurface: Color(0xFF15151B),
    bgSubtle: Color(0xFF1E1E26),
    bgActive: Color(0xFF282834),
    borderSubtle: Color(0xFF2A2A37),
    borderStrong: Color(0xFF424255),
    inkPrimary: Color(0xFFECE8E1),
    inkSecondary: Color(0xFFB9B4AC),
    inkMuted: Color(0xFF9D978F),
    inkOnAccent: Color(0xFF120E0D),
    accentPrimary: Color(0xFFF07E66),
    accentAi: Color(0xFF9DA9FF),
    semanticPositive: Color(0xFF58D1A1),
    semanticWarning: Color(0xFFECC25A),
    semanticDanger: Color(0xFFF6788C),
  );

  /// All built-in traditional Chinese color themes.
  static const List<DejavuThemeTokens> builtInThemes = <DejavuThemeTokens>[
    xuanPaper,
    songYan,
    xuanQi,
  ];

  static DejavuThemeTokens of(BuildContext context) {
    return Theme.of(context).extension<DejavuThemeTokens>() ?? xuanQi;
  }

  @override
  DejavuThemeTokens copyWith({
    Brightness? brightness,
    Color? bgCanvas,
    Color? bgSurface,
    Color? bgSubtle,
    Color? bgActive,
    Color? borderSubtle,
    Color? borderStrong,
    Color? inkPrimary,
    Color? inkSecondary,
    Color? inkMuted,
    Color? inkOnAccent,
    Color? accentPrimary,
    Color? accentAi,
    Color? semanticPositive,
    Color? semanticWarning,
    Color? semanticDanger,
  }) {
    return DejavuThemeTokens(
      brightness: brightness ?? this.brightness,
      bgCanvas: bgCanvas ?? this.bgCanvas,
      bgSurface: bgSurface ?? this.bgSurface,
      bgSubtle: bgSubtle ?? this.bgSubtle,
      bgActive: bgActive ?? this.bgActive,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      borderStrong: borderStrong ?? this.borderStrong,
      inkPrimary: inkPrimary ?? this.inkPrimary,
      inkSecondary: inkSecondary ?? this.inkSecondary,
      inkMuted: inkMuted ?? this.inkMuted,
      inkOnAccent: inkOnAccent ?? this.inkOnAccent,
      accentPrimary: accentPrimary ?? this.accentPrimary,
      accentAi: accentAi ?? this.accentAi,
      semanticPositive: semanticPositive ?? this.semanticPositive,
      semanticWarning: semanticWarning ?? this.semanticWarning,
      semanticDanger: semanticDanger ?? this.semanticDanger,
    );
  }

  @override
  DejavuThemeTokens lerp(ThemeExtension<DejavuThemeTokens>? other, double t) {
    if (other is! DejavuThemeTokens) return this;
    return DejavuThemeTokens(
      brightness: t < 0.5 ? brightness : other.brightness,
      bgCanvas: Color.lerp(bgCanvas, other.bgCanvas, t)!,
      bgSurface: Color.lerp(bgSurface, other.bgSurface, t)!,
      bgSubtle: Color.lerp(bgSubtle, other.bgSubtle, t)!,
      bgActive: Color.lerp(bgActive, other.bgActive, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      inkPrimary: Color.lerp(inkPrimary, other.inkPrimary, t)!,
      inkSecondary: Color.lerp(inkSecondary, other.inkSecondary, t)!,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t)!,
      inkOnAccent: Color.lerp(inkOnAccent, other.inkOnAccent, t)!,
      accentPrimary: Color.lerp(accentPrimary, other.accentPrimary, t)!,
      accentAi: Color.lerp(accentAi, other.accentAi, t)!,
      semanticPositive: Color.lerp(
        semanticPositive,
        other.semanticPositive,
        t,
      )!,
      semanticWarning: Color.lerp(semanticWarning, other.semanticWarning, t)!,
      semanticDanger: Color.lerp(semanticDanger, other.semanticDanger, t)!,
    );
  }
}

/// Platform-aware motion cadence respecting reduced-motion accessibility settings.
abstract final class DejavuMotion {
  static bool isDesktopPlatform([TargetPlatform? platform]) {
    final target = platform ?? defaultTargetPlatform;
    return target == TargetPlatform.linux ||
        target == TargetPlatform.macOS ||
        target == TargetPlatform.windows;
  }

  static Duration micro(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return const Duration(milliseconds: 50);
    }
    return isDesktopPlatform()
        ? const Duration(milliseconds: 110)
        : const Duration(milliseconds: 140);
  }

  static Duration standard(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return const Duration(milliseconds: 80);
    }
    return isDesktopPlatform()
        ? const Duration(milliseconds: 180)
        : const Duration(milliseconds: 260);
  }

  static Duration expressive(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return const Duration(milliseconds: 80);
    }
    return isDesktopPlatform()
        ? const Duration(milliseconds: 240)
        : const Duration(milliseconds: 340);
  }

  static const Duration spotlight = Duration(milliseconds: 650);
  static const Duration skeletonPulse = Duration(milliseconds: 900);

  static const Curve microCurve = Curves.easeOutCubic;
  static const Curve standardCurve = Curves.easeOutQuart;
}
