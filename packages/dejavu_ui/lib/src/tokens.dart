import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

enum DejavuThemePreference { system, paper, obsidian }

/// Single source of truth for Dejavu's Editorial Paper (Light) & Obsidian Ink (Dark) design tokens.
@immutable
class DejavuThemeTokens extends ThemeExtension<DejavuThemeTokens> {
  const DejavuThemeTokens({
    required this.brightness,
    required this.bgCanvas,
    required this.bgSurface,
    required this.bgSubtle,
    required this.bgActive,
    required this.borderHairline,
    required this.borderStrong,
    required this.inkPrimary,
    required this.inkSecondary,
    required this.inkTertiary,
    required this.accentEditorial,
    required this.accentEditorialSoft,
    required this.accentAi,
    required this.accentAiSoft,
    this.accentWeb = const Color(0xFF0F766E),
    this.accentWebSoft = const Color(0x170F766E),
    required this.semanticTrade,
    required this.semanticWarn,
    required this.semanticDanger,
    required this.scrimGallery,
    required this.floatingTopHighlight,
    required this.floatingShadowColor,
    Color? interpolatedContentDivider,
  }) : _interpolatedContentDivider = interpolatedContentDivider;

  final Brightness brightness;
  final Color bgCanvas;
  final Color bgSurface;
  final Color bgSubtle;
  final Color bgActive;
  final Color borderHairline;
  final Color borderStrong;
  final Color inkPrimary;
  final Color inkSecondary;
  final Color inkTertiary;
  final Color accentEditorial;
  final Color accentEditorialSoft;
  final Color accentAi;
  final Color accentAiSoft;
  final Color accentWeb;
  final Color accentWebSoft;
  final Color semanticTrade;
  final Color semanticWarn;
  final Color semanticDanger;
  final Color scrimGallery;
  final Color floatingTopHighlight;
  final Color floatingShadowColor;
  final Color? _interpolatedContentDivider;

  bool get isDark => brightness == Brightness.dark;

  /// Bottom rule for feed rows and reader floors.
  Color get contentDivider =>
      _interpolatedContentDivider ?? (isDark ? borderStrong : borderHairline);

  /// High-contrast filled surface tones guaranteeing >= 4.5:1 WCAG AA legibility
  /// with off-white `#FCFBF8` labels in both Paper and Obsidian themes.
  Color get accentEditorialFilled =>
      isDark ? const Color(0xFFC84E38) : accentEditorial;

  Color get accentAiFilled => isDark ? const Color(0xFF525BE8) : accentAi;

  Color get photoOverlayInk => obsidian.inkPrimary;
  Color get photoOverlayBackground => obsidian.bgCanvas.withValues(alpha: .72);
  Color get photoProgressTrack => const Color(0x47000000);
  Color get editorialFilledInk => paper.bgSurface;

  /// Softens decoded reader photos on the Obsidian canvas, preserving alpha.
  static const darkPhotoBrightness = .82;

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

  /// Warm archival cotton paper light theme.
  static const DejavuThemeTokens paper = DejavuThemeTokens(
    brightness: Brightness.light,
    bgCanvas: Color(0xFFF6F4EF),
    bgSurface: Color(0xFFFCFBF8),
    bgSubtle: Color(0xFFEDEAE2),
    bgActive: Color(0xFFE5E0D5),
    borderHairline: Color(0xFFE3DED3),
    borderStrong: Color(0xFFCEC7B8),
    inkPrimary: Color(0xFF171614),
    inkSecondary: Color(0xFF57534C),
    inkTertiary: Color(0xFF8A847A),
    accentEditorial: Color(0xFFB83E28),
    accentEditorialSoft: Color(0x1AB83E28),
    accentAi: Color(0xFF4338CA),
    accentAiSoft: Color(0x174338CA),
    accentWeb: Color(0xFF0F766E),
    accentWebSoft: Color(0x170F766E),
    semanticTrade: Color(0xFF166534),
    semanticWarn: Color(0xFFA16207),
    semanticDanger: Color(0xFFB91C1C),
    scrimGallery: Color(0xF5050507),
    floatingTopHighlight: Color(0x00FFFFFF),
    floatingShadowColor: Color(0x0D171614),
  );

  /// Deep carbon slate OLED-gentle dark theme.
  static const DejavuThemeTokens obsidian = DejavuThemeTokens(
    brightness: Brightness.dark,
    bgCanvas: Color(0xFF0A0A0C),
    bgSurface: Color(0xFF111115),
    bgSubtle: Color(0xFF18181E),
    bgActive: Color(0xFF22222B),
    borderHairline: Color(0xFF222229),
    borderStrong: Color(0xFF34343F),
    inkPrimary: Color(0xFFF1EFEA),
    inkSecondary: Color(0xFFA29E96),
    inkTertiary: Color(0xFF6E6B65),
    accentEditorial: Color(0xFFE46B53),
    accentEditorialSoft: Color(0x24E46B53),
    accentAi: Color(0xFF8A94FF),
    accentAiSoft: Color(0x218A94FF),
    accentWeb: Color(0xFF2DD4BF),
    accentWebSoft: Color(0x212DD4BF),
    semanticTrade: Color(0xFF34D399),
    semanticWarn: Color(0xFFFBBF24),
    semanticDanger: Color(0xFFF87171),
    scrimGallery: Color(0xFA050507),
    floatingTopHighlight: Color(0x10FFFFFF),
    floatingShadowColor: Color(0x40000000),
  );

  static DejavuThemeTokens of(BuildContext context) {
    return Theme.of(context).extension<DejavuThemeTokens>() ?? obsidian;
  }

  @override
  DejavuThemeTokens copyWith({
    Brightness? brightness,
    Color? bgCanvas,
    Color? bgSurface,
    Color? bgSubtle,
    Color? bgActive,
    Color? borderHairline,
    Color? borderStrong,
    Color? inkPrimary,
    Color? inkSecondary,
    Color? inkTertiary,
    Color? accentEditorial,
    Color? accentEditorialSoft,
    Color? accentAi,
    Color? accentAiSoft,
    Color? accentWeb,
    Color? accentWebSoft,
    Color? semanticTrade,
    Color? semanticWarn,
    Color? semanticDanger,
    Color? scrimGallery,
    Color? floatingTopHighlight,
    Color? floatingShadowColor,
  }) {
    return DejavuThemeTokens(
      brightness: brightness ?? this.brightness,
      bgCanvas: bgCanvas ?? this.bgCanvas,
      bgSurface: bgSurface ?? this.bgSurface,
      bgSubtle: bgSubtle ?? this.bgSubtle,
      bgActive: bgActive ?? this.bgActive,
      borderHairline: borderHairline ?? this.borderHairline,
      borderStrong: borderStrong ?? this.borderStrong,
      inkPrimary: inkPrimary ?? this.inkPrimary,
      inkSecondary: inkSecondary ?? this.inkSecondary,
      inkTertiary: inkTertiary ?? this.inkTertiary,
      accentEditorial: accentEditorial ?? this.accentEditorial,
      accentEditorialSoft: accentEditorialSoft ?? this.accentEditorialSoft,
      accentAi: accentAi ?? this.accentAi,
      accentAiSoft: accentAiSoft ?? this.accentAiSoft,
      accentWeb: accentWeb ?? this.accentWeb,
      accentWebSoft: accentWebSoft ?? this.accentWebSoft,
      semanticTrade: semanticTrade ?? this.semanticTrade,
      semanticWarn: semanticWarn ?? this.semanticWarn,
      semanticDanger: semanticDanger ?? this.semanticDanger,
      scrimGallery: scrimGallery ?? this.scrimGallery,
      floatingTopHighlight: floatingTopHighlight ?? this.floatingTopHighlight,
      floatingShadowColor: floatingShadowColor ?? this.floatingShadowColor,
      interpolatedContentDivider:
          brightness == null && borderHairline == null && borderStrong == null
          ? _interpolatedContentDivider
          : null,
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
      borderHairline: Color.lerp(borderHairline, other.borderHairline, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      inkPrimary: Color.lerp(inkPrimary, other.inkPrimary, t)!,
      inkSecondary: Color.lerp(inkSecondary, other.inkSecondary, t)!,
      inkTertiary: Color.lerp(inkTertiary, other.inkTertiary, t)!,
      accentEditorial: Color.lerp(accentEditorial, other.accentEditorial, t)!,
      accentEditorialSoft: Color.lerp(
        accentEditorialSoft,
        other.accentEditorialSoft,
        t,
      )!,
      accentAi: Color.lerp(accentAi, other.accentAi, t)!,
      accentAiSoft: Color.lerp(accentAiSoft, other.accentAiSoft, t)!,
      accentWeb: Color.lerp(accentWeb, other.accentWeb, t)!,
      accentWebSoft: Color.lerp(accentWebSoft, other.accentWebSoft, t)!,
      semanticTrade: Color.lerp(semanticTrade, other.semanticTrade, t)!,
      semanticWarn: Color.lerp(semanticWarn, other.semanticWarn, t)!,
      semanticDanger: Color.lerp(semanticDanger, other.semanticDanger, t)!,
      scrimGallery: Color.lerp(scrimGallery, other.scrimGallery, t)!,
      floatingTopHighlight: Color.lerp(
        floatingTopHighlight,
        other.floatingTopHighlight,
        t,
      )!,
      floatingShadowColor: Color.lerp(
        floatingShadowColor,
        other.floatingShadowColor,
        t,
      )!,
      interpolatedContentDivider: Color.lerp(
        contentDivider,
        other.contentDivider,
        t,
      ),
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
